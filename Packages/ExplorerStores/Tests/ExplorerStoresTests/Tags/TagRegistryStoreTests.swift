import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerStores

/// `TagRegistryStore` and the tag colour probe (MAC-G022, MAC-G023, SEARCH-G013 rule 2).
@Suite(.timeLimit(.minutes(3)))
struct TagRegistryStoreTests {
    private func open(_ fixture: StoreFixture, colors: [String: TagColor] = [:]) -> TagRegistryStore {
        TagRegistryStore.openSynchronously(fixture.environment, colorResolver: StaticTagColorResolver(colors))
    }

    /// Writes the tag xattr of a fixture file (`"<name>\n<colorIndex>"` entries).
    private func tagFile(_ fixture: StoreFixture, _ name: String, tags: [String]) throws -> URL {
        let file = try fixture.file(name)
        let data = try PropertyListSerialization.data(fromPropertyList: tags, format: .binary, options: 0)
        let result = data.withUnsafeBytes { buffer in
            setxattr(file.path, SystemTagColorProbe.tagAttributeName, buffer.baseAddress, buffer.count, 0, 0)
        }
        try #require(result == 0)
        return file
    }

    @Test func firstLaunchTakesFinderFavoritesInOrderSkippingThePlaceholder() async throws {
        let fixture = try StoreFixture()
        let reader = FinderPreferencesReader(domains: StaticPreferenceDomains([FinderPreferencesReader.finderDomain: ["FavoriteTagNames": .array([.string(""), .string("Rot"), .string("Projekt X")])]]))
        let store = open(fixture, colors: ["Rot": .red])
        #expect(!store.isSeeded)
        let added = await store.merge(.init(favoriteNames: reader.favoriteTagNames))
        #expect(added == ["Rot", "Projekt X"])
        #expect(store.favorites.map(\.name) == ["Rot", "Projekt X"])
        #expect(store.favorites.map(\.favoriteSlot) == [1, 2])
        #expect(store.entry(named: "rot")?.color == .red)
        #expect(store.isSeeded)
    }

    @Test func tagColoursComeFromTheXattrOfASampleItem() async throws {
        let fixture = try StoreFixture()
        let sample = try tagFile(fixture, "tagged.txt", tags: ["Projekt X\n4", "Rot\n6"])
        #expect(SystemTagColorProbe.storedTags(of: sample).map(\.name) == ["Projekt X", "Rot"])
        let store = open(fixture)
        await store.merge(.init(tagsInUse: [.init(name: "Projekt X", itemCount: 3, sampleItem: sample)]))
        #expect(store.entry(named: "Projekt X")?.color == .blue)
    }

    @Test func tagsWithoutItemsGetTheSystemResolvedColour() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture, colors: ["Grün": .green])
        await store.merge(.init(tagsInUse: [.init(name: "Grün")]))
        #expect(store.entry(named: "Grün")?.color == .green)
        #expect(store.entry(named: "Grun") == nil)
    }

    @Test func theSystemProbeResolvesThroughAScratchFileInItsOwnFolder() throws {
        let fixture = try StoreFixture()
        let scratch = fixture.url("Caches/TagProbe")
        let probe = SystemTagColorProbe(scratchDirectory: scratch)
        // The probe writes a colour tag name to a scratch file, reads the colour back and removes
        // the file again.
        let color = probe.color(ofTag: "Red", sampleItem: nil)
        #expect(color != nil)
        #expect(((try? FileManager.default.contentsOfDirectory(atPath: scratch.path)) ?? []).isEmpty)
    }

    @Test func tagEntryParsing() {
        #expect(SystemTagColorProbe.parseEntry("Rot\n6") == ("Rot", .red))
        #expect(SystemTagColorProbe.parseEntry("Plain") == ("Plain", .none))
        #expect(SystemTagColorProbe.parseEntry("Odd\nx") == ("Odd\nx", .none))
        #expect(SystemTagColorProbe.parse(Data("junk".utf8)).isEmpty)
    }

    @Test func relaunchMergesAdditivelyAndNeverRemovesUserEntries() async throws {
        let fixture = try StoreFixture()
        do {
            let store = open(fixture)
            await store.merge(.init(favoriteNames: ["Rot"]))
            store.add("Mine", color: .purple)
            store.setColor(.yellow, for: "Rot")
            store.flushSynchronously()
        }
        let store = open(fixture, colors: ["Rot": .red, "Neu": .gray])
        let added = await store.merge(.init(favoriteNames: ["Rot", "Neu"], tagsInUse: [.init(name: "rot"), .init(name: "Other")]))
        #expect(added == ["Neu", "Other"])
        #expect(store.entry(named: "Mine")?.color == .purple)
        #expect(store.entry(named: "Rot")?.color == .yellow)
        #expect(store.entry(named: "Neu")?.favoriteSlot == 2)
        #expect(store.entry(named: "Other")?.favoriteSlot == nil)
        #expect(store.entries.count == 4)
    }

    @Test func registrySpellingIsCanonical() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        store.add("Rot", color: .red)
        #expect(store.canonicalTag(for: "rot").name == "Rot")
        #expect(store.canonicalTag(for: "rot").color == .red)
        #expect(store.canonicalTag(for: "Blau", occurrences: ["blau"]).name == "blau")
        #expect(store.tagRefs == [TagRef(name: "Rot", color: .red)])
    }

    @Test func namesAreNeverTakenFromLocalizedColourLabels() async throws {
        // An English process with German tags keeps the German names (they come from the
        // items and Finder's preferences, never from NSWorkspace.fileLabels).
        let fixture = try StoreFixture()
        let store = open(fixture)
        _ = await LocalizationOverride.withLanguage("en") {
            await store.merge(.init(favoriteNames: ["Rot", "Orange", "Gelb"]))
        }
        #expect(store.favorites.map(\.name) == ["Rot", "Orange", "Gelb"])
    }

    @Test func editingFavoritesSidebarAndUsage() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        for name in ["A", "B", "C"] { store.add(name) }
        #expect(store.addToFavorites("A"))
        #expect(store.addToFavorites("B"))
        #expect(store.addToFavorites("C"))
        store.moveFavorite("C", toSlot: 1)
        #expect(store.favorites.map(\.name) == ["C", "A", "B"])
        store.removeFromFavorites("C")
        #expect(store.favorites.map(\.name) == ["A", "B"])
        #expect(store.favorites.map(\.favoriteSlot) == [1, 2])
        for index in 0..<7 { store.add("T\(index)"); store.addToFavorites("T\(index)") }
        #expect(store.favorites.count == 7)
        #expect(!store.addToFavorites("C"))
        store.setShowInSidebar(false, for: "A")
        #expect(!store.sidebarTags.contains { $0.name == "A" })
        fixture.clock.advance(by: 5)
        store.recordUsage(of: ["B", "New One"])
        #expect(store.entry(named: "B")?.lastUsed == fixture.clock.now)
        #expect(store.entry(named: "New One") != nil)
    }

    @Test func renameRemoveAndUndo() throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        store.add("Work", color: .blue)
        store.add("Home")
        #expect(!store.rename("Work", to: "home"))
        #expect(store.rename("Work", to: "Arbeit"))
        #expect(store.entry(named: "Arbeit")?.color == .blue)
        #expect(!store.rename("Arbeit", to: "  "))
        let removed = try #require(store.remove("Arbeit"))
        #expect(store.entry(named: "Arbeit") == nil)
        store.restore(removed)
        #expect(store.entries.map(\.name) == ["Arbeit", "Home"])
        #expect(store.add("  ") == nil)
        #expect(store.add("Line\nBreak") == nil)
    }

    @Test func fileIsVersionedAndWrittenToTheInjectedDirectoryOnly() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        store.add("Rot", color: .red)
        await store.flush()
        let json = try fixture.storeJSON(StoreFileName.tags)
        #expect(json["version"] as? Int == 1)
        let tags = try #require(json["tags"] as? [[String: Any]])
        #expect(tags.first?["colorIndex"] as? Int == 6)
        #expect(fixture.storeFile(StoreFileName.tags).path.hasPrefix(fixture.temp.url.path))
    }

    @Test func importMergesOrReplaces() throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        store.add("Existing", color: .gray)
        store.addToFavorites("Existing")
        store.importEntries([TagRegistryEntry(name: "existing", color: .red), TagRegistryEntry(name: "Imported", color: .green, favoriteSlot: 1)], replacing: false)
        #expect(store.entry(named: "Existing")?.color == .gray)
        #expect(store.entry(named: "Imported")?.favoriteSlot == nil)
        store.importEntries([TagRegistryEntry(name: "Only", color: .orange)], replacing: true)
        #expect(store.entries.map(\.name) == ["Only"])
    }

    @Test func changesAndCorruption() async throws {
        let fixture = try StoreFixture()
        try fixture.writeStoreFile(StoreFileName.tags, #"{"version": 1, "tags": [{"name": "Good", "colorIndex": 9, "favoriteSlot": 12}, {"nope": 1}, {"name": "good"}]}"#)
        let store = open(fixture)
        #expect(store.entries.map(\.name) == ["Good"])
        #expect(store.entries[0].color == .none)
        #expect(store.entries[0].favoriteSlot == nil)
        let recorder = StreamRecorder(store.changes())
        store.add("Next")
        try await eventually { recorder.elements.last?.count == 2 }
    }
}

/// `FinderPreferencesReader` (SEARCH-G006, MAC-G040, VIEW-212, MAC-G022, PANE-042): read-only
/// access to an injected preference domain.
struct FinderPreferencesReaderTests {
    private func reader(_ finder: [String: SettingValue], global: [String: SettingValue] = [:]) -> FinderPreferencesReader {
        FinderPreferencesReader(domains: StaticPreferenceDomains([FinderPreferencesReader.finderDomain: finder, StaticPreferenceDomains.globalDomain: global]))
    }

    @Test func searchScopeCodesMapToScopes() {
        #expect(reader([:]).defaultSearchScope == .thisMac)
        #expect(reader(["FXDefaultSearchScope": .string("SCev")]).defaultSearchScope == .thisMac)
        #expect(reader(["FXDefaultSearchScope": .string("SCcf")]).defaultSearchScope == .currentFolder)
        #expect(reader(["FXDefaultSearchScope": .string("SCsp")]).defaultSearchScope == .previous)
        #expect(reader(["FXDefaultSearchScope": .string("XXXX")]).defaultSearchScope == nil)
        #expect(FinderPreferencesReader.SearchScope.currentFolder.settingValue == .currentFolder)
    }

    @Test func useFindersSettingIsEnabledOnlyWhenTheValuesDifferAndTheKeyIsNotManaged() {
        let finder = reader(["FXDefaultSearchScope": .string("SCcf")])
        #expect(!finder.canAdoptSearchScope(current: .currentFolder, isManaged: false))
        #expect(finder.canAdoptSearchScope(current: .thisMac, isManaged: false))
        #expect(!finder.canAdoptSearchScope(current: .thisMac, isManaged: true))
        #expect(!reader(["FXDefaultSearchScope": .string("????")]).canAdoptSearchScope(current: .thisMac, isManaged: false))
    }

    @Test func iCloudWarningDefaultsToOn() {
        #expect(reader([:]).warnsBeforeRemovingFromICloudDrive)
        #expect(!reader(["FXEnableRemoveFromICloudDriveWarning": .bool(false)]).warnsBeforeRemovingFromICloudDrive)
        #expect(!reader(["FXEnableRemoveFromICloudDriveWarning": .string("NO")]).warnsBeforeRemovingFromICloudDrive)
    }

    @Test func visibilityPreferences() {
        #expect(!reader([:]).showsAllFiles)
        #expect(reader(["AppleShowAllFiles": .string("YES")]).showsAllFiles)
        #expect(reader([:], global: ["AppleShowAllExtensions": .bool(true)]).showsAllFilenameExtensions)
        #expect(reader(["AppleShowAllExtensions": .bool(true)]).showsAllFilenameExtensions)
        #expect(!reader([:]).showsAllFilenameExtensions)
    }

    @Test func favoriteTagsAndRecentFolders() {
        let finder = reader([
            "FavoriteTagNames": .array([.string(""), .string("Rot"), .string(" "), .string("Blau")]),
            "FXRecentFolders": .array([
                .object(["name": .string("Documents"), "file-bookmark": .string("base64:AQID")]),
                .object(["name": .string("")]),
                .string("junk"),
            ]),
        ])
        #expect(finder.favoriteTagNames == ["Rot", "Blau"])
        #expect(finder.recentFolders == [FinderPreferencesReader.RecentFolder(name: "Documents", bookmark: Data([1, 2, 3]))])
    }

    @Test func productionReaderReadsWithoutWriting() {
        // The production reader only calls CFPreferencesCopyAppValue; reading an unknown key of a
        // domain that does not exist returns nil.
        let value = SystemPreferenceDomains().value(forKey: "MacExplorerTestKeyThatDoesNotExist", inDomain: "de.macexplorer.tests.nonexistent")
        #expect(value == nil)
    }
}
