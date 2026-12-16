import ExplorerCore
import ExplorerFileSystem
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerSearch
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// Background suspension of work (TABS-G12): cold searches stop, copies keep their speed, no
/// timer fires while every window is occluded, and File Provider queries wait for the tab.
@MainActor
@Suite("Background work acceptance", .timeLimit(.minutes(3)), .limitedConcurrency) struct BackgroundWorkAcceptanceTests {
    // MARK: TABS-G12

    @Test func aSearchThatStaysColdForTenMinutesStopsAndRunsAgainWhenShown() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let search = window.openTab(at: .search(SearchRequest(query: "report", scope: fixture.location("Documents"))), activate: true)
        try await eventuallyOnMain("the search runs") { fixture.fakes.search.openStreamCount == 1 }
        let hit = FileItem(url: URL(filePath: fixture.home + "/Documents/report.pdf"), kind: .file)
        fixture.fakes.search.send(.added([SearchHit(item: hit, sources: [.spotlight])]))
        try await eventuallyOnMain { search.contents.snapshot.count == 1 }

        // Shown: live updates run. Warm (another tab in front): the Spotlight updates pause.
        #expect(!fixture.fakes.spotlightControl.isPaused)
        window.openTab(at: fixture.location("Desktop"), activate: true)
        try await eventuallyOnMain { search.activityTier == .warm }
        #expect(fixture.fakes.spotlightControl.isPaused, "a warm search gets no updates")
        #expect(fixture.fakes.search.openStreamCount == 1, "a warm search is not stopped")

        // Cold: seven more recently used background tabs push it out of the view cache.
        for name in ["Downloads", "Pictures", "Music", "Movies", "Desktop", "Downloads", "Pictures"] {
            window.openTab(at: fixture.location(name), activate: true)
        }
        try await eventuallyOnMain("the search tab becomes cold") { search.activityTier == .cold }
        fixture.scheduler.advance(by: 599)
        await fixture.settle()
        #expect(fixture.fakes.search.openStreamCount == 1, "still running before 10 minutes")
        fixture.scheduler.advance(by: 2)
        try await eventuallyOnMain("stopped after 10 minutes cold") { fixture.fakes.search.openStreamCount == 0 }
        #expect(search.contents.snapshot.count == 1, "its results stay")

        // Shown again, it runs again.
        let started = fixture.fakes.search.startedRequests.count
        window.select(search)
        try await eventuallyOnMain("the search runs again") { fixture.fakes.search.startedRequests.count == started + 1 }
        #expect(fixture.fakes.search.openStreamCount == 1)
    }

    @Test func aCopyStartedBeforeEveryWindowIsMinimizedRunsAtFullSpeed() async throws {
        let fixture = try await ModelFixture.make()
        fixture.files(["movie.mov"], in: "Documents", size: 4_000_000_000)
        let window = try await fixture.openWindow(at: "Documents")
        let other = await fixture.app.openWindow(at: fixture.location("Downloads"))
        let id = try #require(await fixture.app.operations.submit(.copy(sources: [fixture.url("Documents/movie.mov")], destination: fixture.url("Downloads")),
                                                                   origin: OperationOrigin(windowID: window.id, tabID: window.activeTab?.id)))
        for minimized in [window, other] { minimized.setVisibility(visible: false, miniaturized: true) }
        fixture.scheduler.advance(by: TabActivityController.demotionDelay + 1)
        #expect(window.activeTab?.activityTier == .warm && other.activeTab?.activityTier == .warm)

        // Nothing pauses, throttles or defers the job because no window is visible.
        fixture.fakes.runner.report(id, completedItems: 0, totalItems: 1)
        fixture.scheduler.advance(by: 60)
        #expect(fixture.fakes.runner.controlCalls.isEmpty, "no pause or reprioritisation: \(fixture.fakes.runner.controlCalls)")
        #expect(fixture.app.operations.job(id)?.isWaitingForUser == false)
        fixture.fakes.runner.finish(id, outcome: OperationOutcome(affectedItems: [fixture.url("Downloads/movie.mov")]))
        let finished = await fixture.app.operations.completion(of: id)
        #expect(finished?.outcome?.wasCancelled == false)
    }

    @Test func noTimerFiresWithinAMinuteWhileEveryWindowIsOccluded() async throws {
        let fixture = try await ModelFixture.make()
        let share = FakeVolumeEvents.volume(name: "Projects", mountPoint: "/Volumes/Projects", kind: .network, fileSystemType: "smbfs",
                                            remountURL: URL(string: "smb://nas.local/Projects"), volumeClass: .network)
        try await fixture.setVolumes([share])
        fixture.fileSystem.setVolume(VolumeInfo(mountPoint: URL(filePath: "/Volumes/Projects", directoryHint: .isDirectory), name: "Projects",
                                                fileSystemType: "smbfs", isLocal: false, volumeClass: .network))
        fixture.fileSystem.addFile("/Volumes/Projects/Plans/site.pdf")
        fixture.fileSystem.addFile("/Volumes/Projects/Plans/Drawings/north.pdf")
        let plans = Location.folderLocation(URL(filePath: "/Volumes/Projects/Plans", directoryHint: .isDirectory))
        let network = await fixture.app.openWindow(at: plans)
        try await fixture.waitUntilLoaded(network.activeTab)
        let local = try await fixture.openWindow(at: "Documents")
        fixture.app.keyWindowID = network.id
        // The navigation pane shows the share with an expanded folder (polled like the list).
        let tree = network.navigationTree
        tree.activate()
        let drawings = DirectoryTreeKey.folder(URL(filePath: "/Volumes/Projects/Plans/Drawings", directoryHint: .isDirectory))
        tree.tree.expand(drawings)
        await tree.tree.waitUntilLoaded(drawings)
        await fixture.settle()

        // While the network window is visible its folder is polled.
        let visibleStart = fixture.scheduler.firedCount
        let listings = fixture.fileSystem.listedFolderPaths.count
        fixture.scheduler.advance(by: 11)
        await fixture.settle()
        #expect(fixture.scheduler.firedCount > visibleStart, "polling runs while the window is visible")
        #expect(fixture.fileSystem.listedFolderPaths.count > listings)

        // Every window occluded: after the demotion delay nothing is scheduled to fire.
        for window in [network, local] { window.setVisibility(visible: false, miniaturized: false) }
        fixture.scheduler.advance(by: TabActivityController.demotionDelay + 3)
        await fixture.settle()
        #expect(network.activeTab?.activityTier == .warm && local.activeTab?.activityTier == .warm)
        let occludedStart = fixture.scheduler.firedCount
        let occludedListings = fixture.fileSystem.listedFolderPaths.count
        fixture.scheduler.advance(by: 60)
        await fixture.settle()
        #expect(fixture.scheduler.firedCount == occludedStart, "no timer fires within 60 s")
        #expect(fixture.fileSystem.listedFolderPaths.count == occludedListings, "no network folder is listed")

        // Visible again, polling resumes.
        network.setVisibility(visible: true, miniaturized: false)
        fixture.scheduler.advance(by: 11)
        await fixture.settle()
        #expect(fixture.scheduler.firedCount > occludedStart)
    }

    @Test func fileProviderQueriesWaitUntilTheTabIsShown() async throws {
        let fixture = try await ModelFixture.make { fakes, root in
            let drive = root + "/Users/alex/Library/CloudStorage/OneDrive-Personal"
            fakes.fileSystem.addFolder(drive + "/Work")
            fakes.cloudRoots.set(roots: [Location.VolumeSnapshot.CloudRoot(path: drive, name: "OneDrive")], iCloudDrive: nil)
            fakes.cloud.setProvider("OneDrive", forFolder: drive)
            fakes.cloud.setSyncState(CloudItemState(availability: .syncing, isUploading: true), forFolder: drive + "/Work")
        }
        try await eventuallyOnMain("cloud roots load") { !fixture.app.cloudRoots.isEmpty }
        let window = try await fixture.openWindow(at: "Documents")
        let cloud = window.openTab(at: fixture.location("Library/CloudStorage/OneDrive-Personal/Work"), activate: true)
        try await fixture.waitUntilLoaded(cloud)
        try await eventuallyOnMain("the shown tab reads its sync state") { cloud.folderSyncState != nil }
        let reads = fixture.fakes.cloud.syncStateReads

        // In the background, changes in the folder query nothing.
        window.select(try #require(window.tabs.first))
        try await eventuallyOnMain { cloud.activityTier != .foreground }
        cloud.refreshFolderSyncState()
        fixture.scheduler.advance(by: 5)
        await fixture.settle()
        #expect(fixture.fakes.cloud.syncStateReads == reads, "no File Provider query for a background tab")

        // Shown again, it reads the state once.
        window.select(cloud)
        try await eventuallyOnMain("the shown tab reads again") { fixture.fakes.cloud.syncStateReads == reads + 1 }
    }
}

/// Catch-up of tabs that become visible (TABS-G13): the time budgets of §4.9 and the view state
/// through the catch-up; each test runs alone among the gated tests.
@MainActor
@Suite("Catch-up time budgets", .timeLimit(.minutes(3)), .exclusive) struct CatchUpBudgetTests {
    /// A folder of `count` files, shown in a tab with a selection, a focused item and a scroll
    /// anchor, then sent to the background.
    private func prepare(count: Int) async throws -> (ModelFixture, WindowModel, TabModel, RecordingBrowserViewController) {
        let fixture = try await ModelFixture.make()
        let folder = fixture.home + "/Documents/Big"
        fixture.fileSystem.addFolder(folder)
        for index in 0..<count { fixture.fileSystem.addFile(folder + "/file \(index).dat", size: 10) }
        let window = try await fixture.openWindow(at: "Documents/Big")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain(timeout: .seconds(30), "the folder is listed") { tab.contents.snapshot.count == count }
        let browser = RecordingBrowserViewController()
        tab.browserView = browser
        tab.selection.select(fixture.id("Documents/Big/file 10.dat"))
        tab.selection.toggle(fixture.id("Documents/Big/file 12.dat"))
        browser.scrollAnchor = NavigationHistory.ScrollAnchor(itemID: fixture.id("Documents/Big/file 9.dat"), offset: 4)
        window.openTab(at: fixture.location("Downloads"), activate: true)
        try await eventuallyOnMain { tab.activityTier == .warm }
        return (fixture, window, tab, browser)
    }

    /// Changes while the tab is in the background: 40 new files, 20 deleted (one of them
    /// selected) and 10 renamed.
    private func changeFolder(_ fixture: ModelFixture) {
        let folder = fixture.home + "/Documents/Big"
        var added: [URL] = []
        var removed: [URL] = []
        for index in 0..<40 { added.append(fixture.fileSystem.addFile(folder + "/new \(index).dat").url) }
        for index in [12] + Array(100..<119) {
            fixture.fileSystem.remove(folder + "/file \(index).dat")
            removed.append(URL(filePath: folder + "/file \(index).dat"))
        }
        for index in 200..<210 {
            fixture.fileSystem.move(folder + "/file \(index).dat", to: folder + "/renamed \(index).dat")
            removed.append(URL(filePath: folder + "/file \(index).dat"))
            added.append(URL(filePath: folder + "/renamed \(index).dat"))
        }
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: added, removed: removed), in: folder)
    }

    private func freshNames(_ fixture: ModelFixture) -> Set<String> {
        Set(fixture.fileSystem.children(of: fixture.home + "/Documents/Big").map(\.name))
    }

    /// Whether the tab lists exactly `expected` (the count first: building a set of 100 000 names
    /// on every poll would keep the main actor busy).
    private func lists(_ tab: TabModel, _ expected: Set<String>) -> Bool {
        let snapshot = tab.contents.snapshot
        guard snapshot.count == expected.count, !tab.contents.isArranging else { return false }
        return Set(snapshot.items.map(\.name)) == expected
    }

    // MARK: TABS-G13

    @Test func tenThousandItemsAreConsistentWithin250MillisecondsAndKeepTheView() async throws {
        let (fixture, window, tab, browser) = try await prepare(count: 10_000)
        changeFolder(fixture)
        await fixture.settle()
        #expect(tab.contents.snapshot.row(of: fixture.id("Documents/Big/new 0.dat")) == nil, "a warm tab records changes only")
        fixture.fakes.announcements.reset()
        let restores = browser.restoredStates.count
        var catchUps: [ContentsChange] = []
        let token = tab.contents.addObserver { change in catchUps.append(change) }
        defer { token.cancel() }

        let expected = freshNames(fixture)
        let clock = ContinuousClock()
        let start = clock.now
        window.select(tab)
        try await eventuallyOnMain(interval: .milliseconds(1), "the list equals a fresh enumeration") { lists(tab, expected) }
        let elapsed = clock.now - start
        #expect(elapsed <= TestBudget.scaled(.milliseconds(250)), "consistent after \(elapsed)")

        // Selection (without the deleted item), focus and scroll anchor survive; the catch-up is
        // neither animated nor announced.
        #expect(tab.selection.selectedIDs == [fixture.id("Documents/Big/file 10.dat")])
        #expect(tab.selection.focusedID != nil)
        #expect(tab.captureViewState().scrollAnchor == NavigationHistory.ScrollAnchor(itemID: fixture.id("Documents/Big/file 9.dat"), offset: 4))
        #expect(browser.restoredStates.count == restores, "the view is not scrolled")
        #expect(!catchUps.isEmpty && catchUps.allSatisfy(\.isCatchUp), "\(catchUps.map(\.cause))")
        fixture.scheduler.advance(by: 3)
        await fixture.settle()
        #expect(fixture.fakes.announcements.texts.isEmpty, "\(fixture.fakes.announcements.texts)")
    }

    @Test func hundredThousandItemsAreConsistentWithinTwoSeconds() async throws {
        let (fixture, window, tab, _) = try await prepare(count: 100_000)
        // Cold: the watcher stopped; activation re-enumerates.
        for name in ["Desktop", "Pictures", "Music", "Movies", "Desktop", "Pictures", "Music"] {
            window.openTab(at: fixture.location(name), activate: true)
        }
        try await eventuallyOnMain("the tab becomes cold") { tab.activityTier == .cold }
        changeFolder(fixture)
        let expected = freshNames(fixture)
        let clock = ContinuousClock()
        let start = clock.now
        window.select(tab)
        try await eventuallyOnMain(timeout: .seconds(30), interval: .milliseconds(2), "the list equals a fresh enumeration") { lists(tab, expected) }
        let elapsed = clock.now - start
        #expect(elapsed <= TestBudget.scaled(.seconds(2)), "consistent after \(elapsed)")
        #expect(tab.selection.selectedIDs == [fixture.id("Documents/Big/file 10.dat")])
    }
}
