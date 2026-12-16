import Foundation
import Synchronization
import UniformTypeIdentifiers

/// The Windows *Kind* (`System.Kind`) of an item, derived from its UTType (SRCH-051).
///
/// `kind` is multi-valued for search (`kind:movie` and `kind:video` both match an `.mp4`);
/// grouping, the header filter and the command bar's Filter ▾ menu use the **primary kind**
/// (Appendix C §C.3.6). The mapping is a pure table over UTType conformance, extensions and the
/// item kind; it performs no I/O.
///
/// This is the only kind classification of ExplorerCore: ``AQSKeywordTable/Kind`` is the same
/// type, the property value of `kind` (`FileItem.propertyValue(for: .kind)`), Group By, the
/// column filter and the AQS evaluator all classify through ``kinds(for:)``.
public enum KindMap {
    /// The Windows kind values in the Kind menu order (SRCH-051). Also spelled
    /// ``AQSKeywordTable/Kind``.
    public enum Kind: String, Hashable, Sendable, CaseIterable, Codable {
        /// Calendar events (`.ics`).
        case calendar
        /// The union of E-mail, Contact, Calendar and Instant Message.
        case communication
        /// Contact cards (`.vcf`).
        case contact
        /// Text-based and office documents.
        case document
        /// Mail messages (`.eml`, `.emlx`, `.msg`).
        case email
        /// News feeds (`.rss`, `.atom`).
        case feed
        /// Folders and volumes (not packages).
        case folder
        /// No macOS equivalent; matches nothing.
        case game
        /// Messages transcripts (`.ichat`).
        case instantMessage
        /// Windows Journal notes (`.jnt`).
        case journal
        /// Aliases, symbolic links and Internet shortcuts.
        case link
        /// Movies (every video is also a movie).
        case movie
        /// Audio files except playlists.
        case music
        /// No macOS equivalent; matches nothing.
        case note
        /// Images.
        case picture
        /// Playlists (`.m3u`, `.pls`, `.wpl`).
        case playlist
        /// Applications, executables and scripts.
        case program
        /// Recorded TV (`.wtv`, `.dvr-ms`).
        case recordedTV
        /// Saved searches (Finder smart folders, `.search-ms`).
        case savedSearch
        /// No macOS equivalent; matches nothing.
        case task
        /// Videos.
        case video
        /// No macOS equivalent; matches nothing.
        case webHistory
        /// No other kind matched.
        case unknown

        /// The String Catalog key of the label (`kind.<id>`): the one set of kind labels used by
        /// the Kind menu, Group By, the column filter and the `kind` property values.
        public var labelKey: String {
            switch self {
            case .calendar: locKey("kind.calendar")
            case .communication: locKey("kind.communication")
            case .contact: locKey("kind.contact")
            case .document: locKey("kind.document")
            case .email: locKey("kind.email")
            case .feed: locKey("kind.feed")
            case .folder: locKey("kind.folder")
            case .game: locKey("kind.game")
            case .instantMessage: locKey("kind.instantMessage")
            case .journal: locKey("kind.journal")
            case .link: locKey("kind.link")
            case .movie: locKey("kind.movie")
            case .music: locKey("kind.music")
            case .note: locKey("kind.note")
            case .picture: locKey("kind.picture")
            case .playlist: locKey("kind.playlist")
            case .program: locKey("kind.program")
            case .recordedTV: locKey("kind.recordedTV")
            case .savedSearch: locKey("kind.savedSearch")
            case .task: locKey("kind.task")
            case .video: locKey("kind.video")
            case .webHistory: locKey("kind.webHistory")
            case .unknown: locKey("kind.unknown")
            }
        }

        /// The localized label ("Picture" / „Bild“).
        public var label: String { locDynamic(labelKey) }

        /// Kinds without a macOS file equivalent: they stay in the menu for Windows fidelity
        /// and match nothing.
        public var hasNoMacEquivalent: Bool {
            switch self {
            case .game, .note, .task, .webHistory: true
            default: false
            }
        }
    }

    /// The result of resolving an AQS `kind:` value.
    public enum AQSValue: Hashable, Sendable {
        /// One kind.
        case kind(Kind)
        /// `kind:everything` / `kind:item`: every item of the scope.
        case everything
    }

    /// The priority that decides the primary kind (C.3.6).
    public static let primaryPriority: [Kind] = [
        .folder, .program, .link, .savedSearch, .picture, .video, .music, .playlist, .email, .contact, .calendar, .document, .unknown,
    ]

    // MARK: - Classification tables (SRCH-051)

    /// The content types of each kind that is matched by UTType conformance.
    static let conformanceTable: [(kind: Kind, identifiers: [String])] = [
        (.calendar, ["public.calendar-event", "com.apple.ical.ics"]),
        (.contact, ["public.vcard", "public.contact"]),
        (.email, ["com.apple.mail.emlx", "com.apple.mail.email"]),
        (.instantMessage, ["com.apple.ichat.transcript"]),
        (.link, ["com.apple.alias-file", "public.symlink", "com.apple.web-internet-location", "com.microsoft.internet-shortcut"]),
        (.playlist, ["public.playlist", "public.m3u-playlist"]),
        (.picture, ["public.image"]),
        (.program, ["com.apple.application-bundle", "com.apple.application", "public.shell-script", "com.apple.applescript.script"]),
        (.savedSearch, ["com.apple.finder.smart-folder"]),
    ]

    /// Kinds decided by the file name extension (types that are often undeclared on a Mac, and the
    /// Windows formats without a macOS type).
    static let extensionTable: [(kind: Kind, extensions: [String])] = [
        (.calendar, ["ics"]),
        (.contact, ["vcf"]),
        (.email, ["eml", "emlx", "msg"]),
        (.feed, ["rss", "atom"]),
        (.instantMessage, ["ichat"]),
        (.journal, ["jnt"]),
        (.link, ["inetloc", "webloc", "url", "lnk"]),
        (.playlist, ["m3u", "m3u8", "pls", "wpl"]),
        (.program, ["app"]),
        (.recordedTV, ["wtv", "dvr-ms"]),
        (.savedSearch, ["savedsearch", "search-ms"]),
    ]

    /// Kinds that are more specific than Document: a text-based playlist, feed, script, mail,
    /// contact, link or saved search is not also a Document.
    static let moreSpecificThanDocument: Set<Kind> = [
        .folder, .email, .contact, .calendar, .feed, .playlist, .program, .savedSearch, .link, .instantMessage, .journal, .recordedTV,
    ]

    // MARK: - Classification

    /// Every kind of an item, in menu order. Always contains at least one kind (`unknown`).
    public static func kinds(for item: FileItem) -> [Kind] {
        kinds(
            contentType: item.contentType,
            fileExtension: (item.name as NSString).pathExtension,
            itemKind: item.kind,
            isExecutable: item.flags.contains(.executable)
        )
    }

    /// Results per (type, extension, item kind, executable); a folder has few distinct types.
    private static let cache = Mutex<[String: [Kind]]>([:])

    /// Every kind of an item described by its type data, in menu order.
    public static func kinds(contentType: UTType?, fileExtension: String, itemKind: ItemKind, isExecutable: Bool) -> [Kind] {
        let cacheKey = "\(contentType?.identifier ?? "-")|\(fileExtension.lowercased())|\(itemKind.rawValue)|\(isExecutable)"
        if let cached = cache.withLock({ $0[cacheKey] }) { return cached }
        let result = classify(contentType: contentType, fileExtension: fileExtension, itemKind: itemKind, isExecutable: isExecutable)
        cache.withLock { cache in
            if cache.count > 4_096 { cache.removeAll(keepingCapacity: true) }
            cache[cacheKey] = result
        }
        return result
    }

    private static func classify(contentType: UTType?, fileExtension: String, itemKind: ItemKind, isExecutable: Bool) -> [Kind] {
        let ext = fileExtension.lowercased()
        let type = contentType ?? (ext.isEmpty ? nil : UTType(filenameExtension: ext))

        switch itemKind {
        case .folder, .volume, .archiveFolder:
            return [.folder]
        case .package, .file, .symlink, .alias, .virtual, .archiveEntry:
            break
        }

        var found = Set<Kind>()
        if itemKind == .symlink || itemKind == .alias { found.insert(.link) }
        if let type {
            for (kind, identifiers) in conformanceTable where identifiers.contains(where: { conforms(type, to: $0) }) {
                found.insert(kind)
            }
            if type.conforms(to: .movie) || type.conforms(to: .video) {
                found.insert(.movie)
                found.insert(.video)
            }
            if type.conforms(to: .audio) { found.insert(.music) }
            if type.conforms(to: .unixExecutable), isExecutable { found.insert(.program) }
        }
        for (kind, extensions) in extensionTable where extensions.contains(ext) {
            found.insert(kind)
        }
        // Recorded TV is video, as in the Windows kind map ("tv;video"), also where macOS declares
        // no movie type for .wtv or .dvr-ms (the system's .wtv type exists only on some installations).
        if found.contains(.recordedTV) {
            found.insert(.movie)
            found.insert(.video)
        }
        if itemKind == .file, isExecutable, ext.isEmpty, type == nil { found.insert(.program) }
        // A playlist is never Music, even when its type conforms to public.audio.
        if found.contains(.playlist) { found.remove(.music) }
        // Document is the generic kind of text-based formats; more specific kinds win (playlists,
        // feeds and scripts are text files too).
        if found.isDisjoint(with: moreSpecificThanDocument), let type, isDocument(type) {
            found.insert(.document)
        }
        if !found.isDisjoint(with: [.email, .contact, .calendar, .instantMessage]) { found.insert(.communication) }
        if found.isEmpty { return [.unknown] }
        return Kind.allCases.filter { found.contains($0) }
    }

    /// The primary kind (first match in ``primaryPriority``); kinds outside the priority list
    /// (Feed, Journal, Instant Message, Recorded TV) are their own primary kind.
    public static func primaryKind(of kinds: [Kind]) -> Kind {
        for kind in primaryPriority where kinds.contains(kind) { return kind }
        return kinds.first ?? .unknown
    }

    /// The primary kind of an item.
    public static func primaryKind(for item: FileItem) -> Kind { primaryKind(of: kinds(for: item)) }

    /// Whether an item has `kind` among its kinds (multi-valued `kind:` matching).
    public static func matches(_ item: FileItem, kind: Kind) -> Bool {
        if kind.hasNoMacEquivalent { return false }
        return kinds(for: item).contains(kind)
    }

    // MARK: - AQS values

    /// Resolves a `kind:` value in the current UI language (see
    /// ``kind(forAQSValue:language:)``).
    public static func kind(forAQSValue value: String) -> AQSValue? {
        kind(forAQSValue: value, language: .current)
    }

    /// Resolves a `kind:` value through the AQS value words of ``AQSKeywordTable``: the English
    /// identifiers, labels and aliases of SRCH-051 (`docs`, `pics`, `im`, `meetings`, `other` …)
    /// always, the German words with German UI, and `everything` / `item` (`alles`) for every
    /// item. Case, spaces, hyphens and underscores are ignored.
    public static func kind(forAQSValue value: String, language: AQSKeywordTable.Language) -> AQSValue? {
        guard !AQSKeywordTable.normalizedValue(value).isEmpty else { return nil }
        if AQSKeywordTable.isEverythingKind(value, language: language) { return .everything }
        return AQSKeywordTable.kind(forValue: value, language: language).map(AQSValue.kind)
    }

    /// The content type identifiers of a kind, for Spotlight `kMDItemContentTypeTree` predicates.
    /// Kinds matched only by extension return an empty list (see ``fileExtensions(for:)``).
    public static func contentTypeIdentifiers(for kind: Kind) -> [String] {
        switch kind {
        case .communication:
            contentTypeIdentifiers(for: .email) + contentTypeIdentifiers(for: .contact)
                + contentTypeIdentifiers(for: .calendar) + contentTypeIdentifiers(for: .instantMessage)
        case .document:
            ["public.text", "public.composite-content", "com.adobe.pdf", "public.presentation", "public.spreadsheet",
             "org.openxmlformats.wordprocessingml.document", "com.microsoft.word.doc", "org.idpf.epub-container"]
        case .folder: ["public.folder", "public.volume"]
        case .movie: ["public.movie"]
        case .video: ["public.movie", "public.video"]
        case .music: ["public.audio"]
        case .program:
            ["com.apple.application-bundle", "com.apple.application", "public.unix-executable", "public.shell-script",
             "com.apple.applescript.script"]
        case .game, .note, .task, .webHistory, .unknown: []
        default:
            conformanceTable.first { $0.kind == kind }?.identifiers ?? []
        }
    }

    /// File name extensions that map to a kind by extension (SRCH-051 table), for Spotlight
    /// `kMDItemFSName` predicates next to ``contentTypeIdentifiers(for:)``; the crawler uses the
    /// same table.
    public static func fileExtensions(for kind: Kind) -> [String] {
        if kind == .communication {
            return [Kind.email, .contact, .calendar, .instantMessage].flatMap(fileExtensions(for:))
        }
        return extensionTable.first { $0.kind == kind }?.extensions ?? []
    }

    // MARK: - Helpers

    /// Whether `type` is or conforms to the type with `identifier` (also when the identifier is
    /// not declared on this Mac).
    static func conforms(_ type: UTType, to identifier: String) -> Bool {
        if type.identifier == identifier { return true }
        if let other = UTType(identifier), type.conforms(to: other) { return true }
        return type.supertypes.contains { $0.identifier == identifier }
    }

    private static func isDocument(_ type: UTType) -> Bool {
        if type.conforms(to: .text) || type.conforms(to: .compositeContent) || type.conforms(to: .pdf)
            || type.conforms(to: .presentation) || type.conforms(to: .spreadsheet) {
            return true
        }
        let prefixes = [
            "org.openxmlformats.", "com.microsoft.word.", "com.microsoft.excel.", "com.microsoft.powerpoint.",
            "org.oasis-open.opendocument.", "com.apple.iwork.",
        ]
        let identifiers = [type.identifier] + type.supertypes.map(\.identifier)
        if identifiers.contains(where: { identifier in prefixes.contains { identifier.hasPrefix($0) } }) { return true }
        return conforms(type, to: "org.idpf.epub-container")
    }
}
