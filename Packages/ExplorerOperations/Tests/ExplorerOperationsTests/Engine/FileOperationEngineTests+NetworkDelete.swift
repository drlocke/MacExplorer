import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerOperations

extension FileOperationEngineTests {
    /// Deleting on volumes without a usable Trash (DEV-054): Move to Trash never tries the Trash
    /// there and goes straight to "“X” can't be moved to the Trash. Do you want to delete it
    /// immediately?" (OPS-078) with "Apply to all current items"; nothing is undoable.
    @Suite(.timeLimit(.minutes(3)))
    struct NetworkDelete {
        /// A Trash that must never be used: every call is counted (the test fails on any) and
        /// throws, so a trash attempt can't succeed silently either.
        final class ForbiddenTrash: TrashProviding {
            private let calls = Mutex<[String]>([])

            var attempts: [String] { calls.withLock { $0 } }

            func moveToTrash(_ url: URL) throws -> URL {
                calls.withLock { $0.append(url.lastPathComponent) }
                throw ExplorerError(.accessDenied, url: url)
            }

            func trashFolders(onVolumeOf volume: URL?) -> [URL] { [] }
        }

        /// The temporary folder's volume as a share without a Trash.
        static let withoutTrash: @Sendable (inout VolumeCapability) -> Void = { capability in
            capability.supportsTrash = false
        }

        @Test func networkAndReadOnlyVolumesHaveNoTrash() {
            let share = VolumeCapability(mountPoint: "/Volumes/Share", device: 70, name: "Share", fileSystemType: "smbfs", isLocal: false)
            #expect(!share.supportsTrash, "SMB shares have no usable Trash")
            for type in ["nfs", "webdav", "afpfs", "ftp", "cifs"] {
                #expect(!VolumeCapability(mountPoint: "/Volumes/N", device: 71, name: "N", fileSystemType: type).supportsTrash, "\(type)")
            }
            let readOnly = VolumeCapability(mountPoint: "/Volumes/DVD", device: 72, name: "DVD", fileSystemType: "cd9660", isReadOnly: true)
            #expect(!readOnly.supportsTrash)
            let local = VolumeCapability(mountPoint: "/Volumes/USB", device: 73, name: "USB", fileSystemType: "exfat", isRemovable: true)
            #expect(local.supportsTrash, "local writable volumes keep the Trash")
            let overridden = VolumeCapability(mountPoint: "/", device: 74, name: "Mac", fileSystemType: "apfs", supportsTrash: false)
            #expect(!overridden.supportsTrash)
        }

        @Test func theTemporaryFolderVolumeSupportsTheTrash() throws {
            let directory = try TemporaryDirectory()
            let capability = try VolumeCapabilities().capability(for: directory.url)
            #expect(capability.isLocal && !capability.isReadOnly)
            #expect(capability.supportsTrash)
        }

        @Test func moveToTrashAsksAtOnceWithoutATrashAttempt() async throws {
            let trash = ForbiddenTrash()
            let harness = try EngineHarness(adjust: Self.withoutTrash, trash: trash)
            let file = try harness.file("Share/report.txt", "r")
            harness.interaction.answer(["trashUnavailable": .delete])
            let outcome = try await harness.run(MoveToTrashJob(items: [file], services: harness.services))
            #expect(trash.attempts.isEmpty, "no trashItem call on a volume without a Trash")
            #expect(!harness.exists("Share/report.txt"), "Delete removes the file")
            #expect(outcome.undo == nil, "no undo entry is registered")
            #expect(harness.ledger.records.isEmpty)
            let question = try #require(harness.interaction.askedQuestions.first)
            #expect(harness.interaction.askedQuestions.count == 1)
            guard case .trashUnavailable(let names, let count) = question.kind else {
                Issue.record("expected the trash-unavailable question, got \(question.kind)")
                return
            }
            #expect(names == ["report.txt"] && count == 1)
            let text = texts { (question.message, question.informativeText) }
            #expect(text.en.0 == "“report.txt” can’t be moved to the Trash. Do you want to delete it immediately?")
            #expect(text.de.0 == "„report.txt“ kann nicht in den Papierkorb gelegt werden. Möchtest du es sofort löschen?")
            #expect(text.en.1 == "You can’t undo this action.")
            #expect(text.de.1 == "Du kannst diese Aktion nicht widerrufen.")
            #expect(question.choices.contains(.delete) && question.choices.contains(.cancel))
            #expect(question.defaultChoice == .cancel)
            #expect(question.offersApplyToAll)
            #expect(OperationChoice.delete.isDestructive)
        }

        @Test func applyToAllAnswersOnceForAMultiSelection() async throws {
            let trash = ForbiddenTrash()
            let harness = try EngineHarness(adjust: Self.withoutTrash, trash: trash)
            let files = try (1...4).map { try harness.file("Share/f\($0).txt", "\($0)") }
            harness.interaction.answer(["trashUnavailable": .delete], appliesToAll: true)
            let outcome = try await harness.run(MoveToTrashJob(items: files, services: harness.services))
            #expect(harness.interaction.askedQuestions.count == 1, "Apply to all current items")
            #expect(harness.names("Share").isEmpty)
            #expect(trash.attempts.isEmpty)
            #expect(outcome.undo == nil)
            #expect(!outcome.wasCancelled)
        }

        @Test func cancelLeavesEveryItemOnTheShare() async throws {
            let trash = ForbiddenTrash()
            let harness = try EngineHarness(adjust: Self.withoutTrash, trash: trash)
            let files = try (1...2).map { try harness.file("Share/f\($0).txt", "\($0)") }
            harness.interaction.answer(["trashUnavailable": .cancel])
            let outcome = try await harness.run(MoveToTrashJob(items: files, services: harness.services))
            #expect(outcome.wasCancelled)
            #expect(harness.names("Share") == ["f1.txt", "f2.txt"])
            #expect(trash.attempts.isEmpty)
            #expect(harness.interaction.askedQuestions.count == 1)
        }

        @Test func skipKeepsTheItemAndContinues() async throws {
            let trash = ForbiddenTrash()
            let harness = try EngineHarness(adjust: Self.withoutTrash, trash: trash)
            let files = try ["keep", "gone"].map { try harness.file("Share/\($0).txt", $0) }
            harness.interaction.onQuestion { question in
                guard case .trashUnavailable(let names, _) = question.kind else { return OperationAnswer(question.safeChoice) }
                return OperationAnswer(names == ["keep.txt"] ? .skip : .delete)
            }
            let outcome = try await harness.run(MoveToTrashJob(items: files, services: harness.services))
            #expect(harness.names("Share") == ["keep.txt"])
            #expect(outcome.skippedItems.map(\.lastPathComponent) == ["keep.txt"])
            #expect(trash.attempts.isEmpty)
        }

        @Test func thePlannerRoutesItemsWithoutTrashToTheQuestion() async throws {
            let trash = ForbiddenTrash()
            let harness = try EngineHarness(adjust: Self.withoutTrash, trash: trash)
            let file = try harness.file("Share/a.txt", "a")
            let plan = await DeletePlanner.plan([file], permanently: false, settings: settings { $0.files.confirmTrash = true }, services: harness.services)
            #expect(plan.unavailableTrashItems == [file])
            #expect(plan.trashItems.isEmpty && plan.immediateItems.isEmpty)
            #expect(!plan.registersUndo)
            #expect(plan.confirmation == nil, "the job's delete-immediately question is the only confirmation")
            let job = try #require(plan.job(services: harness.services) as? MoveToTrashJob)
            #expect(job.confirmation == .alreadyConfirmed)
            harness.interaction.answer(["trashUnavailable": .delete])
            let outcome = try await harness.run(job)
            #expect(harness.interaction.askedQuestions.count == 1, "already confirmed plans still ask for items without a Trash")
            #expect(!harness.exists("Share/a.txt"))
            #expect(outcome.undo == nil)
            #expect(trash.attempts.isEmpty)
        }

        @Test func aTrashAttemptThatFailsStillOffersTheQuestion() async throws {
            // A volume that claims a Trash but refuses trashItem (OPS-078 fallback).
            let harness = try EngineHarness(unavailableTrash: { _ in true })
            let file = try harness.file("A/a.txt", "a")
            harness.interaction.answer(["trashUnavailable": .delete])
            _ = try await harness.run(MoveToTrashJob(items: [file], services: harness.services))
            #expect(!harness.exists("A/a.txt"))
            #expect(harness.interaction.askedQuestions.count == 1)
        }
    }
}
