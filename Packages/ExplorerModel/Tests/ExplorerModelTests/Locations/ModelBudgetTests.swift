import ExplorerCore
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// VIEWS-G281, VIEWS-G284: which models the budget and memory pressure may discard.
@MainActor
@Suite(.timeLimit(.minutes(3))) struct ModelBudgetTests {
    private let folderA = Location.folderLocation(URL(filePath: "/data/A", directoryHint: .isDirectory))
    private let folderB = Location.folderLocation(URL(filePath: "/data/B", directoryHint: .isDirectory))
    private var search: Location {
        .search(SearchRequest(query: "report", scope: folderA))
    }

    private func make(budget: Int = 1 << 30) -> (DirectoryModelRegistry, FakeLocationProvider, ManualScheduler) {
        let providers = LocationProviderRegistry()
        let provider = FakeLocationProvider { _ in true }
        providers.register(provider, priority: 0)
        let scheduler = ManualScheduler()
        return (DirectoryModelRegistry(providers: providers, scheduler: scheduler, budget: budget), provider, scheduler)
    }

    private func items(_ count: Int, in folder: String) -> [FileItem] {
        (0..<count).map { FileItem.file("/data/\(folder)/f\($0).txt") }
    }

    @Test func modelsThatStillLoadAreNeverDiscarded() throws {
        let (registry, provider, _) = make()
        provider.deliversOnStart = false
        let loading = try #require(registry.acquire(folderA))
        loading.model.setActivity(LocationActivity(tier: .cold))
        try #require(provider.session(for: folderA)).send(.batch(LocationBatch(items: items(50, in: "A"), isFirst: true, isFinal: false)))
        #expect(loading.model.loadState.isLoading)
        #expect(registry.discardBackgroundModels().isEmpty, "a running enumeration keeps its model")
        try #require(provider.session(for: folderA)).send(.batch(LocationBatch(items: [], isFirst: false, isFinal: true)))
        #expect(registry.discardBackgroundModels().map(\.key) == [loading.model.key])
    }

    @Test func searchResultsGoOnlyUnderMemoryPressure() throws {
        let (registry, provider, _) = make()
        provider.itemsByLocation[search.identityKey] = items(100, in: "A")
        let results = try #require(registry.acquire(search))
        results.model.setActivity(LocationActivity(tier: .cold))
        #expect(results.model.isSearchResults)
        registry.budget = 1
        #expect(registry.enforceBudget().isEmpty, "the budget alone never clears search results")
        #expect(registry.enforceBudget(includesSearchResults: true).map(\.key) == [results.model.key])
        #expect(results.model.isDiscarded)
    }

    /// VIEWS-G281, VIEWS-G286: the budget is enforced before a growing model's batch is
    /// admitted, so the use never exceeds it, not a second later.
    @Test func theBudgetIsEnforcedBeforeAModelGrowsPastIt() throws {
        let (registry, provider, scheduler) = make()
        provider.itemsByLocation[folderA.identityKey] = items(300, in: "A")
        let background = try #require(registry.acquire(folderA))
        background.model.setActivity(LocationActivity(tier: .warm))
        provider.deliversOnStart = false
        let foreground = try #require(registry.acquire(folderB))
        foreground.model.setActivity(LocationActivity(tier: .foreground))
        let batch = items(300, in: "B")
        registry.budget = background.model.estimatedBytes * 3 / 2
        // What the tabs see when the batch arrives: the use already includes the new items.
        var seen: [(used: Int, backgroundDiscarded: Bool)] = []
        let token = foreground.model.addObserver { event in
            if case .loaded = event { seen.append((registry.usedBytes, background.model.isDiscarded)) }
        }
        defer { token.cancel() }
        let before = registry.budgetCheckCount
        try #require(provider.session(for: folderB)).sendItems(batch)
        let first = try #require(seen.first)
        #expect(first.backgroundDiscarded, "the background model went before the batch was admitted")
        #expect(first.used <= registry.budget, "used \(first.used) of \(registry.budget) bytes when the batch arrived")
        #expect(registry.budgetCheckCount > before)
        #expect(!foreground.model.isDiscarded && foreground.model.table.count == 300)
        scheduler.advance(by: DirectoryModelRegistry.budgetCheckDelay)
        #expect(!foreground.model.isDiscarded, "the foreground model is never discarded")
    }

    /// A background model that grows past the budget by itself (a change in a folder no tab
    /// shows) is not discarded while it delivers its event, but by the follow-up check.
    @Test func aBackgroundModelThatGrowsByItselfGoesInTheFollowUpCheck() throws {
        let (registry, provider, scheduler) = make()
        provider.itemsByLocation[folderA.identityKey] = items(50, in: "A")
        let background = try #require(registry.acquire(folderA))
        background.model.setActivity(LocationActivity(tier: .warm))
        registry.budget = background.model.estimatedBytes + 64
        var discardedDuringEvent = false
        let token = background.model.addObserver { event in
            if case .changed = event { discardedDuringEvent = background.model.isDiscarded }
        }
        defer { token.cancel() }
        let added = items(200, in: "A").suffix(150)
        try #require(provider.session(for: folderA)).send(.changes(LocationChangeSet(added: Array(added))))
        #expect(!discardedDuringEvent && background.model.table.count == 200, "the change is delivered in full")
        scheduler.advance(by: DirectoryModelRegistry.budgetCheckDelay)
        #expect(background.model.isDiscarded, "the follow-up check frees the budget")
        #expect(registry.usedBytes <= registry.budget)
    }

    /// The scaled scenario of VIEWS-G286 ("20 × 100k models under the cap"): six folders of
    /// 3,000 items, large enough for the off-main batch path, open one after another under a
    /// budget of three of their models. The use seen at every batch never exceeds the budget
    /// by more than 10 %.
    @Test func loadingFoldersOneAfterAnotherNeverExceedTheBudget() async throws {
        let (registry, provider, scheduler) = make()
        provider.deliversOnStart = false
        let folders = (0..<6).map { Location.folderLocation(URL(filePath: "/data/F\($0)", directoryHint: .isDirectory)) }
        var leases: [DirectoryModelLease] = []
        var peak = 0
        var tokens: [ObserverToken] = []
        defer { tokens.forEach { $0.cancel() } }
        for (index, folder) in folders.enumerated() {
            for lease in leases { lease.model.setActivity(LocationActivity(tier: .warm)) }
            scheduler.advance(by: 1)
            let lease = try #require(registry.acquire(folder))
            lease.model.setActivity(LocationActivity(tier: .foreground))
            tokens.append(lease.model.addObserver { event in
                if case .loaded = event { peak = max(peak, registry.usedBytes) }
            })
            let session = try #require(provider.session(for: folder))
            let all = items(3_000, in: "F\(index)")
            session.send(.batch(LocationBatch(items: Array(all[..<500]), isFirst: true, isFinal: false)))
            for start in stride(from: 500, to: 3_000, by: 500) {
                session.send(.batch(LocationBatch(items: Array(all[start..<(start + 500)]), isFirst: false, isFinal: start + 500 == 3_000)))
            }
            try await eventuallyOnMain(timeout: .seconds(20), "folder \(index) is complete") { lease.model.loadState == .loaded && lease.model.table.count == 3_000 }
            if index == 0 { registry.budget = lease.model.estimatedBytes * 3 }
            leases.append(lease)
        }
        #expect(peak <= Int(Double(registry.budget) * 1.1), "the peak use \(peak) stays within the budget \(registry.budget) + 10 %")
        #expect(registry.usedBytes <= registry.budget)
        #expect(leases.prefix(3).allSatisfy { $0.model.isDiscarded }, "the least recently used models were discarded")
        #expect(leases.last?.model.isDiscarded == false)
    }

    @Test func criticalPressurePausesBackgroundSearchesAndKeepsTheirResults() throws {
        let (registry, provider, _) = make()
        provider.deliversOnStart = false
        let results = try #require(registry.acquire(search))
        results.model.setActivity(LocationActivity(tier: .warm))
        let session = try #require(provider.session(for: search))
        session.send(.batch(LocationBatch(items: items(5, in: "A"), isFirst: true, isFinal: false)))
        #expect(results.model.loadState.isLoading)
        let shown = try #require(registry.acquire(folderB))
        shown.model.setActivity(LocationActivity(tier: .foreground))
        let paused = registry.pauseBackgroundSearches()
        #expect(paused.map(\.key) == [results.model.key])
        #expect(session.calls.contains("stopLoading"))
        #expect(results.model.table.count == 5, "the results found so far stay")
        #expect(registry.pauseBackgroundSearches().isEmpty, "a stopped search is not paused twice")
    }
}

/// VIEWS-G283: a tab whose model was discarded comes back with its selection, focus and scroll
/// position.
@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct DiscardedTabRestoreTests {
    @Test func aDiscardedTabKeepsItsSelectionFocusAndScrollPosition() async throws {
        let fixture = try await ModelFixture.make()
        let items = fixture.files((1...40).map { String(format: "file %02d.txt", $0) }, in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let view = RecordingBrowserViewController()
        tab.browserView = view
        // Like a real view, the recording view loses its scroll position when its rows go.
        let token = tab.contents.addObserver { [weak view] change in
            if change.current.isEmpty { view?.scrollAnchor = nil }
        }
        defer { token.cancel() }
        tab.selection.setSelection([items[20].id, items[21].id], focus: items[21].id, anchor: items[20].id)
        view.scrollAnchor = NavigationHistory.ScrollAnchor(itemID: items[15].id, offset: 4)

        // Another tab becomes active; memory pressure discards the background model.
        let other = window.openTab(at: fixture.location("Downloads"), activate: true)
        try await fixture.waitUntilLoaded(other)
        let model = try #require(tab.directory)
        let discarded = fixture.app.directoryModels.discardBackgroundModels()
        #expect(discarded.contains { $0 === model })
        #expect(model.isDiscarded && tab.contents.snapshot.isEmpty)

        // Activating the tab reloads the folder and restores what the user saw.
        window.select(tab)
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout, "the selection comes back") {
            tab.contents.snapshot.count == 40 && tab.selection.selectedIDs == [items[20].id, items[21].id]
        }
        #expect(tab.selection.focusedID == items[21].id)
        let restored = try #require(view.restoredStates.first { !$0.selection.isEmpty })
        #expect(restored.scrollAnchor == NavigationHistory.ScrollAnchor(itemID: items[15].id, offset: 4), "the scroll position is restored")
        #expect(Set(restored.selection) == [items[20].id, items[21].id])
        #expect(view.restoredStates.last?.scrollAnchor == restored.scrollAnchor, "a restore during loading is applied again with the final order")
    }

    /// A tab of 40 items whose model was discarded while its view showed `file 15` at the top
    /// with `file 20` selected; it was activated again, and the reloaded folder's first batch
    /// (files 10 to 39) was delivered.
    private struct BatchReload {
        let fixture: ModelFixture
        let tab: TabModel
        let view: RowTrackingBrowserView
        let session: FakeLocationSession
        let model: DirectoryModel
        let items: [FileItem]
    }

    private func reloadDiscardedTabInBatches() async throws -> BatchReload {
        let fixture = try await ModelFixture.make()
        let folder = URL(filePath: "/data/Batches", directoryHint: .isDirectory)
        let location = Location.folderLocation(folder)
        let provider = FakeLocationProvider(identifier: "batches") { $0.isSameLocation(as: location) }
        provider.deliversOnStart = false
        fixture.app.locationProviders.register(provider, priority: 1_000)
        let items = (0..<40).map { FileItem.file(folder.appending(component: String(format: "file %02d.txt", $0)).path) }

        let window = try await fixture.openWindow(at: "Documents")
        let tab = window.openTab(at: location, activate: true)
        try await eventuallyOnMain("the session starts") { provider.session(for: location)?.isRunning == true }
        provider.session(for: location)?.sendItems(items)
        try await eventuallyOnMain("the folder is listed") { tab.contents.snapshot.count == 40 }
        let view = RowTrackingBrowserView(tab: tab)
        tab.browserView = view
        tab.selection.setSelection([items[20].id], focus: items[20].id, anchor: items[20].id)
        view.scroll(toTopRowOf: items[15].id)

        let other = window.openTab(at: fixture.location("Downloads"), activate: true)
        try await fixture.waitUntilLoaded(other)
        let model = try #require(tab.directory)
        #expect(fixture.app.directoryModels.discardBackgroundModels().contains { $0 === model })
        #expect(model.isDiscarded && view.topItem == nil, "the view lost its rows with the model")

        window.select(tab)
        try await eventuallyOnMain("the folder reloads") { provider.sessions.count == 2 && provider.sessions[1].isRunning }
        let session = provider.sessions[1]
        session.send(.batch(LocationBatch(items: Array(items[10...]), isFirst: true, isFinal: false)))
        try await eventuallyOnMain("the first batch is shown") { tab.contents.snapshot.count == 30 }
        return BatchReload(fixture: fixture, tab: tab, view: view, session: session, model: model, items: items)
    }

    /// VIEWS-G281 end to end in the model: the reloaded folder arrives in batches. The view
    /// state is restored only after the tab's view shows the batch with the anchor's row (a view
    /// cannot scroll to a row it does not have yet), and later batches that insert rows above
    /// the anchor do not move it: the scroll position is applied again with the final order.
    @Test func aDiscardedTabThatReloadsInBatchesScrollsBackToItsAnchor() async throws {
        let reload = try await reloadDiscardedTabInBatches()
        let (tab, view, items) = (reload.tab, reload.view, reload.items)
        #expect(tab.selection.selectedIDs == [items[20].id], "the selection comes back with the first batch")
        #expect(view.missedAnchors.isEmpty, "the scroll position was restored after the view had the anchor's row")
        #expect(view.topItem == items[15].id)

        // The rest arrives: ten rows are inserted above the anchor, which pushes it down.
        reload.session.send(.batch(LocationBatch(items: Array(items[..<10]), isFirst: false, isFinal: true)))
        try await eventuallyOnMain("the folder is complete") { tab.contents.snapshot.count == 40 && !reload.model.loadState.isLoading }
        #expect(view.topItem == items[15].id, "the final order scrolls back to the anchor, not to \(String(describing: view.topItem))")
        #expect(tab.selection.selectedIDs == [items[20].id])
        #expect(view.missedAnchors.isEmpty)
    }

    /// A large folder reloads in batches that are arranged off the main actor and coalesced:
    /// its model is loaded before the arrangement of the last batches is shown. The restored
    /// scroll position is applied again only once the snapshot shows every item, so the view
    /// ends at the anchor although rows kept arriving above it (the hosted MemoryBudgetE2ETests
    /// ended at `file-003902` instead of `file-006000`).
    @Test func aLargeDiscardedTabEndsAtItsAnchorAfterCoalescedArrangements() async throws {
        let fixture = try await ModelFixture.make()
        let folder = URL(filePath: "/data/Large", directoryHint: .isDirectory)
        let location = Location.folderLocation(folder)
        let provider = FakeLocationProvider(identifier: "large") { $0.isSameLocation(as: location) }
        provider.deliversOnStart = false
        fixture.app.locationProviders.register(provider, priority: 1_000)
        let count = 10_000
        let items = (0..<count).map { FileItem.file(folder.appending(component: String(format: "file-%06d.dat", $0)).path) }
        let anchor = items[6_000]

        let window = try await fixture.openWindow(at: "Documents")
        let tab = window.openTab(at: location, activate: true)
        try await eventuallyOnMain("the session starts") { provider.session(for: location)?.isRunning == true }
        provider.session(for: location)?.sendItems(items)
        try await eventuallyOnMain(timeout: .seconds(20), "the folder is listed") { tab.contents.snapshot.count == count && tab.contents.showsLatestItems }
        let view = RowTrackingBrowserView(tab: tab)
        tab.browserView = view
        tab.selection.setSelection([anchor.id], focus: anchor.id, anchor: anchor.id)
        view.scroll(toTopRowOf: anchor.id)

        let other = window.openTab(at: fixture.location("Downloads"), activate: true)
        try await fixture.waitUntilLoaded(other)
        let model = try #require(tab.directory)
        #expect(fixture.app.directoryModels.discardBackgroundModels().contains { $0 === model })
        window.select(tab)
        try await eventuallyOnMain("the folder reloads") { provider.sessions.count == 2 && provider.sessions[1].isRunning }
        // The listing's order is not the name order (like APFS): a fixed permutation, delivered
        // in batches of 500 without waiting, so later batches queue and merge.
        var order = Array(0..<count)
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        for index in stride(from: count - 1, to: 0, by: -1) {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            order.swapAt(index, Int(state >> 33) % (index + 1))
        }
        let session = provider.sessions[1]
        for start in stride(from: 0, to: count, by: 500) {
            let batch = order[start..<(start + 500)].map { items[$0] }
            session.send(.batch(LocationBatch(items: batch, isFirst: start == 0, isFinal: start + 500 == count)))
        }
        try await eventuallyOnMain(timeout: .seconds(30), "the folder is complete") {
            tab.contents.snapshot.count == count && !model.loadState.isLoading && tab.contents.showsLatestItems
        }
        #expect(tab.selection.selectedIDs == [anchor.id])
        #expect(view.topItem == anchor.id, "the view ends at the anchor, not at \(String(describing: view.topItem))")
    }

    /// A user who selects something else while the folder still loads has moved on: the final
    /// order does not scroll back to the restored position.
    @Test func aSelectionChangeDuringTheReloadKeepsTheUsersPosition() async throws {
        let reload = try await reloadDiscardedTabInBatches()
        let (tab, view, items) = (reload.tab, reload.view, reload.items)
        #expect(view.topItem == items[15].id)
        tab.selection.select(items[30].id)
        reload.session.send(.batch(LocationBatch(items: Array(items[..<10]), isFirst: false, isFinal: true)))
        try await eventuallyOnMain("the folder is complete") { tab.contents.snapshot.count == 40 && !reload.model.loadState.isLoading }
        #expect(view.topItem == items[5].id, "the rows inserted above stay where the view put them")
        #expect(tab.selection.selectedIDs == [items[30].id])
    }
}

/// A browser view that behaves like the real item views where scrolling is concerned: it shows
/// the rows of the last contents change it observed (it observes after the tab, as the views
/// do), it can only scroll to a row it shows, and inserted rows keep its top row index (the
/// clip view keeps its origin), so rows inserted above the top push the top item down.
@MainActor
private final class RowTrackingBrowserView: BrowserViewControlling {
    private(set) var rows: [ItemID]
    private var topRow: Int?
    private var token: ObserverToken?
    /// Restores whose anchor was not shown when they arrived.
    private(set) var missedAnchors: [ItemID] = []

    init(tab: TabModel) {
        rows = tab.contents.snapshot.itemIDs
        topRow = rows.isEmpty ? nil : 0
        token = tab.contents.addObserver { [weak self] change in
            guard let self else { return }
            self.rows = change.current.itemIDs
            if self.rows.isEmpty { self.topRow = nil } else if self.topRow == nil { self.topRow = 0 }
        }
    }

    /// The first visible item.
    var topItem: ItemID? { topRow.flatMap { rows.indices.contains($0) ? rows[$0] : nil } }

    func scroll(toTopRowOf id: ItemID) {
        topRow = rows.firstIndex(of: id)
    }

    var scrollAnchor: NavigationHistory.ScrollAnchor? { topItem.map { NavigationHistory.ScrollAnchor(itemID: $0, offset: 0) } }

    func restore(_ state: NavigationHistory.ViewState) {
        guard let anchor = state.scrollAnchor else { return }
        if let row = rows.firstIndex(of: anchor.itemID) { topRow = row } else { missedAnchors.append(anchor.itemID) }
    }

    func beginRename(of item: ItemID) {}
    func endRename() {}
    func reveal(_ items: [ItemID], selects: Bool, position: ScrollPosition) {}
    func focusItemList() {}
    func sizeColumnsToFit() {}
    var visibleItemIDs: [ItemID] { topItem.map { [$0] } ?? [] }
    func zoom(_ direction: ZoomDirection) {}
    func showContextMenuForFocusedItem() {}
    func invalidateAppearance(of items: Set<ItemID>) {}
}
