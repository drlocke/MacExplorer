import ExplorerCore
import ExplorerSystem
import Foundation
import UniformTypeIdentifiers

/// The rows of the Choose Application sheet (CMD-202, DEV-186, PANE-110): *Current default*,
/// *Suggested apps* and, with "Show all apps", *All apps*, filtered by the search text (app
/// names, case- and diacritic-insensitive). Pure logic; the sheet renders the rows.
public struct ChooseApplicationModel: Hashable, Sendable {
    /// A section of the list.
    public enum Section: String, Hashable, Sendable, CaseIterable {
        case currentDefault, suggested, all

        /// The localized header.
        public var title: String {
            switch self {
            case .currentDefault: loc("chooseApp.section.currentDefault")
            case .suggested: loc("chooseApp.section.suggested")
            case .all: loc("chooseApp.section.all")
            }
        }
    }

    /// One row: a section header or an app.
    public enum Row: Hashable, Sendable {
        case header(Section)
        case application(ApplicationInfo, Section)

        /// The app of an app row.
        public var application: ApplicationInfo? {
            if case .application(let app, _) = self { return app }
            return nil
        }

        /// Whether the row is a header.
        public var isHeader: Bool {
            if case .header = self { return true }
            return false
        }
    }

    /// The current default app of the targets.
    public var currentDefault: ApplicationInfo?
    /// The apps Launch Services suggests (Open With list), default excluded.
    public var suggested: [ApplicationInfo]
    /// Every installed app, loaded on demand.
    public var allApplications: [ApplicationInfo]
    /// Apps the user added with Browse….
    public var browsed: [ApplicationInfo]
    /// Whether *All apps* is shown.
    public var showsAllApplications: Bool
    /// The search text.
    public var searchText: String
    /// The locale of the name comparison.
    public var locale: Locale

    /// A model.
    public init(currentDefault: ApplicationInfo?, suggested: [ApplicationInfo], allApplications: [ApplicationInfo] = [], browsed: [ApplicationInfo] = [],
                showsAllApplications: Bool = false, searchText: String = "", locale: Locale = .autoupdatingCurrent) {
        self.currentDefault = currentDefault
        self.suggested = suggested
        self.allApplications = allApplications
        self.browsed = browsed
        self.showsAllApplications = showsAllApplications
        self.searchText = searchText
        self.locale = locale
    }

    /// A model from the Open With list of the command layer (DEV-185).
    public init(list: OpenWithList, locale: Locale = .autoupdatingCurrent) {
        let current = list.defaultApplication
        self.init(currentDefault: current, suggested: list.entries.map(\.application).filter { $0.id != current?.id }, locale: locale)
    }

    /// Whether an app matches the search text.
    public func matches(_ app: ApplicationInfo) -> Bool {
        let text = searchText.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return true }
        return app.name.range(of: text, options: [.caseInsensitive, .diacriticInsensitive], locale: locale) != nil
    }

    /// The rows in display order; empty sections are left out.
    public var rows: [Row] {
        var rows: [Row] = []
        var shown = Set<String>()
        if let currentDefault, matches(currentDefault) {
            rows.append(.header(.currentDefault))
            rows.append(.application(currentDefault, .currentDefault))
            shown.insert(currentDefault.id)
        }
        let suggestedApps = (browsed + suggested).filter { !shown.contains($0.id) && matches($0) }
        var suggestedSeen = Set<String>()
        let uniqueSuggested = suggestedApps.filter { suggestedSeen.insert($0.id).inserted }
        if !uniqueSuggested.isEmpty {
            rows.append(.header(.suggested))
            rows += uniqueSuggested.map { .application($0, .suggested) }
            shown.formUnion(uniqueSuggested.map(\.id))
        }
        if showsAllApplications {
            let collation = NaturalCompare(numeric: true, locale: locale)
            let others = allApplications.filter { !shown.contains($0.id) && matches($0) }
                .sorted { collation.compare($0.name, $1.name) == .orderedAscending }
            if !others.isEmpty {
                rows.append(.header(.all))
                rows += others.map { .application($0, .all) }
            }
        }
        return rows
    }

    /// The first app row (initial selection).
    public var firstApplication: ApplicationInfo? { rows.lazy.compactMap(\.application).first }

    // MARK: Texts

    /// "Select an app to open this .txt file" / "Select an app to open “README”" / "… these 3 items".
    public static func title(for items: [URL]) -> String {
        let extensions = Set(items.map { $0.pathExtension.lowercased() })
        if items.count == 1, let item = items.first {
            let ext = item.pathExtension
            return ext.isEmpty ? loc("chooseApp.title.noExtension \(FileNameCodec.displayName(of: item))") : loc("chooseApp.title \(ext)")
        }
        if extensions.count == 1, let ext = extensions.first, !ext.isEmpty {
            return loc("chooseApp.title.multipleSameType \(items.count) \(ext)")
        }
        return loc("chooseApp.title.multiple \(items.count)")
    }

    /// Whether [Always] is possible: every item has the same type (CMD-202).
    public static func allowsAlways(for items: [URL]) -> Bool {
        let types = Set(items.map { UTType(filenameExtension: $0.pathExtension)?.identifier ?? $0.pathExtension.lowercased() })
        return types.count <= 1
    }
}
