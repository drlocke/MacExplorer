import ExplorerCore
import ExplorerOperations
import Foundation

/// The VoiceOver announcements of file operations (A11Y-G021): category `operation`, key = job.
///
/// - Start (low) only when the job still runs after 1 s: "Copying 12 items to Downloads".
/// - Finish (medium): "Copied 12 items to Downloads", "Moved 1 item to the Trash" …; partial
///   results name both counts and the skipped items; nothing done: "No items copied. 1 item was
///   skipped.".
/// - Failure (high): "Copy failed: <reason>"; cancelled (medium): "Copy cancelled".
/// - 25 % milestones only with `accessibility.announceProgress`.
/// Destinations are display names (localized folder names), never paths.
public final class OperationAnnouncements {
    /// The delay of the start announcement (the progress UI appears at the same threshold).
    public static let startDelay: TimeInterval = 1

    private unowned let app: AppModel
    private var startWork: [UUID: ScheduledWork] = [:]
    private var lastMilestone: [UUID: Int] = [:]

    init(app: AppModel) {
        self.app = app
    }

    /// The verb class of an operation kind.
    public nonisolated enum Verb: String, Hashable, Sendable {
        case copy, move, trash, delete, compress, extract, restore, other

        /// The class of a kind.
        public init(_ kind: FileOperationKind) {
            switch kind {
            case .copy, .duplicate: self = .copy
            case .move: self = .move
            case .moveToTrash: self = .trash
            case .deletePermanently, .emptyTrash: self = .delete
            case .compress, .addToArchive: self = .compress
            case .extract: self = .extract
            case .restoreFromTrash: self = .restore
            default: self = .other
            }
        }

        /// The noun of failure and cancel texts ("Copy failed", „Kopieren abgebrochen“).
        public var noun: String {
            switch self {
            case .copy: loc("accessibility.operation.noun.copy")
            case .move: loc("accessibility.operation.noun.move")
            case .trash: loc("accessibility.operation.noun.trash")
            case .delete: loc("accessibility.operation.noun.delete")
            case .compress: loc("accessibility.operation.noun.compress")
            case .extract: loc("accessibility.operation.noun.extract")
            case .restore: loc("accessibility.operation.noun.restore")
            case .other: loc("accessibility.operation.noun.other")
            }
        }
    }

    // MARK: Texts

    /// The start text.
    public nonisolated static func startText(verb: Verb, count: Int, destination: String, source: String) -> String? {
        switch verb {
        case .copy: loc("accessibility.operation.copy.start \(count) \(destination)")
        case .move: loc("accessibility.operation.move.start \(count) \(destination)")
        case .trash: loc("accessibility.operation.trash.start \(count)")
        case .delete: loc("accessibility.operation.delete.start \(count)")
        case .compress: loc("accessibility.operation.compress.start \(count) \(destination)")
        case .extract: loc("accessibility.operation.extract.start \(source)")
        case .restore: loc("accessibility.operation.restore.start \(count)")
        case .other: nil
        }
    }

    /// The finish text of a complete operation.
    public nonisolated static func finishedText(verb: Verb, count: Int, destination: String, source: String) -> String? {
        switch verb {
        case .copy: loc("accessibility.operation.copy.finished \(count) \(destination)")
        case .move: loc("accessibility.operation.move.finished \(count) \(destination)")
        case .trash: loc("accessibility.operation.trash.finished \(count)")
        case .delete: loc("accessibility.operation.delete.finished \(count)")
        case .compress: loc("accessibility.operation.compress.finished \(count) \(destination)")
        case .extract: loc("accessibility.operation.extract.finished \(source)")
        case .restore: loc("accessibility.operation.restore.finished \(count)")
        case .other: nil
        }
    }

    /// The text of a partial result: "Copied 10 of 12 items to Downloads. 2 items were skipped."
    public nonisolated static func partialText(verb: Verb, done: Int, total: Int, skipped: Int, destination: String, locale: Locale = .autoupdatingCurrent) -> String? {
        let skippedText = loc("accessibility.operation.skipped \(skipped)")
        guard done > 0 else {
            let none: String? = switch verb {
            case .copy: loc("accessibility.operation.copy.none")
            case .move: loc("accessibility.operation.move.none")
            case .trash: loc("accessibility.operation.trash.none")
            case .delete: loc("accessibility.operation.delete.none")
            case .compress, .extract, .restore, .other: nil
            }
            return none.map { $0 + " " + skippedText }
        }
        let doneText = done.formatted(.number.locale(locale))
        let totalText = total.formatted(.number.locale(locale))
        let first: String? = switch verb {
        case .copy: loc("accessibility.operation.copy.partial \(doneText) \(totalText) \(destination)")
        case .move: loc("accessibility.operation.move.partial \(doneText) \(totalText) \(destination)")
        case .trash: loc("accessibility.operation.trash.partial \(doneText) \(totalText)")
        case .delete: loc("accessibility.operation.delete.partial \(doneText) \(totalText)")
        case .compress, .extract, .restore, .other: nil
        }
        return first.map { $0 + " " + skippedText }
    }

    /// "Copy failed: <reason>".
    public nonisolated static func failedText(verb: Verb, reason: String) -> String {
        loc("accessibility.operation.failed \(verb.noun) \(reason)")
    }

    /// "Copy cancelled".
    public nonisolated static func cancelledText(verb: Verb) -> String {
        loc("accessibility.operation.cancelled \(verb.noun)")
    }

    /// "Copying to Downloads, 50 percent".
    public nonisolated static func progressText(verb: Verb, destination: String, source: String, percent: Int, locale: Locale = .autoupdatingCurrent) -> String {
        let title: String = switch verb {
        case .copy: loc("accessibility.operation.copy.progressTitle \(destination)")
        case .move: loc("accessibility.operation.move.progressTitle \(destination)")
        case .trash: loc("accessibility.operation.trash.progressTitle")
        case .delete: loc("accessibility.operation.delete.progressTitle")
        case .compress: loc("accessibility.operation.compress.progressTitle \(destination)")
        case .extract: loc("accessibility.operation.extract.progressTitle \(source)")
        case .restore: loc("accessibility.operation.restore.progressTitle")
        case .other: loc("accessibility.operation.other.progressTitle")
        }
        return loc("accessibility.operation.progress \(title) \(percent.formatted(.number.locale(locale)))")
    }

    /// The notification of a long job that finished while the app was inactive (OPS-050).
    public nonisolated static func notificationText(for state: OperationJobState) -> (title: String, body: String)? {
        let verb = Verb(state.progress.kind)
        let title = loc("operation.notification.title")
        let destination = state.progress.destinationName ?? ""
        if let failure = state.failure {
            return (title, failedText(verb: verb, reason: failure.error.message))
        }
        guard let outcome = state.outcome, !outcome.wasCancelled else { return nil }
        let done = max(outcome.createdItems.count, outcome.affectedItems.count)
        let failed = outcome.failures.count + outcome.skippedItems.count
        if done == 0, failed > 0 {
            let body: String = switch verb {
            case .copy: loc("operation.notification.copyFailed \(failed)")
            case .move: loc("operation.notification.moveFailed \(failed)")
            default: loc("operation.notification.failed \(failed)")
            }
            return (title, body)
        }
        let body: String? = switch verb {
        case .copy: loc("operation.notification.copied \(done) \(destination)")
        case .move: loc("operation.notification.moved \(done) \(destination)")
        case .trash: loc("operation.notification.trashed \(done)")
        case .delete: loc("operation.notification.deleted \(done)")
        default: finishedText(verb: verb, count: done, destination: destination, source: state.progress.sourceName ?? "")
        }
        return body.map { (title, $0) }
    }

    // MARK: Events

    private func names(of state: OperationJobState) -> (destination: String, source: String) {
        let destination = state.destinationFolder.map { app.displayName(ofFolder: $0) } ?? state.progress.destinationName ?? ""
        return (destination, state.progress.sourceName ?? "")
    }

    private func announce(_ text: String?, priority: AnnouncementPriority, job: UUID) {
        guard let text else { return }
        app.announcements.announce(Announcement(category: .operation, key: job.uuidString, text: text, priority: priority))
    }

    func jobSubmitted(_ id: UUID) {
        guard startWork[id] == nil else { return }
        startWork[id] = app.scheduler.schedule(after: Self.startDelay) { [weak self] in
            guard let self, let state = self.app.operations.job(id), !state.isFinished, !state.origin.isAutomatic else { return }
            self.startWork[id] = nil
            let names = self.names(of: state)
            let count = state.progress.totalItems ?? state.itemCount
            self.announce(Self.startText(verb: Verb(state.progress.kind), count: count, destination: names.destination, source: names.source),
                          priority: .low, job: id)
        }
    }

    func progressed(_ progress: OperationProgress) {
        guard app.settings[AppSettings.Keys.accessibilityAnnounceProgress], let percent = progress.percentComplete else { return }
        let milestone = percent / 25 * 25
        guard milestone > 0, 100 > milestone, milestone > (lastMilestone[progress.id] ?? 0),
              let state = app.operations.job(progress.id), !state.origin.isAutomatic else { return }
        lastMilestone[progress.id] = milestone
        let names = names(of: state)
        app.announcements.announce(Announcement(
            category: .progress, key: progress.id.uuidString,
            text: Self.progressText(verb: Verb(progress.kind), destination: names.destination, source: names.source, percent: milestone),
            priority: .low
        ))
    }

    /// A job of an automatic rule ended: nothing is announced (RULE-007).
    func forget(_ id: UUID) {
        startWork.removeValue(forKey: id)?.cancel()
        lastMilestone[id] = nil
    }

    func finished(_ state: OperationJobState, outcome: OperationOutcome) {
        startWork.removeValue(forKey: state.id)?.cancel()
        lastMilestone[state.id] = nil
        let verb = Verb(state.progress.kind)
        if outcome.wasCancelled {
            announce(Self.cancelledText(verb: verb), priority: .medium, job: state.id)
            return
        }
        let names = names(of: state)
        let done = max(outcome.createdItems.count, outcome.affectedItems.count, verb == .extract ? 1 : 0)
        let skipped = outcome.skippedItems.count + outcome.failures.count
        if skipped > 0 {
            let total = max(state.progress.totalItems ?? (done + skipped), done + skipped)
            announce(Self.partialText(verb: verb, done: done, total: total, skipped: skipped, destination: names.destination), priority: .medium, job: state.id)
        } else {
            let count = verb == .extract ? 1 : max(done, state.progress.totalItems ?? done)
            announce(Self.finishedText(verb: verb, count: count, destination: names.destination, source: names.source), priority: .medium, job: state.id)
        }
    }

    func failed(_ state: OperationJobState, failure: OperationFailure) {
        startWork.removeValue(forKey: state.id)?.cancel()
        lastMilestone[state.id] = nil
        let verb = Verb(state.progress.kind)
        if failure.error.kind == .cancelled {
            announce(Self.cancelledText(verb: verb), priority: .medium, job: state.id)
        } else {
            announce(Self.failedText(verb: verb, reason: failure.error.message), priority: .high, job: state.id)
        }
    }
}
