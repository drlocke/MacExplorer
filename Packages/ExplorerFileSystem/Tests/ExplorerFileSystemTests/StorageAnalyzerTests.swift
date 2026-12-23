import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerFileSystem

/// StorageAnalyzer and StorageTree: DEV-206 (analysis) and DEV-207 (largest files).
@Suite(.timeLimit(.minutes(2)))
struct StorageAnalyzerTests {
    private func analyze(_ url: URL) async -> StorageTree {
        let run = StorageAnalyzer().analyze(url)
        for await _ in run.progress {}
        return run.tree
    }

    private func root(_ directory: TemporaryDirectory) -> String { Location.normalizedPath(directory.url.path(percentEncoded: false)) }

    @Test func totalsMatchTheFolderSizeWalkerAndFoldersAddUp() async throws {
        let directory = try TemporaryDirectory()
        for folder in 0..<12 {
            for file in 0..<20 { try directory.createFile("F\(folder)/Sub/file\(file).bin", size: 5_000 * (folder + 1)) }
        }
        try directory.createFile("Tool.app/Contents/MacOS/tool", size: 90_000)
        try directory.createFile("Tool.app/Contents/Info.plist", size: 100)
        let tree = await analyze(directory.url)
        let expected = try await FolderSizeCalculator().size(of: directory.url)
        let summary = try #require(tree.summary())
        #expect(summary.allocatedSize == expected.allocatedSize)
        #expect(summary.fileCount == expected.fileCount)
        let sizes = tree.folderSizes(in: root(directory))
        #expect(sizes.count == 13)
        #expect(sizes.values.reduce(0, +) == summary.allocatedSize)
        #expect(tree.summary(of: root(directory) + "/F3/Sub")?.fileCount == 20)
    }

    @Test func hardLinksCountOnceAndCloneBytesAreReported() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("a/data.bin", data: Data(repeating: 7, count: 400_000))
        try directory.createFolder("b")
        #expect(link(directory.url("a/data.bin").path, directory.url("b/hard.bin").path) == 0)
        try directory.createFile("c/original.bin", data: Data(repeating: 9, count: 400_000))
        #expect(clonefile(directory.url("c/original.bin").path, directory.url("c/clone.bin").path, 0) == 0)
        let tree = await analyze(directory.url)
        let summary = try #require(tree.summary())
        #expect(summary.fileCount == 3)
        #expect(summary.allocatedSize >= 1_200_000 && summary.allocatedSize < 1_600_000)
        #expect(summary.sharedSize >= 800_000)
    }

    @Test func unreadableFoldersAreListed() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("closed/b.bin", size: 10)
        try directory.createFile("open/a.bin", size: 10)
        TestFiles.chmod(directory.url("closed"), 0o000)
        defer { TestFiles.chmod(directory.url("closed"), 0o755) }
        let summary = try #require(await analyze(directory.url).summary())
        #expect(summary.unreadablePaths == [root(directory) + "/closed"])
        #expect(summary.unreadableFolderCount == 1)
    }

    @Test func largestFilesComeFromEverySubfolder() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("a/b/c/huge.bin", data: Data(count: 3_000_000))
        try directory.createFile("a/large.bin", data: Data(count: 2_000_000))
        try directory.createFile("small.txt", contents: "x")
        try directory.createFile("Tool.app/Contents/tool", data: Data(count: 2_500_000))
        let tree = await analyze(directory.url)
        #expect(tree.largestFiles().map(\.name) == ["huge.bin", "Tool.app", "large.bin", "small.txt"])
        #expect(tree.largestFiles(limit: 1).first?.path == root(directory) + "/a/b/c/huge.bin")
        #expect(tree.largestFiles(in: root(directory) + "/a").count == 2)
    }

    @Test func chartIsSortedLimitedInDepthAndCombinesSmallItems() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("big/one/two/three/four/deep.bin", data: Data(count: 4_000_000))
        try directory.createFile("medium/file.bin", data: Data(count: 2_000_000))
        for index in 0..<40 { try directory.createFile("tiny\(index)/x", data: Data(count: 4_000)) }
        let chart = try #require(await analyze(directory.url).chart(depth: 3, minimumShare: 0.01))
        #expect(chart.children.map(\.entry.name) == ["big", "medium", ""])
        #expect(chart.children.last?.entry.kind == .rest)
        #expect(chart.children.reduce(0) { $0 + $1.entry.allocatedSize } == chart.entry.allocatedSize)
        #expect(chart.children[0].children[0].children[0].children.isEmpty)
    }

    @Test func refreshFollowsDeletedAndRestoredItems() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("keep/a.bin", data: Data(count: 500_000))
        try directory.createFile("gone/sub/b.bin", data: Data(count: 1_500_000))
        try directory.createFile("Tool.app/tool", data: Data(count: 300_000))
        let tree = await analyze(directory.url)
        let before = try #require(tree.summary())
        let away = try TemporaryDirectory()
        try FileManager.default.moveItem(at: directory.url("gone"), to: away.url("gone"))
        await StorageAnalyzer().refresh(directory.url, in: tree)
        #expect(tree.folderSizes(in: root(directory)).keys.sorted() == ["Tool.app", "keep"])
        #expect(tree.largestFiles().map(\.name) == ["a.bin", "Tool.app"])
        #expect(try #require(tree.summary()).allocatedSize < before.allocatedSize)
        try FileManager.default.moveItem(at: away.url("gone"), to: directory.url("gone"))
        await StorageAnalyzer().refresh(directory.url, in: tree)
        #expect(tree.summary() == before)
        // Inside a package, and inside a folder the tree does not know yet.
        try directory.createFile("Tool.app/more", data: Data(count: 300_000))
        await StorageAnalyzer().refresh(directory.url("Tool.app"), in: tree)
        #expect(try #require(tree.summary()).allocatedSize > before.allocatedSize)
        #expect(tree.summary()?.fileCount == before.fileCount)
    }

    @Test func cancellingEndsTheAnalysis() async throws {
        let directory = try TemporaryDirectory()
        for index in 0..<300 { try directory.createFile("f\(index)/x", size: 10) }
        let analyzer = StorageAnalyzer(reportInterval: .zero)
        let run = analyzer.analyze(directory.url)
        for await _ in run.progress { break }
        // A new analysis gets the queues again.
        let second = analyzer.analyze(directory.url)
        for await _ in second.progress {}
        #expect(second.tree.summary()?.fileCount == 300)
    }
}
