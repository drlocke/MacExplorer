import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerStores

/// `ViewSettingsStore` (VIEW-070, VIEWS-G237, VIEWS-G248, VIEW-073–VIEW-075, VIEWS-G249;
/// Appendix B §B.4.6).
@Suite(.timeLimit(.minutes(3)))
struct ViewSettingsStoreTests {
    typealias Resolver = ViewSettingsResolver

    private func open(_ fixture: StoreFixture, configuration: ViewSettingsStore.Configuration = .init()) -> ViewSettingsStore {
        ViewSettingsStore.openSynchronously(fixture.environment, configuration: configuration)
    }

    private func context(for folder: URL, template: FolderTemplates.TemplateID = .generalItems) -> Resolver.Context {
        Resolver.Context(key: ViewSettingsStore.folderKeyNow(for: folder), detectedTemplate: template)
    }

    /// Changes a folder's view to Tiles, sorted by Size, grouped by Type, with an extra column.
    private func customize(_ store: ViewSettingsStore, _ context: Resolver.Context) throws -> ViewSettings {
        let resolution = try #require(store.resolve(context))
        var settings = resolution.settings
        settings.preset.layout = .tiles
        settings.preset.sort = [ExplorerCore.SortDescriptor(key: .size, ascending: false)]
        settings.preset.groupBy = .type
        settings.preset.columns.append(ColumnSetting(.dateCreated, width: 150))
        store.record(settings, for: context, basePreset: resolution.basePreset)
        return settings
    }

    @Test func folderKeysUseTheVolumeAndFileIdentifier() throws {
        let fixture = try StoreFixture()
        let folder = try fixture.folder("Keyed")
        let key = ViewSettingsStore.folderKeyNow(for: folder)
        #expect(key.path == folder.path)
        #expect(key.hasStableIdentity)
        let missing = ViewSettingsStore.folderKeyNow(for: fixture.url("does-not-exist"))
        #expect(!missing.hasStableIdentity)
    }

    @Test func aFolderRemembersItsViewAcrossARelaunch() async throws {
        let fixture = try StoreFixture()
        let folder = try fixture.folder("Reports")
        let store = open(fixture)
        let saved = try customize(store, context(for: folder))
        await store.flush()
        let reopened = open(fixture)
        let resolution = try #require(reopened.resolve(context(for: folder)))
        #expect(resolution.settings.preset.layout == .tiles)
        #expect(resolution.settings.preset.sort == saved.preset.sort)
        #expect(resolution.settings.preset.groupBy == .type)
        #expect(resolution.settings.preset.columns.map(\.key).contains(.dateCreated))
        #expect(resolution.presetSource == .folderEntry)
    }

    @Test func renamingAndMovingTheFolderKeepsItsView() throws {
        let fixture = try StoreFixture()
        let folder = try fixture.folder("Parent/Original")
        let store = open(fixture)
        _ = try customize(store, context(for: folder))
        let renamed = fixture.url("Parent/Renamed")
        try FileManager.default.moveItem(at: folder, to: renamed)
        #expect(store.resolve(context(for: renamed))?.settings.preset.layout == .tiles)
        let moved = try fixture.folder("Elsewhere").appendingPathComponent("Renamed")
        try FileManager.default.moveItem(at: renamed, to: moved)
        #expect(store.resolve(context(for: moved))?.settings.preset.layout == .tiles)
    }

    @Test func onlyFieldsThatDifferFromTheTemplateAreStored() async throws {
        let fixture = try StoreFixture()
        let folder = try fixture.folder("Sparse")
        let store = open(fixture)
        let context = context(for: folder)
        let resolution = try #require(store.resolve(context))
        var settings = resolution.settings
        settings.preset.layout = .list
        store.record(settings, for: context, basePreset: resolution.basePreset)
        await store.flush()
        let json = try fixture.storeJSON(StoreFileName.viewSettings)
        #expect(json["version"] as? Int == 1)
        let entries = try #require(json["entries"] as? [[String: Any]])
        let preset = try #require((entries.first?["settings"] as? [String: Any])?["preset"] as? [String: Any])
        #expect(preset.keys.sorted() == ["layout"])
    }

    @Test func lruLimitEvictsTheLeastRecentlyUsedUnpinnedEntry() throws {
        let fixture = try StoreFixture()
        let store = open(fixture, configuration: .init(limit: 1000))
        let pinnedFolder = try fixture.folder("Pinned")
        let pinnedContext = context(for: pinnedFolder)
        let resolution = try #require(store.resolve(pinnedContext))
        store.setPinned(true, for: pinnedContext, effective: resolution.settings, basePreset: resolution.basePreset)
        fixture.clock.advance(by: 1)
        var first: Resolver.Context?
        for index in 0..<1001 {
            let key = Resolver.FolderKey(volume: "VOLUME", fileID: UInt64(index + 10), path: "/Volumes/Test/Folder\(index)")
            let context = Resolver.Context(key: key, detectedTemplate: .generalItems)
            if index == 0 { first = context }
            store.recordVisit(for: context, detectedTemplate: .generalItems, source: .detected)
            fixture.clock.advance(by: 1)
        }
        #expect(store.records.folderCount == 1000)
        #expect(store.entry(for: try #require(first)) == nil)
        #expect(store.entry(for: pinnedContext)?.pinned == true)
    }

    @Test func loweringTheLimitEvictsImmediately() throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        for index in 0..<5 {
            let context = Resolver.Context(key: .init(volume: "V", fileID: UInt64(index), path: "/p\(index)"), detectedTemplate: .generalItems)
            store.recordVisit(for: context, detectedTemplate: .generalItems, source: .detected)
            fixture.clock.advance(by: 1)
        }
        store.update(.init(limit: 3))
        #expect(store.records.folderCount == 3)
    }

    @Test func withRememberFolderViewsOffNothingIsReadOrWritten() async throws {
        let fixture = try StoreFixture()
        let folder = try fixture.folder("Forgotten")
        let remembering = open(fixture)
        _ = try customize(remembering, context(for: folder))
        await remembering.flush()
        let before = try Data(contentsOf: fixture.storeFile(StoreFileName.viewSettings))
        let store = open(fixture, configuration: .init(rememberFolderViews: false))
        #expect(store.resolve(context(for: folder))?.settings.preset.layout == .details)
        let other = try fixture.folder("Other")
        _ = try customize(store, context(for: other))
        store.recordVisit(for: context(for: other), detectedTemplate: .documents, source: .detected)
        await store.flush()
        #expect(try Data(contentsOf: fixture.storeFile(StoreFileName.viewSettings)) == before)
        #expect(store.resolve(context(for: other))?.settings.preset.layout == .details)
    }

    @Test func freshStoreWithRememberingOffNeverCreatesTheFile() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture, configuration: .init(rememberFolderViews: false))
        _ = try customize(store, context(for: try fixture.folder("A")))
        await store.flush()
        #expect(!fixture.storeFileExists(StoreFileName.viewSettings))
    }

    @Test func nothingIsWrittenIntoUserFolders() throws {
        let fixture = try StoreFixture()
        let folder = try fixture.folder("Clean")
        func attributeNames() -> [String] {
            let size = listxattr(folder.path, nil, 0, 0)
            guard size > 0 else { return [] }
            var buffer = [CChar](repeating: 0, count: size)
            _ = listxattr(folder.path, &buffer, size, 0)
            return buffer.split(separator: 0).map { String(decoding: $0.map { UInt8(bitPattern: $0) }, as: UTF8.self) }.sorted()
        }
        let before = attributeNames()
        let store = open(fixture)
        _ = try customize(store, context(for: folder))
        store.flushSynchronously()
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
        #expect(attributeNames() == before)
    }

    // MARK: Pins and presets (VIEWS-G248, B.4.5)

    @Test func pinnedFolderKeepsItsViewThroughEveryPresetOperation() throws {
        let fixture = try StoreFixture()
        let parent = try fixture.folder("Root")
        let pinned = try fixture.folder("Root/Pinned")
        let plain = try fixture.folder("Root/Plain")
        let store = open(fixture)
        let pinnedContext = context(for: pinned), plainContext = context(for: plain)
        let pinnedSettings = try customize(store, pinnedContext)
        _ = try customize(store, plainContext)
        let resolution = try #require(store.resolve(pinnedContext))
        store.setPinned(true, for: pinnedContext, effective: resolution.settings, basePreset: resolution.basePreset)
        #expect(store.hasPinnedEntries(of: .generalItems))

        var preset = pinnedSettings.preset
        preset.layout = .largeIcons
        store.applyToFolders(of: .generalItems, preset: preset)
        store.applyToAllFolderTypes(preset: preset)
        store.applyToSubfolders(of: ViewSettingsStore.folderKeyNow(for: parent), preset: preset)
        store.resetFolders(of: .generalItems)
        #expect(store.resolve(pinnedContext)?.settings.preset.layout == .tiles)
        #expect(store.resolve(pinnedContext)?.presetSource == .pinnedEntry)
        #expect(store.resolve(plainContext)?.settings.preset.layout != .tiles)
    }

    @Test func resetThisFolderRemovesThePin() throws {
        let fixture = try StoreFixture()
        let folder = try fixture.folder("PinMe")
        let store = open(fixture)
        let context = context(for: folder)
        _ = try customize(store, context)
        let resolution = try #require(store.resolve(context))
        store.setPinned(true, for: context, effective: resolution.settings, basePreset: resolution.basePreset)
        let snapshot = store.resetThisFolder(context)
        #expect(store.entry(for: context)?.pinned == false)
        #expect(store.resolve(context)?.settings.preset.layout == .details)
        store.restore(snapshot)
        #expect(store.entry(for: context)?.pinned == true)
    }

    @Test func applyToFoldersAndResetFoldersAreUndoableOnce() throws {
        let fixture = try StoreFixture()
        let a = try fixture.folder("A"), b = try fixture.folder("B")
        let store = open(fixture)
        let customized = try customize(store, context(for: a))
        let snapshot = store.applyToFolders(of: .generalItems, preset: customized.preset)
        #expect(store.resolve(context(for: b))?.settings.preset.layout == .tiles)
        #expect(store.resolve(context(for: b))?.presetSource == .templateDefault)
        store.restore(snapshot)
        #expect(store.resolve(context(for: b))?.settings.preset.layout == .details)
        #expect(store.resolve(context(for: a))?.settings.preset.layout == .tiles)
        let reset = store.resetFolders(of: .generalItems)
        #expect(store.resolve(context(for: a))?.settings.preset.layout == .details)
        store.restore(reset)
        #expect(store.resolve(context(for: a))?.settings.preset.layout == .tiles)
    }

    @Test func resetAllFoldersOptionallyKeepsPinnedFolders() throws {
        let fixture = try StoreFixture()
        let pinned = try fixture.folder("P"), plain = try fixture.folder("Q")
        let store = open(fixture)
        let pinnedContext = context(for: pinned)
        _ = try customize(store, pinnedContext)
        _ = try customize(store, context(for: plain))
        let resolution = try #require(store.resolve(pinnedContext))
        store.setPinned(true, for: pinnedContext, effective: resolution.settings, basePreset: resolution.basePreset)
        store.resetAllFolders(includingPinned: false)
        #expect(store.records.folderCount == 1)
        #expect(store.entry(for: pinnedContext)?.pinned == true)
        store.resetAllFolders(includingPinned: true)
        #expect(store.records.folderCount == 0)
    }

    @Test func optimizeFolderForSetsTheTypeAndOptionallyASubtreeRule() throws {
        let fixture = try StoreFixture()
        let parent = try fixture.folder("Music Collection")
        let child = try fixture.folder("Music Collection/Album")
        let store = open(fixture)
        store.optimizeFolder(context(for: parent), for: .music, alsoSubfolders: true)
        #expect(store.resolve(context(for: parent))?.settings.template == .music)
        #expect(store.resolve(context(for: child))?.settings.template == .music)
        #expect(store.resolve(context(for: child))?.settings.folderTypeSource == .subtreeRule)
    }

    // MARK: Folder pictures (PANE-139)

    /// OK in Properties ▸ Customize stores the chosen picture even while
    /// `view.rememberFolderViews` is off; it survives a relaunch, announces the folder and is
    /// removed again by Restore Default.
    @Test func aFolderPictureIsStoredWhileFolderViewsAreNotRemembered() async throws {
        let fixture = try StoreFixture()
        let folder = try fixture.folder("Album")
        let picture = StoredBookmark(path: fixture.url("Cover.png").path)
        let store = open(fixture, configuration: .init(rememberFolderViews: false))
        let recorder = StreamRecorder(store.changes())
        let context = context(for: folder)
        let snapshot = store.setFolderPicture(picture, for: context)
        #expect(!snapshot.isEmpty)
        #expect(store.resolve(context)?.settings.folderPicture == picture)
        #expect(store.entry(for: context)?.patch.isEmpty == true, "no view field is stored")
        try await eventually { recorder.elements.contains(.entry(context)) }
        // The same picture again is no change.
        #expect(store.setFolderPicture(picture, for: context).isEmpty)
        await store.flush()
        // A relaunch, still without remembering folder views, shows the picture.
        let reopened = open(fixture, configuration: .init(rememberFolderViews: false))
        #expect(reopened.resolve(context)?.settings.folderPicture == picture)
        #expect(reopened.resolve(context)?.presetSource == .builtInTemplate)
        // Restore Default removes it, and undo brings it back.
        let removal = reopened.setFolderPicture(nil, for: context)
        #expect(!removal.isEmpty)
        #expect(reopened.resolve(context)?.settings.folderPicture == nil)
        reopened.restore(removal)
        #expect(reopened.resolve(context)?.settings.folderPicture == picture)
    }

    /// With remembering on, the picture joins the folder's remembered view and later view changes
    /// keep it; a pinned folder keeps its pin and preset.
    @Test func aFolderPictureKeepsTheRememberedView() throws {
        let fixture = try StoreFixture()
        let folder = try fixture.folder("Holiday")
        let picture = StoredBookmark(path: fixture.url("Beach.jpg").path)
        let store = open(fixture)
        let context = context(for: folder)
        _ = try customize(store, context)
        store.setFolderPicture(picture, for: context)
        let resolution = try #require(store.resolve(context))
        #expect(resolution.settings.folderPicture == picture)
        #expect(resolution.settings.preset.layout == .tiles)
        var settings = resolution.settings
        settings.preset.layout = .list
        store.record(settings, for: context, basePreset: resolution.basePreset)
        #expect(store.resolve(context)?.settings.folderPicture == picture)
        store.setPinned(true, for: context, effective: try #require(store.resolve(context)).settings, basePreset: resolution.basePreset)
        store.setFolderPicture(nil, for: context)
        let after = try #require(store.resolve(context))
        #expect(after.settings.folderPicture == nil)
        #expect(after.settings.pinned)
        #expect(after.settings.preset.layout == .list)
    }

    // MARK: Expansion (VIEWS-G237)

    @Test func expandedFoldersAreRememberedOnlyWhileTheSettingIsOn() throws {
        let fixture = try StoreFixture()
        let folder = try fixture.folder("Tree")
        let store = open(fixture)
        let context = context(for: folder)
        let base = try #require(store.resolve(context)).basePreset
        let expanded = [ViewSettings.ExpandedEntry(fileID: 1, relativePath: "Sub"), ViewSettings.ExpandedEntry(fileID: 2, relativePath: "Sub/Deeper")]
        #expect(store.recordExpandedFolders(expanded, for: context, basePreset: base))
        #expect(store.resolve(context)?.settings.expandedFolders == expanded)
        store.update(.init(rememberExpandedFolders: false))
        #expect(store.resolve(context)?.settings.expandedFolders.isEmpty == true)
        #expect(!store.recordExpandedFolders([ViewSettings.ExpandedEntry(relativePath: "Other")], for: context, basePreset: base))
        store.update(.init(rememberExpandedFolders: true))
        #expect(store.resolve(context)?.settings.expandedFolders == expanded)
    }

    @Test func applyToFoldersAndResetFoldersLeaveTheExpansionUntouched() throws {
        let fixture = try StoreFixture()
        let folder = try fixture.folder("Expanded")
        let store = open(fixture)
        let context = context(for: folder)
        let resolution = try #require(store.resolve(context))
        let expanded = [ViewSettings.ExpandedEntry(fileID: 7, relativePath: "Child")]
        store.recordExpandedFolders(expanded, for: context, basePreset: resolution.basePreset)
        var preset = resolution.settings.preset
        preset.layout = .content
        store.applyToFolders(of: .generalItems, preset: preset)
        store.resetFolders(of: .generalItems)
        #expect(store.resolve(context)?.settings.expandedFolders == expanded)
    }

    @Test func atMostTwoHundredExpandedFoldersAreStored() throws {
        let fixture = try StoreFixture()
        let folder = try fixture.folder("Huge")
        let store = open(fixture)
        let context = context(for: folder)
        let base = try #require(store.resolve(context)).basePreset
        let many = (0..<300).map { ViewSettings.ExpandedEntry(fileID: UInt64($0), relativePath: "F\($0)") }
        store.recordExpandedFolders(many, for: context, basePreset: base)
        #expect(store.entry(for: context)?.expandedFolders.count == ViewSettings.maximumExpandedFolders)
    }

    // MARK: Virtual locations, libraries, changes, corruption

    @Test func virtualLocationsShareOneRecordPerTemplate() throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        let search = Resolver.Context.virtual(.searchResults)
        let resolution = try #require(store.resolve(search))
        var settings = resolution.settings
        settings.preset.layout = .content
        store.record(settings, for: search, basePreset: resolution.basePreset)
        #expect(store.resolve(.virtual(.searchResults))?.settings.preset.layout == .content)
        #expect(store.resolve(.virtual(.tagResults))?.settings.preset.layout == .details)
    }

    @Test func librariesAreKeyedByLibraryID() throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        let library = Resolver.Context.library(.documents, optimizedFor: .documents)
        let resolution = try #require(store.resolve(library))
        var settings = resolution.settings
        settings.preset.layout = .smallIcons
        store.record(settings, for: library, basePreset: resolution.basePreset)
        #expect(store.records.libraries["documents"] != nil)
        #expect(store.resolve(.library(.music, optimizedFor: .music))?.settings.preset.layout != .smallIcons)
    }

    @Test func changesNameWhatChanged() async throws {
        let fixture = try StoreFixture()
        let folder = try fixture.folder("Watched")
        let store = open(fixture)
        let recorder = StreamRecorder(store.changes())
        let context = context(for: folder)
        _ = try customize(store, context)
        store.resetFolders(of: .documents)
        store.applyToFolders(of: .documents, preset: try #require(store.resolve(context)).settings.preset)
        try await eventually { recorder.elements.contains(.entry(context)) && recorder.elements.contains(.template(.documents)) }
    }

    @Test func corruptFileFallsBackToTemplates() throws {
        let fixture = try StoreFixture()
        try fixture.writeStoreFile(StoreFileName.viewSettings, "not json")
        let store = open(fixture)
        #expect(store.loadStatus.recoveredFromCorruption)
        #expect(store.records.folderCount == 0)
        #expect(fixture.backups().contains { $0.hasPrefix("view-settings-corrupt-") })
    }

    @Test func openingIsAsynchronousAndResetDeletesTheFile() async throws {
        let fixture = try StoreFixture()
        let folder = try fixture.folder("Async")
        let store = await ViewSettingsStore.open(fixture.environment)
        _ = try customize(store, context(for: folder))
        store.flushSynchronously()
        #expect(fixture.storeFileExists(StoreFileName.viewSettings))
        store.reset()
        #expect(!fixture.storeFileExists(StoreFileName.viewSettings))
        #expect(store.records.folderCount == 0)
    }

    @Test func configurationFollowsTheSettings() {
        var settings = AppSettings()
        settings[AppSettings.Keys.viewRememberFolderViews] = false
        settings[AppSettings.Keys.advancedViewSettingsLimit] = 5000
        settings[AppSettings.Keys.viewDetailsRememberExpandedFolders] = false
        let configuration = ViewSettingsStore.Configuration(settings: settings)
        #expect(!configuration.rememberFolderViews)
        #expect(configuration.limit == 5000)
        #expect(!configuration.rememberExpandedFolders)
    }
}
