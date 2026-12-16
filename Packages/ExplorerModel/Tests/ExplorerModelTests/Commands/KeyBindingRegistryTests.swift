import ExplorerCore
import ExplorerModelTestSupport
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct KeyBindingRegistryTests {
    /// kVK_ANSI_R, kVK_ANSI_Semicolon, kVK_ANSI_LeftBracket.
    private let keyR: UInt16 = 0x0F
    private let keySemicolon: UInt16 = 0x29
    private let keyLeftBracket: UInt16 = 0x21

    // MARK: MENUS-G2

    @Test func usLayoutShowsTheCanonicalChords() async throws {
        let fixture = try await ModelFixture.make()
        let registry = fixture.app.keyBindings
        let refresh = try #require(registry.effectiveShortcut(for: .viewRefresh))
        #expect(refresh.displayString == refresh.canonicalDisplayString)
        #expect(refresh.physicalChords.contains(PhysicalChord(keyCode: keyR, modifiers: [.command])))
        #expect(refresh.source == .binding(.preset))
        LocalizationOverride.withLanguage("en") {
            #expect(refresh.canonicalLabel == "US: " + refresh.canonicalDisplayString)
            #expect(registry.toolTip(for: .viewRefresh, title: "Refresh").contains(refresh.displayString))
        }
        #expect(registry.command(for: KeyChord("r", [.command]), focus: .itemList) == .viewRefresh)
        #expect(registry.revision >= 1)
    }

    @Test func layoutKeysAreShownWithTheirCaps() async throws {
        let fixture = try await ModelFixture.make { fakes, _ in
            // A German-like layout: the US ";" key types "ö".
            fakes.keyboardLayouts.currentLayout = KeyboardLayoutInfo(identifier: "com.apple.keylayout.German", localizedName: "German", languageCode: "de")
            fakes.keyboardLayouts.table[0x29] = (plain: "ö", shifted: "Ö")
            fakes.keyboardLayouts.table[0x1B] = (plain: "ß", shifted: "?")
        }
        let registry = fixture.app.keyBindings
        #expect(registry.layout.identifier == "com.apple.keylayout.German")
        #expect(registry.displayString(physical: PhysicalChord(keyCode: keySemicolon, modifiers: [.command]), canonical: KeyChord("[", [.command])) == "⌘Ö")
        #expect(registry.displayString(physical: PhysicalChord(keyCode: 0x1B, modifiers: [.shift, .command]), canonical: KeyChord("?", [.command])) == "⌘?")
        #expect(registry.displayString(physical: PhysicalChord(keyCode: 0x24, modifiers: [.command]), canonical: KeyChord(.return, [.command])) == KeyChord(.return, [.command]).displayString())
    }

    // MARK: MENUS-G14

    /// On German, `=` is ⇧ plus the 0 key and `+` has its own key: the hidden `=` alternates of
    /// Zoom In (⌘=) and Bigger (⌃⌘=) both answer ⌃⇧⌘0, so they get no menu item there; ⌘+ and
    /// ⌃⌘+ keep working. On U.S. the alternates stay (`+` needs ⇧ there).
    @Test func layoutRedundantAlternatesGetNoMenuItem() async throws {
        let zeroKey: UInt16 = 0x1D, plusKey: UInt16 = 0x1E
        let fixture = try await ModelFixture.make()
        let registry = fixture.app.keyBindings
        #expect(registry.hiddenMenuAlternates(for: .viewZoomIn).contains { $0.chord == KeyChord("=", [.command]) }, "U.S. keeps ⌘=")
        #expect(registry.hiddenMenuAlternates(for: .viewTextBigger).contains { $0.chord == KeyChord("=", [.control, .command]) })
        #expect(registry.layoutRedundantAlternates.isEmpty)

        // The German probe table as AppKit answers it (measured on macOS 26).
        var table = fixture.fakes.keyEquivalents.table
        for (chord, _) in table where chord.keyCode == zeroKey || chord.keyCode == plusKey { table[chord] = nil }
        for (chord, matches) in table {
            table[chord] = matches.filter { $0.key != .character("=") && $0.key != .character("+") }
        }
        table[PhysicalChord(keyCode: plusKey, modifiers: [.command])] = [KeyChord("+", [.command])]
        table[PhysicalChord(keyCode: plusKey, modifiers: [.control, .command])] = [KeyChord("+", [.control, .command])]
        table[PhysicalChord(keyCode: zeroKey, modifiers: [.shift, .command])] = [KeyChord("=", [.command])]
        table[PhysicalChord(keyCode: zeroKey, modifiers: [.control, .shift, .command])] = [KeyChord("=", [.control, .command]), KeyChord("=", [.command])]
        fixture.fakes.keyEquivalents.table = table
        fixture.fakes.keyboardLayouts.currentLayout = KeyboardLayoutInfo(identifier: "com.apple.keylayout.German", localizedName: "German", languageCode: "de")
        fixture.app.inputSourceDidChange()

        #expect(!registry.hiddenMenuAlternates(for: .viewZoomIn).contains { $0.chord.key == .character("=") }, "no ⌘= item on German")
        #expect(!registry.hiddenMenuAlternates(for: .viewTextBigger).contains { $0.chord.key == .character("=") }, "no ⌃⌘= item on German")
        let report = try #require(registry.reachability)
        let ambiguous = report.entries.filter { if case .ambiguous = $0.reachability { true } else { false } }
        #expect(ambiguous.isEmpty, "no physical chord fires two commands: \(ambiguous.map(\.command.rawValue))")
        #expect(report.reachability(of: KeyShortcut(KeyChord("+", [.command])), for: .viewZoomIn)?.physicalChords
            == [PhysicalChord(keyCode: plusKey, modifiers: [.command])], "⌘+ zooms in")
        #expect(report.reachability(of: KeyShortcut(KeyChord("+", [.control, .command])), for: .viewTextBigger)?.physicalChords
            == [PhysicalChord(keyCode: plusKey, modifiers: [.control, .command])], "⌃⌘+ makes the text bigger")
        #expect(registry.shortcuts(for: .viewZoomIn).contains { $0.chord == KeyChord("=", [.command]) }, "the canonical bindings stay")

        // Back on U.S. the alternates come back.
        fixture.fakes.keyEquivalents.table = FakeServices.usMenuTable
        fixture.fakes.keyboardLayouts.currentLayout = KeyboardLayoutInfo(identifier: "com.apple.keylayout.US", localizedName: "U.S.", languageCode: "en")
        fixture.app.inputSourceDidChange()
        #expect(registry.layoutRedundantAlternates.isEmpty)
        #expect(registry.hiddenMenuAlternates(for: .viewZoomIn).contains { $0.chord == KeyChord("=", [.command]) })
    }

    /// The layout's own key caps decide (UCKeyTranslate): where no key types `=` without ⇧, the
    /// hidden `=` alternates are not installed and the probe checks only the installed bindings;
    /// switching the input source recomputes it.
    @Test func theLayoutDecidesWhetherEqualsAlternatesAreInstalled() async throws {
        let fixture = try await ModelFixture.make()
        let registry = fixture.app.keyBindings
        #expect(registry.layoutTraits == .us)
        fixture.fakes.keyboardLayouts.currentLayout = KeyboardLayoutInfo(identifier: "com.apple.keylayout.German", localizedName: "German", languageCode: "de")
        fixture.fakes.keyboardLayouts.table = FakeKeyboardLayouts.germanTable
        fixture.app.inputSourceDidChange()
        #expect(registry.layoutTraits == .equalsNeedsShift)
        #expect(!registry.hiddenMenuAlternates(for: .viewZoomIn).contains { $0.chord.key == .character("=") })
        #expect(!registry.hiddenMenuAlternates(for: .viewTextBigger).contains { $0.chord.key == .character("=") })
        let report = try #require(registry.reachability)
        #expect(!report.entries.contains { $0.command == .viewZoomIn && $0.shortcut.chord == KeyChord("=", [.command]) }, "not probed: not installed")
        #expect(report.entries.contains { $0.command == .viewZoomIn && $0.shortcut.chord == KeyChord("+", [.command]) })
        #expect(registry.shortcuts(for: .viewZoomIn).contains { $0.chord == KeyChord("=", [.command]) }, "the canonical bindings stay")

        // Swiss German types `=` with ⇧ too; a layout with an unshifted `=` key installs them.
        #expect(KeyBindingRegistry.layoutTraits { $0 == 0x18 ? KeyTranslation(characters: "=") : KeyTranslation(characters: "a") } == .us)
        #expect(KeyBindingRegistry.layoutTraits { _ in nil } == .us, "nothing translated: the canonical layout")
        fixture.fakes.keyboardLayouts.currentLayout = .us
        fixture.fakes.keyboardLayouts.table = FakeKeyboardLayouts.usTable
        fixture.app.inputSourceDidChange()
        #expect(registry.layoutTraits == .us)
        #expect(registry.hiddenMenuAlternates(for: .viewZoomIn).contains { $0.chord == KeyChord("=", [.command]) })
    }

    @Test func inputSourceChangesReloadWithoutRelaunch() async throws {
        let fixture = try await ModelFixture.make()
        let registry = fixture.app.keyBindings
        let before = registry.revision
        fixture.fakes.keyboardLayouts.currentLayout = KeyboardLayoutInfo(identifier: "com.apple.keylayout.Dvorak", localizedName: "Dvorak")
        fixture.app.inputSourceDidChange()
        #expect(registry.revision == before + 1)
        #expect(registry.layout.localizedName == "Dvorak")
        #expect(registry.reachability?.layout.localizedName == "Dvorak")
    }

    // MARK: MENUS-G22

    @Test func appShortcutsWinAndAreReadOnly() async throws {
        let fixture = try await ModelFixture.make()
        let registry = fixture.app.keyBindings
        let title = CommandCatalog.title(of: .viewRefresh)
        fixture.fakes.userKeyEquivalents.equivalents = [title: "^@r"]
        fixture.app.inputSourceDidChange()
        #expect(registry.isSetByAppShortcut(.viewRefresh))
        #expect(registry.command(for: KeyChord("r", [.control, .command]), focus: .itemList) == .viewRefresh)
        #expect(registry.effectiveShortcut(for: .viewRefresh)?.source == .appShortcut)
        #expect(registry.diagnostics().contains { $0.command == .viewRefresh && $0.isAppShortcut })
        let bindings = registry.shortcuts(for: .viewRefresh)
        registry.assign([KeyShortcut(KeyChord("y", [.command, .option]))], to: .viewRefresh)
        #expect(registry.shortcuts(for: .viewRefresh) == bindings, "App Shortcut commands are read-only here")
    }

    @Test func appShortcutTitlesMapToCommands() {
        LocalizationOverride.withLanguage("en") {
            let map = KeyBindingRegistry.appShortcuts(from: ["Refresh": "@r", "No Such Command": "@x", CommandCatalog.title(of: .editCopy): ""])
            #expect(map[.viewRefresh] == KeyChord("r", [.command]))
            #expect(map.count == 1)
            #expect(map[.editCopy] == nil, "empty codes are ignored")
            #expect(!map.values.contains(KeyChord("x", [.command])))
        }
        LocalizationOverride.withLanguage("en") {
            #expect(KeyBindingRegistry.appShortcutBadge == "Set by macOS (App Shortcuts)")
        }
    }

    @Test func userKeyEquivalentCodes() {
        #expect(UserKeyEquivalentCode.chord(from: "@r") == KeyChord("r", [.command]))
        #expect(UserKeyEquivalentCode.chord(from: "@R") == KeyChord("r", [.command, .shift]), "uppercase letters imply ⇧")
        #expect(UserKeyEquivalentCode.chord(from: "~^$@k") == KeyChord("k", [.option, .control, .shift, .command]))
        #expect(UserKeyEquivalentCode.chord(from: "#@1") == KeyChord(.keypad(.digit(1)), [.command]))
        #expect(UserKeyEquivalentCode.chord(from: "@\u{F704}") == KeyChord(.function(1), [.command]))
        #expect(UserKeyEquivalentCode.chord(from: "@\r") == KeyChord(.return, [.command]))
        #expect(UserKeyEquivalentCode.chord(from: "") == nil)
        #expect(UserKeyEquivalentCode.chord(from: "@ab") == nil)
    }

    // MARK: Editing

    @Test func assignedBindingsReplaceThePresetUntilRemoved() async throws {
        let fixture = try await ModelFixture.make()
        let registry = fixture.app.keyBindings
        let preset = registry.shortcuts(for: .viewRefresh)
        let custom = KeyShortcut(KeyChord("y", [.command, .option]))
        registry.assign([custom], to: .viewRefresh)
        try await eventuallyOnMain { registry.shortcuts(for: .viewRefresh) == [custom] }
        #expect(registry.command(for: KeyChord("y", [.command, .option]), focus: .itemList) == .viewRefresh)
        registry.removeOverride(for: .viewRefresh)
        try await eventuallyOnMain { registry.shortcuts(for: .viewRefresh) == preset }
    }

    // MARK: Preset-linked settings (OPS-083, Appendix B §B.2.7)

    @Test func returnRenamesWhenTheSettingIsTurnedOnInTheWindowsPreset() async throws {
        let fixture = try await ModelFixture.make()
        let registry = fixture.app.keyBindings
        #expect(fixture.app.stores.keyBindings.preset == .windows)
        #expect(registry.command(for: KeyChord(.return), focus: .itemList) == .fileOpen, "the Windows default: ↩ opens")
        try await fixture.set(true, for: AppSettings.Keys.keyboardReturnKeyRenames)
        try await eventuallyOnMain { registry.command(for: KeyChord(.return), focus: .itemList) == .fileRename }
        #expect(registry.shortcuts(for: .fileRename).first == KeyShortcut(KeyChord(.function(2))), "F2 stays the primary rename key")
        #expect(!registry.shortcuts(for: .fileOpen).contains { $0.chord == KeyChord(.return) })
        try await fixture.set(false, for: AppSettings.Keys.keyboardReturnKeyRenames)
        try await eventuallyOnMain { registry.command(for: KeyChord(.return), focus: .itemList) == .fileOpen }
    }

    @Test func deleteAndCommandYFollowTheirLinkedSettings() async throws {
        let fixture = try await ModelFixture.make(settings: [
            AppSettings.Keys.keyboardDeleteKeyAction.name: .string(KeyBindingPreset.DeleteKeyAction.nothing.rawValue),
            AppSettings.Keys.keyboardCommandYAction.name: .string(KeyBindingPreset.CommandYAction.quickLook.rawValue),
        ])
        let registry = fixture.app.keyBindings
        #expect(registry.command(for: KeyChord(.delete), focus: .itemList) != .goBack, "⌫ does nothing")
        #expect(registry.command(for: KeyChord("y", [.command]), focus: .itemList) == .fileQuickLook)
        #expect(!registry.shortcuts(for: .editRedo).contains { $0.chord == KeyChord("y", [.command]) })
    }

    // MARK: MENUS-G3

    @Test func diagnosticsReportSystemAndVoiceOverConflicts() async throws {
        let fixture = try await ModelFixture.make()
        let registry = fixture.app.keyBindings
        let refresh = try #require(registry.displayedShortcut(for: .viewRefresh))
        #expect(registry.status(of: refresh, for: .viewRefresh) == .ok)
        fixture.fakes.systemShortcuts.set(SystemShortcutSnapshot(hotKeys: [
            SymbolicHotKey(id: 118, chord: PhysicalChord(keyCode: keyR, modifiers: [.command]), isEnabled: true),
        ]))
        fixture.app.inputSourceDidChange()
        guard case .takenByMacOS(let name) = registry.status(of: refresh, for: .viewRefresh) else {
            Issue.record("⌘R is taken by the hot key")
            return
        }
        LocalizationOverride.withLanguage("en") {
            #expect(name != nil)
            #expect(ShortcutStatus.takenByMacOS(name: name).text.contains(name ?? ""))
            #expect(ShortcutStatus.ok.text.isEmpty)
            #expect(ShortcutStatus.notTypeable.text == "Not typeable on this keyboard")
        }
        let report = registry.keyPressReport(keyCode: keyR, modifiers: [.command], characters: "r", charactersIgnoringModifiers: "r")
        #expect(report.systemOwner == name)
        #expect(report.modifierGlyphs == "⌘")
        let rows = registry.diagnostics()
        #expect(rows.contains { $0.command == .viewRefresh && !$0.status.isOK })
        #expect(Set(rows.map(\.id)).count == rows.count)
    }

    @Test func keyPressesMatchTheirCommand() async throws {
        let fixture = try await ModelFixture.make()
        let report = fixture.app.keyBindings.keyPressReport(keyCode: keyR, modifiers: [.command], characters: "r", charactersIgnoringModifiers: "r")
        #expect(report.matchedCommand == .viewRefresh)
        #expect(report.systemOwner == nil)
    }
}

@Suite struct ShortcutReachabilityProbeTests {
    private let back = KeyShortcut(KeyChord("[", [.command]))
    private let forward = KeyShortcut(KeyChord("]", [.command]))
    private let refresh = KeyShortcut(KeyChord("r", [.command]))

    @Test func probedChordsCoverTheKeysAndModifiers() {
        #expect(ShortcutReachabilityProbe.modifierCombinations.count == 16)
        #expect(Set(ShortcutReachabilityProbe.modifierCombinations).count == 16)
        #expect(!ShortcutReachabilityProbe.keyCodes.contains(0x35), "Escape is never pressed")
        #expect(ShortcutReachabilityProbe.keyCodes.contains(0x5C))
        #expect(ShortcutReachabilityProbe.probedChords.count == ShortcutReachabilityProbe.keyCodes.count * 16)
    }

    @MainActor
    @Test func bindingsAreReachableUnreachableOrAmbiguous() {
        let bracket = PhysicalChord(keyCode: 0x21, modifiers: [.command])
        let semicolon = PhysicalChord(keyCode: 0x29, modifiers: [.command])
        let r = PhysicalChord(keyCode: 0x0F, modifiers: [.command])
        // On this layout "[" is typed by the ";" key, "]" by no key, and ⌘R also fires Back.
        let matcher = TableKeyEquivalentMatcher(table: [semicolon: [back.chord], r: [refresh.chord, back.chord]])
        let report = ShortcutReachabilityProbe(matcher: matcher).run(
            bindings: [(.goBack, back), (.goForward, forward), (.viewRefresh, refresh)], layout: .us)
        #expect(report.reachability(of: forward, for: .goForward) == .unreachable)
        #expect(report.unreachable.map(\.command) == [.goForward])
        guard case .ambiguous(let chords, let others)? = report.reachability(of: refresh, for: .viewRefresh) else {
            Issue.record("⌘R shares its key with Back")
            return
        }
        #expect(chords == [r])
        #expect(others == [.goBack])
        #expect(report.reachability(of: back, for: .goBack)?.physicalChords.contains(semicolon) == true)
        #expect(report.commandsByPhysicalChord[semicolon] == .goBack)
        #expect(report.commandsByPhysicalChord[r] == .viewRefresh)
        #expect(!report.commandsByPhysicalChord.keys.contains(bracket))
        #expect(report.entries(for: .goBack).count == 1)
        #expect(report.eventCount >= ShortcutReachabilityProbe.probedChords.count)
    }

    @MainActor
    @Test func theUSTableReachesEveryUSBinding() {
        let bindings = [back, forward, refresh]
        let matcher = TableKeyEquivalentMatcher(table: TableKeyEquivalentMatcher.usTable(for: bindings))
        let report = ShortcutReachabilityProbe(matcher: matcher).run(
            bindings: [(.goBack, back), (.goForward, forward), (.viewRefresh, refresh)], layout: .us)
        #expect(report.unreachable.isEmpty)
        #expect(report.entries.allSatisfy { if case .reachable = $0.reachability { true } else { false } })
    }
}
