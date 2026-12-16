import Carbon
import ExplorerCore
import Foundation

/// A physical key chord: the virtual key code of the key and the modifiers (MENUS-G3, MENUS-G15).
public struct PhysicalChord: Hashable, Sendable, CustomStringConvertible {
    /// The virtual key code (`kVK_ANSI_1` = 18 …).
    public var keyCode: UInt16
    public var modifiers: KeyChord.Modifiers

    public init(keyCode: UInt16, modifiers: KeyChord.Modifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// A chord from Carbon modifier masks (`CopySymbolicHotKeys`: cmdKey 0x100, shiftKey 0x200,
    /// optionKey 0x800, controlKey 0x1000, fn 0x20000).
    public init(keyCode: UInt16, carbonModifiers: UInt32) {
        var modifiers: KeyChord.Modifiers = []
        if carbonModifiers & 0x100 != 0 { modifiers.insert(.command) }
        if carbonModifiers & 0x200 != 0 { modifiers.insert(.shift) }
        if carbonModifiers & 0x800 != 0 { modifiers.insert(.option) }
        if carbonModifiers & 0x1000 != 0 { modifiers.insert(.control) }
        if carbonModifiers & 0x20000 != 0 { modifiers.insert(.function) }
        self.init(keyCode: keyCode, modifiers: modifiers)
    }

    /// A chord from `NSEvent.ModifierFlags` raw values, as stored in `AppleSymbolicHotKeys`
    /// (shift 0x20000, control 0x40000, option 0x80000, command 0x100000, function 0x800000).
    public init(keyCode: UInt16, eventModifierFlags: UInt) {
        var modifiers: KeyChord.Modifiers = []
        if eventModifierFlags & 0x20000 != 0 { modifiers.insert(.shift) }
        if eventModifierFlags & 0x40000 != 0 { modifiers.insert(.control) }
        if eventModifierFlags & 0x80000 != 0 { modifiers.insert(.option) }
        if eventModifierFlags & 0x100000 != 0 { modifiers.insert(.command) }
        if eventModifierFlags & 0x800000 != 0 { modifiers.insert(.function) }
        self.init(keyCode: keyCode, modifiers: modifiers)
    }

    public var description: String { "\(modifiers.glyphs)#\(keyCode)" }
}

/// One system (symbolic) hot key.
public struct SymbolicHotKey: Sendable, Hashable {
    /// The symbolic hot key identifier (118 = Switch to Desktop 1), when it could be determined.
    public var id: Int?
    public var chord: PhysicalChord
    public var isEnabled: Bool

    public init(id: Int?, chord: PhysicalChord, isEnabled: Bool) {
        self.id = id
        self.chord = chord
        self.isEnabled = isEnabled
    }

    /// The localized name of a known hot key ("Switch to Desktop 1" / „Zu Schreibtisch 1 wechseln“).
    public var name: String? { id.flatMap(SystemShortcutService.name(forHotKeyID:)) }
}

/// How a binding collides with a system hot key (MENUS-G15).
public enum SystemShortcutConflict: Sendable, Hashable {
    /// An enabled, known system shortcut: the key never reaches the app.
    case hard(hotKeyID: Int, name: String)
    /// A system shortcut that exists but is switched off (`⌃1`…`⌃9`, `⌃Space`, `⌥⌘8`).
    case latent(hotKeyID: Int?)
    /// An enabled system shortcut without a known name (soft warning only).
    case unknownOwner

    /// The Settings ▸ Keyboard badge: "macOS: Switch to Desktop 1 (on)", "macOS shortcut,
    /// currently off", "May be reserved by macOS".
    public var badge: String {
        switch self {
        case .hard(_, let name): loc("shortcuts.badge.hard \(name)")
        case .latent: loc("shortcuts.badge.latent")
        case .unknownOwner: loc("shortcuts.badge.unknownOwner")
        }
    }

    /// Whether the binding cannot work while the system shortcut stays as it is.
    public var blocksBinding: Bool {
        if case .hard = self { return true }
        return false
    }
}

/// A raw entry of `CopySymbolicHotKeys`.
public struct SymbolicHotKeyRecord: Sendable, Hashable {
    public var keyCode: UInt16
    public var carbonModifiers: UInt32
    public var isEnabled: Bool

    public init(keyCode: UInt16, carbonModifiers: UInt32, isEnabled: Bool) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
        self.isEnabled = isEnabled
    }
}

/// The two sources of system hot keys; tests inject fixture dictionaries.
public protocol SymbolicHotKeysSource: Sendable {
    /// The effective hot keys (`CopySymbolicHotKeys`), including the defaults that are not in
    /// the preferences.
    func effectiveHotKeys() -> [SymbolicHotKeyRecord]
    /// The raw `AppleSymbolicHotKeys` dictionary of `com.apple.symbolichotkeys` (identifiers,
    /// chords, enabled flags of the entries the user or the system changed).
    func preferenceEntries() -> Any?
}

/// The production source: HIToolbox and the user's preferences. It only reads; the app never
/// writes `com.apple.symbolichotkeys` (MENUS-G15).
public struct SystemSymbolicHotKeysSource: SymbolicHotKeysSource {
    private let preferences: any SystemPreferencesStore

    public init(preferences: any SystemPreferencesStore = CFPreferencesStore()) {
        self.preferences = preferences
    }

    public func effectiveHotKeys() -> [SymbolicHotKeyRecord] {
        var array: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&array) == noErr, let list = array?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return list.compactMap { entry in
            guard let code = PreferenceValue.int(entry[kHISymbolicHotKeyCode as String]), (0...0xFFFF).contains(code) else { return nil }
            let modifiers = PreferenceValue.int(entry[kHISymbolicHotKeyModifiers as String]) ?? 0
            let enabled = PreferenceValue.bool(entry[kHISymbolicHotKeyEnabled as String]) ?? false
            return SymbolicHotKeyRecord(keyCode: UInt16(code), carbonModifiers: UInt32(truncatingIfNeeded: modifiers), isEnabled: enabled)
        }
    }

    public func preferenceEntries() -> Any? {
        preferences.value(forKey: "AppleSymbolicHotKeys", in: .symbolicHotKeys)
    }
}

/// The classified system hot keys at one moment.
public struct SystemShortcutSnapshot: Sendable, Hashable {
    public var hotKeys: [SymbolicHotKey]

    public init(hotKeys: [SymbolicHotKey]) {
        self.hotKeys = hotKeys
    }

    /// The conflict of a binding's physical chord, `nil` when no system hot key uses it.
    public func conflict(for chord: PhysicalChord) -> SystemShortcutConflict? {
        let matches = hotKeys.filter { $0.chord == chord }
        guard !matches.isEmpty else { return nil }
        if let known = matches.first(where: { $0.isEnabled && $0.name != nil }), let id = known.id, let name = known.name {
            return .hard(hotKeyID: id, name: name)
        }
        if matches.contains(where: \.isEnabled) { return .unknownOwner }
        return .latent(hotKeyID: matches.compactMap(\.id).first)
    }
}

/// Runtime detection of system shortcuts (MENUS-G15): which chords macOS takes, which are
/// reserved but switched off, and which belong to an unknown system owner.
///
/// Refreshed at launch, on app activation and on input-source changes by the caller.
public final class SystemShortcutService: Sendable {
    private let source: any SymbolicHotKeysSource

    public init(source: any SymbolicHotKeysSource = SystemSymbolicHotKeysSource()) {
        self.source = source
    }

    /// Reads and classifies the system hot keys.
    public func snapshot() -> SystemShortcutSnapshot {
        Self.snapshot(effective: source.effectiveHotKeys(), preferences: source.preferenceEntries())
    }

    /// Builds the snapshot: preference entries give identifiers and enabled flags; effective
    /// entries that are not in the preferences are identified through the built-in default
    /// chords; the rest stay without an identifier (unknown owner).
    static func snapshot(effective: [SymbolicHotKeyRecord], preferences: Any?) -> SystemShortcutSnapshot {
        let preferenceKeys = parsePreferences(preferences)
        var hotKeys: [SymbolicHotKey] = []
        var seen = Set<Int>()
        for record in effective {
            let chord = PhysicalChord(keyCode: record.keyCode, carbonModifiers: record.carbonModifiers)
            let id = preferenceKeys.first { $0.chord == chord && !seen.contains($0.id ?? -1) }?.id
                ?? defaultChords.first { $0.value == chord && !seen.contains($0.key) }?.key
            if let id { seen.insert(id) }
            hotKeys.append(SymbolicHotKey(id: id, chord: chord, isEnabled: record.isEnabled))
        }
        // Entries only present in the preferences (for example disabled ones missing from the
        // effective list) still count, so latent reservations are reported.
        for entry in preferenceKeys where !seen.contains(entry.id ?? -1) {
            if let id = entry.id { seen.insert(id) }
            hotKeys.append(entry)
        }
        return SystemShortcutSnapshot(hotKeys: hotKeys)
    }

    /// Parses `AppleSymbolicHotKeys`: `"118" = { enabled = 0; value = { parameters = (65535, 18,
    /// 262144); type = standard; }; }`. Entries without a key code (65535) or of other types are
    /// skipped; unexpected shapes never crash.
    static func parsePreferences(_ value: Any?) -> [SymbolicHotKey] {
        guard let dictionary = PreferenceValue.dictionary(value) else { return [] }
        var result: [SymbolicHotKey] = []
        for (key, rawEntry) in dictionary {
            guard let id = Int(key), let entry = PreferenceValue.dictionary(rawEntry) else { continue }
            let enabled = PreferenceValue.bool(entry["enabled"]) ?? false
            guard let valueEntry = PreferenceValue.dictionary(entry["value"]),
                  let parameters = PreferenceValue.array(valueEntry["parameters"]), parameters.count >= 3,
                  let keyCode = PreferenceValue.int(parameters[1]), (0..<0xFFFF).contains(keyCode),
                  let flags = PreferenceValue.int(parameters[2]), flags >= 0
            else { continue }
            if let type = PreferenceValue.string(valueEntry["type"]), type != "standard" { continue }
            result.append(SymbolicHotKey(id: id, chord: PhysicalChord(keyCode: UInt16(keyCode), eventModifierFlags: UInt(flags)),
                                         isEnabled: enabled))
        }
        return result.sorted { ($0.id ?? 0) < ($1.id ?? 0) }
    }

    // MARK: - Built-in identifier table

    /// The default chords of well-known symbolic hot keys (used to identify effective entries
    /// that the user never changed).
    static let defaultChords: [Int: PhysicalChord] = {
        let control: KeyChord.Modifiers = [.control]
        var table: [Int: PhysicalChord] = [
            7: PhysicalChord(keyCode: 120, modifiers: control), 8: PhysicalChord(keyCode: 99, modifiers: control),
            9: PhysicalChord(keyCode: 118, modifiers: control), 10: PhysicalChord(keyCode: 96, modifiers: control),
            11: PhysicalChord(keyCode: 97, modifiers: control), 12: PhysicalChord(keyCode: 122, modifiers: control),
            13: PhysicalChord(keyCode: 98, modifiers: control), 57: PhysicalChord(keyCode: 100, modifiers: control),
            15: PhysicalChord(keyCode: 28, modifiers: [.option, .command]), 17: PhysicalChord(keyCode: 24, modifiers: [.option, .command]),
            19: PhysicalChord(keyCode: 27, modifiers: [.option, .command]), 21: PhysicalChord(keyCode: 28, modifiers: [.control, .option, .command]),
            23: PhysicalChord(keyCode: 42, modifiers: [.option, .command]), 25: PhysicalChord(keyCode: 47, modifiers: [.control, .option, .command]),
            26: PhysicalChord(keyCode: 43, modifiers: [.control, .option, .command]),
            27: PhysicalChord(keyCode: 50, modifiers: [.command]), 51: PhysicalChord(keyCode: 50, modifiers: [.option, .command]),
            28: PhysicalChord(keyCode: 20, modifiers: [.shift, .command]), 29: PhysicalChord(keyCode: 20, modifiers: [.control, .shift, .command]),
            30: PhysicalChord(keyCode: 21, modifiers: [.shift, .command]), 31: PhysicalChord(keyCode: 21, modifiers: [.control, .shift, .command]),
            184: PhysicalChord(keyCode: 23, modifiers: [.shift, .command]),
            32: PhysicalChord(keyCode: 126, modifiers: [.control, .function]), 33: PhysicalChord(keyCode: 125, modifiers: [.control, .function]),
            36: PhysicalChord(keyCode: 103, modifiers: [.function]),
            52: PhysicalChord(keyCode: 2, modifiers: [.option, .command]),
            59: PhysicalChord(keyCode: 96, modifiers: [.command]), 162: PhysicalChord(keyCode: 96, modifiers: [.option, .command]),
            60: PhysicalChord(keyCode: 49, modifiers: control), 61: PhysicalChord(keyCode: 49, modifiers: [.control, .option]),
            64: PhysicalChord(keyCode: 49, modifiers: [.command]), 65: PhysicalChord(keyCode: 49, modifiers: [.option, .command]),
            79: PhysicalChord(keyCode: 123, modifiers: [.control, .function]), 81: PhysicalChord(keyCode: 124, modifiers: [.control, .function]),
            98: PhysicalChord(keyCode: 44, modifiers: [.shift, .command]),
        ]
        // Switch to Desktop 1…10: ⌃1…⌃9, ⌃0.
        let digitKeyCodes: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25, 29]
        for (offset, code) in digitKeyCodes.enumerated() {
            table[118 + offset] = PhysicalChord(keyCode: code, modifiers: control)
        }
        return table
    }()

    /// The catalog keys of the known hot key names.
    static let nameKeys: [Int: String] = [
        7: locKey("shortcuts.system.focusMenuBar"), 8: locKey("shortcuts.system.focusDock"),
        9: locKey("shortcuts.system.focusWindow"), 10: locKey("shortcuts.system.focusToolbar"),
        11: locKey("shortcuts.system.focusFloatingWindow"), 12: locKey("shortcuts.system.keyboardAccess"),
        13: locKey("shortcuts.system.tabMovesFocus"), 57: locKey("shortcuts.system.focusStatusMenus"),
        15: locKey("shortcuts.system.zoomToggle"), 17: locKey("shortcuts.system.zoomIn"), 19: locKey("shortcuts.system.zoomOut"),
        21: locKey("shortcuts.system.invertColors"), 23: locKey("shortcuts.system.imageSmoothing"),
        25: locKey("shortcuts.system.increaseContrast"), 26: locKey("shortcuts.system.decreaseContrast"),
        27: locKey("shortcuts.system.focusNextWindow"), 51: locKey("shortcuts.system.focusDrawer"),
        28: locKey("shortcuts.system.screenshotFile"), 29: locKey("shortcuts.system.screenshotClipboard"),
        30: locKey("shortcuts.system.selectionFile"), 31: locKey("shortcuts.system.selectionClipboard"),
        184: locKey("shortcuts.system.screenshotOptions"),
        32: locKey("shortcuts.system.missionControl"), 34: locKey("shortcuts.system.missionControl"),
        33: locKey("shortcuts.system.applicationWindows"), 35: locKey("shortcuts.system.applicationWindows"),
        36: locKey("shortcuts.system.showDesktop"), 37: locKey("shortcuts.system.showDesktop"),
        52: locKey("shortcuts.system.dockHiding"), 59: locKey("shortcuts.system.voiceOver"),
        162: locKey("shortcuts.system.accessibilityShortcuts"),
        60: locKey("shortcuts.system.previousInputSource"), 61: locKey("shortcuts.system.nextInputSource"),
        64: locKey("shortcuts.system.spotlight"), 65: locKey("shortcuts.system.finderSearch"),
        79: locKey("shortcuts.system.spaceLeft"), 80: locKey("shortcuts.system.spaceLeft"),
        81: locKey("shortcuts.system.spaceRight"), 82: locKey("shortcuts.system.spaceRight"),
        98: locKey("shortcuts.system.helpMenu"), 160: locKey("shortcuts.system.launchpad"),
        163: locKey("shortcuts.system.notificationCenter"), 164: locKey("shortcuts.system.doNotDisturb"),
        190: locKey("shortcuts.system.quickNote"),
    ]

    /// The localized name of a symbolic hot key, `nil` for unknown identifiers.
    public static func name(forHotKeyID id: Int) -> String? {
        if (118...133).contains(id) { return loc("shortcuts.system.switchToDesktop \(id - 117)") }
        return nameKeys[id].map(locDynamic)
    }
}
