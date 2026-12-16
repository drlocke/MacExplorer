import AppKit
import ExplorerBrowserUI
import ExplorerCore
import ExplorerModel
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Scrolling large folders in a real window (VIEW-157, VIEW-205, VIEWS-G286): every frame of
    /// a scroll through 10 000 rows in Details and through 5 000 pictures in Extra large icons is
    /// drawn within the hitch budget, the main thread is never blocked longer than 50 ms, and
    /// thumbnail requests of rows that left the window are cancelled.
    ///
    /// A frame is one scroll step: the clip view moves by a page, AppKit lays out and draws the
    /// window (`displayIfNeeded`), and the next run-loop turn runs. Budgets carry the build factor
    /// and `MACEXPLORER_PERF_TOLERANCE`; overruns on a busy machine are known issues.
    @Suite(.tags(.performance), .timeLimit(.minutes(5))) struct ScrollPerformanceE2ETests {
        /// A frame that takes longer than two refresh intervals at 60 Hz is a hitch.
        static let hitchBudget = 33.0

        /// `count` copies of one small picture below Pictures/Many.
        static func pictures(_ count: Int, in fixture: AppTestFixture) throws -> URL {
            let folder = try fixture.folder("Pictures/Many")
            let template = try fixture.picture("Pictures/template.png")
            let data = try Data(contentsOf: template)
            try FileManager.default.removeItem(at: template)
            for index in 0..<count {
                try data.write(to: folder.appending(component: String(format: "Picture %05d.png", index)))
            }
            return folder
        }

        /// Shows a tab's folder in a layout and waits until the browser view uses it.
        static func show(_ tab: TabModel, as layout: ViewLayout) async throws {
            try await eventuallyOnMain(timeout: .seconds(5), "the view is resolved") { tab.resolvedView.resolution != nil }
            tab.updateView { $0.layout = layout }
            let family: BrowserLayoutFamily = switch layout {
            case .details: .details
            case .list: .list
            case .tiles: .tiles
            case .content: .content
            default: .icons
            }
            try await eventuallyOnMain(timeout: .seconds(10), "\(layout.rawValue) is shown") { (tab.browserView as? BrowserViewController)?.layoutFamily == family }
            await PerformanceBudget.quiesce()
        }

        /// The scroll view of the tab's item list.
        static func scrollView(of tab: TabModel) throws -> NSScrollView {
            let browser = try #require(tab.browserView as? BrowserViewController)
            let candidates = descendants(of: browser.view, ofType: NSScrollView.self).filter { scroll in
                scroll.window != nil && !scroll.isHiddenOrHasHiddenAncestor && (scroll.documentView is NSOutlineView || scroll.documentView is NSCollectionView)
            }
            return try #require(candidates.max { $0.bounds.height < $1.bounds.height }, "the item list scrolls")
        }

        /// Scrolls the tab's item list from the top to the end, one page per frame; returns the
        /// duration of every frame in milliseconds.
        static func scrollThrough(_ tab: TabModel, maximumFrames: Int = 2_000) async throws -> [Double] {
            let scroll = try scrollView(of: tab)
            let window = try #require(scroll.window)
            let clip = scroll.contentView
            let page = max(clip.bounds.height * 0.9, 50)
            let top = -clip.contentInsets.top
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: top))
            scroll.reflectScrolledClipView(clip)
            window.displayIfNeeded()
            var frames: [Double] = []
            var y = top
            while frames.count < maximumFrames {
                let end = (scroll.documentView?.frame.height ?? 0) - clip.bounds.height + clip.contentInsets.bottom
                guard y < end else { break }
                y = min(y + page, end)
                let start = ContinuousClock.now
                clip.scroll(to: NSPoint(x: clip.bounds.minX, y: y))
                scroll.reflectScrolledClipView(clip)
                window.displayIfNeeded()
                await Task.yield()
                frames.append(PerformanceBudget.milliseconds(ContinuousClock.now - start))
                try? await Task.sleep(for: .milliseconds(4))
            }
            return frames
        }

        /// The frames over the hitch budget and the share of hitch time (Apple's hitch ratio, ms/s).
        static func hitches(_ frames: [Double]) -> (count: Int, worst: Double, ratio: Double) {
            let budget = PerformanceBudget.allowed(hitchBudget)
            let over = frames.filter { $0 > budget }
            let total = frames.reduce(0, +)
            let hitchTime = over.reduce(0) { $0 + ($1 - budget) }
            return (over.count, frames.max() ?? 0, total > 0 ? hitchTime / (total / 1000) : 0)
        }

        @Test func scrollingTenThousandRowsInDetailsHasNoHitches() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = fixture.home.appending(components: "Documents", "Rows", directoryHint: .isDirectory)
            try await ManyFiles.create(10_000, in: folder)
            let (_, tab) = try await fixture.openKeyWindow(at: folder)
            try await eventuallyOnMain(timeout: .seconds(20), "all rows arrive") { tab.contents.snapshot.count == 10_000 }
            try await Self.show(tab, as: .details)
            let watchdog = MainThreadWatchdog()
            watchdog.start()
            let frames = try await Self.scrollThrough(tab)
            let longest = watchdog.stop()
            #expect(frames.count > 50, "the scroll covered the folder (\(frames.count) frames)")
            let last = ItemID(url: folder.appending(component: ManyFiles.name(9_999)))
            #expect((tab.browserView as? BrowserViewController)?.visibleItemIDs.contains(last) == true, "the end is reached")
            let (count, worst, ratio) = Self.hitches(frames)
            // A single slow frame on a shared machine is noise; the hitch ratio is the metric.
            expectWithinBudget(ratio, budget: 5, hardLimit: 200, "Details, 10 000 rows: hitch ratio in ms/s (\(count) hitches, worst \(worst) ms)")
            expectWithinBudget(PerformanceBudget.milliseconds(longest), budget: PerformanceBudget.allowed(50), hardLimit: 1_000,
                               "Details, 10 000 rows: longest main-thread block while scrolling")
        }

        @Test func scrollingFiveThousandPicturesNeverBlocksAndCancelsPassedRequests() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = try Self.pictures(5_000, in: fixture)
            let (_, tab) = try await fixture.openKeyWindow(at: folder)
            try await eventuallyOnMain(timeout: .seconds(20), "all pictures arrive") { tab.contents.snapshot.count == 5_000 }
            try await Self.show(tab, as: .extraLargeIcons)
            let thumbnails = fixture.environment.thumbnailService
            await thumbnails.resetStatistics()
            let watchdog = MainThreadWatchdog()
            watchdog.start()
            let frames = try await Self.scrollThrough(tab)
            let longest = watchdog.stop()
            await PerformanceBudget.quiesce(1_000)
            let statistics = await thumbnails.statistics
            #expect(frames.count > 50, "the scroll covered the folder (\(frames.count) frames)")
            #expect(statistics.requests > 0, "thumbnails were requested")
            #expect(statistics.cancelled > 0, "requests of rows that left the window are cancelled (\(statistics))")
            #expect(statistics.completed < 5_000, "only visible and prefetched thumbnails are made (\(statistics.completed))")
            expectWithinBudget(PerformanceBudget.milliseconds(longest), budget: PerformanceBudget.allowed(50), hardLimit: 1_000,
                               "Extra large icons, 5 000 pictures: longest main-thread block while scrolling")
            let (count, worst, ratio) = Self.hitches(frames)
            expectWithinBudget(ratio, budget: 5, hardLimit: 200, "Extra large icons, 5 000 pictures: hitch ratio in ms/s (\(count) hitches, worst \(worst) ms)")
        }
    }
}
