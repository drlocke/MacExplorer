import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Empty Trash, all volumes or one (DEV-100).
@Suite(.timeLimit(.minutes(3)))
struct EmptyTrashJobTests {
    // MARK: Empty Trash (DEV-100)

    @Test func emptyTrashDeletesEverythingAndPrunesTheLedger() async throws {
        let harness = try EngineHarness()
        try harness.file("A/a.txt")
        try harness.file("A/F/b.txt")
        _ = try await harness.run(MoveToTrashJob(items: [harness.url("A/a.txt"), harness.url("A/F")], services: harness.services))
        try harness.file("Trash/.DS_Store", "store")
        let job = EmptyTrashJob(services: harness.services)
        #expect(job.itemsToEmpty().map(\.lastPathComponent) == ["F", "a.txt"], "the confirmation counts real items only")
        let outcome = try await harness.run(job)
        #expect(harness.names("Trash").isEmpty)
        #expect(harness.ledger.records.isEmpty)
        #expect(outcome.undo == nil)
        let confirmation = DeletePlanner.emptyTrashConfirmation(itemCount: 42, hasItemsOnDisconnectedDrives: true)
        let text = texts { (confirmation.message, confirmation.informativeText, confirmation.confirmTitle) }
        #expect(text.en.0 == "Are you sure you want to permanently delete these 42 items?")
        #expect(text.de.0 == "Möchtest du diese 42 Objekte wirklich endgültig löschen?")
        #expect(text.en.1 == "You can’t undo this action. Items on drives that aren’t connected aren’t affected.")
        #expect(text.en.2 == "Empty Trash" && text.de.2 == "Papierkorb entleeren")
        #expect(confirmation.isDestructive && confirmation.cancelIsDefault)
        #expect(texts { DeletePlanner.emptyTrashConfirmation(itemCount: 1, hasItemsOnDisconnectedDrives: false).message }.en == "Are you sure you want to permanently delete this item?")
    }

    @Test func lockedItemsInTheTrashRaiseOneQuestion() async throws {
        let harness = try EngineHarness()
        try harness.file("Trash/one.txt")
        try harness.file("Trash/two.txt")
        try harness.file("Trash/plain.txt")
        try harness.directory.setLocked("Trash/one.txt")
        try harness.directory.setLocked("Trash/two.txt")
        harness.interaction.answer(["lockedItemsInTrash": .delete])
        _ = try await harness.run(EmptyTrashJob(services: harness.services))
        #expect(harness.interaction.askedQuestions.count == 1)
        let text = texts { harness.interaction.askedQuestions.first?.message }
        #expect(text.en == "Some items are locked. Delete them anyway?")
        #expect(text.de == "Einige Objekte sind geschützt. Trotzdem löschen?")
        #expect(harness.names("Trash").isEmpty)
        let skip = try EngineHarness()
        try skip.file("Trash/locked.txt")
        try skip.file("Trash/plain.txt")
        try skip.directory.setLocked("Trash/locked.txt")
        skip.interaction.answer(["lockedItemsInTrash": .skip])
        _ = try await skip.run(EmptyTrashJob(services: skip.services))
        #expect(skip.names("Trash") == ["locked.txt"])
    }
}
