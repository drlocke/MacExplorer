import ExplorerCore
import Foundation
import Synchronization

/// The settings of Appendix B: `AppSettings` in the `settings.v1` document of a `UserDefaults`
/// suite, with schema migrations and backups, validation logging, managed and launch-argument
/// overrides, Finder mirroring, change observation and per-tab Restore Defaults (MAC-G073,
/// MAC-G074, MAC-G040, VIEW-212, SRCH-087, SEARCH-G006, DEV-205; Appendix B §B.5).
///
/// **Document.** `{ "schemaVersion": n, "values": { "<dotted key>": <JSON> } }`: only explicitly
/// set values are stored; an absent key resolves to its current default (§B.5.1). Keys whose
/// storage is `keyBindings` live in `KeyBindings.json` (``KeyBindingsStore``) and
/// `ui.commandBar.items` in ``CommandBarLayoutStore``; this store routes reads and writes of those
/// keys to them, so ``settings`` is always the complete model.
///
/// **Launch** (``open(_:keyBindings:commandBar:options:)``, before any UI reads a setting):
/// - no document: every key has its default; Finder's `FXEnableRemoveFromICloudDriveWarning`
///   seeds `files.iCloud.warnBeforeRemoving` once (MAC-G040);
/// - an older `schemaVersion`: the raw document is copied to
///   `Backups/settings-v<n>-<yyyyMMdd-HHmmss>.json` (the last 3 are kept) and migrated;
/// - a newer `schemaVersion`: read best-effort, unknown keys preserved, the version is never
///   lowered, and ``newerVersionNotice`` is shown by the Settings window;
/// - an unreadable document: moved to `Backups/settings-corrupt-<date>.json`, defaults are used
///   and ``takeCorruptionNotice()`` returns the one-time notice;
/// - invalid values fall back to their default for the session and are logged; they stay
///   stored until the user changes the setting (§B.5.4).
///
/// **Effective values** = stored values → Finder's visibility preferences (while
/// `integrations.finder.useFinderVisibilitySettings` is on, VIEW-212) → `-<key> <value>` launch
/// arguments → values forced by a configuration profile (§B.5.5). Managed keys cannot be
/// changed (``isManaged(_:)``: the Settings window disables them with the managed footnote).
///
/// Writes are coalesced (0.3 s) and flushed on quit (``flushSynchronously()``).
public final class SettingsStore: PersistentStore {
    /// The `UserDefaults` key of the document.
    public static let documentKey = "settings.v1"

    /// How the store is wired.
    public struct Options: Sendable {
        /// Where the document lives.
        public var storage: any SettingsDocumentStorage
        /// Values forced by configuration profiles.
        public var managedPreferences: any ManagedPreferencesReading
        /// The process arguments (the `-<key> <value>` argument domain).
        public var launchArguments: [String]
        /// Finder's preferences (read-only).
        public var finderPreferences: FinderPreferencesReader
        /// Whether a missing document is seeded from Finder (MAC-G040).
        public var seedsFromFinder: Bool
        /// The coalescing interval of writes (§B.5.1: 0.3 s).
        public var coalescingInterval: Duration
        /// The schema version this build writes (tests of migrations use their own).
        public var schemaVersion: Int
        /// The migration steps keyed by the version they migrate from.
        public var migrationSteps: [Int: SettingsMigration.Step]

        public init(
            storage: any SettingsDocumentStorage = UserDefaultsSettingsStorage(),
            managedPreferences: any ManagedPreferencesReading = UserDefaultsManagedPreferences(),
            launchArguments: [String] = ProcessInfo.processInfo.arguments,
            finderPreferences: FinderPreferencesReader = FinderPreferencesReader(),
            seedsFromFinder: Bool = true,
            coalescingInterval: Duration = .milliseconds(300),
            schemaVersion: Int = SettingsMigration.currentSchemaVersion,
            migrationSteps: [Int: SettingsMigration.Step] = SettingsMigration.steps
        ) {
            self.storage = storage
            self.managedPreferences = managedPreferences
            self.launchArguments = launchArguments
            self.finderPreferences = finderPreferences
            self.seedsFromFinder = seedsFromFinder
            self.coalescingInterval = coalescingInterval
            self.schemaVersion = schemaVersion
            self.migrationSteps = migrationSteps
        }
    }

    /// A change of the effective settings.
    public struct Change: Hashable, Sendable {
        /// The effective settings after the change.
        public var settings: AppSettings
        /// The keys whose effective value changed (empty for the initial element of a stream).
        public var changedKeys: Set<String>
    }

    /// What Restore Defaults removed (Edit ▸ Undo once, §B.5.6).
    public struct RestoreDefaultsUndo: Hashable, Sendable {
        /// The tab that was reset.
        public let tab: SettingsTab
        /// The removed explicit values.
        public let removed: [String: SettingValue]
    }

    private struct State: Sendable {
        /// The explicit values of the `settings.v1` document.
        var document: AppSettings
        var finderMirror: [String: SettingValue] = [:]
        var managed: [String: SettingValue] = [:]
        var effective = AppSettings()
        var corruptionNoticePending = false
    }

    private let environment: StoreEnvironment
    private let options: Options
    private let keyBindings: KeyBindingsStore
    private let commandBar: CommandBarLayoutStore
    private let arguments: [String: SettingValue]
    private let writer: CoalescingWriter
    private let state: Mutex<State>
    private let broadcaster = ChangeBroadcaster<Change>()
    private let observers = Mutex<[@Sendable (Change) -> Void]>([])

    /// What happened when the document was read.
    public let loadStatus: StoreLoadStatus
    /// The migration backup written at launch, if any.
    public let migrationBackup: URL?

    private init(
        environment: StoreEnvironment,
        options: Options,
        keyBindings: KeyBindingsStore,
        commandBar: CommandBarLayoutStore,
        document: AppSettings,
        status: StoreLoadStatus,
        migrationBackup: URL?
    ) {
        self.environment = environment
        self.options = options
        self.keyBindings = keyBindings
        self.commandBar = commandBar
        self.loadStatus = status
        self.migrationBackup = migrationBackup
        arguments = LaunchArgumentOverrides.parse(options.launchArguments)
        writer = CoalescingWriter(label: "de.macexplorer.stores.settings", interval: environment.interval(options.coalescingInterval))
        state = Mutex(State(document: document, corruptionNoticePending: status.recoveredFromCorruption))
        state.withLock { $0.managed = Self.readManagedValues(options.managedPreferences) }
        refreshFinderMirror(publish: false)
        recompute()
        keyBindings.addObserver { [weak self] in self?.recompute() }
        commandBar.addObserver { [weak self] in self?.recompute() }
    }

    // MARK: Opening

    /// Opens the store, reading the document off the caller's thread.
    public static func open(
        _ environment: StoreEnvironment,
        keyBindings: KeyBindingsStore,
        commandBar: CommandBarLayoutStore,
        options: Options = Options()
    ) async -> SettingsStore {
        let worker = BlockingWorker(label: "de.macexplorer.stores.settings.open")
        return await worker.run {
            openSynchronously(environment, keyBindings: keyBindings, commandBar: commandBar, options: options)
        }
    }

    /// Opens the store, blocking the caller while the document is read and migrated (the app
    /// reads settings before anything else at launch).
    public static func openSynchronously(
        _ environment: StoreEnvironment,
        keyBindings: KeyBindingsStore,
        commandBar: CommandBarLayoutStore,
        options: Options = Options()
    ) -> SettingsStore {
        let backups = BackupFolder(url: environment.directory.backupsURL, clock: environment.clock)
        let launch = readDocument(options: options, backups: backups, clock: environment.clock)
        var document = launch.document
        // Values of keys that other stores own do not belong into settings.v1.
        for key in document.values.keys {
            guard let descriptor = AppSettings.descriptor(forKey: key), descriptor.storage != .settingsDocument else { continue }
            Log.stores.notice("settings.v1: ignoring \(key, privacy: .public), which is stored by another store")
            document.removeValue(forKey: key)
        }
        for issue in document.validationIssues() {
            switch issue.kind {
            case .invalid:
                Log.stores.error("settings.v1: \(issue.key, privacy: .public) has an invalid value; the default applies for this session")
            case .adjusted:
                Log.stores.notice("settings.v1: \(issue.key, privacy: .public) is out of range; the adjusted value applies for this session")
            case .unknownKey:
                Log.stores.notice("settings.v1: preserving unknown key \(issue.key, privacy: .public)")
            case .misplaced:
                Log.stores.notice("settings.v1: \(issue.key, privacy: .public) is a system-backed row and is ignored")
            }
        }
        let store = SettingsStore(
            environment: environment,
            options: options,
            keyBindings: keyBindings,
            commandBar: commandBar,
            document: document,
            status: launch.status,
            migrationBackup: launch.backup
        )
        if launch.needsWrite { store.writeNow() }
        if case .created = launch.status, options.seedsFromFinder { store.seedFromFinder() }
        return store
    }

    private struct LaunchRead {
        var document: AppSettings
        var status: StoreLoadStatus
        var backup: URL?
        var needsWrite: Bool
    }

    private static func readDocument(options: Options, backups: BackupFolder, clock: StoreClock) -> LaunchRead {
        guard let data = options.storage.documentData(forKey: documentKey) else {
            return LaunchRead(document: AppSettings(schemaVersion: options.schemaVersion, values: [:]), status: .created, needsWrite: false)
        }
        guard let decoded = AppSettings.decodeDocument(data) else {
            let backup: URL?
            do {
                backup = try backups.write(data, named: SettingsMigration.corruptBackupFileName(date: clock.now()))
            } catch {
                Log.stores.error("Could not keep the unreadable settings document: \(ExplorerError.logDescription(of: error), privacy: .public)")
                backup = nil
            }
            options.storage.removeDocument(forKey: documentKey)
            Log.stores.error("settings.v1 is unreadable; it was moved to Backups and the defaults apply")
            return LaunchRead(document: AppSettings(schemaVersion: options.schemaVersion, values: [:]), status: .recoveredFromCorruption(backup: backup), needsWrite: false)
        }
        let outcome = SettingsMigration.migrate(decoded, to: options.schemaVersion, steps: options.migrationSteps)
        if outcome.isFromNewerVersion {
            Log.stores.notice("settings.v1 was written by a newer version (\(outcome.originalVersion)); reading it best-effort")
            return LaunchRead(document: outcome.settings, status: .newerVersion(outcome.originalVersion), needsWrite: false)
        }
        guard outcome.originalVersion < options.schemaVersion else {
            return LaunchRead(document: outcome.settings, status: .loaded, needsWrite: false)
        }
        var backup: URL?
        if outcome.needsBackup {
            do {
                backup = try backups.write(data, named: SettingsMigration.backupFileName(fromVersion: outcome.originalVersion, date: clock.now()))
                for name in SettingsMigration.backupsToDelete(from: backups.files(withPrefix: "settings-v")) {
                    try? FileManager.default.removeItem(at: backups.url.appendingPathComponent(name)) // posix-name: readdir name
                }
            } catch {
                Log.stores.error("Could not back up settings.v1 before migrating: \(ExplorerError.logDescription(of: error), privacy: .public)")
            }
        }
        Log.stores.notice("Migrated settings.v1 from schema \(outcome.originalVersion) to \(options.schemaVersion)")
        let status: StoreLoadStatus = outcome.needsBackup ? .migrated(fromVersion: outcome.originalVersion) : .loaded
        return LaunchRead(document: outcome.settings, status: status, backup: backup, needsWrite: true)
    }

    private static func readManagedValues(_ reader: any ManagedPreferencesReading) -> [String: SettingValue] {
        var result: [String: SettingValue] = [:]
        for descriptor in AppSettings.catalog + AppSettings.supplementaryCatalog where !descriptor.isSystemBacked {
            guard let forced = reader.forcedValue(forKey: descriptor.key) else { continue }
            if let value = descriptor.value(fromPropertyList: forced) {
                result[descriptor.key] = value
            } else {
                Log.stores.error("The managed value of \(descriptor.key, privacy: .public) cannot be used and is ignored")
            }
        }
        return result
    }

    // MARK: Reading

    /// The effective settings (stored values plus every override).
    public var settings: AppSettings { state.withLock { $0.effective } }

    /// The explicitly set values of every store (the `settings.v1` document, the key bindings and
    /// the command bar layout), without overrides.
    public var storedSettings: AppSettings {
        state.withLock { composeStored($0) }
    }

    /// The effective typed value of a key.
    public subscript<Value>(key: SettingKey<Value>) -> Value { settings[key] }

    /// Changes of the effective settings (the current settings first, with no changed keys).
    public func changes() -> AsyncStream<Change> {
        broadcaster.stream(initial: Change(settings: settings, changedKeys: []))
    }

    /// Registers a synchronous observer of changes (``StoreSet`` forwards the privacy switches
    /// and view settings to the other stores with it).
    func addObserver(_ observer: @escaping @Sendable (Change) -> Void) {
        observers.withLock { $0.append(observer) }
    }

    /// The keys forced by a configuration profile.
    public var managedKeys: Set<String> { state.withLock { Set($0.managed.keys) } }

    /// Whether an administrator forces `key` (the control is disabled with the managed
    /// footnote, §B.5.5).
    public func isManaged(_ key: String) -> Bool { state.withLock { $0.managed[key] != nil } }

    /// Whether `key` is overridden by a launch argument for this launch.
    public func isOverriddenByLaunchArgument(_ key: String) -> Bool { arguments[key] != nil }

    /// The keys that mirror Finder's preferences (VIEW-212): MacExplorer's own controls are
    /// disabled with a footnote while `integrations.finder.useFinderVisibilitySettings` is on.
    public var finderMirroredKeys: Set<String> { state.withLock { Set($0.finderMirror.keys) } }

    /// The footnote of controls that are managed by a configuration profile (§B.1.1).
    public static var managedFootnote: String { loc("settings.managed.footnote") }

    /// The footnote of controls that follow Finder's preferences (VIEW-212).
    public static var finderMirrorFootnote: String { loc("settings.finderMirror.footnote") }

    /// The one-line notice of the Settings window for a document written by a newer version
    /// (§B.5.4), or `nil`.
    public var newerVersionNotice: String? {
        if case .newerVersion = loadStatus { return SettingsMigration.newerVersionNotice }
        return nil
    }

    /// The one-time notice after an unreadable document was replaced by defaults (MAC-G073);
    /// returns it once and then `nil`.
    public func takeCorruptionNotice() -> String? {
        let pending = state.withLock { state -> Bool in
            defer { state.corruptionNoticePending = false }
            return state.corruptionNoticePending
        }
        return pending ? SettingsMigration.corruptDocumentNotice : nil
    }

    /// The problems of the stored values (logged at launch).
    public var validationIssues: [AppSettings.Issue] { storedSettings.validationIssues() }

    // MARK: Writing

    /// Sets a typed key. Returns `false` when the key is managed, system-backed or the value is
    /// rejected by the key's validator.
    @discardableResult
    public func set<Value>(_ value: Value, for key: SettingKey<Value>) -> Bool {
        setValue(value.settingValue, forKey: key.name)
    }

    /// Resets a typed key to its default.
    @discardableResult
    public func reset<Value>(_ key: SettingKey<Value>) -> Bool {
        setValue(nil, forKey: key.name)
    }

    /// Stores the raw value of a key (`nil` removes it, so the key follows its default). Known
    /// keys are validated (out-of-range values are stored clamped); unknown keys are stored
    /// verbatim. Returns `false` for managed keys, `System` rows and rejected values.
    @discardableResult
    public func setValue(_ value: SettingValue?, forKey key: String) -> Bool {
        guard !isManaged(key) else {
            Log.stores.notice("Refusing to change managed setting \(key, privacy: .public)")
            return false
        }
        let applied = route(value, forKey: key)
        if applied { recompute() }
        return applied
    }

    /// Changes several values at once: `body` edits the stored settings; the differences are
    /// written. Returns the keys whose stored value changed.
    @discardableResult
    public func update(_ body: (inout AppSettings) -> Void) -> Set<String> {
        let before = storedSettings
        var after = before
        body(&after)
        var changed = Set<String>()
        for key in Set(before.values.keys).union(after.values.keys) where before.values[key] != after.values[key] {
            guard !isManaged(key) else { continue }
            if route(after.values[key], forKey: key) { changed.insert(key) }
        }
        if !changed.isEmpty { recompute() }
        return changed
    }

    private func route(_ value: SettingValue?, forKey key: String) -> Bool {
        let descriptor = AppSettings.descriptor(forKey: key)
        switch descriptor?.storage {
        case .system:
            return false
        case .keyBindings:
            return keyBindings.setSettingValue(value, forKey: key)
        case .commandBarLayout:
            guard let value else {
                commandBar.restoreDefaults()
                return true
            }
            guard let usable = descriptor?.validate(value).usableValue, let items = [CommandID](settingValue: usable) else { return false }
            commandBar.setItems(items)
            return true
        case .settingsDocument, nil:
            let changed = state.withLock { state -> Bool? in
                var document = state.document
                if let value {
                    guard document.setStoredValue(value, forKey: key) else { return nil }
                } else {
                    document.removeValue(forKey: key)
                }
                guard document != state.document else { return false }
                state.document = document
                return true
            }
            guard let changed else { return false }
            if changed { scheduleWrite() }
            return true
        }
    }

    // MARK: Composition

    private func composeStored(_ state: State) -> AppSettings {
        var values = state.document.values
        for (key, value) in keyBindings.settingValues { values[key] = value }
        if let items = commandBar.settingValue { values[AppSettings.Keys.uiCommandBarItems.name] = items }
        return AppSettings(schemaVersion: state.document.schemaVersion, values: values)
    }

    private func compose(_ state: State) -> AppSettings {
        composeStored(state)
            .applying(overrides: state.finderMirror)
            .applying(overrides: arguments)
            .applying(overrides: state.managed)
    }

    private static func changedKeys(from old: AppSettings, to new: AppSettings) -> Set<String> {
        var changed = Set<String>()
        // Supplementary rows (`view.commandBarLabels`) have descriptors, so they are not among the
        // unknown keys below; they are compared like catalog rows.
        for descriptor in AppSettings.catalog + AppSettings.supplementaryCatalog where !descriptor.isSystemBacked {
            if old.resolvedValue(forKey: descriptor.key) != new.resolvedValue(forKey: descriptor.key) { changed.insert(descriptor.key) }
        }
        for key in Set(old.unknownKeys).union(new.unknownKeys) where old.storedValue(forKey: key) != new.storedValue(forKey: key) {
            changed.insert(key)
        }
        return changed
    }

    /// Recomputes the effective settings and publishes the changed keys.
    private func recompute() {
        let (old, new) = state.withLock { state -> (AppSettings, AppSettings) in
            let old = state.effective
            state.effective = compose(state)
            return (old, state.effective)
        }
        let changed = Self.changedKeys(from: old, to: new)
        guard !changed.isEmpty else { return }
        let change = Change(settings: new, changedKeys: changed)
        broadcaster.yield(change)
        for observer in observers.withLock({ $0 }) { observer(change) }
        if changed.contains(AppSettings.Keys.integrationsFinderUseFinderVisibilitySettings.name) {
            refreshFinderMirror(publish: true)
        }
    }

    // MARK: Overrides

    /// Re-reads the values forced by configuration profiles (app activation).
    public func refreshManagedValues() {
        let managed = Self.readManagedValues(options.managedPreferences)
        let changed = state.withLock { state -> Bool in
            defer { state.managed = managed }
            return state.managed != managed
        }
        if changed { recompute() }
    }

    /// Re-reads Finder's `AppleShowAllFiles` and `AppleShowAllExtensions` while
    /// `integrations.finder.useFinderVisibilitySettings` is on (VIEW-212: when MacExplorer becomes
    /// active). MacExplorer never writes Finder's preferences.
    public func refreshFinderPreferences() {
        refreshFinderMirror(publish: true)
    }

    private func refreshFinderMirror(publish: Bool) {
        let enabled = state.withLock { state in
            composeStored(state)
                .applying(overrides: arguments)
                .applying(overrides: state.managed)[AppSettings.Keys.integrationsFinderUseFinderVisibilitySettings]
        }
        var mirror: [String: SettingValue] = [:]
        if enabled {
            let finder = options.finderPreferences
            mirror[AppSettings.Keys.viewShowHiddenItems.name] = .bool(finder.showsAllFiles)
            mirror[AppSettings.Keys.viewShowFileNameExtensions.name] = .bool(finder.showsAllFilenameExtensions)
        }
        let changed = state.withLock { state -> Bool in
            defer { state.finderMirror = mirror }
            return state.finderMirror != mirror
        }
        if changed && publish { recompute() }
    }

    // MARK: Finder seeding (MAC-G040)

    private func seedFromFinder() {
        guard !options.finderPreferences.warnsBeforeRemovingFromICloudDrive else { return }
        Log.stores.notice("Seeding files.iCloud.warnBeforeRemoving from Finder (off)")
        _ = route(.bool(false), forKey: AppSettings.Keys.filesICloudWarnBeforeRemoving.name)
        recompute()
    }

    // MARK: Restore Defaults (§B.5.6)

    /// The keys Restore Defaults on `tab` would change ("N settings will change"). Managed keys
    /// are excluded.
    public func keysChangedByRestoreDefaults(for tab: SettingsTab) -> [String] {
        storedSettings.keysChangedByRestoreDefaults(for: tab, managedKeys: managedKeys)
    }

    /// Whether the tab's Restore Defaults button is enabled.
    public func canRestoreDefaults(for tab: SettingsTab) -> Bool {
        !keysChangedByRestoreDefaults(for: tab).isEmpty
    }

    /// The informative text of the confirmation ("N settings will change.").
    public func restoreDefaultsSummary(for tab: SettingsTab) -> String {
        loc("settings.restoreDefaults.summary \(keysChangedByRestoreDefaults(for: tab).count)")
    }

    /// Removes the tab's resettable keys (never managed, `System` or `†` rows; the Keyboard tab
    /// also returns `KeyBindings.json` to the Windows preset without overrides). Returns what
    /// was removed so the change can be undone once.
    @discardableResult
    public func restoreDefaults(for tab: SettingsTab) -> RestoreDefaultsUndo {
        var copy = storedSettings
        let removed = copy.restoreDefaults(for: tab, managedKeys: managedKeys)
        for key in removed.keys.sorted() { _ = route(nil, forKey: key) }
        recompute()
        return RestoreDefaultsUndo(tab: tab, removed: removed)
    }

    /// Undoes ``restoreDefaults(for:)`` (Edit ▸ Undo).
    public func undo(_ restore: RestoreDefaultsUndo) {
        for key in restore.removed.keys.sorted() where !isManaged(key) {
            _ = route(restore.removed[key], forKey: key)
        }
        recompute()
    }

    // MARK: Transfer (MAC-G075)

    /// The values an export includes (no `System` rows, no `ui.*` state, B.5.8).
    public var exportableValues: [String: SettingValue] { storedSettings.exportableValues }

    /// Imports the exported `settings.v1` values (the settings section of MAC-G075): `replace`
    /// first removes every exportable value of the document, then sets the imported ones;
    /// `merge` sets the imported ones over the current values. Key bindings (their own section),
    /// `ui.*` state, `System` rows and managed keys are left alone. Returns the keys written.
    @discardableResult
    public func importValues(_ values: [String: SettingValue], replacing: Bool) -> Set<String> {
        func importable(_ key: String) -> Bool {
            guard let descriptor = AppSettings.descriptor(forKey: key) else { return false }
            return descriptor.storage == .settingsDocument && !descriptor.isUIState && !descriptor.isSystemBacked
        }
        return update { settings in
            if replacing {
                for key in settings.exportableValues.keys where importable(key) { settings.removeValue(forKey: key) }
            }
            for (key, value) in values where importable(key) {
                settings.setStoredValue(value, forKey: key)
            }
        }
    }

    // MARK: Persistence

    private func encodedDocument() -> Data? {
        let document = state.withLock { $0.document }
        do {
            return try document.encodedDocument()
        } catch {
            Log.stores.error("Could not encode settings.v1: \(ExplorerError.logDescription(of: error), privacy: .public)")
            return nil
        }
    }

    private func scheduleWrite() {
        writer.schedule { [weak self] in self?.writeNow() }
    }

    private func writeNow() {
        guard let data = encodedDocument() else { return }
        options.storage.setDocumentData(data, forKey: Self.documentKey)
    }

    /// Copies the current document into `Backups/` (before Reset All Settings, MAC-G074).
    @discardableResult
    public func backupDocument() -> URL? {
        guard let data = options.storage.documentData(forKey: Self.documentKey) else { return nil }
        let backups = BackupFolder(url: environment.directory.backupsURL, clock: environment.clock)
        let version = state.withLock { $0.document.schemaVersion }
        do {
            let url = try backups.write(data, named: SettingsMigration.backupFileName(fromVersion: version, date: environment.clock.now()))
            for name in SettingsMigration.backupsToDelete(from: backups.files(withPrefix: "settings-v")) {
                try? FileManager.default.removeItem(at: backups.url.appendingPathComponent(name)) // posix-name: readdir name
            }
            return url
        } catch {
            Log.stores.error("Could not back up settings.v1: \(ExplorerError.logDescription(of: error), privacy: .public)")
            return nil
        }
    }

    /// The number of document writes (tests of the coalescing).
    var writeCount: Int { writer.writeCount }

    public func flush() async { await writer.flush() }
    public func flushSynchronously() { writer.flushSynchronously() }

    /// Reset All Settings, first row (MAC-G074): backs up and removes `settings.v1` (including
    /// every `ui.*` value), `KeyBindings.json` and the command bar layout. Nothing is written
    /// until something is set again.
    public func reset() {
        backupDocument()
        writer.cancel()
        options.storage.removeDocument(forKey: Self.documentKey)
        state.withLock { $0.document = AppSettings(schemaVersion: options.schemaVersion, values: [:]) }
        keyBindings.reset()
        commandBar.reset()
        refreshFinderMirror(publish: false)
        recompute()
    }
}
