import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerStores

/// `SessionStore` (TAB-070, TAB-072, TAB-080, TABS-G3, MAC-G071, MAC-G077).
@Suite(.timeLimit(.minutes(3)))
struct SessionStoreTests {
    typealias Rect = WindowPlacer.Rect

    static let laptop = WindowPlacer.ScreenSnapshot(uuid: "LAPTOP-UUID", name: "Built-in Retina Display", frame: Rect(x: 0, y: 0, width: 1512, height: 982), visibleFrame: Rect(x: 0, y: 0, width: 1512, height: 944), isPrimary: true)
    static let studio = WindowPlacer.ScreenSnapshot(uuid: "STUDIO-UUID", name: "Studio Display", frame: Rect(x: 1512, y: 0, width: 2560, height: 1440), visibleFrame: Rect(x: 1512, y: 0, width: 2560, height: 1415))
    static let laptopOnly = ConfigSignature(screens: [laptop])
    static let docked = ConfigSignature(screens: [laptop, studio])

    private func tab(_ folder: URL, back: [URL] = []) -> TabState {
        var history = NavigationHistory(location: .folder(back.first ?? folder))
        for url in back.dropFirst() { history.push(.folder(url)) }
        if !back.isEmpty { history.push(.folder(folder)) }
        return TabState(history: history, cachedTitle: folder.lastPathComponent, cachedIcon: "folder")
    }

    private func sampleSession(_ fixture: StoreFixture) throws -> [WindowState] {
        let a = try fixture.folder("A"), b = try fixture.folder("B"), c = try fixture.folder("C")
        let first = WindowState(tabs: [tab(a, back: [b, c]), tab(b), tab(c)], zOrder: 0)
        var second = WindowState(tabs: [tab(c), tab(a)], zOrder: 1)
        second.selectedTabID = second.tabs[1].id
        return [first, second]
    }

    @Test func noSessionMeansNoRestore() throws {
        let fixture = try StoreFixture()
        let store = SessionStore.openSynchronously(fixture.environment)
        #expect(store.launchOutcome == .noSession)
        #expect(store.storedSession == nil)
        #expect(store.loadStatus == .created)
        let plan = store.restorePlan(mode: .always, launch: .normal, shiftHeld: false, restoreHistory: true, offerReopenAfterCrash: true)
        #expect(plan.action == .openStartLocationWindow)
    }

    @Test func windowsTabsSelectionAndHistoryRoundTrip() throws {
        let fixture = try StoreFixture()
        let windows = try sampleSession(fixture)
        do {
            let store = SessionStore.openSynchronously(fixture.environment)
            store.recordLaunch(version: "1.0 (1)")
            store.setWindows(windows)
            store.markCleanExit()
        }
        let reopened = SessionStore.openSynchronously(fixture.environment)
        #expect(reopened.launchOutcome == .loaded)
        let stored = try #require(reopened.storedSession)
        #expect(stored.windows == windows)
        #expect(stored.cleanExit)
        let plan = reopened.restorePlan(mode: .always, launch: .normal, shiftHeld: false, restoreHistory: true, offerReopenAfterCrash: true)
        guard case .restore(let restored) = plan.action else {
            Issue.record("expected a restore")
            return
        }
        #expect(restored.count == 2)
        #expect(restored.first?.zOrder == 1)
        #expect(restored.last?.tabs.first?.history.back.count == 2)
        #expect(restored.first?.selectedTabID == windows[1].tabs[1].id)
        #expect(reopened.lastLaunchedVersion == "1.0 (1)")
    }

    @Test func restoreFollowsTheSettings() throws {
        let fixture = try StoreFixture()
        do {
            let store = SessionStore.openSynchronously(fixture.environment)
            store.setWindows(try sampleSession(fixture))
            store.markCleanExit()
        }
        let store = SessionStore.openSynchronously(fixture.environment)
        let noHistory = store.restorePlan(mode: .always, launch: .normal, shiftHeld: false, restoreHistory: false, offerReopenAfterCrash: true)
        if case .restore(let windows) = noHistory.action {
            #expect(windows.allSatisfy { window in window.tabs.allSatisfy { $0.history.back.isEmpty } })
        } else {
            Issue.record("expected a restore")
        }
        #expect(store.restorePlan(mode: .never, launch: .normal, shiftHeld: false, restoreHistory: true, offerReopenAfterCrash: true).action == .openStartLocationWindow)
        #expect(store.restorePlan(mode: .always, launch: .normal, shiftHeld: true, restoreHistory: true, offerReopenAfterCrash: true).action == .openStartLocationWindow)
        #expect(store.restorePlan(mode: .never, launch: .login, shiftHeld: false, restoreHistory: true, offerReopenAfterCrash: true).action == .openNoWindow)
    }

    @Test func aTabChangeIsWrittenWithinOneAndAHalfSecondsAtomically() async throws {
        let fixture = try StoreFixture(coalescing: .seconds(1))
        let store = SessionStore.openSynchronously(fixture.environment, options: .init(coalescingInterval: .seconds(1)))
        let start = ContinuousClock.now
        store.setWindows(try sampleSession(fixture))
        try await eventually(timeout: .seconds(15), interval: .milliseconds(20)) { fixture.storeFileExists(StoreFileName.session) }
        // A busy machine turns an overrun into a known issue; 10 s means the write did not come
        // after its interval (TimeBudget).
        expectWithinBudget(ContinuousClock.now - start, budget: .milliseconds(1500), hardLimit: .seconds(10), "Writing a tab change")
        let data = try Data(contentsOf: fixture.storeFile(StoreFileName.session))
        guard case .session(let session) = SessionState.decode(data) else {
            Issue.record("session.json must decode")
            return
        }
        #expect(session.windows.count == 2)
        // No temporary files are left behind by the atomic write.
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: fixture.directory.url.path).filter { $0 != StoreFileName.session }
        #expect(leftovers.isEmpty)
    }

    @Test func corruptFileIsMovedToBackupsAndTheAppStartsNormally() throws {
        let fixture = try StoreFixture()
        try fixture.writeStoreFile(StoreFileName.session, "{ \"version\": 1, \"windows\": ")
        let store = SessionStore.openSynchronously(fixture.environment)
        guard case .unreadable(let backup) = store.launchOutcome else {
            Issue.record("expected an unreadable session")
            return
        }
        #expect(backup != nil)
        #expect(!fixture.storeFileExists(StoreFileName.session))
        #expect(fixture.backups().contains { $0.hasPrefix("session-corrupt-") })
        #expect(store.storedSession == nil)
        #expect(store.restorePlan(mode: .always, launch: .normal, shiftHeld: false, restoreHistory: true, offerReopenAfterCrash: true).action == .openStartLocationWindow)
    }

    @Test func unknownVersionIsIgnoredAndKeptInBackups() throws {
        let fixture = try StoreFixture()
        try fixture.writeStoreFile(StoreFileName.session, #"{"version": 99, "windows": [], "lastLaunchedVersion": "9.0"}"#)
        let store = SessionStore.openSynchronously(fixture.environment)
        #expect(store.storedSession == nil)
        guard case .unknownVersion(99, let backup) = store.launchOutcome else {
            Issue.record("expected an unknown version")
            return
        }
        #expect(backup != nil)
        #expect(store.loadStatus == .newerVersion(99))
        #expect(fixture.backups().contains { $0.hasPrefix("session-v99-") })
        #expect(store.lastLaunchedVersion == "9.0")
    }

    @Test func uncleanExitIsDetectedAndCounted() throws {
        let fixture = try StoreFixture()
        do {
            let store = SessionStore.openSynchronously(fixture.environment)
            store.setWindows(try sampleSession(fixture))
            store.recordLaunch(version: "1.0")
            // Crash: no markCleanExit.
        }
        let second = SessionStore.openSynchronously(fixture.environment)
        #expect(second.storedSession?.cleanExit == false)
        let plan = second.restorePlan(mode: .never, launch: .normal, shiftHeld: false, restoreHistory: true, offerReopenAfterCrash: true)
        #expect(plan.offersReopenAfterCrash)
        second.recordLaunch(version: "1.0")
        let third = SessionStore.openSynchronously(fixture.environment)
        #expect(third.storedSession?.consecutiveUncleanExits == 1)
        // Two unclean exits in a row: the crash-loop guard skips the automatic restore.
        let guarded = third.restorePlan(mode: .always, launch: .normal, shiftHeld: false, restoreHistory: true, offerReopenAfterCrash: true)
        #expect(guarded.action == .openStartLocationWindow)
        #expect(guarded.offersReopenAfterCrash)
    }

    @Test func recordLaunchReportsANewVersion() throws {
        let fixture = try StoreFixture()
        let store = SessionStore.openSynchronously(fixture.environment)
        #expect(store.recordLaunch(version: "1.0"))
        store.markCleanExit()
        let again = SessionStore.openSynchronously(fixture.environment)
        #expect(again.lastLaunchedVersion == "1.0")
        #expect(again.recordLaunch(version: "1.0") == false)
        #expect(again.recordLaunch(version: "1.1"))
        #expect(try fixture.storeJSON(StoreFileName.session)["lastLaunchedVersion"] as? String == "1.1")
    }

    @Test func reopenStackKeepsTwentyFiveAndIsClearedByClearHistory() throws {
        let fixture = try StoreFixture()
        let store = SessionStore.openSynchronously(fixture.environment)
        let folder = try fixture.folder("Closed")
        for index in 0..<30 {
            store.pushClosedItem(.tab(tab(folder), windowID: UUID(), index: index))
        }
        #expect(store.session.closedItems.count == 25)
        guard case .tab(_, _, let index)? = store.popClosedItem() else {
            Issue.record("expected a tab")
            return
        }
        #expect(index == 29)
        store.clearClosedItems()
        #expect(store.popClosedItem() == nil)
    }

    @Test func closingAWindowPushesItAndKeepsItsPlacements() throws {
        let fixture = try StoreFixture()
        let store = SessionStore.openSynchronously(fixture.environment)
        let windows = try sampleSession(fixture)
        store.setWindows(windows)
        store.removeWindow(windows[0].id, pushToReopenStack: true)
        #expect(store.session.windows.count == 1)
        #expect(store.session.nextClosedItem?.isWindow == true)
        store.removeWindow(windows[1].id, pushToReopenStack: false)
        #expect(store.session.windows.isEmpty)
        #expect(store.session.closedItems.count == 1)
    }

    @Test func updateWindowAndUpsert() throws {
        let fixture = try StoreFixture()
        let store = SessionStore.openSynchronously(fixture.environment)
        let windows = try sampleSession(fixture)
        store.upsertWindow(windows[0])
        store.upsertWindow(windows[0])
        #expect(store.session.windows.count == 1)
        store.updateWindow(windows[0].id) { $0.navigationPaneWidth = 300 }
        #expect(store.session.windows[0].navigationPaneWidth == 300)
    }

    // MARK: Placement memory (TABS-G3)

    private func record(_ frame: Rect, on screen: WindowPlacer.ScreenSnapshot) -> PlacementRecord {
        PlacementRecord(frame: frame, on: screen)
    }

    @Test func windowsRememberOneFramePerDisplayArrangement() throws {
        let fixture = try StoreFixture()
        let store = SessionStore.openSynchronously(fixture.environment)
        let window = try sampleSession(fixture)[0]
        store.setWindows([window])
        let leftHalf = record(Rect(x: 0, y: 0, width: 756, height: 944), on: Self.laptop)
        let studioFrame = record(Rect(x: 1600, y: 100, width: 1800, height: 1200), on: Self.studio)
        #expect(store.recordPlacement(leftHalf, forWindow: window.id, signature: Self.laptopOnly, userInitiated: true, rememberPerArrangement: true))
        fixture.clock.advance(by: 10)
        #expect(store.recordPlacement(studioFrame, forWindow: window.id, signature: Self.docked, userInitiated: true, rememberPerArrangement: true))
        // Undocked: the laptop frame; re-docked: the 5K frame.
        #expect(store.placement(forWindow: window.id, signature: Self.laptopOnly)?.record == leftHalf)
        #expect(store.placement(forWindow: window.id, signature: Self.laptopOnly)?.matchesArrangement == true)
        #expect(store.placement(forWindow: window.id, signature: Self.docked)?.record == studioFrame)
    }

    @Test func movesByMacExplorerAndDuringTheQuietPeriodAreNotRecorded() throws {
        let fixture = try StoreFixture()
        let store = SessionStore.openSynchronously(fixture.environment)
        let window = try sampleSession(fixture)[0]
        store.setWindows([window])
        let frame = record(Rect(x: 10, y: 10, width: 800, height: 600), on: Self.laptop)
        #expect(!store.recordPlacement(frame, forWindow: window.id, signature: Self.laptopOnly, userInitiated: false, rememberPerArrangement: true))
        store.beginApplyingPlacement()
        #expect(!store.recordPlacement(frame, forWindow: window.id, signature: Self.laptopOnly, userInitiated: true, rememberPerArrangement: true))
        store.endApplyingPlacement()
        store.noteDisplayReconfiguration()
        fixture.clock.advance(by: 1.9)
        #expect(!store.acceptsPlacementRecording)
        #expect(!store.recordPlacement(frame, forWindow: window.id, signature: Self.laptopOnly, userInitiated: true, rememberPerArrangement: true))
        fixture.clock.advance(by: 0.2)
        #expect(store.recordPlacement(frame, forWindow: window.id, signature: Self.laptopOnly, userInitiated: true, rememberPerArrangement: true))
        #expect(store.session.windows[0].placements.entries.count == 1)
    }

    @Test func placementMemoryIsCappedWithLRUEviction() throws {
        let fixture = try StoreFixture()
        let store = SessionStore.openSynchronously(fixture.environment)
        let window = try sampleSession(fixture)[0]
        store.setWindows([window])
        for index in 0..<20 {
            let screen = WindowPlacer.ScreenSnapshot(uuid: "D\(index)", name: "Display \(index)", frame: Rect(x: 0, y: 0, width: 1000 + Double(index), height: 800), isPrimary: true)
            store.recordPlacement(record(Rect(x: 0, y: 0, width: 500, height: 400), on: screen), forWindow: window.id, signature: ConfigSignature(screens: [screen]), userInitiated: true, rememberPerArrangement: true)
            store.recordNewWindowPlacement(record(Rect(x: 0, y: 0, width: 500, height: 400), on: screen), signature: ConfigSignature(screens: [screen]), userInitiated: true)
            fixture.clock.advance(by: 1)
        }
        #expect(store.session.windows[0].placements.entries.count == WindowState.PlacementMemory.windowLimit)
        #expect(store.session.windows[0].placements.entries.first?.displaySet == ["D4"])
        #expect(store.session.newWindowPlacement.entries.count == 20)
        for index in 20..<40 {
            let screen = WindowPlacer.ScreenSnapshot(uuid: "D\(index)", name: "Display \(index)", frame: Rect(x: 0, y: 0, width: 900, height: 800), isPrimary: true)
            store.recordNewWindowPlacement(record(Rect(x: 0, y: 0, width: 500, height: 400), on: screen), signature: ConfigSignature(screens: [screen]), userInitiated: true)
            fixture.clock.advance(by: 1)
        }
        #expect(store.session.newWindowPlacement.entries.count == SessionState.NewWindowPlacementMemory.limit)
    }

    @Test func withPerArrangementMemoryOffOnlyOneFrameIsKept() throws {
        let fixture = try StoreFixture()
        let store = SessionStore.openSynchronously(fixture.environment)
        let window = try sampleSession(fixture)[0]
        store.setWindows([window])
        let laptopFrame = record(Rect(x: 0, y: 0, width: 700, height: 500), on: Self.laptop)
        let studioFrame = record(Rect(x: 1600, y: 0, width: 900, height: 700), on: Self.studio)
        store.recordPlacement(laptopFrame, forWindow: window.id, signature: Self.laptopOnly, userInitiated: true, rememberPerArrangement: false)
        fixture.clock.advance(by: 1)
        store.recordPlacement(studioFrame, forWindow: window.id, signature: Self.docked, userInitiated: true, rememberPerArrangement: false)
        #expect(store.session.windows[0].placements.entries.count == 1)
        #expect(store.placement(forWindow: window.id, signature: Self.laptopOnly, rememberPerArrangement: false)?.record == studioFrame)
    }

    @Test func switchingTheSettingOffCollapsesExistingMemory() throws {
        let fixture = try StoreFixture()
        let store = SessionStore.openSynchronously(fixture.environment)
        let window = try sampleSession(fixture)[0]
        store.setWindows([window])
        store.recordPlacement(record(Rect(x: 0, y: 0, width: 700, height: 500), on: Self.laptop), forWindow: window.id, signature: Self.laptopOnly, userInitiated: true, rememberPerArrangement: true)
        fixture.clock.advance(by: 1)
        store.recordPlacement(record(Rect(x: 1600, y: 0, width: 900, height: 700), on: Self.studio), forWindow: window.id, signature: Self.docked, userInitiated: true, rememberPerArrangement: true)
        store.collapsePlacementMemory()
        #expect(store.session.windows[0].placements.entries.count == 1)
    }

    @Test func newWindowsUseTheSizeLastUsedOnTheirDisplay() throws {
        let fixture = try StoreFixture()
        let store = SessionStore.openSynchronously(fixture.environment)
        let onStudio = record(Rect(x: 1700, y: 200, width: 1400, height: 900), on: Self.studio)
        let onLaptop = record(Rect(x: 50, y: 50, width: 900, height: 600), on: Self.laptop)
        store.recordNewWindowPlacement(onStudio, signature: Self.docked, userInitiated: true)
        store.recordNewWindowPlacement(onLaptop, signature: Self.docked, userInitiated: true)
        #expect(store.newWindowPlacement(signature: Self.docked, displayUUID: "STUDIO-UUID")?.record == onStudio)
        #expect(store.newWindowPlacement(signature: Self.docked, displayUUID: "LAPTOP-UUID")?.record == onLaptop)
        #expect(store.newWindowPlacement(signature: Self.laptopOnly, displayUUID: "LAPTOP-UUID")?.record == onLaptop)
        #expect(!store.recordNewWindowPlacement(onLaptop, signature: Self.docked, userInitiated: false))
    }

    @Test func placementsSurviveARelaunch() throws {
        let fixture = try StoreFixture()
        let window = try sampleSession(fixture)[0]
        let frame = record(Rect(x: 0, y: 0, width: 756, height: 944), on: Self.laptop)
        do {
            let store = SessionStore.openSynchronously(fixture.environment)
            store.setWindows([window])
            store.recordPlacement(frame, forWindow: window.id, signature: Self.laptopOnly, userInitiated: true, rememberPerArrangement: true)
            store.flushSynchronously()
        }
        let reopened = SessionStore.openSynchronously(fixture.environment)
        #expect(reopened.placement(forWindow: window.id, signature: Self.laptopOnly)?.record == frame)
    }

    @Test func changesAndReset() async throws {
        let fixture = try StoreFixture()
        let store = await SessionStore.open(fixture.environment)
        let recorder = StreamRecorder(store.changes())
        store.setWindows(try sampleSession(fixture))
        try await eventually { recorder.elements.last?.windows.count == 2 }
        store.flushSynchronously()
        store.reset()
        #expect(!fixture.storeFileExists(StoreFileName.session))
        #expect(store.session.windows.isEmpty)
    }
}

/// Resolving a stored session for restore (TAB-070): moved folders, deleted folders, unmounted
/// volumes, dropped tabs and windows.
@Suite(.timeLimit(.minutes(3)))
struct SessionRestoreResolverTests {
    let bookmarks = SystemBookmarkResolver()

    private func tab(_ url: URL) -> TabState {
        TabState(location: .folder(url), bookmark: try? url.bookmarkData())
    }

    @Test func movedFoldersFollowTheirBookmarks() throws {
        let fixture = try StoreFixture()
        let folder = try fixture.folder("Before")
        let tab = tab(folder)
        let moved = fixture.url("After")
        try FileManager.default.moveItem(at: folder, to: moved)
        let restored = try #require(SessionRestoreResolver.resolve(tab, bookmarks: bookmarks, homeDirectory: fixture.home))
        #expect(restored.state == .ready)
        #expect(restored.tab.location.folderURL?.path == moved.path)
        #expect(restored.tab.id == tab.id)
    }

    @Test func aDeletedFolderFallsBackToItsNearestExistingAncestor() throws {
        let fixture = try StoreFixture()
        let deep = try fixture.folder("Keep/Gone/Deeper")
        var tab = tab(deep)
        tab.history.updateCurrentViewState(NavigationHistory.ViewState(selection: [ItemID(rawValue: "x")], focusedItem: nil, scrollAnchor: nil))
        try FileManager.default.removeItem(at: fixture.url("Keep/Gone"))
        let restored = try #require(SessionRestoreResolver.resolve(tab, bookmarks: bookmarks, homeDirectory: fixture.home))
        #expect(restored.state == .fellBackToAncestor(original: deep))
        #expect(restored.tab.location.folderURL?.standardizedFileURL.path == fixture.url("Keep").path)
        #expect(restored.tab.selection.isEmpty)
        #expect(restored.tab.cachedTitle == "Keep")
    }

    @Test func tabsOnUnmountedVolumesAreNotConnectedAndNothingIsMounted() throws {
        let fixture = try StoreFixture()
        let volume = "MacExplorerTestShare-\(UUID().uuidString)"
        let url = URL(fileURLWithPath: "/Volumes/\(volume)/Projects", isDirectory: true)
        let restored = try #require(SessionRestoreResolver.resolve(TabState(location: .folder(url)), bookmarks: bookmarks, homeDirectory: fixture.home))
        #expect(restored.state == .notConnected(volumeName: volume, remountURL: nil))
        #expect(restored.tab.location == .folder(url))
        #expect(!FileManager.default.fileExists(atPath: "/Volumes/\(volume)"))
    }

    @Test func virtualLocationsAndArchives() throws {
        let fixture = try StoreFixture()
        let home = try #require(SessionRestoreResolver.resolve(TabState(location: .home), bookmarks: bookmarks, homeDirectory: fixture.home))
        #expect(home.state == .ready)
        let archive = try fixture.file("Folder/data.zip")
        let inside = TabState(location: .archive(archiveURL: archive, innerPath: "docs"))
        #expect(SessionRestoreResolver.resolve(inside, bookmarks: bookmarks, homeDirectory: fixture.home)?.state == .ready)
        try FileManager.default.removeItem(at: archive)
        let fallback = try #require(SessionRestoreResolver.resolve(inside, bookmarks: bookmarks, homeDirectory: fixture.home))
        #expect(fallback.tab.location.folderURL?.standardizedFileURL.path == fixture.url("Folder").path)
    }

    @Test func unresolvableTabsAndEmptyWindowsAreDropped() async throws {
        let fixture = try StoreFixture()
        let web = TabState(location: .folder(try #require(URL(string: "https://example.com/x"))))
        let good = TabState(location: .thisMac)
        let onlyBad = WindowState(tabs: [web])
        var mixed = WindowState(tabs: [web, good])
        mixed.selectedTabID = web.id
        let store = SessionStore.openSynchronously(fixture.environment)
        let restored = await store.resolveForRestore([onlyBad, mixed])
        #expect(restored.count == 1)
        #expect(restored[0].window.tabs.map(\.id) == [good.id])
        #expect(restored[0].window.selectedTabID == good.id)
    }

    @Test func nearestAncestor() {
        #expect(SessionRestoreResolver.nearestExistingAncestor(of: URL(fileURLWithPath: "/private/tmp/does/not/exist/\(UUID().uuidString)"))?.resolvingSymlinksInPath().path == URL(fileURLWithPath: "/private/tmp").resolvingSymlinksInPath().path)
        #expect(SessionRestoreResolver.nearestExistingAncestor(of: URL(fileURLWithPath: "/")) == nil)
    }
}
