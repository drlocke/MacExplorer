import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerCore

struct ValueFormatterTests {
    private typealias F = CoreModelFixtures

    private func formatter(_ locale: Locale = F.enUS, dateFormat: DateFormatterStyle = .short, column: SizeFormatter.ColumnFormat = .adaptive) -> ValueFormatter {
        ValueFormatter(options: .init(sizeColumnFormat: column, dateFormat: dateFormat, locale: locale, timeZone: F.berlin))
    }

    @Test func typeTexts() {
        LocalizationOverride.withLanguage("en") {
            #expect(ValueFormatter.typeDescription(systemDescription: nil, fileExtension: "", isFolder: true, contentType: .folder) == "Folder")
            #expect(ValueFormatter.typeDescription(systemDescription: "x", fileExtension: "xyz", isFolder: false, contentType: UTType(filenameExtension: "xyz")) == "XYZ File")
            #expect(ValueFormatter.typeDescription(systemDescription: nil, fileExtension: "", isFolder: false, contentType: nil) == "File")
            #expect(ValueFormatter.typeDescription(systemDescription: "PDF document", fileExtension: "pdf", isFolder: false, contentType: .pdf) == "PDF document")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(ValueFormatter.typeDescription(systemDescription: nil, fileExtension: "", isFolder: true, contentType: .folder) == "Ordner")
            #expect(ValueFormatter.typeDescription(systemDescription: nil, fileExtension: "xyz", isFolder: false, contentType: nil) == "XYZ-Datei")
            #expect(ValueFormatter.typeDescription(systemDescription: nil, fileExtension: "", isFolder: false, contentType: nil) == "Datei")
        }
    }

    @Test func columnsFormatSizesDatesAndBlankFolders() {
        LocalizationOverride.withLanguage("en") {
            let file = F.file("a.txt", size: 1_573_376, modified: F.date(2026, 9, 25, 14, 3))
            #expect(formatter().string(for: file, key: .size) == "1.50 MB")
            #expect(formatter(column: .alwaysKB).string(for: file, key: .size) == "1,537 KB")
            #expect(formatter(column: .alwaysKB).string(for: file, key: .size, surface: .text) == "1.50 MB")
            #expect(formatter().string(for: F.folder("Folder"), key: .size).isEmpty)
            #expect(formatter().string(for: file, key: .dateModified) == "9/25/2026 2:03 PM")
            #expect(formatter(F.deDE).string(for: file, key: .dateModified) == "25.09.2026 14:03")
        }
    }

    @Test(arguments: [(205.0, "00:03:25"), (0, "00:00:00"), (59.9, "00:00:59"), (3_723, "01:02:03"), (443_045, "123:04:05")])
    func windowsDurations(seconds: Double, expected: String) {
        #expect(formatter().durationString(seconds) == expected)
        #expect(formatter().string(for: .duration(seconds), key: .duration) == expected)
    }

    @Test func macOSDurations() {
        let mac = formatter(dateFormat: .medium)
        #expect(mac.durationString(205) == "3:25")
        #expect(mac.durationString(3_723) == "1:02:03")
        #expect(formatter().positionalDurationString(192) == "3:12")
    }

    @Test func dimensionsAndPixels() {
        LocalizationOverride.withLanguage("en") {
            #expect(formatter().dimensionsString(width: 1920, height: 1080) == "1920 x 1080")
            #expect(formatter(dateFormat: .medium).dimensionsString(width: 1920, height: 1080) == "1920 × 1080")
            #expect(formatter().string(for: .integer(1920), key: .width) == "1920 pixels")
            #expect(formatter().pixelsString(1) == "1 pixel")
            #expect(formatter().string(for: .integer(1920), key: .frameWidth) == "1920")
            #expect(formatter().string(for: .number(72), key: .horizontalResolution) == "72 dpi")
            #expect(formatter().string(for: .integer(24), key: .bitDepth) == "24")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(formatter(F.deDE).string(for: .integer(1920), key: .width) == "1920 Pixel")
        }
    }

    @Test func mediaValues() {
        LocalizationOverride.withLanguage("en") {
            #expect(formatter().string(for: .number(320_000), key: .bitRate) == "320kbps")
            #expect(formatter().string(for: .number(44_100), key: .sampleRate) == "44.100 kHz")
            #expect(formatter().string(for: .number(29.97), key: .frameRate) == "29.97 frames/second")
            #expect(formatter().string(for: .integer(2), key: .channels) == "2 (stereo)")
            #expect(formatter().string(for: .integer(1), key: .channels) == "1 (mono)")
            #expect(formatter().string(for: .integer(6), key: .channels) == "6")
            #expect(formatter().string(for: .integer(16), key: .audioSampleSize) == "16 bit")
        }
        LocalizationOverride.withLanguage("de") {
            let german = formatter(F.deDE)
            #expect(german.string(for: .number(320_000), key: .bitRate) == "320 kBit/s")
            #expect(german.string(for: .number(44_100), key: .sampleRate) == "44,100 kHz")
            #expect(german.string(for: .number(29.97), key: .frameRate) == "29,97 Bilder/Sekunde")
            #expect(german.string(for: .integer(2), key: .channels) == "2 (Stereo)")
            #expect(german.string(for: .integer(16), key: .audioSampleSize) == "16 Bit")
        }
    }

    @Test func cameraValues() {
        LocalizationOverride.withLanguage("en") {
            let english = formatter()
            #expect(english.string(for: .number(2.8), key: .fStop) == "f/2.8")
            #expect(english.string(for: .number(1.25), key: .fStop) == "f/1.25")
            #expect(english.string(for: .number(4), key: .fStop) == "f/4.0")
            #expect(english.string(for: .number(0.004), key: .exposureTime) == "1/250 sec.")
            #expect(english.string(for: .number(2), key: .exposureTime) == "2 sec.")
            #expect(english.string(for: .integer(200), key: .isoSpeed) == "ISO-200")
            #expect(english.string(for: .number(0.7), key: .exposureBias) == "+0.7 step")
            #expect(english.string(for: .number(0), key: .exposureBias) == "0 step")
            #expect(english.string(for: .number(-1.3), key: .exposureBias) == "-1.3 step")
            #expect(english.string(for: .number(50), key: .focalLength) == "50 mm")
            #expect(english.string(for: .number(2.5), key: .subjectDistance) == "2.5 m")
            #expect(english.string(for: .number(1.69), key: .maxAperture) == "1.69")
        }
        LocalizationOverride.withLanguage("de") {
            let german = formatter(F.deDE)
            #expect(german.string(for: .number(2.8), key: .fStop) == "f/2,8")
            #expect(german.string(for: .number(0.004), key: .exposureTime) == "1/250 Sek.")
            #expect(german.string(for: .number(0.7), key: .exposureBias) == "+0,7 Schritt")
            #expect(german.string(for: .number(2.5), key: .altitude) == "2,5 m")
        }
    }

    @Test func coordinates() {
        LocalizationOverride.withLanguage("en") {
            let latitude = 48 + 8.0 / 60 + 12.35 / 3600
            #expect(formatter().string(for: .number(latitude), key: .latitude) == "48; 8; 12.35 N")
            #expect(formatter().string(for: .number(-latitude), key: .latitude) == "48; 8; 12.35 S")
            #expect(formatter(dateFormat: .medium).string(for: .number(latitude), key: .latitude) == "48° 8′ 12.35″ N")
            #expect(formatter().string(for: .number(11.5), key: .longitude) == "11; 30; 0.00 E")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(formatter(F.deDE).string(for: .number(11.5), key: .longitude) == "11; 30; 0,00 O")
            #expect(formatter(F.deDE).string(for: .number(-11.5), key: .longitude) == "11; 30; 0,00 W")
        }
    }

    @Test func ratingsBooleansListsAndCounts() {
        LocalizationOverride.withLanguage("en") {
            let english = formatter()
            #expect(english.string(for: .rating(3), key: .rating) == "3 stars")
            #expect(english.string(for: .rating(1), key: .rating) == "1 star")
            #expect(english.string(for: .rating(0), key: .rating) == "Unrated")
            #expect(english.string(for: .bool(true), key: .passwordProtected) == "Yes")
            #expect(english.string(for: .strings(["Anna", "Ben"]), key: .authors) == "Anna; Ben")
            #expect(english.string(for: .integer(1_234), key: .pages) == "1,234")
            #expect(english.string(for: .integer(2026), key: .year) == "2026")
            #expect(english.string(for: .number(0.58), key: .percentFull) == "58%")
            #expect(english.string(for: .integer(1), key: .hardLinkCount).isEmpty)
            #expect(english.string(for: .integer(3), key: .hardLinkCount) == "3")
            #expect(english.string(for: .none, key: .title).isEmpty)
        }
        LocalizationOverride.withLanguage("de") {
            let german = formatter(F.deDE)
            #expect(german.string(for: .rating(3), key: .rating) == "3 Sterne")
            #expect(german.string(for: .rating(0), key: .rating) == "Nicht bewertet")
            #expect(german.string(for: .bool(false), key: .passwordProtected) == "Nein")
            #expect(german.string(for: .integer(1_234), key: .pages) == "1.234")
            #expect(german.string(for: .number(0.58), key: .percentFull) == (0.58).formatted(.percent.precision(.fractionLength(0)).locale(F.deDE)))
        }
    }

    @Test func tagsWithAndWithoutColorDots() {
        let tags = [FinderTag(name: "Work", color: .red), FinderTag(name: "Home", color: .green), FinderTag(name: "Plain")]
        #expect(formatter().tagsString(tags) == "Work; Home; Plain")
        #expect(formatter().tagsString(tags, includesColorDots: true) == "● ● Work; Home; Plain")
        let many = (1...4).map { FinderTag(name: "T\($0)", color: .blue) }
        #expect(formatter().tagsString(many, includesColorDots: true).hasPrefix("● ● ● T1"))
    }

    @Test func enumerationsAndAvailabilityTexts() {
        LocalizationOverride.withLanguage("en") {
            #expect(formatter().string(for: F.file("a", cloud: .pinned), key: .availabilityStatus) == "Always available on this device")
            #expect(formatter().string(for: F.file("a", cloud: .downloading(progress: 0.45)), key: .availabilityStatus) == "Sync pending (45%)")
            #expect(formatter().string(for: F.file("a", cloud: .waitingToUpload), key: .availabilityStatus) == "Sync pending",
                    "waiting to upload has no percentage")
            #expect(formatter().string(for: .string("rotate90"), key: .orientation) == "Rotate 90°")
            #expect(formatter().string(for: .strings(["movie", "video"]), key: .kind) == "Movie; Video")
        }
        LocalizationOverride.withLanguage("de") {
            let german = formatter(F.deDE)
            #expect(german.string(for: F.file("a", cloud: .cloudOnly), key: .availabilityStatus) == "Verfügbar, wenn online")
            #expect(german.string(for: F.file("a", cloud: .uploading(progress: 0.45)), key: .availabilityStatus)
                == "Synchronisierung ausstehend (\((0.45).formatted(.percent.precision(.fractionLength(0)).locale(F.deDE))))")
        }
    }

    @Test func pathsAndAttributes() {
        let context = PropertyValueContext(homeDirectory: F.home)
        let item = F.file("x.txt", extra: [.originalLocation: .string("/Users/alex/Documents/Old")])
        #expect(formatter().string(for: item, key: .originalLocation, context: context) == "~/Documents/Old")
        let locked = F.file("l.txt", flags: [.locked, .hidden, .quarantined, .hasExtendedAttributes])
        #expect(formatter().string(for: locked, key: .attributes) == "LHQX")
    }

    @Test func unavailableText() {
        LocalizationOverride.withLanguage("de") { #expect(ValueFormatter.unavailableText == "—") }
    }
}
