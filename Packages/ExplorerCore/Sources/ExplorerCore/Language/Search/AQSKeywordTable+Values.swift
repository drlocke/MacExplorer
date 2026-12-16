import Foundation
import UniformTypeIdentifiers

extension AQSKeywordTable {
    // MARK: - Kind values (SRCH-051, SRCH-076)

    /// The Windows kind values in the order of the Kind menu: the same type as ``KindMap/Kind``,
    /// the single kind classification of ExplorerCore.
    public typealias Kind = KindMap.Kind

    /// Whether `type` is or conforms to the type with `identifier` (also when the identifier is
    /// not declared on this Mac).
    static func conforms(_ type: UTType, to identifier: String) -> Bool {
        KindMap.conforms(type, to: identifier)
    }

    /// The kind for a value word (`picture`, `pics`, `bild` with German UI, `System.Kind#Picture`).
    /// `everything` / `item` / `alles` are handled by the parser (they match all items).
    public static func kind(forValue value: String, language: Language = .current) -> Kind? {
        var word = value
        if let hash = word.lastIndex(of: "#") { word = String(word[word.index(after: hash)...]) }
        let normalized = normalizedValue(word)
        for kind in Kind.allCases where kind.englishValues.contains(where: { normalizedValue($0) == normalized }) {
            return kind
        }
        if language == .german {
            for kind in Kind.allCases where kind.germanValues.contains(where: { normalizedValue($0) == normalized || normalizedValue(transliterated($0)) == normalized }) {
                return kind
            }
        }
        return nil
    }

    /// Whether a kind value means every item (`everything`, `item`, German `alles`).
    public static func isEverythingKind(_ value: String, language: Language = .current) -> Bool {
        let normalized = normalizedValue(value)
        if normalized == "everything" || normalized == "item" || normalized == "items" { return true }
        return language == .german && normalized == "alles"
    }

    // MARK: - Size buckets (SRCH-052, SRCH-077, Appendix C §C.3.2, D-04)

    /// The Windows `System.Size` buckets with their exact byte limits (inclusive).
    public enum SizeBucket: String, Hashable, Codable, Sendable, CaseIterable {
        /// 0 bytes.
        case empty
        /// 1 … 16,382 bytes (German `sehrklein`).
        case tiny
        /// 16,383 bytes … 1 MB (German `klein`).
        case small
        /// 1 … 128 MB (German `mittel`).
        case medium
        /// 128 MB … 1 GB (German `groß`).
        case large
        /// 1 … 4 GB (German `sehrgroß`).
        case huge
        /// More than 4 GB (German `riesig`).
        case gigantic

        /// The inclusive byte range; `gigantic` has no upper limit.
        public var byteRange: (lower: Int64, upper: Int64?) {
            switch self {
            case .empty: (0, 0)
            case .tiny: (1, 16_382)
            case .small: (16_383, 1_048_576)
            case .medium: (1_048_577, 134_217_728)
            case .large: (134_217_729, 1_073_741_824)
            case .huge: (1_073_741_825, 4_294_967_296)
            case .gigantic: (4_294_967_297, nil)
            }
        }

        /// The English value words (`size:small`).
        public var englishValues: [String] { [rawValue] }

        /// The German value words (`size:klein`), with ASCII transliterations.
        public var germanValues: [String] {
            switch self {
            case .empty: ["leer"]
            case .tiny: ["sehrklein"]
            case .small: ["klein"]
            case .medium: ["mittel"]
            case .large: ["groß", "gross"]
            case .huge: ["sehrgroß", "sehrgross"]
            case .gigantic: ["riesig"]
            }
        }

        /// The value inserted by Refine ▸ Size (`size:large` / `größe:groß`).
        public func keywordValue(language: Language) -> String {
            language == .german ? germanValues[0] : englishValues[0]
        }

        /// The bucket that contains `size` bytes.
        public static func bucket(for size: Int64) -> SizeBucket {
            allCases.first { bucket in
                let range = bucket.byteRange
                return size >= range.lower && (range.upper.map { size <= $0 } ?? true)
            } ?? .empty
        }

        /// The Refine ▸ Size label ("Tiny (0 - 16 KB)"): the Group By and column filter label of
        /// the same bucket (``GroupBucket/SizeRange/label(units:)``). With decimal units only the
        /// unit symbols change ("KB" → "kB"), the numbers stay (Appendix C §C.3.2).
        public func localizedTitle(decimalUnits: Bool = false) -> String {
            GroupBucket.SizeRange(self).label(units: decimalUnits ? .decimal : .binary)
        }

        /// The String Catalog key of the binary-units label.
        var titleKey: String { GroupBucket.SizeRange(self).labelKey(units: .binary) }

        /// The group bucket of this size bucket (Group By, column filter).
        public func groupBucket(units: SizeFormatter.Units = .binary) -> GroupBucket {
            GroupBucket.SizeRange(self).bucket(units: units)
        }
    }

    /// The size bucket for a value word (`large`, German `groß`/`gross` with German UI).
    public static func sizeBucket(forValue value: String, language: Language = .current) -> SizeBucket? {
        let normalized = normalizedValue(value)
        if let bucket = SizeBucket.allCases.first(where: { $0.englishValues.contains(normalized) }) { return bucket }
        guard language == .german else { return nil }
        return SizeBucket.allCases.first { bucket in
            bucket.germanValues.contains { normalizedValue($0) == normalized }
        }
    }

    // MARK: - Duration buckets (SRCH-061, Appendix C §C.3.5)

    /// The Windows `System.Media.Duration` buckets in seconds (half-open).
    public enum DurationBucket: String, Hashable, Codable, Sendable, CaseIterable {
        /// Under 1 minute.
        case veryShort
        /// 1 … 5 minutes.
        case short
        /// 5 … 30 minutes.
        case medium
        /// 30 … 60 minutes.
        case long
        /// 60 minutes and more.
        case veryLong

        /// `[lower, upper)` in seconds; `veryLong` has no upper limit.
        public var secondsRange: (lower: Double, upper: Double?) {
            switch self {
            case .veryShort: (0, 60)
            case .short: (60, 300)
            case .medium: (300, 1_800)
            case .long: (1_800, 3_600)
            case .veryLong: (3_600, nil)
            }
        }

        /// The English value words (`length:short`).
        public var englishValues: [String] {
            switch self {
            case .veryShort: ["very short", "veryshort"]
            case .short: ["short"]
            case .medium: ["medium"]
            case .long: ["long"]
            case .veryLong: ["very long", "verylong"]
            }
        }

        /// The German value words (`dauer:kurz`).
        public var germanValues: [String] {
            switch self {
            case .veryShort: ["sehr kurz"]
            case .short: ["kurz"]
            case .medium: ["mittel"]
            case .long: ["lang"]
            case .veryLong: ["sehr lang"]
            }
        }

        /// The bucket that contains `seconds`.
        public static func bucket(forSeconds seconds: Double) -> DurationBucket {
            allCases.last { seconds >= $0.secondsRange.lower } ?? .veryShort
        }

        /// The label of the bucket ("Short (1 - 5 mins)"), the Group By and column filter label.
        public var localizedTitle: String { GroupBucket.DurationRange(self).label }
    }

    /// The duration bucket for a value word.
    public static func durationBucket(forValue value: String, language: Language = .current) -> DurationBucket? {
        let normalized = normalizedValue(value)
        if let bucket = DurationBucket.allCases.first(where: { $0.englishValues.contains { normalizedValue($0) == normalized } }) {
            return bucket
        }
        guard language == .german else { return nil }
        return DurationBucket.allCases.first { $0.germanValues.contains { normalizedValue($0) == normalized } }
    }

    // MARK: - Other value words

    /// `true`/`false`, `yes`/`no`, German `ja`/`nein`, `System.StructuredQueryType.Boolean#True`.
    public static func boolValue(_ value: String, language: Language = .current) -> Bool? {
        let normalized = normalizedValue(value)
        switch normalized {
        case "true", "yes", "1", "on", "system.structuredquerytype.boolean#true": return true
        case "false", "no", "0", "off", "system.structuredquerytype.boolean#false": return false
        case "ja" where language == .german: return true
        case "ein" where language == .german: return true
        case "nein" where language == .german: return false
        case "aus" where language == .german: return false
        default: return nil
        }
    }

    /// Picture orientation values (SRCH-061).
    public enum Orientation: String, Hashable, Codable, Sendable {
        /// Wider than high (German `querformat`).
        case landscape
        /// Higher than wide (German `hochformat`).
        case portrait
    }

    /// `landscape`/`portrait`, German `querformat`/`hochformat`.
    public static func orientation(forValue value: String, language: Language = .current) -> Orientation? {
        switch normalizedValue(value) {
        case "landscape": .landscape
        case "portrait": .portrait
        case "querformat" where language == .german: .landscape
        case "hochformat" where language == .german: .portrait
        default: nil
        }
    }

    /// The `store:` values (SRCH-048).
    public enum Store: String, Hashable, Codable, Sendable {
        /// Files and folders (excludes mail messages).
        case files
        /// Mail messages (`.emlx`).
        case mail
        /// Accepted stores without a macOS equivalent (`csc`, `oe`): match nothing.
        case unavailable
    }

    /// The store for a value word (`files`, `file`, `desktop`, `mail`, `outlook`, `mapi`, `csc`, `oe`).
    public static func store(forValue value: String) -> Store? {
        switch normalizedValue(value) {
        case "files", "file", "desktop": .files
        case "mail", "outlook", "mapi": .mail
        case "csc", "oe": .unavailable
        default: nil
        }
    }

    /// Words meaning "not rated" (`unrated`, German `nicht bewertet`).
    static func isUnratedWord(_ value: String, language: Language) -> Bool {
        let normalized = normalizedValue(value)
        return normalized == "unrated" || (language == .german && normalized == "nichtbewertet")
    }

    /// Words after a star count (`stars`, `star`, German `sterne`, `stern`).
    static func isStarWord(_ value: String, language: Language) -> Bool {
        let normalized = normalizedValue(value)
        return normalized == "stars" || normalized == "star" || (language == .german && (normalized == "sterne" || normalized == "stern"))
    }
}

// MARK: - AQS words, menu titles and symbols of the kinds (SRCH-051, SRCH-076)

extension KindMap.Kind {
    /// Kinds without a macOS file equivalent: they stay in the menu and match nothing (the
    /// inverse of ``hasNoMacEquivalent``).
    public var hasMacEquivalent: Bool { !hasNoMacEquivalent }

    /// The English value words (the first is inserted by Refine ▸ Kind).
    public var englishValues: [String] {
        switch self {
        case .calendar: ["calendar", "meetings", "meeting"]
        case .communication: ["communication", "communications"]
        case .contact: ["contact", "contacts"]
        case .document: ["document", "documents", "docs", "text", "spreadsheets", "spreadsheet", "presentations", "presentation"]
        case .email: ["email", "e-mail", "emails", "mail"]
        case .feed: ["feed", "feeds"]
        case .folder: ["folder", "folders"]
        case .game: ["game", "games"]
        case .instantMessage: ["instantmessage", "im", "instantmessages"]
        case .journal: ["journal"]
        case .link: ["link", "links"]
        case .movie: ["movie", "movies"]
        case .music: ["music"]
        case .note: ["note", "notes"]
        case .picture: ["picture", "pictures", "pics"]
        case .playlist: ["playlist", "playlists"]
        case .program: ["program", "programs"]
        case .recordedTV: ["recordedtv"]
        case .savedSearch: ["savedsearch", "searchfolder"]
        case .task: ["task", "tasks"]
        case .video: ["video", "videos"]
        case .webHistory: ["webhistory"]
        case .unknown: ["unknown", "other"]
        }
    }

    /// The German value words (the first is inserted by Refine ▸ Kind with German UI).
    public var germanValues: [String] {
        switch self {
        case .calendar: ["kalender", "termine"]
        case .communication: ["kommunikation"]
        case .contact: ["kontakt", "kontakte"]
        case .document: ["dokument", "dokumente"]
        case .email: ["e-mail", "email", "e-mails"]
        case .feed: ["feed", "feeds"]
        case .folder: ["ordner"]
        case .game: ["spiel", "spiele"]
        case .instantMessage: ["sofortnachricht", "sofortnachrichten"]
        case .journal: ["journal"]
        case .link: ["link", "links"]
        case .movie: ["film", "filme"]
        case .music: ["musik"]
        case .note: ["notiz", "notizen"]
        case .picture: ["bild", "bilder"]
        case .playlist: ["wiedergabeliste", "wiedergabelisten"]
        case .program: ["programm", "programme"]
        case .recordedTV: ["tv-aufzeichnung", "tvaufzeichnung"]
        case .savedSearch: ["gespeichertesuche"]
        case .task: ["aufgabe", "aufgaben"]
        case .video: ["video", "videos"]
        case .webHistory: ["webverlauf"]
        case .unknown: ["unbekannt", "andere"]
        }
    }

    /// The value inserted by Refine ▸ Kind (`kind:=picture` / `art:=bild`).
    public func keywordValue(language: AQSKeywordTable.Language) -> String {
        language == .german ? germanValues[0] : englishValues[0]
    }

    /// The menu label (SRCH-076); the same text as ``label``.
    public var localizedTitle: String { label }

    /// The String Catalog key of the menu label (``labelKey``).
    var titleKey: String { labelKey }

    /// An SF Symbol for the Refine ▸ Kind menu.
    public var symbolName: String {
        switch self {
        case .calendar: "calendar"
        case .communication: "bubble.left.and.bubble.right"
        case .contact: "person.crop.circle"
        case .document: "doc.text"
        case .email: "envelope"
        case .feed: "dot.radiowaves.up.forward"
        case .folder: "folder"
        case .game: "gamecontroller"
        case .instantMessage: "message"
        case .journal: "book.closed"
        case .link: "link"
        case .movie: "film"
        case .music: "music.note"
        case .note: "note.text"
        case .picture: "photo"
        case .playlist: "music.note.list"
        case .program: "app"
        case .recordedTV: "tv"
        case .savedSearch: "folder.badge.gearshape"
        case .task: "checklist"
        case .video: "video"
        case .webHistory: "clock.arrow.circlepath"
        case .unknown: "questionmark.square.dashed"
        }
    }

    /// The kinds of an item (multi-valued: an `.mp4` is Movie and Video), classified by
    /// ``KindMap/kinds(for:)``.
    public static func kinds(of item: FileItem) -> Set<KindMap.Kind> {
        Set(KindMap.kinds(for: item))
    }
}
