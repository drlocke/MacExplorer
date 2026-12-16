import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// SRCH-110: the search states and banners of the item views read the German strings of §6.6
/// (the table of SRCH-110) with the German UI, English otherwise; German search texts never say
/// „Elemente“.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct SearchGermanReviewTests {
    private func nbsp(_ text: String) -> String { text.replacingOccurrences(of: "\u{00A0}", with: " ") }

    /// An empty search of a crawled (not indexed) folder.
    private func settledEmptySearch() async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        await fixture.tab.search.search("invoice", commit: true)
        try await eventuallyOnMain { fixture.fakes.search.openStreamCount > 0 }
        fixture.fakes.search.send(.finished(.init(sourcesUsed: [.crawler], nonIndexedRoots: [URL(filePath: fixture.home + "/Documents")])))
        fixture.fakes.search.finishStream()
        try await eventuallyOnMain { fixture.tab.search.run?.summary != nil && !fixture.tab.search.isRunning }
        await fixture.settle()
        return fixture
    }

    private func reviewTexts(_ fixture: BrowserFixture, language: String) throws -> (empty: String, actions: [String], notice: String?, noticeActions: [String]) {
        try LocalizationOverride.$language.withValue(language) {
            guard case .noMatches(let actions) = BrowserContentState.resolve(for: fixture.tab) else {
                Issue.record("no empty search state")
                return ("", [], nil, [])
            }
            let bars = try #require(fixture.controller?.pageBars).computeTopBars()
            var notice: InfoBarContent?
            for bar in bars { if case .info(let content) = bar, content.id == "search.nonIndexed" { notice = content } }
            return (loc("state.noMatches"), actions.map { nbsp($0.title()) }, notice.map { nbsp($0.text) }, notice?.actions.map { nbsp($0.title) } ?? [])
        }
    }

    @Test func theEmptySearchAndTheNonIndexedNoticeReadTheGermanStrings() async throws {
        let fixture = try await settledEmptySearch()
        let german = try reviewTexts(fixture, language: "de")
        #expect(german.empty == "Es wurden keine Suchergebnisse gefunden.")
        #expect(german.actions == ["Erneut auf diesem Mac suchen", "Dateiinhalte durchsuchen", "Systemdateien einbeziehen", "Im Web suchen"])
        let notice = try #require(german.notice)
        #expect(notice.hasPrefix("Suchvorgänge an Orten, die Spotlight nicht indiziert, können langsam sein: "))
        #expect(german.noticeActions.first == "Spotlight-Einstellungen …")
        #expect(german.noticeActions.last == "Nicht mehr anzeigen")
        LocalizationOverride.$language.withValue("de") {
            #expect(nbsp(loc("state.searching")) == "Suche läuft …")
            #expect(nbsp(loc("search.notice.turnOnIndexing")) == "Indizierung für dieses Volume einschalten …")
        }

        let english = try reviewTexts(fixture, language: "en")
        #expect(english.empty == "No items match your search.")
        #expect(english.actions == ["Search Again in This Mac", "Search File Contents", "Include System Files", "Search the Web"])
        #expect(english.notice?.hasPrefix("Searches might be slow in locations Spotlight doesn’t index: ") == true)
        #expect(english.noticeActions.first == "Spotlight Settings…")
        #expect(english.noticeActions.last == "Don’t Show Again")
    }

    @Test func theSkippedFoldersFootnoteAndItsListReadTheGermanStrings() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        await fixture.tab.search.search("invoice", commit: true)
        try await eventuallyOnMain { fixture.fakes.search.openStreamCount > 0 }
        let locked = URL(filePath: fixture.home + "/Documents/Locked")
        let secret = URL(filePath: fixture.home + "/Documents/secret.7z")
        fixture.fakes.search.send(.finished(.init(skippedFolders: [.init(url: locked, reason: .privacyDenied)],
                                                  skippedArchives: [.init(url: secret, reason: .encrypted)])))
        fixture.fakes.search.finishStream()
        try await eventuallyOnMain { fixture.tab.search.run?.summary != nil && !fixture.tab.search.isRunning }
        await fixture.settle()
        let bars = try #require(fixture.controller?.pageBars)
        func footnote(_ language: String) throws -> (text: String, actions: [String], detail: String?) {
            try LocalizationOverride.$language.withValue(language) {
                let content = try #require(bars.skippedFoldersFootnote())
                return (nbsp(content.text), content.actions.map { nbsp($0.title) }, content.detail.map(nbsp))
            }
        }

        let german = try footnote("de")
        #expect(german.text == "Einige Ordner konnten nicht durchsucht werden.")
        #expect(german.actions == ["Ordner anzeigen", "Festplattenvollzugriff erteilen …"])
        #expect(german.detail == nil, "the list is closed")
        let english = try footnote("en")
        #expect(english.text == "Some folders couldn’t be searched.")
        #expect(english.actions == ["Show Folders", "Grant Full Disk Access…"])

        // The disclosure lists every skipped folder and archive with its reason.
        bars.toggleDisclosure("search.skipped")
        let openGerman = try footnote("de")
        #expect(openGerman.actions.first == "Ordner ausblenden")
        #expect(openGerman.detail == "~/Documents/Locked – Festplattenvollzugriff erforderlich\n~/Documents/secret.7z – Verschlüsselt")
        let openEnglish = try footnote("en")
        #expect(openEnglish.actions.first == "Hide Folders")
        #expect(openEnglish.detail == "~/Documents/Locked — Needs Full Disk Access\n~/Documents/secret.7z — Encrypted")
        for text in [german.text, openGerman.detail ?? ""] + german.actions + openGerman.actions {
            #expect(!text.contains("Element") && !text.contains("\""), "\(text)")
        }
    }

    @Test func germanSearchTextsSayObjekteAndUseGermanQuotes() throws {
        let catalog = try #require(ExplorerBrowserUIResources.bundle.url(forResource: "ExplorerBrowserUI", withExtension: "strings", subdirectory: nil, localization: "de")
            ?? ExplorerBrowserUIResources.bundle.url(forResource: "ExplorerBrowserUI", withExtension: "strings", subdirectory: "de.lproj"))
        let table = try #require(NSDictionary(contentsOf: catalog) as? [String: String])
        let search = table.filter { $0.key.hasPrefix("search.") || $0.key.hasPrefix("state.search") || $0.key.hasPrefix("state.noMatches") || $0.key.hasPrefix("state.searching") }
        #expect(!search.isEmpty)
        for (key, value) in search {
            #expect(!value.contains("Element"), "\(key): \(value)")
            #expect(!value.contains("\""), "\(key): \(value)")
            #expect(!value.contains(" Sie "), "\(key): \(value)")
        }
    }
}
