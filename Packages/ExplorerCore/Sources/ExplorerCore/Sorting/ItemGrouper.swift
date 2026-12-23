import Foundation

/// Groups items into the buckets of Appendix C §C.3 (Group By, VIEW-050…VIEW-056).
///
/// Only non-empty groups are returned; the group order follows the Group By direction, except
/// that *Unspecified* (and *Unrated*) is always last. Group order is independent of the item
/// sort: items keep their input order inside each group (pass them sorted, or sort each group
/// with ``ItemSorter``). Multi-valued properties put an item into the group of each of its values.
public struct ItemGrouper: Sendable {
    /// Everything bucket functions need besides the property: time, calendar, locale and the
    /// injected lookups. Shared by ``ItemGrouper`` and ``ColumnFilter``.
    public struct Context: Sendable {
        /// The moment the relative date buckets are computed for.
        public var now: Date
        /// The calendar (first weekday, time zone) of the relative date buckets.
        public var calendar: Calendar
        /// The collation and label locale.
        public var locale: Locale
        /// `view.sizeUnits` (only the unit symbols of size labels change).
        public var sizeUnits: SizeFormatter.Units
        /// `view.naturalSort`.
        public var usesNaturalOrder: Bool
        /// The names used for `name` (extension hiding).
        public var nameFormatter: DisplayNameFormatter
        /// Context for computed values.
        public var valueContext: PropertyValueContext
        /// Supplies values that are not in the item (metadata caches); `nil` falls back to the item.
        public var valueProvider: (@Sendable (FileItem, PropertyKey) -> PropertyValue?)?
        /// The catalog spelling of a Finder tag (`TagRegistryStore`, D-30), used as the group label.
        public var tagSpelling: (@Sendable (String) -> String?)?

        /// A context for the current moment, calendar and locale.
        public init(
            now: Date = Date(),
            calendar: Calendar = .autoupdatingCurrent,
            locale: Locale = .autoupdatingCurrent,
            sizeUnits: SizeFormatter.Units = .binary,
            usesNaturalOrder: Bool = true,
            nameFormatter: DisplayNameFormatter = DisplayNameFormatter(),
            valueContext: PropertyValueContext = PropertyValueContext(),
            valueProvider: (@Sendable (FileItem, PropertyKey) -> PropertyValue?)? = nil,
            tagSpelling: (@Sendable (String) -> String?)? = nil
        ) {
            self.now = now
            self.calendar = calendar
            self.locale = locale
            self.sizeUnits = sizeUnits
            self.usesNaturalOrder = usesNaturalOrder
            self.nameFormatter = nameFormatter
            self.valueContext = valueContext
            self.valueProvider = valueProvider
            self.tagSpelling = tagSpelling
        }

        var collation: NaturalCompare { NaturalCompare(numeric: usesNaturalOrder, locale: locale) }

        func value(of item: FileItem, key: PropertyKey) -> PropertyValue {
            if key == .name { return .string(nameFormatter.displayName(for: item)) }
            if let provided = valueProvider?(item, key) { return provided }
            return item.propertyValue(for: key, context: valueContext)
        }
    }

    /// One group: its bucket and the indices of its items in the input array.
    public struct Group: Sendable, Identifiable {
        /// The bucket of the group.
        public let bucket: GroupBucket
        /// The indices of the group's items in the input array (an item of a multi-valued
        /// property appears in several groups).
        public let itemIndices: [Int]

        public var id: String { bucket.id }
        /// The number of items in the group.
        public var count: Int { itemIndices.count }

        /// "Label (count)".
        public func title(locale: Locale = .autoupdatingCurrent) -> String { bucket.title(count: count, locale: locale) }
    }

    /// The group key.
    public var key: PropertyKey
    /// The group order; `nil` = the property's default direction (dates and sizes descending).
    public var ascending: Bool?
    /// A bucket kind that replaces the property's own kind (Month/Day of `date`).
    public var bucketKindOverride: BucketKind?
    /// Time, calendar, locale and injected lookups.
    public var context: Context

    /// A grouper; `ascending` `nil` uses the property's default group order.
    public init(key: PropertyKey, ascending: Bool? = nil, bucketKind: BucketKind? = nil, context: Context = Context()) {
        self.key = key
        self.ascending = ascending
        self.bucketKindOverride = bucketKind
        self.context = context
    }

    /// The bucket kind in effect (`distinct` for properties without their own kind).
    public var bucketKind: BucketKind {
        if let bucketKindOverride { return bucketKindOverride }
        return PropertyCatalog.descriptor(for: key)?.bucketKind ?? .distinct
    }

    /// The effective group direction.
    public var isAscending: Bool { ascending ?? PropertyCatalog.defaultGroupAscending(for: key) }

    /// The ordered, non-empty groups of `items`.
    public func groups(for items: [FileItem]) -> [Group] {
        groups(for: items, inOrder: nil)
    }

    /// The groups with the items of each group sorted by `sorter`.
    public func groups(for items: [FileItem], sortedBy sorter: ItemSorter) -> [Group] {
        groups(for: items, inOrder: sorter.sortedIndices(of: items))
    }

    /// The groups with the items of each group in the order of `order` (a permutation of the
    /// item indices; the input order when `nil`). Buckets are computed on all cores for large
    /// inputs, and members are collected in `order`, so no group is sorted again (VIEWS-G286).
    func groups(for items: [FileItem], inOrder order: [Int]?) -> [Group] {
        let calculator = BucketCalculator(key: key, kind: bucketKind, context: context)
        let assignments = calculator.assignments(for: items)
        var buckets: [GroupBucket] = []
        var slots: [String: Int] = [:]
        var spellings: [[String: (count: Int, first: Int)]] = []
        var firstSlot = [Int](repeating: -1, count: items.count)
        var furtherSlots: [Int: [Int]] = [:]
        for (index, itemAssignments) in assignments.enumerated() {
            for (number, assignment) in itemAssignments.enumerated() {
                let slot: Int
                if let existing = slots[assignment.bucket.id] {
                    slot = existing
                } else {
                    slot = buckets.count
                    slots[assignment.bucket.id] = slot
                    buckets.append(assignment.bucket)
                    spellings.append([:])
                }
                if number == 0 { firstSlot[index] = slot } else { furtherSlots[index, default: []].append(slot) }
                if let spelling = assignment.spelling {
                    let previous = spellings[slot][spelling] ?? (0, index)
                    spellings[slot][spelling] = (previous.count + 1, previous.first)
                }
            }
        }
        var members = [[Int]](repeating: [], count: buckets.count)
        for index in order ?? Array(items.indices) {
            if firstSlot[index] >= 0 { members[firstSlot[index]].append(index) }
            if !furtherSlots.isEmpty, let further = furtherSlots[index] {
                for slot in further { members[slot].append(index) }
            }
        }
        let collation = context.collation
        let ascending = isAscending
        let labelled = buckets.indices.map { slot -> (bucket: GroupBucket, slot: Int) in
            let bucket = buckets[slot]
            guard let label = Self.mostFrequentSpelling(spellings[slot]) else { return (bucket, slot) }
            let display = calculator.displayLabel(forSpelling: label)
            return (GroupBucket(id: bucket.id, kind: bucket.kind, label: display, isUnspecified: bucket.isUnspecified,
                                orderKey: bucket.orderKey.isText ? .text(display) : bucket.orderKey), slot)
        }
        return labelled
            .sorted { GroupBucket.areInIncreasingOrder($0.bucket, $1.bucket, ascending: ascending, collation: collation) }
            .map { Group(bucket: $0.bucket, itemIndices: members[$0.slot]) }
    }

    /// The buckets of one item (several for multi-valued properties), labelled with the item's
    /// own spelling.
    public func buckets(for item: FileItem) -> [GroupBucket] {
        BucketCalculator(key: key, kind: bucketKind, context: context).buckets(for: item).map(\.bucket)
    }

    /// The most frequent spelling; ties go to the spelling that occurs first.
    static func mostFrequentSpelling(_ counts: [String: (count: Int, first: Int)]) -> String? {
        counts.max { lhs, rhs in
            if lhs.value.count != rhs.value.count { return lhs.value.count < rhs.value.count }
            return lhs.value.first > rhs.value.first
        }?.key
    }
}

extension GroupBucket.OrderKey {
    var isText: Bool {
        if case .text = self { return true }
        return false
    }
}

/// A group whose label does not order it: groups of duplicates read "84 GB each …" and are
/// ordered by the space they can free (DEV-208). Stored as one string value.
public struct RankedLabel: Hashable, Sendable {
    /// The position of the group.
    public var rank: Int
    /// The stable identity of the group.
    public var id: String
    /// The localized label.
    public var label: String

    private static let separator: Character = "\u{1F}"

    public init(rank: Int, id: String, label: String) {
        self.rank = rank
        self.id = id
        self.label = label
    }

    init?(encoded: String) {
        let parts = encoded.split(separator: Self.separator, maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3, let rank = Int(parts[0]) else { return nil }
        self.init(rank: rank, id: String(parts[1]), label: String(parts[2]))
    }

    /// The property value that carries the group.
    public var value: PropertyValue { .string("\(rank)\(Self.separator)\(id)\(Self.separator)\(label)") }
}

// MARK: - Bucket computation

extension ItemGrouper {
    /// A bucket for one value of an item, with the original spelling for label voting.
    struct Assignment: Sendable {
        let bucket: GroupBucket
        let spelling: String?
    }

    /// Buckets of the finite kinds, built once per calculation (labels are catalog lookups).
    final class BucketMemo {
        private var buckets: [String: GroupBucket] = [:]

        func bucket(_ id: String, _ make: () -> GroupBucket) -> GroupBucket {
            if let bucket = buckets[id] { return bucket }
            let bucket = make()
            buckets[id] = bucket
            return bucket
        }
    }

    /// Computes buckets for one property and bucket kind. Relative dates, sizes and durations use
    /// the one implementation shared with the column filter and AQS: the intervals of
    /// ``DatePeriodResolver/bucketInterval(_:)`` and the ranges of ``AQSKeywordTable/SizeBucket``
    /// and ``AQSKeywordTable/DurationBucket``; kinds come from ``KindMap``.
    struct BucketCalculator {
        let key: PropertyKey
        let kind: BucketKind
        let context: Context
        let descriptor: PropertyDescriptor?
        let relativeDates: GroupBucket.RelativeDateBuckets?
        let memo = BucketMemo()

        init(key: PropertyKey, kind: BucketKind, context: Context) {
            let relativeDates = kind == .relativeDate ? GroupBucket.RelativeDateBuckets(now: context.now, calendar: context.calendar) : nil
            self.init(key: key, kind: kind, context: context, relativeDates: relativeDates)
        }

        /// A calculator with already computed relative date buckets (one per parallel chunk).
        init(key: PropertyKey, kind: BucketKind, context: Context, relativeDates: GroupBucket.RelativeDateBuckets?) {
            self.key = key
            self.kind = kind
            self.context = context
            self.relativeDates = relativeDates
            descriptor = PropertyCatalog.descriptor(for: key)
        }

        /// The assignments of every item. Large inputs are computed in chunks on all cores,
        /// each chunk with its own calculator (the memo is not shared between threads).
        func assignments(for items: [FileItem]) -> [[Assignment]] {
            let count = items.count
            guard count > ItemSorter.parallelThreshold else { return items.map(buckets(for:)) }
            let chunkSize = 4_096
            let chunks = (count + chunkSize - 1) / chunkSize
            let key = key, kind = kind, context = context, relativeDates = relativeDates
            return [[Assignment]](unsafeUninitializedCapacity: count) { buffer, initializedCount in
                let destination = UncheckedBuffer(base: buffer.baseAddress)
                DispatchQueue.concurrentPerform(iterations: chunks) { chunk in
                    guard let base = destination.base else { return }
                    let calculator = BucketCalculator(key: key, kind: kind, context: context, relativeDates: relativeDates)
                    let start = chunk * chunkSize
                    for index in start..<min(count, start + chunkSize) {
                        (base + index).initialize(to: calculator.buckets(for: items[index]))
                    }
                }
                initializedCount = count
            }
        }

        func displayLabel(forSpelling spelling: String) -> String {
            if key == .tags, let registry = context.tagSpelling?(spelling) { return registry }
            return spelling
        }

        func buckets(for item: FileItem) -> [Assignment] {
            var value = context.value(of: item, key: key)
            if descriptor?.bucketValueTransform == .hostOfFirstURL { value = Self.hostOfFirstURL(value) }
            if descriptor?.bucketValueTransform == .rankedLabel {
                guard case .string(let text) = value, let ranked = RankedLabel(encoded: text) else { return [unspecified] }
                return [Assignment(bucket: GroupBucket(id: "value:" + ranked.id, kind: kind, label: ranked.label, orderKey: .index(ranked.rank)),
                                   spelling: nil)]
            }
            switch kind {
            case .alphabetic:
                guard case .string(let name) = value else {
                    return [Assignment(bucket: GroupBucket.NameRange.other.bucket, spelling: nil)]
                }
                let range = GroupBucket.NameRange(name: name, locale: context.locale)
                return [Assignment(bucket: memo.bucket(range.bucketID) { range.bucket }, spelling: nil)]
            case .relativeDate:
                guard case .date(let date) = value, let relativeDates else { return [unspecified] }
                let bucket = relativeDates.bucket(for: date)
                return [Assignment(bucket: memo.bucket(bucket.bucketID) { bucket.bucket }, spelling: nil)]
            case .month, .day:
                guard case .date(let date) = value else { return [unspecified] }
                return [Assignment(bucket: Self.calendarBucket(date, kind: kind, context: context), spelling: nil)]
            case .size:
                guard case .size(let bytes) = value else { return [unspecified] }
                let range = GroupBucket.SizeRange(AQSKeywordTable.SizeBucket.bucket(for: max(0, bytes)))
                return [Assignment(bucket: memo.bucket(range.bucketID) { range.bucket(units: context.sizeUnits) }, spelling: nil)]
            case .duration:
                guard case .duration(let seconds) = value else { return [unspecified] }
                let range = GroupBucket.DurationRange(AQSKeywordTable.DurationBucket.bucket(forSeconds: seconds))
                return [Assignment(bucket: memo.bucket(range.bucketID) { range.bucket }, spelling: nil)]
            case .rating:
                let rating: GroupBucket.Rating
                if case .rating(let stars) = value { rating = GroupBucket.Rating(stars: stars) } else { rating = .unrated }
                return [Assignment(bucket: memo.bucket(rating.bucketID) { rating.bucket }, spelling: nil)]
            case .kind:
                let primary = KindMap.primaryKind(for: item)
                let bucket = memo.bucket("kind.\(primary.rawValue)") {
                    GroupBucket(id: "kind.\(primary.rawValue)", kind: .kind, label: primary.label,
                                orderKey: .index(KindMap.Kind.allCases.firstIndex(of: primary) ?? 0))
                }
                return [Assignment(bucket: bucket, spelling: nil)]
            case .type:
                guard case .string(let text) = value, !text.isEmpty else { return [unspecified] }
                return [Assignment(bucket: textBucket(prefix: "type:", text: text), spelling: text)]
            case .bool:
                guard case .bool(let flag) = value else { return [unspecified] }
                let bucket = memo.bucket(flag ? "bool.yes" : "bool.no") {
                    flag
                        ? GroupBucket(id: "bool.yes", kind: .bool, label: loc("format.bool.yes"), orderKey: .index(0))
                        : GroupBucket(id: "bool.no", kind: .bool, label: loc("format.bool.no"), orderKey: .index(1))
                }
                return [Assignment(bucket: bucket, spelling: nil)]
            case .distinct, .multiValue, .fixedOrder:
                return distinctBuckets(value)
            }
        }

        private var unspecified: Assignment {
            Assignment(bucket: memo.bucket("unspecified") { GroupBucket.unspecified(kind) }, spelling: nil)
        }

        private func distinctBuckets(_ value: PropertyValue) -> [Assignment] {
            if value.isMissing { return [unspecified] }
            switch value {
            case .string(let text):
                return [valueAssignment(text)]
            case .strings(let list):
                var seen = Set<String>()
                var result: [Assignment] = []
                for text in list where !text.isEmpty {
                    let assignment = valueAssignment(text)
                    if seen.insert(assignment.bucket.id).inserted { result.append(assignment) }
                }
                return result.isEmpty ? [unspecified] : result
            case .integer(let number):
                return [numberAssignment(Double(number), label: ValueFormatter(options: .init(locale: context.locale)).string(for: value, key: key, surface: .text))]
            case .number(let number):
                return [numberAssignment(number, label: ValueFormatter(options: .init(locale: context.locale)).string(for: value, key: key, surface: .text))]
            case .size(let bytes):
                return [numberAssignment(Double(bytes), label: SizeFormatter(units: context.sizeUnits, locale: context.locale).string(fromByteCount: bytes))]
            case .duration(let seconds):
                return [numberAssignment(seconds, label: ValueFormatter(options: .init(locale: context.locale)).durationString(seconds))]
            case .date(let date):
                let label = DateFormatterStyle.short.string(from: date, locale: context.locale, timeZone: context.calendar.timeZone)
                return [numberAssignment(date.timeIntervalSinceReferenceDate, label: label)]
            case .rating(let stars):
                return [Assignment(bucket: GroupBucket.Rating(stars: stars).bucket, spelling: nil)]
            case .bool(let flag):
                return [Assignment(bucket: GroupBucket(id: flag ? "bool.yes" : "bool.no", kind: kind,
                                                       label: flag ? loc("format.bool.yes") : loc("format.bool.no"),
                                                       orderKey: .index(flag ? 0 : 1)), spelling: nil)]
            case .dimensions(let width, let height):
                let label = ValueFormatter(options: .init(locale: context.locale)).dimensionsString(width: width, height: height)
                let bucket = GroupBucket(id: "value:\(width)x\(height)", kind: kind, label: label,
                                         orderKey: .number(Double(width) * Double(height) + Double(width) / 1_000_000))
                return [Assignment(bucket: bucket, spelling: nil)]
            case .none:
                return [unspecified]
            }
        }

        private func valueAssignment(_ text: String) -> Assignment {
            if let enumeration = descriptor?.enumeration, let index = enumeration.index(of: text) {
                let bucket = memo.bucket("value:\(text)") {
                    GroupBucket(id: "value:\(text)", kind: kind, label: enumeration.label(for: text) ?? text, orderKey: .index(index))
                }
                return Assignment(bucket: bucket, spelling: nil)
            }
            if descriptor?.valueType == .path {
                let bucket = GroupBucket(id: "value:" + Self.fold(text), kind: kind, label: text, orderKey: .text(text))
                return Assignment(bucket: bucket, spelling: text)
            }
            let display = key == .language ? (FormattingLocalization.uiLocale.localizedString(forIdentifier: text) ?? text) : text
            return Assignment(bucket: textBucket(prefix: "value:", text: display), spelling: display)
        }

        private func textBucket(prefix: String, text: String) -> GroupBucket {
            GroupBucket(id: prefix + Self.fold(text), kind: kind, label: text, orderKey: .text(text))
        }

        private func numberAssignment(_ number: Double, label: String) -> Assignment {
            let id = "value:" + String(number)
            return Assignment(bucket: GroupBucket(id: id, kind: kind, label: label, orderKey: .number(number)), spelling: nil)
        }

        /// NFC-normalized, case- and width-insensitive folding for distinct values (C.3.7).
        static func fold(_ text: String) -> String {
            text.precomposedStringWithCanonicalMapping.folding(options: [.caseInsensitive, .widthInsensitive], locale: nil)
        }

        static func hostOfFirstURL(_ value: PropertyValue) -> PropertyValue {
            let first: String?
            switch value {
            case .strings(let list): first = list.first
            case .string(let text): first = text
            default: first = nil
            }
            guard let first, let host = URL(string: first)?.host, !host.isEmpty else { return first.map(PropertyValue.string) ?? .none }
            return .string(host)
        }

        static func calendarBucket(_ date: Date, kind: BucketKind, context: Context) -> GroupBucket {
            let calendar = context.calendar
            let components = calendar.dateComponents([.year, .month, .day], from: date)
            let year = components.year ?? 0, month = components.month ?? 0, day = components.day ?? 0
            func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
            if kind == .month {
                var style = Date.FormatStyle(locale: context.locale, calendar: calendar, timeZone: calendar.timeZone).month(.wide).year()
                style.timeZone = calendar.timeZone
                let start = calendar.dateInterval(of: .month, for: date)?.start ?? date
                return GroupBucket(id: "month:\(year)-\(two(month))", kind: .month, label: date.formatted(style),
                                   orderKey: .number(start.timeIntervalSinceReferenceDate))
            }
            var style = Date.FormatStyle(locale: context.locale, calendar: calendar, timeZone: calendar.timeZone)
                .weekday(.wide).day().month(.wide).year()
            style.timeZone = calendar.timeZone
            let start = calendar.startOfDay(for: date)
            return GroupBucket(id: "day:\(year)-\(two(month))-\(two(day))", kind: .day, label: date.formatted(style),
                               orderKey: .number(start.timeIntervalSinceReferenceDate))
        }
    }
}
