import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerStores

/// `SettingsTransfer` (MAC-G075, Appendix B §B.5.8) and `StoreSet` (Clear MacExplorer History,
/// Reset All Settings, settings propagation).
@Suite(.timeLimit(.minutes(3)))
struct SettingsTransferTests {
    private func openSet(_ fixture: StoreFixture, storage: InMemorySettingsStorage = InMemorySettingsStorage(), managed: [String: SettingValue] = [:]) async -> StoreSet {
        let options = StoreSet.Options(
            settings: SettingsFixture(storage: storage, managed: managed).options(),
            quickAccess: fixture.quickAccessOptions,
            recentItems: fixture.recentItemsOptions(),
            tagColorResolver: StaticTagColorResolver(),
            savedSearchDirectory: fixture.url("Saved Searches")
        )
        return await StoreSet.open(fixture.environment, options: options)
    }

    @Test func exportContainsOnlyTheCheckedSectionsAndNoUIStatePasswordsOrFrames() async throws {
        let fixture = try StoreFixture()
        let stores = await openSet(fixture)
        stores.settings.set(true, for: AppSettings.Keys.viewShowHiddenItems)
        stores.settings.set(333, for: AppSettings.Keys.uiNavigationPaneWidth)
        stores.settings.set([.editCopy, .viewSeeMore], for: AppSettings.Keys.uiCommandBarItems)
        stores.networkLocations.saveMapping(.init(url: try #require(URL(string: "smb://alex:hunter2@nas/Share"))))
        stores.session.setWindows([WindowState(tabs: [TabState(location: .home)])])
        let transfer = stores.transfer(appVersion: "1.2 (34)")
        let data = try await transfer.export(sections: [.settings, .networkFavorites])
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("hunter2"))
        #expect(!text.contains("ui."))
        #expect(!text.contains("placements"))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["schemaVersion"] as? Int == SettingsMigration.currentSchemaVersion)
        #expect(json["appVersion"] as? String == "1.2 (34)")
        #expect(json["exportedAt"] as? String != nil)
        #expect(json["pins"] == nil)
        #expect(json["tags"] == nil)
        let settings = try #require(json["settings"] as? [String: Any])
        #expect((settings["values"] as? [String: Any])?.keys.sorted() == ["view.showHiddenItems"])
        #expect((json["networkFavorites"] as? [String]) == ["smb://alex@nas/Share"])
    }

    @Test func previewListsSectionsWithCounts() async throws {
        let fixture = try StoreFixture()
        let stores = await openSet(fixture)
        stores.settings.set(true, for: AppSettings.Keys.viewShowHiddenItems)
        stores.settings.set(true, for: AppSettings.Keys.viewCompactView)
        stores.tags.add("Rot", color: .red)
        let data = try await stores.transfer(appVersion: "1.0").export(sections: Set(SettingsTransfer.Section.allCases))
        let preview = try SettingsTransfer.preview(of: data)
        #expect(preview.sections == SettingsTransfer.Section.allCases)
        #expect(preview.counts[.settings] == 2)
        #expect(preview.counts[.pins] == 7)
        #expect(preview.counts[.tags] == 1)
        #expect(preview.counts[.savedSearches] == 0)
        #expect(!preview.isFromNewerVersion)
        #expect(LocalizationOverride.withLanguage("en") { SettingsTransfer.previewLine(for: .settings, count: 2) } == "Settings: 2")
        #expect(LocalizationOverride.withLanguage("de") { SettingsTransfer.previewLine(for: .tags, count: 1) } == "Tags: 1")
        #expect(throws: ExplorerError.self) { try SettingsTransfer.preview(of: Data("{}".utf8)) }
    }

    @Test func replaceOfTheSettingsSectionYieldsExactlyTheExportedValues() async throws {
        let source = try StoreFixture()
        let exporter = await openSet(source)
        exporter.settings.set(true, for: AppSettings.Keys.viewShowHiddenItems)
        exporter.settings.set(.never, for: AppSettings.Keys.generalReopenWindows)
        let data = try await exporter.transfer(appVersion: "1.0").export(sections: [.settings])

        let target = try StoreFixture()
        let importer = await openSet(target)
        importer.settings.set(true, for: AppSettings.Keys.viewCompactView)
        importer.settings.set(250, for: AppSettings.Keys.uiNavigationPaneWidth)
        _ = try await importer.transfer(appVersion: "1.0").importDocument(data, sections: [.settings], mode: .replace)
        #expect(importer.settings.exportableValues == exporter.settings.exportableValues)
        #expect(importer.settings[AppSettings.Keys.viewCompactView] == false)
        // UI state is not part of the export and stays.
        #expect(importer.settings[AppSettings.Keys.uiNavigationPaneWidth] == 250)
    }

    @Test func replacingTheSettingsSectionLeavesKeyBindingsAlone() async throws {
        let fixture = try StoreFixture()
        let stores = await openSet(fixture)
        stores.keyBindings.switchPreset(to: .finder)
        stores.settings.set(true, for: AppSettings.Keys.viewCompactView)
        let document = SettingsTransfer.Document(format: SettingsTransfer.formatName, schemaVersion: 1, appVersion: "1.0", exportedAt: Date(), settings: .init(schemaVersion: 1, values: ["keyboard.preset": .string("windows"), "view.showHiddenItems": .bool(true)]))
        let result = try await stores.transfer(appVersion: "1.0").importDocument(try JSONCoding.encode(document), sections: [.settings], mode: .replace)
        #expect(result.settingKeys == ["view.showHiddenItems", "view.compactView"])
        #expect(stores.keyBindings.preset == .finder)
        #expect(!stores.settings[AppSettings.Keys.viewCompactView])
    }

    @Test func mergeKeepsValuesTheDocumentDoesNotHave() async throws {
        let fixture = try StoreFixture()
        let stores = await openSet(fixture)
        stores.settings.set(true, for: AppSettings.Keys.viewCompactView)
        let document = SettingsTransfer.Document(format: SettingsTransfer.formatName, schemaVersion: 1, appVersion: "1.0", exportedAt: Date(), settings: .init(schemaVersion: 1, values: ["view.showHiddenItems": .bool(true), "ui.rightPane": .string("preview"), "general.openAtLogin": .bool(true)]))
        let data = try JSONCoding.encode(document)
        let result = try await stores.transfer(appVersion: "1.0").importDocument(data, sections: [.settings], mode: .merge)
        #expect(result.settingKeys == ["view.showHiddenItems"])
        #expect(stores.settings[AppSettings.Keys.viewCompactView])
        #expect(stores.settings[AppSettings.Keys.uiRightPane] == AppSettings.RightPane.none)
    }

    @Test func anOlderSchemaIsMigratedFirst() async throws {
        let fixture = try StoreFixture()
        let stores = await openSet(fixture)
        let document = SettingsTransfer.Document(format: SettingsTransfer.formatName, schemaVersion: 0, appVersion: "0.9", exportedAt: Date(), settings: .init(schemaVersion: 0, values: ["view.showHiddenItems": .bool(true)]))
        _ = try await stores.transfer(appVersion: "1.0").importDocument(try JSONCoding.encode(document), sections: [.settings], mode: .merge)
        #expect(stores.settings[AppSettings.Keys.viewShowHiddenItems])
    }

    @Test func importedPinsResolveByBookmarkThenPathAndUnresolvedOnesAreListed() async throws {
        let source = try StoreFixture()
        let exporter = await openSet(source)
        let movedFolder = try source.folder("Moved Original")
        _ = await exporter.quickAccess.pin(movedFolder)
        let data = try await exporter.transfer(appVersion: "1.0").export(sections: [.pins])
        try FileManager.default.moveItem(at: movedFolder, to: source.url("Moved Renamed"))

        let target = try StoreFixture()
        let importer = await openSet(target)
        let result = try await importer.transfer(appVersion: "1.0").importDocument(data, sections: [.pins], mode: .replace)
        #expect(result.importedSections == [.pins])
        // The source's standard folders are in another temporary home: unresolvable here… they
        // still exist on disk (same machine), so only a deleted target is unresolved.
        #expect(importer.quickAccess.pins.contains { $0.target.bookmark?.path == source.url("Moved Renamed").path })
        let gone = try source.folder("Gone")
        _ = await exporter.quickAccess.pin(gone)
        let second = try await exporter.transfer(appVersion: "1.0").export(sections: [.pins])
        try FileManager.default.removeItem(at: gone)
        let merged = try await importer.transfer(appVersion: "1.0").importDocument(second, sections: [.pins], mode: .merge)
        #expect(merged.unresolvedPins.count == 1)
        #expect(merged.unresolvedPins.first?.target.bookmark?.path == gone.path)
    }

    /// SRV-010: the server list moves with the settings, without passwords.
    @Test func serversRoundTrip() async throws {
        let source = try StoreFixture()
        let exporter = await openSet(source)
        let group = ServerGroup(name: "Office")
        let nas = ServerEntry(name: "NAS", address: "nas.local", system: .nas, groupID: group.id, ways: [ServerWay(kind: .smb, userName: "alex", path: "media")])
        exporter.servers.update { $0 = ServerList(groups: [group], servers: [nas]) }
        let data = try await exporter.transfer(appVersion: "1.0").export(sections: [.servers])
        #expect(try SettingsTransfer.preview(of: data).counts[.servers] == 1)
        let target = try StoreFixture()
        let importer = await openSet(target)
        let result = try await importer.transfer(appVersion: "1.0").importDocument(data, sections: [.servers], mode: .merge)
        #expect(result.importedSections == [.servers])
        #expect(importer.servers.list == exporter.servers.list)
    }

    @Test func importedCustomActionsAwaitApproval() async throws {
        let fixture = try StoreFixture()
        let exporter = await openSet(fixture)
        exporter.customActions.add(name: "Build", targets: [.background], command: .shell(template: "make -C %D"))
        let data = try await exporter.transfer(appVersion: "1.0").export(sections: [.customActions])
        let target = try StoreFixture()
        let importer = await openSet(target)
        let result = try await importer.transfer(appVersion: "1.0").importDocument(data, sections: [.customActions], mode: .merge)
        #expect(result.actionsAwaitingApproval.count == 1)
        #expect(importer.customActions.offeredActions(for: .background).isEmpty)
    }

    @Test func keyBindingsTagsNetworkFavoritesAndSavedSearchesRoundTrip() async throws {
        let source = try StoreFixture()
        let exporter = await openSet(source)
        exporter.keyBindings.switchPreset(to: .finder)
        exporter.keyBindings.setBindings([try #require(KeyShortcut(grammar: "f5"))], for: .editCopy)
        exporter.tags.add("Projekt X", color: .blue)
        exporter.networkLocations.addFavoriteServer(try #require(URL(string: "smb://fileserver")))
        let search = SavedSearch.tagView(TagRef(name: "Projekt X", color: .blue))
        try await exporter.savedSearches.write(search, to: exporter.savedSearches.suggestedURL(for: search))
        let data = try await exporter.transfer(appVersion: "1.0").export(sections: [.keyBindings, .tags, .networkFavorites, .savedSearches])

        let target = try StoreFixture()
        let importer = await openSet(target)
        try await importer.savedSearches.write(search, to: importer.savedSearches.suggestedURL(for: search))
        let result = try await importer.transfer(appVersion: "1.0").importDocument(data, sections: [.keyBindings, .tags, .networkFavorites, .savedSearches], mode: .merge)
        #expect(result.importedSections == [.keyBindings, .tags, .networkFavorites, .savedSearches])
        #expect(importer.keyBindings.preset == .finder)
        #expect(importer.keyBindings.state.bindings["edit.copy"] == ["f5"])
        #expect(importer.settings[AppSettings.Keys.keyboardPreset] == .finder)
        #expect(importer.tags.entry(named: "Projekt X")?.color == .blue)
        #expect(importer.networkLocations.favoriteServers.map(\.absoluteString) == ["smb://fileserver"])
        // Merge keeps the existing file and writes the import under a numbered name.
        #expect(result.savedSearchFiles.map(\.lastPathComponent) == ["Projekt X (2).savedSearch"])
        guard case .macExplorer(let restored) = try await importer.savedSearches.read(try #require(result.savedSearchFiles.first)) else {
            Issue.record("expected a MacExplorer search")
            return
        }
        #expect(restored.tag?.name == "Projekt X")
    }

    @Test func sectionsNotChosenAreNotImported() async throws {
        let fixture = try StoreFixture()
        let exporter = await openSet(fixture)
        exporter.tags.add("Only In Source")
        exporter.settings.set(true, for: AppSettings.Keys.viewShowHiddenItems)
        let data = try await exporter.transfer(appVersion: "1.0").export(sections: [.settings, .tags])
        let target = try StoreFixture()
        let importer = await openSet(target)
        let result = try await importer.transfer(appVersion: "1.0").importDocument(data, sections: [.settings], mode: .merge)
        #expect(result.importedSections == [.settings])
        #expect(importer.tags.entries.isEmpty)
    }

    @Test func exportWritesAFile() async throws {
        let fixture = try StoreFixture()
        let stores = await openSet(fixture)
        let url = fixture.url("Backup.\(SettingsTransfer.fileExtension)")
        try await stores.transfer(appVersion: "1.0").export(sections: [.settings], to: url)
        #expect(SettingsTransfer.decode(try Data(contentsOf: url)) != nil)
        #expect(SettingsTransfer.typeIdentifier == "de.macexplorer.MacExplorer.settings")
        #expect(LocalizationOverride.withLanguage("de") { SettingsTransfer.Section.allCases.map(\.title) } == ["Einstellungen", "Tastaturkurzbefehle", "Angeheftete Schnellzugriffsordner", "Tags", "Eigene Aktionen", "Netzwerkfavoriten", "Server", "Gespeicherte Suchen"])
    }
}

@Suite(.timeLimit(.minutes(3)))
struct StoreSetTests {
    private func openSet(_ fixture: StoreFixture, storage: InMemorySettingsStorage = InMemorySettingsStorage(), managed: [String: SettingValue] = [:]) async -> StoreSet {
        let options = StoreSet.Options(
            settings: SettingsFixture(storage: storage, managed: managed).options(),
            quickAccess: fixture.quickAccessOptions,
            recentItems: fixture.recentItemsOptions(),
            tagColorResolver: StaticTagColorResolver(),
            savedSearchDirectory: fixture.url("Saved Searches")
        )
        return await StoreSet.open(fixture.environment, options: options)
    }

    @Test func privacyAndViewSettingsReachTheStores() async throws {
        let fixture = try StoreFixture()
        let stores = await openSet(fixture)
        stores.settings.set(false, for: AppSettings.Keys.privacySaveSearchHistory)
        stores.settings.set(false, for: AppSettings.Keys.privacySaveAddressHistory)
        stores.settings.set(false, for: AppSettings.Keys.privacyShowFrequentFolders)
        stores.settings.set(false, for: AppSettings.Keys.viewRememberFolderViews)
        stores.settings.set(1000, for: AppSettings.Keys.advancedViewSettingsLimit)
        #expect(!stores.searchHistory.isRecordingEnabled)
        #expect(!stores.commandUsage.isRecordingEnabled)
        #expect(!stores.addressHistory.isRecordingEnabled)
        #expect(!stores.recentItems.privacy.showFrequentFolders)
        #expect(!stores.viewSettings.currentConfiguration.rememberFolderViews)
        #expect(stores.viewSettings.currentConfiguration.limit == 1000)
        #expect(!stores.searchHistory.record("hidden"))
    }

    @Test func frequentExclusionsSurviveALaunchWithFrequentFoldersOff() async throws {
        let fixture = try StoreFixture()
        let storage = InMemorySettingsStorage()
        let folder = try fixture.folder("Excluded")
        do {
            let stores = await openSet(fixture, storage: storage)
            _ = await stores.recentItems.recordFolderVisit(folder, origin: .user)
            stores.recentItems.hideFrequent(folder)
            stores.settings.set(false, for: AppSettings.Keys.privacyShowFrequentFolders)
            // The user switched it off: the exclusions are forgotten.
            #expect(!stores.recentItems.isFrequentHidden(folder))
            stores.settings.set(true, for: AppSettings.Keys.privacyShowFrequentFolders)
            stores.recentItems.hideFrequent(folder)
            stores.settings.set(false, for: AppSettings.Keys.privacyShowFrequentFolders)
            stores.recentItems.hideFrequent(folder)
            stores.flushAllSynchronously()
        }
        let reopened = await openSet(fixture, storage: storage)
        #expect(!reopened.recentItems.privacy.showFrequentFolders)
        #expect(reopened.recentItems.isFrequentHidden(folder))
    }

    /// NAV-062: with `privacy.saveAddressHistory` off, commits are not recorded (the switch
    /// reaches the store through StoreSet.applySettings); existing entries stay, and turning it
    /// back on records again. The state holds from the start of the next launch.
    @Test func addressHistoryStopsRecordingWhileTheSettingIsOff() async throws {
        let fixture = try StoreFixture()
        let storage = InMemorySettingsStorage()
        do {
            let stores = await openSet(fixture, storage: storage)
            #expect(stores.addressHistory.isRecordingEnabled, "on by default")
            #expect(stores.addressHistory.record("~/Documents", resolvedTarget: "/Users/alex/Documents"))
            stores.settings.set(false, for: AppSettings.Keys.privacySaveAddressHistory)
            #expect(!stores.addressHistory.isRecordingEnabled)
            #expect(!stores.addressHistory.record("~/Downloads", resolvedTarget: "/Users/alex/Downloads"))
            #expect(stores.addressHistory.entries.map(\.text) == ["~/Documents"], "nothing new is recorded, existing entries stay")
            #expect(!stores.addressHistory.record("~/Documents", resolvedTarget: "/Users/alex/Documents"), "no move to the top either")
            #expect(stores.searchHistory.isRecordingEnabled, "the search history switch is independent")
            stores.flushAllSynchronously()
        }
        do {
            let relaunched = await openSet(fixture, storage: storage)
            #expect(!relaunched.addressHistory.isRecordingEnabled, "off from the start after a relaunch")
            #expect(!relaunched.addressHistory.record("~/Music", resolvedTarget: "/Users/alex/Music"))
            #expect(relaunched.addressHistory.entries.map(\.text) == ["~/Documents"])
            relaunched.settings.set(true, for: AppSettings.Keys.privacySaveAddressHistory)
            #expect(relaunched.addressHistory.isRecordingEnabled)
            #expect(relaunched.addressHistory.record("~/Music", resolvedTarget: "/Users/alex/Music"))
            #expect(relaunched.addressHistory.entries.map(\.text) == ["~/Music", "~/Documents"])
        }
        let managed = await openSet(try StoreFixture(), managed: ["privacy.saveAddressHistory": .bool(false)])
        #expect(!managed.addressHistory.isRecordingEnabled)
        managed.settings.set(true, for: AppSettings.Keys.privacySaveAddressHistory)
        #expect(!managed.addressHistory.isRecordingEnabled, "a managed value wins")
        #expect(!managed.addressHistory.record("~/x", resolvedTarget: "/x"))
        #expect(managed.addressHistory.entries.isEmpty)
    }

    @Test func managedPrivacyValuesApplyFromTheStart() async throws {
        let fixture = try StoreFixture()
        let stores = await openSet(fixture, managed: ["privacy.saveSearchHistory": .bool(false)])
        #expect(!stores.searchHistory.isRecordingEnabled)
        stores.settings.set(true, for: AppSettings.Keys.privacySaveSearchHistory)
        #expect(!stores.searchHistory.isRecordingEnabled)
    }

    @Test func clearHistoryClearsHistoryAndKeepsPinsFavoritesTagsAndSavedSearches() async throws {
        let fixture = try StoreFixture()
        let stores = await openSet(fixture)
        let file = try fixture.file("recent.txt")
        _ = await stores.recentItems.recordFileOpened(file)
        _ = await stores.recentItems.recordFolderVisit(try fixture.folder("Frequent"), origin: .user)
        _ = await stores.recentItems.recordNavigation(to: try fixture.folder("Recent"), origin: .user)
        stores.addressHistory.record("~/x", resolvedTarget: "/x")
        stores.searchHistory.record("query")
        stores.commandUsage.record("command:file.rename")
        await stores.recentDestinations.record(try fixture.folder("Dest"), operation: .copyTo)
        stores.session.pushClosedItem(.tab(TabState(location: .home), windowID: UUID(), index: 0))
        _ = await stores.favorites.add(file)
        stores.tags.add("Kept")
        let search = SavedSearch.tagView(TagRef(name: "Kept"))
        try await stores.savedSearches.write(search, to: stores.savedSearches.suggestedURL(for: search))
        let openTabs = [WindowState(tabs: [TabState(location: .thisMac)])]
        stores.session.setWindows(openTabs)

        stores.clearHistory()
        #expect(stores.recentItems.visibleRecentFiles(limit: 10).isEmpty)
        #expect(stores.recentItems.rankedFrequentFolders(limit: 10).isEmpty)
        #expect(await stores.recentItems.recentFolders().isEmpty)
        #expect(stores.addressHistory.entries.isEmpty)
        #expect(stores.searchHistory.storedEntries.isEmpty)
        #expect(stores.commandUsage.storedEntries.isEmpty)
        #expect(stores.recentDestinations.storedDestinations.isEmpty)
        #expect(stores.session.session.closedItems.isEmpty)
        #expect(stores.quickAccess.pins.count == 7)
        #expect(stores.favorites.favorites.count == 1)
        #expect(stores.tags.entries.count == 1)
        #expect(await stores.savedSearches.savedSearchFiles().count == 1)
        #expect(stores.session.session.windows == openTabs)
    }

    @Test func resetAllWithTheDefaultSelectionKeepsPinsTagsAndCustomActions() async throws {
        let fixture = try StoreFixture()
        let storage = InMemorySettingsStorage()
        let stores = await openSet(fixture, storage: storage)
        let folder = try fixture.folder("Viewed")
        stores.settings.set(true, for: AppSettings.Keys.viewShowHiddenItems)
        stores.settings.set(.finder, for: AppSettings.Keys.keyboardPreset)
        stores.commandBar.setItems([.editCopy, .viewSeeMore])
        let context = ViewSettingsResolver.Context(key: ViewSettingsStore.folderKeyNow(for: folder), detectedTemplate: .generalItems)
        let resolution = try #require(stores.viewSettings.resolve(context))
        var settings = resolution.settings
        settings.preset.layout = .tiles
        stores.viewSettings.record(settings, for: context, basePreset: resolution.basePreset)
        _ = await stores.quickAccess.pin(try fixture.folder("Pinned"))
        stores.tags.add("Tag")
        stores.customActions.add(name: "Action", command: .shell(template: "true"))
        await stores.flushAll()

        let backups = stores.resetAll(.defaultSelection)
        #expect(!backups.isEmpty)
        #expect(storage.documentData(forKey: SettingsStore.documentKey) == nil)
        #expect(!fixture.storeFileExists(StoreFileName.keyBindings))
        #expect(!fixture.storeFileExists(StoreFileName.commandBar))
        #expect(!fixture.storeFileExists(StoreFileName.viewSettings))
        #expect(fixture.storeFileExists(StoreFileName.quickAccess))
        #expect(fixture.storeFileExists(StoreFileName.tags))
        #expect(fixture.storeFileExists(StoreFileName.customActions))
        #expect(stores.settings[AppSettings.Keys.viewShowHiddenItems] == false)
        #expect(stores.keyBindings.preset == .windows)
        #expect(stores.viewSettings.resolve(context)?.settings.preset.layout == .details)
        #expect(stores.quickAccess.pins.count == 8)
        #expect(stores.tags.entries.count == 1)
        #expect(stores.customActions.actions.count == 1)
        let names = fixture.backups()
        #expect(names.contains { $0.hasPrefix("settings-v") })
        #expect(names.contains { $0.hasPrefix("KeyBindings-reset-") })
        #expect(names.contains { $0.hasPrefix("view-settings-reset-") })
    }

    @Test func resetAllWithEveryRow() async throws {
        let fixture = try StoreFixture()
        let stores = await openSet(fixture)
        _ = await stores.quickAccess.pin(try fixture.folder("Pinned"))
        _ = await stores.favorites.add(try fixture.file("fav.txt"))
        stores.tags.add("Tag")
        stores.customActions.add(name: "Action", command: .shell(template: "true"))
        await stores.flushAll()
        stores.resetAll([.defaultSelection, .pinsAndFavorites, .tagRegistry, .customActions])
        #expect(stores.quickAccess.pins.count == 7)
        #expect(stores.favorites.favorites.isEmpty)
        #expect(stores.tags.entries.isEmpty)
        #expect(stores.customActions.actions.isEmpty)
        #expect(fixture.backups().contains { $0.hasPrefix("quick-access-reset-") })
    }

    @Test func flushAllWritesEveryPendingChangeSynchronously() async throws {
        let fixture = try StoreFixture(coalescing: .seconds(60))
        let stores = await openSet(fixture)
        stores.searchHistory.record("pending")
        stores.tags.add("Pending")
        stores.session.setWindows([WindowState(tabs: [TabState(location: .home)])])
        stores.flushAllSynchronously()
        #expect(fixture.storeFileExists(StoreFileName.searchHistory))
        #expect(fixture.storeFileExists(StoreFileName.tags))
        #expect(fixture.storeFileExists(StoreFileName.session))
        // Every store with a file, the search connectors (SRCH-094) included.
        #expect(stores.persistentStores.count == 20)
    }
}
