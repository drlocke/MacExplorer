import AppKit
import ExplorerCommands
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// Builds MacExplorer's menu bar from Core's `MenuLayout.menuBar` (Appendix A §4; CMD-500 …
/// CMD-508, CMD-377, MENUS-G1, MENUS-G4, MENUS-G6, MENUS-G10) and keeps it current.
///
/// - Every item is a command of the catalog; titles, SF Symbols, enabled states and check marks
///   come from the ``ExplorerModel/CommandDispatcher`` (validated by ``MenuCommandTarget``).
/// - The layout is resolved for the active key binding preset (`MenuLayout.resolved(_:for:)`);
///   items with a condition are hidden while the condition is false; separators collapse.
/// - Key equivalents come from the ``ExplorerModel/KeyBindingRegistry``: the menu binding of a
///   command, ⌥ alternates with the base key plus ⌥, hidden items for the further `[H]` bindings
///   (MENUS-G4: `=` alternates opt out of automatic key-equivalent localization, everything else
///   keeps AppKit's localization, MENUS-G1). Responder-level keys (⌦, Space, ↩) are shown only
///   while their menu is open (D-21).
/// - The clipboard, undo and select-all items are nil-targeted standard actions (MENUS-G10).
/// - Dynamic lists are filled when their menu opens (and prefetched when the parent menu
///   opens); the Services submenu, the Window menu and the Help menu are the system's
///   `servicesMenu`, `windowsMenu` and `helpMenu`, so macOS adds the services, the tiling items,
///   the window list and the Help search field.
/// - The Debug menu is hidden until the Help menu is opened with ⌥ or `--debug-menu` was passed.
/// - The menu bar is rebuilt when the preset, the bindings or the Trash state of the key window
///   change (deferred while a menu is open).
@MainActor // explicit: the isolated deinit needs it in optimized (whole-module) builds
final class MainMenuBuilder: NSObject, NSMenuDelegate {
    /// The app model.
    let app: AppModel
    /// The target of every command item.
    let target: MenuCommandTarget
    /// The dynamic lists.
    let dynamic: DynamicMenuProvider

    /// The menu bar built last.
    private(set) var mainMenu = NSMenu(title: "")
    /// The menus of the menu bar by identity.
    private(set) var menus: [MenuLayout.MenuID: NSMenu] = [:]
    /// The menu-bar item of the Debug menu.
    private(set) var debugMenuItem: NSMenuItem?
    /// The preset the menu bar was built for.
    private(set) var preset: KeyBindingPreset
    /// Whether the key window showed the Trash when the key equivalents were applied.
    private(set) var builtInTrash = false
    /// The number of rebuilds (tests).
    private(set) var buildCount = 0

    /// Whether the Debug menu is visible (plan §4.7).
    var showsDebugMenu: Bool {
        didSet { debugMenuItem?.isHidden = !showsDebugMenu }
    }

    /// Whether the menu bar is installed as `NSApp.mainMenu` after a rebuild.
    private var isInstalled = false
    private var segments: [ObjectIdentifier: [Segment]] = [:]
    private var dynamicCache: [DynamicKey: [DynamicMenuContent]] = [:]
    private var responderShortcuts: [(item: NSMenuItem, shortcut: KeyShortcut, isAlternate: Bool)] = []
    private var tracker: ObservationTracker?
    /// The commands that appear as plain items outside every conditional submenu of the menu
    /// bar being built (their key equivalents stay on those items).
    private var unconditionalCommands: Set<CommandID> = []
    /// How many conditional submenus enclose the items being built.
    private var conditionalDepth = 0
    private var pendingRebuild = false
    private var fillGeneration: [ObjectIdentifier: Int] = [:]

    /// One part of a menu: a fixed item or the place of a dynamic list.
    private enum Segment {
        case item(NSMenuItem)
        case dynamic(MenuLayout.DynamicSource, parent: CommandID)
    }

    private struct DynamicKey: Hashable {
        var source: MenuLayout.DynamicSource
        var parent: CommandID
    }

    /// The system Services submenu (`NSApp.servicesMenu`), shared by every build.
    static let servicesMenu = NSMenu(title: "")

    /// The sources whose entries do not depend on the selection (cached between openings).
    static let contextFreeSources: Set<MenuLayout.DynamicSource> = [.pinnedFolders, .frequentFolders, .recentFolders, .cloudProviders, .tags, .recentSearches]

    /// A builder for `app`'s commands.
    init(app: AppModel, target: MenuCommandTarget, dynamic: DynamicMenuProvider, showsDebugMenu: Bool) {
        self.app = app
        self.target = target
        self.dynamic = dynamic
        self.showsDebugMenu = showsDebugMenu
        preset = app.settings[AppSettings.Keys.keyboardPreset]
        super.init()
    }

    isolated deinit {
        tracker?.invalidate()
    }

    // MARK: Installing

    /// Builds the menu bar and makes it the application's main menu; afterwards the builder
    /// follows the preset, the bindings and the Trash state.
    func install(in application: NSApplication = .shared) {
        isInstalled = true
        build()
        attach(to: application)
        tracker?.invalidate()
        tracker = ObservationTracker.track { [weak self] in self?.bindingsChanged() }
    }

    /// Stops following the model (tests restore their previous menu bar).
    func uninstall() {
        tracker?.invalidate()
        tracker = nil
        isInstalled = false
    }

    private func attach(to application: NSApplication) {
        application.mainMenu = mainMenu
        if let services = menus[.app]?.items.first(where: { ($0.representedObject as? MenuItemCommand)?.command == .appServices })?.submenu {
            application.servicesMenu = services
        }
        application.windowsMenu = menus[.window]
        application.helpMenu = menus[.help]
    }

    /// Observes what the key equivalents depend on and rebuilds when it changes.
    private func bindingsChanged() {
        let revision = app.keyBindings.revision
        let newPreset = app.settings[AppSettings.Keys.keyboardPreset]
        let inTrash = isKeyWindowInTrash
        _ = revision
        guard newPreset != preset || inTrash != builtInTrash || revision != builtRevision else { return }
        scheduleRebuild()
    }

    private var builtRevision = -1

    private var isKeyWindowInTrash: Bool {
        if case .trash? = app.targetWindowModel?.activeTab?.location { return true }
        return false
    }

    /// Rebuilds now, or after the open menu closes.
    func scheduleRebuild() {
        guard target.openMenuCount == 0 else {
            pendingRebuild = true
            return
        }
        pendingRebuild = false
        build()
        if isInstalled { attach(to: .shared) }
    }

    // MARK: Building

    /// Builds the menu bar for the current preset and bindings.
    @discardableResult
    func build() -> NSMenu {
        buildCount += 1
        preset = app.settings[AppSettings.Keys.keyboardPreset]
        builtInTrash = isKeyWindowInTrash
        builtRevision = app.keyBindings.revision
        segments.removeAll()
        responderShortcuts.removeAll()
        menus.removeAll()
        unconditionalCommands = Self.unconditionalCommands(in: MenuLayout.menuBar.flatMap { MenuLayout.resolved($0.elements, for: preset) })
        conditionalDepth = 0
        let bar = NSMenu(title: "")
        for layoutMenu in MenuLayout.menuBar {
            let menu = makeMenu(title: layoutMenu.title, elements: MenuLayout.resolved(layoutMenu.elements, for: preset), parent: nil)
            menu.identifier = NSUserInterfaceItemIdentifier("menu.\(layoutMenu.id.rawValue)")
            let item = NSMenuItem(title: layoutMenu.title, action: nil, keyEquivalent: "")
            item.submenu = menu
            item.identifier = NSUserInterfaceItemIdentifier("menubar.\(layoutMenu.id.rawValue)")
            if layoutMenu.isHiddenByDefault {
                item.isHidden = !showsDebugMenu
                debugMenuItem = item
            }
            bar.addItem(item)
            menus[layoutMenu.id] = menu
        }
        mainMenu = bar
        return bar
    }

    private func makeMenu(title: String, elements: [MenuLayout.Element], parent: CommandID?) -> NSMenu {
        let menu = NSMenu(title: title)
        menu.delegate = self
        var list: [Segment] = []
        for element in elements {
            switch element {
            case .separator:
                list.append(.item(.separator()))
            case .dynamic(let source):
                if let parent, source != .systemServices, source != .windowList, source != .continuityCamera {
                    list.append(.dynamic(source, parent: parent))
                }
            case .system:
                break
            case .item(let item):
                list.append(contentsOf: segments(for: item))
            }
        }
        segments[ObjectIdentifier(menu)] = list
        rebuild(menu, contents: [:])
        return menu
    }

    private func segments(for item: MenuLayout.Item) -> [Segment] {
        switch item.presentation {
        case .inline:
            return item.children.compactMap { child -> Segment? in
                if case .dynamic(let source) = child, source != .windowList { return .dynamic(source, parent: item.command) }
                return nil
            }
        case .palette:
            let container = commandItem(item.command, layoutTitle: item.title, condition: item.condition, role: .base)
            container.action = #selector(MenuCommandTarget.performCommand(_:))
            let palette = NSMenu(title: container.title)
            palette.presentationStyle = .palette
            palette.delegate = self
            for case .item(let child) in item.children {
                palette.addItem(commandItem(child.command, layoutTitle: child.title, condition: child.condition, role: .base))
            }
            segments[ObjectIdentifier(palette)] = palette.items.map { .item($0) }
            container.submenu = palette
            return [.item(container)]
        case .submenu:
            let base = commandItem(item.command, layoutTitle: item.title, condition: item.condition, role: .base)
            if item.command == .appServices {
                // AppKit keeps the first Services menu it is given; every build reuses it.
                let services = Self.servicesMenu
                services.supermenu?.items.first { $0.submenu === services }?.submenu = nil
                services.title = base.title
                base.submenu = services
                return [.item(base)]
            }
            if item.condition != nil { conditionalDepth += 1 }
            base.submenu = makeMenu(title: base.title, elements: item.children, parent: item.command)
            if item.condition != nil { conditionalDepth -= 1 }
            if item.command == .imageImportFromDevice { base.identifier = NSMenuItem.importFromDeviceIdentifier }
            var result: [Segment] = [.item(base)]
            if let alternate = item.alternate {
                let alternateItem = commandItem(alternate.command, layoutTitle: nil, condition: alternate.condition, role: .alternate)
                alternateItem.submenu = makeMenu(title: alternateItem.title, elements: item.children, parent: alternate.command)
                alternateItem.keyEquivalentModifierMask = .option
                alternateItem.isAlternate = true
                result.append(.item(alternateItem))
            }
            return result
        case .plain:
            let base = commandItem(item.command, layoutTitle: item.title, condition: item.condition, role: .base)
            // A command that also has an unconditional item (View ▸ Slide Show) keeps its key
            // equivalent there: AppKit matches key equivalents inside hidden submenus too and
            // stops at the first match, so the copy in a contextual submenu (File ▸ Media ▸ Slide
            // Show, hidden and disabled while no media is selected) would swallow the chord.
            let isUnconditional = conditionalDepth == 0 && item.condition == nil
            let ownsKeyEquivalent = isUnconditional || !unconditionalCommands.contains(CommandCatalog.canonicalID(for: item.command))
            if ownsKeyEquivalent { applyKeyEquivalent(to: base, command: item.command) }
            var result: [Segment] = [.item(base)]
            let hidden = ownsKeyEquivalent ? hiddenAlternates(of: item.command, like: base).map { Segment.item($0) } : []
            if let alternate = item.alternate {
                let alternateItem = commandItem(alternate.command, layoutTitle: nil, condition: alternate.condition, role: .alternate)
                if alternate.suppressesKeyEquivalents {
                    base.keyEquivalent = ""
                    base.keyEquivalentModifierMask = []
                    responderShortcuts.removeAll { $0.item === base }
                    alternateItem.keyEquivalentModifierMask = .option
                } else {
                    alternateItem.keyEquivalent = base.keyEquivalent
                    alternateItem.keyEquivalentModifierMask = base.keyEquivalent.isEmpty ? .option : base.keyEquivalentModifierMask.union(.option)
                    alternateItem.allowsAutomaticKeyEquivalentLocalization = base.allowsAutomaticKeyEquivalentLocalization
                    if let pending = responderShortcuts.first(where: { $0.item === base }) {
                        responderShortcuts.append((alternateItem, pending.shortcut, true))
                    }
                }
                alternateItem.isAlternate = true
                result.append(.item(alternateItem))
            }
            // Hidden `[H]` items follow the ⌥ alternate, which must directly follow its base.
            return result + hidden
        }
    }

    /// The commands of plain items that no conditional submenu encloses (their key equivalents
    /// are not repeated inside contextual submenus).
    static func unconditionalCommands(in elements: [MenuLayout.Element]) -> Set<CommandID> {
        var result: Set<CommandID> = []
        func visit(_ elements: [MenuLayout.Element]) {
            for case .item(let item) in elements {
                switch item.presentation {
                case .plain: if item.condition == nil { result.insert(CommandCatalog.canonicalID(for: item.command)) }
                case .submenu, .inline, .palette: if item.condition == nil { visit(item.children) }
                }
            }
        }
        visit(elements)
        return result
    }

    /// A command item: the standard selector with a nil target for the text and file clipboard
    /// (MENUS-G10), the standard selector with the command target for the Mac standard items
    /// (CMD-377), else the generic action.
    private func commandItem(_ command: CommandID, layoutTitle: CommandDescriptor.TitleSelection?, condition: MenuLayout.Condition?,
                             role: MenuItemCommand.Role) -> NSMenuItem {
        let id = CommandCatalog.canonicalID(for: command)
        let descriptor = CommandCatalog.descriptor(for: id)
        let title = descriptor?.title(for: layoutTitle ?? .standard) ?? id.rawValue
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        // Without a key equivalent the mask must be empty, or ⌥ alternates would need ⌘⌥.
        item.keyEquivalentModifierMask = []
        if let selector = StandardEditActions.selector(for: id) {
            item.action = selector
            item.target = nil
        } else if let selector = MenuCommandTarget.standardSelector(for: id) {
            item.action = selector
            item.target = target
        } else {
            item.action = #selector(MenuCommandTarget.performCommand(_:))
            item.target = target
        }
        item.representedObject = MenuItemCommand(command: id, layoutTitle: layoutTitle, role: role, condition: condition)
        item.identifier = NSUserInterfaceItemIdentifier(role == .hiddenAlternate ? "menu.hidden.\(id.rawValue)" : "menu.\(id.rawValue)")
        if role != .hiddenAlternate, let name = descriptor?.symbolName, !name.isEmpty {
            item.image = SymbolCatalog.image(SymbolCatalog.symbolName(for: id), accessibilityDescription: nil)
        }
        return item
    }

    /// Sets the menu key equivalent of a command, or remembers its responder-level key for D-21.
    private func applyKeyEquivalent(to item: NSMenuItem, command: CommandID) {
        let registry = app.keyBindings
        if let shortcut = registry.menuKeyEquivalent(for: command, inTrash: builtInTrash) {
            Self.apply(shortcut, to: item)
        } else if let displayed = registry.displayedShortcut(for: command, inTrash: builtInTrash), displayed.kind == .responder {
            responderShortcuts.append((item, displayed, false))
        }
    }

    /// Sets a shortcut as an item's key equivalent. A letter with ⇧ is written as the capital
    /// letter: AppKit matches a lowercase key equivalent with ⇧ in its mask against the unshifted
    /// chord too, so ⇧⌘L (Go ▸ Library) would take ⌘L (Edit Address) and ⇧⌘K (Network) ⌘K
    /// (Connect to Server) whenever it comes first in the menu bar.
    static func apply(_ shortcut: KeyShortcut, to item: NSMenuItem) {
        KeyEquivalentFormatter.apply(shortcut, to: item)
        normalizeShiftedLetter(item)
    }

    /// Writes a lowercase letter key equivalent with ⇧ in the mask as its capital.
    static func normalizeShiftedLetter(_ item: NSMenuItem) {
        let key = item.keyEquivalent
        guard item.keyEquivalentModifierMask.contains(.shift), key.count == 1, let character = key.first, character.isLetter, character.isLowercase else { return }
        item.keyEquivalent = key.uppercased()
    }

    /// The hidden items of the further menu bindings of a command (`[H]`, MENUS-G4).
    private func hiddenAlternates(of command: CommandID, like base: NSMenuItem) -> [NSMenuItem] {
        app.keyBindings.hiddenMenuAlternates(for: command, inTrash: builtInTrash).map { shortcut in
            let item = commandItem(command, layoutTitle: (base.representedObject as? MenuItemCommand)?.layoutTitle, condition: nil, role: .hiddenAlternate)
            Self.apply(shortcut, to: item)
            item.isHidden = true
            item.allowsKeyEquivalentWhenHidden = true
            return item
        }
    }

    // MARK: Rebuilding a menu

    /// Puts the fixed items and the given dynamic contents into a menu, merging template entries
    /// alphabetically with their fixed neighbours (Windows ShellNew order, ``mergedOrder(of:)``).
    private func rebuild(_ menu: NSMenu, contents: [DynamicKey: [DynamicMenuContent]]) {
        guard let list = segments[ObjectIdentifier(menu)] else { return }
        var items: [NSMenuItem] = []
        var mergeStart: Int?
        for segment in list {
            switch segment {
            case .item(let item):
                if item.isSeparatorItem { mergeStart = nil }
                items.append(item)
            case .dynamic(let source, let parent):
                let produced = (contents[DynamicKey(source: source, parent: parent)] ?? []).flatMap { dynamic.makeItems(for: $0, target: target) }
                if source.mergesWithSiblings {
                    let start = mergeStart ?? (items.lastIndex(where: \.isSeparatorItem).map { $0 + 1 } ?? 0)
                    let group = Array(items[start...]) + produced
                    items.removeSubrange(start...)
                    items.append(contentsOf: Self.mergedOrder(of: group))
                    mergeStart = start
                } else {
                    items.append(contentsOf: produced)
                }
            }
        }
        menu.removeAllItems()
        for item in items {
            item.menu?.removeItem(item)
            menu.addItem(item)
        }
    }

    /// The fixed items of a merging group (Bitmap Image, Compressed (zipped) Folder, Rich Text
    /// Document, Text Document) followed by the source's entries, in Core's merged order
    /// (`MenuLayout.merged`, OPS-096): one list by title, compared case- and
    /// diacritic-insensitively with numbers by value in the UI language — the order of the
    /// context menu's and the command bar's New ▸ too. Equal titles keep the fixed item first.
    static func mergedOrder(of group: [NSMenuItem]) -> [NSMenuItem] {
        MenuLayout.merged(fixed: [], dynamic: group, title: { $0.title }).compactMap { entry in
            if case .dynamic(let item) = entry { item } else { nil }
        }
    }

    /// Fills the dynamic lists of a menu: cached entries at once, fresh ones when computed.
    private func fillDynamicLists(of menu: NSMenu) {
        guard let list = segments[ObjectIdentifier(menu)] else { return }
        let keys = list.compactMap { segment -> DynamicKey? in
            if case .dynamic(let source, let parent) = segment { return DynamicKey(source: source, parent: parent) }
            return nil
        }
        guard !keys.isEmpty, let context = target.context() else { return }
        var cached: [DynamicKey: [DynamicMenuContent]] = [:]
        for key in keys where Self.contextFreeSources.contains(key.source) { cached[key] = dynamicCache[key] }
        rebuild(menu, contents: cached)
        let identifier = ObjectIdentifier(menu)
        let generation = (fillGeneration[identifier] ?? 0) + 1
        fillGeneration[identifier] = generation
        let provider = dynamic
        Task { [weak self, weak menu] in
            var fresh: [DynamicKey: [DynamicMenuContent]] = [:]
            for key in keys {
                fresh[key] = await provider.contents(for: key.source, parent: key.parent, context: context)
            }
            guard let self, let menu, self.fillGeneration[identifier] == generation else { return }
            for (key, value) in fresh where Self.contextFreeSources.contains(key.source) { self.dynamicCache[key] = value }
            self.rebuild(menu, contents: fresh)
            self.showEmptyPlaceholderIfNeeded(in: menu)
            self.updateStates(of: menu)
        }
    }

    /// A menu that only consists of an empty dynamic list shows one disabled "No Items".
    private func showEmptyPlaceholderIfNeeded(in menu: NSMenu) {
        guard !menu.items.contains(where: { !$0.isHidden && !$0.isSeparatorItem }) else { return }
        let empty = NSMenuItem(title: loc("menu.empty"), action: nil, keyEquivalent: "")
        empty.isEnabled = false
        empty.identifier = NSUserInterfaceItemIdentifier("menu.empty")
        menu.addItem(empty)
    }

    // MARK: States

    /// Updates conditions, hidden states and the Tags row, and collapses separators (the
    /// enabled states, check marks and titles come from validation).
    private func updateStates(of menu: NSMenu) {
        guard let context = target.context() else { return }
        let menuContext = context.menuContext
        for item in menu.items {
            guard let command = item.representedObject as? MenuItemCommand, command.role != .dynamic else { continue }
            if command.role == .hiddenAlternate {
                item.isHidden = true
                continue
            }
            let state = app.dispatcher.state(of: command.command, in: context)
            item.isHidden = !menuContext.evaluate(command.condition) || state.isHidden
            if item.target == nil {
                // The responder chain validates the standard items; start from the plain title.
                target.apply(state, of: command, to: item, context: context)
            }
        }
        if menu.presentationStyle == .palette { updateTagRow(menu) }
        collapseSeparators(in: menu)
    }

    /// The favourite tags' names and colours in the Tags row.
    private func updateTagRow(_ menu: NSMenu) {
        let favorites = app.stores.tags.favorites
        for (index, item) in menu.items.enumerated() {
            let entry = favorites.indices.contains(index) ? favorites[index] : nil
            item.isHidden = entry == nil
            guard let entry else { continue }
            item.setVisibleImage(TagSwatchImage.image(for: entry.color, differentiatesWithoutColor: dynamic.differentiatesWithoutColor()))
            item.toolTip = entry.name
            if item.title.isEmpty || item.title == CommandCatalog.title(of: (item.representedObject as? MenuItemCommand)?.command ?? .fileTags) {
                item.title = entry.name
            }
        }
    }

    /// Hides separators at the start, at the end and after another visible separator.
    private func collapseSeparators(in menu: NSMenu) {
        var previousVisibleIsSeparator = true
        var lastVisibleSeparator: NSMenuItem?
        for item in menu.items {
            if item.isSeparatorItem {
                item.isHidden = previousVisibleIsSeparator
                if !item.isHidden {
                    previousVisibleIsSeparator = true
                    lastVisibleSeparator = item
                }
            } else if !item.isHidden && !item.isAlternate {
                previousVisibleIsSeparator = false
                lastVisibleSeparator = nil
            }
        }
        lastVisibleSeparator?.isHidden = true
    }

    // MARK: NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        updateStates(of: menu)
    }

    func menuWillOpen(_ menu: NSMenu) {
        target.menuDidBeginTracking()
        if menu === menus[.help], NSEvent.modifierFlags.contains(.option) { showsDebugMenu = true }
        fillDynamicLists(of: menu)
        updateStates(of: menu)
        setResponderShortcuts(in: menu, shown: true)
        for item in menu.items {
            guard let submenu = item.submenu, !item.isHidden, hasDynamicLists(submenu) else { continue }
            prefetch(submenu)
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        setResponderShortcuts(in: menu, shown: false)
        target.menuDidEndTracking()
        if pendingRebuild, target.openMenuCount == 0 {
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.scheduleRebuild() }
            }
        }
    }

    /// D-21: the responder-level keys (⌦, Space, ↩) are key equivalents only while the menu is open.
    private func setResponderShortcuts(in menu: NSMenu, shown: Bool) {
        for entry in responderShortcuts where entry.item.menu === menu {
            if shown {
                Self.apply(entry.shortcut, to: entry.item)
                if entry.isAlternate { entry.item.keyEquivalentModifierMask.insert(.option) }
            } else {
                entry.item.keyEquivalent = ""
                entry.item.keyEquivalentModifierMask = entry.isAlternate ? .option : []
            }
        }
    }

    private func hasDynamicLists(_ menu: NSMenu) -> Bool {
        segments[ObjectIdentifier(menu)]?.contains { if case .dynamic = $0 { true } else { false } } ?? false
    }

    /// Computes the lists of a submenu before it opens (the entries then appear at once).
    private func prefetch(_ menu: NSMenu) {
        guard let list = segments[ObjectIdentifier(menu)], let context = target.context() else { return }
        let keys = list.compactMap { segment -> DynamicKey? in
            if case .dynamic(let source, let parent) = segment, Self.contextFreeSources.contains(source) { return DynamicKey(source: source, parent: parent) }
            return nil
        }
        guard !keys.isEmpty else { return }
        let provider = dynamic
        Task { [weak self] in
            for key in keys {
                let contents = await provider.contents(for: key.source, parent: key.parent, context: context)
                self?.dynamicCache[key] = contents
            }
        }
    }

    // MARK: Lookup (tests, diagnostics)

    /// Every item of the menu bar, depth first (submenus included).
    var allItems: [NSMenuItem] {
        var result: [NSMenuItem] = []
        func walk(_ menu: NSMenu) {
            for item in menu.items {
                result.append(item)
                if let submenu = item.submenu { walk(submenu) }
            }
        }
        walk(mainMenu)
        return result
    }

    /// The items of a command (base, alternates and hidden alternates).
    func items(for command: CommandID) -> [NSMenuItem] {
        let id = CommandCatalog.canonicalID(for: command)
        return allItems.filter { ($0.representedObject as? MenuItemCommand)?.command == id && ($0.representedObject as? MenuItemCommand)?.role != .dynamic }
    }

    /// Prepares a menu as if it opened and closed (tests, snapshots of menus).
    func simulateOpening(_ menu: NSMenu) {
        menuWillOpen(menu)
        menu.update()
    }
}
