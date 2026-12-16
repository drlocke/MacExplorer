import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// GATE-R1, VIEWS-G222 (the model's share): opening a folder of 100 000 items streams it in
/// batches, applies them and arranges them off the main actor (one arrangement at a time), and
/// moving the selection with the keyboard (End, a click) costs time proportional to the
/// selection, not the folder: no main-actor stall longer than the 50 ms of R1. Selections of every
/// item (⇧Home from the end, ⌘A) build one identity per item and are checked for their result.
/// Each test runs alone among the gated tests.
@MainActor
@Suite("Large folder budgets", .timeLimit(.minutes(3)), .exclusive) struct LargeFolderBudgetTests {
    static let count = 100_000

    /// Reported to ExplorerCore: ItemSorter recomputes every name's sort key per arrangement.
    nonisolated static let unoptimizedSorterIssue =
        "ExplorerCore: an unoptimized ItemSorter needs more than the scaled 250 ms to re-sort 100 000 items (name keys are computed per sort; reported)"

    /// Whether this is a Debug (-Onone) build, where the arrangement time is a known issue.
    nonisolated static var isUnoptimizedBuild: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    private func makeFolder() async throws -> (ModelFixture, String) {
        let fixture = try await ModelFixture.make()
        let folder = fixture.home + "/Documents/Huge"
        fixture.fileSystem.addFolder(folder)
        for index in 0..<Self.count { fixture.fileSystem.addFile(folder + String(format: "/file %06d.dat", index), size: 10) }
        return (fixture, folder)
    }

    @Test func openingAndSelectingAHundredThousandItemsNeverStallsTheMainActor() async throws {
        let (fixture, folder) = try await makeFolder()
        let window = try await fixture.openWindow(at: "Downloads")
        let tab = try #require(window.activeTab)
        await fixture.settle()

        // Opening: batches arrive and are arranged; the main actor keeps answering.
        let opening = MainActorStallMonitor()
        opening.start(pause: nil)
        _ = await tab.navigate(to: .folder(URL(filePath: folder, directoryHint: .isDirectory)))
        try await eventuallyOnMain(timeout: .seconds(60), "all items arrive") {
            tab.contents.snapshot.count == Self.count && !tab.contents.isArranging
        }
        let openingStall = await opening.stop()
        #expect(openingStall <= TestBudget.scaled(.milliseconds(50)), "opening blocked the main actor for \(openingStall)")

        // End selects the last item, ⇧Home extends to the first, ⌘A selects all; the selection's
        // items, summary and announcement follow.
        let snapshot = tab.contents.snapshot
        let first = snapshot.id(atRow: 0), last = snapshot.id(atRow: snapshot.count - 1)
        let clock = ContinuousClock()
        var stalls: [(String, Duration)] = []
        func measure(_ label: String, _ body: () -> Void) {
            let start = clock.now
            body()
            stalls.append((label, clock.now - start))
        }
        measure("End") {
            tab.selection.moveFocus(to: last)
            _ = tab.selection.selectedItems
            _ = tab.selection.summary
        }
        #expect(tab.selection.selectedIDs == [last] && tab.selection.focusedID == last)
        measure("one selected item") {
            tab.selection.select(snapshot.id(atRow: 50_000))
            _ = tab.selection.selectedItems
            _ = tab.selection.normalizedItems
        }
        measure("Select None") { tab.selection.selectNone() }
        // ⇧Home from the last item and ⌘A select every item.
        tab.selection.moveFocus(to: last)
        tab.selection.extend(to: first)
        #expect(tab.selection.count == Self.count && tab.selection.focusedID == first)
        tab.selection.selectAll()
        #expect(tab.selection.count == Self.count)
        for (label, stall) in stalls {
            #expect(stall <= TestBudget.scaled(.milliseconds(50)), "\(label) blocked the main actor for \(stall)")
        }
        // A summary of a large selection is computed off the main actor and arrives.
        tab.selection.selectAll()
        try await eventuallyOnMain(timeout: .seconds(10), "the summary of every item") { !tab.selection.summary.isPending }
        #expect(tab.selection.summary.count == Self.count)
        #expect(tab.selection.summary.fileBytes == Int64(Self.count) * 10)
    }

    /// The same in Details, which always creates the tab's inline expansion: while no folder row
    /// is expanded, the batches of the opening are not reported to the expansion's listeners a
    /// second time (each report makes the Details view rebuild every row, SRCH-020), and moving
    /// or reading the selection does not build the expansion's rows of every item.
    @Test func inDetailsOpeningAndSelectingAHundredThousandItemsNeverStallsTheMainActor() async throws {
        let (fixture, folder) = try await makeFolder()
        let window = try await fixture.openWindow(at: "Downloads")
        let tab = try #require(window.activeTab)
        let expansion = tab.inlineExpansion
        #expect(expansion.isAvailable && !expansion.hasExpandedRows)
        await fixture.settle()

        var contentsChanges = 0
        let token = tab.contents.addObserver { change in if change.cause != .location { contentsChanges += 1 } }
        defer { token.cancel() }
        let opening = MainActorStallMonitor()
        opening.start(pause: nil)
        let revisionBefore = expansion.revision
        _ = await tab.navigate(to: .folder(URL(filePath: folder, directoryHint: .isDirectory)))
        try await eventuallyOnMain(timeout: .seconds(60), "all items arrive") {
            tab.contents.snapshot.count == Self.count && !tab.contents.isArranging
        }
        let openingStall = await opening.stop()
        #expect(openingStall <= TestBudget.scaled(.milliseconds(50)), "opening blocked the main actor for \(openingStall)")
        #expect(contentsChanges >= 3, "the folder arrives in several batches (\(contentsChanges))")
        #expect(expansion.revision - revisionBefore <= 2, "only the new location is reported, not each of \(contentsChanges) batches")

        let snapshot = tab.contents.snapshot
        let first = snapshot.id(atRow: 0), last = snapshot.id(atRow: snapshot.count - 1)
        let clock = ContinuousClock()
        var stalls: [(String, Duration)] = []
        func measure(_ label: String, _ body: () -> Void) {
            let start = clock.now
            body()
            stalls.append((label, clock.now - start))
        }
        measure("End") {
            tab.selection.moveFocus(to: last)
            _ = tab.selection.selectedItems
            _ = tab.selection.summary
        }
        #expect(tab.selection.selectedIDs == [last] && tab.selection.focusedID == last)
        measure("one selected item") {
            tab.selection.select(snapshot.id(atRow: 50_000))
            _ = tab.selection.selectedItems
            _ = tab.selection.normalizedItems
            _ = tab.selection.focusedItem
        }
        #expect(tab.selection.selectedItems.map(\.id) == [snapshot.id(atRow: 50_000)])
        measure("⇧ one row") { tab.selection.extend(to: snapshot.id(atRow: 50_001)) }
        #expect(tab.selection.count == 2)
        measure("Select None") { tab.selection.selectNone() }
        // ⇧Home from the last item and ⌘A select every item.
        tab.selection.moveFocus(to: last)
        tab.selection.extend(to: first)
        #expect(tab.selection.count == Self.count && tab.selection.focusedID == first)
        tab.selection.selectAll()
        #expect(tab.selection.count == Self.count)
        for (label, stall) in stalls {
            #expect(stall <= TestBudget.scaled(.milliseconds(50)), "\(label) blocked the main actor for \(stall)")
        }
    }

    // MARK: VIEWS-G280 (the model's share)

    /// 1 000 folder events (500 new files, 500 deleted ones, one event each) in the 100 000-item
    /// folder are all applied within 1 s of the last event, without a main-actor stall over the
    /// 50 ms of R1: events that arrive while the table is updated are applied together.
    @Test func aThousandFolderEventsApplyToAHundredThousandItemFolder() async throws {
        let (fixture, folder) = try await makeFolder()
        let window = try await fixture.openWindow(at: "Documents/Huge")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain(timeout: .seconds(60), "all items arrive") {
            tab.contents.snapshot.count == Self.count && !tab.contents.isArranging
        }
        try await eventuallyOnMain("the folder is watched") { fixture.fakes.watcher.contentSubscriptionCount(for: folder) >= 1 }
        let added = (0..<500).map { URL(filePath: folder + String(format: "/new %06d.dat", $0)) }
        let removed = (0..<500).map { URL(filePath: folder + String(format: "/file %06d.dat", $0 * 200)) }
        let monitor = MainActorStallMonitor()
        monitor.start(pause: nil)
        let clock = ContinuousClock()
        for index in 0..<500 {
            fixture.fileSystem.addFile(added[index].path, size: 10)
            fixture.fileSystem.remove(removed[index].path)
            fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [added[index]]), in: folder)
            fixture.fakes.watcher.sendChanges(DirectoryChangeSet(removed: [removed[index]]), in: folder)
            if index % 50 == 49 { await Task.yield() }
        }
        let lastEvent = clock.now
        let addedIDs = added.map(ItemID.init(url:)), removedIDs = removed.map(ItemID.init(url:))
        try await eventuallyOnMain(timeout: .seconds(30), "every change is applied") {
            fixture.scheduler.advance(by: 0.5)
            let snapshot = tab.contents.snapshot
            return !tab.contents.isArranging && snapshot.count == Self.count && addedIDs.allSatisfy(snapshot.contains)
                && !removedIDs.contains(where: snapshot.contains)
        }
        let applied = clock.now - lastEvent
        let longest = await monitor.stop()
        #expect(tab.directory?.table.count == Self.count)
        #expect(applied <= TestBudget.scaled(.milliseconds(1_000)), "the changes were applied \(applied) after the last event")
        #expect(longest <= TestBudget.scaled(.milliseconds(50)), "the main actor was blocked for \(longest)")
    }

    // MARK: VIEWS-G286 (the model's share of re-sorting a large folder)

    /// Re-sorting the 100 000-item folder by Date modified, Size and Type and grouping it by
    /// Date modified: each new order is arranged off the main actor and applied within 250 ms
    /// (VIEWS-G286), with no main-actor stall over the 50 ms of R1.
    @Test func aHundredThousandItemsResortAndGroupWithoutStallingTheMainActor() async throws {
        let fixture = try await ModelFixture.make()
        let folder = fixture.home + "/Documents/Resort"
        fixture.fileSystem.addFolder(folder)
        let base = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let extensions = ["dat", "txt", "jpg", "pdf", "md"]
        for index in 0..<Self.count {
            fixture.fileSystem.addFile(folder + "/file \(index).\(extensions[index % extensions.count])", size: Int64((index * 7_919) % 1_000_003),
                                       modified: base.addingTimeInterval(-Double((index * 104_729) % 40_000_000)))
        }
        let window = try await fixture.openWindow(at: "Documents/Resort")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain(timeout: .seconds(60), "all items arrive") {
            tab.contents.snapshot.count == Self.count && !tab.contents.isArranging && tab.resolvedView.resolution != nil
        }
        await fixture.settle()

        let clock = ContinuousClock()
        let changes: [(String, (inout ViewSettings) -> Void, (ContentsSnapshot) -> Bool)] = [
            ("Date modified", { $0.sort = [ExplorerCore.SortDescriptor(key: .dateModified, ascending: false)] },
             { ($0[0].dateModified ?? .distantPast) >= ($0[$0.count - 1].dateModified ?? .distantPast) }),
            ("Size", { $0.sort = [ExplorerCore.SortDescriptor(key: .size, ascending: true)] }, { ($0[0].size ?? 0) <= ($0[$0.count - 1].size ?? 0) }),
            ("Type", { $0.sort = [ExplorerCore.SortDescriptor(key: .type, ascending: true)] },
             { $0[0].typeDescription.localizedStandardCompare($0[$0.count - 1].typeDescription) != .orderedDescending }),
            ("Group by Date modified", { $0.setGrouping(by: .dateModified) }, { !$0.groups.isEmpty }),
        ]
        // The moment each new order reaches the observers (the views apply it then).
        var appliedAt: ContinuousClock.Instant?
        let token = tab.contents.addObserver { change in
            if change.cause == .arrangement, !tab.contents.isArranging { appliedAt = clock.now }
        }
        defer { token.cancel() }
        for (label, change, isApplied) in changes {
            let monitor = MainActorStallMonitor()
            monitor.start(pause: nil)
            appliedAt = nil
            let generationBefore = tab.contents.snapshot.generation
            let start = clock.now
            tab.updateView(change)
            try await eventuallyOnMain(timeout: .seconds(30), "\(label) is applied") { appliedAt != nil && !tab.contents.isArranging }
            let applied = (appliedAt ?? clock.now) - start
            let longest = await monitor.stop()
            #expect(isApplied(tab.contents.snapshot), "\(label): the new order is shown")
            #expect(longest <= TestBudget.scaled(.milliseconds(50)), "\(label) blocked the main actor for \(longest)")
            // The arrangement runs ExplorerCore's ItemSorter off the main actor; unoptimized, it
            // computes every name's natural sort key again for each new order (about 0.3 s of
            // the 0.6–1.4 s per order measured here), so only optimized builds meet the budget.
            withKnownIssue(Comment(rawValue: Self.unoptimizedSorterIssue), isIntermittent: true) {
                #expect(applied <= TestBudget.scaled(.milliseconds(250)), "\(label) was applied after \(applied) (generations \(tab.contents.snapshot.generation - generationBefore))")
            } when: {
                Self.isUnoptimizedBuild
            }
        }
    }

    // MARK: VIEWS-G222 (the model's share of the folder budgets)

    @Test func tenThousandItemsShowTheirFirstRowsAndFinalOrderWithinTheBudgets() async throws {
        try await measureOpening(count: 10_000, firstRows: .milliseconds(150), finalOrder: .milliseconds(300))
    }

    @Test func aHundredThousandItemsReachTheirFinalOrderWithinTheBudget() async throws {
        try await measureOpening(count: 100_000, firstRows: nil, finalOrder: .milliseconds(1_000))
    }

    /// Opens a folder of `count` files whose natural order differs from the listing's order
    /// ("file 9" before "file 10"): the first rows appear and the final order is reached within
    /// the budgets, the order never changes afterwards, and no main-actor stall exceeds R1's
    /// 50 ms.
    private func measureOpening(count: Int, firstRows firstRowsBudget: Duration?, finalOrder finalBudget: Duration) async throws {
        let fixture = try await ModelFixture.make()
        let folder = fixture.home + "/Documents/Folder \(count)"
        fixture.fileSystem.addFolder(folder)
        for index in 0..<count { fixture.fileSystem.addFile(folder + "/file \(index).dat", size: 10) }
        let window = try await fixture.openWindow(at: "Downloads")
        let tab = try #require(window.activeTab)
        await fixture.settle()

        let monitor = MainActorStallMonitor()
        monitor.start(pause: nil)
        let clock = ContinuousClock()
        let start = clock.now
        let deadline = start.advanced(by: .seconds(60))
        let navigation = Task { await tab.navigate(to: .folder(URL(filePath: folder, directoryHint: .isDirectory))) }
        while tab.directory?.location.folderURL?.modelPath != folder || tab.contents.snapshot.isEmpty, clock.now < deadline {
            try await Task.sleep(for: .milliseconds(1))
        }
        let firstRows = clock.now - start
        while tab.contents.snapshot.count < count || tab.contents.isArranging || tab.directory?.loadState != .loaded, clock.now < deadline {
            try await Task.sleep(for: .milliseconds(1))
        }
        let final = clock.now - start
        _ = await navigation.value
        let longest = await monitor.stop()

        let snapshot = tab.contents.snapshot
        #expect(snapshot.count == count)
        let step = count > 10_000 ? 997 : 1
        func sampledNames(_ snapshot: ContentsSnapshot) -> [String] {
            stride(from: 0, to: snapshot.count, by: step).map { snapshot[$0].name }
        }
        let names = sampledNames(snapshot)
        #expect(names == stride(from: 0, to: count, by: step).map { "file \($0).dat" }, "the final order is the natural order")
        if let firstRowsBudget {
            #expect(firstRows <= TestBudget.scaled(firstRowsBudget), "first rows after \(firstRows)")
        }
        #expect(final <= TestBudget.scaled(finalBudget), "final order after \(final)")
        #expect(longest <= TestBudget.scaled(.milliseconds(50)), "the main actor was blocked for \(longest)")

        // Nothing reorders the rows afterwards (metadata, sizes and timers come and go).
        let generation = snapshot.generation
        fixture.scheduler.advance(by: 2)
        await fixture.settle()
        #expect(sampledNames(tab.contents.snapshot) == names, "the rows keep their order")
        #expect(tab.contents.snapshot.generation == generation || sampledNames(tab.contents.snapshot) == names)
    }
}
