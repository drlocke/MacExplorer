import ExplorerCore
import Foundation

/// A Windows `.search-ms` file converted into a MacExplorer search (SRCH-091).
public struct SearchMSImport: Hashable, Sendable {
    /// One `<include>` or `<exclude>` scope element.
    public enum ScopeEntry: Hashable, Sendable {
        /// A Mac folder (a mapped known folder).
        case folder(URL, includesSubfolders: Bool)
        /// A virtual location (a Windows CLSID such as This PC).
        case location(Location, includesSubfolders: Bool)
        /// A drive path (`C:\Projects`), UNC path or unknown known folder: the user chooses the
        /// Mac folder in a folder picker (``SearchMSImport/folderChoicePrompt(for:)``).
        case needsFolderChoice(windowsPath: String, includesSubfolders: Bool)

        /// Whether subfolders are searched.
        public var includesSubfolders: Bool {
            switch self {
            case .folder(_, let recursive), .location(_, let recursive), .needsFolderChoice(_, let recursive): recursive
            }
        }
    }

    /// `viewInfo displayName`, if present.
    public var displayName: String?
    /// The conditions and kind list as Advanced Query Syntax.
    public var query: String
    /// The included scopes in file order.
    public var scopes: [ScopeEntry]
    /// The excluded scopes.
    public var excludedScopes: [ScopeEntry]
    /// `viewMode` mapped to a layout.
    public var layout: ViewLayout?
    /// `iconSize` in points.
    public var iconSize: Double?
    /// `visibleColumns` mapped to property keys (unknown `System.*` names are skipped).
    public var columns: [PropertyKey]
    /// `sortList` mapped to sort keys.
    public var sort: [ExplorerCore.SortDescriptor]
    /// `groupBy` mapped to a property.
    public var groupBy: PropertyKey?
    /// The group order.
    public var groupAscending: Bool
    /// `System.*` names that have no Appendix C key (kept verbatim in the query where they are
    /// conditions; dropped from columns and sort).
    public var unmappedProperties: [String]

    /// The folder picker prompt for an unmapped Windows path: "Choose the folder to search for
    /// “C:\Projects”" / „Wähle den Ordner, der für „C:\Projects“ durchsucht werden soll“.
    public static func folderChoicePrompt(for windowsPath: String) -> String {
        loc("savedSearch.import.chooseFolder \(windowsPath)")
    }

    /// The Windows paths the user has to map in a folder picker.
    public var pathsNeedingFolderChoice: [String] {
        scopes.compactMap { entry in
            if case .needsFolderChoice(let path, _) = entry { return path }
            return nil
        }
    }

    /// The search of the file: the first included scope (with `choices` mapping Windows paths the
    /// user chose folders for), the query and default options. `nil` while the first scope still
    /// needs a folder choice. Without scope element the search runs on This Mac.
    public func request(choices: [String: URL] = [:], options: SearchOptions = SearchOptions()) -> SearchRequest? {
        guard let first = scopes.first else { return SearchScope.thisMac.request(query: query, options: options) }
        switch first {
        case .folder(let url, let recursive):
            return SearchScope(location: .folder(url), includesSubfolders: recursive).request(query: query, options: options)
        case .location(let location, let recursive):
            return SearchScope(location: location, includesSubfolders: recursive).request(query: query, options: options)
        case .needsFolderChoice(let path, let recursive):
            guard let url = choices[path] else { return nil }
            return SearchScope(location: .folder(url), includesSubfolders: recursive).request(query: query, options: options)
        }
    }

    /// The results view: `base` (the search results template) with the file's layout, icon
    /// size, columns (Name stays first), sort and grouping applied.
    public func viewPreset(base: ViewSettings.Preset) -> ViewSettings.Preset {
        var preset = base
        if let layout {
            preset.layout = layout
            preset.iconSize = iconSize ?? ViewSettings.presetIconSize(for: layout)
        } else if let iconSize {
            preset.iconSize = iconSize
        }
        if !columns.isEmpty {
            var keys = columns.filter { $0 != .name }
            keys.insert(.name, at: 0)
            preset.columns = keys.map { key in
                preset.columns.first { $0.key == key } ?? ColumnSetting(key, width: PropertyCatalog.descriptor(for: key)?.defaultWidth ?? 120)
            }
        }
        if !sort.isEmpty {
            preset.sort = Array(sort.prefix(3))
            preset.showsSortIndicator = true
        }
        if let groupBy {
            preset.groupBy = groupBy
            preset.groupAscending = groupAscending
        }
        return preset.normalized()
    }
}

/// Converts Windows `.search-ms` files (SRCH-091): `<scope>` (`include path|knownFolder
/// nonRecursive`, `exclude`), `<kindList>`, the `<conditions>` tree (`andCondition`, `orCondition`,
/// `notCondition`, `leafCondition property operator value`) → AQS, and `<viewInfo viewMode
/// iconSize>` with `visibleColumns`, `groupBy` and `sortList` (System.* names → Appendix C keys).
/// Known folders map to Mac folders; drive paths and unknown known folders need a folder choice.
public enum SearchMSImporter {
    /// The file extension.
    public static let fileExtension = "search-ms"

    /// Reads and converts a `.search-ms` file (`homeDirectory` resolves known folders).
    public static func importFile(at url: URL, homeDirectory: URL) throws -> SearchMSImport {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw ExplorerError(error, url: url)
        }
        do {
            return try parse(data, homeDirectory: homeDirectory)
        } catch var error as ExplorerError {
            error.url = url
            throw error
        }
    }

    /// Converts the XML of a `.search-ms` file.
    public static func parse(_ data: Data, homeDirectory: URL) throws -> SearchMSImport {
        let delegate = SearchMSParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false
        guard parser.parse(), delegate.sawPersistedQuery else {
            throw ExplorerError(.corrupt, underlyingDescription: parser.parserError.map { String(describing: $0) })
        }
        var unmapped: [String] = []
        let conditionText = delegate.rootConditions.map { aqs(for: $0, unmapped: &unmapped) }.filter { !$0.isEmpty }
        let kindText = aqs(forKinds: delegate.kinds)
        let query = (kindText.map { [$0] } ?? []) + conditionText
        let columns = delegate.columns.compactMap { name -> PropertyKey? in
            guard let key = propertyKey(forCanonicalName: name) else {
                unmapped.append(name)
                return nil
            }
            return key
        }
        let sort = delegate.sorts.compactMap { entry -> ExplorerCore.SortDescriptor? in
            guard let key = propertyKey(forCanonicalName: entry.field) else {
                unmapped.append(entry.field)
                return nil
            }
            return ExplorerCore.SortDescriptor(key: key, ascending: entry.ascending)
        }
        let groupBy = delegate.groupBy.flatMap { entry -> PropertyKey? in
            guard let key = propertyKey(forCanonicalName: entry.field) else {
                unmapped.append(entry.field)
                return nil
            }
            return key
        }
        return SearchMSImport(
            displayName: delegate.displayName?.isEmpty == false ? delegate.displayName : nil,
            query: query.joined(separator: " "),
            scopes: delegate.includes.map { scopeEntry(for: $0, homeDirectory: homeDirectory) },
            excludedScopes: delegate.excludes.map { scopeEntry(for: $0, homeDirectory: homeDirectory) },
            layout: delegate.viewMode.flatMap(layout(forViewMode:)),
            iconSize: delegate.iconSize.flatMap(Double.init).map { min(max($0, 16), 256) },
            columns: columns,
            sort: sort,
            groupBy: groupBy,
            groupAscending: delegate.groupBy?.ascending ?? true,
            unmappedProperties: Array(Set(unmapped)).sorted()
        )
    }

    // MARK: Mapping

    static func propertyKey(forCanonicalName name: String) -> PropertyKey? {
        if name.caseInsensitiveCompare("System.Search.Rank") == .orderedSame { return .searchRank }
        return AQSKeywordTable.propertyKey(forCanonicalName: name) ?? PropertyCatalog.descriptor(forCanonicalName: name)?.key
    }

    static func layout(forViewMode mode: String) -> ViewLayout? {
        switch mode.lowercased() {
        case "details": .details
        case "list": .list
        case "tiles", "tile": .tiles
        case "content": .content
        case "icons", "icon", "thumbnails": .largeIcons
        case "smallicons": .smallIcons
        case "mediumicons": .mediumIcons
        case "largeicons": .largeIcons
        case "extralargeicons": .extraLargeIcons
        default: nil
        }
    }

    static func scopeEntry(for element: SearchMSParserDelegate.ScopeElement, homeDirectory: URL) -> SearchMSImport.ScopeEntry {
        let recursive = !element.nonRecursive
        if let guid = element.knownFolder, let target = KnownFolderTable.knownFolder(guid) {
            switch target {
            case .home(let relative):
                let url = relative.isEmpty ? homeDirectory : homeDirectory.appendingPathComponent(relative, isDirectory: true) // posix-name: known-folder table path
                return .folder(url.standardizedFileURL, includesSubfolders: recursive)
            case .absolute(let path):
                return .folder(URL(fileURLWithPath: path, isDirectory: true), includesSubfolders: recursive)
            case .location(let location):
                return .location(location, includesSubfolders: recursive)
            default:
                break
            }
        }
        let path = element.path ?? element.knownFolder ?? ""
        if path.hasPrefix("::"), let location = KnownFolderTable.clsidLocation(String(path.dropFirst(2))) {
            return .location(location, includesSubfolders: recursive)
        }
        if path.hasPrefix("/") {
            return .folder(URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL, includesSubfolders: recursive)
        }
        return .needsFolderChoice(windowsPath: path, includesSubfolders: recursive)
    }

    /// `<kindList>`: `item` means everything; other kinds become `kind:` terms (OR-ed).
    static func aqs(forKinds kinds: [String]) -> String? {
        let known: [String: String] = [
            "document": "document", "documents": "document",
            "picture": "picture", "pictures": "picture", "image": "picture",
            "music": "music", "audio": "music",
            "video": "video", "videos": "video", "movie": "video",
            "folder": "folder", "folders": "folder",
            "program": "program", "link": "link", "email": "email", "communication": "communication",
            "contact": "contact", "calendar": "calendar", "note": "note", "game": "game", "playlist": "playlist",
        ]
        let terms = kinds.compactMap { kind -> String? in
            let lower = kind.lowercased()
            guard lower != "item", lower != "items", !lower.isEmpty else { return nil }
            return "kind:" + (known[lower] ?? quoted(kind))
        }
        guard !terms.isEmpty else { return nil }
        return terms.count == 1 ? terms[0] : "(" + terms.joined(separator: " OR ") + ")"
    }

    static func aqs(for node: SearchMSParserDelegate.Condition, unmapped: inout [String]) -> String {
        switch node.type.lowercased() {
        case "andcondition":
            let parts = node.children.map { aqs(for: $0, unmapped: &unmapped) }.filter { !$0.isEmpty }
            if parts.count <= 1 { return parts.first ?? "" }
            return "(" + parts.joined(separator: " AND ") + ")"
        case "orcondition":
            let parts = node.children.map { aqs(for: $0, unmapped: &unmapped) }.filter { !$0.isEmpty }
            if parts.count <= 1 { return parts.first ?? "" }
            return "(" + parts.joined(separator: " OR ") + ")"
        case "notcondition":
            let parts = node.children.map { aqs(for: $0, unmapped: &unmapped) }.filter { !$0.isEmpty }
            guard !parts.isEmpty else { return "" }
            let inner = parts.count == 1 ? parts[0] : "(" + parts.joined(separator: " AND ") + ")"
            return "NOT " + inner
        default:
            return leafAQS(node, unmapped: &unmapped)
        }
    }

    private static func leafAQS(_ node: SearchMSParserDelegate.Condition, unmapped: inout [String]) -> String {
        let value = node.attributes["value"] ?? ""
        let property = node.attributes["property"] ?? ""
        let operation = aqsOperator(node.attributes["operator"] ?? "")
        let isAllProperties = property.isEmpty || property.caseInsensitiveCompare("System.Generic.String") == .orderedSame
            || property == "*"
        let valueText = quoted(value)
        if isAllProperties {
            guard !value.isEmpty else { return "" }
            return valueText
        }
        let keyword: String
        if let key = propertyKey(forCanonicalName: property), let english = AQSKeywordTable.keyword(for: key, language: .english) {
            keyword = english
        } else {
            unmapped.append(property)
            keyword = property
        }
        return keyword + ":" + operation + valueText
    }

    /// The AQS operator of a `.search-ms` operator attribute (`COP_*` names and the short forms
    /// Windows writes); the empty string is AQS's default operator.
    static func aqsOperator(_ name: String) -> String {
        switch name.lowercased().replacingOccurrences(of: "cop_", with: "").replacingOccurrences(of: "_", with: "") {
        case "equal", "equals", "eq", "isequal": "="
        case "notequal", "notequals", "ne", "isnotequal": "<>"
        case "lessthan", "lt": "<"
        case "greaterthan", "gt": ">"
        case "lessthanorequal", "lessthanorequalto", "le": "<="
        case "greaterthanorequal", "greaterthanorequalto", "ge": ">="
        case "valuestartswith", "startswith", "beginswith": "~<"
        case "valueendswith", "endswith": "~>"
        case "valuecontains", "contains", "imatches": "~="
        case "valuenotcontains", "doesnotcontain", "notcontains": "~!"
        case "doswildcards", "wildcard", "wildcards": "~"
        case "wordequal", "wordequals": "$="
        default: ""
        }
    }

    static func quoted(_ value: String) -> String {
        let needsQuotes = value.isEmpty || value.contains { $0 == " " || $0 == "(" || $0 == ")" || $0 == ":" || $0 == "\"" }
        guard needsQuotes else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

/// The `XMLParser` delegate of ``SearchMSImporter``.
final class SearchMSParserDelegate: NSObject, XMLParserDelegate {
    final class Condition {
        let type: String
        let attributes: [String: String]
        var children: [Condition] = []

        init(type: String, attributes: [String: String]) {
            self.type = type
            self.attributes = attributes
        }
    }

    struct ScopeElement {
        var path: String?
        var knownFolder: String?
        var nonRecursive: Bool
    }

    struct SortEntry {
        var field: String
        var ascending: Bool
    }

    private(set) var sawPersistedQuery = false
    private(set) var displayName: String?
    private(set) var viewMode: String?
    private(set) var iconSize: String?
    private(set) var columns: [String] = []
    private(set) var sorts: [SortEntry] = []
    private(set) var groupBy: SortEntry?
    private(set) var kinds: [String] = []
    private(set) var includes: [ScopeElement] = []
    private(set) var excludes: [ScopeElement] = []
    private(set) var rootConditions: [Condition] = []
    private var conditionStack: [Condition] = []

    private static func lowercasedKeys(_ attributes: [String: String]) -> [String: String] {
        var result: [String: String] = [:]
        for (key, value) in attributes { result[key.lowercased()] = value }
        return result
    }

    private static func isTrue(_ value: String?) -> Bool {
        guard let value = value?.lowercased() else { return false }
        return value == "true" || value == "1" || value == "yes"
    }

    private static func ascending(_ direction: String?) -> Bool {
        guard let direction = direction?.lowercased() else { return true }
        return !(direction.hasPrefix("desc"))
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes attributeDict: [String: String] = [:]) {
        let attributes = Self.lowercasedKeys(attributeDict)
        switch elementName.lowercased() {
        case "persistedquery":
            sawPersistedQuery = true
        case "viewinfo":
            displayName = attributes["displayname"]
            viewMode = attributes["viewmode"]
            iconSize = attributes["iconsize"]
        case "column":
            if let field = attributes["viewfield"] { columns.append(field) }
        case "sort":
            if let field = attributes["viewfield"] { sorts.append(SortEntry(field: field, ascending: Self.ascending(attributes["direction"]))) }
        case "groupby":
            if let field = attributes["viewfield"] { groupBy = SortEntry(field: field, ascending: Self.ascending(attributes["direction"])) }
        case "kind":
            if let name = attributes["name"] { kinds.append(name) }
        case "include":
            includes.append(ScopeElement(path: attributes["path"], knownFolder: attributes["knownfolder"], nonRecursive: Self.isTrue(attributes["nonrecursive"])))
        case "exclude":
            excludes.append(ScopeElement(path: attributes["path"], knownFolder: attributes["knownfolder"], nonRecursive: Self.isTrue(attributes["nonrecursive"])))
        case "condition":
            conditionStack.append(Condition(type: attributes["type"] ?? "leafCondition", attributes: attributes))
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        guard elementName.lowercased() == "condition", let node = conditionStack.popLast() else { return }
        if let parent = conditionStack.last {
            parent.children.append(node)
        } else {
            rootConditions.append(node)
        }
    }
}
