import AppKit
import ExplorerCore
import Foundation

/// A context menu that keeps its controller (the target of its items and the delegate that
/// fills the dynamic sections) alive while the menu exists.
nonisolated public final class ContextMenu: NSMenu {
    /// The controller of the menu (`nil` only for menus decoded from an archive).
    let controller: ContextMenuController?

    /// A menu; `allowsServices` lets AppKit append the system Services (the Mac additions,
    /// MAC-G092).
    @MainActor
    init(controller: ContextMenuController, allowsServices: Bool = true) {
        self.controller = controller
        super.init(title: "")
        autoenablesItems = false
        delegate = controller
        allowsContextMenuPlugIns = allowsServices
    }

    required init(coder: NSCoder) {
        controller = nil
        super.init(coder: coder)
    }

    /// The menu's target.
    @MainActor
    public var target: ContextMenuTarget? { controller?.target }

    /// Fills the dynamic sections of this menu now (AppKit does it when the menu opens;
    /// previews and tests call it directly).
    @MainActor
    public func fillDynamicSections() {
        controller?.menuNeedsUpdate(self)
    }
}

/// What a menu item performs.
final class MenuItemAction: NSObject {
    let command: CommandID
    let payload: MenuPayload?

    init(command: CommandID, payload: MenuPayload?) {
        self.command = command
        self.payload = payload
    }
}

/// Builds the `NSMenuItem`s of a context menu, performs their commands and fills dynamic
/// sections when a menu opens.
@MainActor
final class ContextMenuController: NSObject, NSMenuDelegate {
    static let iconRowIdentifier = NSUserInterfaceItemIdentifier("contextMenu.iconRow")
    static let dynamicItemIdentifier = NSUserInterfaceItemIdentifier("contextMenu.dynamic")

    let target: ContextMenuTarget
    private let commands: any MenuCommandSource
    private let sections: ContextMenuDynamicSections
    private let configuration: ContextMenuBuilder.Configuration

    /// The segments of each menu: static items and dynamic sections, in order.
    private var segments: [ObjectIdentifier: [Segment]] = [:]

    private enum Segment {
        case item(NSMenuItem)
        case dynamic(MenuLayout.DynamicSource, parent: CommandID?)
    }

    init(target: ContextMenuTarget, commands: any MenuCommandSource, sections: ContextMenuDynamicSections, configuration: ContextMenuBuilder.Configuration) {
        self.target = target
        self.commands = commands
        self.sections = sections
        self.configuration = configuration
    }

    // MARK: Building

    func populate(_ menu: NSMenu, with entries: [ContextMenuEntry]) {
        var list: [Segment] = []
        for entry in entries {
            switch entry {
            case .separator:
                list.append(.item(.separator()))
            case .dynamic(let source, let parent):
                list.append(.dynamic(source, parent: parent))
            case .system(let content):
                list.append(contentsOf: systemItems(content).map { .item($0) })
            case .command(let command):
                list.append(contentsOf: items(for: command).map { .item($0) })
            }
        }
        segments[ObjectIdentifier(menu)] = list
        rebuild(menu, fillDynamic: false)
    }

    private func items(for entry: ContextMenuCommandEntry) -> [NSMenuItem] {
        let item = NSMenuItem(title: entry.title, action: #selector(performItem(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = MenuItemAction(command: entry.command, payload: nil)
        item.isEnabled = entry.isEnabled
        item.state = entry.check.controlState
        item.identifier = NSUserInterfaceItemIdentifier(entry.command.rawValue)
        if let toolTip = entry.toolTip { item.toolTip = toolTip }
        if configuration.showsImages, let name = entry.symbolName, entry.presentation != .palette {
            item.setVisibleImage(SymbolCatalog.image(name))
        }
        if entry.isDefault { item.attributedTitle = Self.boldTitle(entry.title) }
        switch entry.presentation {
        case .submenu where Self.isSystemFilled(entry):
            // Import from iPhone or iPad ▸ (CMD-273): AppKit fills the submenu with the nearby
            // devices' Continuity Camera items when the menu opens; it must stay ours to fill.
            item.identifier = NSMenuItem.importFromDeviceIdentifier
            let submenu = NSMenu(title: entry.title)
            submenu.autoenablesItems = false
            item.submenu = submenu
            item.action = nil
            item.target = nil
            return [item]
        case .submenu:
            let submenu = NSMenu(title: entry.title)
            submenu.autoenablesItems = false
            submenu.delegate = self
            populate(submenu, with: entry.children)
            item.submenu = submenu
            item.action = nil
            item.target = nil
        case .palette:
            item.submenu = paletteMenu(title: entry.title, children: entry.children)
            item.action = nil
            item.target = nil
        case .plain, .inline:
            KeyEquivalentFormatter.apply(entry.shortcut, to: item)
        }
        guard let alternate = entry.alternate, entry.presentation == .plain || entry.presentation == .submenu else { return [item] }
        let alternateItem = NSMenuItem(title: alternate.title, action: #selector(performItem(_:)), keyEquivalent: "")
        alternateItem.target = self
        alternateItem.representedObject = MenuItemAction(command: alternate.command, payload: nil)
        alternateItem.isEnabled = alternate.isEnabled
        if entry.presentation == .submenu {
            // Open With ▸ ↔ Always Open With ▸: the same list, whose entries perform the alternate.
            let submenu = NSMenu(title: alternate.title)
            submenu.autoenablesItems = false
            submenu.delegate = self
            populate(submenu, with: entry.children.map { child in
                if case .dynamic(let source, _) = child { return .dynamic(source, parent: alternate.command) }
                return child
            })
            alternateItem.submenu = submenu
            alternateItem.action = nil
            alternateItem.target = nil
        }
        alternateItem.identifier = NSUserInterfaceItemIdentifier(alternate.command.rawValue)
        if configuration.showsImages, let name = alternate.symbolName { alternateItem.setVisibleImage(SymbolCatalog.image(name)) }
        if entry.isDefault { alternateItem.attributedTitle = Self.boldTitle(alternate.title) }
        if alternate.suppressesKeyEquivalents {
            item.keyEquivalent = ""
            item.keyEquivalentModifierMask = []
        }
        // An alternate shares the base's key character with ⌥ added (NSMenuItem.isAlternate).
        alternateItem.keyEquivalent = item.keyEquivalent
        alternateItem.keyEquivalentModifierMask = item.keyEquivalentModifierMask.union(.option)
        alternateItem.isAlternate = true
        return [item, alternateItem]
    }

    /// Whether AppKit fills the entry's submenu itself (the Continuity Camera items of
    /// Import from iPhone or iPad ▸, CMD-273).
    static func isSystemFilled(_ entry: ContextMenuCommandEntry) -> Bool {
        let children = entry.children.filter { $0 != .separator }
        return !children.isEmpty && children.allSatisfy { child in
            if case .dynamic(.continuityCamera, _) = child { return true }
            return false
        }
    }

    /// A palette submenu (the Tags colour row): swatch items with the tag names as titles and tooltips.
    private func paletteMenu(title: String, children: [ContextMenuEntry]) -> NSMenu {
        let palette = NSMenu(title: title)
        palette.presentationStyle = .palette
        palette.autoenablesItems = false
        for case .command(let child) in children {
            let item = NSMenuItem(title: child.title, action: #selector(performItem(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = MenuItemAction(command: child.command, payload: nil)
            item.isEnabled = child.isEnabled
            item.state = child.check.controlState
            item.toolTip = child.title
            item.identifier = NSUserInterfaceItemIdentifier(child.command.rawValue)
            item.setVisibleImage(TagSwatch.image(for: child.tagColor ?? .gray, differentiatesWithoutColor: configuration.differentiatesWithoutColor))
            palette.addItem(item)
        }
        return palette
    }

    /// The text-editing items of the address field's edit mode (sent to the first responder).
    private func systemItems(_ content: MenuLayout.SystemContent) -> [NSMenuItem] {
        guard content == .textEditing else { return [] }
        let actions: [(CommandID, Selector)] = [
            (.editCut, #selector(NSText.cut(_:))), (.editCopy, #selector(NSText.copy(_:))),
            (.editPaste, #selector(NSText.paste(_:))), (.selectAll, #selector(NSText.selectAll(_:))),
        ]
        return actions.map { command, selector in
            let item = NSMenuItem(title: CommandCatalog.title(of: command), action: selector, keyEquivalent: "")
            item.identifier = NSUserInterfaceItemIdentifier(command.rawValue)
            KeyEquivalentFormatter.apply(configuration.shortcut(command), to: item)
            return item
        }
    }

    func insertIconRow(_ row: [ContextMenuIconRowItem], into menu: NSMenu, atBottom: Bool) {
        let palette = NSMenu(title: loc("design.menu.iconRow"))
        palette.presentationStyle = .palette
        palette.autoenablesItems = false
        for button in row {
            let item = NSMenuItem(title: button.title, action: #selector(performItem(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = MenuItemAction(command: button.command, payload: nil)
            // VoiceOver reads the button by its image description: the title without "…".
            item.setVisibleImage(SymbolCatalog.image(button.symbolName, accessibilityDescription: AccessibleControlLabel.removingEllipsis(button.title)))
            item.toolTip = button.toolTip
            item.isEnabled = button.isEnabled
            item.identifier = NSUserInterfaceItemIdentifier(button.command.rawValue)
            palette.addItem(item)
        }
        let container = NSMenuItem(title: palette.title, action: nil, keyEquivalent: "")
        container.identifier = Self.iconRowIdentifier
        container.submenu = palette
        var list = segments[ObjectIdentifier(menu)] ?? []
        if atBottom {
            list.append(.item(.separator()))
            list.append(.item(container))
        } else {
            list.insert(.item(.separator()), at: 0)
            list.insert(.item(container), at: 0)
        }
        segments[ObjectIdentifier(menu)] = list
        rebuild(menu, fillDynamic: false)
    }

    /// Moves the icon row of `menu` to the top or the bottom.
    func moveIconRow(in menu: NSMenu, toBottom: Bool) {
        guard var list = segments[ObjectIdentifier(menu)],
              let index = list.firstIndex(where: { if case .item(let item) = $0 { item.identifier == Self.iconRowIdentifier } else { false } }),
              case .item(let row) = list[index] else { return }
        list.remove(at: index)
        // Drop the separator that framed the row at its old position.
        if index < list.count, case .item(let next) = list[index], next.isSeparatorItem, index == 0 {
            list.remove(at: index)
        } else if index > 0, index - 1 < list.count, case .item(let previous) = list[index - 1], previous.isSeparatorItem, index == list.count {
            list.remove(at: index - 1)
        }
        if toBottom {
            list.append(.item(.separator()))
            list.append(.item(row))
        } else {
            list.insert(.item(.separator()), at: 0)
            list.insert(.item(row), at: 0)
        }
        segments[ObjectIdentifier(menu)] = list
        rebuild(menu, fillDynamic: false)
    }

    // MARK: Dynamic sections

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuild(menu, fillDynamic: true)
    }

    /// Rebuilds a menu from its segments; with `fillDynamic` the dynamic sections are asked for
    /// their current entries. Separators are collapsed afterwards, so an empty section leaves no
    /// double separator. The entries of a source that merges with its siblings (the templates of
    /// New ▸) are sorted together with the fixed items of their group (OPS-096).
    private func rebuild(_ menu: NSMenu, fillDynamic: Bool) {
        guard let list = segments[ObjectIdentifier(menu)] else { return }
        var items: [NSMenuItem] = []
        let optionHeld = configuration.modifierFlags().contains(.option)
        for segment in list {
            switch segment {
            case .item(let item):
                items.append(item)
            case .dynamic(let source, let parent):
                guard fillDynamic, let provider = sections.provider(for: source) else { continue }
                let request = DynamicMenuRequest(source: source, parentCommand: parent, target: target, isOptionHeld: optionHeld)
                let produced = provider(request).flatMap { dynamicItems(for: $0, parent: parent) }
                if source.mergesWithSiblings {
                    let start = items.lastIndex(where: \.isSeparatorItem).map { $0 + 1 } ?? 0
                    let group = Array(items[start...]) + produced.filter { !$0.isSeparatorItem }
                    items.removeSubrange(start...)
                    items.append(contentsOf: Self.mergedOrder(group))
                } else {
                    items.append(contentsOf: produced)
                }
            }
        }
        var collapsed: [NSMenuItem] = []
        for item in items {
            if item.isSeparatorItem, collapsed.last?.isSeparatorItem ?? true { continue }
            collapsed.append(item)
        }
        while collapsed.last?.isSeparatorItem == true { collapsed.removeLast() }
        if fillDynamic, collapsed.isEmpty {
            let empty = NSMenuItem(title: loc("design.menu.empty"), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            collapsed.append(empty)
        }
        menu.removeAllItems()
        for item in collapsed {
            item.menu?.removeItem(item)
            menu.addItem(item)
        }
    }

    /// One order for the fixed items of a group and the entries merged into it, like File ▸ New ▸
    /// of the menu bar and the command bar's New ▾ (``MenuLayout/merged(fixed:dynamic:title:locale:)``:
    /// natural, case- and diacritic-insensitive; on equal titles the fixed item comes first, as it
    /// precedes the entries in `items`). An ⌥ alternate stays right after its base item.
    static func mergedOrder(_ items: [NSMenuItem]) -> [NSMenuItem] {
        var rows: [[NSMenuItem]] = []
        for item in items {
            if item.isAlternate, !rows.isEmpty { rows[rows.count - 1].append(item) } else { rows.append([item]) }
        }
        return MenuLayout.merged(fixed: [], dynamic: rows, title: { $0.first?.title ?? "" }).flatMap { entry -> [NSMenuItem] in
            if case .dynamic(let row) = entry { return row }
            return []
        }
    }

    private func dynamicItems(for entry: DynamicMenuEntry, parent: CommandID?) -> [NSMenuItem] {
        switch entry {
        case .separator:
            return [.separator()]
        case .header(let title):
            return [NSMenuItem.sectionHeader(title: title)]
        case .menuItem(let item):
            return [item]
        case .item(let dynamic):
            let command = parent ?? CommandID("app.dynamic")
            let item = NSMenuItem(title: dynamic.title, action: #selector(performItem(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = MenuItemAction(command: command, payload: dynamic.payload)
            item.setVisibleImage(dynamic.image)
            item.state = dynamic.check.controlState
            item.isEnabled = dynamic.isEnabled
            item.toolTip = dynamic.toolTip
            item.identifier = Self.dynamicItemIdentifier
            if dynamic.isDefault { item.attributedTitle = Self.boldTitle(dynamic.title) }
            if !dynamic.children.isEmpty {
                let submenu = NSMenu(title: dynamic.title)
                submenu.autoenablesItems = false
                for child in dynamic.children {
                    for childItem in dynamicItems(for: child, parent: parent) { submenu.addItem(childItem) }
                }
                item.submenu = submenu
                item.action = nil
                item.target = nil
            }
            guard let alternate = dynamic.alternate else { return [item] }
            let alternateItem = NSMenuItem(title: alternate.title, action: #selector(performItem(_:)), keyEquivalent: "")
            alternateItem.target = self
            alternateItem.representedObject = MenuItemAction(command: alternate.command, payload: dynamic.payload)
            alternateItem.keyEquivalentModifierMask = .option
            alternateItem.isAlternate = true
            alternateItem.identifier = Self.dynamicItemIdentifier
            return [item, alternateItem]
        }
    }

    // MARK: Performing

    @objc func performItem(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? MenuItemAction else { return }
        commands.perform(action.command, payload: action.payload)
    }

    /// The bold title of the default verb (CMD-190, OPS-025).
    static func boldTitle(_ title: String) -> NSAttributedString {
        NSAttributedString(string: title, attributes: [.font: NSFont.boldSystemFont(ofSize: NSFont.menuFont(ofSize: 0).pointSize)]) // lint:allow size 0 is the system menu size
    }
}

/// The swatch images of the Tags colour row: filled circles, or one shape per colour with
/// Differentiate Without Colour (A11Y-G092).
@MainActor
enum TagSwatch {
    static let size = NSSize(width: 14, height: 14)

    static func image(for color: TagColor, differentiatesWithoutColor: Bool) -> NSImage {
        let shape: TagDotShape = differentiatesWithoutColor ? TagDotShape(color) : .circle
        let fill = color.systemColor ?? .secondaryLabelColor
        let image = NSImage(size: size, flipped: false) { rect in
            let path = shape.path(in: rect.insetBy(dx: 1, dy: 1))
            fill.setFill()
            path.fill()
            NSColor.labelColor.withAlphaComponent(0.35).setStroke()
            path.lineWidth = 0.5
            path.stroke()
            return true
        }
        image.accessibilityDescription = TagMatcher.colorName(for: color)
        return image
    }
}
