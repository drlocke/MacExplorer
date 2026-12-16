import ExplorerCore
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerSearch

/// The environment of the AQS golden suite (SRCH-040): the parsers of ExplorerCore's golden AST
/// suite (Wednesday 2026-09-23 10:00 Europe/Berlin, Monday-first calendar), the Spotlight
/// compiler with the Appendix B defaults, and a fixture tree of in-memory items whose
/// properties every golden query is evaluated against.
enum AQSGolden {
    /// The UI language of a golden case.
    enum Language: String, Sendable {
        case english, german
    }

    /// One golden case: the query, its AST (the same golden form as ExplorerCore's
    /// AQSParserTests), the compiled Spotlight string (`nil` = the query can match nothing, so
    /// Spotlight is not asked), whether that string is exact (no evaluator post-filter), and
    /// the fixture items the evaluator returns.
    struct Case: Sendable, CustomTestStringConvertible {
        var language: Language
        var query: String
        var ast: String
        var spotlight: String?
        var isExact: Bool
        var matches: Matches

        init(_ language: Language, _ query: String, ast: String, spotlight: String?, exact: Bool, matches: Matches) {
            self.language = language
            self.query = query
            self.ast = ast
            self.spotlight = spotlight
            isExact = exact
            self.matches = matches
        }

        var testDescription: String { "\(language == .english ? "en" : "de") \(query)" }
    }

    /// The fixture items a query returns: a short list, or every item except a short list.
    enum Matches: Sendable, Equatable {
        case only([String])
        case allExcept([String])

        /// The relative paths in tree order.
        var paths: [String] {
            switch self {
            case .only(let paths): paths
            case .allExcept(let excluded): AQSGolden.tree.map(AQSGolden.relativePath).filter { !excluded.contains($0) }
            }
        }
    }

    // MARK: Parsing and compilation

    static var berlinCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "de_DE")
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin") ?? .gmt
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }

    /// A date in Berlin time.
    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        berlinCalendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)) ?? Date(timeIntervalSince1970: 0)
    }

    /// Wednesday, 23 September 2026, 10:00 in Berlin.
    static let now = date(2026, 9, 23, 10)

    static func parser(_ language: Language) -> AQSParser {
        switch language {
        case .english: AQSParser(language: .english, locale: Locale(identifier: "en_US"), calendar: berlinCalendar, now: now)
        case .german: AQSParser(language: .german, locale: Locale(identifier: "de_DE"), calendar: berlinCalendar, now: now)
        }
    }

    /// The compiler with the defaults of Appendix B and hidden items shown (hidden items are
    /// post-filtered, never compiled: SpotlightQueryCompilerTests.hiddenItemsAreLeftToTheResultFilter).
    static let compiler = SpotlightQueryCompiler(options: SpotlightQueryCompiler.Options(includesHiddenItems: true))

    /// The names of the fixture items the query matches, in tree order.
    static func matches(_ query: SearchQuery) -> [String] {
        let evaluator = AQSEvaluator(query: query)
        return tree.filter(evaluator.matches).map(relativePath)
    }

    static func relativePath(_ item: FileItem) -> String {
        String(item.url.path(percentEncoded: false).dropFirst(root.count + 1)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    // MARK: The fixture tree

    static let root = "/Fixture"

    static func item(
        _ path: String, kind: ItemKind = .file, size: Int64? = nil, modified: Date? = nil, created: Date? = nil, accessed: Date? = nil,
        added: Date? = nil, tags: [String] = [], extra: [PropertyKey: PropertyValue] = [:]
    ) -> FileItem {
        let url = URL(fileURLWithPath: root + "/" + path, isDirectory: kind == .folder)
        let name = url.lastPathComponent
        let type: UTType? = kind == .folder ? .folder : UTType(filenameExtension: url.pathExtension)
        return FileItem(
            url: url, name: name, displayName: FileNameCodec.display(fromPOSIX: name), kind: kind, contentType: type,
            typeDescription: kind == .folder ? "Folder" : (typeDescriptions[url.pathExtension.lowercased()] ?? "Document"), size: kind == .folder ? nil : (size ?? 1_000),
            dateCreated: created ?? date(2025, 3, 1), dateModified: modified ?? date(2025, 3, 1), dateAccessed: accessed, dateAdded: added,
            tags: tags.map { FinderTag(name: $0) }, extra: extra
        )
    }

    /// Fixed English kind texts (the system's descriptions follow the process language).
    static let typeDescriptions: [String: String] = [
        "pdf": "PDF document", "docx": "Microsoft Word document", "xlsx": "Microsoft Excel workbook", "pptx": "PowerPoint presentation",
        "numbers": "Numbers spreadsheet", "txt": "Plain Text Document", "log": "Log File", "jpg": "JPEG image", "png": "PNG image",
        "heic": "HEIF Image", "mp3": "MP3 audio", "m4a": "Apple MPEG-4 audio", "mp4": "MPEG-4 movie", "mov": "QuickTime movie",
        "eml": "Email Message", "zip": "ZIP archive", "iso": "Disk Image", "dmg": "Disk Image", "app": "Application",
        "savedsearch": "Saved Search", "vcf": "vCard", "ics": "ICS file", "webloc": "Web site location", "ichat": "Messages transcript",
        "m3u": "Playlist", "bin": "Binary data",
    ]

    /// About seventy items covering every property the golden queries use.
    static let tree: [FileItem] = [
        // Names, implicit AND, precedence, negation, wildcards (SRCH-034 … SRCH-036, SRCH-040, SRCH-045)
        item("report.docx", size: 20_000, modified: date(2026, 9, 23, 9), tags: ["Work"],
             extra: [.authors: .strings(["John Smith"]), .title: .string("Quarterly report")]),
        item("report draft.docx", size: 2_000, modified: date(2026, 9, 22, 18), tags: ["Workshop"], extra: [.authors: .strings(["Joanne Miller"])]),
        item("Monthly report.pdf", size: 2_000_000, modified: date(2026, 9, 15), extra: [
            .authors: .strings(["Mary Smith"]), .subject: .string("ground rules"), .pages: .integer(12),
        ]),
        item("myreport.docx", modified: date(2026, 8, 10), extra: [.authors: .strings(["Mary Smith", "Joanne Lee"])]),
        item("report01.docx", modified: date(2024, 1, 31, 23, 59)),
        item("report1.docx"),
        item("myreport01.docx"),
        item("budget 2024.xlsx", size: 5_120, modified: date(2024, 1, 1, 9), extra: [.title: .string("2024 plan")]),
        item("Budget old.xlsx", size: 10_240, modified: date(2023, 5, 17), extra: [.title: .string("2019 plan")]),
        item("apple pear.txt", size: 500),
        item("pear plum.txt", size: 501),
        item("plum.txt", size: 0),
        item("social security.txt"),
        item("social media.txt"),
        item("e-mail.txt"),
        item("2024-05 summary.txt", modified: date(2024, 5, 20)),
        item("AC:DC.txt"),
        item("12:30 Notes.txt"),
        item("Re\u{301}sume\u{301}.pdf", modified: date(2010, 1, 26, 15)),
        item("report", kind: .folder, modified: date(2026, 9, 21, 8)),
        item("Microsoft Word", size: 3_000),
        item("Invoice 2024.pdf", size: 3_000, modified: date(2002, 10, 15, 19), extra: [.subject: .string("Invoice March")]),
        item("Inventory.numbers"),
        item("draft notes.txt", created: date(2026, 9, 24, 8)),
        item("old.log", created: date(2026, 9, 21, 9), accessed: date(2026, 9, 23, 8), added: date(2026, 9, 23, 7)),
        item("empty.txt", size: 0, modified: date(2026, 2, 14)),
        item("large.zip", size: 200_000_000, modified: date(2025, 12, 31, 23, 30)),
        item("huge.iso", size: 2_147_483_648, modified: date(2023, 12, 31, 12)),
        item("todo.txt", extra: [.comments: .string("todo later"), .categories: .strings(["Work"])]),
        item("Slides.pptx", extra: [.slideCount: .integer(25), .programName: .string("Keynote"), .lastSavedBy: .string("Anna Berg")]),
        item("sanjay.docx", extra: [.authors: .strings(["Sanjay Jacobs"])]),
        item("sanjay2.docx", extra: [.authors: .strings(["Jacobs Sanjay"])]),
        item("king.pdf", extra: [.authors: .strings(["Stephen King"]), .title: .string("Annual report")]),
        // Tags and keywords (SRCH-044, SRCH-057)
        item("Tagged/red-blue.txt", tags: ["Red", "Blue"]),
        item("Tagged/red.txt", tags: ["Red"]),
        item("Tagged/blue.txt", tags: ["Blue"]),
        item("Tagged/green.txt", tags: ["Green"]),
        item("Tagged/flow.jpg", extra: [.keywords: .strings(["Workflow"])]),
        // Pictures (SRCH-061)
        item("Photos", kind: .folder),
        item("Photos/IMG_4211.HEIC", size: 3_000_000, extra: [
            .dimensions: .dimensions(width: 4032, height: 3024), .width: .integer(4032), .height: .integer(3024), .cameraMaker: .string("Canon"),
            .isoSpeed: .integer(1600), .dateTaken: .date(date(2024, 5, 17, 10)), .rating: .rating(4),
            .flashMode: .bool(true), .fStop: .number(2.8), .focalLength35mm: .integer(85),
        ]),
        item("Photos/portrait.jpg", size: 900_000, extra: [
            .dimensions: .dimensions(width: 1080, height: 1920), .width: .integer(1080), .height: .integer(1920), .cameraMaker: .string("Nikon"),
            .isoSpeed: .integer(200), .rating: .rating(5), .flashMode: .bool(false),
        ]),
        item("Photos/hd.png", size: 400_000, extra: [.dimensions: .dimensions(width: 1920, height: 1080), .width: .integer(1920), .height: .integer(1080),
                                                    PropertyKey("kMDItemPixelWidth"): .integer(1920)]),
        item("Photos/wide.jpg", size: 8_000_000, extra: [.width: .integer(6000), .height: .integer(4000), PropertyKey("kMDItemPixelWidth"): .integer(6000),
                                                        .rating: .rating(0)]),
        item("Photos/print.jpg", extra: [.dimensions: .dimensions(width: 8, height: 10), .width: .integer(8), .height: .integer(10)]),
        // Music and video (SRCH-058, SRCH-061)
        item("Music/song.mp3", size: 4_000_000, extra: [
            .album: .string("Abbey Road"), .genre: .strings(["Rock"]), .year: .integer(1969), .duration: .duration(120), .artist: .strings(["The Beatles"]),
        ]),
        item("Music/modern.m4a", extra: [.album: .string("Future"), .genre: .strings(["Pop"]), .year: .integer(2010), .duration: .duration(240)]),
        item("Music/eighties.m4a", extra: [.year: .integer(1985), .duration: .duration(4_000)]),
        item("Music/jingle.m4a", extra: [.year: .integer(2000), .duration: .duration(30)]),
        item("Music/hour.m4a", extra: [.year: .integer(1999), .duration: .duration(3_600)]),
        item("Videos/sixty.mp4", extra: [.frameRate: .number(60), .duration: .duration(5)]),
        item("Videos/film.mov", extra: [.frameRate: .number(24), .director: .strings(["Christopher Nolan"]), .duration: .duration(900)]),
        // Mail (SRCH-062)
        item("Mail/a.eml", extra: [
            .from: .strings(["Alice Example"]), .to: .strings(["Bob Builder"]), .cc: .strings(["Carol Jones"]), .subject: .string("Invoice March"),
            .hasAttachments: .bool(true), .dateSent: .date(date(2026, 9, 23, 8)),
        ]),
        item("Mail/b.eml", extra: [
            .from: .strings(["Carol Jones"]), .to: .strings(["Dave"]), .subject: .string("Lunch"), .hasAttachments: .bool(false),
            .dateReceived: .date(date(2026, 9, 22, 13)),
        ]),
        // Folders (SRCH-063)
        item("Downloads", kind: .folder),
        item("Downloads/setup.dmg"),
        item("Downloads/Invoices", kind: .folder),
        item("Invoices", kind: .folder),
        item("Invoices/march.pdf", extra: [.lastPrinted: .date(date(2024, 3, 2))]),
        item("Invoices/2024/april.pdf"),
        // Kinds (SRCH-051)
        item("Tool.app", kind: .package),
        item("Saved.savedSearch"),
        item("contact.vcf"),
        item("meeting.ics"),
        item("page.webloc"),
        item("chat.ichat"),
        item("playlist.m3u"),
        item("data.bin"),
    ]
}
