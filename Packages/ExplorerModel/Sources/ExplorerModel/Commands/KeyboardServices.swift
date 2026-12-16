import AppKit
import Carbon.HIToolbox
import ExplorerCore
import ExplorerSystem
import Foundation

// MARK: - Keyboard layouts

/// The active keyboard layout (TIS input source).
public nonisolated struct KeyboardLayoutInfo: Hashable, Sendable {
    /// The input source identifier ("com.apple.keylayout.German").
    public var identifier: String
    /// The localized name ("German" / „Deutsch“).
    public var localizedName: String
    /// The primary language of the layout ("de"), used for layout-specific reserved chords.
    public var languageCode: String?

    /// A layout description.
    public init(identifier: String, localizedName: String, languageCode: String? = nil) {
        self.identifier = identifier
        self.localizedName = localizedName
        self.languageCode = languageCode
    }

    /// The US layout (the canonical layout of the key binding catalog).
    public static let us = KeyboardLayoutInfo(identifier: "com.apple.keylayout.US", localizedName: "U.S.", languageCode: "en")
}

/// The characters one key produces on a layout.
public nonisolated struct KeyTranslation: Hashable, Sendable {
    /// The produced characters ("ö", "?"); empty for keys without a character.
    public var characters: String
    /// Whether the key is a dead key (it composes with the next key, `^` on German).
    public var isDeadKey: Bool

    /// A translation.
    public init(characters: String, isDeadKey: Bool = false) {
        self.characters = characters
        self.isDeadKey = isDeadKey
    }
}

/// The current keyboard layout and its key translation (MENUS-G2). Production:
/// ``SystemKeyboardLayouts`` (TIS and `UCKeyTranslate`); tests inject table layouts.
public protocol KeyboardLayoutProviding: AnyObject {
    /// The active layout.
    var currentLayout: KeyboardLayoutInfo { get }
    /// The characters of a physical key with shift and option applied (command and control are
    /// ignored, as menus show the key cap); `nil` for keys the layout does not map.
    func translate(keyCode: UInt16, modifiers: KeyChord.Modifiers) -> KeyTranslation?
}

/// ``KeyboardLayoutProviding`` over the Text Input Sources API.
public final class SystemKeyboardLayouts: KeyboardLayoutProviding {
    /// A provider of the current layout.
    public init() {}

    public var currentLayout: KeyboardLayoutInfo {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue() else { return .us }
        let identifier = Self.string(source, kTISPropertyInputSourceID) ?? KeyboardLayoutInfo.us.identifier
        let name = Self.string(source, kTISPropertyLocalizedName) ?? identifier
        var language: String?
        if let pointer = TISGetInputSourceProperty(source, kTISPropertyInputSourceLanguages) {
            let languages = Unmanaged<CFArray>.fromOpaque(pointer).takeUnretainedValue() as? [String]
            language = languages?.first.map { String($0.prefix(2)) }
        }
        return KeyboardLayoutInfo(identifier: identifier, localizedName: name, languageCode: language)
    }

    public func translate(keyCode: UInt16, modifiers: KeyChord.Modifiers) -> KeyTranslation? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        var carbon: UInt32 = 0
        if modifiers.contains(.shift) { carbon |= UInt32(shiftKey) }
        if modifiers.contains(.option) { carbon |= UInt32(optionKey) }
        let modifierState = (carbon >> 8) & 0xFF
        return data.withUnsafeBytes { raw -> KeyTranslation? in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            var deadKeyState: UInt32 = 0
            var length = 0
            var characters = [UniChar](repeating: 0, count: 8)
            let status = UCKeyTranslate(layout, keyCode, UInt16(kUCKeyActionDown), modifierState, UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeyState, characters.count, &length, &characters)
            guard status == noErr else { return nil }
            var isDead = false
            if length == 0 {
                // Translate again with dead keys enabled to learn whether the key is a dead key.
                var state: UInt32 = 0
                var deadLength = 0
                _ = UCKeyTranslate(layout, keyCode, UInt16(kUCKeyActionDown), modifierState, UInt32(LMGetKbdType()), 0, &state,
                                   characters.count, &deadLength, &characters)
                isDead = state != 0
            }
            return KeyTranslation(characters: String(utf16CodeUnits: characters, count: length), isDeadKey: isDead)
        }
    }

    private static func string(_ source: TISInputSource, _ key: CFString) -> String? {
        guard let pointer = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String
    }
}

// MARK: - Key events

public extension KeyChord {
    /// The chord of a key event as the key binding registry expects it (every surface that
    /// resolves key presses uses it: the item views, the tree, the chrome): named keys by their
    /// virtual key code (keypad keys by key code, never by the `.numericPad` flag, which the arrow
    /// keys carry too, MENUS-G13), other keys by the character the layout produces without
    /// modifiers, lowercased. `nil` for events that are not key events and keys without a chord
    /// form (dead keys, non-ASCII characters, control characters).
    init?(keyEvent event: NSEvent) {
        guard event.type == .keyDown || event.type == .keyUp else { return nil }
        let modifiers = Self.modifiers(of: event.modifierFlags)
        if let key = Self.namedKey(forVirtualKeyCode: event.keyCode) {
            self.init(key, modifiers)
            return
        }
        guard let characters = event.charactersIgnoringModifiers?.lowercased(), characters.count == 1, let character = characters.first,
              let scalar = character.unicodeScalars.first, character.unicodeScalars.count == 1, scalar.value >= 0x20, scalar.value < 0x7F,
              !character.isWhitespace else { return nil }
        self.init(.character(character), modifiers)
    }

    /// The chord modifiers of AppKit modifier flags (⌃ ⌥ ⇧ ⌘; fn, Caps Lock and the keypad flag
    /// are not part of chords).
    nonisolated static func modifiers(of flags: NSEvent.ModifierFlags) -> KeyChord.Modifiers {
        let flags = flags.intersection(.deviceIndependentFlagsMask)
        var modifiers: KeyChord.Modifiers = []
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.command) { modifiers.insert(.command) }
        return modifiers
    }

    /// The named key of a virtual key code (the same on every layout), `nil` for character keys.
    nonisolated static func namedKey(forVirtualKeyCode code: UInt16) -> KeyChord.Key? {
        switch Int(code) {
        case kVK_Return: .return
        case kVK_ANSI_KeypadEnter: .enter
        case kVK_Tab: .tab
        case kVK_Space: .space
        case kVK_Delete: .delete
        case kVK_ForwardDelete: .forwardDelete
        case kVK_Escape: .escape
        case kVK_UpArrow: .upArrow
        case kVK_DownArrow: .downArrow
        case kVK_LeftArrow: .leftArrow
        case kVK_RightArrow: .rightArrow
        case kVK_Home: .home
        case kVK_End: .end
        case kVK_PageUp: .pageUp
        case kVK_PageDown: .pageDown
        case kVK_Help: .help
        case 0x6E: .menu
        case kVK_ANSI_KeypadMultiply: .keypad(.multiply)
        case kVK_ANSI_KeypadPlus: .keypad(.plus)
        case kVK_ANSI_KeypadMinus: .keypad(.minus)
        case kVK_ANSI_KeypadDivide: .keypad(.divide)
        case kVK_ANSI_KeypadEquals: .keypad(.equals)
        case kVK_ANSI_KeypadDecimal: .keypad(.decimal)
        case kVK_ANSI_KeypadClear: .keypad(.clear)
        default: keypadDigits[Int(code)].map { .keypad(.digit($0)) } ?? functionKeys[Int(code)].map { .function($0) }
        }
    }

    private nonisolated static let keypadDigits: [Int: Int] = [
        kVK_ANSI_Keypad0: 0, kVK_ANSI_Keypad1: 1, kVK_ANSI_Keypad2: 2, kVK_ANSI_Keypad3: 3, kVK_ANSI_Keypad4: 4,
        kVK_ANSI_Keypad5: 5, kVK_ANSI_Keypad6: 6, kVK_ANSI_Keypad7: 7, kVK_ANSI_Keypad8: 8, kVK_ANSI_Keypad9: 9,
    ]

    private nonisolated static let functionKeys: [Int: Int] = [
        kVK_F1: 1, kVK_F2: 2, kVK_F3: 3, kVK_F4: 4, kVK_F5: 5, kVK_F6: 6, kVK_F7: 7, kVK_F8: 8, kVK_F9: 9, kVK_F10: 10,
        kVK_F11: 11, kVK_F12: 12, kVK_F13: 13, kVK_F14: 14, kVK_F15: 15, kVK_F16: 16, kVK_F17: 17, kVK_F18: 18, kVK_F19: 19, kVK_F20: 20,
    ]
}

extension KeyBindingRegistry {
    /// The command a key event triggers in a focus scope (``command(for:focus:inTrash:)`` for the
    /// event's chord), `nil` when the event has no chord or no binding.
    public func command(for event: NSEvent, focus: KeyShortcut.Scope, inTrash: Bool = false) -> CommandID? {
        guard let chord = KeyChord(keyEvent: event) else { return nil }
        return command(for: chord, focus: focus, inTrash: inTrash)
    }
}

// MARK: - App Shortcuts (MENUS-G22)

/// The user's App Shortcuts (System Settings ▸ Keyboard ▸ Keyboard Shortcuts ▸ App Shortcuts):
/// menu item titles mapped to `NSUserKeyEquivalents` codes ("@$k" = ⇧⌘K). Read-only: MacExplorer
/// never writes `NSUserKeyEquivalents`.
public protocol UserKeyEquivalentsProviding: AnyObject {
    /// The overrides by localized menu title (the app's own plus the global ones).
    func userKeyEquivalents() -> [String: String]
}

/// ``UserKeyEquivalentsProviding`` over the app's defaults (`NSUserKeyEquivalents` of the app
/// domain merged with the global domain by `UserDefaults`).
public final class SystemUserKeyEquivalents: UserKeyEquivalentsProviding {
    /// A reader of the standard defaults.
    public init() {}

    public func userKeyEquivalents() -> [String: String] {
        (UserDefaults.standard.dictionary(forKey: "NSUserKeyEquivalents") as? [String: String]) ?? [:]
    }
}

/// Parses `NSUserKeyEquivalents` codes.
public nonisolated enum UserKeyEquivalentCode {
    /// The canonical chord of a code: `@` ⌘, `$` ⇧, `~` ⌥, `^` ⌃, `#` keypad, then the key
    /// (a character or an AppKit function-key character). Uppercase letters imply ⇧. `nil` for
    /// an empty or unknown code.
    public static func chord(from code: String) -> KeyChord? {
        var modifiers: KeyChord.Modifiers = []
        var remainder = Substring(code)
        var isKeypad = false
        while let first = remainder.first, remainder.count > 1, "@$~^#".contains(first) {
            switch first {
            case "@": modifiers.insert(.command)
            case "$": modifiers.insert(.shift)
            case "~": modifiers.insert(.option)
            case "^": modifiers.insert(.control)
            default: isKeypad = true
            }
            remainder = remainder.dropFirst()
        }
        guard remainder.count == 1, let character = remainder.first, let scalar = character.unicodeScalars.first else { return nil }
        if let named = namedKeys[scalar.value] { return KeyChord(named, modifiers) }
        if isKeypad, let digit = Int(String(character)) { return KeyChord(.keypad(.digit(digit)), modifiers) }
        if character.isUppercase, character.isLetter {
            modifiers.insert(.shift)
            return KeyChord(Character(character.lowercased()), modifiers)
        }
        return KeyChord(character, modifiers)
    }

    private static let namedKeys: [UInt32: KeyChord.Key] = {
        var keys: [UInt32: KeyChord.Key] = [
            0x0D: .return, 0x03: .enter, 0x09: .tab, 0x20: .space, 0x08: .delete, 0x7F: .delete, 0x1B: .escape,
            0xF700: .upArrow, 0xF701: .downArrow, 0xF702: .leftArrow, 0xF703: .rightArrow, 0xF728: .forwardDelete,
            0xF729: .home, 0xF72B: .end, 0xF72C: .pageUp, 0xF72D: .pageDown, 0xF746: .help, 0xF735: .menu,
        ]
        for number in 1...35 { keys[0xF704 + UInt32(number - 1)] = .function(number) }
        return keys
    }()
}

// MARK: - Key equivalent matching (MENUS-G3)

/// Runs synthetic key presses through AppKit's menu key-equivalent matching (the engine of the
/// reachability probe). Production: ``AppKitKeyEquivalentMatcher``; tests use a probe table.
public protocol KeyEquivalentMatching: AnyObject {
    /// For every physical chord, the index of the first of `bindings` whose menu item AppKit
    /// fires for that key press; chords that fire nothing are absent.
    func match(_ bindings: [KeyShortcut], chords: [PhysicalChord]) -> [PhysicalChord: Int]

    /// For every physical chord, every binding AppKit matches for that key press in priority
    /// order (the first one fires; the others are hidden behind it), and the number of key
    /// presses synthesized.
    func matchAll(_ bindings: [KeyShortcut], chords: [PhysicalChord]) -> (matches: [PhysicalChord: [Int]], eventCount: Int)
}

extension KeyEquivalentMatching {
    /// Repeats ``match(_:chords:)`` without the bindings found so far, one extra key press per
    /// round, until a chord matches nothing more.
    public func matchAll(_ bindings: [KeyShortcut], chords: [PhysicalChord]) -> (matches: [PhysicalChord: [Int]], eventCount: Int) {
        var result: [PhysicalChord: [Int]] = [:]
        var eventCount = chords.count
        for (chord, index) in match(bindings, chords: chords) {
            var found = [index]
            while found.count < bindings.count {
                let remaining = bindings.indices.filter { !found.contains($0) }
                eventCount += 1
                guard let next = match(remaining.map { bindings[$0] }, chords: [chord])[chord] else { break }
                found.append(remaining[next])
            }
            result[chord] = found
        }
        return (result, eventCount)
    }
}

/// The production matcher: hidden `NSMenu`s mirror the bindings (target = the matcher), and
/// `CGEvent` key presses wrapped in `NSEvent`s are passed to `performKeyEquivalent(with:)`.
///
/// The items are never performed: the menus validate their items (`autoenablesItems`) and the
/// matcher answers every validation with "disabled" while recording it, so AppKit reports each
/// matching item in priority order and then gives up. Performing an item would highlight the
/// menu, and AppKit throttles repeated item invocations with a sleep of up to ~60 ms each
/// (macOS 27), which made a probe of ~200 matches take 11 s. Each key press is matched against
/// the bindings that can fire for it only: those whose key equivalent is a character the key
/// types (with or without ⇧, the key press's own characters) and those AppKit may localize or
/// map (punctuation, function and control keys) with the same ⌘⌥⌃ modifiers — a full probe
/// stays below 100 ms. Escape is never synthesized (MENUS-G16).
public final class AppKitKeyEquivalentMatcher: NSObject, KeyEquivalentMatching, NSMenuItemValidation {
    private var validated: [Int] = []

    /// A matcher.
    override public init() {
        super.init()
    }

    public func match(_ bindings: [KeyShortcut], chords: [PhysicalChord]) -> [PhysicalChord: Int] {
        matchAll(bindings, chords: chords).matches.compactMapValues(\.first)
    }

    public func matchAll(_ bindings: [KeyShortcut], chords: [PhysicalChord]) -> (matches: [PhysicalChord: [Int]], eventCount: Int) {
        // Menu key-equivalent matching needs the application object (it exists in the app; a
        // test process creates it here).
        _ = NSApplication.shared
        let relevantModifiers = NSEvent.ModifierFlags([.command, .option, .control]).rawValue
        let keys = bindings.map { $0.chord.keyEquivalent.lowercased() }
        let masks = bindings.map { $0.chord.keyEquivalentModifierMaskRawValue & relevantModifiers }
        let isMapped = keys.map { key in !key.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) } }
        var keyCharacters: [UInt16: Set<String>] = [:]
        var menus: [[Int]: NSMenu] = [:]
        var result: [PhysicalChord: [Int]] = [:]
        var eventCount = 0
        for chord in chords where chord.keyCode != UInt16(kVK_Escape) {
            guard let event = Self.keyDown(chord.keyCode, flags: chord.modifiers.eventModifierFlagsRawValue) else { continue }
            eventCount += 1
            var characters = keyCharacters[chord.keyCode] ?? {
                var set: Set<String> = []
                for flags in [0, NSEvent.ModifierFlags.shift.rawValue] {
                    guard let plain = Self.keyDown(chord.keyCode, flags: flags) else { continue }
                    eventCount += 1
                    set.formUnion([plain.characters, plain.charactersIgnoringModifiers].compactMap { $0?.lowercased() })
                }
                keyCharacters[chord.keyCode] = set
                return set
            }()
            characters.formUnion([event.characters, event.charactersIgnoringModifiers].compactMap { $0?.lowercased() })
            let eventModifiers = event.modifierFlags.rawValue & relevantModifiers
            let candidates = bindings.indices.filter { characters.contains(keys[$0]) || (isMapped[$0] && masks[$0] == eventModifiers) }
            guard !candidates.isEmpty else { continue }
            let menu = menus[candidates] ?? makeMenu(bindings, candidates)
            menus[candidates] = menu
            validated = []
            _ = menu.performKeyEquivalent(with: event)
            if !validated.isEmpty { result[chord] = validated }
        }
        validated = []
        return (result, eventCount)
    }

    /// A key-down event of a key with modifier flags.
    private static func keyDown(_ keyCode: UInt16, flags: UInt) -> NSEvent? {
        guard let cgEvent = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(keyCode), keyDown: true) else { return nil }
        cgEvent.flags = CGEventFlags(rawValue: UInt64(flags))
        return NSEvent(cgEvent: cgEvent)
    }

    /// A hidden menu with the items of `indices`, in binding order.
    private func makeMenu(_ bindings: [KeyShortcut], _ indices: [Int]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = true
        for index in indices {
            let binding = bindings[index]
            // The probe menu is never shown; the title only identifies the binding while debugging.
            let item = NSMenuItem(title: String(index), action: #selector(probeFired(_:)), keyEquivalent: binding.chord.keyEquivalent)
            item.keyEquivalentModifierMask = NSEvent.ModifierFlags(rawValue: binding.chord.keyEquivalentModifierMaskRawValue)
            item.allowsAutomaticKeyEquivalentLocalization = binding.allowsAutomaticKeyEquivalentLocalization
            item.target = self
            item.tag = index
            menu.addItem(item)
        }
        return menu
    }

    /// Records the item AppKit matched and keeps it from being performed.
    public func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(probeFired(_:)) { validated.append(menuItem.tag) }
        return false
    }

    @objc private func probeFired(_ sender: NSMenuItem) {
        // Never reached: every probe item validates as disabled.
    }
}

/// A matcher driven by a table (tests, and the documented "probe tables" of MENUS-G14): each
/// physical chord maps to the canonical chords AppKit matches for it, in priority order.
public final class TableKeyEquivalentMatcher: KeyEquivalentMatching {
    /// The table.
    public var table: [PhysicalChord: [KeyChord]]

    /// A matcher over a table.
    public init(table: [PhysicalChord: [KeyChord]]) {
        self.table = table
    }

    /// The US table: every US-typeable canonical chord is matched by its US physical key.
    public nonisolated static func usTable(for bindings: [KeyShortcut]) -> [PhysicalChord: [KeyChord]] {
        var table: [PhysicalChord: [KeyChord]] = [:]
        for binding in bindings {
            guard let physical = KeyBindingRegistry.usPhysicalChord(of: binding.chord) else { continue }
            if !(table[physical]?.contains(binding.chord) ?? false) { table[physical, default: []].append(binding.chord) }
        }
        return table
    }

    public func match(_ bindings: [KeyShortcut], chords: [PhysicalChord]) -> [PhysicalChord: Int] {
        var result: [PhysicalChord: Int] = [:]
        for chord in chords {
            guard let candidates = table[chord] else { continue }
            for candidate in candidates {
                if let index = bindings.firstIndex(where: { $0.chord == candidate }) {
                    result[chord] = index
                    break
                }
            }
        }
        return result
    }
}
