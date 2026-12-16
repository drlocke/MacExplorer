import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerFileSystem
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerChromeUI

/// Records the status bar's sync-issue scans and holds the first one until it is released.
nonisolated final class SyncIssueScanRecorder: Sendable {
    private struct State {
        var calls = 0
        var running = 0
        var maximumRunning = 0
        var onMainThread = 0
        var holdsNext = true
    }

    private let state = Mutex(State())
    private let release = DispatchSemaphore(value: 0)

    /// Scans like the status bar's own scanner; the first call waits (at most 10 s) for
    /// ``releaseFirst()``.
    func scan(_ snapshot: ContentsSnapshot) -> [ItemID] {
        let holds = state.withLock { state -> Bool in
            state.calls += 1
            state.running += 1
            state.maximumRunning = max(state.maximumRunning, state.running)
            if Thread.isMainThread { state.onMainThread += 1 }
            let holds = state.holdsNext
            state.holdsNext = false
            return holds
        }
        if holds { _ = release.wait(timeout: .now() + 10) }
        let ids = StatusBarView.syncIssueIDs(in: snapshot)
        state.withLock { $0.running -= 1 }
        return ids
    }

    /// Lets the held scan finish.
    func releaseFirst() { release.signal() }

    /// The number of scans started.
    var calls: Int { state.withLock { $0.calls } }
    /// The most scans that ran at the same time.
    var maximumRunning: Int { state.withLock { $0.maximumRunning } }
    /// The scans that ran on the main thread.
    var onMainThread: Int { state.withLock { $0.onMainThread } }
}

/// The status bar's sync-issue count over large listings (SRCH-020, DEV-068): a snapshot of
/// more than 2,000 rows is scanned off the main thread, one scan at a time, the previous count
/// stays meanwhile, and a provider error that arrives with loaded details (rows replaced in
/// place, same arrangement) is counted.
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct SyncIssueScanTests {
    private func cloudFolder(_ fixture: ChromeFixture, count: Int, errors: Set<Int>) -> Location {
        let location = fixture.location("Cloud")
        fixture.folders(["Cloud"])
        let items = (0..<count).map { index in
            var item = FileItem(url: fixture.url("Cloud/file \(index).txt"), kind: .file)
            item.cloudStatus = errors.contains(index) ? .error(message: "Upload failed") : .downloaded
            return item
        }
        fixture.serve(location, items: items)
        return location
    }

    @Test func eachShownItemCountsOnceInViewOrder() {
        var first = FileItem(url: URL(filePath: "/Cloud/a.txt"), kind: .file)
        first.cloudStatus = .error(message: "Upload failed")
        var second = FileItem(url: URL(filePath: "/Cloud/b.txt"), kind: .file)
        second.cloudStatus = .downloaded
        var third = FileItem(url: URL(filePath: "/Cloud/c.txt"), kind: .file)
        third.cloudStatus = .error(message: "Download failed")
        var hidden = FileItem(url: URL(filePath: "/Cloud/d.txt"), kind: .file)
        hidden.cloudStatus = .error(message: "Not shown")
        // c, a, b, a: an item listed in two groups appears twice; d is not shown.
        let snapshot = ContentsSnapshot(table: ItemTable([first, second, third, hidden]), order: [2, 0, 1, 0], groups: [], counts: ContentCounts(),
                                        generation: 1)
        #expect(StatusBarView.syncIssueIDs(in: snapshot) == [third.id, first.id])
        #expect(StatusBarView.syncIssueIDs(in: .empty).isEmpty)
    }

    @Test func aLargeListingIsScannedOffTheMainThreadOneScanAtATime() async throws {
        let fixture = try await ChromeFixture.make()
        let count = StatusBarView.synchronousSyncIssueLimit + 1_000
        let location = cloudFolder(fixture, count: count, errors: [7, 1_500, count - 1])
        let window = try await fixture.openWindow(at: location)
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("the items are shown") { tab.contents.snapshot.count == count && !tab.contents.isArranging }

        // The bar's first update starts a scan instead of walking the rows on the main thread.
        let status = StatusBarView(windowModel: window, dependencies: fixture.dependencies)
        #expect(status.isScanningSyncIssues)
        #expect(status.syncIssuesButton.isHidden, "nothing is counted before the scan ends")
        fixture.host(status, size: NSSize(width: 1_000, height: StatusBarView.height))
        try await eventuallyOnMain("the scan's result arrives") { !status.syncIssuesButton.isHidden }
        #expect(!status.isScanningSyncIssues)
        LocalizationOverride.withLanguage("en") { status.update() }
        #expect(status.syncIssuesButton.title == "3 sync issues")

        // A new arrangement is scanned off the main thread; another one while that scan runs
        // starts no second scan, and the previous count stays meanwhile.
        let recorder = SyncIssueScanRecorder()
        status.syncIssueScanner = recorder.scan
        let generation = tab.contents.snapshot.generation
        tab.contents.settings.keepsFoldersOnTop.toggle()
        try await eventuallyOnMain("the new arrangement is scanned") { recorder.calls == 1 }
        let scanned = tab.contents.snapshot.generation
        #expect(scanned != generation)
        tab.contents.settings.keepsFoldersOnTop.toggle()
        try await eventuallyOnMain("the rows are arranged again") { tab.contents.snapshot.generation != scanned && !tab.contents.isArranging }
        LocalizationOverride.withLanguage("en") { status.update() }
        #expect(recorder.calls == 1, "one scan at a time")
        #expect(status.isScanningSyncIssues)
        #expect(!status.syncIssuesButton.isHidden)
        #expect(status.syncIssuesButton.title == "3 sync issues", "the tab's previous count stays while its rows are scanned")

        // When the held scan ends, the rows shown now are scanned next.
        recorder.releaseFirst()
        try await eventuallyOnMain("the newest rows are scanned") { recorder.calls == 2 && !status.isScanningSyncIssues }
        #expect(recorder.maximumRunning == 1)
        #expect(recorder.onMainThread == 0, "no scan ran on the main thread")
        LocalizationOverride.withLanguage("en") { status.update() }
        #expect(recorder.calls == 2, "the current rows have their result")
        #expect(status.syncIssuesButton.title == "3 sync issues")
        status.selectSyncIssueItems()
        #expect(Set(tab.selection.selectedItems.map(\.name)) == ["file 7.txt", "file 1500.txt", "file \(count - 1).txt"])
    }

    @Test func aSmallFolderIsCountedWithItsItems() async throws {
        let fixture = try await ChromeFixture.make()
        let location = cloudFolder(fixture, count: 20, errors: [3])
        let window = try await fixture.openWindow(at: location)
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("the items are shown") { tab.contents.snapshot.count == 20 }
        let status = LocalizationOverride.withLanguage("en") { StatusBarView(windowModel: window, dependencies: fixture.dependencies) }
        #expect(!status.isScanningSyncIssues, "up to \(StatusBarView.synchronousSyncIssueLimit) rows are counted at once")
        #expect(!status.syncIssuesButton.isHidden)
        #expect(status.syncIssuesButton.title == "1 sync issue")
    }

    @Test func anErrorThatArrivesWithLoadedDetailsIsCounted() async throws {
        let fixture = try await ChromeFixture.make()
        let location = cloudFolder(fixture, count: 2, errors: [])
        let window = try await fixture.openWindow(at: location)
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("the items are shown") { tab.contents.snapshot.count == 2 }
        let status = StatusBarView(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(status, size: NSSize(width: 1_000, height: StatusBarView.height))
        #expect(status.syncIssuesButton.isHidden)

        // The provider reports an upload error for "file 1.txt" through the item details.
        let failed = try #require(tab.contents.snapshot.items.first { $0.name == "file 1.txt" })
        let generation = tab.contents.snapshot.generation
        var details = ItemDetails()
        details.cloudStatus = .error(message: "Upload failed")
        try #require(tab.directory).applyDetails([failed.id: details])
        try await eventuallyOnMain("the provider's error is counted") { !status.syncIssuesButton.isHidden }
        #expect(tab.contents.snapshot.generation == generation, "the details replaced the rows in place")
        LocalizationOverride.withLanguage("de") { status.update() }
        #expect(status.syncIssuesButton.title == "1 Synchronisierungsproblem")
        status.selectSyncIssueItems()
        #expect(tab.selection.selectedItems.map(\.name) == ["file 1.txt"])
    }
}
