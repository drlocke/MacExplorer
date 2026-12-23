import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import Foundation
import Observation

/// What the Settings window needs besides the app model: the system services, the panels, the
/// alert presenter of the window and the hot key probe.
@MainActor
public final class SettingsEnvironment {
    /// The system-backed rows and links.
    public var system: any SettingsSystemServicing
    /// Open and save panels (folders, apps, sounds, settings files).
    public var panels: any SettingsPanelPresenting
    /// Tests whether another app holds a global shortcut (MENUS-G18).
    public var hotKeys: any GlobalHotKeyProbing
    /// Shows an alert on the Settings window (installed by ``SettingsWindowController``); the
    /// default answers with the escape button (nothing changes).
    public var presentAlert: (AlertContent) async -> AlertResult = { AlertResult(buttonID: $0.escapeID ?? "") }
    /// Opens Default Apps… (`tools.defaultApps`, DEV-188).
    public var showDefaultApps: (() -> Void)?
    /// Opens Manage Collection… of the Gallery (PANE-059).
    public var manageGalleryCollection: (() -> Void)?
    /// Opens Help ▸ Shortcut Diagnostics… (MENUS-G3).
    public var showShortcutDiagnostics: (() -> Void)?
    /// Posts a VoiceOver announcement through the app's `AnnouncementCenter` (the coordinator
    /// installs it, A11Y-G020); without it nothing is announced.
    public var announce: (String) -> Void = { _ in }

    /// An environment.
    public init(system: any SettingsSystemServicing, panels: any SettingsPanelPresenting, hotKeys: any GlobalHotKeyProbing) {
        self.system = system
        self.panels = panels
        self.hotKeys = hotKeys
    }
}

/// The model of the Settings window (Appendix B §B.1, VIEW-097): the effective settings, the
/// managed and Finder-mirrored keys, every write (immediate apply, VIEW-097; each change is
/// undoable while the window is key, §B.1.1), Restore Defaults per tab (B.5.6, D-10) and the
/// live state of the `System` rows.
///
/// Writes go straight into `SettingsStore`; the app model publishes them to every window. The
/// model mirrors the store synchronously after each write, so the controls never show a stale
/// value while the change propagates.
@MainActor
@Observable
public final class SettingsModel {
    /// The app model.
    @ObservationIgnored public let app: AppModel
    /// The window's services.
    @ObservationIgnored public let environment: SettingsEnvironment
    /// The undo manager of the Settings window (Edit ▸ Undo for the last changes and the last
    /// Restore Defaults, §B.1.1).
    @ObservationIgnored public let undoManager = UndoManager()
    /// The effective settings.
    public internal(set) var settings: AppSettings
    /// The keys forced by a configuration profile (shown disabled with the managed footnote).
    public internal(set) var managedKeys: Set<String>
    /// The keys that follow Finder's preferences (VIEW-212).
    public internal(set) var mirroredKeys: Set<String>
    /// The login item state (`general.openAtLogin`).
    public internal(set) var loginItem: LoginItemStatus = .disabled
    /// Whether the configured start location is unavailable and Home opens instead (TAB-035).
    public internal(set) var startLocationFallsBack = false
    /// The default file manager state (`advanced.defaultFileManager`, `nil` until read).
    public internal(set) var defaultFileManager: DefaultFileViewerStatus?
    /// Why this copy may not change system defaults (MAC-G077): [Make Default] is disabled with
    /// the note; `nil` when it may.
    public internal(set) var launchLocationIssue: LaunchLocationIssue?
    /// Inline errors under system-backed rows and actions, by row identifier (§B.1.1).
    public internal(set) var inlineErrors: [String: String] = [:]
    /// Rows whose system call is running (their controls are disabled meanwhile).
    public internal(set) var busyRows: Set<String> = []
    /// Apple Intelligence (DEV-137).
    public internal(set) var appleIntelligence: AIModelAvailability = .available
    /// Whether VoiceOver runs (the ⌃⌥ suggestion of the Keyboard tab, D-60).
    public internal(set) var isVoiceOverRunning = false
    /// Whether macOS plays user interface sounds (NAV-G030 note).
    public internal(set) var playsUserInterfaceSounds = true
    /// Finder's 30-day Trash removal (DEV-102).
    public internal(set) var removesOldTrashItems = false
    /// The volumes of Search ▸ Index with their Spotlight state (SRCH-100).
    public internal(set) var indexVolumes: [SettingsIndexVolume] = []
    /// The locations MacExplorer added to its name index by itself (SRCH-104), shown in Search ▸
    /// Locations with "Added automatically"; read when the window appears and after a removal.
    public internal(set) var automaticNameIndexLocations: [NameIndex.Location] = []
    /// The dialogs' text scale (A11Y-G081): the Settings text and the live preview follow it.
    @ObservationIgnored public var textScaling: DialogTextScaler?
    /// The start location the fallback was last checked for.
    @ObservationIgnored var checkedStartLocation: String?
    /// Whether the indexing probe did not find its file in time (SRCH-100 hint).
    public internal(set) var indexMayStillBeIndexing = false
    /// Why Git status cannot be shown ("Git isn’t installed. …", DEV-127), `nil` when git works.
    public internal(set) var gitUnavailableNote: String?
    /// The system alert sound names (NAV-G030).
    public internal(set) var systemSounds: [String] = []
    /// The one-line notice for settings written by a newer version (§B.5.4).
    public internal(set) var newerVersionNotice: String?
    /// The row the window highlights after a deep link (B.1.2), `nil` when none.
    public var highlightedSection: String?
    /// The row the window marks for a moment after a jump to one setting (PAL-005).
    public private(set) var highlightedRow: String?
    @ObservationIgnored private var highlightTask: Task<Void, Never>?
    /// How long a row stays marked.
    static let rowHighlightDuration: Duration = .seconds(3)
    /// Increases with every settings change (views that cache derived data observe it).
    public internal(set) var revision = 0
    /// The confirmation of the last Maintenance action ("Settings exported to …").
    public internal(set) var maintenanceMessage: String?

    @ObservationIgnored private var settingsToken: ObserverToken?
    @ObservationIgnored private var indexTask: Task<Void, Never>?
    @ObservationIgnored private var probeTask: Task<Void, Never>?
    @ObservationIgnored private var volumeTracker: ObservationTracker?
    /// Whether the index table was read once (later mounts and unmounts refresh it).
    @ObservationIgnored private var hasReadIndexVolumes = false

    /// A model over `app`.
    public init(app: AppModel, environment: SettingsEnvironment) {
        self.app = app
        self.environment = environment
        let store = app.stores.settings
        settings = store.settings
        managedKeys = store.managedKeys
        mirroredKeys = store.finderMirroredKeys
        newerVersionNotice = store.newerVersionNotice
        undoManager.levelsOfUndo = 50
        undoManager.groupsByEvent = false
        settingsToken = app.observeSettings([]) { [weak self] in
            self?.refresh()
            self?.startLocationMayHaveChanged()
        }
        volumeTracker = ObservationTracker.track { [weak self] in self?.volumesChanged() }
    }

    isolated deinit {
        settingsToken?.cancel()
        indexTask?.cancel()
        probeTask?.cancel()
        volumeTracker?.invalidate()
    }

    private var store: SettingsStore { app.stores.settings }

    /// Re-reads the store (after every change of any window, a managed profile or Finder).
    public func refresh() {
        let store = store
        settings = store.settings
        managedKeys = store.managedKeys
        mirroredKeys = store.finderMirroredKeys
        revision += 1
    }

    /// Re-reads the live system state (when the window appears and when the app becomes active,
    /// §B.0.2 `System`).
    public func refreshSystemState() async {
        store.refreshManagedValues()
        refresh()
        let system = environment.system
        appleIntelligence = system.appleIntelligence
        playsUserInterfaceSounds = system.playsUserInterfaceSounds
        removesOldTrashItems = system.removesOldTrashItems
        isVoiceOverRunning = app.services.screenReader.isVoiceOverRunning
        if systemSounds.isEmpty { systemSounds = system.systemSoundNames() }
        loginItem = await system.loginItemStatus()
        defaultFileManager = await system.defaultFileManagerStatus()
        launchLocationIssue = await system.launchLocationIssue()
        await refreshStartLocationFallback()
        refreshIndexVolumes()
        refreshNameIndexLocations()
        startIndexingProbe()
        gitUnavailableNote = await system.gitUnavailableReason()?.message
    }

    // MARK: Values

    /// The effective value of a key (`nil` for `System` rows and unknown keys).
    public func value(forKey key: String) -> SettingValue? { settings.resolvedValue(forKey: key) }

    /// A Boolean value.
    public func bool(_ key: String) -> Bool { value(forKey: key)?.boolValue ?? false }

    /// A string or enum raw value.
    public func string(_ key: String) -> String? { value(forKey: key)?.stringValue }

    /// A number (integers and doubles).
    public func number(_ key: String) -> Double? {
        guard let value = value(forKey: key) else { return nil }
        if let integer = value.intValue { return Double(integer) }
        return value.doubleValue
    }

    /// The typed value of a key.
    public subscript<Value>(key: SettingKey<Value>) -> Value { settings[key] }

    /// Whether the user can change a key: not managed, not mirrored from Finder, and every
    /// system-backed call finished.
    public func isEditable(_ key: String) -> Bool {
        !managedKeys.contains(key) && !mirroredKeys.contains(key) && !busyRows.contains(key)
    }

    /// The footnote under a key's control: managed (§B.5.5, SEARCH-G006) or Finder-mirrored
    /// (VIEW-212).
    public func footnote(for key: String) -> String? {
        if managedKeys.contains(key) { return SettingsStore.managedFootnote }
        if mirroredKeys.contains(key) { return SettingsStore.finderMirrorFootnote }
        return nil
    }

    /// Writes a value (`nil` = back to the default) and registers the undo step. Returns
    /// whether the store took it (managed keys and invalid values are refused).
    @discardableResult
    public func write(_ value: SettingValue?, forKey key: String) -> Bool {
        guard isEditable(key) else { return false }
        let previous = store.storedSettings.storedValue(forKey: key)
        guard store.setValue(value, forKey: key) else { return false }
        refresh()
        guard previous != store.storedSettings.storedValue(forKey: key) else { return true }
        registerUndoStep(SettingsStrings.plainLabel(for: key)) { model in
            model.write(previous, forKey: key)
        }
        return true
    }

    /// Registers one Edit ▸ Undo step. Every change is its own group (the manager does not group
    /// by event, so changes made in one run-loop turn stay separate steps); a step registered
    /// inside an open group (two writes of one choice, the redo of an undo) joins that group.
    public func registerUndoStep(_ actionName: String, _ handler: @escaping (SettingsModel) -> Void) {
        let opensGroup = undoManager.groupingLevel == 0
        if opensGroup { undoManager.beginUndoGrouping() }
        undoManager.registerUndo(withTarget: self, handler: handler)
        undoManager.setActionName(actionName)
        if opensGroup { undoManager.endUndoGrouping() }
    }

    /// Writes a Boolean.
    public func setBool(_ value: Bool, forKey key: String) { write(.bool(value), forKey: key) }

    /// Writes a typed value.
    public func set<Value>(_ value: Value, for key: SettingKey<Value>) { write(value.settingValue, forKey: key.name) }

    // MARK: Rows

    /// Marks a row for a moment, so that the eye finds it after a jump (PAL-005).
    func highlight(row: String?) {
        highlightTask?.cancel()
        highlightedRow = row
        guard row != nil else { return }
        highlightTask = Task { [weak self] in
            try? await Task.sleep(for: Self.rowHighlightDuration)
            guard !Task.isCancelled else { return }
            self?.highlightedRow = nil
        }
    }

    /// Whether a row is shown (its dependency on Apple Intelligence).
    public func isVisible(_ row: SettingsRow) -> Bool {
        switch row.dependency {
        case .requiresAppleIntelligence: appleIntelligence.isAvailable
        case .requiresNoAppleIntelligence: !appleIntelligence.isAvailable
        case .enabledWhen, nil: true
        }
    }

    /// Whether a row's control is enabled (editable and its dependency met).
    public func isEnabled(_ row: SettingsRow) -> Bool {
        if let key = row.key, !isEditable(key) { return false }
        if case .enabledWhen(let key, let value) = row.dependency { return self.value(forKey: key) == value }
        return true
    }

    /// The note of a row whose dependency is not met ("Requires “Keep running when all windows
    /// are closed”.", VIEWS-G220).
    public func dependencyNote(for row: SettingsRow) -> String? {
        guard case .enabledWhen(let key, _) = row.dependency, !isEnabled(row), row.key.map(isEditable) ?? true else { return nil }
        if row.key == AppSettings.Keys.viewDetailsFillEmptySpace.name { return loc("settings.note.fitColumnsOn") }
        guard row.key == AppSettings.Keys.viewWindowPreloading.name, key == AppSettings.Keys.generalKeepRunningWithoutWindows.name else { return nil }
        return loc("settings.note.requiresKeepRunning")
    }

    /// The choices of an enum key in display order, with their titles.
    public func choices(for key: String) -> [SettingsChoice] {
        let order = SettingsStrings.valueOrder[key] ?? []
        return order.map { SettingsChoice(value: .string($0), title: SettingsStrings.valueTitle(key: key, value: $0)) }
    }

    /// The two choices of a Boolean shown as a radio group (VIEW-106).
    public func booleanChoices(for key: String) -> [SettingsChoice] {
        [SettingsChoice(value: .bool(false), title: SettingsStrings.valueTitle(key: key, value: "false")),
         SettingsChoice(value: .bool(true), title: SettingsStrings.valueTitle(key: key, value: "true"))]
    }

    /// The sections of a tab that are shown.
    public func sections(for tab: SettingsTab) -> [SettingsSection] {
        SettingsLayout.sections(for: tab).filter { section in section.rows.contains(where: isVisible) }
    }

    // MARK: Restore Defaults (§B.5.6, D-10)

    /// Whether the tab's Restore Defaults button is enabled.
    public func canRestoreDefaults(_ tab: SettingsTab) -> Bool {
        _ = revision
        return store.canRestoreDefaults(for: tab)
    }

    /// The confirmation of Restore Defaults: "Restore the default settings on the “View” tab?"
    /// with "N settings will change.", [Restore Defaults] [Cancel].
    public func restoreDefaultsAlert(for tab: SettingsTab) -> AlertContent {
        AlertContent(message: loc("settings.restoreDefaults.question \(tab.title)"), informativeText: store.restoreDefaultsSummary(for: tab),
                     style: .warning,
                     buttons: [DialogButtonSpec(id: "restore", title: loc("settings.restoreDefaults.button"), role: .default),
                               DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel)])
    }

    /// Restore Defaults with the confirmation; returns whether the defaults were restored.
    @discardableResult
    public func requestRestoreDefaults(_ tab: SettingsTab) async -> Bool {
        guard canRestoreDefaults(tab) else { return false }
        let answer = await environment.presentAlert(restoreDefaultsAlert(for: tab))
        guard answer.buttonID == "restore" else { return false }
        restoreDefaults(tab)
        return true
    }

    /// Restores the tab's defaults at once (after the confirmation), undoable once.
    public func restoreDefaults(_ tab: SettingsTab) {
        let undo = store.restoreDefaults(for: tab)
        refresh()
        registerUndoStep(loc("settings.restoreDefaults.button")) { model in
            model.store.undo(undo)
            model.refresh()
            model.environment.announce(loc("settings.restoreDefaults.undone \(tab.title)"))
        }
        environment.announce(loc("settings.restoreDefaults.announcement \(tab.title)"))
    }

    // MARK: Commands

    /// The context of commands run from the Settings window (surface `.dialog`, no browser
    /// window, so their alerts attach to the Settings window).
    public func commandContext(payload: CommandPayload? = nil, modifiers: CommandModifiers = []) -> CommandContext {
        CommandContext(app: app, surface: .dialog, items: [], modifiers: modifiers, payload: payload)
    }

    /// Whether a command can run from the Settings window.
    public func canPerform(_ command: CommandID, payload: CommandPayload? = nil) -> Bool {
        app.dispatcher.isEnabled(command, in: commandContext(payload: payload))
    }

    /// Runs a command from the Settings window.
    @discardableResult
    public func perform(_ command: CommandID, payload: CommandPayload? = nil, modifiers: CommandModifiers = []) async -> CommandResult {
        let result = await app.dispatcher.perform(command, in: commandContext(payload: payload, modifiers: modifiers))
        refresh()
        return result
    }

    /// "?" of a pane (MAC-G084): opens the pane's help topic (`help.macExplorerHelp` with the
    /// pane's ``ContextHelp`` anchor as payload).
    @discardableResult
    public func showHelp(for tab: SettingsTab) async -> CommandResult {
        await perform(.helpMacExplorerHelp, payload: ContextHelp.payload(for: ContextHelp.anchor(for: tab)))
    }

    // MARK: Inline errors and busy rows

    func setError(_ message: String?, for row: String) {
        inlineErrors[row] = message
    }

    func markBusy(_ row: String, _ busy: Bool) {
        if busy { busyRows.insert(row) } else { busyRows.remove(row) }
    }

    // MARK: Spotlight index (SRCH-100)

    /// The hint under the index table while Spotlight may still be indexing (SRCH-100).
    public var indexHint: String? { indexMayStillBeIndexing ? IndexStatusService.mayStillBeIndexingHint : nil }

    /// How Spotlight indexes, under the index table (SRCH-101).
    public var indexExplanation: String { IndexStatusService.indexingModelExplanation }

    /// Mounting or unmounting a volume refreshes the table at once (SRCH-100).
    private func volumesChanged() {
        let mountPoints = app.volumes.volumes.map(\.mountPoint)
        guard hasReadIndexVolumes, mountPoints != indexVolumes.map(\.mountPoint) else { return }
        refreshIndexVolumes()
    }

    /// Creates the probe file and waits for Spotlight to report it (at most the probe timeout).
    func startIndexingProbe() {
        guard probeTask == nil else { return }
        let system = environment.system
        probeTask = Task { [weak self] in
            let result = await system.probeIndexing()
            guard !Task.isCancelled, let self else { return }
            self.indexMayStillBeIndexing = result == .mayStillBeIndexing
            self.probeTask = nil
        }
    }

    /// Waits until the running indexing probe finished (tests).
    func waitForIndexingProbe() async {
        await probeTask?.value
    }

    /// Re-reads the Spotlight state of the mounted volumes.
    public func refreshIndexVolumes() {
        hasReadIndexVolumes = true
        let volumes = app.volumes.volumes
        indexVolumes = volumes.map { SettingsIndexVolume(mountPoint: $0.mountPoint, name: $0.name, isLocal: !$0.isNetworkVolume) }
        indexTask?.cancel()
        let system = environment.system
        indexTask = Task { [weak self] in
            for volume in volumes {
                let status = await system.indexStatus(of: volume.mountPoint, isLocal: !volume.isNetworkVolume)
                guard !Task.isCancelled, let self else { return }
                if let index = self.indexVolumes.firstIndex(where: { $0.mountPoint == volume.mountPoint }) {
                    self.indexVolumes[index].status = status
                }
            }
        }
    }
}

/// One choice of a pop-up or radio group.
public struct SettingsChoice: Hashable, Sendable, Identifiable {
    /// The stored value.
    public var value: SettingValue
    /// The localized title.
    public var title: String

    /// A choice.
    public init(value: SettingValue, title: String) {
        self.value = value
        self.title = title
    }

    public var id: String {
        switch value {
        case .string(let string): string
        case .bool(let bool): bool ? "true" : "false"
        default: title
        }
    }
}

extension SettingsStrings {
    /// The label of a key ("Open MacExplorer to:").
    static func label(for key: String) -> String {
        labels[key].map(locDynamic) ?? key
    }

    /// The label without its trailing colon (undo action names, messages).
    static func plainLabel(for key: String) -> String {
        let text = label(for: key)
        return text.hasSuffix(":") ? String(text.dropLast()) : text
    }

    /// The title of one value of a key.
    static func valueTitle(key: String, value: String) -> String {
        values[key]?[value].map(locDynamic) ?? value
    }

    /// The help text of a key, if any.
    static func help(for key: String) -> String? {
        helps[key].map(locDynamic)
    }
}
