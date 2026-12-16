import Foundation

/// One group of Group By and one check box of a column filter (Appendix C §C.3).
///
/// A bucket has a stable identifier (persisted in `ColumnFilterSelection` and in the tab
/// history), a localized label and an order. Identifiers:
/// `date.<id>` (relative dates, `date.range:<from>/<to>` for calendar ranges), `month:yyyy-MM`,
/// `day:yyyy-MM-dd`, `size.<id>`, `name.<range>` / `name.script.<code>`, `rating.<n>` /
/// `rating.unrated`, `duration.<id>`, `kind.<id>`, `type:<folded text>`, `value:<folded value>`,
/// `bool.yes` / `bool.no`, and `<prefix>.unspecified` for missing values.
public struct GroupBucket: Hashable, Sendable, Identifiable {
    /// How buckets of one kind are ordered.
    enum OrderKey: Hashable, Sendable {
        case index(Int)
        case number(Double)
        case text(String)
    }

    /// The stable identifier.
    public let id: String
    /// The bucket kind that produced the bucket.
    public let kind: BucketKind
    /// The localized label ("Today", "Tiny (0 - 16 KB)", "PNG image").
    public let label: String
    /// Whether the bucket collects items without a value (always the last group).
    public let isUnspecified: Bool
    let orderKey: OrderKey

    init(id: String, kind: BucketKind, label: String, isUnspecified: Bool = false, orderKey: OrderKey) {
        self.id = id
        self.kind = kind
        self.label = label
        self.isUnspecified = isUnspecified
        self.orderKey = orderKey
    }

    /// The group header or filter check box title: "Label (count)" (VIEW-051, VIEW-060).
    public func title(count: Int, locale: Locale = .autoupdatingCurrent) -> String {
        let label = label
        return FormattingLocalization.loc("bucket.header \(label) \(count)", locale: locale)
    }

    /// Whether `lhs` comes before `rhs` in ascending group order; unspecified buckets are last
    /// in both directions.
    static func areInIncreasingOrder(_ lhs: GroupBucket, _ rhs: GroupBucket, ascending: Bool, collation: NaturalCompare) -> Bool {
        if lhs.isUnspecified != rhs.isUnspecified { return rhs.isUnspecified }
        let order: ComparisonResult
        switch (lhs.orderKey, rhs.orderKey) {
        case let (.index(a), .index(b)): order = a == b ? .orderedSame : (a < b ? .orderedAscending : .orderedDescending)
        case let (.number(a), .number(b)): order = a == b ? .orderedSame : (a < b ? .orderedAscending : .orderedDescending)
        case let (.text(a), .text(b)): order = collation.compare(a, b)
        case (.index, _): order = .orderedAscending
        case (_, .index): order = .orderedDescending
        case (.number, _): order = .orderedAscending
        case (_, .number): order = .orderedDescending
        }
        if order == .orderedSame { return lhs.id < rhs.id }
        return ascending ? order == .orderedAscending : order == .orderedDescending
    }

    /// The shared "Unspecified" / „Nicht angegeben“ bucket of a kind.
    public static func unspecified(_ kind: BucketKind) -> GroupBucket {
        let prefix: String = switch kind {
        case .relativeDate: "date"
        case .size: "size"
        case .duration: "duration"
        default: "value"
        }
        return GroupBucket(id: "\(prefix).unspecified", kind: kind, label: loc("bucket.unspecified"), isUnspecified: true, orderKey: .index(Int.max))
    }
}

// MARK: - Relative dates (C.3.1)

public extension GroupBucket {
    /// The relative date buckets of Appendix C §C.3.1, in ascending (oldest first) order.
    enum RelativeDate: String, Hashable, Sendable, CaseIterable {
        case longTimeAgo
        case earlierThisYear
        case lastMonth
        case earlierThisMonth
        case lastWeek
        case earlierThisWeek
        case yesterday
        case today
        case tomorrow
        case laterThisWeek
        case nextWeek
        case laterThisMonth
        case nextMonth
        case laterThisYear
        case future

        /// The bucket identifier (`date.today`).
        public var bucketID: String { "date.\(rawValue)" }

        /// Whether the bucket lies after today.
        public var isFuture: Bool {
            switch self {
            case .tomorrow, .laterThisWeek, .nextWeek, .laterThisMonth, .nextMonth, .laterThisYear, .future: true
            default: false
            }
        }

        /// The localized label ("Earlier this week" / „Anfang dieser Woche“).
        public var label: String {
            switch self {
            case .longTimeAgo: loc("bucket.date.longTimeAgo")
            case .earlierThisYear: loc("bucket.date.earlierThisYear")
            case .lastMonth: loc("bucket.date.lastMonth")
            case .earlierThisMonth: loc("bucket.date.earlierThisMonth")
            case .lastWeek: loc("bucket.date.lastWeek")
            case .earlierThisWeek: loc("bucket.date.earlierThisWeek")
            case .yesterday: loc("bucket.date.yesterday")
            case .today: loc("bucket.date.today")
            case .tomorrow: loc("bucket.date.tomorrow")
            case .laterThisWeek: loc("bucket.date.laterThisWeek")
            case .nextWeek: loc("bucket.date.nextWeek")
            case .laterThisMonth: loc("bucket.date.laterThisMonth")
            case .nextMonth: loc("bucket.date.nextMonth")
            case .laterThisYear: loc("bucket.date.laterThisYear")
            case .future: loc("bucket.date.future")
            }
        }

        /// The group bucket.
        public var bucket: GroupBucket {
            GroupBucket(id: bucketID, kind: .relativeDate, label: label, orderKey: .index(Self.allCases.firstIndex(of: self) ?? 0))
        }

        /// The relative date bucket of the AQS date resolver with the same identity.
        public init(_ bucket: DatePeriodResolver.Bucket) {
            self = RelativeDate(rawValue: bucket.rawValue) ?? .longTimeAgo
        }

        /// The bucket of ``DatePeriodResolver`` (AQS `datemodified:earlier this week`) with the
        /// same identity; its interval is the one grouping and filters use.
        public var periodBucket: DatePeriodResolver.Bucket {
            DatePeriodResolver.Bucket(rawValue: rawValue) ?? .longTimeAgo
        }
    }

    /// The effective intervals of the relative date buckets for one moment and calendar
    /// (C.3.1), computed by ``DatePeriodResolver/bucketInterval(_:)``, the one implementation
    /// shared by Group By, the column filter and AQS: nominal starts walked from today back with
    /// `eₖ = min(eₖ₋₁, sₖ)`, future ends with `gₖ = max(gₖ₋₁, tₖ)`; all offsets use
    /// `Calendar.date(byAdding:)`, so daylight-saving days are correct. Empty buckets have no
    /// interval.
    struct RelativeDateBuckets: Sendable {
        /// The moment the buckets are computed for.
        public let now: Date
        /// The calendar (first weekday, time zone) of the buckets.
        public let calendar: Calendar
        /// Effective half-open intervals `[start, end)` of the non-empty buckets.
        public let intervals: [RelativeDate: Range<Date>]

        /// The buckets of `now` in `calendar`.
        public init(now: Date = Date(), calendar: Calendar = .autoupdatingCurrent) {
            self.now = now
            self.calendar = calendar
            let resolver = DatePeriodResolver(now: now, calendar: calendar)
            var result: [RelativeDate: Range<Date>] = [:]
            for bucket in RelativeDate.allCases {
                let interval = resolver.bucketInterval(bucket.periodBucket)
                if interval.start < interval.end { result[bucket] = interval.start..<interval.end }
            }
            intervals = result
        }

        /// The bucket that contains `date`.
        public func bucket(for date: Date) -> RelativeDate {
            for bucket in RelativeDate.allCases {
                if let range = intervals[bucket], range.contains(date) { return bucket }
            }
            return date < now ? .longTimeAgo : .future
        }

        /// The effective interval of a bucket, `nil` when the bucket is empty for this moment.
        public func interval(of bucket: RelativeDate) -> Range<Date>? { intervals[bucket] }
    }
}

// MARK: - Sizes (C.3.2, D-04)

public extension GroupBucket {
    /// The Windows 10 1809+ `System.Size` buckets with their exact inclusive byte limits. The
    /// ranges and value words are those of ``AQSKeywordTable/SizeBucket`` (one implementation for
    /// grouping, filters and AQS, D-04); this type adds the group identity and labels.
    enum SizeRange: String, Hashable, Sendable, CaseIterable {
        /// 0 bytes.
        case empty
        /// 1 … 16,382 bytes.
        case tiny
        /// 16,383 … 1,048,576 bytes.
        case small
        /// 1,048,577 … 134,217,728 bytes.
        case medium
        /// 134,217,729 … 1,073,741,824 bytes.
        case large
        /// 1,073,741,825 … 4,294,967,296 bytes.
        case huge
        /// 4,294,967,297 bytes and more.
        case gigantic

        /// The size range of an AQS size bucket.
        public init(_ bucket: AQSKeywordTable.SizeBucket) {
            self = SizeRange(rawValue: bucket.rawValue) ?? .empty
        }

        /// The AQS size bucket (`size:small`) with the same identity and byte range.
        public var sizeBucket: AQSKeywordTable.SizeBucket {
            AQSKeywordTable.SizeBucket(rawValue: rawValue) ?? .empty
        }

        /// The inclusive byte range of the bucket (always binary, D-04).
        public var byteRange: ClosedRange<Int64> {
            let range = sizeBucket.byteRange
            return range.lower...(range.upper ?? Int64.max)
        }

        /// The bucket of a byte count (negative counts are empty).
        public init(byteCount: Int64) {
            self.init(AQSKeywordTable.SizeBucket.bucket(for: max(0, byteCount)))
        }

        /// The bucket identifier (`size.small`).
        public var bucketID: String { "size.\(rawValue)" }

        /// The AQS values of the bucket (`size:tiny`, German `size:sehrklein`, SRCH-052).
        public var aqsValues: (english: [String], german: [String]) {
            (sizeBucket.englishValues, sizeBucket.germanValues)
        }

        /// The bucket named by an AQS value in English or German (case-insensitive).
        public init?(aqsValue: String) {
            guard let bucket = AQSKeywordTable.sizeBucket(forValue: aqsValue, language: .german) else { return nil }
            self.init(bucket)
        }

        /// The localized label; with decimal units the kilobyte symbol follows the formatter ("kB").
        public func label(units: SizeFormatter.Units = .binary) -> String {
            locDynamic(labelKey(units: units))
        }

        /// The String Catalog key of the label: the one set of size labels (Group By, the column
        /// filter and Refine ▸ Size).
        func labelKey(units: SizeFormatter.Units) -> String {
            switch (self, units) {
            case (.empty, .binary): locKey("bucket.size.empty")
            case (.empty, .decimal): locKey("bucket.size.empty.decimal")
            case (.tiny, .binary): locKey("bucket.size.tiny")
            case (.tiny, .decimal): locKey("bucket.size.tiny.decimal")
            case (.small, .binary): locKey("bucket.size.small")
            case (.small, .decimal): locKey("bucket.size.small.decimal")
            case (.medium, _): locKey("bucket.size.medium")
            case (.large, _): locKey("bucket.size.large")
            case (.huge, _): locKey("bucket.size.huge")
            case (.gigantic, _): locKey("bucket.size.gigantic")
            }
        }

        /// The group bucket.
        public func bucket(units: SizeFormatter.Units = .binary) -> GroupBucket {
            GroupBucket(id: bucketID, kind: .size, label: label(units: units), orderKey: .index(Self.allCases.firstIndex(of: self) ?? 0))
        }
    }
}

// MARK: - Name ranges (C.3.3, D-27)

public extension GroupBucket {
    /// The name ranges of Appendix C §C.3.3 in their fixed order.
    enum NameRange: Hashable, Sendable {
        case digits
        case aToH
        case iToP
        case qToZ
        /// A non-Latin script (ISO 15924 code: "Grek", "Cyrl", …).
        case script(String)
        case other

        /// The scripts with their own bucket, in table order, with their Unicode ranges.
        public static let scriptTable: [(code: String, ranges: [ClosedRange<UInt32>])] = [
            ("Grek", [0x0370...0x03FF, 0x1F00...0x1FFF]),
            ("Cyrl", [0x0400...0x052F, 0x2DE0...0x2DFF, 0xA640...0xA69F]),
            ("Armn", [0x0530...0x058F]),
            ("Hebr", [0x0590...0x05FF]),
            ("Arab", [0x0600...0x06FF, 0x0750...0x077F, 0x08A0...0x08FF]),
            ("Deva", [0x0900...0x097F]),
            ("Beng", [0x0980...0x09FF]),
            ("Thai", [0x0E00...0x0E7F]),
            ("Geor", [0x10A0...0x10FF]),
            ("Hang", [0x1100...0x11FF, 0x3130...0x318F, 0xAC00...0xD7AF]),
            ("Hrkt", [0x3040...0x30FF, 0x31F0...0x31FF]),
            ("Hani", [0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x3134F]),
        ]

        /// Letters without a decomposition and the Latin letter they fold to (C.3.3).
        private static let letterMap: [Character: Character] = [
            "ß": "s", "æ": "a", "œ": "o", "ø": "o", "đ": "d", "ð": "d", "ł": "l", "þ": "t", "ħ": "h", "ŋ": "n", "ı": "i",
            "ẞ": "s", "Æ": "a", "Œ": "o", "Ø": "o", "Đ": "d", "Ð": "d", "Ł": "l", "Þ": "t", "Ħ": "h", "Ŋ": "n",
        ]

        /// The range of a display name: its first grapheme folded case-, diacritic- and
        /// width-insensitively.
        public init(name: String, locale: Locale = .autoupdatingCurrent) {
            guard let first = name.first else {
                self = .other
                return
            }
            let folded = String(first).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: locale)
            guard var character = folded.first else {
                self = .other
                return
            }
            if let mapped = Self.letterMap[character] { character = mapped }
            guard let scalar = character.unicodeScalars.first else {
                self = .other
                return
            }
            if scalar.properties.numericType == .decimal {
                self = .digits
                return
            }
            switch scalar.value {
            case 0x61...0x68: self = .aToH
            case 0x69...0x70: self = .iToP
            case 0x71...0x7A: self = .qToZ
            default:
                if scalar.properties.isAlphabetic,
                   let script = Self.scriptTable.first(where: { entry in entry.ranges.contains { $0.contains(scalar.value) } }) {
                    self = .script(script.code)
                } else {
                    self = .other
                }
            }
        }

        /// The position in the fixed order.
        public var order: Int {
            switch self {
            case .digits: 0
            case .aToH: 1
            case .iToP: 2
            case .qToZ: 3
            case .script(let code): 4 + (Self.scriptTable.firstIndex { $0.code == code } ?? Self.scriptTable.count)
            case .other: 4 + Self.scriptTable.count + 1
            }
        }

        /// The bucket identifier (`name.a-h`, `name.script.Cyrl`).
        public var bucketID: String {
            switch self {
            case .digits: "name.0-9"
            case .aToH: "name.a-h"
            case .iToP: "name.i-p"
            case .qToZ: "name.q-z"
            case .script(let code): "name.script.\(code)"
            case .other: "name.other"
            }
        }

        /// The localized label ("A - H", "Cyrillic" / „Kyrillisch“, "Other" / „Andere“).
        public var label: String {
            switch self {
            case .digits: loc("bucket.alpha.digits")
            case .aToH: loc("bucket.alpha.aToH")
            case .iToP: loc("bucket.alpha.iToP")
            case .qToZ: loc("bucket.alpha.qToZ")
            case .script(let code): FormattingLocalization.uiLocale.localizedString(forScriptCode: code) ?? code
            case .other: loc("bucket.alpha.other")
            }
        }

        /// The group bucket.
        public var bucket: GroupBucket {
            GroupBucket(id: bucketID, kind: .alphabetic, label: label, orderKey: .index(order))
        }
    }
}

// MARK: - Ratings (C.3.4)

public extension GroupBucket {
    /// Star rating buckets; `unrated` plays the role of Unspecified and is always last.
    enum Rating: Int, Hashable, Sendable, CaseIterable {
        case unrated = 0
        case one = 1
        case two = 2
        case three = 3
        case four = 4
        case five = 5

        /// The bucket of a star value 0–5.
        public init(stars: Int) {
            self = Rating(rawValue: min(max(stars, 0), 5)) ?? .unrated
        }

        /// Stars 0–5 from the Windows `System.Rating` scale 1–99 (0 or missing = unrated).
        public static func stars(fromWindowsRating value: Int) -> Int {
            switch value {
            case ..<1: 0
            case 1...12: 1
            case 13...37: 2
            case 38...62: 3
            case 63...87: 4
            default: 5
            }
        }

        /// The Windows `System.Rating` value written for a star value (nil = remove the rating).
        public static func windowsRating(forStars stars: Int) -> Int? {
            switch stars {
            case 1: 1
            case 2: 25
            case 3: 50
            case 4: 75
            case 5...: 99
            default: nil
            }
        }

        /// Stars from an ID3 POPM rating byte (1–31 → 1, 32–95 → 2, 96–159 → 3, 160–223 → 4, 224–255 → 5).
        public static func stars(fromPOPM value: Int) -> Int {
            switch value {
            case ..<1: 0
            case 1...31: 1
            case 32...95: 2
            case 96...159: 3
            case 160...223: 4
            default: 5
            }
        }

        /// The bucket identifier (`rating.3`, `rating.unrated`).
        public var bucketID: String { self == .unrated ? "rating.unrated" : "rating.\(rawValue)" }

        /// The localized label ("3 Stars" / „3 Sterne“, "Unrated" / „Nicht bewertet“).
        public var label: String {
            switch self {
            case .unrated: loc("bucket.rating.unrated")
            case .one: loc("bucket.rating.1")
            case .two: loc("bucket.rating.2")
            case .three: loc("bucket.rating.3")
            case .four: loc("bucket.rating.4")
            case .five: loc("bucket.rating.5")
            }
        }

        /// The group bucket.
        public var bucket: GroupBucket {
            GroupBucket(id: bucketID, kind: .rating, label: label, isUnspecified: self == .unrated, orderKey: .index(rawValue))
        }
    }
}

// MARK: - Durations (C.3.5)

public extension GroupBucket {
    /// The Windows `System.Media.Duration` buckets. The ranges and value words are those of
    /// ``AQSKeywordTable/DurationBucket`` (one implementation for grouping, filters and AQS).
    enum DurationRange: String, Hashable, Sendable, CaseIterable {
        /// Under 1 minute.
        case veryShort
        /// 1 – 5 minutes.
        case short
        /// 5 – 30 minutes.
        case medium
        /// 30 – 60 minutes.
        case long
        /// Over 60 minutes.
        case veryLong

        /// The duration range of an AQS duration bucket.
        public init(_ bucket: AQSKeywordTable.DurationBucket) {
            self = DurationRange(rawValue: bucket.rawValue) ?? .veryShort
        }

        /// The AQS duration bucket (`length:short`) with the same identity and range.
        public var durationBucket: AQSKeywordTable.DurationBucket {
            AQSKeywordTable.DurationBucket(rawValue: rawValue) ?? .veryShort
        }

        /// The bucket of a duration in seconds: [0, 60), [60, 300), [300, 1800), [1800, 3600), ≥ 3600.
        public init(seconds: TimeInterval) {
            self.init(AQSKeywordTable.DurationBucket.bucket(forSeconds: seconds))
        }

        /// The half-open range of seconds.
        public var secondsRange: Range<TimeInterval> {
            let range = durationBucket.secondsRange
            return range.lower..<(range.upper ?? TimeInterval.greatestFiniteMagnitude)
        }

        /// The AQS values (`length:short`, German `länge:kurz`).
        public var aqsValues: (english: [String], german: [String]) {
            (durationBucket.englishValues, durationBucket.germanValues)
        }

        /// The bucket named by an AQS value in English or German (case-insensitive).
        public init?(aqsValue: String) {
            guard let bucket = AQSKeywordTable.durationBucket(forValue: aqsValue, language: .german) else { return nil }
            self.init(bucket)
        }

        /// The bucket identifier (`duration.short`).
        public var bucketID: String { "duration.\(rawValue)" }

        /// The localized label ("Short (1 - 5 mins)" / „Kurz (1 - 5 Min.)“).
        public var label: String {
            switch self {
            case .veryShort: loc("bucket.duration.veryShort")
            case .short: loc("bucket.duration.short")
            case .medium: loc("bucket.duration.medium")
            case .long: loc("bucket.duration.long")
            case .veryLong: loc("bucket.duration.veryLong")
            }
        }

        /// The group bucket.
        public var bucket: GroupBucket {
            GroupBucket(id: bucketID, kind: .duration, label: label, orderKey: .index(Self.allCases.firstIndex(of: self) ?? 0))
        }
    }
}
