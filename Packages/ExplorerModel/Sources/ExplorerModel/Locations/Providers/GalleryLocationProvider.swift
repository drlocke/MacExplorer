import ExplorerCore
import ExplorerSearch
import Foundation
import Observation

/// One folder of the Gallery collection.
public nonisolated struct GalleryCollectionFolder: Hashable, Sendable, Identifiable {
    /// The folder.
    public var url: URL
    /// Its display name.
    public var name: String

    /// A collection folder.
    public init(url: URL, name: String) {
        self.url = url
        self.name = name
    }

    public var id: String { url.modelPath }
}

/// The photo timeline of the Gallery (PANE-057, PANE-060, PANE-062): the items in timeline order,
/// the month sections with localized titles and the marks of the timeline scrubber.
public nonisolated struct GalleryTimeline: Hashable, Sendable {
    /// One month (or, sorted by name, the whole list).
    public struct Section: Hashable, Sendable, Identifiable {
        /// `yyyy-MM`, or `all` for the name order.
        public var id: String
        /// The year (0 for `all`).
        public var year: Int
        /// The month 1…12 (0 for `all`).
        public var month: Int
        /// "September 2026" / „September 2026“ (empty for `all`).
        public var title: String
        /// The items in timeline order.
        public var itemIDs: [ItemID]
        /// The position of the first item in ``GalleryTimeline/itemIDs``.
        public var startIndex: Int

        /// A section.
        public init(id: String, year: Int, month: Int, title: String, itemIDs: [ItemID], startIndex: Int) {
            self.id = id
            self.year = year
            self.month = month
            self.title = title
            self.itemIDs = itemIDs
            self.startIndex = startIndex
        }
    }

    /// A mark of the timeline scrubber.
    public struct Mark: Hashable, Sendable {
        /// The section.
        public var sectionID: String
        /// The position 0…1 along the timeline (proportional to the items before the section).
        public var fraction: Double
        /// A year mark (the first month of a year) or a month mark.
        public var isYear: Bool
        /// The label ("2025", "March").
        public var label: String

        /// A mark.
        public init(sectionID: String, fraction: Double, isYear: Bool, label: String) {
            self.sectionID = sectionID
            self.fraction = fraction
            self.isYear = isYear
            self.label = label
        }
    }

    /// The sections in order.
    public var sections: [Section]
    /// Every item in timeline order (Quick Look ←/→ follow it, PANE-067).
    public var itemIDs: [ItemID]
    /// The scrubber marks.
    public var marks: [Mark]

    /// A timeline (``GalleryModel/timeline(for:sort:filter:calendar:locale:)`` computes them).
    public init(sections: [Section], itemIDs: [ItemID], marks: [Mark]) {
        self.sections = sections
        self.itemIDs = itemIDs
        self.marks = marks
    }

    /// An empty timeline.
    public static let empty = GalleryTimeline(sections: [], itemIDs: [], marks: [])

    /// The section at a scrubber position 0…1 (click and drag on the scrubber).
    public func section(atFraction fraction: Double) -> Section? {
        guard !sections.isEmpty, !itemIDs.isEmpty else { return nil }
        let index = Int((min(max(fraction, 0), 1) * Double(itemIDs.count)).rounded(.down))
        return sections.last { $0.startIndex <= min(index, itemIDs.count - 1) } ?? sections.first
    }

    /// The section after or before `sectionID` (VoiceOver increment/decrement of the scrubber).
    public func adjacentSection(to sectionID: String, forward: Bool) -> Section? {
        guard let index = sections.firstIndex(where: { $0.id == sectionID }) else { return sections.first }
        let next = forward ? index + 1 : index - 1
        return sections.indices.contains(next) ? sections[next] : nil
    }
}

/// The Gallery of the app (PANE-058, PANE-062, PANE-066): the collection folders
/// (`navigation.gallery.collection`, default Pictures, Desktop, Downloads), the per-tab
/// Collection filter, the sort order (`ui.gallery.sort`), the thumbnail size
/// (`ui.gallery.thumbnailSize`) and the timeline computation.
@Observable
public final class GalleryModel {
    /// The collection folders (duplicates and subfolders of included folders listed once).
    public private(set) var collection: [GalleryCollectionFolder] = []

    @ObservationIgnored private weak var app: AppModel?
    @ObservationIgnored private var token: ObserverToken?

    /// The thumbnail row heights (PANE-061).
    public static let thumbnailSizes: ClosedRange<Double> = 80...400

    init(app: AppModel) {
        self.app = app
    }

    /// Starts following the collection setting (the app calls it once).
    func start() {
        guard token == nil, let app else { return }
        updateCollection()
        token = app.observeSettings([AppSettings.Keys.navigationGalleryCollection.name]) { [weak self] in self?.updateCollection() }
    }

    /// Stops following (tear-down).
    func stop() {
        token?.cancel()
        token = nil
    }

    private func updateCollection() {
        guard let app else { return }
        let home = app.homeDirectory
        var seen: [String] = []
        var folders: [GalleryCollectionFolder] = []
        for bookmark in app.settings[AppSettings.Keys.navigationGalleryCollection] {
            let url = LibraryLocationProvider.url(of: bookmark, home: home)
            let path = url.modelPath
            guard !seen.contains(where: { path == $0 || path.hasPrefix($0 == "/" ? "/" : $0 + "/") }) else { continue }
            seen.append(path)
            folders.append(GalleryCollectionFolder(url: URL(filePath: path, directoryHint: .isDirectory), name: app.displayName(ofFolder: url)))
        }
        collection = folders
    }

    /// Manage Collection ▸ OK (PANE-059): stores the folders as bookmarks (the query restarts).
    public func setCollection(_ folders: [URL]) async {
        guard let resolver = app?.bookmarks else { return }
        let bookmarks = await Task.detached { folders.map { resolver.bookmark(for: $0) } }.value
        _ = app?.stores.settings.set(bookmarks, for: AppSettings.Keys.navigationGalleryCollection)
    }

    // MARK: Collection filter (per tab)

    /// "All Collections" / „Alle Sammlungen“.
    public nonisolated static var allCollectionsTitle: String { loc("gallery.collection.all") }
    /// "Manage Collection…" / „Sammlung verwalten …“.
    public nonisolated static var manageCollectionTitle: String { loc("gallery.collection.manage") }

    /// The folder a tab's Collection filter narrows to (`nil`: All Collections; a folder that
    /// left the collection falls back to All Collections).
    public func collectionFilter(of tab: TabModel) -> GalleryCollectionFolder? {
        guard let path = tab.galleryCollectionFilter else { return nil }
        return collection.first { $0.url.modelPath == path }
    }

    /// Chooses a tab's Collection filter (kept per tab and in the session).
    public func setCollectionFilter(_ folder: GalleryCollectionFolder?, in tab: TabModel) {
        tab.galleryCollectionFilter = folder?.url.modelPath
        app?.sessionDidChange()
    }

    // MARK: Sort and size

    /// The sort order (`ui.gallery.sort`).
    public var sort: AppSettings.GallerySort { app?.settings[AppSettings.Keys.uiGallerySort] ?? .dateTakenNewest }

    /// Sets the sort order (persisted, every Gallery follows).
    public func setSort(_ sort: AppSettings.GallerySort) {
        _ = app?.stores.settings.set(sort, for: AppSettings.Keys.uiGallerySort)
    }

    /// The thumbnail row height (`ui.gallery.thumbnailSize`, 80–400 pt).
    public var thumbnailSize: Double {
        min(max(app?.settings[AppSettings.Keys.uiGalleryThumbnailSize] ?? 180, Self.thumbnailSizes.lowerBound), Self.thumbnailSizes.upperBound)
    }

    /// Sets the thumbnail row height (clamped, persisted).
    public func setThumbnailSize(_ size: Double) {
        let clamped = min(max(size, Self.thumbnailSizes.lowerBound), Self.thumbnailSizes.upperBound)
        _ = app?.stores.settings.set(clamped, for: AppSettings.Keys.uiGalleryThumbnailSize)
    }

    // MARK: Timeline

    /// The timeline of a tab's Gallery items (off the main actor; the Collection filter and the
    /// sort order applied).
    public func timeline(for tab: TabModel) async -> GalleryTimeline {
        let table = tab.directory?.table ?? .empty
        let filter = collectionFilter(of: tab)?.url
        let sort = sort
        let locale = LocalizationOverride.formattingLocale
        return await Task.detached(priority: .userInitiated) {
            Self.timeline(for: table.items, sort: sort, filter: filter, calendar: Calendar(identifier: .gregorian), locale: locale)
        }.value
    }

    /// The date an item is placed by (PANE-062): images by Date taken, videos by Media created,
    /// then the creation date, then the modification date.
    public nonisolated static func timelineDate(of item: FileItem) -> Date? {
        for key in [PropertyKey.dateTaken, .mediaCreated, .date, .contentCreated] {
            if case .date(let date)? = item.extra[key] { return date }
        }
        return item.dateCreated ?? item.dateModified
    }

    /// Computes a timeline (pure).
    public nonisolated static func timeline(for items: [FileItem], sort: AppSettings.GallerySort, filter: URL?, calendar: Calendar,
                                            locale: Locale) -> GalleryTimeline {
        let prefix = filter.map { $0.modelPath == "/" ? "/" : $0.modelPath + "/" }
        let included = items.filter { item in
            guard !item.isFolderLike, !item.url.path(percentEncoded: false).contains(".photoslibrary/") else { return false }
            if let prefix { return item.url.modelPath.hasPrefix(prefix) }
            return true
        }
        let dated = included.map { item -> (FileItem, Date) in
            let date = sort == .dateModified ? (item.dateModified ?? timelineDate(of: item)) : timelineDate(of: item)
            return (item, date ?? .distantPast)
        }
        let ordered: [(FileItem, Date)]
        switch sort {
        case .dateTakenNewest, .dateModified:
            ordered = dated.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.url.path < $1.0.url.path }
        case .dateTakenOldest:
            ordered = dated.sorted { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0.url.path < $1.0.url.path }
        case .name:
            let compare = NaturalCompare(numeric: true, locale: locale)
            ordered = dated.sorted { compare.compare($0.0.displayName, $1.0.displayName) == .orderedAscending }
        }
        let ids = ordered.map(\.0.id)
        guard sort != .name else {
            let section = Section(id: "all", year: 0, month: 0, title: "", itemIDs: ids, startIndex: 0)
            return GalleryTimeline(sections: ids.isEmpty ? [] : [section], itemIDs: ids, marks: [])
        }
        var sections: [Section] = []
        for (index, entry) in ordered.enumerated() {
            let components = calendar.dateComponents([.year, .month], from: entry.1)
            let year = components.year ?? 0
            let month = components.month ?? 0
            let id = String(format: "%04d-%02d", year, month)
            if sections.last?.id == id {
                sections[sections.count - 1].itemIDs.append(entry.0.id)
            } else {
                sections.append(Section(id: id, year: year, month: month, title: monthTitle(year: year, month: month, calendar: calendar, locale: locale),
                                        itemIDs: [entry.0.id], startIndex: index))
            }
        }
        var marks: [Mark] = []
        var lastYear: Int?
        let count = Double(max(ids.count, 1))
        for section in sections {
            let isYear = section.year != lastYear
            lastYear = section.year
            let label = isYear ? String(section.year) : monthName(section.month, calendar: calendar, locale: locale)
            marks.append(Mark(sectionID: section.id, fraction: Double(section.startIndex) / count, isYear: isYear, label: label))
        }
        return GalleryTimeline(sections: sections, itemIDs: ids, marks: marks)
    }

    private typealias Section = GalleryTimeline.Section
    private typealias Mark = GalleryTimeline.Mark

    /// "September 2026" in the UI language.
    public nonisolated static func monthTitle(year: Int, month: Int, calendar: Calendar, locale: Locale) -> String {
        guard year > 1, let date = calendar.date(from: DateComponents(year: year, month: month, day: 1)) else { return loc("gallery.section.undated") }
        var style = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar).year().month(.wide)
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }

    private nonisolated static func monthName(_ month: Int, calendar: Calendar, locale: Locale) -> String {
        var calendar = calendar
        calendar.locale = locale
        let names = calendar.standaloneMonthSymbols
        return names.indices.contains(month - 1) ? names[month - 1] : ""
    }

    /// The search roots of the Gallery (the collection folders).
    public var roots: [URL] { collection.map(\.url) }
}

/// The provider of `Location.gallery` (PANE-057, PANE-058, PANE-066): every picture and video of
/// the collection folders (Spotlight with the crawler fallback of ExplorerSearch), live, without
/// the contents of packages such as the Photos library. A collection change restarts the query.
public final class GalleryLocationProvider: LocationProvider {
    public let identifier = "gallery"
    /// The Gallery model.
    public let gallery: GalleryModel
    private let runner: any SearchRunning
    private let scheduler: any ModelScheduling
    private weak var app: AppModel?

    init(gallery: GalleryModel, runner: any SearchRunning, app: AppModel) {
        self.gallery = gallery
        self.runner = runner
        self.app = app
        scheduler = app.scheduler
    }

    public func handles(_ location: Location) -> Bool { location == .gallery }

    public func capabilities(for location: Location) -> LocationCapabilities {
        LocationCapabilities(
            canCreateItems: false, canPaste: false, canRenameItems: true, canMoveItemsToTrash: true, canDeleteItems: true, canCutItems: true,
            dropBehavior: .refuse, pasteDestination: nil, isSpringTarget: false, supportsSearch: true, supportsFilters: true,
            supportsHiddenItems: false, isLive: true, hasSections: false, viewTemplate: nil, itemsComeFromSeveralFolders: true
        )
    }

    /// The search request of the Gallery.
    public static let request = SearchRequest(query: "", scope: .gallery)

    public func makeSession(for location: Location, configuration: LocationLoadConfiguration) -> any LocationSession {
        let gallery = gallery
        let runner = runner
        let scheduler = scheduler
        var roots = gallery.roots
        return WrappingLocationSession(observe: { [weak app] changed in
            guard let app else { return [] }
            // The query restarts only when the collection folders really changed.
            return [app.observeSettings([AppSettings.Keys.navigationGalleryCollection.name]) {
                guard gallery.roots != roots else { return }
                roots = gallery.roots
                changed()
            }]
        }, isIncluded: { item in
            !item.isFolderLike && !item.url.path(percentEncoded: false).contains(".photoslibrary/")
        }, make: { [weak app] in
            let session = SearchResultsSession(request: Self.request, run: SearchRun(request: Self.request), runner: runner, scheduler: scheduler,
                                               settings: { app?.settings ?? AppSettings() },
                                               locations: SearchEngine.Locations(galleryRoots: gallery.roots), seed: nil, alwaysLive: true)
            session.tagColor = { app?.stores.tags.entry(named: $0)?.color ?? .none }
            return session
        })
    }
}
