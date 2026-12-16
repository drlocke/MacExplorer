import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCore

struct ItemGrouperTests {
    private typealias F = CoreModelFixtures
    typealias RD = GroupBucket.RelativeDate

    private func context(_ locale: Locale = F.enUS, now: Date = F.date(2026, 9, 23, 10), units: SizeFormatter.Units = .binary) -> ItemGrouper.Context {
        ItemGrouper.Context(now: now, calendar: F.calendar(locale), locale: locale, sizeUnits: units)
    }

    private func labels(_ key: PropertyKey, _ items: [FileItem], ascending: Bool? = nil, context: ItemGrouper.Context) -> [String] {
        ItemGrouper(key: key, ascending: ascending, context: context).groups(for: items).map(\.bucket.label)
    }

    // MARK: VIEW-053 name ranges

    private var nameFixture: [FileItem] {
        ["2024 report", "apple", "Äpfel", "Jupiter", "zebra", "Москва", "Αθήνα", "😀 fun"].map { F.file($0, size: nil) }
    }

    @Test func nameRangesInTableOrder() {
        LocalizationOverride.withLanguage("en") {
            let groups = ItemGrouper(key: .name, ascending: true, context: context()).groups(for: nameFixture)
            #expect(groups.map(\.bucket.label) == ["0 - 9", "A - H", "I - P", "Q - Z", "Greek", "Cyrillic", "Other"])
            #expect(groups.map(\.count) == [1, 2, 1, 1, 1, 1, 1])
            #expect(groups.map(\.bucket.id) == ["name.0-9", "name.a-h", "name.i-p", "name.q-z", "name.script.Grek", "name.script.Cyrl", "name.other"])
        }
    }

    @Test func nameRangeLabelsInGerman() {
        LocalizationOverride.withLanguage("de") {
            let groups = labels(.name, nameFixture, ascending: true, context: context(F.deDE))
            #expect(groups.contains("Kyrillisch"))
            #expect(groups.contains("Griechisch"))
            #expect(groups.last == "Andere")
        }
    }

    @Test(arguments: [
        ("ßtest", "name.q-z"), ("Øre", "name.i-p"), ("Łódź", "name.i-p"), ("Æble", "name.a-h"), ("ıx", "name.i-p"),
        ("１２３", "name.0-9"), ("", "name.other"), ("_under", "name.other"), ("עברית", "name.script.Hebr"),
        ("漢字", "name.script.Hani"), ("ひらがな", "name.script.Hrkt"), ("한국어", "name.script.Hang"), ("ไทย", "name.script.Thai"),
    ])
    func firstGraphemeFolding(name: String, bucket: String) {
        #expect(GroupBucket.NameRange(name: name, locale: F.deDE).bucketID == bucket)
    }

    // MARK: VIEW-054 relative dates

    struct DateFixture: Sendable, CustomStringConvertible {
        let now: Date
        let locale: Locale
        let expected: [(RD, Date?, Date?)]
        var description: String { "\(now) \(locale.identifier)" }
    }

    static func day(_ year: Int, _ month: Int, _ day: Int) -> Date { F.date(year, month, day, 0, 0) }

    static let workedExamples: [DateFixture] = [
        DateFixture(now: F.date(2026, 9, 23, 10), locale: F.deDE, expected: [
            (.today, day(2026, 9, 23), day(2026, 9, 24)), (.yesterday, day(2026, 9, 22), day(2026, 9, 23)),
            (.earlierThisWeek, day(2026, 9, 21), day(2026, 9, 22)), (.lastWeek, day(2026, 9, 14), day(2026, 9, 21)),
            (.earlierThisMonth, day(2026, 9, 1), day(2026, 9, 14)), (.lastMonth, day(2026, 8, 1), day(2026, 9, 1)),
            (.earlierThisYear, day(2026, 1, 1), day(2026, 8, 1)), (.longTimeAgo, nil, day(2026, 1, 1)),
        ]),
        DateFixture(now: F.date(2026, 9, 23, 10), locale: F.enUS, expected: [
            (.today, day(2026, 9, 23), day(2026, 9, 24)), (.yesterday, day(2026, 9, 22), day(2026, 9, 23)),
            (.earlierThisWeek, day(2026, 9, 20), day(2026, 9, 22)), (.lastWeek, day(2026, 9, 13), day(2026, 9, 20)),
            (.earlierThisMonth, day(2026, 9, 1), day(2026, 9, 13)), (.lastMonth, day(2026, 8, 1), day(2026, 9, 1)),
            (.earlierThisYear, day(2026, 1, 1), day(2026, 8, 1)), (.longTimeAgo, nil, day(2026, 1, 1)),
        ]),
        DateFixture(now: F.date(2026, 9, 21, 10), locale: F.deDE, expected: [
            (.today, day(2026, 9, 21), day(2026, 9, 22)), (.yesterday, day(2026, 9, 20), day(2026, 9, 21)),
            (.earlierThisWeek, nil, nil), (.lastWeek, day(2026, 9, 14), day(2026, 9, 20)),
            (.earlierThisMonth, day(2026, 9, 1), day(2026, 9, 14)), (.lastMonth, day(2026, 8, 1), day(2026, 9, 1)),
            (.earlierThisYear, day(2026, 1, 1), day(2026, 8, 1)), (.longTimeAgo, nil, day(2026, 1, 1)),
        ]),
        DateFixture(now: F.date(2026, 10, 2, 10), locale: F.deDE, expected: [
            (.today, day(2026, 10, 2), day(2026, 10, 3)), (.yesterday, day(2026, 10, 1), day(2026, 10, 2)),
            (.earlierThisWeek, day(2026, 9, 28), day(2026, 10, 1)), (.lastWeek, day(2026, 9, 21), day(2026, 9, 28)),
            (.earlierThisMonth, nil, nil), (.lastMonth, day(2026, 9, 1), day(2026, 9, 21)),
            (.earlierThisYear, day(2026, 1, 1), day(2026, 9, 1)), (.longTimeAgo, nil, day(2026, 1, 1)),
        ]),
        DateFixture(now: F.date(2026, 1, 1, 10), locale: F.deDE, expected: [
            (.today, day(2026, 1, 1), day(2026, 1, 2)), (.yesterday, day(2025, 12, 31), day(2026, 1, 1)),
            (.earlierThisWeek, day(2025, 12, 29), day(2025, 12, 31)), (.lastWeek, day(2025, 12, 22), day(2025, 12, 29)),
            (.earlierThisMonth, nil, nil), (.lastMonth, day(2025, 12, 1), day(2025, 12, 22)),
            (.earlierThisYear, nil, nil), (.longTimeAgo, nil, day(2025, 12, 1)),
        ]),
    ]

    @Test(arguments: workedExamples)
    func workedExample(_ fixture: DateFixture) {
        let buckets = GroupBucket.RelativeDateBuckets(now: fixture.now, calendar: F.calendar(fixture.locale))
        for (bucket, start, end) in fixture.expected {
            let interval = buckets.interval(of: bucket)
            switch (start, end) {
            case (nil, nil):
                #expect(interval == nil, "\(bucket) should be empty")
            case (nil, let end?):
                #expect(interval?.upperBound == end, "\(bucket)")
            case (let start?, let end?):
                #expect(interval == start..<end, "\(bucket)")
            case (_?, nil):
                Issue.record("invalid fixture")
            }
        }
    }

    @Test func futureBucketsMirrorThePast() {
        let buckets = GroupBucket.RelativeDateBuckets(now: F.date(2026, 9, 23, 10), calendar: F.calendar(F.deDE))
        #expect(buckets.interval(of: .tomorrow) == Self.day(2026, 9, 24)..<Self.day(2026, 9, 25))
        #expect(buckets.interval(of: .laterThisWeek) == Self.day(2026, 9, 25)..<Self.day(2026, 9, 28))
        #expect(buckets.interval(of: .nextWeek) == Self.day(2026, 9, 28)..<Self.day(2026, 10, 5))
        #expect(buckets.interval(of: .laterThisMonth) == nil)
        #expect(buckets.interval(of: .nextMonth) == Self.day(2026, 10, 5)..<Self.day(2026, 11, 1))
        #expect(buckets.interval(of: .laterThisYear) == Self.day(2026, 11, 1)..<Self.day(2027, 1, 1))
        #expect(buckets.interval(of: .future)?.lowerBound == Self.day(2027, 1, 1))
    }

    @Test func itemsFallIntoTheFirstBucketContainingTheirDate() {
        let dates = [(23, 9), (22, 9), (21, 9), (16, 9), (5, 9), (15, 8), (10, 3)].map { F.date(2026, $0.1, $0.0, 9) } + [F.date(2025, 6, 1)]
        let buckets = GroupBucket.RelativeDateBuckets(now: F.date(2026, 9, 23, 10), calendar: F.calendar(F.deDE))
        #expect(dates.map(buckets.bucket(for:)) == [.today, .yesterday, .earlierThisWeek, .lastWeek, .earlierThisMonth, .lastMonth, .earlierThisYear, .longTimeAgo])
        let american = GroupBucket.RelativeDateBuckets(now: F.date(2026, 9, 23, 10), calendar: F.calendar(F.enUS))
        #expect(american.bucket(for: F.date(2026, 9, 20, 9)) == .earlierThisWeek)
        #expect(buckets.bucket(for: F.date(2026, 9, 20, 9)) == .lastWeek)
    }

    @Test func dateGroupsDefaultToDescendingWithUnspecifiedLast() {
        LocalizationOverride.withLanguage("en") {
            let items = [
                F.file("old.txt", modified: F.date(2020, 1, 1)), F.file("none.txt", modified: nil),
                F.file("today.txt", modified: F.date(2026, 9, 23, 8)), F.file("future.txt", modified: F.date(2027, 5, 1)),
                F.file("yesterday.txt", modified: F.date(2026, 9, 22, 8)),
            ]
            #expect(labels(.dateModified, items, context: context()) == ["In the future", "Today", "Yesterday", "A long time ago", "Unspecified"])
            #expect(labels(.dateModified, items, ascending: true, context: context()) == ["A long time ago", "Yesterday", "Today", "In the future", "Unspecified"])
        }
    }

    @Test func crossingMidnightMovesTodayToYesterday() {
        let item = F.file("report.txt", modified: F.date(2026, 9, 23, 18))
        let today = ItemGrouper(key: .dateModified, context: context(now: F.date(2026, 9, 23, 23, 59))).buckets(for: item)
        let tomorrow = ItemGrouper(key: .dateModified, context: context(now: F.date(2026, 9, 24, 0, 1))).buckets(for: item)
        #expect(today.map(\.id) == ["date.today"])
        #expect(tomorrow.map(\.id) == ["date.yesterday"])
        #expect(DateFormatterStyle.nextRefreshDate(after: F.date(2026, 9, 23, 23, 59), calendar: F.calendar(F.deDE)) == Self.day(2026, 9, 24))
    }

    @Test func germanDateLabels() {
        LocalizationOverride.withLanguage("de") {
            let expected = ["Heute", "Gestern", "Anfang dieser Woche", "Letzte Woche", "Anfang dieses Monats", "Letzter Monat", "Anfang dieses Jahres", "Vor langer Zeit"]
            let order: [RD] = [.today, .yesterday, .earlierThisWeek, .lastWeek, .earlierThisMonth, .lastMonth, .earlierThisYear, .longTimeAgo]
            #expect(order.map(\.label) == expected)
            #expect(RD.future.label == "In der Zukunft")
            #expect(GroupBucket.unspecified(.relativeDate).label == "Nicht angegeben")
        }
    }

    // MARK: VIEW-055 sizes

    @Test(arguments: [
        (Int64(0), GroupBucket.SizeRange.empty), (1, .tiny), (16_382, .tiny), (16_383, .small), (1_048_576, .small),
        (1_048_577, .medium), (134_217_728, .medium), (134_217_729, .large), (1_073_741_824, .large),
        (1_073_741_825, .huge), (4_294_967_296, .huge), (4_294_967_297, .gigantic),
    ])
    func sizeBoundaries(bytes: Int64, expected: GroupBucket.SizeRange) {
        #expect(GroupBucket.SizeRange(byteCount: bytes) == expected)
    }

    @Test func foldersAreUnspecifiedUnlessSizesAreCalculated() {
        let grouper = ItemGrouper(key: .size, context: context())
        #expect(grouper.buckets(for: F.folder("Folder")).map(\.id) == ["size.unspecified"])
        var calculated = F.folder("Calculated")
        calculated.size = 2_000_000
        #expect(grouper.buckets(for: calculated).map(\.id) == ["size.medium"])
        let decimal = ItemGrouper(key: .size, context: context(units: .decimal))
        #expect(decimal.buckets(for: F.file("x", size: 16_383)).map(\.id) == ["size.small"])
    }

    @Test func sizeLabelsInBothLanguages() {
        LocalizationOverride.withLanguage("de") {
            #expect(GroupBucket.SizeRange.allCases.map { $0.label() } == [
                "Leer (0 KB)", "Sehr klein (0 - 16 KB)", "Klein (16 KB - 1 MB)", "Mittel (1 - 128 MB)", "Groß (128 MB - 1 GB)",
                "Sehr groß (1 - 4 GB)", "Riesig (> 4 GB)",
            ])
            #expect(GroupBucket.SizeRange.tiny.label(units: .decimal) == "Sehr klein (0 - 16 kB)")
        }
        LocalizationOverride.withLanguage("en") {
            #expect(GroupBucket.SizeRange.small.label() == "Small (16 KB - 1 MB)")
            #expect(GroupBucket.SizeRange.gigantic.label() == "Gigantic (> 4 GB)")
        }
    }

    @Test func sizeGroupsDefaultToDescending() {
        LocalizationOverride.withLanguage("en") {
            let items = [F.file("a", size: 0), F.file("b", size: 5_000_000_000), F.file("c", size: 100)]
            #expect(labels(.size, items, context: context()) == ["Gigantic (> 4 GB)", "Tiny (0 - 16 KB)", "Empty (0 KB)"])
        }
    }

    @Test func sizeAQSValues() {
        #expect(GroupBucket.SizeRange(aqsValue: "sehrgross") == .huge)
        #expect(GroupBucket.SizeRange(aqsValue: "Gigantic") == .gigantic)
        #expect(GroupBucket.SizeRange(aqsValue: "leer") == .empty)
        #expect(GroupBucket.SizeRange(aqsValue: "enormous") == nil)
    }

    // MARK: VIEW-056 types, multi-values, ratings, kinds

    @Test func typeGroupsInNaturalOrder() {
        let items = [
            F.file("a.txt", type: "Text Document"), F.folder("Folder"), F.file("b.pdf", type: "PDF document"),
            F.file("c.txt", type: "text document"), F.file("d.png", type: "PNG image"),
        ]
        let groups = ItemGrouper(key: .type, ascending: true, context: context()).groups(for: items)
        #expect(groups.map(\.bucket.label) == ["Folder", "PDF document", "PNG image", "Text Document"])
        #expect(groups.last?.count == 2)
    }

    @Test func multiValuedItemsAppearInEachGroup() {
        let item = F.file("both.txt", tags: [FinderTag(name: "Red", color: .red), FinderTag(name: "Blue", color: .blue)])
        let other = F.file("red.txt", tags: [FinderTag(name: "red", color: .red)])
        let groups = ItemGrouper(key: .tags, ascending: true, context: context()).groups(for: [item, other, F.file("none.txt")])
        #expect(groups.map(\.bucket.id) == ["value:blue", "value:red", "value.unspecified"])
        #expect(groups[1].itemIndices == [0, 1])
        #expect(groups[0].itemIndices == [0])
    }

    @Test func tagGroupsUseTheRegistrySpelling() {
        var ctx = context()
        ctx.tagSpelling = { $0.lowercased() == "work" ? "Work" : nil }
        let items = ["work", "WORK", "work"].map { F.file("\($0).txt", tags: [FinderTag(name: $0)]) }
        #expect(ItemGrouper(key: .tags, context: ctx).groups(for: items).map(\.bucket.label) == ["Work"])
        #expect(ItemGrouper(key: .tags, context: context()).groups(for: items).map(\.bucket.label) == ["work"])
    }

    @Test func ratingGroupsDescendWithUnratedLast() {
        LocalizationOverride.withLanguage("en") {
            let items = [0, 3, 5, 1, 3].enumerated().map { F.file("\($0.offset).jpg", extra: [.rating: .rating($0.element)]) }
            #expect(labels(.rating, items, context: context()) == ["5 Stars", "3 Stars", "1 Star", "Unrated"])
            #expect(labels(.rating, items, ascending: true, context: context()) == ["1 Star", "3 Stars", "5 Stars", "Unrated"])
        }
    }

    @Test(arguments: [(0, 0), (1, 1), (12, 1), (13, 2), (37, 2), (38, 3), (62, 3), (63, 4), (87, 4), (88, 5), (99, 5)])
    func windowsRatingMapping(value: Int, stars: Int) {
        #expect(GroupBucket.Rating.stars(fromWindowsRating: value) == stars)
    }

    @Test func ratingWriteAndPopmMapping() {
        #expect([1, 2, 3, 4, 5].map(GroupBucket.Rating.windowsRating(forStars:)) == [1, 25, 50, 75, 99])
        #expect(GroupBucket.Rating.windowsRating(forStars: 0) == nil)
        #expect([1, 31, 32, 95, 96, 159, 160, 223, 224, 255].map(GroupBucket.Rating.stars(fromPOPM:)) == [1, 1, 2, 2, 3, 3, 4, 4, 5, 5])
    }

    @Test(arguments: [(0.0, "duration.veryShort"), (59.9, "duration.veryShort"), (60, "duration.short"), (299, "duration.short"),
                      (300, "duration.medium"), (1_799, "duration.medium"), (1_800, "duration.long"), (3_599, "duration.long"),
                      (3_600, "duration.veryLong")])
    func durationBuckets(seconds: Double, id: String) {
        #expect(GroupBucket.DurationRange(seconds: seconds).bucketID == id)
    }

    @Test func kindGroupsUseThePrimaryKindInMenuOrder() {
        let items = [F.file("movie.mp4"), F.file("song.mp3"), F.folder("Folder"), F.file("photo.jpg"), F.file("clip.mov")]
        let groups = ItemGrouper(key: .kind, context: context()).groups(for: items)
        #expect(groups.map(\.bucket.id) == ["kind.folder", "kind.music", "kind.picture", "kind.video"])
        #expect(groups.first { $0.bucket.id == "kind.video" }?.count == 2)
    }

    @Test func fixedOrderEnumerationsGroupInDeclaredOrder() {
        LocalizationOverride.withLanguage("en") {
            let items = [F.file("e.txt", cloud: .error(message: "x")), F.file("p.txt", cloud: .pinned), F.file("a.txt", cloud: .downloaded)]
            #expect(labels(.availabilityStatus, items, context: context()) == ["Always available on this device", "Available on this device", "Sync error"])
        }
    }

    @Test func booleanGroups() {
        LocalizationOverride.withLanguage("de") {
            let items = [F.file("a.zip", extra: [.passwordProtected: .bool(false)]), F.file("b.zip", extra: [.passwordProtected: .bool(true)]), F.file("c.zip")]
            #expect(labels(.passwordProtected, items, context: context(F.deDE)) == ["Ja", "Nein", "Nicht angegeben"])
        }
    }

    @Test func distinctStringsMergeCaseAndWidthInsensitivelyWithTheMostFrequentSpelling() {
        let items = ["Anna", "anna", "ANNA", "Ｂｅｎ", "Ben"].map { F.file("\($0).pdf", extra: [.company: .string($0)]) }
        let groups = ItemGrouper(key: .company, ascending: true, context: context()).groups(for: items)
        #expect(groups.count == 2)
        #expect(groups.map(\.count) == [3, 2])
    }

    @Test func monthAndDayBuckets() {
        let item = F.file("photo.jpg", extra: [.dateTaken: .date(F.date(2026, 9, 25, 12))])
        let month = ItemGrouper(key: .date, bucketKind: .month, context: context()).buckets(for: item)
        #expect(month.map(\.id) == ["month:2026-09"])
        #expect(month.first?.label == F.date(2026, 9, 25).formatted(Date.FormatStyle(locale: F.enUS, calendar: F.calendar(F.enUS), timeZone: F.berlin).month(.wide).year()))
        let day = ItemGrouper(key: .date, bucketKind: .day, context: context(F.deDE)).buckets(for: item)
        #expect(day.map(\.id) == ["day:2026-09-25"])
        #expect(day.first?.label.contains("25") == true)
    }

    @Test func groupHeadersShowTheCount() {
        LocalizationOverride.withLanguage("en") {
            let groups = ItemGrouper(key: .type, context: context()).groups(for: [F.file("a.txt", type: "Text Document"), F.file("b.txt", type: "Text Document")])
            #expect(groups.first?.title(locale: F.enUS) == "Text Document (2)")
        }
    }
}

struct ItemGrouperPerformanceTests {
    private typealias F = CoreModelFixtures

    private static let items: [FileItem] = (0..<100_000).map { index in
        F.file("File \(index % 977) \(["alpha", "Beta", "Äpfel", "zeta"][index % 4]).\(["txt", "jpg", "pdf", "mp3"][index % 4])",
               size: Int64(index * 997 % 5_000_000_000), modified: F.date(2026, 9, 23).addingTimeInterval(-Double(index) * 3_000))
    }

    // Grouping and filtering 100,000 items must fit into the §4.9 "final order ≤ 1,000 ms" of a
    // 100,000-item folder together with sorting: target 250 ms in Release, Debug × 4.
    @Test(.tags(.sortingPerformance), arguments: [PropertyKey.dateModified, .size, .name, .type, .kind])
    func groupsHundredThousandItemsWithinTheBudget(key: PropertyKey) {
        let grouper = ItemGrouper(key: key, context: .init(now: F.date(2026, 9, 23, 10), calendar: F.calendar(F.deDE), locale: F.deDE))
        let items = Self.items
        var groups: [ItemGrouper.Group] = []
        // The fastest of three runs counts (the work runs on several threads); a busy machine
        // turns an overrun into a known issue, 5 s is a hang under any load (TimeBudget).
        let elapsed = TimeBudget.fastest { groups = grouper.groups(for: items) }
        #expect(groups.reduce(0) { $0 + $1.count } == items.count)
        expectWithinBudget(elapsed, budget: .milliseconds(250 * 4), hardLimit: .seconds(5), "Grouping 100,000 items by \(key)")
    }

    @Test(.tags(.sortingPerformance)) func filtersHundredThousandItemsWithinTheBudget() {
        let filter = ColumnFilter(context: .init(now: F.date(2026, 9, 23, 10), calendar: F.calendar(F.deDE), locale: F.deDE))
        let selections = [
            ColumnFilterSelection(key: .dateModified, selectedBuckets: ["date.lastMonth", "date.longTimeAgo"]),
            ColumnFilterSelection(key: .size, selectedBuckets: ["size.small", "size.medium"]),
        ]
        let items = Self.items
        var matches: [Int] = []
        let elapsed = TimeBudget.fastest { matches = filter.matchingIndices(of: items, selections: selections) }
        #expect(!matches.isEmpty)
        expectWithinBudget(elapsed, budget: .milliseconds(250 * 4), hardLimit: .seconds(5), "Filtering 100,000 items")
    }
}
