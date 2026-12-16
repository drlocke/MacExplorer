import AppKit
import ExplorerCore
import ExplorerSystem
import Foundation

/// A key press captured by a shortcut recorder: the physical key and the canonical chord the key
/// binding registry stores (the US character of the physical key plus the modifiers, Appendix A
/// §1.1), so a binding recorded on a German keyboard means the same key position everywhere.
public struct RecordedKey: Hashable, Sendable {
    /// The canonical chord.
    public var chord: KeyChord
    /// The physical key.
    public var physical: PhysicalChord

    /// A recorded key.
    public init(chord: KeyChord, physical: PhysicalChord) {
        self.chord = chord
        self.physical = physical
    }

    /// The recorded key of a key-down event; `nil` for modifier-only presses and keys without a
    /// chord form.
    public init?(event: NSEvent) {
        guard event.type == .keyDown else { return nil }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var modifiers: KeyChord.Modifiers = []
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.command) { modifiers.insert(.command) }
        self.init(keyCode: event.keyCode, modifiers: modifiers)
    }

    /// The recorded key of a physical key code and modifiers.
    public init?(keyCode: UInt16, modifiers: KeyChord.Modifiers) {
        let key: KeyChord.Key
        if let named = Self.namedKeys[keyCode] {
            key = named
        } else if let character = Self.usCharacters[keyCode] {
            key = .character(character)
        } else if let number = Self.functionKeys[keyCode] {
            key = .function(number)
        } else if let digit = Self.keypadDigits[keyCode] {
            key = .keypad(.digit(digit))
        } else {
            return nil
        }
        chord = KeyChord(key, modifiers)
        physical = PhysicalChord(keyCode: keyCode, modifiers: modifiers)
    }

    /// The physical key code of a US character (the inverse of ``usCharacters``).
    public static func keyCode(ofUSCharacter character: Character) -> UInt16? {
        usCharacters.first { $0.value == character }?.key
    }

    // Virtual key codes of a US ANSI keyboard (kVK_ANSI_*).
    static let usCharacters: [UInt16: Character] = [
        0x00: "a", 0x01: "s", 0x02: "d", 0x03: "f", 0x04: "h", 0x05: "g", 0x06: "z", 0x07: "x", 0x08: "c", 0x09: "v",
        0x0B: "b", 0x0C: "q", 0x0D: "w", 0x0E: "e", 0x0F: "r", 0x10: "y", 0x11: "t", 0x12: "1", 0x13: "2", 0x14: "3",
        0x15: "4", 0x16: "6", 0x17: "5", 0x18: "=", 0x19: "9", 0x1A: "7", 0x1B: "-", 0x1C: "8", 0x1D: "0", 0x1E: "]",
        0x1F: "o", 0x20: "u", 0x21: "[", 0x22: "i", 0x23: "p", 0x25: "l", 0x26: "j", 0x27: "'", 0x28: "k", 0x29: ";",
        0x2A: "\\", 0x2B: ",", 0x2C: "/", 0x2D: "n", 0x2E: "m", 0x2F: ".", 0x32: "`",
    ]

    static let namedKeys: [UInt16: KeyChord.Key] = [
        0x24: .return, 0x4C: .enter, 0x30: .tab, 0x31: .space, 0x33: .delete, 0x75: .forwardDelete, 0x35: .escape,
        0x7E: .upArrow, 0x7D: .downArrow, 0x7B: .leftArrow, 0x7C: .rightArrow, 0x73: .home, 0x77: .end, 0x74: .pageUp,
        0x79: .pageDown, 0x72: .help, 0x6E: .menu, 0x43: .keypad(.multiply), 0x45: .keypad(.plus), 0x4E: .keypad(.minus),
        0x4B: .keypad(.divide), 0x51: .keypad(.equals), 0x41: .keypad(.decimal), 0x47: .keypad(.clear),
    ]

    static let functionKeys: [UInt16: Int] = [
        0x7A: 1, 0x78: 2, 0x63: 3, 0x76: 4, 0x60: 5, 0x61: 6, 0x62: 7, 0x64: 8, 0x65: 9, 0x6D: 10,
        0x67: 11, 0x6F: 12, 0x69: 13, 0x6B: 14, 0x71: 15, 0x6A: 16, 0x40: 17, 0x4F: 18, 0x50: 19, 0x5A: 20,
    ]

    static let keypadDigits: [UInt16: Int] = [0x52: 0, 0x53: 1, 0x54: 2, 0x55: 3, 0x56: 4, 0x57: 5, 0x58: 6, 0x59: 7, 0x5B: 8, 0x5C: 9]

    /// Whether the key press only cancels recording (⎋ without modifiers).
    public var isCancel: Bool { chord == KeyChord(.escape) }

    /// Whether the key press clears the shortcut (⌫ or ⌦ without modifiers).
    public var isClear: Bool { chord == KeyChord(.delete) || chord == KeyChord(.forwardDelete) }
}
