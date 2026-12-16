import ExplorerCore
import ExplorerModelTestSupport
import ExplorerStores
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// Lazy session restore (TABS-G14): 20 windows × 20 tabs appear at once with their cached titles,
/// only the shown tabs enumerate, background tabs are validated in the background (never on the
/// main thread) and those on network or unmounted volumes cause no file-system call at launch.
@MainActor
@Suite("Session restore budgets", .timeLimit(.minutes(3)), .exclusive) struct SessionRestoreBudgetTests {
    static let windowCount = 20
    static let tabCount = 20

    // MARK: TABS-G14

    @Test func twentyWindowsOfTwentyTabsRestoreLazily() async throws {
        let fixture = try await ModelFixture.make()
        let share = FakeVolumeEvents.volume(name: "Projects", mountPoint: "/Volumes/Projects", kind: .network, fileSystemType: "smbfs",
                                            remountURL: URL(string: "smb://nas.local/Projects"), volumeClass: .network)
        try await fixture.setVolumes([share])
        let system = SystemBookmarkResolver()
        var windows: [WindowState] = []
        var shownFolders: Set<String> = []
        var backgroundFolders: Set<String> = []
        var cachedTitles: [UUID: String] = [:]
        var moved: (tab: UUID, to: String)?
        var deleted: (tab: UUID, ancestor: String)?
        for windowIndex in 0..<Self.windowCount {
            var tabs: [TabState] = []
            for tabIndex in 0..<Self.tabCount {
                let path: String
                var bookmark: Data?
                switch tabIndex {
                case 17, 18:
                    path = "/Volumes/Projects/W\(windowIndex)T\(tabIndex)"
                    fixture.fileSystem.addFolder(path)
                case 19:
                    path = "/Volumes/USB/W\(windowIndex)"
                default:
                    let relative = "Projects/W\(windowIndex)/T\(tabIndex)"
                    let url = try fixture.temp.createFolder("root/Users/alex/" + relative)
                    path = url.modelPath
                    fixture.fileSystem.addFolder(path)
                    bookmark = system.bookmark(for: url).data
                }
                var tab = TabState(location: .folderLocation(URL(filePath: path, directoryHint: .isDirectory)), bookmark: bookmark)
                tab.cachedTitle = "Cached \(windowIndex)-\(tabIndex)"
                tab.history.updateCurrentTitle(tab.cachedTitle)
                cachedTitles[tab.id] = tab.cachedTitle
                if tabIndex == 0 { shownFolders.insert(path) } else { backgroundFolders.insert(path) }
                tabs.append(tab)
            }
            windows.append(WindowState(tabs: tabs, selectedTabID: tabs[0].id, zOrder: windowIndex))
        }
        // While the app is not running, one folder is renamed and one deleted.
        let renamedFrom = fixture.home + "/Projects/W0/T5"
        let renamedTo = fixture.home + "/Projects/W0/T5 renamed"
        try FileManager.default.moveItem(atPath: renamedFrom, toPath: renamedTo)
        fixture.fileSystem.move(renamedFrom, to: renamedTo)
        moved = (windows[0].tabs[5].id, renamedTo)
        try FileManager.default.removeItem(atPath: fixture.home + "/Projects/W0/T6")
        fixture.fileSystem.remove(fixture.home + "/Projects/W0/T6")
        deleted = (windows[0].tabs[6].id, fixture.home + "/Projects/W0")
        fixture.app.stores.session.setWindows(windows)
        fixture.app.stores.session.flushSynchronously()

        let recorder = RecordingBookmarkResolver(base: ShareAwareResolver(share: "/Volumes/Projects"))
        let restored = await ModelTestHarness.makeApp(fakes: fixture.fakes, storeDirectory: fixture.temp.url("store"), bookmarks: recorder)
        defer { restored.tearDown() }
        await restored.waitForVolumeList()
        fixture.fileSystem.resetCounters()
        let listedBefore = fixture.fileSystem.listedFolderPaths.count

        // The first frame: every window with every tab and its cached title within 1 s.
        let clock = ContinuousClock()
        let start = clock.now
        _ = await restored.restoreSession(launch: .normal, shiftHeld: false, appVersion: "1.0")
        let elapsed = clock.now - start
        #expect(elapsed <= TestBudget.scaled(.seconds(1)), "restored after \(elapsed)")
        #expect(restored.windows.count == Self.windowCount)
        let tabs = restored.windows.flatMap(\.tabs)
        #expect(tabs.count == Self.windowCount * Self.tabCount)
        for tab in tabs where !tab.isActiveInWindow && tab.id != moved?.tab && tab.id != deleted?.tab {
            #expect(tab.titleInfo.baseTitle == cachedTitles[tab.id], "\(tab.location)")
        }

        // Only the shown tab of each window enumerates.
        try await eventuallyOnMain(timeout: .seconds(15), "the shown tabs load") {
            restored.windows.allSatisfy { $0.activeTab?.directory?.loadState == .loaded }
        }
        let listed = Set(fixture.fileSystem.listedFolderPaths.dropFirst(listedBefore))
        #expect(listed.isSubset(of: shownFolders), "\(listed.subtracting(shownFolders).sorted().prefix(5))")
        #expect(listed.isDisjoint(with: backgroundFolders))

        // Background validation ends within 5 s; tabs on the share wait until they are shown.
        try await eventuallyOnMain(timeout: TestBudget.scaled(.seconds(5)), "background validation") {
            restored.restoreValidator.pendingCount == Self.windowCount * 2
        }
        let resolutions = recorder.resolutions
        #expect(!resolutions.contains { $0.path.hasPrefix("/Volumes/") }, "no file-system call for tabs on network or unmounted volumes")
        #expect(!resolutions.contains { $0.onMainThread }, "bookmarks never resolve on the main thread")
        #expect(fixture.fileSystem.listedFolderPaths.dropFirst(listedBefore).allSatisfy { !$0.hasPrefix("/Volumes/") })

        // Validation followed the renamed folder and fell back for the deleted one.
        let movedID = try #require(moved?.tab)
        let deletedID = try #require(deleted?.tab)
        let window = try #require(restored.windows.first { $0.tabs.contains { $0.id == movedID } })
        let renamedTab = try #require(window.tab(withID: movedID))
        func canonical(_ location: Location) -> String? { location.folderURL.map { Location.canonicalPath($0.modelPath) } }
        #expect(canonical(renamedTab.location) == Location.canonicalPath(renamedTo))
        #expect(!renamedTab.hasStarted, "validated without loading")
        let deletedTab = try #require(window.tab(withID: deletedID))
        #expect(canonical(deletedTab.location) == deleted.map { Location.canonicalPath($0.ancestor) })

        // A tab on an unmounted volume shows "Not connected" without any call.
        let unmounted = try #require(window.tabs.last)
        #expect(unmounted.location.folderURL?.modelPath == "/Volumes/USB/W0")
        guard case .notConnected? = unmounted.placeholder else {
            Issue.record("the Not connected placeholder: \(String(describing: unmounted.placeholder))")
            return
        }

        // A tab on the share is validated and loads when it is shown.
        let networkTab = window.tabs[17]
        window.select(networkTab)
        try await eventuallyOnMain("the shown share tab loads") { networkTab.directory?.loadState == .loaded }
        #expect(recorder.resolutions.contains { $0.path == networkTab.location.folderURL?.modelPath })
        #expect(!recorder.resolutions.contains { $0.onMainThread })
        // So does the renamed tab, at its new location.
        window.select(renamedTab)
        try await eventuallyOnMain("the renamed tab loads") { renamedTab.directory?.loadState == .loaded }
        #expect(fixture.fileSystem.listedFolderPaths.contains { Location.canonicalPath($0) == Location.canonicalPath(renamedTo) })
    }
}

/// TABS-G14 with a slow volume monitor: the windows are restored before the first volume list
/// arrives. Until it does, no background tab causes a file-system call; then tabs on unmounted
/// volumes become "Not connected", tabs on the share stay untouched until shown and tabs on the
/// startup volume start following their folders.
@MainActor
@Suite("Session restore before the volume list", .timeLimit(.minutes(3))) struct SessionRestoreLateVolumeListTests {
    @Test func backgroundTabsWaitForTheFirstVolumeList() async throws {
        let fixture = try await ModelFixture.make()
        let startup = FakeVolumeEvents.volume(name: "Macintosh HD", mountPoint: "/", kind: .startup, volumeClass: .localFast)
        let share = FakeVolumeEvents.volume(name: "Projects", mountPoint: "/Volumes/Projects", kind: .network, fileSystemType: "smbfs",
                                            remountURL: URL(string: "smb://nas.local/Projects"), volumeClass: .network)
        let system = SystemBookmarkResolver()
        func localTab(_ relative: String) throws -> TabState {
            let url = try fixture.temp.createFolder("root/Users/alex/" + relative)
            fixture.fileSystem.addFolder(url.modelPath)
            var tab = TabState(location: .folderLocation(url), bookmark: system.bookmark(for: url).data)
            tab.cachedTitle = relative
            return tab
        }
        let shown = try localTab("Projects/Shown")
        let local = try localTab("Projects/Local")
        fixture.fileSystem.addFolder("/Volumes/Projects/Plans")
        var onShare = TabState(location: .folderLocation(URL(filePath: "/Volumes/Projects/Plans", directoryHint: .isDirectory)))
        onShare.cachedTitle = "Plans"
        var unmounted = TabState(location: .folderLocation(URL(filePath: "/Volumes/USB/Photos", directoryHint: .isDirectory)))
        unmounted.cachedTitle = "Photos"
        fixture.app.stores.session.setWindows([WindowState(tabs: [shown, local, onShare, unmounted], selectedTabID: shown.id, zOrder: 0)])
        fixture.app.stores.session.flushSynchronously()

        // The volume monitor answers late.
        fixture.fakes.volumes.setStartList(VolumeList(volumes: [startup, share]))
        fixture.fakes.volumes.holdStart()
        let recorder = RecordingBookmarkResolver(base: system)
        let restored = await ModelTestHarness.makeApp(fakes: fixture.fakes, storeDirectory: fixture.temp.url("store"), bookmarks: recorder)
        defer { restored.tearDown() }
        try await eventuallyOnMain("the volume monitor was asked") { fixture.fakes.volumes.hasHeldStart }
        #expect(!restored.isVolumeListKnown)
        _ = await restored.restoreSession(launch: .normal, shiftHeld: false, appVersion: "1.0")
        let window = try #require(restored.windows.first)
        #expect(window.tabs.count == 4)
        let localTab = try #require(window.tab(withID: local.id))
        let shareTab = try #require(window.tab(withID: onShare.id))
        let usbTab = try #require(window.tab(withID: unmounted.id))
        await fixture.settle()

        // Before the list: no identity watch, no validation, for any background tab.
        for path in [local.location.folderURL?.modelPath, "/Volumes/Projects/Plans", "/Volumes/USB/Photos"].compactMap({ $0 }) {
            #expect(fixture.fakes.watcher.identitySubscriptionCount(for: path) == 0, "\(path) is not watched before the volume list")
        }
        #expect(!localTab.isWatchingDormantIdentity && !shareTab.isWatchingDormantIdentity && !usbTab.isWatchingDormantIdentity)
        #expect(!recorder.resolutions.contains { $0.path != shown.location.folderURL?.modelPath }, "only the shown tab is resolved")
        #expect(restored.restoreValidator.pendingCount == 3)

        // The list arrives.
        fixture.fakes.volumes.releaseStart()
        try await eventuallyOnMain("the volume list arrives") { restored.isVolumeListKnown }
        // The tab on the unmounted volume shows "Not connected" without any call.
        try await eventuallyOnMain("Not connected") {
            if case .notConnected? = usbTab.placeholder { return true }
            return false
        }
        #expect(!usbTab.isWatchingDormantIdentity)
        // The tab on the startup volume follows its folder and is validated in the background.
        try await eventuallyOnMain("the local tab follows its folder") { localTab.isWatchingDormantIdentity }
        try await eventuallyOnMain("background validation") { restored.restoreValidator.pendingCount == 1 }
        #expect(!localTab.hasStarted, "validated without loading")
        // The tab on the share is neither watched nor resolved until it is shown.
        #expect(!shareTab.isWatchingDormantIdentity)
        #expect(fixture.fakes.watcher.identitySubscriptionCount(for: "/Volumes/Projects/Plans") == 0)
        #expect(fixture.fakes.watcher.identitySubscriptionCount(for: "/Volumes/USB/Photos") == 0)
        #expect(!recorder.resolutions.contains { $0.path.hasPrefix("/Volumes/") })
        #expect(!fixture.fileSystem.listedFolderPaths.contains { $0.hasPrefix("/Volumes/") })
        #expect(!recorder.resolutions.contains { $0.onMainThread })

        // A volume list change keeps the share untouched.
        fixture.fakes.volumes.send(.volumesChanged(VolumeList(volumes: [startup, share])))
        await fixture.settle()
        #expect(!shareTab.isWatchingDormantIdentity)
        #expect(localTab.isWatchingDormantIdentity)
    }
}

/// The system resolver, except that folders on the fake share (which exists only in the fake
/// file system and the fake volume list) resolve as available.
private nonisolated struct ShareAwareResolver: BookmarkResolving {
    let share: String
    let system = SystemBookmarkResolver()

    func bookmark(for url: URL) -> StoredBookmark { system.bookmark(for: url) }

    func resolve(_ bookmark: StoredBookmark, homeDirectory: URL) -> BookmarkResolution {
        guard Location.path(Location.normalizedPath(bookmark.path), isInside: share) else { return system.resolve(bookmark, homeDirectory: homeDirectory) }
        return BookmarkResolution(status: .available, url: URL(filePath: bookmark.path, directoryHint: .isDirectory), isDirectory: true)
    }
}
