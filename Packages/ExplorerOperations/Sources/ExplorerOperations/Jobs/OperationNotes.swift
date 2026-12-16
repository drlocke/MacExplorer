import ExplorerCore
import Foundation

/// A status line of a running job that ExplorerCore's `OperationProgress.Phase` has no case for
/// (OPS-046, OPS-058, OPS-G008, OPS-G016, OPS-G020). The File Operations window shows `text`
/// instead of the phase text while a detail is set.
public enum OperationStatusDetail: Hashable, Sendable {
    /// Discovery is running; the totals found so far ("Discovering items…" with live counts).
    case discovering(items: Int, bytes: Int64)
    /// Cloud placeholders are downloaded before they are copied ("Downloading 1 item from
    /// iCloud Drive…", OPS-058, DEV-066).
    case downloading(itemCount: Int, providerName: String)
    /// The final durability flush of a removable or network destination ("Finishing…", OPS-G008).
    case finishing
    /// "Wait and Copy": waiting until busy sources are stable (OPS-G016).
    case waitingForBusyItems
    /// Waiting for file descriptors of the copy pool ("Waiting…", OPS-G020).
    case waitingForDescriptors

    /// The localized status line.
    public var text: String {
        switch self {
        case .discovering: loc("ops.progress.discovering")
        case .downloading(let count, let provider): loc("ops.progress.downloadingItems \(Int64(count)) \(provider)")
        case .finishing: loc("ops.progress.finishing")
        case .waitingForBusyItems, .waitingForDescriptors: loc("ops.progress.waiting")
        }
    }
}

/// Something the end-of-operation summary (OPS-G034), the status bar or the row reports about a
/// finished job.
public enum OperationNote: Hashable, Sendable {
    /// Items were put into a drop box ("Put 3 items into “Drop Box”.", NAV-G025); the new items
    /// are neither selected nor revealed.
    case putIntoDropBox(count: Int, folderName: String)
    /// "Keep Copy" published a copy of a source that changed while it was copied (OPS-G015).
    case mayBeIncomplete(URL)
    /// A FIFO, socket or device node was skipped (OPS-056).
    case specialFileSkipped(URL)
    /// A corrupt folder was skipped with its contents (OPS-G031).
    case contentsNotCopied(URL)
    /// A rescue copy with zero-filled unreadable ranges (OPS-G033).
    case damagedCopy(URL, damagedBytes: Int64)
    /// An item got another name at the destination (invalid characters replaced, DEV-055).
    case renamed(originalName: String, to: URL)
    /// Part of the job needed administrator rights; it can't be undone (OPS-111).
    case administratorRightsUsed
    /// Items moved to the Trash ("3 items moved to the Trash", DEV-095).
    case movedToTrash(count: Int)
    /// A moved source was kept because it changed while it was copied (OPS-G014).
    case sourceKept(URL)
    /// Items excluded from sync arrived in a cloud domain ("1 item won't be synced by
    /// OneDrive", OPS-G027).
    case notSyncedByProvider(count: Int, providerName: String)

    /// The localized line.
    public var text: String {
        switch self {
        case .putIntoDropBox(let count, let folder):
            return loc("ops.summary.dropBox \(count) \(folder)")
        case .mayBeIncomplete(let url):
            return loc("ops.summary.mayBeIncomplete \(FileNameCodec.displayName(of: url))")
        case .specialFileSkipped(let url):
            return loc("ops.error.specialFile \(FileNameCodec.displayName(of: url))")
        case .contentsNotCopied(let url):
            return loc("ops.summary.contentsNotCopied \(FileNameCodec.displayName(of: url))")
        case .damagedCopy(let url, _):
            return loc("ops.summary.damaged \(FileNameCodec.displayName(of: url))")
        case .renamed(let original, let url):
            return loc("ops.summary.renamed \(original) \(FileNameCodec.displayName(of: url))")
        case .administratorRightsUsed:
            return UndoRecord.administratorRightsNotice
        case .movedToTrash(let count):
            return loc("ops.summary.movedToTrash \(count)")
        case .sourceKept(let url):
            return loc("ops.summary.sourceKept \(FileNameCodec.displayName(of: url))")
        case .notSyncedByProvider(let count, let provider):
            return loc("ops.summary.notSynced \(count) \(provider)")
        }
    }
}

/// An event of the ``FileOperationEngine`` for the File Operations window, the Dock tile and
/// the status bars (OPS-041 … OPS-045). Progress events are throttled to ≤ 10 per second per
/// job; phase changes, submissions and completions are always delivered.
public enum OperationUpdate: Sendable {
    /// A job was submitted (it may wait for admission, OPS-047).
    case submitted(OperationProgress)
    /// A progress snapshot, with the status detail in effect.
    case progress(OperationProgress, detail: OperationStatusDetail?)
    /// The job ended (completely, partially or cancelled).
    case finished(OperationProgress, OperationOutcome)
    /// The job ended with a failure that stopped it.
    case failed(OperationProgress, OperationFailure)

    /// The job the event is about.
    public var jobID: UUID {
        switch self {
        case .submitted(let progress), .progress(let progress, _), .finished(let progress, _), .failed(let progress, _): progress.id
        }
    }
}
