import ExplorerCore
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// Acceptance criteria of the views area (CHECK §3) that the model owns.
@MainActor
@Suite("Views acceptance", .timeLimit(.minutes(3)), .limitedConcurrency) struct ViewsAcceptanceTests {
    private final class TreeHarness {
        let fileSystem = FakeFileSystem()
        let watcher = FakeFolderWatcher()
        let scheduler = ManualScheduler()
        lazy var tree = DirectoryTree(lister: fileSystem, watcher: watcher, subfolders: FakeSubfolderProbe(fileSystem: fileSystem), archives: nil,
                                      scheduler: scheduler, options: DirectoryTreeOptions(foldersOnly: false), usesPolling: { _ in false })

        init() {
            fileSystem.addFolder("/data")
        }
    }

    // MARK: VIEWS-G232

    @Test func aRecursiveExpansionStopsAtTenThousandRowsAndContinuesOnTheNextPress() async throws {
        await Task.yield()
        let harness = TreeHarness()
        // 200 folders with 100 subfolders each: 20,200 descendants.
        for folder in 0..<200 {
            harness.fileSystem.addFolder("/data/F\(folder)")
            for child in 0..<100 { harness.fileSystem.addFolder("/data/F\(folder)/C\(child)") }
        }
        let root = DirectoryTreeKey.folder(URL(filePath: "/data"))
        let first = await harness.tree.expandRecursively(from: root)
        #expect(first.reachedLimit)
        #expect(first.rowCount == 10_000)
        #expect(LocalizationOverride.withLanguage("en") { first.limitMessage } == "Expanded 10,000 items. Press ⌥→ again to continue.")
        #expect(LocalizationOverride.withLanguage("de") { first.limitMessage } == "10.000 Objekte erweitert. Drücke ⌥→ erneut, um fortzufahren.")
        let expandedFirst = Set(first.expanded)
        #expect(!harness.tree.isExpanded(.folder(URL(filePath: "/data/F199"))))

        // ⌥→ again: the rows shown already do not count, the expansion goes on from where it stopped.
        let second = await harness.tree.expandRecursively(from: root)
        #expect(!second.expanded.isEmpty)
        #expect(Set(second.expanded).isDisjoint(with: expandedFirst))
        #expect(second.rowCount >= 10_000 || !second.reachedLimit)
        #expect(harness.tree.isExpanded(.folder(URL(filePath: "/data/F150"))))
        harness.tree.tearDown()
    }
}

/// Time budgets of the views area; each test runs alone among the gated tests.
@MainActor
@Suite("Views time budgets", .timeLimit(.minutes(3)), .exclusive) struct ViewsBudgetTests {
    private final class TreeHarness {
        let fileSystem = FakeFileSystem()
        let watcher = FakeFolderWatcher()
        let scheduler = ManualScheduler()
        lazy var tree = DirectoryTree(lister: fileSystem, watcher: watcher, subfolders: FakeSubfolderProbe(fileSystem: fileSystem), archives: nil,
                                      scheduler: scheduler, options: DirectoryTreeOptions(foldersOnly: false), usesPolling: { _ in false })

        init() {
            fileSystem.addFolder("/data")
        }
    }

    // MARK: VIEWS-G232

    @Test func escapeStopsARunningRecursiveExpansionWithinOneHundredMilliseconds() async throws {
        let fixture = try await ModelFixture.make()
        let docs = fixture.home + "/Documents"
        fixture.fileSystem.addFolder(docs + "/Alpha/Slow")
        fixture.fileSystem.addFolder(docs + "/Alpha/Slow/Deeper")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let expansion = tab.inlineExpansion
        // The listing of Slow hangs for the whole test (a slow disk).
        let gate = fixture.fileSystem.holdListing(of: docs + "/Alpha/Slow")
        defer { gate.open() }
        let alpha = fixture.id("Documents/Alpha")
        let running = Task { await expansion.expandRecursively([alpha]) }
        try await eventuallyOnMain("Slow is being listed") { fixture.fileSystem.listedFolderPaths.contains(docs + "/Alpha/Slow") }
        let clock = ContinuousClock()
        let stopped = clock.now
        tab.stop()
        let result = await running.value
        let elapsed = clock.now - stopped
        #expect(result?.wasCancelled == true)
        #expect(elapsed < TestBudget.scaled(.milliseconds(100)), "stopped after \(elapsed)")
        #expect(!tab.expandedFolders.contains(fixture.id("Documents/Alpha/Slow/Deeper")))
    }

    // MARK: VIEWS-G233

    @Test func aLocalThousandItemChildFolderShowsItsFirstRowsWithinFiftyMilliseconds() async throws {
        await Task.yield()
        let harness = TreeHarness()
        harness.fileSystem.addFolder("/data/Big")
        for index in 0..<1_000 { harness.fileSystem.addFile("/data/Big/file\(index).txt") }
        let key = DirectoryTreeKey.folder(URL(filePath: "/data/Big"))
        let clock = ContinuousClock()
        let start = clock.now
        harness.tree.expand(key)
        try await eventuallyOnMain(interval: .milliseconds(1), "the first rows") { !harness.tree.children(of: key).isEmpty }
        let elapsed = clock.now - start
        #expect(elapsed < TestBudget.scaled(.milliseconds(50)), "first rows after \(elapsed)")
        try await eventuallyOnMain { harness.tree.children(of: key).count == 1_000 }
        harness.tree.tearDown()
    }
}

/// The model's signposts (VIEWS-G285); runs alone among the gated tests, because the recorder
/// is shared by the process.
@MainActor
@Suite("Views signposts", .timeLimit(.minutes(3)), .exclusive) struct ViewsSignpostTests {
    @Test func navigationTabsEnumerationExpansionJobsAndDiscardsAreSignposted() async throws {
        let recorder = ModelSignposts.recorder
        let fixture = try await ModelFixture.make { _, root in
            for name in NavigationTreeModelTests.standardFolders {
                try? FileManager.default.createDirectory(atPath: root + "/Users/alex/" + name, withIntermediateDirectories: true)
            }
        }
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Sub")
        recorder.reset()
        recorder.isRecording = true
        defer { recorder.isRecording = false }

        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("the navigation completes") { recorder.entries.contains { $0.hasPrefix("end Navigate complete") } }
        let tabOpened = window.openTab(at: fixture.location("Downloads"), activate: true)
        try await fixture.waitUntilLoaded(tabOpened)
        let tree = window.navigationTree
        tree.activate()
        await tree.waitUntilReady()
        if let documents = tree.rootNodes.first(where: { $0.kind == .pin && $0.title == "Documents" }) { await tree.expandAndWait(documents.id) }
        let job = try #require(await fixture.app.operations.submit(.copy(sources: [fixture.url("Documents/a.txt")], destination: fixture.url("Downloads"))))
        fixture.app.operations.cancel(job)
        _ = fixture.app.directoryModels.discardBackgroundModels()
        tab.directory?.discard()

        let entries = recorder.entries
        func has(_ prefix: String) -> Bool { entries.contains { $0.hasPrefix(prefix) } }
        #expect(has("begin WindowOpen") && has("end WindowOpen"))
        #expect(has("begin Navigate first rows") && has("end Navigate first rows"))
        #expect(has("end Navigate complete"))
        #expect(has("begin Enumerate load") && has("end Enumerate load"))
        #expect(has("begin SnapshotApply") && has("end SnapshotApply"))
        #expect(has("begin TabOpen new") && has("end TabOpen new"))
        #expect(has("begin ExpandFolder") && has("end ExpandFolder"))
        #expect(has("event JobCancelled"))
        #expect(has("event TabModelDiscarded"))
        // Every interval that began also ended.
        let begun = entries.filter { $0.hasPrefix("begin ") }.count
        let ended = entries.filter { $0.hasPrefix("end ") }.count
        #expect(ended <= begun)
    }
}
