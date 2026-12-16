import ExplorerCore
import ExplorerModelTestSupport
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct AppModelTests {
    // MARK: VIEW-076

    @Test func globalViewSettingsReachEveryTabOfEveryWindow() async throws {
        let fixture = try await ModelFixture.make()
        let first = try await fixture.openWindow(at: "Documents")
        let second = try await fixture.openWindow(at: "Downloads")
        second.openTab(at: fixture.location("Music"))
        try await fixture.set(true, for: AppSettings.Keys.viewShowHiddenItems)
        try await fixture.set(false, for: AppSettings.Keys.viewShowFileNameExtensions)
        let tabs = first.tabs + second.tabs
        #expect(tabs.count == 3)
        #expect(tabs.allSatisfy { $0.contents.settings.showsHiddenItems })
        #expect(tabs.allSatisfy { !$0.contents.settings.showsFileNameExtensions })
        #expect(tabs.allSatisfy { !$0.selection.showsFileNameExtensions })
        #expect(fixture.app.arrangementSettings(for: fixture.location("Pictures"), filters: []).showsHiddenItems, "new navigations use them too")
    }

    @Test func showingHiddenItemsIsAnnouncedInTheKeyWindow() async throws {
        try await LocalizationOverride.$language.withValue("en") {
            let fixture = try await ModelFixture.make()
            let window = try await fixture.openWindow(at: "Documents")
            fixture.app.keyWindowID = window.id
            await fixture.settle()
            fixture.scheduler.advance(by: 1)
            try await fixture.set(true, for: AppSettings.Keys.viewShowHiddenItems)
            try await eventuallyOnMain {
                fixture.scheduler.advance(by: 0.1)
                return fixture.fakes.announcements.texts.contains("Hidden items shown")
            }
        }
    }

    // MARK: TAB-070, TAB-072

    @Test func sessionsAreSavedAndRestored() async throws {
        let fixture = try await ModelFixture.make()
        // The session store resolves bookmarks against the disk: the folders exist there too.
        for folder in ["Documents", "Downloads", "Music"] { try fixture.temp.createFolder("root/Users/alex/" + folder) }
        fixture.files(["a.txt"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        window.openTab(at: fixture.location("Downloads"))
        _ = try await fixture.openWindow(at: "Music")
        fixture.app.saveSessionSynchronously()

        let restored = await ModelTestHarness.makeApp(fakes: fixture.fakes, storeDirectory: fixture.temp.url("store"))
        defer { restored.tearDown() }
        #expect(restored.windows.isEmpty)
        _ = await restored.restoreSession(launch: .normal, shiftHeld: false, appVersion: "1.0")
        #expect(restored.windows.count == 2)
        let locations = restored.windows.map { $0.tabs.map { $0.location.folderURL?.lastPathComponent ?? "" } }
        #expect(Set(locations) == Set([["Documents", "Downloads"], ["Music"]]))
    }

    @Test func holdingShiftOpensTheStartLocationInstead() async throws {
        let fixture = try await ModelFixture.make()
        _ = try await fixture.openWindow(at: "Documents")
        _ = try await fixture.openWindow(at: "Music")
        fixture.app.saveSessionSynchronously()
        let restored = await ModelTestHarness.makeApp(fakes: fixture.fakes, storeDirectory: fixture.temp.url("store"))
        defer { restored.tearDown() }
        _ = await restored.restoreSession(launch: .normal, shiftHeld: true, appVersion: "1.0")
        #expect(restored.windows.count == 1)
    }

    @Test func sessionChangesAreDebounced() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        fixture.app.sessionDidChange()
        fixture.app.sessionDidChange()
        fixture.scheduler.runAll()
        await fixture.settle()
        #expect(fixture.app.stores.session.session.windows.map(\.id).contains(window.id))
    }

    // MARK: Lifecycle hooks

    @Test func activationFollowsTheApplication() async throws {
        let fixture = try await ModelFixture.make { fakes, _ in
            fakes.privacy.setFullDiskAccess(.denied)
        }
        fixture.app.applicationDidResignActive()
        #expect(!fixture.app.isApplicationActive)
        fixture.app.applicationDidBecomeActive()
        #expect(fixture.app.isApplicationActive)
        try await eventuallyOnMain { fixture.app.fullDiskAccess == .denied }
    }

    @Test func terminationSavesAndMarksACleanExit() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        fixture.app.applicationWillTerminate()
        #expect(fixture.app.stores.session.session.windows.map(\.id) == [window.id])
        try await eventuallyOnMain { fixture.fakes.quickLook.recordedCalls.contains("cleanup:session") }
    }

    @Test func clearHistoryEmptiesTheReopenStack() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let tab = window.openTab(at: fixture.location("Music"))
        window.closeTab(tab)
        #expect(!fixture.app.closedItems.isEmpty)
        fixture.app.clearHistory()
        #expect(fixture.app.closedItems.isEmpty)
        #expect(!fixture.app.reopenClosedItem())
    }

    // MARK: NAV-153, DEVICES-G9

    @Test func unmountingVolumesSendTheirTabsToThisMac() async throws {
        let fixture = try await ModelFixture.make()
        let usb = FakeVolumeEvents.volume(name: "KINGSTON", mountPoint: fixture.home + "/Movies", uuid: "K-UUID")
        fixture.fakes.volumes.send(.volumesChanged(VolumeList(volumes: [usb])))
        try await eventuallyOnMain { fixture.app.volumes.volumes.count == 1 }
        let window = try await fixture.openWindow(at: "Movies")
        let other = window.openTab(at: fixture.location("Documents"))
        try await fixture.waitUntilLoaded(other)
        let tab = try #require(window.tabs.first)

        fixture.app.handle(.willUnmount(usb))
        try await eventuallyOnMain { tab.location == .thisMac }
        #expect(other.location.isSameLocation(as: fixture.location("Documents")))
        try await eventuallyOnMain { fixture.fakes.watcher.unmountedVolumes.contains(fixture.home + "/Movies") }

        fixture.app.handle(.unmounted(usb))
        #expect(fixture.app.undo.disconnectedVolumes["K-UUID"] == "KINGSTON")
        fixture.app.handle(.mounted(usb))
        #expect(fixture.app.undo.disconnectedVolumes.isEmpty)
    }

    @Test func sharedVolumesAndVolumeClasses() async throws {
        let fixture = try await ModelFixture.make()
        #expect(!fixture.app.hasSharedVolumes)
        let share = FakeVolumeEvents.volume(name: "share", mountPoint: "/Volumes/share", kind: .network, fileSystemType: "smbfs",
                                            remountURL: URL(string: "smb://nas.local/share"), volumeClass: .network)
        fixture.fakes.volumes.send(.volumesChanged(VolumeList(volumes: [share])))
        try await eventuallyOnMain { fixture.app.volumes == VolumeList(volumes: [share]) }
        #expect(fixture.app.hasSharedVolumes)
        #expect(fixture.app.volumeClass(for: .folderLocation(URL(filePath: "/Volumes/share/Projects", directoryHint: .isDirectory))) == .network)
        #expect(fixture.app.volumeClass(for: .thisMac) == nil)
        let remount = await fixture.app.remountURL(for: .folderLocation(URL(filePath: "/Volumes/share/Projects", directoryHint: .isDirectory)))
        #expect(remount == URL(string: "smb://nas.local/share"))
        #expect(fixture.app.nameRules(for: URL(filePath: "/Volumes/share")).isCaseSensitive == false)
    }
}

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct TabActivityControllerTests {
    @Test func activeTabsOfVisibleWindowsAreForeground() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let first = try #require(window.activeTab)
        let second = window.openTab(at: fixture.location("Downloads"))
        try await fixture.waitUntilLoaded(second)
        let activity = fixture.app.activity
        #expect(activity.tier(of: second) == .foreground)
        #expect(activity.tier(of: first) == .warm, "a recently used background tab stays warm")
        #expect(activity.cachedViewTabIDs == [first.id, second.id])
        #expect(second.directory?.currentActivity.tier == .foreground)
    }

    @Test func invisibleWindowsAreDemotedAfterTheDelayAndPromotedAtOnce() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        window.setVisibility(visible: false, miniaturized: true)
        #expect(fixture.app.activity.tier(of: tab) == .foreground, "no churn from quick changes")
        fixture.scheduler.advance(by: TabActivityController.demotionDelay)
        #expect(fixture.app.activity.tier(of: tab) == .warm)
        #expect(tab.activityTier == .warm)
        window.setVisibility(visible: true, miniaturized: false)
        #expect(fixture.app.activity.tier(of: tab) == .foreground)
    }

    @Test func hiddenAppsSleepingScreensAndInactiveSessionsDemote() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let activity = fixture.app.activity
        fixture.app.applicationHiddenChanged(true)
        fixture.scheduler.advance(by: TabActivityController.demotionDelay)
        #expect(activity.tier(of: tab) == .warm)
        fixture.app.applicationHiddenChanged(false)
        #expect(activity.tier(of: tab) == .foreground)
        fixture.app.screensAsleepChanged(true)
        fixture.app.screensAsleepChanged(false)
        fixture.scheduler.advance(by: 5)
        #expect(activity.tier(of: tab) == .foreground, "waking within the delay keeps the tier")
        fixture.app.sessionDidResignActive()
        fixture.scheduler.advance(by: TabActivityController.demotionDelay)
        #expect(activity.isSessionInactive)
        #expect(activity.tier(of: tab) == .warm)
        fixture.app.sessionDidBecomeActive()
        #expect(activity.tier(of: tab) == .foreground)
    }

    @Test func memoryPressureShrinksTheWarmSet() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        var tabs: [TabModel] = [try #require(window.activeTab)]
        for folder in ["Downloads", "Music", "Movies", "Pictures", "Desktop"] {
            let tab = window.openTab(at: fixture.location(folder))
            try await fixture.waitUntilLoaded(tab)
            tabs.append(tab)
        }
        let activity = fixture.app.activity
        #expect(tabs.dropLast().allSatisfy { activity.tier(of: $0) == .warm })
        fixture.app.resources.handle(memoryLevel: .warning)
        #expect(tabs.dropLast().filter { activity.tier(of: $0) == .warm }.count == 2)
        #expect(activity.cachedViewTabIDs.count == 3)
        fixture.app.resources.handle(memoryLevel: .critical)
        #expect(tabs.dropLast().allSatisfy { activity.tier(of: $0) == .cold })
        fixture.app.resources.handle(memoryLevel: .normal)
        #expect(tabs.dropLast().allSatisfy { activity.tier(of: $0) == .warm })
    }
}

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct ResourcePolicyTests {
    @Test func conditionsAndWhatTheyAllow() async throws {
        let fixture = try await ModelFixture.make()
        let resources = fixture.app.resources
        #expect(resources.allowsPrefetch)
        #expect(resources.thumbnailConcurrency == 4)
        #expect(!resources.pausesFolderSizes)
        #expect(resources.networkPollInterval == 5)
        resources.handle(lowPowerMode: true)
        #expect(!resources.allowsPrefetch)
        #expect(resources.networkPollInterval == 15)
        resources.handle(lowPowerMode: false)
        resources.handle(thermalState: .serious)
        #expect(resources.thumbnailConcurrency == 1)
        #expect(resources.pausesFolderSizes)
        resources.handle(thermalState: .nominal)
        var levels: [MemoryPressureLevel] = []
        resources.onMemoryPressure = { levels.append($0) }
        resources.handle(memoryLevel: .warning)
        #expect(resources.warmTabLimit == 2)
        #expect(resources.backgroundViewLimit == 2)
        #expect(resources.pausesFolderSizes)
        resources.handle(memoryLevel: .critical)
        #expect(resources.warmTabLimit == 0)
        #expect(resources.thumbnailConcurrency == 1)
        resources.handle(memoryLevel: .critical)
        #expect(levels == [.warning, .critical], "repeated levels are ignored")
        #expect(MemoryPressureLevel.warning < .critical)
    }

    @Test func criticalPressureDiscardsBackgroundModels() async throws {
        let fixture = try await ModelFixture.make()
        fixture.files(["a.txt"], in: "Music")
        let window = try await fixture.openWindow(at: "Music")
        let background = try #require(window.activeTab)
        let front = window.openTab(at: fixture.location("Documents"))
        try await fixture.waitUntilLoaded(front)
        fixture.app.resources.handle(memoryLevel: .critical)
        #expect(background.directory?.isDiscarded == true)
        #expect(front.directory?.isDiscarded == false)
        fixture.app.resources.handle(memoryLevel: .normal)
        window.select(background)
        try await eventuallyOnMain { background.directory?.isDiscarded == false && background.directory?.table.count == 1 }
    }
}

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct VolumePolicyTests {
    // MARK: VIEWS-G273

    @Test func networkVolumesKeepBrowsingFast() async throws {
        let fixture = try await ModelFixture.make()
        let policy = fixture.app.volumePolicy
        let local = policy.policy(for: VolumeClass?.none)
        #expect(!local.isNetworkPolicy)
        #expect(local.thumbnailConcurrency == 4)
        #expect(local.readsLocalizedNames && local.readsSpotlightColumns && local.detectsFolderType)
        #expect(local.previewAutoLoadLimitMB == nil)
        #expect(policy.policy(for: VolumeClass.localRotational) == local)

        for volumeClass in [VolumeClass.network, .localSlow] {
            let network = policy.policy(for: volumeClass)
            #expect(network.isNetworkPolicy)
            #expect(network.thumbnailConcurrency == 2)
            #expect(!network.readsLocalizedNames)
            #expect(!network.readsSpotlightColumns)
            #expect(!network.calculatesFolderSizes)
            #expect(!network.showsFolderPreviews)
            #expect(!network.countsFolderItems)
            #expect(network.showsThumbnails)
            #expect(network.previewAutoLoadLimitMB == 50)
        }
        try await fixture.set(false, for: AppSettings.Keys.viewNetworkThumbnails)
        try await fixture.set(true, for: AppSettings.Keys.viewNetworkCountFolderItems)
        try await fixture.set(10, for: AppSettings.Keys.viewNetworkPreviewAutoLoadLimitMB)
        let changed = policy.policy(for: VolumeClass.network)
        #expect(!changed.showsThumbnails)
        #expect(changed.countsFolderItems)
        #expect(changed.previewAutoLoadLimitMB == 10)
        LocalizationOverride.withLanguage("en") {
            #expect(VolumePolicy.footnote == "These settings keep browsing fast on file servers and avoid waking remote disks.")
        }
    }

    @Test func theMonitorStartsAndStopsIdempotently() async throws {
        let fixture = try await ModelFixture.make()
        let monitor = fixture.app.memoryMonitor
        monitor.start()
        monitor.start()
        monitor.stop()
        monitor.stop()
        #expect(fixture.app.resources.memoryLevel == .normal)
    }
}
