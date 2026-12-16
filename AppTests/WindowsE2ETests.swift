import AppKit
import ExplorerBrowserUI
import ExplorerChromeUI
import ExplorerCommands
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// The composition root and the browser windows (TAB-047, TAB-059, plan §4.2 WindowFactory).
    @Suite(.timeLimit(.minutes(2))) struct WindowsE2ETests {
        @Test func theEnvironmentWiresTheContracts() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let app = fixture.app
            #expect(app.dialogs === fixture.dialogs, "the configuration's presenter (the coordinator in the running app)")
            #expect(fixture.environment.commandEnvironment.panels === fixture.environment.panels)
            #expect(fixture.environment.chromeDependencies.addressResolutionHandler != nil, "the address bar performs through the command layer")
            #expect(fixture.environment.commandEnvironment.archiveEncodings != nil)
            #expect(fixture.environment.commandEnvironment.folderSharing != nil)
            #expect(fixture.app.onHistoryCleared != nil)
            #expect(app.sharing === fixture.environment.sharing)
            #expect(app.notifications == nil)
            #expect(app.commands.isHandled(.tabNew))
            #expect(app.commands.isHandled(.debugDumpModelState))
            #expect(app.openRouter.frontmostWindowOnActiveSpace() == nil)
            #expect(fixture.environment.commandEnvironment.textScale === fixture.environment.textScale)
            #expect(fixture.environment.browserEnvironment.imageProvider === fixture.environment.imageProvider)
            let chrome = fixture.environment.chromeDependencies
            #expect(chrome.textScale === fixture.environment.textScale)
            #expect(chrome.imageProvider === fixture.environment.imageProvider)
            #expect(chrome.folderSizes === fixture.environment.folderSizes)
            #expect(chrome.gitSummaries === fixture.environment.gitSummaries)
            #expect(chrome.commandMenuEntries != nil)
            #expect(fixture.environment.browserEnvironment.folderPreviews === fixture.environment.folderPreviews)
            let pane = try #require(chrome.previewPaneFactory?())
            #expect(!pane.registry.providers.isEmpty, "the preview pane gets ExplorerPreview's standard renderers")
            #expect(fixture.environment.commandEnvironment.application is AppApplicationActions)
        }

        @Test func aWindowAppearsWithTabsNavigationBarAndContent() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.file("Documents/Report.txt")
            let window = try await fixture.openWindow(at: fixture.home.appending(component: "Documents", directoryHint: .isDirectory))
            let assembly = try fixture.assembly(of: window)
            let nsWindow = try #require(assembly.window)
            #expect(nsWindow.isVisible)
            #expect(nsWindow.identifier == AppKitApplicationActions.windowIdentifier(for: window.id))
            #expect(nsWindow is ExplorerWindow)
            #expect(window.chrome === assembly.controller)
            #expect(window.preview === assembly.controller, "the window controller hosts the preview pane and forwards Quick Look")
            #expect(fixture.environment.chromeDependencies.quickLook?(window) === assembly.preview)
            #expect(assembly.controller.panes.navigationItem.viewController === assembly.controller.panes.navigationPane,
                    "the panes are installed by the window controller")
            #expect(!assembly.controller.tabStrip.isHidden)
            #expect(assembly.controller.navigationBar.superview != nil)
            await settle()
            let tab = try #require(window.activeTab)
            let browser = try #require(assembly.controller.currentContentViewController as? BrowserViewController)
            #expect(browser.tab === tab)
            #expect(tab.browserView === browser)
            #expect(tab.listedNames == ["Report.txt"])
            #expect(nsWindow.title == "Documents")
        }

        @Test func newTabCloseAndReopen() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let documents = fixture.home.appending(component: "Documents", directoryHint: .isDirectory)
            let window = try await fixture.openWindow(at: documents)
            let assembly = try fixture.assembly(of: window)
            let cache = fixture.environment.browserEnvironment.viewCache
            let first = try #require(window.activeTab)
            let second = window.openTab(at: .appFolder(fixture.home.appending(component: "Downloads", directoryHint: .isDirectory)))
            try await fixture.waitUntilLoaded(second)
            try await eventuallyOnMain(timeout: .seconds(5), "the new tab is shown") {
                (assembly.controller.currentContentViewController as? BrowserViewController)?.tab === second
            }
            #expect(window.tabs.count == 2)
            #expect(cache.liveTabIDs.contains(first.id))
            window.closeTab(second)
            try await eventuallyOnMain(timeout: .seconds(5), "the closed tab's view is released") { !cache.liveTabIDs.contains(second.id) }
            #expect((assembly.controller.currentContentViewController as? BrowserViewController)?.tab === first)
            #expect(fixture.app.reopenClosedItem())
            #expect(window.tabs.count == 2)
            #expect(window.activeTab?.location.folderURL?.lastPathComponent == "Downloads")
        }

        @Test func closingTheLastTabClosesTheWindowAndReleasesItsViews() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let window = try await fixture.openWindow(at: fixture.home)
            let nsWindow = try #require(try fixture.assembly(of: window).window)
            let tab = try #require(window.activeTab)
            window.closeTab(tab)
            #expect(fixture.app.windows.isEmpty)
            #expect(fixture.environment.windowFactory.assembly(for: window.id) == nil)
            try await eventuallyOnMain(timeout: .seconds(5), "the window closes") { !nsWindow.isVisible }
            #expect(!fixture.environment.browserEnvironment.viewCache.liveTabIDs.contains(tab.id))
        }

        @Test func aTabMovedToANewWindowKeepsItsView() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let window = try await fixture.openWindow(at: fixture.home)
            let moved = window.openTab(at: .appFolder(fixture.home.appending(component: "Music", directoryHint: .isDirectory)))
            try await fixture.waitUntilLoaded(moved)
            await settle()
            let controller = fixture.environment.browserEnvironment.viewCache.cachedController(for: moved.id)
            let newWindow = try #require(window.moveTabToNewWindow(moved))
            let newAssembly = try fixture.assembly(of: newWindow)
            try await eventuallyOnMain(timeout: .seconds(5), "the moved tab is shown in the new window") {
                (newAssembly.controller.currentContentViewController as? BrowserViewController)?.tab === moved
            }
            #expect(fixture.environment.browserEnvironment.viewCache.cachedController(for: moved.id) === controller)
            #expect(fixture.app.windows.count == 2)
        }

        @Test func threeWindowsKeepTheirOwnTabs() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let first = try await fixture.openWindow(at: fixture.home.appending(component: "Documents", directoryHint: .isDirectory))
            let second = try await fixture.openWindow(at: fixture.home.appending(component: "Downloads", directoryHint: .isDirectory))
            let third = try await fixture.openWindow(at: fixture.home.appending(component: "Pictures", directoryHint: .isDirectory))
            third.openTab(at: .appFolder(fixture.home))
            #expect(fixture.app.windows.count == 3)
            #expect([first, second, third].map(\.tabs.count) == [1, 1, 2])
            let frames = try [first, second, third].map { try #require(try fixture.assembly(of: $0).window).frame }
            #expect(Set(frames.map(\.origin.x)).count + Set(frames.map(\.origin.y)).count > 2, "new windows cascade")
            #expect(try [first, second, third].allSatisfy { try fixture.assembly(of: $0).window?.isExcludedFromWindowsMenu == false })
        }

        @Test func quickLookGoesThroughTheActiveBrowserView() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let window = try await fixture.openWindow(at: fixture.home)
            await settle()
            let router = try fixture.assembly(of: window).preview
            #expect(router.activeBrowser?.tab === window.activeTab)
            #expect(!router.isQuickLookVisible)
            #expect(!(try fixture.assembly(of: window).controller.isQuickLookVisible), "the window controller asks the router")
        }

        /// TAB-081: Move Tab to New Window on tab 2 of 3 gives a window with the source's size,
        /// 20 pt right of and below the source (the app finds both windows through its registry).
        @Test func moveTabToNewWindowCascadesFromTheSourceWindow() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (window, first) = try await fixture.openKeyWindow(at: try fixture.folder("Documents"))
            let second = window.openTab(at: .appFolder(try fixture.folder("Music")))
            let third = window.openTab(at: .appFolder(try fixture.folder("Movies")), activate: false)
            try await fixture.waitUntilLoaded(second)
            #expect(window.tabs.map(\.id) == [first.id, second.id, third.id])
            let source = try #require(try fixture.assembly(of: window).window)
            let visible = try #require(source.screen ?? NSScreen.main).visibleFrame
            source.setFrame(NSRect(x: visible.minX + 120, y: visible.minY + 140, width: 820, height: 560), display: true)
            let sourceFrame = source.frame
            window.select(second)
            _ = await fixture.environment.menuTarget.perform(.tabMoveToNewWindow)?.value
            try await eventuallyOnMain(timeout: .seconds(5), "a second window") { fixture.app.windows.count == 2 }
            let moved = try #require(fixture.app.windows.first { $0 !== window })
            #expect(moved.tabs.map(\.id) == [second.id])
            #expect(window.tabs.map(\.id) == [first.id, third.id])
            let expected = AppKitApplicationActions.cascadedFrame(from: sourceFrame, in: visible)
            try await eventuallyOnMain(timeout: .seconds(5), "the new window is cascaded from its source") {
                guard let frame = try? fixture.assembly(of: moved).window?.frame else { return false }
                return AppKitApplicationActions.framesMatch(frame, expected)
            }
            let frame = try #require(try fixture.assembly(of: moved).window).frame
            #expect(abs(frame.minX - (sourceFrame.minX + 20)) <= 0.5, "20 pt to the right")
            #expect(abs(frame.maxY - (sourceFrame.maxY - 20)) <= 0.5, "20 pt below")
            #expect(frame.size == sourceFrame.size, "the source's size")
        }

        /// TAB-081: Merge All Windows over windows of 2, 3 and 1 tabs ends with the key window's
        /// tabs first, then the other windows' tabs from the frontmost to the backmost window in
        /// AppKit's window order (not the order the windows were opened or last made key).
        @Test func mergeAllWindowsKeepsTheKeyWindowFirstThenFrontToBack() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let a = try await fixture.openWindow(at: try fixture.folder("Documents"))
            a.openTab(at: .appFolder(try fixture.folder("Documents/A2")))
            let b = try await fixture.openWindow(at: try fixture.folder("Music"))
            b.openTab(at: .appFolder(try fixture.folder("Music/B2")))
            b.openTab(at: .appFolder(try fixture.folder("Music/B3")))
            let c = try await fixture.openWindow(at: try fixture.folder("Movies"))
            #expect([a, b, c].map(\.tabs.count) == [2, 3, 1])
            // Key order (the model's window list): c, b, a. AppKit order: c, a, b.
            try fixture.makeKey(a)
            try fixture.makeKey(b)
            try fixture.makeKey(c)
            await settle(100)
            let nsA = try #require(try fixture.assembly(of: a).window)
            let nsC = try #require(try fixture.assembly(of: c).window)
            nsA.orderFront(nil)
            nsC.makeKeyAndOrderFront(nil)
            fixture.app.keyWindowID = c.id
            await settle(100)
            let nsB = try #require(try fixture.assembly(of: b).window)
            let ordered = fixture.environment.commandEnvironment.application.frontToBackWindowIDs()
            let observable = WindowServer.shows([nsA, nsB, nsC])
            withKnownIssue(WindowServer.unobservableOrder, isIntermittent: true) {
                #expect(ordered == [c.id, a.id, b.id], "the app reads AppKit's window order through its registry")
            } when: { !observable }
            // Merge All Windows takes the key window's tabs, then the other windows' front to back
            // in the order the app reads (AppKit's: a, b when the window server shows the windows).
            let others = observable ? [a, b] : ordered.filter { $0 != c.id }.compactMap { id in [a, b].first { $0.id == id } }
            #expect(others.count == 2)
            let expected = c.tabs.map(\.id) + others.flatMap { $0.tabs.map(\.id) }
            let active = c.activeTab
            _ = await fixture.environment.menuTarget.perform(.tabMergeAllWindows)?.value
            try await eventuallyOnMain(timeout: .seconds(5), "one window") { fixture.app.windows.count == 1 }
            let merged = try #require(fixture.app.windows.first)
            #expect(merged === c, "the key window takes every tab")
            #expect(merged.tabs.map(\.id) == expected, "the key window's tabs, then front to back")
            #expect(merged.activeTab === active, "the key window's active tab stays active")
        }
    }
}
