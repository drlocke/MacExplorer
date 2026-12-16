import Foundation

/// Resolves the effective view of a folder from the per-folder records, subtree rules, user
/// template defaults and built-in templates, then applies the global vetoes (Appendix B §B.4.3,
/// VIEWS-G253, VIEW-073, VIEWS-G243). It is pure: `ViewSettingsStore` (ExplorerStores) supplies
/// the records and persists them; `Records` also implements the store's mutations (Apply to
/// Folders, Reset Folders, Apply to Sub-folders, Optimize for, pins, LRU eviction) as value
/// operations so they are testable without files.
public enum ViewSettingsResolver {
    // MARK: Inputs

    /// The stable identity of a folder for view records (B.4.6): volume UUID + file resource
    /// identifier, with the POSIX path as fallback for volumes without stable IDs. Renames and
    /// moves keep the record because the identifier stays the same (VIEW-070).
    public struct FolderKey: Hashable, Codable, Sendable {
        /// The volume UUID (`volumeUUIDString`), when the volume has one.
        public var volume: String?
        /// The file resource identifier, when the volume has persistent IDs.
        public var fileID: UInt64?
        /// The POSIX path (the fallback identity and the base of path-prefix rules).
        public var path: String

        /// A key; the path is normalized (no trailing slash).
        public init(volume: String? = nil, fileID: UInt64? = nil, path: String) {
            self.volume = volume
            self.fileID = fileID
            self.path = Self.normalizedPath(path)
        }

        /// Whether the key carries a stable identifier.
        public var hasStableIdentity: Bool { volume != nil && fileID != nil }

        /// The identifier-based storage ID (`id:<volume>:<fileID>`), when available.
        public var identityID: String? {
            guard let volume, let fileID else { return nil }
            return "id:\(volume):\(fileID)"
        }

        /// The path-based storage ID (`path:<path>`).
        public var pathID: String { "path:\(path)" }

        /// The ID an entry of this folder is stored under.
        public var storageID: String { identityID ?? pathID }

        /// Whether `other` lies strictly inside this folder (by path).
        public func contains(_ other: FolderKey) -> Bool {
            let prefix = path == "/" ? "/" : path + "/"
            return other.path != path && other.path.hasPrefix(prefix)
        }

        static func normalizedPath(_ path: String) -> String {
            var result = path
            while result.count > 1 && result.hasSuffix("/") { result.removeLast() }
            return result.isEmpty ? "/" : result
        }
    }

    /// The volume performance class (VIEWS-G270), which decides the network and slow-volume
    /// policy (VIEWS-G273).
    public enum VolumeClass: String, Hashable, Codable, Sendable, CaseIterable {
        /// SSDs (APFS, HFS+), spinning disks, slow media (FAT/exFAT flash, SD cards, user-space file
        /// systems), network volumes and cloud storage (File Provider domains, iCloud Drive).
        case localFast, localRotational, localSlow, network, cloud

        /// Whether the network and slow-volume defaults apply.
        public var usesNetworkPolicy: Bool { self == .network || self == .localSlow }

        /// Whether automatic folder type detection may read the folder's listing (B.4.4 step 4).
        public var allowsContentSniffing: Bool { self == .localFast || self == .localRotational }
    }

    /// What the resolver needs to know about the folder being shown.
    public struct Context: Hashable, Sendable {
        /// A library shown as a location: its identity and *Optimize for* type.
        public struct Library: Hashable, Sendable {
            /// The library.
            public var id: LibraryID
            /// The library's *Optimize for* type.
            public var optimizedFor: FolderType

            /// A library context.
            public init(id: LibraryID, optimizedFor: FolderType) {
                self.id = id
                self.optimizedFor = optimizedFor
            }
        }

        /// The record identity of a file-system folder; `nil` for virtual locations and libraries.
        public var key: FolderKey?
        /// The template for a folder without a stored type: the known-folder type, the detection
        /// result, or the fixed template of a virtual location.
        public var detectedTemplate: FolderTemplates.TemplateID
        /// Where `detectedTemplate` came from (`known`, `detected`, `undetermined`, `fixed`).
        public var detectedSource: ViewSettings.FolderTypeSource
        /// The folder is inside iCloud Drive or a File Provider domain (Status column overlay).
        public var isCloudFolder: Bool
        /// The volume class (vetoes).
        public var volumeClass: VolumeClass
        /// A library; library views are keyed by the library, not by a folder (B.4.2).
        public var library: Library?

        /// The facts of one folder; only its key and the detected template are required.
        public init(
            key: FolderKey?,
            detectedTemplate: FolderTemplates.TemplateID,
            detectedSource: ViewSettings.FolderTypeSource = .detected,
            isCloudFolder: Bool = false,
            volumeClass: VolumeClass = .localFast,
            library: Library? = nil
        ) {
            self.key = key
            self.detectedTemplate = detectedTemplate
            self.detectedSource = detectedSource
            self.isCloudFolder = isCloudFolder
            self.volumeClass = volumeClass
            self.library = library
        }

        /// The context of a virtual location (its view record is keyed by its template, D-66).
        public static func virtual(_ template: FolderTemplates.TemplateID, volumeClass: VolumeClass = .localFast) -> Context {
            Context(key: nil, detectedTemplate: template, detectedSource: .fixed, volumeClass: volumeClass)
        }

        /// The context of a library.
        public static func library(_ id: LibraryID, optimizedFor type: FolderType) -> Context {
            Context(
                key: nil,
                detectedTemplate: .folderType(FolderType.userSelectable.contains(type) ? type : .generalItems),
                detectedSource: .library,
                library: Library(id: id, optimizedFor: type)
            )
        }

        /// Whether the context is a library.
        public var isLibrary: Bool { library != nil }

        /// Whether the context is a virtual location (record keyed by template).
        public var isVirtual: Bool { key == nil && library == nil }
    }

    /// The global settings that veto per-folder options (B.4.3 step 6).
    public struct Vetoes: Hashable, Sendable {
        /// `view.alwaysShowIcons` (VIEW-100).
        public var alwaysShowIcons: Bool
        /// `view.icons.folderContentPreviews`.
        public var folderContentPreviews: Bool
        /// `view.calculateFolderSizes`, the default of folders without their own value.
        public var calculateFolderSizesDefault: Bool
        /// `view.network.thumbnails`.
        public var networkThumbnails: Bool
        /// `view.network.folderPreviews`.
        public var networkFolderPreviews: Bool
        /// `view.network.customIcons`.
        public var networkCustomIcons: Bool
        /// `view.network.countFolderItems`.
        public var networkCountFolderItems: Bool
        /// `view.network.readContentsForColumns`.
        public var networkReadContentsForColumns: Bool

        /// The global switches that veto per-folder values; the defaults are the Appendix B defaults.
        public init(
            alwaysShowIcons: Bool = false,
            folderContentPreviews: Bool = true,
            calculateFolderSizesDefault: Bool = false,
            networkThumbnails: Bool = true,
            networkFolderPreviews: Bool = false,
            networkCustomIcons: Bool = false,
            networkCountFolderItems: Bool = false,
            networkReadContentsForColumns: Bool = true
        ) {
            self.alwaysShowIcons = alwaysShowIcons
            self.folderContentPreviews = folderContentPreviews
            self.calculateFolderSizesDefault = calculateFolderSizesDefault
            self.networkThumbnails = networkThumbnails
            self.networkFolderPreviews = networkFolderPreviews
            self.networkCustomIcons = networkCustomIcons
            self.networkCountFolderItems = networkCountFolderItems
            self.networkReadContentsForColumns = networkReadContentsForColumns
        }

        /// The vetoes from the current settings.
        public init(settings: AppSettings) {
            let view = settings.view
            self.init(
                alwaysShowIcons: view.alwaysShowIcons,
                folderContentPreviews: view.iconsFolderContentPreviews,
                calculateFolderSizesDefault: view.calculateFolderSizes,
                networkThumbnails: view.networkThumbnails,
                networkFolderPreviews: view.networkFolderPreviews,
                networkCustomIcons: view.networkCustomIcons,
                networkCountFolderItems: view.networkCountFolderItems,
                networkReadContentsForColumns: view.networkReadContentsForColumns
            )
        }
    }

    // MARK: Output

    /// Which layer of the resolution order produced the preset (B.4.3).
    public enum PresetSource: String, Hashable, Sendable {
        /// The folder's own entry (pinned or not), the nearest subtree rule, the user's template
        /// default or the built-in template (B.4.3 order).
        case pinnedEntry, folderEntry, subtreeRule, templateDefault, builtInTemplate
    }

    /// The effective view of a folder.
    public struct Resolution: Hashable, Sendable {
        /// The folder's view settings (preset after the resolution order; per-folder fields from
        /// its entry). This is what views display and what a change is recorded against.
        public var settings: ViewSettings
        /// The layer that produced the preset.
        public var presetSource: PresetSource
        /// The preset the folder would have without its own entry (the base of stored patches;
        /// "Reset This Folder" returns to it).
        public var basePreset: ViewSettings.Preset
        /// Thumbnails are drawn (VIEWS-G243: global veto, per-folder option, layout, volume).
        public var showsThumbnails: Bool
        /// The Show icon preview check box of the View Options panel is disabled because of
        /// `view.alwaysShowIcons` (VIEWS-G243).
        public var iconPreviewVetoed: Bool
        /// Folder icons show their contents (VIEW-155; off with VIEW-100 and on network volumes).
        public var showsFolderContentPreviews: Bool
        /// Custom icons are read (off on network and slow volumes by default).
        public var showsCustomIcons: Bool
        /// Folder item counts are computed for Show item info.
        public var countsFolderItems: Bool
        /// Content-derived columns are read.
        public var readsContentsForColumns: Bool
        /// Folder sizes are calculated (the folder's value, else the global default).
        public var calculatesFolderSizes: Bool
        /// Enabling folder sizes asks first (network volumes, VIEWS-G252).
        public var calculatingFolderSizesNeedsConfirmation: Bool
    }

    /// The effective view of the folder described by `context`.
    public static func resolve(
        _ context: Context,
        records: Records,
        rememberFolderViews: Bool,
        vetoes: Vetoes
    ) -> Resolution? {
        guard context.detectedTemplate.hasViewSettings || context.isLibrary else { return nil }
        let entry = records.entry(for: context)
        let usableEntry: Records.StoredEntry? = {
            guard let entry else { return nil }
            return entry.pinned || rememberFolderViews ? entry : nil
        }()

        // The folder type: a user choice wins, then an ancestor's subtree rule, then the stored
        // type (known, detected, fixed), then the detection result (B.4.4).
        let template: FolderTemplates.TemplateID
        let source: ViewSettings.FolderTypeSource
        if let usableEntry, usableEntry.folderTypeSource == .user, let stored = usableEntry.template {
            template = stored
            source = .user
        } else if !context.isVirtual, !context.isLibrary, let rule = records.nearestSubtreeRule(for: context, withTemplate: true),
                  let ruled = rule.template {
            template = ruled
            source = .subtreeRule
        } else if let usableEntry, let stored = usableEntry.template, !usableEntry.folderTypeSource.allowsRedetection {
            template = stored
            source = usableEntry.folderTypeSource
        } else {
            template = context.detectedTemplate
            source = context.detectedSource
        }

        let (base, baseSource) = basePreset(for: template, context: context, records: records)
        var preset = base
        var presetSource = baseSource
        if let usableEntry, !usableEntry.patch.isEmpty {
            preset = usableEntry.patch.applied(to: base)
            presetSource = usableEntry.pinned ? .pinnedEntry : .folderEntry
        } else if let usableEntry, usableEntry.pinned {
            presetSource = .pinnedEntry
        }

        let settings = ViewSettings(
            template: template,
            folderTypeSource: source,
            preset: preset,
            collapsedGroups: entry?.collapsedGroups ?? [],
            pinned: entry?.pinned ?? false,
            expandedFolders: rememberFolderViews ? entry?.expandedFolders ?? [] : [],
            // The folder picture is not a view setting: it is shown whatever
            // `view.rememberFolderViews` says (PANE-139, `Records.setFolderPicture`).
            folderPicture: entry?.folderPicture,
            lastUsed: entry?.lastUsed
        )
        return applyVetoes(settings: settings, presetSource: presetSource, base: base, context: context, vetoes: vetoes)
    }

    /// The preset a folder of `template` gets without its own entry: the nearest subtree rule
    /// with a preset, the user template default, or the built-in template (+ cloud overlay).
    public static func basePreset(
        for template: FolderTemplates.TemplateID,
        context: Context,
        records: Records
    ) -> (ViewSettings.Preset, PresetSource) {
        if !context.isVirtual, !context.isLibrary, let rule = records.nearestSubtreeRule(for: context, withTemplate: false),
           let preset = rule.preset {
            return (overlay(preset, context: context), .subtreeRule)
        }
        if !context.isLibrary, let preset = records.templateDefaults[template.rawValue] {
            return (overlay(preset, context: context), .templateDefault)
        }
        if let library = context.library {
            return (overlay(FolderTemplates.libraryPreset(optimizedFor: library.optimizedFor), context: context), .builtInTemplate)
        }
        let builtIn = FolderTemplates.builtInPreset(for: template)
            ?? FolderTemplates.builtInPreset(for: .generalItems)
            ?? ViewSettings.Preset(layout: .details, sort: [SortDescriptor(key: .name)], columns: [ColumnSetting(.name, width: 250)])
        return (overlay(builtIn, context: context), .builtInTemplate)
    }

    private static func overlay(_ preset: ViewSettings.Preset, context: Context) -> ViewSettings.Preset {
        context.isCloudFolder ? FolderTemplates.applyingCloudOverlay(to: preset) : preset
    }

    private static func applyVetoes(
        settings: ViewSettings,
        presetSource: PresetSource,
        base: ViewSettings.Preset,
        context: Context,
        vetoes: Vetoes
    ) -> Resolution {
        let networkPolicy = context.volumeClass.usesNetworkPolicy
        let layoutShowsThumbnails: Bool = {
            switch settings.layout {
            case .extraLargeIcons, .largeIcons, .mediumIcons:
                return ViewSettings.iconLayout(forIconSize: settings.iconSize) != .smallIcons
            case .tiles, .content: return true
            case .details: return settings.detailsIconSize >= 32
            case .smallIcons, .list: return false
            }
        }()
        let volumeAllowsThumbnails = !networkPolicy || vetoes.networkThumbnails
        let showsThumbnails = !vetoes.alwaysShowIcons && settings.showIconPreview && layoutShowsThumbnails && volumeAllowsThumbnails
        let folderPreviews = vetoes.folderContentPreviews && !vetoes.alwaysShowIcons && settings.showIconPreview
            && (!networkPolicy || vetoes.networkFolderPreviews)
        let calculates = settings.calculateFolderSizes ?? vetoes.calculateFolderSizesDefault
        return Resolution(
            settings: settings,
            presetSource: presetSource,
            basePreset: base,
            showsThumbnails: showsThumbnails,
            iconPreviewVetoed: vetoes.alwaysShowIcons,
            showsFolderContentPreviews: folderPreviews,
            showsCustomIcons: !networkPolicy || vetoes.networkCustomIcons,
            countsFolderItems: settings.showItemInfo && (!networkPolicy || vetoes.networkCountFolderItems),
            readsContentsForColumns: !networkPolicy || vetoes.networkReadContentsForColumns,
            calculatesFolderSizes: calculates,
            calculatingFolderSizesNeedsConfirmation: context.volumeClass == .network
        )
    }
}
