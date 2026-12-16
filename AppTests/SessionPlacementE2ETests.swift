import AppKit
import ExplorerBrowserUI
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// TAB-070 beyond tabs and histories: after a quit and a relaunch the windows come back at
    /// their frames, a zoomed window zoomed, and each tab with its selection and scroll position.
    @Suite(.timeLimit(.minutes(2))) struct SessionPlacementE2ETests {
        /// Two environments on the same root, one after the other (a quit and a relaunch).
        final class Relaunch {
            let directory: TemporaryDirectory
            let home: URL
            let pasteboard = TestPasteboard()

            init() throws {
                directory = try TemporaryDirectory(prefix: "MacExplorerSessionPlacement")
                home = directory.url.appending(components: "Users", "alex", directoryHint: .isDirectory)
                for name in ["Desktop", "Documents", "Downloads", "Music"] {
                    try FileManager.default.createDirectory(at: home.appending(component: name, directoryHint: .isDirectory), withIntermediateDirectories: true)
                }
            }

            func environment() async -> AppEnvironment {
                let configuration = AppConfiguration.testing(root: directory.url, home: home, pasteboard: pasteboard.pasteboard,
                                                             accessibility: AccessibilityEnvironmentFactory.fixed(), menuPopper: RecordingMenuPopper())
                let environment = await AppEnvironment.make(configuration)
                environment.windowFactory.activateApplication = {}
                environment.panels.showsWindows = false
                return environment
            }

            /// Quits: the session is written as by `applicationWillTerminate` (with the window
            /// order of the screen), the windows close.
            /// The quit environment is torn down completely (its windows close as part of the
            /// quit and leave the session untouched), so nothing of it (folder watchers, tasks)
            /// is counted in the relaunch.
            func quit(_ environment: AppEnvironment) {
                environment.willTerminate()
                close(environment)
            }

            func close(_ environment: AppEnvironment) {
                let windows = environment.windowFactory.assemblies.values.compactMap(\.window)
                environment.tearDown()
                for window in windows { window.close() }
            }
        }

        /// A frame inside the main screen's visible area.
        static func frame(offset: CGFloat) -> NSRect {
            let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            return NSRect(x: visible.minX + 40 + offset, y: visible.minY + 40 + offset, width: min(820, visible.width - 120), height: min(520, visible.height - 120))
        }

        static func close(_ a: NSRect, _ b: NSRect) -> Bool {
            abs(a.minX - b.minX) <= 0.5 && abs(a.minY - b.minY) <= 0.5 && abs(a.width - b.width) <= 0.5 && abs(a.height - b.height) <= 0.5
        }

        @Test func framesZoomSelectionsAndScrollPositionsComeBack() async throws {
            let relaunch = try Relaunch()
            let documents = relaunch.home.appending(component: "Documents", directoryHint: .isDirectory)
            let music = relaunch.home.appending(component: "Music", directoryHint: .isDirectory)
            for index in 1...120 {
                try Data("file \(index)".utf8).write(to: documents.appending(component: String(format: "File %03d.txt", index)))
            }
            try Data("song".utf8).write(to: music.appending(component: "Song.m4a"))
            let selected = documents.appending(component: "File 040.txt")
            let scrolledTo = documents.appending(component: "File 090.txt")

            // The first run: two windows, one moved to a frame, one zoomed; a selection and a scroll position.
            let first = await relaunch.environment()
            _ = first.app.stores.session.recordLaunch(version: "1")
            let documentsWindow = await first.app.openWindow(at: .appFolder(documents))
            let documentsTab = try #require(documentsWindow.activeTab)
            try await eventuallyOnMain(timeout: .seconds(10), "the folder is listed") { documentsTab.contents.snapshot.count == 120 }
            let nsDocuments = try #require(first.windowFactory.assembly(for: documentsWindow.id)?.window)
            let frame = Self.frame(offset: 0)
            nsDocuments.setFrame(frame, display: true)
            try await eventuallyOnMain(timeout: .seconds(5), "the frame is recorded") {
                documentsWindow.placements.mostRecent.map { abs($0.size.width - nsDocuments.frame.width) <= 0.5 && abs($0.size.height - nsDocuments.frame.height) <= 0.5 } ?? false
            }
            let recordedFrame = nsDocuments.frame
            documentsTab.selection.setSelection([ItemID(url: selected)])
            let browser = try #require(first.browserEnvironment.viewCache.cachedController(for: documentsTab.id))
            browser.reveal([ItemID(url: scrolledTo)], selects: false, position: .top)
            try await eventuallyOnMain(timeout: .seconds(5), "the list scrolled") { browser.scrollAnchor.map { $0.itemID != ItemID(url: documents.appending(component: "File 001.txt")) } ?? false }
            let anchor = try #require(browser.scrollAnchor)

            let musicWindow = await first.app.openWindow(at: .appFolder(music))
            let nsMusic = try #require(first.windowFactory.assembly(for: musicWindow.id)?.window)
            nsMusic.setFrame(Self.frame(offset: 60), display: true)
            nsMusic.zoom(nil)
            try await eventuallyOnMain(timeout: .seconds(5), "the zoom is recorded") {
                nsMusic.isZoomed && musicWindow.placements.mostRecent?.isZoomed == true
            }
            // The Documents window is ordered in front again without becoming key (the order
            // on screen, not the order of opening, is what the session keeps).
            nsDocuments.orderFront(nil)
            withKnownIssue(WindowServer.unobservableOrder, isIntermittent: true) {
                #expect(first.windowFactory.windowIDsFrontToBack.first == documentsWindow.id, "Documents is the front window on screen")
            } when: { !WindowServer.shows([nsDocuments, nsMusic]) }
            relaunch.quit(first)

            // The relaunch.
            let second = await relaunch.environment()
            defer { relaunch.close(second) }
            _ = await second.app.restoreSession(launch: .normal, shiftHeld: false, appVersion: "1")
            #expect(second.app.windows.count == 2)
            let restoredDocuments = try #require(second.app.windows.first { $0.activeTab?.location.folderURL?.lastPathComponent == "Documents" })
            let restoredMusic = try #require(second.app.windows.first { $0.activeTab?.location.folderURL?.lastPathComponent == "Music" })
            let nsRestoredDocuments = try #require(second.windowFactory.assembly(for: restoredDocuments.id)?.window)
            let nsRestoredMusic = try #require(second.windowFactory.assembly(for: restoredMusic.id)?.window)
            #expect(Self.close(nsRestoredDocuments.frame, recordedFrame), "\(nsRestoredDocuments.frame) == \(recordedFrame)")
            try await eventuallyOnMain(timeout: .seconds(5), "the zoomed window is zoomed") { nsRestoredMusic.isZoomed }
            let restoredTab = try #require(restoredDocuments.activeTab)
            try await eventuallyOnMain(timeout: .seconds(10), "the selection comes back") {
                restoredTab.selection.selectedItems.map(\.url.lastPathComponent) == ["File 040.txt"]
            }
            let restoredBrowser = try #require(second.browserEnvironment.viewCache.cachedController(for: restoredTab.id))
            try await eventuallyOnMain(timeout: .seconds(10), "the scroll position comes back") { restoredBrowser.scrollAnchor?.itemID == anchor.itemID }
            // The windows come back in z-order: Documents in front of Music, in the model and on
            // screen.
            #expect(second.app.windows.map(\.id) == [restoredDocuments.id, restoredMusic.id], "the model's order is front to back")
            withKnownIssue(WindowServer.unobservableOrder, isIntermittent: true) {
                #expect(second.windowFactory.windowIDsFrontToBack.prefix(2) == [restoredDocuments.id, restoredMusic.id], "the screen order")
            } when: { !WindowServer.shows([nsRestoredDocuments, nsRestoredMusic]) }
        }

        /// A window ordered back on screen (no key change) is reported to the model, which keeps
        /// its windows front to back (TAB-046).
        @Test func theScreenOrderReachesTheModel() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let first = try await fixture.openWindow(at: fixture.home)
            let second = try await fixture.openWindow(at: try fixture.folder("Documents"))
            #expect(fixture.app.windows.first === second, "a new window opens in front")
            let nsFirst = try #require(try fixture.assembly(of: first).window)
            nsFirst.orderFront(nil)
            fixture.environment.windowFactory.reportWindowOrder()
            #expect(fixture.app.windows.map(\.id).prefix(2) == [first.id, second.id])
            #expect(first.zOrder == 0 && second.zOrder == 1)
        }
    }
}
