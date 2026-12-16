import ExplorerCore
import Foundation

/// The properties the `PropertyWriter` can change (D-26, Appendix C "Edit" column). The raw
/// values are the keys of the undo values (`UndoRecord.Item.metadataBefore`); where Appendix C
/// has a property key, it is used.
public enum PropertyField: String, Hashable, Codable, Sendable, CaseIterable {
    // Finder and file-system metadata
    case tags
    /// The Finder comment (D-25, D-51).
    case finderComment = "comments"
    case rating
    case hidden = "attributes.hidden"
    case locked = "attributes.locked"
    case extensionHidden = "attributes.extensionHidden"
    case stationery = "attributes.stationery"
    case excludedFromBackup = "attributes.excludedFromBackup"
    case quarantine = "attributes.quarantine"
    case pinned = "attributes.pinned"
    /// "Allow Spotlight to index this folder" (`.metadata_never_index`, PANE-115).
    case spotlightIndexing = "attributes.spotlightIndexing"
    case dateCreated
    case dateModified
    case whereFrom
    case dateDownloaded
    // Embedded document metadata
    case title
    case subject
    case authors
    case keywords
    case categories
    case dateTaken
    case location
    case orientation
    case cameraMaker
    case cameraModel
    case cameraSerialNumber
    // Audio
    case artist
    case album
    case albumArtist
    case year
    case track
    case genre
    case composer

    /// The Appendix C property key of the field, where one exists.
    public var propertyKey: PropertyKey? {
        switch self {
        case .tags: .tags
        case .finderComment: .comments
        case .rating: .rating
        case .dateCreated: .dateCreated
        case .dateModified: .dateModified
        case .whereFrom: .whereFrom
        case .dateDownloaded: .dateDownloaded
        case .title: .title
        case .subject: .subject
        case .authors: .authors
        case .keywords: .keywords
        case .categories: .categories
        case .dateTaken: .dateTaken
        case .location: .latitude
        case .orientation: .orientation
        case .cameraMaker: .cameraMaker
        case .cameraModel: .cameraModel
        case .cameraSerialNumber: .cameraSerialNumber
        case .artist: .artist
        case .album: .album
        case .albumArtist: .albumArtist
        case .year: .year
        case .track: .track
        case .genre: .genre
        case .composer: .composer
        case .hidden, .locked, .extensionHidden, .stationery, .excludedFromBackup, .quarantine, .pinned, .spotlightIndexing: .attributes
        }
    }

    /// Whether the field is a flag of the item (an attribute change, PANE-136).
    public var isAttribute: Bool {
        switch self {
        case .hidden, .locked, .extensionHidden, .stationery, .excludedFromBackup, .quarantine, .pinned, .spotlightIndexing: true
        default: false
        }
    }
}

/// A GPS position (EXIF GPS, PANE-128).
public struct GPSLocation: Hashable, Codable, Sendable {
    /// Degrees, north positive.
    public var latitude: Double
    /// Degrees, east positive.
    public var longitude: Double
    /// Metres above sea level.
    public var altitude: Double?

    public init(latitude: Double, longitude: Double, altitude: Double? = nil) {
        self.latitude = latitude
        self.longitude = longitude
        self.altitude = altitude
    }

    /// Whether the coordinates are valid.
    public var isValid: Bool {
        (-90...90).contains(latitude) && (-180...180).contains(longitude) && latitude.isFinite && longitude.isFinite
    }
}

/// A track number "n" or "n/m" (PANE-128).
public struct TrackNumber: Hashable, Codable, Sendable, CustomStringConvertible {
    public var number: Int
    public var total: Int?

    public init(number: Int, total: Int? = nil) {
        self.number = number
        self.total = total
    }

    /// Parses "n" or "n/m" (positive numbers, the total not below the number); `nil` otherwise.
    public init?(parsing text: String) {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: "/", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), let number = Int(parts[0].trimmingCharacters(in: .whitespaces)), number > 0 else { return nil }
        var total: Int?
        if parts.count == 2 {
            guard let value = Int(parts[1].trimmingCharacters(in: .whitespaces)), value >= number else { return nil }
            total = value
        }
        self.init(number: number, total: total)
    }

    /// "n" or "n/m".
    public var description: String { total.map { "\(number)/\($0)" } ?? "\(number)" }
}

/// Validation of edited values (PANE-128): Year is a number of up to four digits, # is "n" or
/// "n/m", ratings are 0–5 stars.
public enum PropertyValueValidation {
    /// A year of up to four digits (1…9999).
    public static func year(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard (1...4).contains(trimmed.count), trimmed.allSatisfy(\.isASCIIDigit), let value = Int(trimmed), value > 0 else { return nil }
        return value
    }

    /// A track number.
    public static func track(_ text: String) -> TrackNumber? { TrackNumber(parsing: text) }

    /// A star rating 0…5 (0 = unrated).
    public static func rating(_ stars: Int) -> Int? { (0...5).contains(stars) ? stars : nil }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}

/// One change of the `PropertyWriter` (D-26). Every change is atomic per file, undoable and
/// batchable for several files (PANE-075, PANE-076, PANE-128, PANE-143).
public enum PropertyChange: Hashable, Sendable {
    /// Replaces the Finder tags with exactly these tags and colors (D-24).
    case tags([FinderTag])
    /// Adds tags that are missing (drop on a tag, MAC-G021); tags the item already has (same
    /// name, case- and normalization-insensitive) keep their spelling and color.
    case addTags([FinderTag])
    /// Removes the tags with these names (case- and normalization-insensitive).
    case removeTags([String])
    /// Renames a tag on the item, keeping its position (MAC-G023); the new tag's color replaces
    /// the old one unless it is `.none`. An item that already has the new name ends with one.
    case renameTag(from: String, to: FinderTag)
    /// Changes the color of the tag with this name, if the item has it (MAC-G023).
    case recolorTag(name: String, color: TagColor)
    /// The Finder comment; `nil` or empty removes it (D-25, D-51).
    case finderComment(String?)
    /// 0…5 stars; 0 or `nil` removes the rating.
    case rating(Int?)
    case hidden(Bool)
    case locked(Bool)
    case extensionHidden(Bool)
    case stationery(Bool)
    case excludedFromBackup(Bool)
    /// The `com.apple.quarantine` value; `nil` unblocks (DEV-169), data restores it.
    case quarantine(Data?)
    /// Always Keep on This Device (`com.apple.fileprovider.pinned#PX`, DEV-064).
    case pinned(Bool)
    /// Whether Spotlight may index a folder: `false` creates `.metadata_never_index` inside it,
    /// `true` removes that file (PANE-115; folders on volumes other than the startup volume).
    case spotlightIndexing(Bool)
    case dateCreated(Date)
    case dateModified(Date)
    /// The raw `kMDItemWhereFroms` attribute; `nil` removes it (PANE-129).
    case whereFrom(Data?)
    /// The raw `kMDItemDownloadedDate` attribute; `nil` removes it (PANE-129).
    case dateDownloaded(Data?)
    case title(String?)
    case subject(String?)
    case authors([String])
    case keywords([String])
    case categories([String])
    case dateTaken(Date?)
    case location(GPSLocation?)
    /// The EXIF orientation 1…8 (lossless rotation, DEV-145).
    case orientation(Int)
    case cameraMaker(String?)
    case cameraModel(String?)
    case cameraSerialNumber(String?)
    case artist([String])
    case album(String?)
    case albumArtist(String?)
    case year(Int?)
    case track(TrackNumber?)
    case genre(String?)
    case composer([String])

    /// The field the change writes.
    public var field: PropertyField {
        switch self {
        case .tags, .addTags, .removeTags, .renameTag, .recolorTag: .tags
        case .finderComment: .finderComment
        case .rating: .rating
        case .hidden: .hidden
        case .locked: .locked
        case .extensionHidden: .extensionHidden
        case .stationery: .stationery
        case .excludedFromBackup: .excludedFromBackup
        case .quarantine: .quarantine
        case .pinned: .pinned
        case .spotlightIndexing: .spotlightIndexing
        case .dateCreated: .dateCreated
        case .dateModified: .dateModified
        case .whereFrom: .whereFrom
        case .dateDownloaded: .dateDownloaded
        case .title: .title
        case .subject: .subject
        case .authors: .authors
        case .keywords: .keywords
        case .categories: .categories
        case .dateTaken: .dateTaken
        case .location: .location
        case .orientation: .orientation
        case .cameraMaker: .cameraMaker
        case .cameraModel: .cameraModel
        case .cameraSerialNumber: .cameraSerialNumber
        case .artist: .artist
        case .album: .album
        case .albumArtist: .albumArtist
        case .year: .year
        case .track: .track
        case .genre: .genre
        case .composer: .composer
        }
    }

    /// Checks the value (PANE-128): ratings 0–5, years 1–9999, valid GPS, orientation 1–8.
    public func validate() throws(ExplorerError) {
        switch self {
        case .rating(let stars?) where !(0...5).contains(stars):
            throw ExplorerError(.unsupported, itemName: String(stars))
        case .year(let year?) where !(1...9_999).contains(year):
            throw ExplorerError(.unsupported, itemName: String(year))
        case .location(let location?) where !location.isValid:
            throw ExplorerError(.unsupported, itemName: "\(location.latitude), \(location.longitude)")
        case .orientation(let value) where !(1...8).contains(value):
            throw ExplorerError(.unsupported, itemName: String(value))
        case .track(let track?) where track.number <= 0 || (track.total.map { $0 < track.number } ?? false):
            throw ExplorerError(.unsupported, itemName: track.description)
        default:
            break
        }
    }

    // MARK: Undo values

    /// The change as an undo value (`UndoRecord.Item.metadataBefore/After`), keyed by ``field``.
    public var settingValue: SettingValue {
        func string(_ value: String?) -> SettingValue { value.map { .string($0) } ?? .null }
        func strings(_ values: [String]) -> SettingValue { .array(values.map { .string($0) }) }
        func data(_ value: Data?) -> SettingValue { value.map { .string($0.base64EncodedString()) } ?? .null }
        func date(_ value: Date?) -> SettingValue { value.map { .double($0.timeIntervalSince1970) } ?? .null }
        switch self {
        case .tags(let tags), .addTags(let tags): return strings(tags.map(FinderTagCoding.encode))
        case .removeTags(let names): return strings(names)
        case .renameTag(_, let tag): return strings([FinderTagCoding.encode(tag)])
        case .recolorTag(let name, let color): return strings([FinderTagCoding.encode(FinderTag(name: name, color: color))])
        case .finderComment(let text), .title(let text), .subject(let text), .cameraMaker(let text), .cameraModel(let text),
             .cameraSerialNumber(let text), .album(let text), .albumArtist(let text), .genre(let text):
            return string(text)
        case .rating(let stars): return stars.map { .int($0) } ?? .null
        case .hidden(let value), .locked(let value), .extensionHidden(let value), .stationery(let value), .excludedFromBackup(let value),
             .pinned(let value), .spotlightIndexing(let value):
            return .bool(value)
        case .quarantine(let value), .whereFrom(let value), .dateDownloaded(let value): return data(value)
        case .dateCreated(let value), .dateModified(let value): return date(value)
        case .dateTaken(let value): return date(value)
        case .authors(let values), .keywords(let values), .categories(let values), .artist(let values), .composer(let values):
            return strings(values)
        case .location(let location):
            guard let location else { return .null }
            var object: [String: SettingValue] = ["latitude": .double(location.latitude), "longitude": .double(location.longitude)]
            if let altitude = location.altitude { object["altitude"] = .double(altitude) }
            return .object(object)
        case .orientation(let value): return .int(value)
        case .year(let year): return year.map { .int($0) } ?? .null
        case .track(let track): return track.map { .string($0.description) } ?? .null
        }
    }

    /// Rebuilds a change from its undo value; `nil` for unknown keys or malformed values.
    public init?(field: PropertyField, settingValue value: SettingValue) {
        func string() -> String?? {
            if value.isNull { return .some(nil) }
            return value.stringValue.map { .some($0) }
        }
        func strings() -> [String]? { value.arrayValue?.compactMap(\.stringValue) }
        func data() -> Data?? {
            if value.isNull { return .some(nil) }
            return value.stringValue.flatMap { Data(base64Encoded: $0) }.map { .some($0) }
        }
        func date() -> Date?? {
            if value.isNull { return .some(nil) }
            return value.doubleValue.map { .some(Date(timeIntervalSince1970: $0)) }
        }
        switch field {
        case .tags: guard let tags = strings() else { return nil }; self = .tags(tags.map(FinderTagCoding.decode))
        case .finderComment: guard let text = string() else { return nil }; self = .finderComment(text)
        case .rating: self = .rating(value.intValue)
        case .hidden: guard let flag = value.boolValue else { return nil }; self = .hidden(flag)
        case .locked: guard let flag = value.boolValue else { return nil }; self = .locked(flag)
        case .extensionHidden: guard let flag = value.boolValue else { return nil }; self = .extensionHidden(flag)
        case .stationery: guard let flag = value.boolValue else { return nil }; self = .stationery(flag)
        case .excludedFromBackup: guard let flag = value.boolValue else { return nil }; self = .excludedFromBackup(flag)
        case .pinned: guard let flag = value.boolValue else { return nil }; self = .pinned(flag)
        case .spotlightIndexing: guard let flag = value.boolValue else { return nil }; self = .spotlightIndexing(flag)
        case .quarantine: guard let raw = data() else { return nil }; self = .quarantine(raw)
        case .whereFrom: guard let raw = data() else { return nil }; self = .whereFrom(raw)
        case .dateDownloaded: guard let raw = data() else { return nil }; self = .dateDownloaded(raw)
        case .dateCreated: guard let when = date(), let when else { return nil }; self = .dateCreated(when)
        case .dateModified: guard let when = date(), let when else { return nil }; self = .dateModified(when)
        case .title: guard let text = string() else { return nil }; self = .title(text)
        case .subject: guard let text = string() else { return nil }; self = .subject(text)
        case .authors: guard let values = strings() else { return nil }; self = .authors(values)
        case .keywords: guard let values = strings() else { return nil }; self = .keywords(values)
        case .categories: guard let values = strings() else { return nil }; self = .categories(values)
        case .dateTaken: guard let when = date() else { return nil }; self = .dateTaken(when)
        case .location:
            if value.isNull { self = .location(nil); return }
            guard let object = value.objectValue, let latitude = object["latitude"]?.doubleValue,
                  let longitude = object["longitude"]?.doubleValue else { return nil }
            self = .location(GPSLocation(latitude: latitude, longitude: longitude, altitude: object["altitude"]?.doubleValue))
        case .orientation: guard let orientation = value.intValue else { return nil }; self = .orientation(orientation)
        case .cameraMaker: guard let text = string() else { return nil }; self = .cameraMaker(text)
        case .cameraModel: guard let text = string() else { return nil }; self = .cameraModel(text)
        case .cameraSerialNumber: guard let text = string() else { return nil }; self = .cameraSerialNumber(text)
        case .artist: guard let values = strings() else { return nil }; self = .artist(values)
        case .album: guard let text = string() else { return nil }; self = .album(text)
        case .albumArtist: guard let text = string() else { return nil }; self = .albumArtist(text)
        case .year: self = .year(value.intValue)
        case .track: self = .track(value.stringValue.flatMap(TrackNumber.init(parsing:)))
        case .genre: guard let text = string() else { return nil }; self = .genre(text)
        case .composer: guard let values = strings() else { return nil }; self = .composer(values)
        }
    }

    /// Rebuilds the changes of undo values (unknown keys are ignored).
    public static func changes(fromUndoValues values: [String: SettingValue]) -> [PropertyChange] {
        values.sorted { $0.key < $1.key }.compactMap { key, value in
            PropertyField(rawValue: key).flatMap { PropertyChange(field: $0, settingValue: value) }
        }
    }

    /// Undo values of changes (keyed by field).
    public static func undoValues(_ changes: [PropertyChange]) -> [String: SettingValue] {
        Dictionary(changes.map { ($0.field.rawValue, $0.settingValue) }, uniquingKeysWith: { _, last in last })
    }
}

/// The stored form of a Finder tag in `com.apple.metadata:_kMDItemUserTags` and in undo values:
/// "Name\n<color number>", as the system writes it ("\n0" without color; TagColor raw values are
/// Finder's label numbers). Values without a numeric suffix are a bare name.
enum FinderTagCoding {
    /// "Name\n<number>" (Core's ``FinderTag/userTagsEntry``).
    static func encode(_ tag: FinderTag) -> String {
        tag.userTagsEntry
    }

    /// Decodes "Name\n<number>" (unknown numbers become `.none`) or a bare "Name" (Core's
    /// ``FinderTag/init(userTagsEntry:)``).
    static func decode(_ text: String) -> FinderTag {
        FinderTag(userTagsEntry: text)
    }
}
