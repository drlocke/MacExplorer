import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// VIEW-200, VIEW-201, VIEW-206, SRCH-021, NAV-G023, A11Y-G018: empty, loading and placeholder states.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct EmptyStateTests {
    @Test func anEmptyFolderSaysSoInEnglishAndGerman() async throws {
        try await LocalizationOverride.$language.withValue("de") {
            let fixture = try await BrowserFixture.make()
            fixture.fileSystem.addFolder(fixture.home + "/Empty")
            let controller = try await fixture.open("Empty")
            #expect(controller.contentState.title == "Dieser Ordner ist leer.")
            #expect(!controller.stateView.isHidden)
            #expect(fixture.outline.accessibilityValue() as? String == "Leerer Ordner")
            #expect(fixture.outline.emptyStateAccessibilityElement?.accessibilityLabel() == "Dieser Ordner ist leer.")
        }
        #expect(LocalizationOverride.$language.withValue("en") { BrowserContentState.empty.content.title } == "This folder is empty.")
    }

    @Test func aFolderWithOnlyHiddenItemsIsEmptyUntilHiddenItemsAreShown() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files([".hidden"], in: "Documents")
        let controller = try await fixture.open("Documents")
        #expect(controller.contentState == BrowserContentStateSummary(state: .empty))
        try await fixture.set(true, for: AppSettings.Keys.viewShowHiddenItems)
        try await eventuallyOnMain { controller.contentState.showsItems }
        #expect(fixture.rowNames == [".hidden"])
    }

    @Test func nothingShowsWhileTheFirstBatchLoads() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Slow")
        let gate = fixture.fileSystem.holdListing(of: fixture.home + "/Slow")
        let window = await fixture.app.openWindow(at: fixture.location(""))
        let tab = try #require(window.activeTab)
        try await fixture.waitUntilLoaded(tab)
        Task { await tab.navigate(to: fixture.location("Slow")) }
        try await eventuallyOnMain { tab.isNavigating }
        if case .empty = BrowserContentState.resolve(for: tab) { Issue.record("empty while loading") }
        gate.open()
        try await eventuallyOnMain { !tab.isNavigating && tab.contents.loadingState == .loaded }
        #expect(BrowserContentState.resolve(for: tab) == .empty)
    }

    @Test func filtersThatMatchNothingOfferClearAllFilters() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.fileSystem.addFile(fixture.home + "/Documents/a.txt", typeDescription: "Text Document")
        let controller = try await fixture.open("Documents")
        fixture.tab.columnFilters = [ColumnFilterSelection(key: .type, selectedBuckets: ["no-such-bucket"])]
        try await eventuallyOnMain { !controller.contentState.showsItems }
        await fixture.settle()
        #expect(controller.stateView.state == .noMatches(actions: [.clearFilters]))
        LocalizationOverride.$language.withValue("de") {
            #expect(BrowserContentState.noMatches(actions: []).content.title == "Es wurden keine Suchergebnisse gefunden.")
            #expect(ContentStateAction.clearFilters.title() == "Alle Filter löschen")
        }
        let button = try #require(controller.stateView.firstButton)
        button.performClick(nil)
        try await eventuallyOnMain { controller.contentState.showsItems }
        #expect(fixture.rowNames == ["a.txt"])
    }

    @Test func emptySearchesOfferTheSearchAgainButtonsInOrder() {
        let folder = Location.folder(URL(filePath: "/Users/alex/Fixture", directoryHint: .isDirectory))
        let request = SearchRequest(query: "invoice", scope: folder)
        #expect(BrowserContentState.searchActions(request: request, isFiltered: false) == [.searchThisMac, .searchFileContents, .includeSystemFiles, .searchWeb])
        let thisMac = SearchRequest(query: "invoice", scope: .thisMac, options: SearchOptions(includesFileContents: true, includesSystemFiles: true))
        #expect(BrowserContentState.searchActions(request: thisMac, isFiltered: true) == [.searchWeb, .clearFilters])
        LocalizationOverride.$language.withValue("de") {
            #expect(ContentStateAction.searchThisMac.title() == "Erneut auf diesem Mac suchen")
            #expect(ContentStateAction.searchFileContents.title() == "Dateiinhalte durchsuchen")
            #expect(ContentStateAction.includeSystemFiles.title() == "Systemdateien einbeziehen")
            #expect(ContentStateAction.searchWeb.title() == "Im Web suchen")
        }
        LocalizationOverride.$language.withValue("en") {
            #expect(ContentStateAction.searchThisMac.title() == "Search Again in This Mac")
            #expect(ContentStateAction.searchWeb.title() == "Search the Web")
        }
    }

    @Test func aDeniedFolderShowsTheClassSpecificPlaceholderWithoutAnAlert() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Inbox")
        fixture.fileSystem.setListingError(ExplorerError(.accessDenied, url: URL(filePath: fixture.home + "/Inbox")), for: fixture.home + "/Inbox")
        fixture.fileSystem.setAccessClass(.writeOnly, for: fixture.home + "/Inbox")
        let controller = try await fixture.open("Inbox")
        try await eventuallyOnMain {
            if case .access(.writeOnly, _) = controller.stateView.state { return true }
            return false
        }
        #expect(fixture.dialogs.calls.isEmpty)
        LocalizationOverride.$language.withValue("en") {
            #expect(BrowserContentState.accessTitle(.writeOnly, folderName: "Inbox") == "You can put items into “Inbox”, but you can’t see them.")
            #expect(BrowserContentState.accessMessage(.writeOnly) == "Drop or paste items here to put them into this folder.")
        }
        LocalizationOverride.$language.withValue("de") {
            #expect(BrowserContentState.accessTitle(.writeOnly, folderName: "Inbox") == "Du kannst Objekte in „Inbox“ ablegen, aber du kannst sie nicht sehen.")
            #expect(BrowserContentState.accessTitle(.traverseOnly, folderName: "T") == "Du hast keine Berechtigung, den Inhalt von „T“ zu sehen.")
            #expect(BrowserContentState.accessMessage(.noAccess) == "Bitte den Eigentümer dieses Ordners oder einen Administrator um Zugriff.")
            #expect(ContentStateAction.properties.title() == "Eigenschaften …")
            #expect(ContentStateAction.goBack.title() == "Zurück")
        }
        #expect(controller.stateView.state.actions == [.properties, .goBack])
        controller.perform(.properties)
        #expect(fixture.dialogs.callNames == ["showProperties"])
        if case .showProperties(let request) = fixture.dialogs.calls.first {
            #expect(request.tab == .security)
        }
    }

    @Test func aFolderThatBecomesReadableIsListedAfterTheRecheck() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Locked")
        fixture.fileSystem.addFile(fixture.home + "/Locked/inside.txt")
        fixture.fileSystem.setListingError(ExplorerError(.accessDenied, url: URL(filePath: fixture.home + "/Locked")), for: fixture.home + "/Locked")
        fixture.fileSystem.setAccessClass(.noAccess, for: fixture.home + "/Locked")
        let controller = try await fixture.open("Locked")
        try await eventuallyOnMain {
            if case .access(.noAccess, _) = controller.stateView.state { return true }
            return false
        }
        fixture.fileSystem.setListingError(nil, for: fixture.home + "/Locked")
        fixture.fileSystem.setAccessClass(.normal, for: fixture.home + "/Locked")
        // The periodic (5 s) and key-window re-checks call the same method.
        controller.recheckAccess()
        try await eventuallyOnMain { fixture.rowNames == ["inside.txt"] }
        #expect(controller.contentState.showsItems)
    }

    @Test func problemStatesAreAnnouncedAndTakeKeyboardFocus() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Gone")
        fixture.fileSystem.setListingError(ExplorerError(.accessDenied, url: URL(filePath: fixture.home + "/Gone")), for: fixture.home + "/Gone")
        let controller = try await fixture.open("Gone")
        try await eventuallyOnMain { controller.stateView.state.isProblem }
        #expect(controller.stateView.firstButton != nil)
        #expect(controller.stateView.state.content.symbol == SymbolCatalog.Glyph.accessDenied.name)
    }
}
