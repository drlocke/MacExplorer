import ExplorerCore
import Foundation

/// A family of metadata readers of ``MetadataProvider`` (the ExplorerSearch sources of
/// Appendix C §C.0.2).
public enum MetadataFamily: String, Sendable, Hashable, CaseIterable {
    /// `MD:` — Spotlight attributes (`MDItemCopyAttributes`).
    case spotlight
    /// `IIO:` — ImageIO EXIF, TIFF, GPS, IPTC and XMP.
    case image
    /// `AV:` — AVFoundation asset metadata.
    case media
    /// `PDF:` — PDFKit document attributes and page count.
    case pdf
    /// `OOXML:` — Office Open XML core, app and custom properties (and RTF/DOC/ODT document attributes).
    case document
    /// `MAIL:` — RFC 822 headers of `.eml`/`.emlx` files.
    case mail
    /// `BNDL:` — bundle `Info.plist` and executable architectures.
    case bundle
    /// `xattr:` fallbacks that belong to the chains above (Finder comment, star rating, where from).
    case extendedAttributes

    /// The family of a catalog source provider, `nil` for providers of other packages.
    init?(_ provider: PropertySource.Provider) {
        switch provider {
        case .spotlight: self = .spotlight
        case .imageIO: self = .image
        case .avFoundation: self = .media
        case .pdfKit: self = .pdf
        case .officeOpenXML: self = .document
        case .mail: self = .mail
        case .bundle: self = .bundle
        case .extendedAttribute: self = .extendedAttributes
        default: return nil
        }
    }
}

/// Maps the properties of Appendix C to their Spotlight attributes (query compilation, result
/// attributes) and to the metadata reader families that can produce them in crawled scopes
/// (SRCH-041, SRCH-049 … SRCH-063, Appendix C §C.5).
///
/// Keyword resolution itself stays in ExplorerCore (`AQSKeywordTable`); the registry only knows
/// where values come from.
public enum PropertyRegistry {
    /// Spotlight attributes that compile differently from the catalog column.
    static let compilationOverrides: [PropertyKey: [String]] = [
        .name: ["kMDItemDisplayName"],
        .fileName: ["kMDItemFSName"],
        // SRCH-060: `category:` searches the keywords in Spotlight scopes.
        .categories: ["kMDItemKeywords"],
        .owner: ["kMDItemFSOwnerUserID"],
    ]

    /// The Spotlight attributes a restriction on `key` compiles to (empty: the property has no
    /// Spotlight attribute and is evaluated on the candidates, Appendix C §C.5.2).
    public static func spotlightAttributes(for key: PropertyKey) -> [String] {
        if let override = compilationOverrides[key] { return override }
        return PropertyCatalog.descriptor(for: key)?.spotlightAttributes ?? []
    }

    /// Properties whose Spotlight attribute is broader than the catalog value, so Spotlight's
    /// answer is a candidate set that the evaluator verifies: the kind-dependent dates share
    /// `kMDItemContentCreationDate` (C.1.9, C.1.13, C.1.15), `date` is kind-dependent (C.1.2).
    static let candidateOnlyKeys: Set<PropertyKey> = [.date, .dateTaken, .mediaCreated, .dateSent, .contentCreated, .kind, .perceivedType]

    /// Whether a restriction on `key` compiles to a candidate filter only.
    static func needsCandidateVerification(_ key: PropertyKey) -> Bool {
        candidateOnlyKeys.contains(key)
    }

    /// Whether Spotlight can evaluate a restriction on `key` itself.
    public static func isSpotlightSearchable(_ key: PropertyKey) -> Bool {
        !spotlightAttributes(for: key).isEmpty
    }

    /// The reader families that produce `key`, in the precedence order of the catalog's Source
    /// column (first non-empty value wins). Empty for properties of other packages (T0, cloud,
    /// Git, volumes …).
    public static func families(for key: PropertyKey) -> [MetadataFamily] {
        familyTable[key] ?? []
    }

    /// The families per property: the catalog's Source order, then the readers whose key set
    /// names the property although its Source cell mentions them only in passing (mail
    /// subjects, embedded comments of Office documents and images).
    private static let familyTable: [PropertyKey: [MetadataFamily]] = {
        var table: [PropertyKey: [MetadataFamily]] = [:]
        let readers: [(MetadataFamily, Set<PropertyKey>)] = [
            (.pdf, PDFMetadataReader.keys), (.document, OfficeDocumentReader.keys), (.image, ImageMetadataReader.keys),
            (.media, MediaMetadataReader.keys), (.mail, MailHeaderReader.keys), (.bundle, BundleInfoReader.keys),
            (.extendedAttributes, ExtendedAttributeReader.keys),
        ]
        for descriptor in PropertyCatalog.all {
            let key = descriptor.key
            var result: [MetadataFamily] = []
            for source in descriptor.sources {
                guard let family = MetadataFamily(source.provider), !result.contains(family) else { continue }
                // The Finder tag xattr and the text-encoding xattr belong to ExplorerFileSystem.
                if family == .extendedAttributes, !ExtendedAttributeReader.keys.contains(key) { continue }
                result.append(family)
            }
            // A family is only listed when its reader produces the property.
            result = result.filter { family in
                family == .spotlight || readers.first { $0.0 == family }.map { $0.1.contains(key) } ?? false
            }
            for (family, keys) in readers where keys.contains(key) && !result.contains(family) {
                result.append(family)
            }
            if !result.isEmpty { table[key] = result }
        }
        return table
    }()

    /// Every property ``MetadataProvider`` can produce.
    public static let providedKeys: Set<PropertyKey> = Set(PropertyCatalog.keys.filter { !families(for: $0).isEmpty })

    /// Whether ``MetadataProvider`` can produce `key`.
    public static func isProvided(_ key: PropertyKey) -> Bool { providedKeys.contains(key) }

    /// The Spotlight attributes `MetadataProvider` reads for `key` (the attributes of its `MD:`
    /// sources; `dateTaken` is excluded because Spotlight falls back to file dates, C.1.9).
    static func readableSpotlightAttributes(for key: PropertyKey) -> [String] {
        guard families(for: key).contains(.spotlight) else { return [] }
        return PropertyCatalog.descriptor(for: key)?.spotlightAttributes ?? []
    }

    /// The property for a Spotlight attribute (the first catalog property that lists it).
    public static func propertyKey(forSpotlightAttribute attribute: String) -> PropertyKey? {
        spotlightAttributeIndex[attribute]
    }

    private static let spotlightAttributeIndex: [String: PropertyKey] = {
        var index: [String: PropertyKey] = [:]
        for descriptor in PropertyCatalog.all {
            for attribute in descriptor.spotlightAttributes where index[attribute] == nil {
                index[attribute] = descriptor.key
            }
        }
        return index
    }()

    // MARK: - Values

    /// Converts a raw Spotlight value into the property value of `key` (by the catalog value type).
    static func value(fromSpotlight values: [SpotlightValue], for key: PropertyKey) -> PropertyValue {
        guard let descriptor = PropertyCatalog.descriptor(for: key) else { return .none }
        let strings = values.flatMap(\.strings)
        let numbers = values.compactMap(\.number)
        let dates = values.compactMap(\.date)
        switch descriptor.valueType {
        case .string, .path, .version:
            return strings.first.map(PropertyValue.string) ?? numbers.first.map { .string(SpotlightValue.format($0)) } ?? .none
        case .list:
            return strings.isEmpty ? .none : .strings(strings)
        case .enumeration:
            return enumerationValue(for: key, strings: strings, numbers: numbers)
        case .number:
            guard let number = numbers.first else { return .none }
            return number.rounded() == number && abs(number) < 1e15 ? .integer(Int64(number)) : .number(number)
        case .size:
            return numbers.first.map { .size(Int64($0)) } ?? .none
        case .date:
            return dates.first.map(PropertyValue.date) ?? .none
        case .duration:
            return numbers.first.map(PropertyValue.duration) ?? .none
        case .rating:
            return numbers.first.map { .rating(min(max(Int($0.rounded()), 0), 5)) } ?? .none
        case .bool:
            return numbers.first.map { .bool($0 != 0) } ?? .none
        case .dimensions:
            guard numbers.count >= 2 else { return .none }
            return .dimensions(width: Int(numbers[0]), height: Int(numbers[1]))
        }
    }

    static func enumerationValue(for key: PropertyKey, strings: [String], numbers: [Double]) -> PropertyValue {
        switch key {
        case .flashMode:
            guard let flag = numbers.first else { return .none }
            return .string(flag != 0 ? "flash" : "noFlash")
        case .whiteBalance:
            guard let value = numbers.first else { return .none }
            return .string(value == 0 ? "auto" : "manual")
        case .meteringMode:
            guard let value = numbers.first else { return .none }
            return .string(ImageMetadataReader.meteringModeID(Int(value)))
        case .exposureProgram:
            guard let value = numbers.first else { return .none }
            return .string(ImageMetadataReader.exposureProgramID(Int(value)))
        default:
            if let first = strings.first, PropertyCatalog.descriptor(for: key)?.enumeration?.contains(first) == true { return .string(first) }
            return .none
        }
    }
}
