import ExplorerCore
import ExplorerModel
import Foundation

/// The rows a data change of an ungrouped list removed and inserted, from the identities the
/// change names (VIEW-204, SRCH-020, GATE-R1): the item views apply a change in O(changes)
/// instead of comparing every row of the old and new snapshots.
///
/// The arrangement is unchanged by a data change (items loaded, added, removed or modified), so
/// every item the change does not name keeps its relative order; an updated item whose sort
/// value changed moved, and it is removed and inserted again.
@MainActor
enum RowChangePlan {
    /// The rows to remove (old rows), the rows to insert (new rows) and the removed rows' keys
    /// (the identities of removed and moved items); `nil` when the change names more than
    /// `limit` items or does not add up (the view reloads then).
    static func flat(from previous: ContentsSnapshot, to current: ContentsSnapshot, change: ContentsChange, limit: Int)
        -> (removed: IndexSet, inserted: IndexSet, removedKeys: [String])? {
        guard abs(current.count - previous.count) <= limit, change.updatedIDs.count <= limit else { return nil }
        let removedIDs = change.removedIDs
        let addedIDs = change.addedIDs
        guard removedIDs.count + addedIDs.count <= limit else { return nil }
        var removed = IndexSet()
        var inserted = IndexSet()
        var removedKeys: [String] = []
        for id in removedIDs {
            guard let row = previous.row(of: id) else { return nil }
            removed.insert(row)
            removedKeys.append(id.rawValue)
        }
        for id in addedIDs {
            guard let row = current.row(of: id) else { return nil }
            inserted.insert(row)
        }
        guard removed.count == removedIDs.count, inserted.count == addedIDs.count,
              previous.count - removed.count + inserted.count == current.count else { return nil }
        var candidates: [(id: ItemID, old: Int, new: Int)] = []
        for id in change.updatedIDs where !removedIDs.contains(id) && !addedIDs.contains(id) {
            guard let old = previous.row(of: id), let new = current.row(of: id) else { continue }
            candidates.append((id, old, new))
        }
        // Updated items whose sort values changed moved: remove and insert them, until every
        // remaining one sits where the others' changes put it.
        var moved = true
        while moved, !candidates.isEmpty {
            moved = false
            let insertedRows = Array(inserted)
            var remaining: [(id: ItemID, old: Int, new: Int)] = []
            for candidate in candidates {
                if expectedRow(ofUnchangedRow: candidate.old, removed: removed, inserted: insertedRows) == candidate.new {
                    remaining.append(candidate)
                } else {
                    removed.insert(candidate.old)
                    inserted.insert(candidate.new)
                    removedKeys.append(candidate.id.rawValue)
                    moved = true
                }
            }
            candidates = remaining
        }
        return (removed, inserted, removedKeys)
    }

    /// The row an unchanged row `old` takes once `removed` rows (old numbers) left and `inserted`
    /// rows (new numbers, ascending) came.
    static func expectedRow(ofUnchangedRow old: Int, removed: IndexSet, inserted: [Int]) -> Int {
        let rank = old - removed.count(in: 0..<old)
        // `inserted[j] - j` rows that stayed precede the j-th inserted row.
        var low = 0
        var high = inserted.count
        while low < high {
            let middle = (low + high) / 2
            if inserted[middle] - middle <= rank { low = middle + 1 } else { high = middle }
        }
        return rank + low
    }
}
