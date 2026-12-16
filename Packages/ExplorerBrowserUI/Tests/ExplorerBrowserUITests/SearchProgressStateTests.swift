import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// SRCH-016: while a search crawls a network location, the searching state says so
/// ("Searching network location…" / „Netzwerkort wird durchsucht …“) instead of "Searching…".
/// GATE-R7: a search whose scope folder is refused leaves "Searching…" for a failure with a
/// glyph, announced at high priority.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct SearchProgressStateTests {
    @Test func aNetworkCrawlSaysWhatItSearches() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        let controller = try await fixture.open("Documents")
        await fixture.tab.search.search("invoice", commit: true)
        try await eventuallyOnMain { fixture.fakes.search.openStreamCount > 0 }
        func searchingText() -> String? {
            if case .searching(let text) = controller.stateView.state { return text }
            return nil
        }
        try await eventuallyOnMain("the plain searching state") { searchingText() == loc("state.searching") }

        fixture.fakes.search.send(.progress(.init(isSearchingNetwork: true)))
        try await eventuallyOnMain("the search reports its progress") { fixture.tab.directory?.progress != nil }
        let text = try #require(fixture.tab.directory?.progress?.text)
        #expect(text != loc("state.searching"))
        #expect(text.localizedCaseInsensitiveContains("network") || text.localizedCaseInsensitiveContains("netzwerk"))
        try await eventuallyOnMain("the state shows it") { searchingText() == text }
        #expect(BrowserContentState.searchingText(of: fixture.tab) == text)

        // Once the search finished, its progress line is gone and the state no longer shows it.
        fixture.fakes.search.send(.finished(.init(sourcesUsed: [.crawler], nonIndexedRoots: [URL(filePath: fixture.home + "/Documents")])))
        fixture.fakes.search.finishStream()
        try await eventuallyOnMain("the progress line is cleared") { fixture.tab.directory?.progress == nil }
        try await eventuallyOnMain("the network line is gone") { searchingText() != text }
    }

    @Test func aRefusedScopeEndsAsAFailureWithAGlyphAndAHighPriorityAnnouncement() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        let controller = try await fixture.open("Documents")
        let window = try #require(fixture.window)
        fixture.app.keyWindowID = window.id
        await fixture.tab.search.search("invoice", commit: true)
        try await eventuallyOnMain { fixture.fakes.search.openStreamCount > 0 }
        try await eventuallyOnMain("Searching…") {
            if case .searching = controller.stateView.state { return true }
            return false
        }
        let before = fixture.app.announcements.log.count

        // The crawler could not read the scope folder itself and found nothing.
        let scope = URL(filePath: fixture.home + "/Documents", directoryHint: .isDirectory)
        fixture.fakes.search.send(.finished(.init(skippedFolders: [.init(url: scope, reason: .permissionDenied)], hitCount: 0)))
        try await eventuallyOnMain("the search fails") { fixture.tab.placeholder != nil }
        guard case .failed(let message)? = fixture.tab.placeholder else {
            Issue.record("a failure placeholder, got \(String(describing: fixture.tab.placeholder))")
            return
        }
        try await eventuallyOnMain("the state shows the failure") {
            if case .placeholder(let title, _, _, _) = controller.stateView.state { return title == message }
            return false
        }
        #expect(!fixture.tab.search.isRunning)
        #expect(controller.contentState.state.isProblem)
        // The failure glyph, not the searching spinner.
        #expect(controller.contentState.state.content.symbol == SymbolCatalog.Glyph.unavailable.name)
        #expect(controller.stateView.emptyStateView?.content.symbolName == SymbolCatalog.Glyph.unavailable.name)
        // Announced at high priority (A11Y-G020).
        try await eventuallyOnMain("the failure is announced") {
            fixture.fakes.scheduler.advance(by: AnnouncementCenter.minimumInterval)
            return fixture.app.announcements.log.dropFirst(before).contains { $0.text.contains(message) && $0.priority == .high }
        }
    }
}
