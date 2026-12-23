import ExplorerCore
import ExplorerFileSystem
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// The disk space analysis and the search for duplicates in the app model (DEV-206 … DEV-209),
/// over real files in a temporary home folder; the Trash is a folder of the fixture.
@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct StorageCenterTests {
    private static let kilobyte = 1 << 10

    private func write(_ fixture: LiveModelFixture, _ path: String, kilobytes: Int, seed: UInt8 = 1) throws {
        let url = fixture.url(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: seed, count: kilobytes * Self.kilobyte).write(to: url)
    }

    /// Movies/Raw/clip.mov 600 KB, Movies/small.txt 8 KB, Pictures/photo.jpg 200 KB.
    private func analysed(_ paths: [(String, Int, UInt8)] = [("Movies/Raw/clip.mov", 600, 1), ("Movies/small.txt", 8, 2), ("Pictures/photo.jpg", 200, 3)]) async throws
        -> (LiveModelFixture, TabModel, StorageAnalysis) {
        let fixture = try await LiveModelFixture.make()
        for (path, size, seed) in paths { try write(fixture, path, kilobytes: size, seed: seed) }
        let window = try await fixture.openWindow(at: "")
        let tab = try #require(window.activeTab)
        await tab.analyzeDiskSpace(of: fixture.home)
        let analysis = fixture.app.storage.analysis(of: fixture.home)
        try await finished { analysis.state }
        return (fixture, tab, analysis)
    }

    private func finished(_ state: @escaping () -> StorageWorkState) async throws {
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout) { if case .finished = state() { true } else { false } }
    }

    private func names(_ tab: TabModel) -> [String] { tab.contents.snapshot.items.map(\.name) }

    private func shows(_ tab: TabModel, _ expected: [String]) async throws {
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout, "\(names(tab)) shows \(expected); sizes \(tab.contents.snapshot.items.map { $0.extra[.storageSize] }), sort \(tab.viewSettings.sort)") {
            !tab.contents.isArranging && names(tab) == expected
        }
    }

    @Test func thePageListsTheLargestFolderFirstWithItsShare() async throws {
        let (fixture, tab, analysis) = try await analysed()
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout) { Array(names(tab).prefix(2)) == ["Movies", "Pictures"] }
        let movies = try #require(tab.contents.snapshot.items.first)
        guard case .size(let size)? = movies.extra[.storageSize], case .number(let share)? = movies.extra[.storageShare] else {
            Issue.record("no measured size")
            return
        }
        #expect(size >= Int64(608 * Self.kilobyte))
        #expect(share > 0.7 && share < 0.8)
        try await eventuallyOnMain { analysis.report(of: fixture.home)?.summary.fileCount == 3 }
        #expect(!tab.capabilities.canDeleteItems)
    }

    @Test func foldersOpenInsideTheAnalysisAndUpLeadsBack() async throws {
        let (fixture, tab, _) = try await analysed()
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout) { names(tab).first == "Movies" }
        let movies = try #require(tab.contents.snapshot.items.first)
        await fixture.app.openIntents.open([movies], in: tab)
        try await shows(tab, ["Raw", "small.txt"])
        #expect(tab.storageView?.folder.lastPathComponent == "Movies")
        #expect(tab.storageView?.rootPath == fixture.home.modelPath)
        await tab.showStorageList(.largestFiles)
        try await shows(tab, ["clip.mov", "small.txt"])
        await tab.goBack()
        #expect(tab.storageView?.mode == .folders)
        #expect(fixture.app.openIntents.intent(for: movies, gesture: .openInNewTab) == .newTab(.folderLocation(movies.url), activate: true, selecting: []))
    }

    @Test func nothingStartsWithoutTheUser() async throws {
        let fixture = try await LiveModelFixture.make()
        try write(fixture, "Movies/clip.mov", kilobytes: 200)
        let window = await fixture.app.openWindow(at: .storage(StorageView(root: fixture.home, mode: .duplicates)))
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain { tab.directory?.loadState == .loaded }
        #expect(fixture.app.storage.duplicates(in: fixture.home).state == .idle)
        #expect(fixture.app.storage.analysis(of: fixture.home).state == .idle)
        await tab.showStorageList(.folders)
        try await finished { fixture.app.storage.analysis(of: fixture.home).state }
    }

    @Test func movingToTheTrashAndUndoUpdateTheSizes() async throws {
        let (fixture, tab, analysis) = try await analysed()
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout) { names(tab).first == "Movies" }
        let before = try #require(analysis.tree?.summary()?.allocatedSize)
        let origin = OperationOrigin(windowID: tab.window?.id, tabID: tab.id)
        let id = try #require(await fixture.app.operations.moveToTrash([fixture.url("Movies/Raw/clip.mov")], origin: origin))
        _ = await fixture.app.operations.completion(of: id)
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout) { (analysis.tree?.summary()?.allocatedSize ?? before) <= before - Int64(600 * Self.kilobyte) }
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout) { names(tab).first == "Pictures" }
        _ = await fixture.app.undo.undo()
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout) { analysis.tree?.summary()?.allocatedSize == before }
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout) { names(tab).first == "Movies" }
    }

    @Test func workEndsWhenNoTabShowsIt() async throws {
        let fixture = try await LiveModelFixture.make()
        let window = try await fixture.openWindow(at: "")
        let tab = try #require(window.activeTab)
        var ids: [ObjectIdentifier] = []
        for name in ["Movies", "Music", "Pictures", "Documents"] {
            await tab.analyzeDiskSpace(of: fixture.url(name, isDirectory: true))
            ids.append(ObjectIdentifier(fixture.app.storage.analysis(of: fixture.url(name, isDirectory: true))))
            try await Task.sleep(for: .milliseconds(20))
        }
        // The shown one and the two before it are kept; the oldest starts from nothing.
        try await Task.sleep(for: .seconds(StorageCenter.cleanupDelay + 0.5))
        #expect(fixture.app.storage.analysis(of: fixture.url("Movies", isDirectory: true)).state == .idle)
        #expect(fixture.app.storage.analysis(of: fixture.url("Pictures", isDirectory: true)).state != .idle)
    }

    // MARK: Duplicates

    private func duplicates() async throws -> (LiveModelFixture, TabModel, DuplicateSearch) {
        let (fixture, tab, _) = try await analysed([
            ("Documents/report.pdf", 300, 1), ("Downloads/report.pdf", 300, 1), ("Documents/report copy.pdf", 300, 1),
            ("Pictures/a.jpg", 150, 2), ("Pictures/b.jpg", 150, 2), ("Music/song.mp3", 150, 3),
        ])
        await tab.showStorageList(.duplicates)
        let search = fixture.app.storage.duplicates(in: fixture.home)
        try await finished { search.state }
        return (fixture, tab, search)
    }

    @Test func duplicatesAreGroupedAndOneOfEachStays() async throws {
        let (fixture, tab, search) = try await duplicates()
        #expect(search.groups.map(\.files.count) == [3, 2])
        #expect(search.groups[0].files[0].path == fixture.url("Documents/report.pdf").modelPath)
        #expect(search.marks.count == 3)
        #expect(search.markedSize == search.reclaimableSize)
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout) { tab.contents.snapshot.items.count == 5 && !tab.contents.isArranging }
        #expect(tab.contents.snapshot.groups.map(\.count) == [3, 2])
        // The last file of a group cannot be marked.
        let kept = ItemID(url: fixture.url("Documents/report.pdf"))
        #expect(!search.canToggle(kept))
        #expect(!search.setMarked([kept], true))
        #expect(search.setMarked([ItemID(url: fixture.url("Downloads/report.pdf"))], false))
        #expect(search.setMarked([kept], true))
        #expect(!search.canToggle(ItemID(url: fixture.url("Downloads/report.pdf"))))
        search.clearMarks()
        #expect(search.markedSize == 0)
    }

    @Test func markedFilesGoToTheTrashAndComeBack() async throws {
        let (fixture, _, search) = try await duplicates()
        let id = try #require(await fixture.app.storage.trashMarkedFiles(of: search))
        _ = await fixture.app.operations.completion(of: id)
        #expect(FileManager.default.fileExists(atPath: fixture.url("Documents/report.pdf").modelPath))
        #expect(!FileManager.default.fileExists(atPath: fixture.url("Downloads/report.pdf").modelPath))
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout) { search.groups.isEmpty }
        _ = await fixture.app.undo.undo()
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout) { search.groups.map(\.files.count) == [3, 2] }
        #expect(search.marks.isEmpty, "restored files are not marked again")
    }

    @Test func changedFilesAreNeverRemoved() async throws {
        let (fixture, _, search) = try await duplicates()
        // The kept report changed: its copies are the only ones left with the old contents.
        try write(fixture, "Documents/report.pdf", kilobytes: 300, seed: 9)
        // A marked picture changed.
        let marked = try #require(search.groups[1].files.last)
        try write(fixture, "Pictures/" + marked.name, kilobytes: 150, seed: 9)
        #expect(await fixture.app.storage.trashMarkedFiles(of: search) == nil)
        for path in ["Documents/report.pdf", "Documents/report copy.pdf", "Downloads/report.pdf", "Pictures/a.jpg", "Pictures/b.jpg"] {
            #expect(FileManager.default.fileExists(atPath: fixture.url(path).modelPath))
        }
    }
}
