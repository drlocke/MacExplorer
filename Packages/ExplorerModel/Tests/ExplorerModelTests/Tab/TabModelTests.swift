import ExplorerCore
import ExplorerFileSystem
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct TabModelTests {
    // MARK: Navigation and history (NAV-081, NAV-082)

    @Test func navigationPushesHistoryAndBackRestoresTheSelection() async throws {
        let fixture = try await ModelFixture.make()
        fixture.files(["a.txt", "b.txt", "c.txt"], in: "Documents")
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Sub")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        #expect(tab.contents.snapshot.count == 4)
        tab.selection.select(fixture.id("Documents/b.txt"))

        #expect(await tab.navigate(to: fixture.location("Documents/Sub")) == .committed)
        #expect(tab.canGoBack)
        #expect(tab.history.back.count == 1)
        #expect(tab.selection.isEmpty)

        #expect(await tab.goBack() == .committed)
        try await fixture.waitUntilLoaded(tab)
        #expect(tab.location.isSameLocation(as: fixture.location("Documents")))
        try await eventuallyOnMain { tab.selection.selectedIDs == [fixture.id("Documents/b.txt")] }
        #expect(tab.canGoForward)

        #expect(await tab.goForward() == .committed)
        #expect(tab.location.isSameLocation(as: fixture.location("Documents/Sub")))
    }

    @Test func upSelectsTheChildTheUserCameFrom() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Projects")
        let window = try await fixture.openWindow(at: "Documents/Projects")
        let tab = try #require(window.activeTab)
        let browser = RecordingBrowserViewController()
        tab.browserView = browser

        #expect(await tab.goUp() == .committed)
        try await fixture.waitUntilLoaded(tab)
        #expect(tab.location.isSameLocation(as: fixture.location("Documents")))
        try await eventuallyOnMain { tab.selection.selectedIDs == [fixture.id("Documents/Projects")] }
        #expect(browser.revealed.contains { $0.position == .centered && $0.items == [fixture.id("Documents/Projects")] })
    }

    @Test func navigatingToTheShownLocationRefreshesWithoutAHistoryEntry() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let listed = fixture.fileSystem.callCount("list")
        #expect(await tab.navigate(to: fixture.location("Documents")) == .refreshed)
        #expect(tab.history.back.isEmpty)
        try await eventuallyOnMain { fixture.fileSystem.callCount("list") > listed }
    }

    @Test func columnFiltersBelongToTheHistoryEntry() async throws {
        let fixture = try await ModelFixture.make()
        fixture.files(["a.txt", "b.png"], in: "Documents")
        fixture.fileSystem.addFolder(fixture.home + "/Pictures")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        tab.contents.settings.kindFilter = [.picture]
        let filter = ColumnFilterSelection(key: .type, selectedBuckets: ["Document"])
        tab.columnFilters = [filter]
        #expect(tab.contents.settings.columnFilters == [filter])

        _ = await tab.navigate(to: fixture.location("Pictures"))
        #expect(tab.contents.settings.columnFilters.isEmpty)

        _ = await tab.goBack()
        try await fixture.waitUntilLoaded(tab)
        #expect(tab.contents.settings.columnFilters == [filter])
    }

    @Test func virtualLocationsAreNormalHistoryEntries() async throws {
        let fixture = try await ModelFixture.make()
        let provider = FakeLocationProvider(identifier: "virtual") { location in
            switch location {
            case .home, .thisMac, .trash: true
            default: false
            }
        }
        fixture.app.locationProviders.register(provider)
        let window = await fixture.app.openWindow(at: .home)
        let tab = try #require(window.activeTab)
        try await fixture.waitUntilLoaded(tab)
        _ = await tab.navigate(to: .thisMac)
        _ = await tab.navigate(to: .trash)
        _ = await tab.goBack()
        #expect(tab.location == .thisMac)
        _ = await tab.goBack()
        #expect(tab.location == .home)
    }

    // MARK: Loading (NAV-022, NAV-154)

    @Test func stopKeepsTheDeliveredItemsAndLaterNavigationsSupersedeEarlierOnes() async throws {
        let fixture = try await ModelFixture.make()
        fixture.files((0..<30).map { "file\($0).txt" }, in: "Big")
        fixture.fileSystem.addFolder(fixture.home + "/Other")
        let window = try await fixture.openWindow(at: "Other")
        let tab = try #require(window.activeTab)
        let gate = fixture.fileSystem.holdListing(of: fixture.home + "/Big")

        let first = Task { await tab.navigate(to: fixture.location("Big")) }
        try await eventuallyOnMain { tab.isNavigating }
        #expect(tab.location.isSameLocation(as: fixture.location("Big")))
        let second = await tab.navigate(to: fixture.location("Other"))
        #expect(second == .committed)
        gate.open()
        #expect(await first.value == .superseded)
        #expect(tab.location.isSameLocation(as: fixture.location("Other")))
    }

    @Test func stopWhileLoadingEndsTheLoad() async throws {
        let fixture = try await ModelFixture.make()
        fixture.files(["a.txt"], in: "Slow")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let gate = fixture.fileSystem.holdListing(of: fixture.home + "/Slow")
        let navigation = Task { await tab.navigate(to: fixture.location("Slow")) }
        try await eventuallyOnMain { tab.directory?.loadState.isLoading == true && tab.isNavigating }
        tab.stop()
        #expect(!tab.isNavigating)
        #expect(tab.directory?.loadState == .stopped)
        gate.open()
        _ = await navigation.value
    }

    // MARK: Failures (NAV-150, NAV-151)

    @Test func unavailableLocationRollsBackWithTheSheet() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let missing = Location.folderLocation(URL(filePath: "/Volumes/Gone/Folder", directoryHint: .isDirectory))

        let outcome = await tab.navigate(to: missing)
        guard case .rolledBack = outcome else {
            Issue.record("expected a rollback, got \(outcome)")
            return
        }
        #expect(tab.location.isSameLocation(as: fixture.location("Documents")))
        #expect(tab.history.back.isEmpty)
        let call = try #require(fixture.dialogs.calls.first { $0.name == "showLocationUnavailable" })
        guard case .showLocationUnavailable(let request, _) = call else { return }
        LocalizationOverride.withLanguage("en") {
            #expect(NavigationTexts.unavailableTitle == "Location is not available")
        }
        #expect(request.message.contains("/Volumes/Gone/Folder"))
        #expect(!request.offersReconnect)
    }

    @Test func tryAgainRunsTheNavigationAgain() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        fixture.dialogs.locationUnavailableChoice = .tryAgain
        fixture.dialogs.onCall = { call in
            guard case .showLocationUnavailable = call else { return }
            // The volume came back while the sheet was shown; the answer stays Try Again.
            fixture.fileSystem.addFolder(fixture.home + "/Later")
        }
        let missing = fixture.location("Later")
        _ = await tab.navigate(to: missing)
        try await eventuallyOnMain { tab.location.isSameLocation(as: missing) && tab.directory?.loadState == .loaded }
        #expect(fixture.dialogs.callNames.filter { $0 == "showLocationUnavailable" }.count == 1)
    }

    @Test func privacyDenialShowsThePlaceholderWithoutAlert() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Private")
        fixture.fileSystem.setListingError(ExplorerError(.privacyDenied, url: fixture.url("Private")), for: fixture.home + "/Private")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let outcome = await tab.navigate(to: fixture.location("Private"))
        guard case .failed(let failure) = outcome else {
            Issue.record("expected a placeholder, got \(outcome)")
            return
        }
        #expect(failure.kind == .privacyDenied)
        guard case .privacyDenied(let message, let button)? = tab.placeholder else {
            Issue.record("missing placeholder")
            return
        }
        LocalizationOverride.withLanguage("en") {
            #expect(NavigationTexts.privacyPlaceholder == "MacExplorer needs permission to show this folder.")
        }
        #expect(!message.isEmpty && !button.isEmpty)
        #expect(!fixture.dialogs.callNames.contains("showAlert"))
        await tab.openPrivacySettings()
        #expect(fixture.fakes.privacy.openedCategories.count == 1)
    }

    @Test func blockedAncestorShowsTheAccessDeniedSheet() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Locked")
        let blocked = fixture.home + "/Locked/Inner"
        fixture.fileSystem.setListingError(ExplorerError(.accessDenied, url: URL(filePath: blocked)), for: blocked)
        fixture.fileSystem.setItemError(ExplorerError(.accessDenied), for: blocked)
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let outcome = await tab.navigate(to: .folderLocation(URL(filePath: blocked, directoryHint: .isDirectory)))
        guard case .rolledBack(let failure) = outcome, case .ancestorDenied(let ancestor) = failure.kind else {
            Issue.record("expected the ancestor sheet, got \(outcome)")
            return
        }
        #expect(ancestor.modelPath == fixture.home + "/Locked")
        #expect(fixture.dialogs.callNames.contains("showAccessDenied"))
    }

    @Test func newTabAtAMissingLocationShowsTheEmptyState() async throws {
        let fixture = try await ModelFixture.make()
        let window = await fixture.app.openWindow(at: fixture.location("Nowhere"))
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain { tab.placeholder != nil }
        guard case .unavailable(let title, _, let offersReconnect)? = tab.placeholder else {
            Issue.record("expected the unavailable empty state")
            return
        }
        #expect(!title.isEmpty)
        #expect(!offersReconnect)
        #expect(!fixture.dialogs.callNames.contains("showLocationUnavailable"))
    }

    @Test func aCloudOnlyFolderInABackgroundTabLoadsWhenTheTabIsShown() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fileSystem.addCloudOnlyFolder(fixture.home + "/Cloud")
        fixture.fileSystem.addFile(fixture.home + "/Cloud/a.txt")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = window.openTab(at: fixture.location("Cloud"), activate: false)
        try await eventuallyOnMain("the tab says where the folder is") { tab.placeholder?.isFailure == true }
        #expect(fixture.fileSystem.isCloudOnly(fixture.home + "/Cloud"))
        window.select(tab)
        try await eventuallyOnMain("the listing is loaded") { tab.contents.snapshot.count == 1 }
        #expect(tab.placeholder == nil)
        #expect(fixture.fileSystem.loadedCloudFolderPaths == [fixture.home + "/Cloud"])
    }

    // MARK: Missing history entries (NAV-084)

    @Test func backSkipsDeletedEntriesWithABanner() async throws {
        let fixture = try await ModelFixture.make()
        for name in ["A", "B", "C"] { fixture.fileSystem.addFolder(fixture.home + "/" + name) }
        let window = try await fixture.openWindow(at: "A")
        let tab = try #require(window.activeTab)
        _ = await tab.navigate(to: fixture.location("B"))
        _ = await tab.navigate(to: fixture.location("C"))
        fixture.fileSystem.remove(fixture.home + "/B")

        #expect(await tab.goBack() == .committed)
        #expect(tab.location.isSameLocation(as: fixture.location("A")))
        let banner = try #require(tab.banner)
        LocalizationOverride.withLanguage("en") {
            #expect(NavigationTexts.noLongerExists(name: "B") == "“B” no longer exists.")
        }
        #expect(banner.text.contains("B"))
        #expect(tab.history.back.isEmpty)
        fixture.scheduler.advance(by: TabModel.bannerDuration + 0.1)
        #expect(tab.banner == nil)
    }

    // MARK: Identity (NAV-152, TAB-022)

    @Test func renamedFolderIsFollowedWithoutHistoryEntry() async throws {
        let fixture = try await ModelFixture.make()
        fixture.files(["x.txt"], in: "Old")
        let window = try await fixture.openWindow(at: "Old")
        let tab = try #require(window.activeTab)
        tab.selection.select(fixture.id("Old/x.txt"))
        try await eventuallyOnMain { fixture.fakes.watcher.identitySubscriptionCount(for: fixture.home + "/Old") == 1 }
        fixture.fileSystem.move(fixture.home + "/Old", to: fixture.home + "/New")

        fixture.fakes.watcher.sendIdentity(.renamed(fixture.url("New")), for: fixture.home + "/Old")
        try await eventuallyOnMain { tab.location.isSameLocation(as: fixture.location("New")) }
        try await fixture.waitUntilLoaded(tab)
        #expect(tab.history.back.isEmpty)
        #expect(tab.titleInfo.baseTitle == "New")
        try await eventuallyOnMain { tab.selection.selectedIDs == [fixture.id("New/x.txt")] }
    }

    @Test func deletedFolderGoesToTheNearestAncestorWithABanner() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Deep/Inner")
        let window = try await fixture.openWindow(at: "Documents/Deep/Inner")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain { fixture.fakes.watcher.identitySubscriptionCount(for: fixture.home + "/Documents/Deep/Inner") == 1 }
        fixture.fileSystem.remove(fixture.home + "/Documents/Deep")
        fixture.fakes.watcher.sendIdentity(.deleted, for: fixture.home + "/Documents/Deep/Inner")
        try await eventuallyOnMain { tab.location.isSameLocation(as: fixture.location("Documents")) }
        #expect(tab.banner?.text.contains("Inner") == true)
        #expect(window.tabs.count == 1)
    }

    @Test func unmountedVolumeSendsTheTabToThisMac() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Documents")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain { fixture.fakes.watcher.identitySubscriptionCount(for: fixture.home + "/Documents") == 1 }
        fixture.fakes.watcher.sendIdentity(.volumeUnmounted, for: fixture.home + "/Documents")
        try await eventuallyOnMain { tab.location == .thisMac }
    }

    // MARK: Per-tab state (TAB-009, TAB-023)

    @Test func duplicateTabCopiesHistoryAndSharesTheDirectoryModel() async throws {
        let fixture = try await ModelFixture.make()
        for name in ["A", "B", "C", "D"] { fixture.fileSystem.addFolder(fixture.home + "/" + name) }
        let window = try await fixture.openWindow(at: "A")
        let source = try #require(window.activeTab)
        for name in ["B", "C", "D"] { _ = await source.navigate(to: fixture.location(name)) }
        #expect(source.history.back.count == 3)

        let copy = window.duplicateTab(source)
        try await fixture.waitUntilLoaded(copy)
        #expect(copy.id != source.id)
        #expect(window.tabs.firstIndex { $0 === copy } == 1)
        #expect(window.activeTab === copy)
        #expect(copy.history.back.map(\.location) == source.history.back.map(\.location))
        #expect(copy.directory === source.directory)
        #expect(fixture.app.directoryModels.count == 1)

        _ = await copy.goBack()
        #expect(source.location.isSameLocation(as: fixture.location("D")))
        #expect(source.history.back.count == 3)
    }

    @Test func twoTabsKeepIndependentHistoriesAndSelections() async throws {
        let fixture = try await ModelFixture.make()
        fixture.files(["1.txt", "2.txt"], in: "A")
        fixture.files(["3.txt"], in: "B")
        let window = try await fixture.openWindow(at: "A")
        let first = try #require(window.activeTab)
        first.selection.select(fixture.id("A/1.txt"))
        let second = window.openTab(at: fixture.location("B"))
        try await fixture.waitUntilLoaded(second)
        second.selection.select(fixture.id("B/3.txt"))
        for _ in 0..<10 {
            window.select(first)
            window.select(second)
        }
        #expect(first.selection.selectedIDs == [fixture.id("A/1.txt")])
        #expect(second.selection.selectedIDs == [fixture.id("B/3.txt")])
        #expect(first.location.isSameLocation(as: fixture.location("A")))
    }

    @Test func viewSettingsArePerFolderNotPerTab() async throws {
        let fixture = try await ModelFixture.make()
        fixture.files(["a.txt"], in: "X")
        let window = try await fixture.openWindow(at: "X")
        let first = try #require(window.activeTab)
        let second = window.openTab(at: fixture.location("X"))
        try await fixture.waitUntilLoaded(second)
        try await eventuallyOnMain { first.resolvedView.context != nil && second.resolvedView.context != nil }
        first.updateView { $0.setLayout(.largeIcons) }
        #expect(first.viewSettings.checkedLayout == .largeIcons)
        try await eventuallyOnMain { second.viewSettings.checkedLayout == .largeIcons }
        #expect(first.directory === second.directory)
    }

    // MARK: Make state (session)

    @Test func stateCapturesTheViewStateAndTheSearch() async throws {
        let fixture = try await ModelFixture.make()
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        tab.selection.select(fixture.id("Documents/a.txt"))
        let state = tab.makeState()
        #expect(state.id == tab.id)
        #expect(state.history.current.viewState.selection == [fixture.id("Documents/a.txt")])
        #expect(state.cachedTitle == "Documents")
    }
}
