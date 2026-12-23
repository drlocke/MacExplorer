import Foundation

/// The built-in folder type templates with the exact Windows defaults of Appendix B §B.4.2 and
/// Appendix C §C.2.1/§C.2.2 (VIEW-020, VIEW-058, VIEW-071, VIEW-077).
///
/// Appendix C owns the column sets and widths; a catalog test compares every template with the
/// appendix tables.
public enum FolderTemplates {
    /// The identity of a template: a ``FolderType`` of Appendix B §B.4.2.
    ///
    /// ``downloads`` and `.folderType(.downloads)` are the same template (they compare and hash
    /// equal); ``init(folderType:)`` produces the ``downloads`` spelling. The raw value is the
    /// `FolderType` raw value; the legacy spelling `tagView` is still accepted when decoding.
    public enum TemplateID: Hashable, Sendable, CustomStringConvertible {
        /// The template of a folder type.
        case folderType(FolderType)
        /// The fixed Downloads template of `~/Downloads` (``FolderType/downloads``).
        case downloads

        /// General items.
        public static let generalItems = TemplateID.folderType(.generalItems)
        /// Documents.
        public static let documents = TemplateID.folderType(.documents)
        /// Pictures.
        public static let pictures = TemplateID.folderType(.pictures)
        /// Music.
        public static let music = TemplateID.folderType(.music)
        /// Videos.
        public static let videos = TemplateID.folderType(.videos)
        /// Search results.
        public static let searchResults = TemplateID.folderType(.searchResults)
        /// Tag views (raw value `tagResults`).
        public static let tagResults = TemplateID.folderType(.tagView)
        /// Trash.
        public static let trash = TemplateID.folderType(.trash)
        /// This Mac.
        public static let thisMac = TemplateID.folderType(.thisMac)
        /// Network.
        public static let network = TemplateID.folderType(.network)
        /// The share list of a network host.
        public static let networkHost = TemplateID.folderType(.networkHost)
        /// A compressed folder.
        public static let archive = TemplateID.folderType(.archive)
        /// The Libraries root.
        public static let libraries = TemplateID.folderType(.libraries)
        /// A camera or phone.
        public static let device = TemplateID.folderType(.device)
        /// The All Tags folder (MAC-G020).
        public static let allTags = TemplateID.folderType(.allTags)

        /// The three lists of a disk space analysis (DEV-206 … DEV-208).
        public static let storageLists: [TemplateID] = [.folderType(.storage), .folderType(.largestFiles), .folderType(.duplicates)]

        /// Every template that has a built-in view, in B.4.2 order (plus devices, DEV-028, All
        /// Tags, MAC-G020, and the disk space analysis, DEV-206).
        public static let allWithViews: [TemplateID] = [
            .generalItems, .documents, .pictures, .music, .videos, .downloads, .searchResults, .tagResults,
            .trash, .thisMac, .network, .networkHost, .archive, .libraries, .device, .allTags,
        ] + storageLists

        /// The five types a user can choose in Properties ▸ Customize (VIEW-071).
        public static let userSelectable: [TemplateID] = FolderType.userSelectable.map(TemplateID.folderType)

        /// The template of a folder type (``downloads`` for ``FolderType/downloads``).
        public init(folderType: FolderType) {
            self = folderType == .downloads ? .downloads : .folderType(folderType)
        }

        /// The template for a stored raw value (`nil` for unknown values).
        public init?(rawValue: String) {
            guard let type = FolderType(rawValue: rawValue) else { return nil }
            self.init(folderType: type)
        }

        /// The stored raw value (the `FolderType` raw value of B.4.2).
        public var rawValue: String { folderType.rawValue }

        /// The raw value.
        public var description: String { rawValue }

        /// The folder type of the template (``FolderType/downloads`` for Downloads). Properties ▸
        /// Customize shows ``FolderType/optimizeForChoice`` instead.
        public var folderType: FolderType {
            switch self {
            case .downloads: .downloads
            case .folderType(let type): type
            }
        }

        /// Both spellings of Downloads are the same template.
        public static func == (lhs: TemplateID, rhs: TemplateID) -> Bool { lhs.folderType == rhs.folderType }

        /// Hashes the folder type, consistent with ``==(_:_:)``.
        public func hash(into hasher: inout Hasher) { hasher.combine(folderType) }

        /// Whether the user can choose the template in Properties ▸ Customize.
        public var isUserSelectable: Bool { folderType.isUserSelectable }

        /// Whether the template belongs to a virtual location (its view record is keyed by the
        /// template, D-66).
        public var isVirtualLocation: Bool {
            switch folderType {
            case .generalItems, .documents, .pictures, .music, .videos, .downloads: false
            case .home, .thisMac, .network, .networkHost, .trash, .libraries, .gallery, .searchResults, .tagView,
                 .archive, .device, .allTags, .storage, .largestFiles, .duplicates: true
            }
        }

        /// Home and Gallery are fixed pages without view settings (B.4.2).
        public var hasViewSettings: Bool { folderType != .home && folderType != .gallery }

        /// The localized template name ("General items" / „Allgemeine Objekte“).
        public var title: String { folderType.title }

        /// The String Catalog key of the name (``FolderType/titleKey``).
        public var titleKey: String { folderType.titleKey }
    }

    /// The template of a virtual location, or `nil` for real folders (whose template comes from
    /// detection) and for Home and Gallery.
    public static func templateID(for location: Location) -> TemplateID? {
        switch location {
        case .folder, .library, .special: nil
        case .home, .gallery, .comparison, .servers: nil
        case .thisMac: .thisMac
        case .network: .network
        case .networkHost: .networkHost
        case .trash: .trash
        case .libraries: .libraries
        case .search: .searchResults
        case .archive: .archive
        case .tag: .tagResults
        case .allTags: .allTags
        case .storage(let view): .folderType(view.mode.folderType)
        case .device: .device
        }
    }

    // MARK: Built-in presets

    /// Columns with exactly the widths of the Appendix C §C.2 tables (VIEW-020, DEV-004, DEV-098).
    /// The measured descriptor widths (``PropertyCatalog/measuredDefaultWidths``) apply only to
    /// columns the user adds later; Reset Columns to Default returns to these widths.
    private static func columns(_ pairs: [(PropertyKey, Double)]) -> [ColumnSetting] {
        pairs.map { ColumnSetting($0.0, width: $0.1) }
    }

    private static let generalColumns = columns([(.name, 250), (.dateModified, 130), (.type, 140), (.size, 90)])
    private static let nameAscending = [SortDescriptor(key: .name, ascending: true)]

    /// The built-in preset of a template, or `nil` for Home and Gallery.
    public static func builtInPreset(for template: TemplateID) -> ViewSettings.Preset? {
        switch template.folderType {
        case .downloads:
            // VIEW-058: General columns, Date modified ↓, grouped by Date modified ↓.
            return ViewSettings.Preset(
                layout: .details,
                sort: [SortDescriptor(key: .dateModified, ascending: false)],
                groupBy: .dateModified,
                groupAscending: false,
                columns: generalColumns
            )
        case .generalItems, .documents:
            return ViewSettings.Preset(layout: .details, sort: nameAscending, columns: generalColumns)
        case .pictures:
            return ViewSettings.Preset(
                layout: .largeIcons, sort: nameAscending,
                columns: columns([(.name, 250), (.date, 130), (.tags, 140), (.size, 90), (.rating, 90)])
            )
        case .music:
            return ViewSettings.Preset(
                layout: .details, sort: nameAscending,
                columns: columns([(.name, 250), (.track, 40), (.title, 180), (.artist, 150), (.album, 150)])
            )
        case .videos:
            return ViewSettings.Preset(
                layout: .largeIcons, sort: nameAscending,
                columns: columns([(.name, 250), (.date, 130), (.type, 140), (.size, 90), (.duration, 80)])
            )
        case .searchResults:
            // SRCH-023, SRCH-025: relevance, then Date modified ↓; no header indicator until a
            // header is clicked.
            return ViewSettings.Preset(
                layout: .details,
                sort: [SortDescriptor(key: .searchRank, ascending: false), SortDescriptor(key: .dateModified, ascending: false)],
                showsSortIndicator: false,
                columns: generalColumns + columns([(.folder, 220)])
            )
        case .tagView:
            return ViewSettings.Preset(
                layout: .details,
                sort: [SortDescriptor(key: .dateModified, ascending: false)],
                columns: generalColumns + columns([(.folder, 220), (.tags, 140)])
            )
        case .trash:
            return ViewSettings.Preset(
                layout: .details, sort: nameAscending,
                columns: columns([(.name, 250), (.originalLocation, 250), (.dateDeleted, 130), (.size, 90), (.type, 140), (.dateModified, 130)])
            )
        case .thisMac:
            // Folders in their fixed order, volumes by name with the startup volume first; the
            // order inside the groups is applied by the This Mac provider.
            return ViewSettings.Preset(
                layout: .tiles, sort: nameAscending, groupBy: .thisMacGroup, groupAscending: true,
                columns: columns([(.name, 200), (.type, 140), (.totalSize, 90), (.freeSpace, 90)])
            )
        case .network:
            return ViewSettings.Preset(
                layout: .largeIcons, sort: nameAscending, groupBy: .networkCategory, groupAscending: true,
                columns: columns([(.name, 200), (.networkCategory, 130), (.workgroup, 120), (.networkLocation, 200)])
            )
        case .networkHost:
            return ViewSettings.Preset(
                layout: .largeIcons, sort: nameAscending,
                columns: columns([(.name, 200), (.type, 140), (.comments, 250)])
            )
        case .archive:
            return ViewSettings.Preset(
                layout: .details, sort: nameAscending,
                columns: columns([
                    (.name, 250), (.type, 140), (.compressedSize, 90), (.passwordProtected, 80), (.size, 90),
                    (.compressionRatio, 60), (.dateModified, 130),
                ])
            )
        case .libraries:
            return ViewSettings.Preset(layout: .largeIcons, sort: nameAscending, columns: columns([(.name, 250), (.type, 140)]))
        case .device:
            // DEV-028: the device's folders with thumbnails and the basic columns Name, Date,
            // Size, Type.
            return ViewSettings.Preset(
                layout: .largeIcons, sort: nameAscending,
                columns: columns([(.name, 250), (.date, 130), (.size, 90), (.type, 140)])
            )
        case .allTags:
            // MAC-G020: every tag with Name, Colour and Items, by name.
            return ViewSettings.Preset(
                layout: .details, sort: nameAscending,
                columns: columns([(.name, 250), (.tagColor, 110), (.itemCount, 70)])
            )
        case .storage:
            return ViewSettings.Preset(
                layout: .details, sort: [SortDescriptor(key: .storageSize, ascending: false)],
                columns: columns([(.name, 240), (.storageShare, 150), (.storageSize, 100)])
            )
        case .largestFiles:
            return ViewSettings.Preset(
                layout: .details, sort: [SortDescriptor(key: .storageSize, ascending: false)],
                columns: columns([(.name, 280), (.storageSize, 100), (.folder, 240), (.dateModified, 130)])
            )
        case .duplicates:
            return ViewSettings.Preset(
                layout: .details, sort: nameAscending, groupBy: .duplicateGroup, groupAscending: true,
                columns: columns([(.name, 280), (.folder, 260), (.dateModified, 130), (.duplicateStatus, 130)])
            )
        case .home, .gallery:
            return nil
        }
    }

    /// The Status column inserted after Name in cloud folders (C.2.1 "cloud overlay", DEV-062).
    public static let cloudStatusColumn = ColumnSetting(.cloudStatus, width: 56)

    /// `preset` with the cloud overlay applied: the Status column after Name (unless present).
    public static func applyingCloudOverlay(to preset: ViewSettings.Preset) -> ViewSettings.Preset {
        guard !preset.columns.contains(where: { $0.key == .cloudStatus }) else { return preset }
        var copy = preset
        copy.columns.insert(cloudStatusColumn, at: min(1, copy.columns.count))
        return copy
    }

    /// The preset of a library: its *Optimize for* template, grouped by `libraryLocation`
    /// ("Arrange by: Folder", C.2.2, DEV-110).
    public static func libraryPreset(optimizedFor type: FolderType) -> ViewSettings.Preset {
        let template = TemplateID.folderType(FolderType.userSelectable.contains(type) ? type : .generalItems)
        var preset = builtInPreset(for: template) ?? ViewSettings.Preset(layout: .details, sort: nameAscending, columns: generalColumns)
        preset.groupBy = .libraryLocation
        preset.groupAscending = true
        return preset
    }

    // MARK: Header menu extras (C.2.3)

    /// The Windows "common columns" of the header menu after the current columns (VIEW-021).
    public static let commonHeaderColumns: [PropertyKey] = [.dateModified, .type, .size, .dateCreated, .authors, .categories, .tags, .title]

    /// The per-template and per-location extras of the header menu (C.2.3, C.2.2).
    public static func headerMenuExtras(for template: TemplateID, isCloudFolder: Bool = false, isInRepository: Bool = false) -> [PropertyKey] {
        var extras: [PropertyKey]
        switch template.folderType {
        case .downloads: extras = [.dateAdded, .whereFrom]
        case .pictures: extras = [.dateTaken, .dimensions, .rating, .cameraModel]
        case .music: extras = [.duration, .genre, .year, .albumArtist]
        case .videos: extras = [.duration, .dimensions, .frameRate]
        case .thisMac:
            extras = [.fileSystem, .percentFull, .encryptionStatus, .protocol, .isReadOnly, .mountPoint, .device, .volumeUUID, .purgeableSpace]
        case .network: extras = [.discoveryMethod, .ipAddress, .model, .services]
        case .searchResults: extras = [.path, .folderPath, .searchRank]
        case .archive: extras = [.compressionMethod, .path]
        case .generalItems, .documents, .home, .networkHost, .trash, .libraries, .gallery, .tagView, .device, .allTags, .storage, .largestFiles, .duplicates: extras = []
        }
        if isCloudFolder { extras += [.cloudStatus, .availabilityStatus] }
        if isInRepository { extras += [.gitStatus, .gitLastCommitMessage, .gitLastCommitDate] }
        return extras
    }
}

// MARK: - Codable

extension FolderTemplates.TemplateID: Codable {
    /// Decodes the raw value (legacy spellings accepted, see ``FolderType/init(rawValue:)``).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let value = Self(rawValue: raw) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown folder type \(raw)")
        }
        self = value
    }

    /// Encodes the B.4.2 raw value.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
