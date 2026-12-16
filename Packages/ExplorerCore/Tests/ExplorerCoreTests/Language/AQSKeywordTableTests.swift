import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerCore

/// Keyword resolution and value tables (SRCH-041, SRCH-046, SRCH-047, SRCH-051, SRCH-052,
/// SRCH-110; Appendix C §C.5). Covers the PropertyKeywordTests criteria of CHECK.md.
@Suite("AQS keyword table")
struct AQSKeywordTableTests {
    func keys(_ keyword: String, _ language: AQSKeywordTable.Language) -> [PropertyKey]? {
        if case .properties(let keys, _)? = AQSKeywordTable.resolve(keyword, language: language) { return keys }
        return nil
    }

    @Test func tableCoversAppendixC() {
        // The 199 Appendix C rows plus the supplementary properties (PropertyCatalog+Supplementary).
        #expect(AQSKeywordTable.propertyRows.count == 199 + PropertyCatalog.supplementaryKeys.count)
        #expect(Set(AQSKeywordTable.propertyRows.map(\.key)).count == AQSKeywordTable.propertyRows.count)
        #expect(AQSKeywordTable.propertyRows.suffix(PropertyCatalog.supplementaryKeys.count).map(\.key) == PropertyCatalog.supplementaryKeys)
    }

    @Test func explicitEnglishAliasesResolveInBothLanguages() {
        for row in AQSKeywordTable.propertyRows {
            for alias in row.english {
                #expect(keys(alias, .english)?.contains(row.key) == true, "\(alias) → \(row.key)")
                #expect(keys(alias, .german)?.contains(row.key) == true, "\(alias) → \(row.key) (de)")
            }
        }
    }

    @Test func explicitGermanAliasesNeedGermanUI() {
        let englishWords = Set(AQSKeywordTable.propertyRows.flatMap(\.english))
        for row in AQSKeywordTable.propertyRows {
            for alias in row.german {
                #expect(keys(alias, .german)?.contains(row.key) == true, "\(alias) → \(row.key)")
                let ascii = AQSKeywordTable.transliterated(alias)
                #expect(keys(ascii, .german)?.contains(row.key) == true, "\(ascii) → \(row.key)")
                if !englishWords.contains(alias), AQSKeywordTable.tables.derivedEnglish[alias] == nil {
                    #expect(AQSKeywordTable.resolve(alias, language: .english) == nil, "\(alias) must be text with English UI")
                }
            }
        }
    }

    @Test func canonicalNamesResolveInEveryLanguage() {
        for row in AQSKeywordTable.propertyRows {
            guard let canonical = row.canonicalName else { continue }
            #expect(keys(canonical, .english)?.contains(row.key) == true, "\(canonical)")
            #expect(keys(canonical, .german)?.contains(row.key) == true, "\(canonical)")
            #expect(keys(canonical.lowercased(), .english)?.contains(row.key) == true, "\(canonical)")
        }
        #expect(AQSKeywordTable.canonicalName(for: .size) == "System.Size")
        #expect(AQSKeywordTable.propertyKey(forCanonicalName: "System.Author") == .authors)
        #expect(AQSKeywordTable.propertyKey(forCanonicalName: "system.itemdate") == .date)
        #expect(AQSKeywordTable.propertyKey(forCanonicalName: "System.Nothing") == nil)
    }

    @Test func derivedKeywords() {
        #expect(keys("sizeondisk", .english) == [.sizeOnDisk])
        #expect(keys("perceivedtype", .english) == [.perceivedType])
        #expect(keys("35mmfocallength", .english) == [.focalLength35mm])
        #expect(keys("contributingartists", .english) == [.artist])
        #expect(keys("größeaufdatenträger", .german) == [.sizeOnDisk])
        #expect(keys("groesseaufdatentraeger", .german) == [.sizeOnDisk])
        #expect(keys("größeaufdatenträger", .english) == nil)
        #expect(keys("wahrgenommenertyp", .german) == [.perceivedType])
        #expect(keys("zuletztgespeichertvon", .german) == [.lastSavedBy])
        #expect(keys("sizeondisk", .german) == [.sizeOnDisk])
    }

    @Test func collisions() {
        #expect(keys("höhe", .german) == [.height])
        #expect(keys("gpshöhe", .german) == [.altitude])
        #expect(keys("altitude", .english) == [.altitude])
        #expect(keys("von", .german) == [.authors, .artist, .from])
        #expect(keys("by", .english) == [.authors, .artist])
        #expect(keys("folder", .english) == [.folderPath])
        #expect(keys("tags", .english) == [.tags, .keywords])
        #expect(keys("keywords", .english) == [.keywords, .tags])
        #expect(keys("System.Keywords", .english) == [.tags, .keywords])
        #expect(keys("ext", .german) == [.extension])
    }

    @Test func pseudoAndSpecialKeywords() {
        #expect(AQSKeywordTable.resolve("content", language: .english) == .content)
        #expect(AQSKeywordTable.resolve("contents", language: .english) == .content)
        #expect(AQSKeywordTable.resolve("inhalt", language: .german) == .content)
        #expect(AQSKeywordTable.resolve("inhalt", language: .english) == nil)
        #expect(AQSKeywordTable.resolve("store", language: .english) == .store)
        #expect(AQSKeywordTable.resolve("System.Search.Store", language: .german) == .store)
        #expect(AQSKeywordTable.resolve("kMDItemPixelWidth", language: .english) == .spotlightAttribute("kMDItemPixelWidth"))
        #expect(AQSKeywordTable.resolve("_kMDItemFinderLabel", language: .english) == .spotlightAttribute("_kMDItemFinderLabel"))
        #expect(AQSKeywordTable.resolve("System.Foo", language: .english) == .unavailable("Foo"))
        for keyword in ["due", "anniversary", "birthday", "status", "importance", "priority", "bcc", "isread", "is", "isflagged", "has", "followupflag", "iscompleted", "isrecurring", "isonline", "isdeleted", "firstname", "lastname", "jobtitle", "businesscity", "homephone", "mobilephone"] {
            #expect(AQSKeywordTable.resolve(keyword, language: .english) == .unavailable(keyword), "\(keyword)")
        }
        #expect(AQSKeywordTable.resolve("foo", language: .english) == nil)
        #expect(AQSKeywordTable.resolve("", language: .english) == nil)
        #expect(keys("documentformat", .english) == [.contentType])
        #expect(keys("NAME", .english) == [.name])
        #expect(keys("Größe", .german) == [.size])
        #expect(keys("Gro\u{0308}ße", .german) == [.size])
    }

    @Test func valueTypes() {
        #expect(AQSKeywordTable.valueType(of: .size) == .size)
        #expect(AQSKeywordTable.valueType(of: .kind) == .kind)
        #expect(AQSKeywordTable.valueType(of: .dimensions) == .dimensions)
        #expect(AQSKeywordTable.valueType(of: .authors) == .list)
        #expect(AQSKeywordTable.valueType(of: .rating) == .rating)
        #expect(AQSKeywordTable.valueType(of: .hasAttachments) == .bool)
        #expect(AQSKeywordTable.valueType(of: .duration) == .duration)
        #expect(AQSKeywordTable.valueType(of: .orientation) == .enumeration)
        #expect(AQSKeywordTable.valueType(of: PropertyKey("nothing")) == nil)
    }

    @Test func preferredKeywordsForTheRefineMenus() {
        #expect(AQSKeywordTable.keyword(for: .dateModified, language: .english) == "datemodified")
        #expect(AQSKeywordTable.keyword(for: .dateModified, language: .german) == "änderungsdatum")
        #expect(AQSKeywordTable.keyword(for: .kind, language: .english) == "kind")
        #expect(AQSKeywordTable.keyword(for: .kind, language: .german) == "art")
        #expect(AQSKeywordTable.keyword(for: .size, language: .german) == "größe")
        #expect(AQSKeywordTable.keyword(for: .authors, language: .german) == "autor")
        #expect(AQSKeywordTable.keyword(for: .sizeOnDisk, language: .english) == "sizeondisk")
        #expect(AQSKeywordTable.keyword(for: .lastSavedBy, language: .german) == "zuletztgespeichertvon")
        #expect(AQSKeywordTable.keyword(for: .location, language: .english) == nil)
    }

    @Test func allKeywordsPerLanguage() {
        let english = Set(AQSKeywordTable.allKeywords(language: .english))
        let german = Set(AQSKeywordTable.allKeywords(language: .german))
        #expect(english.contains("datemodified"))
        #expect(!english.contains("änderungsdatum"))
        #expect(german.contains("änderungsdatum"))
        #expect(german.contains("datemodified"))
        #expect(german.contains("inhalt"))
        #expect(german.isSuperset(of: english))
    }

    @Test func booleanOperators() {
        #expect(AQSKeywordTable.booleanOperator("AND", language: .english) == .and)
        #expect(AQSKeywordTable.booleanOperator("and", language: .english) == nil)
        #expect(AQSKeywordTable.booleanOperator("UND", language: .english) == nil)
        #expect(AQSKeywordTable.booleanOperator("UND", language: .german) == .and)
        #expect(AQSKeywordTable.booleanOperator("ODER", language: .german) == .or)
        #expect(AQSKeywordTable.booleanOperator("NICHT", language: .german) == .not)
        #expect(AQSKeywordTable.booleanOperator("NOT", language: .german) == .not)
        #expect(AQSKeywordTable.booleanOperator("und", language: .german) == nil)
    }

    @Test func languageDetection() {
        #expect(AQSKeywordTable.Language(identifier: "de-DE") == .german)
        #expect(AQSKeywordTable.Language(identifier: "de_CH") == .german)
        #expect(AQSKeywordTable.Language(identifier: "fr") == .english)
        LocalizationOverride.withLanguage("de") { #expect(AQSKeywordTable.Language.current == .german) }
        LocalizationOverride.withLanguage("en") { #expect(AQSKeywordTable.Language.current == .english) }
        LocalizationOverride.withLanguage("fr") { #expect(AQSKeywordTable.Language.current == .english) }
        #expect(AQSKeywordTable.Language.german.acceptedLanguages == [.english, .german])
    }

    // MARK: Kind values (SRCH-051)

    static let kindValues: [(String, AQSKeywordTable.Kind)] = [
        ("calendar", .calendar), ("meetings", .calendar), ("communication", .communication), ("communications", .communication),
        ("contact", .contact), ("contacts", .contact), ("document", .document), ("docs", .document), ("text", .document),
        ("spreadsheets", .document), ("presentations", .document), ("email", .email), ("e-mail", .email), ("feed", .feed),
        ("folder", .folder), ("folders", .folder), ("game", .game), ("instantmessage", .instantMessage), ("instant message", .instantMessage),
        ("im", .instantMessage), ("journal", .journal), ("link", .link), ("movie", .movie), ("music", .music), ("note", .note),
        ("notes", .note), ("picture", .picture), ("pics", .picture), ("playlist", .playlist), ("program", .program),
        ("programs", .program), ("recordedtv", .recordedTV), ("recorded tv", .recordedTV), ("savedsearch", .savedSearch),
        ("searchfolder", .savedSearch), ("task", .task), ("tasks", .task), ("video", .video), ("videos", .video),
        ("webhistory", .webHistory), ("web history", .webHistory), ("unknown", .unknown), ("other", .unknown),
        ("System.Kind#Picture", .picture), ("PICTURE", .picture),
    ]

    @Test(arguments: kindValues)
    func englishKindValues(_ value: String, _ kind: AQSKeywordTable.Kind) {
        #expect(AQSKeywordTable.kind(forValue: value, language: .english) == kind)
        #expect(AQSKeywordTable.kind(forValue: value, language: .german) == kind)
    }

    @Test func germanKindValues() {
        let values: [(String, AQSKeywordTable.Kind)] = [
            ("kalender", .calendar), ("kommunikation", .communication), ("kontakt", .contact), ("dokument", .document),
            ("e-mail", .email), ("ordner", .folder), ("spiel", .game), ("sofortnachricht", .instantMessage), ("film", .movie),
            ("musik", .music), ("notiz", .note), ("bild", .picture), ("bilder", .picture), ("wiedergabeliste", .playlist),
            ("programm", .program), ("tv-aufzeichnung", .recordedTV), ("gespeichertesuche", .savedSearch),
            ("gespeicherte suche", .savedSearch), ("aufgabe", .task), ("webverlauf", .webHistory), ("unbekannt", .unknown),
        ]
        for (value, kind) in values {
            #expect(AQSKeywordTable.kind(forValue: value, language: .german) == kind, "\(value)")
        }
        #expect(AQSKeywordTable.kind(forValue: "bild", language: .english) == nil)
        #expect(AQSKeywordTable.isEverythingKind("everything", language: .english))
        #expect(AQSKeywordTable.isEverythingKind("item", language: .english))
        #expect(AQSKeywordTable.isEverythingKind("alles", language: .german))
        #expect(!AQSKeywordTable.isEverythingKind("alles", language: .english))
    }

    @Test func kindMenuOrderAndLabels() {
        #expect(AQSKeywordTable.Kind.allCases.count == 23)
        #expect(AQSKeywordTable.Kind.allCases.first == .calendar)
        #expect(AQSKeywordTable.Kind.allCases.last == .unknown)
        let english = LocalizationOverride.withLanguage("en") { AQSKeywordTable.Kind.allCases.map(\.localizedTitle) }
        #expect(english == ["Calendar", "Communication", "Contact", "Document", "E-mail", "Feed", "Folder", "Game", "Instant Message", "Journal", "Link", "Movie", "Music", "Note", "Picture", "Playlist", "Program", "Recorded TV", "Saved Search", "Task", "Video", "Web History", "Unknown"])
        let german = LocalizationOverride.withLanguage("de") { AQSKeywordTable.Kind.allCases.map(\.localizedTitle) }
        #expect(german == ["Kalender", "Kommunikation", "Kontakt", "Dokument", "E-Mail", "Feed", "Ordner", "Spiel", "Sofortnachricht", "Journal", "Link", "Film", "Musik", "Notiz", "Bild", "Wiedergabeliste", "Programm", "TV-Aufzeichnung", "Gespeicherte Suche", "Aufgabe", "Video", "Webverlauf", "Unbekannt"])
        #expect(AQSKeywordTable.Kind.allCases.allSatisfy { !$0.symbolName.isEmpty })
        #expect(AQSKeywordTable.Kind.allCases.filter { !$0.hasMacEquivalent } == [.game, .note, .task, .webHistory])
        for kind in AQSKeywordTable.Kind.allCases {
            #expect(AQSKeywordTable.kind(forValue: kind.keywordValue(language: .english), language: .english) == kind)
            #expect(AQSKeywordTable.kind(forValue: kind.keywordValue(language: .german), language: .german) == kind)
        }
    }

    // MARK: Kind classification (KindMap table of SRCH-051)

    static let classificationTable: [(String, ItemKind, Set<AQSKeywordTable.Kind>)] = [
        ("event.ics", .file, [.calendar, .communication]),
        ("card.vcf", .file, [.contact, .communication]),
        ("notes.txt", .file, [.document]),
        ("letter.rtf", .file, [.document]),
        ("page.html", .file, [.document]),
        ("readme.md", .file, [.document]),
        ("paper.pdf", .file, [.document]),
        ("letter.docx", .file, [.document]),
        ("letter.doc", .file, [.document]),
        ("sheet.xlsx", .file, [.document]),
        ("slides.pptx", .file, [.document]),
        ("text.odt", .file, [.document]),
        ("book.epub", .file, [.document]),
        ("mail.emlx", .file, [.email, .communication]),
        ("mail.eml", .file, [.email, .communication]),
        ("mail.msg", .file, [.email, .communication]),
        ("news.rss", .file, [.feed]),
        ("news.atom", .file, [.feed]),
        ("Folder", .folder, [.folder]),
        ("chat.ichat", .file, [.instantMessage, .communication]),
        ("diary.jnt", .file, [.journal]),
        ("site.webloc", .file, [.link]),
        ("site.url", .file, [.link]),
        ("server.inetloc", .file, [.link]),
        ("clip.mov", .file, [.movie, .video]),
        ("clip.mp4", .file, [.movie, .video]),
        ("song.mp3", .file, [.music]),
        ("song.m4a", .file, [.music]),
        ("photo.jpg", .file, [.picture]),
        ("photo.png", .file, [.picture]),
        ("photo.heic", .file, [.picture]),
        ("list.m3u", .file, [.playlist]),
        ("list.pls", .file, [.playlist]),
        ("list.wpl", .file, [.playlist]),
        ("show.wtv", .file, [.recordedTV, .movie, .video]),
        ("show.dvr-ms", .file, [.recordedTV, .movie, .video]),
        ("Smart.savedSearch", .file, [.savedSearch]),
        ("query.search-ms", .file, [.savedSearch]),
        ("blob.xyzunknown", .file, [.unknown]),
    ]

    @Test(arguments: classificationTable)
    func classification(_ name: String, _ kind: ItemKind, _ expected: Set<AQSKeywordTable.Kind>) {
        let item = LanguageFixtures.item("/Fixture/" + name, kind: kind)
        #expect(AQSKeywordTable.Kind.kinds(of: item) == expected, "\(name)")
    }

    @Test func programsAndLinks() {
        let app = LanguageFixtures.item("/Fixture/App.app", kind: .package, type: .applicationBundle)
        #expect(AQSKeywordTable.Kind.kinds(of: app).contains(.program))
        #expect(!AQSKeywordTable.Kind.kinds(of: app).contains(.folder))
        let tool = LanguageFixtures.item("/Fixture/tool", type: .unixExecutable, flags: [.executable])
        #expect(AQSKeywordTable.Kind.kinds(of: tool).contains(.program))
        let notExecutable = LanguageFixtures.item("/Fixture/tool2", type: .unixExecutable)
        #expect(!AQSKeywordTable.Kind.kinds(of: notExecutable).contains(.program))
        let script = LanguageFixtures.item("/Fixture/run.sh")
        #expect(AQSKeywordTable.Kind.kinds(of: script).contains(.program))
        let alias = LanguageFixtures.item("/Fixture/alias", kind: .alias)
        #expect(AQSKeywordTable.Kind.kinds(of: alias).contains(.link))
        let symlink = LanguageFixtures.item("/Fixture/link", kind: .symlink)
        #expect(AQSKeywordTable.Kind.kinds(of: symlink).contains(.link))
        let volume = LanguageFixtures.item("/Volumes/USB", kind: .volume)
        #expect(AQSKeywordTable.Kind.kinds(of: volume).contains(.folder))
    }

    // MARK: Size and duration buckets (SRCH-052, Appendix C §C.3.2, §C.3.5)

    @Test func sizeBucketValues() {
        let english: [(String, AQSKeywordTable.SizeBucket)] = [("empty", .empty), ("tiny", .tiny), ("small", .small), ("medium", .medium), ("large", .large), ("huge", .huge), ("gigantic", .gigantic), ("LARGE", .large)]
        for (value, bucket) in english {
            #expect(AQSKeywordTable.sizeBucket(forValue: value, language: .english) == bucket)
            #expect(AQSKeywordTable.sizeBucket(forValue: value, language: .german) == bucket)
        }
        let german: [(String, AQSKeywordTable.SizeBucket)] = [("leer", .empty), ("sehrklein", .tiny), ("sehr klein", .tiny), ("klein", .small), ("mittel", .medium), ("groß", .large), ("gross", .large), ("sehrgroß", .huge), ("sehrgross", .huge), ("riesig", .gigantic)]
        for (value, bucket) in german {
            #expect(AQSKeywordTable.sizeBucket(forValue: value, language: .german) == bucket, "\(value)")
            #expect(AQSKeywordTable.sizeBucket(forValue: value, language: .english) == nil, "\(value)")
        }
        #expect(AQSKeywordTable.SizeBucket.large.keywordValue(language: .german) == "groß")
        #expect(AQSKeywordTable.SizeBucket.large.keywordValue(language: .english) == "large")
    }

    @Test func sizeBucketLabels() {
        let english = LocalizationOverride.withLanguage("en") { AQSKeywordTable.SizeBucket.allCases.map { $0.localizedTitle() } }
        #expect(english == ["Empty (0 KB)", "Tiny (0 - 16 KB)", "Small (16 KB - 1 MB)", "Medium (1 - 128 MB)", "Large (128 MB - 1 GB)", "Huge (1 - 4 GB)", "Gigantic (> 4 GB)"])
        let german = LocalizationOverride.withLanguage("de") { AQSKeywordTable.SizeBucket.allCases.map { $0.localizedTitle() } }
        #expect(german == ["Leer (0 KB)", "Sehr klein (0 - 16 KB)", "Klein (16 KB - 1 MB)", "Mittel (1 - 128 MB)", "Groß (128 MB - 1 GB)", "Sehr groß (1 - 4 GB)", "Riesig (> 4 GB)"])
        let decimal = LocalizationOverride.withLanguage("en") { AQSKeywordTable.SizeBucket.tiny.localizedTitle(decimalUnits: true) }
        #expect(decimal == "Tiny (0 - 16 kB)")
    }

    @Test func durationBucketValues() {
        #expect(AQSKeywordTable.durationBucket(forValue: "very short", language: .english) == .veryShort)
        #expect(AQSKeywordTable.durationBucket(forValue: "veryshort", language: .english) == .veryShort)
        #expect(AQSKeywordTable.durationBucket(forValue: "short", language: .english) == .short)
        #expect(AQSKeywordTable.durationBucket(forValue: "medium", language: .english) == .medium)
        #expect(AQSKeywordTable.durationBucket(forValue: "long", language: .english) == .long)
        #expect(AQSKeywordTable.durationBucket(forValue: "very long", language: .english) == .veryLong)
        #expect(AQSKeywordTable.durationBucket(forValue: "sehr kurz", language: .german) == .veryShort)
        #expect(AQSKeywordTable.durationBucket(forValue: "kurz", language: .german) == .short)
        #expect(AQSKeywordTable.durationBucket(forValue: "mittel", language: .german) == .medium)
        #expect(AQSKeywordTable.durationBucket(forValue: "lang", language: .german) == .long)
        #expect(AQSKeywordTable.durationBucket(forValue: "sehr lang", language: .german) == .veryLong)
        #expect(AQSKeywordTable.durationBucket(forValue: "kurz", language: .english) == nil)
        #expect(AQSKeywordTable.DurationBucket.short.secondsRange.lower == 60)
        #expect(AQSKeywordTable.DurationBucket.short.secondsRange.upper == 300)
        #expect(AQSKeywordTable.DurationBucket.veryLong.secondsRange.upper == nil)
    }

    @Test func otherValueWords() {
        #expect(AQSKeywordTable.boolValue("yes", language: .english) == true)
        #expect(AQSKeywordTable.boolValue("No", language: .english) == false)
        #expect(AQSKeywordTable.boolValue("ja", language: .german) == true)
        #expect(AQSKeywordTable.boolValue("nein", language: .german) == false)
        #expect(AQSKeywordTable.boolValue("ja", language: .english) == nil)
        #expect(AQSKeywordTable.boolValue("System.StructuredQueryType.Boolean#False", language: .english) == false)
        #expect(AQSKeywordTable.orientation(forValue: "Portrait", language: .english) == .portrait)
        #expect(AQSKeywordTable.orientation(forValue: "querformat", language: .german) == .landscape)
        #expect(AQSKeywordTable.orientation(forValue: "querformat", language: .english) == nil)
        #expect(AQSKeywordTable.store(forValue: "Files") == .files)
        #expect(AQSKeywordTable.store(forValue: "outlook") == .mail)
        #expect(AQSKeywordTable.store(forValue: "oe") == .unavailable)
        #expect(AQSKeywordTable.store(forValue: "cloud") == nil)
    }
}
