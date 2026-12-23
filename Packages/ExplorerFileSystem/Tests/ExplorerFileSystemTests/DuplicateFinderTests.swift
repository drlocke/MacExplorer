import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerFileSystem

/// DuplicateFinder: DEV-208 (search) and DEV-209 (which file stays, checks before removal).
@Suite(.timeLimit(.minutes(2)))
struct DuplicateFinderTests {
    private func search(_ url: URL, options: DuplicateSearchOptions = DuplicateSearchOptions(minimumSize: 1)) async throws -> DuplicateResult {
        var result: DuplicateResult?
        for await event in DuplicateFinder().search(url, options: options) {
            if case .finished(let finished) = event { result = finished }
            if case .failed(let error) = event { throw error }
        }
        return try #require(result)
    }

    private func bytes(_ seed: UInt8, _ count: Int = 200_000) -> Data { Data(repeating: seed, count: count) }

    @Test func findsEqualContentsAndIgnoresEqualSizes() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("a/one.bin", data: bytes(1))
        try directory.createFile("b/two.bin", data: bytes(1))
        try directory.createFile("other.bin", data: bytes(2))
        // Equal samples, one different byte in between.
        var changed = bytes(1)
        changed[40_000] ^= 0xFF
        try directory.createFile("almost.bin", data: changed)
        let result = try await search(directory.url)
        #expect(result.groups.count == 1)
        #expect(Set(result.groups[0].files.map(\.name)) == ["one.bin", "two.bin"])
        #expect(result.groups[0].reclaimableSize >= 200_000)
        #expect(result.skippedItemCount == 0)
    }

    @Test func hardLinksAreNoDuplicatesAndClonesFreeNothing() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("linked.bin", data: bytes(3))
        #expect(link(directory.url("linked.bin").path, directory.url("second name.bin").path) == 0)
        try directory.createFile("original.bin", data: bytes(4))
        #expect(clonefile(directory.url("original.bin").path, directory.url("clone.bin").path, 0) == 0)
        let result = try await search(directory.url)
        #expect(result.groups.count == 1)
        #expect(Set(result.groups[0].files.map(\.name)) == ["original.bin", "clone.bin"])
        #expect(result.groups[0].reclaimableSize == 0)
    }

    @Test func skipsPackagesHiddenFoldersSmallFilesAndExcludedFolders() async throws {
        let directory = try TemporaryDirectory()
        for path in ["x.bin", "Tool.app/x.bin", ".hidden/x.bin", "Skip/x.bin"] { try directory.createFile(path, data: bytes(5)) }
        try directory.createFile("s1", data: bytes(6, 10))
        try directory.createFile("s2", data: bytes(6, 10))
        let skip = Location.normalizedPath(directory.url("Skip").path)
        let options = DuplicateSearchOptions(minimumSize: 1_000, excludedPaths: [skip])
        #expect(try await search(directory.url, options: options).groups.isEmpty)
        // A search inside an excluded folder searches it.
        try directory.createFile("Skip/y.bin", data: bytes(5))
        #expect(try await search(directory.url("Skip"), options: options).groups.count == 1)
    }

    @Test func groupsWithTheMostSpaceComeFirst() async throws {
        let directory = try TemporaryDirectory()
        for name in ["a", "b", "c"] { try directory.createFile("small-\(name)", data: bytes(7, 50_000)) }
        for name in ["a", "b"] { try directory.createFile("large-\(name)", data: bytes(8, 900_000)) }
        #expect(try await search(directory.url).groups.map(\.fileSize) == [900_000, 50_000])
    }

    @Test func keepsTheOriginalOutsideDownloads() {
        func file(_ path: String, _ age: Double, links: Bool = false) -> DuplicateFile {
            DuplicateFile(path: path, size: 1, freeableSize: 1, dateCreated: Date(timeIntervalSince1970: age), dateModified: nil,
                          hasHardLinks: links, identity: FileIdentity(device: 1, inode: 1))
        }
        func kept(_ files: [DuplicateFile]) -> String? {
            files.min { DuplicateFinder.keepOrder($0, $1, downloads: "/h/Downloads") }?.path
        }
        #expect(kept([file("/h/Downloads/a.zip", 1), file("/h/Documents/a.zip", 2)]) == "/h/Documents/a.zip")
        #expect(kept([file("/h/a - Kopie.txt", 1), file("/h/a.txt", 2)]) == "/h/a.txt")
        #expect(kept([file("/h/a (2).txt", 1), file("/h/a.txt", 2)]) == "/h/a.txt")
        #expect(kept([file("/h/b.txt", 2), file("/h/longer/a.txt", 1)]) == "/h/longer/a.txt")
        #expect(kept([file("/h/b.txt", 1), file("/h/a.txt", 2, links: true)]) == "/h/a.txt")
        #expect(DuplicateFinder.isCopyName("report copy 2.pdf"))
        #expect(!DuplicateFinder.isCopyName("Copyright.pdf"))
        #expect(!DuplicateFinder.isCopyName("copy.pdf"))
    }

    @Test func noticesFilesThatChangedAfterTheSearch() async throws {
        let directory = try TemporaryDirectory()
        for name in ["a", "b", "c"] { try directory.createFile(name, data: bytes(9)) }
        let files = try #require(try await search(directory.url).groups.first).files
        #expect(await DuplicateFinder().changedFiles(among: files).isEmpty)
        try directory.createFile("a", data: bytes(10))
        try FileManager.default.removeItem(at: directory.url("b"))
        let changed = await DuplicateFinder().changedFiles(among: files)
        #expect(Set(changed.map { ($0 as NSString).lastPathComponent }) == ["a", "b"])
    }

    @Test func aMissingFolderFails() async throws {
        let directory = try TemporaryDirectory()
        await #expect(throws: ExplorerError.self) { try await search(directory.url("missing")) }
    }
}
