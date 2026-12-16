import AppKit
import ExplorerBrowserUI
import ExplorerCore
import ExplorerModel
import ExplorerSearch
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Searching the fixture folders from the search field and the model's search session. The
    /// hosted tests' search engine never asks Spotlight (every volume counts as not indexed), so
    /// every search crawls the fixture (SRCH-001 ff., SRCH-040, SRCH-051, SEARCH-G001).
    @Suite(.timeLimit(.minutes(2))) struct SearchE2ETests {
        /// A folder tree with reports, invoices and pictures.
        static func makeTree(_ fixture: AppTestFixture) throws -> URL {
            let root = try fixture.folder("Documents/Work")
            try fixture.file("Documents/Work/Quarterly report.txt", contents: "numbers")
            try fixture.file("Documents/Work/2025/Annual report.md", contents: "# Annual")
            try fixture.file("Documents/Work/2025/Invoice 17.pdf", contents: "%PDF-1.4")
            try fixture.file("Documents/Work/notes.txt", contents: String(repeating: "n", count: 4_000))
            try fixture.picture("Documents/Work/Photos/report cover.png")
            try fixture.file("Documents/Unrelated report.txt", contents: "outside the scope")
            return root
        }

        /// The names of a tab's results, sorted.
        static func resultNames(_ tab: TabModel) -> [String] { tab.listedNames.sorted() }

        @Test func theSearchFieldSearchesTheFolderAndItsSubfolders() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let root = try Self.makeTree(fixture)
            let (window, tab) = try await fixture.openKeyWindow(at: root)
            try await fixture.press("f", keyCode: KeyCode.f, modifiers: .command, in: window)
            let editor = try await Self.searchFieldEditor(of: window, fixture: fixture)
            editor.insertText("report", replacementRange: editor.selectedRange())
            editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            try await eventuallyOnMain(timeout: .seconds(10), "the search finds the reports") {
                Self.resultNames(tab) == ["Annual report.md", "Quarterly report.txt", "report cover.png"]
            }
            guard case .search(let request) = tab.location else {
                Issue.record("expected a search location, got \(tab.location)")
                return
            }
            #expect(request.query == "report")
            #expect(request.scope.folderURL?.lastPathComponent == "Work", "the folder is the scope, not the whole Mac")
            #expect(!Self.resultNames(tab).contains("Unrelated report.txt"))
            #expect(tab.canGoBack, "a search is a history entry")
        }

        @Test func searchRestrictionsNarrowTheResults() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let root = try Self.makeTree(fixture)
            let (_, tab) = try await fixture.openKeyWindow(at: root)
            await tab.search.search("report kind:picture", commit: true)
            try await eventuallyOnMain(timeout: .seconds(10), "kind:picture keeps the picture") { Self.resultNames(tab) == ["report cover.png"] }
            await tab.search.search("ext:txt", commit: true)
            try await eventuallyOnMain(timeout: .seconds(10), "ext:txt keeps the text files") { Self.resultNames(tab) == ["Quarterly report.txt", "notes.txt"] }
            await tab.search.search("size:>1KB", commit: true)
            try await eventuallyOnMain(timeout: .seconds(10), "size:>1KB keeps the large files") { Self.resultNames(tab).contains("notes.txt") && !Self.resultNames(tab).contains("Quarterly report.txt") }
            await tab.search.search("\"annual report\"", commit: true)
            try await eventuallyOnMain(timeout: .seconds(10), "a phrase matches exactly") { Self.resultNames(tab) == ["Annual report.md"] }
        }

        @Test func closingTheSearchReturnsToTheFolder() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let root = try Self.makeTree(fixture)
            let (_, tab) = try await fixture.openKeyWindow(at: root)
            await tab.search.search("invoice", commit: true)
            try await eventuallyOnMain(timeout: .seconds(10), "found") { Self.resultNames(tab) == ["Invoice 17.pdf"] }
            _ = await fixture.environment.menuTarget.perform(.searchClose)?.value
            try await eventuallyOnMain(timeout: .seconds(5), "back in the folder") { tab.location.folderURL?.lastPathComponent == "Work" }
            try await fixture.waitUntilLoaded(tab)
            #expect(tab.listedNames.contains("notes.txt"))
        }

        /// SRCH-028: ⌘R re-runs a search, so a match created since then shows up. (Live updates
        /// of crawled scopes are ExplorerSearch's open request; indexed scopes update live.)
        @Test func refreshRerunsTheSearch() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let root = try Self.makeTree(fixture)
            let (window, tab) = try await fixture.openKeyWindow(at: root)
            await tab.search.search("invoice", commit: true)
            try await eventuallyOnMain(timeout: .seconds(10), "found") { Self.resultNames(tab) == ["Invoice 17.pdf"] }
            try fixture.file("Documents/Work/Invoice 18.pdf", contents: "%PDF-1.4")
            try await fixture.press("r", keyCode: KeyCode.r, modifiers: .command, in: window)
            try await eventuallyOnMain(timeout: .seconds(10), "the re-run finds the new invoice") {
                Self.resultNames(tab) == ["Invoice 17.pdf", "Invoice 18.pdf"]
            }
            guard case .search = tab.location else {
                Issue.record("⌘R keeps the search, got \(tab.location)")
                return
            }
        }

        /// Hygiene: the engine of the hosted tests plans only crawls, never Spotlight.
        @Test func theHostedTestsNeverAskSpotlight() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let root = try Self.makeTree(fixture)
            let engine = try #require(fixture.app.services.search as? SearchEngine)
            let request = SearchRequest(query: "report", scope: .appFolder(root), options: SearchOptions(snapshotOf: fixture.app.settings))
            let plan = await engine.plan(request, settings: SearchSettings(fixture.app.settings), locations: fixture.app.searchLocations())
            #expect(!plan.backends.isEmpty)
            #expect(!plan.backends.contains(.spotlight))
            let wide = SearchRequest(query: "report", scope: .thisMac, options: SearchOptions(snapshotOf: fixture.app.settings))
            let widePlan = await engine.plan(wide, settings: SearchSettings(fixture.app.settings), locations: fixture.app.searchLocations())
            #expect(!widePlan.backends.contains(.spotlight), "not even This Mac")
        }

        /// SRCH-020: 100 000 hits stream into the browser view in the engine's batches (500 hits)
        /// while the list keeps scrolling; the main thread is never blocked longer than 50 ms
        /// (with the build factor and `MACEXPLORER_PERF_TOLERANCE`), and every hit is listed.
        /// The hits come from a scripted search runner (no file system walk, no Spotlight).
        @Test(.tags(.performance)) func aHundredThousandHitsStreamWhileTheListScrolls() async throws {
            let runner = FakeSearchRunner()
            let fixture = try await AppTestFixture.make { configuration in
                let base = configuration.customizeServices
                configuration.customizeServices = { services in
                    base(&services)
                    services.search = runner
                }
            }
            defer { fixture.tearDown() }
            let root = try fixture.folder("Documents/Archive")
            let (_, tab) = try await fixture.openKeyWindow(at: root)
            await PerformanceBudget.quiesce()
            await tab.search.search("report", commit: true)
            try await eventuallyOnMain(timeout: .seconds(5), "the search started") { runner.openStreamCount == 1 }
            let total = 100_000
            let batchSize = 500
            let batches: [[SearchHit]] = await Task.detached(priority: .userInitiated) {
                stride(from: 0, to: total, by: batchSize).map { start in
                    (start..<min(start + batchSize, total)).map { index in
                        let url = root.appending(components: "Year \(index % 40)", String(format: "report %06d.txt", index))
                        return SearchHit(item: FileItem(url: url, kind: .file, contentType: .plainText, size: Int64(index % 9_000),
                                                        dateModified: Date(timeIntervalSinceReferenceDate: 700_000_000 + Double(index))),
                                         sources: [.crawler], matchedIn: [.name])
                    }
                }
            }.value
            let watchdog = MainThreadWatchdog()
            watchdog.start()
            let feeder = Task.detached(priority: .userInitiated) {
                for batch in batches {
                    runner.send(.added(batch))
                    try? await Task.sleep(for: .milliseconds(10))
                }
                runner.send(.finished(SearchSummary(sourcesUsed: [.crawler], hitCount: total)))
            }
            // The list scrolls one page per frame while the hits arrive.
            var frames = 0
            var scrolledTo: CGFloat = 0
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: .seconds(60))
            while tab.contents.snapshot.count < total, clock.now < deadline {
                if let scroll = try? ScrollPerformanceE2ETests.scrollView(of: tab), let documentHeight = scroll.documentView?.frame.height {
                    let clip = scroll.contentView
                    let end = max(documentHeight - clip.bounds.height, 0)
                    let next = min(clip.bounds.minY + max(clip.bounds.height * 0.9, 50), end)
                    clip.scroll(to: NSPoint(x: clip.bounds.minX, y: next))
                    scroll.reflectScrolledClipView(clip)
                    scroll.window?.displayIfNeeded()
                    scrolledTo = max(scrolledTo, next)
                    frames += 1
                }
                await Task.yield()
                try? await Task.sleep(for: .milliseconds(8))
            }
            await feeder.value
            await MemoryBudgetE2ETests.poll(seconds: 20) { tab.contents.snapshot.count == total }
            let listed = tab.contents.snapshot.count
            // SRCH-020: queued batches of hits merge, so all 100 000 are listed in time.
            #expect(listed == total, "every hit is listed (\(listed) of \(total))")
            let longest = watchdog.stop()
            #expect(watchdog.pings > 100, "the watchdog measured the whole stream (\(watchdog.pings) pings)")
            #expect(frames > 20 && scrolledTo > 0, "the list kept scrolling while the hits arrived (\(frames) frames, to \(scrolledTo) pt)")
            expectWithinBudget(PerformanceBudget.milliseconds(longest), budget: PerformanceBudget.allowed(50), hardLimit: 2_000,
                               "100 000 search hits: longest main-thread block while streaming and scrolling",
                               knownIssue: "ExplorerBrowserUI/ExplorerChromeUI: applying streamed batches of 100 000 hits still blocks the main thread about 114 ms in Release (SRCH-020, reported)")
        }

        /// The field editor of the window's search field after ⌘F.
        static func searchFieldEditor(of window: WindowModel, fixture: AppTestFixture) async throws -> NSTextView {
            try await eventuallyOnMain(timeout: .seconds(5), "the search field edits") {
                guard let responder = try? fixture.assembly(of: window).window?.firstResponder as? NSTextView, responder.isFieldEditor else { return false }
                return responder.delegate is NSSearchField
            }
            return try fixture.fieldEditor(of: window)
        }
    }
}
