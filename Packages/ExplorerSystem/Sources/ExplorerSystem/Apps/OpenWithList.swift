import Foundation

/// The contents of *Open With ▸* / *Always Open With ▸* for one or more targets (DEV-185, CMD-201).
///
/// Order (Finder): the default app first, then every other capable app sorted by localized
/// display name (case- and diacritic-insensitive). For a multiple selection the list is the
/// intersection of the per-file lists; the default marker appears only when every target shares
/// the same default. The command surface appends *App Store…* and *Choose Another App…*.
public struct OpenWithList: Sendable, Hashable {
    /// One app row.
    public struct Entry: Sendable, Hashable, Identifiable {
        public var application: ApplicationInfo
        /// The shared default app of every target ("TextEdit (default)").
        public var isDefault: Bool
        /// Another installed copy has the same name, so the title carries the version.
        public var showsVersion: Bool
        /// This app is the per-file default of every target (check mark in *Always Open With ▸*).
        public var isPerFileDefault: Bool

        public init(application: ApplicationInfo, isDefault: Bool, showsVersion: Bool = false, isPerFileDefault: Bool = false) {
            self.application = application
            self.isDefault = isDefault
            self.showsVersion = showsVersion
            self.isPerFileDefault = isPerFileDefault
        }

        public var id: String { application.id }

        /// The menu title: "TextEdit", "TextEdit (default)" / „TextEdit (Standard)“, "Xcode (16.4)".
        public var title: String {
            var name = application.name
            if showsVersion, let version = application.version { name += " (\(version))" }
            return isDefault ? loc("apps.openWith.defaultTitle \(name)") : name
        }
    }

    /// The rows in menu order.
    public var entries: [Entry]
    /// The shared default app of all targets, if any.
    public var defaultApplication: ApplicationInfo?
    /// The Mac App Store search for the targets' extension (`file.findAppInAppStore`).
    public var appStoreSearchURL: URL?

    public init(entries: [Entry], defaultApplication: ApplicationInfo?, appStoreSearchURL: URL?) {
        self.entries = entries
        self.defaultApplication = defaultApplication
        self.appStoreSearchURL = appStoreSearchURL
    }

    /// No app can open the targets: the submenu only offers App Store… and Choose Another App….
    public var isEmpty: Bool { entries.isEmpty }

    /// Builds the list from per-target app lists.
    ///
    /// - Parameters:
    ///   - perTarget: for each target its capable apps (default first) and its default app.
    ///   - perFileDefaults: for each target the per-file default (only when it differs from the
    ///     type default), for the check mark of *Always Open With ▸*.
    ///   - locale: the locale of the name comparison.
    public static func build(
        perTarget: [(applications: [ApplicationInfo], defaultApplication: ApplicationInfo?)],
        perFileDefaults: [ApplicationInfo?] = [],
        appStoreSearchURL: URL?,
        locale: Locale = .autoupdatingCurrent
    ) -> OpenWithList {
        guard let first = perTarget.first else {
            return OpenWithList(entries: [], defaultApplication: nil, appStoreSearchURL: appStoreSearchURL)
        }
        // Intersection by bundle identity, keeping the first target's metadata.
        var common = deduplicated(first.applications + [first.defaultApplication].compactMap { $0 })
        for target in perTarget.dropFirst() {
            let ids = Set((target.applications + [target.defaultApplication].compactMap { $0 }).map(\.id))
            common.removeAll { !ids.contains($0.id) }
        }
        let defaults = perTarget.map(\.defaultApplication?.id)
        let sharedDefaultID = (defaults.first ?? nil).flatMap { id in defaults.allSatisfy { $0 == id } ? id : nil }
        let sharedDefault = sharedDefaultID.flatMap { id in common.first { $0.id == id } }

        let perFileIDs = perFileDefaults.map { $0?.id }
        let sharedPerFileID = perFileIDs.count == perTarget.count
            ? (perFileIDs.first ?? nil).flatMap { id in perFileIDs.allSatisfy { $0 == id } ? id : nil }
            : nil

        let others = common.filter { $0.id != sharedDefaultID }.sorted { lhs, rhs in
            let order = lhs.name.compare(rhs.name, options: [.caseInsensitive, .diacriticInsensitive], range: nil, locale: locale)
            if order != .orderedSame { return order == .orderedAscending }
            return (lhs.version ?? "").compare(rhs.version ?? "", options: [.numeric]) == .orderedDescending
        }
        let ordered = (sharedDefault.map { [$0] } ?? []) + others
        let nameCounts = Dictionary(grouping: ordered, by: { $0.name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: locale) })
            .mapValues(\.count)
        let entries = ordered.map { application in
            Entry(
                application: application,
                isDefault: application.id == sharedDefaultID,
                showsVersion: (nameCounts[application.name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: locale)] ?? 0) > 1,
                isPerFileDefault: application.id == sharedPerFileID
            )
        }
        return OpenWithList(entries: entries, defaultApplication: sharedDefault, appStoreSearchURL: appStoreSearchURL)
    }

    /// Removes duplicate bundles, keeping the first occurrence.
    static func deduplicated(_ applications: [ApplicationInfo]) -> [ApplicationInfo] {
        var seen = Set<String>()
        return applications.filter { seen.insert($0.id).inserted }
    }
}
