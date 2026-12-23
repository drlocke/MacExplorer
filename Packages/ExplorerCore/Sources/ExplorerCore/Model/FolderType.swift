import Foundation

/// The Windows folder type templates ("Optimize this folder for"). Each template has its own
/// default layout, columns, sort order and grouping (Appendix B §B.4, Appendix C §C.2.1).
/// Virtual locations use their own template keys so their view records stay separate (D-66).
///
/// The raw values are the `FolderType` raw values of Appendix B §B.4.2 and are persisted in view
/// settings; ``tagView`` keeps its Swift name but stores the B.4.2 spelling `tagResults` (the
/// older spelling `tagView` is still accepted when decoding).
public enum FolderType: String, Codable, Sendable, CaseIterable {
    /// General items / Allgemeine Objekte (the default template).
    case generalItems
    /// Documents / Dokumente.
    case documents
    /// Pictures / Bilder.
    case pictures
    /// Music / Musik.
    case music
    /// Videos / Videos.
    case videos
    /// Downloads: fixed for `~/Downloads` (Date modified ↓, grouped by Date modified ↓, VIEW-058);
    /// not selectable in Properties ▸ Customize.
    case downloads
    // Virtual locations (view records keyed by folder type, D-66).
    /// Home (a fixed page without view settings).
    case home
    /// This Mac ("This PC").
    case thisMac
    /// Network.
    case network
    /// The share list of a network host.
    case networkHost
    /// Trash (Recycle Bin).
    case trash
    /// The Libraries root.
    case libraries
    /// Gallery (a fixed page without view settings).
    case gallery
    /// Search results.
    case searchResults
    /// Tag views (SEARCH-G008). The raw value is the B.4.2 spelling `tagResults`.
    case tagView = "tagResults"
    /// A compressed folder browsed as a folder.
    case archive
    /// A camera or phone browsed over PTP (DEV-028).
    case device
    /// The All Tags folder: one item per tag with Name, Colour and Items (MAC-G020). The view
    /// record is keyed by this type (D-66).
    case allTags
    /// A disk space analysis by folder (DEV-206).
    case storage
    /// The largest files of a disk space analysis (DEV-207).
    case largestFiles
    /// The duplicate files of a disk space analysis (DEV-208).
    case duplicates

    /// The five templates a user can pick in Properties ▸ Customize.
    public static let userSelectable: [FolderType] = [.generalItems, .documents, .pictures, .music, .videos]

    /// The raw value this type was stored under before `tagView` adopted the B.4.2 spelling.
    static let legacyRawValues: [String: FolderType] = ["tagView": .tagView]

    /// The folder type of a stored raw value. Accepts the B.4.2 raw values and the legacy
    /// spelling `tagView`; `nil` for unknown values.
    public init?(rawValue: String) {
        switch rawValue {
        case "generalItems": self = .generalItems
        case "documents": self = .documents
        case "pictures": self = .pictures
        case "music": self = .music
        case "videos": self = .videos
        case "downloads": self = .downloads
        case "home": self = .home
        case "thisMac": self = .thisMac
        case "network": self = .network
        case "networkHost": self = .networkHost
        case "trash": self = .trash
        case "libraries": self = .libraries
        case "gallery": self = .gallery
        case "searchResults": self = .searchResults
        case "tagResults": self = .tagView
        case "archive": self = .archive
        case "device": self = .device
        case "allTags": self = .allTags
        case "storage": self = .storage
        case "largestFiles": self = .largestFiles
        case "duplicates": self = .duplicates
        default:
            guard let legacy = Self.legacyRawValues[rawValue] else { return nil }
            self = legacy
        }
    }

    /// Whether the user can pick the type in Properties ▸ Customize (VIEW-071).
    public var isUserSelectable: Bool { Self.userSelectable.contains(self) }

    /// The entry Properties ▸ Customize "Optimize this folder for" shows: the type itself when the
    /// user can choose it, otherwise General items (Downloads and the virtual locations).
    public var optimizeForChoice: FolderType { isUserSelectable ? self : .generalItems }
}

extension StorageView.Mode {
    /// The folder type whose view record stores the columns and the order of the page.
    public var folderType: FolderType {
        switch self {
        case .folders: .storage
        case .largestFiles: .largestFiles
        case .duplicates: .duplicates
        }
    }
}

/// The state of one column filter (Details view header dropdown): the property and the bucket
/// identifiers the user checked. An empty selection means "not filtered".
///
/// Bucket identifiers are the stable ``GroupBucket/id`` strings of the grouping and filter logic
/// (Appendix C §C.3), for example `"date.today"`, `"size.small"`, `"kind.picture"`,
/// `"rating.unrated"`, `"type:<folded type text>"` (`"type:png image"`) and the name ranges
/// `"name.0-9"`, `"name.a-h"`, `"name.i-p"`, `"name.q-z"`, `"name.script.<ISO 15924 code>"`
/// (`"name.script.Cyrl"`) and `"name.other"`.
public struct ColumnFilterSelection: Hashable, Codable, Sendable {
    /// The filtered property.
    public var key: PropertyKey
    /// The checked bucket identifiers.
    public var selectedBuckets: Set<String>

    /// A filter of `key` with the given checked buckets (none = not filtered).
    public init(key: PropertyKey, selectedBuckets: Set<String> = []) {
        self.key = key
        self.selectedBuckets = selectedBuckets
    }

    /// Whether any bucket is checked, so the column is filtered.
    public var isActive: Bool { !selectedBuckets.isEmpty }
}
