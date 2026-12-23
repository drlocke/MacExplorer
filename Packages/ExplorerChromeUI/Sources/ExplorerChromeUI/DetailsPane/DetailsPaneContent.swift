import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation
import UniformTypeIdentifiers

/// What the details pane shows (PANE-070 … PANE-079, DEV-124): a value built by
/// ``DetailsPaneModel`` from the selection, the item family's property lists (Appendix C
/// §C.2.4) and the loaded values; ``DetailsPaneView`` renders it.
public nonisolated struct DetailsPaneContent: Hashable, Sendable {
    /// What is selected.
    public enum Mode: Hashable, Sendable {
        /// Nothing: the current folder, its item count and free space (PANE-077).
        case nothingSelected
        /// One item.
        case single
        /// Several items (PANE-076).
        case multiple
        /// A volume (PANE-078).
        case volume
        /// No tab.
        case empty
    }

    /// The header: thumbnail, name, subtitle (PANE-070).
    public struct Header: Hashable, Sendable {
        /// The name (with the extension unless hidden) or "3 items selected".
        public var title: String
        /// "type · size", the folder's item count, the selection's size.
        public var subtitle: String?
        /// The items whose thumbnails the header shows (one, or up to three as a fan).
        public var items: [FileItem]
        /// The symbol of a virtual location (Home, This Mac …).
        public var symbolName: String?
        /// Whether a double-click on the name renames the item.
        public var canRename: Bool
    }

    /// A value of a row.
    public enum Value: Hashable, Sendable {
        /// Plain, selectable text.
        case text(String)
        /// A path that navigates the tab (Location, Original Location).
        case location(String, Location)
        /// Finder tags (dots and names).
        case tags([FinderTag])
        /// 0 … 5 stars.
        case rating(Int)
        /// "Calculating…" while a size is computed.
        case calculating
        /// The "Calculate" link of folders on network volumes (D-48).
        case calculate
        /// "Multiple values" of a multiple selection.
        case multipleValues
        /// The capacity bar of a volume.
        case capacity(CapacityBarModel)
    }

    /// A label/value row.
    public struct Row: Hashable, Sendable, Identifiable {
        /// The identity (the property key or a fixed name).
        public var id: String
        /// The property, when the row shows one.
        public var key: PropertyKey?
        /// The label.
        public var label: String
        /// The value.
        public var value: Value
        /// Whether the value can be edited in place (PANE-075).
        public var isEditable: Bool
        /// The placeholder of an empty editable value ("Add a tag").
        public var placeholder: String?

        /// A row.
        public init(id: String, key: PropertyKey? = nil, label: String, value: Value, isEditable: Bool = false, placeholder: String? = nil) {
            self.id = id
            self.key = key
            self.label = label
            self.value = value
            self.isEditable = isEditable
            self.placeholder = placeholder
        }

        /// The text of the value (copying, VoiceOver).
        public var valueText: String {
            switch value {
            case .text(let text), .location(let text, _): text
            case .tags(let tags): tags.map(\.name).joined(separator: ValueFormatter.listSeparator)
            case .rating(let stars): ValueFormatter(options: .init(locale: LocalizationOverride.formattingLocale)).ratingString(stars)
            case .calculating: loc("detailsPane.value.calculating")
            case .calculate: loc("detailsPane.value.calculate")
            case .multipleValues: loc("detailsPane.value.multiple")
            case .capacity(let model): model.text
            }
        }

        /// "Label: value", what the row's Copy item copies (PANE-071).
        public var copyText: String { loc("detailsPane.copy.row \(label) \(valueText)") }
    }

    /// A section with a heading.
    public struct Section: Hashable, Sendable, Identifiable {
        /// The identity.
        public var id: String
        /// The heading.
        public var title: String
        /// The rows.
        public var rows: [Row]
    }

    /// A button of the header or a section.
    public struct Action: Hashable, Sendable, Identifiable {
        /// The command.
        public var command: CommandID
        /// The title.
        public var title: String
        /// Whether it can run.
        public var isEnabled: Bool
        /// "Title (shortcut)" with the effective shortcut.
        public var toolTip: String?
        public var id: String { command.rawValue }

        /// An action.
        public init(command: CommandID, title: String, isEnabled: Bool, toolTip: String? = nil) {
            self.command = command
            self.title = title
            self.isEnabled = isEnabled
            self.toolTip = toolTip
        }
    }

    /// A related item (PANE-073).
    public struct Related: Hashable, Sendable, Identifiable {
        /// The item.
        public var item: FileItem
        /// The name shown.
        public var title: String
        public var id: ItemID { item.id }
    }

    /// What is selected.
    public var mode: Mode
    /// The header.
    public var header: Header
    /// The sections in display order.
    public var sections: [Section]
    /// The buttons below the header.
    public var actions: [Action]
    /// The sharing status line (PANE-074).
    public var sharingStatus: String?
    /// The related items.
    public var related: [Related]
    /// The "Open Original Email" link of a Mail attachment.
    public var originalEmail: URL?
    /// "Matched in: Name, Contents" for a search result (SRCH-099, SRCH-108), `nil` elsewhere.
    public var matchedIn: String? = nil
    /// What it means that the item is only in the cloud (DEV-213), `nil` for items on this Mac.
    public var cloudNote: String? = nil

    /// The content without a selection or tab.
    public static let empty = DetailsPaneContent(mode: .empty, header: Header(title: "", subtitle: nil, items: [], symbolName: nil, canRename: false),
                                                 sections: [], actions: [], sharingStatus: nil, related: [], originalEmail: nil)

    /// Every row in order (tests, VoiceOver rotor).
    public var rows: [Row] { sections.flatMap(\.rows) }

    /// The row of a property.
    public func row(for key: PropertyKey) -> Row? { rows.first { $0.key == key } }

    /// The section of an identity.
    public func section(_ id: String) -> Section? { sections.first { $0.id == id } }
}

/// A pending edit of an editable property (PANE-075, PANE-076).
public nonisolated enum DetailsPaneEdit: Hashable, Sendable {
    /// A text property (comments, title, subject).
    case text(String)
    /// A list property (authors, keywords) entered as "a; b".
    case list([String])
    /// Finder tags.
    case tags([FinderTag])
    /// 0 … 5 stars.
    case rating(Int)
}

/// The editable properties of the details pane and how an edit becomes a property change.
nonisolated enum DetailsPaneEditing {
    /// The keys the pane edits in place, in their writer families (D-24, D-25, D-26): Finder
    /// tags and comments, rating, document metadata, the date taken and GPS position of images,
    /// and the M4A/MP3 audio fields (PANE-075).
    static let editableKeys: [PropertyKey] = [
        .tags, .comments, .rating, .title, .subject, .authors, .keywords, .dateTaken, .latitude, .longitude,
        .artist, .albumArtist, .album, .year, .track, .genre, .composer,
    ]

    /// The keys that only a single selection edits (a position belongs to one picture).
    static let singleItemKeys: Set<PropertyKey> = [.latitude, .longitude]

    /// The list keys, entered as "a; b".
    static let listKeys: Set<PropertyKey> = [.authors, .keywords, .artist, .composer]

    /// Whether an item's key is editable: the key has a writer the pane supports and the item
    /// is a real file on a writable volume (not locked, not in an archive, not virtual).
    static func isEditable(_ key: PropertyKey, item: FileItem, isReadOnlyVolume: Bool) -> Bool {
        guard editableKeys.contains(key), !isReadOnlyVolume, item.archivePath == nil, item.kind != .virtual, !VirtualItems.isVirtual(item),
              item.kind != .volume, !item.flags.contains(.locked), let writer = PropertyCatalog.descriptor(for: key)?.writer else { return false }
        switch writer {
        case .finderTags, .finderComment: return true
        case .rating:
            return item.kind == .file
        case .documentMetadata:
            // Title, subject, authors and keywords: PDF and images (PDFKit, ImageIO) and OOXML
            // documents (core properties, P2); the title of M4A and MP3 files is an audio tag.
            guard item.kind == .file, let type = itemType(item) else { return false }
            if type.conforms(to: .pdf) || type.conforms(to: .image) || isOOXML(type) { return true }
            return key == .title && isTaggedAudio(type)
        case .imageDate, .imageLocation:
            // EXIF date and GPS of images (ImageIO).
            guard item.kind == .file, let type = itemType(item) else { return false }
            return type.conforms(to: .image)
        case .audioMetadata:
            // The tags of M4A (AVFoundation) and MP3 files (ID3v2.4).
            guard item.kind == .file, let type = itemType(item) else { return false }
            return isTaggedAudio(type)
        default:
            return false
        }
    }

    private static func itemType(_ item: FileItem) -> UTType? {
        item.contentType ?? UTType(filenameExtension: item.fileExtension)
    }

    /// M4A and MP3 files, whose tags the audio writers change.
    private static func isTaggedAudio(_ type: UTType) -> Bool {
        type.conforms(to: .mpeg4Audio) || type.conforms(to: .mp3) || type.conforms(to: .appleProtectedMPEG4Audio)
    }

    /// Word, Excel and PowerPoint documents (Office Open XML core properties).
    private static func isOOXML(_ type: UTType) -> Bool {
        type.identifier.hasPrefix("org.openxmlformats.")
    }

    /// The date of a typed Date taken: the locale's short and medium date and time styles, the
    /// D-22 numeric form and ISO 8601; `nil` for text that is no date.
    static func date(from text: String, locale: Locale) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.isLenient = true
        for (date, time) in [(DateFormatter.Style.short, DateFormatter.Style.short), (.medium, .short), (.short, .none), (.medium, .none),
                             (.short, .medium), (.long, .short), (.long, .none)] {
            formatter.dateStyle = date
            formatter.timeStyle = time
            if let parsed = formatter.date(from: trimmed) { return parsed }
        }
        formatter.isLenient = false
        for format in ["dd.MM.yyyy HH:mm", "dd.MM.yyyy", "yyyy-MM-dd HH:mm", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd", "MM/dd/yyyy HH:mm", "MM/dd/yyyy"] { // lint:allow parsing typed dates: fallbacks after the locale's styles (D-22, ISO 8601)
            formatter.dateFormat = format // lint:allow parsing typed dates: fallbacks after the locale's styles (D-22, ISO 8601)
            if let parsed = formatter.date(from: trimmed) { return parsed }
        }
        return nil
    }

    /// A typed coordinate in degrees ("48.137", "48,137" in German); `nil` for other text.
    static func degrees(from text: String, locale: Locale) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "°", with: "")
        guard !trimmed.isEmpty else { return nil }
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        if let number = formatter.number(from: trimmed) { return number.doubleValue }
        return Double(trimmed.replacingOccurrences(of: ",", with: ".")) // lint:allow parsing a typed number after the locale's NumberFormatter failed
    }

    /// The placeholder of an empty editable value.
    static func placeholder(for key: PropertyKey) -> String? {
        switch key {
        case .tags: loc("detailsPane.placeholder.tags")
        case .comments: loc("detailsPane.placeholder.comments")
        case .title: loc("detailsPane.placeholder.title")
        case .authors: loc("detailsPane.placeholder.authors")
        case .subject: loc("detailsPane.placeholder.subject")
        case .keywords: loc("detailsPane.placeholder.keywords")
        default: nil
        }
    }

    /// The edit of a key from typed text.
    static func edit(for key: PropertyKey, text: String, knownTags: [FinderTag]) -> DetailsPaneEdit {
        switch key {
        case .tags:
            let names = text.split(whereSeparator: { $0 == "," || $0 == ";" }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            return .tags(names.map { name in
                knownTags.first { $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame } ?? FinderTag(name: name, color: .none)
            })
        case let key where listKeys.contains(key):
            return .list(text.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
        default:
            return .text(text)
        }
    }

    /// Why an edit cannot be written: the typed value of a date, number or coordinate is not
    /// valid (`nil`: valid).
    static func invalidValue(of edit: DetailsPaneEdit, for key: PropertyKey, locale: Locale) -> String? {
        guard case .text(let text) = edit else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        switch key {
        case .dateTaken: return date(from: trimmed, locale: locale) == nil ? trimmed : nil
        case .latitude:
            guard let value = degrees(from: trimmed, locale: locale), (-90...90).contains(value) else { return trimmed }
            return nil
        case .longitude:
            guard let value = degrees(from: trimmed, locale: locale), (-180...180).contains(value) else { return trimmed }
            return nil
        case .year:
            guard let year = Int(trimmed), (1...9_999).contains(year) else { return trimmed }
            return nil
        case .track:
            let number = trimmed.split(separator: "/").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            return Int(number).map { $0 > 0 } == true ? nil : trimmed
        default:
            return nil
        }
    }
}
