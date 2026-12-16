import Foundation

/// One key plus modifiers in its **canonical** form: the character of the US layout (or a named
/// key) that is registered, never the character a localized layout shows (Appendix A §1.4).
///
/// `KeyChord` is layout independent. AppKit localizes character key equivalents at run time
/// (German shows `⌘[` as `⌘Ö`); the effective display for the current layout is computed by
/// ExplorerModel. The encoding rules of Appendix A §1.3 rule 11 are part of this type:
/// shifted brackets are `"["`/`"]"` plus ``Modifiers/shift``, `⌃⇧⇥` is the Tab key plus
/// `⌃⇧` (its key equivalent is U+0019), `⌘⌫` is ``Key/delete`` (U+0008), never U+007F.
public struct KeyChord: Hashable, Sendable, CustomStringConvertible {
    /// Modifier keys of a chord. The display order is always `fn ⌃ ⌥ ⇧ ⌘`.
    public struct Modifiers: OptionSet, Hashable, Sendable {
        /// The modifier bits.
        public let rawValue: UInt8
        /// Modifiers from their bits.
        public init(rawValue: UInt8) { self.rawValue = rawValue }

        /// ⌃ Control.
        public static let control = Modifiers(rawValue: 1 << 0)
        /// ⌥ Option.
        public static let option = Modifiers(rawValue: 1 << 1)
        /// ⇧ Shift.
        public static let shift = Modifiers(rawValue: 1 << 2)
        /// ⌘ Command.
        public static let command = Modifiers(rawValue: 1 << 3)
        /// The fn/Globe key. Only system chords (window tiling) use it; no command binds it.
        public static let function = Modifiers(rawValue: 1 << 4)

        /// The raw value of the corresponding `NSEvent.ModifierFlags` (AppKit is not available
        /// in ExplorerCore; the values are the documented AppKit constants).
        public var eventModifierFlagsRawValue: UInt {
            var value: UInt = 0
            if contains(.shift) { value |= 1 << 17 }
            if contains(.control) { value |= 1 << 18 }
            if contains(.option) { value |= 1 << 19 }
            if contains(.command) { value |= 1 << 20 }
            if contains(.function) { value |= 1 << 23 }
            return value
        }

        /// The Carbon modifier mask used by `RegisterEventHotKey` (cmdKey 0x100, shiftKey 0x200,
        /// optionKey 0x800, controlKey 0x1000).
        public var carbonModifiers: UInt32 {
            var value: UInt32 = 0
            if contains(.command) { value |= 0x100 }
            if contains(.shift) { value |= 0x200 }
            if contains(.option) { value |= 0x800 }
            if contains(.control) { value |= 0x1000 }
            return value
        }

        /// The modifier glyphs in macOS order (`⌃⌥⇧⌘`), without the fn key.
        public var glyphs: String {
            var text = ""
            if contains(.control) { text += "⌃" }
            if contains(.option) { text += "⌥" }
            if contains(.shift) { text += "⇧" }
            if contains(.command) { text += "⌘" }
            return text
        }
    }

    /// A key of the numeric keypad (identified by key code, never by the main-row character).
    public enum KeypadKey: Hashable, Sendable {
        /// The operator, decimal, Clear and Enter keys of the keypad.
        case multiply, plus, minus, divide, equals, decimal, clear, enter
        /// A digit key `0`…`9` of the keypad.
        case digit(Int)

        /// The character AppKit reports for this keypad key.
        public var character: String {
            switch self {
            case .multiply: "*"
            case .plus: "+"
            case .minus: "-"
            case .divide: "/"
            case .equals: "="
            case .decimal: "."
            case .clear: "\u{1B}"
            case .enter: "\u{03}"
            case .digit(let digit): String(digit)
            }
        }

        /// The virtual key code of the key on an ANSI keyboard (`kVK_ANSI_Keypad…`).
        public var virtualKeyCode: UInt16 {
            switch self {
            case .multiply: 0x43
            case .plus: 0x45
            case .minus: 0x4E
            case .divide: 0x4B
            case .equals: 0x51
            case .decimal: 0x41
            case .clear: 0x47
            case .enter: 0x4C
            case .digit(let digit): [0x52, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, 0x5B, 0x5C][max(0, min(9, digit))]
            }
        }

        /// The token used by the `KeyBindings.json` grammar (`num*`, `num+`, `num-` …).
        public var grammarToken: String {
            switch self {
            case .multiply: "num*"
            case .plus: "num+"
            case .minus: "num-"
            case .divide: "num/"
            case .equals: "num="
            case .decimal: "num."
            case .clear: "numclear"
            case .enter: "numenter"
            case .digit(let digit): "num\(digit)"
            }
        }

        /// The glyph after "Num" in displays ("Num+", "Num−").
        var displaySymbol: String {
            switch self {
            case .multiply: "*"
            case .plus: "+"
            case .minus: "−"
            case .divide: "/"
            case .equals: "="
            case .decimal: "."
            case .clear: "⌧"
            case .enter: "⌅"
            case .digit(let digit): String(digit)
            }
        }
    }

    /// The key of a chord: a printable US character or a named key.
    public enum Key: Hashable, Sendable {
        /// A printable character of the US layout: a lowercase letter, a digit or a punctuation
        /// character (`,` `.` `/` `[` `]` `+` `=` `-` `?` …). Uppercase letters, braces and control
        /// characters are encoding errors (Appendix A §1.3 rule 11, see ``KeyChord/encodingIssue``).
        case character(Character)
        /// `↩` Return (main keyboard).
        case `return`
        /// `⌅` Enter on the numeric keypad.
        case enter
        /// `⇥` Tab. With ⇧ AppKit delivers U+0019 (back tab).
        case tab
        /// The space bar.
        case space
        /// `⌫` Delete (the Mac key; Windows *Backspace*).
        case delete
        /// `⌦` Forward Delete (fn-⌫; Windows *Delete*).
        case forwardDelete
        /// `⎋` Escape.
        case escape
        /// The arrow keys.
        case upArrow, downArrow, leftArrow, rightArrow
        /// The document navigation keys (↖ ↘ ⇞ ⇟).
        case home, end, pageUp, pageDown
        /// `F1`…`F20`.
        case function(Int)
        /// A key of the numeric keypad.
        case keypad(KeypadKey)
        /// The Help key (Insert on PC keyboards).
        case help
        /// The PC Menu (application) key, key code 0x6E.
        case menu

        /// True for keys that type a character when pressed alone or with ⇧/⌥ (letters, digits,
        /// punctuation, the space bar and the keypad keys).
        public var isPrintable: Bool {
            switch self {
            case .character, .space: true
            case .keypad(let key): key != .clear && key != .enter
            default: false
            }
        }

        /// True for the four arrow keys.
        public var isArrow: Bool {
            switch self {
            case .upArrow, .downArrow, .leftArrow, .rightArrow: true
            default: false
            }
        }

        /// True for a digit of the main number row (`0`…`9`, not the keypad).
        public var isDigitRowKey: Bool {
            if case .character(let character) = self { return character.isASCII && character.isNumber }
            return false
        }

        /// True for `F1`…`F20`.
        public var isFunctionKey: Bool {
            if case .function = self { return true }
            return false
        }
    }

    /// The key.
    public var key: Key
    /// The modifier keys.
    public var modifiers: Modifiers

    /// A chord on a key.
    public init(_ key: Key, _ modifiers: Modifiers = []) {
        self.key = key
        self.modifiers = modifiers
    }

    /// A chord on a printable character, for example `KeyChord("c", [.shift, .command])`.
    public init(_ character: Character, _ modifiers: Modifiers = []) {
        self.init(.character(character), modifiers)
    }

    public var description: String { grammar }
}

// MARK: - Encoding (AppKit key equivalents, virtual key codes)

public extension KeyChord {
    /// A problem with the canonical encoding of a chord (Appendix A §1.3 rule 11, MENUS-G5).
    enum EncodingIssue: String, Hashable, Sendable, CaseIterable {
        /// An uppercase letter; the canonical form is the lowercase letter plus ⇧.
        case uppercaseLetter
        /// `{` or `}`; the canonical form is `[`/`]` plus ⇧ (unreachable on German otherwise).
        case shiftedBracket
        /// A control character (`\t`, `\r`, U+0008, U+007F, U+0019 …); use the named key instead.
        case controlCharacter
        /// More than one character or a character outside the US keyboard.
        case notAUSKeyboardCharacter
        /// An F-key number outside 1…20 or a keypad digit outside 0…9.
        case keyOutOfRange
    }

    /// The US characters a chord may use as ``Key/character``.
    static let usKeyboardCharacters: Set<Character> = Set("abcdefghijklmnopqrstuvwxyz0123456789`-=[]\\;',./~!@#$%^&*()_+{}|:\"<>?")

    /// The encoding problem of this chord, or `nil` when the chord is canonical.
    var encodingIssue: EncodingIssue? {
        switch key {
        case .character(let character):
            if character == "{" || character == "}" { return .shiftedBracket }
            if character.unicodeScalars.count != 1 { return .notAUSKeyboardCharacter }
            if let scalar = character.unicodeScalars.first, scalar.value < 0x20 || scalar.value == 0x7F { return .controlCharacter }
            if character.isUppercase { return .uppercaseLetter }
            if !Self.usKeyboardCharacters.contains(character) { return .notAUSKeyboardCharacter }
            return nil
        case .function(let number):
            return (1...20).contains(number) ? nil : .keyOutOfRange
        case .keypad(.digit(let digit)):
            return (0...9).contains(digit) ? nil : .keyOutOfRange
        default:
            return nil
        }
    }

    /// The string for `NSMenuItem.keyEquivalent`: the character, or the AppKit function-key
    /// character for named keys (`NSF1FunctionKey` …, arrows, U+0008 for ⌫, U+0019 for ⇧⇥).
    var keyEquivalent: String {
        func unicode(_ value: UInt32) -> String { String(Character(Unicode.Scalar(value) ?? " ")) }
        switch key {
        case .character(let character): return String(character)
        case .return: return "\r"
        case .enter: return unicode(0x03)
        case .tab: return modifiers.contains(.shift) ? unicode(0x19) : "\t"
        case .space: return " "
        case .delete: return unicode(0x08)
        case .forwardDelete: return unicode(0xF728)
        case .escape: return unicode(0x1B)
        case .upArrow: return unicode(0xF700)
        case .downArrow: return unicode(0xF701)
        case .leftArrow: return unicode(0xF702)
        case .rightArrow: return unicode(0xF703)
        case .home: return unicode(0xF729)
        case .end: return unicode(0xF72B)
        case .pageUp: return unicode(0xF72C)
        case .pageDown: return unicode(0xF72D)
        case .function(let number): return unicode(0xF704 + UInt32(max(1, min(35, number)) - 1))
        case .keypad(let keypad): return keypad.character
        case .help: return unicode(0xF746)
        case .menu: return unicode(0xF735)
        }
    }

    /// The raw value of the `NSEvent.ModifierFlags` mask for the key equivalent, including
    /// `.numericPad` (1 << 21) for keypad keys.
    var keyEquivalentModifierMaskRawValue: UInt {
        var value = modifiers.eventModifierFlagsRawValue
        if case .keypad = key { value |= 1 << 21 }
        return value
    }

    /// The virtual key code of the key on a US ANSI keyboard (`kVK_…`). Global hotkeys are
    /// registered by this physical code (Appendix A §1.3 rule 13); shifted characters report the
    /// code of their base key (`?` → the `/` key).
    var usVirtualKeyCode: UInt16? {
        switch key {
        case .character(let character):
            let base = Self.usShiftedCharacters[character] ?? character
            return Self.usCharacterKeyCodes[base]
        case .return: return 0x24
        case .enter: return 0x4C
        case .tab: return 0x30
        case .space: return 0x31
        case .delete: return 0x33
        case .forwardDelete: return 0x75
        case .escape: return 0x35
        case .upArrow: return 0x7E
        case .downArrow: return 0x7D
        case .leftArrow: return 0x7B
        case .rightArrow: return 0x7C
        case .home: return 0x73
        case .end: return 0x77
        case .pageUp: return 0x74
        case .pageDown: return 0x79
        case .function(let number): return Self.functionKeyCodes[number]
        case .keypad(let keypad): return keypad.virtualKeyCode
        case .help: return 0x72
        case .menu: return 0x6E
        }
    }

    /// The chord as typed on the US layout: a shifted character becomes its base key plus ⇧
    /// (`⌘?` → `⇧⌘/`, `⌘+` → `⇧⌘=`). Two chords that normalize equally are the same physical
    /// key combination on US/ABC.
    var usPhysicalChord: KeyChord {
        guard case .character(let character) = key, let base = Self.usShiftedCharacters[character] else { return self }
        return KeyChord(.character(base), modifiers.union(.shift))
    }

    /// US characters that need ⇧, mapped to the character of their key.
    static let usShiftedCharacters: [Character: Character] = [
        "~": "`", "!": "1", "@": "2", "#": "3", "$": "4", "%": "5", "^": "6", "&": "7", "*": "8", "(": "9",
        ")": "0", "_": "-", "+": "=", "{": "[", "}": "]", "|": "\\", ":": ";", "\"": "'", "<": ",", ">": ".",
        "?": "/",
    ]

    private static let usCharacterKeyCodes: [Character: UInt16] = [
        "a": 0x00, "s": 0x01, "d": 0x02, "f": 0x03, "h": 0x04, "g": 0x05, "z": 0x06, "x": 0x07, "c": 0x08,
        "v": 0x09, "b": 0x0B, "q": 0x0C, "w": 0x0D, "e": 0x0E, "r": 0x0F, "y": 0x10, "t": 0x11, "1": 0x12,
        "2": 0x13, "3": 0x14, "4": 0x15, "6": 0x16, "5": 0x17, "=": 0x18, "9": 0x19, "7": 0x1A, "-": 0x1B,
        "8": 0x1C, "0": 0x1D, "]": 0x1E, "o": 0x1F, "u": 0x20, "[": 0x21, "i": 0x22, "p": 0x23, "l": 0x25,
        "j": 0x26, "'": 0x27, "k": 0x28, ";": 0x29, "\\": 0x2A, ",": 0x2B, "/": 0x2C, "n": 0x2D, "m": 0x2E,
        ".": 0x2F, "`": 0x32,
    ]

    private static let functionKeyCodes: [Int: UInt16] = [
        1: 0x7A, 2: 0x78, 3: 0x63, 4: 0x76, 5: 0x60, 6: 0x61, 7: 0x62, 8: 0x64, 9: 0x65, 10: 0x6D,
        11: 0x67, 12: 0x6F, 13: 0x69, 14: 0x6B, 15: 0x71, 16: 0x6A, 17: 0x40, 18: 0x4F, 19: 0x50, 20: 0x5A,
    ]
}

// MARK: - Display

public extension KeyChord {
    /// The chord as shown in menus, tooltips and help: modifier glyphs in macOS order followed by
    /// the key (`⌃⇧⌘T`, `⌘⌫`, `⇧F6`, `⌘ Num+`, `⌥Space`). Letters are uppercase, `-` shows as
    /// `−`. With `showsFunctionKeyPrefix` F-keys read "fn F2", which is what the user presses
    /// while *Use F1, F2, etc. keys as standard function keys* is off (MENUS-G12).
    ///
    /// This is the canonical (US) form; the layout-specific effective chord comes from
    /// ExplorerModel (MENUS-G2).
    func displayString(showsFunctionKeyPrefix: Bool = false) -> String {
        let glyphs = modifiers.glyphs
        let globe = modifiers.contains(.function) ? "fn" : ""
        switch key {
        case .function(let number):
            let prefix = showsFunctionKeyPrefix ? "fn " : globe
            return prefix + glyphs + "F\(number)"
        case .keypad(let keypad):
            let name = loc("shortcut.key.keypad \(keypad.displaySymbol)")
            return globe + glyphs + (glyphs.isEmpty && globe.isEmpty ? "" : " ") + name
        case .space:
            return globe + glyphs + loc("shortcut.key.space") // lint:allow shortcut display: modifier glyphs, then the key name
        case .help:
            return globe + glyphs + loc("shortcut.key.help") // lint:allow shortcut display: modifier glyphs, then the key name
        case .menu:
            return globe + glyphs + loc("shortcut.key.menu") // lint:allow shortcut display: modifier glyphs, then the key name
        default:
            return globe + glyphs + keyGlyph
        }
    }

    /// The glyph of the key alone (`↩`, `⌫`, `F2`, `C`).
    var keyGlyph: String {
        switch key {
        case .character(let character):
            if character == "-" { return "−" }
            return String(character).uppercased()
        case .return: return "↩"
        case .enter: return "⌅"
        case .tab: return "⇥"
        case .space: return loc("shortcut.key.space")
        case .delete: return "⌫"
        case .forwardDelete: return "⌦"
        case .escape: return "⎋"
        case .upArrow: return "↑"
        case .downArrow: return "↓"
        case .leftArrow: return "←"
        case .rightArrow: return "→"
        case .home: return "↖"
        case .end: return "↘"
        case .pageUp: return "⇞"
        case .pageDown: return "⇟"
        case .function(let number): return "F\(number)"
        case .keypad(let keypad): return loc("shortcut.key.keypad \(keypad.displaySymbol)")
        case .help: return loc("shortcut.key.help")
        case .menu: return loc("shortcut.key.menu")
        }
    }
}

// MARK: - KeyBindings.json grammar

public extension KeyChord {
    /// The named keys of the `KeyBindings.json` chord grammar (Appendix A §1.1).
    static let grammarNamedKeys: [String: Key] = {
        var keys: [String: Key] = [
            "return": .return, "enter": .enter, "tab": .tab, "space": .space, "delete": .delete,
            "forwarddelete": .forwardDelete, "escape": .escape, "up": .upArrow, "down": .downArrow,
            "left": .leftArrow, "right": .rightArrow, "home": .home, "end": .end, "pageup": .pageUp,
            "pagedown": .pageDown, "help": .help, "menu": .menu,
            "num*": .keypad(.multiply), "num+": .keypad(.plus), "num-": .keypad(.minus),
            "num/": .keypad(.divide), "num=": .keypad(.equals), "num.": .keypad(.decimal),
            "numclear": .keypad(.clear), "numenter": .keypad(.enter),
        ]
        for number in 1...20 { keys["f\(number)"] = .function(number) }
        for digit in 0...9 { keys["num\(digit)"] = .keypad(.digit(digit)) }
        return keys
    }()

    /// The modifier tokens of the grammar in their fixed order.
    static let grammarModifierOrder: [(token: String, modifier: Modifiers)] = [
        ("fn", .function), ("ctrl", .control), ("opt", .option), ("shift", .shift), ("cmd", .command),
    ]

    /// Parses a chord of the `KeyBindings.json` grammar: modifiers `ctrl`, `opt`, `shift`, `cmd`
    /// in this fixed order joined with `+`, then one key (a US character such as `a`, `1`, `[`,
    /// `+`, or a named key such as `return`, `f2`, `num+`). Returns `nil` for a malformed chord:
    /// unknown tokens, modifiers out of order or repeated, a missing key, or a non-canonical
    /// character (uppercase letter, brace). `fn` is accepted before `ctrl` for system chords.
    init?(grammar text: String) {
        guard !text.isEmpty, text == text.lowercased() else { return nil }
        var remainder = Substring(text)
        var keyToken: Substring
        if remainder == "+" || remainder == "num+" {
            keyToken = remainder
            remainder = ""
        } else if remainder.hasSuffix("+num+") {
            keyToken = "num+"
            remainder = remainder.dropLast(5)
        } else if remainder.hasSuffix("++") {
            keyToken = "+"
            remainder = remainder.dropLast(2)
        } else if let index = remainder.lastIndex(of: "+") {
            keyToken = remainder[remainder.index(after: index)...]
            remainder = remainder[..<index]
        } else {
            keyToken = remainder
            remainder = ""
        }
        guard !keyToken.isEmpty else { return nil }
        var modifiers: Modifiers = []
        if !remainder.isEmpty {
            var position = 0
            for token in remainder.split(separator: "+", omittingEmptySubsequences: false) {
                guard let index = Self.grammarModifierOrder.firstIndex(where: { $0.token == token }), index >= position else { return nil }
                modifiers.insert(Self.grammarModifierOrder[index].modifier)
                position = index + 1
            }
        }
        let key: Key
        if let named = Self.grammarNamedKeys[String(keyToken)] {
            key = named
        } else if keyToken.count == 1, let character = keyToken.first {
            key = .character(character)
        } else {
            return nil
        }
        let chord = KeyChord(key, modifiers)
        guard chord.encodingIssue == nil else { return nil }
        self = chord
    }

    /// The chord in the `KeyBindings.json` grammar (`ctrl+shift+cmd+t`, `cmd++`, `f2`).
    var grammar: String {
        var tokens = Self.grammarModifierOrder.filter { modifiers.contains($0.modifier) }.map(\.token)
        tokens.append(grammarKeyToken)
        return tokens.joined(separator: "+")
    }

    private var grammarKeyToken: String {
        switch key {
        case .character(let character): return String(character)
        case .keypad(let keypad): return keypad.grammarToken
        case .function(let number): return "f\(number)"
        default:
            return Self.grammarNamedKeys.first(where: { $0.value == key && !$0.key.hasPrefix("num") })?.key ?? ""
        }
    }
}

// MARK: - Glyph notation

public extension KeyChord {
    /// Parses the glyph notation of Appendix A (`⌃⇧⌘T`, `⌘⌫`, `⇧F6`, `⌥Space`, `⌘ Num+`,
    /// `⌃⇧PgUp`, `Num *`, `fn⌃F`). Letters may be written in uppercase; they are stored in the
    /// canonical lowercase form. Returns `nil` when the text is not a chord.
    init?(notation text: String) {
        var rest = Substring(text.trimmingCharacters(in: .whitespaces))
        var modifiers: Modifiers = []
        if rest.hasPrefix("fn") && rest.count > 2 {
            modifiers.insert(.function)
            rest = rest.dropFirst(2)
        }
        let glyphs: [Character: Modifiers] = ["⌃": .control, "⌥": .option, "⇧": .shift, "⌘": .command]
        while let first = rest.first, let modifier = glyphs[first] {
            modifiers.insert(modifier)
            rest = rest.dropFirst()
        }
        let token = rest.trimmingCharacters(in: .whitespaces)
        guard !token.isEmpty else { return nil }
        let named: [String: Key] = [
            "↩": .return, "⌅": .enter, "⇥": .tab, "Space": .space, "⌫": .delete, "⌦": .forwardDelete,
            "⎋": .escape, "↑": .upArrow, "↓": .downArrow, "←": .leftArrow, "→": .rightArrow,
            "Home": .home, "End": .end, "PgUp": .pageUp, "PgDn": .pageDown, "Help": .help, "Menu": .menu,
            "Menu key": .menu,
        ]
        let key: Key
        if let namedKey = named[token] {
            key = namedKey
        } else if token.hasPrefix("F"), token.count > 1, let number = Int(token.dropFirst()) {
            key = .function(number)
        } else if token.hasPrefix("Num") {
            let symbol = token.dropFirst(3).trimmingCharacters(in: .whitespaces)
            switch symbol {
            case "*": key = .keypad(.multiply)
            case "+": key = .keypad(.plus)
            case "-", "−": key = .keypad(.minus)
            case "/": key = .keypad(.divide)
            case "=": key = .keypad(.equals)
            case ".": key = .keypad(.decimal)
            default:
                guard let digit = Int(symbol) else { return nil }
                key = .keypad(.digit(digit))
            }
        } else if token.count == 1, let character = token.first {
            let lowered = character == "−" ? "-" : String(character).lowercased()
            guard lowered.count == 1, let canonical = lowered.first else { return nil }
            key = .character(canonical)
        } else {
            return nil
        }
        let chord = KeyChord(key, modifiers)
        guard chord.encodingIssue == nil else { return nil }
        self = chord
    }
}

extension KeyChord: Codable {
    /// Encoded as its grammar string (`"opt+cmd+e"`).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let chord = KeyChord(grammar: text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Malformed key chord \(text)")
        }
        self = chord
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(grammar)
    }
}
