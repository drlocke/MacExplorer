import ExplorerCore
import Foundation
import Synchronization

/// The session file `session.json` (TAB-070, TAB-072, TAB-080, TABS-G3, MAC-G071, MAC-G077;
/// Appendix B §B.3.2/§B.3.3): Core's `SessionState` (windows, tabs, history, placements per
/// display arrangement, the reopen stack, the clean-exit marker) plus the last launched app
/// version.
///
/// - Written atomically, coalesced 1 s after any change (so a tab change reaches the disk within
///   1.5 s) and synchronously on quit, power off and session resign (``flushSynchronously()``).
/// - A file with an unknown version means "no restore"; it is copied to `Backups/` before it is
///   ever overwritten. An unreadable file is moved to `Backups/` and ignored.
/// - Window frames are recorded only for user moves and resizes: never while MacExplorer applies
///   a placement and never within 2 s after a display reconfiguration (TABS-G3).
public final class SessionStore: PersistentStore {
    /// What was found at launch.
    public enum LaunchOutcome: Hashable, Sendable {
        /// No `session.json`.
        case noSession
        /// A session was read.
        case loaded
        /// The file has a version this build does not know: no restore (copied to `backup`).
        case unknownVersion(Int, backup: URL?)
        /// The file was unreadable and was moved to `backup`.
        case unreadable(backup: URL?)
    }

    /// Store-specific options.
    public struct Options: Sendable {
        /// The coalescing interval of writes (TAB-070: 1 s).
        public var coalescingInterval: Duration
        /// The quiet period after a display reconfiguration during which frames are not recorded
        /// (TABS-G3: 2 s).
        public var reconfigurationQuietPeriod: TimeInterval

        public init(coalescingInterval: Duration = .seconds(1), reconfigurationQuietPeriod: TimeInterval = 2) {
            self.coalescingInterval = coalescingInterval
            self.reconfigurationQuietPeriod = reconfigurationQuietPeriod
        }
    }

    private struct State: Sendable {
        var session: SessionState
        var lastLaunchedVersion: String?
        var quietUntil: Date?
        var applyingPlacements = 0
    }

    private struct VersionProbe: Decodable {
        var lastLaunchedVersion: String?
    }

    /// The file form: the session's keys plus `lastLaunchedVersion`.
    private struct FileContent: Encodable {
        let session: SessionState
        let lastLaunchedVersion: String?

        func encode(to encoder: any Encoder) throws {
            try session.encode(to: encoder)
            var container = encoder.container(keyedBy: DynamicCodingKey.self)
            if let lastLaunchedVersion { try container.encode(lastLaunchedVersion, forKey: DynamicCodingKey("lastLaunchedVersion")) }
        }
    }

    private let file: DocumentFile
    private let environment: StoreEnvironment
    private let options: Options
    private let state: Mutex<State>
    private let broadcaster = ChangeBroadcaster<SessionState>()

    /// What was found at launch.
    public let launchOutcome: LaunchOutcome
    /// The session as it was read at launch (`nil` when there was none or it cannot be used);
    /// the restore decision is made from it (``restorePlan(mode:launch:shiftHeld:restoreHistory:offerReopenAfterCrash:)``).
    public let storedSession: SessionState?

    private init(file: DocumentFile, environment: StoreEnvironment, options: Options, outcome: LaunchOutcome, stored: SessionState?, lastLaunchedVersion: String?) {
        self.file = file
        self.environment = environment
        self.options = options
        launchOutcome = outcome
        storedSession = stored
        state = Mutex(State(session: stored ?? SessionState(), lastLaunchedVersion: lastLaunchedVersion))
    }

    private static func configuration(_ environment: StoreEnvironment, _ options: Options) -> DocumentFile.Configuration {
        DocumentFile.Configuration(
            url: environment.directory.fileURL(StoreFileName.session),
            backupsDirectory: environment.directory.backupsURL,
            currentVersion: SessionState.currentVersion,
            coalescingInterval: environment.interval(options.coalescingInterval),
            clock: environment.clock
        )
    }

    /// Opens the store, reading `session.json` off the caller's thread.
    public static func open(_ environment: StoreEnvironment, options: Options = Options()) async -> SessionStore {
        let file = DocumentFile(configuration(environment, options))
        return await file.worker.run { make(file: file, environment: environment, options: options) }
    }

    /// Opens the store, blocking the caller while the file is read (launch).
    public static func openSynchronously(_ environment: StoreEnvironment, options: Options = Options()) -> SessionStore {
        let file = DocumentFile(configuration(environment, options))
        return file.worker.sync { make(file: file, environment: environment, options: options) }
    }

    private static func make(file: DocumentFile, environment: StoreEnvironment, options: Options) -> SessionStore {
        let url = file.url
        let backups = BackupFolder(url: environment.directory.backupsURL, clock: environment.clock)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return SessionStore(file: file, environment: environment, options: options, outcome: .noSession, stored: nil, lastLaunchedVersion: nil)
        }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            Log.stores.error("Could not read session.json: \(ExplorerError.logDescription(of: error), privacy: .public)")
            let backup = try? backups.move(url, named: backups.timestampedName("session-corrupt"))
            return SessionStore(file: file, environment: environment, options: options, outcome: .unreadable(backup: backup), stored: nil, lastLaunchedVersion: nil)
        }
        let version = (try? JSONDecoder().decode(VersionProbe.self, from: data))?.lastLaunchedVersion
        switch SessionState.decode(data) {
        case .session(let session):
            return SessionStore(file: file, environment: environment, options: options, outcome: .loaded, stored: session, lastLaunchedVersion: version)
        case .unknownVersion(let unknown):
            Log.stores.notice("session.json has the unknown version \(unknown); the session is not restored")
            let backup = try? backups.copy(url, named: backups.timestampedName("session-v\(unknown)"))
            backups.prune(prefix: "session-v", keep: 3)
            return SessionStore(file: file, environment: environment, options: options, outcome: .unknownVersion(unknown, backup: backup), stored: nil, lastLaunchedVersion: version)
        case .unreadable:
            Log.stores.error("session.json is unreadable; it was moved to Backups")
            let backup = try? backups.move(url, named: backups.timestampedName("session-corrupt"))
            backups.prune(prefix: "session-corrupt", keep: 5)
            return SessionStore(file: file, environment: environment, options: options, outcome: .unreadable(backup: backup), stored: nil, lastLaunchedVersion: nil)
        }
    }

    public var loadStatus: StoreLoadStatus {
        switch launchOutcome {
        case .noSession: .created
        case .loaded: .loaded
        case .unknownVersion(let version, let backup): version > SessionState.currentVersion ? .newerVersion(version) : .recoveredFromCorruption(backup: backup)
        case .unreadable(let backup): .recoveredFromCorruption(backup: backup)
        }
    }

    // MARK: Reading

    /// The environment used to resolve tabs at restore.
    var restoreEnvironment: StoreEnvironment { environment }

    /// The current session.
    public var session: SessionState { state.withLock { $0.session } }

    /// The app version of the previous launch (MAC-G077), `nil` on the first launch.
    public var lastLaunchedVersion: String? { state.withLock { $0.lastLaunchedVersion } }

    /// Changes of the session (the current session first).
    public func changes() -> AsyncStream<SessionState> {
        broadcaster.stream(initial: session)
    }

    /// The launch decision for the session read at launch (TAB-070, TAB-071, TAB-072).
    public func restorePlan(
        mode: AppSettings.ReopenWindows,
        launch: SessionState.LaunchKind,
        shiftHeld: Bool,
        restoreHistory: Bool,
        offerReopenAfterCrash: Bool
    ) -> SessionState.RestorePlan {
        SessionState.restorePlan(
            for: storedSession,
            mode: mode,
            launch: launch,
            shiftHeld: shiftHeld,
            restoreHistory: restoreHistory,
            offerReopenAfterCrash: offerReopenAfterCrash
        )
    }

    // MARK: Writing

    private func encoded() -> Data? {
        let (session, version) = state.withLock { ($0.session, $0.lastLaunchedVersion) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        do {
            return try encoder.encode(FileContent(session: session, lastLaunchedVersion: version))
        } catch {
            Log.stores.error("Could not encode session.json: \(ExplorerError.logDescription(of: error), privacy: .public)")
            return nil
        }
    }

    private func changed(_ session: SessionState) {
        file.scheduleWrite { [weak self] in self?.encoded() }
        broadcaster.yield(session)
    }

    /// Changes the session; the change is written within the coalescing interval.
    public func update(_ body: (inout SessionState) -> Void) {
        let result = state.withLock { state -> SessionState? in
            var copy = state.session
            body(&copy)
            guard copy != state.session else { return nil }
            state.session = copy
            return copy
        }
        if let result { changed(result) }
    }

    /// Replaces the open windows (the model hands over every window except the spare window).
    public func setWindows(_ windows: [WindowState]) {
        update { $0.windows = windows }
    }

    /// Changes one window.
    public func updateWindow(_ id: UUID, _ body: (inout WindowState) -> Void) {
        update { session in
            guard let index = session.windows.firstIndex(where: { $0.id == id }) else { return }
            body(&session.windows[index])
        }
    }

    /// Adds or replaces a window.
    public func upsertWindow(_ window: WindowState) {
        update { session in
            if let index = session.windows.firstIndex(where: { $0.id == window.id }) {
                session.windows[index] = window
            } else {
                session.windows.append(window)
            }
        }
    }

    /// Removes a closed window; with `pushToReopenStack` it goes onto the reopen stack (and keeps
    /// its placements there). A window referenced neither by the session nor by the stack loses
    /// its placement records (TABS-G3).
    public func removeWindow(_ id: UUID, pushToReopenStack: Bool) {
        update { session in
            guard let index = session.windows.firstIndex(where: { $0.id == id }) else { return }
            let window = session.windows.remove(at: index)
            if pushToReopenStack { session.pushClosedItem(.window(window)) }
        }
    }

    /// Pushes a closed tab, batch or window (at most 25 are kept, TAB-080).
    public func pushClosedItem(_ item: SessionState.ClosedItem) {
        update { $0.pushClosedItem(item) }
    }

    /// Pops the most recently closed item (⇧⌘T).
    public func popClosedItem() -> SessionState.ClosedItem? {
        let result = state.withLock { state -> (SessionState.ClosedItem, SessionState)? in
            guard let item = state.session.popClosedItem() else { return nil }
            return (item, state.session)
        }
        guard let result else { return nil }
        changed(result.1)
        return result.0
    }

    /// Clear MacExplorer History empties the reopen stack (B.1.4).
    public func clearClosedItems() {
        update { $0.clearClosedItems() }
    }

    // MARK: Launch and exit (TAB-072, MAC-G071, MAC-G077)

    /// Called at launch after the restore decision: marks the session as running (an unclean
    /// exit is detected at the next launch) and records the app version. Written at once.
    /// Returns whether this is the first launch of `version` (MAC-G077 health check).
    @discardableResult
    public func recordLaunch(version: String) -> Bool {
        let isNewVersion = state.withLock { state -> Bool in
            let isNew = state.lastLaunchedVersion != version
            state.session.markLaunched()
            state.lastLaunchedVersion = version
            return isNew
        }
        writeNow()
        broadcaster.yield(session)
        return isNewVersion
    }

    /// Called in `applicationWillTerminate`: marks the exit as clean and writes synchronously.
    public func markCleanExit() {
        state.withLock { $0.session.markCleanExit() }
        writeNow()
    }

    private func writeNow() {
        file.cancelPendingWrite()
        file.worker.sync {
            if let data = encoded() { file.writeNow(data) }
        }
    }

    // MARK: Window placement (TABS-G3)

    /// A display reconfiguration happened: frames are not recorded for the quiet period.
    public func noteDisplayReconfiguration() {
        let until = environment.clock.now().addingTimeInterval(options.reconfigurationQuietPeriod)
        state.withLock { $0.quietUntil = until }
    }

    /// Marks the start of a placement MacExplorer applies itself (restore, "Move windows back");
    /// moves until ``endApplyingPlacement()`` are not recorded.
    public func beginApplyingPlacement() {
        state.withLock { $0.applyingPlacements += 1 }
    }

    /// Marks the end of a placement MacExplorer applied.
    public func endApplyingPlacement() {
        state.withLock { $0.applyingPlacements = max($0.applyingPlacements - 1, 0) }
    }

    /// Whether a move or resize now would be recorded.
    public var acceptsPlacementRecording: Bool {
        let now = environment.clock.now()
        return state.withLock { state in
            state.applyingPlacements == 0 && (state.quietUntil.map { now >= $0 } ?? true)
        }
    }

    /// Records a window frame for the current arrangement. Only user moves and resizes are
    /// recorded; with `rememberPerArrangement` off (`general.windows.rememberPositionsPerDisplayArrangement`)
    /// a window keeps a single frame. Returns whether the frame was recorded.
    @discardableResult
    public func recordPlacement(
        _ record: PlacementRecord,
        forWindow id: UUID,
        signature: ConfigSignature,
        userInitiated: Bool,
        rememberPerArrangement: Bool
    ) -> Bool {
        guard userInitiated, acceptsPlacementRecording else { return false }
        let date = environment.clock.now()
        var recorded = false
        update { session in
            guard let index = session.windows.firstIndex(where: { $0.id == id }) else { return }
            session.windows[index].placements.store(record, for: signature, date: date)
            if !rememberPerArrangement { session.windows[index].placements.collapseToMostRecent() }
            recorded = true
        }
        return recorded
    }

    /// The best frame of a window for the arrangement (TABS-G3 lookup order).
    public func placement(forWindow id: UUID, signature: ConfigSignature, targetDisplayUUID: String? = nil, rememberPerArrangement: Bool = true) -> (record: PlacementRecord, matchesArrangement: Bool)? {
        guard let window = session.windows.first(where: { $0.id == id }) else { return nil }
        guard rememberPerArrangement else { return window.placements.mostRecent.map { ($0, false) } }
        return window.placements.lookup(signature, targetDisplayUUID: targetDisplayUUID)
    }

    /// Records the frame used last for new windows on a display in the arrangement (user moves
    /// and resizes only).
    @discardableResult
    public func recordNewWindowPlacement(_ record: PlacementRecord, signature: ConfigSignature, userInitiated: Bool) -> Bool {
        guard userInitiated, acceptsPlacementRecording else { return false }
        let date = environment.clock.now()
        update { $0.newWindowPlacement.store(record, for: signature, date: date) }
        return true
    }

    /// The frame for a new window on `displayUUID`.
    public func newWindowPlacement(signature: ConfigSignature, displayUUID: String) -> (record: PlacementRecord, matchesArrangement: Bool)? {
        session.newWindowPlacement.lookup(signature, displayUUID: displayUUID)
    }

    /// `general.windows.rememberPositionsPerDisplayArrangement` was switched off: every window
    /// keeps only its most recent frame.
    public func collapsePlacementMemory() {
        update { session in
            for index in session.windows.indices { session.windows[index].placements.collapseToMostRecent() }
        }
    }

    // MARK: Persistence

    public func flush() async { await file.flush() }

    /// Writes a pending change now (`applicationWillTerminate`, `willPowerOffNotification`,
    /// `sessionDidResignActiveNotification`).
    public func flushSynchronously() { file.flushSynchronously() }

    /// Deletes `session.json` and starts an empty session (keeps the last launched version).
    public func reset() {
        file.remove()
        state.withLock { $0.session = SessionState() }
        broadcaster.yield(session)
    }
}
