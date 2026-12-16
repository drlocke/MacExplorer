import Foundation
import Testing
@testable import ExplorerCore

/// Group By, the column filter and AQS share one implementation of the relative date, size and
/// duration buckets (Appendix C §C.3.1, §C.3.2, §C.3.5, D-04).
struct SharedBucketTests {
    private typealias F = CoreModelFixtures

    /// Moments around month, year and daylight-saving boundaries, with Monday- and Sunday-first weeks.
    static let moments: [(Date, Locale)] = [
        (F.date(2026, 9, 23, 10), F.deDE), (F.date(2026, 9, 23, 10), F.enUS), (F.date(2026, 3, 29, 1), F.deDE),
        (F.date(2026, 3, 29, 12), F.deDE), (F.date(2026, 10, 25, 23), F.deDE), (F.date(2026, 1, 1, 0), F.enUS),
        (F.date(2026, 12, 31, 23, 59), F.deDE), (F.date(2026, 6, 1, 0), F.enUS), (F.date(2026, 11, 1, 12), F.enUS),
    ]

    @Test func relativeDateBucketsMapOneToOne() {
        #expect(Set(GroupBucket.RelativeDate.allCases.map(\.rawValue)) == Set(DatePeriodResolver.Bucket.allCases.map(\.rawValue)))
        for bucket in GroupBucket.RelativeDate.allCases {
            #expect(GroupBucket.RelativeDate(bucket.periodBucket) == bucket)
        }
    }

    @Test(arguments: 0..<moments.count)
    func groupingIntervalsAreTheAQSIntervals(index: Int) {
        let (now, locale) = Self.moments[index]
        let calendar = F.calendar(locale)
        let buckets = GroupBucket.RelativeDateBuckets(now: now, calendar: calendar)
        let resolver = DatePeriodResolver(now: now, calendar: calendar)
        for bucket in GroupBucket.RelativeDate.allCases {
            let interval = resolver.interval(for: .bucket(bucket.periodBucket))
            if interval.duration > 0 {
                #expect(buckets.interval(of: bucket) == interval.start..<interval.end, "\(bucket)")
            } else {
                #expect(buckets.interval(of: bucket) == nil, "\(bucket) is empty")
            }
        }
    }

    /// An item grouped into a date bucket is matched by the AQS keyword of that bucket.
    @Test(arguments: 0..<moments.count)
    func groupedItemsMatchTheirBucketKeyword(index: Int) throws {
        let (now, locale) = Self.moments[index]
        let calendar = F.calendar(locale)
        let context = ItemGrouper.Context(now: now, calendar: calendar, locale: locale)
        let offsets = [-400, -40, -20, -9, -6, -3, -1, 0, 1, 2, 5, 9, 20, 40, 400].map { Double($0) * 86_400 + 3_600 }
        let items = offsets.map { F.file("f\($0).txt", modified: now.addingTimeInterval($0)) }
        let resolver = DatePeriodResolver(now: now, calendar: calendar)
        for item in items {
            let bucket = try #require(ItemGrouper(key: .dateModified, context: context).buckets(for: item).first)
            let relative = try #require(GroupBucket.RelativeDate.allCases.first { $0.bucketID == bucket.id })
            let date = try #require(item.dateModified)
            #expect(resolver.interval(for: .bucket(relative.periodBucket)).contains(date), "\(date) in \(relative)")
        }
    }

    @Test(arguments: [Int64(-5), 0, 1, 16_382, 16_383, 1_048_576, 1_048_577, 134_217_728, 134_217_729, 1_073_741_824,
                      1_073_741_825, 4_294_967_296, 4_294_967_297, Int64.max])
    func sizeRangesAreTheAQSSizeBuckets(bytes: Int64) {
        let range = GroupBucket.SizeRange(byteCount: bytes)
        let bucket = AQSKeywordTable.SizeBucket.bucket(for: max(0, bytes))
        #expect(range.sizeBucket == bucket)
        #expect(GroupBucket.SizeRange(bucket) == range)
        let aqs = bucket.byteRange
        #expect(range.byteRange.lowerBound == aqs.lower)
        #expect(range.byteRange.upperBound == (aqs.upper ?? Int64.max))
    }

    @Test func sizeLabelsAndWordsAreShared() {
        for range in GroupBucket.SizeRange.allCases {
            let bucket = range.sizeBucket
            #expect(range.aqsValues.english == bucket.englishValues)
            #expect(range.aqsValues.german == bucket.germanValues)
            #expect(GroupBucket.SizeRange(aqsValue: bucket.keywordValue(language: .german)) == range)
            for language in ["en", "de"] {
                LocalizationOverride.withLanguage(language) {
                    #expect(bucket.localizedTitle() == range.label(units: .binary))
                    #expect(bucket.localizedTitle(decimalUnits: true) == range.label(units: .decimal))
                    #expect(bucket.groupBucket(units: .decimal) == range.bucket(units: .decimal))
                }
            }
        }
    }

    @Test(arguments: [-1.0, 0, 59.9, 60, 299, 300, 1_799, 1_800, 3_599, 3_600, 100_000])
    func durationRangesAreTheAQSDurationBuckets(seconds: Double) {
        let range = GroupBucket.DurationRange(seconds: seconds)
        let bucket = AQSKeywordTable.DurationBucket.bucket(forSeconds: seconds)
        #expect(range.durationBucket == bucket)
        #expect(range.secondsRange.lowerBound == bucket.secondsRange.lower)
        #expect(range.secondsRange.upperBound == (bucket.secondsRange.upper ?? TimeInterval.greatestFiniteMagnitude))
        LocalizationOverride.withLanguage("de") { #expect(bucket.localizedTitle == range.label) }
    }

    @Test func durationWordsAreShared() {
        for range in GroupBucket.DurationRange.allCases {
            #expect(range.aqsValues.english == range.durationBucket.englishValues)
            #expect(range.aqsValues.german == range.durationBucket.germanValues)
            for word in range.aqsValues.english + range.aqsValues.german {
                #expect(GroupBucket.DurationRange(aqsValue: word) == range, "\(word)")
            }
        }
    }
}
