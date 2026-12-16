import ExplorerCore
import ExplorerFileSystem
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// A directory model over a scriptable provider (unit tests of contents, selection, rename).
@MainActor
struct ContentsHarness {
    let scheduler = ManualScheduler()
    let provider: FakeLocationProvider
    let model: DirectoryModel
    let contents: FolderContents
    let location = Location.folder(URL(filePath: "/Test/Folder", directoryHint: .isDirectory))

    init(items: [FileItem] = [], deliversOnStart: Bool = true, settings: ArrangementSettings = ArrangementSettings()) {
        provider = FakeLocationProvider(identifier: "test", capabilities: .folder(URL(filePath: "/Test/Folder"))) { _ in true }
        provider.deliversOnStart = deliversOnStart
        provider.itemsByLocation[location.identityKey] = items
        model = DirectoryModel(location: location, key: location.identityKey, provider: provider, configuration: LocationLoadConfiguration(),
                               scheduler: scheduler)
        contents = FolderContents(settings: settings, scheduler: scheduler)
        contents.contextProvider = { ContentsArranger.Context(now: Date(timeIntervalSinceReferenceDate: 800_000_000), locale: Locale(identifier: "en_US")) }
        model.load()
        contents.attach(model)
    }

    var session: FakeLocationSession? { provider.session(for: location) }

    static func file(_ name: String, size: Int64 = 100, modified: Double = 0, flags: ItemFlags = [], kind: ItemKind = .file) -> FileItem {
        FileItem(url: URL(filePath: "/Test/Folder/" + name), kind: kind, typeDescription: kind == .folder ? "Folder" : "Document",
                 size: kind == .folder ? nil : size,
                 dateModified: Date(timeIntervalSinceReferenceDate: 800_000_000 - modified), flags: flags)
    }

    static func id(_ name: String) -> ItemID { ItemID(url: URL(filePath: "/Test/Folder/" + name)) }

    var names: [String] { contents.snapshot.items.map(\.name) }
}

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct FolderContentsTests {
    // MARK: VIEW-045

    @Test func everyLayoutReadsTheSameSortedSnapshot() {
        let harness = ContentsHarness(items: [
            ContentsHarness.file("b.txt", size: 300), ContentsHarness.file("a.txt", size: 100), ContentsHarness.file("c.txt", size: 200),
            ContentsHarness.file("Folder", kind: .folder),
        ])
        #expect(harness.names == ["Folder", "a.txt", "b.txt", "c.txt"])
        harness.contents.settings.sort = [ExplorerCore.SortDescriptor(key: .size, ascending: false)]
        #expect(harness.names == ["Folder", "b.txt", "c.txt", "a.txt"])
        harness.contents.settings.keepsFoldersOnTop = false
        #expect(harness.names.last == "Folder" || harness.names.first == "Folder")
    }

    /// VIEWS-G286: a re-sort or a new grouping shows the same items in another order, so its
    /// change names no shown or hidden item without comparing the snapshots (the views read the
    /// difference on the main thread); a filter change still reports what it hid.
    @Test func aResortNamesNoVisibilityChangeWithoutComparingTheSnapshots() {
        let harness = ContentsHarness(items: [
            ContentsHarness.file("b.txt", size: 300), ContentsHarness.file("a.txt", size: 100), ContentsHarness.file(".hidden", flags: [.hidden]),
        ])
        var changes: [ContentsChange] = []
        let token = harness.contents.addObserver { changes.append($0) }
        defer { token.cancel() }
        harness.contents.settings.sort = [ExplorerCore.SortDescriptor(key: .size, ascending: false)]
        harness.contents.settings.groupBy = .type
        #expect(changes.count == 2 && changes.allSatisfy { $0.cause == .arrangement })
        #expect(changes.allSatisfy { $0.isDifferenceKnown }, "nothing to compare: the same items are shown")
        #expect(changes.allSatisfy { $0.addedIDs.isEmpty && $0.removedIDs.isEmpty })
        #expect(harness.names == ["b.txt", "a.txt"])

        changes.removeAll()
        harness.contents.settings.showsHiddenItems = true
        let shown = changes.last
        #expect(shown?.addedIDs == [ContentsHarness.id(".hidden")], "a hidden item that appears is reported")
        #expect(ArrangementSettings.showSameItems(ArrangementSettings(), ArrangementSettings(sort: [ExplorerCore.SortDescriptor(key: .size)], groupBy: .type)))
        #expect(!ArrangementSettings.showSameItems(ArrangementSettings(), ArrangementSettings(showsHiddenItems: true)))
        #expect(!ArrangementSettings.showSameItems(ArrangementSettings(), ArrangementSettings(kindFilter: [.picture])))
    }

    @Test func groupingProducesGroupsAndCollapsedRowsAreHidden() throws {
        let harness = ContentsHarness(items: [
            ContentsHarness.file("a.txt"), ContentsHarness.file("b.png"), ContentsHarness.file("c.txt"),
        ])
        harness.contents.settings.groupBy = .type
        let groups = harness.contents.snapshot.groups
        #expect(!groups.isEmpty)
        let group = try #require(groups.first)
        harness.contents.collapsedGroups = [group.id]
        #expect(harness.contents.displayedRows.count == harness.contents.snapshot.count - group.count)
    }

    // MARK: DEV-110

    /// Arrange By ▸ Month and Day group by the view's bucket kind instead of the date's own
    /// relative buckets; the tab takes the kind from its resolved view.
    @Test func groupingFollowsTheViewsBucketKind() async throws {
        let day: Double = 86_400
        // 800 000 000 s after 2001-01-01 is 2026-05-08 (UTC); offsets go back in time.
        let harness = ContentsHarness(items: [
            ContentsHarness.file("a.jpg", modified: 0), ContentsHarness.file("b.jpg", modified: day * 1.5),
            ContentsHarness.file("c.jpg", modified: day * 40), ContentsHarness.file("d.jpg", modified: day * 41),
        ])
        harness.contents.settings.groupBy = .dateModified
        harness.contents.settings.groupBucketKind = .month
        let months = harness.contents.snapshot.groups
        #expect(months.count == 2, "\(months.map(\.title))")
        #expect(months.map(\.count) == [2, 2])
        harness.contents.settings.groupBucketKind = .day
        #expect(harness.contents.snapshot.groups.count == 4, "\(harness.contents.snapshot.groups.map(\.title))")

        let fixture = try await ModelFixture.make()
        fixture.files(["x.jpg"], in: "Pictures")
        let window = try await fixture.openWindow(at: "Pictures")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("the view resolves") { tab.resolvedView.resolution != nil }
        tab.updateView { $0.setGrouping(by: .dateModified, bucketKind: .month) }
        #expect(tab.contents.settings.groupBy == .dateModified && tab.contents.settings.groupBucketKind == .month)
        tab.updateView { $0.setGrouping(by: nil) }
        #expect(tab.contents.settings.groupBucketKind == nil, "no grouping, no bucket kind")
    }

    // MARK: VIEW-085

    @Test func hiddenItemsAreFilteredAtSnapshotTimeWithoutReloading() {
        let harness = ContentsHarness(items: [
            ContentsHarness.file(".secret", flags: [.hidden]), ContentsHarness.file("visible.txt"), ContentsHarness.file("flagged", flags: [.hidden]),
        ])
        #expect(harness.names == ["visible.txt"])
        #expect(harness.contents.counts.hidden == 2)
        let reloads = harness.session?.calls.filter { $0.hasPrefix("reload") }.count
        harness.contents.settings.showsHiddenItems = true
        #expect(harness.names.count == 3)
        #expect(harness.session?.calls.filter { $0.hasPrefix("reload") }.count == reloads)
        #expect(harness.contents.counts.visible == 3)
    }

    // MARK: VIEW-065 counts

    @Test func filtersReduceTheCountsAndMarkThemFiltered() {
        let harness = ContentsHarness(items: [ContentsHarness.file("a.txt"), ContentsHarness.file("b.png"), ContentsHarness.file("c.txt")])
        harness.contents.settings.kindFilter = [.picture]
        #expect(harness.contents.counts.visible == 1)
        #expect(harness.contents.counts.unfiltered == 3)
        #expect(harness.contents.counts.isFiltered)
        LocalizationOverride.withLanguage("en") {
            #expect(harness.contents.counts.itemsText == "1 item (filtered)")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(harness.contents.counts.itemsText == "1 Objekt (gefiltert)")
        }
        harness.contents.settings.kindFilter = []
        LocalizationOverride.withLanguage("en") {
            #expect(harness.contents.counts.itemsText == "3 items")
        }
    }

    @Test func refinementPredicatesFilterInMemory() {
        let harness = ContentsHarness(items: [ContentsHarness.file("report 2024.pdf"), ContentsHarness.file("report.pdf")])
        harness.contents.settings.refinement = ItemPredicate(id: "2024") { $0.name.contains("2024") }
        #expect(harness.names == ["report 2024.pdf"])
    }

    // MARK: VIEW-202, VIEWS-G263

    @Test func workingOnItAppearsOnlyAfterThreeHundredMilliseconds() {
        let harness = ContentsHarness(deliversOnStart: false)
        #expect(harness.contents.loadingState == .loading(nil))
        harness.scheduler.advance(by: 0.2)
        #expect(harness.contents.loadingState == .loading(nil))
        harness.scheduler.advance(by: 0.15)
        guard case .loading(let indicator?) = harness.contents.loadingState else {
            Issue.record("expected the indicator")
            return
        }
        LocalizationOverride.withLanguage("en") {
            #expect(loc("loading.workingOnIt") == "Working on it…")
        }
        #expect(indicator.showsProgress)
        #expect(harness.contents.loadingState.showsProgress)
        harness.session?.send(.batch(LocationBatch(items: [ContentsHarness.file("a.txt")], isFirst: true, isFinal: true)))
        #expect(harness.contents.loadingState == .loaded)
    }

    @Test func fastLoadsNeverShowTheIndicator() {
        let harness = ContentsHarness(deliversOnStart: false)
        harness.scheduler.advance(by: 0.1)
        harness.session?.send(.batch(LocationBatch(items: [ContentsHarness.file("a.txt")], isFirst: true, isFinal: true)))
        harness.scheduler.advance(by: 1)
        #expect(harness.contents.loadingState == .loaded)
    }

    @Test func slowVolumesShowWakingAndConnectingTexts() {
        let harness = ContentsHarness(deliversOnStart: false)
        harness.session?.send(.status(.slow(.wakingDisk(volumeName: "Archive"))))
        guard case .loading(let indicator?) = harness.contents.loadingState else {
            Issue.record("expected the waking indicator")
            return
        }
        #expect(indicator.text.contains("Archive"))
        LocalizationOverride.withLanguage("de") {
            #expect(FolderContents.indicator(for: .wakingDisk(volumeName: "Archiv")).text == "Volume „Archiv“ wird aktiviert\u{00A0}…")
            #expect(FolderContents.indicator(for: .connecting(server: "nas")).text == "Verbindung zu „nas“ wird hergestellt\u{00A0}…")
        }
    }

    @Test func stopKeepsDeliveredItems() {
        let harness = ContentsHarness(deliversOnStart: false)
        harness.session?.send(.batch(LocationBatch(items: [ContentsHarness.file("a.txt")], isFirst: true, isFinal: false)))
        #expect(harness.contents.isStreaming)
        harness.model.stopLoading()
        #expect(harness.contents.loadingState == .stopped)
        #expect(harness.names == ["a.txt"])
        #expect(harness.session?.calls.contains("stopLoading") == true)
    }

    @Test func failuresReachTheLoadingState() {
        let harness = ContentsHarness(deliversOnStart: false)
        let failure = LocationFailure(kind: .accessDenied, error: ExplorerError(.accessDenied))
        harness.session?.send(.failed(failure))
        #expect(harness.contents.loadingState == .failed(failure))
    }

    // MARK: Incremental changes

    @Test func changesUpdateTheSnapshotAndReportTheirCause() {
        let harness = ContentsHarness(items: [ContentsHarness.file("a.txt"), ContentsHarness.file("b.txt")])
        var changes: [ContentsChange] = []
        let token = harness.contents.addObserver { changes.append($0) }
        harness.session?.send(.changes(LocationChangeSet(added: [ContentsHarness.file("c.txt")], removed: [ContentsHarness.id("a.txt")])))
        #expect(harness.names == ["b.txt", "c.txt"])
        #expect(changes.last?.addedIDs == [ContentsHarness.id("c.txt")])
        #expect(changes.last?.removedIDs == [ContentsHarness.id("a.txt")])
        #expect(changes.last?.isExternal == true)
        harness.model.noteOwnChanges(to: [ContentsHarness.id("d.txt")])
        harness.session?.send(.changes(LocationChangeSet(added: [ContentsHarness.file("d.txt")])))
        #expect(changes.last?.isExternal == false)
        token.cancel()
    }

    @Test func detailsUpdateItemsInPlaceWithoutReordering() {
        let harness = ContentsHarness(items: [ContentsHarness.file("a.txt"), ContentsHarness.file("b.txt")])
        var causes: [ContentsChange.Cause] = []
        let token = harness.contents.addObserver { causes.append($0.cause) }
        var details = ExplorerFileSystem.ItemDetails()
        details.tags = [FinderTag(name: "Red", color: .red)]
        details.loadedKeys = [.tags]
        harness.model.applyDetails([ContentsHarness.id("b.txt"): details])
        #expect(harness.contents.snapshot.item(withID: ContentsHarness.id("b.txt"))?.tags.first?.name == "Red")
        #expect(causes.last == .values)
        token.cancel()
    }

    // MARK: Large folders (§4.4)

    @Test func largeFoldersArrangeOffTheMainActorWithGenerations() async throws {
        let items = (0..<5_000).map { ContentsHarness.file(String(format: "item %05d.txt", 4_999 - $0)) }
        let harness = ContentsHarness(items: [])
        harness.contents.synchronousLimit = 100
        harness.session?.send(.reset(items, isCatchUp: false))
        // Beyond DirectoryModel.offMainThreshold items the table itself is updated off the main
        // actor too (GATE-R1).
        #expect(harness.model.table.isEmpty, "the reset applies off the main actor")
        try await eventuallyOnMain("the table is updated") { harness.model.table.count == 5_000 }
        harness.contents.settings.sort = [ExplorerCore.SortDescriptor(key: .name, ascending: false)]
        #expect(harness.contents.isArranging, "a new sort supersedes the running arrangement")
        await harness.contents.waitForArrangement()
        #expect(harness.contents.snapshot.count == 5_000)
        #expect(harness.contents.snapshot[0].name == "item 04999.txt")
        #expect(harness.contents.snapshot.generation == harness.contents.generation)
    }

    // MARK: DEV-075 (iCloud Desktop & Documents)

    @Test func aDesktopSyncedWithICloudShowsTheStatusColumn() async throws {
        let fixture = try await ModelFixture.make { fakes, root in
            fakes.cloudRoots.syncedHomeFolders = [URL(filePath: root + "/Users/alex/Desktop", directoryHint: .isDirectory)]
        }
        fixture.files(["Note.txt"], in: "Desktop")
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout, "the synced folders are read") { !fixture.app.iCloudSyncedHomeFolders.isEmpty }
        #expect(fixture.app.isCloudFolder(fixture.url("Desktop")))
        #expect(fixture.app.isCloudFolder(fixture.url("Desktop/Sub")), "the folder's contents count too")
        #expect(!fixture.app.isCloudFolder(fixture.url("Documents")))
        #expect(fixture.app.cloudRoots.isEmpty, "a synced home folder is no cloud root: breadcrumb and navigation pane stay unchanged")
        let window = try await fixture.openWindow(at: "Desktop")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout, "the view resolves") { tab.resolvedView.resolution != nil }
        #expect(tab.viewSettings.layout == .details)
        #expect(tab.viewSettings.columns.map(\.key).contains(.cloudStatus))
    }

    @Test func aDesktopThatIsNotSyncedHasNoStatusColumn() async throws {
        let fixture = try await ModelFixture.make()
        fixture.files(["Note.txt"], in: "Desktop")
        let window = try await fixture.openWindow(at: "Desktop")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout, "the view resolves") { tab.resolvedView.resolution != nil }
        #expect(!fixture.app.isCloudFolder(fixture.url("Desktop")))
        #expect(!tab.viewSettings.columns.map(\.key).contains(.cloudStatus))
        // Turning iCloud Desktop & Documents on in System Settings is picked up on activation.
        fixture.fakes.cloudRoots.syncedHomeFolders = [URL(filePath: fixture.home + "/Desktop", directoryHint: .isDirectory)]
        fixture.app.applicationDidBecomeActive()
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout, "the Status column appears") {
            tab.viewSettings.columns.map(\.key).contains(.cloudStatus)
        }
    }

    @Test func tableStorageIsCompact() {
        let items = (0..<1_000).map { ContentsHarness.file("file\($0).txt") }
        let table = ItemTable(items)
        #expect(table.count == 1_000)
        let descriptions = Set(table.items.map(\.typeDescription))
        #expect(descriptions.count == 1)
        #expect(table.estimatedBytes > 0)
    }

    // MARK: VIEWS-G280 (compact item record, sparse side table)

    /// CHECK VIEWS-G280 item 1: the folder model's items cost at most 256 bytes each, including
    /// the 4-byte projection index and identity bookkeeping of a tab (+ 40 bytes).
    @Test func aHundredThousandItemTableFitsTheBudget() async throws {
        let table = await Task.detached(priority: .userInitiated) {
            let items = (0..<100_000).map { index in
                FileItem(url: URL(filePath: "/Users/alex/Pictures/Holiday 2026/IMG_\(10_000 + index).HEIC"), kind: .file,
                         contentType: .heic, typeDescription: "HEIF Image", size: Int64(2_000_000 + index),
                         dateCreated: Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(index)),
                         dateModified: Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(index)))
            }
            return ItemTable(items)
        }.value
        #expect(table.count == 100_000)
        #expect(table.bytesPerItem + 40 <= 256, "\(table.bytesPerItem) bytes per item")
        #expect(table.estimatedBytes == table.rows.memoryFootprint, "the model's memory estimate is the compact footprint")
        let item = try #require(table.item(withID: ItemID(url: URL(filePath: "/Users/alex/Pictures/Holiday 2026/IMG_60000.HEIC"))))
        #expect(item.size == 2_050_000)
        #expect(table.index(of: item.id) == 50_000)
        #expect(table.id(at: 50_000) == item.id)
    }

    @Test func aDirectoryModelStoresItsItemsCompactly() async throws {
        let items = (0..<2_000).map { ContentsHarness.file("file \($0).txt", size: Int64($0)) }
        let harness = ContentsHarness(items: items)
        try await eventuallyOnMain { harness.contents.snapshot.count == 2_000 }
        let table = harness.model.table
        #expect(table.rows.count == 2_000)
        #expect(harness.model.estimatedBytes >= table.rows.memoryFootprint)
        #expect(harness.model.estimatedBytes < 2_000 * 256, "\(harness.model.estimatedBytes) bytes for 2 000 items")
        #expect(harness.contents.snapshot.item(withID: ContentsHarness.id("file 7.txt")) == items[7], "a row materializes to the stored item")
    }

    @Test func tableChangesKeepTheLoadOrderAndReportWhatChanged() {
        let a = ContentsHarness.file("a.txt"), b = ContentsHarness.file("b.txt"), c = ContentsHarness.file("c.txt")
        let table = ItemTable([a, b, c])
        var renamedB = ContentsHarness.file("b.txt", size: 999)
        renamedB.tags = [FinderTag(name: "Red", color: .red)]
        let change = table.applying(added: [ContentsHarness.file("d.txt")], updated: [renamedB, c], removed: [a.id, ContentsHarness.id("missing")])
        #expect(change.added == [ContentsHarness.id("d.txt")])
        #expect(change.updated == [b.id], "an unchanged item is no update")
        #expect(change.removed == [a.id])
        #expect(change.table.ids == [b.id, c.id, ContentsHarness.id("d.txt")])
        #expect(change.table.item(withID: b.id) == renamedB)

        let replaced = change.table.replacing(with: [ContentsHarness.file("e.txt"), c, renamedB])
        #expect(replaced.removed == [ContentsHarness.id("d.txt")])
        #expect(replaced.added == [ContentsHarness.id("e.txt")])
        #expect(replaced.updated.isEmpty)
        #expect(replaced.table.ids == [b.id, c.id, ContentsHarness.id("e.txt")], "unchanged items keep their load order")
        let duplicated = ItemTable([a, b, ContentsHarness.file("a.txt", size: 5)])
        #expect(duplicated.count == 2)
        #expect(duplicated.item(withID: a.id)?.size == 5, "a later duplicate replaces the earlier row")
    }

    /// CHECK VIEWS-G280 item 2: the side table of extended values keeps at most 5 000 items and
    /// evicts the least recently used.
    @Test func theExtendedValueCacheKeepsFiveThousandItemsLeastRecentlyUsedFirstOut() {
        var cache = ExtendedValueCache()
        #expect(cache.capacity == 5_000)
        let ids = (0..<6_000).map { ContentsHarness.id("file \($0).jpg") }
        for (index, id) in ids.prefix(5_000).enumerated() { cache.store([.dimensions: .string("\(index)")], for: id) }
        #expect(cache.count == 5_000)
        // Item 0 is used again, so items 1…1000 are now the least recently used.
        cache.touch(ids[0])
        for (index, id) in ids.suffix(1_000).enumerated() { cache.store([.dimensions: .string("new \(index)")], for: id) }
        #expect(cache.count == 5_000)
        #expect(cache.value(of: ids[0], key: .dimensions) == .string("0"), "a recently used item stays")
        #expect(cache.value(of: ids[1], key: .dimensions) == nil, "the least recently used item is evicted")
        #expect(cache.value(of: ids[1_000], key: .dimensions) == nil)
        #expect(cache.value(of: ids[1_001], key: .dimensions) == .string("1001"))
        #expect(cache.value(of: ids[5_999], key: .dimensions) == .string("new 999"))
    }
}
