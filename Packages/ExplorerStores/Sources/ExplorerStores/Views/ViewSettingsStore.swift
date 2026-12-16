import ExplorerCore
import Foundation
import Synchronization

/// Per-folder view memory (VIEW-070, VIEWS-G237, VIEWS-G248, VIEW-073–VIEW-075, VIEWS-G249;
/// Appendix B §B.4.6): persists Core's `ViewSettingsResolver.Records` in `view-settings.json`.
///
/// - Records are keyed by volume UUID + file identifier (``folderKey(for:)``), so renames and moves
///   keep a folder's view; volumes without persistent IDs fall back to the path.
/// - Only preset fields that differ from the resolved template are stored; pinned folders
///   ("Always open in this view") store the complete preset and are exempt from LRU eviction
///   and from Apply to Folders, Use as Defaults, Apply to Sub-folders and Reset Folders.
/// - Up to `advanced.viewSettingsLimit` folders are remembered (least recently used unpinned
///   entries are evicted). With `view.rememberFolderViews` off no view is read or written (the
///   type chosen with "Optimize this folder for" is stored but read only once remembering is on
///   again); the folder picture of Properties ▸ Customize is read and written either way
///   (``setFolderPicture(_:for:)``, PANE-139). Expansions are written only with
///   `view.details.rememberExpandedFolders`.
/// - Writes are atomic and coalesced (1 s); ``flushSynchronously()`` runs on quit and on
///   critical memory pressure (VIEWS-G284). Nothing is ever written into user folders.
///
/// Every undoable operation returns a `Records.Snapshot` for ``restore(_:)`` (Edit ▸ Undo).
public final class ViewSettingsStore: PersistentStore {
    /// The settings that drive the store (Appendix B keys).
    public struct Configuration: Hashable, Sendable {
        /// `view.rememberFolderViews`.
        public var rememberFolderViews: Bool
        /// `advanced.viewSettingsLimit` (1,000–20,000).
        public var limit: Int
        /// `view.details.rememberExpandedFolders`.
        public var rememberExpandedFolders: Bool
        /// The vetoes of B.4.3 step 6.
        public var vetoes: ViewSettingsResolver.Vetoes

        public init(
            rememberFolderViews: Bool = true,
            limit: Int = 10_000,
            rememberExpandedFolders: Bool = true,
            vetoes: ViewSettingsResolver.Vetoes = ViewSettingsResolver.Vetoes()
        ) {
            self.rememberFolderViews = rememberFolderViews
            self.limit = limit
            self.rememberExpandedFolders = rememberExpandedFolders
            self.vetoes = vetoes
        }

        /// The configuration from the settings.
        public init(settings: AppSettings) {
            self.init(
                rememberFolderViews: settings[AppSettings.Keys.viewRememberFolderViews],
                limit: settings[AppSettings.Keys.advancedViewSettingsLimit],
                rememberExpandedFolders: settings[AppSettings.Keys.viewDetailsRememberExpandedFolders],
                vetoes: ViewSettingsResolver.Vetoes(settings: settings)
            )
        }
    }

    /// What changed, so open tabs re-resolve only what they show.
    public enum Change: Hashable, Sendable {
        /// One folder, library or virtual location changed (two tabs showing it re-resolve).
        case entry(ViewSettingsResolver.Context)
        /// Every folder of a type changed (Apply to Folders, Reset Folders).
        case template(FolderTemplates.TemplateID)
        /// Anything may have changed (Reset All Folders, undo, subtree rules, reset).
        case all
    }

    struct Document: StoreDocument {
        static let currentVersion = ViewSettingsResolver.Records.currentVersion
        static let knownKeys: Set<String> = ["entries", "templateDefaults", "subtreeRules", "libraries", "virtualLocations"]
        var records: ViewSettingsResolver.Records

        init(records: ViewSettingsResolver.Records = ViewSettingsResolver.Records()) { self.records = records }
        init(from decoder: any Decoder) throws { records = try ViewSettingsResolver.Records(from: decoder) }
        func encode(to encoder: any Encoder) throws { try records.encode(to: encoder) }
    }

    private let store: DocumentStore<Document>
    private let environment: StoreEnvironment
    private let configuration: Mutex<Configuration>
    private let broadcaster = ChangeBroadcaster<Change>(keepsAllValues: true)

    private init(store: DocumentStore<Document>, environment: StoreEnvironment, configuration: Configuration) {
        self.store = store
        self.environment = environment
        self.configuration = Mutex(configuration)
    }

    /// Opens the store, reading its file off the caller's thread (it is opened lazily; folders use
    /// their templates until it is loaded, VIEWS-G222).
    public static func open(_ environment: StoreEnvironment, configuration: Configuration = Configuration()) async -> ViewSettingsStore {
        let file = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.viewSettings)
        return ViewSettingsStore(store: await DocumentStore.open(file) { Document() }, environment: environment, configuration: configuration)
    }

    /// Opens the store, blocking the caller while the file is read.
    public static func openSynchronously(_ environment: StoreEnvironment, configuration: Configuration = Configuration()) -> ViewSettingsStore {
        let file = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.viewSettings)
        return ViewSettingsStore(store: DocumentStore.openSynchronously(file) { Document() }, environment: environment, configuration: configuration)
    }

    public var loadStatus: StoreLoadStatus { store.status }

    /// The settings in effect.
    public var currentConfiguration: Configuration { configuration.withLock { $0 } }

    /// Applies changed settings (`view.rememberFolderViews`, `advanced.viewSettingsLimit`, …). A
    /// lower limit evicts least recently used entries at once.
    public func update(_ newConfiguration: Configuration) {
        let old = configuration.withLock { state -> Configuration in
            defer { state = newConfiguration }
            return state
        }
        if newConfiguration.limit < old.limit {
            store.update { document -> (result: Void, changed: Bool) in
                let count = document.records.folderCount
                document.records.evictLeastRecentlyUsed(limit: newConfiguration.limit)
                return ((), document.records.folderCount != count)
            }
        }
        if old != newConfiguration { broadcaster.yield(.all) }
    }

    /// The records (a snapshot).
    public var records: ViewSettingsResolver.Records { store.read(\.records) }

    /// Changes (every event; consumers re-resolve what they show).
    public func changes() -> AsyncStream<Change> { broadcaster.stream() }

    // MARK: Folder identity

    /// The record key of a folder: volume UUID + file identifier when the volume has persistent
    /// IDs, otherwise the path only. Reads resource values off the caller's thread.
    public func folderKey(for folder: URL) async -> ViewSettingsResolver.FolderKey {
        await store.file.worker.run { Self.folderKeyNow(for: folder) }
    }

    /// The record key, computed on the caller's thread (call off the main actor).
    public static func folderKeyNow(for folder: URL) -> ViewSettingsResolver.FolderKey {
        let url = folder.standardizedFileURL
        let values = try? url.resourceValues(forKeys: [.volumeUUIDStringKey, .fileIdentifierKey, .volumeSupportsPersistentIDsKey])
        guard let values, values.volumeSupportsPersistentIDs != false, let volume = values.volumeUUIDString, let fileID = values.fileIdentifier else {
            return ViewSettingsResolver.FolderKey(path: url.path)
        }
        return ViewSettingsResolver.FolderKey(volume: volume, fileID: fileID, path: url.path)
    }

    // MARK: Resolution

    /// The effective view of a folder (B.4.3), or `nil` for locations without view settings
    /// (Home, Gallery). Remembered expansions are dropped while
    /// `view.details.rememberExpandedFolders` is off.
    public func resolve(_ context: ViewSettingsResolver.Context) -> ViewSettingsResolver.Resolution? {
        let configuration = currentConfiguration
        let records = records
        guard var resolution = ViewSettingsResolver.resolve(context, records: records, rememberFolderViews: configuration.rememberFolderViews, vetoes: configuration.vetoes) else {
            return nil
        }
        if !configuration.rememberExpandedFolders { resolution.settings.expandedFolders = [] }
        return resolution
    }

    /// The stored entry of a folder, library or virtual location.
    public func entry(for context: ViewSettingsResolver.Context) -> ViewSettingsResolver.Records.StoredEntry? {
        store.read { $0.records.entry(for: context) }
    }

    /// Whether any pinned folder of a type exists (the Apply to Folders alert adds its note).
    public func hasPinnedEntries(of template: FolderTemplates.TemplateID) -> Bool {
        store.read { $0.records.hasPinnedEntries(of: template) }
    }

    // MARK: Recording

    /// Runs an undoable operation in place; it changed something when its snapshot is not empty.
    @discardableResult
    private func mutate(_ change: Change, _ body: (inout ViewSettingsResolver.Records) -> ViewSettingsResolver.Records.Snapshot) -> ViewSettingsResolver.Records.Snapshot {
        let snapshot = store.update { document -> (result: ViewSettingsResolver.Records.Snapshot, changed: Bool) in
            let snapshot = body(&document.records)
            return (snapshot, !snapshot.isEmpty)
        }
        if !snapshot.isEmpty { broadcaster.yield(change) }
        return snapshot
    }

    /// Runs a change of one entry in place; it changed something when the entry or the number of
    /// entries (LRU eviction) differs afterwards.
    @discardableResult
    private func changeEntry<T>(of context: ViewSettingsResolver.Context, _ body: (inout ViewSettingsResolver.Records) -> T) -> (result: T, changed: Bool) {
        let outcome = store.update { document -> (result: (T, Bool), changed: Bool) in
            let before = document.records.entry(for: context)
            let count = document.records.folderCount
            let result = body(&document.records)
            let changed = document.records.entry(for: context) != before || document.records.folderCount != count
            return ((result, changed), changed)
        }
        if outcome.1 { broadcaster.yield(.entry(context)) }
        return outcome
    }

    /// Records a folder's view after a change (layout, sort, columns, collapsed groups,
    /// expansion, folder picture). `basePreset` is the resolution's base preset. Nothing is
    /// written while `view.rememberFolderViews` is off, unless the folder is pinned.
    @discardableResult
    public func record(_ settings: ViewSettings, for context: ViewSettingsResolver.Context, basePreset: ViewSettings.Preset) -> ViewSettingsResolver.Records.Snapshot {
        let configuration = currentConfiguration
        let date = environment.clock.now()
        return changeEntry(of: context) { records in
            var settings = settings
            if !configuration.rememberExpandedFolders {
                settings.expandedFolders = records.entry(for: context)?.expandedFolders ?? []
            }
            return records.record(settings, for: context, basePreset: basePreset, rememberFolderViews: configuration.rememberFolderViews, limit: configuration.limit, date: date)
        }.result
    }

    /// Records a visit: stores the detected type of a folder without entry and updates the LRU
    /// date. Nothing is written while `view.rememberFolderViews` is off.
    public func recordVisit(for context: ViewSettingsResolver.Context, detectedTemplate: FolderTemplates.TemplateID, source: ViewSettings.FolderTypeSource) {
        let configuration = currentConfiguration
        let date = environment.clock.now()
        changeEntry(of: context) { records in
            records.recordVisit(for: context, detectedTemplate: detectedTemplate, source: source, rememberFolderViews: configuration.rememberFolderViews, limit: configuration.limit, date: date)
        }
    }

    /// Stores the expanded folders of a Details view (VIEWS-G237; at most 200, only while
    /// `view.details.rememberExpandedFolders` and `view.rememberFolderViews` are on). Returns
    /// whether anything was stored.
    @discardableResult
    public func recordExpandedFolders(_ expanded: [ViewSettings.ExpandedEntry], for context: ViewSettingsResolver.Context, basePreset: ViewSettings.Preset) -> Bool {
        let configuration = currentConfiguration
        guard configuration.rememberExpandedFolders, configuration.rememberFolderViews,
              let resolution = resolve(context) else { return false }
        var settings = resolution.settings
        settings.expandedFolders = expanded
        record(settings, for: context, basePreset: basePreset)
        return true
    }

    /// A folder was renamed or moved (its path-keyed entries and rules are re-keyed).
    public func folderMoved(from oldKey: ViewSettingsResolver.FolderKey, to newKey: ViewSettingsResolver.FolderKey) {
        if store.mutate({ $0.records.folderMoved(from: oldKey, to: newKey) }).changed { broadcaster.yield(.all) }
    }

    /// Forgets a folder's entry (the folder was deleted).
    public func removeEntry(for context: ViewSettingsResolver.Context) {
        changeEntry(of: context) { $0.removeEntry(for: context) }
    }

    // MARK: Folder view commands (B.4.5)

    /// Apply to Folders / Use as Defaults (VIEW-074).
    @discardableResult
    public func applyToFolders(of template: FolderTemplates.TemplateID, preset: ViewSettings.Preset) -> ViewSettingsResolver.Records.Snapshot {
        mutate(.template(template)) { $0.applyToFolders(of: template, preset: preset) }
    }

    /// "Use as Defaults for All Folders" (⌥, VIEWS-G249).
    @discardableResult
    public func applyToAllFolderTypes(preset: ViewSettings.Preset) -> ViewSettingsResolver.Records.Snapshot {
        mutate(.all) { $0.applyToAllFolderTypes(preset: preset) }
    }

    /// Reset Folders (VIEW-075).
    @discardableResult
    public func resetFolders(of template: FolderTemplates.TemplateID) -> ViewSettingsResolver.Records.Snapshot {
        mutate(.template(template)) { $0.resetFolders(of: template) }
    }

    /// Reset This Folder (`view.resetFolder`; removes the pin too).
    @discardableResult
    public func resetThisFolder(_ context: ViewSettingsResolver.Context) -> ViewSettingsResolver.Records.Snapshot {
        mutate(.entry(context)) { $0.resetThisFolder(context) }
    }

    /// Reset All Folders… (`view.resetAllFolders`; not undoable).
    public func resetAllFolders(includingPinned: Bool) {
        if store.mutate({ $0.records.resetAllFolders(includingPinned: includingPinned) }).changed { broadcaster.yield(.all) }
    }

    /// Apply to Sub-folders (VIEWS-G249).
    @discardableResult
    public func applyToSubfolders(of key: ViewSettingsResolver.FolderKey, preset: ViewSettings.Preset) -> ViewSettingsResolver.Records.Snapshot {
        mutate(.all) { $0.applyToSubfolders(of: key, preset: preset) }
    }

    /// "Optimize this folder for" (VIEW-073).
    @discardableResult
    public func optimizeFolder(_ context: ViewSettingsResolver.Context, for template: FolderTemplates.TemplateID, alsoSubfolders: Bool) -> ViewSettingsResolver.Records.Snapshot {
        let limit = currentConfiguration.limit
        let date = environment.clock.now()
        return mutate(alsoSubfolders ? .all : .entry(context)) {
            $0.optimizeFolder(context, for: template, alsoSubfolders: alsoSubfolders, limit: limit, date: date)
        }
    }

    /// Sets or removes (`nil`, Restore Default) the custom folder picture of Properties ▸
    /// Customize (PANE-139). It is written whatever `view.rememberFolderViews` says, keeps the
    /// entry's view fields and announces `.entry(context)`, so open tabs and Home tiles redraw the
    /// folder. Returns the undo snapshot (empty when the folder already has that picture).
    @discardableResult
    public func setFolderPicture(_ picture: StoredBookmark?, for context: ViewSettingsResolver.Context) -> ViewSettingsResolver.Records.Snapshot {
        let limit = currentConfiguration.limit
        let date = environment.clock.now()
        return mutate(.entry(context)) { $0.setFolderPicture(picture, for: context, limit: limit, date: date) }
    }

    /// "Always open in this view" (VIEWS-G248).
    @discardableResult
    public func setPinned(_ pinned: Bool, for context: ViewSettingsResolver.Context, effective settings: ViewSettings, basePreset: ViewSettings.Preset) -> ViewSettingsResolver.Records.Snapshot {
        let limit = currentConfiguration.limit
        let date = environment.clock.now()
        return mutate(.entry(context)) {
            $0.setPinned(pinned, for: context, effective: settings, basePreset: basePreset, limit: limit, date: date)
        }
    }

    /// Reverts one operation (Edit ▸ Undo).
    public func restore(_ snapshot: ViewSettingsResolver.Records.Snapshot) {
        if store.mutate({ $0.records.restore(snapshot) }).changed { broadcaster.yield(.all) }
    }

    public func flush() async { await store.flush() }

    /// Writes a pending change now (quit, critical memory pressure).
    public func flushSynchronously() { store.flushSynchronously() }

    /// Reset All Settings, second row (MAC-G074): the file is deleted.
    public func reset() {
        store.reset()
        broadcaster.yield(.all)
    }
}
