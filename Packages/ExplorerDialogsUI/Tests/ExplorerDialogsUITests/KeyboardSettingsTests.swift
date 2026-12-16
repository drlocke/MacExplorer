import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerStores
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// Settings ▸ Keyboard (CMD-000, MENUS-G3, MENUS-G15, MENUS-G16, D-60): the preset switch, the
/// searchable editor, the recorder with conflict detection, Reset to Preset and undo.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct KeyboardSettingsTests {
    private func keyboard(_ fixture: SettingsFixture) -> KeyboardSettingsModel { KeyboardSettingsModel(settings: fixture.model) }

    /// ⌃⌘J on a US keyboard.
    private var controlCommandJ: RecordedKey {
        get throws { try #require(RecordedKey(keyCode: 0x26, modifiers: [.control, .command])) }
    }

    @Test func theEditorListsEveryProvidedCommandAndSearches() async throws {
        let fixture = try await SettingsFixture.make()
        let model = keyboard(fixture)
        let all = model.rows
        #expect(all.count == CommandCatalog.descriptors.filter(\.isProvided).count)
        let copy = try #require(all.first { $0.command == .editCopy })
        #expect(copy.shortcuts.contains("⌘C"))
        #expect(!copy.windows.isEmpty)
        model.searchText = inLanguageSync("en") { CommandCatalog.title(of: .editCopy) }
        #expect(model.rows.contains { $0.command == .editCopy })
        #expect(model.rows.count < all.count)
        model.searchText = "zzzz-no-such-command"
        #expect(model.rows.isEmpty)
    }

    // MARK: MENUS-G7

    /// An AZERTY-like layout: the number row types `&`, `é`, `"` …, so AppKit's matching reaches
    /// no ⌃⇧ digit binding by character (the probe reports them unreachable).
    private func azertyFixture() async throws -> SettingsFixture {
        try await SettingsFixture.make { _, fakes in
            fakes.keyboardLayouts.currentLayout = KeyboardLayoutInfo(identifier: "com.apple.keylayout.French", localizedName: "French", languageCode: "fr")
            for (keyCode, caps) in [(UInt16(0x12), ("&", "1")), (0x13, ("é", "2")), (0x14, ("\"", "3")), (0x15, ("'", "4"))] {
                fakes.keyboardLayouts.table[keyCode] = (plain: caps.0, shifted: caps.1)
            }
            for keyCode: UInt16 in [0x12, 0x13, 0x14, 0x15] {
                fakes.keyEquivalents.table[PhysicalChord(keyCode: keyCode, modifiers: [.control, .shift])] = nil
            }
        }
    }

    @Test func digitBindingsThatWorkByKeyPositionAreMarkedOnAZERTY() async throws {
        let fixture = try await azertyFixture()
        fixture.app.keyBindings.reload()
        let model = keyboard(fixture)
        let positional = model.positionalBindings
        #expect(!positional.isEmpty, "the ⌃⇧ digit bindings are unreachable by character")
        #expect(positional.allSatisfy { $0.shortcut.chord.modifiers == [.control, .shift] })
        let entry = try #require(positional.first)
        let row = try #require(model.rows.first { $0.command == entry.command })
        let english = inLanguageSync("en") { model.positionalBadge }
        #expect(english == "Works by key position (AZERTY)")
        #expect(inLanguageSync("de") { model.positionalBadge } == "Funktioniert über die Tastenposition (AZERTY)")
        #expect(row.badges.contains(model.positionalBadge), "the row is marked")
        #expect(!row.hasProblem, "it works, so it is no problem")
        #expect(!model.unreachable.contains { $0.command == entry.command }, "not listed as unreachable")
    }

    @Test func onUSAndGermanNoBindingWorksByPosition() async throws {
        let us = try await SettingsFixture.make()
        #expect(keyboard(us).positionalBindings.isEmpty)
        #expect(!keyboard(us).rows.contains { $0.badges.contains(keyboard(us).positionalBadge) })
        let german = try await SettingsFixture.make { _, fakes in
            fakes.keyboardLayouts.currentLayout = FakeKeyboardLayouts.german
            fakes.keyboardLayouts.table = FakeKeyboardLayouts.germanTable
        }
        #expect(keyboard(german).positionalBindings.isEmpty)
        #expect(KeyboardSettingsModel.layoutFamilyName(of: FakeKeyboardLayouts.german) == "German")
        #expect(KeyboardSettingsModel.layoutFamilyName(of: KeyboardLayoutInfo(identifier: "com.apple.keylayout.Belgian", localizedName: "Belgian")) == "AZERTY")
    }

    @Test func switchingThePresetAsksAndListsTheChanges() async throws {
        let fixture = try await SettingsFixture.make()
        let model = keyboard(fixture)
        #expect(model.preset == .windows)
        let lines = inLanguageSync("en") { model.changeLines(switchingTo: .finder) }
        #expect(!lines.isEmpty)
        fixture.alertAnswers = ["cancel"]
        #expect(await model.switchPreset(to: .finder) == false)
        #expect(model.preset == .windows)
        let question = try #require(fixture.alerts.last)
        #expect(question.buttons.map(\.id) == ["switch", "cancel"])
        fixture.alertAnswers = ["switch"]
        #expect(await model.switchPreset(to: .finder))
        #expect(model.preset == .finder)
        fixture.model.undoManager.undo()
        #expect(model.preset == .windows)
    }

    @Test func recordingAFreeChordAssignsItAndUndoRestoresThePreset() async throws {
        let fixture = try await SettingsFixture.make()
        let model = keyboard(fixture)
        let command = CommandID.viewRefresh
        let before = fixture.app.keyBindings.shortcuts(for: command)
        #expect(await model.record(try controlCommandJ, for: command) == .assigned)
        #expect(fixture.app.keyBindings.shortcuts(for: command).map(\.chord) == [KeyChord(.character("j"), [.control, .command])])
        #expect(model.rows.first { $0.command == command }?.isCustomized == true)
        #expect(model.hasOverrides)
        fixture.model.undoManager.undo()
        #expect(fixture.app.keyBindings.shortcuts(for: command) == before)
        fixture.model.undoManager.redo()
        #expect(fixture.app.keyBindings.shortcuts(for: command).map(\.chord) == [KeyChord(.character("j"), [.control, .command])])
    }

    @Test func aChordOfAnotherCommandAsksToReplace() async throws {
        let fixture = try await SettingsFixture.make()
        let model = keyboard(fixture)
        let commandC = try #require(RecordedKey(keyCode: 0x08, modifiers: [.command]))
        fixture.alertAnswers = ["cancel"]
        #expect(await model.record(commandC, for: .viewRefresh) == .cancelled)
        #expect(fixture.app.keyBindings.shortcuts(for: .editCopy).contains { $0.chord == KeyChord(.character("c"), [.command]) })
        let question = try #require(fixture.alerts.last)
        #expect(question.buttons.first?.id == "replace")
        fixture.alertAnswers = ["replace"]
        #expect(await model.record(commandC, for: .viewRefresh) == .assigned)
        #expect(!fixture.app.keyBindings.shortcuts(for: .editCopy).contains { $0.chord == KeyChord(.character("c"), [.command]) })
        #expect(fixture.app.keyBindings.shortcuts(for: .viewRefresh).contains { $0.chord == KeyChord(.character("c"), [.command]) })
    }

    @Test func removingAndRestoringAShortcut() async throws {
        let fixture = try await SettingsFixture.make()
        let model = keyboard(fixture)
        let defaults = fixture.app.keyBindings.shortcuts(for: .editCopy)
        model.removeShortcuts(of: .editCopy)
        #expect(fixture.app.keyBindings.shortcuts(for: .editCopy).isEmpty)
        model.restoreDefault(of: .editCopy)
        #expect(fixture.app.keyBindings.shortcuts(for: .editCopy) == defaults)
    }

    @Test func resetToPresetAsksAndRemovesEveryOverride() async throws {
        let fixture = try await SettingsFixture.make()
        let model = keyboard(fixture)
        _ = await model.record(try controlCommandJ, for: .viewRefresh)
        fixture.alertAnswers = ["cancel"]
        await model.resetToPreset()
        #expect(model.hasOverrides)
        fixture.alertAnswers = ["reset"]
        await model.resetToPreset()
        #expect(!model.hasOverrides)
        #expect(model.preset == .windows)
    }

    @Test func chooseAnotherShortcutSelectsTheCommandAndStartsTheRecorder() async throws {
        let fixture = try await SettingsFixture.make()
        let model = keyboard(fixture)
        model.searchText = "copy"
        model.chooseAnotherShortcut(for: .fileRename)
        #expect(model.searchText.isEmpty)
        #expect(model.selectedCommand == .fileRename)
        #expect(model.recordingCommand == .fileRename)
    }

    @Test func theVoiceOverSuggestionTurnsOnTheSetting() async throws {
        let fixture = try await SettingsFixture.make()
        let model = keyboard(fixture)
        #expect(!model.showsVoiceOverSuggestion)
        model.acceptVoiceOverSuggestion()
        #expect(fixture.store.settings[AppSettings.Keys.keyboardAvoidVoiceOverKeys])
    }

    // MARK: The recorder control

    @Test func theRecorderReportsKeysAndCancelsWithEscape() throws {
        let control = ShortcutRecorderControl()
        var recorded: [RecordedKey] = []
        var cleared = 0
        control.onRecord = { recorded.append($0) }
        control.onClear = { cleared += 1 }
        control.recorderLabel = "Open MacExplorer from anywhere"
        control.displayTitle = "⌥⌘E"
        #expect(control.accessibilityRole() == .button)
        #expect(control.accessibilityValue() as? String == "⌥⌘E")
        control.startRecording()
        #expect(control.isRecording)
        control.handle(keyEvent("\u{1b}", keyCode: 53))
        #expect(!control.isRecording)
        #expect(recorded.isEmpty)
        control.startRecording()
        control.handle(keyEvent("e", keyCode: 14, modifiers: [.control, .shift, .command]))
        #expect(recorded.map(\.chord) == [KeyChord(.character("e"), [.control, .shift, .command])])
        #expect(recorded.first?.physical.keyCode == 14)
        control.startRecording()
        control.handle(keyEvent("\u{7f}", keyCode: 51))
        #expect(cleared == 1)
    }

    @Test func recordedKeysUseTheUSCharacterOfThePhysicalKey() throws {
        // The German Z key sits where the US Y is (key code 0x10).
        let key = try #require(RecordedKey(keyCode: 0x10, modifiers: [.command]))
        #expect(key.chord == KeyChord(.character("y"), [.command]))
        #expect(RecordedKey(keyCode: 0x7A, modifiers: [])?.chord == KeyChord(.function(1)))
        #expect(RecordedKey(keyCode: 0x3B, modifiers: [.control]) == nil)
    }
}

/// The tag registry editor of Settings ▸ Navigation ▸ Tags (MAC-G022, MAC-G023).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct TagSettingsViewModelTests {
    @Test func tagsAreAddedAndDuplicatesRefused() async throws {
        let fixture = try await SettingsFixture.make()
        let tags = TagSettingsModel(settings: fixture.model)
        let entry = try #require(tags.addTag(named: "  Projekt  ", color: .blue))
        #expect(entry.name == "Projekt")
        #expect(tags.entries.contains { $0.name == "Projekt" && $0.color == .blue })
        #expect(tags.addTag(named: "projekt") == nil)
        #expect(inLanguageSync("en") { tags.lastProblem } != nil)
        #expect(tags.addTag(named: "   ") == nil)
    }

    @Test func theFavoriteStripHasSevenSlotsThatAcceptDrops() async throws {
        let fixture = try await SettingsFixture.make()
        let tags = TagSettingsModel(settings: fixture.model)
        #expect(tags.favoriteSlots.map(\.slot) == Array(1...7))
        tags.addTag(named: "Rot", color: .red)
        tags.addTag(named: "Grün", color: .green)
        // The strip has no gaps (Finder's favourites list): a drop on an empty slot appends.
        tags.placeFavorite("Rot", inSlot: 3)
        #expect(tags.favoriteSlots.first { $0.slot == 1 }?.entry?.name == "Rot")
        tags.placeFavorite("Grün", inSlot: 1)
        #expect(tags.favoriteSlots.prefix(2).map { $0.entry?.name } == ["Grün", "Rot"])
        tags.placeFavorite("Rot", inSlot: 1)
        #expect(tags.favoriteSlots.prefix(2).map { $0.entry?.name } == ["Rot", "Grün"])
        tags.removeFavorite("Rot")
        #expect(tags.favoriteSlots.first?.entry?.name == "Grün")
        #expect(!tags.favoriteSlots.contains { $0.entry?.name == "Rot" })
    }

    @Test func theNavigationPaneFlagOnlyChangesTheRegistry() async throws {
        let fixture = try await SettingsFixture.make()
        let tags = TagSettingsModel(settings: fixture.model)
        let entry = try #require(tags.addTag(named: "Arbeit"))
        tags.setShowInSidebar(false, for: entry)
        #expect(fixture.app.stores.tags.entry(named: "Arbeit")?.showInSidebar == false)
    }

    /// MAC-G023: renaming, recolouring and deleting run the tag commands, which write the items
    /// (progress, undo, the non-indexed-volume report with "Also Scan a Folder…").
    @Test func renameRecolourAndDeleteRunTheTagCommands() async throws {
        let fixture = try await SettingsFixture.make()
        var performed: [(CommandID, CommandPayload?, Location?)] = []
        fixture.app.commands.register(BlockCommandHandler([.navRenameTag, .navTagColor, .navDeleteTag]) { command, context in
            performed.append((command, context.payload, context.clickedLocation))
            return .performed
        })
        let tags = TagSettingsModel(settings: fixture.model)
        let red = try #require(tags.addTag(named: "Rot", color: .red))
        #expect(tags.canEditItems)
        await tags.rename(red, to: "Rot 2")
        await tags.setColor(.blue, for: red)
        await tags.delete(red)
        #expect(performed.map(\.0) == [.navRenameTag, .navTagColor, .navDeleteTag])
        #expect(performed[0].1 == .string("Rot 2"), "the new name as a string payload")
        #expect(performed[1].1 == .integer(TagColor.blue.rawValue))
        #expect(performed[2].1 == nil)
        #expect(performed.allSatisfy { $0.2 == .tag(red.tagRef) }, "the tag is the clicked location")
        await tags.rename(red, to: "  ")
        #expect(performed.count == 3, "an empty name runs nothing")
    }

    @Test func renamingToATakenNameIsRefusedBeforeAnyItemChanges() async throws {
        let fixture = try await SettingsFixture.make()
        let tags = TagSettingsModel(settings: fixture.model)
        let red = try #require(tags.addTag(named: "Rot", color: .red))
        tags.addTag(named: "Blau", color: .blue)
        await tags.rename(red, to: "blau")
        #expect(tags.lastProblem != nil)
        #expect(fixture.app.stores.tags.entry(named: "Rot") != nil)
        #expect(inLanguageSync("de") { loc("settings.tags.count \(12)") } == "12 Objekte")
        #expect(inLanguageSync("en") { loc("settings.tags.count \(1)") } == "1 item")
    }
}
