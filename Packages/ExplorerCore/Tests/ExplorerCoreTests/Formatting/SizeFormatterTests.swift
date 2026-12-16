import Foundation
import Testing
@testable import ExplorerCore

struct SizeFormatterTests {
    private typealias F = CoreModelFixtures

    private static let table: [(Int64, String, String, String, String)] = [
        // bytes, always KB en, always KB de, adaptive en, adaptive de (Appendix C §C.4.2)
        (0, "0 KB", "0 KB", "0 bytes", "0 Bytes"),
        (15, "1 KB", "1 KB", "15 bytes", "15 Bytes"),
        (1_025, "2 KB", "2 KB", "1.00 KB", "1,00 KB"),
        (1_340, "2 KB", "2 KB", "1.30 KB", "1,30 KB"),
        (19_465, "20 KB", "20 KB", "19.0 KB", "19,0 KB"),
        (1_048_575, "1,024 KB", "1.024 KB", "1,023 KB", "1.023 KB"),
        (1_573_376, "1,537 KB", "1.537 KB", "1.50 MB", "1,50 MB"),
        (2_147_483_647, "2,097,152 KB", "2.097.152 KB", "1.99 GB", "1,99 GB"),
    ]

    @Test(arguments: table)
    func appendixTable(bytes: Int64, kbEnglish: String, kbGerman: String, adaptiveEnglish: String, adaptiveGerman: String) {
        LocalizationOverride.withLanguage("en") {
            let english = SizeFormatter(locale: F.enUS)
            #expect(english.columnString(fromByteCount: bytes, format: .alwaysKB) == kbEnglish)
            #expect(english.string(fromByteCount: bytes) == adaptiveEnglish)
            #expect(english.columnString(fromByteCount: bytes, format: .adaptive) == adaptiveEnglish)
        }
        LocalizationOverride.withLanguage("de") {
            let german = SizeFormatter(locale: F.deDE)
            #expect(german.columnString(fromByteCount: bytes, format: .alwaysKB) == kbGerman)
            #expect(german.string(fromByteCount: bytes) == adaptiveGerman)
        }
    }

    @Test(arguments: [
        (Int64(23_506), "22.9 KB"), (2_400_016, "2.28 MB"), (2_400_000_000, "2.23 GB"), (1_024, "1.00 KB"),
        (1_023, "1,023 bytes"), (1, "1 byte"), (1_099_511_627_776, "1.00 TB"), (Int64.max, "7.99 EB"),
    ])
    func strFormatByteSizeTruncates(bytes: Int64, expected: String) {
        LocalizationOverride.withLanguage("en") {
            #expect(SizeFormatter(locale: F.enUS).string(fromByteCount: bytes) == expected)
        }
    }

    @Test func numbersFollowTheRegionNotTheLanguage() {
        LocalizationOverride.withLanguage("en") {
            #expect(SizeFormatter(locale: Locale(identifier: "en_DE")).string(fromByteCount: 1_573_376) == "1,50 MB")
            #expect(SizeFormatter(locale: F.enUS).string(fromByteCount: 1_573_376) == "1.50 MB")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(SizeFormatter(locale: Locale(identifier: "de_US")).string(fromByteCount: 1_573_376) == "1.50 MB")
        }
    }

    @Test(arguments: [Int64(0), 1, 999, 1_000, 19_465, 1_573_376, 2_147_483_647, 5_000_000_000_000])
    func decimalUnitsMatchByteCountFormatStyle(bytes: Int64) {
        for locale in [F.enUS, F.deDE] {
            let formatter = SizeFormatter(units: .decimal, locale: locale)
            let expected = bytes.formatted(ByteCountFormatStyle(style: .file, allowedUnits: .all, spellsOutZero: true, includesActualByteCount: false, locale: locale))
            #expect(formatter.string(fromByteCount: bytes) == expected)
            #expect(formatter.columnString(fromByteCount: bytes, format: .adaptive) == expected)
        }
    }

    @Test func decimalAlwaysKBUsesTheFormattersKilobyteSymbol() {
        let formatter = SizeFormatter(units: .decimal, locale: F.enUS)
        #expect(formatter.columnString(fromByteCount: 15, format: .alwaysKB) == (1_000 as Int64).formatted(.byteCount(style: .file, allowedUnits: .kb, spellsOutZero: false).locale(F.enUS)))
        #expect(formatter.columnString(fromByteCount: 19_465, format: .alwaysKB).hasPrefix("20"))
        #expect(formatter.columnString(fromByteCount: 0, format: .alwaysKB).hasPrefix("0"))
    }

    @Test func propertiesShowTheAdaptiveValueAndTheExactBytes() {
        LocalizationOverride.withLanguage("en") {
            let english = SizeFormatter(locale: F.enUS)
            #expect(english.detailedString(fromByteCount: 1_573_376) == "1.50 MB (1,573,376 bytes)")
            #expect(english.byteCountString(1) == "1 byte")
            #expect(english.byteCountString(0) == "0 bytes")
            #expect(english.detailedString(fromByteCount: 1) == "1 byte (1 byte)")
        }
        LocalizationOverride.withLanguage("de") {
            let german = SizeFormatter(locale: F.deDE)
            #expect(german.detailedString(fromByteCount: 1_573_376) == "1,50 MB (1.573.376 Bytes)")
            #expect(german.byteCountString(1) == "1 Byte")
        }
    }

    @Test func capacityTexts() {
        LocalizationOverride.withLanguage("en") {
            let formatter = SizeFormatter(locale: F.enUS)
            let gib: Int64 = 1_073_741_824
            #expect(formatter.capacityString(free: 123 * gib, total: 465 * gib) == "123 GB free of 465 GB")
            #expect(formatter.freeString(123 * gib) == "123 GB free")
        }
        LocalizationOverride.withLanguage("de") {
            let gib: Int64 = 1_073_741_824
            #expect(SizeFormatter(locale: F.deDE).capacityString(free: 123 * gib, total: 465 * gib) == "123 GB frei von 465 GB")
        }
    }

    @Test func spokenSizesRepeatTheVisibleDigits() {
        LocalizationOverride.withLanguage("en") {
            let formatter = SizeFormatter(locale: F.enUS)
            #expect(formatter.spokenString(fromByteCount: 1_573_376) == "1.50 megabytes")
            #expect(formatter.spokenString(fromByteCount: 532) == "532 bytes")
            #expect(formatter.spokenString(fromByteCount: 1) == "1 byte")
            #expect(formatter.spokenString(fromByteCount: 2_202_010) == "2.10 megabytes")
            #expect(formatter.spokenString(fromByteCount: 1_024) == "1.00 kilobytes")
        }
        LocalizationOverride.withLanguage("de") {
            let formatter = SizeFormatter(locale: F.deDE)
            #expect(formatter.spokenString(fromByteCount: 1_573_376) == "1,50 Megabyte")
            #expect(formatter.spokenString(fromByteCount: 532) == "532 Bytes")
        }
    }

    @Test func spokenDecimalSizesUseTheFormattersDigits() {
        LocalizationOverride.withLanguage("en") {
            let formatter = SizeFormatter(units: .decimal, locale: F.enUS)
            let visible = formatter.string(fromByteCount: 1_573_376)
            let number = formatter.components(fromByteCount: 1_573_376).number
            #expect(visible.hasPrefix(number))
            #expect(formatter.spokenString(fromByteCount: 1_573_376) == "\(number) megabytes")
            #expect(formatter.spokenString(fromByteCount: 1_000_000) == "1 megabyte")
        }
    }

    @Test func calculatingText() {
        LocalizationOverride.withLanguage("en") { #expect(SizeFormatter.calculatingText == "Calculating…") }
        LocalizationOverride.withLanguage("de") { #expect(SizeFormatter.calculatingText == "Wird berechnet\u{00A0}…") }
    }

    @Test func negativeCountsFormatAsZero() {
        LocalizationOverride.withLanguage("en") {
            #expect(SizeFormatter(locale: F.enUS).string(fromByteCount: -5) == "0 bytes")
        }
    }
}
