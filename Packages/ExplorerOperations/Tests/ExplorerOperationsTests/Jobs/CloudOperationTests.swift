import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Copies and moves of cloud items: dataless files, provider errors, removal warnings (OPS-058,
/// OPS-G027, MAC-G041, MAC-G043).
@Suite(.timeLimit(.minutes(3)))
struct CloudOperationTests {
    // MARK: Cloud (MAC-G041, MAC-G043, OPS-058)

    @Test func movingOutOfICloudDriveWarnsOncePerOperation() async throws {
        let harness = try EngineHarness()
        let icloud = try harness.folder("Home/Library/Mobile Documents/com~apple~CloudDocs")
        harness.ubiquity.set(UbiquityInfo(isInICloudDrive: true, isFolder: true), for: icloud)
        let files = try (1...3).map { try harness.file("Home/Library/Mobile Documents/com~apple~CloudDocs/f\($0).txt", "\($0)") }
        harness.ubiquity.set(UbiquityInfo(isInICloudDrive: true, isKeptDownloaded: true), for: files[0])
        try harness.folder("Local")
        harness.interaction.answer(["cloudRemoval": .cancel])
        let cancelled = try await harness.run(TransferJob(mode: .move, sources: files, destination: harness.url("Local"), services: harness.services))
        #expect(cancelled.wasCancelled)
        #expect(files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) }, "Cancel leaves every source in place")
        let question = try #require(harness.interaction.askedQuestions.first)
        #expect(harness.interaction.askedQuestions.count == 1)
        guard case .cloudRemoval(let warning) = question.kind else { return }
        let text = texts { (warning.title, warning.message) }
        #expect(text.en.0 == "Move 3 items out of iCloud Drive?")
        #expect(text.de.0 == "3 Objekte aus iCloud Drive bewegen?")
        #expect(text.en.1 == "They will be removed from iCloud Drive and from your other devices. They will no longer be kept downloaded.")
        #expect(question.choices == [.move, .cancel])
        #expect(question.offersSuppression)
        harness.interaction.answer(["cloudRemoval": .move])
        let moved = try await harness.run(TransferJob(mode: .move, sources: files, destination: harness.url("Local"), services: harness.services))
        #expect(!moved.wasCancelled)
        #expect(harness.names("Local") == ["f1.txt", "f2.txt", "f3.txt"])
        // Undoing the move out does not warn.
        let before = harness.interaction.askedQuestions.count
        _ = try await harness.run(UndoExecutor(services: harness.services).job(for: try #require(moved.undo)))
        #expect(harness.interaction.askedQuestions.count == before)
        #expect(files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
    }

    @Test func copiesOutAndMovesWithinICloudDriveDoNotWarn() async throws {
        let harness = try EngineHarness()
        let icloud = try harness.folder("Cloud")
        harness.ubiquity.set(UbiquityInfo(isInICloudDrive: true, isFolder: true), for: icloud)
        try harness.file("Cloud/a.txt", "a")
        try harness.folder("Cloud/Sub")
        try harness.folder("Local")
        _ = try await harness.copy(["Cloud/a.txt"], to: "Local")
        _ = try await harness.move(["Cloud/a.txt"], to: "Cloud/Sub")
        #expect(harness.interaction.askedQuestions.isEmpty)
        #expect(harness.exists("Cloud/Sub/a.txt") && harness.exists("Local/a.txt"))
    }

    @Test func movingASharedItemOutWarnsEvenWithTheSettingOff() async throws {
        let harness = try EngineHarness(settings: settings { $0.files.iCloudWarnBeforeRemoving = false })
        let shared = try harness.file("Cloud/shared.txt", "s")
        harness.ubiquity.set(UbiquityInfo(isInICloudDrive: true, isShared: true, shareRole: .owner), for: shared)
        try harness.file("Cloud/plain.txt", "p")
        harness.ubiquity.set(UbiquityInfo(isInICloudDrive: true), for: harness.url("Cloud/plain.txt"))
        try harness.folder("Local")
        harness.interaction.answer(["cloudRemoval": .moveAnyway])
        _ = try await harness.move(["Cloud/shared.txt"], to: "Local")
        let question = try #require(harness.interaction.askedQuestions.first)
        guard case .cloudRemoval(let warning) = question.kind else { return }
        let text = texts { (warning.title, warning.message) }
        #expect(text.en.0 == "Move Shared Item?")
        #expect(text.de.0 == "Geteiltes Objekt bewegen?")
        #expect(text.en.1 == "Sharing stops, and other people lose access.")
        #expect(question.choices == [.moveAnyway, .cancel])
        #expect(!question.offersSuppression)
        #expect(harness.exists("Local/shared.txt"))
        // The plain iCloud warning follows the setting.
        _ = try await harness.move(["Cloud/plain.txt"], to: "Local")
        #expect(harness.interaction.askedQuestions.count == 1)
    }

    @Test func datalessFilesAreDownloadedBeforeTheyAreCopied() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        let file = try harness.file("Cloud/online.txt", "content")
        harness.ubiquity.set(UbiquityInfo(isInICloudDrive: true, isDataless: true, providerName: "iCloud Drive"), for: file)
        try harness.folder("Local")
        let recorder = UpdateRecorder(harness.engine.updates())
        let id = await harness.submit(harness.copyJob(["Cloud/online.txt"], to: "Local"))
        _ = try await harness.outcome(of: id)
        #expect(harness.ubiquity.downloaded == [file.path])
        #expect(harness.contents("Local/online.txt") == "content")
        try await eventually(timeout: .seconds(30)) { recorder.details(of: id).contains { $0 == .downloading(itemCount: 1, providerName: "iCloud Drive") } }
        // DEV-066: the phase names the number of items, like ExplorerSystem's CloudProvider.downloadPhaseText.
        let text = texts { OperationStatusDetail.downloading(itemCount: 1, providerName: "iCloud Drive").text }
        #expect(text.en == "Downloading 1 item from iCloud Drive…")
        #expect(text.de == "1 Objekt wird aus iCloud Drive geladen\u{00A0}…")
        let plural = texts { OperationStatusDetail.downloading(itemCount: 3, providerName: "OneDrive").text }
        #expect(plural.en == "Downloading 3 items from OneDrive…")
        #expect(plural.de == "3 Objekte werden aus OneDrive geladen\u{00A0}…")
    }

    @Test func aProviderErrorReplacesABarePOSIXError() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        let cloud = try harness.folder("OneDrive")
        harness.ubiquity.set(UbiquityInfo(isInICloudDrive: false, isUbiquitous: true, providerName: "OneDrive", isFolder: true), for: cloud)
        harness.ubiquity.set(UbiquityInfo(isUbiquitous: true, providerName: "OneDrive"), for: harness.url("OneDrive/x.txt"))
        harness.ubiquity.setProviderError(NSError(domain: ProviderErrorCatalogue.fileProviderDomain, code: -1003), for: cloud)
        try harness.file("A/x.txt", "x")
        harness.hooks.inject(EIO, into: .write, times: 5)
        _ = try await harness.copy(["A/x.txt"], to: "OneDrive")
        let failure = try #require(harness.interaction.askedFailures.first)
        #expect(failure.error.kind == .cloudProvider(code: -1003))
        let presentation = texts { FailurePresentation(failure) }
        #expect(presentation.en.message.contains("because your OneDrive storage is full"))
        #expect(presentation.en.buttons == [.manageStorage, .ok])
    }

    @Test func aTemporarilyUnavailableProviderIsRetriedAutomatically() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        let cloud = try harness.folder("OneDrive")
        harness.ubiquity.set(UbiquityInfo(isUbiquitous: true, providerName: "OneDrive", isFolder: true), for: cloud)
        harness.ubiquity.set(UbiquityInfo(isUbiquitous: true, providerName: "OneDrive"), for: harness.url("OneDrive/x.txt"))
        harness.ubiquity.setProviderError(NSError(domain: ProviderErrorCatalogue.fileProviderDomain, code: -2012), for: cloud)
        try harness.file("A/x.txt", "x")
        harness.hooks.inject(EIO, into: .write, times: 1)
        _ = try await harness.copy(["A/x.txt"], to: "OneDrive")
        #expect(harness.interaction.askedFailures.isEmpty, "the automatic retry succeeded")
        #expect(harness.contents("OneDrive/x.txt") == "x")
    }

    @Test func serverUnreachableOnWriteIsNoCloudError() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        let cloud = try harness.folder("OneDrive")
        harness.ubiquity.set(UbiquityInfo(isUbiquitous: true, providerName: "OneDrive", isFolder: true), for: cloud)
        harness.ubiquity.setProviderError(NSError(domain: ProviderErrorCatalogue.fileProviderDomain, code: -1004), for: cloud)
        try harness.file("A/x.txt", "x")
        _ = try await harness.copy(["A/x.txt"], to: "OneDrive")
        #expect(harness.interaction.askedFailures.isEmpty)
        #expect(harness.contents("OneDrive/x.txt") == "x")
    }
}
