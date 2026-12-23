import Foundation

/// The complete description of one property of Appendix C §C.1 (one row of the property table).
///
/// A descriptor tells every surface how to treat a `PropertyKey`: its localized title, value
/// type, where the value comes from (in precedence order), its default column width and
/// alignment, whether it can be sorted, grouped and filtered (and with which bucket kind), how
/// Advanced Query Syntax addresses it, whether it can be edited and where it appears in the
/// details pane and in Properties. Descriptors are immutable values owned by `PropertyCatalog`.
public struct PropertyDescriptor: Sendable, Hashable, Identifiable {
    /// The property key (the raw value is persisted in view settings and never renamed).
    public let key: PropertyKey
    /// The String Catalog key of the column title (`property.<key>.title`).
    public let titleKey: String
    /// Catalog keys of the title variants ("Item type" in the Trash, "Location" in the details pane).
    public let titleVariantKeys: [PropertyTitleVariant: String]
    /// The value type (drives formatting, comparison and AQS value parsing).
    public let valueType: PropertyValueType
    /// Whether an item can carry several values at once (lists and the multi-valued `kind`).
    public let isMultiValued: Bool
    /// The cost tier of the first source (C.0.3); decides when the value is loaded.
    public let tier: MetadataTier
    /// Where the value comes from, in precedence order (first non-empty value wins).
    public let sources: [PropertySource]
    /// The locations whose items can carry the property (C.0.5).
    public let scope: PropertyScope
    /// The default column width in points (Choose Details accepts 20–2000 pt), wide enough for
    /// the formatted values at the default Details font (``PropertyCatalog/measuredDefaultWidths``).
    public private(set) var defaultWidth: Double
    /// The column alignment.
    public let alignment: PropertyAlignment
    /// The direction of the first header click (`↑` ascending, `↓` descending).
    public let defaultSortAscending: Bool
    /// Whether the property can be a sort key (`↑`/`↓` in `S·G·F`).
    public let isSortable: Bool
    /// Whether the property can be a Group By key (`G`).
    public let isGroupable: Bool
    /// Whether the column header offers a filter (`F`).
    public let isFilterable: Bool
    /// The group and filter bucket kind (C.3), `nil` when the property has no buckets.
    public let bucketKind: BucketKind?
    /// Further bucket kinds the property offers (calendar months and days for photo dates).
    public let additionalBucketKinds: [BucketKind]
    /// A transformation applied to the value before it is bucketed (for example the host of the
    /// first URL of `whereFrom`).
    public let bucketValueTransform: BucketValueTransform?
    /// The Windows canonical property name ("System.Size"), if Windows has one.
    public let canonicalName: String?
    /// Whether the canonical name is marked "(verify)" in Appendix C (open issue 19).
    public let isCanonicalNameUnverified: Bool
    /// Explicit English AQS keywords (they resolve in every UI language). Catalog descriptors take
    /// them from ``AQSKeywordTable``, the single source of AQS aliases.
    public let aqsAliases: [String]
    /// The String Catalog key of a comma-separated keyword list, only for descriptors built outside
    /// the catalog (see ``aqsAliasesKey``).
    private let customAliasesKey: String?
    /// Whether the AQS keywords are a MacExplorer extension without a Windows equivalent.
    public let isAQSExtension: Bool
    /// Spotlight attributes the Spotlight query compiler uses for this property.
    public let spotlightAttributes: [String]
    /// The writer job that edits the value, `nil` when the property is read-only.
    public let writer: PropertyWriterID?
    /// Sections of the details pane that show the property (C.0.4).
    public let detailsPaneSections: [DetailsPaneSection]
    /// Headings of Properties ▸ Details that show the property (C.0.4).
    public let propertiesSections: [PropertiesDetailsSection]
    /// The Properties ▸ General row that shows the property, if any (`size`, `modified`, …).
    public let propertiesGeneralField: String?
    /// Whether Properties ▸ Security shows the property.
    public let isInPropertiesSecurity: Bool
    /// Whether *Choose Details* lists the property (false only for group keys such as `thisMacGroup`).
    public let inChooseDetails: Bool
    /// Whether the property is a MacExplorer extra that Windows does not have.
    public let isMacExtra: Bool
    /// Whether the German title was verified against German Windows (`*` in Appendix C = no).
    public let isGermanTitleVerified: Bool
    /// The declared value set of an enumeration property.
    public let enumeration: PropertyEnumeration?
    /// Feature IDs the row implements or depends on.
    public let featureIDs: [String]

    public var id: PropertyKey { key }

    /// The descriptor with another default column width.
    func withDefaultWidth(_ width: Double) -> PropertyDescriptor {
        var copy = self
        copy.defaultWidth = width
        return copy
    }

    /// A descriptor; the catalog table passes every value of its Appendix C row.
    public init(
        key: PropertyKey,
        titleKey: String,
        titleVariantKeys: [PropertyTitleVariant: String] = [:],
        valueType: PropertyValueType,
        isMultiValued: Bool = false,
        tier: MetadataTier,
        sources: [PropertySource],
        scope: PropertyScope,
        defaultWidth: Double,
        alignment: PropertyAlignment,
        defaultSortAscending: Bool,
        isSortable: Bool,
        isGroupable: Bool,
        isFilterable: Bool,
        bucketKind: BucketKind?,
        additionalBucketKinds: [BucketKind] = [],
        bucketValueTransform: BucketValueTransform? = nil,
        canonicalName: String?,
        isCanonicalNameUnverified: Bool = false,
        aqsAliases: [String]? = nil,
        aqsAliasesKey: String? = nil,
        isAQSExtension: Bool = false,
        spotlightAttributes: [String] = [],
        writer: PropertyWriterID? = nil,
        detailsPaneSections: [DetailsPaneSection] = [],
        propertiesSections: [PropertiesDetailsSection] = [],
        propertiesGeneralField: String? = nil,
        isInPropertiesSecurity: Bool = false,
        inChooseDetails: Bool = true,
        isMacExtra: Bool = false,
        isGermanTitleVerified: Bool = true,
        enumeration: PropertyEnumeration? = nil,
        featureIDs: [String] = []
    ) {
        self.key = key
        self.titleKey = titleKey
        self.titleVariantKeys = titleVariantKeys
        self.valueType = valueType
        self.isMultiValued = isMultiValued
        self.tier = tier
        self.sources = sources
        self.scope = scope
        self.defaultWidth = defaultWidth
        self.alignment = alignment
        self.defaultSortAscending = defaultSortAscending
        self.isSortable = isSortable
        self.isGroupable = isGroupable
        self.isFilterable = isFilterable
        self.bucketKind = bucketKind
        self.additionalBucketKinds = additionalBucketKinds
        self.bucketValueTransform = bucketValueTransform
        self.canonicalName = canonicalName
        self.isCanonicalNameUnverified = isCanonicalNameUnverified
        self.aqsAliases = aqsAliases ?? AQSKeywordTable.explicitAliases(for: key, language: .english)
        self.customAliasesKey = aqsAliasesKey
        self.isAQSExtension = isAQSExtension
        self.spotlightAttributes = spotlightAttributes
        self.writer = writer
        self.detailsPaneSections = detailsPaneSections
        self.propertiesSections = propertiesSections
        self.propertiesGeneralField = propertiesGeneralField
        self.isInPropertiesSecurity = isInPropertiesSecurity
        self.inChooseDetails = inChooseDetails
        self.isMacExtra = isMacExtra
        self.isGermanTitleVerified = isGermanTitleVerified
        self.enumeration = enumeration
        self.featureIDs = featureIDs
    }

    /// The localized column title in the current UI language.
    public var title: String { locDynamic(titleKey) }

    /// The localized title for a surface; falls back to ``title`` when the property has no
    /// variant for that surface.
    public func title(in context: PropertyTitleContext) -> String {
        guard let variant = PropertyTitleVariant.variant(of: key, in: context), let variantKey = titleVariantKeys[variant] else {
            return title
        }
        return locDynamic(variantKey)
    }

    /// The explicit AQS keywords of the current UI language (English keywords included), from
    /// ``AQSKeywordTable``. Descriptors of keys without a keyword row (built outside the catalog)
    /// use ``aqsAliases`` and their custom keyword list.
    public var localizedAQSAliases: [String] {
        if AQSKeywordTable.hasPropertyRow(for: key) {
            return AQSKeywordTable.explicitAliases(for: key, language: .current)
        }
        var result = aqsAliases
        if let customAliasesKey {
            for alias in locDynamic(customAliasesKey).split(separator: ",") {
                let trimmed = alias.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty, !result.contains(trimmed) { result.append(trimmed) }
            }
        }
        return result
    }

    /// The String Catalog key of a localized keyword list. Catalog descriptors have none: their
    /// keywords are data in ``AQSKeywordTable`` (read them with ``localizedAQSAliases``).
    @available(*, deprecated, message: "AQS keywords are data in AQSKeywordTable; use localizedAQSAliases")
    public var aqsAliasesKey: String? { customAliasesKey }

    /// Whether the property can appear as a Details column.
    public var isColumn: Bool { inChooseDetails }

    /// Whether values of the property are loaded eagerly for every item (T0 and T1).
    public var isEager: Bool { tier == .t0 || tier == .t1 }
}

// MARK: - Supporting types

/// The value type of a property (Appendix C §C.0.1 **Type**).
public enum PropertyValueType: Hashable, Sendable {
    /// Text; compared with the natural string order.
    case string
    /// A POSIX path; compared component by component.
    case path
    /// A version string ("10.2"); compared numerically.
    case version
    /// A number with an optional unit.
    case number(PropertyUnit)
    /// A size in bytes.
    case size
    /// A date.
    case date
    /// A duration in seconds.
    case duration
    /// A star rating 0–5.
    case rating
    /// A value of a closed set, compared in declared order.
    case enumeration(PropertyEnumID)
    /// A multi-valued list of strings.
    case list
    /// Yes or No.
    case bool
    /// Pixel dimensions (width × height).
    case dimensions

    /// Whether values are numeric (numbers, sizes, durations): trailing alignment and monospaced digits.
    public var isNumeric: Bool {
        switch self {
        case .number, .size, .duration: true
        default: false
        }
    }
}

/// The unit of a numeric property.
public enum PropertyUnit: String, Hashable, Sendable, CaseIterable {
    /// A plain count, formatted with grouping ("1,234").
    case none
    /// A number shown without grouping separators (years, track numbers).
    case plain
    /// Pixels ("1920 pixels").
    case pixels
    /// Dots per inch.
    case dotsPerInch
    /// Seconds (exposure time "1/250 sec.").
    case seconds
    /// Exposure value steps ("+0.3 step").
    case exposureValue
    /// Millimeters (focal length).
    case millimeters
    /// APEX values (aperture, brightness).
    case apex
    /// Meters (altitude).
    case meters
    /// Degrees (GPS coordinates, direction).
    case degrees
    /// Bits per second (bit rate).
    case bitsPerSecond
    /// Hertz (sample rate).
    case hertz
    /// Bits (bit depth).
    case bits
    /// Frames per second.
    case framesPerSecond
    /// Percent.
    case percent
    /// A relevance score 0–1000.
    case rank
    /// Beam candle power seconds (flash energy).
    case beamCandlePowerSeconds
}

/// The cost tier of a property value (Appendix C §C.0.3).
public enum MetadataTier: Int, Hashable, Sendable, CaseIterable, Comparable {
    /// Part of the bulk enumeration batch.
    case t0 = 0
    /// Computed in memory from T0.
    case t1 = 1
    /// One cheap per-item read (xattr, readlink, bundle Info.plist, ubiquitous keys).
    case t2 = 2
    /// Content-derived (ImageIO, AVFoundation, PDFKit, Spotlight, folder walks).
    case t3 = 3

    public static func < (lhs: MetadataTier, rhs: MetadataTier) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// One source of a property value (Appendix C §C.0.2).
public struct PropertySource: Hashable, Sendable {
    /// The provider family, named after the source prefix of Appendix C.
    public enum Provider: String, Hashable, Sendable, CaseIterable {
        /// `URL:` / `attr:` — URL resource values and `getattrlistbulk` attributes.
        case urlResource
        /// `xattr:` — extended attributes.
        case extendedAttribute
        /// `MD:` — Spotlight attributes.
        case spotlight
        /// `IIO:` — ImageIO properties and XMP.
        case imageIO
        /// `AV:` — AVFoundation asset metadata.
        case avFoundation
        /// `PDF:` — PDFKit document attributes.
        case pdfKit
        /// `OOXML:` — Office Open XML core and app properties.
        case officeOpenXML
        /// `MAIL:` — RFC 822 headers of mail files.
        case mail
        /// `BNDL:` — bundle Info.plist and Mach-O headers.
        case bundle
        /// `CLOUD:` — ubiquitous item keys and File Provider state.
        case cloud
        /// `GIT:` — Git porcelain status and log.
        case git
        /// `VOL:` — volume resource keys and DiskArbitration.
        case volume
        /// `NET:` — network discovery.
        case network
        /// `TRASH:` — the trash ledger and Finder put-back records.
        case trash
        /// `ARC:` — archive entry headers.
        case archive
        /// `REC:` — recent and favorite records.
        case recents
        /// `SRCH:` — search result metadata.
        case search
        /// `LIB:` — library definitions.
        case library
        /// `CMP` — computed from other properties (pure, ExplorerCore).
        case computed
        /// `VL(x):` — a source of one virtual location (the location provider).
        case virtualLocation

        /// The package that implements the provider (Appendix C §C.0.2).
        public var owningPackage: String {
            switch self {
            case .urlResource, .extendedAttribute, .trash, .archive: "ExplorerFileSystem"
            case .spotlight, .imageIO, .avFoundation, .pdfKit, .officeOpenXML, .mail, .bundle, .search: "ExplorerSearch"
            case .cloud, .git, .volume, .network: "ExplorerSystem"
            case .recents, .library: "ExplorerStores"
            case .computed: "ExplorerCore"
            case .virtualLocation: "ExplorerModel"
            }
        }
    }

    /// The package that provides the value.
    public let provider: Provider
    /// The source description of Appendix C (attribute names, fallbacks, notes).
    public let detail: String

    /// A source.
    public init(_ provider: Provider, _ detail: String) {
        self.provider = provider
        self.detail = detail
    }
}

/// The locations whose items can carry a property (Appendix C §C.0.5 and the C.1 group headings).
public struct PropertyScope: OptionSet, Hashable, Sendable {
    /// The scope bits.
    public let rawValue: UInt16
    /// Scopes from their bits.
    public init(rawValue: UInt16) { self.rawValue = rawValue }

    /// Every location that lists file items (folders, search results, Trash, libraries, archives, Home).
    public static let fileItems = PropertyScope(rawValue: 1 << 0)
    /// Home only (Quick access, Favorites, Recent).
    public static let home = PropertyScope(rawValue: 1 << 1)
    /// iCloud Drive and File Provider domains.
    public static let cloud = PropertyScope(rawValue: 1 << 2)
    /// Items inside enabled Git repositories.
    public static let git = PropertyScope(rawValue: 1 << 3)
    /// This Mac and volume items.
    public static let volumes = PropertyScope(rawValue: 1 << 4)
    /// The Trash.
    public static let trash = PropertyScope(rawValue: 1 << 5)
    /// Search results and tag views.
    public static let search = PropertyScope(rawValue: 1 << 6)
    /// Entries inside archives.
    public static let archive = PropertyScope(rawValue: 1 << 7)
    /// The Network location and network hosts.
    public static let network = PropertyScope(rawValue: 1 << 8)
    /// Library locations.
    public static let library = PropertyScope(rawValue: 1 << 9)
    /// The All Tags folder (MAC-G020): one item per tag.
    public static let allTags = PropertyScope(rawValue: 1 << 10)

    /// The lists of a disk space analysis (DEV-206).
    public static let storage = PropertyScope(rawValue: 1 << 11)

    /// Every scope.
    public static let all: PropertyScope = [.fileItems, .home, .cloud, .git, .volumes, .trash, .search, .archive, .network, .library, .allTags, .storage]
}

/// Column alignment (Appendix C `W·Al`).
public enum PropertyAlignment: String, Hashable, Sendable, CaseIterable {
    /// Left-aligned (text columns).
    case leading
    /// Right-aligned (numbers and sizes).
    case trailing
    /// Centered.
    case center
}

/// Group and filter bucket kinds (Appendix C §C.3).
public enum BucketKind: String, Hashable, Sendable, CaseIterable, Codable {
    /// `ALPHA` — name ranges 0 - 9, A - H, I - P, Q - Z, per script, Other.
    case alphabetic
    /// `DATE` — relative date buckets (Today, Yesterday, …).
    case relativeDate
    /// `SIZE` — the Microsoft `System.Size` buckets.
    case size
    /// `DUR` — the `System.Media.Duration` buckets.
    case duration
    /// `STAR` — rating buckets.
    case rating
    /// `KIND` — the primary kind.
    case kind
    /// `TYPE` — one group per distinct type string.
    case type
    /// `DIST` — one group per distinct value.
    case distinct
    /// `MULTI` — distinct values of a multi-valued property (an item appears in each group).
    case multiValue
    /// `BOOL` — Yes / No.
    case bool
    /// `MONTH` — calendar months.
    case month
    /// `DAY` — calendar days.
    case day
    /// Distinct values of an enumeration grouped in its declared order (C.3.9).
    case fixedOrder
}

/// A transformation applied to a value before it is bucketed.
public enum BucketValueTransform: String, Hashable, Sendable {
    /// The host of the first URL of a list (`whereFrom`).
    case hostOfFirstURL
    /// A ``RankedLabel``: the label is shown, the rank orders the groups (`duplicateGroup`).
    case rankedLabel
}

/// Surfaces that use a different title for some properties.
public enum PropertyTitleContext: String, Hashable, Sendable, CaseIterable {
    /// A Details column (the plain title).
    case column
    /// A column in the Trash (`type` reads "Item type").
    case trash
    /// The details pane (`folderPath` reads "Location").
    case detailsPane
    /// Properties ▸ General (`folderPath` reads "Location").
    case propertiesGeneral
    /// Properties ▸ Details (`type` reads "Item type", `version` reads "Version number").
    case propertiesDetails
    /// The info tip of an image (`type` reads "Item type").
    case imageInfoTip
}

/// The title variants of Appendix C (C.1.1–C.1.6).
public enum PropertyTitleVariant: String, Hashable, Sendable, CaseIterable {
    /// "Item type" / „Objekttyp“ for `type`.
    case itemType
    /// "Location" / „Ort“ for `folderPath`.
    case location
    /// "Version number" / „Versionsnummer“ for `version`.
    case versionNumber

    /// The variant of `key` used in `context`, if any.
    public static func variant(of key: PropertyKey, in context: PropertyTitleContext) -> PropertyTitleVariant? {
        switch (key, context) {
        case (.type, .trash), (.type, .propertiesDetails), (.type, .imageInfoTip): .itemType
        case (.folderPath, .detailsPane), (.folderPath, .propertiesGeneral): .location
        case (.version, .propertiesDetails): .versionNumber
        default: nil
        }
    }
}

/// The writer jobs that edit property values (ExplorerOperations `PropertyWriter`, D-26).
public enum PropertyWriterID: String, Hashable, Sendable, CaseIterable {
    /// Rename the item (F2); volumes rename their label, archive entries only inside ZIP files.
    case rename
    /// Set the modification or creation date (Properties ▸ General, P2 Mac extra).
    case fileDates
    /// Set the Locked, Hidden and Compressed attributes (Properties ▸ General / Advanced).
    case attributes
    /// Change owner, group and permissions (Properties ▸ Security).
    case permissions
    /// Change the target of an alias (Properties ▸ Alias).
    case aliasTarget
    /// Remove the value only (Remove Properties and Personal Information).
    case removeOnly
    /// Title, subject, authors, keywords, categories of documents and images.
    case documentMetadata
    /// Star rating (image XMP or extended attribute).
    case rating
    /// Finder tags.
    case finderTags
    /// Finder comment.
    case finderComment
    /// EXIF date taken of images.
    case imageDate
    /// GPS location of images.
    case imageLocation
    /// Audio tags (M4A through AVFoundation; MP3 and FLAC are P2).
    case audioMetadata
}

/// Details pane sections (Appendix C §C.0.4, PANE-071).
public enum DetailsPaneSection: String, Hashable, Sendable, CaseIterable {
    /// Header: thumbnail, name and the subtitle "type · size".
    case header
    /// General / Allgemein.
    case general
    /// Content / Inhalt.
    case content
    /// Origin / Ursprung.
    case origin
    /// Camera / Kamera.
    case camera
    /// Media / Medien.
    case media
    /// Sharing and sync / Teilen und Synchronisierung.
    case sharing
    /// Activity / Aktivität (PANE-072).
    case activity
    /// Git (DEV-124).
    case git
    /// Volume (PANE-078).
    case volume
    /// Trash item / Papierkorbobjekt (PANE-079).
    case trash
    /// Network / Netzwerk (PANE-079, DEVICES-G1).
    case network

    /// The section code used in Appendix C.
    public var code: String {
        switch self {
        case .header: "Hdr"
        case .general: "Gen"
        case .content: "Cnt"
        case .origin: "Org"
        case .camera: "Cam"
        case .media: "Med"
        case .sharing: "Shr"
        case .activity: "Act"
        case .git: "Git"
        case .volume: "Vol"
        case .trash: "Trs"
        case .network: "Net"
        }
    }

    /// The localized section heading.
    public var title: String {
        switch self {
        case .header: loc("property.section.details.header")
        case .general: loc("property.section.details.general")
        case .content: loc("property.section.details.content")
        case .origin: loc("property.section.details.origin")
        case .camera: loc("property.section.details.camera")
        case .media: loc("property.section.details.media")
        case .sharing: loc("property.section.details.sharing")
        case .activity: loc("property.section.details.activity")
        case .git: loc("property.section.details.git")
        case .volume: loc("property.section.details.volume")
        case .trash: loc("property.section.details.trash")
        case .network: loc("property.section.details.network")
        }
    }
}

/// Properties ▸ Details headings (Appendix C §C.0.4, PANE-127), in display order.
public enum PropertiesDetailsSection: String, Hashable, Sendable, CaseIterable {
    /// Description (title, subject, rating, tags, comments).
    case description
    /// Origin (authors, dates, program name).
    case origin
    /// Content (pages, word count).
    case content
    /// Image (dimensions, resolution, bit depth).
    case image
    /// Camera (maker, model, exposure).
    case camera
    /// Advanced photo (lens, flash, white balance).
    case advancedPhoto
    /// GPS.
    case gps
    /// Media (duration, year, genre).
    case media
    /// Audio (bit rate, channels, sample rate).
    case audio
    /// Video (frame rate, frame size).
    case video
    /// File (name, type, size, dates, attributes).
    case file
    /// macOS (a MacExplorer extra heading).
    case mac
    /// More (Spotlight): every other `kMDItem*` attribute present, raw (PANE-127).
    case spotlight

    /// The section code used in Appendix C.
    public var code: String {
        switch self {
        case .description: "Desc"
        case .origin: "Orig"
        case .content: "Cont"
        case .image: "Img"
        case .camera: "Cam"
        case .advancedPhoto: "AdvP"
        case .gps: "GPS"
        case .media: "Med"
        case .audio: "Aud"
        case .video: "Vid"
        case .file: "File"
        case .mac: "Mac"
        case .spotlight: "Spot"
        }
    }

    /// The localized heading.
    public var title: String {
        switch self {
        case .description: loc("property.section.properties.description")
        case .origin: loc("property.section.properties.origin")
        case .content: loc("property.section.properties.content")
        case .image: loc("property.section.properties.image")
        case .camera: loc("property.section.properties.camera")
        case .advancedPhoto: loc("property.section.properties.advancedPhoto")
        case .gps: loc("property.section.properties.gps")
        case .media: loc("property.section.properties.media")
        case .audio: loc("property.section.properties.audio")
        case .video: loc("property.section.properties.video")
        case .file: loc("property.section.properties.file")
        case .mac: loc("property.section.properties.mac")
        case .spotlight: loc("property.section.properties.spotlight")
        }
    }
}
