import ExplorerCore
import ExplorerModelTestSupport
import ExplorerStores
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// NAV-141, NAV-151: the recent-items refreshes (Go ▸ Recent Folders, frequent folders, Home ▸
/// Recent) leave privacy-protected folders alone until Full Disk Access is granted or a tab
/// listed a folder of that protected root; from then on deleted and renamed entries there are
/// noticed again.
@MainActor
@Suite("Recent items background access", .timeLimit(.minutes(3))) struct BackgroundAccessTests {
    private func names(_ folders: [RecentItemsStore.RecentFolder], among wanted: Set<String>) -> [String] {
        folders.map(\.url.lastPathComponent).filter { wanted.contains($0) }
    }

    @Test func fullDiskAccessLetsRecentFoldersDropDeletedProtectedFolders() async throws {
        let fixture = try await ModelFixture.make()
        let recent = fixture.app.stores.recentItems
        let reports = try fixture.realFolder("Documents/Reports")
        let plain = try fixture.realFolder("Projects/Plain")
        #expect(await recent.recordNavigation(to: reports, origin: .user))
        #expect(await recent.recordNavigation(to: plain, origin: .user))
        #expect(recent.backgroundAccess == .unprotectedOnly, "nothing protected before the probe answers")
        try FileManager.default.removeItem(at: reports)
        try FileManager.default.removeItem(at: plain)

        // Without access the protected entry is not resolved and keeps its last known path; the
        // unprotected one is gone.
        #expect(names(await recent.recentFolders(), among: ["Reports", "Plain"]) == ["Reports"])

        // The Full Disk Access probe answers on activation.
        fixture.fakes.privacy.setFullDiskAccess(.granted)
        fixture.app.applicationDidBecomeActive()
        try await eventuallyOnMain("the probe answers") { fixture.app.fullDiskAccess == .granted }
        #expect(recent.backgroundAccess.hasFullDiskAccess)
        #expect(fixture.app.backgroundAccess == recent.backgroundAccess)
        #expect(names(await recent.recentFolders(), among: ["Reports", "Plain"]).isEmpty, "the deleted folder is gone the next time the menu opens")

        // Access that is taken away again applies too.
        fixture.fakes.privacy.setFullDiskAccess(.denied)
        fixture.app.applicationDidBecomeActive()
        try await eventuallyOnMain("the probe answers") { fixture.app.fullDiskAccess == .denied }
        #expect(!recent.backgroundAccess.hasFullDiskAccess)
    }

    @Test func aListedProtectedFolderOpensItsRootForTheRefreshes() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fakes.privacy.setFullDiskAccess(.denied)
        fixture.app.applicationDidBecomeActive()
        try await eventuallyOnMain("the probe answers") { fixture.app.fullDiskAccess == .denied }
        let recent = fixture.app.stores.recentItems
        let reports = try fixture.realFolder("Documents/Reports")
        let setup = try fixture.realFolder("Downloads/Setup")
        #expect(await recent.recordNavigation(to: reports, origin: .user))
        #expect(await recent.recordNavigation(to: setup, origin: .user))
        try FileManager.default.removeItem(at: reports)
        try FileManager.default.removeItem(at: setup)
        #expect(names(await recent.recentFolders(), among: ["Reports", "Setup"]) == ["Setup", "Reports"])

        // An unprotected folder opens no root.
        _ = try await fixture.openWindow(at: "")
        #expect(fixture.app.openedProtectedRoots.isEmpty)

        // A tab lists Documents: the system asked for consent, so its root counts as opened.
        _ = try await fixture.openWindow(at: "Documents")
        let documents = PrivacyProtectedLocations.canonicalPath(fixture.home + "/Documents")
        try await eventuallyOnMain("the root counts as opened") { fixture.app.openedProtectedRoots == [documents] }
        #expect(recent.backgroundAccess.openedRoots == [documents])
        #expect(!recent.backgroundAccess.hasFullDiskAccess)
        // Folders under Documents are resolved again; Downloads stays untouched.
        #expect(names(await recent.recentFolders(), among: ["Reports", "Setup"]) == ["Setup"])

        // A folder deeper inside the same root changes nothing.
        try fixture.realFolder("Documents/Inner")
        _ = try await fixture.openWindow(at: "Documents/Inner")
        #expect(fixture.app.openedProtectedRoots == [documents])
    }

    @Test func refreshesRecordNoResolutionOfAProtectedFolder() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fakes.privacy.setFullDiskAccess(.denied)
        let recorder = RecordingBookmarkResolver()
        let app = await ModelTestHarness.makeApp(fakes: fixture.fakes, storeDirectory: fixture.temp.url("recorded-store"), bookmarks: recorder)
        defer { app.tearDown() }
        app.applicationDidBecomeActive()
        try await eventuallyOnMain("the probe answers") { app.fullDiskAccess == .denied }
        _ = app.stores.settings.set(.windows10, for: AppSettings.Keys.navigationPaneLayout)
        try await eventuallyOnMain("the layout applies") { app.settings[AppSettings.Keys.navigationPaneLayout] == .windows10 }
        let recent = app.stores.recentItems
        let reports = try fixture.realFolder("Documents/Reports")
        let plain = try fixture.realFolder("Projects/Plain")
        for folder in [reports, plain] {
            #expect(await recent.recordNavigation(to: folder, origin: .user))
            #expect(await recent.recordFolderVisit(folder, origin: .user))
        }
        let protectedPath = Location.normalizedPath(reports.modelPath)
        func touchedProtected() -> Bool {
            recorder.resolutions.contains { PrivacyProtectedLocations.canonicalPath($0.path) == PrivacyProtectedLocations.canonicalPath(protectedPath) }
        }

        // Go ▸ Recent Folders and the Dock menu read the recent folders.
        _ = await recent.recentFolders()
        // Home: frequent folders and recent files.
        let window = await app.openWindow(at: .home)
        let homeTab = try #require(window.activeTab)
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout, "Home loads") { homeTab.directory?.loadState == .loaded }
        _ = await recent.frequentFolders(limit: 20)
        _ = await recent.recentFiles(merging: [], limit: 20)
        // The navigation pane's frequent folders (Windows 10 layout).
        let tree = NavigationTreeModel(app: app)
        await tree.waitUntilReady()
        try await eventuallyAsyncOnMain("an unprotected folder is resolved") {
            recorder.resolutions.contains { PrivacyProtectedLocations.canonicalPath($0.path) == PrivacyProtectedLocations.canonicalPath(plain.modelPath) }
        }
        await fixture.settle()
        #expect(!touchedProtected(), "no refresh resolves a folder in Documents: \(recorder.resolutions.map(\.path))")
        #expect(app.openedProtectedRoots.isEmpty, "Home is no protected root")

        // With Full Disk Access the same refresh resolves it.
        fixture.fakes.privacy.setFullDiskAccess(.granted)
        app.applicationDidBecomeActive()
        try await eventuallyOnMain("the probe answers") { app.fullDiskAccess == .granted }
        _ = await recent.recentFolders()
        #expect(touchedProtected())
        tree.tearDown()
    }
}
