import Foundation

/// The kind of a command (Appendix A §2 column *Kind*).
public enum CommandKind: String, Hashable, Sendable, Codable, CaseIterable {
    /// Performs an action.
    case action
    /// Has a checked state (check box or radio item, see ``CommandDescriptor/radioGroup``).
    case toggle
    /// A submenu with fixed children (listed in ``MenuLayout``, ``ContextMenuLayout`` or ``CommandBarLayout``).
    case submenu
    /// Children computed at run time; each child carries the parent ID plus a payload.
    case dynamicList
}

/// The static description of one command: identity, titles (English and German through the
/// String Catalog), SF Symbol, kind, the research feature IDs and the Windows chord for
/// documentation (Appendix A §2). Default key bindings live in ``KeyBindingPreset``.
public struct CommandDescriptor: Identifiable, Hashable, Sendable {
    /// A named, non-parameterized title of a command. Which one applies is decided by the surface
    /// (``MenuLayout``, ``ContextMenuLayout``, ``CommandBarLayout``) or by the handler's state
    /// (`CommandState.titleOverride` in ExplorerModel).
    public enum TitleVariant: String, Hashable, Sendable, CaseIterable, Codable {
        /// The catalog title ("Pin to Quick Access").
        case standard
        /// The second state of a toggle ("Unpin from Quick Access", "Hide Status Bar",
        /// "Exit Full Screen", "Reopen Closed Window", "Last Tab" …).
        case alternate
        /// The command bar label ("Details", "Sort").
        case commandBar
        /// The command bar label while the other side of two folders is the leading one ("Copy ←").
        case commandBarLeading
        /// The See more menu title (`app.settings` "Options").
        case seeMore
        /// The Tools menu title (`app.settings` "Folder Options…").
        case toolsMenu
        /// `edit.paste` on a folder: "Paste Into Folder".
        case pasteIntoFolder
        /// `file.rename` on a volume: "Rename Volume…".
        case renameVolume
        /// `file.openFileLocation` for folders: "Open Folder Location".
        case folderLocation
        /// `file.openFileLocation` on an alias: "Show Original".
        case showOriginal
        /// `file.openFileLocation` on a mounted disk image: "Show Disk Image".
        case showDiskImage
        /// `view.sidePaneWider/Narrower` while the preview pane is shown.
        case previewPane
        /// `column.chooseDetails` in the column header menu: "More…".
        case headerMenu
        /// `trash.restore` with a selection: "Restore Selected Items".
        case restoreSelected
        /// `share.sendToDesktop` outside Send To: "Create Alias on Desktop".
        case createAliasOnDesktop
        /// `archive.compressToZip` in See more: "Compress to ZIP File".
        case compressToZipFile
        /// The title under a right-to-left layout, where the tab strip runs from right to left:
        /// `tab.closeToRight` "Close Tabs to the Left" (the tabs after the clicked one).
        case rightToLeft
    }

    /// The parameterized title forms a command offers.
    public struct ParameterizedTitles: OptionSet, Hashable, Sendable {
        /// The option bits.
        public let rawValue: UInt8
        /// Options from their bits.
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        /// A count-aware form used when more than one item is targeted ("Open %lld Items").
        public static let count = ParameterizedTitles(rawValue: 1 << 0)
        /// A form containing an item or app name ("Quick Look “%@”", "Edit with %@").
        public static let name = ParameterizedTitles(rawValue: 1 << 1)
        /// The payload name is the whole title (dynamic lists such as columns, templates, tags).
        public static let nameIsTitle = ParameterizedTitles(rawValue: 1 << 2)
    }

    /// The radio groups of toggle commands (Appendix A §2 column notes).
    public enum RadioGroup: String, Hashable, Sendable, CaseIterable, Codable {
        /// The view layout, the sort and group column and direction, and the search scope.
        case layout, sortKey, sortDirection, groupKey, groupDirection, searchScope
    }

    /// The title a surface asks for.
    public enum TitleSelection: Hashable, Sendable {
        /// The catalog title.
        case standard
        /// A named title variant.
        case variant(TitleVariant)
        /// The count-aware form for `count` targets; `count <= 1` gives the standard title.
        case count(Int)
        /// The form with a name ("Quick Look “Report.pdf”").
        case name(String)
    }

    /// The command's stable identity.
    public let id: CommandID
    /// Action, toggle, submenu or dynamic list.
    public let kind: CommandKind
    /// The SF Symbol name (resolvable with `NSImage(systemSymbolName:accessibilityDescription:)` on macOS 26).
    public let symbolName: String
    /// The research feature IDs the command implements, or a plan reference ("plan §4.7").
    public let featureIDs: [String]
    /// The radio group of a toggle that is one choice of several, `nil` for check boxes and actions.
    public let radioGroup: RadioGroup?
    /// The String Catalog keys of the static title variants.
    public let titleKeys: [TitleVariant: String]
    /// The parameterized title forms the command offers.
    public let parameterizedTitles: ParameterizedTitles
    /// The Windows 11 File Explorer shortcuts of the same function (documentation, help window).
    public let windowsShortcuts: [WindowsShortcut]
    /// The chord the key recorder pre-fills for an unassigned command (MENUS-G23); never a default.
    public let suggestedShortcut: KeyShortcut?
    /// False for commands that exist as IDs but are not offered (D-56: `image.eraseObjects`).
    public let isProvided: Bool

    /// A descriptor; the generated catalog builds one per command of Appendix A §2.
    public init(
        id: CommandID,
        kind: CommandKind,
        symbolName: String,
        featureIDs: [String],
        radioGroup: RadioGroup? = nil,
        titleKeys: [TitleVariant: String],
        parameterizedTitles: ParameterizedTitles = [],
        windowsShortcuts: [WindowsShortcut] = [],
        suggestedShortcut: KeyShortcut? = nil,
        isProvided: Bool = true
    ) {
        self.id = id
        self.kind = kind
        self.symbolName = symbolName
        self.featureIDs = featureIDs
        self.radioGroup = radioGroup
        self.titleKeys = titleKeys
        self.parameterizedTitles = parameterizedTitles
        self.windowsShortcuts = windowsShortcuts
        self.suggestedShortcut = suggestedShortcut
        self.isProvided = isProvided
    }

    /// The category of the command (its ID prefix).
    public var category: CommandCatalog.Category? { CommandCatalog.Category(rawValue: id.category) }

    /// The static title variants this command has, in declaration order.
    public var titleVariants: [TitleVariant] {
        TitleVariant.allCases.filter { titleKeys[$0] != nil }
    }

    /// The localized standard title.
    public var title: String { title(.standard) }

    /// The localized title of `variant`, or the standard title when the command has no such variant.
    public func title(_ variant: TitleVariant) -> String {
        guard let key = titleKeys[variant] ?? titleKeys[.standard] else { return id.rawValue }
        return locDynamic(key)
    }

    /// The title for the user interface layout direction: under a right-to-left layout the
    /// ``TitleVariant/rightToLeft`` variant when the command has one ("Close Tabs to the Left"),
    /// otherwise the standard title.
    public func title(isRightToLeft: Bool) -> String {
        isRightToLeft && titleKeys[.rightToLeft] != nil ? title(.rightToLeft) : title
    }

    /// The count-aware title ("Move 5 Items to Trash"); the standard title for `count <= 1` or
    /// when the command has no count form.
    public func title(count: Int) -> String {
        guard count > 1, parameterizedTitles.contains(.count), let text = CommandCatalog.countTitle(for: id, count: count) else {
            return title
        }
        return text
    }

    /// The title with an item, app or payload name ("Quick Look “Report.pdf”", "Edit with Preview",
    /// a column or template name); the standard title when the command has no such form.
    public func title(name: String) -> String {
        if parameterizedTitles.contains(.nameIsTitle) { return name }
        guard parameterizedTitles.contains(.name), let text = CommandCatalog.namedTitle(for: id, name: name) else {
            return title
        }
        return text
    }

    /// The title for a selection made by a surface.
    public func title(for selection: TitleSelection) -> String {
        switch selection {
        case .standard: title
        case .variant(let variant): title(variant)
        case .count(let count): title(count: count)
        case .name(let name): title(name: name)
        }
    }

    /// True when the command offers a title for `selection` (other than the standard fallback).
    public func supports(_ selection: TitleSelection) -> Bool {
        switch selection {
        case .standard: true
        case .variant(let variant): titleKeys[variant] != nil
        case .count: parameterizedTitles.contains(.count)
        case .name: !parameterizedTitles.isDisjoint(with: [.name, .nameIsTitle])
        }
    }
}

// MARK: - Windows shortcuts (documentation)

public extension CommandDescriptor {
    /// A Windows 11 File Explorer shortcut or mouse gesture, stored structurally so that the help
    /// window can show it with the key names of the UI language ("Ctrl+Shift+N" / „Strg+Umschalt+N“).
    struct WindowsShortcut: Hashable, Sendable, CustomStringConvertible {
        /// The Windows modifier keys.
        public struct Modifiers: OptionSet, Hashable, Sendable {
            /// The modifier bits.
            public let rawValue: UInt8
            /// Modifiers from their bits.
            public init(rawValue: UInt8) { self.rawValue = rawValue }
            /// The Windows key.
            public static let win = Modifiers(rawValue: 1 << 0)
            /// Ctrl (Strg).
            public static let ctrl = Modifiers(rawValue: 1 << 1)
            /// Shift (Umschalt).
            public static let shift = Modifiers(rawValue: 1 << 2)
            /// Alt.
            public static let alt = Modifiers(rawValue: 1 << 3)
        }

        /// A key of a PC keyboard.
        public enum Key: Hashable, Sendable {
            /// A letter or digit, written in uppercase ("N", "1").
            case character(Character)
            /// `F1`…`F24`.
            case function(Int)
            /// Named editing and navigation keys.
            case enter, escape, tab, space, backspace, delete, insert, home, end, pageUp, pageDown
            /// The arrow keys.
            case up, down, left, right
            /// The main-row plus key and the keypad operator keys.
            case plus, keypadPlus, keypadMinus, keypadMultiply
            /// The Pause key and the Menu (application) key.
            case pause, menu
        }

        /// A mouse or pointer gesture that Windows uses for the function.
        public enum Gesture: String, Hashable, Sendable, CaseIterable {
            /// Mouse buttons and the wheel.
            case doubleClick, middleClick, rightClick, mouseButton4, mouseButton5, mouseWheel
            /// Gestures on the column headers of the Details view.
            case clickColumnHeader, dragColumnHeader, doubleClickColumnDivider, columnHeaderMenu
            /// Gestures on group headers, tabs, pins and the recent locations menu.
            case clickGroupHeader, dragTabOut, dragPin, recentLocationsMenu
        }

        /// What is pressed or done.
        public enum Input: Hashable, Sendable {
            /// A key press.
            case key(Key)
            /// A mouse or pointer gesture.
            case gesture(Gesture)
        }

        /// The modifier keys held.
        public var modifiers: Modifiers
        /// The key or gesture.
        public var input: Input

        /// A shortcut or gesture with modifiers.
        public init(_ modifiers: Modifiers = [], _ input: Input) {
            self.modifiers = modifiers
            self.input = input
        }

        /// A key shortcut (`WindowsShortcut([.ctrl, .shift], key: .character("N"))`).
        public init(_ modifiers: Modifiers = [], key: Key) {
            self.init(modifiers, .key(key))
        }

        /// A gesture with modifiers (`WindowsShortcut([.alt], gesture: .doubleClick)`).
        public init(_ modifiers: Modifiers = [], gesture: Gesture) {
            self.init(modifiers, .gesture(gesture))
        }

        /// The shortcut with Windows key names of the UI language, modifiers in the order Win, Ctrl,
        /// Alt, Shift: "Ctrl+Shift+N", "Alt+Enter", "Win+E", "Alt+Double-click" /
        /// „Strg+Umschalt+N“, „Alt+Eingabe“ …
        public var displayString: String {
            var parts: [String] = []
            if modifiers.contains(.win) { parts.append(loc("shortcut.windows.modifier.win")) }
            if modifiers.contains(.ctrl) { parts.append(loc("shortcut.windows.modifier.ctrl")) }
            if modifiers.contains(.alt) { parts.append(loc("shortcut.windows.modifier.alt")) }
            if modifiers.contains(.shift) { parts.append(loc("shortcut.windows.modifier.shift")) }
            parts.append(inputName)
            return parts.joined(separator: "+")
        }

        public var description: String { displayString }

        private var inputName: String {
            switch input {
            case .key(let key): Self.name(of: key)
            case .gesture(let gesture): locDynamic(gesture.titleKey)
            }
        }

        private static func name(of key: Key) -> String {
            switch key {
            case .character(let character): String(character).uppercased()
            case .function(let number): "F\(number)"
            case .enter: loc("shortcut.windows.key.enter")
            case .escape: loc("shortcut.windows.key.escape")
            case .tab: loc("shortcut.windows.key.tab")
            case .space: loc("shortcut.windows.key.space")
            case .backspace: loc("shortcut.windows.key.backspace")
            case .delete: loc("shortcut.windows.key.delete")
            case .insert: loc("shortcut.windows.key.insert")
            case .home: loc("shortcut.windows.key.home")
            case .end: loc("shortcut.windows.key.end")
            case .pageUp: loc("shortcut.windows.key.pageUp")
            case .pageDown: loc("shortcut.windows.key.pageDown")
            case .up: "↑"
            case .down: "↓"
            case .left: "←"
            case .right: "→"
            case .plus: loc("shortcut.windows.key.plus")
            case .keypadPlus: loc("shortcut.windows.key.keypadPlus")
            case .keypadMinus: loc("shortcut.windows.key.keypadMinus")
            case .keypadMultiply: loc("shortcut.windows.key.keypadMultiply")
            case .pause: loc("shortcut.windows.key.pause")
            case .menu: loc("shortcut.windows.key.menu")
            }
        }
    }
}

extension CommandDescriptor.WindowsShortcut.Gesture {
    var titleKey: String {
        switch self {
        case .doubleClick: locKey("shortcut.windows.gesture.doubleClick")
        case .middleClick: locKey("shortcut.windows.gesture.middleClick")
        case .rightClick: locKey("shortcut.windows.gesture.rightClick")
        case .mouseButton4: locKey("shortcut.windows.gesture.mouseButton4")
        case .mouseButton5: locKey("shortcut.windows.gesture.mouseButton5")
        case .mouseWheel: locKey("shortcut.windows.gesture.mouseWheel")
        case .clickColumnHeader: locKey("shortcut.windows.gesture.clickColumnHeader")
        case .dragColumnHeader: locKey("shortcut.windows.gesture.dragColumnHeader")
        case .doubleClickColumnDivider: locKey("shortcut.windows.gesture.doubleClickColumnDivider")
        case .columnHeaderMenu: locKey("shortcut.windows.gesture.columnHeaderMenu")
        case .clickGroupHeader: locKey("shortcut.windows.gesture.clickGroupHeader")
        case .dragTabOut: locKey("shortcut.windows.gesture.dragTabOut")
        case .dragPin: locKey("shortcut.windows.gesture.dragPin")
        case .recentLocationsMenu: locKey("shortcut.windows.gesture.recentLocationsMenu")
        }
    }
}
