import Foundation

/// The two complete key-binding presets (Appendix A §1.2, CMD-000), selected with
/// `keyboard.preset`. The raw values are the `preset` field of `KeyBindings.json`.
///
/// A preset is complete: every command of ``CommandCatalog`` has an entry, either bindings or an
/// explicit "unbound" (empty list). The Finder-compatible preset differs from the Windows preset
/// exactly in the rows of the §1.2 table (↩, ⌫, ⌘1–⌘4, ⌘R, ⌘Y, ⇧⌘C, ⇧⌘T, ⌥Space/⇧Space,
/// ⌥-double-click, ⌘⌫ in the Trash, the Sort By and Group By digit order) plus `⌃⌘I` (D-50).
/// Because Finder has no such shortcuts, it also leaves Tab 5–9 (⌘5–⌘9), Reopen Closed Tab and
/// Sort By/Group By Date Created unbound (``finderDifferences``).
public enum KeyBindingPreset: String, CaseIterable, Hashable, Sendable, Codable {
    /// The Windows File Explorer bindings (default).
    case windows
    /// The Finder-compatible bindings.
    case finder

    /// The localized preset name ("Windows" / "Finder-compatible").
    public var title: String {
        switch self {
        case .windows: loc("shortcut.preset.windows")
        case .finder: loc("shortcut.preset.finder")
        }
    }

    private static let windowsTable: [CommandID: [KeyShortcut]] = makeWindowsTable()
    /// The Finder preset's entries that differ from the Windows preset.
    public static let finderDifferences: [CommandID: [KeyShortcut]] = makeFinderDifferences()
    private static let finderTable: [CommandID: [KeyShortcut]] = windowsTable.merging(finderDifferences) { _, finder in finder }

    /// The complete table of this preset: every catalog command, `[]` = explicitly unbound.
    public var table: [CommandID: [KeyShortcut]] {
        switch self {
        case .windows: Self.windowsTable
        case .finder: Self.finderTable
        }
    }

    /// The default bindings of `id` (primary first); `[]` when unbound or unknown. Aliases are resolved.
    public func bindings(for id: CommandID) -> [KeyShortcut] {
        table[CommandCatalog.canonicalID(for: id)] ?? []
    }

    /// True when the preset has an entry (bindings or explicit "unbound") for `id`.
    public func hasEntry(for id: CommandID) -> Bool {
        table[CommandCatalog.canonicalID(for: id)] != nil
    }

    /// The commands whose default bindings differ between this preset and `other`, in catalog order.
    public func differences(from other: KeyBindingPreset) -> [CommandID] {
        CommandCatalog.ids.filter { bindings(for: $0) != other.bindings(for: $0) }
    }
}

// MARK: - Preset-linked settings (Appendix B §B.2.7)

public extension KeyBindingPreset {
    /// `keyboard.deleteKeyAction`: what plain ⌫ does in the item list and tree (D-07).
    enum DeleteKeyAction: String, CaseIterable, Hashable, Sendable, Codable {
        /// ⌫ goes back (Windows preset, D-07).
        case goBack
        /// ⌫ does nothing (Finder preset).
        case nothing
    }

    /// `keyboard.commandYAction`: what ⌘Y does (MAC-G005).
    enum CommandYAction: String, CaseIterable, Hashable, Sendable, Codable {
        /// ⌘Y is Redo (Windows preset).
        case redo
        /// ⌘Y is Quick Look (Finder preset).
        case quickLook
    }

    /// `keyboard.optionDoubleClick`: what ⌥-double-click on an item does (CMD-372).
    enum OptionDoubleClickAction: String, CaseIterable, Hashable, Sendable, Codable {
        /// ⌥-double-click opens Properties (Windows preset).
        case properties
        /// ⌥-double-click opens the item and closes the window (Finder preset).
        case openAndCloseWindow
    }

    /// The settings whose defaults depend on the preset. Switching the preset sets them to the
    /// new preset's values after a confirmation. The first three are views over the bindings of
    /// `file.open`/`file.rename`, `go.back` and `edit.redo`/`file.quickLook`
    /// (``KeyBindingPreset/applying(_:to:)`` writes them as overrides); `optionDoubleClick`
    /// selects the gesture target (``KeyBindingPreset/commands(for:optionDoubleClick:)``).
    struct LinkedSettings: Hashable, Sendable, Codable {
        /// `keyboard.returnKeyRenames`: ↩ renames (Finder) instead of opening (Windows).
        public var returnKeyRenames: Bool
        /// `keyboard.deleteKeyAction`: what plain ⌫ does.
        public var deleteKeyAction: DeleteKeyAction
        /// `keyboard.commandYAction`: what ⌘Y does.
        public var commandYAction: CommandYAction
        /// `keyboard.optionDoubleClick`: what ⌥-double-click does.
        public var optionDoubleClick: OptionDoubleClickAction

        /// Linked settings.
        public init(returnKeyRenames: Bool, deleteKeyAction: DeleteKeyAction, commandYAction: CommandYAction, optionDoubleClick: OptionDoubleClickAction) {
            self.returnKeyRenames = returnKeyRenames
            self.deleteKeyAction = deleteKeyAction
            self.commandYAction = commandYAction
            self.optionDoubleClick = optionDoubleClick
        }
    }

    /// The linked-setting values of this preset (§1.5: Windows preset Open / Back / Redo /
    /// Properties; Finder-compatible Rename / nothing / Quick Look / Open and Close Window).
    var linkedSettingDefaults: LinkedSettings {
        switch self {
        case .windows:
            LinkedSettings(returnKeyRenames: false, deleteKeyAction: .goBack, commandYAction: .redo, optionDoubleClick: .properties)
        case .finder:
            LinkedSettings(returnKeyRenames: true, deleteKeyAction: .nothing, commandYAction: .quickLook, optionDoubleClick: .openAndCloseWindow)
        }
    }

    /// The linked chords (Appendix A §1.5).
    internal static let returnKey = KeyShortcut(KeyChord(.return), scope: .browser)
    internal static let keypadEnterKey = KeyShortcut(KeyChord(.enter), scope: .browser)
    internal static let deleteKey = KeyShortcut(KeyChord(.delete), scope: .browser)
    internal static let commandY = KeyShortcut(KeyChord("y", [.command]))

    /// Reads the binding-backed linked settings from effective bindings (`optionDoubleClick` is
    /// not a binding and keeps `optionDoubleClick`).
    static func linkedSettings(
        effectiveBindings bindings: (CommandID) -> [KeyShortcut],
        optionDoubleClick: OptionDoubleClickAction
    ) -> LinkedSettings {
        LinkedSettings(
            returnKeyRenames: bindings(.fileRename).contains(returnKey),
            deleteKeyAction: bindings(.goBack).contains(deleteKey) ? .goBack : .nothing,
            commandYAction: bindings(.fileQuickLook).contains(commandY) ? .quickLook : .redo,
            optionDoubleClick: optionDoubleClick
        )
    }

    /// Returns `overrides` changed so that the effective bindings express `settings`
    /// (`returnKeyRenames`, `deleteKeyAction`, `commandYAction`). Bindings that end up equal to
    /// this preset's defaults are removed from the overrides, so a switch back to the preset
    /// values leaves no override behind.
    func applying(_ settings: LinkedSettings, to overrides: [CommandID: [KeyShortcut]]) -> [CommandID: [KeyShortcut]] {
        var result = overrides
        func current(_ id: CommandID) -> [KeyShortcut] { result[id] ?? bindings(for: id) }
        func set(_ id: CommandID, _ list: [KeyShortcut]) {
            result[id] = list == bindings(for: id) ? nil : list
        }
        func adding(_ shortcuts: [KeyShortcut], to list: [KeyShortcut]) -> [KeyShortcut] {
            list + shortcuts.filter { !list.contains($0) }
        }
        func removing(_ shortcuts: [KeyShortcut], from list: [KeyShortcut]) -> [KeyShortcut] {
            list.filter { !shortcuts.contains($0) }
        }
        let returnKeys = [Self.returnKey, Self.keypadEnterKey]
        if settings.returnKeyRenames {
            set(.fileOpen, removing(returnKeys, from: current(.fileOpen)))
            set(.fileRename, adding([Self.returnKey], to: current(.fileRename)))
        } else {
            set(.fileRename, removing([Self.returnKey], from: current(.fileRename)))
            set(.fileOpen, adding(returnKeys, to: current(.fileOpen)))
        }
        switch settings.deleteKeyAction {
        case .goBack: set(.goBack, adding([Self.deleteKey], to: current(.goBack)))
        case .nothing: set(.goBack, removing([Self.deleteKey], from: current(.goBack)))
        }
        switch settings.commandYAction {
        case .redo:
            set(.fileQuickLook, removing([Self.commandY], from: current(.fileQuickLook)))
            set(.editRedo, adding([Self.commandY], to: current(.editRedo)))
        case .quickLook:
            set(.editRedo, removing([Self.commandY], from: current(.editRedo)))
            set(.fileQuickLook, adding([Self.commandY], to: current(.fileQuickLook)))
        }
        return result
    }
}

// MARK: - Mouse, trackpad and drag gestures (Appendix A §3.5)

public extension KeyBindingPreset {
    /// A pointer gesture that invokes a command (Appendix A §3.5). Gestures are not key bindings;
    /// they are listed so that the help window and "Coming from Windows" show every way to reach
    /// a command.
    enum Gesture: String, CaseIterable, Hashable, Sendable {
        case doubleClick, commandDoubleClick, optionCommandDoubleClick, optionDoubleClick, middleClick, slowClick
        case secondaryClick, mouseButton4, mouseButton5, swipeBack, swipeForward, commandScroll, pinch, forceClick
        case optionCommandDrag, dropOnTrash, clickColumnHeader, dragColumnHeader, doubleClickColumnDivider
        case hoverColumnHeaderFilter, clickGroupHeader, clickGroupChevron, optionClickGroupChevron
        case optionClickDisclosureTriangle, middleClickTab, optionClickTabCloseButton, dragTabOut
        case middleClickTabStrip, doubleClickTabStrip, clickAddressBackground, pressAndHoldBackForward
        case ejectButton, dragPinnedFolder

        /// The localized description of the gesture.
        public var title: String { locDynamic(titleKey) }

        var titleKey: String {
            switch self {
            case .doubleClick: locKey("shortcut.gesture.doubleClick")
            case .commandDoubleClick: locKey("shortcut.gesture.commandDoubleClick")
            case .optionCommandDoubleClick: locKey("shortcut.gesture.optionCommandDoubleClick")
            case .optionDoubleClick: locKey("shortcut.gesture.optionDoubleClick")
            case .middleClick: locKey("shortcut.gesture.middleClick")
            case .slowClick: locKey("shortcut.gesture.slowClick")
            case .secondaryClick: locKey("shortcut.gesture.secondaryClick")
            case .mouseButton4: locKey("shortcut.gesture.mouseButton4")
            case .mouseButton5: locKey("shortcut.gesture.mouseButton5")
            case .swipeBack: locKey("shortcut.gesture.swipeBack")
            case .swipeForward: locKey("shortcut.gesture.swipeForward")
            case .commandScroll: locKey("shortcut.gesture.commandScroll")
            case .pinch: locKey("shortcut.gesture.pinch")
            case .forceClick: locKey("shortcut.gesture.forceClick")
            case .optionCommandDrag: locKey("shortcut.gesture.optionCommandDrag")
            case .dropOnTrash: locKey("shortcut.gesture.dropOnTrash")
            case .clickColumnHeader: locKey("shortcut.gesture.clickColumnHeader")
            case .dragColumnHeader: locKey("shortcut.gesture.dragColumnHeader")
            case .doubleClickColumnDivider: locKey("shortcut.gesture.doubleClickColumnDivider")
            case .hoverColumnHeaderFilter: locKey("shortcut.gesture.hoverColumnHeaderFilter")
            case .clickGroupHeader: locKey("shortcut.gesture.clickGroupHeader")
            case .clickGroupChevron: locKey("shortcut.gesture.clickGroupChevron")
            case .optionClickGroupChevron: locKey("shortcut.gesture.optionClickGroupChevron")
            case .optionClickDisclosureTriangle: locKey("shortcut.gesture.optionClickDisclosureTriangle")
            case .middleClickTab: locKey("shortcut.gesture.middleClickTab")
            case .optionClickTabCloseButton: locKey("shortcut.gesture.optionClickTabCloseButton")
            case .dragTabOut: locKey("shortcut.gesture.dragTabOut")
            case .middleClickTabStrip: locKey("shortcut.gesture.middleClickTabStrip")
            case .doubleClickTabStrip: locKey("shortcut.gesture.doubleClickTabStrip")
            case .clickAddressBackground: locKey("shortcut.gesture.clickAddressBackground")
            case .pressAndHoldBackForward: locKey("shortcut.gesture.pressAndHoldBackForward")
            case .ejectButton: locKey("shortcut.gesture.ejectButton")
            case .dragPinnedFolder: locKey("shortcut.gesture.dragPinnedFolder")
            }
        }
    }

    /// The commands a gesture invokes (several when the direction or target decides, for example
    /// zoom in/out). `⌥`-double-click follows `optionDoubleClick` (default: this preset's value).
    func commands(for gesture: Gesture, optionDoubleClick: OptionDoubleClickAction? = nil) -> [CommandID] {
        switch gesture {
        case .doubleClick: [.fileOpen]
        case .commandDoubleClick, .middleClick: [.fileOpenInNewTab]
        case .optionCommandDoubleClick: [.fileOpenInNewWindow]
        case .optionDoubleClick:
            switch optionDoubleClick ?? linkedSettingDefaults.optionDoubleClick {
            case .properties: [.fileProperties]
            case .openAndCloseWindow: [.fileOpenAndCloseWindow]
            }
        case .slowClick: [.fileRename]
        case .secondaryClick: [.windowShowContextMenu]
        case .mouseButton4, .swipeBack: [.goBack]
        case .mouseButton5, .swipeForward: [.goForward]
        case .commandScroll, .pinch: [.viewZoomIn, .viewZoomOut]
        case .forceClick: [.fileQuickLook]
        case .optionCommandDrag: [.fileCreateAlias]
        case .dropOnTrash: [.fileMoveToTrash, .fileDeletePermanently]
        case .clickColumnHeader: [.sortByColumn, .sortAscending, .sortDescending]
        case .dragColumnHeader: [.columnMoveLeft, .columnMoveRight]
        case .doubleClickColumnDivider: [.columnSizeToFit]
        case .hoverColumnHeaderFilter: [.columnFilter]
        case .clickGroupHeader: [.groupSelectAll]
        case .clickGroupChevron: [.groupCollapse]
        case .optionClickGroupChevron: [.groupCollapseAll, .groupExpandAll]
        case .optionClickDisclosureTriangle: [.viewExpandAllSubfolders, .navExpandAll]
        case .middleClickTab: [.tabClose]
        case .optionClickTabCloseButton: [.tabCloseOthers]
        case .dragTabOut: [.tabMoveToNewWindow]
        case .middleClickTabStrip: [.tabNew]
        case .doubleClickTabStrip: [.windowZoom]
        case .clickAddressBackground: [.addressEdit]
        case .pressAndHoldBackForward: [.goHistory]
        case .ejectButton: [.driveEject]
        case .dragPinnedFolder: [.navMovePinUp, .navMovePinDown]
        }
    }

    /// The gestures that invoke `id` in this preset.
    func gestures(for id: CommandID, optionDoubleClick: OptionDoubleClickAction? = nil) -> [Gesture] {
        let canonical = CommandCatalog.canonicalID(for: id)
        return Gesture.allCases.filter { commands(for: $0, optionDoubleClick: optionDoubleClick).contains(canonical) }
    }
}
