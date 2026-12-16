import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// The search field (SRCH-001, SRCH-003 … SRCH-005, SRCH-009, SRCH-064, SRCH-085, SEARCH-G017).
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct SearchFieldControllerTests {
    private func setUp(_ fixture: ChromeFixture, at path: String = "Documents") async throws -> (WindowModel, SearchFieldController) {
        fixture.fileSystem.addFolder(fixture.home + "/" + path)
        let window = try await fixture.openWindow(at: path)
        let controller = SearchFieldController(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(controller.field, size: NSSize(width: 300, height: 26))
        controller.update()
        return (window, controller)
    }

    private func type(_ text: String, into controller: SearchFieldController) {
        controller.field.stringValue = text
        controller.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: controller.field))
    }

    // MARK: SRCH-001

    @Test func placeholderNamesTheScopeInBothLanguages() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, _) = try await setUp(fixture)
        let english = LocalizationOverride.withLanguage("en") {
            let controller = SearchFieldController(windowModel: window, dependencies: fixture.dependencies)
            controller.update()
            return controller
        }
        #expect(english.field.placeholderString == "Search Documents")
        #expect(english.field.accessibilityLabel() == "Search Documents")
        let german = LocalizationOverride.withLanguage("de") {
            let controller = SearchFieldController(windowModel: window, dependencies: fixture.dependencies)
            controller.update()
            return controller
        }
        #expect(german.field.placeholderString == "Documents durchsuchen")
        #expect(english.field.toolTip?.contains("⌘F") == true)
    }

    @Test func thisMacDefaultScopeChangesThePlaceholder() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.searchDefaultScope.name: .string("thisMac")])
        let (window, _) = try await setUp(fixture)
        let controller = LocalizationOverride.withLanguage("en") {
            let controller = SearchFieldController(windowModel: window, dependencies: fixture.dependencies)
            controller.update()
            return controller
        }
        #expect(controller.field.placeholderString == "Search This Mac")
        #expect(controller.minimumLiveQueryLength == 2)
    }

    @Test func noRecentsMenuAndNoImmediateSending() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller) = try await setUp(fixture)
        let cell = try #require(controller.field.cell as? NSSearchFieldCell)
        #expect(cell.searchMenuTemplate == nil)
        #expect(cell.recentsAutosaveName == nil)
        #expect(!cell.sendsSearchStringImmediately)
        #expect(!cell.sendsWholeSearchString)
        #expect(controller.field.cell is ChromeSearchFieldCell)
    }

    // MARK: SRCH-003

    @Test func typingSearchesAfter250Milliseconds() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller) = try await setUp(fixture)
        let tab = try #require(window.activeTab)
        type("r", into: controller)
        type("re", into: controller)
        type("report", into: controller)
        fixture.scheduler.advance(by: 0.2)
        await fixture.settle()
        if case .search = tab.location { Issue.record("searched before the debounce") }
        fixture.scheduler.advance(by: 0.06)
        try await eventuallyOnMain {
            if case .search(let request) = tab.location { return request.query == "report" }
            return false
        }
        #expect(tab.search.queryText == "report")
    }

    @Test func thisMacNeedsTwoCharactersWhileTypingButReturnAlwaysRuns() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.searchDefaultScope.name: .string("thisMac")])
        let (window, controller) = try await setUp(fixture)
        let tab = try #require(window.activeTab)
        type("x", into: controller)
        fixture.scheduler.advance(by: 0.3)
        await fixture.settle()
        if case .search = tab.location { Issue.record("a 1-character This Mac search ran while typing") }
        controller.runNow()
        try await eventuallyOnMain {
            if case .search = tab.location { return true }
            return false
        }
    }

    @Test func withResultsWhileTypingOffOnlyReturnSearches() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.searchResultsWhileTyping.name: .bool(false)])
        let (window, controller) = try await setUp(fixture)
        let tab = try #require(window.activeTab)
        type("invoice", into: controller)
        fixture.scheduler.advance(by: 1)
        await fixture.settle()
        if case .search = tab.location { Issue.record("searched while typing") }
        let editor = SearchFieldEditor()
        #expect(controller.control(controller.field, textView: editor, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        try await eventuallyOnMain {
            if case .search(let request) = tab.location { return request.query == "invoice" }
            return false
        }
    }

    @Test func deletingAllTextEndsTheSearch() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller) = try await setUp(fixture)
        let tab = try #require(window.activeTab)
        let searched = tab.location
        type("abc", into: controller)
        controller.runNow()
        try await eventuallyOnMain { tab.search.isActive }
        type("", into: controller)
        try await eventuallyOnMain { tab.location == searched }
    }

    // MARK: SRCH-004

    @Test func escapeClosesTheListThenTheSearchThenFocusesTheList() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller) = try await setUp(fixture)
        let tab = try #require(window.activeTab)
        let browser = RecordingBrowserViewController()
        tab.browserView = browser
        let searched = tab.location
        _ = fixture.app.stores.searchHistory.record("old query")
        type("abc", into: controller)
        controller.runNow()
        try await eventuallyOnMain { tab.search.isActive }
        controller.showSuggestions(for: "", selectFirst: false)
        controller.field.stringValue = "abc"
        try await eventuallyOnMain { true }
        controller.showSuggestions(for: "abc", selectFirst: false)
        try await eventuallyOnMain { controller.panel.isVisible }
        controller.escape()
        #expect(!controller.panel.isVisible)
        #expect(tab.search.isActive)
        controller.escape()
        try await eventuallyOnMain { tab.location == searched }
        #expect(controller.field.stringValue.isEmpty)
        controller.escape()
        #expect(browser.calls.contains("focusItemList"))
    }

    // MARK: SRCH-005, SRCH-084, SRCH-085

    @Test func recentSearchesAppearForTheEmptyFieldAndCanBeRemoved() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller) = try await setUp(fixture)
        _ = fixture.app.stores.searchHistory.record("first")
        _ = fixture.app.stores.searchHistory.record("second")
        let rows = await LocalizationOverride.$language.withValue("en") { await controller.suggestions(for: "") }
        #expect(rows.first?.title == "Recent searches")
        #expect(rows.dropFirst().map(\.title) == ["second", "first"])
        controller.showSuggestions(for: "", selectFirst: true)
        try await eventuallyOnMain { controller.panel.isVisible && controller.panel.selectedIndex == 1 }
        #expect(controller.panel.removeSelected())
        #expect(!fixture.app.stores.searchHistory.recentEntries().map(\.query).contains("second"))
        #expect(controller.panel.selectedIndex == 1)
        #expect(controller.rows.count == 2)
        controller.choose(at: 1, modifiers: [])
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain {
            if case .search(let request) = tab.location { return request.query == "first" }
            return false
        }
    }

    @Test func downOpensTheListAndUpOnTheFirstRowReturnsToTheText() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller) = try await setUp(fixture)
        _ = fixture.app.stores.searchHistory.record("alpha")
        let editor = SearchFieldEditor()
        #expect(controller.control(controller.field, textView: editor, doCommandBy: #selector(NSResponder.moveDown(_:))))
        try await eventuallyOnMain { controller.panel.isVisible }
        try await eventuallyOnMain { controller.panel.selectedIndex == 1 }
        #expect(controller.control(controller.field, textView: editor, doCommandBy: #selector(NSResponder.moveUp(_:))))
        #expect(controller.panel.selectedIndex == nil)
        #expect(controller.panel.window?.frame.width ?? 0 >= 320)
        #expect(controller.panel.table.accessibilityLabel() != nil)
    }

    @Test func tabMovesFocusToTheItemList() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller) = try await setUp(fixture)
        let browser = RecordingBrowserViewController()
        let tab = try #require(window.activeTab)
        tab.browserView = browser
        // Without search results ⇥ follows the window's ⇥ order (A11Y-G047).
        #expect(!controller.control(controller.field, textView: SearchFieldEditor(), doCommandBy: #selector(NSResponder.insertTab(_:))))
        #expect(!browser.calls.contains("focusItemList"))
        // While results are shown ⇥ goes straight to them (SRCH-005).
        await tab.search.search("report", commit: true)
        try await eventuallyOnMain("the search is shown") { tab.search.isActive }
        tab.browserView = browser
        #expect(controller.control(controller.field, textView: SearchFieldEditor(), doCommandBy: #selector(NSResponder.insertTab(_:))))
        #expect(browser.calls.contains("focusItemList"))
    }

    // MARK: SEARCH-G017

    @Test func tagRowsAddTheConditionOrOpenTheTagView() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller) = try await setUp(fixture)
        _ = fixture.app.stores.tags.add("Rot", color: .red)
        let rows = await LocalizationOverride.$language.withValue("de") { await controller.suggestions(for: "report ro") }
        let tagIndex = try #require(rows.firstIndex { if case .tag = $0.kind { return true } else { return false } })
        #expect(rows[tagIndex].title == "Rot")
        #expect(rows.contains { if case .showAllTagged = $0.kind { return $0.title == "Alle Objekte mit dem Tag „Rot“ anzeigen" } else { return false } })
        controller.field.stringValue = "report ro"
        controller.present(rows)
        controller.choose(at: tagIndex, modifiers: [])
        #expect(controller.field.stringValue == "report tags:=\"Rot\"")
        controller.present(rows)
        controller.choose(at: tagIndex, modifiers: [.command])
        #expect(window.tabs.count == 2)
        #expect(window.activeTab?.location == .tag(TagRef(name: "Rot", color: .red)))
    }

    // MARK: SRCH-064

    @Test func filterKeywordsFollowTheFolderTypeAndSkipUsedOnes() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller) = try await setUp(fixture)
        let keywords = LocalizationOverride.withLanguage("en") { controller.filterKeywords(excluding: "") }
        #expect(keywords.contains("kind"))
        #expect(keywords.contains("size"))
        let without = LocalizationOverride.withLanguage("en") { controller.filterKeywords(excluding: "kind:folder") }
        #expect(!without.contains("kind"))
        let german = LocalizationOverride.withLanguage("de") { controller.filterKeywords(excluding: "") }
        #expect(german.contains { $0.lowercased() == "art" || $0.lowercased() == "größe" })
    }

    @Test func choosingAFilterInsertsTheKeyword() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller) = try await setUp(fixture)
        let rows = await LocalizationOverride.$language.withValue("en") { await controller.suggestions(for: "report") }
        let index = try #require(rows.firstIndex { if case .filter("kind") = $0.kind { return true } else { return false } })
        controller.field.stringValue = "report"
        controller.present(rows)
        controller.choose(at: index, modifiers: [])
        #expect(controller.field.stringValue == "report kind:")
    }

    // MARK: Focus (SRCH-002)

    @Test func focusSelectsTheWholeText() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller) = try await setUp(fixture)
        controller.focus(query: "hello")
        let editor = try #require(controller.field.currentEditor())
        #expect(editor.selectedRange == NSRange(location: 0, length: 5))
        #expect(editor is SearchFieldEditor)
    }

    // MARK: Options menu (SRCH-082)

    @Test func magnifierShowsTheSearchOptionsWithTheCommandsEntries() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller) = try await setUp(fixture)
        var requested: [(MenuLayout.DynamicSource, CommandID)] = []
        fixture.dependencies.commandMenuEntries = { source, parent, _ in
            requested.append((source, parent))
            guard source == .datePeriods else { return [] }
            return [ChromeMenuEntry(command: .searchDateModified, title: "Today", payload: .integer(0))]
        }
        let menu = try #require(await controller.optionsMenu())
        let dateModified = try #require(menu.items.first { $0.identifier?.rawValue == CommandID.searchDateModified.rawValue })
        #expect(dateModified.submenu?.items.map(\.title) == ["Today"])
        #expect(requested.contains { $0.0 == .datePeriods && $0.1 == .searchDateModified })
        #expect(Set(requested.map(\.0)).isSuperset(of: [.datePeriods, .kinds, .sizeBuckets, .otherProperties]))
        #expect(menu.item(forCommand: .searchSyntaxHelp) != nil)
        controller.showOptionsMenu()
        await controller.waitForOptionsMenu()
        #expect(fixture.popper.lastMenu === controller.lastOptionsMenu)
    }
}
