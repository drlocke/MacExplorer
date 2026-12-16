import Darwin
import ExplorerCore
import Foundation
import Synchronization

// Shared plumbing of the writer jobs (archives, extraction, metadata, permissions, templates):
// progress snapshots, the Try Again / Skip / Cancel / administrator loop, undo item states,
// conflict descriptions, temporary files and atomic publishing.

// MARK: - Progress

/// Turns a job's counters into throttled progress snapshots for the engine (≤ 10 per second,
/// OPS-042) with the snapshot identity of the running job. Safe to use from tool-output and
/// reader callbacks.
final class WriterProgress: Sendable {
    private struct State {
        var meter: OperationProgress.Meter
        var completedItems = 0
        var completedBytes: Int64 = 0
        var currentName: String?
    }

    private let state: Mutex<State>
    private let context: any OperationContext
    private let now: @Sendable () -> Date

    init(initial: OperationProgress, context: any OperationContext, now: @escaping @Sendable () -> Date) {
        var progress = initial
        progress.id = context.jobID
        progress.startedAt = now()
        progress.updatedAt = progress.startedAt
        state = Mutex(State(meter: OperationProgress.Meter(progress: progress), currentName: progress.currentItemName))
        self.context = context
        self.now = now
        context.report(progress)
    }

    /// The latest snapshot (also between published ones).
    var snapshot: OperationProgress { state.withLock { $0.meter.progress } }

    /// The items completed so far.
    var completedItems: Int { state.withLock { $0.completedItems } }

    /// The bytes completed so far.
    var completedBytes: Int64 { state.withLock { $0.completedBytes } }

    /// Discovery found the totals; the job starts running.
    func setTotals(items: Int, bytes: Int64) {
        let date = now()
        let snapshot = state.withLock { state -> OperationProgress in
            state.meter.setTotals(items: items, bytes: bytes, at: date)
            return state.meter.progress
        }
        context.report(snapshot)
    }

    /// Adds finished items and transferred bytes; publishes when a snapshot is due.
    func advance(items: Int = 0, bytes: Int64 = 0, current: String? = nil) {
        let date = now()
        let snapshot = state.withLock { state -> OperationProgress? in
            state.completedItems += items
            state.completedBytes += bytes
            if let current { state.currentName = current }
            return state.meter.update(completedItems: state.completedItems, completedBytes: state.completedBytes,
                                      currentItemName: state.currentName, at: date)
        }
        if let snapshot { context.report(snapshot) }
    }

    /// Sets absolute counters (for tools that report their own totals).
    func set(items: Int, bytes: Int64, current: String?) {
        let date = now()
        let snapshot = state.withLock { state -> OperationProgress? in
            state.completedItems = items
            state.completedBytes = bytes
            state.currentName = current ?? state.currentName
            return state.meter.update(completedItems: items, completedBytes: bytes, currentItemName: state.currentName, at: date)
        }
        if let snapshot { context.report(snapshot) }
    }

    /// Publishes a phase change (always delivered).
    func setPhase(_ phase: OperationProgress.Phase) {
        let date = now()
        let snapshot = state.withLock { $0.meter.setPhase(phase, at: date) }
        context.report(snapshot)
    }

    /// Publishes the final snapshot.
    func finish(cancelled: Bool) {
        setPhase(cancelled ? .cancelled : .finished)
    }
}

// MARK: - Error recovery

/// The Try Again / Skip / Skip All / Cancel / Continue as Administrator loop of every writer job
/// (OPS-065, OPS-066, DEV-161).
enum WriterRecovery {
    /// How one attempt ended.
    enum Result<Value: Sendable>: Sendable {
        case done(Value)
        /// The user skipped the item; the failure is reported in the outcome.
        case skipped(OperationFailure)
        /// The user cancelled the job.
        case cancelled
    }

    /// Runs `body` until it succeeds or the user skips or cancels.
    ///
    /// - Parameters:
    ///   - item: the item named in the error.
    ///   - elevated: the administrator variant of the step; offered only for access errors outside
    ///     SIP-protected locations (OPS-066, DEV-161), and run only after the engine obtained the
    ///     user's confirmation through ``OperationContext/performAsAdministrator(_:_:)``.
    ///   - mapError: turns an error into the failure shown to the user (archive jobs name the
    ///     archive and the entry, DEV-093).
    static func perform<Value: Sendable>(
        context: any OperationContext,
        item: URL?,
        elevatedDescription: String? = nil,
        elevated: (@Sendable () async throws -> Value)? = nil,
        mapError: (any Error) -> ExplorerError = { ExplorerError($0) },
        body: () async throws -> Value
    ) async throws -> Result<Value> {
        while true {
            do {
                return .done(try await body())
            } catch is CancellationError {
                return .cancelled
            } catch {
                var explorerError = mapError(error)
                if explorerError.url == nil, explorerError.itemName == nil { explorerError.url = item }
                if explorerError.kind == .cancelled { return .cancelled }
                let failure = makeFailure(explorerError, item: item, canElevate: elevated != nil)
                Log.error(failure.error, category: .ops, context: "Writer job step failed")
                let decision: ErrorRecovery
                do {
                    decision = try await context.recover(from: failure)
                } catch {
                    return .cancelled
                }
                switch decision {
                case .retry:
                    continue
                case .skip, .skipAll:
                    return .skipped(failure)
                case .cancel:
                    return .cancelled
                case .retryAsAdministrator:
                    guard let elevated, failure.canRetryAsAdministrator else { return .skipped(failure) }
                    let box = WriterResultBox<Value>()
                    do {
                        try await context.performAsAdministrator(elevatedDescription ?? failure.error.message) {
                            box.value = try await elevated()
                        }
                        if let value = box.value { return .done(value) }
                    } catch is CancellationError {
                        return .cancelled
                    } catch {
                        // Declined or failed authentication: ask again with the new error.
                        let elevatedError = ExplorerError(error, url: item)
                        if elevatedError.kind == .cancelled { return .skipped(failure) }
                        Log.error(elevatedError, category: .ops, context: "Administrator step failed")
                    }
                }
            }
        }
    }

    /// The user's answer to one failure, for steps that retry on their own.
    enum Decision: Sendable, Equatable {
        case retry
        case skip
        case cancel
    }

    /// Asks once how to continue after `error` (no administrator path): Try Again, Skip (also
    /// Skip All, which the engine remembers) or Cancel.
    static func decide(_ error: ExplorerError, item: URL?, context: any OperationContext) async -> (Decision, OperationFailure) {
        var shown = error
        if shown.url == nil, shown.itemName == nil { shown.url = item }
        let failure = makeFailure(shown, item: item, canElevate: false)
        if shown.kind == .cancelled { return (.cancel, failure) }
        Log.error(failure.error, category: .ops, context: "Writer job step failed")
        do {
            switch try await context.recover(from: failure) {
            case .retry: return (.retry, failure)
            case .skip, .skipAll, .retryAsAdministrator: return (.skip, failure)
            case .cancel: return (.cancel, failure)
            }
        } catch {
            return (.cancel, failure)
        }
    }

    /// The failure for an error: SIP-protected items become `protectedBySystem` without the
    /// administrator path (OPS-066, DEV-161).
    static func makeFailure(_ error: ExplorerError, item: URL?, canElevate: Bool) -> OperationFailure {
        let protected = item.map(SystemProtection.isProtected) ?? false
        let shown: ExplorerError
        if protected, error.offersAdministratorRetry {
            shown = ExplorerError(.protectedBySystem, url: error.url ?? item, itemName: error.itemName, domain: error.domain, code: error.code,
                                  posixCode: error.posixCode, underlyingDescription: error.underlyingDescription)
        } else {
            shown = error
        }
        return OperationFailure(
            error: shown,
            item: item,
            isRetryable: shown.isRetryable,
            canRetryAsAdministrator: canElevate && shown.offersAdministratorRetry && !protected
        )
    }
}

/// Carries the result of a closure run through `performAsAdministrator` back to the caller.
final class WriterResultBox<Value: Sendable>: Sendable {
    private let stored = Mutex<Value?>(nil)

    var value: Value? {
        get { stored.withLock { $0 } }
        set { stored.withLock { $0 = newValue } }
    }
}

// MARK: - Undo item states

/// Captures the identity of items for undo records (OPS-110).
enum WriterItemState {
    /// The state of an item now: path, volume, file ID (where persistent), size, modification date.
    static func capture(_ url: URL) -> UndoRecord.ItemState {
        var state = UndoRecord.ItemState(path: url.path)
        guard let info = try? WriterPOSIX.linkStatus(url) else { return state }
        state.size = WriterPOSIX.isDirectory(info) ? nil : Int64(info.st_size)
        state.modificationDate = WriterPOSIX.modificationDate(info)
        let values = try? url.resourceValues(forKeys: [.volumeUUIDStringKey, .volumeSupportsPersistentIDsKey])
        state.volumeUUID = values?.volumeUUIDString
        if values?.volumeSupportsPersistentIDs == true {
            state.fileID = UInt64(info.st_ino)
        }
        return state
    }
}

// MARK: - Trash for replaced items

/// Moves items that a Replace decision overwrites to the Trash (OPS-G007: a replaced original is
/// never deleted). Injected so that tests never touch the user's real Trash; the app passes an
/// adapter of the engine's trash service, which also records the Trash ledger (DEV-095).
public protocol ReplacedItemTrash: Sendable {
    /// Moves `url` to the Trash and returns its location there.
    func moveToTrash(_ url: URL) async throws -> URL
}

/// The system Trash (`FileManager.trashItem`), run on a private serial queue.
public struct SystemReplacedItemTrash: ReplacedItemTrash {
    private let io = WriterIOQueue(label: "trash")

    public init() {}

    public func moveToTrash(_ url: URL) async throws -> URL {
        try await io.run {
            var resulting: NSURL?
            do {
                try FileManager().trashItem(at: url, resultingItemURL: &resulting)
            } catch {
                throw ExplorerError(error, url: url)
            }
            return (resulting as URL?) ?? url
        }
    }
}

/// A trash inside an injected folder: items are moved (renamed) into it with unique names.
/// Used by tests and by volumes whose Trash folder is managed by the caller.
public struct FolderReplacedItemTrash: ReplacedItemTrash {
    /// The folder that receives the items.
    public let folder: URL
    private let io = WriterIOQueue(label: "trash.folder")

    public init(folder: URL) {
        self.folder = folder
    }

    public func moveToTrash(_ url: URL) async throws -> URL {
        let folder = folder
        return try await io.run {
            try WriterPOSIX.makeDirectories(folder)
            let name = url.lastPathComponent
            let isFolder = (try? WriterPOSIX.linkStatus(url)).map(WriterPOSIX.isDirectory) ?? false
            for candidate in NameGenerator().candidates(for: name, isFolder: isFolder, strategy: .numbered).prefix(10_000) {
                let destination = folder.appending(component: candidate) // posix-name: numbered POSIX name
                if try WriterPOSIX.renameExclusive(url, to: destination) { return destination }
            }
            throw ExplorerError(.alreadyExists, url: folder)
        }
    }
}

// MARK: - Conflicts

/// Builds the ``FileConflict`` descriptions of the writer jobs.
enum WriterConflicts {
    /// The conflict kind of an incoming item and an existing one; packages count as files (OPS-119).
    static func kind(incomingIsFolder: Bool, existingIsFolder: Bool) -> ConflictResolution.Kind {
        switch (incomingIsFolder, existingIsFolder) {
        case (true, true): .folderOntoFolder
        case (false, false): .fileOntoFile
        default: .typeMismatch
        }
    }

    /// Whether an existing item counts as a folder for conflicts (packages count as files).
    static func isFolderForConflicts(_ url: URL) -> Bool {
        guard let info = try? WriterPOSIX.linkStatus(url), WriterPOSIX.isDirectory(info) else { return false }
        return (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) != true
    }

    /// A conflict with an existing item at `destination`.
    static func conflict(
        incoming: URL, incomingName: String, incomingIsFolder: Bool, incomingSize: Int64?, incomingDate: Date?,
        destination: URL, remaining: Int = 0
    ) -> FileConflict {
        let existingIsFolder = isFolderForConflicts(destination)
        let info = try? WriterPOSIX.linkStatus(destination)
        let size = info.flatMap { WriterPOSIX.isDirectory($0) ? nil : Int64($0.st_size) }
        let date = info.map(WriterPOSIX.modificationDate)
        return FileConflict(
            kind: kind(incomingIsFolder: incomingIsFolder, existingIsFolder: existingIsFolder),
            source: incoming,
            destination: destination,
            sourceName: incomingName,
            sourceSize: incomingSize,
            sourceDateModified: incomingDate,
            destinationSize: size,
            destinationDateModified: date,
            remainingConflictsOfSameKind: remaining,
            destinationDateCreated: info.map { WriterPOSIX.creationDate($0) },
            sourceIsFolder: incomingIsFolder,
            destinationIsFolder: existingIsFolder
        )
    }
}

// MARK: - Temporary files and publishing

/// Temporary names of the writer jobs in the engine's scheme (OPS-G011):
/// `.mx-<8 base32 characters of the job ID>-<6 base32 characters of a counter>.tmp`, hidden,
/// independent of the original name and valid on every file system.
final class WriterTemporaryNames: Sendable {
    private static let alphabet = Array("abcdefghijklmnopqrstuvwxyz234567")
    private let prefix: String
    private let counter = Mutex(0)

    init(jobID: UUID) {
        var value = jobID.uuid
        let bytes = withUnsafeBytes(of: &value) { Array($0) }
        var bits: UInt64 = 0
        for byte in bytes.prefix(5) { bits = bits << 8 | UInt64(byte) }
        prefix = Self.encode(bits, length: 8)
    }

    /// The next temporary name ("`.mx-abcdefgh-aaaaab.tmp`"); `backup` ends in `.bak`.
    func next(backup: Bool = false) -> String {
        let number = counter.withLock { value -> Int in
            value += 1
            return value
        }
        return ".mx-\(prefix)-\(Self.encode(UInt64(number), length: 6)).\(backup ? "bak" : "tmp")"
    }

    /// A temporary URL in `folder`.
    func url(in folder: URL, backup: Bool = false) -> URL {
        folder.appending(component: next(backup: backup)) // posix-name: generated temp name
    }

    /// Whether `name` has the shape of a writer temporary name.
    static func isTemporaryName(_ name: String) -> Bool {
        guard name.hasPrefix(".mx-"), name.hasSuffix(".tmp") || name.hasSuffix(".bak"), name.count == 23 else { return false }
        return true
    }

    private static func encode(_ value: UInt64, length: Int) -> String {
        var characters: [Character] = []
        var remaining = value
        for _ in 0..<length {
            characters.append(alphabet[Int(remaining & 31)])
            remaining >>= 5
        }
        return String(characters.reversed())
    }
}

/// Atomic publishing of new items and in-place replacement (OPS-G005, PANE-075).
enum WriterPublishing {
    /// Marks a temporary item hidden (`UF_HIDDEN`, OPS-G011).
    static func hide(_ url: URL) {
        if let info = try? WriterPOSIX.linkStatus(url) {
            _ = lchflags(url.path, info.st_flags | UInt32(UF_HIDDEN))
        }
    }

    /// Removes the hidden flag that a temporary item carried before publishing.
    static func unhide(_ url: URL) {
        if let info = try? WriterPOSIX.linkStatus(url), info.st_flags & UInt32(UF_HIDDEN) != 0 {
            _ = lchflags(url.path, info.st_flags & ~UInt32(UF_HIDDEN))
        }
    }

    /// Renames `temporary` to the first free candidate name in `folder` without replacing
    /// anything (`RENAME_EXCL`). Candidate names are display names; they are converted to POSIX
    /// form here. At most `limit` candidates are tried.
    static func publishExclusively(_ temporary: URL, in folder: URL, candidates: some Sequence<String>, limit: Int = 10_000) throws(ExplorerError) -> URL {
        var tried = 0
        for candidate in candidates {
            tried += 1
            let destination = folder.appending(component: FileNameCodec.posix(fromDisplay: candidate))
            if try WriterPOSIX.renameExclusive(temporary, to: destination) {
                unhide(destination)
                return destination
            }
            if tried >= limit { break }
        }
        throw ExplorerError(.alreadyExists, url: folder)
    }

    /// The candidates of a new item named `base` + `pathExtension` with the numbered strategy:
    /// `name`, `name (2)` … (`name 2` in the Finder style). `pathExtension` stays outside the
    /// numbering, so multi-part extensions (`.tar.gz`) are kept intact.
    static func numberedCandidates(base: String, pathExtension: String?, style: NameGenerator.Style) -> some Sequence<String> {
        let generator = NameGenerator(style: style)
        let extensionPart = pathExtension.map { "." + $0 } ?? ""
        return (1...).lazy.map { attempt in
            generator.candidate(for: base, isFolder: true, strategy: .numbered, attempt: attempt) + extensionPart
        }
    }

    /// Extended attributes that describe the file's storage, not its metadata; they never travel
    /// to a rewritten file.
    static let nonTransferableAttributes: Set<String> = [
        "com.apple.decmpfs", "com.apple.ResourceFork", "com.apple.rootless", "com.apple.provenance",
    ]

    /// Replaces `original` with `replacement` atomically (`FileManager.replaceItemAt`), keeping
    /// the original's extended attributes, ACL, permissions, flags and creation date
    /// (PANE-075: "keeps extended attributes, tags and the creation date").
    static func replace(_ original: URL, with replacement: URL) throws(ExplorerError) {
        let originalInfo = try WriterPOSIX.linkStatus(original)
        guard originalInfo.st_flags & UInt32(UF_IMMUTABLE | SF_IMMUTABLE) == 0 else {
            WriterPOSIX.removeTree(replacement)
            throw ExplorerError(.itemLocked, url: original)
        }
        do {
            try copyMetadata(from: original, to: replacement, originalInfo: originalInfo)
        } catch {
            WriterPOSIX.removeTree(replacement)
            throw error
        }
        let created = originalInfo.st_birthtimespec
        let quarantine = try? WriterXattr.get("com.apple.quarantine", of: original, followLinks: false)
        do {
            _ = try FileManager().replaceItemAt(original, withItemAt: replacement, backupItemName: nil, options: [])
        } catch {
            WriterPOSIX.removeTree(replacement)
            throw ExplorerError(error, url: original)
        }
        // The system may stamp a fresh quarantine on the swapped file; the original's value stays.
        if let quarantine, (try? WriterXattr.get("com.apple.quarantine", of: original, followLinks: false)) != quarantine {
            try? WriterXattr.set("com.apple.quarantine", quarantine, on: original, followLinks: false)
        }
        // The exact birth time (a `Date` round trip would lose nanoseconds); Foundation's setter
        // is the fallback for file systems that refuse `setattrlist`.
        do {
            try WriterPOSIX.setCreationTime(created, of: original)
        } catch {
            var values = URLResourceValues()
            values.creationDate = Date(timeIntervalSince1970: TimeInterval(created.tv_sec) + TimeInterval(created.tv_nsec) / 1_000_000_000)
            var url = original
            try? url.setResourceValues(values)
        }
        // Flags (hidden, no dump …) are properties of the item, not of its contents; the
        // compressed flag describes the old storage and is not restored.
        let keptFlags = originalInfo.st_flags & ~UInt32(UF_COMPRESSED | UF_IMMUTABLE | SF_IMMUTABLE | SF_RESTRICTED | SF_DATALESS)
        if let current = try? WriterPOSIX.linkStatus(original) {
            let desired = keptFlags | (current.st_flags & UInt32(UF_COMPRESSED))
            if current.st_flags != desired { _ = lchflags(original.path, desired) }
        }
        WriterPOSIX.fullSync(original)
    }

    /// Copies extended attributes, the ACL and the permission bits of `original` onto `replacement`.
    static func copyMetadata(from original: URL, to replacement: URL, originalInfo: Darwin.stat) throws(ExplorerError) {
        let names = (try? WriterXattr.names(of: original, followLinks: false)) ?? []
        // A compressed file keeps its compressed data in the resource fork: a real resource fork
        // travels only between uncompressed files.
        let replacementCompressed = ((try? WriterPOSIX.linkStatus(replacement).st_flags) ?? 0) & UInt32(UF_COMPRESSED) != 0
        let compressed = originalInfo.st_flags & UInt32(UF_COMPRESSED) != 0 || replacementCompressed
        for name in names where !nonTransferableAttributes.contains(name) || (name == "com.apple.ResourceFork" && !compressed) {
            guard let value = try? WriterXattr.get(name, of: original, followLinks: false) else { continue }
            do {
                try WriterXattr.set(name, value, on: replacement, followLinks: false)
            } catch {
                // System-managed attributes may be refused; they are not the user's metadata.
                if error.posixCode != EPERM { throw error }
            }
        }
        _ = copyfile(original.path, replacement.path, nil, copyfile_flags_t(COPYFILE_ACL))
        _ = chmod(replacement.path, originalInfo.st_mode & 0o7777)
        if originalInfo.st_gid != getegid() { _ = lchown(replacement.path, UInt32.max, originalInfo.st_gid) }
    }
}
