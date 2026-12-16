import ExplorerCore
import ExplorerModel
import Foundation

/// The provider's order of This Mac (DEV-001): while the page keeps its default sort (Name
/// ascending), the Folders group shows Desktop, Documents, Downloads, Music, Pictures, Movies in
/// that order and Devices and drives shows the startup volume first, then the others by name —
/// the order of the provider's sections — instead of a plain name sort. Any other sort the user
/// chooses applies as it is. The layouts show the reordered snapshot; ⇧-ranges follow it.
@MainActor
enum ProviderOrder {
    /// Whether a tab shows its provider's order.
    static func applies(to tab: TabModel) -> Bool {
        guard tab.location == .thisMac, let sections = tab.directory?.sections, !sections.isEmpty else { return false }
        let sort = tab.viewSettings.sort
        return sort.count == 1 && sort[0].key == .name && sort[0].ascending
    }

    /// The tab's snapshot in the provider's order when it applies, else unchanged.
    static func snapshot(_ snapshot: ContentsSnapshot, for tab: TabModel) -> ContentsSnapshot {
        guard applies(to: tab), let sections = tab.directory?.sections else { return snapshot }
        return reordered(snapshot, sections: sections)
    }

    /// `snapshot` with the rows of every group (or of the whole list) in the order of the
    /// sections' item identities; items the sections do not list keep their relative order
    /// after the listed ones.
    nonisolated static func reordered(_ snapshot: ContentsSnapshot, sections: [LocationSection]) -> ContentsSnapshot {
        var rank: [ItemID: Int] = [:]
        for id in sections.flatMap(\.itemIDs) where rank[id] == nil { rank[id] = rank.count }
        guard !rank.isEmpty, snapshot.count > 1 else { return snapshot }
        let ranges = snapshot.groups.isEmpty ? [0..<snapshot.count] : snapshot.groups.map(\.rows)
        var order = snapshot.order
        for range in ranges where range.count > 1 {
            let rows = Array(range)
            let sorted = rows.enumerated().sorted { lhs, rhs in
                let a = rank[snapshot[lhs.element].id] ?? Int.max, b = rank[snapshot[rhs.element].id] ?? Int.max
                return a != b ? a < b : lhs.offset < rhs.offset
            }
            for (position, entry) in sorted.enumerated() { order[range.lowerBound + position] = snapshot.order[entry.element] }
        }
        guard order != snapshot.order else { return snapshot }
        return ContentsSnapshot(table: snapshot.table, order: order, groups: snapshot.groups, counts: snapshot.counts, generation: snapshot.generation)
    }
}
