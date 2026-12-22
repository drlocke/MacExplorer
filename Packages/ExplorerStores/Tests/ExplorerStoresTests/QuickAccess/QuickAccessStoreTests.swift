import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerStores

/// `QuickAccessStore` (PANE-006, PANE-028, PANE-043, MAC-G030, MAC-G075).
@Suite(.timeLimit(.minutes(3)))
struct QuickAccessStoreTests {
    @Test func resolvedValuesCanBeBuiltForFakes() {
        // Other packages' tests build resolved pins and favorites without a store.
        let pin = QuickAccessPin(target: .location(.trash), dateAdded: Date(timeIntervalSince1970: 0))
        let resolved = QuickAccessStore.ResolvedPin(pin: pin, status: .volumeUnavailable, volumeName: "KINGSTON")
        #expect(resolved.id == pin.id && !resolved.isAvailable && resolved.volumeName == "KINGSTON" && resolved.url == nil)
        let favorite = FavoritesStore.Favorite(bookmark: StoredBookmark(path: "/tmp/a.txt"), dateAdded: Date())
        let resolvedFavorite = FavoritesStore.ResolvedFavorite(favorite: favorite, status: .available, url: URL(fileURLWithPath: "/tmp/a.txt"))
        #expect(resolvedFavorite.id == favorite.id && resolvedFavorite.isAvailable)
    }

    private func open(_ fixture: StoreFixture) -> QuickAccessStore {
        QuickAccessStore.openSynchronously(fixture.environment, options: fixture.quickAccessOptions)
    }

    private func paths(_ pins: [QuickAccessPin], _ fixture: StoreFixture) -> [String] {
        pins.compactMap { $0.target.bookmark?.path }.map { ($0 as NSString).lastPathComponent }
    }

    @Test func freshStoreHasTheDefaultPinsInOrder() throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        #expect(store.loadStatus == .created)
        #expect(paths(store.pins, fixture) == ["home", "Desktop", "Downloads", "Documents", "Pictures", "Music", "Movies"])
        #expect(store.pins.allSatisfy { $0.target.bookmark?.hasBookmarkData == true })
    }

    @Test func resolvedPinsCarryTheSystemDisplayName() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        _ = await store.pin(Location.trash)
        let resolved = await store.resolvedPins()
        #expect(resolved.dropFirst().first?.displayName == FileManager.default.displayName(atPath: fixture.home.appendingPathComponent("Desktop").path))
        #expect(resolved.last?.displayName == nil)
    }

    @Test func productionDefaultsAreTheHomeFolderAndTheStandardFolders() {
        let names = QuickAccessStore.Options.standard.defaultFolders.map(\.lastPathComponent)
        #expect(names == [FileManager.default.homeDirectoryForCurrentUser.lastPathComponent, "Desktop", "Downloads", "Documents", "Pictures", "Music", "Movies"])
    }

    @Test func anOlderListGetsTheHomeFolderOnce() throws {
        let fixture = try StoreFixture()
        let seed = open(fixture)
        seed.unpin(fixture.home)
        seed.flushSynchronously()
        // Take the marker out: what an older version wrote.
        let url = fixture.directory.fileURL(StoreFileName.quickAccess)
        var object = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        object["defaultsRevision"] = nil
        try JSONSerialization.data(withJSONObject: object).write(to: url)

        let updated = open(fixture)
        #expect(paths(updated.pins, fixture) == ["home", "Desktop", "Downloads", "Documents", "Pictures", "Music", "Movies"])
        updated.unpin(fixture.home)
        updated.flushSynchronously()
        #expect(!open(fixture).isPinned(fixture.home), "unpinning it lasts")
    }

    @Test func anOlderEmptyListStaysEmpty() throws {
        let fixture = try StoreFixture()
        try fixture.writeStoreFile(StoreFileName.quickAccess, #"{"version":1,"pins":[]}"#)
        #expect(open(fixture).pins.isEmpty)
    }

    @Test func pinsSurviveARelaunch() async throws {
        let fixture = try StoreFixture()
        let project = try fixture.folder("Projects/Alpha")
        let store = open(fixture)
        _ = await store.pin(project)
        store.flushSynchronously()
        let reopened = open(fixture)
        #expect(paths(reopened.pins, fixture).last == "Alpha")
        #expect(reopened.isPinned(project))
    }

    @Test func renamingAndMovingAPinnedFolderKeepsThePin() async throws {
        let fixture = try StoreFixture()
        let original = try fixture.folder("Work/Report")
        let store = open(fixture)
        _ = await store.pin(original)
        let renamed = fixture.url("Work/Report 2026")
        try FileManager.default.moveItem(at: original, to: renamed)
        var resolved = await store.resolvedPins()
        #expect(resolved.last?.url?.path == renamed.path)
        #expect(resolved.last?.isAvailable == true)
        let moved = try fixture.folder("Archive").appendingPathComponent("Report 2026")
        try FileManager.default.moveItem(at: renamed, to: moved)
        resolved = await store.resolvedPins()
        #expect(resolved.last?.url?.path == moved.path)
        // The refreshed bookmark was stored.
        #expect(store.pins.last?.target.bookmark?.path == moved.path)
        #expect(store.isPinned(moved))
    }

    @Test func aDeletedTargetStaysListedAsMissing() async throws {
        let fixture = try StoreFixture()
        let folder = try fixture.folder("Temporary Project")
        let store = open(fixture)
        _ = await store.pin(folder)
        try FileManager.default.removeItem(at: folder)
        let resolved = await store.resolvedPins()
        let entry = try #require(resolved.last)
        #expect(entry.status == .missing)
        #expect(!entry.isAvailable)
        #expect(entry.url?.path == folder.path)
        #expect(store.pins.count == 8)
    }

    @Test func filesAreRefusedVolumesAndVirtualLocationsArePinned() async throws {
        let fixture = try StoreFixture()
        let file = try fixture.file("notes.txt")
        let store = open(fixture)
        let refused = await store.pin(file)
        #expect(refused == .refusedNotAFolder(file))
        #expect(!store.isPinned(file))
        let root = await store.pin(URL(fileURLWithPath: "/", isDirectory: true))
        #expect(root.pin != nil)
        let trash = await store.pin(Location.trash)
        #expect(trash.pin?.target == .location(.trash))
        let thisMac = await store.pin(Location.thisMac)
        #expect(thisMac.pin != nil)
        #expect(store.isPinned(Location.trash))
        #expect(store.isPinned(Location.thisMac))
        let again = await store.pin(Location.trash)
        guard case .alreadyPinned = again else {
            Issue.record("pinning twice must not duplicate")
            return
        }
        #expect(store.pins.count == 10)
    }

    @Test func tagViewsAndSavedSearchesCanBePinned() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        let tag = await store.pin(Location.tag(TagRef(name: "Rot", color: .red)))
        #expect(tag.pin != nil)
        #expect(store.isPinned(Location.tag(TagRef(name: "rot"))))
        let search = try fixture.file("Saved/Reports.savedSearch", contents: "<plist/>")
        let pinned = await store.pinSavedSearch(search)
        guard case .savedSearch = pinned.pin?.target else {
            Issue.record("expected a saved-search pin")
            return
        }
    }

    @Test func folderLocationsArePinnedAsFolders() async throws {
        let fixture = try StoreFixture()
        let folder = try fixture.folder("Clients")
        let store = open(fixture)
        let result = await store.pin(Location.folder(folder))
        guard case .folder = result.pin?.target else {
            Issue.record("expected a folder pin")
            return
        }
        #expect(store.isPinned(Location.folder(folder)))
    }

    @Test func severalFoldersArePinnedInSelectionOrderAtAPosition() async throws {
        let fixture = try StoreFixture()
        let a = try fixture.folder("A"), b = try fixture.folder("B")
        let store = open(fixture)
        _ = await store.pin([a, b], at: 1)
        #expect(paths(store.pins, fixture).prefix(3) == ["home", "A", "B"])
    }

    @Test func reorderingWithMoveUpAndMoveDown() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        let first = store.pins[0].id, last = store.pins[6].id
        #expect(!store.canMoveUp(first))
        #expect(store.canMoveDown(first))
        #expect(!store.canMoveDown(last))
        #expect(store.moveDown(first) == 1)
        #expect(paths(store.pins, fixture).prefix(2) == ["Desktop", "home"])
        #expect(store.moveUp(first) == 0)
        #expect(store.moveUp(first) == nil)
        store.move(from: 6, to: 0)
        #expect(paths(store.pins, fixture).first == "Movies")
        store.move(id: last, to: 6)
        #expect(paths(store.pins, fixture).last == "Movies")
    }

    @Test func unpinAndUndoRestoresThePosition() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        let documents = fixture.home.appendingPathComponent("Documents")
        let removed = try #require(store.unpin(documents))
        #expect(removed.index == 3)
        #expect(!store.isPinned(documents))
        store.restore(removed)
        #expect(paths(store.pins, fixture)[3] == "Documents")
        store.restore(removed)
        #expect(store.pins.count == 7)
    }

    @Test func restoreDefaultPinsAddsMissingDefaultsAndKeepsUserPins() async throws {
        let fixture = try StoreFixture()
        let custom = try fixture.folder("Mine")
        let store = open(fixture)
        _ = await store.pin(custom)
        store.unpin(fixture.home.appendingPathComponent("Music"))
        store.unpin(fixture.home.appendingPathComponent("Desktop"))
        let added = await store.restoreDefaultPins()
        #expect(added.count == 2)
        #expect(Set(paths(store.pins, fixture)) == ["home", "Desktop", "Downloads", "Documents", "Pictures", "Music", "Movies", "Mine"])
        #expect(await store.restoreDefaultPins().isEmpty)
    }

    @Test func pinChangesAppearInEveryWindow() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        let windowA = StreamRecorder(store.changes())
        let windowB = StreamRecorder(store.changes())
        let folder = try fixture.folder("Shared")
        _ = await store.pin(folder)
        try await eventually { windowA.elements.last?.count == 8 && windowB.elements.last?.count == 8 }
    }

    @Test func importMergesWithoutDuplicatesAndKeepsUnresolvedPinsAsUnavailable() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        let existing = fixture.home.appendingPathComponent("Documents")
        let new = try fixture.folder("Imported")
        let missing = URL(fileURLWithPath: "/Volumes/NotMounted-\(UUID().uuidString)/Share", isDirectory: true)
        let file = try fixture.file("file.txt")
        let result = await store.importFolders([existing, new, missing, file])
        #expect(result.skipped == 1)
        #expect(result.added.count == 2)
        #expect(result.unresolved.count == 1)
        let resolved = await store.resolvedPins()
        #expect(resolved.first { $0.pin.id == result.unresolved[0].id }?.status == .volumeUnavailable)
    }

    @Test func importPinsResolvesByBookmarkThenPath() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        let folder = try fixture.folder("Exported/Original")
        let bookmark = SystemBookmarkResolver().bookmark(for: folder)
        let renamed = fixture.url("Exported/Renamed")
        try FileManager.default.moveItem(at: folder, to: renamed)
        let pathOnly = try fixture.folder("PathOnly")
        let result = await store.importPins([
            .folder(bookmark),
            .folder(.path(pathOnly.path)),
            .folder(.path("/nonexistent-\(UUID().uuidString)")),
            .location(.libraries),
        ])
        #expect(result.added.count == 4)
        #expect(result.unresolved.count == 1)
        #expect(result.added[0].target.bookmark?.path == renamed.path)
        #expect(result.added[1].target.bookmark?.hasBookmarkData == true)
    }

    @Test func corruptFileFallsBackToTheDefaultPins() throws {
        let fixture = try StoreFixture()
        try fixture.writeStoreFile(StoreFileName.quickAccess, "][")
        let store = open(fixture)
        #expect(store.loadStatus.recoveredFromCorruption)
        #expect(store.pins.count == 7)
    }

    @Test func resetReturnsToTheDefaults() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        _ = await store.pin(try fixture.folder("X"))
        store.flushSynchronously()
        store.reset()
        #expect(store.pins.count == 7)
        #expect(!fixture.storeFileExists(StoreFileName.quickAccess))
    }

    @Test func fileIsVersionedJSON() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        _ = await store.pin(try fixture.folder("Y"))
        await store.flush()
        let json = try fixture.storeJSON(StoreFileName.quickAccess)
        #expect(json["version"] as? Int == 1)
        #expect((json["pins"] as? [Any])?.count == 8)
    }
}

/// `FavoritesStore` (PANE-045).
@Suite(.timeLimit(.minutes(3)))
struct FavoritesStoreTests {
    @Test func filesAreAddedAndFoldersRefused() async throws {
        let fixture = try StoreFixture()
        let store = FavoritesStore.openSynchronously(fixture.environment)
        let file = try fixture.file("Budget.xlsx")
        let result = await store.add(file)
        #expect(result.favorite != nil)
        #expect(store.isFavorite(file))
        let again = await store.add(file)
        guard case .alreadyFavorite = again else {
            Issue.record("adding twice must not duplicate")
            return
        }
        let folder = try fixture.folder("Folder")
        #expect(await store.add(folder) == .refusedFolder(folder))
        #expect(store.favorites.count == 1)
    }

    @Test func favoritesAreNewestFirst() async throws {
        let fixture = try StoreFixture()
        let store = FavoritesStore.openSynchronously(fixture.environment)
        _ = await store.add(try fixture.file("a.txt"))
        fixture.clock.advance(by: 10)
        _ = await store.add(try fixture.file("b.txt"))
        #expect(store.favorites.map { ($0.bookmark.path as NSString).lastPathComponent } == ["b.txt", "a.txt"])
    }

    @Test func renamingKeepsTheFavoriteAndDeletingMakesItUnavailable() async throws {
        let fixture = try StoreFixture()
        let store = FavoritesStore.openSynchronously(fixture.environment)
        let file = try fixture.file("Plan.txt")
        _ = await store.add(file)
        let renamed = fixture.url("Plan (final).txt")
        try FileManager.default.moveItem(at: file, to: renamed)
        var resolved = await store.resolvedFavorites()
        #expect(resolved.first?.url.path == renamed.path)
        #expect(resolved.first?.isAvailable == true)
        #expect(store.isFavorite(renamed))
        try FileManager.default.removeItem(at: renamed)
        resolved = await store.resolvedFavorites()
        #expect(resolved.first?.status == .missing)
        #expect(store.favorites.count == 1)
    }

    @Test func toggleRemoveAndUndo() async throws {
        let fixture = try StoreFixture()
        let store = FavoritesStore.openSynchronously(fixture.environment)
        let file = try fixture.file("t.txt")
        #expect(await store.toggle(file))
        #expect(await store.toggle(file) == false)
        #expect(!store.isFavorite(file))
        _ = await store.add(file)
        let removed = try #require(store.remove(file))
        store.restore(removed)
        #expect(store.isFavorite(file))
    }

    @Test func favoritesPersist() async throws {
        let fixture = try StoreFixture()
        let file = try fixture.file("keep.txt")
        do {
            let store = FavoritesStore.openSynchronously(fixture.environment)
            _ = await store.add(file)
            store.flushSynchronously()
        }
        let reopened = FavoritesStore.openSynchronously(fixture.environment)
        #expect(reopened.isFavorite(file))
    }

    @Test func favoriteTagNameIsLocalized() {
        #expect(LocalizationOverride.withLanguage("en") { FavoritesStore.favoriteTagName } == "Favorite")
        #expect(LocalizationOverride.withLanguage("de") { FavoritesStore.favoriteTagName } == "Favorit")
    }

    @Test func changesAreBroadcast() async throws {
        let fixture = try StoreFixture()
        let store = FavoritesStore.openSynchronously(fixture.environment)
        let recorder = StreamRecorder(store.changes())
        _ = await store.add(try fixture.file("n.txt"))
        try await eventually { recorder.elements.last?.count == 1 }
    }
}
