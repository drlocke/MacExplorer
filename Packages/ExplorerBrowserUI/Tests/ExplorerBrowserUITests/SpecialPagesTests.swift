import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// DEV-001, DEV-106, SRCH-021, SEARCH-G008, SEARCH-G015, Appendix A §5.14–§5.27: This Mac,
/// the page empty states, the menu kinds of special pages and the virtual item icons.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct SpecialPagesTests {
    // MARK: This Mac (DEV-001)

    private func thisMacFixture() async throws -> (BrowserFixture, IconGridViewController) {
        let fixture = try await BrowserFixture.make()
        let root = fixture.root
        var startup = FakeVolumeEvents.volume(name: "Macintosh HD", mountPoint: root + "/Volumes/Macintosh HD", uuid: "BOOT", kind: .startup)
        startup.capacity = VolumeCapacity(total: 1_000_000_000_000, available: 400_000_000_000)
        var archive = FakeVolumeEvents.volume(name: "Archive", mountPoint: root + "/Volumes/Archive", uuid: "ARC")
        archive.capacity = VolumeCapacity(total: 500_000_000_000, available: 20_000_000_000)
        let backup = FakeVolumeEvents.volume(name: "Backup", mountPoint: root + "/Volumes/Backup", uuid: "BAK")
        fixture.fakes.volumes.send(.volumesChanged(.init(volumes: [startup, archive, backup])))
        try await eventuallyOnMain("the volumes are listed") { fixture.app.volumes.volumes.count == 3 }
        try await fixture.open(location: .thisMac)
        // The view resolves after the first listing; the layout may be rebuilt once.
        let ready: @MainActor () -> Bool = {
            let names = Set(fixture.grid?.snapshot.items.map(\.name) ?? [])
            return fixture.tab.resolvedView.resolution != nil && names.isSuperset(of: ["Macintosh HD", "Archive", "Backup", "Desktop"])
                && fixture.tab.directory?.sections.isEmpty == false
        }
        try await eventuallyOnMain("This Mac shows its groups", ready)
        await fixture.settleGrid()
        try await eventuallyOnMain("This Mac stays shown", ready)
        return (fixture, try #require(fixture.grid))
    }

    /// Mounts one more drive while This Mac is shown.
    private func mountUSB(_ fixture: BrowserFixture) -> ItemID {
        let root = fixture.root
        var volumes = fixture.app.volumes.volumes
        volumes.append(FakeVolumeEvents.volume(name: "USB", mountPoint: root + "/Volumes/USB", uuid: "USB"))
        fixture.fakes.volumes.send(.volumesChanged(.init(volumes: volumes)))
        return ItemID(url: URL(filePath: root + "/Volumes/USB", directoryHint: .isDirectory))
    }

    @Test func aNewDriveTileAnimatesIntoItsGroup() async throws {
        let (fixture, grid) = try await thisMacFixture()
        let reloads = grid.reloadCount
        let updates = grid.incrementalUpdateCount
        _ = mountUSB(fixture)
        try await eventuallyOnMain("the drive appears") {
            fixture.fakes.scheduler.advance(by: 0.2)
            return grid.snapshot.items.contains { $0.name == "USB" }
        }
        #expect(grid.incrementalUpdateCount == updates + 1)
        #expect(grid.reloadCount == reloads)
        #expect(grid.lastInsertedIDs.compactMap { id in grid.snapshot.items.first { $0.id == id }?.name } == ["USB"])
        // Detaching it removes the tile in place too.
        fixture.fakes.volumes.send(.volumesChanged(.init(volumes: fixture.app.volumes.volumes.filter { $0.name != "USB" })))
        try await eventuallyOnMain("the drive disappears") {
            fixture.fakes.scheduler.advance(by: 0.2)
            return !grid.snapshot.items.contains { $0.name == "USB" }
        }
        #expect(grid.reloadCount == reloads)
    }

    @Test func withReduceMotionANewDriveTileAppearsWithoutAnimation() async throws {
        let (fixture, grid) = try await thisMacFixture()
        fixture.accessibilitySource.change { $0.reduceMotion = true }
        await fixture.settle()
        let updates = grid.incrementalUpdateCount
        let reloads = grid.reloadCount
        _ = mountUSB(fixture)
        try await eventuallyOnMain("the drive appears") {
            fixture.fakes.scheduler.advance(by: 0.2)
            return grid.snapshot.items.contains { $0.name == "USB" }
        }
        #expect(grid.incrementalUpdateCount == updates)
        #expect(grid.reloadCount > reloads)
    }

    @Test func thisMacOpensInTilesWithItsGroupsInOrder() async throws {
        let (fixture, grid) = try await thisMacFixture()
        #expect(fixture.tab.viewSettings.layout == .tiles)
        #expect(grid.presentation.style == .tiles)
        #expect(grid.groupIDs.first == "value:folders")
        #expect(grid.groupIDs.contains("value:devicesAndDrives"))
    }

    @Test func thisMacKeepsTheProviderOrderWhileSortedByName() async throws {
        let (fixture, grid) = try await thisMacFixture()
        #expect(ProviderOrder.applies(to: fixture.tab))
        let names = grid.snapshot.items.map(\.name)
        let folders = names.prefix { ["Desktop", "Documents", "Downloads", "Music", "Pictures", "Movies"].contains($0) }
        #expect(Array(folders) == ["Desktop", "Documents", "Downloads", "Music", "Pictures", "Movies"])
        let volumes = names.filter { ["Macintosh HD", "Archive", "Backup"].contains($0) }
        #expect(volumes == ["Macintosh HD", "Archive", "Backup"])
        // ⇧-ranges follow the displayed order.
        #expect(grid.displayOrder == grid.snapshot.itemIDs)
        // Another sort applies as chosen.
        fixture.tab.updateView { $0.sort = [ExplorerCore.SortDescriptor(key: .name, ascending: false)] }
        try await eventuallyOnMain { !ProviderOrder.applies(to: fixture.tab) }
        #expect(grid.displayOrder == nil)
    }

    @Test func ejectableVolumesGetAnEjectButton() async throws {
        let (fixture, grid) = try await thisMacFixture()
        let recorder = fixture.record([.driveEject])
        let backupID = try #require(grid.snapshot.items.first { $0.name == "Backup" }?.id)
        let bootID = try #require(grid.snapshot.items.first { $0.name == "Macintosh HD" }?.id)
        let backup = try #require(grid.position(of: backupID).flatMap { grid.view(at: $0) })
        let boot = try #require(grid.position(of: bootID).flatMap { grid.view(at: $0) })
        #expect(boot.ejectButton == nil)
        let button = try #require(backup.ejectButton)
        #expect(button.accessibilityLabel() == LocalizationOverride.$language.withValue(nil) { loc("grid.eject.accessibility \("Backup")") })
        #expect(button.frame.maxX <= backup.bounds.maxX)
        #expect(backup.nameLabel.frame.maxX <= button.frame.minX)
        // The button takes its own clicks.
        #expect(backup.hitTest(backup.convert(NSPoint(x: button.frame.midX, y: button.frame.midY), to: backup.superview)) === button)
        button.performClick(nil)
        try await eventuallyOnMain { recorder.commands == [.driveEject] }
        #expect(recorder.performed.first?.1.clickedItem?.name == "Backup")
    }

    @Test func volumeTilesShowTheirCapacity() async throws {
        let (fixture, grid) = try await thisMacFixture()
        let archive = try #require(grid.snapshot.items.first { $0.name == "Archive" })
        let lines = LocalizationOverride.$language.withValue("en") { grid.tileLines(for: archive) }
        #expect(lines.capacity?.isLowOnSpace == true)
        #expect(lines.texts.first?.contains("free of") == true)
        withExtendedLifetime(fixture) {}
    }

    @Test func offlineNetworkLocationsShowTheirCachedCapacity() async throws {
        let (fixture, grid) = try await thisMacFixture()
        defer { withExtendedLifetime(fixture) {} }
        let offline = VirtualItems.item(id: VirtualItems.id("mapping", "x"), target: .mount(URL(string: "smb://nas/share")!), name: "share", kind: .folder,
                                        symbolName: "externaldrive.connected.to.line.below", status: .disconnected,
                                        extra: [.totalSize: .size(2_000_000_000_000), .freeSpace: .size(1_500_000_000_000)])
        let capacity = try #require(grid.volumeCapacity(of: offline))
        #expect(capacity.total == 2_000_000_000_000)
        #expect(grid.tileLines(for: offline).capacity?.isLowOnSpace == false)
    }

    @Test func providerOrderReordersInsideGroups() {
        let a = FileItem(url: URL(filePath: "/a"), name: "a", kind: .file), b = FileItem(url: URL(filePath: "/b"), name: "b", kind: .file)
        let c = FileItem(url: URL(filePath: "/c"), name: "c", kind: .file)
        let table = ItemTable([a, b, c])
        let snapshot = ContentsSnapshot(table: table, order: [0, 1, 2], groups: [], counts: ContentCounts(visible: 3), generation: 1)
        let sections = [LocationSection(id: "s", title: "S", itemIDs: [c.id, a.id])]
        let reordered = ProviderOrder.reordered(snapshot, sections: sections)
        #expect(reordered.items.map { $0.name } == ["c", "a", "b"])
        #expect(reordered.row(of: c.id) == 0)
        #expect(ProviderOrder.reordered(snapshot, sections: []).items.map { $0.name } == ["a", "b", "c"])
    }

    // MARK: Content states

    @Test func specialPagesHaveTheirOwnEmptyStates() {
        LocalizationOverride.$language.withValue("en") {
            #expect(BrowserContentState.pageEmptyState(for: .trash)?.content.title == "The Trash is empty.")
            let red = TagRef(name: "Red", color: .red)
            let tag = BrowserContentState.pageEmptyState(for: .tag(red))
            #expect(tag?.content.title == "There are no items with the tag “Red”.")
            #expect(tag?.actions == [.showAllTags, .searchTagInThisMac(red)])
            #expect(ContentStateAction.showAllTags.title() == "Show All Tags")
            #expect(BrowserContentState.pageEmptyState(for: .network)?.actions == [])
            #expect(BrowserContentState.pageEmptyState(for: .libraries)?.actions == [.command(.toolsRestoreDefaultLibraries)])
            #expect(BrowserContentState.pageEmptyState(for: .folder(URL(filePath: "/tmp"))) == nil)
        }
        LocalizationOverride.$language.withValue("de") {
            #expect(BrowserContentState.pageEmptyState(for: .tag(TagRef(name: "Rot")))?.content.title == "Es gibt keine Objekte mit dem Tag „Rot“.")
            #expect(BrowserContentState.pageEmptyState(for: .trash)?.content.title == "Der Papierkorb ist leer.")
            #expect(BrowserContentState.searching(loc("state.searching")).content.title == "Suche läuft\u{00A0}…")
        }
        #expect(BrowserContentState.gathersResults(.gallery))
        #expect(BrowserContentState.gathersResults(.allTags))
        #expect(!BrowserContentState.gathersResults(.trash))
        #expect(BrowserContentState.trashCard.isProblem)
        #expect(BrowserContentState.trashCard.actions == [.openFullDiskAccessSettings, .emptyTrashWithFinder])
    }

    @Test func aRunningSearchShowsSearchingUntilItSettles() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        let controller = try await fixture.open("Documents")
        await fixture.tab.search.search("zebra", commit: true)
        try await eventuallyOnMain("searching") {
            if case .searching = controller.stateView.state { return true }
            return false
        }
        #expect(controller.stateView.emptyStateView?.accessibilityRole() == .busyIndicator)
        fixture.fakes.search.send(.finished(.init()))
        fixture.fakes.search.finishStream()
        try await eventuallyOnMain("no matches after the search settled") {
            if case .noMatches = controller.stateView.state { return true }
            return false
        }
    }

    @Test func theTagSearchQueryQuotesNamesWithSpaces() {
        #expect(BrowserViewController.tagQuery(TagRef(name: "Red")) == "tags:Red")
        #expect(BrowserViewController.tagQuery(TagRef(name: "Big Project")) == "tags:\"Big Project\"")
    }

    // MARK: Menu kinds (Appendix A §5.17 …)

    @Test func itemsOfSpecialPagesOpenTheirOwnMenus() {
        let folder = FileItem(url: URL(filePath: "/Users/alex/Documents", directoryHint: .isDirectory), kind: .folder)
        let file = FileItem(url: URL(filePath: "/Users/alex/a.jpg"), kind: .file, contentType: .jpeg)
        func kind(_ item: FileItem, _ location: Location, role: HomeEntryRole? = nil) -> ContextMenuLayout.TargetKind {
            ItemFacts.targetKind(for: [item], in: location, homeRole: { _ in role })
        }
        #expect(kind(folder, .home, role: .pinned) == .homePinnedFolder)
        #expect(kind(folder, .home, role: .frequent) == .homeFrequentFolder)
        #expect(kind(file, .home, role: .favorite) == .homeFavorite)
        #expect(kind(file, .home, role: .recent) == .homeRecentItem)
        #expect(kind(file, .home, role: .recommended) == .homeRecommended)
        #expect(kind(folder, .thisMac) == .thisMacStandardFolder)
        let mapping = VirtualItems.item(id: VirtualItems.id("mapping", "1"), target: .mount(URL(string: "smb://nas/share")!), name: "share", kind: .folder)
        #expect(kind(mapping, .thisMac) == .savedNetworkLocation)
        let host = VirtualItems.item(id: VirtualItems.id("host", "mini"), target: .location(.networkHost(NetworkHost(name: "mini"))), name: "mini")
        #expect(kind(host, .network) == .networkHost)
        #expect(kind(file, .gallery) == .galleryItem)
        let tag = VirtualItems.item(id: VirtualItems.id("tag", "red"), target: .location(.tag(TagRef(name: "Red"))), name: "Red")
        #expect(kind(tag, .allTags) == .navigationTag)
        #expect(ItemFacts.targetKind(for: [], in: .trash) == .trashBackground)
    }

    // MARK: Virtual item icons

    @Test func virtualItemsDrawTheirSymbolAndOtherRequestsGoToTheBase() async {
        let base = SolidImageProvider()
        let provider = VirtualItemImageProvider(base: base)
        let host = VirtualItems.item(id: VirtualItems.id("host", "mini"), target: nil, name: "mini", symbolName: "macmini", status: .connected)
        let request = ItemIconContent(item: host, iconSize: 48).iconRequest(scale: 2, appearance: .light)
        #expect(VirtualItemImageProvider.isVirtual(request))
        #expect(VirtualItemImageProvider.symbol(of: request)?.name == "macmini")
        #expect(VirtualItemImageProvider.symbol(of: request)?.status == .connected)
        #expect(VirtualItemImageProvider.style(of: request) == .symbol("macmini"))
        let library = VirtualItems.item(id: VirtualItems.id("library", "pictures"), target: .location(.library(LibraryID(rawValue: "pictures"))),
                                        name: "Pictures", symbolName: "photo")
        #expect(VirtualItemImageProvider.style(of: ItemIconContent(item: library, iconSize: 48).iconRequest(scale: 2, appearance: .light)) == .folder(symbol: "photo"))
        let deviceFolder = VirtualItems.item(id: VirtualItems.id("device", "d#DCIM"), target: nil, name: "DCIM", kind: .folder, symbolName: "folder")
        #expect(VirtualItemImageProvider.style(of: ItemIconContent(item: deviceFolder, iconSize: 48).iconRequest(scale: 2, appearance: .light)) == .folder(symbol: nil))
        let deviceFile = VirtualItems.item(id: VirtualItems.id("device", "d#a.jpg"), target: nil, name: "a.jpg", contentType: .jpeg)
        #expect(VirtualItemImageProvider.style(of: ItemIconContent(item: deviceFile, iconSize: 48).iconRequest(scale: 2, appearance: .light)) == .type("public.jpeg"))
        let icon = await provider.icon(for: request)
        #expect(icon?.cgImage.width == 96)
        // Rendered once per size and appearance.
        #expect(provider.placeholderIcon(for: request)?.cgImage === icon?.cgImage)
        let file = IconRequest(url: URL(filePath: "/tmp/a.txt"), kind: .file, pointSize: 48, scale: 2)
        #expect(!VirtualItemImageProvider.isVirtual(file))
        #expect(await provider.icon(for: file)?.cgImage.width == 1)
        let thumbnail = ThumbnailRequest(url: host.url, pointSize: 48)
        #expect(await provider.thumbnail(for: thumbnail) == .unavailable(.noThumbnail))
    }

    // MARK: Ranges

    @Test func rangesFollowTheGivenOrder() {
        let ids = ["a", "b", "c", "d"].map { ItemID(rawValue: $0) }
        #expect(SelectionController.range(in: ids, from: ids[3], to: ids[1]) == [ids[1], ids[2], ids[3]])
        #expect(SelectionController.range(in: ids, from: ItemID(rawValue: "gone"), to: ids[2]) == [ids[2]])
        #expect(SelectionController.range(in: ids, from: ids[0], to: ItemID(rawValue: "gone")) == nil)
    }
}
