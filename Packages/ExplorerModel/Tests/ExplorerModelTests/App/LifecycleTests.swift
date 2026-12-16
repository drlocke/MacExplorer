import ExplorerCore
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// Close reasons (TAB-080, TABS-G3), crash recovery (TAB-072), history and memory events, and the
/// Spotlight pause of hidden tabs (TABS-G12).
@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct LifecycleTests {
    // MARK: Close reasons

    @Test func aUserCloseGoesOntoTheReopenStack() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        var closed: [(WindowModel, CloseReason?)] = []
        fixture.app.onWindowClosed = { closed.append(($0, $0.closeReason)) }
        #expect(window.closeReason == nil)
        fixture.app.closeWindow(window)
        #expect(closed.count == 1 && closed[0].1 == .user)
        #expect(tab.closeReason == .user)
        #expect(fixture.app.closedItems.nextIsWindow)
    }

    @Test func aWindowWhoseTabsWereDraggedAwayClosesWithoutAReopenEntry() async throws {
        let fixture = try await ModelFixture.make()
        let target = try await fixture.openWindow(at: "Documents")
        let source = try await fixture.openWindow(at: "Downloads")
        fixture.app.keyWindowID = source.id
        let moved = try #require(source.activeTab)
        var reasons: [CloseReason?] = []
        fixture.app.onWindowClosed = { reasons.append($0.closeReason) }
        fixture.app.move(moved, to: target, at: 0)
        #expect(reasons == [.tabsMovedOut])
        #expect(fixture.app.windows.map(\.id) == [target.id])
        #expect(fixture.app.closedItems.isEmpty, "the tab lives on in the other window")
        #expect(fixture.app.keyWindowID == nil)
        #expect(moved.closeReason == nil, "the moved tab is not closed")
        #expect(fixture.app.stores.session.session.windows.map(\.id) == [target.id])
    }

    @Test func windowsClosedWhileQuittingKeepTheSession() async throws {
        let fixture = try await ModelFixture.make()
        let first = try await fixture.openWindow(at: "Documents")
        let second = try await fixture.openWindow(at: "Downloads")
        var terminationRequests = 0
        fixture.app.onTerminationRequested = { terminationRequests += 1 }
        fixture.app.applicationWillTerminate()
        #expect(fixture.app.isTerminating)
        fixture.app.closeWindow(first)
        fixture.app.closeWindow(second)
        #expect(first.closeReason == .appQuit && second.closeReason == .appQuit)
        #expect(fixture.app.closedItems.isEmpty)
        #expect(fixture.app.stores.session.session.windows.count == 2, "the saved session keeps both windows")
        #expect(terminationRequests == 0)
    }

    @Test func tabsClosedForOtherReasonsStayOffTheReopenStack() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let extra = window.openTab(at: fixture.location("Downloads"))
        let other = window.openTab(at: fixture.location("Music"))
        window.closeTab(extra, reason: .system)
        #expect(extra.closeReason == .system)
        #expect(fixture.app.closedItems.isEmpty)
        window.closeTab(other)
        #expect(other.closeReason == .user)
        #expect(fixture.app.closedItems.next != nil && !fixture.app.closedItems.nextIsWindow)
    }

    // MARK: TAB-072

    @Test func theCrashRecoveryBannerReopensTheWindowsFromLastTime() async throws {
        try await LocalizationOverride.$language.withValue("en") {
            let fixture = try await ModelFixture.make()
            for folder in ["Documents", "Music"] { try fixture.temp.createFolder("root/Users/alex/" + folder) }
            _ = await fixture.app.restoreSession(launch: .normal, shiftHeld: false, appVersion: "1.0")
            for window in fixture.app.windows { fixture.app.closeWindow(window, reason: .system) }
            _ = try await fixture.openWindow(at: "Documents")
            _ = try await fixture.openWindow(at: "Music")
            fixture.app.saveSessionSynchronously()
            // The process ends without a clean exit; the next launch does not restore by itself.
            let relaunched = await ModelTestHarness.makeApp(fakes: fixture.fakes, storeDirectory: fixture.temp.url("store"),
                                                            settings: [AppSettings.Keys.generalReopenWindows.name: .string("never")])
            defer { relaunched.tearDown() }
            let offers = await relaunched.restoreSession(launch: .normal, shiftHeld: false, appVersion: "1.0")
            #expect(offers)
            #expect(relaunched.windows.count == 1, "the start window")
            #expect(relaunched.canReopenPreviousSession)
            #expect(relaunched.offerReopenAfterCrash())
            let tab = try #require(relaunched.windows.first?.activeTab)
            let banner = try #require(tab.banner)
            #expect(banner.text == "MacExplorer quit unexpectedly. Do you want to reopen the windows from last time?")
            #expect(banner.isPersistent)
            #expect(banner.actions.map(\.title) == ["Reopen Windows", "Ignore"])
            #expect(banner.actions.first?.isDefault == true)
            fixture.scheduler.advance(by: TabModel.bannerDuration * 3)
            #expect(tab.banner != nil, "a banner that asks for a choice has no time limit")
            #expect(await tab.performBannerAction(AppModel.CrashRecoveryAction.reopen))
            #expect(tab.banner == nil)
            let names = Set(relaunched.windows.compactMap { $0.activeTab?.location.folderURL?.lastPathComponent })
            #expect(names == ["Documents", "Music"], "the untouched start window was replaced")
            #expect(await relaunched.reopenPreviousSession() == 0, "reopening twice opens nothing new")
        }
    }

    @Test func ignoringTheCrashRecoveryBannerOpensNothing() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        var chosen: [String] = []
        tab.showBanner(NavigationBanner(text: "Question", actions: [NavigationBanner.Action(id: "a", title: "A"),
                                                                   NavigationBanner.Action(id: "b", title: "B")])) { chosen.append($0) }
        #expect(await !tab.performBannerAction("unknown"))
        #expect(await tab.performBannerAction("b"))
        #expect(chosen == ["b"])
        #expect(tab.banner == nil)
        #expect(await !tab.performBannerAction("a"), "the banner is gone")
        tab.showBanner("Informational")
        #expect(tab.banner?.isPersistent == false)
        fixture.scheduler.advance(by: TabModel.bannerDuration)
        #expect(tab.banner == nil, "informational banners still close after 5 s")
    }

    // MARK: History and memory events

    @Test func clearingHistoryNotifiesEveryListener() async throws {
        let fixture = try await ModelFixture.make()
        var hookCalls = 0
        var events = 0
        fixture.app.onHistoryCleared = { hookCalls += 1 }
        let token = fixture.app.addObserver { event in
            if case .historyCleared = event { events += 1 }
        }
        fixture.app.clearHistory()
        #expect(hookCalls == 1)
        #expect(events == 1)
        token.cancel()
    }

    @Test func memoryPressureIsPublishedToTheViews() async throws {
        let fixture = try await ModelFixture.make()
        var levels: [MemoryPressureLevel] = []
        let token = fixture.app.addObserver { event in
            if case .memoryPressure(let level) = event { levels.append(level) }
        }
        fixture.app.resources.handle(memoryLevel: .warning)
        fixture.app.resources.handle(memoryLevel: .warning)
        fixture.app.resources.handle(memoryLevel: .critical)
        fixture.app.resources.handle(memoryLevel: .normal)
        #expect(levels == [.warning, .critical, .normal])
        #expect(fixture.app.resources.backgroundViewLimit == TabActivityController.backgroundViewLimit)
        token.cancel()
    }

    @Test func discardedBackgroundModelsReloadOnlyWhenTheirTabIsShown() async throws {
        let fixture = try await ModelFixture.make()
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        fixture.files(["c.txt"], in: "Downloads")
        let window = try await fixture.openWindow(at: "Documents")
        let first = try #require(window.activeTab)
        let second = window.openTab(at: fixture.location("Downloads"))
        try await fixture.waitUntilLoaded(second)
        fixture.app.resources.handle(memoryLevel: .critical)
        let directory = try #require(first.directory)
        #expect(directory.isDiscarded, "the background tab lost its model")
        fixture.app.resources.handle(memoryLevel: .normal)
        #expect(directory.isDiscarded, "back at normal nothing reloads by itself")
        window.select(first)
        try await eventuallyOnMain("the shown tab reloads") { !directory.isDiscarded && directory.table.count == 2 }
    }

    // MARK: TABS-G12

    @Test func spotlightUpdatesPauseWhileNoSearchIsVisible() async throws {
        let fixture = try await ModelFixture.make()
        let control = fixture.fakes.spotlightControl
        let window = try await fixture.openWindow(at: "Documents")
        let folder = try #require(window.activeTab)
        #expect(control.isPaused, "a folder tab needs no live queries")
        let search = window.openTab(at: .search(SearchRequest(query: "report", scope: fixture.location("Documents"))))
        try await eventuallyOnMain("a visible search resumes the updates") { !control.isPaused }
        window.select(folder)
        #expect(control.isPaused)
        window.select(search)
        #expect(!control.isPaused)
        window.setVisibility(visible: false, miniaturized: true)
        fixture.scheduler.advance(by: TabActivityController.demotionDelay)
        #expect(control.isPaused, "a minimized window's search is warm: updates pause")
    }
}
