import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

// MARK: - Dynamic entries

/// One entry of a dynamic section of a chrome pull-down menu (New ▸ templates, the Sort ▾
/// columns, the Filter ▾ kinds, the Gallery collections …). The app adapts ExplorerCommands'
/// `DynamicCommandMenus` entries to it field by field.
public nonisolated struct ChromeMenuEntry: Hashable, Sendable {
    /// What the entry is.
    public enum Kind: String, Hashable, Sendable {
        /// A command item.
        case item
        /// A separator.
        case separator
        /// A section header.
        case header
    }

    /// What the entry is.
    public var kind: Kind
    /// The command the entry performs; `nil` performs the section's parent command.
    public var command: CommandID?
    /// The title.
    public var title: String
    /// The payload handed to the command.
    public var payload: CommandPayload?
    /// The check mark.
    public var check: CommandCheckState
    /// Whether the entry can be chosen.
    public var isEnabled: Bool
    /// Bold title.
    public var isDefault: Bool
    /// The tooltip.
    public var toolTip: String?
    /// An SF Symbol.
    public var symbolName: String?
    /// A tag colour dot.
    public var tagColor: TagColor?

    /// A command entry.
    public init(command: CommandID?, title: String, payload: CommandPayload? = nil, check: CommandCheckState = .off, isEnabled: Bool = true,
                isDefault: Bool = false, toolTip: String? = nil, symbolName: String? = nil, tagColor: TagColor? = nil) {
        kind = .item
        self.command = command
        self.title = title
        self.payload = payload
        self.check = check
        self.isEnabled = isEnabled
        self.isDefault = isDefault
        self.toolTip = toolTip
        self.symbolName = symbolName
        self.tagColor = tagColor
    }

    private init(kind: Kind, title: String) {
        self.kind = kind
        command = nil
        self.title = title
        payload = nil
        check = .off
        isEnabled = false
        isDefault = false
        toolTip = nil
        symbolName = nil
        tagColor = nil
    }

    /// A separator.
    public static let separator = ChromeMenuEntry(kind: .separator, title: "")
    /// A section header.
    public static func header(_ title: String) -> ChromeMenuEntry { ChromeMenuEntry(kind: .header, title: title) }
}

/// Supplies the entries of a dynamic section of a chrome pull-down menu when the menu is about
/// to open: `(source, parent command, context)`. ExplorerCommands' `DynamicCommandMenus` is the
/// production implementation (installed by the app); sections without entries are left out.
public typealias ChromeMenuEntryProvider = @MainActor (MenuLayout.DynamicSource, CommandID, CommandContext) async -> [ChromeMenuEntry]

// MARK: - Menus from layout elements

/// A pull-down menu built from Core layout elements that keeps its builder (the target of its
/// items) alive while the menu exists.
nonisolated final class CommandMenu: NSMenu {
    /// The builder whose items the menu holds (`nil` only for archived menus).
    let builder: CommandMenuBuilder?

    @MainActor
    init(title: String, builder: CommandMenuBuilder) {
        self.builder = builder
        super.init(title: title)
        autoenablesItems = false
    }

    required init(coder: NSCoder) {
        builder = nil
        super.init(coder: coder)
    }
}

/// What a built menu item performs.
@MainActor
final class CommandMenuAction: NSObject {
    let command: CommandID
    let payload: CommandPayload?

    init(command: CommandID, payload: CommandPayload?) {
        self.command = command
        self.payload = payload
    }
}

/// Builds `NSMenu`s from Core's declarative menu elements for the command bar's ▾ buttons and
/// See more (…) (CMD-001, CMD-012): titles, check marks and enablement come from the Model's
/// `CommandState` (the same as the menu bar), key equivalents from the effective bindings,
/// images from `SymbolCatalog`; items with a false condition are dropped, submenus become
/// submenus, inline lists expand in place and dynamic sections are filled from entries loaded
/// before the menu opens.
@MainActor
final class CommandMenuBuilder: NSObject {
    /// Where states come from and commands go to (`nil` only for archived menus).
    let source: ChromeMenuCommandSource?
    /// The displayed binding of a command.
    let shortcut: (CommandID) -> KeyShortcut?
    /// The entries of the dynamic sections, by source.
    var dynamicEntries: [MenuLayout.DynamicSource: [ChromeMenuEntry]] = [:]
    /// Commands performed through the menu's items (tests).
    private(set) var performedCommands: [CommandID] = []

    init(source: ChromeMenuCommandSource?, shortcut: @escaping (CommandID) -> KeyShortcut?) {
        self.source = source
        self.shortcut = shortcut
    }

    /// The dynamic sources inside elements (recursively).
    static func dynamicSources(in elements: [MenuLayout.Element]) -> [(source: MenuLayout.DynamicSource, parent: CommandID?)] {
        var result: [(MenuLayout.DynamicSource, CommandID?)] = []
        func walk(_ elements: [MenuLayout.Element], parent: CommandID?) {
            for element in elements {
                switch element {
                case .dynamic(let source): result.append((source, parent))
                case .item(let item): walk(item.children, parent: item.command)
                case .separator, .system: break
                }
            }
        }
        walk(elements, parent: nil)
        return result
    }

    /// Builds a menu. Items whose condition is false in `context` are dropped; empty submenus
    /// disappear; separators collapse.
    func makeMenu(title: String, elements: [MenuLayout.Element], context: MenuLayout.Context) -> CommandMenu {
        let menu = CommandMenu(title: title, builder: self)
        let resolved = MenuLayout.filtered(MenuLayout.resolved(elements, for: context.preset), in: context)
        populate(menu, with: resolved, parent: nil)
        trimSeparators(menu)
        return menu
    }

    private func populate(_ menu: NSMenu, with elements: [MenuLayout.Element], parent: CommandID?) {
        for element in elements {
            switch element {
            case .separator:
                menu.addItem(.separator())
            case .system:
                continue
            case .dynamic(let source):
                if source.mergesWithSiblings, let siblings = MenuLayout.mergedSiblings(of: source, in: elements) {
                    mergeEntries(of: source, withSiblings: siblings, parent: parent, into: menu)
                } else {
                    for entry in dynamicEntries[source] ?? [] { menu.addItem(item(for: entry, parent: parent)) }
                }
            case .item(let item):
                if item.presentation == .inline, let source = item.dynamicSources.first(where: \.mergesWithSiblings),
                   let siblings = MenuLayout.mergedSiblings(of: source, in: elements) {
                    guard !(self.source?.state(for: item.command) ?? .enabled).isHidden else { continue }
                    mergeEntries(of: source, withSiblings: siblings, parent: item.command, into: menu)
                } else {
                    add(item, to: menu)
                }
            }
        }
    }

    /// Sorts the entries of a merging source (File ▸ New ▸ templates) together with their fixed
    /// siblings of the same group in one natural, case- and diacritic-insensitive order, the fixed
    /// item first on equal titles (OPS-096, ``MenuLayout/merged(fixed:dynamic:title:locale:)``):
    /// Bitmap Image, Compressed (zipped) Folder, Microsoft Word Document, Pages Document, Rich
    /// Text Document, Text Document — the same order as the menu bar and the background menu.
    private func mergeEntries(of source: MenuLayout.DynamicSource, withSiblings siblings: [MenuLayout.Item], parent: CommandID?, into menu: NSMenu) {
        let entries = dynamicEntries[source] ?? []
        let items = entries.filter { $0.kind == .item }
        let siblingCommands = Set(siblings.map(\.command.rawValue))
        // The fixed siblings were added already (hidden ones are absent): take them out.
        var fixedItems: [String: NSMenuItem] = [:]
        var insertion = menu.numberOfItems
        for (index, menuItem) in menu.items.enumerated().reversed() {
            guard let identifier = menuItem.identifier?.rawValue, siblingCommands.contains(identifier), !menuItem.isAlternate else { continue }
            fixedItems[identifier] = menuItem
            insertion = index
        }
        for menuItem in fixedItems.values { menu.removeItem(menuItem) }
        insertion = min(insertion, menu.numberOfItems)
        for entry in MenuLayout.merged(fixed: siblings, dynamic: items, title: \.title) {
            let menuItem: NSMenuItem?
            switch entry {
            case .fixed(let fixed): menuItem = fixedItems[fixed.command.rawValue]
            case .dynamic(let dynamic): menuItem = item(for: dynamic, parent: parent)
            }
            guard let menuItem else { continue }
            menu.insertItem(menuItem, at: insertion)
            insertion += 1
        }
        // Headers and separators of the source keep their place after the group.
        for entry in entries where entry.kind != .item { menu.addItem(item(for: entry, parent: parent)) }
    }

    private func add(_ layout: MenuLayout.Item, to menu: NSMenu) {
        let state = source?.state(for: layout.command) ?? .enabled
        guard !state.isHidden else { return }
        switch layout.presentation {
        case .inline:
            populate(menu, with: layout.children, parent: layout.command)
            return
        case .submenu, .palette:
            let title = state.title(for: layout.command, layoutTitle: layout.title)
            let submenu = CommandMenu(title: title, builder: self)
            populate(submenu, with: layout.children, parent: layout.command)
            trimSeparators(submenu)
            guard submenu.items.contains(where: { !$0.isSeparatorItem }) else { return }
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.submenu = submenu
            item.isEnabled = state.isEnabled
            item.identifier = NSUserInterfaceItemIdentifier(layout.command.rawValue)
            item.setVisibleImage(image(for: layout.command))
            menu.addItem(item)
        case .plain:
            let item = commandItem(layout.command, title: state.title(for: layout.command, layoutTitle: layout.title), state: state)
            if layout.isDefault { item.attributedTitle = NSAttributedString(string: item.title, attributes: [.font: NSFont.boldSystemFont(ofSize: 0)]) } // lint:allow size 0 is the system font size
            menu.addItem(item)
            if let alternate = layout.alternate, let alternateState = source?.state(for: alternate.command), !alternateState.isHidden {
                let alternateItem = commandItem(alternate.command, title: alternateState.title(for: alternate.command, layoutTitle: nil), state: alternateState)
                if alternate.suppressesKeyEquivalents {
                    item.keyEquivalent = ""
                    item.keyEquivalentModifierMask = []
                    alternateItem.keyEquivalent = ""
                }
                alternateItem.keyEquivalent = item.keyEquivalent
                alternateItem.keyEquivalentModifierMask = item.keyEquivalentModifierMask.union(.option)
                alternateItem.isAlternate = true
                menu.addItem(alternateItem)
            }
        }
    }

    private func commandItem(_ command: CommandID, title: String, state: MenuItemState) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(performItem(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = CommandMenuAction(command: command, payload: nil)
        item.isEnabled = state.isEnabled
        item.state = state.check.controlState
        item.identifier = NSUserInterfaceItemIdentifier(command.rawValue)
        item.setVisibleImage(image(for: command))
        KeyEquivalentFormatter.apply(shortcut(command), to: item)
        return item
    }

    private func item(for entry: ChromeMenuEntry, parent: CommandID?) -> NSMenuItem {
        switch entry.kind {
        case .separator:
            return .separator()
        case .header:
            return .sectionHeader(title: entry.title)
        case .item:
            let command = entry.command ?? parent ?? CommandID("unknown")
            let item = NSMenuItem(title: entry.title, action: #selector(performItem(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = CommandMenuAction(command: command, payload: entry.payload)
            item.isEnabled = entry.isEnabled
            item.state = ChromeMenuCommandSource.check(entry.check).controlState
            item.toolTip = entry.toolTip
            item.identifier = NSUserInterfaceItemIdentifier(command.rawValue)
            if let color = entry.tagColor?.systemColor {
                item.setVisibleImage(NSImage.chromeDot(color: color, diameter: 10, canvas: 14))
            } else if let symbol = entry.symbolName {
                item.setVisibleImage(SymbolCatalog.image(symbol))
            }
            if entry.isDefault { item.attributedTitle = NSAttributedString(string: entry.title, attributes: [.font: NSFont.boldSystemFont(ofSize: 0)]) } // lint:allow size 0 is the system font size
            return item
        }
    }

    private func image(for command: CommandID) -> NSImage? {
        guard let name = CommandCatalog.descriptor(for: command)?.symbolName, !name.isEmpty else { return nil }
        return SymbolCatalog.image(name)
    }

    private func trimSeparators(_ menu: NSMenu) {
        var previousWasSeparator = true
        for item in menu.items {
            if item.isSeparatorItem {
                if previousWasSeparator { menu.removeItem(item) } else { previousWasSeparator = true }
            } else {
                previousWasSeparator = false
            }
        }
        while let last = menu.items.last, last.isSeparatorItem { menu.removeItem(last) }
    }

    @objc func performItem(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? CommandMenuAction else { return }
        perform(action.command, payload: action.payload)
    }

    /// Performs an item's command (menu actions, tests).
    @discardableResult
    func perform(_ command: CommandID, payload: CommandPayload?) -> Bool {
        performedCommands.append(command)
        return source?.perform(command, commandPayload: payload) ?? false
    }
}

extension NSMenu {
    /// The item for a command identifier, searched recursively (tests and keyboard access).
    func item(forCommand command: CommandID) -> NSMenuItem? {
        for item in items {
            if item.identifier?.rawValue == command.rawValue { return item }
            if let found = item.submenu?.item(forCommand: command) { return found }
        }
        return nil
    }
}
