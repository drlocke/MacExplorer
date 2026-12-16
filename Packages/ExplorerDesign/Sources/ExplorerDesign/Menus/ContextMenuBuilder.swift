import AppKit
import ExplorerCore
import Foundation

/// Builds every context menu of the app (CMD-190, CMD-191, CMD-192, CMD-193, CMD-246, CMD-257).
///
/// The builder takes Core's declarative layout for the target
/// (`ContextMenuLayout.resolve(_:options:)`: conditions, hidden commands, Mac additions, Manage
/// File grouping, Option alternates, compact or full style, Quick Actions placement, Services at
/// the end (D-68), Properties position, the icon row, count-aware titles) and applies the
/// handlers' states from a ``MenuCommandSource``: items reported hidden are dropped, unavailable
/// ones disabled, submenus left empty disappear, and leading, trailing and doubled separators
/// collapse again. The default verb is bold, items show their SF Symbols and key equivalents,
/// `[⌥]` alternates become `NSMenuItem.isAlternate` pairs, and dynamic sections (Open With,
/// Share, Services, Quick Actions, Send To …) are filled from ``ContextMenuDynamicSections``
/// only when their menu opens, so opening a menu does no synchronous disk I/O. AppKit fills
/// Import from iPhone or iPad ▸ (`NSMenuItem.importFromDeviceIdentifier`) and appends the system
/// Services only while the Mac additions are shown.
///
/// There is never a two-stage menu: the compact style's "More Options ▸" is a submenu, the full
/// style inlines it (CMD-191). Type-select inside the open menu is native `NSMenu` behaviour
/// (CMD-193); titles carry no mnemonics.
@MainActor
public final class ContextMenuBuilder {
    /// How the builder presents commands.
    public struct Configuration {
        /// The settings of *Settings ▸ Files ▸ Context menus* plus the key binding preset.
        public var options: ContextMenuLayout.Options
        /// The binding a command shows (`EffectiveShortcutResolver.displayedShortcut(for:inTrash:)`).
        public var shortcut: @MainActor (CommandID) -> KeyShortcut?
        /// Formats shortcuts for tooltips ("fn F2").
        public var formatter: KeyEquivalentFormatter
        /// Items show their SF Symbols.
        public var showsImages: Bool
        /// Tag swatches use one shape per colour (Differentiate Without Colour, A11Y-G092).
        public var differentiatesWithoutColor: Bool
        /// The modifier keys at the time a submenu opens (⌥ extends Send To, CMD-192).
        public var modifierFlags: @MainActor () -> NSEvent.ModifierFlags

        /// A configuration.
        public init(
            options: ContextMenuLayout.Options = ContextMenuLayout.Options(),
            shortcut: @escaping @MainActor (CommandID) -> KeyShortcut? = { _ in nil },
            formatter: KeyEquivalentFormatter = KeyEquivalentFormatter(usesStandardFunctionKeys: false),
            showsImages: Bool = true,
            differentiatesWithoutColor: Bool = false,
            modifierFlags: @escaping @MainActor () -> NSEvent.ModifierFlags = { NSEvent.modifierFlags }
        ) {
            self.options = options
            self.shortcut = shortcut
            self.formatter = formatter
            self.showsImages = showsImages
            self.differentiatesWithoutColor = differentiatesWithoutColor
            self.modifierFlags = modifierFlags
        }

        /// The configuration of the settings, the effective key bindings and the location.
        public init(settings: AppSettings, resolver: EffectiveShortcutResolver, inTrash: Bool, formatter: KeyEquivalentFormatter,
                    differentiatesWithoutColor: Bool = false) {
            self.init(
                options: ContextMenuLayout.Options(settings: settings),
                shortcut: { resolver.displayedShortcut(for: $0, inTrash: inTrash) },
                formatter: formatter,
                differentiatesWithoutColor: differentiatesWithoutColor
            )
        }
    }

    /// The configuration used by the next menu.
    public var configuration: Configuration

    /// A builder.
    public init(configuration: Configuration = Configuration()) {
        self.configuration = configuration
    }

    // MARK: Content

    /// The menu content after the construction rules and the handler states (the part of the
    /// menu that does not depend on AppKit; also the CMD-194 settings preview).
    ///
    /// - Parameters:
    ///   - target: the clicked or focused target.
    ///   - commands: the handler states.
    ///   - sections: the dynamic section providers (sections without a provider are left out).
    ///   - style: overrides `files.contextMenu.style` for this invocation (⌥/⇧, CMD-191).
    public func content(for target: ContextMenuTarget, commands: any MenuCommandSource, sections: ContextMenuDynamicSections = .init(),
                        style: ContextMenuLayout.Options.Style? = nil) -> ContextMenuContent {
        var options = configuration.options
        if let style { options.style = style }
        let resolved = ContextMenuLayout.resolve(target, options: options)
        let converter = EntryConverter(target: target, commands: commands, sections: sections, configuration: configuration)
        let entries = ContextMenuEntry.collapsed(converter.convert(resolved.elements))
        let iconRow = resolved.iconRow.compactMap { converter.iconRowItem(for: $0) }
        return ContextMenuContent(entries: entries, iconRow: iconRow)
    }

    /// Builds the `NSMenu` of a target. The icon row (CMD-246) is placed at the top, or at the
    /// bottom with `iconRowAtBottom` (menus that open upwards; see
    /// ``ContextMenuPresenter/opensUpward(anchorOnScreen:menuHeight:visibleFrame:)``).
    public func makeMenu(for target: ContextMenuTarget, commands: any MenuCommandSource, sections: ContextMenuDynamicSections = .init(),
                         style: ContextMenuLayout.Options.Style? = nil, iconRowAtBottom: Bool = false) -> NSMenu {
        let content = content(for: target, commands: commands, sections: sections, style: style)
        let controller = ContextMenuController(target: target, commands: commands, sections: sections, configuration: configuration)
        // AppKit's Services follow `files.contextMenu.macAdditions` (MAC-G092); a menu with its
        // own Services ▸ does not get them a second time.
        let allowsServices = configuration.options.macAdditions && !content.commandIDs.contains(.appServices)
        let menu = ContextMenu(controller: controller, allowsServices: allowsServices)
        controller.populate(menu, with: content.entries)
        if !content.iconRow.isEmpty {
            controller.insertIconRow(content.iconRow, into: menu, atBottom: iconRowAtBottom)
        }
        return menu
    }

    /// Moves the icon row of a built menu to the top or the bottom (when the presenter learns
    /// that the menu opens upwards).
    public static func moveIconRow(in menu: NSMenu, toBottom: Bool) {
        if let contextMenu = menu as? ContextMenu, let controller = contextMenu.controller {
            // The controller rebuilds the menu from its segments when it opens; move it there.
            controller.moveIconRow(in: contextMenu, toBottom: toBottom)
            return
        }
        guard let row = menu.items.first(where: { $0.identifier == ContextMenuController.iconRowIdentifier }) else { return }
        let index = menu.index(of: row)
        let isAtBottom = index == menu.numberOfItems - 1
        guard isAtBottom != toBottom else { return }
        menu.removeItem(row)
        if toBottom {
            if menu.items.first?.isSeparatorItem == true { menu.removeItem(at: 0) }
            if menu.items.last?.isSeparatorItem == false { menu.addItem(.separator()) }
            menu.addItem(row)
        } else {
            if menu.items.last?.isSeparatorItem == true { menu.removeItem(at: menu.numberOfItems - 1) }
            menu.insertItem(row, at: 0)
            if menu.numberOfItems > 1, menu.items[1].isSeparatorItem == false { menu.insertItem(.separator(), at: 1) }
        }
    }

    /// The icon row item of a built menu, if any.
    public static func iconRowItem(in menu: NSMenu) -> NSMenuItem? {
        menu.items.first { $0.identifier == ContextMenuController.iconRowIdentifier }
    }

    /// A non-interactive rendering of the menu for the Settings preview (CMD-194).
    public func previewLines(for target: ContextMenuTarget, commands: any MenuCommandSource, sections: ContextMenuDynamicSections = .init()) -> [ContextMenuPreviewLine] {
        let content = content(for: target, commands: commands, sections: sections)
        var lines: [ContextMenuPreviewLine] = []
        if !content.iconRow.isEmpty {
            lines.append(ContextMenuPreviewLine(kind: .iconRow(content.iconRow.map(\.symbolName)), depth: 0))
            lines.append(ContextMenuPreviewLine(kind: .separator, depth: 0))
        }
        func walk(_ entries: [ContextMenuEntry], depth: Int) {
            for entry in entries {
                switch entry {
                case .separator:
                    lines.append(ContextMenuPreviewLine(kind: .separator, depth: depth))
                case .command(let command):
                    let shortcut = command.shortcut.map { configuration.formatter.string(for: $0) }
                    lines.append(ContextMenuPreviewLine(kind: .item(title: command.title, symbolName: command.symbolName, shortcut: shortcut,
                                                                    isDefault: command.isDefault, isEnabled: command.isEnabled,
                                                                    hasSubmenu: command.presentation == .submenu), depth: depth))
                    if command.presentation == .submenu || command.presentation == .palette { walk(command.children, depth: depth + 1) }
                case .dynamic(let source, _):
                    lines.append(ContextMenuPreviewLine(kind: .dynamic(source), depth: depth))
                case .system:
                    break
                }
            }
        }
        walk(content.entries, depth: 0)
        return lines
    }
}

// MARK: - Content model

/// A context menu after the handler states: its entries and the icon row.
public struct ContextMenuContent: Hashable, Sendable {
    /// The menu entries.
    public var entries: [ContextMenuEntry]
    /// The icon row (empty unless `files.contextMenu.clipboardCommands` is the icon row).
    public var iconRow: [ContextMenuIconRowItem]

    /// Every command of the entries in order (children and alternates included).
    public var commandIDs: [CommandID] {
        var result: [CommandID] = []
        func walk(_ entries: [ContextMenuEntry]) {
            for case .command(let command) in entries {
                result.append(command.command)
                if let alternate = command.alternate { result.append(alternate.command) }
                walk(command.children)
            }
        }
        walk(entries)
        return result
    }

    /// The first command entry with `id`, searched recursively.
    public func entry(for id: CommandID) -> ContextMenuCommandEntry? {
        func find(_ entries: [ContextMenuEntry]) -> ContextMenuCommandEntry? {
            for case .command(let command) in entries {
                if command.command == id { return command }
                if let found = find(command.children) { return found }
            }
            return nil
        }
        return find(entries)
    }
}

/// One entry of a context menu.
public indirect enum ContextMenuEntry: Hashable, Sendable {
    /// A command.
    case command(ContextMenuCommandEntry)
    /// A separator.
    case separator
    /// A dynamic section filled when its menu opens; `parent` is the command whose list it is.
    case dynamic(MenuLayout.DynamicSource, parent: CommandID?)
    /// Content AppKit provides (text-editing items of the address field).
    case system(MenuLayout.SystemContent)

    /// Removes leading, trailing and doubled separators, recursively (Appendix A §5.1).
    public static func collapsed(_ entries: [ContextMenuEntry]) -> [ContextMenuEntry] {
        var result: [ContextMenuEntry] = []
        for entry in entries {
            switch entry {
            case .separator:
                if let last = result.last, last != .separator { result.append(entry) }
            case .command(var command):
                command.children = collapsed(command.children)
                result.append(.command(command))
            default:
                result.append(entry)
            }
        }
        while result.last == .separator { result.removeLast() }
        return result
    }
}

/// A command entry of a context menu.
public struct ContextMenuCommandEntry: Hashable, Sendable {
    /// The command.
    public var command: CommandID
    /// The localized title.
    public var title: String
    /// The SF Symbol.
    public var symbolName: String?
    /// Whether the item can be chosen.
    public var isEnabled: Bool
    /// The check state.
    public var check: MenuItemState.Check
    /// The default verb (bold).
    public var isDefault: Bool
    /// How the entry is presented.
    public var presentation: MenuLayout.Presentation
    /// The children of submenus and palettes.
    public var children: [ContextMenuEntry]
    /// The `[⌥]` alternate.
    public var alternate: ContextMenuAlternateEntry?
    /// The displayed key binding (`nil` when none or suppressed for an alternate pair).
    public var shortcut: KeyShortcut?
    /// The swatch colour of a Tags palette item.
    public var tagColor: TagColor?
    /// The tooltip (why a disabled item cannot be chosen, CMD-282).
    public var toolTip: String? = nil
}

/// The `[⌥]` alternate of a command entry.
public struct ContextMenuAlternateEntry: Hashable, Sendable {
    /// The command shown while ⌥ is held.
    public var command: CommandID
    /// The localized title.
    public var title: String
    /// The SF Symbol.
    public var symbolName: String?
    /// Whether it can be chosen.
    public var isEnabled: Bool
    /// Base and alternate are shown without key equivalents (Eject / Eject for Windows).
    public var suppressesKeyEquivalents: Bool
}

/// One button of the icon row (CMD-246).
public struct ContextMenuIconRowItem: Hashable, Sendable {
    /// The command the button performs (Delete Permanently… in the Trash).
    public var command: CommandID
    /// The accessibility label (the command title).
    public var title: String
    /// The tooltip "Title (chord)".
    public var toolTip: String
    /// The SF Symbol.
    public var symbolName: String
    /// Whether the button can be used.
    public var isEnabled: Bool
}

/// One line of the non-interactive Settings preview (CMD-194).
public struct ContextMenuPreviewLine: Hashable, Sendable {
    /// What the line shows.
    public enum Kind: Hashable, Sendable {
        /// A command item.
        case item(title: String, symbolName: String?, shortcut: String?, isDefault: Bool, isEnabled: Bool, hasSubmenu: Bool)
        /// A separator.
        case separator
        /// The icon row with its symbols.
        case iconRow([String])
        /// A dynamic section (drawn as a placeholder).
        case dynamic(MenuLayout.DynamicSource)
    }

    /// The content.
    public var kind: Kind
    /// The submenu depth (0 = top level).
    public var depth: Int
}

// MARK: - Conversion

/// Applies the handler states to layout elements.
@MainActor
private struct EntryConverter {
    let target: ContextMenuTarget
    let commands: any MenuCommandSource
    let sections: ContextMenuDynamicSections
    let configuration: ContextMenuBuilder.Configuration

    func convert(_ elements: [MenuLayout.Element]) -> [ContextMenuEntry] {
        var result: [ContextMenuEntry] = []
        for element in elements {
            switch element {
            case .separator:
                result.append(.separator)
            case .dynamic(let source):
                // AppKit fills the Continuity Camera items itself (CMD-273); other sections need
                // the app's provider.
                if sections.provider(for: source) != nil || source == .continuityCamera { result.append(.dynamic(source, parent: nil)) }
            case .system(let content):
                if content == .textEditing { result.append(.system(content)) }
            case .item(let item):
                result.append(contentsOf: convert(item))
            }
        }
        return result
    }

    private func convert(_ item: MenuLayout.Item) -> [ContextMenuEntry] {
        let state = commands.state(for: item.command)
        guard !state.isHidden else { return [] }
        switch item.presentation {
        case .inline:
            // The list expands in place; its dynamic sources belong to the item's command.
            return convert(item.children).map { entry in
                if case .dynamic(let source, nil) = entry { return .dynamic(source, parent: item.command) }
                return entry
            }
        case .submenu, .palette:
            let children = ContextMenuEntry.collapsed(convert(item.children).map { entry in
                if case .dynamic(let source, nil) = entry { return .dynamic(source, parent: item.command) }
                return entry
            })
            guard children.contains(where: { $0 != .separator }) else { return [] }
            return [.command(entry(for: item, state: state, children: children))]
        case .plain:
            return [.command(entry(for: item, state: state, children: []))]
        }
    }

    private func entry(for item: MenuLayout.Item, state: MenuItemState, children: [ContextMenuEntry]) -> ContextMenuCommandEntry {
        let descriptor = CommandCatalog.descriptor(for: item.command)
        var alternate: ContextMenuAlternateEntry?
        if let layoutAlternate = item.alternate {
            let alternateState = commands.state(for: layoutAlternate.command)
            if !alternateState.isHidden {
                let countTitle: CommandDescriptor.TitleSelection? =
                    target.itemCount > 1 && ContextMenuLayout.targetCountCommands.contains(layoutAlternate.command) ? .count(target.itemCount) : nil
                alternate = ContextMenuAlternateEntry(
                    command: layoutAlternate.command,
                    title: alternateState.title(for: layoutAlternate.command, layoutTitle: countTitle),
                    symbolName: CommandCatalog.descriptor(for: layoutAlternate.command)?.symbolName,
                    isEnabled: alternateState.isEnabled,
                    suppressesKeyEquivalents: layoutAlternate.suppressesKeyEquivalents
                )
            }
        }
        let suppressesShortcut = alternate?.suppressesKeyEquivalents ?? false
        let hasShortcut = item.presentation == .plain && !suppressesShortcut
        return ContextMenuCommandEntry(
            command: item.command,
            title: state.title(for: item.command, layoutTitle: item.title),
            symbolName: descriptor?.symbolName,
            isEnabled: state.isEnabled,
            check: state.check,
            isDefault: item.isDefault,
            presentation: item.presentation,
            children: children,
            alternate: alternate,
            shortcut: hasShortcut ? configuration.shortcut(item.command) : nil,
            tagColor: state.tagColor,
            toolTip: state.toolTip
        )
    }

    func iconRowItem(for command: CommandID) -> ContextMenuIconRowItem? {
        // Inside the Trash the Move to Trash slot is Delete Permanently… (CMD-246).
        let effective: CommandID = (command == .fileMoveToTrash && target.kind == .trashItem) ? .fileDeletePermanently : command
        let state = commands.state(for: effective)
        guard !state.isHidden else { return nil }
        let countTitle: CommandDescriptor.TitleSelection? =
            target.itemCount > 1 && ContextMenuLayout.targetCountCommands.contains(effective) ? .count(target.itemCount) : nil
        let title = state.title(for: effective, layoutTitle: countTitle)
        return ContextMenuIconRowItem(
            command: effective,
            title: title,
            toolTip: configuration.formatter.tooltip(title: title, shortcut: configuration.shortcut(effective)),
            symbolName: SymbolCatalog.symbolName(for: effective),
            isEnabled: state.isEnabled
        )
    }
}
