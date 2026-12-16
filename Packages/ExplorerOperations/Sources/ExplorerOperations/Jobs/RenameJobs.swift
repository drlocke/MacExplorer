import Darwin
import ExplorerCore
import Foundation

/// The rename collision messages of OPS-063 ("There is already a file with the same name as the
/// folder name you specified. Specify a different name.").
public enum RenameCollision {
    /// The message when a rename or new item collides with an item of the other type.
    public static func typeMismatchMessage(renamingFolder: Bool) -> String {
        renamingFolder ? loc("ops.rename.fileExistsForFolder") : loc("ops.rename.folderExistsForFile")
    }
}

/// Renames one item (OPS-083 … OPS-090, OPS-118): case-only renames work on case-insensitive
/// volumes (the destination is the same item, OPS-090); a locked item asks "…is locked. Do you
/// want to rename it anyway?", is unlocked, renamed and locked again. The name was validated and
/// confirmed by the `RenameCoordinator` (extension change, leading dot, conflicts); a name
/// taken meanwhile fails with `alreadyExists`. Undo renames it back.
public struct RenameJob: OperationJob {
    public var item: URL
    /// The new display name.
    public var newName: String
    public let services: OperationServices
    private let id = UUID()

    public init(item: URL, newName: String, services: OperationServices) {
        self.item = item
        self.newName = newName
        self.services = services
    }

    public var kind: FileOperationKind { .rename }

    public var initialProgress: OperationProgress {
        OperationProgress(id: id, kind: kind, phase: .running, sourceName: FileNameCodec.displayName(of: item.deletingLastPathComponent()),
                          totalItems: 1, totalBytes: 0, startedAt: services.now())
    }

    public var involvedVolumeURLs: [URL] { [item.deletingLastPathComponent()] }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let job = self
        return try await runBlockingJob("rename", context: context) {
            let runtime = JobRuntime(context: context, services: job.services, kind: .rename, initial: job.initialProgress)
            let batch = RenameBatch(runtime: runtime)
            return try batch.run([(job.item, job.newName)], kind: .rename)
        }
    }
}

/// Renames several items as one step (OPS-091 "Page (1).jpg …", OPS-094 Batch Rename): a
/// journaled two-phase rename (every item to a hidden temp name, then every temp to its final
/// name, all exclusive), so swaps and cycles work and a crash is repaired at relaunch.
public struct BatchRenameJob: OperationJob {
    /// The items and their new display names.
    public var renames: [(url: URL, name: String)]
    public let services: OperationServices
    private let id = UUID()

    public init(renames: [(url: URL, name: String)], services: OperationServices) {
        self.renames = renames
        self.services = services
    }

    /// The renames a ``RenamePlan`` proposes for `items` (in view order).
    public static func renames(for plan: RenamePlan, items: [URL], dates: [URL: Date] = [:]) throws -> [(url: URL, name: String)] {
        try items.enumerated().map { index, url in
            let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
                && (try? url.resourceValues(forKeys: [.isPackageKey]))?.isPackage != true
            let item = RenamePlan.Item(name: FileNameCodec.displayName(of: url), isFolder: isFolder, date: dates[url])
            return (url, try plan.proposedName(for: item, at: index))
        }
    }

    public var kind: FileOperationKind { .batchRename }

    public var initialProgress: OperationProgress {
        OperationProgress(id: id, kind: kind, phase: .running, totalItems: renames.count, totalBytes: 0, startedAt: services.now())
    }

    public var involvedVolumeURLs: [URL] { Array(Set(renames.map { $0.url.deletingLastPathComponent() })) }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let job = self
        let renames = renames.map { RenameRequest(url: $0.url, name: $0.name) }
        return try await runBlockingJob("batch-rename", context: context) {
            let runtime = JobRuntime(context: context, services: job.services, kind: .batchRename, initial: job.initialProgress)
            return try RenameBatch(runtime: runtime).run(renames.map { ($0.url, $0.name) }, kind: .batchRename)
        }
    }
}

struct RenameRequest: Sendable {
    var url: URL
    var name: String
}

/// The rename engine: single renames directly, several with two phases.
struct RenameBatch {
    let runtime: JobRuntime

    private struct Entry {
        var url: URL
        var folder: URL
        var original: String
        var final: String
        var temp: String?
        var status: stat
        var wasLocked: Bool
        var done = false
    }

    func run(_ renames: [(URL, String)], kind: FileOperationKind) throws -> OperationOutcome {
        let services = runtime.services
        let posix = runtime.posix
        var entries: [Entry] = []
        var skipped: [URL] = []
        var failures: [OperationFailure] = []
        var cancelled = false
        // Prepare: unchanged names are no-ops (NFC ↔ NFD, OPS-087); locked items ask (OPS-118).
        do {
            if services.providerRules != nil {
                let changing = renames.filter { !NameValidator.isSameName($0.0.lastPathComponent, FileNameCodec.posix(fromDisplay: $0.1)) }
                try runtime.checkProviderRules(.rename, urls: changing.map(\.0))
            }
            for (url, name) in renames {
                try runtime.checkpoint()
                let original = url.lastPathComponent
                let final = FileNameCodec.posix(fromDisplay: name)
                if NameValidator.isSameName(original, final) { continue }
                guard let info = try posix.status(path: url.path) else {
                    let failure = runtime.makeFailure(ExplorerError(.notFound, url: url), phase: .rename, subject: AttemptSubject(source: url))
                    if try runtime.decide(failure).recovery == .cancel { throw CancellationError() }
                    skipped.append(url)
                    failures.append(failure)
                    continue
                }
                var locked = false
                if info.isUserImmutable {
                    let answer = try runtime.ask(OperationQuestion(.lockedItem(name: FileNameCodec.displayName(of: url), action: .rename), items: [url]))
                    guard answer.choice == .continue else {
                        skipped.append(url)
                        continue
                    }
                    locked = true
                }
                entries.append(Entry(url: url.standardizedFileURL, folder: url.deletingLastPathComponent().standardizedFileURL, original: original,
                                     final: final, status: info, wasLocked: locked))
            }
        } catch is CancellationError {
            return OperationOutcome(skippedItems: skipped, failures: failures, wasCancelled: true)
        }
        guard !entries.isEmpty else { return OperationOutcome(skippedItems: skipped, failures: failures) }
        let journal = try? services.journals.create(JournalHeader(
            operationID: runtime.operationID, kind: kind, createdAt: services.now(), destination: nil,
            sources: entries.map { JournalLocation(path: $0.url.path) }, itemCount: entries.count
        ))
        runtime.journal = journal
        var undoItems: [UndoRecord.Item] = []
        var affected: [URL] = []
        do {
            if entries.count == 1 {
                if try renameDirectly(&entries[0], failures: &failures, skipped: &skipped) {
                    affected.append(entries[0].folder.appending(component: entries[0].final)) // posix-name: codec output
                }
            } else {
                // Phase 1: every item to a temp name.
                for index in entries.indices {
                    try runtime.checkpoint()
                    let temp = runtime.temporaryNames.next()
                    var staged = JournalEntry(.renameStaged)
                    staged.folder = entries[index].folder.path
                    staged.name = entries[index].original
                    staged.tempName = temp
                    staged.finalName = entries[index].final
                    journal?.append(staged)
                    let entry = entries[index]
                    let tempPath = entry.folder.appending(component: temp).path // posix-name: generated temp name
                    let result = try runtime.attempt(AttemptSubject(source: entry.url, privileged: nil)) { _ in
                        // The temp keeps the item unlocked until phase 2 locks it again.
                        try withUnlocked(entry, relocking: false) {
                            try renameExclusively(entry.url.path, tempPath)
                        }
                    }
                    switch result {
                    case .done, .elevated:
                        entries[index].temp = temp
                    case .skipped(let failure):
                        skipped.append(entry.url)
                        failures.append(failure)
                    }
                }
                journal?.barrier()
                // Phase 2: every temp to its final name; a taken name puts the original back.
                for index in entries.indices {
                    guard let temp = entries[index].temp else { continue }
                    let entry = entries[index]
                    let tempPath = entry.folder.appending(component: temp).path // posix-name: generated temp name
                    let finalPath = entry.folder.appending(component: entry.final).path // posix-name: codec output
                    var renamed = false
                    let result = try runtime.attempt(AttemptSubject(source: entry.url, destination: URL(fileURLWithPath: finalPath))) { _ in
                        try withUnlocked(entry, at: tempPath, alreadyUnlocked: true) {
                            do {
                                try renameExclusively(tempPath, finalPath)
                                renamed = true
                            } catch {
                                guard TransferWorker.isNameTaken(error) else { throw error }
                                try renameExclusively(tempPath, entry.url.path)
                            }
                        }
                    }
                    var record = JournalEntry(.renamed)
                    record.folder = entry.folder.path
                    record.tempName = temp
                    record.finalName = renamed ? entry.final : entry.original
                    journal?.append(record)
                    switch result {
                    case .done where renamed, .elevated:
                        entries[index].done = true
                        affected.append(URL(fileURLWithPath: finalPath))
                    case .done:
                        skipped.append(entry.url)
                        failures.append(OperationFailure(error: ExplorerError(.alreadyExists, url: URL(fileURLWithPath: finalPath)), item: entry.url, isRetryable: false))
                    case .skipped(let failure):
                        // Leave the item under its original name (and locked again).
                        try? renameExclusively(tempPath, entry.url.path)
                        relock(entry)
                        skipped.append(entry.url)
                        failures.append(failure)
                    }
                }
            }
            journal?.finish(.completed)
        } catch is CancellationError {
            cancelled = true
            // Staged items get their original names back.
            for entry in entries where !entry.done {
                guard let temp = entry.temp else { continue }
                try? renameExclusively(entry.folder.appending(component: temp).path, entry.url.path) // posix-name: generated temp name
                relock(entry)
            }
            journal?.finish(.cancelled)
        } catch let error where simulatedCrash(in: error) != nil {
            throw error
        }
        for entry in entries where entry.done || (entries.count == 1 && !affected.isEmpty) {
            let after = entry.folder.appending(component: entry.final) // posix-name: codec output
            var before = ItemStates.capture(after, services: services)
            before.path = entry.url.path
            undoItems.append(UndoRecord.Item(before: .path(before), after: .path(ItemStates.capture(after, services: services))))
        }
        var outcome = OperationOutcome(affectedItems: affected, skippedItems: skipped, failures: failures, wasCancelled: cancelled)
        if !undoItems.isEmpty { outcome.undo = UndoRecord(kind: kind, items: undoItems, date: services.now()) }
        return outcome
    }

    /// A single rename: exclusive, or a plain rename when the destination is the same item
    /// (case-only rename on a case-insensitive volume, OPS-090).
    private func renameDirectly(_ entry: inout Entry, failures: inout [OperationFailure], skipped: inout [URL]) throws -> Bool {
        let current = entry
        let destination = current.folder.appending(component: current.final) // posix-name: codec output
        let result = try runtime.attempt(AttemptSubject(source: current.url, destination: destination, isFolder: current.status.isDirectory,
                                                        privileged: .move(source: current.url, destination: destination))) { _ in
            try withUnlocked(current) {
                var existing = stat()
                if lstat(destination.path, &existing) == 0 {
                    guard existing.identity == current.status.identity else {
                        throw EngineIOError.posix(EEXIST, call: .renameExclusive, path: destination.path)
                    }
                    try runtime.posix.rename(AT_FDCWD, current.url.path, AT_FDCWD, destination.path)
                    return
                }
                try renameExclusively(current.url.path, destination.path)
            }
        }
        switch result {
        case .done, .elevated:
            entry.done = true
            runtime.advance(items: 1, current: FileNameCodec.display(fromPOSIX: current.final))
            return true
        case .skipped(let failure):
            skipped.append(current.url)
            failures.append(failure)
            return false
        }
    }

    /// `RENAME_EXCL` where supported; on volumes without it (exFAT) the placeholder method.
    private func renameExclusively(_ from: String, _ to: String) throws {
        let capability = try runtime.services.volumes.capability(for: URL(fileURLWithPath: from).deletingLastPathComponent())
        if capability.supportsExclusiveRenaming {
            try runtime.posix.renameExclusive(AT_FDCWD, from, AT_FDCWD, to)
            return
        }
        var info = stat()
        let isDirectory = lstat(from, &info) == 0 && info.isDirectory
        let folder = (to as NSString).deletingLastPathComponent
        let directory = try runtime.posix.openDirectory(path: folder, call: .rename)
        let source = try runtime.posix.openDirectory(path: (from as NSString).deletingLastPathComponent, call: .rename)
        try Publisher(runtime: runtime).publish(from: source.fd, name: (from as NSString).lastPathComponent, to: directory.fd, folder: folder,
                                                finalName: (to as NSString).lastPathComponent, isDirectory: isDirectory, capability: capability)
    }

    /// Clears the locked flag around `body` (OPS-118) and, with `relocking`, restores it
    /// wherever the item is afterwards. A failed `body` locks the item again where it was.
    private func withUnlocked(_ entry: Entry, at path: String? = nil, alreadyUnlocked: Bool = false, relocking: Bool = true,
                              _ body: () throws -> Void) throws {
        guard entry.wasLocked else { return try body() }
        let current = path ?? entry.url.path
        if !alreadyUnlocked { _ = lchflags(current, entry.status.st_flags & ~UInt32(UF_IMMUTABLE)) }
        do {
            try body()
        } catch {
            _ = lchflags(current, entry.status.st_flags)
            throw error
        }
        if relocking { relock(entry, alsoAt: current) }
    }

    /// Locks a locked item again wherever it is now: its final name, its original name, or the
    /// place it was renamed from.
    private func relock(_ entry: Entry, alsoAt path: String? = nil) {
        guard entry.wasLocked else { return }
        var candidates = [entry.folder.appending(component: entry.final).path, entry.url.path] // posix-name: codec output
        if let path { candidates.append(path) }
        if let temp = entry.temp { candidates.append(entry.folder.appending(component: temp).path) } // posix-name: generated temp name
        for candidate in candidates {
            var info = stat()
            if lstat(candidate, &info) == 0, info.identity == entry.status.identity {
                _ = lchflags(candidate, entry.status.st_flags)
                return
            }
        }
    }
}
