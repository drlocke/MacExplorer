import ExplorerCore
import Foundation
import Synchronization

/// What happened when a store read its file (Appendix B §B.5.3, §B.5.4).
public enum StoreLoadStatus: Hashable, Sendable {
    /// There was no file: the store starts with its defaults and writes nothing until a change.
    case created
    /// The file was read.
    case loaded
    /// The file had an older version; the raw document was backed up and migrated.
    case migrated(fromVersion: Int)
    /// The file was written by a newer version: it is read best-effort, its unknown keys are
    /// preserved and its version is never lowered.
    case newerVersion(Int)
    /// The file could not be read; it was moved to `Backups/` (the URL of the copy, if the move
    /// succeeded) and the store starts with its defaults.
    case recoveredFromCorruption(backup: URL?)

    /// Whether the file was unreadable.
    public var recoveredFromCorruption: Bool {
        if case .recoveredFromCorruption = self { return true }
        return false
    }
}

/// One versioned JSON file of a store: tolerant reading with migrations, backups and
/// quarantine of unreadable files, atomic writes, and coalesced ("debounced") saving.
///
/// All disk access runs on the file's private serial queue. ``scheduleWrite(_:)`` records a
/// provider that produces the bytes at write time; the first change schedules one write after
/// the coalescing interval and later changes within that window join it, so a burst of changes
/// costs one write and no change waits longer than the interval (TAB-070: session.json is
/// written within 1.5 s of a tab change).
final class DocumentFile: Sendable {
    /// How the file behaves.
    struct Configuration: Sendable {
        /// The file.
        var url: URL
        /// The `Backups/` folder.
        var backupsDirectory: URL
        /// The version this build writes.
        var currentVersion: Int
        /// The coalescing interval of saves.
        var coalescingInterval: Duration
        /// Migration steps keyed by the version they migrate from (step `n` produces `n + 1`).
        var migrations: [Int: SettingsMigration.Step] = [:]
        /// The clock for backup names.
        var clock: StoreClock = .system
        /// Migration backups kept per file (MAC-G073: the last 3).
        var backupsToKeep: Int = 3
        /// Quarantined unreadable copies kept per file.
        var corruptCopiesToKeep: Int = 5
        /// A file without a version is read as version 1 (otherwise it counts as unreadable).
        var allowsMissingVersion: Bool = true
    }

    /// A successfully read file.
    struct Loaded: Sendable {
        /// The (migrated) document bytes.
        var data: Data
        /// The (migrated) top-level JSON object.
        var object: [String: SettingValue]
        /// The version stored in the file.
        var storedVersion: Int
        /// The load status.
        var status: StoreLoadStatus
    }

    /// The raw outcome of reading.
    enum RawLoad: Sendable {
        case missing
        case loaded(Loaded)
        case corrupt(backup: URL?)
    }

    private struct Pending {
        var provider: (@Sendable () -> Data?)?
        var isScheduled = false
        var lastWritten: Data?
        var writeCount = 0
        var generation = 0
    }

    let configuration: Configuration
    let worker: BlockingWorker
    private let pending = Mutex(Pending())

    init(_ configuration: Configuration) {
        self.configuration = configuration
        worker = BlockingWorker(label: "de.macexplorer.stores.\(configuration.url.lastPathComponent)")
    }

    var url: URL { configuration.url }

    /// The file name without extension (`view-settings`), the prefix of its backups.
    var stem: String { url.deletingPathExtension().lastPathComponent }

    private var backups: BackupFolder { BackupFolder(url: configuration.backupsDirectory, clock: configuration.clock) }

    /// The number of writes performed (for tests).
    var writeCount: Int { pending.withLock { $0.writeCount } }

    /// Whether a write is waiting for the coalescing interval.
    var hasPendingWrite: Bool { pending.withLock { $0.provider != nil } }

    // MARK: Reading

    /// Reads the file. Must run on ``worker`` (``load(_:)`` does).
    func readRaw() -> RawLoad {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: url.path) else { return .missing }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            Log.stores.error("Could not read \(self.url.path, privacy: .private): \(ExplorerError.logDescription(of: error), privacy: .public)")
            return .corrupt(backup: quarantine())
        }
        guard var object = JSONCoding.object(from: data) else {
            Log.stores.error("\(self.url.lastPathComponent, privacy: .public) is not a JSON document; moving it to Backups")
            return .corrupt(backup: quarantine())
        }
        let storedVersion: Int
        if let version = object["version"]?.intValue {
            storedVersion = version
        } else if configuration.allowsMissingVersion {
            storedVersion = 1
        } else {
            Log.stores.error("\(self.url.lastPathComponent, privacy: .public) has no version; moving it to Backups")
            return .corrupt(backup: quarantine())
        }
        let current = configuration.currentVersion
        if storedVersion > current {
            // Keep a copy of the newer document before this build ever rewrites it.
            backup(prefixVersion: storedVersion)
            Log.stores.notice("\(self.url.lastPathComponent, privacy: .public) was written by a newer version (\(storedVersion)); reading it best-effort")
            return .loaded(Loaded(data: data, object: object, storedVersion: storedVersion, status: .newerVersion(storedVersion)))
        }
        guard storedVersion < current else {
            return .loaded(Loaded(data: data, object: object, storedVersion: storedVersion, status: .loaded))
        }
        var applied = false
        for version in max(storedVersion, 0)..<current {
            if let step = configuration.migrations[version] {
                if !applied { backup(prefixVersion: storedVersion) }
                step(&object)
                applied = true
            }
        }
        object["version"] = .int(current)
        let migratedData = (try? JSONCoding.data(from: object)) ?? data
        Log.stores.notice("Migrated \(self.url.lastPathComponent, privacy: .public) from version \(storedVersion) to \(current)")
        return .loaded(Loaded(data: migratedData, object: object, storedVersion: current, status: applied ? .migrated(fromVersion: storedVersion) : .loaded))
    }

    /// Reads and decodes the file on the caller's thread (call on ``worker``). An undecodable
    /// document is quarantined like an unreadable one.
    func loadNow<D>(_ decode: (Loaded) throws -> D) -> (document: D?, loaded: Loaded?, status: StoreLoadStatus) {
        switch readRaw() {
        case .missing:
            return (nil, nil, .created)
        case .corrupt(let backup):
            return (nil, nil, .recoveredFromCorruption(backup: backup))
        case .loaded(let loaded):
            do {
                let document = try decode(loaded)
                if case .migrated = loaded.status {
                    writeNow(loaded.data)
                }
                return (document, loaded, loaded.status)
            } catch {
                Log.stores.error("\(self.url.lastPathComponent, privacy: .public) could not be decoded (\(ExplorerError.logDescription(of: error), privacy: .public)); moving it to Backups")
                return (nil, nil, .recoveredFromCorruption(backup: quarantine()))
            }
        }
    }

    /// Reads and decodes the file on the file's queue.
    func load<D: Sendable>(_ decode: @escaping @Sendable (Loaded) throws -> D) async -> (document: D?, loaded: Loaded?, status: StoreLoadStatus) {
        await worker.run { self.loadNow(decode) }
    }

    private func backup(prefixVersion version: Int) {
        do {
            try backups.copy(url, named: backups.timestampedName("\(stem)-v\(version)"))
            backups.prune(prefix: "\(stem)-v", keep: configuration.backupsToKeep)
        } catch {
            Log.stores.error("Could not back up \(self.url.lastPathComponent, privacy: .public): \(ExplorerError.logDescription(of: error), privacy: .public)")
        }
    }

    /// Moves the file to `Backups/<stem>-corrupt-<timestamp>.json` and returns the copy.
    private func quarantine() -> URL? {
        do {
            let target = try backups.move(url, named: backups.timestampedName("\(stem)-corrupt"))
            backups.prune(prefix: "\(stem)-corrupt", keep: configuration.corruptCopiesToKeep)
            return target
        } catch {
            Log.stores.error("Could not move unreadable \(self.url.lastPathComponent, privacy: .public) to Backups: \(ExplorerError.logDescription(of: error), privacy: .public)")
            try? FileManager.default.removeItem(at: url)
            return nil
        }
    }

    // MARK: Writing

    /// Records that the document changed. `provider` produces the bytes when the write runs
    /// (`nil` skips the write).
    func scheduleWrite(_ provider: @escaping @Sendable () -> Data?) {
        let schedule = pending.withLock { state -> Int? in
            state.provider = provider
            guard !state.isScheduled else { return nil }
            state.isScheduled = true
            return state.generation
        }
        guard let generation = schedule else { return }
        worker.after(configuration.coalescingInterval) { [self] in
            performPendingWrite(ifGeneration: generation)
        }
    }

    private func performPendingWrite(ifGeneration generation: Int? = nil) {
        let provider = pending.withLock { state -> (@Sendable () -> Data?)? in
            if let generation, generation != state.generation { return nil }
            let provider = state.provider
            state.provider = nil
            state.isScheduled = false
            state.generation &+= 1
            return provider
        }
        guard let provider, let data = provider() else { return }
        writeNow(data)
    }

    /// Writes `data` atomically (call on ``worker``). Identical bytes are not rewritten.
    func writeNow(_ data: Data) {
        let unchanged = pending.withLock { $0.lastWritten == data }
        if unchanged, FileManager.default.fileExists(atPath: url.path) { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: [.atomic])
            pending.withLock {
                $0.lastWritten = data
                $0.writeCount += 1
            }
        } catch {
            Log.stores.error("Could not write \(self.url.path, privacy: .private): \(ExplorerError.logDescription(of: error), privacy: .public)")
        }
    }

    /// Performs a pending write now and waits for it.
    func flush() async {
        await worker.run { self.performPendingWrite() }
    }

    /// Performs a pending write now, blocking the caller (`applicationWillTerminate`, power off,
    /// critical memory pressure).
    func flushSynchronously() {
        worker.sync { performPendingWrite() }
    }

    /// Drops a pending write.
    func cancelPendingWrite() {
        pending.withLock { state in
            state.provider = nil
            state.isScheduled = false
            state.generation &+= 1
        }
    }

    /// Deletes the file and drops a pending write (Reset All Settings, MAC-G074).
    func remove() {
        cancelPendingWrite()
        worker.sync {
            do {
                if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            } catch {
                Log.stores.error("Could not remove \(self.url.path, privacy: .private): \(ExplorerError.logDescription(of: error), privacy: .public)")
            }
            pending.withLock { $0.lastWritten = nil }
        }
    }
}
