import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

/// DEVICES-G7: the Trash check before ejecting removable and external drives.
@Suite(.timeLimit(.minutes(3)))
struct VolumeTrashInspectorTests {
    static let kingston = DeviceFixtures.record(.usbDrive, name: "KINGSTON", type: "exfat", removable: true, ejectable: true)

    @Test func theCheckAppliesToRemovableAndExternalVolumesOnly() {
        #expect(VolumeTrashInspector.applies(to: Self.kingston))
        #expect(VolumeTrashInspector.applies(to: DeviceFixtures.record(.memoryCard, name: "SD")))
        #expect(VolumeTrashInspector.applies(to: DeviceFixtures.record(.externalDisk, name: "T7")))
        #expect(!VolumeTrashInspector.applies(to: DeviceFixtures.record(.diskImage, name: "IMG")))
        #expect(!VolumeTrashInspector.applies(to: DeviceFixtures.record(.network, name: "S", local: false)))
        #expect(!VolumeTrashInspector.applies(to: DeviceFixtures.record(.startup, name: "Macintosh HD")))
        #expect(!VolumeTrashInspector.applies(to: DeviceFixtures.record(.internalDisk, name: "Work")))
        #expect(!VolumeTrashInspector.applies(to: DeviceFixtures.record(.optical, name: "CD")))
        #expect(!VolumeTrashInspector.applies(to: DeviceFixtures.record(.usbDrive, name: "RO", readOnly: true)))
    }

    @Test func countsTopLevelEntriesWithoutFinderHelperFiles() async throws {
        let entries = ["a.jpg", "Folder", ".DS_Store", "._a.jpg", "b.txt"].map { URL(fileURLWithPath: "/Volumes/KINGSTON/.Trashes/501/" + $0) }
        let probe = DeviceFakeRootProbe(trash: ["/Volumes/KINGSTON": entries], sizes: ["a.jpg": 1_000_000_000, "Folder": 200_000_000, "b.txt": 88])
        let summary = try #require(await VolumeTrashInspector(rootProbe: probe, userID: 501).summary(of: Self.kingston))
        #expect(summary.itemCount == 3)
        #expect(summary.allocatedSize == 1_200_000_088)
        #expect(summary.volumeName == "KINGSTON")
        #expect(!summary.isEmpty)
        #expect(VolumeTrashInspector.isCounted("a"))
        #expect(!VolumeTrashInspector.isCounted(".DS_Store"))
        #expect(!VolumeTrashInspector.isCounted("._a"))
    }

    @Test func aMissingTrashIsEmpty() async throws {
        let summary = try #require(await VolumeTrashInspector(rootProbe: DeviceFakeRootProbe()).summary(of: Self.kingston))
        #expect(summary.isEmpty)
        #expect(summary.allocatedSize == 0)
    }

    @Test func aCountingFailureSkipsTheCheck() async {
        let probe = DeviceFakeRootProbe()
        probe.trashError = ExplorerError(.accessDenied)
        #expect(await VolumeTrashInspector(rootProbe: probe).summary(of: Self.kingston) == nil, "the check never blocks an eject")
    }

    @Test func theSizeIsOmittedWhenTheBudgetIsExceeded() async throws {
        let entries = (0..<5).map { URL(fileURLWithPath: "/Volumes/KINGSTON/.Trashes/501/f\($0)") }
        let probe = DeviceFakeRootProbe(trash: ["/Volumes/KINGSTON": entries])
        probe.sizeDelay = 0.1
        let summary = try #require(await VolumeTrashInspector(rootProbe: probe, sizeBudget: .milliseconds(150)).summary(of: Self.kingston))
        #expect(summary.itemCount == 5)
        #expect(summary.allocatedSize == nil)
    }

    @Test func notApplicableVolumesAreNotCounted() async {
        let probe = DeviceFakeRootProbe(trash: ["/Volumes/IMG": [URL(fileURLWithPath: "/Volumes/IMG/.Trashes/501/x")]])
        #expect(await VolumeTrashInspector(rootProbe: probe).summary(of: DeviceFixtures.record(.diskImage, name: "IMG")) == nil)
    }

    @Test func realProbeReadsTheUserTrashFolder() async throws {
        let directory = try TemporaryDirectory()
        let uid = getuid()
        try directory.createFile(".Trashes/\(uid)/photo.jpg", size: 10_000)
        try directory.createFile(".Trashes/\(uid)/Folder/inner.txt", size: 5_000)
        try directory.createFile(".Trashes/\(uid)/.DS_Store", contents: "x")
        try directory.createFile(".Trashes/999/other.txt", contents: "someone else")
        try directory.createFolder("DCIM")
        let probe = SystemVolumeRootProbe()
        #expect(probe.hasDCIMFolder(at: directory.url))
        let entries = try probe.trashEntries(at: directory.url, userID: uid).map(\.lastPathComponent).sorted()
        #expect(entries == [".DS_Store", "Folder", "photo.jpg"])
        #expect(try probe.trashEntries(at: directory.url, userID: 12_345).isEmpty, "a missing trash counts as empty")
        let size = probe.allocatedSize(of: directory.url(".Trashes/\(uid)/Folder"), deadline: ContinuousClock().now.advanced(by: .seconds(5)))
        #expect((size ?? 0) >= 5_000)
        #expect(probe.allocatedSize(of: directory.url(".Trashes/\(uid)/Folder"), deadline: ContinuousClock().now.advanced(by: .seconds(-1))) == nil)

        let volume = DeviceFixtures.record(.usbDrive, name: "KINGSTON", mountPoint: directory.url.path)
        let summary = try #require(await VolumeTrashInspector(rootProbe: probe, userID: uid).summary(of: volume))
        #expect(summary.itemCount == 2)
        #expect((summary.allocatedSize ?? 0) >= 15_000)
        let empty = try TemporaryDirectory()
        #expect(!SystemVolumeRootProbe().hasDCIMFolder(at: empty.url))
        _ = try empty.createFile("DCIM", contents: "a file, not a folder")
        #expect(!SystemVolumeRootProbe().hasDCIMFolder(at: empty.url))
    }

    // MARK: Texts

    @Test func sheetTexts() {
        let gib: Int64 = 1_073_741_824
        let summary = VolumeTrashSummary(volumeID: VolumeID(rawValue: "K"), volumeName: "KINGSTON", itemCount: 3, allocatedSize: gib + gib / 5 + 1_000_000)
        #expect(LocalizationOverride.withLanguage("en") { VolumeTrashInspector.title(for: summary) } == "The Trash contains 3 items from “KINGSTON”.")
        #expect(LocalizationOverride.withLanguage("de") { VolumeTrashInspector.title(for: summary) } == "Der Papierkorb enthält 3 Objekte von „KINGSTON“.")
        let one = VolumeTrashSummary(volumeID: VolumeID(rawValue: "K"), volumeName: "KINGSTON", itemCount: 1, allocatedSize: nil)
        #expect(LocalizationOverride.withLanguage("en") { VolumeTrashInspector.title(for: one) } == "The Trash contains 1 item from “KINGSTON”.")
        #expect(LocalizationOverride.withLanguage("en") { VolumeTrashInspector.detail(for: summary) }
            == "They still use 1.20 GB on the drive. If you eject now, they stay on the drive and appear in the Trash again the next time you connect it.")
        #expect(LocalizationOverride.withLanguage("de") { VolumeTrashInspector.detail(for: summary) }
            == "Sie belegen weiterhin 1,20 GB auf dem Laufwerk. Wenn du jetzt auswirfst, bleiben sie auf dem Laufwerk und erscheinen beim nächsten Anschließen wieder im Papierkorb.")
        #expect(LocalizationOverride.withLanguage("en") { VolumeTrashInspector.detail(for: one) }
            == "If you eject now, they stay on the drive and appear in the Trash again the next time you connect it.")
    }

    @Test func aggregatedEjectAllTitle() {
        let gib: Int64 = 1_073_741_824
        let summaries = [
            VolumeTrashSummary(volumeID: VolumeID(rawValue: "K"), volumeName: "KINGSTON", itemCount: 3, allocatedSize: gib + gib / 5 + 1_000_000),
            VolumeTrashSummary(volumeID: VolumeID(rawValue: "S"), volumeName: "SD CARD", itemCount: 1, allocatedSize: 20 * 1_048_576),
        ]
        #expect(LocalizationOverride.withLanguage("en") { VolumeTrashInspector.aggregatedTitle(for: summaries) }
            == "The Trash contains items from 2 drives: “KINGSTON” (3 items, 1.20 GB), “SD CARD” (1 item, 20.0 MB).")
        #expect(LocalizationOverride.withLanguage("de") { VolumeTrashInspector.aggregatedTitle(for: summaries) }
            == "Der Papierkorb enthält Objekte von 2 Laufwerken: „KINGSTON“ (3 Objekte, 1,20 GB), „SD CARD“ (1 Objekt, 20,0 MB).")
        let withoutSize = [VolumeTrashSummary(volumeID: VolumeID(rawValue: "K"), volumeName: "KINGSTON", itemCount: 2, allocatedSize: nil)]
        #expect(LocalizationOverride.withLanguage("en") { VolumeTrashInspector.aggregatedTitle(for: withoutSize) }
            == "The Trash contains items from 1 drive: “KINGSTON” (2 items).")
    }

    @Test func buttonTitles() {
        let english = LocalizationOverride.withLanguage("en") {
            [VolumeTrashInspector.ejectButtonTitle, VolumeTrashInspector.emptyAndEjectButtonTitle, VolumeTrashInspector.cancelButtonTitle,
             VolumeTrashInspector.dontAskAgainTitle, VolumeTrashInspector.ejectAllButtonTitle, VolumeTrashInspector.emptyAndEjectAllButtonTitle,
             VolumeTrashInspector.ejectAnywayButtonTitle]
        }
        #expect(english == ["Eject", "Empty and Eject", "Cancel", "Don’t ask again", "Eject All", "Empty and Eject All", "Eject Anyway"])
        let german = LocalizationOverride.withLanguage("de") {
            [VolumeTrashInspector.ejectButtonTitle, VolumeTrashInspector.emptyAndEjectButtonTitle, VolumeTrashInspector.cancelButtonTitle,
             VolumeTrashInspector.dontAskAgainTitle]
        }
        #expect(german == ["Auswerfen", "Leeren und auswerfen", "Abbrechen", "Nicht mehr fragen"])
    }
}
