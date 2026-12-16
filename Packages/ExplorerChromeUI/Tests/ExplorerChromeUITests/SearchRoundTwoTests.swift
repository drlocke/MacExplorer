import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerSearch
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// Search criteria of the second acceptance round: the search field width of new windows
/// (SRCH-001), natural-language search in the field (SRCH-065), Search Options ▾ in the scope
/// bar (SRCH-073, SRCH-082) and Open File Location with a selected result (SRCH-081).
@MainActor
@Suite(.serialized, .limitedConcurrency, .timeLimit(.minutes(2))) struct SearchRoundTwoTests {
    private func type(_ text: String, into controller: SearchFieldController) {
        controller.field.stringValue = text
        controller.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: controller.field))
    }

    // MARK: SRCH-001 · New windows

    @Test func aNewWindowOpensWithTheLastSearchFieldWidth() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["First", "Second"])
        let first = try await fixture.openWindow(at: "First")
        let bar = NavigationBarView(windowModel: first, dependencies: fixture.dependencies)
        fixture.host(bar, size: NSSize(width: 1_100, height: 36))
        bar.layoutSubtreeIfNeeded()
        #expect(bar.displayedSearchWidth == ChromeTheme.defaultSearchFieldWidth)
        // The splitter drag ends at 320 pt.
        bar.setSearchWidth(320)
        bar.splitter.onDragEnded?()
        try await eventuallyOnMain("ui.searchField.width is stored") { fixture.app.settings[AppSettings.Keys.uiSearchFieldWidth] == 320 }
        // A new window's bar starts at the stored width.
        let second = try await fixture.openWindow(at: "Second")
        #expect(second.searchFieldWidth == nil, "the new window has no width of its own yet")
        let secondBar = NavigationBarView(windowModel: second, dependencies: fixture.dependencies)
        fixture.host(secondBar, size: NSSize(width: 1_100, height: 36))
        secondBar.layoutSubtreeIfNeeded()
        #expect(secondBar.displayedSearchWidth == 320)
    }

    // MARK: SRCH-065 · Natural language

    private func naturalLanguageFixture(available: Bool = true) async throws -> (ChromeFixture, ScriptedQueryInterpreter) {
        let interpreter = ScriptedQueryInterpreter()
        interpreter.available = available
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.searchNaturalLanguage.name: .bool(true)]) { fakes, _ in
            fakes.naturalLanguage = NaturalLanguageQueryTranslator(interpreter: interpreter)
        }
        return (fixture, interpreter)
    }

    @Test func theSparkleToggleShowsOnlyWithNaturalLanguageAndSwitchesTheSetting() async throws {
        let (fixture, _) = try await naturalLanguageFixture()
        let window = try await fixture.openWindow(at: "Documents")
        let bar = NavigationBarView(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(bar, size: NSSize(width: 1_100, height: 36))
        let search = bar.search
        LocalizationOverride.withLanguage("en") { search.update() }
        bar.layoutSubtreeIfNeeded()
        #expect(search.showsNaturalLanguageButton)
        #expect(search.naturalLanguageButton.state == .on)
        #expect(search.naturalLanguageButton.accessibilityLabel() == "Natural Language Search")
        #expect(search.naturalLanguageButton.frame.maxX <= search.field.frame.minX + 0.5, "the toggle sits before the field")
        #expect(bar.keyViews().contains { $0 === search.naturalLanguageButton })
        LocalizationOverride.withLanguage("de") { search.update() }
        #expect(search.naturalLanguageButton.accessibilityLabel() == "Suche in natürlicher Sprache")
        search.toggleNaturalLanguage()
        try await eventuallyOnMain("the toggle turns the setting off") { !fixture.app.settings[AppSettings.Keys.searchNaturalLanguage] }
        search.update()
        #expect(search.naturalLanguageButton.state == .off)
        #expect(search.showsNaturalLanguageButton, "the toggle stays while the Mac can translate")
    }

    @Test func withoutAppleIntelligenceTheToggleIsAbsent() async throws {
        let (fixture, _) = try await naturalLanguageFixture(available: false)
        let window = try await fixture.openWindow(at: "Documents")
        let bar = NavigationBarView(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(bar, size: NSSize(width: 1_100, height: 36))
        bar.search.update()
        bar.layoutSubtreeIfNeeded()
        #expect(!bar.search.showsNaturalLanguageButton)
        #expect(!bar.keyViews().contains { $0 === bar.search.naturalLanguageButton })
    }

    @Test func returnReplacesTheTypedWordsWithTheEditableAQSTranslation() async throws {
        let (fixture, interpreter) = try await naturalLanguageFixture()
        interpreter.outcome = .success(NaturalLanguageInterpretation(fileExtensions: ["pdf"], modifiedPeriod: .lastWeek))
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let controller = SearchFieldController(windowModel: window, dependencies: fixture.dependencies)
        let host = fixture.host(controller.field, size: NSSize(width: 300, height: 26))
        controller.update()
        controller.focus()
        type("pdfs from last week", into: controller)
        controller.runNow()
        #expect(controller.awaitsTranslation)
        try await eventuallyOnMain("the translation runs") { tab.search.naturalLanguageQuery == "pdfs from last week" && tab.search.isActive }
        try await eventuallyOnMain("the field shows the AQS") { controller.field.stringValue == tab.search.queryText }
        let aqs = controller.field.stringValue
        #expect(aqs.contains("ext:pdf") || aqs.contains("erweiterung:pdf"), "\(aqs)")
        #expect(!controller.awaitsTranslation)
        #expect(host.firstResponder === controller.field.currentEditor() || controller.field.currentEditor() != nil, "the field keeps focus, editable")
        // The toggle's help names the words the query came from.
        let help = LocalizationOverride.withLanguage("en") { () -> String? in
            controller.update()
            return controller.naturalLanguageButton.accessibilityHelp()
        }
        #expect(help == "Translated from “pdfs from last week”")
        // Typing after the translation is plain editing again.
        type(aqs + " budget", into: controller)
        #expect(!controller.awaitsTranslation)
        #expect(controller.field.stringValue == aqs + " budget")
    }

    // MARK: SRCH-073, SRCH-082, SRCH-081 · The scope bar

    private func installSearchHandlers(_ fixture: ChromeFixture) {
        let commands: [CommandID] = [
            .searchScopeThisMac, .searchScopeAllSubfolders, .searchScopeCurrentFolder, .searchScopeShared, .searchSearchAgainIn, .searchIncludeFileContents,
            .searchDateModified, .searchKind, .searchSize, .searchOtherProperties, .searchRecentSearches, .searchAdvancedMenu, .searchOptionsMenu,
            .searchSyntaxHelp, .searchSave, .fileOpenFileLocation, .searchClose, .searchCopyLink, .searchClearHistory, .searchIncludeSystemFiles,
            .searchIncludeZippedFolders, .searchChangeIndexedLocations,
        ]
        let log = fixture.log
        fixture.app.commands.register(BlockCommandHandler(commands, state: { command, context in
            switch command {
            case .fileOpenFileLocation:
                // ExplorerCommands' rule: one or more selected results that are real files.
                return context.items.contains { $0.archivePath == nil && $0.kind != .virtual } ? .enabled : .disabled
            default:
                return .enabled
            }
        }, perform: { command, context in
            log.record(command, context: context)
            if command == .searchClose { await context.tab?.search.close() }
            return .performed
        }))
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

    @Test func searchOptionsInTheScopeBarEndsWithSearchSyntax() async throws {
        let fixture = try await ChromeFixture.make()
        // The refine lists are dynamic (ExplorerCommands); one date period fills Date Modified ▸.
        fixture.dependencies.commandMenuEntries = { source, _, _ in
            source == .datePeriods ? [ChromeMenuEntry(command: .searchDateModified, title: "Today", payload: .string("today"))] : []
        }
        let (_, controller, _) = try await searchWindow(fixture)
        let bar = controller.panes.scopeBar
        let options = try #require(bar.itemButtons[.searchOptionsMenu])
        #expect(options.behavior == .pullDown)
        #expect(bar.itemButtons[.searchAdvancedMenu] == nil, "Advanced Options ▸ is inside Search Options ▾")
        LocalizationOverride.withLanguage("en") { bar.openMenu(of: options) }
        await bar.waitForMenu()
        let menu = try #require(bar.lastMenu)
        #expect(menu.items.last?.identifier?.rawValue == CommandID.searchSyntaxHelp.rawValue, "--- Search Syntax… comes last")
        #expect(menu.items.contains { $0.identifier?.rawValue == CommandID.searchAdvancedMenu.rawValue && $0.submenu != nil })
        let first = menu.items.first { !$0.isSeparatorItem }
        #expect(first?.identifier?.rawValue == CommandID.searchDateModified.rawValue)
        #expect(SearchScopeBarView.menuElements(of: .searchOptionsMenu) == CommandBarLayout.menu(for: .searchOptionsMenu))
    }

    @Test func openFileLocationIsEnabledWithASelectedResult() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller, tab) = try await searchWindow(fixture)
        let bar = controller.panes.scopeBar
        let open = try #require(bar.itemButtons[.fileOpenFileLocation])
        try await eventuallyOnMain("the search runs") { tab.search.isRunning }
        let report = FileItem(url: fixture.url("Documents/report.txt"), kind: .file)
        fixture.fakes.search.send(.added([.init(item: report, sources: [.crawler])]), query: "report")
        fixture.fakes.search.send(.finished(.init(hitCount: 1)), query: "report")
        try await eventuallyOnMain("the result is shown") { tab.contents.snapshot.items.contains { $0.name == "report.txt" } }
        bar.update()
        #expect(!open.isEnabled, "disabled without a selected result")
        try fixture.select(["report.txt"], in: tab)
        #expect(tab.selection.selectedItems.map(\.name) == ["report.txt"])
        bar.update()
        #expect(open.isEnabled, "enabled with a selected result")
        open.primaryAction?([])
        try await eventuallyOnMain { fixture.log.last(.fileOpenFileLocation)?.items.map(\.name) == ["report.txt"] }
        tab.selection.setSelection([], focus: nil, anchor: nil, cause: .programmatic)
        bar.update()
        #expect(!open.isEnabled)
    }
}
