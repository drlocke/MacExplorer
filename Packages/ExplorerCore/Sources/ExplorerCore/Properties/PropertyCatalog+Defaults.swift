import Foundation

// Default columns, sorts and groupings per folder type and virtual location (Appendix C §C.2,
// Appendix B §B.4.2). This is the built-in template state; "Apply to Folders" stores user
// defaults on top of it and "Reset Folders" returns to it.

public extension PropertyCatalog {
    /// The built-in view templates of Appendix C §C.2.1 and §C.2.2.
    ///
    /// The first fourteen cases carry the `FolderType` raw values of Appendix B §B.4.2; the
    /// others are the fixed Home sections, the Gallery and the search inside an archive.
    /// Downloads is `FolderType.downloads` (the fixed type of `~/Downloads`).
    enum ViewTemplate: String, Hashable, Sendable, CaseIterable, Codable {
        case generalItems
        case documents
        case pictures
        case music
        case videos
        case downloads
        case searchResults
        case tagResults
        case trash
        case thisMac
        case network
        case networkHost
        case archive
        case libraries
        case homeQuickAccess
        case homeFavorites
        case homeRecent
        case homeShared
        case gallery
        case archiveSearch
        case allTags
        case storage
        case largestFiles
        case duplicates

        /// The template of a folder type. `FolderType.home` maps to the Recent section,
        /// `FolderType.device` (browsed like an archive folder) to General items.
        public init(folderType: FolderType) {
            switch folderType {
            case .generalItems: self = .generalItems
            case .documents: self = .documents
            case .pictures: self = .pictures
            case .music: self = .music
            case .videos: self = .videos
            case .downloads: self = .downloads
            case .home: self = .homeRecent
            case .thisMac: self = .thisMac
            case .network: self = .network
            case .networkHost: self = .networkHost
            case .trash: self = .trash
            case .libraries: self = .libraries
            case .gallery: self = .gallery
            case .searchResults: self = .searchResults
            case .tagView: self = .tagResults
            case .archive: self = .archive
            case .device: self = .generalItems
            case .allTags: self = .allTags
            case .storage: self = .storage
            case .largestFiles: self = .largestFiles
            case .duplicates: self = .duplicates
            }
        }

        /// The folder type whose view record stores this template's state, `nil` for the search
        /// inside an archive.
        public var folderType: FolderType? {
            switch self {
            case .generalItems: .generalItems
            case .documents: .documents
            case .pictures: .pictures
            case .music: .music
            case .videos: .videos
            case .downloads: .downloads
            case .archiveSearch: nil
            case .searchResults: .searchResults
            case .tagResults: .tagView
            case .trash: .trash
            case .thisMac: .thisMac
            case .network: .network
            case .networkHost: .networkHost
            case .archive: .archive
            case .libraries: .libraries
            case .homeQuickAccess, .homeFavorites, .homeRecent, .homeShared: .home
            case .gallery: .gallery
            case .allTags: .allTags
            case .storage: .storage
            case .largestFiles: .largestFiles
            case .duplicates: .duplicates
            }
        }

        /// The five templates offered by Properties ▸ Customize "Optimize this folder for".
        public static let userSelectable: [ViewTemplate] = [.generalItems, .documents, .pictures, .music, .videos]

        /// Whether the user can pick the template in Properties ▸ Customize.
        public var isUserSelectable: Bool { Self.userSelectable.contains(self) }

        /// Whether the template belongs to a fixed page without view settings (Home, Gallery).
        public var isFixedPage: Bool {
            switch self {
            case .homeQuickAccess, .homeFavorites, .homeRecent, .homeShared, .gallery: true
            default: false
            }
        }

        /// The localized name ("General items" / „Allgemeine Objekte“): the folder type's name,
        /// or the Home section, Gallery or archive-search name.
        public var title: String {
            switch self {
            case .homeQuickAccess: loc("folderType.homeQuickAccess")
            case .homeFavorites: loc("folderType.homeFavorites")
            case .homeRecent: loc("folderType.homeRecent")
            case .homeShared: loc("folderType.homeShared")
            case .archiveSearch: loc("folderType.archiveSearch")
            default: folderType?.title ?? rawValue
            }
        }
    }

    /// One default column: a property and its width in points.
    struct ColumnDefault: Hashable, Sendable {
        /// The property of the column.
        public let key: PropertyKey
        /// The default width in points.
        public let width: Double

        /// A column default.
        public init(_ key: PropertyKey, _ width: Double) {
            self.key = key
            self.width = width
        }

        /// A column default with the property's default width.
        public init(_ key: PropertyKey) {
            self.init(key, PropertyCatalog.descriptor(for: key)?.defaultWidth ?? 100)
        }
    }

    /// The built-in view of a template.
    struct DefaultView: Hashable, Sendable {
        /// The template the view belongs to.
        public let template: ViewTemplate
        /// The layout, `nil` for pages without a Windows layout (Gallery's justified grid).
        public let layout: ViewLayout?
        /// Whether the layout is fixed (Home sections: no layout commands).
        public let isLayoutFixed: Bool
        /// The Details columns in order (Name first), with widths.
        public var columns: [ColumnDefault]
        /// The sort descriptors (primary first).
        public let sort: [SortDescriptor]
        /// Whether the sort is the relevance order without a header indicator until the user
        /// clicks a header (search results, SRCH-025).
        public let isRelevanceSort: Bool
        /// Whether the items can be sorted by the user (Quick access keeps the pin order).
        public let isSortable: Bool
        /// The group key, `nil` for (None).
        public let groupBy: PropertyKey?
        /// The bucket kind used by the grouping when it is not the property's own kind (Gallery: months).
        public let groupBucketKind: BucketKind?
        /// The group order.
        public let groupAscending: Bool
        /// Properties the header menu adds for this template (C.2.2 notes, C.2.3).
        public let headerMenuExtras: [PropertyKey]

        /// The column keys in order.
        public var columnKeys: [PropertyKey] { columns.map(\.key) }

        /// The view with the `cloudStatus` column (56 pt) inserted after Name (cloud overlay, DEV-062).
        public func withCloudStatusColumn() -> DefaultView {
            guard !columns.contains(where: { $0.key == .cloudStatus }) else { return self }
            var copy = self
            let index = copy.columns.firstIndex { $0.key == .name }.map { $0 + 1 } ?? 0
            copy.columns.insert(ColumnDefault(.cloudStatus), at: index)
            return copy
        }
    }

    /// The built-in view of `template` (C.2.1, C.2.2). Every column carries the width of the
    /// Appendix C §C.2 table (VIEW-020, DEV-004, DEV-098), not the descriptor's default width:
    /// the descriptor widths apply to columns the user adds later (PropertyCatalog+Widths).
    static func defaultView(for template: ViewTemplate) -> DefaultView {
        let general: [ColumnDefault] = [.init(.name, 250), .init(.dateModified, 130), .init(.type, 140), .init(.size, 90)]
        let byName = [SortDescriptor(key: .name, ascending: true)]
        func view(
            _ layout: ViewLayout?, _ columns: [ColumnDefault], sort: [SortDescriptor] = byName,
            relevance: Bool = false, sortable: Bool = true, fixed: Bool = false,
            group: PropertyKey? = nil, groupKind: BucketKind? = nil, groupAscending: Bool = true,
            extras: [PropertyKey] = []
        ) -> DefaultView {
            DefaultView(
                template: template, layout: layout, isLayoutFixed: fixed, columns: columns, sort: sort,
                isRelevanceSort: relevance, isSortable: sortable, groupBy: group, groupBucketKind: groupKind,
                groupAscending: groupAscending, headerMenuExtras: extras
            )
        }
        switch template {
        case .generalItems, .documents:
            return view(.details, general)
        case .pictures:
            return view(.largeIcons, [.init(.name, 250), .init(.date, 130), .init(.tags, 140), .init(.size, 90), .init(.rating, 90)])
        case .music:
            return view(.details, [.init(.name, 250), .init(.track, 40), .init(.title, 180), .init(.artist, 150), .init(.album, 150)])
        case .videos:
            return view(.largeIcons, [.init(.name, 250), .init(.date, 130), .init(.type, 140), .init(.size, 90), .init(.duration, 80)])
        case .downloads:
            return view(.details, general, sort: [SortDescriptor(key: .dateModified, ascending: false)],
                        group: .dateModified, groupAscending: false)
        case .homeQuickAccess:
            return view(.tiles, [.init(.name, 250), .init(.location, 250)], sort: [], sortable: false, fixed: true)
        case .homeFavorites, .homeRecent:
            return view(.details, [.init(.name, 300), .init(.dateAccessed, 130), .init(.location, 250)],
                        sort: [SortDescriptor(key: .dateAccessed, ascending: false)], fixed: true,
                        extras: template == .homeRecent ? [.dateModified, .type, .size, .tags, .useCount] : [])
        case .homeShared:
            return view(.details, [.init(.name, 300), .init(.sharedBy, 150), .init(.dateModified, 130), .init(.location, 250)],
                        sort: [SortDescriptor(key: .dateModified, ascending: false)], fixed: true)
        case .thisMac:
            return view(.tiles, [.init(.name, 200), .init(.type, 140), .init(.totalSize, 90), .init(.freeSpace, 90)],
                        group: .thisMacGroup,
                        extras: [.fileSystem, .percentFull, .encryptionStatus, .protocol, .isReadOnly, .mountPoint,
                                 .device, .volumeUUID, .purgeableSpace])
        case .network:
            return view(.largeIcons, [.init(.name, 200), .init(.networkCategory, 130), .init(.workgroup, 120), .init(.networkLocation, 200)],
                        group: .networkCategory, extras: [.discoveryMethod, .ipAddress, .model, .services])
        case .networkHost:
            return view(.largeIcons, [.init(.name, 200), .init(.type, 140), .init(.comments, 250)])
        case .trash:
            return view(.details, [.init(.name, 250), .init(.originalLocation, 250), .init(.dateDeleted, 130),
                                   .init(.size, 90), .init(.type, 140), .init(.dateModified, 130)])
        case .searchResults, .archiveSearch:
            return view(.details, general + [.init(.folder, 220)],
                        sort: [SortDescriptor(key: .searchRank, ascending: false), SortDescriptor(key: .dateModified, ascending: false)],
                        relevance: true, extras: [.path, .folderPath, .searchRank])
        case .tagResults:
            return view(.details, general + [.init(.folder, 220), .init(.tags, 140)],
                        sort: [SortDescriptor(key: .dateModified, ascending: false)])
        case .archive:
            return view(.details, [.init(.name, 250), .init(.type, 140), .init(.compressedSize, 90), .init(.passwordProtected, 80),
                                   .init(.size, 90), .init(.compressionRatio, 60), .init(.dateModified, 130)],
                        extras: [.compressionMethod, .path])
        case .gallery:
            return view(nil, [.init(.name, 250), .init(.date, 130), .init(.dimensions, 100)],
                        sort: [SortDescriptor(key: .date, ascending: false)], fixed: true,
                        group: .date, groupKind: .month, groupAscending: false)
        case .libraries:
            return view(.largeIcons, [.init(.name, 250), .init(.type, 140)])
        case .allTags:
            // MAC-G020: Name, Colour, Items.
            return view(.details, [.init(.name, 250), .init(.tagColor, 110), .init(.itemCount, 70)])
        case .storage:
            return view(.details, [.init(.name, 240), .init(.storageShare, 150), .init(.storageSize, 100)],
                        sort: [SortDescriptor(key: .storageSize, ascending: false)])
        case .largestFiles:
            return view(.details, [.init(.name, 280), .init(.storageSize, 100), .init(.folder, 240), .init(.dateModified, 130)],
                        sort: [SortDescriptor(key: .storageSize, ascending: false)])
        case .duplicates:
            return view(.details, [.init(.name, 280), .init(.folder, 260), .init(.dateModified, 130), .init(.duplicateStatus, 130)],
                        group: .duplicateGroup, groupAscending: true)
        }
    }

    /// The built-in view of a folder, including the cloud overlay (C.2.1).
    static func defaultView(for template: ViewTemplate, isCloudFolder: Bool) -> DefaultView {
        let view = defaultView(for: template)
        return isCloudFolder && !template.isFixedPage ? view.withCloudStatusColumn() : view
    }

    /// The built-in view of a library optimized for `template`: that template's columns, grouped
    /// by `libraryLocation` ("Arrange by: Folder", DEV-110).
    static func libraryDefaultView(optimizedFor template: ViewTemplate) -> DefaultView {
        let base = defaultView(for: template.isUserSelectable ? template : .generalItems)
        return DefaultView(
            template: base.template, layout: base.layout, isLayoutFixed: false, columns: base.columns, sort: base.sort,
            isRelevanceSort: false, isSortable: true, groupBy: .libraryLocation, groupBucketKind: nil,
            groupAscending: true, headerMenuExtras: base.headerMenuExtras
        )
    }

    /// One "Arrange by" choice of a library (DEV-110).
    struct LibraryArrangement: Hashable, Sendable {
        /// The property the library is arranged by.
        public let key: PropertyKey
        /// The bucket kind used for the arrangement when it differs from the property's own
        /// (Month and Day of `date`).
        public let bucketKind: BucketKind?

        /// An arrangement.
        public init(_ key: PropertyKey, bucketKind: BucketKind? = nil) {
            self.key = key
            self.bucketKind = bucketKind
        }
    }

    /// The "Arrange by" choices of a library optimized for `template` (C.2.2, DEV-110).
    static func libraryArrangements(for template: ViewTemplate) -> [LibraryArrangement] {
        switch template {
        case .pictures:
            [.init(.libraryLocation), .init(.date, bucketKind: .month), .init(.date, bucketKind: .day), .init(.rating), .init(.tags)]
        case .music:
            [.init(.libraryLocation), .init(.album), .init(.artist), .init(.title), .init(.genre), .init(.rating)]
        case .videos:
            [.init(.libraryLocation), .init(.year), .init(.type), .init(.duration)]
        default:
            [.init(.libraryLocation), .init(.authors), .init(.dateModified), .init(.tags), .init(.type), .init(.name)]
        }
    }

    // MARK: - Header menu, Sort By, Group By (C.2.3)

    /// The Windows list of common columns that follows the current columns in the header menu.
    static let commonHeaderColumns: [PropertyKey] = [.dateModified, .type, .size, .dateCreated, .authors, .categories, .tags, .title]

    /// The fixed keys at the top of Sort By and Group By (Appendix A §4, VIEW-041, VIEW-050).
    static let fixedSortKeys: [PropertyKey] = [.name, .dateModified, .type, .size, .dateCreated, .tags, .dateAdded, .dateAccessed]

    /// The template-specific additions of the header menu (C.2.3).
    static func templateHeaderColumns(for template: ViewTemplate) -> [PropertyKey] {
        switch template {
        case .pictures: [.dateTaken, .dimensions, .rating, .cameraModel]
        case .music: [.duration, .genre, .year, .albumArtist]
        case .videos: [.duration, .dimensions, .frameRate]
        case .downloads: [.dateAdded, .whereFrom]
        default: []
        }
    }

    /// The checkable columns of the header context menu (VIEW-021, CMD-285): the current
    /// columns, then the Windows common columns, then the template, cloud, Git and location
    /// extras, without repeats and without keys that do not apply to the location.
    static func headerMenuColumns(
        for template: ViewTemplate,
        currentColumns: [PropertyKey],
        context: LocationContext = LocationContext()
    ) -> [PropertyKey] {
        var result: [PropertyKey] = []
        func add(_ keys: [PropertyKey]) {
            for key in keys where !result.contains(key) && (descriptor(for: key)?.inChooseDetails ?? false) {
                result.append(key)
            }
        }
        add(currentColumns)
        let isItemLocation = !(template == .thisMac || template == .network || template == .networkHost || template == .allTags)
        if isItemLocation { add(commonHeaderColumns) }
        add(templateHeaderColumns(for: template))
        if context.isCloudFolder { add([.cloudStatus, .availabilityStatus]) }
        if context.isInsideGitRepository { add([.gitStatus, .gitLastCommitMessage, .gitLastCommitDate]) }
        add(defaultView(for: template).headerMenuExtras)
        return result
    }

    /// The Sort By menu keys (VIEW-041): the fixed keys, then the other sortable visible columns
    /// in column order (`sort.byColumn`), without repeats.
    static func sortByKeys(visibleColumns: [PropertyKey]) -> [PropertyKey] {
        var result = fixedSortKeys
        for key in visibleColumns where !result.contains(key) && (descriptor(for: key)?.isSortable ?? false) {
            result.append(key)
        }
        return result
    }

    /// The Group By menu keys (VIEW-050): the fixed keys, then the other groupable visible
    /// columns in column order (`group.byColumn`), without repeats. (None) is not included.
    static func groupByKeys(visibleColumns: [PropertyKey]) -> [PropertyKey] {
        var result = fixedSortKeys
        for key in visibleColumns where !result.contains(key) && (descriptor(for: key)?.isGroupable ?? false) {
            result.append(key)
        }
        return result
    }

    /// The Sort By keys of a layout without headers: the fixed keys, then the template's other
    /// default columns in template order.
    static func sortByKeys(forHeaderlessLayoutOf template: ViewTemplate) -> [PropertyKey] {
        sortByKeys(visibleColumns: defaultView(for: template).columnKeys)
    }

    /// The Group By keys of a layout without headers.
    static func groupByKeys(forHeaderlessLayoutOf template: ViewTemplate) -> [PropertyKey] {
        groupByKeys(visibleColumns: defaultView(for: template).columnKeys)
    }

    /// The default group order of a property: its first-click direction (dates and sizes
    /// descending, B.4.1).
    static func defaultGroupAscending(for key: PropertyKey) -> Bool {
        descriptor(for: key)?.defaultSortAscending ?? true
    }
}

public extension PropertyCatalog {
    /// The legend of the attribute letters for the `attributes` header tooltip (DEV-172).
    static var attributesLegend: String { loc("property.attributes.legend") }
}
