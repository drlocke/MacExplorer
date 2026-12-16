import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerStores

/// `KeyBindingsStore` (Appendix A §1.1, CMD-000, D-30): `KeyBindings.json` with preset and
/// overrides, tolerant reading, never rewritten on its own.
@Suite(.timeLimit(.minutes(3)))
struct KeyBindingsStoreTests {
    private func shortcut(_ grammar: String) throws -> KeyShortcut {
        try #require(KeyShortcut(grammar: grammar))
    }

    @Test func freshStoreUsesTheWindowsPresetWithoutOverrides() throws {
        let fixture = try StoreFixture()
        let store = KeyBindingsStore.openSynchronously(fixture.environment)
        #expect(store.preset == .windows)
        #expect(store.state.bindings.isEmpty)
        #expect(store.settingValues.isEmpty)
        #expect(store.options(avoidVoiceOverKeys: false) == EffectiveShortcutResolver.Options())
        store.flushSynchronously()
        #expect(!fixture.storeFileExists(StoreFileName.keyBindings))
    }

    @Test func overridesArePersistedInTheBindingGrammar() throws {
        let fixture = try StoreFixture()
        let store = KeyBindingsStore.openSynchronously(fixture.environment)
        store.setBindings([try shortcut("shift+cmd+k"), try shortcut("f5")], for: .editCopy)
        store.setBindings([], for: .editPaste)
        store.flushSynchronously()
        let json = try fixture.storeJSON(StoreFileName.keyBindings)
        #expect(json["version"] as? Int == 1)
        #expect(json["preset"] as? String == "windows")
        let bindings = try #require(json["bindings"] as? [String: [String]])
        #expect(bindings["edit.copy"] == ["shift+cmd+k", "f5"])
        #expect(bindings["edit.paste"] == [])
        let reopened = KeyBindingsStore.openSynchronously(fixture.environment)
        let resolver = reopened.resolver(avoidVoiceOverKeys: false)
        #expect(resolver.shortcuts(for: .editCopy) == [try shortcut("shift+cmd+k"), try shortcut("f5")])
        #expect(resolver.shortcuts(for: .editPaste).isEmpty)
        #expect(resolver.source(for: .editCopy) == .override)
    }

    @Test func settingThePresetBindingsRemovesTheOverride() throws {
        let fixture = try StoreFixture()
        let store = KeyBindingsStore.openSynchronously(fixture.environment)
        store.setBindings([try shortcut("shift+cmd+k")], for: .editCopy)
        store.setBindings(KeyBindingPreset.windows.bindings(for: .editCopy), for: .editCopy)
        #expect(store.state.bindings.isEmpty)
    }

    @Test func malformedAndUnknownEntriesAreIgnoredAndTheFileIsNeverRewrittenOnItsOwn() throws {
        let fixture = try StoreFixture()
        let raw = #"{"version": 1, "preset": "finder", "bindings": {"edit.copy": ["shift+cmd+k"], "no.such.command": ["cmd+j"], "edit.cut": ["this is not a chord"], "edit.paste": "not a list"}}"#
        try fixture.writeStoreFile(StoreFileName.keyBindings, raw)
        let before = try Data(contentsOf: fixture.storeFile(StoreFileName.keyBindings))
        let store = KeyBindingsStore.openSynchronously(fixture.environment)
        #expect(store.preset == .finder)
        let reasons = store.diagnostics.map(\.key)
        #expect(reasons.contains("no.such.command"))
        #expect(reasons.contains("edit.cut"))
        let options = store.options(avoidVoiceOverKeys: false)
        #expect(options.overrides[.editCopy] == [try shortcut("shift+cmd+k")])
        #expect(options.overrides[.editCut] == nil)
        store.flushSynchronously()
        #expect(try Data(contentsOf: fixture.storeFile(StoreFileName.keyBindings)) == before)
        // A user change writes the file and keeps what this build does not understand.
        store.setBindings([try shortcut("f6")], for: .selectAll)
        store.flushSynchronously()
        let bindings = try #require(try fixture.storeJSON(StoreFileName.keyBindings)["bindings"] as? [String: [String]])
        #expect(bindings["no.such.command"] == ["cmd+j"])
        #expect(bindings["edit.cut"] == ["this is not a chord"])
        #expect(bindings["select.all"] == ["f6"])
    }

    @Test func unknownPresetFallsBackToWindows() throws {
        let fixture = try StoreFixture()
        try fixture.writeStoreFile(StoreFileName.keyBindings, #"{"version": 1, "preset": "emacs", "bindings": {}}"#)
        let store = KeyBindingsStore.openSynchronously(fixture.environment)
        #expect(store.preset == .windows)
        #expect(store.diagnostics.contains { $0.key == "preset" })
    }

    @Test func newerFileVersionIsReadBestEffort() throws {
        let fixture = try StoreFixture()
        try fixture.writeStoreFile(StoreFileName.keyBindings, #"{"version": 4, "preset": "finder", "bindings": {}, "future": true}"#)
        let store = KeyBindingsStore.openSynchronously(fixture.environment)
        #expect(store.loadStatus == .newerVersion(4))
        #expect(store.preset == .finder)
        store.setBindings([try shortcut("f6")], for: .selectAll)
        store.flushSynchronously()
        let json = try fixture.storeJSON(StoreFileName.keyBindings)
        #expect(json["version"] as? Int == 4)
        #expect(json["future"] as? Bool == true)
    }

    @Test func corruptFileFallsBackToThePreset() throws {
        let fixture = try StoreFixture()
        try fixture.writeStoreFile(StoreFileName.keyBindings, "{")
        let store = KeyBindingsStore.openSynchronously(fixture.environment)
        #expect(store.loadStatus.recoveredFromCorruption)
        #expect(store.preset == .windows)
    }

    @Test func switchingThePresetClearsOverridesAndLinkedSettingsAndIsUndoable() throws {
        let fixture = try StoreFixture()
        let store = KeyBindingsStore.openSynchronously(fixture.environment)
        store.setBindings([try shortcut("shift+cmd+k")], for: .editCopy)
        #expect(store.setSettingValue(.bool(true), forKey: "keyboard.returnKeyRenames"))
        let changes = store.changes(switchingTo: .finder, avoidVoiceOverKeys: false)
        #expect(!changes.isEmpty)
        let snapshot = store.switchPreset(to: .finder)
        #expect(store.preset == .finder)
        #expect(store.state.bindings.isEmpty)
        #expect(store.state.linkedSettings.isEmpty)
        store.restore(snapshot)
        #expect(store.preset == .windows)
        #expect(store.state.bindings["edit.copy"] == ["shift+cmd+k"])
        #expect(store.state.linkedSettings["keyboard.returnKeyRenames"] == .bool(true))
    }

    @Test func resetToPresetClearsOnlyTheOverrides() throws {
        let fixture = try StoreFixture()
        let store = KeyBindingsStore.openSynchronously(fixture.environment)
        store.switchPreset(to: .finder)
        store.setBindings([try shortcut("shift+cmd+k")], for: .editCopy)
        store.resetToPreset()
        #expect(store.preset == .finder)
        #expect(store.state.bindings.isEmpty)
    }

    @Test func assignReplacesCollidingChords() throws {
        let fixture = try StoreFixture()
        let store = KeyBindingsStore.openSynchronously(fixture.environment)
        let copyChord = try #require(KeyBindingPreset.windows.bindings(for: .editCopy).first)
        store.assign([copyChord], to: .selectAll, replacing: [.editCopy])
        let resolver = store.resolver(avoidVoiceOverKeys: false)
        #expect(resolver.shortcuts(for: .selectAll) == [copyChord])
        #expect(!resolver.shortcuts(for: .editCopy).contains(copyChord))
    }

    @Test func setOverridesStoresOnlyDifferencesToThePreset() throws {
        let fixture = try StoreFixture()
        let store = KeyBindingsStore.openSynchronously(fixture.environment)
        var options = EffectiveShortcutResolver.Options(preset: .finder)
        options.overrides[.editCopy] = KeyBindingPreset.finder.bindings(for: .editCopy)
        options.overrides[.editPaste] = []
        store.setOverrides(from: options)
        #expect(store.preset == .finder)
        #expect(store.state.bindings == ["edit.paste": []])
    }

    @Test func settingValuesBridgeThePresetOverridesAndLinkedKeys() throws {
        let fixture = try StoreFixture()
        let store = KeyBindingsStore.openSynchronously(fixture.environment)
        #expect(store.setSettingValue(.string("finder"), forKey: "keyboard.preset"))
        #expect(store.setSettingValue(.object(["edit.copy": .array([.string("f5")])]), forKey: "keyboard.bindingOverrides"))
        #expect(store.setSettingValue(.string("nothing"), forKey: "keyboard.deleteKeyAction"))
        #expect(!store.setSettingValue(.string("sometimes"), forKey: "keyboard.deleteKeyAction"))
        #expect(!store.setSettingValue(.bool(true), forKey: "view.showHiddenItems"))
        let values = store.settingValues
        #expect(values["keyboard.preset"] == .string("finder"))
        #expect(values["keyboard.bindingOverrides"] == .object(["edit.copy": .array([.string("f5")])]))
        #expect(values["keyboard.deleteKeyAction"] == .string("nothing"))
        store.setSettingValue(nil, forKey: "keyboard.preset")
        #expect(store.preset == .windows)
        #expect(KeyBindingsStore.linkedKeys.contains("keyboard.returnKeyRenames"))
        #expect(!KeyBindingsStore.linkedKeys.contains("keyboard.preset"))
    }

    @Test func changesAreBroadcast() async throws {
        let fixture = try StoreFixture()
        let store = KeyBindingsStore.openSynchronously(fixture.environment)
        let recorder = StreamRecorder(store.changes())
        store.switchPreset(to: .finder)
        try await eventually { recorder.elements.last?.preset == .finder }
    }

    @Test func resetDeletesTheFile() throws {
        let fixture = try StoreFixture()
        let store = KeyBindingsStore.openSynchronously(fixture.environment)
        store.switchPreset(to: .finder)
        store.flushSynchronously()
        #expect(fixture.storeFileExists(StoreFileName.keyBindings))
        store.reset()
        #expect(!fixture.storeFileExists(StoreFileName.keyBindings))
        #expect(store.preset == .windows)
    }
}

/// `CommandBarLayoutStore` (CMD-048, OPS-122, D-17, D-30).
@Suite(.timeLimit(.minutes(3)))
struct CommandBarLayoutStoreTests {
    @Test func freshStoreShowsTheDefaultLayout() throws {
        let fixture = try StoreFixture()
        let store = CommandBarLayoutStore.openSynchronously(fixture.environment)
        #expect(store.items == CommandBarLayout.defaultItems)
        #expect(!store.isCustomized)
        #expect(store.settingValue == nil)
    }

    @Test func customLayoutPersistsAndSeeMoreCannotBeRemoved() throws {
        let fixture = try StoreFixture()
        let store = CommandBarLayoutStore.openSynchronously(fixture.environment)
        let dropped = store.setItems([.fileNewMenu, .editCopy, .editUndo, .viewDetailsPane])
        #expect(dropped.isEmpty)
        #expect(store.items == [.fileNewMenu, .editCopy, .editUndo, .viewSeeMore, .viewDetailsPane])
        store.remove(.viewSeeMore)
        #expect(store.items.contains(.viewSeeMore))
        store.flushSynchronously()
        let reopened = CommandBarLayoutStore.openSynchronously(fixture.environment)
        #expect(reopened.items == [.fileNewMenu, .editCopy, .editUndo, .viewSeeMore, .viewDetailsPane])
        #expect(reopened.isCustomized)
    }

    @Test func unknownAndDuplicateIDsAreDropped() throws {
        let fixture = try StoreFixture()
        try fixture.writeStoreFile(StoreFileName.commandBar, #"{"version": 1, "items": ["edit.copy", "no.such.command", "edit.copy", 42, "view.seeMore"]}"#)
        let store = CommandBarLayoutStore.openSynchronously(fixture.environment)
        #expect(store.items == [.editCopy, .viewSeeMore])
    }

    @Test func unreadableFileFallsBackToTheDefaultLayout() throws {
        let fixture = try StoreFixture()
        try fixture.writeStoreFile(StoreFileName.commandBar, "garbage")
        let store = CommandBarLayoutStore.openSynchronously(fixture.environment)
        #expect(store.loadStatus.recoveredFromCorruption)
        #expect(store.items == CommandBarLayout.defaultItems)
    }

    @Test func addRemoveMoveAndRestoreDefaultsWithUndo() throws {
        let fixture = try StoreFixture()
        let store = CommandBarLayoutStore.openSynchronously(fixture.environment)
        store.add(.editUndo)
        #expect(store.items.firstIndex(of: .editUndo) == (store.items.firstIndex(of: .viewSeeMore) ?? 0) - 1)
        store.remove(.shareShare)
        #expect(!store.items.contains(.shareShare))
        store.move(from: 0, to: 2)
        #expect(store.items[2] == .fileNewMenu)
        let previous = store.restoreDefaults()
        #expect(store.items == CommandBarLayout.defaultItems)
        #expect(!store.isCustomized)
        store.restoreLayout(previous)
        #expect(store.items == previous.map { CommandBarLayout.sanitized($0).items })
    }

    @Test func storingTheDefaultLayoutClearsTheCustomization() throws {
        let fixture = try StoreFixture()
        let store = CommandBarLayoutStore.openSynchronously(fixture.environment)
        store.setItems([.editCopy])
        #expect(store.isCustomized)
        store.setItems(CommandBarLayout.defaultItems)
        #expect(!store.isCustomized)
    }

    @Test func changesReachEveryWindow() async throws {
        let fixture = try StoreFixture()
        let store = CommandBarLayoutStore.openSynchronously(fixture.environment)
        let first = StreamRecorder(store.changes())
        let second = StreamRecorder(store.changes())
        store.setItems([.editCopy, .viewSeeMore])
        try await eventually { first.elements.last == [.editCopy, .viewSeeMore] && second.elements.last == [.editCopy, .viewSeeMore] }
    }
}
