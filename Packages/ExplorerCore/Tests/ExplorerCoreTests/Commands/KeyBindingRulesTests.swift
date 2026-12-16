import Foundation
import Testing
@testable import ExplorerCore

/// The binding rules of Appendix A §1.3 (MENUS-G8, CMD-000 recorder, rules 5–13).
struct KeyBindingRulesTests {
    @Test(arguments: KeyBindingPreset.allCases)
    func defaultBindingsSatisfyEveryRule(preset: KeyBindingPreset) {
        for avoidVoiceOverKeys in [false, true] {
            let findings = KeyBindingRules.violations(in: preset, avoidVoiceOverKeys: avoidVoiceOverKeys)
            #expect(findings.isEmpty, "\(preset): \(findings.map { "\($0.command) \($0.shortcut) \($0.rule)" })")
        }
    }

    /// Rule 8: a command whose only binding is an F-key appears in the menu bar (today only file.rename).
    @Test func functionKeyOnlyCommandsAreInTheMenuBar() {
        var functionOnly: Set<CommandID> = []
        for preset in KeyBindingPreset.allCases {
            for (id, shortcuts) in preset.table where !shortcuts.isEmpty && shortcuts.allSatisfy({ $0.chord.key.isFunctionKey }) {
                functionOnly.insert(id)
                #expect(MenuLayout.menuBarContains(id), "\(id)")
            }
        }
        #expect(functionOnly == [.fileRename])
    }

    /// Rule 12: every `+` primary has a hidden `=` alternate with the same modifiers.
    @Test func plusBindingsHaveEqualsAlternates() {
        for preset in KeyBindingPreset.allCases {
            for (id, shortcuts) in preset.table {
                for plus in shortcuts where plus.chord.key == .character("+") {
                    #expect(shortcuts.contains(KeyShortcut(KeyChord("=", plus.chord.modifiers))), "\(id)")
                    #expect(shortcuts.first == plus, "\(id): + must be the primary")
                }
            }
        }
    }

    // MARK: Recorder verdicts

    private let resolver = EffectiveShortcutResolver()

    private func rules(_ notation: String, _ command: CommandID) -> [KeyBindingRules.Rule] {
        KeyBindingRules.evaluateAssignment(TestShortcut.parse(notation), to: command, in: resolver).map(\.rule)
    }

    private func refused(_ notation: String, _ command: CommandID) -> Bool {
        KeyBindingRules.evaluateAssignment(TestShortcut.parse(notation), to: command, in: resolver).contains { $0.severity == .refused }
    }

    @Test func recorderRefusesHardReservedChords() {
        #expect(refused("⌘Space", .toolsOpenInTerminal))
        #expect(rules("⌘Space", .toolsOpenInTerminal).contains(.reservedChord))
        #expect(refused("⌥⌘⎋", .toolsOpenInTerminal))
        #expect(refused("⌃⌘Q", .toolsOpenInTerminal))
        #expect(refused("⇧⌘/", .toolsOpenInTerminal))
        #expect(refused("⇧⌘3", .toolsOpenInTerminal))
        #expect(refused("⌘?", .toolsOpenInTerminal), "⌘? is the Help search key on US/ABC")
    }

    @Test func recorderRefusesOptionOnlyPrintableChords() {
        #expect(rules("⌥L", .toolsOpenInTerminal).contains(.printableMenuEquivalent))
        #expect(refused("⌥L", .toolsOpenInTerminal))
        #expect(refused("L", .toolsOpenInTerminal))
        #expect(refused("⇧L", .toolsOpenInTerminal))
        #expect(refused("⇧⌥5", .toolsOpenInTerminal))
        #expect(!refused("⌥L@I", .toolsOpenInTerminal), "responder keys of the list may use ⌥ (with the layout warning)")
    }

    @Test func recorderRefusesFunctionKeyOnlyBindingsForCommandsOutsideTheMenuBar() {
        #expect(!MenuLayout.menuBarContains(.shareShare))
        #expect(rules("F7", .shareShare).contains(.functionKeyOnly))
        #expect(refused("F7", .shareShare))
        #expect(!refused("F7", .toolsOpenInTerminal), "a command in the menu bar may have an F-key only")
        let keeping = KeyBindingRules.evaluateAssignment(TestShortcut.parse("F7"), to: .shareShare, in: EffectiveShortcutResolver(preset: .windows, overrides: [.shareShare: [TestShortcut.parse("⌃⌘J")]]), replacingExisting: false)
        #expect(!keeping.contains { $0.rule == .functionKeyOnly }, "a non-F binding next to the F-key satisfies rule 8")
    }

    @Test func recorderRefusesTextEditingKeysAsMenuEquivalents() {
        #expect(refused("↩", .toolsOpenInTerminal))
        #expect(refused("⌦", .toolsOpenInTerminal))
        #expect(refused("⌥←", .toolsOpenInTerminal))
        #expect(refused("⌘.", .toolsOpenInTerminal))
        #expect(!rules("↩@L", .toolsOpenInTerminal).contains(.textEditingKey))
        #expect(!rules("⌃⌘←", .toolsOpenInTerminal).contains(.textEditingKey))
    }

    @Test func recorderWarnsOnLatentAndVoiceOverChords() {
        let latent = KeyBindingRules.evaluateAssignment(TestShortcut.parse("⌃1"), to: .fileToggleFavoriteTag1, in: resolver)
        #expect(latent.map(\.rule).contains(.latentChord))
        #expect(latent.map(\.rule).contains(.controlDigit))
        #expect(latent.allSatisfy { $0.severity == .warning })
        let voiceOver = KeyBindingRules.evaluateAssignment(TestShortcut.parse("⌃⌥⌘T"), to: .toolsOpenInTerminal, in: resolver)
        #expect(voiceOver.map(\.rule) == [.controlOption])
        #expect(voiceOver.first?.severity == .warning)
        #expect(rules("⇧⌘1", .toolsOpenInTerminal).contains(.screenshotDigit))
        #expect(!refused("⇧⌘1", .toolsOpenInTerminal), "⇧⌘1/2/8/9/0 only warn")
    }

    @Test func recorderReportsDuplicatesInTheSameScope() throws {
        let findings = KeyBindingRules.evaluateAssignment(TestShortcut.parse("⌘R"), to: .toolsOpenInTerminal, in: resolver)
        let duplicate = try #require(findings.first { $0.rule == .duplicateInScope })
        #expect(duplicate.otherCommand == .viewRefresh)
        #expect(duplicate.severity == .warning)
        LocalizationOverride.withLanguage("en") { #expect(duplicate.message == "Already used by “Refresh”.") }
        LocalizationOverride.withLanguage("de") { #expect(duplicate.message == "Wird bereits von „Aktualisieren“ verwendet.") }
        // The same chord in another scope is allowed (⌘1 in the Properties window).
        #expect(!rules("⌘T@A", .searchInNewTab).contains(.duplicateInScope))
    }

    @Test func recorderRejectsChangesOfStandardItems() {
        #expect(rules("⌘H", .toolsOpenInTerminal).contains(.standardItem))
        #expect(refused("⌘H", .toolsOpenInTerminal))
        #expect(refused("⌃⌘J", .appQuit))
        #expect(!rules("⌘Q", .appQuit).contains(.standardItem))
    }

    @Test func globalHotkeyRules() {
        #expect(rules("⇧E@G", .appGlobalSearch).contains(.globalNeedsCommandOrControl))
        #expect(rules("⌃⌥⌘F@G", .appGlobalSearch).contains(.globalUsesVoiceOverKeys))
        #expect(rules("⇧⌘E@G", .appGlobalSearch).contains(.globalEqualsInAppBinding), "⇧⌘E is Expand to Current Folder")
        #expect(rules("⌥⌘E@G", .appGlobalSearch).contains(.globalEqualsInAppBinding), "⌥⌘E is the global new window hotkey")
        #expect(rules("⌥⇧⌘E@G", .appGlobalSearch).contains(.globalEqualsInAppBinding), "⌥⇧⌘E is Eject All")
        #expect(KeyBindingRules.evaluateAssignment(TestShortcut.parse("⌃⇧⌘E@G"), to: .appGlobalNewWindow, in: resolver).isEmpty,
                "the former default stays a valid choice")
        #expect(KeyBindingRules.evaluateAssignment(TestShortcut.parse("⌃⇧⌘F@G"), to: .appGlobalSearch, in: resolver).isEmpty, "the suggested chord is valid")
    }

    @Test func focusCyclingAlternativeIsFlagged() {
        #expect(rules("⌥⌘⇥", .windowFocusNextArea).contains(.focusCyclingAlternative))
    }

    @Test func encodingIsChecked() {
        let findings = KeyBindingRules.check(KeyShortcut(KeyChord("{", [.command])), for: .toolsOpenInTerminal, strict: false)
        #expect(findings.map(\.rule).contains(.encoding))
    }

    @Test func strictModeRefusesEverything() {
        let findings = KeyBindingRules.check(KeyShortcut(KeyChord("1", [.control])), for: .fileToggleFavoriteTag1, strict: true)
        #expect(!findings.isEmpty)
        #expect(findings.allSatisfy { $0.severity == .refused })
        let annotated = KeyBindingRules.check(KeyShortcut(KeyChord("1", [.control, .option, .command])), for: .sortByName, strict: true)
        #expect(annotated.isEmpty, "Sort By keeps ⌃⌥⌘digit for Finder parity")
        let plus = KeyBindingRules.check([KeyShortcut(KeyChord("+", [.command]))], for: .viewZoomIn, in: resolver, strict: true)
        #expect(plus.map(\.rule).contains(.plusWithoutEqualsAlternate))
    }

    @Test func chordClassification() {
        #expect(KeyBindingRules.isTextEditingChord(KeyChord(.return)))
        #expect(KeyBindingRules.isTextEditingChord(KeyChord(.forwardDelete, [.shift])))
        #expect(KeyBindingRules.isTextEditingChord(KeyChord(.space, [.option])))
        #expect(KeyBindingRules.isTextEditingChord(KeyChord(".", [.command])))
        #expect(KeyBindingRules.isTextEditingChord(KeyChord(.leftArrow, [.command])))
        #expect(KeyBindingRules.isTextEditingChord(KeyChord(.home)))
        #expect(!KeyBindingRules.isTextEditingChord(KeyChord(.return, [.command])))
        #expect(!KeyBindingRules.isTextEditingChord(KeyChord(.delete, [.command])))
        #expect(!KeyBindingRules.isTextEditingChord(KeyChord(.upArrow, [.control, .command])))
        #expect(!KeyBindingRules.isTextEditingChord(KeyChord(.pageUp, [.control, .shift])))
        #expect(!KeyBindingRules.isTextEditingChord(KeyChord(.tab, [.control])))
        #expect(KeyBindingRules.isPrintableWithoutCommandOrControl(KeyChord("l", [.option])))
        #expect(!KeyBindingRules.isPrintableWithoutCommandOrControl(KeyChord("l", [.option, .command])))
        #expect(!KeyBindingRules.isPrintableWithoutCommandOrControl(KeyChord(.function(2))))
    }

    @Test func messagesAreLocalized() {
        for rule in KeyBindingRules.Rule.allCases {
            let finding = KeyBindingRules.Finding(rule: rule, severity: .refused, command: .fileOpen, shortcut: KeyShortcut(KeyChord("o", [.command])), otherCommand: .editCut, reservedOwner: .spotlight)
            let english = LocalizationOverride.withLanguage("en") { finding.message }
            let german = LocalizationOverride.withLanguage("de") { finding.message }
            #expect(!english.hasPrefix("shortcut.") && !german.hasPrefix("shortcut."), "\(rule)")
            #expect(english != german, "\(rule) is not translated")
        }
        LocalizationOverride.withLanguage("en") {
            let message = KeyBindingRules.typesCharacterMessage(chord: KeyChord("l", [.option]), character: "@", layoutName: "German")
            #expect(message == "⌥L types @ on your keyboard (German); the file list will treat it as typing.")
        }
        LocalizationOverride.withLanguage("de") {
            let message = KeyBindingRules.typesCharacterMessage(chord: KeyChord("l", [.option]), character: "@", layoutName: "Deutsch")
            #expect(message == "⌥L tippt auf deiner Tastatur (Deutsch) @; die Dateiliste behandelt die Taste als Eingabe.")
            let voiceOver = KeyBindingRules.Finding(rule: .controlOption, severity: .warning, command: .sortByName, shortcut: KeyShortcut(KeyChord("1", [.control, .option, .command])), otherCommand: nil, reservedOwner: nil)
            #expect(voiceOver.message == "Wenn VoiceOver aktiv ist, drücke zuerst VO-Tab.")
        }
    }
}
