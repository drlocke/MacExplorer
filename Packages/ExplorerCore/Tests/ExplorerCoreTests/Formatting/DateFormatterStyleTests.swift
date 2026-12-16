import Foundation
import Testing
@testable import ExplorerCore

struct DateFormatterStyleTests {
    private typealias F = CoreModelFixtures
    private let instant = CoreModelFixtures.date(2026, 9, 25, 14, 3)

    @Test func windowsStyleUsesTheShortDateWithAFourDigitYear() {
        #expect(DateFormatterStyle.short.string(from: instant, locale: F.enUS, timeZone: F.berlin) == "9/25/2026 2:03 PM")
        #expect(DateFormatterStyle.short.string(from: instant, locale: F.deDE, timeZone: F.berlin) == "25.09.2026 14:03")
    }

    @Test func windowsPatternsComeFromTheLocale() {
        #expect(DateFormatterStyle.windowsPattern(locale: F.enUS) == "M/d/yyyy h:mm a")
        #expect(DateFormatterStyle.windowsPattern(locale: F.deDE) == "dd.MM.yyyy HH:mm")
        #expect(!DateFormatterStyle.windowsPattern(locale: F.enGB).contains(","))
    }

    @Test(arguments: [("M/d/yy", "M/d/yyyy"), ("dd.MM.yy", "dd.MM.yyyy"), ("y-MM-dd", "y-MM-dd"), ("yyyy/MM/dd", "yyyy/MM/dd"),
                      ("d 'yy' MM yy", "d 'yy' MM yyyy"), ("yyy", "yyy")])
    func yearWidening(pattern: String, expected: String) {
        #expect(DateFormatterStyle.widenYear(pattern) == expected)
    }

    @Test func relativeDatesReplaceTheDayForTodayYesterdayAndTomorrow() {
        let now = F.date(2026, 9, 25, 18)
        let relative = DateFormatterStyle.relative
        #expect(relative.string(from: instant, locale: F.enUS, timeZone: F.berlin, now: now) == "Today 2:03 PM")
        #expect(relative.string(from: instant, locale: F.deDE, timeZone: F.berlin, now: now) == "Heute 14:03")
        #expect(relative.string(from: F.date(2026, 9, 24, 14, 3), locale: F.deDE, timeZone: F.berlin, now: now) == "Gestern 14:03")
        #expect(relative.string(from: F.date(2026, 9, 26, 14, 3), locale: F.enUS, timeZone: F.berlin, now: now) == "Tomorrow 2:03 PM")
        #expect(relative.string(from: F.date(2026, 9, 23, 14, 3), locale: F.deDE, timeZone: F.berlin, now: now) == "Vorgestern 14:03")
        #expect(relative.string(from: F.date(2026, 9, 18, 14, 3), locale: F.deDE, timeZone: F.berlin, now: now) == "18.09.2026 14:03")
        #expect(relative.string(from: F.date(2026, 9, 23, 14, 3), locale: F.enUS, timeZone: F.berlin, now: now) == "9/23/2026 2:03 PM")
    }

    @Test func midnightTurnsTodayIntoYesterday() {
        let relative = DateFormatterStyle.relative
        let beforeMidnight = relative.string(from: instant, locale: F.enUS, timeZone: F.berlin, now: F.date(2026, 9, 25, 23, 59))
        let afterMidnight = relative.string(from: instant, locale: F.enUS, timeZone: F.berlin, now: F.date(2026, 9, 26, 0, 1))
        #expect(beforeMidnight == "Today 2:03 PM")
        #expect(afterMidnight == "Yesterday 2:03 PM")
    }

    @Test func mediumIsTheMacOSStyle() {
        for locale in [F.enUS, F.deDE] {
            var style = Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale)
            style.timeZone = F.berlin
            #expect(DateFormatterStyle.medium.string(from: instant, locale: locale, timeZone: F.berlin) == instant.formatted(style))
        }
        #expect(!DateFormatterStyle.medium.usesWindowsValueForms)
        #expect(DateFormatterStyle.short.usesWindowsValueForms)
    }

    @Test func propertiesShowTheCompleteDateWithSeconds() {
        var style = Date.FormatStyle(date: .complete, time: .standard, locale: F.deDE)
        style.timeZone = F.berlin
        #expect(DateFormatterStyle.propertiesString(from: instant, locale: F.deDE, timeZone: F.berlin) == instant.formatted(style))
    }

    @Test func spokenDates() {
        LocalizationOverride.withLanguage("en") {
            #expect(DateFormatterStyle.short.spokenString(from: instant, locale: F.enGB, timeZone: F.berlin) == "25 September 2026 at 14:03")
            let now = F.date(2026, 9, 26, 9)
            #expect(DateFormatterStyle.relative.spokenString(from: instant, locale: F.enGB, timeZone: F.berlin, now: now) == "yesterday at 14:03")
            #expect(!DateFormatterStyle.short.isSpokenRelative(instant, locale: F.enGB, timeZone: F.berlin, now: now))
        }
        LocalizationOverride.withLanguage("de") {
            #expect(DateFormatterStyle.medium.spokenString(from: instant, locale: F.deDE, timeZone: F.berlin) == "25. September 2026 um 14:03")
            let now = F.date(2026, 9, 26, 9)
            #expect(DateFormatterStyle.relative.spokenString(from: instant, locale: F.deDE, timeZone: F.berlin, now: now) == "gestern um 14:03")
        }
    }

    @Test func rawValuesMatchTheSettingsKey() {
        #expect(DateFormatterStyle.allCases.map(\.rawValue) == ["short", "relative", "medium"])
        #expect(DateFormatterStyle.invalidatingNotifications.contains(.NSCalendarDayChanged))
        #expect(DateFormatterStyle.invalidatingNotifications.contains(NSLocale.currentLocaleDidChangeNotification))
    }
}
