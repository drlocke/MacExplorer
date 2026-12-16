import Foundation
import Testing
@testable import ExplorerCore

/// KeyChord and KeyShortcut: encoding (MENUS-G5, rule 11), grammar, notation and display.
struct KeyShortcutTests {
    // MARK: Encoding

    @Test func shiftedBracketsAreEncodedWithShift() {
        let previous = KeyBindingPreset.windows.bindings(for: .tabPrevious)
        let next = KeyBindingPreset.windows.bindings(for: .tabNext)
        #expect(previous.contains(KeyShortcut(KeyChord("[", [.shift, .command]))))
        #expect(next.contains(KeyShortcut(KeyChord("]", [.shift, .command]))))
        #expect(KeyChord("[", [.shift, .command]).keyEquivalent == "[")
        #expect(KeyChord("[", [.shift, .command]).keyEquivalentModifierMaskRawValue == (1 << 17) | (1 << 20))
    }

    @Test func previousTabIsEncodedAsBackTab() {
        let chord = KeyChord(.tab, [.control, .shift])
        #expect(KeyBindingPreset.windows.bindings(for: .tabPrevious).first?.chord == chord)
        #expect(chord.keyEquivalent == "\u{19}")
        #expect(KeyChord(.tab, [.control]).keyEquivalent == "\t")
    }

    @Test func commandDeleteUsesBackspaceCharacter() {
        #expect(KeyChord(.delete, [.command]).keyEquivalent == "\u{8}")
        #expect(KeyChord(.forwardDelete).keyEquivalent == "\u{F728}")
    }

    @Test(arguments: [
        (KeyChord.Key.function(1), "\u{F704}"), (.function(2), "\u{F705}"), (.function(12), "\u{F70F}"),
        (.upArrow, "\u{F700}"), (.downArrow, "\u{F701}"), (.leftArrow, "\u{F702}"), (.rightArrow, "\u{F703}"),
        (.home, "\u{F729}"), (.end, "\u{F72B}"), (.pageUp, "\u{F72C}"), (.pageDown, "\u{F72D}"),
        (.return, "\r"), (.enter, "\u{3}"), (.escape, "\u{1B}"), (.space, " "), (.help, "\u{F746}"), (.menu, "\u{F735}"),
        (.keypad(.plus), "+"), (.keypad(.multiply), "*"),
    ])
    func keyEquivalentCharacters(key: KeyChord.Key, expected: String) {
        #expect(KeyChord(key).keyEquivalent == expected)
    }

    @Test func keypadKeysCarryTheNumericPadFlag() {
        #expect(KeyChord(.keypad(.plus), [.command]).keyEquivalentModifierMaskRawValue == (1 << 20) | (1 << 21))
        #expect(KeyChord("+", [.command]).keyEquivalentModifierMaskRawValue == 1 << 20)
    }

    @Test(arguments: [
        (KeyChord("{", [.command]), KeyChord.EncodingIssue.shiftedBracket),
        (KeyChord("}", [.shift, .command]), .shiftedBracket),
        (KeyChord("C", [.shift, .command]), .uppercaseLetter),
        (KeyChord("\t", [.control, .shift]), .controlCharacter),
        (KeyChord("\u{7F}", [.command]), .controlCharacter),
        (KeyChord("ö", [.command]), .notAUSKeyboardCharacter),
        (KeyChord(.function(21)), .keyOutOfRange),
        (KeyChord(.keypad(.digit(10))), .keyOutOfRange),
    ])
    func forbiddenEncodingsAreDetected(chord: KeyChord, issue: KeyChord.EncodingIssue) {
        #expect(chord.encodingIssue == issue)
    }

    @Test func everyDefaultBindingIsCanonicallyEncoded() {
        for preset in KeyBindingPreset.allCases {
            for (id, shortcuts) in preset.table {
                for shortcut in shortcuts {
                    #expect(shortcut.chord.encodingIssue == nil, "\(preset) \(id): \(shortcut)")
                }
            }
        }
    }

    static let keyCodes: [(Character, UInt16)] = [
        ("e", 0x0E), ("1", 0x12), ("/", 0x2C), ("?", 0x2C), ("+", 0x18), ("[", 0x21), ("`", 0x32),
    ]

    @Test(arguments: keyCodes)
    func usVirtualKeyCodes(character: Character, code: UInt16) {
        #expect(KeyChord(character).usVirtualKeyCode == code)
    }

    @Test func namedKeyCodes() {
        #expect(KeyChord(.function(2)).usVirtualKeyCode == 0x78)
        #expect(KeyChord(.menu).usVirtualKeyCode == 0x6E)
        #expect(KeyChord(.keypad(.multiply)).usVirtualKeyCode == 0x43)
        #expect(KeyChord(.keypad(.plus)).usVirtualKeyCode == 0x45)
        #expect(KeyChord(.keypad(.minus)).usVirtualKeyCode == 0x4E)
        #expect(KeyChord(.keypad(.digit(1))).usVirtualKeyCode == 0x53)
        #expect(KeyChord(.delete).usVirtualKeyCode == 0x33)
    }

    @Test func usPhysicalChordAddsShiftForShiftedCharacters() {
        #expect(KeyChord("?", [.command]).usPhysicalChord == KeyChord("/", [.shift, .command]))
        #expect(KeyChord("+", [.control]).usPhysicalChord == KeyChord("=", [.control, .shift]))
        #expect(KeyChord("c", [.command]).usPhysicalChord == KeyChord("c", [.command]))
    }

    @Test func modifierMasks() {
        let all: KeyChord.Modifiers = [.control, .option, .shift, .command]
        #expect(all.carbonModifiers == 0x100 | 0x200 | 0x800 | 0x1000)
        #expect(all.glyphs == "⌃⌥⇧⌘")
        #expect(KeyChord.Modifiers.function.eventModifierFlagsRawValue == 1 << 23)
    }

    @Test func globalBindingsArePhysicalKeyCodes() throws {
        let global = try #require(KeyBindingPreset.windows.bindings(for: .appGlobalNewWindow).first)
        #expect(global.kind == .physical(keyCode: 0x0E))
        #expect(global.isGlobal)
        #expect(global.chord.modifiers.carbonModifiers == 0x100 | 0x800, "cmdKey | optionKey (⌥⌘E, D-05)")
    }

    // MARK: Grammar (KeyBindings.json)

    @Test(arguments: [
        ("ctrl+shift+cmd+t", KeyChord("t", [.control, .shift, .command])),
        ("f2", KeyChord(.function(2))),
        ("cmd++", KeyChord("+", [.command])),
        ("+", KeyChord("+")),
        ("ctrl+=", KeyChord("=", [.control])),
        ("cmd+num+", KeyChord(.keypad(.plus), [.command])),
        ("num+", KeyChord(.keypad(.plus))),
        ("num*", KeyChord(.keypad(.multiply))),
        ("num-", KeyChord(.keypad(.minus))),
        ("cmd+delete", KeyChord(.delete, [.command])),
        ("forwarddelete", KeyChord(.forwardDelete)),
        ("opt+space", KeyChord(.space, [.option])),
        ("ctrl+shift+tab", KeyChord(.tab, [.control, .shift])),
        ("ctrl+shift+pageup", KeyChord(.pageUp, [.control, .shift])),
        ("cmd+[", KeyChord("[", [.command])),
        ("shift+cmd+/", KeyChord("/", [.shift, .command])),
        ("cmd+?", KeyChord("?", [.command])),
        ("escape", KeyChord(.escape)),
        ("return", KeyChord(.return)),
        ("enter", KeyChord(.enter)),
        ("help", KeyChord(.help)),
        ("menu", KeyChord(.menu)),
        ("cmd+up", KeyChord(.upArrow, [.command])),
        ("f20", KeyChord(.function(20))),
        ("fn+ctrl+f", KeyChord("f", [.function, .control])),
    ])
    func grammarParsesAndRoundTrips(text: String, chord: KeyChord) {
        #expect(KeyChord(grammar: text) == chord)
        #expect(chord.grammar == text)
    }

    @Test(arguments: [
        "", "cmd", "cmd+", "shift+cmd+ctrl+t", "cmd+cmd+t", "meta+t", "cmd+T", "cmd+{", "Cmd+t", "cmd+f21", "cmd+tab tab",
        "ctrl+opt+shift+cmd+", "cmd+ab", "num10",
    ])
    func malformedGrammarIsRejected(text: String) {
        #expect(KeyChord(grammar: text) == nil)
    }

    @Test(arguments: [
        ("f2", KeyShortcut(KeyChord(.function(2)))),
        ("return@list", KeyShortcut(KeyChord(.return), scope: .browser)),
        ("forwarddelete@list@trash", KeyShortcut(KeyChord(.forwardDelete), scope: .browser, location: .trash)),
        ("cmd+delete@outsidetrash", KeyShortcut(KeyChord(.delete, [.command]), location: .outsideTrash)),
        ("opt+cmd+e@global", KeyShortcut(KeyChord("e", [.option, .command]), scope: .global)),
        ("opt+space@items", KeyShortcut(KeyChord(.space, [.option]), scope: .itemList)),
        ("num*@tree", KeyShortcut(KeyChord(.keypad(.multiply)), scope: .navigationTree)),
    ])
    func shortcutGrammarRoundTrips(text: String, shortcut: KeyShortcut) {
        #expect(KeyShortcut(grammar: text) == shortcut)
        #expect(shortcut.grammar == text)
    }

    @Test(arguments: ["f2@nowhere", "f2@list@list", "f2@trash@list", "f2@anywhere", "@list", "f2@list@trash@x"])
    func malformedShortcutGrammarIsRejected(text: String) {
        #expect(KeyShortcut(grammar: text) == nil)
    }

    @Test func everyDefaultBindingRoundTripsThroughTheGrammar() {
        for preset in KeyBindingPreset.allCases {
            for (id, shortcuts) in preset.table {
                for shortcut in shortcuts where shortcut.kind != .character || shortcut.scope == .window {
                    #expect(KeyShortcut(grammar: shortcut.grammar) == shortcut, "\(id): \(shortcut.grammar)")
                }
            }
        }
    }

    @Test func codableUsesTheGrammar() throws {
        let shortcut = KeyShortcut(KeyChord("t", [.control, .shift, .command]))
        let data = try JSONEncoder().encode([shortcut])
        #expect(String(decoding: data, as: UTF8.self) == "[\"ctrl+shift+cmd+t\"]")
        #expect(try JSONDecoder().decode([KeyShortcut].self, from: data) == [shortcut])
        #expect(throws: DecodingError.self) { try JSONDecoder().decode([KeyChord].self, from: Data("[\"cmd+T\"]".utf8)) }
        #expect(throws: DecodingError.self) { try JSONDecoder().decode([KeyShortcut].self, from: Data("[\"f2@moon\"]".utf8)) }
    }

    // MARK: Notation and display

    @Test(arguments: [
        ("⌃⇧⌘T", KeyChord("t", [.control, .shift, .command])),
        ("⌘⌫", KeyChord(.delete, [.command])),
        ("⇧F6", KeyChord(.function(6), [.shift])),
        ("⌥Space", KeyChord(.space, [.option])),
        ("⌘ Num+", KeyChord(.keypad(.plus), [.command])),
        ("Num *", KeyChord(.keypad(.multiply))),
        ("⌃⇧PgUp", KeyChord(.pageUp, [.control, .shift])),
        ("⌘−", KeyChord("-", [.command])),
        ("fn⌃F", KeyChord("f", [.function, .control])),
        ("Menu key", KeyChord(.menu)),
    ])
    func notationParses(text: String, chord: KeyChord) {
        #expect(KeyChord(notation: text) == chord)
    }

    @Test func notationRejectsGarbage() {
        #expect(KeyChord(notation: "") == nil)
        #expect(KeyChord(notation: "⌘") == nil)
        #expect(KeyChord(notation: "⌘Foo") == nil)
        #expect(KeyChord(notation: "⌘{") == nil)
    }

    @Test(arguments: [
        (KeyChord("t", [.control, .shift, .command]), "⌃⇧⌘T"),
        (KeyChord("c", [.shift, .command]), "⇧⌘C"),
        (KeyChord(.delete, [.command]), "⌘⌫"),
        (KeyChord(.forwardDelete, [.shift]), "⇧⌦"),
        (KeyChord(.return, [.option, .command]), "⌥⌘↩"),
        (KeyChord("-", [.command]), "⌘−"),
        (KeyChord("+", [.control]), "⌃+"),
        (KeyChord("1", [.control, .option, .command]), "⌃⌥⌘1"),
        (KeyChord(.function(2)), "F2"),
        (KeyChord(.function(6), [.shift]), "⇧F6"),
        (KeyChord(.pageDown, [.control, .shift]), "⌃⇧⇟"),
        (KeyChord(.escape), "⎋"),
        (KeyChord(.tab, [.control]), "⌃⇥"),
        (KeyChord(.keypad(.plus), [.command]), "⌘ Num+"),
        (KeyChord(.keypad(.minus)), "Num−"),
    ])
    func displayStrings(chord: KeyChord, expected: String) {
        LocalizationOverride.withLanguage("en") { #expect(chord.displayString() == expected) }
    }

    @Test func spaceAndFunctionKeyPrefixAreLocalized() {
        LocalizationOverride.withLanguage("en") {
            #expect(KeyChord(.space, [.option]).displayString() == "⌥Space")
            #expect(KeyChord(.function(2)).displayString(showsFunctionKeyPrefix: true) == "fn F2")
            #expect(KeyChord(.menu).displayString() == "Menu")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(KeyChord(.space, [.option]).displayString() == "⌥Leertaste")
            #expect(KeyChord(.function(10), [.shift]).displayString(showsFunctionKeyPrefix: true) == "fn ⇧F10")
            #expect(KeyChord(.help).displayString() == "Hilfe")
        }
    }

    @Test func hiddenEqualsAlternatesOptOutOfLocalization() {
        #expect(!KeyShortcut(KeyChord("=", [.command])).allowsAutomaticKeyEquivalentLocalization)
        #expect(KeyShortcut(KeyChord("+", [.command])).allowsAutomaticKeyEquivalentLocalization)
        #expect(KeyShortcut(KeyChord("[", [.command])).allowsAutomaticKeyEquivalentLocalization)
    }

    // MARK: Scopes and collisions

    @Test func scopesHaveAbbreviationsAndTitles() {
        #expect(Set(KeyShortcut.Scope.allCases.map(\.abbreviation)).count == KeyShortcut.Scope.allCases.count)
        for scope in KeyShortcut.Scope.allCases {
            LocalizationOverride.withLanguage("en") { #expect(scope.title != scope.titleKey) }
            LocalizationOverride.withLanguage("de") { #expect(scope.title != scope.titleKey) }
        }
        LocalizationOverride.withLanguage("de") { #expect(KeyShortcut.Scope.navigationTree.title == "Navigationsbereich") }
    }

    @Test func scopeOverlap() {
        #expect(KeyShortcut.Scope.browser.overlaps(.itemList))
        #expect(KeyShortcut.Scope.navigationTree.overlaps(.browser))
        #expect(!KeyShortcut.Scope.itemList.overlaps(.navigationTree))
        #expect(!KeyShortcut.Scope.window.overlaps(.addressField))
        #expect(KeyShortcut.Scope.itemList.responderChain == [.itemList, .browser])
        #expect(KeyShortcut.Scope.browser.responderChain == [.browser])
        #expect(KeyShortcut.Scope.renameField.responderChain == [.renameField])
    }

    @Test func collisionRules() {
        let windowDelete = KeyShortcut(KeyChord(.delete, [.command]))
        let trashDelete = KeyShortcut(KeyChord(.delete, [.command]), location: .trash)
        let outsideDelete = KeyShortcut(KeyChord(.delete, [.command]), location: .outsideTrash)
        #expect(!windowDelete.collides(with: trashDelete), "a Trash binding shadows by design")
        #expect(!outsideDelete.collides(with: trashDelete))
        #expect(windowDelete.collides(with: outsideDelete))
        let menuReturn = KeyShortcut(KeyChord(.return, [.command]))
        #expect(!menuReturn.collides(with: KeyShortcut(KeyChord(.return, [.command]), scope: .searchField)), "fields receive W chords by forwarding")
        #expect(menuReturn.collides(with: KeyShortcut(KeyChord(.return, [.command]), scope: .itemList)), "a menu equivalent eats the list key")
        #expect(!KeyShortcut(KeyChord("1", [.command])).collides(with: KeyShortcut(KeyChord("1", [.command]), scope: .properties)))
        let listArrow = KeyShortcut(KeyChord(.leftArrow), scope: .itemList)
        #expect(!listArrow.collides(with: KeyShortcut(KeyChord(.leftArrow), scope: .navigationTree)))
        #expect(!listArrow.collides(with: KeyShortcut(KeyChord(.leftArrow), scope: .browser)), "the specific scope handles the key first")
        #expect(listArrow.collides(with: KeyShortcut(KeyChord(.leftArrow), scope: .itemList)))
        let global = KeyShortcut(KeyChord("e", [.option, .command]), scope: .global)
        #expect(global.collides(with: KeyShortcut(KeyChord("e", [.option, .command]), scope: .properties)))
        #expect(!global.collides(with: KeyShortcut(KeyChord("e", [.shift, .command]))))
        #expect(!global.collides(with: KeyShortcut(KeyChord("e", [.shift, .option, .command]))))
    }
}
