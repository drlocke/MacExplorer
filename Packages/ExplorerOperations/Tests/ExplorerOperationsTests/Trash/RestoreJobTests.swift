import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Restore and Restore All Items from the Trash ledger (DEV-099).
@Suite(.timeLimit(.minutes(3)))
struct RestoreJobTests {
    // MARK: Restore (DEV-099)

    @Test func restoreReturnsItemsAndRecreatesTheirFolder() async throws {
        let harness = try EngineHarness()
        try harness.file("Docs/Project/report.txt", "r")
        _ = try await harness.run(MoveToTrashJob(items: [harness.url("Docs/Project/report.txt")], services: harness.services))
        try FileManager.default.removeItem(at: harness.url("Docs/Project"))
        let trashed = harness.trashFolder.appending(component: "report.txt")
        let item = RestoreItem(trashedURL: trashed)
        guard case .ready(let destination) = RestorePlanner.availability(of: item, services: harness.services) else {
            Issue.record("the original location is known")
            return
        }
        #expect(destination.path.hasSuffix("/Docs/Project/report.txt"))
        let outcome = try await harness.run(RestoreJob(items: [item], services: harness.services))
        #expect(harness.contents("Docs/Project/report.txt") == "r", "the deleted parent folder was recreated")
        #expect(harness.names("Trash").isEmpty)
        #expect(harness.ledger.records.isEmpty, "the record is removed on success")
        let undo = try #require(outcome.undo)
        #expect(undo.kind == .restoreFromTrash)
        _ = try await harness.run(UndoExecutor(services: harness.services).job(for: undo))
        #expect(harness.names("Trash") == ["report.txt"], "Undo moves it back to the Trash")
        #expect(!harness.exists("Docs/Project/report.txt"))
    }

    @Test func restoreConflictsUseTheReplaceOrSkipDialog() async throws {
        let harness = try EngineHarness()
        try harness.file("Docs/a.txt", "trashed")
        _ = try await harness.run(MoveToTrashJob(items: [harness.url("Docs/a.txt")], services: harness.services))
        try harness.file("Docs/a.txt", "new one")
        harness.interaction.resolveAll(.keepBoth)
        _ = try await harness.run(RestoreJob(items: [RestoreItem(trashedURL: harness.trashFolder.appending(component: "a.txt"))], services: harness.services))
        #expect(harness.interaction.askedConflicts.first?.first?.kind == .fileOntoFile)
        #expect(harness.contents("Docs/a.txt") == "new one")
        #expect(harness.contents("Docs/a (2).txt") == "trashed")
    }

    @Test func restoreToPutsItemsIntoTheChosenFolder() async throws {
        let harness = try EngineHarness()
        try harness.file("Docs/a.txt", "a")
        _ = try await harness.run(MoveToTrashJob(items: [harness.url("Docs/a.txt")], services: harness.services))
        try harness.folder("Elsewhere")
        _ = try await harness.run(RestoreJob(items: [RestoreItem(trashedURL: harness.trashFolder.appending(component: "a.txt"))],
                                             destinationFolder: harness.url("Elsewhere"), services: harness.services))
        #expect(harness.contents("Elsewhere/a.txt") == "a")
        #expect(harness.ledger.records.isEmpty)
    }

    @Test func itemsWithUnknownOriginOrADisconnectedVolume() throws {
        let harness = try EngineHarness()
        let unknown = RestoreItem(trashedURL: harness.trashFolder.appending(component: "mystery.txt"))
        let availability = RestorePlanner.availability(of: unknown, services: harness.services)
        #expect(availability == .unknownOrigin)
        let text = texts { availability.message(itemName: "mystery.txt") }
        #expect(text.en == "The original location of “mystery.txt” is unknown. Choose where to restore it.")
        let record = TrashRecord(trashedPath: "x", trashVolumeUUID: "GONE", originalPath: "Users/alex/x.txt", originalVolumeUUID: "GONE", dateDeleted: Date())
        harness.ledger.add([record], volumeNames: ["GONE": "KINGSTON"])
        let offline = RestorePlanner.availability(of: RestoreItem(trashedURL: URL(fileURLWithPath: "/nowhere/x"), ledgerRecordID: record.id), services: harness.services)
        #expect(offline == .originalVolumeDisconnected(volumeName: "KINGSTON"))
        let message = texts { offline.message(itemName: "x.txt") }
        #expect(message.en == "The original location of “x.txt” is on “KINGSTON”, which isn’t connected.")
        #expect(message.de == "Der ursprüngliche Ort von „x.txt“ befindet sich auf „KINGSTON“, das nicht verbunden ist.")
        #expect(RestoreAvailability.ready(destination: URL(fileURLWithPath: "/")).message(itemName: "x") == nil)
    }

    @Test func restoringItemsThatCantBeResolvedSkipsThem() async throws {
        let harness = try EngineHarness()
        try harness.file("Trash/stray.txt", "s")
        let outcome = try await harness.run(RestoreJob(items: [RestoreItem(trashedURL: harness.trashFolder.appending(component: "stray.txt"))], services: harness.services))
        #expect(outcome.skippedItems.count == 1)
        #expect(harness.names("Trash") == ["stray.txt"])
    }

    @Test func finderPutBackLocationsAreHonoured() async throws {
        let harness = try EngineHarness()
        try harness.file("Trash/finder.txt", "f")
        try harness.folder("Original")
        let item = RestoreItem(trashedURL: harness.trashFolder.appending(component: "finder.txt"), originalURL: harness.url("Original/finder.txt"))
        _ = try await harness.run(RestoreJob(items: [item], services: harness.services))
        #expect(harness.contents("Original/finder.txt") == "f")
    }

    @Test func restoreAllConfirmsAboveTenItems() {
        #expect(!DeleteConfirmation.restoreAllNeedsConfirmation(count: 10))
        #expect(DeleteConfirmation.restoreAllNeedsConfirmation(count: 11))
        let confirmation = DeleteConfirmation(kind: .restoreAll, names: [], count: 42)
        let text = texts { (confirmation.message, confirmation.confirmTitle) }
        #expect(text.en.0 == "Restore all 42 items?")
        #expect(text.de.0 == "Alle 42 Objekte wiederherstellen?")
        #expect(text.en.1 == "Restore" && text.de.1 == "Wiederherstellen")
        #expect(!confirmation.isDestructive && !confirmation.cancelIsDefault)
    }
}
