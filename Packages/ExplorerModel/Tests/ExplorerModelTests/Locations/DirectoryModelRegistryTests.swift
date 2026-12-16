import ExplorerCore
import ExplorerFileSystem
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

@MainActor
@Suite struct LocationProviderRegistryTests {
    @Test func providersAreAskedByPriorityThenRegistrationOrder() {
        let registry = LocationProviderRegistry()
        let folders = FakeLocationProvider(identifier: "folder") { _ in true }
        let trash = FakeLocationProvider(identifier: "trash", capabilities: LocationCapabilities(canCreateItems: false)) { $0 == .trash }
        let other = FakeLocationProvider(identifier: "other") { $0 == .trash }
        registry.register(folders, priority: 0)
        registry.register(trash)
        registry.register(other)
        #expect(registry.providers.map(\.identifier) == ["trash", "other", "folder"])
        #expect(registry.provider(for: .trash)?.identifier == "trash")
        #expect(registry.provider(for: .thisMac)?.identifier == "folder")
        #expect(registry.capabilities(for: .trash).canCreateItems == false)

        registry.register(FakeLocationProvider(identifier: "trash") { _ in false }, priority: 200)
        #expect(registry.providers.count == 3, "registering an identifier again replaces it")
        #expect(registry.provider(for: .trash)?.identifier == "other")
        registry.unregister(identifier: "other")
        registry.unregister(identifier: "folder")
        #expect(registry.provider(for: .trash) == nil)
        #expect(registry.capabilities(for: .trash) == .none)
    }

    @Test func modelKeysDefaultToTheIdentity() {
        let provider = FakeLocationProvider { _ in true }
        let url = URL(filePath: "/Users/alex/Documents", directoryHint: .isDirectory)
        #expect(provider.modelKey(for: .folderLocation(url)) == Location.folderLocation(url).identityKey)
    }

    @Test func folderCapabilities() {
        let url = URL(filePath: "/Volumes/CD", directoryHint: .isDirectory)
        let writable = LocationCapabilities.folder(url)
        #expect(writable.canCreateItems && writable.canPaste && writable.canRenameItems)
        #expect(writable.pasteDestination == url)
        let readOnly = LocationCapabilities.folder(url, isReadOnly: true)
        #expect(!readOnly.canCreateItems)
        #expect(!readOnly.canRenameItems)
        #expect(!LocationCapabilities.none.supportsSearch)
    }

    @Test func failuresThatRollBack() {
        let error = ExplorerError(.notFound)
        #expect(LocationFailure(kind: .unavailable(remountURL: nil), error: error).rollsBackNavigation)
        #expect(LocationFailure(kind: .ancestorDenied(URL(filePath: "/private")), error: error).rollsBackNavigation)
        #expect(!LocationFailure(kind: .accessDenied, error: error).rollsBackNavigation, "denied folders show a placeholder")
        #expect(!LocationFailure(kind: .privacyDenied, error: error).rollsBackNavigation)
    }
}

@MainActor
@Suite struct DirectoryModelRegistryTests {
    private let folderA = Location.folderLocation(URL(filePath: "/data/A", directoryHint: .isDirectory))
    private let folderB = Location.folderLocation(URL(filePath: "/data/B", directoryHint: .isDirectory))
    private let folderC = Location.folderLocation(URL(filePath: "/data/C", directoryHint: .isDirectory))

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

    // MARK: VIEWS-G281

    @Test func tabsOnTheSameLocationShareOneModel() throws {
        let (registry, provider, _) = make()
        provider.itemsByLocation[folderA.identityKey] = items(3, in: "A")
        let first = try #require(registry.acquire(folderA))
        let second = try #require(registry.acquire(folderA))
        #expect(first.model === second.model)
        #expect(registry.count == 1)
        #expect(registry.leaseCount(of: first.model) == 2)
        #expect(first.model.table.count == 3)
        #expect(first.model.loadState == .loaded)
        #expect(provider.sessions.count == 1)

        first.release()
        first.release()
        #expect(registry.leaseCount(of: second.model) == 1, "release is idempotent")
        second.release()
        #expect(registry.count == 0)
        #expect(provider.session(for: folderA)?.isRunning == false, "the last lease stops the session")
        #expect(registry.existingModel(for: folderA) == nil)
    }

    @Test func noProviderMeansNoModel() {
        let registry = DirectoryModelRegistry(providers: LocationProviderRegistry(), scheduler: ManualScheduler(), budget: 1_000)
        #expect(registry.acquire(folderA) == nil)
    }

    @Test func theBudgetFollowsPhysicalMemory() {
        let megabyte = 1_048_576
        #expect(DirectoryModelRegistry.budget(forPhysicalMemory: 4 << 30) == 128 * megabyte)
        #expect(DirectoryModelRegistry.budget(forPhysicalMemory: 16 << 30) == Int(Double(16 << 30) * 0.02))
        #expect(DirectoryModelRegistry.budget(forPhysicalMemory: 64 << 30) == 512 * megabyte)
    }

    @Test func overBudgetBackgroundModelsAreDiscardedOldestFirstNetworkLast() throws {
        let (registry, provider, scheduler) = make()
        provider.itemsByLocation[folderA.identityKey] = items(200, in: "A")
        provider.itemsByLocation[folderB.identityKey] = items(200, in: "B")
        provider.itemsByLocation[folderC.identityKey] = items(200, in: "C")
        // A promotion refreshes the activation time, so each model is activated before the clock moves.
        let a = try #require(registry.acquire(folderA))
        a.model.setActivity(LocationActivity(tier: .warm))
        scheduler.advance(by: 1)
        let b = try #require(registry.acquire(folderB))
        b.model.setActivity(LocationActivity(tier: .warm))
        scheduler.advance(by: 1)
        let c = try #require(registry.acquire(folderC))
        c.model.setActivity(LocationActivity(tier: .foreground))
        let perModel = a.model.estimatedBytes
        #expect(perModel > 0)

        registry.budget = perModel * 2 + perModel / 2
        let discarded = registry.enforceBudget()
        #expect(discarded.map(\.key) == [a.model.key], "the least recently activated background model goes first")
        #expect(a.model.isDiscarded)
        #expect(a.model.table.isEmpty)
        #expect(a.model.loadState == .idle)
        #expect(!b.model.isDiscarded)

        registry.pin(b.model)
        #expect(registry.discardBackgroundModels().isEmpty, "pinned and foreground models stay")
        registry.unpin(b.model)
        #expect(registry.discardBackgroundModels().map(\.key) == [b.model.key])
        #expect(!c.model.isDiscarded)

        let again = try #require(registry.acquire(folderA))
        #expect(again.model === a.model)
        #expect(!a.model.isDiscarded, "a discarded model reloads when a tab claims it")
        #expect(a.model.table.count == 200)
    }
}

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct DirectoryModelTests {
    private let folder = Location.folderLocation(URL(filePath: "/data/A", directoryHint: .isDirectory))

    private func make() -> (DirectoryModel, FakeLocationProvider, ManualScheduler) {
        let provider = FakeLocationProvider { _ in true }
        provider.deliversOnStart = false
        let scheduler = ManualScheduler()
        let model = DirectoryModel(location: folder, key: folder.identityKey, provider: provider, configuration: LocationLoadConfiguration(), scheduler: scheduler)
        return (model, provider, scheduler)
    }

    // MARK: GATE-R1

    /// Events of large tables are applied off the main actor, in order: the ones that arrive
    /// meanwhile wait, and a table the app changed in the meantime (loaded details of visible
    /// rows) gets the event computed again, keeping both.
    @Test func largeTablesApplyTheirEventsOffTheMainActorInOrder() async throws {
        let (model, provider, _) = make()
        var events: [String] = []
        let token = model.addObserver { event in
            switch event {
            case .loaded(let added, let isFirst, let isFinal): events.append("loaded \(added.count) \(isFirst) \(isFinal)")
            case .changed(let added, _, let removed, _, _): events.append("changed +\(added.count) -\(removed.count)")
            default: break
            }
        }
        defer { token.cancel() }
        model.load()
        let session = try #require(provider.session(for: folder))
        let first = (0..<2_500).map { FileItem.file("/data/A/f\($0).txt") }
        let later = (2_500..<3_000).map { FileItem.file("/data/A/f\($0).txt") }
        session.send(.batch(LocationBatch(items: first, isFirst: true, isFinal: false)))
        #expect(model.table.isEmpty, "a batch beyond \(DirectoryModel.offMainThreshold) items applies off the main actor")
        session.send(.batch(LocationBatch(items: later, isFirst: false, isFinal: true)))
        session.send(.changes(LocationChangeSet(removed: [first[0].id])))
        try await eventuallyOnMain("every event applied") { model.loadState == .loaded && model.table.count == 2_999 }
        #expect(events == ["loaded 2500 true false", "loaded 500 false true", "changed +0 -1"])
        #expect(!model.table.contains(first[0].id))

        // The app changes the table while an event is computed: both survive.
        let added = FileItem.file("/data/A/new.txt")
        session.send(.changes(LocationChangeSet(added: [added])))
        var details = ItemDetails()
        details.tags = [FinderTag(name: "Red", color: .red)]
        details.loadedKeys = [.tags]
        model.applyDetails([first[1].id: details])
        try await eventuallyOnMain("the change applies") { model.table.contains(added.id) }
        #expect(model.item(withID: first[1].id)?.tags.first?.name == "Red", "the details stay")
        #expect(model.table.count == 3_000)
    }

    // MARK: SRCH-020

    /// Batches that wait behind an update of a large table are appended together: the table is
    /// copied once per group, not once per batch, and the observers see one loaded event.
    @Test func batchesThatWaitBehindAnUpdateAreAppendedTogether() async throws {
        let (model, provider, _) = make()
        var events: [String] = []
        let token = model.addObserver { event in
            switch event {
            case .loaded(let added, let isFirst, let isFinal): events.append("loaded \(added.count) \(isFirst) \(isFinal)")
            case .changed(let added, _, let removed, _, _): events.append("changed +\(added.count) -\(removed.count)")
            default: break
            }
        }
        defer { token.cancel() }
        model.load()
        let session = try #require(provider.session(for: folder))
        let first = (0..<2_500).map { FileItem.file("/data/A/f\($0).txt") }
        session.send(.batch(LocationBatch(items: first, isFirst: true, isFinal: false)))
        #expect(model.table.isEmpty, "the first batch applies off the main actor")
        for start in stride(from: 2_500, to: 2_800, by: 100) {
            session.send(.batch(LocationBatch(items: (start..<start + 100).map { FileItem.file("/data/A/f\($0).txt") }, isFirst: false, isFinal: false)))
        }
        // A duplicate of a listed item is no addition.
        session.send(.batch(LocationBatch(items: [first[0]], isFirst: false, isFinal: true)))
        session.send(.changes(LocationChangeSet(removed: [first[1].id])))
        try await eventuallyOnMain("every event applied") { model.loadState == .loaded && model.table.count == 2_799 }
        #expect(events == ["loaded 2500 true false", "loaded 300 false true", "changed +0 -1"])
    }

    // MARK: VIEWS-G280 (bursts of folder events in a large folder)

    /// Change sets that wait behind an update of a large table are applied as one: the table is
    /// copied once for the group, and the result is the one of applying them one by one.
    @Test func changeSetsThatWaitBehindAnUpdateAreAppliedTogether() async throws {
        let (model, provider, _) = make()
        var changedEvents = 0
        let token = model.addObserver { event in
            if case .changed = event { changedEvents += 1 }
        }
        defer { token.cancel() }
        model.load()
        let session = try #require(provider.session(for: folder))
        let items = (0..<3_000).map { FileItem.file("/data/A/f\($0).txt") }
        session.send(.batch(LocationBatch(items: items, isFirst: true, isFinal: true)))
        try await eventuallyOnMain("the folder is listed") { model.loadState == .loaded && model.table.count == 3_000 }
        // A burst of 200 events: each removes one item and adds a new one, a few come back.
        var expected = model.table
        for index in 0..<200 {
            let changes = LocationChangeSet(added: [FileItem.file("/data/A/new\(index).txt")], removed: [items[index * 10].id])
            expected = expected.applying(added: changes.added, updated: changes.updated, removed: changes.removed).table
            session.send(.changes(changes))
        }
        let returning = LocationChangeSet(added: [items[0], items[10]], removed: [ItemID(url: URL(filePath: "/data/A/new5.txt"))])
        expected = expected.applying(added: returning.added, updated: returning.updated, removed: returning.removed).table
        session.send(.changes(returning))
        try await eventuallyOnMain("every change applied") { model.table.count == expected.count && model.table.ids == expected.ids }
        #expect(changedEvents < 50, "the burst is applied in groups, not event by event (\(changedEvents) updates)")
        #expect(model.table.contains(items[0].id) && !model.table.contains(items[20].id))
        #expect(!model.table.contains(ItemID(url: URL(filePath: "/data/A/new5.txt"))) && model.table.contains(ItemID(url: URL(filePath: "/data/A/new199.txt"))))
    }

    /// Merging change sets gives the table of applying them one by one, for random sequences of
    /// additions, updates, removals and returns.
    @Test func mergedChangeSetsHaveTheEffectOfTheSequence() {
        var generator = SeededGenerator(seed: 0x5EED)
        let names = (0..<40).map { "/data/A/item\($0).txt" }
        func item(_ index: Int, size: Int64) -> FileItem { FileItem.file(names[index], size: size) }
        for round in 0..<200 {
            let base = ItemTable((0..<20).map { item($0, size: 1) })
            var sets: [LocationChangeSet] = []
            for _ in 0..<Int.random(in: 2...6, using: &generator) {
                var set = LocationChangeSet()
                for _ in 0..<Int.random(in: 0...5, using: &generator) {
                    let index = Int.random(in: 0..<names.count, using: &generator)
                    switch Int.random(in: 0..<3, using: &generator) {
                    case 0: set.added.append(item(index, size: Int64.random(in: 2...9, using: &generator)))
                    case 1: set.updated.append(item(index, size: Int64.random(in: 2...9, using: &generator)))
                    default: set.removed.append(ItemID(url: URL(filePath: names[index])))
                    }
                }
                sets.append(set)
            }
            var stepwise = base
            for set in sets { stepwise = stepwise.applying(added: set.added, updated: set.updated, removed: set.removed).table }
            let merged = LocationChangeSet.merging(sets)
            let once = base.applying(added: merged.added, updated: merged.updated, removed: merged.removed).table
            #expect(once.ids == stepwise.ids, "round \(round): the load order")
            #expect(once.items == stepwise.items, "round \(round): the items")
        }
        #expect(LocationChangeSet.merging([]).isEmpty)
        #expect(LocationChangeSet.merging([LocationChangeSet(removed: [ItemID(url: URL(filePath: names[0]))], isCatchUp: true)]).isCatchUp)
    }

    @Test func onlyLaterBatchesOfOneLoadMerge() {
        func batch(_ names: [String], first: Bool = false, final: Bool = false) -> LocationEvent {
            .batch(LocationBatch(items: names.map { FileItem.file("/data/A/" + $0) }, isFirst: first, isFinal: final, accessClass: first ? .readOnly : nil))
        }
        func describe(_ event: LocationEvent) -> String {
            switch event {
            case .batch(let batch): "batch \(batch.items.map(\.name).joined(separator: ",")) \(batch.isFirst) \(batch.isFinal) \(batch.accessClass.map { "\($0)" } ?? "-")"
            case .changes: "changes"
            default: "other"
            }
        }
        var queue: [LocationEvent] = [
            batch(["a"], first: true), batch(["b"]), batch(["c"]), .changes(LocationChangeSet(removed: [])), batch(["d"]),
            batch(["e"], final: true), batch(["f"]), batch(["g"], first: true), batch(["h"]),
        ]
        var taken: [String] = []
        while !queue.isEmpty { taken.append(describe(DirectoryModel.takeNextEvent(from: &queue))) }
        #expect(taken == [
            "batch a,b,c true false readOnly", // a first batch takes the later ones that follow it
            "changes", // other events keep their place
            "batch d,e false true -", // merging ends with the final batch
            "batch f false false -",
            "batch g,h true false readOnly", // a new load's first batch starts a new group
        ])
    }

    @Test func batchesChangesAndEvents() throws {
        let (model, provider, _) = make()
        var events: [String] = []
        let token = model.addObserver { event in
            switch event {
            case .loaded(let added, let isFirst, let isFinal): events.append("loaded \(added.count) \(isFirst) \(isFinal)")
            case .changed(let added, let updated, let removed, let isExternal, _): events.append("changed \(added.count) \(updated.count) \(removed.count) \(isExternal)")
            case .stateChanged(let state): events.append("state \(state)")
            default: break
            }
        }
        model.load()
        #expect(model.loadState.isLoading)
        let session = try #require(provider.session(for: folder))
        let a = FileItem.file("/data/A/a.txt")
        let b = FileItem.file("/data/A/b.txt")
        session.send(.batch(LocationBatch(items: [a], isFirst: true, isFinal: false)))
        #expect(model.hasDeliveredBatch)
        session.send(.batch(LocationBatch(items: [b], isFirst: false, isFinal: true)))
        #expect(model.loadState == .loaded)
        #expect(model.table.count == 2)

        model.noteOwnChanges(to: [a.id])
        session.send(.changes(LocationChangeSet(removed: [a.id])))
        let c = FileItem.file("/data/A/c.txt")
        session.send(.changes(LocationChangeSet(added: [c])))
        #expect(events.contains("changed 0 0 1 false"), "own changes are not external")
        #expect(events.contains("changed 1 0 0 true"))
        #expect(model.item(withID: c.id) != nil)
        #expect(model.item(withID: a.id) == nil)
        token.cancel()
    }

    @Test func firstResponseReturnsForEmptyFirstBatches() async throws {
        let (model, provider, _) = make()
        model.load()
        let session = try #require(provider.session(for: folder))
        session.send(.batch(LocationBatch(items: [], isFirst: true, isFinal: false)))
        let state = await model.firstResponse()
        #expect(state.isLoading, "a search page appears before its first hit")
    }

    @Test func stopLoadingKeepsTheItemsAndDiscardFreesThem() throws {
        let (model, provider, _) = make()
        model.load()
        let session = try #require(provider.session(for: folder))
        session.send(.batch(LocationBatch(items: [FileItem.file("/data/A/a.txt")], isFirst: true, isFinal: false)))
        model.stopLoading()
        #expect(model.loadState == .stopped)
        #expect(session.calls.contains("stopLoading"))
        #expect(model.table.count == 1)
        model.storeExtendedValues([ItemID(url: URL(filePath: "/data/A/a.txt")): [.dimensions: .dimensions(width: 1, height: 1)]])
        #expect(model.extendedValue(of: ItemID(url: URL(filePath: "/data/A/a.txt")), key: .dimensions) != nil)
        model.discard()
        #expect(model.isDiscarded)
        #expect(model.extendedValues.count == 0)
        #expect(!session.isRunning)
    }

    @Test func reloadAndActivity() throws {
        let (model, provider, scheduler) = make()
        model.load()
        let session = try #require(provider.session(for: folder))
        model.reload(invalidatingCaches: true)
        #expect(session.calls.last == "reloadInvalidating")
        scheduler.advance(by: 10)
        model.setActivity(LocationActivity(tier: .foreground, isInKeyWindow: true))
        #expect(model.lastActivation == scheduler.now, "a promotion refreshes the activation time")
        #expect(session.activities.last?.tier == .foreground)
        model.setActivity(LocationActivity(tier: .foreground, isInKeyWindow: true))
        #expect(session.activities.filter { $0.tier == .foreground }.count == 1, "unchanged activities are not forwarded")
        model.stop()
        #expect(!session.isRunning)
    }
}

/// A deterministic random number generator (SplitMix64) for reproducible property tests.
private nonisolated struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
