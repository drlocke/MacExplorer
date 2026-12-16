import ExplorerCore
import ExplorerFileSystem
import ExplorerModelTestSupport
import ExplorerPreview
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// Acceptance criteria of the navigation pane, the Gallery and Quick Look (CHECK §5, §9) that the
/// model owns.
@MainActor
@Suite("Panes acceptance", .timeLimit(.minutes(3)), .limitedConcurrency) struct PanesAcceptanceTests {
    private func makeFixture(settings: [String: SettingValue] = [:], configure: @escaping (FakeServices, String) -> Void = { _, _ in }) async throws -> ModelFixture {
        try await ModelFixture.make(settings: settings) { fakes, root in
            for name in NavigationTreeModelTests.standardFolders {
                try? FileManager.default.createDirectory(atPath: root + "/Users/alex/" + name, withIntermediateDirectories: true)
            }
            configure(fakes, root)
        }
    }

    private func tree(_ fixture: ModelFixture) async throws -> (WindowModel, NavigationTreeModel) {
        let window = try await fixture.openWindow(at: "Documents")
        let tree = window.navigationTree
        tree.activate()
        await tree.waitUntilReady()
        return (window, tree)
    }

    // MARK: PANE-011

    @Test func theLibrariesRootExpandsToItsLibrariesAndALibraryToItsFolders() async throws {
        let fixture = try await makeFixture()
        let (_, tree) = try await tree(fixture)
        #expect(!tree.rootNodes.contains { $0.kind == .libraries }, "absent by default")
        try await fixture.set(true, for: AppSettings.Keys.navigationPaneShowLibraries)
        try await fixture.advance(until: "the Libraries root") { tree.rootNodes.contains { $0.kind == .libraries } }
        let libraries = try #require(tree.rootNodes.first { $0.kind == .libraries })
        #expect(libraries.isExpandable)
        await tree.expandAndWait(libraries.id)
        let children = tree.children(of: libraries.id)
        #expect(children.map(\.kind) == Array(repeating: .library, count: 4))
        let libraryIDs = children.compactMap { node -> LibraryID? in
            if case .library(let id)? = node.location { return id }
            return nil
        }
        #expect(libraryIDs == [.documents, .music, .pictures, .videos])
        let documents = try #require(children.first)
        #expect(documents.isExpandable)
        await tree.expandAndWait(documents.id)
        let folders = tree.children(of: documents.id)
        #expect(folders.map(\.kind) == [.folder])
        #expect(folders.first?.location?.folderURL?.modelPath == fixture.home + "/Documents")

        // A library with "Show in navigation pane" off is not listed.
        fixture.app.stores.libraries.setShowInNavigationPane(false, for: .music)
        try await fixture.advance(until: "Music leaves") {
            !tree.children(of: libraries.id).contains { $0.location == .library(.music) }
        }
        #expect(tree.children(of: libraries.id).count == 3)
    }

    // MARK: PANE-014

    @Test func aConnectedDeviceIsARootBelowTheRemovableDrives() async throws {
        let fixture = try await makeFixture()
        let usb = FakeVolumeEvents.volume(name: "KINGSTON", mountPoint: "/Volumes/KINGSTON", uuid: "K-UUID")
        try await fixture.setVolumes([usb])
        let (_, tree) = try await tree(fixture)
        let phone = CaptureDevice(id: DeviceID(rawValue: "PHONE"), name: "Alex's iPhone", kind: .iPhone)
        fixture.fakes.deviceBrowser.setDevices([phone])
        try await fixture.advance(until: "the device root") { tree.rootNodes.contains { $0.kind == .device } }
        let kinds = tree.rootNodes.map(\.kind)
        let volume = try #require(kinds.firstIndex(of: .volume))
        let device = try #require(kinds.firstIndex(of: .device))
        #expect(device == volume + 1, "below the removable drives: \(kinds)")
        let node = try #require(tree.rootNodes.first { $0.kind == .device })
        #expect(node.title == "Alex's iPhone")
        #expect(node.location == .device(phone.id, innerPath: ""))
        #expect(!node.capabilities.canRename, "devices are read-only")

        try await fixture.set(false, for: AppSettings.Keys.navigationPaneShowDevices)
        try await fixture.advance(until: "showDevices off hides it") { !tree.rootNodes.contains { $0.kind == .device } }
        try await fixture.set(true, for: AppSettings.Keys.navigationPaneShowDevices)
        try await fixture.advance(until: "it returns") { tree.rootNodes.contains { $0.kind == .device } }
        fixture.fakes.deviceBrowser.setDevices([])
        try await fixture.advance(until: "the removed device leaves") { !tree.rootNodes.contains { $0.kind == .device } }
    }

    // MARK: DEV-103

    @Test func theTrashNodeListsItsItemsPerVolume() async throws {
        let temp = try TemporaryDirectory(prefix: "TrashTooltip")
        let homeTrash = try temp.createFolder("HomeTrash")
        let stickTrash = try temp.createFolder("StickTrash")
        _ = try temp.createFile("HomeTrash/Report.pdf", contents: "report")
        _ = try temp.createFile("StickTrash/a.jpg", contents: "a")
        _ = try temp.createFile("StickTrash/b.jpg", contents: "b")
        let roots: [TrashRoot] = [
            TrashRoot(url: homeTrash, kind: .home, volumeRoot: URL(filePath: "/"), volumeName: "Macintosh HD", volumeUUID: "BOOT"),
            TrashRoot(url: stickTrash, kind: .volume, volumeRoot: temp.url("Stick"), volumeName: "KINGSTON", volumeUUID: "KINGSTON"),
        ]
        let inventory = TrashInventory(locator: FixedTrashRootLocator(ownRoots: roots), ledger: { [] }, volumeRootForUUID: { _ in nil })
        let fixture = try await makeFixture { fakes, _ in fakes.trash = inventory }
        await fixture.app.trash.waitForScan()
        let (_, tree) = try await tree(fixture)
        try await fixture.advance(until: "the Trash is full") { tree.rootNodes.first { $0.kind == .trash }?.symbolName == "trash.fill" }
        let node = try #require(tree.rootNodes.first { $0.kind == .trash })
        let lines = LocalizationOverride.withLanguage("en") { fixture.app.trash.volumeCountsToolTip }?.split(separator: "\n").map(String.init) ?? []
        #expect(Set(lines) == ["1 item on Macintosh HD", "2 items on KINGSTON"])
        #expect(node.toolTip?.split(separator: "\n").count == 2)
        let german = LocalizationOverride.withLanguage("de") { fixture.app.trash.volumeCountsToolTip } ?? ""
        #expect(german.contains("2 Objekte auf KINGSTON") && german.contains("1 Objekt auf Macintosh HD"))
    }

    // MARK: PANE-067, MAC-G002

    @Test func quickLookInTheGalleryFollowsTheTimeline() async throws {
        let fixture = try await ModelFixture.make()
        let tab = try await fixture.open(.gallery, untilFinal: false)
        let preview = RecordingPreviewController()
        tab.window?.preview = preview
        let calendar = Calendar(identifier: .gregorian)
        func photo(_ name: String, month: Int) -> FileItem {
            var item = FileItem(url: URL(filePath: fixture.home + "/Pictures/" + name), kind: .file, contentType: .jpeg)
            item.extra[.dateTaken] = .date(calendar.date(from: DateComponents(year: 2025, month: month, day: 10)) ?? .distantPast)
            return item
        }
        let photos = [photo("march.jpg", month: 3), photo("january.jpg", month: 1), photo("july.jpg", month: 7)]
        fixture.fakes.search.send(.added(photos.map { SearchHit(item: $0, sources: [.spotlight]) }))
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: 3)))
        try await fixture.waitForItems(of: tab) { $0.count == 3 }
        // One photo selected with the default selection scope: the panel still browses the timeline.
        tab.selection.select(photos[0].id)
        #expect(await fixture.app.quickLook.toggle(in: tab))
        let snapshot = try #require(preview.snapshots.last)
        #expect(snapshot.items.map(\.itemID) == [photos[2].id, photos[0].id, photos[1].id], "newest first: July, March, January")
        #expect(snapshot.startIndex == 1, "it starts at the selected photo")
        #expect(snapshot.model == .collection)
    }

    @Test func aliasesAndSymbolicLinksPreviewTheirTargets() async throws {
        let fixture = try await ModelFixture.make()
        let resolver = fixture.app.quickLook
        let target = URL(filePath: fixture.home + "/Documents/Report.pdf")
        var alias = FileItem.file(fixture.home + "/Desktop/Report alias", kind: .alias)
        alias.linkTarget = target
        let item = await resolver.item(for: alias, in: fixture.location("Desktop"))
        #expect(item.url == target)
        #expect(item.title == "Report alias", "the title is the name shown in the view")
        var link = FileItem.file(fixture.home + "/Desktop/notes", kind: .symlink)
        link.linkTarget = URL(filePath: fixture.home + "/Documents/notes.txt")
        #expect(await resolver.item(for: link, in: nil).url?.lastPathComponent == "notes.txt")
        let broken = FileItem.file(fixture.home + "/Desktop/Old alias", kind: .alias)
        #expect(await resolver.item(for: broken, in: nil).url == broken.url, "a broken alias previews the alias file")
    }
}

/// Time budgets of the navigation pane; each test runs alone among the gated tests.
@MainActor
@Suite("Panes time budgets", .timeLimit(.minutes(3)), .exclusive) struct PanesBudgetTests {
    // MARK: PANE-018

    @Test func expandingAFolderWithFiveThousandSubfoldersNeverBlocksTheMainThreadFor50Milliseconds() async throws {
        let fixture = try await ModelFixture.make { _, root in
            for name in NavigationTreeModelTests.standardFolders {
                try? FileManager.default.createDirectory(atPath: root + "/Users/alex/" + name, withIntermediateDirectories: true)
            }
        }
        for index in 0..<5_000 { fixture.fileSystem.addFolder(fixture.home + "/Documents/Big/Folder \(index)") }
        let window = try await fixture.openWindow(at: "Documents")
        let tree = window.navigationTree
        tree.activate()
        await tree.waitUntilReady()
        let documents = try #require(tree.rootNodes.first { $0.kind == .pin && $0.title == "Documents" })
        await tree.expandAndWait(documents.id)
        let big = try #require(tree.children(of: documents.id).first { $0.title == "Big" })

        // The longest main-actor stall while the folder expands (§4.9: none over 50 ms).
        let monitor = MainActorStallMonitor()
        monitor.start()
        await tree.expandAndWait(big.id)
        try await eventuallyOnMain("the subfolders are listed") { tree.children(of: big.id).count == 5_000 }
        let longest = await monitor.stop()
        #expect(longest < TestBudget.scaled(.milliseconds(50)), "the main thread was blocked for \(longest)")
    }
}
