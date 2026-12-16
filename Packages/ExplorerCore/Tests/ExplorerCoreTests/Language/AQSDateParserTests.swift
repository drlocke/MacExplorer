import Foundation
import Testing
@testable import ExplorerCore

@Suite("AQS date parser")
struct AQSDateParserTests {
    typealias F = LanguageFixtures

    static let berlin = F.germanCalendar
    static let now = F.date(2026, 9, 23, 10, calendar: berlin)
    static let german = AQSDateParser(locale: Locale(identifier: "de_DE"), calendar: berlin, now: now)
    static let english = AQSDateParser(locale: Locale(identifier: "en_US"), calendar: berlin, now: now)

    func day(_ year: Int, _ month: Int, _ day: Int) -> DateInterval {
        DateInterval(start: F.date(year, month, day, calendar: Self.berlin), end: F.date(year, month, day + 1, calendar: Self.berlin))
    }

    @Test func localeShortFormats() {
        #expect(Self.german.parse("26.01.2010") == day(2010, 1, 26))
        #expect(Self.english.parse("1/26/2010") == day(2010, 1, 26))
        #expect(Self.german.parse("26.1.2010") == day(2010, 1, 26))
        #expect(Self.english.parse("01/26/2010") == day(2010, 1, 26))
        #expect(Self.english.parse("1-26-2010") == day(2010, 1, 26))
        #expect(Self.german.parse("26/01/2010") == day(2010, 1, 26))
        #expect(Self.german.parse("26.01.2010.") == day(2010, 1, 26))
    }

    @Test func invalidDates() {
        #expect(Self.english.parse("2/30/2024") == nil)
        #expect(Self.german.parse("32.01.2024") == nil)
        #expect(Self.english.parse("13/01/2024") == nil)
        #expect(Self.english.parse("report") == nil)
        #expect(Self.english.parse("") == nil)
        #expect(Self.english.parse("1/1") == nil)
        #expect(Self.english.parse("10/15/2002 25:00") == nil)
        #expect(Self.english.parse("10/15/2002 19:61") == nil)
        #expect(Self.english.parse("2024-13") == nil)
    }

    @Test func leapDays() {
        #expect(Self.english.parse("2/29/2024") == day(2024, 2, 29))
        #expect(Self.english.parse("2/29/2023") == nil)
    }

    @Test func times() {
        let minute = Self.english.parse("10/15/2002 19:00")
        #expect(minute?.start == F.date(2002, 10, 15, 19, 0, calendar: Self.berlin))
        #expect(minute?.duration == 60)
        #expect(Self.english.parse("10/15/2002 7:00 PM") == minute)
        #expect(Self.english.parse("10/15/2002 7:00 pm") == minute)
        #expect(Self.english.parse("10/15/2002, 7:00 PM") == minute)
        #expect(Self.english.parse("10/15/2002 7 PM") == minute)
        #expect(Self.english.parse("10/15/2002 12:30 AM")?.start == F.date(2002, 10, 15, 0, 30, calendar: Self.berlin))
        #expect(Self.german.parse("15.10.2002 19:00") == minute)
        #expect(Self.german.parse("15.10.2002 19:00 Uhr") == minute)
        let second = Self.english.parse("10/15/2002 19:00:30")
        #expect(second?.start == F.date(2002, 10, 15, 19, 0, 30, calendar: Self.berlin))
        #expect(second?.duration == 1)
    }

    @Test func iso8601() {
        #expect(Self.english.parse("2010-01-26") == day(2010, 1, 26))
        let utc = Self.english.parse("2010-01-26T10:00:00Z")
        #expect(utc?.start == Date(timeIntervalSince1970: 1_264_500_000))
        #expect(utc?.duration == 1)
        let minute = Self.english.parse("2010-01-26T10:00Z")
        #expect(minute?.duration == 60)
        let offset = Self.english.parse("2010-01-26T12:00:00+02:00")
        #expect(offset?.start == utc?.start)
        let compactOffset = Self.english.parse("2010-01-26T12:00:00+0200")
        #expect(compactOffset?.start == utc?.start)
        let local = Self.english.parse("2010-01-26T10:00")
        #expect(local?.start == F.date(2010, 1, 26, 10, calendar: Self.berlin))
        let fraction = Self.english.parse("2010-01-26T10:00:00.250Z")
        #expect(fraction?.start == utc?.start)
    }

    @Test func yearAndMonthPrecision() {
        let year = Self.english.parse("2023")
        #expect(year == DateInterval(start: F.date(2023, 1, 1, calendar: Self.berlin), end: F.date(2024, 1, 1, calendar: Self.berlin)))
        let month = Self.english.parse("2023-05")
        #expect(month == DateInterval(start: F.date(2023, 5, 1, calendar: Self.berlin), end: F.date(2023, 6, 1, calendar: Self.berlin)))
    }

    @Test func twoDigitYearsUseA50YearWindow() {
        #expect(Self.english.parse("1/1/24") == day(2024, 1, 1))
        #expect(Self.english.parse("1/1/76") == day(2076, 1, 1) || Self.english.parse("1/1/76") == day(1976, 1, 1))
        #expect(Self.english.parse("1/1/77") == day(1977, 1, 1))
        #expect(Self.english.parse("1/1/75") == day(2075, 1, 1))
        #expect(Self.german.parse("01.01.99") == day(1999, 1, 1))
        #expect(Self.german.parse("01.01.00") == day(2000, 1, 1))
    }

    @Test func monthNames() {
        #expect(Self.english.parse("Jan 26, 2010") == day(2010, 1, 26))
        #expect(Self.english.parse("January 26, 2010") == day(2010, 1, 26))
        #expect(Self.english.parse("26 January 2010") == day(2010, 1, 26))
        #expect(Self.german.parse("26. Januar 2010") == day(2010, 1, 26))
        #expect(Self.german.parse("26. Jan. 2010") == day(2010, 1, 26))
        #expect(Self.german.parse("26. January 2010") == day(2010, 1, 26))
        #expect(Self.german.parse("3. März 2024") == day(2024, 3, 3))
        let month = Self.english.parse("January 2010")
        #expect(month == DateInterval(start: F.date(2010, 1, 1, calendar: Self.berlin), end: F.date(2010, 2, 1, calendar: Self.berlin)))
        #expect(Self.english.parse("Foo 26, 2010") == nil)
    }

    @Test func directionalMarksAreRemoved() {
        #expect(Self.english.parse("\u{200E}1/26/2010\u{200E}") == day(2010, 1, 26))
        #expect(Self.german.parse("\u{200F}26.01.2010") == day(2010, 1, 26))
    }

    @Test func americanTimeZone() {
        let calendar = F.americanCalendar
        let parser = AQSDateParser(locale: Locale(identifier: "en_US"), calendar: calendar, now: Self.now)
        #expect(parser.parse("1/26/2010")?.start == F.date(2010, 1, 26, calendar: calendar))
        #expect(abs((parser.parse("3/8/2026")?.duration ?? 0) - 23 * 3600) < 0.001)
    }
}
