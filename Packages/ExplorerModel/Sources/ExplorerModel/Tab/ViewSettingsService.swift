import ExplorerCore
import ExplorerStores
import Foundation

/// The resolved view settings of a location (VIEW-076: per folder, never per tab).
public nonisolated struct ResolvedViewSettings: Hashable, Sendable {
    /// The effective settings.
    public var settings: ViewSettings
    /// The resolver's full result (`nil` for fixed pages without view settings).
    public var resolution: ViewSettingsResolver.Resolution?
    /// The resolution context (records changes go through it).
    public var context: ViewSettingsResolver.Context?

    /// A resolution.
    public init(settings: ViewSettings, resolution: ViewSettingsResolver.Resolution?, context: ViewSettingsResolver.Context?) {
        self.settings = settings
        self.resolution = resolution
        self.context = context
    }

    /// The General items view (locations without their own view settings).
    public static var fallback: ResolvedViewSettings {
        let preset = FolderTemplates.builtInPreset(for: .generalItems)
            ?? ViewSettings.Preset(layout: .details, sort: [ExplorerCore.SortDescriptor(key: .name)],
                                   columns: [ColumnSetting(.name, width: 280), ColumnSetting(.dateModified, width: 160),
                                             ColumnSetting(.type, width: 140), ColumnSetting(.size, width: 90)])
        return ResolvedViewSettings(settings: ViewSettings(template: .generalItems, folderTypeSource: .fixed, preset: preset), resolution: nil, context: nil)
    }

    /// Whether the location is a fixed page (Home, Gallery) without view settings.
    public var isFixedPage: Bool { resolution == nil && context == nil }
}

/// Resolves and records per-folder view settings through `ViewSettingsStore` (B.4.3).
///
/// Folders are keyed by volume and file ID (`folderKey(for:)`); their type comes from the stored
/// choice, a subtree rule or `FolderTypeDetector` (children sampled after the first batch);
/// virtual locations are keyed by their template (D-66); the network vetoes follow the volume
/// class (VIEWS-G273).
public final class ViewSettingsService {
    private let store: ViewSettingsStore
    private let knownFolders: FolderTypeDetector.KnownFolders
    /// `view.autoDetectFolderType`.
    public var autoDetect: Bool

    /// A service over the store.
    public init(store: ViewSettingsStore, knownFolders: FolderTypeDetector.KnownFolders, autoDetect: Bool = true) {
        self.store = store
        self.knownFolders = knownFolders
        self.autoDetect = autoDetect
    }

    /// The resolver's volume class of a Core volume class.
    public nonisolated static func resolverVolumeClass(_ volumeClass: VolumeClass?) -> ViewSettingsResolver.VolumeClass {
        guard let volumeClass else { return .localFast }
        return ViewSettingsResolver.VolumeClass(rawValue: volumeClass.rawValue) ?? .localFast
    }

    /// Resolves the view of a location.
    ///
    /// - Parameters:
    ///   - location: the location.
    ///   - capabilities: its capabilities (the view template of virtual locations).
    ///   - children: the first batch, for automatic folder type detection.
    ///   - volumeClass: the class of the folder's volume (network vetoes, no content sniffing).
    ///   - isCloudFolder: iCloud Drive or a File Provider domain (the cloud column overlay).
    ///   - isPackageContents: a package shown as a folder (General items, NAV-006).
    public func resolve(_ location: Location, capabilities: LocationCapabilities, children: [FileItem]?, volumeClass: VolumeClass?,
                        isCloudFolder: Bool = false, isPackageContents: Bool = false) async -> ResolvedViewSettings {
        let resolverClass = Self.resolverVolumeClass(volumeClass)
        switch location {
        case .folder(let url):
            let key = await store.folderKey(for: url)
            let input = FolderTypeDetector.Input(
                folder: url, children: children ?? [], volumeClass: volumeClass ?? .localFast, autoDetect: autoDetect,
                isPackageContents: isPackageContents, knownFolders: knownFolders
            )
            let detection = FolderTypeDetector.detect(input)
            let source = Self.source(of: detection)
            let context = ViewSettingsResolver.Context(key: key, detectedTemplate: detection.templateID, detectedSource: source,
                                                       isCloudFolder: isCloudFolder, volumeClass: resolverClass)
            guard let resolution = store.resolve(context) else { return .fallback }
            return ResolvedViewSettings(settings: resolution.settings, resolution: resolution, context: context)
        case .library(let id):
            // Library views are keyed by the library and start from its Optimize for template,
            // grouped by library location (DEV-110).
            let context = ViewSettingsResolver.Context.library(id, optimizedFor: capabilities.viewTemplate?.folderType ?? .generalItems)
            guard let resolution = store.resolve(context) else { return .fallback }
            return ResolvedViewSettings(settings: resolution.settings, resolution: resolution, context: context)
        default:
            guard let template = capabilities.viewTemplate ?? FolderTemplates.templateID(for: location) else {
                if case .home = location { return ResolvedViewSettings(settings: ResolvedViewSettings.fallback.settings, resolution: nil, context: nil) }
                if case .gallery = location { return ResolvedViewSettings(settings: ResolvedViewSettings.fallback.settings, resolution: nil, context: nil) }
                return .fallback
            }
            let context = ViewSettingsResolver.Context.virtual(template, volumeClass: resolverClass)
            guard let resolution = store.resolve(context) else { return .fallback }
            var resolved = ResolvedViewSettings(settings: resolution.settings, resolution: resolution, context: context)
            if case .search(let request) = location, request.scope == .home, request.connector == nil {
                resolved.settings.columns = Self.homeSearchColumns(resolved.settings.columns)
            }
            return resolved
        }
    }

    /// Home search results name where each item is, like Home's Recent list: the Location column
    /// ("~/Documents/Invoices") takes the place of the Folder column of the results template
    /// (SRCH-014, SRCH-023). The stored template keeps its Folder column.
    nonisolated static func homeSearchColumns(_ columns: [ColumnSetting]) -> [ColumnSetting] {
        guard !columns.contains(where: { $0.key == .location }) else { return columns }
        return columns.map { column in column.key == .folder ? ColumnSetting(.location, width: column.width) : column }
    }

    private nonisolated static func source(of detection: FolderTypeDetector.Detection) -> ViewSettings.FolderTypeSource {
        switch detection.source {
        case .user: .user
        case .subtreeRule: .subtreeRule
        case .known: .known
        case .detected: .detected
        case .undetermined: .undetermined
        }
    }

    /// Records a changed view of a location (layout, sort, columns, grouping, collapsed groups);
    /// returns the store's undo snapshot.
    @discardableResult
    public func record(_ settings: ViewSettings, for resolved: ResolvedViewSettings) -> ViewSettingsResolver.Records.Snapshot? {
        guard let context = resolved.context, let resolution = resolved.resolution else { return nil }
        return store.record(settings, for: context, basePreset: resolution.basePreset)
    }

    /// Records a visit (the detected type and the LRU date).
    public func recordVisit(for resolved: ResolvedViewSettings) {
        guard let context = resolved.context else { return }
        store.recordVisit(for: context, detectedTemplate: resolved.settings.template, source: resolved.settings.folderTypeSource)
    }

    /// The store's change events (two tabs on one folder re-resolve).
    public func changes() -> AsyncStream<ViewSettingsStore.Change> { store.changes() }

    // MARK: Expansion memory (VIEWS-G237)

    /// Stores the folders expanded in the Details view of `folder` (at most 200, relative
    /// paths; only while `view.details.rememberExpandedFolders` and `view.rememberFolderViews`
    /// are on). Returns whether anything was stored.
    @discardableResult
    public func recordExpandedFolders(_ ids: [ItemID], in folder: URL, for resolved: ResolvedViewSettings) -> Bool {
        guard let context = resolved.context, let resolution = resolved.resolution else { return false }
        let entries = Self.expandedEntries(ids, in: folder)
        guard entries != resolved.settings.expandedFolders else { return false }
        return store.recordExpandedFolders(entries, for: context, basePreset: resolution.basePreset)
    }

    /// The stored entries of expanded item identities below `folder`, in order.
    public nonisolated static func expandedEntries(_ ids: [ItemID], in folder: URL) -> [ViewSettings.ExpandedEntry] {
        let base = ItemID(url: folder).rawValue
        let prefix = base == "/" ? "/" : base + "/"
        var seen = Set<String>()
        let entries = ids.compactMap { id -> ViewSettings.ExpandedEntry? in
            guard id.rawValue.hasPrefix(prefix) else { return nil }
            let relative = String(id.rawValue.dropFirst(prefix.count))
            guard !relative.isEmpty, seen.insert(relative).inserted else { return nil }
            return ViewSettings.ExpandedEntry(relativePath: relative)
        }
        return Array(entries.prefix(ViewSettings.maximumExpandedFolders))
    }

    /// The item identities of stored entries below `folder`; on network volumes only the
    /// direct children (level 1) are restored.
    public nonisolated static func expandedIDs(_ entries: [ViewSettings.ExpandedEntry], in folder: URL, levelOneOnly: Bool) -> [ItemID] {
        entries.filter { !levelOneOnly || $0.level == 1 }.map { entry in
            ItemID(url: folder.appending(path: entry.relativePath, directoryHint: .isDirectory))
        }
    }
}
