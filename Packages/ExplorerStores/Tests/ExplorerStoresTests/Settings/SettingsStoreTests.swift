import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerStores

/// `SettingsStore`: storage of `settings.v1`, validation, overrides, Finder integration and
/// Restore Defaults (MAC-G073, MAC-G074, MAC-G040, VIEW-212, SRCH-087, SEARCH-G006, DEV-205;
/// Appendix B §B.5).
@Suite(.timeLimit(.minutes(3)))
struct SettingsStoreTests {
    typealias Keys = AppSettings.Keys

    // MARK: Storage (§B.5.1)

    @Test func freshStoreUsesDefaultsAndWritesNothing() async throws {
        let fixture = try StoreFixture()
        let wiring = SettingsFixture()
        let (settings, _, _) = wiring.open(fixture)
        #expect(settings.loadStatus == .created)
        #expect(settings[Keys.viewShowHiddenItems] == false)
        #expect(settings[Keys.viewShowFileNameExtensions] == true)
        #expect(settings[Keys.generalReopenWindows] == .always)
        await settings.flush()
        #expect(wiring.storage.documentData(forKey: SettingsStore.documentKey) == nil)
    }

    @Test func onlyExplicitValuesAreStoredUnderSettingsV1() async throws {
        let fixture = try StoreFixture()
        let wiring = SettingsFixture()
        let (settings, _, _) = wiring.open(fixture)
        #expect(settings.set(true, for: Keys.viewShowHiddenItems))
        await settings.flush()
        let document = try wiring.document()
        #expect(document["schemaVersion"] as? Int == SettingsMigration.currentSchemaVersion)
        let values = try wiring.storedValues()
        #expect(values.keys.sorted() == ["view.showHiddenItems"])
        #expect(values["view.showHiddenItems"] as? Bool == true)
    }

    @Test func settingADefaultValueExplicitlyAndResettingIt() async throws {
        let fixture = try StoreFixture()
        let wiring = SettingsFixture()
        let (settings, _, _) = wiring.open(fixture)
        settings.set(false, for: Keys.viewShowHiddenItems)
        await settings.flush()
        #expect(try wiring.storedValues()["view.showHiddenItems"] as? Bool == false)
        settings.reset(Keys.viewShowHiddenItems)
        await settings.flush()
        #expect(try wiring.storedValues().isEmpty)
    }

    @Test func aChangedDefaultReachesUsersWhoNeverSetTheKey() throws {
        let fixture = try StoreFixture()
        let storage = InMemorySettingsStorage([SettingsStore.documentKey: Data(#"{"schemaVersion": 1, "values": {"view.showHiddenItems": true}}"#.utf8)])
        let (settings, _, _) = SettingsFixture(storage: storage).open(fixture)
        // Absent keys resolve to the current built-in default, not to a stored copy of it.
        for descriptor in AppSettings.catalog where !descriptor.isSystemBacked && descriptor.key != "view.showHiddenItems" && descriptor.storage == .settingsDocument {
            #expect(settings.settings.resolvedValue(forKey: descriptor.key) == descriptor.defaultValue(forPreset: "windows"), "\(descriptor.key)")
        }
    }

    @Test func valuesSurviveAReopen() async throws {
        let fixture = try StoreFixture()
        let wiring = SettingsFixture()
        do {
            let (settings, _, _) = wiring.open(fixture)
            settings.set(.never, for: Keys.generalReopenWindows)
            settings.set("com.googlecode.iterm2", for: Keys.integrationsTerminalApp)
            settings.set(["public.plain-text": "com.microsoft.VSCode"], for: Keys.integrationsEditors)
            settings.set("com.kaleidoscopeapp.v3", for: Keys.integrationsDiffTool)
            settings.set(.screenSharing, for: Keys.integrationsScreenSharingApp)
            settings.flushSynchronously()
        }
        let (reopened, _, _) = wiring.open(fixture)
        #expect(reopened.loadStatus == .loaded)
        #expect(reopened[Keys.generalReopenWindows] == .never)
        #expect(reopened[Keys.integrationsTerminalApp] == "com.googlecode.iterm2")
        #expect(reopened[Keys.integrationsEditors] == ["public.plain-text": "com.microsoft.VSCode"])
        #expect(reopened[Keys.integrationsDiffTool] == "com.kaleidoscopeapp.v3")
        #expect(reopened[Keys.integrationsScreenSharingApp] == .screenSharing)
    }

    /// A burst of changes costs one write. The interval is long, so a preempted loop cannot split
    /// the burst; the write comes from the flush.
    @Test func writesAreCoalesced() async throws {
        let fixture = try StoreFixture(coalescing: .seconds(60))
        let wiring = SettingsFixture()
        let (settings, _, _) = wiring.open(fixture)
        for width in stride(from: 150.0, through: 480.0, by: 10) {
            settings.set(width, for: Keys.uiNavigationPaneWidth)
        }
        await settings.flush()
        #expect(wiring.storage.writeCount == 1)
        #expect(try wiring.storedValues()["ui.navigationPane.width"] as? Double == 480)
    }

    @Test func systemRowsAreNeverStored() async throws {
        let fixture = try StoreFixture()
        let wiring = SettingsFixture()
        let (settings, _, _) = wiring.open(fixture)
        #expect(!settings.setValue(.bool(true), forKey: "general.openAtLogin"))
        #expect(!settings.setValue(.string("finder"), forKey: "advanced.defaultFileManager"))
        await settings.flush()
        #expect(wiring.storage.documentData(forKey: SettingsStore.documentKey) == nil)
    }

    @Test func rejectedAndClampedValues() async throws {
        let fixture = try StoreFixture()
        let wiring = SettingsFixture()
        let (settings, _, _) = wiring.open(fixture)
        #expect(!settings.setValue(.string("sometimes"), forKey: Keys.generalReopenWindows.name))
        #expect(settings.setValue(.int(500), forKey: Keys.navigationHomeFrequentFolderLimit.name))
        #expect(settings[Keys.navigationHomeFrequentFolderLimit] == 50)
    }

    @Test func unknownKeysAreStoredVerbatim() async throws {
        let fixture = try StoreFixture()
        let wiring = SettingsFixture()
        let (settings, _, _) = wiring.open(fixture)
        #expect(settings.setValue(.object(["a": .int(1)]), forKey: "future.feature"))
        await settings.flush()
        let values = try wiring.storedValues()
        #expect((values["future.feature"] as? [String: Any])?["a"] as? Int == 1)
    }

    // MARK: Validation, corruption and downgrade (§B.5.4, MAC-G073)

    @Test func invalidValueFallsBackForTheSessionAndStaysStored() async throws {
        let fixture = try StoreFixture()
        let raw = #"{"schemaVersion": 1, "values": {"view.showHiddenItems": "maybe", "navigation.home.frequentFolderLimit": 500}}"#
        let wiring = SettingsFixture(storage: InMemorySettingsStorage([SettingsStore.documentKey: Data(raw.utf8)]))
        let (settings, _, _) = wiring.open(fixture)
        #expect(settings[Keys.viewShowHiddenItems] == false)
        #expect(settings[Keys.navigationHomeFrequentFolderLimit] == 50)
        let issues = Dictionary(uniqueKeysWithValues: settings.validationIssues.map { ($0.key, $0.kind) })
        #expect(issues["view.showHiddenItems"] == .invalid)
        #expect(issues["navigation.home.frequentFolderLimit"] == .adjusted)
        settings.set(true, for: Keys.viewCompactView)
        await settings.flush()
        let values = try wiring.storedValues()
        #expect(values["view.showHiddenItems"] as? String == "maybe")
        #expect(values["navigation.home.frequentFolderLimit"] as? Int == 500)
    }

    @Test func corruptDocumentIsMovedToBackupsAndDefaultsApply() throws {
        let fixture = try StoreFixture()
        let wiring = SettingsFixture(storage: InMemorySettingsStorage([SettingsStore.documentKey: Data("definitely not json".utf8)]))
        let (settings, _, _) = wiring.open(fixture)
        #expect(settings.loadStatus.recoveredFromCorruption)
        #expect(wiring.storage.documentData(forKey: SettingsStore.documentKey) == nil)
        let backups = fixture.backups()
        #expect(backups.count == 1)
        #expect(backups[0].hasPrefix("settings-corrupt-"))
        #expect(settings[Keys.viewShowHiddenItems] == false)
        let notice = LocalizationOverride.withLanguage("en") { settings.takeCorruptionNotice() }
        #expect(notice != nil)
        #expect(settings.takeCorruptionNotice() == nil)
    }

    @Test func newerSchemaIsReadBestEffortWithNoticeAndNeverLowered() async throws {
        let fixture = try StoreFixture()
        let raw = #"{"schemaVersion": 9, "values": {"view.showHiddenItems": true, "future.only": [1, 2]}}"#
        let wiring = SettingsFixture(storage: InMemorySettingsStorage([SettingsStore.documentKey: Data(raw.utf8)]))
        let (settings, _, _) = wiring.open(fixture)
        #expect(settings.loadStatus == .newerVersion(9))
        #expect(settings[Keys.viewShowHiddenItems] == true)
        let english = LocalizationOverride.withLanguage("en") { settings.newerVersionNotice }
        let german = LocalizationOverride.withLanguage("de") { settings.newerVersionNotice }
        #expect(english == "Some settings were saved by a newer version of MacExplorer and are kept unchanged.")
        #expect(german == "Einige Einstellungen wurden von einer neueren Version von MacExplorer gespeichert und bleiben unverändert.")
        settings.set(true, for: Keys.viewCompactView)
        await settings.flush()
        let document = try wiring.document()
        #expect(document["schemaVersion"] as? Int == 9)
        #expect(try wiring.storedValues()["future.only"] != nil)
    }

    @Test func currentDocumentHasNoNotice() throws {
        let fixture = try StoreFixture()
        let (settings, _, _) = SettingsFixture().open(fixture)
        #expect(settings.newerVersionNotice == nil)
        #expect(settings.takeCorruptionNotice() == nil)
    }

    // MARK: Managed values and launch arguments (§B.5.5, SRCH-087, SEARCH-G006)

    @Test func managedValueOverridesStoredValueAndCannotBeChanged() async throws {
        let fixture = try StoreFixture()
        let raw = #"{"schemaVersion": 1, "values": {"privacy.saveSearchHistory": true}}"#
        let wiring = SettingsFixture(storage: InMemorySettingsStorage([SettingsStore.documentKey: Data(raw.utf8)]), managed: ["privacy.saveSearchHistory": .bool(false), "search.defaultScope": .string("thisMac")])
        let (settings, _, _) = wiring.open(fixture)
        #expect(settings[Keys.privacySaveSearchHistory] == false)
        #expect(settings[Keys.searchDefaultScope] == .thisMac)
        #expect(settings.isManaged("privacy.saveSearchHistory"))
        #expect(settings.isManaged("search.defaultScope"))
        #expect(!settings.isManaged("view.showHiddenItems"))
        #expect(settings.managedKeys == ["privacy.saveSearchHistory", "search.defaultScope"])
        #expect(!settings.set(true, for: Keys.privacySaveSearchHistory))
        #expect(!settings.set(.currentFolder, for: Keys.searchDefaultScope))
        #expect(settings[Keys.searchDefaultScope] == .thisMac)
        #expect(LocalizationOverride.withLanguage("en") { SettingsStore.managedFootnote } == "This setting is managed by your organization.")
        #expect(LocalizationOverride.withLanguage("de") { SettingsStore.managedFootnote } == "Diese Einstellung wird von deiner Organisation verwaltet.")
    }

    @Test func managedValuesInPropertyListFormAreCoerced() throws {
        let fixture = try StoreFixture()
        let wiring = SettingsFixture(managed: ["navigation.home.frequentFolderLimit": .string("7"), "view.naturalSort": .string("NO")])
        let (settings, _, _) = wiring.open(fixture)
        #expect(settings[Keys.navigationHomeFrequentFolderLimit] == 7)
        #expect(settings[Keys.viewNaturalSort] == false)
    }

    @Test func unusableManagedValueIsIgnored() throws {
        let fixture = try StoreFixture()
        let wiring = SettingsFixture(managed: ["general.reopenWindows": .string("sometimes")])
        let (settings, _, _) = wiring.open(fixture)
        #expect(!settings.isManaged("general.reopenWindows"))
        #expect(settings[Keys.generalReopenWindows] == .always)
    }

    @Test func launchArgumentsOverrideForThisLaunchOnly() async throws {
        let fixture = try StoreFixture()
        let wiring = SettingsFixture(arguments: ["/Applications/MacExplorer.app/Contents/MacOS/MacExplorer", "-view.showHiddenItems", "YES", "-AppleLanguages", "(de)", "-unknown.key", "1", "--reset-settings"])
        let (settings, _, _) = wiring.open(fixture)
        #expect(settings[Keys.viewShowHiddenItems] == true)
        #expect(settings.isOverriddenByLaunchArgument("view.showHiddenItems"))
        #expect(!settings.isOverriddenByLaunchArgument("view.compactView"))
        await settings.flush()
        #expect(wiring.storage.documentData(forKey: SettingsStore.documentKey) == nil)
        let plain = SettingsFixture(storage: wiring.storage).open(fixture).0
        #expect(plain[Keys.viewShowHiddenItems] == false)
    }

    @Test func launchArgumentParsing() {
        let parsed = LaunchArgumentOverrides.parse(["-navigation.home.recentFileLimit", "30", "-view.showHiddenItems", "maybe", "-view.compactView"])
        #expect(parsed == ["navigation.home.recentFileLimit": .int(30)])
        #expect(LaunchArgumentOverrides.requestsSettingsReset(["app", "--reset-settings"]))
        #expect(!LaunchArgumentOverrides.requestsSettingsReset(["app"]))
    }

    @Test func managedValuesAreReReadOnRefresh() throws {
        let fixture = try StoreFixture()
        let wiring = SettingsFixture()
        let (settings, _, _) = wiring.open(fixture)
        #expect(settings.managedKeys.isEmpty)
        settings.refreshManagedValues()
        #expect(settings.managedKeys.isEmpty)
    }

    // MARK: Finder (MAC-G040, VIEW-212)

    @Test func firstLaunchSeedsTheICloudWarningFromFinder() async throws {
        let fixture = try StoreFixture()
        let wiring = SettingsFixture(finder: [FinderPreferencesReader.finderDomain: ["FXEnableRemoveFromICloudDriveWarning": .bool(false)]])
        let (settings, _, _) = wiring.open(fixture)
        #expect(settings[Keys.filesICloudWarnBeforeRemoving] == false)
        await settings.flush()
        #expect(try wiring.storedValues()["files.iCloud.warnBeforeRemoving"] as? Bool == false)
    }

    @Test func unsetFinderWarningKeepsTheDefaultAndWritesNothing() async throws {
        let fixture = try StoreFixture()
        let wiring = SettingsFixture()
        let (settings, _, _) = wiring.open(fixture)
        #expect(settings[Keys.filesICloudWarnBeforeRemoving] == true)
        await settings.flush()
        #expect(wiring.storage.documentData(forKey: SettingsStore.documentKey) == nil)
    }

    @Test func seedingHappensOnlyWithoutADocument() throws {
        let fixture = try StoreFixture()
        let raw = #"{"schemaVersion": 1, "values": {}}"#
        let wiring = SettingsFixture(storage: InMemorySettingsStorage([SettingsStore.documentKey: Data(raw.utf8)]), finder: [FinderPreferencesReader.finderDomain: ["FXEnableRemoveFromICloudDriveWarning": .bool(false)]])
        let (settings, _, _) = wiring.open(fixture)
        #expect(settings[Keys.filesICloudWarnBeforeRemoving] == true)
    }

    @Test func finderVisibilityIsMirroredReadOnlyWhileTheSettingIsOn() throws {
        let fixture = try StoreFixture()
        let domains = MutablePreferenceDomains([FinderPreferencesReader.finderDomain: ["AppleShowAllFiles": .bool(true)]])
        let storage = InMemorySettingsStorage()
        var options = SettingsFixture(storage: storage).options()
        options.finderPreferences = FinderPreferencesReader(domains: domains)
        let keyBindings = KeyBindingsStore.openSynchronously(fixture.environment)
        let commandBar = CommandBarLayoutStore.openSynchronously(fixture.environment)
        let settings = SettingsStore.openSynchronously(fixture.environment, keyBindings: keyBindings, commandBar: commandBar, options: options)
        // Default off: MacExplorer's own values apply.
        #expect(settings[Keys.integrationsFinderUseFinderVisibilitySettings] == false)
        #expect(settings[Keys.viewShowHiddenItems] == false)
        #expect(settings.finderMirroredKeys.isEmpty)

        settings.set(true, for: Keys.integrationsFinderUseFinderVisibilitySettings)
        #expect(settings[Keys.viewShowHiddenItems] == true)
        #expect(settings[Keys.viewShowFileNameExtensions] == false)
        #expect(settings.finderMirroredKeys == ["view.showHiddenItems", "view.showFileNameExtensions"])

        // Finder changes while MacExplorer runs; reactivation re-reads it.
        domains.set(.bool(false), forKey: "AppleShowAllFiles", inDomain: FinderPreferencesReader.finderDomain)
        domains.set(.bool(true), forKey: "AppleShowAllExtensions", inDomain: StaticPreferenceDomains.globalDomain)
        #expect(settings[Keys.viewShowHiddenItems] == true)
        settings.refreshFinderPreferences()
        #expect(settings[Keys.viewShowHiddenItems] == false)
        #expect(settings[Keys.viewShowFileNameExtensions] == true)

        settings.set(false, for: Keys.integrationsFinderUseFinderVisibilitySettings)
        #expect(settings.finderMirroredKeys.isEmpty)
        #expect(settings[Keys.viewShowFileNameExtensions] == true)
        #expect(settings[Keys.viewShowHiddenItems] == false)
        // The Finder domain was only read.
        #expect(domains.snapshot[FinderPreferencesReader.finderDomain]?["AppleShowAllFiles"] == .bool(false))
        #expect(domains.readCount > 0)
    }

    // MARK: Changes

    @Test func changesReportTheChangedKeys() async throws {
        let fixture = try StoreFixture()
        let (settings, _, _) = SettingsFixture().open(fixture)
        let recorder = StreamRecorder(settings.changes())
        try await eventually { recorder.elements.count == 1 }
        #expect(recorder.elements[0].changedKeys.isEmpty)
        settings.set(true, for: Keys.viewShowHiddenItems)
        try await eventually { recorder.elements.last?.changedKeys == ["view.showHiddenItems"] }
        #expect(recorder.elements.last?.settings[Keys.viewShowHiddenItems] == true)
        // Setting the same value again reports nothing new.
        let count = recorder.elements.count
        settings.set(true, for: Keys.viewShowHiddenItems)
        try await Task.sleep(for: .milliseconds(50))
        #expect(recorder.elements.count == count)
    }

    @Test func supplementaryRowsAreStoredManagedAndReportedLikeCatalogRows() async throws {
        // `view.commandBarLabels` (CMD-001) has a descriptor but no Appendix B row yet.
        let fixture = try StoreFixture()
        let wiring = SettingsFixture()
        let (settings, _, _) = wiring.open(fixture)
        let recorder = StreamRecorder(settings.changes())
        try await eventually { recorder.elements.count == 1 }
        #expect(settings[Keys.viewCommandBarLabels] == .automatic)
        #expect(settings.set(.iconsOnly, for: Keys.viewCommandBarLabels))
        try await eventually { recorder.elements.last?.changedKeys == ["view.commandBarLabels"] }
        #expect(recorder.elements.last?.settings[Keys.viewCommandBarLabels] == .iconsOnly)
        await settings.flush()
        #expect(try wiring.storedValues()["view.commandBarLabels"] as? String == "iconsOnly")
        // A configuration profile can force it like any catalog row.
        let managed = SettingsFixture(managed: ["view.commandBarLabels": .string("alwaysShowLabels")])
        let (forced, _, _) = managed.open(try StoreFixture())
        #expect(forced.isManaged("view.commandBarLabels"))
        #expect(forced[Keys.viewCommandBarLabels] == .alwaysShowLabels)
    }

    @Test func updateChangesSeveralKeysAtOnce() async throws {
        let fixture = try StoreFixture()
        let wiring = SettingsFixture()
        let (settings, _, _) = wiring.open(fixture)
        let changed = settings.update { values in
            values[Keys.viewShowHiddenItems] = true
            values[Keys.viewCompactView] = true
            values[Keys.keyboardAvoidVoiceOverKeys] = true
        }
        #expect(changed == ["view.showHiddenItems", "view.compactView", "keyboard.avoidVoiceOverKeys"])
        await settings.flush()
        #expect(Set(try wiring.storedValues().keys) == changed)
    }

    // MARK: Routing to the key-binding and command-bar stores (§B.5.1)

    @Test func keyBindingRowsAreStoredInKeyBindingsJSON() async throws {
        let fixture = try StoreFixture()
        let wiring = SettingsFixture()
        let (settings, keyBindings, _) = wiring.open(fixture)
        #expect(settings.set(.finder, for: Keys.keyboardPreset))
        #expect(settings[Keys.keyboardPreset] == .finder)
        // Preset-dependent defaults follow the preset.
        #expect(settings[Keys.keyboardReturnKeyRenames] == true)
        #expect(settings.set(false, for: Keys.keyboardReturnKeyRenames))
        #expect(keyBindings.preset == .finder)
        await settings.flush()
        await keyBindings.flush()
        #expect(wiring.storage.documentData(forKey: SettingsStore.documentKey) == nil)
        let json = try fixture.storeJSON(StoreFileName.keyBindings)
        #expect(json["preset"] as? String == "finder")
        #expect((json["settings"] as? [String: Any])?["keyboard.returnKeyRenames"] as? Bool == false)
    }

    @Test func changesMadeInTheKeyBindingsStoreAppearInTheSettings() async throws {
        let fixture = try StoreFixture()
        let (settings, keyBindings, _) = SettingsFixture().open(fixture)
        let recorder = StreamRecorder(settings.changes())
        keyBindings.switchPreset(to: .finder)
        #expect(settings[Keys.keyboardPreset] == .finder)
        try await eventually { recorder.elements.contains { $0.changedKeys.contains("keyboard.preset") } }
    }

    @Test func commandBarItemsAreStoredByTheCommandBarStore() async throws {
        let fixture = try StoreFixture()
        let wiring = SettingsFixture()
        let (settings, _, commandBar) = wiring.open(fixture)
        let items: [CommandID] = [.fileNewMenu, .editCopy, .editPaste, .viewSeeMore]
        #expect(settings.set(items, for: Keys.uiCommandBarItems))
        #expect(commandBar.items == items)
        #expect(settings[Keys.uiCommandBarItems] == items)
        settings.reset(Keys.uiCommandBarItems)
        #expect(!commandBar.isCustomized)
        #expect(settings[Keys.uiCommandBarItems] == CommandBarLayout.defaultItems)
    }

    @Test func misplacedKeysInSettingsV1AreIgnored() throws {
        let fixture = try StoreFixture()
        let raw = #"{"schemaVersion": 1, "values": {"keyboard.preset": "finder", "ui.commandBar.items": ["edit.copy"]}}"#
        let (settings, _, commandBar) = SettingsFixture(storage: InMemorySettingsStorage([SettingsStore.documentKey: Data(raw.utf8)])).open(fixture)
        #expect(settings[Keys.keyboardPreset] == .windows)
        #expect(!commandBar.isCustomized)
    }

    // MARK: Restore Defaults (§B.5.6)

    /// One representative resettable key per tab, and the keys the tab must keep.
    static let restoreDefaultsTable: [(tab: SettingsTab, reset: [(String, SettingValue)], kept: [(String, SettingValue)])] = [
        (.general, [("general.reopenWindows", .string("never"))], []),
        (.view, [("view.showHiddenItems", .bool(true)), ("view.textSizePerLayout", .object(["icons": .int(10)]))], []),
        (.search, [("search.defaultScope", .string("thisMac"))], [("search.nameIndex.locations", .array([.object(["data": .string(""), "path": .string("/Volumes/Data")])]))]),
        (.privacy, [("privacy.saveSearchHistory", .bool(false))], []),
        (.navigation, [("navigation.pane.showLibraries", .bool(true))], [("navigation.gallery.collection", .array([.object(["data": .string(""), "path": .string("~/Pictures")])]))]),
        (.files, [("files.iCloud.warnBeforeRemoving", .bool(false))], []),
        (.keyboard, [("keyboard.avoidVoiceOverKeys", .bool(true)), ("keyboard.alwaysAskOnDrop", .bool(true))], []),
        (.accessibility, [("accessibility.speakExtensions", .bool(false))], []),
        (.integrations, [("integrations.terminalApp", .string("com.googlecode.iterm2"))], [("integrations.git.repositories", .array([.object(["data": .string(""), "path": .string("/tmp/repo")])]))]),
        (.advanced, [("advanced.viewSettingsLimit", .int(2000))], [("advanced.driveLetters", .object(["D": .string("0E6A6C5A-4E2B-4C6A-9E0C-2A3F4B5C6D7E")]))]),
    ]

    @Test(arguments: SettingsStoreTests.restoreDefaultsTable.indices)
    func restoreDefaultsResetsExactlyTheTabsResettableKeys(_ index: Int) async throws {
        let row = Self.restoreDefaultsTable[index]
        let fixture = try StoreFixture()
        let (settings, _, _) = SettingsFixture().open(fixture)
        for (key, value) in row.reset + row.kept { #expect(settings.setValue(value, forKey: key), "\(key)") }
        // A key of another tab is untouched.
        let otherTab = row.tab == .view ? "privacy.showRecentFiles" : "view.compactView"
        settings.setValue(otherTab == "privacy.showRecentFiles" ? .bool(false) : .bool(true), forKey: otherTab)
        #expect(settings.canRestoreDefaults(for: row.tab))
        #expect(Set(settings.keysChangedByRestoreDefaults(for: row.tab)) == Set(row.reset.map(\.0)))
        let undo = settings.restoreDefaults(for: row.tab)
        for (key, _) in row.reset {
            #expect(settings.settings.resolvedValue(forKey: key) == settings.settings.defaultValue(forKey: key), "\(key)")
        }
        for (key, value) in row.kept {
            #expect(settings.storedSettings.storedValue(forKey: key) != nil, "\(key) must be kept")
            _ = value
        }
        #expect(settings.storedSettings.storedValue(forKey: otherTab) != nil)
        #expect(!settings.canRestoreDefaults(for: row.tab))
        settings.undo(undo)
        for (key, value) in row.reset {
            let descriptor = try #require(AppSettings.descriptor(forKey: key))
            #expect(settings.settings.resolvedValue(forKey: key) == descriptor.validate(value).usableValue, "\(key)")
        }
    }

    @Test func keyboardRestoreDefaultsResetsTheKeyBindingsFile() throws {
        let fixture = try StoreFixture()
        let (settings, keyBindings, _) = SettingsFixture().open(fixture)
        settings.set(.finder, for: Keys.keyboardPreset)
        keyBindings.setBindings([try #require(KeyShortcut(grammar: "shift+cmd+k"))], for: .editCopy)
        settings.set(true, for: Keys.keyboardAvoidVoiceOverKeys)
        #expect(Set(settings.keysChangedByRestoreDefaults(for: .keyboard)).isSuperset(of: ["keyboard.preset", "keyboard.bindingOverrides", "keyboard.avoidVoiceOverKeys"]))
        let undo = settings.restoreDefaults(for: .keyboard)
        #expect(keyBindings.preset == .windows)
        #expect(keyBindings.state.bindings.isEmpty)
        #expect(settings[Keys.keyboardAvoidVoiceOverKeys] == false)
        settings.undo(undo)
        #expect(keyBindings.preset == .finder)
        #expect(keyBindings.state.bindings["edit.copy"] == ["shift+cmd+k"])
    }

    @Test func restoreDefaultsNeverTouchesManagedKeys() throws {
        let fixture = try StoreFixture()
        let raw = #"{"schemaVersion": 1, "values": {"privacy.saveSearchHistory": true, "privacy.showRecentFiles": false}}"#
        let wiring = SettingsFixture(storage: InMemorySettingsStorage([SettingsStore.documentKey: Data(raw.utf8)]), managed: ["privacy.saveSearchHistory": .bool(false)])
        let (settings, _, _) = wiring.open(fixture)
        #expect(settings.keysChangedByRestoreDefaults(for: .privacy) == ["privacy.showRecentFiles"])
        settings.restoreDefaults(for: .privacy)
        #expect(settings.storedSettings.storedValue(forKey: "privacy.saveSearchHistory") == .bool(true))
    }

    @Test func restoreDefaultsSummaryIsPluralized() throws {
        let fixture = try StoreFixture()
        let (settings, _, _) = SettingsFixture().open(fixture)
        settings.set(true, for: Keys.viewShowHiddenItems)
        #expect(LocalizationOverride.withLanguage("en") { settings.restoreDefaultsSummary(for: .view) } == "1 setting will change.")
        #expect(LocalizationOverride.withLanguage("de") { settings.restoreDefaultsSummary(for: .view) } == "1 Einstellung wird geändert.")
        settings.set(true, for: Keys.viewCompactView)
        #expect(LocalizationOverride.withLanguage("en") { settings.restoreDefaultsSummary(for: .view) } == "2 settings will change.")
        #expect(LocalizationOverride.withLanguage("de") { settings.restoreDefaultsSummary(for: .view) } == "2 Einstellungen werden geändert.")
    }

    // MARK: Reset All (MAC-G074)

    @Test func resetBacksUpAndRemovesTheDocumentBindingsAndLayout() async throws {
        let fixture = try StoreFixture()
        let wiring = SettingsFixture()
        let (settings, keyBindings, commandBar) = wiring.open(fixture)
        settings.set(true, for: Keys.viewShowHiddenItems)
        settings.set(300, for: Keys.uiNavigationPaneWidth)
        settings.set(.finder, for: Keys.keyboardPreset)
        commandBar.setItems([.editCopy, .viewSeeMore])
        settings.flushSynchronously()
        keyBindings.flushSynchronously()
        commandBar.flushSynchronously()
        settings.reset()
        #expect(wiring.storage.documentData(forKey: SettingsStore.documentKey) == nil)
        #expect(!fixture.storeFileExists(StoreFileName.keyBindings))
        #expect(!fixture.storeFileExists(StoreFileName.commandBar))
        #expect(fixture.backups().contains { $0.hasPrefix("settings-v1-") })
        #expect(settings[Keys.viewShowHiddenItems] == false)
        #expect(settings[Keys.uiNavigationPaneWidth] == 220)
        #expect(settings[Keys.keyboardPreset] == .windows)
        #expect(settings[Keys.uiCommandBarItems] == CommandBarLayout.defaultItems)
        await settings.flush()
        #expect(wiring.storage.documentData(forKey: SettingsStore.documentKey) == nil)
    }

    // MARK: Private suite of UserDefaults

    @Test func userDefaultsStorageUsesItsOwnSuite() throws {
        let suite = "de.macexplorer.tests.settings.\(UUID().uuidString)"
        let storage = UserDefaultsSettingsStorage(suiteName: suite)
        defer { storage.removeSuite() }
        let fixture = try StoreFixture()
        var options = SettingsFixture().options()
        options.storage = storage
        let keyBindings = KeyBindingsStore.openSynchronously(fixture.environment)
        let commandBar = CommandBarLayoutStore.openSynchronously(fixture.environment)
        let settings = SettingsStore.openSynchronously(fixture.environment, keyBindings: keyBindings, commandBar: commandBar, options: options)
        settings.set(true, for: Keys.viewShowHiddenItems)
        settings.flushSynchronously()
        let data = try #require(storage.documentData(forKey: SettingsStore.documentKey))
        #expect(AppSettings.decodeDocument(data)?[Keys.viewShowHiddenItems] == true)
    }

    @Test func userDefaultsStorageAcceptsAHandWrittenJSONString() throws {
        let suite = "de.macexplorer.tests.settings.\(UUID().uuidString)"
        let storage = UserDefaultsSettingsStorage(suiteName: suite)
        defer { storage.removeSuite() }
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.set(#"{"schemaVersion": 1, "values": {"view.compactView": true}}"#, forKey: SettingsStore.documentKey)
        let data = try #require(storage.documentData(forKey: SettingsStore.documentKey))
        #expect(AppSettings.decodeDocument(data)?[Keys.viewCompactView] == true)
    }
}

/// Settings schema migrations (MAC-G073, Appendix B §B.5.3): one fixture per migration, backups,
/// idempotence.
struct SettingsMigrationTests {
    /// A migration chain for a hypothetical schema 3: v1 renames a key, v2 renames an enum value.
    static let steps: [Int: SettingsMigration.Step] = [
        1: { values in SettingsMigration.renameKey("view.showHidden", to: "view.showHiddenItems", in: &values) },
        2: { values in SettingsMigration.renameEnumValues(forKey: "general.reopenWindows", mapping: ["atLogin": "whenLoggingIn"], in: &values) },
    ]

    @Test func fixtureDocumentOfEveryVersionMigratesToTheCurrentDocument() async throws {
        let fixtures: [(version: Int, raw: String)] = [
            (1, #"{"schemaVersion": 1, "values": {"view.showHidden": true, "general.reopenWindows": "atLogin"}}"#),
            (2, #"{"schemaVersion": 2, "values": {"view.showHiddenItems": true, "general.reopenWindows": "atLogin"}}"#),
            (3, #"{"schemaVersion": 3, "values": {"view.showHiddenItems": true, "general.reopenWindows": "whenLoggingIn"}}"#),
        ]
        for entry in fixtures {
            let fixture = try StoreFixture()
            let wiring = SettingsFixture(storage: InMemorySettingsStorage([SettingsStore.documentKey: Data(entry.raw.utf8)]))
            let (settings, _, _) = wiring.open(fixture, schemaVersion: 3, steps: Self.steps)
            #expect(settings[AppSettings.Keys.viewShowHiddenItems] == true, "v\(entry.version)")
            #expect(settings[AppSettings.Keys.generalReopenWindows] == .whenLoggingIn, "v\(entry.version)")
            let document = try wiring.document()
            if entry.version < 3 {
                #expect(settings.loadStatus == .migrated(fromVersion: entry.version))
                #expect(document["schemaVersion"] as? Int == 3)
                #expect(try wiring.storedValues().keys.sorted() == ["general.reopenWindows", "view.showHiddenItems"])
                #expect(fixture.backups().contains { $0.hasPrefix("settings-v\(entry.version)-") })
                #expect(settings.migrationBackup != nil)
            } else {
                #expect(settings.loadStatus == .loaded)
                #expect(fixture.backups().isEmpty)
            }
            // Migrating the migrated document again changes nothing.
            let (again, _, _) = SettingsFixture(storage: wiring.storage).open(fixture, schemaVersion: 3, steps: Self.steps)
            #expect(again.loadStatus == .loaded)
            #expect(again.storedSettings == settings.storedSettings)
        }
    }

    @Test func backupHoldsTheRawDocumentBeforeMigration() throws {
        let fixture = try StoreFixture()
        let raw = #"{"schemaVersion": 1, "values": {"view.showHidden": true}}"#
        let wiring = SettingsFixture(storage: InMemorySettingsStorage([SettingsStore.documentKey: Data(raw.utf8)]))
        _ = wiring.open(fixture, schemaVersion: 3, steps: Self.steps)
        let name = try #require(fixture.backups().first { $0.hasPrefix("settings-v1-") })
        #expect(name == SettingsMigration.backupFileName(fromVersion: 1, date: fixture.clock.now))
        let backup = try String(contentsOf: fixture.directory.backupsURL.appendingPathComponent(name), encoding: .utf8)
        #expect(backup == raw)
    }

    @Test func onlyTheLastThreeBackupsAreKept() throws {
        let fixture = try StoreFixture()
        for _ in 0..<5 {
            let raw = #"{"schemaVersion": 1, "values": {"view.showHidden": true}}"#
            let wiring = SettingsFixture(storage: InMemorySettingsStorage([SettingsStore.documentKey: Data(raw.utf8)]))
            _ = wiring.open(fixture, schemaVersion: 3, steps: Self.steps)
            fixture.clock.advance(by: 61)
        }
        #expect(fixture.backups().filter { $0.hasPrefix("settings-v") }.count == 3)
    }

    @Test func aGapInTheStepsAdvancesTheVersionWithoutBackup() throws {
        let fixture = try StoreFixture()
        let raw = #"{"schemaVersion": 1, "values": {"view.compactView": true}}"#
        let wiring = SettingsFixture(storage: InMemorySettingsStorage([SettingsStore.documentKey: Data(raw.utf8)]))
        let (settings, _, _) = wiring.open(fixture, schemaVersion: 2, steps: [:])
        #expect(settings.loadStatus == .loaded)
        #expect(try wiring.document()["schemaVersion"] as? Int == 2)
        #expect(fixture.backups().isEmpty)
    }

    @Test func unknownKeysSurviveADowngradeAndUpgrade() async throws {
        let fixture = try StoreFixture()
        let raw = #"{"schemaVersion": 3, "values": {"view.showHiddenItems": true, "new.key": "x"}}"#
        let wiring = SettingsFixture(storage: InMemorySettingsStorage([SettingsStore.documentKey: Data(raw.utf8)]))
        // An older build (schema 1) reads it best-effort …
        let (older, _, _) = wiring.open(fixture, schemaVersion: 1, steps: [:])
        #expect(older.loadStatus == .newerVersion(3))
        older.set(true, for: AppSettings.Keys.viewCompactView)
        older.flushSynchronously()
        // … and the newer build still finds its key and version.
        let (newer, _, _) = SettingsFixture(storage: wiring.storage).open(fixture, schemaVersion: 3, steps: Self.steps)
        #expect(newer.loadStatus == .loaded)
        #expect(newer.storedSettings.storedValue(forKey: "new.key") == .string("x"))
        #expect(newer[AppSettings.Keys.viewCompactView] == true)
    }
}

/// DEV-205: preferred external apps with the fallback to the system default.
struct PreferredApplicationsTests {
    let installed: Set<String> = ["com.apple.Terminal", "com.apple.TextEdit", "com.apple.ScreenSharing", "com.microsoft.VSCode"]

    private var applications: PreferredApplications {
        let installed = installed
        return PreferredApplications { installed.contains($0) ? URL(fileURLWithPath: "/Applications/\($0).app") : nil }
    }

    @Test func installedTerminalAppIsUsed() {
        var settings = AppSettings()
        settings[AppSettings.Keys.integrationsTerminalApp] = "com.apple.Terminal"
        let choice = applications.terminal(settings)
        #expect(!choice.isFallback)
        #expect(choice.applicationURL?.lastPathComponent == "com.apple.Terminal.app")
        #expect(choice.note == nil)
    }

    @Test func missingAppFallsBackToTheSystemDefaultWithANote() {
        var settings = AppSettings()
        settings[AppSettings.Keys.integrationsTerminalApp] = "com.googlecode.iterm2"
        let choice = applications.terminal(settings)
        #expect(choice.isFallback)
        #expect(choice.applicationURL == nil)
        #expect(LocalizationOverride.withLanguage("en") { choice.note } == "“com.googlecode.iterm2” isn’t installed. The system default is used.")
        #expect(LocalizationOverride.withLanguage("de") { choice.note } == "„com.googlecode.iterm2“ ist nicht installiert. Die Systemvorgabe wird verwendet.")
    }

    @Test func editorUsesTheMostSpecificConfiguredType() {
        var settings = AppSettings()
        settings[AppSettings.Keys.integrationsEditors] = ["public.text": "com.apple.TextEdit", "public.swift-source": "com.microsoft.VSCode"]
        #expect(applications.editor(for: .swiftSource, settings: settings).configuredBundleIdentifier == "com.microsoft.VSCode")
        #expect(applications.editor(for: .plainText, settings: settings).configuredBundleIdentifier == "com.apple.TextEdit")
        #expect(applications.editor(for: .png, settings: settings).configuredBundleIdentifier == nil)
    }

    @Test func diffToolDefaultsToNone() {
        let choice = applications.diffTool(AppSettings())
        #expect(choice.configuredBundleIdentifier == nil)
        #expect(!choice.isFallback)
    }

    @Test func screenSharingFollowsTheSetting() {
        var settings = AppSettings()
        #expect(applications.screenSharing(settings).configuredBundleIdentifier == nil)
        settings[AppSettings.Keys.integrationsScreenSharingApp] = .screenSharing
        #expect(applications.screenSharing(settings).configuredBundleIdentifier == PreferredApplications.screenSharingBundleIdentifier)
    }
}
