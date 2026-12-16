import AppKit
import ExplorerBrowserUI
import ExplorerChromeUI
import ExplorerCore
import ExplorerModel
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import MacExplorer

/// NetFS fake: records mount requests and answers with a mount point below a temporary folder.
nonisolated final class RecordingNetFS: NetFSMounting {
    private let state = Mutex<[URL]>([])
    let mountRoot: URL

    init(mountRoot: URL) {
        self.mountRoot = mountRoot
    }

    var mounted: [URL] { state.withLock { $0 } }

    func mount(_ url: URL, at mountPath: URL?, options: NetFSMountOptions) async throws -> [URL] {
        state.withLock { $0.append(url) }
        return [mountRoot.appending(component: url.lastPathComponent, directoryHint: .isDirectory)]
    }
}

/// Unmounting is never needed by the reconnection.
nonisolated struct NoUnmounter: VolumeUnmounting {
    func unmount(at mountPoint: URL, force: Bool) async throws {}
}

extension AppE2E {
    /// The composition root's background services and hooks: the crash-recovery offer (TAB-072),
    /// the mapped-drive reconnection (DEV-045), the name index (SRCH-106), the VoiceOver rotors
    /// (A11Y-G009), the close reasons of windows (TAB-053) and the search field's value
    /// suggestions (SRCH-064).
    @Suite(.timeLimit(.minutes(2))) struct IntegrationServicesE2ETests {
        @Test func anUncleanExitOffersToReopenTheWindows() async throws {
            let directory = try TemporaryDirectory(prefix: "MacExplorerCrashOffer")
            let home = directory.url.appending(components: "Users", "alex", directoryHint: .isDirectory)
            for name in ["Documents", "Music"] {
                try FileManager.default.createDirectory(at: home.appending(component: name, directoryHint: .isDirectory), withIntermediateDirectories: true)
            }
            let pasteboard = TestPasteboard()
            func configuration() -> AppConfiguration {
                AppConfiguration.testing(root: directory.url, home: home, pasteboard: pasteboard.pasteboard,
                                         accessibility: AccessibilityEnvironmentFactory.fixed(), menuPopper: RecordingMenuPopper())
            }
            // A session that ends without the clean-exit marker (a crash).
            let first = await AppEnvironment.make(configuration())
            first.windowFactory.activateApplication = {}
            _ = first.app.stores.settings.set(AppSettings.ReopenWindows.never, for: AppSettings.Keys.generalReopenWindows)
            await first.app.openWindow(at: .appFolder(home.appending(component: "Music", directoryHint: .isDirectory)))
            _ = first.app.stores.session.recordLaunch(version: "1")
            first.app.saveSessionSynchronously()
            first.app.stores.flushAllSynchronously()
            let closing = first.windowFactory.assemblies.values.compactMap(\.window)
            first.app.tearDown()
            for nsWindow in closing { nsWindow.close() }

            let second = await AppEnvironment.make(configuration())
            second.windowFactory.activateApplication = {}
            defer {
                let windows = second.windowFactory.assemblies.values.compactMap(\.window)
                second.tearDown()
                for nsWindow in windows { nsWindow.close() }
            }
            // "Reopen windows: Never" leaves the decision to the user after a crash.
            _ = second.app.stores.settings.set(AppSettings.ReopenWindows.never, for: AppSettings.Keys.generalReopenWindows)
            try await eventuallyOnMain(timeout: .seconds(5), "never reopen") { second.app.settings[AppSettings.Keys.generalReopenWindows] == .never }
            let shown = await SessionLaunch.restore(in: second, context: LaunchContext(), appVersion: "1")
            #expect(shown, "the banner is offered")
            let tab = try #require(second.app.windows.first?.activeTab)
            let banner = try #require(tab.banner)
            #expect(banner.actions.map(\.id) == [AppModel.CrashRecoveryAction.reopen, AppModel.CrashRecoveryAction.ignore])
            #expect(await tab.performBannerAction(AppModel.CrashRecoveryAction.reopen))
            try await eventuallyOnMain(timeout: .seconds(5), "the previous window is back") {
                second.app.allTabs.contains { $0.location.folderURL?.lastPathComponent == "Music" }
            }
        }

        @Test func mappedDrivesReconnectAndRecordTheirMountPoint() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let mounts = try fixture.folder("Volumes")
            let netFS = RecordingNetFS(mountRoot: mounts)
            let store = fixture.app.stores.networkLocations
            let drive = store.saveMapping(NetworkLocationStore.MappedDrive(url: try #require(URL(string: "smb://fileserver.test/Projects")), reconnectAtLogin: true))
            _ = store.saveMapping(NetworkLocationStore.MappedDrive(url: try #require(URL(string: "smb://fileserver.test/Archive")), reconnectAtLogin: false))
            let mounted = Mutex<[NetworkPathParser.MountedShare]>([])
            let mounter = NetworkMounter(netFS: netFS, unmounter: NoUnmounter(), mountedShares: { mounted.withLock { $0 } }, privacy: LocalNetworkPrivacyMonitor())
            let reconnection = NetworkReconnection(mounter: mounter, store: store, mountedShares: { mounted.withLock { $0 } },
                                                   notifiesFailures: { false }, notifier: nil)
            let report = await reconnection.start(triggers: nil).value
            defer { reconnection.stop() }
            #expect(report.trigger == .launch)
            #expect(report.connected == [drive.id], "only the drives with Reconnect at Login")
            #expect(netFS.mounted.map(\.lastPathComponent) == ["Projects"])
        }

        /// The model's name index (SRCH-106) lives in the environment's support folder (the
        /// fixture's, never the user's) and follows its settings.
        @Test func theNameIndexFollowsItsSettings() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let controller = try #require(fixture.app.nameIndex)
            let index = try #require(controller.index)
            let engine = try #require(fixture.app.services.search as? SearchEngine)
            #expect(engine.dependencies.nameIndex === index, "the search engine answers from the same index, also after useCrawlerSearch")
            #expect(index.databaseURL.path.hasPrefix(fixture.directory.url.path), "the database lives in the fixture: \(index.databaseURL.path)")
            await controller.waitUntilApplied()
            #expect(!FileManager.default.fileExists(atPath: index.databaseURL.path), "off by default: no database")
            let documents = try fixture.folder("Documents")
            try fixture.file("Documents/indexed.txt")
            _ = fixture.app.stores.settings.set([StoredBookmark(path: documents.path)], for: AppSettings.Keys.searchNameIndexLocations)
            try await fixture.set(AppSettings.Keys.searchNameIndexEnabled, true)
            try await eventuallyOnMain(timeout: .seconds(10), "the location is indexed") {
                index.locations().contains { $0.url.standardizedFileURL.path == documents.standardizedFileURL.path }
            }
            #expect(FileManager.default.fileExists(atPath: index.databaseURL.path))
            try await fixture.set(AppSettings.Keys.searchNameIndexEnabled, false)
            try await eventuallyOnMain(timeout: .seconds(10), "turning it off deletes the database") {
                !FileManager.default.fileExists(atPath: index.databaseURL.path)
            }
        }

        @Test func theContentAreaFeedsTheVoiceOverRotors() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = try fixture.folder("Documents/Rotor")
            let file = try fixture.file("Documents/Rotor/report.txt")
            try fixture.file("Documents/Rotor/notes.md")
            let (window, tab) = try await fixture.openKeyWindow(at: folder)
            try await eventuallyOnMain(timeout: .seconds(5), "resolved") { tab.resolvedView.resolution != nil }
            _ = await fixture.environment.menuTarget.perform(.viewLayoutDetails)?.value
            _ = await fixture.environment.menuTarget.perform(.groupByType)?.value
            try await eventuallyOnMain(timeout: .seconds(5), "grouped") { tab.contents.snapshot.groups.count == 2 }
            await settle(200)
            let rotors = try fixture.assembly(of: window).controller.rotorProvider
            try await eventuallyOnMain(timeout: .seconds(5), "the group headers are headings") {
                let browser = tab.browserView as? BrowserViewController
                let contentHeadings = Set(browser?.accessibilityHeadings.map(\.id) ?? [])
                return !contentHeadings.isEmpty && contentHeadings.isSubset(of: Set(rotors.currentEntries(of: .headings).map(\.id)))
            }
            tab.selection.setSelection([ItemID(url: file)])
            #expect(rotors.currentEntries(of: .selectedItems).count == 1)
            #expect(rotors.itemElement?(tab, ItemID(url: file)) != nil, "a chosen item resolves to the browser view's element")
        }

        @Test func onlyTheUsersClosesRecordThePlacement() {
            #expect(WindowFactory.recordsPlacement(for: .user))
            #expect(WindowFactory.recordsPlacement(for: nil))
            #expect(!WindowFactory.recordsPlacement(for: .tabsMovedOut))
            #expect(!WindowFactory.recordsPlacement(for: .appQuit))
            #expect(!WindowFactory.recordsPlacement(for: .system))
        }

        @Test func closingAWindowByCommandClosesItsNSWindow() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let window = try await fixture.openWindow(at: fixture.home)
            let nsWindow = try #require(try fixture.assembly(of: window).window)
            #expect(nsWindow.isVisible)
            _ = await fixture.environment.menuTarget.perform(.windowCloseWindow)?.value
            try await eventuallyOnMain(timeout: .seconds(5), "the window closes") { !nsWindow.isVisible && fixture.app.windows.isEmpty }
            #expect(window.closeReason == .user)
            #expect(fixture.environment.windowFactory.assemblies.isEmpty)
        }

        @Test func valueSuggestionsComeFromSpotlightsValueLists() async throws {
            let spotlight = FakeSpotlight(tagCounts: [SpotlightValueCount(value: "Alex", count: 3), SpotlightValueCount(value: "Sam Lee", count: 5)])
            let boot = SearchVolume(info: VolumeInfo(mountPoint: URL(fileURLWithPath: "/", isDirectory: true), name: "Macintosh HD", fileSystemType: "apfs"),
                                    indexStatus: .enabled)
            let fixture = try await AppTestFixture.make { configuration in
                configuration.spotlight = spotlight
                configuration.suggestionVolumes = StaticVolumeProvider([boot])
            }
            defer { fixture.tearDown() }
            let window = await fixture.app.openWindow(at: .thisMac)
            let tab = try #require(window.activeTab)
            let suggestions = try #require(await fixture.environment.searchSuggestions.valueSuggestions(for: .authors, in: tab))
            #expect(suggestions.map(\.value) == ["\"Sam Lee\"", "Alex"], "most frequent first, values with spaces quoted")
            #expect(suggestions.map(\.count) == [5, 3])
            #expect(spotlight.requests.contains { $0.valueListAttributes == ["kMDItemAuthors"] })
            #expect(await fixture.environment.searchSuggestions.valueSuggestions(for: .size, in: tab) == nil, "only text properties")
        }

        @Test func unindexedScopesLeaveTheValuesToTheField() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let window = try await fixture.openWindow(at: try fixture.folder("Documents"))
            let tab = try #require(window.activeTab)
            #expect(await fixture.environment.searchSuggestions.valueSuggestions(for: .tags, in: tab) == nil)
            #expect(SpotlightSearchSuggestions.suggestions(from: ["b": 1, "a": 1, "c": 4], limit: 2).map(\.value) == ["c", "a"])
        }
    }
}
