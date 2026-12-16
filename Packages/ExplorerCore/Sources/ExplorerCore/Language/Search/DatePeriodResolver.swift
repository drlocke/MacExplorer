import Foundation

/// Resolves the relative date keywords of AQS to intervals with the user's calendar, first
/// weekday and time zone (SRCH-054, Appendix C §C.3.1).
///
/// All offsets use `Calendar.date(byAdding:)`, never multiples of 86,400 s, so a day with a
/// daylight-saving transition is 23 or 25 hours long and no instant belongs to two consecutive
/// days. The clock and the calendar are injectable; the Spotlight compiler emits the absolute
/// bounds computed here (never `$time.this_week`), so Spotlight and crawler results agree.
public struct DatePeriodResolver: Sendable {
    /// A relative period.
    public enum Period: Hashable, Sendable {
        /// The calendar day of now, the day before and the day after.
        case today, yesterday, tomorrow
        /// The calendar week of now (the calendar's first weekday), the one before and the one after.
        case thisWeek, lastWeek, nextWeek
        /// The calendar month of now, the one before and the one after.
        case thisMonth, lastMonth, nextMonth
        /// The calendar year of now, the one before and the one after.
        case thisYear, lastYear, nextYear
        /// `[now − 7 days, now]`.
        case pastWeek
        /// `[now − 1 month, now]`.
        case pastMonth
        /// `[now − 1 year, now]`.
        case pastYear
        /// `[now, now + 7 days]`.
        case comingWeek
        /// `[now, now + 1 month]`.
        case comingMonth
        /// `[now, now + 1 year]`.
        case comingYear
        /// The day with this weekday in the current week (`Calendar` numbering, 1 = Sunday).
        case weekday(Int)
        /// That month of the current year (1…12).
        case month(Int)
        /// A grouping bucket interval of Appendix C §C.3.1.
        case bucket(Bucket)
    }

    /// The relative date buckets of Group By and the column filter (Appendix C §C.3.1).
    public enum Bucket: String, Hashable, Codable, Sendable, CaseIterable {
        /// Past buckets, newest first (Today … A long time ago).
        case today, yesterday, earlierThisWeek, lastWeek, earlierThisMonth, lastMonth, earlierThisYear, longTimeAgo
        /// Future buckets, nearest first (Tomorrow … In the future).
        case tomorrow, laterThisWeek, nextWeek, laterThisMonth, nextMonth, laterThisYear, future
    }

    /// The moment the periods are computed for.
    public var now: Date
    /// The calendar of the periods (first weekday, time zone).
    public var calendar: Calendar

    /// A resolver for `now` in `calendar`.
    public init(now: Date = Date(), calendar: Calendar = .autoupdatingCurrent) {
        self.now = now
        self.calendar = calendar
    }

    // MARK: - Anchors

    var startOfToday: Date { calendar.startOfDay(for: now) }
    var startOfWeek: Date { calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? startOfToday }
    var startOfMonth: Date { calendar.dateInterval(of: .month, for: now)?.start ?? startOfToday }
    var startOfYear: Date { calendar.dateInterval(of: .year, for: now)?.start ?? startOfToday }

    func adding(_ component: Calendar.Component, _ value: Int, to date: Date) -> Date {
        calendar.date(byAdding: component, value: value, to: date) ?? date
    }

    // MARK: - Intervals

    /// The half-open interval `[start, end)` of a period (empty buckets have `start == end`).
    public func interval(for period: Period) -> DateInterval {
        let d0 = startOfToday
        let w0 = startOfWeek
        let m0 = startOfMonth
        let y0 = startOfYear
        switch period {
        case .today: return make(d0, adding(.day, 1, to: d0))
        case .yesterday: return make(adding(.day, -1, to: d0), d0)
        case .tomorrow: return make(adding(.day, 1, to: d0), adding(.day, 2, to: d0))
        case .thisWeek: return make(w0, adding(.day, 7, to: w0))
        case .lastWeek: return make(adding(.day, -7, to: w0), w0)
        case .nextWeek: return make(adding(.day, 7, to: w0), adding(.day, 14, to: w0))
        case .thisMonth: return make(m0, adding(.month, 1, to: m0))
        case .lastMonth: return make(adding(.month, -1, to: m0), m0)
        case .nextMonth: return make(adding(.month, 1, to: m0), adding(.month, 2, to: m0))
        case .thisYear: return make(y0, adding(.year, 1, to: y0))
        case .lastYear: return make(adding(.year, -1, to: y0), y0)
        case .nextYear: return make(adding(.year, 1, to: y0), adding(.year, 2, to: y0))
        case .pastWeek: return make(adding(.day, -7, to: now), now.addingTimeInterval(0.001))
        case .pastMonth: return make(adding(.month, -1, to: now), now.addingTimeInterval(0.001))
        case .pastYear: return make(adding(.year, -1, to: now), now.addingTimeInterval(0.001))
        case .comingWeek: return make(now, adding(.day, 7, to: now).addingTimeInterval(0.001))
        case .comingMonth: return make(now, adding(.month, 1, to: now).addingTimeInterval(0.001))
        case .comingYear: return make(now, adding(.year, 1, to: now).addingTimeInterval(0.001))
        case .weekday(let weekday):
            for offset in 0..<7 {
                let day = adding(.day, offset, to: w0)
                if calendar.component(.weekday, from: day) == weekday {
                    return make(day, adding(.day, 1, to: day))
                }
            }
            return make(d0, adding(.day, 1, to: d0))
        case .month(let month):
            var components = calendar.dateComponents([.year], from: now)
            components.month = month
            components.day = 1
            let start = calendar.date(from: components) ?? m0
            return make(start, adding(.month, 1, to: start))
        case .bucket(let bucket):
            return bucketInterval(bucket)
        }
    }

    func make(_ start: Date, _ end: Date) -> DateInterval {
        DateInterval(start: start, end: max(start, end))
    }

    /// The interval of a grouping bucket, computed with the walk of Appendix C §C.3.1: past
    /// buckets end where the previous (newer) bucket starts, so they never overlap; empty buckets
    /// have zero duration.
    public func bucketInterval(_ bucket: Bucket) -> DateInterval {
        let d0 = startOfToday
        let d1 = adding(.day, 1, to: d0)
        let w0 = startOfWeek
        let m0 = startOfMonth
        let y0 = startOfYear
        let pastStarts: [(Bucket, Date)] = [
            (.today, d0),
            (.yesterday, adding(.day, -1, to: d0)),
            (.earlierThisWeek, w0),
            (.lastWeek, adding(.day, -7, to: w0)),
            (.earlierThisMonth, m0),
            (.lastMonth, adding(.month, -1, to: m0)),
            (.earlierThisYear, y0),
        ]
        var end = d1
        for (candidate, nominal) in pastStarts {
            let start = min(end, nominal)
            if candidate == bucket { return make(start, end) }
            end = start
        }
        if bucket == .longTimeAgo { return make(.distantPast, end) }

        let futureEnds: [(Bucket, Date)] = [
            (.tomorrow, adding(.day, 2, to: d0)),
            (.laterThisWeek, adding(.day, 7, to: w0)),
            (.nextWeek, adding(.day, 14, to: w0)),
            (.laterThisMonth, adding(.month, 1, to: m0)),
            (.nextMonth, adding(.month, 2, to: m0)),
            (.laterThisYear, adding(.year, 1, to: y0)),
        ]
        var start = d1
        for (candidate, nominal) in futureEnds {
            let limit = max(start, nominal)
            if candidate == bucket { return make(start, limit) }
            start = limit
        }
        return make(start, .distantFuture)
    }

    // MARK: - Keywords

    /// The English keywords (normalized: lower case, no spaces).
    static let englishKeywords: [String: Period] = {
        var table: [String: Period] = [
            "today": .today, "yesterday": .yesterday, "tomorrow": .tomorrow,
            "thisweek": .thisWeek, "lastweek": .lastWeek, "nextweek": .nextWeek,
            "thismonth": .thisMonth, "lastmonth": .lastMonth, "nextmonth": .nextMonth,
            "thisyear": .thisYear, "lastyear": .lastYear, "nextyear": .nextYear,
            "pastweek": .pastWeek, "pastmonth": .pastMonth, "pastyear": .pastYear,
            "comingweek": .comingWeek, "comingmonth": .comingMonth, "comingyear": .comingYear,
            "earlierthisweek": .bucket(.earlierThisWeek), "earlierthismonth": .bucket(.earlierThisMonth),
            "earlierthisyear": .bucket(.earlierThisYear), "alongtimeago": .bucket(.longTimeAgo),
            "longtimeago": .bucket(.longTimeAgo), "laterthisweek": .bucket(.laterThisWeek),
            "laterthismonth": .bucket(.laterThisMonth), "laterthisyear": .bucket(.laterThisYear),
            "inthefuture": .bucket(.future), "future": .bucket(.future),
        ]
        let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        for (index, name) in weekdays.enumerated() { table[name] = .weekday(index + 1) }
        let months = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
        for (index, name) in months.enumerated() { table[name] = .month(index + 1) }
        return table
    }()

    /// The German keywords (normalized; transliterations added when the table is built).
    static let germanKeywords: [String: Period] = {
        var table: [String: Period] = [
            "heute": .today, "gestern": .yesterday, "morgen": .tomorrow,
            "diesewoche": .thisWeek, "letztewoche": .lastWeek, "nächstewoche": .nextWeek,
            "diesenmonat": .thisMonth, "diesermonat": .thisMonth,
            "letztenmonat": .lastMonth, "letztermonat": .lastMonth,
            "nächstenmonat": .nextMonth, "nächstermonat": .nextMonth,
            "diesesjahr": .thisYear, "letztesjahr": .lastYear, "nächstesjahr": .nextYear,
            "vergangenewoche": .pastWeek, "vergangenermonat": .pastMonth, "vergangenesjahr": .pastYear,
            "kommendewoche": .comingWeek, "kommendermonat": .comingMonth, "kommendesjahr": .comingYear,
            "anfangdieserwoche": .bucket(.earlierThisWeek), "anfangdiesesmonats": .bucket(.earlierThisMonth),
            "anfangdiesesjahres": .bucket(.earlierThisYear), "vorlangerzeit": .bucket(.longTimeAgo),
            "späterindieserwoche": .bucket(.laterThisWeek), "späterindiesemmonat": .bucket(.laterThisMonth),
            "späterindiesemjahr": .bucket(.laterThisYear), "inderzukunft": .bucket(.future),
        ]
        let weekdays = ["sonntag", "montag", "dienstag", "mittwoch", "donnerstag", "freitag", "samstag"]
        for (index, name) in weekdays.enumerated() { table[name] = .weekday(index + 1) }
        table["sonnabend"] = .weekday(7)
        let months = ["januar", "februar", "märz", "april", "mai", "juni", "juli", "august", "september", "oktober", "november", "dezember"]
        for (index, name) in months.enumerated() { table[name] = .month(index + 1) }
        for (key, value) in table {
            let ascii = AQSKeywordTable.transliterated(key)
            if table[ascii] == nil { table[ascii] = value }
        }
        return table
    }()

    /// The period a keyword names (`this week`, `datemodified:diese woche` with German UI,
    /// `System.StructuredQueryType.DateTime#ThisWeek`, bucket labels such as `earlier this week`).
    public static func period(forKeyword text: String, language: AQSKeywordTable.Language = .current) -> Period? {
        var word = text
        if let hash = word.lastIndex(of: "#"), word.lowercased().hasPrefix("system.") {
            word = String(word[word.index(after: hash)...])
        }
        let normalized = AQSKeywordTable.normalizedValue(word)
        if let period = englishKeywords[normalized] { return period }
        if language == .german, let period = germanKeywords[normalized] { return period }
        return nil
    }

    /// The keyword a Refine menu inserts for a period (`this week` / `diese woche`).
    public static func keyword(for period: Period, language: AQSKeywordTable.Language) -> String? {
        let english: String?
        let german: String?
        switch period {
        case .today: (english, german) = ("today", "heute")
        case .yesterday: (english, german) = ("yesterday", "gestern")
        case .tomorrow: (english, german) = ("tomorrow", "morgen")
        case .thisWeek: (english, german) = ("this week", "diese woche")
        case .lastWeek: (english, german) = ("last week", "letzte woche")
        case .nextWeek: (english, german) = ("next week", "nächste woche")
        case .thisMonth: (english, german) = ("this month", "diesen monat")
        case .lastMonth: (english, german) = ("last month", "letzten monat")
        case .nextMonth: (english, german) = ("next month", "nächsten monat")
        case .thisYear: (english, german) = ("this year", "dieses jahr")
        case .lastYear: (english, german) = ("last year", "letztes jahr")
        case .nextYear: (english, german) = ("next year", "nächstes jahr")
        case .pastWeek: (english, german) = ("past week", "vergangene woche")
        case .pastMonth: (english, german) = ("past month", "vergangener monat")
        case .pastYear: (english, german) = ("past year", "vergangenes jahr")
        case .comingWeek: (english, german) = ("coming week", "kommende woche")
        case .comingMonth: (english, german) = ("coming month", "kommender monat")
        case .comingYear: (english, german) = ("coming year", "kommendes jahr")
        case .bucket(.earlierThisWeek): (english, german) = ("earlier this week", "anfang dieser woche")
        case .bucket(.earlierThisMonth): (english, german) = ("earlier this month", "anfang dieses monats")
        case .bucket(.earlierThisYear): (english, german) = ("earlier this year", "anfang dieses jahres")
        case .bucket(.longTimeAgo): (english, german) = ("a long time ago", "vor langer zeit")
        case .bucket(.laterThisWeek): (english, german) = ("later this week", "später in dieser woche")
        case .bucket(.laterThisMonth): (english, german) = ("later this month", "später in diesem monat")
        case .bucket(.laterThisYear): (english, german) = ("later this year", "später in diesem jahr")
        case .bucket(.future): (english, german) = ("in the future", "in der zukunft")
        case .bucket(.today): return keyword(for: .today, language: language)
        case .bucket(.yesterday): return keyword(for: .yesterday, language: language)
        case .bucket(.lastWeek): return keyword(for: .lastWeek, language: language)
        case .bucket(.lastMonth): return keyword(for: .lastMonth, language: language)
        case .bucket(.tomorrow): return keyword(for: .tomorrow, language: language)
        case .bucket(.nextWeek): return keyword(for: .nextWeek, language: language)
        case .bucket(.nextMonth): return keyword(for: .nextMonth, language: language)
        case .weekday(let weekday):
            let englishNames = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
            let germanNames = ["sonntag", "montag", "dienstag", "mittwoch", "donnerstag", "freitag", "samstag"]
            guard (1...7).contains(weekday) else { return nil }
            (english, german) = (englishNames[weekday - 1], germanNames[weekday - 1])
        case .month(let month):
            let englishNames = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
            let germanNames = ["januar", "februar", "märz", "april", "mai", "juni", "juli", "august", "september", "oktober", "november", "dezember"]
            guard (1...12).contains(month) else { return nil }
            (english, german) = (englishNames[month - 1], germanNames[month - 1])
        }
        return language == .german ? german : english
    }
}
