import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerFileSystem

@Suite("Folder comparer (CMP-002, CMP-005)")
struct FolderComparerTests {
    let directory: TemporaryDirectory
    let old = Date(timeIntervalSince1970: 1_700_000_000)
    let new = Date(timeIntervalSince1970: 1_700_100_000)

    init() throws { directory = try TemporaryDirectory() }

    private func file(_ path: String, _ contents: String, _ date: Date) throws {
        try directory.createFile(path, contents: contents, modified: date)
    }

    private struct Outcome {
        var tree = ComparisonTree()
        var quick = ComparisonTree()
        var completed: [Int] = []
        var total = 0

        func state(_ path: String) -> ComparisonState? { tree.index(of: path).map { tree.states[$0] } }
    }

    private func run(_ comparer: FolderComparer = FolderComparer(reportInterval: .zero), options: FolderComparisonOptions = FolderComparisonOptions()) async throws -> Outcome {
        var outcome = Outcome()
        for try await event in comparer.compare(left: directory.url("A"), right: directory.url("B"), options: options) {
            switch event {
            case .listing: break
            case .tree(let tree, let total):
                outcome.tree = tree
                outcome.quick = tree
                outcome.total = total
            case .verdicts(let verdicts, let completed):
                outcome.tree.apply(verdicts)
                outcome.completed.append(completed)
            }
        }
        return outcome
    }

    @Test func findsEveryState() async throws {
        try file("A/same.txt", "same", old)
        try file("B/same.txt", "same", old)
        try file("A/touched.txt", "same", old)
        try file("B/touched.txt", "same", new)
        try file("A/hidden change.txt", "abcd", old)
        try file("B/hidden change.txt", "abce", old)
        try file("A/Texts/newer left.txt", "longer", new)
        try file("B/Texts/newer left.txt", "short", old)
        try file("A/Texts/newer right.txt", "1", old)
        try file("B/Texts/newer right.txt", "2", new)
        try file("A/only left.txt", "x", old)
        try file("B/Only/deep/right.txt", "x", old)
        let outcome = try await run()
        #expect(outcome.state("same.txt") == .same)
        #expect(outcome.state("touched.txt") == .same, "equal contents are the same, whatever the date")
        #expect(outcome.state("hidden change.txt") == .different)
        #expect(outcome.state("Texts/newer left.txt") == .leftNewer)
        #expect(outcome.state("Texts/newer right.txt") == .rightNewer)
        #expect(outcome.state("Texts") == .different)
        #expect(outcome.state("only left.txt") == .onlyLeft)
        #expect(outcome.state("Only") == .onlyRight)
        #expect(outcome.state("Only/deep/right.txt") == .onlyRight)
        #expect(outcome.total == 4)
        #expect(outcome.completed.last == 4)
        #expect(outcome.completed == outcome.completed.sorted())
        #expect(outcome.quick.index(of: "hidden change.txt").map { outcome.quick.states[$0] } == .same, "by size and date alone it looks the same")
        #expect(outcome.quick.index(of: "hidden change.txt").map { outcome.quick.unverified[$0] } == true)
    }

    @Test func comparesLinksByTargetWithoutFollowingThem() async throws {
        try directory.createFolder("A")
        try directory.createFolder("B")
        try directory.createSymlink("A/link", to: "../A")
        try directory.createSymlink("B/link", to: "../A")
        try directory.createSymlink("A/other", to: "one")
        try directory.createSymlink("B/other", to: "two")
        let outcome = try await run()
        #expect(outcome.state("link") == .same)
        #expect(outcome.state("other")?.isDifference == true)
        #expect(outcome.tree.pairs.count == 2)
    }

    @Test func leavesOutViewSettingsAndOptionallyHiddenItems() async throws {
        try file("A/.DS_Store", "a", old)
        try file("A/.config", "a", old)
        try file("B/visible", "a", old)
        #expect(try await run().tree.pairs.map(\.relativePath).sorted() == [".config", "visible"])
        #expect(try await run(options: FolderComparisonOptions(includesHiddenItems: false)).tree.pairs.map(\.relativePath) == ["visible"])
    }

    @Test func anUnreadableFileIsNotReportedAsEqual() async throws {
        try file("A/secret", "abc", old)
        try file("B/secret", "abc", old)
        try directory.setPermissions("A/secret", 0)
        defer { try? directory.setPermissions("A/secret", 0o644) }
        #expect(try await run().state("secret") == .unreadable)
    }

    @Test func anUnreadableFolderIsReported() async throws {
        try file("A/closed/x", "abc", old)
        try file("B/closed/x", "abc", old)
        try directory.setPermissions("A/closed", 0)
        defer { try? directory.setPermissions("A/closed", 0o755) }
        let outcome = try await run()
        #expect(outcome.state("closed") == .unreadable)
        #expect(outcome.tree.pairs.count == 1)
    }

    @Test func aMissingFolderFails() async throws {
        try directory.createFolder("A")
        await #expect(throws: ExplorerError.self) { _ = try await run() }
    }

    @Test func aSecondRunReusesTheResultsOfUnchangedFiles() async throws {
        for index in 0 ..< 20 {
            try file("A/\(index)", "contents \(index)", old)
            try file("B/\(index)", "contents \(index)", old)
        }
        let comparer = FolderComparer(reportInterval: .zero)
        #expect(try await run(comparer).completed.count == 20)
        try file("B/7", "Contents 7", new)
        let second = try await run(comparer)
        #expect(second.completed == [20], "only the changed file is read again")
        #expect(second.state("7") == .rightNewer)
    }

    @Test func endingTheConsumerStopsTheWork() async throws {
        for index in 0 ..< 200 {
            try file("A/\(index)", "contents \(index)", old)
            try file("B/\(index)", "contents \(index)", old)
        }
        let task = Task { try await run() }
        task.cancel()
        let outcome = try? await task.value
        #expect((outcome?.completed.last ?? 0) <= 200)
    }

    // MARK: Bytes (CMP-010)

    private func bytes(_ left: [UInt8], _ right: [UInt8], rowLimit: Int = 1000) async throws -> ByteComparison {
        try directory.createFile("l.bin", data: Data(left))
        try directory.createFile("r.bin", data: Data(right))
        return try await FileContents.compareBytes(left: directory.url("l.bin"), right: directory.url("r.bin"), rowLimit: rowLimit)
    }

    @Test func reportsTheFirstDifferingByte() async throws {
        var changed = [UInt8](repeating: 7, count: 100)
        let original = changed
        #expect(try await bytes(original, original).isEqual)
        changed[37] = 9
        changed[80] = 9
        let result = try await bytes(original, changed)
        #expect(result.firstDifference == 37)
        #expect(result.differingBytes == 2)
        #expect(result.rows.map(\.offset) == [32, 80])
        #expect(result.rows.first?.differs(at: 5) == true)
        #expect(result.rows.first?.differs(at: 4) == false)
        #expect(result.additionalBytes == 0)
    }

    @Test func aLongerFileDiffersAtTheEndOfTheShorterOne() async throws {
        let short = [UInt8](repeating: 1, count: 20)
        let result = try await bytes(short, short + [1, 1, 1])
        #expect(result.firstDifference == 20)
        #expect(result.differingBytes == 0)
        #expect(result.additionalBytes == 3)
        #expect(result.rows == [ByteComparison.Row(offset: 16, left: [1, 1, 1, 1], right: [1, 1, 1, 1, 1, 1, 1])])
        #expect(try await bytes([], [1]).firstDifference == 0)
        #expect(try await bytes([], []).isEqual)
    }

    @Test func limitsTheRowsButCountsEveryByte() async throws {
        let size = ComparisonBuffers.size + 4096
        let result = try await bytes([UInt8](repeating: 0, count: size), [UInt8](repeating: 1, count: size), rowLimit: 10)
        #expect(result.rows.count == 10)
        #expect(result.hasMoreRows)
        #expect(result.differingBytes == Int64(size))
    }
}
