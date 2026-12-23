import AppKit
import ExplorerCore
import ExplorerModel
import Foundation

/// What a mouse-down asks the item view to do next.
enum MouseDownPlan: Equatable {
    /// Nothing more (the click was handled).
    case none
    /// A drag beyond the threshold starts a file drag of the selection; a release without a
    /// drag completes the click (``SelectionController/mouseUp(hit:modifiers:clickCount:timestamp:)``).
    case dragCandidate(ItemID)
    /// A drag beyond the threshold starts a rubber band; a release without a drag completes the
    /// click (select the row, or clear the selection on empty space).
    case rubberBandCandidate
}

/// The Windows click and keyboard selection model of every layout (VIEW-180 … VIEW-186,
/// VIEW-092, VIEW-191, A11Y-G041, A11Y-G112), on top of the Model's ``SelectionModel``:
///
/// - click selects one item (anchor and focus move), ⌘-click toggles, ⇧-click extends from the
///   anchor, ⌘⇧-click adds the range; a click on empty space clears the selection (the focus
///   stays); a plain click on an item of a multi-selection selects it alone on release, so the
///   whole selection can be dragged;
/// - double-click opens (⌘-double-click: new tab, ⌥⌘-double-click: new window, ⌥-double-click:
///   Properties or open-and-close per `keyboard.optionDoubleClick`);
/// - a slow second click on the name of the only selected item renames it after the
///   double-click interval (`accessibility.renameByClickingName`, never with Switch Control);
/// - single-click mode (`general.clickItems`): hovering 400 ms selects, a click opens;
/// - arrows, Home/End and PgUp/PgDn move the selection, ⇧ extends, ⌥ moves only the focus.
@MainActor
final class SelectionController {
    private unowned let context: BrowserContext

    /// The last click on an item (slow-click rename, A11Y-G112).
    private var lastClick: (id: ItemID, time: TimeInterval)?
    /// The item that was the only selected item when the current click began.
    private var soleSelectionAtMouseDown: ItemID?
    /// A plain click on an item inside a multi-selection: it becomes the only selected item on
    /// release (unless a drag started).
    private var pendingCollapse: ItemID?
    /// The deferred click of a rubber-band candidate (applied on release without a drag).
    private var pendingBackgroundClick: (hit: ItemHit, modifiers: NSEvent.ModifierFlags)?
    /// The scheduled slow-click rename.
    private var renameWork: Task<Void, Never>?
    /// The scheduled hover selection of single-click mode.
    private var hoverWork: Task<Void, Never>?
    /// The number of opens triggered by clicks (tests).
    private(set) var openCount = 0

    init(context: BrowserContext) {
        self.context = context
    }

    private var tab: TabModel { context.tab }
    private var model: SelectionModel { context.tab.selection }
    private var isSingleClickMode: Bool { context.setting(AppSettings.Keys.generalClickItems) == .singleClick }

    // MARK: Mouse

    /// A primary mouse-down on `hit`.
    func mouseDown(hit: ItemHit, modifiers flags: NSEvent.ModifierFlags, clickCount: Int, timestamp: TimeInterval) -> MouseDownPlan {
        cancelPendingRename()
        cancelHoverSelection()
        context.surface?.showsKeyboardFocus = false
        context.infoTips.hide()
        let modifiers = flags.intersection(.deviceIndependentFlagsMask)
        pendingCollapse = nil
        pendingBackgroundClick = nil
        soleSelectionAtMouseDown = model.count == 1 ? model.selectedIDs.first : nil
        switch hit {
        case .groupHeader(let groupID, let part):
            context.surface?.focusedGroupID = nil
            switch part {
            case .chevron: toggleGroup(groupID, allGroups: modifiers.contains(.option))
            case .label, .background: selectGroup(groupID)
            }
            return .none
        case .background:
            context.surface?.focusedGroupID = nil
            pendingBackgroundClick = (hit, modifiers)
            return .rubberBandCandidate
        case .item(let id, let part):
            context.surface?.focusedGroupID = nil
            if part == .checkBox {
                context.toggleCheckBox(id)
                return .none
            }
            if part == .disclosure {
                // The chevron toggles the folder row and never changes the selection (VIEWS-G230);
                // ⌥ toggles every descendant (VIEWS-G231).
                context.toggleDisclosure(of: id, recursive: modifiers.contains(.option))
                return .none
            }
            if clickCount >= 2 {
                if !isSingleClickMode { open(id, modifiers: modifiers) }
                return .none
            }
            if modifiers == [.command], context.surface?.commandClickOpensInNewTab(id) == true {
                // Home tiles and tag chips: ⌘-click opens a new tab like a middle-click (TAB-028).
                open(id, modifiers: modifiers)
                return .none
            }
            if part == .background {
                pendingBackgroundClick = (hit, modifiers)
                return .rubberBandCandidate
            }
            applyClick(on: id, modifiers: modifiers)
            return .dragCandidate(id)
        }
    }

    /// The mouse was released without a drag.
    func mouseUp(hit: ItemHit, modifiers flags: NSEvent.ModifierFlags, clickCount: Int, timestamp: TimeInterval) {
        let modifiers = flags.intersection(.deviceIndependentFlagsMask)
        if let pending = pendingBackgroundClick {
            pendingBackgroundClick = nil
            switch pending.hit {
            case .item(let id, _):
                applyClick(on: id, modifiers: pending.modifiers)
                completePlainClick(on: id, part: .background, modifiers: modifiers, clickCount: clickCount, timestamp: timestamp)
            default:
                if !pending.modifiers.contains(.command), !pending.modifiers.contains(.shift) { model.selectNone() }
            }
            return
        }
        guard case .item(let id, let part) = hit, clickCount == 1 else { return }
        if let collapse = pendingCollapse, collapse == id {
            pendingCollapse = nil
            model.select(id)
        }
        completePlainClick(on: id, part: part, modifiers: modifiers, clickCount: clickCount, timestamp: timestamp)
    }

    /// A drag started from the pending click: the deferred collapse of the selection is dropped.
    func dragDidStart() {
        pendingCollapse = nil
        pendingBackgroundClick = nil
        cancelPendingRename()
    }

    private func applyClick(on id: ItemID, modifiers: NSEvent.ModifierFlags) {
        if modifiers.contains(.command), modifiers.contains(.shift) {
            extend(to: id, adding: true, cause: .range)
        } else if modifiers.contains(.shift) {
            extend(to: id, cause: .range)
        } else if modifiers.contains(.command) {
            model.toggle(id)
        } else if model.isSelected(id), model.count > 1 {
            // A plain click inside a multi-selection keeps it for a drag and collapses on release.
            pendingCollapse = id
            model.moveFocus(to: id, selects: false)
        } else {
            model.select(id)
        }
    }

    private func completePlainClick(on id: ItemID, part: ItemHitPart, modifiers: NSEvent.ModifierFlags, clickCount: Int, timestamp: TimeInterval) {
        defer { lastClick = (id, timestamp) }
        guard modifiers.isDisjoint(with: [.command, .shift, .option, .control]) else { return }
        if isSingleClickMode {
            open(id, modifiers: modifiers)
            return
        }
        guard part == .name, soleSelectionAtMouseDown == id, model.count == 1, model.isSelected(id) else { return }
        guard let last = lastClick, last.id == id, context.environment.timing.isSlowClick(elapsed: timestamp - last.time) else { return }
        scheduleSlowClickRename(of: id)
    }

    /// Whether a slow click may rename (A11Y-G065, A11Y-G112).
    var allowsSlowClickRename: Bool {
        context.setting(AppSettings.Keys.accessibilityRenameByClickingName) && context.environment.accessibility.allowsSlowClickRename
            && tab.capabilities.canRenameItems
    }

    private func scheduleSlowClickRename(of id: ItemID) {
        guard allowsSlowClickRename else { return }
        let delay = context.environment.timing.doubleClickInterval()
        renameWork = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, self.model.count == 1, self.model.isSelected(id) else { return }
            self.renameWork = nil
            self.tab.rename.begin(item: id)
        }
    }

    /// Whether a slow-click rename is scheduled.
    var hasPendingRename: Bool { renameWork != nil }

    /// Cancels a scheduled slow-click rename (another click, a key, a drag).
    func cancelPendingRename() {
        renameWork?.cancel()
        renameWork = nil
    }

    // MARK: Opening

    /// Opens an item by double-click (or single click in single-click mode) with the modifier
    /// gestures of Appendix A §3.5.
    func open(_ id: ItemID, modifiers: NSEvent.ModifierFlags) {
        guard let item = context.item(withID: id) else { return }
        openCount += 1
        let commandModifiers = CommandModifiers(modifiers)
        if modifiers.contains(.option), modifiers.contains(.command) {
            let intent = context.app.openIntents.intent(for: item, gesture: .optionCommandDoubleClick, modifiers: commandModifiers)
            Task { await self.context.app.openIntents.perform(intent, in: self.tab, item: item) }
            return
        }
        if modifiers.contains(.command) {
            let intent = context.app.openIntents.intent(for: item, gesture: .commandClick, modifiers: commandModifiers)
            Task { await self.context.app.openIntents.perform(intent, in: self.tab, item: item) }
            return
        }
        if modifiers.contains(.option) {
            let command: CommandID = context.setting(AppSettings.Keys.keyboardOptionDoubleClick) == .properties ? .fileProperties : .fileOpenAndCloseWindow
            context.send(command, surface: .programmatic, modifiers: commandModifiers)
            return
        }
        let items = model.isSelected(id) ? model.normalizedItems : [item]
        context.send(.fileOpen, surface: .programmatic, modifiers: commandModifiers) { [weak self] in
            guard let self else { return }
            await self.context.app.openIntents.open(items, gesture: .primary, surface: .itemList, in: self.tab)
        }
    }

    /// A middle-click on an item (TAB-028): folders open in a new tab, files are ignored.
    func middleClick(_ id: ItemID, modifiers: NSEvent.ModifierFlags) {
        guard let item = context.item(withID: id) else { return }
        let intent = context.app.openIntents.intent(for: item, gesture: .middleClick, modifiers: CommandModifiers(modifiers))
        guard intent != .ignore else { return }
        Task { await self.context.app.openIntents.perform(intent, in: self.tab, item: item) }
    }

    // MARK: Single-click hover (VIEW-092)

    /// The pointer rests on an item; in single-click mode it is selected after 400 ms.
    func pointerEntered(_ id: ItemID?, modifiers: NSEvent.ModifierFlags) {
        cancelHoverSelection()
        guard isSingleClickMode, let id else { return }
        let flags = modifiers.intersection(.deviceIndependentFlagsMask)
        hoverWork = Task { [weak self] in
            try? await Task.sleep(for: .seconds(InteractionTiming.hoverSelectionDelay))
            guard !Task.isCancelled, let self else { return }
            self.hoverWork = nil
            self.hoverSelect(id, modifiers: flags)
        }
    }

    /// Hover selection of single-click mode: ⌘ adds, ⇧ extends from the anchor.
    func hoverSelect(_ id: ItemID, modifiers: NSEvent.ModifierFlags) {
        guard model.isSelected(id) == false || modifiers.contains(.shift) else { return }
        if modifiers.contains(.shift) {
            extend(to: id, cause: .range)
        } else if modifiers.contains(.command) {
            if !model.isSelected(id) { model.toggle(id) }
        } else {
            model.select(id)
        }
    }

    /// Cancels a pending hover selection (scrolling, drags, the pointer left).
    func cancelHoverSelection() {
        hoverWork?.cancel()
        hoverWork = nil
    }

    // MARK: Groups

    /// Selects every item of a group (click on a header label, Space/↩ on a focused header); the
    /// sections of a special page react their own way (Home toggles, PANE-040).
    func selectGroup(_ groupID: String) {
        if let sections = context.surface?.ownSections {
            sections.activate(groupID)
            return
        }
        model.selectAll(inGroup: groupID)
    }

    /// Whether a group (or a section of a special page) is collapsed.
    func isGroupCollapsed(_ groupID: String) -> Bool {
        if let sections = context.surface?.ownSections { return sections.isCollapsed(groupID) }
        return tab.contents.collapsedGroups.contains(groupID)
    }

    /// Collapses or expands one group (or a section of a special page).
    func setGroup(_ groupID: String, collapsed: Bool) {
        if let sections = context.surface?.ownSections {
            sections.setCollapsed(collapsed, section: groupID)
            return
        }
        tab.setGroup(groupID, collapsed: collapsed)
    }

    /// Collapses or expands a group; with `allGroups` every group follows (⌥-click, VIEW-052).
    func toggleGroup(_ groupID: String, allGroups: Bool) {
        let collapsed = isGroupCollapsed(groupID)
        if allGroups {
            setAllGroups(collapsed: !collapsed)
        } else {
            setGroup(groupID, collapsed: !collapsed)
        }
    }

    /// Collapses or expands every group (⌃⌘← / ⌃⌘→, VIEW-052).
    func setAllGroups(collapsed: Bool) {
        if let sections = context.surface?.ownSections {
            sections.setAllCollapsed(collapsed)
            context.announce(NavigationAnnouncements.allGroupsText(collapsed: collapsed))
            return
        }
        let ids = tab.contents.snapshot.groups.map(\.id)
        guard !ids.isEmpty else { return }
        tab.updateView { settings in
            if collapsed { settings.collapsedGroups.formUnion(ids) } else { settings.collapsedGroups.subtract(ids) }
        }
        context.announce(NavigationAnnouncements.allGroupsText(collapsed: collapsed))
    }

    // MARK: Keyboard

    /// A keyboard move (VIEW-184 … VIEW-186): the focus and selection move to the reached stop; ⇧
    /// extends from the anchor, `focusOnly` (⌥) moves only the focus ring.
    @discardableResult
    func move(_ move: ItemMove, extending: Bool, focusOnly: Bool) -> Bool {
        guard let surface = context.surface else { return false }
        cancelPendingRename()
        surface.showsKeyboardFocus = true
        let current: ItemStop? = surface.focusedGroupID.map(ItemStop.groupHeader) ?? model.focusedID.map(ItemStop.item)
        guard let target = surface.stop(from: current, move: move) else {
            surface.selectionDidChange()
            return false
        }
        switch target {
        case .groupHeader(let groupID):
            surface.focusedGroupID = groupID
            surface.selectionDidChange()
        case .item(let id):
            surface.focusedGroupID = nil
            if focusOnly {
                model.moveFocus(to: id, selects: false)
            } else if extending {
                extend(to: id, cause: .keyboardRange)
            } else {
                model.moveFocus(to: id, selects: true)
            }
            surface.selectionDidChange()
        }
        surface.scroll(toVisible: target, position: .minimal)
        return true
    }

    /// ⌥Space (Finder preset ⇧Space): toggles the focused item (VIEW-186); in the list of
    /// duplicates, the mark of the focused file (DEV-209).
    func toggleFocused() {
        context.surface?.showsKeyboardFocus = true
        if context.storagePage.duplicates != nil {
            if let focused = model.focusedID { context.storagePage.toggleMark(focused) }
            return
        }
        model.toggleFocused()
    }

    // MARK: Ranges

    /// ⇧-click / ⇧-arrow: the range from the anchor to `id` in display order. Surfaces with their
    /// own order (Home sections, This Mac's provider order) compute it here; the others use the
    /// Model's snapshot order.
    func extend(to id: ItemID, adding: Bool = false, cause: SelectionChangeCause) {
        guard let order = context.surface?.displayOrder else {
            model.extend(to: id, adding: adding, cause: cause)
            return
        }
        guard let ids = Self.range(in: order, from: model.anchorID ?? model.focusedID ?? id, to: id) else { return }
        let selected = adding ? model.selectedIDs.union(ids) : Set(ids)
        model.setSelection(selected, focus: id, anchor: model.anchorID ?? model.focusedID ?? id, cause: cause)
    }

    /// The items from `anchor` to `target` in `order` (both included); `nil` when `target` is not
    /// shown. An anchor that is not shown any more starts the range at the target.
    static func range(in order: [ItemID], from anchor: ItemID, to target: ItemID) -> [ItemID]? {
        guard let end = order.firstIndex(of: target) else { return nil }
        let start = order.firstIndex(of: anchor) ?? end
        return Array(order[min(start, end)...max(start, end)])
    }
}
