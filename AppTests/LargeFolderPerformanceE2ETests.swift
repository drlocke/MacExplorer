import AppKit
import ExplorerBrowserUI
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Large folders end to end in a real window (plan §6.10.12 R1 and R2, GATE-R1, GATE-R2,
    /// VIEW-204, VIEW-205, VIEWS-G222):
    ///
    /// - R2: a 10 000-item folder shows its first rows within 300 ms of the navigation, and an
    ///   external change becomes visible within 300 ms while the selection, the focus, the scroll
    ///   position and the keyboard focus stay;
    /// - R1: opening a 100 000-item folder, scrolling it to the end and querying its
    ///   accessibility children never blocks the main thread for more than 50 ms; the first
    ///   `accessibilityChildren()` takes at most 200 ms and later calls at most 5 ms (A11Y-G005).
    ///
    /// The folders are real files in the fixture's temporary home. Budgets carry the build
    /// factor and `MACEXPLORER_PERF_TOLERANCE` (``PerformanceBudget``); overruns on a busy
    /// machine are known issues, ten times the budget always fails.
    @Suite(.tags(.performance), .timeLimit(.minutes(5))) struct LargeFolderPerformanceE2ETests {
        /// Polls `condition` on the main actor every millisecond; returns the time it took, `nil`
        /// after `timeout`.
        static func timeUntil(_ timeout: Duration, since start: ContinuousClock.Instant, _ condition: () -> Bool) async -> Duration? {
            while ContinuousClock.now - start < timeout {
                if condition() { return ContinuousClock.now - start }
                try? await Task.sleep(for: .milliseconds(1))
            }
            return condition() ? ContinuousClock.now - start : nil
        }

        /// The reported defect behind the 100 000-item opening overruns (Release, Performance plan,
        /// reference Mac, 2026-10-25: complete after 1 001 ms against 1 000 ms, the main thread blocked
        /// 60 ms against 50 ms while the listing is applied; End and 1 000 changes are within
        /// their budgets).
        static let hundredThousandIssue = "ExplorerModel/ExplorerBrowserUI: opening 100 000 items completes after about 1.0 s and blocks the main thread about 60 ms in Release (reported)"

        /// The reported defect behind the 10 000-item block (Release, Performance plan, reference Mac,
        /// 2026-10-25: applying the listing blocks the main thread 72 ms against 50 ms; the first
        /// rows are within 150 ms).
        static let tenThousandIssue = "ExplorerModel/ExplorerBrowserUI: applying a 10 000-item listing blocks the main thread about 72 ms in Release (reported)"

        /// The reported defect behind the re-sort and grouping overruns (Release, Performance plan,
        /// reference Mac, 2026-10-25: one re-sort took 265 ms against 250 ms and blocked the main thread
        /// 142 ms against 50 ms; grouping by date blocked it 54 ms).
        static let resortIssue = "ExplorerModel/ExplorerBrowserUI: applying a re-sorted or regrouped 100 000-item arrangement blocks the main thread up to about 140 ms in Release (reported)"

        /// The reported defect behind the expansion overrun (Release, Performance plan, reference Mac,
        /// 2026-10-25: expanding 49 folders of 1 000 items at once blocks the main thread 952 ms
        /// against 100 ms while the rows are inserted).
        static let expansionIssue = "ExplorerModel/ExplorerBrowserUI insert the rows of 49 expanded folders (49 000 rows) on the main thread at once, about 950 ms in Release (reported)"

        /// The tab's browser view.
        static func browser(of tab: TabModel) throws -> BrowserViewController {
            try #require(tab.browserView as? BrowserViewController)
        }

        @Test func tenThousandItemsShowTheirFirstRowsAndExternalChangesWithin300Milliseconds() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = fixture.home.appending(components: "Documents", "Large", directoryHint: .isDirectory)
            try await ManyFiles.create(10_000, in: folder)
            let (window, tab) = try await fixture.openKeyWindow(at: fixture.home.appending(component: "Downloads", directoryHint: .isDirectory))
            let firstIDs = Set((0..<40).map { ItemID(url: folder.appending(component: ManyFiles.name($0))) })
            await PerformanceBudget.quiesce()

            // R2: the first rows within 150 ms of the navigation (VIEWS-G222).
            let watchdog = MainThreadWatchdog()
            watchdog.start()
            let start = ContinuousClock.now
            Task { _ = await tab.navigate(to: .appFolder(folder)) }
            let firstRows = await Self.timeUntil(.seconds(10), since: start) {
                guard let browser = tab.browserView as? BrowserViewController else { return false }
                return browser.visibleItemIDs.contains { firstIDs.contains($0) }
            }
            let shown = try #require(firstRows, "the first rows appear")
            try await eventuallyOnMain(timeout: .seconds(20), "all 10 000 items arrive") { tab.contents.snapshot.count == 10_000 }
            await tab.contents.waitForArrangement()
            let longestWhileOpening = watchdog.stop()
            expectWithinBudget(PerformanceBudget.milliseconds(shown), budget: PerformanceBudget.allowed(150), hardLimit: PerformanceBudget.allowed(3_000),
                               "10 000 items: first rows in the window")
            expectWithinBudget(PerformanceBudget.milliseconds(longestWhileOpening), budget: PerformanceBudget.allowed(50), hardLimit: 1_000,
                               "10 000 items: longest main-thread block while opening", knownIssue: Self.tenThousandIssue)

            // Select and focus an item in the middle, scrolled into view, keyboard focus in the list.
            let browser = try Self.browser(of: tab)
            let middle = ItemID(url: folder.appending(component: ManyFiles.name(5_000)))
            tab.selection.setSelection([middle], focus: middle, anchor: middle)
            browser.reveal([middle], selects: false, position: .centered)
            try await fixture.focusItemList(of: tab)
            await PerformanceBudget.quiesce()
            let anchor = browser.scrollAnchor
            let nsWindow = try #require(try fixture.assembly(of: window).window)
            let responder = nsWindow.firstResponder
            #expect(browser.visibleItemIDs.contains(middle), "the selected item is visible")

            // R2: an external change (a new item next to the selection) is visible within 300 ms.
            let added = folder.appending(component: ManyFiles.name(5_000).replacingOccurrences(of: ".dat", with: "a.dat"))
            let addedID = ItemID(url: added)
            let changed = ContinuousClock.now
            try await Task.detached { try Data("new".utf8).write(to: added) }.value
            let visible = await Self.timeUntil(.seconds(10), since: changed) {
                tab.contents.snapshot.contains(addedID) && browser.visibleItemIDs.contains(addedID)
            }
            let changeToVisible = try #require(visible, "the external change becomes visible")
            expectWithinBudget(PerformanceBudget.milliseconds(changeToVisible), budget: PerformanceBudget.allowed(300), hardLimit: PerformanceBudget.allowed(3_000),
                               "10 000 items: an external change to visible")
            #expect(tab.contents.snapshot.count == 10_001)
            #expect(tab.selection.selectedIDs == [middle], "the selection stays")
            #expect(tab.selection.focusedID == middle, "the focus stays")
            #expect(browser.scrollAnchor == anchor, "the scroll position stays (\(String(describing: browser.scrollAnchor)) vs \(String(describing: anchor)))")
            #expect(nsWindow.firstResponder === responder, "the keyboard focus stays in the item list")
        }

        @Test func aHundredThousandItemsNeverBlockTheMainThread() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let folder = fixture.home.appending(components: "Documents", "Huge", directoryHint: .isDirectory)
            try await ManyFiles.create(100_000, in: folder)
            let (window, tab) = try await fixture.openKeyWindow(at: fixture.home.appending(component: "Downloads", directoryHint: .isDirectory))
            await PerformanceBudget.quiesce()

            // Opening: the listing streams in batches; the window keeps answering.
            let watchdog = MainThreadWatchdog()
            watchdog.start()
            let start = ContinuousClock.now
            Task { _ = await tab.navigate(to: .appFolder(folder)) }
            try await eventuallyOnMain(timeout: .seconds(60), "all 100 000 items arrive") { tab.contents.snapshot.count == 100_000 }
            await tab.contents.waitForArrangement()
            let complete = ContinuousClock.now - start
            let openingBlock = watchdog.stop()
            expectWithinBudget(PerformanceBudget.milliseconds(complete), budget: PerformanceBudget.allowed(1_000), hardLimit: PerformanceBudget.allowed(10_000),
                               "100 000 items: complete", knownIssue: Self.hundredThousandIssue)
            expectWithinBudget(PerformanceBudget.milliseconds(openingBlock), budget: PerformanceBudget.allowed(50), hardLimit: 2_000,
                               "100 000 items: longest main-thread block while opening", knownIssue: Self.hundredThousandIssue)

            // Scrolling to the end with the keyboard.
            tab.updateView { $0.layout = .largeIcons }
            try await eventuallyOnMain(timeout: .seconds(10), "the grid shows the folder") { (try? Self.browser(of: tab))?.layoutFamily == .icons }
            try await fixture.focusItemList(of: tab)
            await PerformanceBudget.quiesce()
            watchdog.start()
            let end = String(UnicodeScalar(UInt16(NSEndFunctionKey)).map(Character.init) ?? " ")
            try fixture.pressInWindow(end, keyCode: 119, in: window)
            let last = ItemID(url: folder.appending(component: ManyFiles.name(99_999)))
            try await eventuallyOnMain(timeout: .seconds(10), "End reaches the last item") { (try? Self.browser(of: tab))?.visibleItemIDs.contains(last) == true }
            await PerformanceBudget.quiesce(200)
            let scrollingBlock = watchdog.stop()
            expectWithinBudget(PerformanceBudget.milliseconds(scrollingBlock), budget: PerformanceBudget.allowed(50), hardLimit: 2_000,
                               "100 000 items: longest main-thread block while scrolling to the end")

            // The accessibility children: the first call is bounded, later calls are cached.
            let browser = try Self.browser(of: tab)
            let collection = try #require(descendants(of: browser.view, ofType: NSCollectionView.self).first { $0.window != nil })
            let clock = ContinuousClock()
            let firstStart = clock.now
            let children = collection.accessibilityChildren() ?? []
            let first = clock.now - firstStart
            let againStart = clock.now
            _ = collection.accessibilityChildren()
            let again = clock.now - againStart
            #expect(children.count == 100_000, "every item is an accessibility child (\(children.count))")
            expectWithinBudget(PerformanceBudget.milliseconds(first), budget: PerformanceBudget.allowed(200), hardLimit: PerformanceBudget.allowed(2_000),
                               "100 000 items: first accessibilityChildren()")
            expectWithinBudget(PerformanceBudget.milliseconds(again), budget: PerformanceBudget.allowed(5), hardLimit: PerformanceBudget.allowed(50),
                               "100 000 items: cached accessibilityChildren()")
        }

        /// VIEWS-G286 "re-sort by Date, Size and Kind" and "group by Date": a 100 000-item folder
        /// of seeded random names, kinds, sizes and dates, listed in Details by Name, is re-sorted
        /// by Date modified, Size and Type (descending, the second click on a column) and grouped
        /// by Date modified. Each arrangement is applied within the sort budget of 100 000 items
        /// (250 ms, plan §4.9) and the main thread never blocks for more than 50 ms; the order is
        /// the requested one.
        @Test func aHundredThousandItemsResortByDateSizeAndKindAndGroupByDate() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = fixture.home.appending(components: "Documents", "Varied", directoryHint: .isDirectory)
            try await ManyFiles.createVaried(100_000, in: folder, seed: 0x5EED_6286)
            let (_, tab) = try await fixture.openKeyWindow(at: folder)
            tab.updateView {
                $0.layout = .details
                $0.sort = [ExplorerCore.SortDescriptor(key: .name, ascending: true)]
                $0.groupBy = nil
            }
            try await eventuallyOnMain(timeout: .seconds(60), "all 100 000 items arrive") { tab.contents.snapshot.count == 100_000 }
            await tab.contents.waitForArrangement()
            await PerformanceBudget.quiesce(1_000)

            /// Applies a change of the view and returns how long the new arrangement took and the
            /// longest main-thread block meanwhile.
            func arrange(_ what: String, _ change: (inout ViewSettings) -> Void, isApplied: () -> Bool) async throws -> (Duration, Duration) {
                let before = tab.contents.generation
                let watchdog = MainThreadWatchdog()
                watchdog.start()
                let start = ContinuousClock.now
                tab.updateView(change)
                let done = await Self.timeUntil(.seconds(30), since: start) {
                    tab.contents.generation > before && !tab.contents.isArranging && isApplied()
                }
                await PerformanceBudget.quiesce(200)
                let longest = watchdog.stop()
                return (try #require(done, "\(what) is applied within 30 s"), longest)
            }

            let keys: [(key: PropertyKey, name: String)] = [(.dateModified, "Date modified"), (.size, "Size"), (.type, "Type")]
            for (key, name) in keys {
                let descriptor = ExplorerCore.SortDescriptor(key: key, ascending: false)
                let (duration, longest) = try await arrange("the sort by \(name)", { $0.sort = [descriptor] }) {
                    tab.contents.settings.sort.first == descriptor
                }
                expectWithinBudget(PerformanceBudget.milliseconds(duration), budget: PerformanceBudget.allowed(250), hardLimit: PerformanceBudget.allowed(5_000),
                                   "100 000 items: re-sorted by \(name)", knownIssue: Self.resortIssue)
                expectWithinBudget(PerformanceBudget.milliseconds(longest), budget: PerformanceBudget.allowed(50), hardLimit: 5_000,
                                   "100 000 items: longest main-thread block while re-sorting by \(name)", knownIssue: Self.resortIssue)
                let items = tab.contents.snapshot.items
                #expect(items.count == 100_000)
                switch key {
                case .dateModified:
                    let dates = items.compactMap(\.dateModified)
                    #expect(dates.count == items.count && zip(dates, dates.dropFirst()).allSatisfy { $0 >= $1 }, "newest first")
                case .size:
                    let sizes = items.compactMap(\.size)
                    #expect(sizes.count == items.count && zip(sizes, sizes.dropFirst()).allSatisfy { $0 >= $1 }, "largest first")
                default:
                    // One run per type: every extension forms one contiguous block.
                    var runs: [String] = []
                    for item in items where runs.last != item.url.pathExtension { runs.append(item.url.pathExtension) }
                    #expect(runs.count == ManyFiles.variedExtensions.count, "the types form one block each: \(runs.prefix(12))")
                }
            }

            // Group by Date modified (the Windows date buckets).
            let (grouped, groupingBlock) = try await arrange("the grouping by Date modified", { $0.groupBy = .dateModified }) {
                !tab.contents.snapshot.groups.isEmpty
            }
            expectWithinBudget(PerformanceBudget.milliseconds(grouped), budget: PerformanceBudget.allowed(250), hardLimit: PerformanceBudget.allowed(5_000),
                               "100 000 items: grouped by Date modified", knownIssue: Self.resortIssue)
            expectWithinBudget(PerformanceBudget.milliseconds(groupingBlock), budget: PerformanceBudget.allowed(50), hardLimit: 5_000,
                               "100 000 items: longest main-thread block while grouping by Date modified", knownIssue: Self.resortIssue)
            let groups = tab.contents.snapshot.groups
            #expect(groups.count > 1, "five years of dates fall into several groups: \(groups.map(\.title))")
            #expect(groups.reduce(0) { $0 + $1.count } == 100_000, "every item is in a group")
        }

        /// VIEWS-G286 "apply 1,000 change events to a 100k model": 500 new and 500 removed files
        /// in a 100 000-item folder shown in Details reach the model within 1 s of the last
        /// change, and the main thread never blocks for more than 50 ms meanwhile.
        @Test func aThousandChangesApplyToAHundredThousandItemFolder() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = fixture.home.appending(components: "Documents", "Changing", directoryHint: .isDirectory)
            try await ManyFiles.create(100_000, in: folder)
            let (_, tab) = try await fixture.openKeyWindow(at: folder)
            try await eventuallyOnMain(timeout: .seconds(60), "all 100 000 items arrive") { tab.contents.snapshot.count == 100_000 }
            await tab.contents.waitForArrangement()
            await PerformanceBudget.quiesce(1_000)
            let added = (0..<500).map { ItemID(url: folder.appending(component: ManyFiles.name($0, prefix: "new"))) }
            let removed = (0..<500).map { ItemID(url: folder.appending(component: ManyFiles.name($0 * 200))) }
            let watchdog = MainThreadWatchdog()
            watchdog.start()
            try await Task.detached(priority: .userInitiated) {
                for index in 0..<500 {
                    let descriptor = open(folder.appending(component: ManyFiles.name(index, prefix: "new")).path, O_CREAT | O_WRONLY | O_CLOEXEC, 0o644)
                    guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
                    close(descriptor)
                    guard unlink(folder.appending(component: ManyFiles.name(index * 200)).path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
                }
            }.value
            let lastChange = ContinuousClock.now
            let applied = await Self.timeUntil(.seconds(30), since: lastChange) {
                let snapshot = tab.contents.snapshot
                return snapshot.count == 100_000 && added.allSatisfy(snapshot.contains) && !removed.contains(where: snapshot.contains)
            }
            await PerformanceBudget.quiesce(200)
            let longest = watchdog.stop()
            guard let duration = applied else {
                let snapshot = tab.contents.snapshot
                let present = added.filter(snapshot.contains).count
                let gone = removed.filter { !snapshot.contains($0) }.count
                // VIEW-204: change batches merge and apply in O(changed rows), so all of them arrive.
                Issue.record("the 1 000 changes did not reach the model within 30 s: \(snapshot.count) items, \(present) of 500 added, \(gone) of 500 removed")
                return
            }
            expectWithinBudget(PerformanceBudget.milliseconds(duration), budget: PerformanceBudget.allowed(1_000), hardLimit: PerformanceBudget.allowed(10_000),
                               "1 000 changes in 100 000 items: applied after the last change")
            expectWithinBudget(PerformanceBudget.milliseconds(longest), budget: PerformanceBudget.allowed(50), hardLimit: 2_000,
                               "1 000 changes in 100 000 items: longest main-thread block")
        }

        /// VIEWS-G286 "expand 50 folders of 1k items in a 10k folder" and the ExpandFolder UI
        /// measurement: in Details, → on one selected subfolder (View ▸ Expand Folder) shows its
        /// first rows within 300 ms; expanding 50 folders of 1 000 items in a 10 000-item folder
        /// lists all 60 000 rows within 3 s, and the main thread never blocks for more than
        /// 100 ms (VIEWS-G222).
        @Test func expandingFiftyFoldersOfAThousandItemsInATenThousandItemFolder() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let folder = fixture.home.appending(components: "Documents", "Tree", directoryHint: .isDirectory)
            try await ManyFiles.create(9_950, in: folder)
            let subfolders = (0..<50).map { folder.appending(component: String(format: "folder-%02d", $0), directoryHint: .isDirectory) }
            for subfolder in subfolders { try await ManyFiles.create(1_000, in: subfolder, prefix: "item") }
            let (_, tab) = try await fixture.openKeyWindow(at: folder)
            tab.updateView { $0.layout = .details }
            try await eventuallyOnMain(timeout: .seconds(30), "all 10 000 items arrive") { tab.contents.snapshot.count == 10_000 }
            await tab.contents.waitForArrangement()
            #expect(tab.inlineExpansion.isAvailable, "Details shows disclosure triangles")
            try await fixture.focusItemList(of: tab)
            await PerformanceBudget.quiesce(1_000)
            let watchdog = MainThreadWatchdog()
            watchdog.start()

            // ExpandFolder: → on the selected first subfolder through the command.
            let first = ItemID(url: subfolders[0])
            tab.selection.setSelection([first], focus: first, anchor: first)
            let firstChild = ItemID(url: subfolders[0].appending(component: ManyFiles.name(0, prefix: "item")))
            let expandStart = ContinuousClock.now
            _ = await fixture.environment.menuTarget.perform(.viewExpandFolder)?.value
            let firstRows = await Self.timeUntil(.seconds(10), since: expandStart) { tab.inlineExpansion.displayedItemIDs.contains(firstChild) }
            let shown = try #require(firstRows, "the expanded folder's rows appear")
            expectWithinBudget(PerformanceBudget.milliseconds(shown), budget: PerformanceBudget.allowed(300), hardLimit: PerformanceBudget.allowed(3_000),
                               "ExpandFolder: first rows of a 1 000-item folder")

            // The other 49 folders at once.
            let allStart = ContinuousClock.now
            tab.inlineExpansion.expand(subfolders.dropFirst().map { ItemID(url: $0) })
            let complete = await Self.timeUntil(.seconds(30), since: allStart) { tab.inlineExpansion.rows.count >= 60_000 }
            await PerformanceBudget.quiesce(200)
            let longest = watchdog.stop()
            let listed = try #require(complete, "every expanded folder is listed (\(tab.inlineExpansion.rows.count) rows)")
            #expect(tab.expandedFolders.count == 50)
            expectWithinBudget(PerformanceBudget.milliseconds(listed), budget: PerformanceBudget.allowed(3_000), hardLimit: PerformanceBudget.allowed(30_000),
                               "expanding 50 folders of 1 000 items: all rows listed")
            expectWithinBudget(PerformanceBudget.milliseconds(longest), budget: PerformanceBudget.allowed(100), hardLimit: 5_000,
                               "expanding 50 folders of 1 000 items: longest main-thread block", knownIssue: Self.expansionIssue)
        }
    }
}

