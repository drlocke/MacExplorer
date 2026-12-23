import Foundation

/// The catalog of every property MacExplorer can show, sort, group, filter, search or edit
/// (Appendix C). One ``PropertyDescriptor`` per row of §C.1, the default views of §C.2, the
/// per-type property lists of §C.2.4 and the Windows properties that are not available on macOS
/// (§C.1.24).
///
/// The catalog is pure data: it performs no I/O and is safe to use from any thread.
public enum PropertyCatalog {
    /// Every descriptor in Appendix C table order.
    public static var all: [PropertyDescriptor] { table }

    /// Every property key in Appendix C table order.
    public static var keys: [PropertyKey] { table.map(\.key) }

    private static let byKey: [PropertyKey: PropertyDescriptor] = Dictionary(
        table.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first }
    )

    private static let byCanonicalName: [String: PropertyDescriptor] = {
        var result: [String: PropertyDescriptor] = [:]
        for descriptor in table {
            guard let name = descriptor.canonicalName?.lowercased(), result[name] == nil else { continue }
            result[name] = descriptor
        }
        return result
    }()

    /// The descriptor of `key`, `nil` for keys that are not in the catalog.
    public static func descriptor(for key: PropertyKey) -> PropertyDescriptor? { byKey[key] }

    /// Whether the catalog describes `key`.
    public static func contains(_ key: PropertyKey) -> Bool { byKey[key] != nil }

    /// The descriptors whose scope intersects `scope`, in table order.
    public static func descriptors(in scope: PropertyScope) -> [PropertyDescriptor] {
        table.filter { !$0.scope.isDisjoint(with: scope) }
    }

    /// The descriptor of a Windows canonical property name ("System.Size"), compared
    /// case-insensitively (SRCH-046). Canonical names resolve in every UI language.
    public static func descriptor(forCanonicalName name: String) -> PropertyDescriptor? {
        byCanonicalName[name.lowercased()]
    }

    /// Explicit AQS keywords (lowercased) and the properties they address for one language:
    /// the English keywords always, plus the keywords of `language` ("de") with their ASCII
    /// transliterations. A keyword can address several properties when Appendix C says so (`by:`
    /// matches `authors` and `artist`, open issue 18). Derived keywords (C.5.1 rule 3) are not part
    /// of this index. The index is ``AQSKeywordTable``'s, the single source of AQS aliases.
    public static func explicitAQSKeywords(language: String) -> [String: [PropertyKey]] {
        AQSKeywordTable.explicitKeywordIndex(language: AQSKeywordTable.Language(identifier: language))
    }

    // MARK: - Choose Details

    /// Extra information about the current location that decides which optional property
    /// groups apply (C.0.5).
    public struct LocationContext: Hashable, Sendable {
        /// The folder lies in iCloud Drive or a File Provider domain (C.1.16).
        public var isCloudFolder: Bool
        /// The folder lies inside a Git repository enabled in Settings ▸ Integrations (C.1.17).
        public var isInsideGitRepository: Bool

        /// A location context.
        public init(isCloudFolder: Bool = false, isInsideGitRepository: Bool = false) {
            self.isCloudFolder = isCloudFolder
            self.isInsideGitRepository = isInsideGitRepository
        }
    }

    /// The property scopes that apply to items shown in `location`.
    public static func scope(for location: Location, context: LocationContext = LocationContext()) -> PropertyScope {
        var scope: PropertyScope
        switch location {
        case .folder, .gallery, .special, .device, .comparison, .servers: scope = .fileItems
        case .home: scope = [.fileItems, .home]
        case .thisMac: scope = .volumes
        case .network, .networkHost: scope = .network
        case .trash: scope = [.fileItems, .trash]
        case .libraries, .library: scope = [.fileItems, .library]
        case .search, .tag: scope = [.fileItems, .search]
        case .allTags: scope = .allTags
        case .storage: scope = [.fileItems, .storage]
        case .archive: scope = [.fileItems, .archive]
        }
        if context.isCloudFolder { scope.insert(.cloud) }
        if context.isInsideGitRepository { scope.insert(.git) }
        return scope
    }

    /// Generic item properties that the volume and network locations also show.
    private static func additionalChooseDetailsKeys(for location: Location) -> [PropertyKey] {
        switch location {
        case .thisMac: [.name, .type]
        case .network, .networkHost: [.name, .type, .comments]
        case .allTags: [.name, .itemCount]
        default: []
        }
    }

    /// The *Choose Details* list for `location` (VIEW-022, C.0.5): every descriptor with
    /// `inChooseDetails` whose scope applies, the checked columns first in their current order,
    /// then the others sorted alphabetically by localized title.
    public static func chooseDetailsList(
        for location: Location,
        checked: [PropertyKey] = [],
        context: LocationContext = LocationContext(),
        locale: Locale = .autoupdatingCurrent
    ) -> [PropertyDescriptor] {
        let scope = scope(for: location, context: context)
        let extras = Set(additionalChooseDetailsKeys(for: location))
        let applicable = table.filter { $0.inChooseDetails && (!$0.scope.isDisjoint(with: scope) || extras.contains($0.key)) }
        let applicableKeys = Set(applicable.map(\.key))
        var result: [PropertyDescriptor] = []
        var seen = Set<PropertyKey>()
        for key in checked where applicableKeys.contains(key) && !seen.contains(key) {
            if let descriptor = byKey[key] {
                result.append(descriptor)
                seen.insert(key)
            }
        }
        let collation = NaturalCompare(numeric: true, locale: locale)
        let remaining = applicable
            .filter { !seen.contains($0.key) }
            .map { ($0, $0.title) }
            .sorted { lhs, rhs in
                let order = collation.compare(lhs.1, rhs.1)
                return order == .orderedSame ? lhs.0.key < rhs.0.key : order == .orderedAscending
            }
            .map(\.0)
        result.append(contentsOf: remaining)
        return result
    }
}
