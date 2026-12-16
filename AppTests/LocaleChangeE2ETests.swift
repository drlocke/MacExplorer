import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// MAC-G087: a change of the region settings (locale, time zone, clock, a new day) re-renders
    /// every tab's dates and sizes: each open tab arranges its items again and the views redraw
    /// from the new snapshot, with formatters on the autoupdating locale.
    @Suite(.timeLimit(.minutes(2))) struct LocaleChangeE2ETests {
        @Test(arguments: DateFormatterStyle.invalidatingNotifications)
        func aRegionChangeReRendersEveryTab(_ notification: Notification.Name) async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.file("Documents/report.txt")
            try fixture.file("Music/song.m4a")
            let first = try await fixture.openWindow(at: fixture.home.appending(component: "Documents", directoryHint: .isDirectory))
            let second = try await fixture.openWindow(at: fixture.home.appending(component: "Music", directoryHint: .isDirectory))
            let tabs = try [#require(first.activeTab), #require(second.activeTab)]
            for tab in tabs { tab.updateView { $0.layout = .details } }
            await settle(200)
            let before = tabs.map(\.contents.snapshot.generation)
            NotificationCenter.default.post(name: notification, object: nil)
            try await eventuallyOnMain(timeout: .seconds(5), "every tab arranges its items again") {
                zip(tabs, before).allSatisfy { tab, generation in tab.contents.snapshot.generation > generation }
            }
            #expect(tabs.allSatisfy { !$0.contents.snapshot.items.isEmpty }, "the items stay")
        }

        /// The visible strings follow the locale they are formatted with (the autoupdating
        /// locale in the app): the same date and size read differently in German and English.
        @Test func datesAndSizesFollowTheLocale() {
            let date = Date(timeIntervalSinceReferenceDate: 812_000_000)
            let utc = TimeZone(identifier: "UTC") ?? .current
            let german = DateFormatterStyle.short.string(from: date, locale: Locale(identifier: "de_DE"), timeZone: utc)
            let american = DateFormatterStyle.short.string(from: date, locale: Locale(identifier: "en_US"), timeZone: utc)
            #expect(german != american)
            #expect(german.contains("."), "German dates use dots: \(german)")
            #expect(american.contains("/"), "US dates use slashes: \(american)")
            let germanSize = SizeFormatter(units: .binary, locale: Locale(identifier: "de_DE")).string(fromByteCount: 1_234_567)
            let americanSize = SizeFormatter(units: .binary, locale: Locale(identifier: "en_US")).string(fromByteCount: 1_234_567)
            #expect(germanSize != americanSize, "\(germanSize) / \(americanSize)")
        }
    }
}
