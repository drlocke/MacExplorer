import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// The values of a typed filter keyword in the search field (SRCH-064): the calendar popover of
/// date keywords, the kind, size and duration lists and the values of the scope with counts.
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct SearchValueCompletionTests {
    private func setUp(_ fixture: ChromeFixture, at path: String = "Documents") async throws -> (WindowModel, SearchFieldController) {
        let window = try await fixture.openWindow(at: path)
        try await fixture.waitUntilLoaded(window.activeTab)
        let controller = SearchFieldController(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(controller.field, size: NSSize(width: 300, height: 26))
        controller.update()
        return (window, controller)
    }

    private func type(_ text: String, into controller: SearchFieldController) {
        controller.field.stringValue = text
        controller.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: controller.field))
    }

    private static let gregorian: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin") ?? .gmt
        return calendar
    }()

    private static func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        gregorian.date(from: DateComponents(year: year, month: month, day: day)) ?? .distantPast
    }

    // MARK: Parsing

    @Test func aKeywordWithItsColonWaitsForAValue() {
        LocalizationOverride.withLanguage("en") {
            #expect(SearchValueCompletion.pending(in: "datemodified:")?.key == .dateModified)
            #expect(SearchValueCompletion.pending(in: "datemodified:")?.usesCalendar == true)
            #expect(SearchValueCompletion.pending(in: "report kind:")?.key == .kind)
            #expect(SearchValueCompletion.pending(in: "report kind:")?.prefix == "report kind:")
            #expect(SearchValueCompletion.pending(in: "-size:")?.valueType == .size)
            #expect(SearchValueCompletion.pending(in: "(tags:")?.key == .tags)
            #expect(SearchValueCompletion.pending(in: "author:")?.key == .authors)
            #expect(SearchValueCompletion.pending(in: "type:")?.key == .type)
            #expect(SearchValueCompletion.pending(in: "kind:=pic") == nil, "a value follows already")
            #expect(SearchValueCompletion.pending(in: "kind") == nil)
            #expect(SearchValueCompletion.pending(in: "nosuchkeyword:") == nil)
            #expect(SearchValueCompletion.pending(in: "width:") == nil, "numbers have no value list")
            #expect(SearchValueCompletion.pending(in: "name:") == nil, "every name is different")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(SearchValueCompletion.pending(in: "änderungsdatum:")?.key == .dateModified)
            #expect(SearchValueCompletion.pending(in: "art:")?.key == .kind)
        }
    }

    @Test func valuesAreQuotedWhenTheyContainSpacesOrSyntax() {
        #expect(SearchValueCompletion.quotedIfNeeded("Red") == "Red")
        #expect(SearchValueCompletion.quotedIfNeeded("Plain Text") == "\"Plain Text\"")
        #expect(SearchValueCompletion.quotedIfNeeded("a\"b") == "\"a\\\"b\"")
        #expect(SearchValueCompletion.quotedIfNeeded("x:y") == "\"x:y\"")
    }

    // MARK: Dates

    @Test func datesUseTheShortDateWithAFourDigitYear() {
        let start = Self.day(2026, 9, 1)
        let end = Self.day(2026, 9, 15)
        let german = SearchValueCompletion.dateText(from: start, to: end, locale: Locale(identifier: "de_DE"), calendar: Self.gregorian)
        #expect(german == "01.09.2026..15.09.2026")
        let english = SearchValueCompletion.dateText(from: end, to: start, locale: Locale(identifier: "en_US"), calendar: Self.gregorian)
        #expect(english == "9/1/2026..9/15/2026", "the bounds are ordered")
        #expect(SearchValueCompletion.dateText(from: start, to: start, locale: Locale(identifier: "de_DE"), calendar: Self.gregorian) == "01.09.2026")
        let parsed = AQSDateParser(locale: Locale(identifier: "de_DE"), calendar: Self.gregorian, now: end).parse("01.09.2026")
        #expect(parsed?.start == start, "the query parser reads the inserted text")
    }

    @Test func thePeriodChoicesFollowTheSearchBuilder() {
        LocalizationOverride.withLanguage("en") {
            #expect(SearchValueCompletion.dateChoices.map(SearchValueCompletion.title(of:)) == [
                "Today", "Yesterday", "This week", "Last week", "This month", "Last month", "This year", "Last year", "Earlier this year", "A long time ago",
            ])
        }
        LocalizationOverride.withLanguage("de") {
            #expect(SearchValueCompletion.title(of: .bucket(.longTimeAgo)) == "Vor langer Zeit")
        }
        #expect(SearchValueCompletion.value(of: .lastWeek, language: .english) == "last week")
        #expect(SearchValueCompletion.value(of: .lastWeek, language: .german) == "letzte woche")
    }

    @Test func aDateKeywordOpensTheCalendarAndAPickedRangeIsInserted() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller) = try await setUp(fixture)
        controller.dateLocale = Locale(identifier: "de_DE")
        controller.datePopover.calendar = Self.gregorian
        try await LocalizationOverride.$language.withValue("en") {
            type("report datemodified:", into: controller)
            fixture.scheduler.advance(by: 0.3)
            try await eventuallyOnMain("the calendar opens") { controller.datePopover.isPresented }
            #expect(controller.datePopover.key == .dateModified)
            #expect(controller.datePopover.titleField.stringValue == PropertyCatalog.descriptor(for: .dateModified)?.title)
            #expect(controller.datePopover.picker.datePickerMode == .range)
            #expect(controller.datePopover.picker.datePickerStyle == .clockAndCalendar)
            #expect(controller.datePopover.choiceButtons.count == 10)
            #expect(!controller.panel.isVisible, "no list besides the calendar")
            if case .search = try #require(window.activeTab).location { Issue.record("the incomplete keyword was searched") }
            controller.datePopover.pick(from: Self.day(2026, 9, 1), to: Self.day(2026, 9, 15))
            #expect(controller.field.stringValue == "report datemodified:01.09.2026..15.09.2026")
            #expect(controller.datePopover.isPresented, "more days can be picked")
            controller.datePopover.pick(from: Self.day(2026, 9, 3), to: Self.day(2026, 9, 3))
            #expect(controller.field.stringValue == "report datemodified:03.09.2026", "a new pick replaces the value")
            fixture.scheduler.advance(by: 0.3)
            let tab = try #require(window.activeTab)
            try await eventuallyOnMain("the live search follows") {
                if case .search(let request) = tab.location { return request.query == "report datemodified:03.09.2026" }
                return false
            }
            #expect(controller.datePopover.isPresented)
            let editor = SearchFieldEditor()
            #expect(controller.control(controller.field, textView: editor, doCommandBy: #selector(NSResponder.insertNewline(_:))))
            #expect(!controller.datePopover.isPresented, "↩ runs the search and closes the calendar")
        }
    }

    @Test func aPeriodChoiceIsInsertedAndSearched() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller) = try await setUp(fixture)
        try await LocalizationOverride.$language.withValue("en") {
            type("datemodified:", into: controller)
            fixture.scheduler.advance(by: 0.3)
            try await eventuallyOnMain { controller.datePopover.isPresented }
            controller.datePopover.choose(.lastWeek)
            #expect(controller.field.stringValue == "datemodified:last week")
            #expect(!controller.datePopover.isPresented)
            let tab = try #require(window.activeTab)
            try await eventuallyOnMain("searched at once") {
                if case .search(let request) = tab.location { return request.query == "datemodified:last week" }
                return false
            }
        }
    }

    @Test func escapeClosesTheCalendarFirst() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller) = try await setUp(fixture)
        try await LocalizationOverride.$language.withValue("en") {
            type("datemodified:", into: controller)
            fixture.scheduler.advance(by: 0.3)
            try await eventuallyOnMain { controller.datePopover.isPresented }
            controller.escape()
            #expect(!controller.datePopover.isPresented)
            #expect(controller.field.stringValue == "datemodified:", "the text stays")
            type("datemodified:today", into: controller)
            fixture.scheduler.advance(by: 0.3)
            await fixture.settle()
            #expect(!controller.datePopover.isPresented, "no calendar once a value follows")
        }
    }

    // MARK: Lists

    @Test func kindListsEveryKindWithTheCountsOfTheFolder() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.fileSystem.addFile(fixture.home + "/Documents/a.jpg")
        fixture.fileSystem.addFile(fixture.home + "/Documents/b.png")
        fixture.fileSystem.addFile(fixture.home + "/Documents/c.txt")
        let (window, controller) = try await setUp(fixture)
        try await LocalizationOverride.$language.withValue("en") {
            try await eventuallyOnMain { window.activeTab?.contents.snapshot.items.count == 3 }
            let rows = await controller.suggestions(for: "kind:")
            #expect(rows.first?.kind == .header)
            #expect(rows.first?.title == PropertyCatalog.descriptor(for: .kind)?.title)
            let picture = try #require(rows.first { $0.title == AQSKeywordTable.Kind.picture.localizedTitle })
            #expect(picture.badge == "2")
            #expect(rows.count == AQSQueryEditor.kindChoices.count + 1)
            controller.field.stringValue = "kind:"
            controller.present(rows)
            let index = try #require(rows.firstIndex(of: picture))
            controller.choose(at: index, modifiers: [])
            #expect(controller.field.stringValue == "kind:=picture")
            let tab = try #require(window.activeTab)
            try await eventuallyOnMain {
                if case .search(let request) = tab.location { return request.query == "kind:=picture" }
                return false
            }
        }
    }

    @Test func sizeListsTheBucketsInTheQueryLanguage() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller) = try await setUp(fixture)
        let rows = await LocalizationOverride.$language.withValue("de") { await controller.suggestions(for: "größe:") }
        let values = rows.compactMap { row -> String? in
            if case .value(let text) = row.kind { return text }
            return nil
        }
        #expect(values.count == AQSQueryEditor.sizeChoices.count)
        #expect(values.first == "größe:" + AQSQueryEditor.sizeChoices[0].keywordValue(language: .german))
    }

    @Test func tagsListTheTagsOfTheScopeWithCounts() async throws {
        let fixture = try await ChromeFixture.make()
        let red = FinderTag(name: "Red", color: .red)
        let work = FinderTag(name: "Work Items", color: .blue)
        fixture.fileSystem.addFile(fixture.home + "/Documents/a.txt", tags: [red, work])
        fixture.fileSystem.addFile(fixture.home + "/Documents/b.txt", tags: [red])
        fixture.fileSystem.addFile(fixture.home + "/Documents/c.txt")
        let (window, controller) = try await setUp(fixture)
        try await eventuallyOnMain { window.activeTab?.contents.snapshot.items.count == 3 }
        let rows = await LocalizationOverride.$language.withValue("en") { await controller.suggestions(for: "report tags:") }
        let values = rows.filter { if case .value = $0.kind { return true } else { return false } }
        #expect(values.map(\.title) == ["Red", "Work Items"], "most frequent first")
        #expect(values.map(\.badge) == ["2", "1"])
        #expect(values.last?.kind == .value("report tags:\"Work Items\""))
    }

    @Test func theProvidersValueListsWinOverTheFolderCounts() async throws {
        let fixture = try await ChromeFixture.make()
        let provider = ValueListProvider()
        provider.values = [SearchValueSuggestion(value: "Alex", count: 40), SearchValueSuggestion(value: "Sam", count: 3)]
        fixture.dependencies.searchSuggestions = provider
        let (_, controller) = try await setUp(fixture)
        let rows = await LocalizationOverride.$language.withValue("en") { await controller.suggestions(for: "author:") }
        #expect(rows.filter { if case .value = $0.kind { return true } else { return false } }.map(\.title) == ["Alex", "Sam"])
        #expect(provider.requestedKeys == [.authors])
    }

    @Test func choosingAFilterKeywordShowsItsValuesAtOnce() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller) = try await setUp(fixture)
        try await LocalizationOverride.$language.withValue("en") {
            let rows = await controller.suggestions(for: "report")
            let index = try #require(rows.firstIndex { if case .filter("kind") = $0.kind { return true } else { return false } })
            controller.field.stringValue = "report"
            controller.present(rows)
            controller.choose(at: index, modifiers: [])
            #expect(controller.field.stringValue == "report kind:")
            try await eventuallyOnMain("the kinds follow") {
                controller.rows.contains { if case .value = $0.kind { return true } else { return false } }
            }
        }
    }

    @Test func withoutFilterSuggestionsNoValuesAreOffered() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.searchFileSuggestions.name: .bool(false)])
        let (_, controller) = try await setUp(fixture)
        let rows = await LocalizationOverride.$language.withValue("en") { await controller.suggestions(for: "kind:") }
        #expect(!rows.contains { if case .value = $0.kind { return true } else { return false } })
        #expect(controller.pendingValue(in: "datemodified:") == nil)
    }
}

/// A suggestion provider with Spotlight-like value lists.
@MainActor
private final class ValueListProvider: SearchSuggestionProviding {
    var values: [SearchValueSuggestion] = []
    private(set) var requestedKeys: [PropertyKey] = []

    func fileSuggestions(for text: String, in tab: TabModel) async -> [SearchFileSuggestion] { [] }
    func tagSuggestions(for text: String) async -> [SearchTagSuggestion] { [] }
    func valueSuggestions(for key: PropertyKey, in tab: TabModel) async -> [SearchValueSuggestion]? {
        requestedKeys.append(key)
        return values
    }
}
