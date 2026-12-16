import Foundation
import Testing
@testable import ExplorerCore

struct ColumnFilterTests {
    private typealias F = CoreModelFixtures

    private func filter(_ locale: Locale = F.enUS, now: Date = F.date(2026, 9, 23, 10)) -> ColumnFilter {
        ColumnFilter(context: ItemGrouper.Context(now: now, calendar: F.calendar(locale), locale: locale))
    }

    private var names: [FileItem] {
        ["2024 report", "apple", "Äpfel", "Jupiter", "zebra", "Москва", "Αθήνα", "😀 fun"].map { F.file($0, size: nil) }
    }

    // MARK: VIEW-061

    @Test func nameFilterListsThePresentRangesInOrderWithCounts() {
        LocalizationOverride.withLanguage("en") {
            let options = filter().options(for: .name, in: names)
            #expect(options.map(\.bucket.label) == ["0 - 9", "A - H", "I - P", "Q - Z", "Greek", "Cyrillic", "Other"])
            #expect(options.map(\.count) == [1, 2, 1, 1, 1, 1, 1])
            #expect(options[1].title == "A - H (2)")
        }
    }

    @Test func germanNameRanges() {
        LocalizationOverride.withLanguage("de") {
            let labels = filter(F.deDE).options(for: .name, in: names).map(\.bucket.label)
            #expect(labels.prefix(4) == ["0 - 9", "A - H", "I - P", "Q - Z"])
            #expect(labels.last == "Andere")
        }
    }

    @Test func checkingARangeKeepsOnlyItsNames() {
        let selection = ColumnFilterSelection(key: .name, selectedBuckets: ["name.a-h"])
        #expect(filter().apply([selection], to: names).map(\.name) == ["apple", "Äpfel"])
    }

    // MARK: VIEW-063

    @Test func sizeFilterUsesTheExactBoundaries() {
        let items = [F.file("a", size: 4_294_967_296), F.file("b", size: 4_294_967_297), F.file("c", size: 10), F.folder("Folder")]
        let options = filter().options(for: .size, in: items).map(\.bucket.id)
        #expect(options == ["size.tiny", "size.huge", "size.gigantic", "size.unspecified"])
        let gigantic = ColumnFilterSelection(key: .size, selectedBuckets: ["size.gigantic"])
        #expect(filter().apply([gigantic], to: items).map(\.name) == ["b"])
        let unspecified = ColumnFilterSelection(key: .size, selectedBuckets: ["size.unspecified"])
        #expect(filter().apply([unspecified], to: items).map(\.name) == ["Folder"])
    }

    // MARK: VIEW-060, VIEW-064

    @Test func valuesOfOneColumnCombineWithOrColumnsWithAnd() {
        let items = [
            F.file("a.pdf", size: 100, type: "PDF document"), F.file("b.txt", size: 200, type: "Text Document"),
            F.file("c.pdf", size: 50_000, type: "PDF document"), F.file("d.png", size: 10, type: "PNG image"),
        ]
        let types = ColumnFilterSelection(key: .type, selectedBuckets: ["type:pdf document"])
        #expect(filter().apply([types], to: items).map(\.name) == ["a.pdf", "c.pdf"])
        let both = ColumnFilterSelection(key: .type, selectedBuckets: ["type:pdf document", "type:text document"])
        #expect(filter().apply([both], to: items).map(\.name) == ["a.pdf", "b.txt", "c.pdf"])
        let tiny = ColumnFilterSelection(key: .size, selectedBuckets: ["size.tiny"])
        #expect(filter().apply([both, tiny], to: items).map(\.name) == ["a.pdf", "b.txt"])
        #expect(filter().options(for: .type, in: items).map(\.title) == ["PDF document (2)", "PNG image (1)", "Text Document (1)"])
    }

    @Test func multiValuedItemsMatchWhenAnyValueIsChecked() {
        let items = [
            F.file("one.docx", extra: [.authors: .strings(["Anna", "Ben"])]),
            F.file("two.docx", extra: [.authors: .strings(["Ben"])]),
            F.file("three.docx", extra: [.authors: .strings(["Carla"])]),
            F.file("none.docx"),
        ]
        let options = LocalizationOverride.withLanguage("en") { filter().options(for: .authors, in: items) }
        #expect(options.map(\.bucket.label) == ["Anna", "Ben", "Carla", "Unspecified"])
        #expect(options.map(\.count) == [1, 2, 1, 1])
        let anna = ColumnFilterSelection(key: .authors, selectedBuckets: ["value:anna"])
        #expect(filter().apply([anna], to: items).map(\.name) == ["one.docx"])
        let unspecified = ColumnFilterSelection(key: .authors, selectedBuckets: ["value.unspecified"])
        #expect(filter().apply([unspecified], to: items).map(\.name) == ["none.docx"])
    }

    @Test func folderPathFilterInSearchResults() throws {
        let root = F.root.path
        let items = [
            F.file("report1.txt", in: F.root.appendingPathComponent("A")), F.file("report2.txt", in: F.root.appendingPathComponent("A")),
            F.file("report3.txt", in: F.root.appendingPathComponent("B")), F.file("report4.txt", in: F.root.appendingPathComponent("B/Sub")),
        ]
        let options = filter().options(for: .folderPath, in: items)
        #expect(options.map(\.title) == ["\(root)/A (2)", "\(root)/B (1)", "\(root)/B/Sub (1)"])
        let onlyB = ColumnFilterSelection(key: .folderPath, selectedBuckets: [try #require(options.dropFirst().first).id])
        #expect(filter().apply([onlyB], to: items).map(\.name) == ["report3.txt"])
        let aAndB = ColumnFilterSelection(key: .folderPath, selectedBuckets: [options[0].id, options[1].id])
        #expect(filter().apply([aAndB], to: items).map(\.name) == ["report1.txt", "report2.txt", "report3.txt"])
    }

    // MARK: VIEW-062

    @Test func dateOptionsAreListedOldestFirst() {
        LocalizationOverride.withLanguage("en") {
            let items = [F.file("a", modified: F.date(2026, 9, 23, 8)), F.file("b", modified: F.date(2020, 1, 1)), F.file("c", modified: F.date(2026, 9, 22))]
            #expect(filter().options(for: .dateModified, in: items).map(\.bucket.label) == ["A long time ago", "Yesterday", "Today"])
        }
    }

    @Test func calendarRangesCombineWithBucketsUsingOr() throws {
        let calendar = F.calendar(F.deDE)
        let items = [
            F.file("sept3", modified: F.date(2026, 9, 3)), F.file("sept6", modified: F.date(2026, 9, 6)),
            F.file("today", modified: F.date(2026, 9, 23, 9)), F.file("old", modified: F.date(2025, 1, 1)),
        ]
        let range = ColumnFilter.dateRangeBucketID(from: F.date(2026, 9, 5), to: F.date(2026, 9, 1), calendar: calendar)
        #expect(range == "date.range:2026-09-01/2026-09-05")
        let interval = try #require(ColumnFilter.dateRange(fromBucketID: range, calendar: calendar))
        #expect(interval.contains(F.date(2026, 9, 5, 23, 59)))
        #expect(!interval.contains(F.date(2026, 9, 6, 0, 0)))
        let selection = ColumnFilterSelection(key: .dateModified, selectedBuckets: [range, "date.today"])
        let context = ItemGrouper.Context(now: F.date(2026, 9, 23, 10), calendar: calendar, locale: F.deDE)
        #expect(ColumnFilter(context: context).apply([selection], to: items).map(\.name) == ["sept3", "today"])
        #expect(ColumnFilter.dateRange(fromBucketID: "date.today", calendar: calendar) == nil)
    }

    // MARK: D-14, VIEW-065

    @Test func commandBarKindFilterUsesPrimaryKinds() {
        let items = [F.file("a.jpg"), F.file("b.mp4"), F.folder("Folder"), F.file("c.pdf")]
        let selection = ColumnFilter.kindSelection([.picture, .folder])
        #expect(filter().apply([selection], to: items).map(\.name) == ["a.jpg", "Folder"])
        #expect(filter().options(for: .kind, in: items).map(\.bucket.id) == ["kind.document", "kind.folder", "kind.picture", "kind.video"])
    }

    @Test func inactiveSelectionsPassEverything() {
        let items = [F.file("a"), F.file("b")]
        #expect(filter().matchingIndices(of: items, selections: [ColumnFilterSelection(key: .type)]) == [0, 1])
        #expect(filter().matches(items[0], selection: ColumnFilterSelection(key: .size)))
    }
}
