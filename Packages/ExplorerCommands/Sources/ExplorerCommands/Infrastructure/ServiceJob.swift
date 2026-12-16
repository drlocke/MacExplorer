import ExplorerCore
import ExplorerOperations
import Foundation

/// A job of the file operation engine around a service call that is not one of the engine's own
/// jobs (burning a disc, rotating images, creating disk images and converted copies): it gets
/// the engine's progress row, cancellation and the File Operations window like every other long
/// operation (§4.2), and reports the items it created so they are selected afterwards.
///
/// `work` runs off the main actor with a ``Progress`` reporter; it returns the created and the
/// changed items and throws only for failures that end the whole job.
nonisolated struct ServiceJob: OperationJob {
    /// What the work produced.
    struct Result: Sendable {
        var createdItems: [URL] = []
        var affectedItems: [URL] = []
        var failures: [OperationFailure] = []
        /// The undo record the engine registers (Edit ▸ Undo), `nil` for none.
        var undo: UndoRecord?
    }

    /// Reports the progress of the work to the engine (fractions or item counts).
    struct Progress: Sendable {
        let context: any OperationContext
        let base: OperationProgress

        /// Reports a completed fraction 0…1 (`nil`: indeterminate).
        func fraction(_ value: Double?) {
            var snapshot = base
            snapshot.phase = .running
            snapshot.totalItems = ServiceJob.fractionScale
            snapshot.completedItems = Int((min(max(value ?? 0, 0), 1) * Double(ServiceJob.fractionScale)).rounded(.down))
            snapshot.updatedAt = Date()
            context.report(snapshot)
        }

        /// Reports `completed` of `total` items.
        func items(_ completed: Int, of total: Int, current: String? = nil) {
            var snapshot = base
            snapshot.phase = .running
            snapshot.totalItems = total
            snapshot.completedItems = completed
            snapshot.currentItemName = current
            snapshot.updatedAt = Date()
            context.report(snapshot)
        }

        /// Throws when the user cancelled the job; waits while it is paused.
        func checkpoint() async throws {
            try await context.checkpoint()
        }
    }

    /// The item count that represents a fraction in the progress row.
    static let fractionScale = 100

    /// The queue that reads item identities (file-system calls stay off the cooperative pool).
    private static let stateQueue = DispatchQueue(label: "de.macexplorer.commands.serviceJob.itemStates")

    /// The undo record of items the work created (Remove Background, DEV-134): undoing moves
    /// them to the Trash (the engine asks first when they changed since). `nil` without items.
    static func creationUndo(of created: [URL], kind: FileOperationKind, date: Date = Date()) async -> UndoRecord? {
        guard !created.isEmpty else { return nil }
        let states = await withCheckedContinuation { continuation in
            stateQueue.async { continuation.resume(returning: created.map(itemState(of:))) }
        }
        return UndoRecord(kind: kind, items: states.map { UndoRecord.Item(before: .absent, after: .path($0)) }, date: date)
    }

    /// The identity of an item for an undo record (OPS-110): path, volume, file ID where the
    /// volume keeps persistent IDs, size and modification date. Blocking; runs on ``stateQueue``.
    static func itemState(of url: URL) -> UndoRecord.ItemState {
        var state = UndoRecord.ItemState(path: url.standardizedFileURL.path)
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .volumeUUIDStringKey, .volumeSupportsPersistentIDsKey,
                                         .isDirectoryKey]
        guard let values = try? url.resourceValues(forKeys: keys) else { return state }
        if values.isDirectory != true {
            state.size = values.fileSize.map(Int64.init)
            state.modificationDate = values.contentModificationDate
        }
        state.volumeUUID = values.volumeUUIDString
        if values.volumeSupportsPersistentIDs == true, let identifier = try? FileManager.default.attributesOfItem(atPath: state.path)[.systemFileNumber] as? UInt64 {
            state.fileID = identifier
        }
        return state
    }

    let kind: FileOperationKind
    let initialProgress: OperationProgress
    let involvedVolumeURLs: [URL]
    let work: @Sendable (Progress) async throws -> Result

    /// A job.
    ///
    /// - Parameters:
    ///   - kind: The operation kind (title of the progress row).
    ///   - sourceName, destinationName: The names of the progress row ("“Photos” to “Disc”").
    ///   - totalItems: The item count known in advance.
    ///   - volumes: The volumes read and written (volume admission).
    ///   - work: The service call.
    init(kind: FileOperationKind, sourceName: String?, destinationName: String?, totalItems: Int?, volumes: [URL],
         work: @escaping @Sendable (Progress) async throws -> Result) {
        self.kind = kind
        initialProgress = OperationProgress(kind: kind, phase: .discovering, sourceName: sourceName, destinationName: destinationName,
                                            totalItems: totalItems, startedAt: Date())
        involvedVolumeURLs = volumes
        self.work = work
    }

    func run(in context: any OperationContext) async throws -> OperationOutcome {
        var base = initialProgress
        base.id = context.jobID
        do {
            let result = try await work(Progress(context: context, base: base))
            var outcome = OperationOutcome(createdItems: result.createdItems, affectedItems: result.affectedItems, failures: result.failures)
            outcome.undo = result.undo
            return outcome
        } catch is CancellationError {
            return OperationOutcome(wasCancelled: true)
        } catch let error as ExplorerError where error.kind == .cancelled {
            return OperationOutcome(wasCancelled: true)
        }
    }
}
