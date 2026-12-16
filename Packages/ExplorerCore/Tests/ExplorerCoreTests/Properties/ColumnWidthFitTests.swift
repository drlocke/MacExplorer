import AppKit
import Foundation
import Testing
@testable import ExplorerCore

/// The default column widths fit the formatted values at the default Details font (VIEW-027,
/// D-22, PropertyCatalog+Widths): 13 pt system font with monospaced digits, plus the value
/// cell's 12 pt of padding (4 pt on each side and the text field's 2 pt insets).
@MainActor
struct ColumnWidthFitTests {
    static let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
    static let cellPadding: CGFloat = 12
    static let locales = [Locale(identifier: "en_US"), Locale(identifier: "de_DE")]

    static func width(of text: String) -> CGFloat {
        NSAttributedString(string: text, attributes: [.font: font]).size().width + cellPadding
    }

    static func width(of key: PropertyKey) throws -> CGFloat {
        CGFloat(try #require(PropertyCatalog.descriptor(for: key)).defaultWidth)
    }

    /// Dates of 2026 with one- and two-digit months, days and hours.
    static var sampleDates: [Date] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        var dates: [Date] = []
        for month in 1...12 {
            for day in [9, 28] {
                for hour in [0, 9, 10, 11, 12, 21, 22, 23] {
                    if let date = calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: 58)) {
                        dates.append(date)
                    }
                }
            }
        }
        return dates
    }

    @Test func dateColumnsFitTheWindowsDateInEnglishAndGerman() throws {
        let dates = Self.sampleDates
        let timeZone = TimeZone(identifier: "UTC") ?? .gmt
        var widest: (CGFloat, String) = (0, "")
        for locale in Self.locales {
            for date in dates {
                let text = DateFormatterStyle.short.string(from: date, locale: locale, timeZone: timeZone)
                let relative = DateFormatterStyle.relative.string(from: date, locale: locale, timeZone: timeZone, now: date.addingTimeInterval(86_400))
                for sample in [text, relative] where Self.width(of: sample) > widest.0 { widest = (Self.width(of: sample), sample) }
            }
        }
        #expect(widest.1.contains("2026") || widest.1.contains(":"))
        let dateKeys = PropertyCatalog.all.filter { $0.valueType == .date }.map(\.key)
        #expect(dateKeys.count == 18)
        for key in dateKeys {
            #expect(widest.0 <= (try Self.width(of: key)), "\(key): “\(widest.1)” needs \(widest.0) pt")
        }
        // The appendix width (130 pt) truncates the English date, which the catalog corrects.
        #expect(widest.0 > CGFloat(try #require(PropertyCatalog.appendixWidth(of: .dateModified))))
    }

    @Test func sizeColumnsFitTheirValuesAndTheEnglishPendingText() throws {
        var samples: [String] = []
        let counts: [Int64] = [0, 1, 999, 1_000, 1_023, 1_024, 1_535, 19_465, 1_048_575, 1_023 * 1_024, 999_999, 1_023 * 1_048_576,
                               1_023 * 1_073_741_824, 999 * 1_000_000_000, 1_023 * 1_099_511_627_776]
        for locale in Self.locales {
            for units in SizeFormatter.Units.allCases {
                let formatter = SizeFormatter(units: units, locale: locale)
                for count in counts {
                    samples.append(formatter.columnString(fromByteCount: count, format: .adaptive))
                }
                samples.append(formatter.columnString(fromByteCount: 1_048_575, format: .alwaysKB))
            }
        }
        samples.append(LocalizationOverride.withLanguage("en") { SizeFormatter.calculatingText })
        let sizeKeys = PropertyCatalog.all.filter { $0.valueType == .size }.map(\.key)
        #expect(sizeKeys.count == 6)
        for key in sizeKeys {
            for sample in samples {
                #expect(Self.width(of: sample) <= (try Self.width(of: key)), "\(key): “\(sample)”")
            }
        }
    }

    @Test func typeColumnFitsTheFixedTypesAndEverydayKinds() throws {
        let width = try Self.width(of: .type)
        let resolver = TypeDescriptionResolver(notificationCenter: NotificationCenter())
        for language in ["en", "de"] {
            let texts = LocalizationOverride.withLanguage(language) {
                [
                    resolver.typeDescription(kind: .folder, name: "Folder", contentType: .folder),
                    resolver.typeDescription(kind: .file, name: "noext", contentType: nil),
                    resolver.typeDescription(kind: .file, name: "a.qqq9", contentType: nil),
                    resolver.typeDescription(kind: .symlink, name: "link", contentType: nil),
                    resolver.typeDescription(kind: .alias, name: "alias", contentType: nil),
                    resolver.typeDescription(kind: .volume, name: "Data", contentType: nil),
                    resolver.typeDescription(kind: .file, name: "a.webloc", contentType: nil),
                    resolver.typeDescription(kind: .file, name: "a.lnk", contentType: nil),
                ]
            }
            for text in texts { #expect(Self.width(of: text) <= width, "“\(text)”") }
        }
        // Finder kinds of everyday documents in the process language ("Plain Text Document",
        // „Reines Textdokument“).
        for fileExtension in ["txt", "rtf", "png", "jpg", "pdf", "html", "mp3", "mov", "app", "swift", "pages", "numbers", "key"] {
            if let kind = TypeDescriptionResolver.launchServicesKind(forExtension: fileExtension) {
                #expect(Self.width(of: kind) <= width, "\(fileExtension): “\(kind)”")
            }
        }
    }

    @Test func enumerationColumnsFitEveryLabelInEnglishAndGerman() throws {
        // The cloud status column shows icons; the This Mac group key has no column.
        let iconOrGroupKeys: Set<PropertyKey> = [.cloudStatus, .thisMacGroup]
        for descriptor in PropertyCatalog.all where !iconOrGroupKeys.contains(descriptor.key) {
            guard let enumeration = descriptor.enumeration else { continue }
            for language in ["en", "de"] {
                let labels = LocalizationOverride.withLanguage(language) { enumeration.values.map(\.label) }
                for label in labels {
                    #expect(Self.width(of: label) <= CGFloat(descriptor.defaultWidth), "\(descriptor.key) (\(language)): “\(label)”")
                }
            }
        }
    }

    @Test func measuredWidthsNeverShrinkTheAppendixWidths() throws {
        for (key, width) in PropertyCatalog.measuredDefaultWidths {
            let appendix = try #require(PropertyCatalog.appendixWidth(of: key))
            #expect(width > appendix, "\(key)")
            #expect(width.truncatingRemainder(dividingBy: 10) == 0, "\(key)")
        }
    }
}
