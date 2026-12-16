import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// VIEW-204: external changes of a visible folder update the item views in place; up to 100
/// changed rows animate, a burst (500 files created at once) appears without insert and remove
/// animations, in Details and in the icon layouts. SRCH-020, VIEWS-G286: in Details the rows of a
/// large list follow a change from the identities it names — no node is built per row, streamed
/// search results are inserted batch by batch, the Model's report that the inline rows changed
/// costs nothing while no folder is expanded, and the shown rows always match the snapshot.
@Suite(.limitedConcurrency, .timeLimit(.minutes(3)))
@MainActor
struct LiveUpdateBurstTests {
    private static func names(_ count: Int, prefix: String) -> [String] {
        (0..<count).map { String(format: "%@-%05d.txt", prefix, $0) }
    }

    private func documents(_ fixture: BrowserFixture) -> String { fixture.home + "/Documents" }

    /// Waits until the Documents folder is watched (its changes reach the model).
    private func waitForWatching(_ fixture: BrowserFixture) async throws {
        let folder = documents(fixture)
        try await eventuallyOnMain(timeout: .seconds(30), "the folder is watched") { fixture.fakes.watcher.contentSubscriptionCount(for: folder) > 0 }
    }

    /// Whether the outline's rows show the snapshot's items in its order: every row's item (or
    /// only the rows in `rows`) and the names the visible cells show.
    private func rowsMatchTheSnapshot(_ fixture: BrowserFixture, rows: Range<Int>? = nil) -> Bool {
        guard let details = fixture.details else { return false }
        let snapshot = fixture.tab.contents.snapshot
        guard fixture.outline.numberOfRows == snapshot.count, details.tree.rowCount == snapshot.count else { return false }
        for row in rows ?? 0..<snapshot.count {
            guard (fixture.outline.item(atRow: row) as? DetailsNode)?.itemID == snapshot.id(atRow: row) else { return false }
        }
        let visible = fixture.outline.rows(in: fixture.outline.visibleRect)
        for row in visible.location..<(visible.location + visible.length) {
            guard let cell = fixture.outline.view(atColumn: 0, row: row, makeIfNecessary: false) as? NameCellView else { continue }
            guard cell.item?.id == snapshot.id(atRow: row) else { return false }
        }
        return true
    }

    // MARK: VIEW-204: no animations for bursts

    @Test func detailsAnimatesSmallChangesButNotABurstOfFiveHundredFiles() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(Self.names(20, prefix: "old"), in: "Documents")
        try await fixture.open("Documents")
        let details = try #require(fixture.details)
        try await waitForWatching(fixture)
        let folder = documents(fixture)

        // One new file: inserted in place with the insert animation.
        let animatedBefore = details.animatedUpdateCount
        let single = fixture.fileSystem.addFile(folder + "/new-single.txt")
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [single.url]), in: folder)
        try await eventuallyOnMain(timeout: .seconds(30), "the new file is shown") { fixture.outline.numberOfRows == 21 }
        #expect(details.animatedUpdateCount == animatedBefore + 1)
        #expect(details.lastRowUpdate?.inserted == 1 && details.lastRowUpdate?.animated == true)

        // 500 files created at once: inserted in place, without the insert animation.
        let reloads = details.reloadCount
        let animated = details.animatedUpdateCount
        let burst = Self.names(500, prefix: "burst").map { fixture.fileSystem.addFile(folder + "/" + $0) }
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: burst.map(\.url)), in: folder)
        try await eventuallyOnMain(timeout: .seconds(30), "the burst is shown") { fixture.outline.numberOfRows == 521 }
        await fixture.settle()
        #expect(details.animatedUpdateCount == animated, "a burst of 500 files is not animated")
        #expect(details.reloadCount == reloads, "the burst is inserted in place")
        #expect(details.lastRowUpdate?.animated == false)
        #expect(rowsMatchTheSnapshot(fixture))

        // 500 files deleted at once: removed without the remove animation.
        for name in Self.names(500, prefix: "burst") { fixture.fileSystem.remove(folder + "/" + name) }
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(removed: burst.map(\.url)), in: folder)
        try await eventuallyOnMain(timeout: .seconds(30), "the burst is gone") { fixture.outline.numberOfRows == 21 }
        await fixture.settle()
        #expect(details.animatedUpdateCount == animated)
        #expect(rowsMatchTheSnapshot(fixture))
    }

    @Test func iconsAnimateSmallChangesButNotABurstOfFiveHundredFiles() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(Self.names(20, prefix: "old"), in: "Documents")
        let grid = try await fixture.openGrid("Documents", layout: .largeIcons)
        try await waitForWatching(fixture)
        let folder = documents(fixture)

        let animatedUpdates = grid.incrementalUpdateCount
        let single = fixture.fileSystem.addFile(folder + "/new-single.txt")
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [single.url]), in: folder)
        try await eventuallyOnMain(timeout: .seconds(30), "the new file is shown") { grid.displayedCount(ofSection: 0) == 21 }
        #expect(grid.incrementalUpdateCount == animatedUpdates + 1, "one new item is inserted with the animation")

        let reloads = grid.reloadCount
        let burst = Self.names(500, prefix: "burst").map { fixture.fileSystem.addFile(folder + "/" + $0) }
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: burst.map(\.url)), in: folder)
        try await eventuallyOnMain(timeout: .seconds(30), "the burst is shown") { grid.displayedCount(ofSection: 0) == 521 }
        await fixture.settleGrid()
        #expect(grid.incrementalUpdateCount == animatedUpdates + 1, "a burst of 500 files is not animated")
        #expect(grid.reloadCount > reloads)
    }

    // MARK: VIEW-204, VIEWS-G286: large lists

    @Test func aLargeListAppliesChangesFromTheNamedItemsWithoutANodePerRow() async throws {
        let fixture = try await BrowserFixture.make()
        let folder = documents(fixture)
        let count = 10_000
        for (index, name) in Self.names(count, prefix: "file").enumerated() {
            fixture.fileSystem.addFile(folder + "/" + name)
            if index % 2_000 == 0 { await Task.yield() }
        }
        try await fixture.open("Documents", loadTimeout: .seconds(120))
        await fixture.tab.contents.waitForArrangement()
        await fixture.settle()
        let details = try #require(fixture.details)
        try await eventuallyOnMain(timeout: .seconds(60), "all items are listed") { fixture.outline.numberOfRows == count }
        #expect(!details.tree.isMaterialized)
        #expect(details.tree.nodeCount < 500, "nodes only for the rows shown: \(details.tree.nodeCount)")
        try await waitForWatching(fixture)

        // 300 files created between the others and 300 deleted, in one change: applied in place.
        let reloads = details.reloadCount
        let created = (0..<300).map { fixture.fileSystem.addFile(folder + "/" + String(format: "file-%05d-b.txt", $0 * 30)) }
        let deleted = (0..<300).map { URL(filePath: folder + "/" + String(format: "file-%05d.txt", $0 * 30 + 7)) }
        for url in deleted { fixture.fileSystem.remove(url.path(percentEncoded: false)) }
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: created.map(\.url), removed: deleted), in: folder)
        try await eventuallyOnMain(timeout: .seconds(30), "the change is applied") {
            let snapshot = fixture.tab.contents.snapshot
            return snapshot.contains(created[299].id) && !snapshot.contains(ItemID(url: deleted[299])) && fixture.outline.numberOfRows == count
        }
        await fixture.settle()
        #expect(details.reloadCount == reloads, "applied in place")
        #expect(details.lastRowUpdate?.inserted == 300 && details.lastRowUpdate?.removed == 300)
        #expect(details.lastRowUpdate?.animated == false, "600 changed rows are not animated")
        #expect(details.tree.nodeCount < 500, "still no node per row: \(details.tree.nodeCount)")
        #expect(rowsMatchTheSnapshot(fixture, rows: 0..<200))

        // The rows further down show the right items too.
        details.scroll(toVisible: .item(fixture.tab.contents.snapshot.id(atRow: 6_000)), position: .centered)
        await fixture.settle()
        #expect(rowsMatchTheSnapshot(fixture, rows: 5_900..<6_100))

        // The Model reports that the inline rows changed after every contents change: without
        // an expanded folder the rows stay and nothing reloads (SRCH-020).
        let nodes = details.tree.nodeCount
        details.inlineRowsDidChange()
        #expect(details.reloadCount == reloads)
        #expect(details.tree.nodeCount <= nodes + 50)
    }

    // MARK: SRCH-020: streamed results

    @Test func streamedSearchResultsAreInsertedBatchByBatch() async throws {
        let fixture = try await BrowserFixture.make()
        try await fixture.open("Documents")
        await fixture.tab.search.search("report", commit: true)
        try await eventuallyOnMain(timeout: .seconds(30), "the search runs") { fixture.fakes.search.openStreamCount > 0 }
        let folder = documents(fixture)
        let batches = 8
        let batchSize = 1_000
        var nodesBefore = fixture.details?.tree.nodeCount ?? 0
        for batch in 0..<batches {
            let items = (0..<batchSize).map { offset -> FileItem in
                let index = batch * batchSize + offset
                return FileItem(url: URL(filePath: folder + "/Year \(index % 40)/" + String(format: "report %06d.txt", index)), kind: .file,
                                contentType: .plainText, size: Int64(index % 9_000))
            }
            fixture.fakes.search.send(.added(items.map { .init(item: $0, sources: [.crawler]) }))
            try await eventuallyOnMain(timeout: .seconds(30), "batch \(batch + 1) is listed") {
                fixture.tab.contents.snapshot.count == (batch + 1) * batchSize && !fixture.tab.contents.isArranging
            }
            await fixture.settle()
            let details = try #require(fixture.details)
            // Nodes are made for the rows AppKit prepares around the visible ones, a bounded
            // number per batch whatever the list's size (and at most `maximumKeptNodes` over a
            // long stream), never one per row.
            let nodes = details.tree.nodeCount
            #expect(nodes - nodesBefore < 500, "batch \(batch + 1) made \(nodes - nodesBefore) nodes")
            #expect(nodes <= DetailsViewController.maximumKeptNodes + 500)
            nodesBefore = nodes
            let visible = fixture.outline.rows(in: fixture.outline.visibleRect)
            #expect(rowsMatchTheSnapshot(fixture, rows: visible.location..<(visible.location + visible.length)))
        }
        let details = try #require(fixture.details)
        #expect(details.tree.nodeCount < details.tree.rowCount / 4, "\(details.tree.nodeCount) nodes for \(details.tree.rowCount) rows")
        #expect(!details.tree.isMaterialized)
        #expect(details.incrementalUpdateCount > 0, "batches are inserted in place")
        #expect(details.reloadCount < batches + 2, "not every batch reloads: \(details.reloadCount)")
        fixture.fakes.search.send(.finished(.init(sourcesUsed: [.crawler])))
        fixture.fakes.search.finishStream()
    }

    // MARK: The row arithmetic

    /// The rows `RowChangePlan.flat` removes and inserts turn the old rows into the new ones, for
    /// random changes of a sorted list: added and removed items, and updated items whose sort
    /// value changed (they move) or stayed.
    @Test(arguments: [1, 2, 3, 4, 5, 6, 7, 8]) func flatRowChangesTurnTheOldRowsIntoTheNewOnes(seed: UInt64) {
        var random = SplitMix(seed: seed)
        let folder = "/tmp/rows"
        func item(_ name: String, size: Int64) -> FileItem {
            FileItem(url: URL(filePath: folder + "/" + name), kind: .file, size: size)
        }
        func snapshot(_ items: [FileItem], generation: Int) -> ContentsSnapshot {
            // Sorted by size, then name: an updated size moves the row.
            let table = ItemTable(items)
            let order = (0..<table.count).sorted { lhs, rhs in
                let a = table[lhs], b = table[rhs]
                return a.size != b.size ? (a.size ?? 0) < (b.size ?? 0) : a.name < b.name
            }.map { Int32($0) }
            return ContentsSnapshot(table: table, order: order, groups: [], counts: ContentCounts(visible: order.count, unfiltered: order.count),
                                    generation: generation)
        }
        var items = (0..<300).map { item(String(format: "f%04d", $0), size: Int64(random.next() % 1_000)) }
        let previous = snapshot(items, generation: 1)
        var removed = Set<ItemID>()
        var added = Set<ItemID>()
        var updated = Set<ItemID>()
        for _ in 0..<40 {
            let index = Int(random.next() % UInt64(items.count))
            switch random.next() % 3 {
            case 0:
                let id = items[index].id
                if added.remove(id) == nil { removed.insert(id) }
                updated.remove(id)
                items.remove(at: index)
            case 1:
                let new = item(String(format: "n%04d", random.next() % 10_000), size: Int64(random.next() % 1_000))
                guard !items.contains(where: { $0.id == new.id }) else { continue }
                items.append(new)
                if removed.remove(new.id) == nil { added.insert(new.id) } else { updated.insert(new.id) }
            default:
                let old = items[index]
                items[index] = item(old.name, size: random.next() % 2 == 0 ? (old.size ?? 0) : Int64(random.next() % 1_000))
                if !added.contains(old.id) { updated.insert(old.id) }
            }
        }
        let current = snapshot(items, generation: 2)
        let change = ContentsChange(previous: previous, current: current, removedIDs: removed, addedIDs: added, updatedIDs: updated,
                                    isExternal: true, isCatchUp: false, cause: .itemsChanged)
        guard let plan = RowChangePlan.flat(from: previous, to: current, change: change, limit: 2_048) else {
            Issue.record("no plan for seed \(seed)")
            return
        }
        // Apply the plan to the old rows like the outline does: removals by old row, then
        // insertions by new row.
        var rows = (0..<previous.count).map { previous.id(atRow: $0) }
        for row in plan.removed.reversed() { rows.remove(at: row) }
        for row in plan.inserted { rows.insert(current.id(atRow: row), at: row) }
        #expect(rows == (0..<current.count).map { current.id(atRow: $0) }, "seed \(seed)")
        #expect(plan.removed.count >= removed.count && plan.inserted.count >= added.count)
    }

    @Test func theExpectedRowOfAnUnchangedRowCountsTheChangesBeforeIt() {
        // Old rows 0…5; rows 1 and 3 removed; new rows 0 and 3 inserted.
        let removed = IndexSet([1, 3])
        let inserted = [0, 3]
        #expect(RowChangePlan.expectedRow(ofUnchangedRow: 0, removed: removed, inserted: inserted) == 1)
        #expect(RowChangePlan.expectedRow(ofUnchangedRow: 2, removed: removed, inserted: inserted) == 2)
        #expect(RowChangePlan.expectedRow(ofUnchangedRow: 4, removed: removed, inserted: inserted) == 4)
        #expect(RowChangePlan.expectedRow(ofUnchangedRow: 5, removed: removed, inserted: inserted) == 5)
    }
}

/// A small deterministic random generator (SplitMix64) for reproducible test data.
nonisolated struct SplitMix: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
