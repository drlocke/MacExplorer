import ExplorerCore
import ExplorerFileSystem
import ExplorerModelTestSupport
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// Trash roots the test can change (a volume leaves or returns).
private nonisolated final class MutableTrashRoots: TrashRootLocating, @unchecked Sendable {
    private let lock = NSLock()
    private var roots: [TrashRoot]

    init(_ roots: [TrashRoot]) { self.roots = roots }

    func set(_ roots: [TrashRoot]) { lock.withLock { self.roots = roots } }

    func roots(includesOtherComputers: Bool) -> [TrashRoot] { lock.withLock { roots.filter { includesOtherComputers || !$0.kind.isOtherComputer } } }
}

/// DEV-094, DEV-106, DEVICES-G8: the Trash location over temporary trash roots.
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency)
@MainActor
struct TrashLocationProviderTests {
    private struct Setup {
        let temp: TemporaryDirectory
        let roots: MutableTrashRoots
        let homeRoot: TrashRoot
        let volumeRoot: TrashRoot
    }

    private func makeSetup(records: [TrashRecord] = []) throws -> (Setup, TrashInventory) {
        let temp = try TemporaryDirectory(prefix: "TrashTests")
        let homeTrash = try temp.createFolder("HomeTrash")
        let volumeTrash = try temp.createFolder("VolumeTrash")
        _ = try temp.createFile("HomeTrash/Report.pdf", contents: "report")
        _ = try temp.createFile("VolumeTrash/Photo.jpg", contents: "photo")
        let homeRoot = TrashRoot(url: homeTrash, kind: .home, volumeRoot: URL(filePath: "/"), volumeName: "Macintosh HD", volumeUUID: "BOOT")
        let volumeRoot = TrashRoot(url: volumeTrash, kind: .volume, volumeRoot: temp.url("Volume"), volumeName: "KINGSTON", volumeUUID: "KINGSTON")
        let roots = MutableTrashRoots([homeRoot, volumeRoot])
        let inventory = TrashInventory(locator: roots, ledger: { records }, volumeRootForUUID: { _ in nil })
        return (Setup(temp: temp, roots: roots, homeRoot: homeRoot, volumeRoot: volumeRoot), inventory)
    }

    @Test func theTrashMergesEveryTrashFolder() async throws {
        let (setup, inventory) = try makeSetup()
        let fixture = try await ModelFixture.make { fakes, _ in fakes.trash = inventory }
        let tab = try await fixture.open(.trash)
        try await fixture.waitForItems(of: tab) { $0.count == 2 }
        #expect(fixture.names(of: tab) == ["Photo.jpg", "Report.pdf"])
        #expect(!fixture.app.trash.isEmpty)
        #expect(fixture.app.trash.itemCount == 2)
        let photo = try #require(fixture.items(of: tab).first { $0.name == "Photo.jpg" })
        #expect(fixture.app.trash.trashItem(for: photo.id)?.root.volumeName == "KINGSTON")
        let capabilities = tab.capabilities
        #expect(!capabilities.canCreateItems && !capabilities.canPaste && !capabilities.canRenameItems)
        #expect(capabilities.canDeleteItems && capabilities.canCutItems && capabilities.dropBehavior == .moveToTrash)
        #expect(capabilities.viewTemplate == .trash && capabilities.itemsComeFromSeveralFolders)
        #expect(LocalizationOverride.withLanguage("en") { tab.app.titles.info(for: .trash, cachedTitle: nil).baseTitle } == "Trash")
        #expect(LocalizationOverride.withLanguage("de") { tab.app.titles.info(for: .trash, cachedTitle: nil).baseTitle } == "Papierkorb")
        _ = setup
    }

    @Test func anEmptyTrashIsEmpty() async throws {
        let temp = try TemporaryDirectory(prefix: "TrashTests")
        let empty = try temp.createFolder("Empty")
        let inventory = TrashInventory(locator: FixedTrashRootLocator(ownRoots: [
            TrashRoot(url: empty, kind: .home, volumeRoot: URL(filePath: "/"), volumeName: "Macintosh HD", volumeUUID: "BOOT"),
        ]), volumeRootForUUID: { _ in nil })
        let fixture = try await ModelFixture.make { fakes, _ in fakes.trash = inventory }
        let tab = try await fixture.open(.trash)
        #expect(fixture.items(of: tab).isEmpty)
        #expect(fixture.app.trash.isEmpty)
        #expect(!fixture.app.trash.hasItemsOnDisconnectedDrives)
    }

    @Test func withoutFullDiskAccessTheCardReplacesTheItems() async throws {
        let (setup, inventory) = try makeSetup()
        let fixture = try await ModelFixture.make { fakes, _ in
            fakes.trash = inventory
            fakes.privacy.setFullDiskAccess(.denied)
        }
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: setup.homeRoot.url.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: setup.homeRoot.url.path) }
        fixture.app.applicationDidBecomeActive()
        try await eventuallyOnMain("the probe arrives") { fixture.app.fullDiskAccess == .denied }
        try await fixture.advance(until: "the card appears") { fixture.app.trash.needsFullDiskAccess }
        #expect(LocalizationOverride.withLanguage("en") { TrashTexts.fullDiskAccessMessage } == "MacExplorer needs Full Disk Access to show the Trash.")
        #expect(LocalizationOverride.withLanguage("de") { TrashTexts.fullDiskAccessMessage }
            == "MacExplorer benötigt vollen Festplattenzugriff, um den Papierkorb anzuzeigen.")
        #expect(LocalizationOverride.withLanguage("de") { TrashTexts.emptyWithFinderTitle } == "Papierkorb mit Finder entleeren")
        // Granting access removes the card on the next activation.
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: setup.homeRoot.url.path)
        fixture.fakes.privacy.setFullDiskAccess(.granted)
        fixture.app.applicationDidBecomeActive()
        try await eventuallyOnMain("access granted") { fixture.app.fullDiskAccess == .granted }
        try await fixture.advance(until: "the card disappears") { !fixture.app.trash.needsFullDiskAccess && fixture.app.trash.itemCount == 2 }
    }

    @Test func itemsOfAnUnmountedVolumeDisappearAndReturn() async throws {
        let (setup, inventory) = try makeSetup()
        let fixture = try await ModelFixture.make { fakes, _ in fakes.trash = inventory }
        let tab = try await fixture.open(.trash)
        try await fixture.waitForItems(of: tab) { $0.count == 2 }
        let kingston = FakeVolumeEvents.volume(name: "KINGSTON", mountPoint: "/Volumes/KINGSTON", uuid: "KINGSTON")
        setup.roots.set([setup.homeRoot])
        fixture.fakes.volumes.send(.unmounted(kingston))
        try await fixture.advance(until: "the volume's items leave") { fixture.items(of: tab).map(\.name) == ["Report.pdf"] }
        setup.roots.set([setup.homeRoot, setup.volumeRoot])
        fixture.fakes.volumes.send(.mounted(kingston))
        try await fixture.advance(until: "the items return") { fixture.items(of: tab).count == 2 }
    }

    @Test func recordsOfDisconnectedDrivesProduceTheFooterNote() async throws {
        let record = TrashRecord(trashedPath: ".Trashes/501/Old.txt", trashVolumeUUID: "GONE", originalPath: "Projects/Old.txt", originalVolumeUUID: "GONE",
                                 dateDeleted: Date(timeIntervalSinceReferenceDate: 700_000_000))
        let (setup, inventory) = try makeSetup(records: [record])
        let fixture = try await ModelFixture.make { fakes, _ in fakes.trash = inventory }
        try await fixture.setVolumes([FakeVolumeEvents.volume(name: "Backup Disk", mountPoint: "/Volumes/Backup Disk", uuid: "GONE")])
        try await fixture.setVolumes([])
        fixture.app.trash.rescan()
        await fixture.app.trash.waitForScan()
        try await eventuallyOnMain("the note") { !fixture.app.trash.disconnectedVolumes.isEmpty }
        let note = try #require(fixture.app.trash.disconnectedVolumes.first)
        #expect(note.volumeName == "Backup Disk")
        #expect(note.records == [record])
        #expect(LocalizationOverride.withLanguage("en") { note.note }.contains("Backup Disk"))
        #expect(LocalizationOverride.withLanguage("de") { note.restoreDisabledToolTip } == "Verbinde „Backup Disk“, um diese Objekte wiederherzustellen.")
        #expect(fixture.app.trash.hasItemsOnDisconnectedDrives)
        try await fixture.set(false, for: AppSettings.Keys.filesTrashShowDisconnectedDriveNote)
        try await fixture.advance(until: "the note hides") { fixture.app.trash.disconnectedVolumes.isEmpty }
        _ = setup
    }

    @Test func withoutAnInventoryTheTrashIsEmpty() async throws {
        let fixture = try await ModelFixture.make()
        let tab = try await fixture.open(.trash)
        #expect(fixture.items(of: tab).isEmpty && fixture.app.trash.isEmpty && !fixture.app.trash.needsFullDiskAccess)
    }
}
