import ExplorerCore
import ExplorerOperations
import Foundation

/// Tag views show tag edits at once (SEARCH-G009): when a job removes a tag from items, their
/// rows leave every shown view of that tag (and the searches inside it) right away instead of
/// waiting for Spotlight (about 2 s); the selection moves on like after any removal. When the
/// job fails or is cancelled the rows come back, and ⌘Z of the edit brings tag and rows back
/// together. Later Spotlight updates of the same items are reconciled idempotently (removing a
/// missing row or adding a present one changes nothing).
final class OptimisticTagEdits {
    /// Rows taken out of one view.
    private struct Removal {
        weak var model: DirectoryModel?
        var items: [FileItem]
    }

    /// The identity of an undo record (its items and date; the action name may change).
    private struct RecordKey: Hashable {
        var items: [UndoRecord.Item]
        var date: Date

        init(_ record: UndoRecord) {
            items = record.items
            date = record.date
        }
    }

    private unowned let app: AppModel
    private var byJob: [UUID: [Removal]] = [:]
    private var byRecord: [RecordKey: [Removal]] = [:]
    /// Undone edits are remembered this long at most.
    static let recordLimit = 50

    init(app: AppModel) {
        self.app = app
    }

    /// A job was submitted for `intent`: rows of items that lose a tag leave the views of it.
    func jobSubmitted(_ id: UUID, intent: FileOperationIntent) {
        guard case .writeProperties(let targets, let changes) = intent else { return }
        let targetIDs = Set(targets.map { ItemID(url: $0) })
        var removals: [Removal] = []
        for model in app.directoryModels.models {
            guard let tag = Self.tag(shownBy: model.location), Self.removes(tag, changes: changes) else { continue }
            let items = targetIDs.compactMap { model.table.index(of: $0) }.sorted().map { model.table[$0] }
            guard !items.isEmpty else { continue }
            model.applyLocalChanges(LocationChangeSet(removed: items.map(\.id)))
            removals.append(Removal(model: model, items: items))
        }
        if !removals.isEmpty { byJob[id] = removals }
    }

    /// The job ended: a failed or cancelled edit gives the rows back; a done one keeps them
    /// until its undo.
    func jobFinished(_ id: UUID, outcome: OperationOutcome?, failure: OperationFailure?) {
        guard let removals = byJob.removeValue(forKey: id) else { return }
        guard failure == nil, let outcome, !outcome.wasCancelled else {
            restore(removals)
            return
        }
        guard let record = outcome.undo else { return }
        byRecord[RecordKey(record)] = removals
        if byRecord.count > Self.recordLimit, let oldest = byRecord.keys.min(by: { $0.date < $1.date }) { byRecord[oldest] = nil }
    }

    /// ⌘Z of a tag edit: its rows come back with the tag.
    func undoWillRun(_ record: UndoRecord) {
        guard let removals = byRecord.removeValue(forKey: RecordKey(record)) else { return }
        restore(removals)
    }

    private func restore(_ removals: [Removal]) {
        for removal in removals {
            removal.model?.applyLocalChanges(LocationChangeSet(added: removal.items))
        }
    }

    /// The tag a view shows: a tag view, or a search inside one.
    private static func tag(shownBy location: Location) -> TagRef? {
        switch location {
        case .tag(let tag): return tag
        case .search(let request):
            if case .tag(let tag) = request.scope { return tag }
            return nil
        default: return nil
        }
    }

    /// Whether the changes take `tag` away from their targets.
    private static func removes(_ tag: TagRef, changes: [PropertyChange]) -> Bool {
        let name = tag.normalizedName
        return changes.contains { change in
            switch change {
            case .removeTags(let names): return names.contains { TagRef(name: $0).normalizedName == name }
            case .tags(let remaining): return !remaining.contains { TagRef(name: $0.name).normalizedName == name }
            case .renameTag(let from, let to): return TagRef(name: from).normalizedName == name && TagRef(name: to.name).normalizedName != name
            default: return false
            }
        }
    }
}
