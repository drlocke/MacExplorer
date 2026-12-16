import Foundation
import Testing
@testable import ExplorerCore

@Suite("Date period resolver")
struct DatePeriodResolverTests {
    typealias F = LanguageFixtures
    typealias Period = DatePeriodResolver.Period

    static let german = F.germanCalendar
    static let american = F.americanCalendar

    func day(_ year: Int, _ month: Int, _ day: Int, _ calendar: Calendar) -> Date {
        F.date(year, month, day, calendar: calendar)
    }

    func interval(_ period: Period, now: Date, calendar: Calendar) -> DateInterval {
        DatePeriodResolver(now: now, calendar: calendar).interval(for: period)
    }

    // MARK: SRCH-054 fixed-clock examples

    @Test func thisWeekDependsOnTheFirstWeekday() {
        let germanNow = F.date(2026, 9, 23, 10, calendar: Self.german)
        #expect(interval(.thisWeek, now: germanNow, calendar: Self.german) == DateInterval(start: day(2026, 9, 21, Self.german), end: day(2026, 9, 28, Self.german)))
        let americanNow = F.date(2026, 9, 23, 10, calendar: Self.american)
        #expect(interval(.thisWeek, now: americanNow, calendar: Self.american) == DateInterval(start: day(2026, 9, 20, Self.american), end: day(2026, 9, 27, Self.american)))
    }

    @Test func calendarPeriods() {
        let now = F.date(2026, 9, 23, 10, calendar: Self.german)
        let g = Self.german
        let expected: [(Period, Date, Date)] = [
            (.today, day(2026, 9, 23, g), day(2026, 9, 24, g)),
            (.yesterday, day(2026, 9, 22, g), day(2026, 9, 23, g)),
            (.tomorrow, day(2026, 9, 24, g), day(2026, 9, 25, g)),
            (.lastWeek, day(2026, 9, 14, g), day(2026, 9, 21, g)),
            (.nextWeek, day(2026, 9, 28, g), day(2026, 10, 5, g)),
            (.thisMonth, day(2026, 9, 1, g), day(2026, 10, 1, g)),
            (.lastMonth, day(2026, 8, 1, g), day(2026, 9, 1, g)),
            (.nextMonth, day(2026, 10, 1, g), day(2026, 11, 1, g)),
            (.thisYear, day(2026, 1, 1, g), day(2027, 1, 1, g)),
            (.lastYear, day(2025, 1, 1, g), day(2026, 1, 1, g)),
            (.nextYear, day(2027, 1, 1, g), day(2028, 1, 1, g)),
            (.weekday(2), day(2026, 9, 21, g), day(2026, 9, 22, g)),
            (.weekday(1), day(2026, 9, 27, g), day(2026, 9, 28, g)),
            (.month(2), day(2026, 2, 1, g), day(2026, 3, 1, g)),
            (.month(12), day(2026, 12, 1, g), day(2027, 1, 1, g)),
        ]
        for (period, start, end) in expected {
            #expect(interval(period, now: now, calendar: g) == DateInterval(start: start, end: end), "\(period)")
        }
        let americanNow = F.date(2026, 9, 23, 10, calendar: Self.american)
        #expect(interval(.weekday(1), now: americanNow, calendar: Self.american).start == day(2026, 9, 20, Self.american))
    }

    @Test func pastAndComingPeriods() {
        let now = F.date(2026, 9, 23, 10, calendar: Self.german)
        let past = interval(.pastWeek, now: now, calendar: Self.german)
        #expect(past.start == F.date(2026, 9, 16, 10, calendar: Self.german))
        #expect(past.contains(now))
        let pastMonth = interval(.pastMonth, now: now, calendar: Self.german)
        #expect(pastMonth.start == F.date(2026, 8, 23, 10, calendar: Self.german))
        let pastYear = interval(.pastYear, now: now, calendar: Self.german)
        #expect(pastYear.start == F.date(2025, 9, 23, 10, calendar: Self.german))
        let coming = interval(.comingWeek, now: now, calendar: Self.german)
        #expect(coming.start == now)
        #expect(coming.contains(F.date(2026, 9, 30, 10, calendar: Self.german)))
        #expect(!coming.contains(F.date(2026, 9, 30, 10, 1, calendar: Self.german)))
        #expect(interval(.comingMonth, now: now, calendar: Self.german).contains(F.date(2026, 10, 23, 10, calendar: Self.german)))
        #expect(interval(.comingYear, now: now, calendar: Self.german).contains(F.date(2027, 9, 23, 10, calendar: Self.german)))
    }

    @Test func daylightSavingDayHas25Hours() {
        let now = F.date(2026, 10, 25, 12, calendar: Self.german)
        let today = interval(.today, now: now, calendar: Self.german)
        #expect(today.duration == 25 * 3600)
        let yesterday = interval(.yesterday, now: now, calendar: Self.german)
        #expect(yesterday.end == today.start)
        #expect(yesterday.duration == 24 * 3600)
        let springNow = F.date(2026, 3, 29, 12, calendar: Self.german)
        #expect(interval(.today, now: springNow, calendar: Self.german).duration == 23 * 3600)
        // An instant belongs to exactly one of the two days.
        let boundary = today.start
        let halfOpenToday = SearchQuery.DateRange(today)
        let halfOpenYesterday = SearchQuery.DateRange(yesterday)
        #expect(halfOpenToday.contains(boundary))
        #expect(!halfOpenYesterday.contains(boundary))
    }

    // MARK: Appendix C §C.3.1 worked examples

    typealias Row = (now: Date, calendar: Calendar, expected: [DatePeriodResolver.Bucket: (Date, Date)?])

    @Test func bucketWorkedExamples() {
        let g = Self.german
        let a = Self.american
        let rows: [Row] = [
            (F.date(2026, 9, 23, 10, calendar: g), g, [
                .today: (day(2026, 9, 23, g), day(2026, 9, 24, g)),
                .yesterday: (day(2026, 9, 22, g), day(2026, 9, 23, g)),
                .earlierThisWeek: (day(2026, 9, 21, g), day(2026, 9, 22, g)),
                .lastWeek: (day(2026, 9, 14, g), day(2026, 9, 21, g)),
                .earlierThisMonth: (day(2026, 9, 1, g), day(2026, 9, 14, g)),
                .lastMonth: (day(2026, 8, 1, g), day(2026, 9, 1, g)),
                .earlierThisYear: (day(2026, 1, 1, g), day(2026, 8, 1, g)),
            ]),
            (F.date(2026, 9, 23, 10, calendar: a), a, [
                .today: (day(2026, 9, 23, a), day(2026, 9, 24, a)),
                .yesterday: (day(2026, 9, 22, a), day(2026, 9, 23, a)),
                .earlierThisWeek: (day(2026, 9, 20, a), day(2026, 9, 22, a)),
                .lastWeek: (day(2026, 9, 13, a), day(2026, 9, 20, a)),
                .earlierThisMonth: (day(2026, 9, 1, a), day(2026, 9, 13, a)),
                .lastMonth: (day(2026, 8, 1, a), day(2026, 9, 1, a)),
                .earlierThisYear: (day(2026, 1, 1, a), day(2026, 8, 1, a)),
            ]),
            (F.date(2026, 9, 21, 10, calendar: g), g, [
                .today: (day(2026, 9, 21, g), day(2026, 9, 22, g)),
                .yesterday: (day(2026, 9, 20, g), day(2026, 9, 21, g)),
                .earlierThisWeek: nil,
                .lastWeek: (day(2026, 9, 14, g), day(2026, 9, 20, g)),
                .earlierThisMonth: (day(2026, 9, 1, g), day(2026, 9, 14, g)),
                .lastMonth: (day(2026, 8, 1, g), day(2026, 9, 1, g)),
            ]),
            (F.date(2026, 10, 2, 10, calendar: g), g, [
                .today: (day(2026, 10, 2, g), day(2026, 10, 3, g)),
                .yesterday: (day(2026, 10, 1, g), day(2026, 10, 2, g)),
                .earlierThisWeek: (day(2026, 9, 28, g), day(2026, 10, 1, g)),
                .lastWeek: (day(2026, 9, 21, g), day(2026, 9, 28, g)),
                .earlierThisMonth: nil,
                .lastMonth: (day(2026, 9, 1, g), day(2026, 9, 21, g)),
                .earlierThisYear: (day(2026, 1, 1, g), day(2026, 9, 1, g)),
            ]),
            (F.date(2026, 1, 1, 10, calendar: g), g, [
                .today: (day(2026, 1, 1, g), day(2026, 1, 2, g)),
                .yesterday: (day(2025, 12, 31, g), day(2026, 1, 1, g)),
                .earlierThisWeek: (day(2025, 12, 29, g), day(2025, 12, 31, g)),
                .lastWeek: (day(2025, 12, 22, g), day(2025, 12, 29, g)),
                .earlierThisMonth: nil,
                .lastMonth: (day(2025, 12, 1, g), day(2025, 12, 22, g)),
                .earlierThisYear: nil,
            ]),
        ]
        for row in rows {
            let resolver = DatePeriodResolver(now: row.now, calendar: row.calendar)
            for (bucket, expected) in row.expected {
                let actual = resolver.bucketInterval(bucket)
                if let (start, end) = expected {
                    #expect(actual == DateInterval(start: start, end: end), "\(row.now) \(bucket)")
                } else {
                    #expect(actual.duration == 0, "\(row.now) \(bucket) should be empty")
                }
            }
        }
        let january = DatePeriodResolver(now: F.date(2026, 1, 1, 10, calendar: g), calendar: g)
        #expect(january.bucketInterval(.longTimeAgo).end == day(2025, 12, 1, g))
        let september = DatePeriodResolver(now: F.date(2026, 9, 23, 10, calendar: g), calendar: g)
        #expect(september.bucketInterval(.longTimeAgo) == DateInterval(start: .distantPast, end: day(2026, 1, 1, g)))
    }

    @Test func futureBuckets() {
        let g = Self.german
        let resolver = DatePeriodResolver(now: F.date(2026, 9, 23, 10, calendar: g), calendar: g)
        #expect(resolver.bucketInterval(.tomorrow) == DateInterval(start: day(2026, 9, 24, g), end: day(2026, 9, 25, g)))
        #expect(resolver.bucketInterval(.laterThisWeek) == DateInterval(start: day(2026, 9, 25, g), end: day(2026, 9, 28, g)))
        #expect(resolver.bucketInterval(.nextWeek) == DateInterval(start: day(2026, 9, 28, g), end: day(2026, 10, 5, g)))
        #expect(resolver.bucketInterval(.laterThisMonth).duration == 0)
        #expect(resolver.bucketInterval(.nextMonth) == DateInterval(start: day(2026, 10, 5, g), end: day(2026, 11, 1, g)))
        #expect(resolver.bucketInterval(.laterThisYear) == DateInterval(start: day(2026, 11, 1, g), end: day(2027, 1, 1, g)))
        #expect(resolver.bucketInterval(.future) == DateInterval(start: day(2027, 1, 1, g), end: .distantFuture))
    }

    @Test func pastBucketsNeverOverlap() {
        let g = Self.german
        for dayOffset in 0..<400 {
            guard let now = g.date(byAdding: .day, value: dayOffset, to: F.date(2025, 6, 1, 12, calendar: g)) else { continue }
            let resolver = DatePeriodResolver(now: now, calendar: g)
            let ordered: [DatePeriodResolver.Bucket] = [.today, .yesterday, .earlierThisWeek, .lastWeek, .earlierThisMonth, .lastMonth, .earlierThisYear, .longTimeAgo]
            let intervals = ordered.map { resolver.bucketInterval($0) }
            for index in 1..<intervals.count {
                #expect(intervals[index].end == intervals[index - 1].start, "\(now) \(ordered[index])")
            }
        }
    }

    // MARK: Keywords

    static let englishKeywords: [(String, Period)] = [
        ("today", .today), ("yesterday", .yesterday), ("tomorrow", .tomorrow),
        ("this week", .thisWeek), ("last week", .lastWeek), ("next week", .nextWeek),
        ("this month", .thisMonth), ("last month", .lastMonth), ("next month", .nextMonth),
        ("this year", .thisYear), ("last year", .lastYear), ("next year", .nextYear),
        ("past week", .pastWeek), ("past month", .pastMonth), ("past year", .pastYear),
        ("coming week", .comingWeek), ("coming month", .comingMonth), ("coming year", .comingYear),
        ("monday", .weekday(2)), ("Sunday", .weekday(1)), ("february", .month(2)), ("December", .month(12)),
        ("earlier this week", .bucket(.earlierThisWeek)), ("earlierThisWeek", .bucket(.earlierThisWeek)),
        ("a long time ago", .bucket(.longTimeAgo)), ("in the future", .bucket(.future)),
        ("later this month", .bucket(.laterThisMonth)),
        ("System.StructuredQueryType.DateTime#ThisWeek", .thisWeek), ("System.StructuredQueryType.DateTime#NextYear", .nextYear),
        ("THIS WEEK", .thisWeek),
    ]

    @Test(arguments: englishKeywords)
    func englishKeywordsInBothLanguages(_ text: String, _ period: Period) {
        #expect(DatePeriodResolver.period(forKeyword: text, language: .english) == period)
        #expect(DatePeriodResolver.period(forKeyword: text, language: .german) == period)
    }

    static let germanKeywords: [(String, Period)] = [
        ("heute", .today), ("gestern", .yesterday), ("morgen", .tomorrow),
        ("diese woche", .thisWeek), ("letzte woche", .lastWeek), ("nächste woche", .nextWeek), ("naechste woche", .nextWeek),
        ("diesen monat", .thisMonth), ("dieser monat", .thisMonth), ("letzten monat", .lastMonth), ("letzter monat", .lastMonth),
        ("nächsten monat", .nextMonth), ("dieses jahr", .thisYear), ("letztes jahr", .lastYear), ("nächstes jahr", .nextYear),
        ("vergangene woche", .pastWeek), ("vergangener monat", .pastMonth), ("vergangenes jahr", .pastYear),
        ("kommende woche", .comingWeek), ("kommender monat", .comingMonth), ("kommendes jahr", .comingYear),
        ("montag", .weekday(2)), ("sonnabend", .weekday(7)), ("märz", .month(3)), ("maerz", .month(3)),
        ("anfang dieser woche", .bucket(.earlierThisWeek)), ("vor langer zeit", .bucket(.longTimeAgo)),
        ("später in dieser woche", .bucket(.laterThisWeek)), ("spaeter in dieser woche", .bucket(.laterThisWeek)),
        ("in der zukunft", .bucket(.future)),
    ]

    @Test(arguments: germanKeywords)
    func germanKeywordsOnlyWithGermanUI(_ text: String, _ period: Period) {
        #expect(DatePeriodResolver.period(forKeyword: text, language: .german) == period)
        #expect(DatePeriodResolver.period(forKeyword: text, language: .english) == nil)
    }

    @Test func insertedKeywords() {
        #expect(DatePeriodResolver.keyword(for: .thisWeek, language: .english) == "this week")
        #expect(DatePeriodResolver.keyword(for: .thisWeek, language: .german) == "diese woche")
        #expect(DatePeriodResolver.keyword(for: .thisMonth, language: .german) == "diesen monat")
        #expect(DatePeriodResolver.keyword(for: .bucket(.lastWeek), language: .english) == "last week")
        #expect(DatePeriodResolver.keyword(for: .weekday(2), language: .german) == "montag")
        #expect(DatePeriodResolver.keyword(for: .month(3), language: .german) == "märz")
        #expect(DatePeriodResolver.keyword(for: .weekday(9), language: .english) == nil)
        for (text, period) in Self.englishKeywords where !text.hasPrefix("System") && text == text.lowercased() {
            if let keyword = DatePeriodResolver.keyword(for: period, language: .english) {
                #expect(DatePeriodResolver.period(forKeyword: keyword, language: .english) == period, "\(keyword)")
            }
        }
        for (_, period) in Self.germanKeywords {
            if let keyword = DatePeriodResolver.keyword(for: period, language: .german) {
                #expect(DatePeriodResolver.period(forKeyword: keyword, language: .german) == period, "\(keyword)")
            }
        }
    }
}
