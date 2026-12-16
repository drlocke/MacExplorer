import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

extension RestoreJobTests {
    /// Restoring Trash items deleted on other computers (DEVICES-G11): a Windows `$RECYCLE.BIN`
    /// item goes back to its origin on the drive and both its `$R…` and `$I…` files go; items of
    /// other users, Macs and Windows ask once per restore for confirmation.
    @Suite(.timeLimit(.minutes(3)))
    struct OtherComputers {
        static let sid = "S-1-5-21-3623811015-3361044348-30300820-1013"

        /// A fixture drive folder `USB` with two Recycle Bin pairs: `E:\Photos\x.jpg` and
        /// `E:\Notes\todo.txt`.
        static func recycleBin(_ harness: EngineHarness) throws -> [RestoreItem] {
            let bin = "USB/$RECYCLE.BIN/\(sid)"
            try harness.file("\(bin)/$RA1B2C3.jpg", "photo")
            try harness.file("\(bin)/$IA1B2C3.jpg", "info")
            try harness.file("\(bin)/$RD4E5F6.txt", "todo")
            try harness.file("\(bin)/$ID4E5F6.txt", "info")
            // The origins the `$I` parser derives (drive letter dropped, relative to the volume root).
            return [
                RestoreItem(trashedURL: harness.url("\(bin)/$RA1B2C3.jpg"), originalURL: harness.url("USB/Photos/x.jpg"),
                            windowsInfoURL: harness.url("\(bin)/$IA1B2C3.jpg")),
                RestoreItem(trashedURL: harness.url("\(bin)/$RD4E5F6.txt"), originalURL: harness.url("USB/Notes/todo.txt"),
                            windowsInfoURL: harness.url("\(bin)/$ID4E5F6.txt")),
            ]
        }

        @Test func restoringAWindowsItemMovesItToItsOriginAndRemovesBothFiles() async throws {
            let harness = try EngineHarness()
            let items = try Self.recycleBin(harness)
            #expect(items.allSatisfy { $0.isFromOtherComputer }, "Recycle Bin items belong to another computer")
            harness.interaction.answer(["restoreOtherUsersItems": .restore])
            let outcome = try await harness.run(RestoreJob(items: items, services: harness.services))
            #expect(!outcome.wasCancelled)
            #expect(harness.contents("USB/Photos/x.jpg") == "photo", "E:\\Photos\\x.jpg → /Volumes/X/Photos/x.jpg")
            #expect(harness.contents("USB/Notes/todo.txt") == "todo")
            #expect(harness.names("USB/$RECYCLE.BIN/\(Self.sid)").isEmpty, "both the $R and the $I files are gone")
            #expect(harness.interaction.askedQuestions.count == 1, "asks once for all items")
            let question = try #require(harness.interaction.askedQuestions.first)
            guard case .restoreOtherUsersItems(let names, let count) = question.kind else {
                Issue.record("expected the restore confirmation, got \(question.kind)")
                return
            }
            #expect(names == ["x.jpg", "todo.txt"] && count == 2)
            let text = texts { (question.message, question.informativeText) }
            #expect(text.en.0 == "2 items were deleted on other computers or by other users. Do you want to restore them?")
            #expect(text.de.0 == "2 Objekte wurden auf anderen Computern oder von anderen Benutzern gelöscht. Möchtest du sie wiederherstellen?")
            #expect(text.en.1 == "x.jpg\ntodo.txt")
            #expect(question.choices == [.restore, .cancel])
            #expect(question.defaultChoice == .restore && question.safeChoice == .cancel)
            let titles = texts { OperationChoice.restore.title }
            #expect(titles.en == "Restore" && titles.de == "Wiederherstellen")
        }

        @Test func cancelLeavesTheRecycleBinUntouched() async throws {
            let harness = try EngineHarness()
            let items = try Self.recycleBin(harness)
            harness.interaction.answer(["restoreOtherUsersItems": .cancel])
            let outcome = try await harness.run(RestoreJob(items: items, services: harness.services))
            #expect(outcome.wasCancelled)
            #expect(harness.names("USB/$RECYCLE.BIN/\(Self.sid)") == ["$IA1B2C3.jpg", "$ID4E5F6.txt", "$RA1B2C3.jpg", "$RD4E5F6.txt"])
            #expect(!harness.exists("USB/Photos") && !harness.exists("USB/Notes"))
        }

        @Test func aSkippedItemKeepsItsInformationFile() async throws {
            let harness = try EngineHarness()
            let items = try Self.recycleBin(harness)
            try harness.file("USB/Photos/x.jpg", "already there")
            harness.interaction.answer(["restoreOtherUsersItems": .restore])
            harness.interaction.resolveAll(.skip)
            _ = try await harness.run(RestoreJob(items: items, services: harness.services))
            #expect(harness.contents("USB/Photos/x.jpg") == "already there")
            #expect(harness.names("USB/$RECYCLE.BIN/\(Self.sid)") == ["$IA1B2C3.jpg", "$RA1B2C3.jpg"], "the skipped pair stays complete")
            #expect(harness.contents("USB/Notes/todo.txt") == "todo")
        }

        @Test func anotherMacsItemAsksOnceAndOwnItemsNever() async throws {
            let harness = try EngineHarness()
            try harness.file("USB/.Trashes/501/report.txt", "r")
            let foreign = RestoreItem(trashedURL: harness.url("USB/.Trashes/501/report.txt"), originalURL: harness.url("USB/Docs/report.txt"),
                                      isFromOtherComputer: true)
            harness.interaction.answer(["restoreOtherUsersItems": .restore])
            _ = try await harness.run(RestoreJob(items: [foreign], services: harness.services))
            #expect(harness.contents("USB/Docs/report.txt") == "r")
            let question = try #require(harness.interaction.askedQuestions.first)
            let text = texts { question.message }
            #expect(text.en == "“report.txt” was deleted on another computer or by another user. Do you want to restore it?")
            #expect(text.de == "„report.txt“ wurde auf einem anderen Computer oder von einem anderen Benutzer gelöscht. Möchtest du es wiederherstellen?")
            // The current user's own items restore without asking.
            try harness.file("Docs/mine.txt", "m")
            _ = try await harness.run(MoveToTrashJob(items: [harness.url("Docs/mine.txt")], services: harness.services))
            _ = try await harness.run(RestoreJob(items: [RestoreItem(trashedURL: harness.trashFolder.appending(component: "mine.txt"))], services: harness.services))
            #expect(harness.contents("Docs/mine.txt") == "m")
            #expect(harness.interaction.askedQuestions.count == 1)
        }
    }
}
