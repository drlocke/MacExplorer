import Foundation

/// The static list of macOS system and assistive-technology chords that MacExplorer never binds
/// (Appendix A §1.3 "Static reserved list", menus research §17, MENUS-G16, MENUS-G19, MENUS-G21,
/// MENUS-G12, A11Y-G050). ExplorerModel merges it at run time with the enabled symbolic hotkeys
/// (MENUS-G15), which also supply the layout's window-cycling and drawer keys (IDs 27 and 51).
///
/// Chords are compared in their US physical form (``KeyChord/usPhysicalChord``), so `⌘?` equals
/// the reserved Help search key `⇧⌘/` on US/ABC; the only exemption is the standard Help item.
public enum ReservedChords {
    /// How strictly a reserved chord is enforced.
    public enum Severity: String, Hashable, Sendable, CaseIterable {
        /// Enabled system shortcut: the key never reaches the app. Never bound; the recorder refuses it.
        case hard
        /// Present but disabled by default (for example `⌃1` "Switch to Desktop 1"). Never bound by
        /// default; the recorder warns ("May be reserved by macOS").
        case latent
    }

    /// The system function a reserved chord belongs to.
    public enum Owner: String, Hashable, Sendable, CaseIterable {
        /// Search, input, app switching, Force Quit and screenshot shortcuts.
        case spotlight, finderSearchWindow, inputSources, appSwitcher, windowCycling, forceQuit, screenshots
        /// Session, Dock, text services, Help search and Mission Control shortcuts.
        case logOut, lockScreen, dockHiding, dictionaryLookUp, characterViewer, helpSearch, missionControl
        /// Desktop, window tiling, keyboard focus and accessibility shortcuts.
        case desktopSwitching, windowTiling, showDesktop, keyboardFocus, voiceOver, accessibilityShortcuts
        /// Accessibility shortcuts (zoom, display, keyboard, speech), and an unknown owner.
        case zoom, invertColors, contrast, fullKeyboardAccess, speakSelection, unknown

        /// The localized name shown in the recorder ("Taken by macOS (Spotlight)").
        public var title: String { locDynamic(titleKey) }

        var titleKey: String {
            switch self {
            case .spotlight: locKey("shortcut.reserved.spotlight")
            case .finderSearchWindow: locKey("shortcut.reserved.finderSearchWindow")
            case .inputSources: locKey("shortcut.reserved.inputSources")
            case .appSwitcher: locKey("shortcut.reserved.appSwitcher")
            case .windowCycling: locKey("shortcut.reserved.windowCycling")
            case .forceQuit: locKey("shortcut.reserved.forceQuit")
            case .screenshots: locKey("shortcut.reserved.screenshots")
            case .logOut: locKey("shortcut.reserved.logOut")
            case .lockScreen: locKey("shortcut.reserved.lockScreen")
            case .dockHiding: locKey("shortcut.reserved.dockHiding")
            case .dictionaryLookUp: locKey("shortcut.reserved.dictionaryLookUp")
            case .characterViewer: locKey("shortcut.reserved.characterViewer")
            case .helpSearch: locKey("shortcut.reserved.helpSearch")
            case .missionControl: locKey("shortcut.reserved.missionControl")
            case .desktopSwitching: locKey("shortcut.reserved.desktopSwitching")
            case .windowTiling: locKey("shortcut.reserved.windowTiling")
            case .showDesktop: locKey("shortcut.reserved.showDesktop")
            case .keyboardFocus: locKey("shortcut.reserved.keyboardFocus")
            case .voiceOver: locKey("shortcut.reserved.voiceOver")
            case .accessibilityShortcuts: locKey("shortcut.reserved.accessibilityShortcuts")
            case .zoom: locKey("shortcut.reserved.zoom")
            case .invertColors: locKey("shortcut.reserved.invertColors")
            case .contrast: locKey("shortcut.reserved.contrast")
            case .fullKeyboardAccess: locKey("shortcut.reserved.fullKeyboardAccess")
            case .speakSelection: locKey("shortcut.reserved.speakSelection")
            case .unknown: locKey("shortcut.reserved.unknown")
            }
        }
    }

    /// One reserved chord.
    public struct Entry: Hashable, Sendable {
        /// The chord. For entries with a ``layout`` the character is the one typed on that layout
        /// (German `´`, `ß`, `<`, `#`), not a canonical US character.
        public let chord: KeyChord
        /// Whether the chord is refused (hard) or only warned about.
        public let severity: Severity
        /// Who owns the chord (macOS, an accessibility feature …).
        public let owner: Owner
        /// `nil` for chords on every layout; a language code ("de") for chords that exist only
        /// as typed characters of that keyboard layout.
        public let layout: String?

        /// An entry; hard-reserved on every layout by default.
        public init(_ chord: KeyChord, _ severity: Severity = .hard, _ owner: Owner, layout: String? = nil) {
            self.chord = chord
            self.severity = severity
            self.owner = owner
            self.layout = layout
        }
    }

    /// A default binding that may equal a reserved chord because it is a standard system item.
    public struct Exemption: Hashable, Sendable {
        /// The command whose default binding is exempt.
        public let command: CommandID
        /// The exempt chord.
        public let chord: KeyChord
    }

    /// Exactly one exemption (MENUS-G16): the standard Help item keeps `⌘?`, which on US/ABC is
    /// the same physical chord as the Help search key `⇧⌘/`.
    public static let exemptions: [Exemption] = [Exemption(command: .helpMacExplorerHelp, chord: KeyChord("?", [.command]))]

    /// The standard AppKit items that keep their system chords in both presets and cannot be
    /// reassigned in the recorder (CMD-377, Appendix A §1.3). No other command may use these chords.
    public static let standardItems: [CommandID: KeyChord] = [
        .appSettings: KeyChord(",", [.command]),
        .appHide: KeyChord("h", [.command]),
        .appHideOthers: KeyChord("h", [.option, .command]),
        .appQuit: KeyChord("q", [.command]),
        .windowMinimize: KeyChord("m", [.command]),
        .windowMinimizeAll: KeyChord("m", [.option, .command]),
        .windowFullScreen: KeyChord("f", [.control, .command]),
        .helpMacExplorerHelp: KeyChord("?", [.command]),
    ]

    /// Every static reserved chord.
    public static let entries: [Entry] = makeEntries()

    private static func makeEntries() -> [Entry] {
        var list: [Entry] = [
            Entry(KeyChord(.space, [.command]), .hard, .spotlight),
            Entry(KeyChord(.space, [.option, .command]), .hard, .finderSearchWindow),
            Entry(KeyChord(.space, [.control]), .hard, .inputSources),
            Entry(KeyChord(.space, [.control, .option]), .hard, .inputSources),
            Entry(KeyChord(.tab, [.command]), .hard, .appSwitcher),
            Entry(KeyChord(.tab, [.shift, .command]), .hard, .appSwitcher),
            Entry(KeyChord("`", [.command]), .hard, .windowCycling),
            Entry(KeyChord("`", [.shift, .command]), .hard, .windowCycling),
            Entry(KeyChord("<", [.command]), .hard, .windowCycling, layout: "de"),
            Entry(KeyChord("´", [.command]), .hard, .windowCycling, layout: "de"),
            Entry(KeyChord("´", [.option, .command]), .hard, .windowCycling, layout: "de"),
            Entry(KeyChord(.escape, [.option, .command]), .hard, .forceQuit),
            Entry(KeyChord(.escape, [.option, .shift, .command]), .hard, .forceQuit),
            Entry(KeyChord(.escape, [.command]), .hard, .unknown),
            Entry(KeyChord(.space, [.shift, .command]), .hard, .unknown),
            Entry(KeyChord(.space, [.control, .shift, .command]), .hard, .unknown),
            Entry(KeyChord("q", [.control, .command]), .hard, .lockScreen),
            Entry(KeyChord("q", [.shift, .command]), .hard, .logOut),
            Entry(KeyChord("q", [.option, .shift, .command]), .hard, .logOut),
            Entry(KeyChord("d", [.option, .command]), .hard, .dockHiding),
            Entry(KeyChord("d", [.control, .command]), .hard, .dictionaryLookUp),
            Entry(KeyChord(.space, [.control, .command]), .hard, .characterViewer),
            Entry(KeyChord("/", [.shift, .command]), .hard, .helpSearch),
            Entry(KeyChord("ß", [.shift, .command]), .hard, .helpSearch, layout: "de"),
            Entry(KeyChord(.function(11)), .hard, .showDesktop),
            Entry(KeyChord(.function(11), [.shift]), .hard, .showDesktop),
            Entry(KeyChord(.function(5), [.command]), .hard, .voiceOver),
            Entry(KeyChord(.function(5), [.option, .command]), .hard, .accessibilityShortcuts),
            Entry(KeyChord("8", [.option, .command]), .hard, .zoom),
            Entry(KeyChord("=", [.option, .command]), .hard, .zoom),
            Entry(KeyChord("-", [.option, .command]), .hard, .zoom),
            Entry(KeyChord("ß", [.option, .command]), .hard, .zoom, layout: "de"),
            Entry(KeyChord("#", [.option, .command]), .hard, .zoom, layout: "de"),
            Entry(KeyChord(.keypad(.multiply), [.option, .command]), .hard, .zoom),
            Entry(KeyChord(.keypad(.plus), [.option, .command]), .hard, .zoom),
            Entry(KeyChord(.keypad(.minus), [.option, .command]), .hard, .zoom),
            Entry(KeyChord("8", [.control, .option, .command]), .hard, .invertColors),
            Entry(KeyChord(",", [.control, .option, .command]), .hard, .contrast),
            Entry(KeyChord(".", [.control, .option, .command]), .hard, .contrast),
            Entry(KeyChord("p", [.control, .option, .command]), .hard, .fullKeyboardAccess),
            Entry(KeyChord(.escape, [.option]), .hard, .speakSelection),
        ]
        for digit in 3...7 {
            list.append(Entry(KeyChord(Character(String(digit)), [.shift, .command]), .hard, .screenshots))
            list.append(Entry(KeyChord(Character(String(digit)), [.control, .shift, .command]), .hard, .screenshots))
        }
        for number in 1...8 {
            list.append(Entry(KeyChord(.function(number), [.control]), .hard, .keyboardFocus))
        }
        for arrow in [KeyChord.Key.upArrow, .downArrow, .leftArrow, .rightArrow] {
            list.append(Entry(KeyChord(arrow, [.control]), .hard, .missionControl))
            list.append(Entry(KeyChord(arrow, [.control, .shift]), .hard, .missionControl))
            list.append(Entry(KeyChord(arrow, [.function, .control]), .hard, .windowTiling))
            list.append(Entry(KeyChord(arrow, [.function, .control, .shift]), .hard, .windowTiling))
            list.append(Entry(KeyChord(arrow, [.function, .control, .option, .shift]), .hard, .windowTiling))
        }
        for letter: Character in ["f", "c", "r"] {
            list.append(Entry(KeyChord(letter, [.function, .control]), .hard, .windowTiling))
        }
        for digit in 0...9 {
            list.append(Entry(KeyChord(Character(String(digit)), [.control]), .latent, .desktopSwitching))
            list.append(Entry(KeyChord(.keypad(.digit(digit)), [.control]), .latent, .desktopSwitching))
        }
        for digit in 1...6 {
            list.append(Entry(KeyChord(Character(String(digit)), [.control, .option]), .latent, .desktopSwitching))
        }
        return list
    }

    /// The reserved entry for a canonical chord (layout-independent entries only), comparing US
    /// physical positions.
    public static func entry(matching chord: KeyChord) -> Entry? {
        let physical = chord.usPhysicalChord
        return entries.first { $0.layout == nil && $0.chord.usPhysicalChord == physical }
    }

    /// The reserved entry for a chord as typed on a keyboard layout (for example German `⇧⌘ß`).
    public static func entry(matchingTyped chord: KeyChord, layout: String) -> Entry? {
        entries.first { $0.layout == layout && $0.chord == chord }
            ?? entry(matching: chord)
    }

    /// True when `command` may use `chord` although it is reserved (the ``exemptions``).
    public static func isExempt(_ chord: KeyChord, for command: CommandID) -> Bool {
        exemptions.contains { $0.command == CommandCatalog.canonicalID(for: command) && $0.chord == chord }
    }

    /// The reserved entry that forbids `chord` for `command`, or `nil` when it is free or exempt.
    public static func violation(for chord: KeyChord, command: CommandID?) -> Entry? {
        if let command, isExempt(chord, for: command) { return nil }
        return entry(matching: chord)
    }
}
