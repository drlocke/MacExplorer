import AppKit
import ExplorerCore
import Foundation

/// Translates key events into Core's canonical ``KeyChord`` (Appendix A §1.3 rule 11): named keys
/// by key code, printable keys by their unmodified character in lowercase with ⇧ as a modifier.
/// The fn flag AppKit sets for arrows, Home/End and the F-keys is not a chord modifier.
enum KeyChordTranslation {
    /// The virtual key codes of the named keys (`kVK_…`).
    enum KeyCode {
        static let returnKey: UInt16 = 0x24
        static let tab: UInt16 = 0x30
        static let space: UInt16 = 0x31
        static let delete: UInt16 = 0x33
        static let escape: UInt16 = 0x35
        static let forwardDelete: UInt16 = 0x75
        static let home: UInt16 = 0x73
        static let end: UInt16 = 0x77
        static let pageUp: UInt16 = 0x74
        static let pageDown: UInt16 = 0x79
        static let leftArrow: UInt16 = 0x7B
        static let rightArrow: UInt16 = 0x7C
        static let downArrow: UInt16 = 0x7D
        static let upArrow: UInt16 = 0x7E
        static let help: UInt16 = 0x72
        static let menu: UInt16 = 0x6E
        static let keypadEnter: UInt16 = 0x4C
    }

    private static let functionKeys: [UInt16: Int] = [
        0x7A: 1, 0x78: 2, 0x63: 3, 0x76: 4, 0x60: 5, 0x61: 6, 0x62: 7, 0x64: 8, 0x65: 9, 0x6D: 10,
        0x67: 11, 0x6F: 12, 0x69: 13, 0x6B: 14, 0x71: 15, 0x6A: 16, 0x40: 17, 0x4F: 18, 0x50: 19, 0x5A: 20,
    ]

    private static let keypadKeys: [UInt16: KeyChord.KeypadKey] = [
        0x43: .multiply, 0x45: .plus, 0x4E: .minus, 0x4B: .divide, 0x51: .equals, 0x41: .decimal, 0x47: .clear,
        0x52: .digit(0), 0x53: .digit(1), 0x54: .digit(2), 0x55: .digit(3), 0x56: .digit(4), 0x57: .digit(5),
        0x58: .digit(6), 0x59: .digit(7), 0x5B: .digit(8), 0x5C: .digit(9),
    ]

    /// The chord modifiers of AppKit flags (fn, Caps Lock and the keypad flag are ignored).
    static func modifiers(_ flags: NSEvent.ModifierFlags) -> KeyChord.Modifiers {
        var modifiers: KeyChord.Modifiers = []
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.command) { modifiers.insert(.command) }
        return modifiers
    }

    /// The named key of a key code, `nil` for character keys.
    static func namedKey(keyCode: UInt16) -> KeyChord.Key? {
        switch keyCode {
        case KeyCode.returnKey: .return
        case KeyCode.keypadEnter: .enter
        case KeyCode.tab: .tab
        case KeyCode.space: .space
        case KeyCode.delete: .delete
        case KeyCode.forwardDelete: .forwardDelete
        case KeyCode.escape: .escape
        case KeyCode.upArrow: .upArrow
        case KeyCode.downArrow: .downArrow
        case KeyCode.leftArrow: .leftArrow
        case KeyCode.rightArrow: .rightArrow
        case KeyCode.home: .home
        case KeyCode.end: .end
        case KeyCode.pageUp: .pageUp
        case KeyCode.pageDown: .pageDown
        case KeyCode.help: .help
        case KeyCode.menu: .menu
        default:
            if let number = functionKeys[keyCode] { .function(number) } else if let keypad = keypadKeys[keyCode] { .keypad(keypad) } else { nil }
        }
    }

    /// The canonical chord of a key-down event, `nil` for events without a key (dead keys that
    /// produce no character, modifier-only presses).
    static func chord(for event: NSEvent) -> KeyChord? {
        chord(keyCode: event.keyCode, charactersIgnoringModifiers: event.charactersIgnoringModifiers, flags: event.modifierFlags)
    }

    /// The canonical chord of a key press described by its parts (tests and forwarded events).
    static func chord(keyCode: UInt16, charactersIgnoringModifiers: String?, flags: NSEvent.ModifierFlags) -> KeyChord? {
        var modifiers = self.modifiers(flags)
        if let key = namedKey(keyCode: keyCode) { return KeyChord(key, modifiers) }
        guard let character = charactersIgnoringModifiers?.first, charactersIgnoringModifiers?.count == 1 else { return nil }
        guard let scalar = character.unicodeScalars.first, scalar.value >= 0x20, scalar.value != 0x7F else { return nil }
        if character.isUppercase, character.isLetter {
            modifiers.insert(.shift)
            return KeyChord(.character(Character(character.lowercased())), modifiers)
        }
        return KeyChord(.character(character), modifiers)
    }

    /// Whether an event types text (type-ahead): no ⌘ or ⌃, and not a named key (Space counts
    /// separately, NAV-093).
    static func isTypingEvent(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard !flags.contains(.command), !flags.contains(.control) else { return false }
        if namedKey(keyCode: event.keyCode) != nil {
            return event.keyCode == KeyCode.space || keypadKeys[event.keyCode] != nil && event.keyCode != 0x47
        }
        return true
    }
}
