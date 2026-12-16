import Foundation
import Testing
@testable import ExplorerCore

/// Effective bindings, dispatch, conflicts and KeyBindings.json (CMD-000, CMD-520, MENUS-G2 core part).
struct EffectiveShortcutResolverTests {
    // MARK: Uniqueness per scope (US and German probe tables, MENUS-G14)

    /// The checked-in probe tables: the physical key (named by its US character) and whether ⇧ is
    /// needed for a canonical character on the layout, with automatic key-equivalent localization
    /// on (hidden `=` alternates opt out and are typed as on the layout). German values measured in
    /// MENUS-G1/G4/G6: `[` → Ö, `]` → Ä, `/` → ß, `+` has its own key, `=` is ⇧0, `?` is unreachable.
    enum Probe: String, CaseIterable {
        case us, german

        /// The layout facts the registry derives for the layout (MENUS-G14).
        var traits: KeyboardLayoutTraits {
            switch self {
            case .us: .us
            case .german: .equalsNeedsShift
            }
        }

        /// The physical key of the canonical character on the layout, ignoring modifiers.
        func physicalKey(of character: Character) -> Character? {
            guard case .character(let key)? = physical(KeyShortcut(KeyChord(character)))?.key else { return nil }
            return key
        }

        func physical(_ shortcut: KeyShortcut) -> KeyChord? {
            guard case .character(let character) = shortcut.chord.key else { return shortcut.chord }
            switch self {
            case .us:
                return shortcut.chord.usPhysicalChord
            case .german:
                let table: [Character: (Character, Bool)] = [
                    "[": (";", false), "]": ("'", false), "/": ("-", false), "+": ("]", false), "-": ("/", false),
                    "=": ("0", true), ".": (".", false), ",": (",", false), "y": ("z", false), "z": ("y", false),
                ]
                if character == "?" { return nil }
                let (key, shift) = table[character] ?? (character, false)
                var modifiers = shortcut.chord.modifiers
                if shift { modifiers.insert(.shift) }
                return KeyChord(.character(key), modifiers)
            }
        }
    }

    @Test(arguments: KeyBindingPreset.allCases, Probe.allCases)
    func noTwoCommandsShareAPhysicalChordPerScope(preset: KeyBindingPreset, probe: Probe) {
        for avoidVoiceOverKeys in [false, true] {
            let resolver = EffectiveShortcutResolver(preset: preset, avoidVoiceOverKeys: avoidVoiceOverKeys)
            var bindings: [(CommandID, KeyShortcut, KeyChord)] = []
            for id in CommandCatalog.ids {
                for shortcut in resolver.installedShortcuts(for: id, layout: probe.traits) {
                    guard let physical = probe.physical(shortcut) else {
                        #expect(id == .helpMacExplorerHelp, "\(id): \(shortcut) is unreachable on \(probe)")
                        continue
                    }
                    bindings.append((id, shortcut, physical))
                }
            }
            for (index, lhs) in bindings.enumerated() {
                for rhs in bindings[(index + 1)...] where lhs.0 != rhs.0 && lhs.2 == rhs.2 {
                    var left = lhs.1
                    var right = rhs.1
                    left.chord = lhs.2
                    right.chord = rhs.2
                    #expect(!left.collides(with: right), "\(preset) \(probe): \(lhs.0) \(lhs.1) vs \(rhs.0) \(rhs.1)")
                }
            }
        }
    }

    @Test(arguments: KeyBindingPreset.allCases)
    func resolverReportsNoConflictsForThePresets(preset: KeyBindingPreset) {
        #expect(EffectiveShortcutResolver(preset: preset).conflicts().isEmpty)
        #expect(EffectiveShortcutResolver(preset: preset, avoidVoiceOverKeys: true).conflicts().isEmpty)
    }

    /// MENUS-G14: the hidden `=` alternates of Zoom In (`⌘=`) and Bigger (`⌃⌘=`) are installed
    /// only where `=` is typed without ⇧. On German `=` is ⇧0, so both would sit on the `0` key
    /// next to Actual Size `⌘0` and Group By (None) `⌃⌘0`; AppKit matched both on `⌃⇧⌘0` (the
    /// real probe of KeymapLayoutE2ETests). There the visible `+` key does the job alone.
    @Test func hiddenEqualsAlternatesAreInstalledOnlyWhereEqualsIsUnshifted() {
        let resolver = EffectiveShortcutResolver()
        #expect(resolver.hiddenMenuAlternates(for: .viewZoomIn) == ["⌘=", "⌘Num+"].map(TestShortcut.parse))
        #expect(resolver.hiddenMenuAlternates(for: .viewZoomIn, layout: .us) == ["⌘=", "⌘Num+"].map(TestShortcut.parse))
        #expect(resolver.hiddenMenuAlternates(for: .viewZoomIn, layout: .equalsNeedsShift) == [TestShortcut.parse("⌘Num+")])
        #expect(resolver.hiddenMenuAlternates(for: .viewTextBigger, layout: .us) == [TestShortcut.parse("⌃⌘=")])
        #expect(resolver.hiddenMenuAlternates(for: .viewTextBigger, layout: .equalsNeedsShift).isEmpty)
        #expect(resolver.menuKeyEquivalent(for: .viewZoomIn) == TestShortcut.parse("⌘+"), "the visible + binding stays")
        #expect(resolver.installedShortcuts(for: .viewZoomIn, layout: .equalsNeedsShift) == ["⌘+", "⌘Num+"].map(TestShortcut.parse))
        #expect(resolver.installedShortcuts(for: .viewZoomIn, layout: .us) == resolver.shortcuts(for: .viewZoomIn))
        // Without the rule both alternates would land on the German 0 key with ⇧.
        for id: CommandID in [.viewZoomIn, .viewTextBigger] {
            let equals = resolver.shortcuts(for: id).filter(\.isEqualsKeyEquivalent)
            #expect(equals.count == 1, "\(id)")
            #expect(equals.allSatisfy { Probe.german.physical($0)?.key == .character("0") && Probe.german.physical($0)?.modifiers.contains(.shift) == true })
        }
        #expect(Probe.german.physicalKey(of: "=") == "0")
        #expect(Probe.us.physicalKey(of: "=") == "=")
        // A user who binds = as the visible key keeps it on every layout.
        let custom = EffectiveShortcutResolver(preset: .windows, overrides: [.viewZoomIn: [TestShortcut.parse("⌘=")]])
        #expect(custom.installedShortcuts(for: .viewZoomIn, layout: .equalsNeedsShift) == [TestShortcut.parse("⌘=")])
        #expect(custom.hiddenMenuAlternates(for: .viewZoomIn, layout: .equalsNeedsShift).isEmpty)
    }

    /// MENUS-G1: without key-equivalent localization `⌘/` would land on the screenshot chord ⇧⌘7 on German.
    @Test func germanStatusBarChordNeedsLocalization() {
        let unlocalized = KeyChord("7", [.shift, .command])
        #expect(ReservedChords.entry(matching: unlocalized)?.owner == .screenshots)
        #expect(Probe.german.physical(KeyShortcut(KeyChord("/", [.command]))) == KeyChord("-", [.command]))
    }

    // MARK: Lookups

    @Test func menuKeyEquivalentsAndHiddenAlternates() {
        let resolver = EffectiveShortcutResolver()
        #expect(resolver.menuKeyEquivalent(for: .viewZoomIn) == TestShortcut.parse("⌘+"))
        #expect(resolver.hiddenMenuAlternates(for: .viewZoomIn) == ["⌘=", "⌘Num+"].map(TestShortcut.parse))
        #expect(resolver.menuKeyEquivalent(for: .editRedo) == TestShortcut.parse("⇧⌘Z"))
        #expect(resolver.hiddenMenuAlternates(for: .editRedo) == [TestShortcut.parse("⌘Y")])
        #expect(resolver.menuKeyEquivalent(for: .fileQuickLook) == nil)
        #expect(resolver.displayedShortcut(for: .fileQuickLook) == TestShortcut.parse("Space@L"))
        #expect(resolver.responderShortcuts(for: .fileOpen) == ["⌘↓@L", "↩@L", "⌅@L"].map(TestShortcut.parse))
        #expect(resolver.globalShortcut(for: .appGlobalNewWindow) == TestShortcut.parse("⌥⌘E@G"))
        #expect(resolver.displayedShortcut(for: .appGlobalNewWindow) == TestShortcut.parse("⌥⌘E@G"))
        #expect(resolver.displayedShortcut(for: .tabDuplicate) == nil)
        // A field-scoped menu binding is the item's key equivalent once (Edit ▸ Paste and Match Style).
        #expect(resolver.menuKeyEquivalent(for: .editPasteAndMatchStyle)?.chord == KeyChord("v", [.option, .shift, .command]))
        #expect(resolver.hiddenMenuAlternates(for: .editPasteAndMatchStyle).isEmpty)
    }

    @Test func trashBindingsWinInsideTheTrash() {
        let resolver = EffectiveShortcutResolver()
        #expect(resolver.menuKeyEquivalent(for: .fileDeletePermanently) == TestShortcut.parse("⌥⌘⌫"))
        #expect(resolver.menuKeyEquivalent(for: .fileDeletePermanently, inTrash: true) == TestShortcut.parse("⌘⌫@Tr"))
        #expect(resolver.hiddenMenuAlternates(for: .fileDeletePermanently, inTrash: true) == [TestShortcut.parse("⌥⌘⌫")])
        let finder = EffectiveShortcutResolver(preset: .finder)
        #expect(finder.menuKeyEquivalent(for: .fileMoveToTrash, inTrash: true) == nil)
        #expect(finder.menuKeyEquivalent(for: .trashRestore, inTrash: true) == TestShortcut.parse("⌘⌫@Tr"))
        #expect(finder.menuKeyEquivalent(for: .trashRestore) == nil)
    }

    // MARK: Dispatch (§1.4)

    @Test(arguments: [
        ("⌘⌫", KeyShortcut.Scope.itemList, false, "file.moveToTrash"),
        ("⌘⌫", .itemList, true, "file.deletePermanently"),
        ("⌦", .itemList, false, "file.moveToTrash"),
        ("⌦", .itemList, true, "file.deletePermanently"),
        ("⇧⌦", .navigationTree, false, "file.deletePermanently"),
        ("↩", .itemList, false, "file.open"),
        ("↩", .groupHeader, false, "group.selectAll"),
        ("←", .groupHeader, false, "group.collapse"),
        ("←", .itemList, false, "view.collapseFolder"),
        ("←", .navigationTree, false, "nav.collapse"),
        ("⌫", .itemList, false, "go.back"),
        ("⌘←", .tabStrip, false, "go.back"),
        ("Space", .itemList, false, "file.quickLook"),
        ("⌥Space", .itemList, false, "select.toggleFocused"),
        ("⌘R", .itemList, false, "view.refresh"),
        ("⌘R", .addressField, false, "view.refresh"),
        ("⌘↩", .searchField, false, "file.openInNewTab"),
        ("⌘↩", .itemList, false, "file.openInNewTab"),
        ("⎋", .searchField, false, "search.close"),
        ("⎋", .itemList, false, "view.stop"),
        ("⌥↓", .addressField, false, "address.showHistory"),
        ("⌥⇧⌘V", .renameField, false, "edit.pasteAndMatchStyle"),
        ("⌥⌘E", .dialog, false, "app.globalNewWindow"),
        ("⌥⌘E", .itemList, false, "app.globalNewWindow"),
        ("⌥⇧⌘E", .itemList, false, "drive.ejectAll"),
        ("Num*", .navigationTree, false, "nav.expandAll"),
        ("F2", .itemList, false, "file.rename"),
        ("⇧F10", .navigationTree, false, "window.showContextMenu"),
    ])
    func windowsPresetDispatch(notation: String, focus: KeyShortcut.Scope, inTrash: Bool, expected: String) {
        let resolver = EffectiveShortcutResolver()
        #expect(resolver.command(for: TestShortcut.chord(notation), focus: focus, inTrash: inTrash) == CommandID(expected))
    }

    @Test func dispatchMisses() {
        let resolver = EffectiveShortcutResolver()
        #expect(resolver.command(for: TestShortcut.chord("↩"), focus: .renameField) == nil, "the field handles its own Return")
        #expect(resolver.command(for: TestShortcut.chord("⌥⇧⌘V"), focus: .itemList) == nil, "Paste and Match Style is a field command")
        #expect(resolver.command(for: TestShortcut.chord("Num*"), focus: .itemList) == nil, "keypad keys are tree-only (D-66)")
        #expect(resolver.command(for: TestShortcut.chord("⌃⌘J"), focus: .itemList) == nil)
    }

    @Test func finderPresetDispatch() {
        let finder = EffectiveShortcutResolver(preset: .finder)
        #expect(finder.command(for: TestShortcut.chord("↩"), focus: .itemList) == .fileRename)
        #expect(finder.command(for: TestShortcut.chord("⌫"), focus: .itemList) == nil)
        #expect(finder.command(for: TestShortcut.chord("⌘⌫"), focus: .itemList, inTrash: true) == .trashRestore)
        #expect(finder.command(for: TestShortcut.chord("⌦"), focus: .itemList, inTrash: true) == nil)
        #expect(finder.command(for: TestShortcut.chord("⌘Y"), focus: .itemList) == .fileQuickLook)
        #expect(finder.command(for: TestShortcut.chord("⌥Space"), focus: .itemList) == .fileQuickLookFullScreen)
        #expect(finder.command(for: TestShortcut.chord("⇧Space"), focus: .itemList) == .selectToggleFocused)
        #expect(finder.command(for: TestShortcut.chord("⌘1"), focus: .itemList) == .viewLayoutLargeIcons)
        #expect(finder.command(for: TestShortcut.chord("⇧⌘C"), focus: .itemList) == .goThisMac)
        #expect(finder.command(for: TestShortcut.chord("⌘R"), focus: .itemList) == .fileOpenFileLocation)
    }

    // MARK: Overrides

    @Test func overridesReplaceAllBindings() {
        let resolver = EffectiveShortcutResolver(preset: .windows, overrides: [
            .toolsOpenInTerminal: [TestShortcut.parse("⌃⇧⌘T")],
            .fileDuplicate: [],
            .fileRename: ["F2", "↩@L"].map(TestShortcut.parse),
        ])
        #expect(resolver.shortcuts(for: .toolsOpenInTerminal) == [TestShortcut.parse("⌃⇧⌘T")])
        #expect(resolver.shortcuts(for: .fileDuplicate).isEmpty)
        #expect(resolver.source(for: .fileDuplicate) == .override)
        #expect(resolver.source(for: .fileOpen) == .preset)
        #expect(resolver.command(for: TestShortcut.chord("⌃⇧⌘T"), focus: .itemList) == .toolsOpenInTerminal)
        #expect(resolver.command(for: TestShortcut.chord("⌘D"), focus: .itemList) == nil)
        // ↩ now collides with file.open in the list scope.
        let conflicts = resolver.conflicts()
        #expect(conflicts.count == 1)
        #expect(Set(conflicts.first?.bindings.map(\.command) ?? []) == [.fileOpen, .fileRename])
    }

    @Test func voiceOverRemapSource() {
        let resolver = EffectiveShortcutResolver(preset: .windows, overrides: [.sortByType: [TestShortcut.parse("⌃⌥⌘3")]], avoidVoiceOverKeys: true)
        #expect(resolver.source(for: .sortByName) == .voiceOverRemap)
        #expect(resolver.shortcuts(for: .sortByType) == [TestShortcut.parse("⌃⌥⌘3")], "user overrides win over the remap")
        #expect(resolver.source(for: .sortByDateAccessed) == .preset)
        #expect(resolver.defaultBindings(for: .sortBySize) == [TestShortcut.parse("⌥⌘4")])
    }

    @Test func replacingReassignsAfterConfirmation() {
        let resolver = EffectiveShortcutResolver()
        let chord = TestShortcut.parse("⌘R")
        #expect(resolver.commandsConflicting(with: chord, assignedTo: .toolsOpenInTerminal) == [.viewRefresh])
        let overrides = resolver.overrides(assigning: [chord], to: .toolsOpenInTerminal, replacing: [.viewRefresh])
        #expect(overrides[.toolsOpenInTerminal] == [chord])
        #expect(overrides[.viewRefresh] == [TestShortcut.parse("F5")])
        let updated = EffectiveShortcutResolver(preset: .windows, overrides: overrides)
        #expect(updated.conflicts().isEmpty)
        // Assigning the preset value again drops the override.
        let reset = updated.overrides(assigning: ["⌘R", "F5"].map(TestShortcut.parse), to: .viewRefresh)
        #expect(reset[.viewRefresh] == nil)
    }

    @Test func presetSwitchListsTheChangedBindings() {
        let windows = EffectiveShortcutResolver(preset: .windows)
        let finder = EffectiveShortcutResolver(preset: .finder)
        let changes = windows.changes(to: finder)
        #expect(Set(changes.map(\.command)) == Set(KeyBindingPreset.finder.differences(from: .windows)))
        let refresh = changes.first { $0.command == .viewRefresh }
        #expect(refresh?.old == ["⌘R", "F5"].map(TestShortcut.parse))
        #expect(refresh?.new == ["⌥⌘R", "F5"].map(TestShortcut.parse))
    }

    // MARK: KeyBindings.json

    @Test func documentRoundTrip() throws {
        let json = """
        {
          "version": 1,
          "preset": "windows",
          "bindings": {
            "tools.openInTerminal": ["ctrl+shift+cmd+t"],
            "file.duplicate": [],
            "file.rename": ["f2", "return@list"]
          }
        }
        """
        let document = try JSONDecoder().decode(EffectiveShortcutResolver.OverrideDocument.self, from: Data(json.utf8))
        let (options, diagnostics) = EffectiveShortcutResolver.options(from: document)
        #expect(diagnostics.isEmpty)
        #expect(options.preset == .windows)
        #expect(options.overrides[.toolsOpenInTerminal] == [TestShortcut.parse("⌃⇧⌘T")])
        #expect(options.overrides[.fileDuplicate] == [])
        #expect(options.overrides[.fileRename] == ["F2", "↩@L"].map(TestShortcut.parse))
        let resolver = EffectiveShortcutResolver(options)
        #expect(resolver.command(for: TestShortcut.chord("⌃⇧⌘T"), focus: .itemList) == .toolsOpenInTerminal)
        let written = EffectiveShortcutResolver.document(for: options)
        #expect(written == document)
        let data = try JSONEncoder().encode(written)
        #expect(try JSONDecoder().decode(EffectiveShortcutResolver.OverrideDocument.self, from: data) == document)
    }

    @Test func invalidEntriesAreIgnoredWithDiagnostics() throws {
        let document = EffectiveShortcutResolver.OverrideDocument(version: 1, preset: "windows", bindings: [
            "file.unknownCommand": ["cmd+j"],
            "tools.openInTerminal": ["cmd+shift+t"],
            "edit.copyTo": ["cmd+space"],
            "edit.moveTo": ["cmd+space", "ctrl+shift+cmd+m"],
            "app.quit": ["cmd+x"],
            "app.hide": ["cmd+h"],
            "help.macExplorerHelp": ["cmd+?", "f1"],
            "search.copySearchLink": ["ctrl+cmd+l"],
        ])
        let (options, diagnostics) = EffectiveShortcutResolver.options(from: document)
        #expect(diagnostics.contains(.init(key: "file.unknownCommand", reason: .unknownCommand)))
        #expect(diagnostics.contains(.init(key: "tools.openInTerminal", reason: .malformedBinding("cmd+shift+t"))))
        #expect(diagnostics.contains(.init(key: "edit.copyTo", reason: .reservedChord("cmd+space"))))
        #expect(diagnostics.contains(.init(key: "edit.moveTo", reason: .reservedChord("cmd+space"))))
        #expect(diagnostics.contains(.init(key: "app.quit", reason: .standardItem)))
        #expect(!diagnostics.contains { $0.key == "app.hide" || $0.key == "help.macExplorerHelp" }, "restating standard bindings is harmless")
        #expect(options.overrides[.helpMacExplorerHelp] == nil)
        #expect(diagnostics.count == 5)
        #expect(options.overrides[.toolsOpenInTerminal] == nil, "an entry with only invalid bindings keeps the preset")
        #expect(options.overrides[.editCopyTo] == nil)
        #expect(options.overrides[.editMoveTo] == [TestShortcut.parse("⌃⇧⌘M")])
        #expect(options.overrides[.appQuit] == nil)
        #expect(options.overrides[.searchCopyLink] == [TestShortcut.parse("⌃⌘L")], "aliases are canonicalized")
        // The document itself is not changed by reading it.
        #expect(document.bindings.count == 8)
    }

    @Test func versionAndPresetDiagnostics() {
        let newer = EffectiveShortcutResolver.OverrideDocument(version: 2, preset: "finder", bindings: ["file.rename": ["f2"]])
        let (options, diagnostics) = EffectiveShortcutResolver.options(from: newer)
        #expect(diagnostics == [.init(key: "version", reason: .newerVersion(2))])
        #expect(options.preset == .finder)
        #expect(options.overrides[.fileRename] == [TestShortcut.parse("F2")], "read best-effort")
        let unknown = EffectiveShortcutResolver.OverrideDocument(preset: "emacs")
        let result = EffectiveShortcutResolver.options(from: unknown, avoidVoiceOverKeys: true)
        #expect(result.options.preset == .windows)
        #expect(result.options.avoidVoiceOverKeys)
        #expect(result.diagnostics == [.init(key: "preset", reason: .unknownPreset("emacs"))])
    }

    @Test func documentOmitsOverridesEqualToThePreset() {
        let options = EffectiveShortcutResolver.Options(preset: .finder, overrides: [
            .fileRename: KeyBindingPreset.finder.bindings(for: .fileRename),
            .fileOpen: [],
        ])
        let document = EffectiveShortcutResolver.document(for: options)
        #expect(document.preset == "finder")
        #expect(document.bindings == ["file.open": []])
    }

    /// Performance (Debug build, generous budget: 4 × 50 ms): building the effective table.
    @Test func resolverConstructionIsFast() {
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            for _ in 0..<10 { _ = EffectiveShortcutResolver(preset: .finder, avoidVoiceOverKeys: true).conflicts() }
        }
        #expect(elapsed < .milliseconds(10 * 200))
    }
}
