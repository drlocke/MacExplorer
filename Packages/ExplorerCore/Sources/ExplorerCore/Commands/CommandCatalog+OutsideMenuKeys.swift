import Foundation

// Appendix A §3.1–§3.3: the keys handled outside menus (responders, text fields, dialogs and
// secondary windows) as data, and the keyboard alternative matrix of A11Y-G040. Where a
// Command ID exists, the key is also a binding of that command in the presets.

extension CommandCatalog {
    /// A key (or key family) handled by responders, text fields, dialogs or secondary windows.
    public struct OutsideMenuKey: Identifiable, Hashable, Sendable {
        /// A stable identifier of the row.
        public let id: String
        /// The chords of the row (empty for type-ahead, which takes every printable character).
        public let chords: [KeyChord]
        /// The focus scopes the row applies to.
        public let scopes: [KeyShortcut.Scope]
        /// The commands the keys invoke, if any.
        public let commands: [CommandID]
        /// The research feature IDs.
        public let featureIDs: [String]
        let descriptionKey: String

        /// The localized description of what the keys do.
        public var description: String { locDynamic(descriptionKey) }
    }

    /// Every row of Appendix A §3.1 (browser views), §3.2 (text fields) and §3.3 (dialogs,
    /// secondary windows and panels).
    public static let outsideMenuKeys: [OutsideMenuKey] = makeOutsideMenuKeys()

    /// The rows that use `chord` (the chord reuse of Appendix A §3.4 across scopes).
    public static func outsideMenuKeys(using chord: KeyChord) -> [OutsideMenuKey] {
        outsideMenuKeys.filter { $0.chords.contains(chord) }
    }

    private static func makeOutsideMenuKeys() -> [OutsideMenuKey] {
        typealias C = KeyChord
        func row(_ id: String, _ key: String, _ chords: [KeyChord], _ scopes: [KeyShortcut.Scope], _ commands: [CommandID], _ features: [String]) -> OutsideMenuKey {
            OutsideMenuKey(id: id, chords: chords, scopes: scopes, commands: commands, featureIDs: features, descriptionKey: key)
        }
        let arrows: [C] = [C(.upArrow), C(.downArrow), C(.leftArrow), C(.rightArrow)]
        let leftRight: [C] = [C(.leftArrow), C(.rightArrow)]
        return [
            // §3.1 browser views
            row("openSelection", locKey("shortcut.outside.openSelection"), [C(.return), C(.enter)], [.itemList, .navigationTree], [.fileOpen, .fileRename], ["CMD-351", "CMD-196", "VIEW-195", "NAV-094", "PANE-022", "CMD-284"]),
            row("openWithCommandDown", locKey("shortcut.outside.openWithCommandDown"), [C(.downArrow, [.command])], [.itemList, .navigationTree], [.fileOpen], ["NAV-094", "NAV-102"]),
            row("up", locKey("shortcut.outside.up"), [C(.upArrow, [.command])], [.itemList, .navigationTree, .tabStrip, .breadcrumb], [.goUp], ["CMD-307", "NAV-072"]),
            row("backForward", locKey("shortcut.outside.backForward"), [C(.leftArrow, [.command]), C(.rightArrow, [.command])], [.itemList, .navigationTree, .tabStrip, .breadcrumb], [.goBack, .goForward], ["CMD-302", "CMD-305"]),
            row("deleteGoesBack", locKey("shortcut.outside.deleteGoesBack"), [C(.delete)], [.itemList, .navigationTree], [.goBack], ["NAV-091", "CMD-302"]),
            row("forwardDelete", locKey("shortcut.outside.forwardDelete"), [C(.forwardDelete)], [.itemList, .navigationTree], [.fileMoveToTrash, .fileDeletePermanently], ["CMD-008", "CMD-309", "OPS-075", "CMD-284"]),
            row("shiftForwardDelete", locKey("shortcut.outside.shiftForwardDelete"), [C(.forwardDelete, [.shift])], [.itemList, .navigationTree], [.fileDeletePermanently], ["CMD-335", "OPS-076"]),
            row("space", locKey("shortcut.outside.space"), [C(.space)], [.itemList, .navigationTree], [.fileQuickLook], ["CMD-364", "MAC-G001", "MAC-G005"]),
            row("optionSpace", locKey("shortcut.outside.optionSpace"), [C(.space, [.option])], [.itemList], [.selectToggleFocused, .fileQuickLookFullScreen], ["CMD-308", "VIEW-186", "MAC-G005"]),
            row("shiftSpace", locKey("shortcut.outside.shiftSpace"), [C(.space, [.shift])], [.itemList], [.selectToggleFocused], ["MAC-G005"]),
            row("optionReturn", locKey("shortcut.outside.optionReturn"), [C(.return, [.option])], [.itemList, .navigationTree, .tabStrip], [.fileProperties], ["CMD-301", "PANE-106"]),
            row("arrows", locKey("shortcut.outside.arrows"), arrows, [.itemList], [.viewExpandFolder, .viewCollapseFolder], ["VIEW-184", "VIEWS-G231"]),
            row("shiftArrows", locKey("shortcut.outside.shiftArrows"), arrows.map { C($0.key, [.shift]) }, [.itemList, .navigationTree], [], ["CMD-334", "VIEW-185"]),
            row("optionArrows", locKey("shortcut.outside.optionArrows"), arrows.map { C($0.key, [.option]) }, [.itemList], [.viewExpandAllSubfolders, .viewCollapseAllFolders], ["CMD-308", "VIEW-186", "VIEWS-G231", "VIEWS-G232"]),
            row("homeEnd", locKey("shortcut.outside.homeEnd"), [C(.home), C(.end)], [.itemList, .navigationTree], [], ["CMD-324", "CMD-331", "VIEW-184", "PANE-060"]),
            row("shiftHomeEnd", locKey("shortcut.outside.shiftHomeEnd"), [C(.home, [.shift]), C(.end, [.shift])], [.itemList], [], ["CMD-365"]),
            row("pageUpDown", locKey("shortcut.outside.pageUpDown"), [C(.pageUp), C(.pageDown), C(.pageUp, [.shift]), C(.pageDown, [.shift])], [.itemList, .navigationTree], [], ["CMD-362", "CMD-365", "A11Y-G041"]),
            row("typeAhead", locKey("shortcut.outside.typeAhead"), [], [.itemList, .navigationTree, .tabStrip], [], ["CMD-363", "NAV-093", "SRCH-006", "VIEW-187", "MENUS-G8", "MENUS-G11", "A11Y-G025"]),
            row("treeExpandCollapse", locKey("shortcut.outside.treeExpandCollapse"), [C(.rightArrow), C(.leftArrow)], [.navigationTree], [.navExpand, .navCollapse], ["CMD-332", "CMD-333", "PANE-022"]),
            row("treeRecursive", locKey("shortcut.outside.treeRecursive"), [C(.rightArrow, [.option]), C(.leftArrow, [.option])], [.navigationTree], [.navExpandAll, .navCollapseAll], ["CMD-359", "PANE-023"]),
            row("treeKeypad", locKey("shortcut.outside.treeKeypad"), [C(.keypad(.multiply)), C(.keypad(.plus)), C(.keypad(.minus))], [.navigationTree], [.navExpandAll, .navExpand, .navCollapse], ["CMD-359", "CMD-360", "MENUS-G13"]),
            row("groupHeader", locKey("shortcut.outside.groupHeader"), leftRight + [C(.space), C(.return)], [.groupHeader], [.groupCollapse, .groupSelectAll], ["CMD-290", "VIEW-052", "A11Y-G006"]),
            row("sectionHeader", locKey("shortcut.outside.sectionHeader"), leftRight, [.sectionHeader], [], ["PANE-040", "A11Y-G010"]),
            row("tabStrip", locKey("shortcut.outside.tabStrip"), leftRight + [C(.space), C(.return)], [.tabStrip], [], ["TAB-015"]),
            row("breadcrumb", locKey("shortcut.outside.breadcrumb"), leftRight + [C(.space), C(.return), C(.downArrow)], [.breadcrumb], [.addressEdit], ["NAV-012", "NAV-095"]),
            row("commandBar", locKey("shortcut.outside.commandBar"), leftRight + [C(.space), C(.return), C(.downArrow)], [.commandBar], [], ["CMD-001", "A11Y-G011"]),
            row("contextMenu", locKey("shortcut.outside.contextMenu"), [C(.function(10), [.shift]), C(.menu), C(.return, [.control]), C("m", [.shift, .command])], [.itemList, .navigationTree, .tabStrip, .breadcrumb, .groupHeader], [.windowShowContextMenu], ["CMD-336", "CMD-366", "VIEW-192", "A11Y-G045", "MENUS-G16"]),
            row("focusCycle", locKey("shortcut.outside.focusCycle"), [C(.function(6)), C(.function(6), [.shift])], [.window], [.windowFocusNextArea, .windowFocusPreviousArea], ["CMD-329", "NAV-092", "PANE-038", "A11Y-G047"]),
            row("keyViewLoop", locKey("shortcut.outside.keyViewLoop"), [C(.tab), C(.tab, [.shift])], [.window], [.windowFocusNextArea, .windowFocusPreviousArea], ["NAV-092", "A11Y-G047", "MENUS-G20"]),
            row("escape", locKey("shortcut.outside.escape"), [C(.escape)], [.itemList, .navigationTree], [.viewStop], ["CMD-003", "CMD-349", "NAV-022", "A11Y-G046", "OPS-003", "VIEW-141"]),
            row("moveTab", locKey("shortcut.outside.moveTab"), [C(.pageUp, [.control, .shift]), C(.pageDown, [.control, .shift])], [.window], [.tabMoveLeft, .tabMoveRight], ["A11Y-G043"]),
            // §3.2 text fields
            row("renameCommit", locKey("shortcut.outside.renameCommit"), [C(.return)], [.renameField], [], ["CMD-006", "OPS-085", "OPS-088", "OPS-089"]),
            row("renameCancel", locKey("shortcut.outside.renameCancel"), [C(.escape), C(".", [.command])], [.renameField], [], ["OPS-085"]),
            row("renameNext", locKey("shortcut.outside.renameNext"), [C(.tab), C(.tab, [.shift])], [.renameField], [], ["CMD-006", "CMD-367", "OPS-085", "OPS-G003"]),
            row("renameRejected", locKey("shortcut.outside.renameRejected"), [C(.return, [.option]), C(.return, [.control]), C(.tab, [.option])], [.renameField], [], ["MENUS-G9", "OPS-G001"]),
            row("renameTabSwitch", locKey("shortcut.outside.renameTabSwitch"), [C(.tab, [.control]), C(.tab, [.control, .shift])], [.renameField], [.tabNext, .tabPrevious], ["TAB-013"]),
            row("addressGo", locKey("shortcut.outside.addressGo"), [C(.return)], [.addressField], [], ["NAV-032", "NAV-046", "NAV-047", "CMD-368"]),
            row("addressNewTabOrWindow", locKey("shortcut.outside.addressNewTabOrWindow"), [C(.return, [.command]), C(.return, [.option, .command])], [.addressField], [.fileOpenInNewTab, .fileOpenInNewWindow], ["NAV-032"]),
            row("addressReveal", locKey("shortcut.outside.addressReveal"), [C(.return, [.option])], [.addressField], [], ["NAV-032", "NAV-046"]),
            row("addressRevert", locKey("shortcut.outside.addressRevert"), [C(.escape)], [.addressField], [], ["NAV-032", "NAV-060"]),
            row("addressSuggestions", locKey("shortcut.outside.addressSuggestions"), [C(.downArrow), C(.upArrow), C(.return)], [.addressField], [], ["NAV-060"]),
            row("addressHistory", locKey("shortcut.outside.addressHistory"), [C(.downArrow, [.option]), C(.function(4))], [.addressField], [.addressShowHistory], ["NAV-063"]),
            row("addressCompletion", locKey("shortcut.outside.addressCompletion"), [C(.rightArrow), C(.tab)], [.addressField], [], ["NAV-061", "NAV-066"]),
            row("addressDeleteWord", locKey("shortcut.outside.addressDeleteWord"), [C(.delete, [.option])], [.addressField], [], ["CMD-368"]),
            row("searchRun", locKey("shortcut.outside.searchRun"), [C(.return)], [.searchField], [], ["SRCH-003"]),
            row("searchEscape", locKey("shortcut.outside.searchEscape"), [C(.escape)], [.searchField], [.searchClose], ["SRCH-004", "CMD-143"]),
            row("searchSuggestions", locKey("shortcut.outside.searchSuggestions"), [C(.downArrow), C(.upArrow), C(.return)], [.searchField], [], ["SRCH-005", "SRCH-084", "SRCH-088", "SEARCH-G017"]),
            row("searchRemoveHistoryEntry", locKey("shortcut.outside.searchRemoveHistoryEntry"), [C(.forwardDelete), C(.delete)], [.searchField], [], ["SRCH-085"]),
            row("searchInNewTab", locKey("shortcut.outside.searchInNewTab"), [C(.return, [.command])], [.searchField], [.searchInNewTab], ["SRCH-109"]),
            // §3.3 dialogs, secondary windows and panels
            row("dialogDefaultCancel", locKey("shortcut.outside.dialogDefaultCancel"), [C(.return), C(.escape), C(".", [.command])], [.dialog], [], ["CMD-458", "NAV-022"]),
            row("conflictChoices", locKey("shortcut.outside.conflictChoices"), [C("r", [.command]), C("s", [.command]), C("l", [.command])], [.dialog], [], ["OPS-059", "A11Y-G013"]),
            row("dialogCheckBox", locKey("shortcut.outside.dialogCheckBox"), [C(.space)], [.dialog], [], ["OPS-060", "CMD-455", "A11Y-G014"]),
            row("errorChoices", locKey("shortcut.outside.errorChoices"), [C("t", [.command]), C("s", [.command])], [.dialog], [], ["OPS-065"]),
            row("propertiesTabs", locKey("shortcut.outside.propertiesTabs"), [C(.tab, [.control]), C(.tab, [.control, .shift]), C("]", [.shift, .command]), C("[", [.shift, .command])], [.properties], [], ["CMD-451", "PANE-107", "A11Y-G015"]),
            row("propertiesTabNumbers", locKey("shortcut.outside.propertiesTabNumbers"), (1...9).map { C(Character(String($0)), [.command]) }, [.properties], [], ["CMD-452", "A11Y-G015"]),
            row("propertiesButtons", locKey("shortcut.outside.propertiesButtons"), [C(.return), C(.escape), C("w", [.command])], [.properties], [], ["PANE-107"]),
            row("fileOperations", locKey("shortcut.outside.fileOperations"), [C(.escape), C(.space)], [.fileOperations], [], ["A11Y-G012", "OPS-044"]),
            row("quickLook", locKey("shortcut.outside.quickLook"), arrows + [C(.space), C(.escape), C("w", [.command]), C(.return, [.command]), C("+", [.command]), C("-", [.command])], [.quickLook], [], ["MAC-G003", "MAC-G005", "MAC-G006", "A11Y-G017"]),
            row("slideShow", locKey("shortcut.outside.slideShow"), leftRight + [C(.space), C(.escape)], [.slideShow], [], ["CMD-145"]),
            row("mediaPlayPause", locKey("shortcut.outside.mediaPlayPause"), [C(.space)], [.mediaPreview], [], ["PANE-087", "A11Y-G101", "A11Y-G120"]),
            row("dragCancel", locKey("shortcut.outside.dragCancel"), [C(.escape)], [.drag], [], ["CMD-412", "OPS-037", "NAV-G010"]),
            row("dragSpring", locKey("shortcut.outside.dragSpring"), [C(.space)], [.drag], [], ["CMD-406", "PANE-027", "NAV-G014", "A11Y-G064"]),
        ]
    }

    // MARK: A11Y-G040 keyboard alternative matrix

    /// One row of the keyboard alternative matrix for mouse-only interactions (A11Y-G040).
    public struct KeyboardAlternative: Identifiable, Hashable, Sendable {
        /// "K1" … "K34".
        public let id: String
        /// The commands named in the row (empty for K24, K27, K30, K32).
        public let commands: [CommandID]
        /// The keys the row names, each with the command it must invoke in the Windows preset.
        public let keys: [EffectiveShortcutResolver.Binding]
        /// The related feature IDs.
        public let featureIDs: [String]
        /// The path VoiceOver and Switch Control users take besides the commands, `nil` when the
        /// row has none of its own.
        public let assistivePath: AssistivePath?

        /// A row.
        public init(id: String, commands: [CommandID], keys: [EffectiveShortcutResolver.Binding], featureIDs: [String], assistivePath: AssistivePath? = nil) {
            self.id = id
            self.commands = commands
            self.keys = keys
            self.featureIDs = featureIDs
            self.assistivePath = assistivePath
        }
    }

    /// An assistive-technology path of a keyboard alternative row (A11Y-G040).
    public enum AssistivePath: Hashable, Sendable {
        /// The splitter is an adjustable element: VoiceOver's and Switch Control's increment and
        /// decrement actions change the pane width by `step` points (K20, PANE-069, PANE-081).
        case adjustableSplitter(step: Double)
    }

    /// The pane-width step of the splitters' increment and decrement actions (K20).
    public static let splitterAccessibilityStep = 10.0

    /// The rows K1–K34 of A11Y-G040.
    public static let keyboardAlternatives: [KeyboardAlternative] = makeKeyboardAlternatives()

    private static func makeKeyboardAlternatives() -> [KeyboardAlternative] {
        func key(_ command: CommandID, _ chord: KeyChord, _ scope: KeyShortcut.Scope = .window) -> EffectiveShortcutResolver.Binding {
            EffectiveShortcutResolver.Binding(command: command, shortcut: KeyShortcut(chord, scope: scope))
        }
        func row(_ id: String, _ commands: [CommandID], _ keys: [EffectiveShortcutResolver.Binding], _ features: [String],
                 assistivePath: AssistivePath? = nil) -> KeyboardAlternative {
            KeyboardAlternative(id: id, commands: commands, keys: keys, featureIDs: features, assistivePath: assistivePath)
        }
        let sortKeys: [CommandID] = [.sortByName, .sortByDateModified, .sortByType, .sortBySize, .sortByDateCreated, .sortByTags, .sortByDateAdded]
        return [
            row("K1", [.selectAll, .selectNone, .selectInvert, .selectToggleFocused],
                [key(.selectAll, KeyChord("a", [.command])), key(.selectNone, KeyChord("a", [.option, .command])),
                 key(.selectInvert, KeyChord("a", [.option, .shift, .command])), key(.selectToggleFocused, KeyChord(.space, [.option]), .itemList)],
                ["VIEW-183", "VIEW-185", "VIEW-186", "A11Y-G041"]),
            row("K2", [.selectToggleFocused], [key(.selectToggleFocused, KeyChord(.space, [.option]), .itemList)], ["VIEW-181", "VIEW-186"]),
            row("K3", [.editCut, .editPaste, .editMoveTo, .editMoveItemHere],
                [key(.editCut, KeyChord("x", [.command])), key(.editPaste, KeyChord("v", [.command])), key(.editMoveItemHere, KeyChord("v", [.option, .command]))],
                ["OPS-002", "OPS-004", "OPS-017"]),
            row("K4", [.editCopy, .editPaste, .editCopyTo], [key(.editCopy, KeyChord("c", [.command])), key(.editPaste, KeyChord("v", [.command]))], ["OPS-018"]),
            row("K5", [.editPasteAlias, .fileCreateAlias], [key(.editPasteAlias, KeyChord("v", [.control, .command])), key(.fileCreateAlias, KeyChord("a", [.control, .command]))], ["OPS-009", "OPS-101"]),
            row("K6", [.editPaste, .editMoveItemHere, .editPasteAlias], [], ["OPS-025", "A11Y-G045"]),
            row("K7", [.editMoveTo, .editCopyTo], [], ["OPS-027", "OPS-028", "OPS-029", "A11Y-G042"]),
            row("K8", [.fileOpenWith], [], ["OPS-031"]),
            row("K9", [.fileMoveToTrash, .editMoveTo], [key(.fileMoveToTrash, KeyChord(.delete, [.command])), key(.fileMoveToTrash, KeyChord(.forwardDelete), .browser)], ["OPS-033"]),
            row("K10", [.tabMoveLeft, .tabMoveRight], [key(.tabMoveLeft, KeyChord(.pageUp, [.control, .shift])), key(.tabMoveRight, KeyChord(.pageDown, [.control, .shift]))], ["TAB-016", "A11Y-G043"]),
            row("K11", [.tabMoveToNewWindow, .tabMergeAllWindows], [], ["TAB-017", "TAB-018", "TAB-081"]),
            row("K12", [.navMovePinUp, .navMovePinDown], [], ["PANE-028", "PANE-030", "A11Y-G043"]),
            row("K13", [.columnMoveLeft, .columnMoveRight, .columnChooseDetails], [], ["VIEW-022", "VIEW-024", "A11Y-G043"]),
            row("K14", [.columnChooseDetails, .columnSizeToFit, .columnSizeAllToFit], [key(.columnSizeAllToFit, KeyChord("+", [.control]))], ["VIEW-025", "VIEW-026", "A11Y-G044"]),
            row("K15", [.columnSizeToFit, .windowShowContextMenu], [key(.windowShowContextMenu, KeyChord("m", [.shift, .command]))], ["VIEW-026"]),
            row("K16", sortKeys + [.sortByColumn, .sortAscending, .sortDescending],
                sortKeys.enumerated().map { key($0.element, KeyChord(Character(String($0.offset + 1)), [.control, .option, .command])) },
                ["VIEW-040", "VIEW-041"]),
            row("K17", [.columnFilter], [], ["VIEW-060", "VIEW-061", "VIEW-062", "VIEW-063", "VIEW-064", "VIEW-065"]),
            row("K18", [.groupCollapse, .groupCollapseAll, .groupExpandAll],
                [key(.groupCollapse, KeyChord(.leftArrow), .groupHeader), key(.groupCollapse, KeyChord(.rightArrow), .groupHeader),
                 key(.groupCollapseAll, KeyChord(.leftArrow, [.control, .command])), key(.groupExpandAll, KeyChord(.rightArrow, [.control, .command]))],
                ["VIEW-052", "A11Y-G006"]),
            row("K19", [.addressEdit], [], ["NAV-012", "NAV-095", "A11Y-G011"]),
            // K20 (drag a pane splitter): the D-56 pane-width commands (View ▸ Navigation Pane ▸
            // and View ▸ Pane Width, 20 pt steps, no default keys, assignable in Settings ▸
            // Keyboard), plus the adjustable splitters for VoiceOver and Switch Control.
            row("K20", [.viewNavigationPaneWider, .viewNavigationPaneNarrower, .viewSidePaneWider, .viewSidePaneNarrower], [],
                ["PANE-069", "PANE-081", "D-56"], assistivePath: .adjustableSplitter(step: splitterAccessibilityStep)),
            row("K21", [.fileOpenInNewTab, .fileOpenInNewWindow],
                [key(.fileOpenInNewTab, KeyChord(.return, [.command])), key(.fileOpenInNewWindow, KeyChord(.return, [.option, .command]))],
                ["TAB-027", "TAB-028", "TAB-032"]),
            row("K22", [.tabClose, .windowShowContextMenu], [key(.tabClose, KeyChord("w", [.command])), key(.windowShowContextMenu, KeyChord("m", [.shift, .command]))], ["TAB-004", "A11Y-G046"]),
            row("K23", [.tabClose], [key(.tabClose, KeyChord("w", [.command]))], ["A11Y-G046"]),
            row("K24", [], [], ["PANE-053", "A11Y-G010"]),
            row("K25", [.viewDetailsPane], [key(.viewDetailsPane, KeyChord("i", [.option, .command]))], ["VIEW-170", "VIEW-171", "VIEW-172", "A11Y-G046"]),
            row("K26", [.fileRename], [key(.fileRename, KeyChord(.function(2)))], ["OPS-083", "A11Y-G065"]),
            row("K27", [], [], ["PANE-027", "A11Y-G064"]),
            row("K28", [.goBack, .goForward, .goUp],
                [key(.goBack, KeyChord("[", [.command])), key(.goForward, KeyChord("]", [.command])),
                 key(.goBack, KeyChord(.leftArrow, [.command]), .browser), key(.goForward, KeyChord(.rightArrow, [.command]), .browser),
                 key(.goUp, KeyChord(.upArrow, [.command]), .browser)],
                ["NAV-101"]),
            row("K29", [.navExpandAll, .viewExpandAllSubfolders, .groupExpandAll],
                [key(.navExpandAll, KeyChord(.rightArrow, [.option]), .navigationTree), key(.viewExpandAllSubfolders, KeyChord(.rightArrow, [.option]), .itemList),
                 key(.groupExpandAll, KeyChord(.rightArrow, [.control, .command]))],
                ["VIEW-052", "PANE-023"]),
            row("K30", [], [], ["PANE-057", "PANE-060"]),
            row("K31", [.viewZoomIn, .viewZoomOut], [key(.viewZoomIn, KeyChord("+", [.command])), key(.viewZoomOut, KeyChord("-", [.command]))], ["VIEW-011"]),
            row("K32", [], [], []),
            row("K33", [.editCopy], [key(.editCopy, KeyChord("c", [.command]))], ["OPS-034"]),
            row("K34", [.editPaste], [key(.editPaste, KeyChord("v", [.command]))], ["OPS-035", "OPS-007"]),
        ]
    }
}
