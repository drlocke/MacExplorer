import Foundation

// The bridge between the stored global shortcut (`general.globalShortcut.*`, physical key code
// plus modifiers) and the key binding types of the command system (`KeyChord`, `KeyShortcut`).
// Both speak the `KeyBindings.json` chord grammar (`opt+cmd+e`, Appendix A §1.1).

extension AppSettings.GlobalShortcut.Modifier {
    /// The modifier of the chord grammar with the same meaning.
    public var chordModifier: KeyChord.Modifiers {
        switch self {
        case .control: .control
        case .option: .option
        case .shift: .shift
        case .command: .command
        }
    }

    /// The global-shortcut modifiers of a chord's modifier set (fn has no equivalent and is
    /// dropped).
    public static func modifiers(of chordModifiers: KeyChord.Modifiers) -> Set<Self> {
        Set(allCases.filter { chordModifiers.contains($0.chordModifier) })
    }
}

extension AppSettings.GlobalShortcut {
    /// The modifiers as a chord modifier set.
    public var chordModifiers: KeyChord.Modifiers {
        modifiers.reduce(into: KeyChord.Modifiers()) { $0.insert($1.chordModifier) }
    }

    /// The shortcut as a canonical chord (`⌥⌘E`), or `nil` when `key` is not a key of the chord
    /// grammar. The chord is the US form of the key; the stored ``keyCode`` stays the physical
    /// key that is registered.
    public var keyChord: KeyChord? { KeyChord(grammar: chord) }

    /// The system-wide binding of the shortcut: scope G, dispatched by the stored physical key
    /// code (Appendix A §1.3 rule 13). `nil` when ``keyChord`` is `nil` or the key code is not a
    /// virtual key code.
    public var keyShortcut: KeyShortcut? {
        guard let keyChord, let code = UInt16(exactly: keyCode), code <= 127 else { return nil }
        return KeyShortcut(keyChord, scope: .global, kind: .physical(keyCode: code))
    }

    /// The global shortcut of a chord, registered by the chord's key code on a US ANSI keyboard.
    /// A shifted character is stored as its base key plus ⇧ (`⌘?` becomes `⇧⌘/`). Returns `nil`
    /// for chords with fn and for keys without a virtual key code.
    public init?(_ keyChord: KeyChord) {
        guard !keyChord.modifiers.contains(.function) else { return nil }
        let physical = keyChord.usPhysicalChord
        guard let code = physical.usVirtualKeyCode else { return nil }
        let key = KeyChord(physical.key).grammar
        guard !key.isEmpty else { return nil }
        self.init(keyCode: Int(code), modifiers: Self.Modifier.modifiers(of: physical.modifiers), key: key)
    }

    /// The global shortcut of a binding: its chord, registered by the binding's physical key
    /// code when it has one (a binding recorded on another layout keeps its physical key).
    public init?(_ shortcut: KeyShortcut) {
        guard var value = Self(shortcut.chord) else { return nil }
        if case .physical(let code) = shortcut.kind { value.keyCode = Int(code) }
        self = value
    }

    /// Parses the chord grammar (`opt+cmd+e`); `nil` for malformed or non-canonical text.
    public init?(grammar text: String) {
        guard let keyChord = KeyChord(grammar: text) else { return nil }
        self.init(keyChord)
    }
}
