import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

extension CloudRemovalCheckTests {
    /// Desktop & Documents in iCloud (MAC-G044): while `~/Documents` reports `isUbiquitousItem`,
    /// its contents count as iCloud Drive, so moving them to another volume shows the MAC-G041
    /// sheet. The production ``SystemUbiquityInfo`` is used with an injected folder check (the real
    /// `isUbiquitousItemKey` of a temporary folder is always false).
    @Suite(.timeLimit(.minutes(3)))
    struct SyncedDocuments {
        /// A harness whose cloud facts come from ``SystemUbiquityInfo`` over the harness home.
        static func harness(documentsSynced: Bool) throws -> EngineHarness {
            let harness = try EngineHarness()
            let home = harness.url("Home")
            harness.rebuild { services in
                services.ubiquity = SystemUbiquityInfo(homeDirectory: home, isSyncedHomeFolder: { folder in
                    documentsSynced && folder.lastPathComponent == "Documents"
                })
            }
            return harness
        }

        @Test func syncedDocumentsCountAsICloudDrive() throws {
            let harness = try Self.harness(documentsSynced: true)
            let file = try harness.file("Home/Documents/Report.txt", "r")
            let info = harness.services.ubiquity.info(for: file)
            #expect(info.isInICloudDrive && info.isUbiquitous)
            let desktop = try harness.file("Home/Desktop/note.txt", "n")
            #expect(!harness.services.ubiquity.info(for: desktop).isInICloudDrive, "only the synced folder counts")
            #expect(!harness.services.ubiquity.info(for: try harness.file("Other/x.txt")).isInICloudDrive)
        }

        @Test(.enabled(if: DiskImage.isSupported)) func movingFromSyncedDocumentsToAnExternalVolumeShowsTheSheet() async throws {
            let image = try await DiskImage.make(.apfs)
            let harness = try Self.harness(documentsSynced: true)
            let file = try harness.file("Home/Documents/a.txt", "a")
            harness.interaction.answer(["cloudRemoval": .cancel])
            let cancelled = try await harness.run(TransferJob(mode: .move, sources: [file], destination: image.mountPoint, services: harness.services))
            #expect(cancelled.wasCancelled)
            #expect(harness.exists("Home/Documents/a.txt"), "Cancel leaves the source in place")
            #expect(!FileManager.default.fileExists(atPath: image.url("a.txt").path))
            let question = try #require(harness.interaction.askedQuestions.first)
            #expect(harness.interaction.askedQuestions.count == 1)
            guard case .cloudRemoval(let warning) = question.kind else {
                Issue.record("expected the iCloud sheet, got \(question.kind)")
                return
            }
            #expect(warning.kind == .moveOut)
            let text = texts { (warning.title, warning.message) }
            #expect(text.en.0 == "Move “a.txt” out of iCloud Drive?")
            #expect(text.de.0 == "„a.txt“ aus iCloud Drive bewegen?")
            #expect(text.en.1 == "It will be removed from iCloud Drive and from your other devices.")
            #expect(question.choices == [.move, .cancel])
            harness.interaction.answer(["cloudRemoval": .move])
            let moved = try await harness.run(TransferJob(mode: .move, sources: [file], destination: image.mountPoint, services: harness.services))
            #expect(!moved.wasCancelled)
            #expect(FileManager.default.fileExists(atPath: image.url("a.txt").path))
            #expect(!harness.exists("Home/Documents/a.txt"))
        }

        @Test func movingWithinSyncedDocumentsDoesNotWarn() async throws {
            let harness = try Self.harness(documentsSynced: true)
            try harness.file("Home/Documents/a.txt", "a")
            try harness.folder("Home/Documents/Sub")
            _ = try await harness.move(["Home/Documents/a.txt"], to: "Home/Documents/Sub")
            #expect(harness.interaction.askedQuestions.isEmpty)
            #expect(harness.exists("Home/Documents/Sub/a.txt"))
        }

        @Test func documentsThatAreNotSyncedShowNoSheet() async throws {
            let harness = try Self.harness(documentsSynced: false)
            try harness.file("Home/Documents/a.txt", "a")
            try harness.folder("Local")
            let outcome = try await harness.move(["Home/Documents/a.txt"], to: "Local")
            #expect(!outcome.wasCancelled)
            #expect(harness.interaction.askedQuestions.isEmpty)
            #expect(harness.exists("Local/a.txt"))
        }
    }
}
