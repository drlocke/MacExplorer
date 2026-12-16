import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// The Trash ledger (DEV-095, DEV-098, DEVICES-G8).
@Suite(.timeLimit(.minutes(3)))
struct TrashLedgerTests {
    static func record(_ name: String, volume: String = "V", date: Date = Date(timeIntervalSince1970: 1_000)) -> TrashRecord {
        TrashRecord(trashedPath: ".Trashes/501/\(name)", trashVolumeUUID: volume, originalPath: "Users/alex/\(name)", originalVolumeUUID: volume,
                    dateDeleted: date, size: 10)
    }

    // MARK: Ledger

    @Test func recordsPersistAcrossInstances() throws {
        let directory = try TemporaryDirectory()
        let ledger = TrashLedger(applicationSupportDirectory: directory.url)
        #expect(ledger.fileURL.lastPathComponent == "trash-ledger.json")
        #expect(ledger.records.isEmpty)
        ledger.add([Self.record("a"), Self.record("b")], volumeNames: ["V": "Macintosh HD"])
        let reloaded = TrashLedger(fileURL: ledger.fileURL)
        #expect(reloaded.records.map(\.originalName) == ["a", "b"])
        #expect(reloaded.volumeName(forUUID: "V") == "Macintosh HD")
        #expect(reloaded.record(trashedPath: "/.Trashes/501/a", volumeUUID: "V")?.originalName == "a", "leading slashes do not matter")
        #expect(reloaded.record(trashedPath: ".Trashes/501/a", volumeUUID: "OTHER") == nil)
        let data = try Data(contentsOf: ledger.fileURL)
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["version"] as? Int == TrashLedger.formatVersion)
    }

    @Test func removingAndPruningRecords() throws {
        let directory = try TemporaryDirectory()
        let ledger = TrashLedger(fileURL: directory.url("ledger.json"))
        let a = Self.record("a")
        let b = Self.record("b", volume: "W")
        ledger.add([a, b], volumeNames: ["V": "One", "W": "Two"])
        ledger.remove(ids: [a.id])
        #expect(ledger.records == [b])
        #expect(ledger.volumeName(forUUID: "V") == nil, "names of volumes without records are forgotten")
        #expect(ledger.record(id: b.id) == b)
        let gone = ledger.prune { $0.originalName == "b" }
        #expect(gone == [b])
        #expect(ledger.records.isEmpty)
    }

    @Test func pruningKeepsRecordsOfDisconnectedVolumes() throws {
        let directory = try TemporaryDirectory()
        let ledger = TrashLedger(fileURL: directory.url("ledger.json"))
        ledger.add([Self.record("offline", volume: "NOT-MOUNTED-UUID")])
        let pruned = ledger.pruneMissingItems(volumes: VolumeCapabilities())
        #expect(pruned.isEmpty)
        #expect(ledger.records.count == 1, "records stay while their volume is disconnected (DEVICES-G8)")
    }

    @Test func pruningDropsRecordsWhoseItemsLeftTheTrash() async throws {
        let harness = try EngineHarness()
        try harness.file("A/a.txt")
        try harness.file("A/b.txt")
        _ = try await harness.run(MoveToTrashJob(items: [harness.url("A/a.txt"), harness.url("A/b.txt")], services: harness.services))
        try FileManager.default.removeItem(at: harness.trashFolder.appending(component: "a.txt"))
        let pruned = harness.ledger.pruneMissingItems(volumes: harness.services.volumes)
        #expect(pruned.map(\.originalName) == ["a.txt"])
        #expect(harness.ledger.records.map(\.originalName) == ["b.txt"])
        #expect(await harness.ledger.allRecords().count == 1)
    }

    @Test func anUnreadableLedgerStartsEmpty() throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("ledger.json", contents: "{ not json")
        let ledger = TrashLedger(fileURL: directory.url("ledger.json"))
        #expect(ledger.records.isEmpty)
        ledger.add([Self.record("a")])
        #expect(TrashLedger(fileURL: directory.url("ledger.json")).records.count == 1)
    }
}
