import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// The German review of the chrome's search UI (SRCH-110, D-12): the scope bar, the Search
/// Options menus of the scope bar, the command bar and the magnifier (with Advanced Options ▸ and
/// Search Syntax…), the search field and the status bar's backend line, against the German texts
/// of §6.6 and Appendix A. Search banners and the empty-search states are drawn by the Model and
/// ExplorerBrowserUI and reviewed there.
@MainActor
@Suite(.serialized, .limitedConcurrency, .timeLimit(.minutes(2))) struct SearchGermanReviewTests {
    private func installSearchHandlers(_ fixture: ChromeFixture) {
        let commands: [CommandID] = [
            .searchScopeThisMac, .searchScopeAllSubfolders, .searchScopeCurrentFolder, .searchScopeShared, .searchSearchAgainIn, .searchIncludeFileContents,
            .searchDateModified, .searchKind, .searchSize, .searchOtherProperties, .searchRecentSearches, .searchAdvancedMenu, .searchOptionsMenu,
            .searchSyntaxHelp, .searchSave, .fileOpenFileLocation, .searchClose, .searchCopyLink, .searchClearHistory, .searchIncludeSystemFiles,
            .searchIncludeZippedFolders, .searchChangeIndexedLocations,
        ]
        fixture.app.commands.register(BlockCommandHandler(commands, state: { _, _ in .enabled }, perform: { command, context in
            if command == .searchClose { await context.tab?.search.close() }
            return .performed
        }))
        // ExplorerCommands' refine lists are dynamic; one entry per list keeps the submenus.
        fixture.dependencies.commandMenuEntries = { source, parent, _ in
            switch source {
            case .datePeriods: [ChromeMenuEntry(command: parent, title: "Heute", payload: .string("today"))]
            case .kinds: [ChromeMenuEntry(command: parent, title: "Dokument", payload: .string("document"))]
            case .sizeBuckets: [ChromeMenuEntry(command: parent, title: "Klein (16 KB – 1 MB)", payload: .string("small"))]
            case .otherProperties: [ChromeMenuEntry(command: parent, title: "Typ", payload: .string("type"))]
            default: []
            }
        }
    }

    private func searchWindow(_ fixture: ChromeFixture) async throws -> (WindowModel, ExplorerWindowController, TabModel) {
        installSearchHandlers(fixture)
        fixture.files(["report.txt", "notes.txt"])
        let (window, controller) = try await fixture.paneWindow(at: "Documents", size: NSSize(width: 2_200, height: 800))
        let tab = try #require(window.activeTab)
        await tab.search.search("report", commit: true)
        try await eventuallyOnMain("the scope bar appears") { controller.scopeBarView === controller.panes.scopeBar }
        controller.layoutChrome()
        controller.panes.scopeBar.layoutSubtreeIfNeeded()
        return (window, controller, tab)
    }

    /// The titles of a menu, separators as "---".
    private func titles(_ menu: NSMenu?) -> [String] {
        (menu?.items ?? []).filter { !$0.isAlternate && !$0.isHidden }.map { $0.isSeparatorItem ? "---" : $0.title }
    }

    /// Search Options ▾ in German: the four refine submenus, Advanced Options ▸, --- Search Syntax….
    private func expectGermanSearchOptions(_ menu: NSMenu?, surface: String) throws {
        let menu = try #require(menu, "\(surface): no menu")
        #expect(titles(menu) == ["Änderungsdatum", "Art", "Größe", "Andere Eigenschaften", "Erweiterte Optionen", "---", "Suchsyntax …"], "\(surface)")
        let advanced = try #require(menu.items.first { $0.identifier?.rawValue == CommandID.searchAdvancedMenu.rawValue }?.submenu, "\(surface)")
        advanced.delegate?.menuNeedsUpdate?(advanced)
        #expect(titles(advanced) == ["Dateiinhalte", "Systemdateien", "ZIP-komprimierte Ordner", "---", "Indizierte Orte ändern …"], "\(surface)")
        let dateModified = menu.items.first { $0.identifier?.rawValue == CommandID.searchDateModified.rawValue }?.submenu
        #expect(titles(dateModified) == ["Heute"], "\(surface): the refine lists keep their entries")
    }

    // MARK: The scope bar

    @Test func theScopeBarReadsInGerman() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller, _) = try await searchWindow(fixture)
        let bar = controller.panes.scopeBar
        LocalizationOverride.withLanguage("de") { bar.update() }
        bar.layoutSubtreeIfNeeded()
        #expect(bar.titleLabel.stringValue == "Durchsuchen:")
        #expect(bar.accessibilityLabel() == "Suchoptionen")
        #expect(bar.segments.map(\.title) == ["Diesen Mac", "„Documents“", "Nur „Documents“"])
        let labels = SearchScopeBarView.itemCommands.dropLast().compactMap { bar.itemButtons[$0]?.labelText }
        #expect(labels == ["Erneut suchen in", "Inhalte", "Änderungsdatum", "Art", "Größe", "Andere Eigenschaften", "Letzte Suchvorgänge",
                           "Suchoptionen", "Suche speichern\u{00A0}…", "Dateipfad öffnen"])
        #expect(bar.itemButtons[.searchClose]?.accessibilityLabel() == "Suche schließen")
        #expect(bar.itemButtons[.searchSave]?.accessibilityLabel() == "Suche speichern", "accessibility labels drop the ellipsis")
        // English stays English (the labels follow the UI language, not the creation language).
        LocalizationOverride.withLanguage("en") { bar.update() }
        #expect(bar.titleLabel.stringValue == "Search:")
        #expect(bar.itemButtons[.searchIncludeFileContents]?.labelText == "Contents")
        #expect(bar.itemButtons[.searchOptionsMenu]?.labelText == "Search Options")
    }

    @Test func theSearchOptionsMenusOfTheScopeBarTheCommandBarAndTheMagnifierReadInGerman() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller, _) = try await searchWindow(fixture)
        // The scope bar's Search Options ▾.
        let scopeBar = controller.panes.scopeBar
        let scopeOptions = try #require(scopeBar.itemButtons[.searchOptionsMenu])
        LocalizationOverride.withLanguage("de") { scopeBar.openMenu(of: scopeOptions) }
        await scopeBar.waitForMenu()
        try expectGermanSearchOptions(scopeBar.lastMenu, surface: "scope bar")
        // The command bar's Search Options ▾ (contextual during a search).
        let commandBar = controller.panes.commandBar
        commandBar.update()
        commandBar.layoutSubtreeIfNeeded()
        let barOptions = try #require(commandBar.buttons[.searchOptionsMenu])
        LocalizationOverride.withLanguage("de") { commandBar.openMenu(of: barOptions) }
        await commandBar.waitForMenu()
        try expectGermanSearchOptions(commandBar.lastMenu, surface: "command bar")
        // The magnifier of the search field.
        let search = controller.navigationBar.search
        LocalizationOverride.withLanguage("de") { search.showOptionsMenu() }
        await search.waitForOptionsMenu()
        try expectGermanSearchOptions(search.lastOptionsMenu, surface: "magnifier")
        #expect(search.lastOptionsMenu?.title == "Suchoptionen")
        #expect(fixture.popper.lastMenu === search.lastOptionsMenu)
    }

    // MARK: The search field and the status bar

    @Test func theSearchFieldAndTheBackendLineReadInGerman() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller, tab) = try await searchWindow(fixture)
        let search = controller.navigationBar.search
        LocalizationOverride.withLanguage("de") { search.update() }
        let placeholder = try #require(search.field.placeholderString)
        #expect(placeholder.hasSuffix("durchsuchen"), "„%@ durchsuchen“: \(placeholder)")
        #expect(placeholder.contains("Documents"))
        let toolTip = try #require(search.field.toolTip)
        #expect(toolTip.hasPrefix("Aktuellen Ordner und Unterordner durchsuchen") || toolTip.hasPrefix("Diesen Mac durchsuchen"), "\(toolTip)")
        // The status bar names the backend in German once the results settle.
        try await eventuallyOnMain("the search runs") { tab.search.isRunning }
        let report = FileItem(url: fixture.url("Documents/report.txt"), kind: .file)
        fixture.fakes.search.send(.added([.init(item: report, sources: [.spotlight], matchedIn: [.name])]), query: "report")
        fixture.fakes.search.send(.finished(.init(sourcesUsed: [.spotlight], hitCount: 1)), query: "report")
        try await eventuallyOnMain("the results settle") { tab.search.run?.isSettled == true }
        let status = StatusBarView(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(status, size: NSSize(width: 1_000, height: StatusBarView.height))
        LocalizationOverride.withLanguage("de") { status.update() }
        #expect(status.noteLabel.stringValue.contains("Mit Spotlight durchsucht"), "\(status.noteLabel.stringValue)")
        #expect(status.itemCountLabel.stringValue == "1 Objekt")
        // The details pane says what the selected result matched.
        try fixture.select(["report.txt"], in: tab)
        let details = DetailsPaneModel(windowModel: window, dependencies: fixture.dependencies)
        details.setActive(true)
        LocalizationOverride.withLanguage("de") { details.refreshNow() }
        #expect(details.content.matchedIn == "Übereinstimmung in: Name")
    }
}
