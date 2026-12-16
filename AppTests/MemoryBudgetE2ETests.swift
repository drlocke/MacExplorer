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
    /// Memory budgets end to end (VIEWS-G281, VIEWS-G282, VIEWS-G283 and the leak check of
    /// VIEWS-G286): closed tabs are released and the footprint returns to idle, live directory
    /// models stay within the registry's budget, off-screen tab views are released and rebuilt
    /// with their state, and scrolling thousands of pictures keeps the thumbnail cache within its
    /// byte limit.
    @Suite(.tags(.performance), .timeLimit(.minutes(5))) struct MemoryBudgetE2ETests {
        /// The reported defect behind peaks above the model budget.
        nonisolated static let peakIssue = "ExplorerModel: DirectoryModelRegistry enforces its budget a second after a model grew, so loading models exceed budget + 10 % meanwhile (reported)"

        /// `count` folders below Documents/Memory, each with `files` text files.
        static func folders(_ count: Int, files: Int, in fixture: AppTestFixture) throws -> [URL] {
            try (0..<count).map { index in
                let folder = try fixture.folder("Documents/Memory/Folder \(index)")
                for file in 0..<files { try Data("\(index)-\(file)".utf8).write(to: folder.appending(component: "Item \(file).txt")) }
                return folder
            }
        }

        /// VIEWS-G286: ten rounds of opening and closing 20 tabs release every tab model and view
        /// and return to the idle footprint within 10 %.
        @Test func openingAndClosingTwentyTabsTenTimesLeavesNothingBehind() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folders = try Self.folders(20, files: 20, in: fixture)
            let (window, home) = try await fixture.openKeyWindow(at: fixture.home)
            let cache = fixture.environment.browserEnvironment.viewCache
            // One round first: the caches of the item views, icons and fonts are warm afterwards.
            var references: [ExplorerModel.WeakReference<TabModel>] = []
            for round in 0...10 {
                var opened: [TabModel] = []
                for folder in folders { opened.append(window.openTab(at: .appFolder(folder), activate: true)) }
                try await fixture.waitUntilLoaded(opened.last)
                for tab in opened { window.closeTab(tab) }
                window.select(home)
                if round > 0 { references += opened.map { ExplorerModel.WeakReference($0) } }
                if round == 0 {
                    await PerformanceBudget.quiesce(1_500)
                }
            }
            await PerformanceBudget.quiesce(2_000)
            #expect(window.tabs.count == 1)
            try await eventuallyOnMain(timeout: .seconds(10), "the closed tabs are released") { references.allSatisfy { $0.object == nil } }
            #expect(cache.liveTabIDs == [home.id], "only the remaining tab keeps a view")
        }

        /// VIEWS-G286: the footprint after the open/close rounds stays within 10 % of the idle one.
        @Test func theFootprintReturnsToIdleWithinTenPercent() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folders = try Self.folders(20, files: 20, in: fixture)
            let (window, home) = try await fixture.openKeyWindow(at: fixture.home)
            func round() async throws {
                var opened: [TabModel] = []
                for folder in folders { opened.append(window.openTab(at: .appFolder(folder), activate: true)) }
                try await fixture.waitUntilLoaded(opened.last)
                for tab in opened { window.closeTab(tab) }
                window.select(home)
            }
            try await round()
            await PerformanceBudget.quiesce(2_000)
            let idle = PerformanceBudget.footprint()
            for _ in 0..<10 { try await round() }
            await PerformanceBudget.quiesce(2_000)
            let after = PerformanceBudget.footprint()
            #expect(idle > 0 && after > 0)
            #expect(Double(after) <= Double(idle) * 1.10 * PerformanceBudget.tolerance,
                    "idle \(idle / 1_048_576) MB, after 10 rounds \(after / 1_048_576) MB")
        }

        /// VIEWS-G281: twenty large folders in tabs keep the live item models within the budget
        /// (+ 10 %); background models are discarded, and activating a discarded tab reloads it
        /// with its selection and scroll position. Scaled: 20 × 10 000 items against a budget of
        /// five such models (the spec's 20 × 100 000 items against the 512 MB cap).
        /// The scaled form of VIEWS-G286's "20 × 100k models under the VIEWS-G281 cap" for the
        /// default plan: 20 folders of 10 000 items under a budget of five of their models. The
        /// models' use, sampled every 5 ms while the tabs open, never exceeds the budget by more
        /// than 10 %; the least recently used background model is discarded and its tab reloads
        /// with its selection and scroll position. The full scale runs in the Performance plan
        /// (``ModelCapE2ETests``).
        @Test func twentyLargeFoldersStayWithinTheModelBudget() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let root = fixture.home.appending(components: "Documents", "Budget", directoryHint: .isDirectory)
            let folders = (0..<20).map { root.appending(component: "Folder \($0)", directoryHint: .isDirectory) }
            for folder in folders { try await ManyFiles.create(10_000, in: folder) }
            let (window, first) = try await fixture.openKeyWindow(at: folders[0])
            try await eventuallyOnMain(timeout: .seconds(20), "the first folder is complete") { first.contents.snapshot.count == 10_000 }
            let registry = fixture.app.directoryModels
            let model = try #require(first.directory)
            registry.budget = model.estimatedBytes * 5
            let selected = ItemID(url: folders[0].appending(component: ManyFiles.name(6_000)))
            first.selection.setSelection([selected], focus: selected, anchor: selected)
            let browser = try #require(first.browserView as? BrowserViewController)
            browser.reveal([selected], selects: false, position: .top)
            try await eventuallyOnMain(timeout: .seconds(5), "the list scrolled") { browser.scrollAnchor != nil && browser.visibleItemIDs.contains(selected) }
            let anchor = try #require(browser.scrollAnchor)

            let sampler = ModelBudgetSampler(registry: registry)
            sampler.start()
            for folder in folders.dropFirst() {
                let tab = window.openTab(at: .appFolder(folder), activate: true)
                try await eventuallyOnMain(timeout: .seconds(20), "\(folder.lastPathComponent) is complete") { tab.contents.snapshot.count == 10_000 }
            }
            try await eventuallyOnMain(timeout: .seconds(10), "the budget is enforced") {
                registry.usedBytes <= Int(Double(registry.budget) * 1.1)
            }
            let peak = sampler.stop()
            #expect(sampler.samples > 20, "the use was sampled while the tabs opened (\(sampler.samples) samples)")
            // Reported: the registry checks the budget a second after a model grew
            // (`DirectoryModelRegistry.budgetCheckDelay`), so a loading model takes the use past
            // the budget + 10 % meanwhile. The Performance plan fails on it (VIEWS-G286).
            withKnownIssue(Comment(rawValue: Self.peakIssue), isIntermittent: true) {
                #expect(peak <= Int(Double(registry.budget) * 1.1), "the peak use \(peak) bytes stays within the budget \(registry.budget) + 10 %")
            } when: {
                !PerformanceBudget.isPerformancePlan
            }
            #expect(first.directory?.isDiscarded == true || first.directory == nil, "the least recently used background model is discarded")

            window.select(first)
            try await eventuallyOnMain(timeout: .seconds(20), "the discarded tab reloads") { first.contents.snapshot.count == 10_000 }
            await Self.poll(seconds: 5) { first.selection.selectedIDs == [selected] }
            let restored = try #require(first.browserView as? BrowserViewController)
            await Self.poll(seconds: 5) { restored.scrollAnchor?.itemID == anchor.itemID }
            // Reported: TabModel.directoryWasDiscarded captures the view state after
            // FolderContents emptied its snapshot, so the selection is already pruned and the
            // reloaded tab starts at the top.
            withKnownIssue("ExplorerModel loses the selection and scroll position of a discarded tab (reported)", isIntermittent: true) {
                #expect(first.selection.selectedIDs == [selected], "its selection comes back: \(first.selection.selectedIDs.map(\.rawValue))")
                #expect(restored.scrollAnchor?.itemID == anchor.itemID,
                        "its scroll position comes back: \(String(describing: restored.scrollAnchor)) vs \(anchor)")
            }
            #expect(registry.usedBytes <= Int(Double(registry.budget) * 1.1), "used \(registry.usedBytes) of \(registry.budget) bytes")
        }

        /// VIEWS-G283: with 12 tabs visited in one window at most 8 tab views are alive (the
        /// active one and the 7 most recent), and a released tab is rebuilt within 100 ms with its
        /// selection and scroll position.
        @Test func offScreenTabViewsAreReleasedAndRebuiltWithTheirState() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folders = try Self.folders(12, files: 200, in: fixture)
            let (window, first) = try await fixture.openKeyWindow(at: folders[0])
            let selected = ItemID(url: folders[0].appending(component: "Item 45.txt"))
            first.selection.setSelection([selected], focus: selected, anchor: selected)
            let browser = try #require(first.browserView as? BrowserViewController)
            browser.reveal([selected], selects: false, position: .top)
            try await eventuallyOnMain(timeout: .seconds(5), "the list scrolled") { browser.scrollAnchor != nil }
            let anchor = try #require(browser.scrollAnchor)
            for folder in folders.dropFirst() {
                let tab = window.openTab(at: .appFolder(folder), activate: true)
                try await fixture.waitUntilLoaded(tab)
            }
            let cache = fixture.environment.browserEnvironment.viewCache
            try await eventuallyOnMain(timeout: .seconds(5), "at most 8 views stay") { cache.liveTabIDs.count <= 1 + BrowserViewCache.backgroundLimit }
            #expect(cache.cachedController(for: first.id) == nil, "the least recently used tab's view is released")
            await PerformanceBudget.quiesce()

            var measurements: [LaunchInstrumentation.Measurement] = []
            LaunchInstrumentation.onMeasurement = { if $0.interval == .tabOpen { measurements.append($0) } }
            defer { LaunchInstrumentation.onMeasurement = nil }
            window.select(first)
            try await eventuallyOnMain(timeout: .seconds(5), "the rebuilt view is measured") { !measurements.isEmpty }
            let rebuilt = try #require(measurements.first)
            expectWithinBudget(rebuilt.milliseconds, budget: PerformanceBudget.allowed(100), hardLimit: PerformanceBudget.allowed(1_000), "rebuilding a released tab")
            await Self.poll(seconds: 5) { first.selection.selectedIDs == [selected] }
            #expect(first.selection.selectedIDs == [selected], "its selection comes back: \(first.selection.selectedIDs)")
            let restored = try #require(first.browserView as? BrowserViewController)
            await Self.poll(seconds: 5) { restored.scrollAnchor?.itemID == anchor.itemID }
            #expect(restored.scrollAnchor?.itemID == anchor.itemID,
                    "its scroll position comes back: \(String(describing: restored.scrollAnchor)) vs \(anchor), visible \(restored.visibleItemIDs.prefix(3))")
        }

        /// Polls `condition` until it holds or `seconds` passed.
        static func poll(seconds: Double, _ condition: () -> Bool) async {
            let deadline = ContinuousClock.now.advanced(by: .milliseconds(Int(seconds * 1000)))
            while !condition(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(20)) }
        }

        /// VIEWS-G282: after scrolling 5 000 pictures in Extra large icons the thumbnail cache is
        /// within its byte limit, and the footprint grew by at most the limit + 15 %.
        @Test func scrollingFiveThousandPicturesKeepsTheThumbnailCacheWithinItsLimit() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = try ScrollPerformanceE2ETests.pictures(5_000, in: fixture)
            let (_, tab) = try await fixture.openKeyWindow(at: fixture.home)
            await PerformanceBudget.quiesce(500)
            let before = PerformanceBudget.footprint()
            _ = await tab.navigate(to: .appFolder(folder))
            try await fixture.waitUntilLoaded(tab)
            try await ScrollPerformanceE2ETests.show(tab, as: .extraLargeIcons)
            _ = try await ScrollPerformanceE2ETests.scrollThrough(tab)
            await PerformanceBudget.quiesce(1_000)
            let usage = fixture.environment.thumbnailService.cache.usage
            let growth = Int64(PerformanceBudget.footprint()) - Int64(before)
            #expect(usage.bytes <= usage.limit, "the cache holds \(usage.bytes) of \(usage.limit) bytes")
            #expect(Double(growth) <= Double(usage.limit) * 1.15 * PerformanceBudget.tolerance, "the footprint grew by \(growth / 1_048_576) MB")
        }
    }
}

/// Samples the live directory models' use of their budget every 5 ms on the main actor, where
/// the models grow, so the peak between two budget checks is seen (VIEWS-G281, VIEWS-G286).
@MainActor
final class ModelBudgetSampler {
    private let registry: DirectoryModelRegistry
    private var task: Task<Void, Never>?
    /// The highest use seen, in bytes.
    private(set) var peak = 0
    /// The number of samples taken.
    private(set) var samples = 0

    init(registry: DirectoryModelRegistry) {
        self.registry = registry
    }

    /// Starts sampling.
    func start() {
        task?.cancel()
        peak = registry.usedBytes
        samples = 1
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(5))
                guard let self else { return }
                self.peak = max(self.peak, self.registry.usedBytes)
                self.samples += 1
            }
        }
    }

    /// Stops sampling and returns the peak, including the use now.
    @discardableResult
    func stop() -> Int {
        task?.cancel()
        task = nil
        peak = max(peak, registry.usedBytes)
        return peak
    }
}

extension AppE2E {
    /// VIEWS-G286 "build 20 × 100k models under the VIEWS-G281 cap with peak ≤ budget + 10 %",
    /// at full scale: 20 folders of 100 000 items each (two million files) open one after another
    /// in background tabs of one window under the cap of the reference machine (an 8 GB Mac:
    /// clamp(8 GB × 2 %, 128 MB, 512 MB) ≈ 164 MB, so the result does not depend on this Mac's
    /// memory). The models' use, sampled every 5 ms, never exceeds the cap by more than 10 %, and
    /// background models are discarded. Only in the Performance plan (it takes minutes).
    @Suite(.tags(.performance), .timeLimit(.minutes(20)), .enabled(if: PerformanceBudget.isPerformancePlan))
    struct ModelCapE2ETests {
        @Test func twentyHundredThousandItemModelsStayUnderTheCap() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let root = fixture.home.appending(components: "Documents", "Cap", directoryHint: .isDirectory)
            let folders = (0..<20).map { root.appending(component: "Folder \($0)", directoryHint: .isDirectory) }
            for folder in folders { try await ManyFiles.create(100_000, in: folder) }
            let registry = fixture.app.directoryModels
            registry.budget = DirectoryModelRegistry.budget(forPhysicalMemory: 8 << 30)
            let (window, first) = try await fixture.openKeyWindow(at: folders[0])
            let sampler = ModelBudgetSampler(registry: registry)
            sampler.start()
            try await eventuallyOnMain(timeout: .seconds(120), "the first folder is complete") { first.contents.snapshot.count == 100_000 }
            for folder in folders.dropFirst() {
                let tab = window.openTab(at: .appFolder(folder), activate: true)
                try await eventuallyOnMain(timeout: .seconds(120), "\(folder.lastPathComponent) is complete") { tab.contents.snapshot.count == 100_000 }
            }
            try await eventuallyOnMain(timeout: .seconds(10), "the cap is enforced") {
                registry.usedBytes <= Int(Double(registry.budget) * 1.1)
            }
            let peak = sampler.stop()
            let cap = registry.budget
            #expect(sampler.samples > 100, "the use was sampled while the tabs opened (\(sampler.samples) samples)")
            #expect(peak <= Int(Double(cap) * 1.1), "the peak use of \(peak / 1_048_576) MB stays within the cap of \(cap / 1_048_576) MB + 10 %")
            let discarded = window.tabs.filter { $0.directory == nil || $0.directory?.isDiscarded == true }
            #expect(!discarded.isEmpty, "background models are discarded to stay under the cap")
            #expect(window.activeTab?.contents.snapshot.count == 100_000, "the visible tab keeps its model")
        }
    }
}
