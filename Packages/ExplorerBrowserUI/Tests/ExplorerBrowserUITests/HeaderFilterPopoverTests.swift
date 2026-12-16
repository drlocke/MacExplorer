import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// VIEW-060, VIEW-062, VIEWS-G272: header filters.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct HeaderFilterPopoverTests {
    private func fixture() async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make()
        for (name, type, size) in [("a.txt", "Text Document", Int64(10)), ("b.txt", "Text Document", Int64(20_000_000)), ("c.pdf", "PDF document", Int64(10)),
                                   ("d.pdf", "PDF document", Int64(30_000_000))] {
            fixture.fileSystem.addFile(fixture.home + "/Documents/" + name, size: size, typeDescription: type)
        }
        try await fixture.open("Documents")
        return fixture
    }

    @Test func theOptionsAreTheValuesOfTheUnfilteredItemsWithCounts() async throws {
        let fixture = try await fixture()
        let popover = HeaderFilterPopover(context: fixture.context, key: .type)
        popover.show(relativeTo: NSRect(x: 0, y: 0, width: 100, height: 20), of: fixture.outline)
        defer { popover.close() }
        let titles = try #require(popover.options).map(\.title)
        #expect(titles.contains("Text Document (2)"))
        #expect(titles.contains("PDF document (2)"))
        #expect(popover.checkBoxes.count == 2)
        #expect(popover.loadingLabel == nil)
        #expect(!popover.isDateColumn)
    }

    @Test func valuesOfOneColumnCombineWithOrAndColumnsWithAnd() async throws {
        let fixture = try await fixture()
        let typeOptions = try #require(ColumnFilterOptions.immediateOptions(for: .type, tab: fixture.tab))
        let pdf = try #require(typeOptions.first { $0.title.hasPrefix("PDF") })
        let text = try #require(typeOptions.first { $0.title.hasPrefix("Text") })
        ColumnFilterOptions.toggle(pdf.id, of: .type, in: fixture.tab)
        try await eventuallyOnMain { fixture.rowNames == ["c.pdf", "d.pdf"] }
        ColumnFilterOptions.toggle(text.id, of: .type, in: fixture.tab)
        try await eventuallyOnMain { fixture.rowNames.count == 4 }
        // Options still come from the unfiltered items.
        let sizeOptions = try #require(ColumnFilterOptions.immediateOptions(for: .size, tab: fixture.tab))
        let smallest = try #require(sizeOptions.first)
        ColumnFilterOptions.toggle(smallest.id, of: .size, in: fixture.tab)
        try await eventuallyOnMain { fixture.rowNames == ["a.txt", "c.pdf"] }
        #expect(fixture.tab.columnFilters.count == 2)
        let details = try #require(fixture.details)
        await fixture.settle()
        #expect((details.tableColumn(for: .type)?.headerCell as? DetailsHeaderCell)?.isFilterActive == true)
        fixture.tab.clearFilters()
        try await eventuallyOnMain { fixture.rowNames.count == 4 }
    }

    @Test func slowOptionsShowComputingFiltersFirst() async throws {
        let fixture = try await fixture()
        let popover = HeaderFilterPopover(context: fixture.context, key: .type)
        popover.loadOptions()
        #expect(popover.options == nil)
        #expect(popover.loadingLabel?.stringValue == loc("filter.computing"))
        try await eventuallyOnMain { popover.options != nil }
        #expect(popover.loadingLabel == nil)
        #expect(popover.checkBoxes.count == 2)
        popover.toggle(try #require(popover.options?.first?.id))
        #expect(fixture.tab.columnFilters.count == 1)
        #expect(popover.checkBoxes.first?.state == .on)
    }

    @Test func dateColumnsShowTheCalendarAndCombineRangesWithBuckets() async throws {
        let fixture = try await fixture()
        let popover = HeaderFilterPopover(context: fixture.context, key: .dateModified)
        #expect(popover.isDateColumn)
        popover.show(relativeTo: NSRect(x: 0, y: 0, width: 100, height: 20), of: fixture.outline)
        defer { popover.close() }
        #expect(popover.datePicker?.datePickerMode == .range)
        LocalizationOverride.$language.withValue("de") {
            #expect(loc("filter.date.prompt") == "Wähle ein Datum oder einen Datumsbereich aus:")
        }
        let calendar = Calendar(identifier: .gregorian)
        let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 9, day: 1)))
        let end = try #require(calendar.date(from: DateComponents(year: 2026, month: 9, day: 5)))
        ColumnFilterOptions.setDateRange(start...end, of: .dateModified, in: fixture.tab, calendar: calendar)
        let buckets = ColumnFilterOptions.selectedBuckets(of: .dateModified, in: fixture.tab)
        #expect(buckets == [ColumnFilter.dateRangeBucketID(from: start, to: end, calendar: calendar)])
        ColumnFilterOptions.setDateRange(nil, of: .dateModified, in: fixture.tab, calendar: calendar)
        #expect(ColumnFilterOptions.selectedBuckets(of: .dateModified, in: fixture.tab).isEmpty)
    }

    @Test func theHeaderShowsTheFilterGlyphForFilterableColumnsOnly() async throws {
        let fixture = try await fixture()
        let details = try #require(fixture.details)
        let type = try #require(details.tableColumn(for: .type)?.headerCell as? DetailsHeaderCell)
        #expect(type.isFilterable)
        let index = try #require(fixture.outline.tableColumns.firstIndex { $0.identifier.rawValue == PropertyKey.type.rawValue })
        details.headerView.setHoveredColumn(index)
        #expect(type.showsFilterGlyph)
        details.headerView.setHoveredColumn(nil)
        #expect(!type.showsFilterGlyph)
    }
}
