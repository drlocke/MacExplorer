import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The context menus of the item views (VIEW-192, CMD-190, CMD-336, CMD-366, A11Y-G045,
/// A11Y-G113): item, multi-item and background menus through Design's ``ContextMenuPresenter``
/// with the Model's command handlers, plus the group header menu.
///
/// Windows selection semantics: a secondary click on an unselected item selects only that item
/// first; on a selected item the whole selection is the target; on empty space (in Details also
/// the empty part of a row beyond the name, CMD-273) the selection is cleared and the
/// background menu opens. Keyboard invocations (⇧⌘M, ⇧F10, the Menu key,
/// ⌃↩ / VoiceOver Show Menu) open the menu of the focused item at its rectangle.
@MainActor
final class ItemContextMenuController {
    private unowned let context: BrowserContext
    /// The last presented menu (tests and diagnostics).
    private(set) var lastMenu: NSMenu?
    /// The target of the last presented menu.
    private(set) var lastTarget: ContextMenuTarget?
    /// The command source of the last presented menu (it stays alive with the menu).
    private(set) var lastCommands: DispatcherCommandSource?
    /// Counts menu requests: a menu that waits for its item facts is dropped when a newer request
    /// came in meanwhile.
    private var requestGeneration = 0
    /// A menu waiting for its item facts (tests await it).
    private(set) var pendingPresentation: Task<Void, Never>?

    /// The longest an item menu waits for the facts that need lookups (CMD-278).
    static let factsTimeout: Duration = .milliseconds(500)

    init(context: BrowserContext) {
        self.context = context
    }

    private var tab: TabModel { context.tab }

    // MARK: Presenting

    /// A secondary click (right click, ⌃-click, two-finger click) on `hit` of the surface.
    func presentMenu(for event: NSEvent, hit: ItemHit) {
        guard let surface = context.surface else { return }
        context.infoTips.hide()
        context.selection.cancelPendingRename()
        switch hit {
        case .item(_, .background) where surface.secondaryClickOnRowBackgroundIsEmptySpace:
            // Details: the empty part of a row beyond the name is empty space (CMD-273, VIEW-183).
            if !tab.selection.isEmpty { tab.selection.selectNone() }
            present(clickedItem: nil, invocation: .mouse(event), in: surface.itemView)
        case .item(let id, _):
            if !tab.selection.isSelected(id) { tab.selection.select(id) }
            present(clickedItem: context.item(withID: id), invocation: .mouse(event), in: surface.itemView)
        case .background:
            if !tab.selection.isEmpty { tab.selection.selectNone() }
            present(clickedItem: nil, invocation: .mouse(event), in: surface.itemView)
        case .groupHeader(let groupID, _):
            presentGroupMenu(groupID, invocation: .mouse(event), in: surface.itemView)
        }
    }

    /// ⇧⌘M, ⇧F10, the Menu key, ⌃↩, VoiceOver Show Menu: the menu of the focused item (or the
    /// focused group header, or the background) at its rectangle.
    func presentForFocusedItem(modifiers: NSEvent.ModifierFlags) {
        guard let surface = context.surface else { return }
        context.infoTips.hide()
        if let groupID = surface.focusedGroupID, let frame = surface.frame(of: .groupHeader(groupID)) {
            presentGroupMenu(groupID, invocation: .keyboard(anchorRect: frame, modifierFlags: modifiers), in: surface.itemView)
            return
        }
        let focused = tab.selection.focusedID.flatMap { context.item(withID: $0) } ?? tab.selection.selectedItems.first
        if let focused, let frame = surface.frame(of: .item(focused.id)) {
            if !tab.selection.isSelected(focused.id) { tab.selection.select(focused.id) }
            present(clickedItem: focused, invocation: .keyboard(anchorRect: frame, modifierFlags: modifiers), in: surface.itemView)
            return
        }
        let visible = surface.itemView.visibleRect
        let anchor = NSRect(x: visible.minX + 8, y: surface.itemView.isFlipped ? visible.minY + 8 : visible.maxY - 8, width: 1, height: 1)
        present(clickedItem: nil, invocation: .keyboard(anchorRect: anchor, modifierFlags: modifiers), in: surface.itemView)
    }

    /// Builds and shows an item or background menu. Facts that need a lookup (Open Using Rosetta
    /// of a universal app, Open With ▸ of files of several types, CMD-278) are awaited first, at
    /// most ``factsTimeout``; every other menu opens at once.
    private func present(clickedItem: FileItem?, invocation: ContextMenuPresenter.Invocation, in view: NSView) {
        requestGeneration += 1
        pendingPresentation?.cancel()
        pendingPresentation = nil
        let items = CommandContext.targetItems(tab: tab, clickedItem: clickedItem)
        guard Self.mayNeedLookups(items) else {
            build(clickedItem: clickedItem, items: items, invocation: invocation, in: view)
            return
        }
        let generation = requestGeneration
        let facts = context.app.itemFacts
        pendingPresentation = Task { [weak self, weak view] in
            await Self.waitBounded(Self.factsTimeout) { await facts.prepare(items) }
            guard !Task.isCancelled, let self, let view, self.requestGeneration == generation else { return }
            self.pendingPresentation = nil
            let clicked = clickedItem.flatMap { self.context.item(withID: $0.id) } ?? clickedItem
            self.build(clickedItem: clicked, items: CommandContext.targetItems(tab: self.tab, clickedItem: clicked), invocation: invocation, in: view)
        }
    }

    /// Whether the menu of `items` has facts that are looked up off the main actor: one app
    /// (universal binary, CMD-278) or files of several types (the app they share, CMD-271).
    static func mayNeedLookups(_ items: [FileItem]) -> Bool {
        if items.count == 1, let item = items.first { return ItemFacts.isApplication(item) }
        guard items.count > 1, items.allSatisfy({ $0.kind == .file || $0.kind == .package }) else { return false }
        return Set(items.map { $0.contentType?.identifier ?? "ext:" + $0.url.pathExtension.lowercased() }).count > 1
    }

    /// Runs `operation` and returns when it finished or `timeout` passed, whichever is first.
    static func waitBounded(_ timeout: Duration, _ operation: @escaping @MainActor () async -> Void) async {
        let finished = OnceFlag()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            Task { @MainActor in
                await operation()
                if finished.claim() { continuation.resume() }
            }
            Task { @MainActor in
                try? await Task.sleep(for: timeout)
                if finished.claim() { continuation.resume() }
            }
        }
    }

    /// Builds and shows the menu of `items` now.
    private func build(clickedItem: FileItem?, items: [FileItem], invocation: ContextMenuPresenter.Invocation, in view: NSView) {
        let kind = clickedItem == nil ? ItemFacts.backgroundKind(for: tab.location) : targetKind(for: items)
        let modifiers = CommandModifiers(Self.flags(of: invocation))
        let commandContext = context.app.dispatcher.contextMenuContext(tab: tab, targetKind: kind, clickedItem: clickedItem, modifiers: modifiers)
        guard let target = commandContext.contextMenuTarget else { return }
        let source = DispatcherCommandSource(app: context.app, context: commandContext)
        show(target: target, source: source, sections: sections(for: target, context: commandContext), invocation: invocation, in: view)
    }

    /// The group header menu (Appendix A §5.23); the section headers of a special page show
    /// their own menu (Home, Appendix A §5.17).
    private func presentGroupMenu(_ groupID: String, invocation: ContextMenuPresenter.Invocation, in view: NSView) {
        if let sections = context.surface?.ownSections {
            presentKind(sections.menuKind(of: groupID), invocation: invocation, in: view)
            return
        }
        let commandContext = context.app.dispatcher.contextMenuContext(tab: tab, targetKind: .groupHeader, modifiers: CommandModifiers(Self.flags(of: invocation)))
        guard let target = commandContext.contextMenuTarget else { return }
        let source = DispatcherCommandSource(app: context.app, context: commandContext, localCommands: groupCommands(for: groupID))
        show(target: target, source: source, sections: ContextMenuDynamicSections(), invocation: invocation, in: view)
    }

    /// A menu of a target kind without items (section headers, page areas), or of an entry that
    /// is no item of the tab.
    func presentKind(_ kind: ContextMenuLayout.TargetKind, clickedItem: FileItem? = nil, invocation: ContextMenuPresenter.Invocation, in view: NSView) {
        let commandContext = context.app.dispatcher.contextMenuContext(tab: tab, targetKind: kind, clickedItem: clickedItem,
                                                                          modifiers: CommandModifiers(Self.flags(of: invocation)))
        guard let target = commandContext.contextMenuTarget else { return }
        let source = DispatcherCommandSource(app: context.app, context: commandContext)
        show(target: target, source: source, sections: sections(for: target, context: commandContext), invocation: invocation, in: view)
    }

    private func show(target: ContextMenuTarget, source: DispatcherCommandSource, sections: ContextMenuDynamicSections,
                      invocation: ContextMenuPresenter.Invocation, in view: NSView) {
        let presenter = ContextMenuPresenter(builder: makeBuilder(), popper: context.environment.menuPopper)
        lastTarget = target
        lastCommands = source
        lastMenu = presenter.present(ContextMenuPresenter.Request(target: target, commands: source, sections: sections, invocation: invocation), in: view)
    }

    /// The builder with the current settings, key bindings and accessibility state.
    func makeBuilder() -> ContextMenuBuilder {
        let configuration = ContextMenuBuilder.Configuration(
            settings: context.settings, resolver: context.app.keyBindings.resolver, inTrash: context.isInTrash,
            formatter: context.environment.keyFormatter,
            differentiatesWithoutColor: context.environment.accessibility.differentiatesWithoutColor
        )
        return ContextMenuBuilder(configuration: configuration)
    }

    private static func flags(of invocation: ContextMenuPresenter.Invocation) -> NSEvent.ModifierFlags {
        switch invocation {
        case .mouse(let event): event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        case .keyboard(_, let flags): flags
        }
    }

    // MARK: Targets and sections

    /// The target kind of the items a menu acts on.
    func targetKind(for items: [FileItem]) -> ContextMenuLayout.TargetKind {
        let volumes = context.app.volumes
        let home = context.app.home
        return ItemFacts.targetKind(
            for: items, in: tab.location,
            isRemovableVolume: { item in volumes.volume(mountedAt: item.url)?.capabilities.isEjectable ?? false },
            isNetworkVolume: { item in volumes.volume(mountedAt: item.url)?.isNetworkVolume ?? false },
            homeRole: { item in home.entry(for: item.id)?.role }
        )
    }

    /// The dynamic sections: the app's providers plus Share (`NSSharingServicePicker`).
    func sections(for target: ContextMenuTarget, context commandContext: CommandContext) -> ContextMenuDynamicSections {
        var sections = context.environment.contextMenuSections?(target, commandContext) ?? ContextMenuDynamicSections()
        let urls = commandContext.itemURLs
        if sections.share == nil, !urls.isEmpty {
            sections.share = { _ in
                let picker = NSSharingServicePicker(items: urls)
                return [.menuItem(picker.standardShareMenuItem)]
            }
        }
        return sections
    }

    /// The commands of the group header menu that act on the clicked group (VIEW-052).
    private func groupCommands(for groupID: String) -> [CommandID: LocalCommand] {
        let tab = self.tab
        let selection = context.selection
        let isCollapsed = { tab.contents.collapsedGroups.contains(groupID) }
        return [
            .groupCollapse: LocalCommand(
                state: { MenuItemState(titleOverride: isCollapsed() ? .variant(.alternate) : .standard) },
                perform: { _ in
                    tab.setGroup(groupID, collapsed: !isCollapsed())
                    return true
                }
            ),
            .groupCollapseAll: LocalCommand(state: { .enabled }, perform: { _ in
                selection.setAllGroups(collapsed: true)
                return true
            }),
            .groupExpandAll: LocalCommand(state: { .enabled }, perform: { _ in
                selection.setAllGroups(collapsed: false)
                return true
            }),
            .groupSelectAll: LocalCommand(state: { .enabled }, perform: { _ in
                selection.selectGroup(groupID)
                return true
            }),
        ]
    }
}

/// A flag that is claimed once (the first of two racing tasks wins).
@MainActor
final class OnceFlag {
    private var isClaimed = false

    /// Claims the flag; `true` only for the first caller.
    func claim() -> Bool {
        guard !isClaimed else { return false }
        isClaimed = true
        return true
    }
}
