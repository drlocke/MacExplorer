import Darwin
import ExplorerCore
import Foundation

/// Whether a delete job still has to ask its confirmations.
public enum DeleteConfirmationState: Hashable, Sendable {
    /// The job asks in its row: cloud warnings, "delete immediately" for volumes whose items
    /// don't go to the Trash (MAC-G042, DEVICES-G6).
    case askInJob
    /// The command handler showed the one confirmation of the operation (``DeletePlanner``).
    case alreadyConfirmed
}

/// Move to Trash (OPS-075, OPS-078, OPS-081, DEV-095, DEVICES-G6, MAC-G042 … MAC-G044).
///
/// Each item goes to the Trash of its own volume and gets a ledger record; items on volumes
/// whose policy deletes immediately take the permanent-delete path (no undo); locked items ask
/// "“a.txt” is locked. Do you want to move it to the Trash anyway?"; volumes without a Trash ask
/// "“a.txt” can't be moved to the Trash. Do you want to delete it immediately?". Undo puts the
/// items back.
public struct MoveToTrashJob: OperationJob {
    public var items: [URL]
    public var confirmation: DeleteConfirmationState
    public let services: OperationServices
    private let id = UUID()

    public init(items: [URL], services: OperationServices, confirmation: DeleteConfirmationState = .askInJob) {
        self.items = items
        self.services = services
        self.confirmation = confirmation
    }

    public var kind: FileOperationKind { .moveToTrash }

    public var initialProgress: OperationProgress {
        OperationProgress(id: id, kind: kind, phase: .running, totalItems: items.count, totalBytes: 0, startedAt: services.now())
    }

    public var involvedVolumeURLs: [URL] { items.map { $0.deletingLastPathComponent() } }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let job = self
        return try await runBlockingJob("trash", context: context) {
            try TrashWorker(job: job, context: context).run()
        }
    }
}

final class TrashWorker {
    let job: MoveToTrashJob
    let runtime: JobRuntime
    let services: OperationServices
    lazy var mover = TrashMover(runtime: runtime)
    var undoItems: [UndoRecord.Item] = []
    var affected: [URL] = []
    /// Journaled as they happen, so a crash keeps the summary (OPS-G034); a failure is
    /// recorded before the skip of its item, so the journal keeps its reason.
    var skipped: [URL] = [] {
        didSet {
            for url in skipped[min(journaledSkipCount, skipped.count)...] { runtime.journalSkipped(url) }
            journaledSkipCount = skipped.count
        }
    }
    var failures: [OperationFailure] = [] {
        didSet {
            for failure in failures[min(journaledFailureCount, failures.count)...] { runtime.journalFailure(failure) }
            journaledFailureCount = failures.count
        }
    }
    private var journaledSkipCount = 0
    private var journaledFailureCount = 0
    var deletedCount = 0

    init(job: MoveToTrashJob, context: any OperationContext) {
        self.job = job
        services = job.services
        runtime = JobRuntime(context: context, services: job.services, kind: .moveToTrash, initial: job.initialProgress)
    }

    func run() throws -> OperationOutcome {
        var cancelled = false
        let journal = try? services.journals.create(JournalHeader(
            operationID: runtime.operationID, kind: .moveToTrash, createdAt: services.now(), destination: nil,
            sources: job.items.map { JournalLocation(path: $0.path) }, itemCount: job.items.count
        ))
        runtime.journal = journal
        do {
            runtime.setTotals(items: job.items.count, bytes: 0)
            let (trashItems, unavailable, immediate) = try partition()
            // The declared rules of File Provider domains (MAC-G045) are the provider's, not a
            // MacExplorer confirmation: they apply to planned operations too.
            try runtime.checkProviderRules(.trash, urls: trashItems)
            try runtime.checkProviderRules(.delete, urls: unavailable + immediate)
            if job.confirmation == .askInJob {
                try askCloudWarning(trashItems: trashItems, immediate: immediate)
            }
            for url in trashItems {
                try runtime.checkpoint()
                try trash(url)
            }
            for url in unavailable {
                // DEV-054: the volume has no Trash, so no trash attempt is made.
                try runtime.checkpoint()
                try deleteWithoutTrash(url)
            }
            if !immediate.isEmpty {
                if job.confirmation == .askInJob {
                    let names = immediate.prefix(OperationQuestion.listedNameLimit).map(FileNameCodec.displayName(of:))
                    let answer = try runtime.ask(OperationQuestion(.deleteImmediately(names: Array(names), count: immediate.count), items: immediate))
                    guard answer.choice == .delete else { throw CancellationError() }
                }
                for url in immediate {
                    try runtime.checkpoint()
                    try deletePermanently(url, askLocked: true)
                }
            }
            journal?.finish(.completed)
        } catch is CancellationError {
            cancelled = true
            journal?.finish(.cancelled)
        } catch let error where simulatedCrash(in: error) != nil {
            throw error
        } catch {
            journal?.finish(.failed)
            throw error
        }
        mover.flush()
        var outcome = OperationOutcome(affectedItems: affected, skippedItems: skipped, failures: failures, wasCancelled: cancelled)
        if !affected.isEmpty { outcome.notes.append(.movedToTrash(count: affected.count)) }
        if !undoItems.isEmpty { outcome.undo = UndoRecord(kind: .moveToTrash, items: undoItems, date: services.now()) }
        return outcome
    }

    /// Splits the items by the delete policy of their volume (DEVICES-G6, DEV-101): the Trash,
    /// no Trash on the volume (DEV-054), or deleted immediately.
    private func partition() throws -> (trash: [URL], unavailable: [URL], immediate: [URL]) {
        var trash: [URL] = []
        var unavailable: [URL] = []
        var immediate: [URL] = []
        var classified: [Int64: Bool] = [:]
        for url in job.items {
            guard let capability = try? services.volumes.capability(for: url.deletingLastPathComponent()) else {
                trash.append(url)
                continue
            }
            let removable = classified[capability.device] ?? services.driveClassifier.isRemovableDrive(capability)
            classified[capability.device] = removable
            let mode = TrashPolicy.effectiveMode(volumeUUID: capability.uuid, isRemovable: removable, hasTrash: capability.supportsTrash, settings: runtime.settings)
            switch mode {
            case .moveToTrash: trash.append(url)
            case .askToDeleteImmediately: unavailable.append(url)
            case .deleteImmediately: immediate.append(url)
            }
        }
        return (trash, unavailable, immediate)
    }

    /// An item on a volume without a Trash: "“a.txt” can't be moved to the Trash. Do you want to
    /// delete it immediately?" [Delete] [Skip] [Cancel] with "Apply to all current items"
    /// (OPS-078, DEV-054). Nothing is registered for undo.
    private func deleteWithoutTrash(_ url: URL) throws {
        guard (try? runtime.posix.status(path: url.path)) != nil else {
            let failure = runtime.makeFailure(ExplorerError(.notFound, url: url), phase: .trash, subject: AttemptSubject(source: url))
            if try runtime.decide(failure).recovery == .cancel { throw CancellationError() }
            failures.append(failure)
            skipped.append(url)
            return
        }
        let name = FileNameCodec.displayName(of: url)
        let answer = try runtime.ask(OperationQuestion(.trashUnavailable(names: [name], count: 1), items: [url]))
        switch answer.choice {
        case .delete: try deletePermanently(url, askLocked: true)
        case .skip: skipped.append(url)
        default: throw CancellationError()
        }
    }

    private func askCloudWarning(trashItems: [URL], immediate: [URL]) throws {
        let settings = runtime.settings
        let provider = services.ubiquity
        if let warning = CloudRemovalCheck.warning(for: trashItems, operation: .moveToTrash, settings: settings, provider: provider)
            ?? CloudRemovalCheck.warning(for: immediate, operation: .deletePermanently, settings: settings, provider: provider) {
            let answer = try runtime.ask(OperationQuestion(.cloudRemoval(warning), items: trashItems + immediate))
            guard answer.choice == warning.confirmChoice else { throw CancellationError() }
        }
    }

    private func trash(_ url: URL) throws {
        let name = FileNameCodec.displayName(of: url)
        guard let info = try? runtime.posix.status(path: url.path) else {
            let failure = runtime.makeFailure(ExplorerError(.notFound, url: url), phase: .trash, subject: AttemptSubject(source: url))
            if try runtime.decide(failure).recovery == .cancel { throw CancellationError() }
            failures.append(failure)
            skipped.append(url)
            return
        }
        var unlocked = false
        if info.isUserImmutable {
            let answer = try runtime.ask(OperationQuestion(.lockedItem(name: name, action: .trash), items: [url]))
            guard answer.choice == .continue else {
                skipped.append(url)
                return
            }
            unlocked = lchflags(url.path, info.st_flags & ~UInt32(UF_IMMUTABLE)) == 0
        }
        let originalState = ItemStates.capture(url, services: services)
        var unavailable = false
        let result = try runtime.attempt(AttemptSubject(source: url, isFolder: info.isDirectory, privileged: .setFlags(url, flags: info.st_flags & ~UInt32(UF_IMMUTABLE | SF_IMMUTABLE)))) { _ -> URL? in
            do {
                return try mover.moveToTrash(url)
            } catch let error as ExplorerError where error.kind == .trashUnavailable {
                unavailable = true
                return nil
            }
        }
        switch result {
        case .done(let trashed?):
            if unlocked { _ = lchflags(trashed.path, info.st_flags) }
            affected.append(trashed)
            undoItems.append(UndoRecord.Item(before: .path(originalState), after: .trash(ItemStates.capture(trashed, services: services))))
            runtime.advance(items: 1, current: name)
        case .done(nil) where unavailable:
            // OPS-078: the volume has no Trash.
            let answer = try runtime.ask(OperationQuestion(.trashUnavailable(names: [name], count: 1), items: [url]))
            switch answer.choice {
            case .delete: try deletePermanently(url, askLocked: false)
            case .skip:
                if unlocked { _ = lchflags(url.path, info.st_flags) }
                skipped.append(url)
            default:
                if unlocked { _ = lchflags(url.path, info.st_flags) }
                throw CancellationError()
            }
        case .done(nil):
            skipped.append(url)
        case .elevated:
            // The flags were cleared with administrator rights; try the Trash again.
            runtime.context.noteAdministratorRightsUsed()
            try trash(url)
        case .skipped(let failure):
            if unlocked { _ = lchflags(url.path, info.st_flags) }
            failures.append(failure)
            skipped.append(url)
        }
    }

    private func deletePermanently(_ url: URL, askLocked: Bool) throws {
        let remover = TreeRemover(runtime: runtime)
        var unlock = true
        if askLocked, remover.containsLockedItem(url) {
            let answer = try runtime.ask(OperationQuestion(.lockedItem(name: FileNameCodec.displayName(of: url), action: .delete), items: [url]))
            guard answer.choice == .continue else {
                skipped.append(url)
                return
            }
            unlock = true
        }
        let result = try runtime.attempt(AttemptSubject(source: url, privileged: .remove(url))) { _ in
            try remover.remove(url, unlockLocked: unlock)
        }
        switch result {
        case .done, .elevated:
            var entry = JournalEntry(.deleted)
            entry.item = url.path
            runtime.journal?.append(entry)
            deletedCount += 1
            runtime.advance(items: 1, current: FileNameCodec.displayName(of: url))
        case .skipped(let failure):
            failures.append(failure)
            skipped.append(url)
        }
    }
}

/// Delete Permanently (OPS-076, OPS-080, OPS-081): discovers the trees first ("Discovering
/// items…"), then deletes with progress against the discovered total. Never undoable; the
/// command handler always confirms first (D-10).
public struct DeletePermanentlyJob: OperationJob {
    public var items: [URL]
    public let services: OperationServices
    private let id = UUID()

    public init(items: [URL], services: OperationServices) {
        self.items = items
        self.services = services
    }

    public var kind: FileOperationKind { .deletePermanently }

    public var initialProgress: OperationProgress {
        OperationProgress(id: id, kind: kind, phase: .discovering, startedAt: services.now())
    }

    public var involvedVolumeURLs: [URL] { items.map { $0.deletingLastPathComponent() } }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let job = self
        return try await runBlockingJob("delete", context: context) {
            let runtime = JobRuntime(context: context, services: job.services, kind: .deletePermanently, initial: job.initialProgress)
            do {
                try runtime.checkProviderRules(.delete, urls: job.items)
            } catch is CancellationError {
                return OperationOutcome(skippedItems: job.items, wasCancelled: true)
            }
            return try PermanentDeleteWorker(runtime: runtime).delete(job.items)
        }
    }
}

/// Deletes trees permanently with discovery, progress, locked-item questions and the
/// administrator path; shared by Delete Permanently, Empty Trash and Clean for Windows.
struct PermanentDeleteWorker {
    let runtime: JobRuntime

    func delete(_ items: [URL], lockedQuestion: (([URL]) throws -> Bool)? = nil) throws -> OperationOutcome {
        let services = runtime.services
        var skipped: [URL] = []
        var failures: [OperationFailure] = []
        var affected: [URL] = []
        var cancelled = false
        let journal = try? services.journals.create(JournalHeader(
            operationID: runtime.operationID, kind: runtime.kind, createdAt: services.now(), destination: nil,
            sources: items.map { JournalLocation(path: $0.path) }, itemCount: items.count
        ))
        runtime.journal = journal
        let remover = TreeRemover(runtime: runtime)
        do {
            var total = 0
            runtime.reportDiscovering(items: 0, bytes: 0)
            for url in items {
                try runtime.checkpoint()
                total += (try? remover.countItems(url)) ?? 1
                runtime.reportDiscovering(items: total, bytes: 0)
            }
            runtime.context.setStatusDetail(nil)
            runtime.setTotals(items: total, bytes: 0)
            var unlockAll: Bool?
            if let lockedQuestion {
                let locked = items.filter { remover.containsLockedItem($0) }
                if !locked.isEmpty { unlockAll = try lockedQuestion(locked) }
            }
            for url in items {
                try runtime.checkpoint()
                var unlock = unlockAll ?? false
                if unlockAll == nil, remover.containsLockedItem(url) {
                    let answer = try runtime.ask(OperationQuestion(.lockedItem(name: FileNameCodec.displayName(of: url), action: .delete), items: [url]))
                    guard answer.choice == .continue else {
                        skipped.append(url)
                        runtime.journalSkipped(url)
                        continue
                    }
                    unlock = true
                }
                if unlockAll == false, remover.containsLockedItem(url) {
                    skipped.append(url)
                    runtime.journalSkipped(url)
                    continue
                }
                let result = try runtime.attempt(AttemptSubject(source: url, privileged: .remove(url))) { _ in
                    try remover.remove(url, unlockLocked: unlock) { runtime.advance(items: 1) }
                }
                switch result {
                case .done, .elevated:
                    var entry = JournalEntry(.deleted)
                    entry.item = url.path
                    journal?.append(entry)
                    affected.append(url)
                case .skipped(let failure):
                    skipped.append(url)
                    failures.append(failure)
                    runtime.journalFailure(failure)
                }
            }
            journal?.finish(.completed)
        } catch is CancellationError {
            cancelled = true
            journal?.finish(.cancelled)
        } catch let error where simulatedCrash(in: error) != nil {
            throw error
        } catch {
            journal?.finish(.failed)
            throw error
        }
        return OperationOutcome(affectedItems: affected, skippedItems: skipped, failures: failures, wasCancelled: cancelled)
    }
}
