import Darwin
import ExplorerCore
import Foundation

/// Empty Trash on every connected volume, or on one volume ("Empty Trash on This Volume",
/// DEV-100, DEVICES-G7). Locked items raise one question for the whole operation ("Some items
/// are locked. Delete them anyway?"); the ledger loses the records of emptied items. Never
/// undoable; the command handler confirms first (D-10).
public struct EmptyTrashJob: OperationJob {
    /// The volume to empty, `nil` for every connected volume.
    public var volume: URL?
    public let services: OperationServices
    private let id = UUID()

    public init(volume: URL? = nil, services: OperationServices) {
        self.volume = volume
        self.services = services
    }

    public var kind: FileOperationKind { .emptyTrash }

    public var initialProgress: OperationProgress {
        OperationProgress(id: id, kind: kind, phase: .discovering, startedAt: services.now())
    }

    public var involvedVolumeURLs: [URL] { [volume].compactMap { $0 } }

    /// The top-level items in the Trash folders that would be emptied (for the confirmation's
    /// count, DEV-100). Blocking.
    public func itemsToEmpty() -> [URL] {
        services.trash.trashFolders(onVolumeOf: volume).flatMap { folder -> [URL] in
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            return names.filter { $0 != ".DS_Store" && !$0.hasPrefix("._") }.sorted().map { folder.appending(component: $0) } // posix-name: readdir names
        }
    }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let job = self
        return try await runBlockingJob("empty-trash", context: context) {
            let runtime = JobRuntime(context: context, services: job.services, kind: .emptyTrash, initial: job.initialProgress)
            let folders = job.services.trash.trashFolders(onVolumeOf: job.volume)
            var items = job.itemsToEmpty()
            // `.DS_Store` of the Trash goes too (it holds Finder's put-back records).
            for folder in folders {
                let store = folder.appending(component: ".DS_Store")
                if FileManager.default.fileExists(atPath: store.path) { items.append(store) }
            }
            let outcome = try PermanentDeleteWorker(runtime: runtime).delete(items) { locked in
                let answer = try runtime.ask(OperationQuestion(.lockedItemsInTrash(count: locked.count), items: locked))
                switch answer.choice {
                case .delete: return true
                case .skip: return false
                default: throw CancellationError()
                }
            }
            job.services.ledger.pruneMissingItems(volumes: job.services.volumes)
            return outcome
        }
    }
}

/// "Eject for Windows" (DEVICES-G12): removes Finder's helper files from a FAT or exFAT drive
/// before it is ejected — empties the user's Trash on it, removes `.Trashes` when every uid
/// folder is empty, `.fseventsd`, `.Spotlight-V100`, `.TemporaryItems`, every `.DS_Store` and
/// every AppleDouble `._` file. Runs as the user, limited to the volume, never follows links.
/// The eject itself is ExplorerSystem's.
public struct CleanVolumeJob: OperationJob {
    /// The volume's mount point.
    public var volume: URL
    /// Also write `.metadata_never_index` ("Don't index this drive").
    public var preventsIndexing: Bool
    public let services: OperationServices
    private let id = UUID()

    /// The folders removed from the volume root.
    public static let helperFolders = [".fseventsd", ".Spotlight-V100", ".TemporaryItems"]
    /// The AppleDouble magic number (`0x00051607`).
    static let appleDoubleMagic: [UInt8] = [0x00, 0x05, 0x16, 0x07]

    public init(volume: URL, preventsIndexing: Bool = false, services: OperationServices) {
        self.volume = volume
        self.preventsIndexing = preventsIndexing
        self.services = services
    }

    /// Whether the command is offered for a volume: FAT and exFAT only.
    public static func isAvailable(for capability: VolumeCapability) -> Bool {
        ["msdos", "exfat"].contains(capability.fileSystemType)
    }

    /// "Finder tags and other Mac-only information on files on “KINGSTON” will be removed."
    public static func confirmationMessage(volumeName: String) -> String { loc("ops.clean.confirm \(volumeName)") }
    /// [Clean and Eject]
    public static var confirmButtonTitle: String { loc("ops.clean.button") }
    /// "Don't index this drive"
    public static var preventIndexingTitle: String { loc("ops.clean.preventIndexing") }
    /// "“KINGSTON” was cleaned and can be removed safely."
    public static func resultMessage(volumeName: String) -> String { loc("ops.clean.done \(volumeName)") }

    public var kind: FileOperationKind { .deletePermanently }

    public var initialProgress: OperationProgress {
        OperationProgress(id: id, kind: kind, phase: .discovering, destinationName: FileNameCodec.displayName(of: volume), startedAt: services.now())
    }

    public var involvedVolumeURLs: [URL] { [volume] }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let job = self
        return try await runBlockingJob("clean-volume", context: context) {
            try CleanVolumeWorker(job: job, context: context).run()
        }
    }
}

final class CleanVolumeWorker {
    let job: CleanVolumeJob
    let runtime: JobRuntime
    var removed: [URL] = []
    var failures: [OperationFailure] = []

    init(job: CleanVolumeJob, context: any OperationContext) {
        self.job = job
        runtime = JobRuntime(context: context, services: job.services, kind: .deletePermanently, initial: job.initialProgress)
    }

    func run() throws -> OperationOutcome {
        let services = job.services
        let capability = try services.volumes.capability(for: job.volume)
        guard CleanVolumeJob.isAvailable(for: capability) else { throw ExplorerError(.unsupported, url: job.volume) }
        let root = URL(fileURLWithPath: capability.mountPoint, isDirectory: true)
        var cancelled = false
        do {
            runtime.setTotals(items: 0, bytes: 0)
            // 1. The user's Trash on the volume.
            let trashFolders = services.trash.trashFolders(onVolumeOf: root).filter { $0.path.hasPrefix(root.path + "/") }
            for folder in trashFolders {
                for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] {
                    try remove(folder.appending(component: name)) // posix-name: readdir names
                }
            }
            services.ledger.pruneMissingItems(volumes: services.volumes)
            // 2. `.Trashes` when every uid folder is empty.
            let trashes = root.appending(component: ".Trashes", directoryHint: .isDirectory)
            if let uids = try? FileManager.default.contentsOfDirectory(atPath: trashes.path) {
                let nonEmpty = uids.filter { uid in
                    let entries = (try? FileManager.default.contentsOfDirectory(atPath: trashes.appending(component: uid).path)) ?? [] // posix-name: uid folder from readdir
                    return !entries.filter { $0 != ".DS_Store" && !$0.hasPrefix("._") }.isEmpty
                }
                if nonEmpty.isEmpty { try remove(trashes) }
            }
            // 3. Finder's and Spotlight's folders.
            for name in CleanVolumeJob.helperFolders {
                let url = root.appending(component: name) // posix-name: fixed helper folder names
                if FileManager.default.fileExists(atPath: url.path) { try remove(url) }
            }
            // 3b and 4. `.DS_Store` and AppleDouble files everywhere.
            try sweep(root)
            if job.preventsIndexing {
                FileManager.default.createFile(atPath: root.appending(component: ".metadata_never_index").path, contents: Data())
            }
        } catch is CancellationError {
            cancelled = true
        }
        return OperationOutcome(affectedItems: removed, failures: failures, wasCancelled: cancelled)
    }

    private func remove(_ url: URL) throws {
        try runtime.checkpoint()
        let result = try runtime.attempt(AttemptSubject(source: url)) { _ in
            try TreeRemover(runtime: runtime).remove(url, unlockLocked: true)
        }
        switch result {
        case .done, .elevated:
            removed.append(url)
            runtime.advance(items: 1, current: url.lastPathComponent)
        case .skipped(let failure):
            failures.append(failure)
        }
    }

    /// Walks the volume without following links and removes `.DS_Store` and `._` files.
    private func sweep(_ root: URL) throws {
        let posix = runtime.posix
        let cursor = try DirectoryCursor(rootPath: root.path, posix: posix, call: .readMetadata)
        try sweep(cursor: cursor, posix: posix)
    }

    private func sweep(cursor: DirectoryCursor, posix: EnginePOSIX) throws {
        try runtime.checkpoint()
        let directory = try cursor.descriptor()
        for name in try posix.directoryNames(directory, path: cursor.currentPath) {
            guard let info = try posix.status(directory, name) else { continue }
            if info.isDirectory {
                if cursor.depth == 0, name == ".Trashes" { continue }
                try cursor.descend(name, call: .readMetadata)
                defer { cursor.ascend() }
                try sweep(cursor: cursor, posix: posix)
                continue
            }
            guard info.isRegularFile else { continue }
            let isStore = name == ".DS_Store"
            let isAppleDouble = name.hasPrefix("._") && Self.isAppleDouble(directory, name)
            guard isStore || isAppleDouble else { continue }
            do {
                try posix.unlink(directory, name)
                removed.append(cursor.url(of: name))
                runtime.advance(items: 1)
            } catch {
                failures.append(OperationFailure(error: ExplorerError.posix(error.code, url: cursor.url(of: name)), item: cursor.url(of: name)))
            }
        }
    }

    static func isAppleDouble(_ directory: Int32, _ name: String) -> Bool {
        let fd = openat(directory, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var magic = [UInt8](repeating: 0, count: 4)
        return read(fd, &magic, 4) == 4 && magic == CleanVolumeJob.appleDoubleMagic
    }
}
