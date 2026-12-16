import AppKit
import ExplorerCore
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// File promises of other apps (OPS-007). AppKit lets `receivePromisedFiles` run only while a
/// drag is performed, so receiving begins when the drop's contents are read inside the drag
/// callback; the move job into the destination (with its conflict check: a name that exists asks
/// "Replace or Skip Files") waits for the files, and the staging folder goes after the job, also
/// after a cancelled one. Promises on a pasteboard that is not a drag's are never received.
@MainActor
@Suite("File promises", .timeLimit(.minutes(3)), .limitedConcurrency) struct FilePromiseTests {
    /// A promise source like Mail or Photos.
    private nonisolated final class PromiseSource: NSObject, NSFilePromiseProviderDelegate, @unchecked Sendable {
        // @unchecked: stateless; AppKit calls the delegate on its queues.
        func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
            filePromiseProvider.userInfo as? String ?? "Untitled"
        }

        func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, writePromiseTo url: URL, completionHandler: @escaping ((any Error)?) -> Void) {
            completionHandler(nil)
        }
    }

    /// Puts promises of `names` on the fixture's private pasteboard.
    private func writePromises(_ names: [String], to fixture: ModelFixture, source: PromiseSource) {
        let providers = names.map { name in
            let provider = NSFilePromiseProvider(fileType: "com.adobe.pdf", delegate: source)
            provider.userInfo = name
            return provider
        }
        fixture.testPasteboard.pasteboard.clearContents()
        fixture.testPasteboard.pasteboard.writeObjects(providers)
    }

    // MARK: OPS-007

    @Test func aDropBeginsReceivingInsideTheDragAndMovesTheFilesWhenTheyArrive() async throws {
        let fixture = try await ModelFixture.make()
        let staging = FakePromiseStaging()
        fixture.app.dragPasteboard.staging = staging
        let source = PromiseSource()
        writePromises(["Invoice.pdf", "Photo.pdf"], to: fixture, source: source)
        fixture.fakes.pasteboard.actsAsDragPasteboard = true

        // Reading the drop's contents (inside performDragOperation) begins receiving at once,
        // into a staging folder on the destination's volume.
        let destination = fixture.url("Documents")
        let content = fixture.app.dragPasteboard.content(of: fixture.fakes.pasteboard, destination: destination)
        guard case .promises(let receivers) = content else {
            Issue.record("promises: \(content)")
            return
        }
        #expect(receivers.count == 2)
        #expect(staging.receptions.count == 1, "receiving began synchronously, before the drag ended")
        #expect(staging.destinations == [destination])

        // The job waits for the files.
        let drop = Task { await fixture.app.dragPasteboard.perform(content, operation: .copy, into: destination, origin: .none) }
        await fixture.settle()
        #expect(fixture.fakes.jobs.intents.isEmpty, "nothing moves before the promises are fulfilled")
        let staged = [staging.stagingFolder.appending(component: "Invoice.pdf"), staging.stagingFolder.appending(component: "Photo.pdf")]
        try #require(staging.receptions.first).complete(.success(staged))
        let id = try #require(await drop.value)
        guard case .move(let sources, let target)? = fixture.fakes.jobs.intents.last else {
            Issue.record("a move from the staging folder: \(fixture.fakes.jobs.intents)")
            return
        }
        #expect(sources == staged)
        #expect(target == destination)

        // A cancelled job removes the staging folder too.
        #expect(staging.removed.isEmpty)
        fixture.fakes.runner.finish(id, outcome: OperationOutcome(wasCancelled: true))
        try await eventuallyOnMain("the staging folder is removed") { staging.removed == [staging.stagingFolder] }
    }

    @Test func promisesOnAPasteboardThatIsNotADragsAreNeverReceived() async throws {
        let fixture = try await ModelFixture.make()
        let staging = FakePromiseStaging()
        fixture.app.dragPasteboard.staging = staging
        writePromises(["Invoice.pdf"], to: fixture, source: PromiseSource())

        // Paste: AppKit cannot receive promises outside a drag; nothing is pasted, nothing raises.
        let result = await fixture.app.clipboard.paste(into: fixture.url("Documents"), origin: .none)
        #expect(result == .nothingToPaste)
        #expect(staging.receptions.isEmpty)
        #expect(fixture.fakes.jobs.intents.isEmpty)
    }

    @Test func failedReceptionsReportAndCleanUp() async throws {
        let fixture = try await ModelFixture.make()
        let staging = FakePromiseStaging()
        fixture.app.dragPasteboard.staging = staging
        writePromises(["Invoice.pdf"], to: fixture, source: PromiseSource())
        fixture.fakes.pasteboard.actsAsDragPasteboard = true
        let content = fixture.app.dragPasteboard.content(of: fixture.fakes.pasteboard)
        try #require(staging.receptions.first).complete(.failure(ExplorerError(.readFailed)))
        let id = await fixture.app.dragPasteboard.perform(content, operation: .copy, into: fixture.url("Documents"), origin: .none)
        #expect(id == nil)
        #expect(fixture.fakes.sounds.sounds.contains("beep"))
        #expect(staging.removed == [staging.stagingFolder])
        #expect(fixture.fakes.jobs.intents.isEmpty)
    }

    @Test func aReceptionNoDropClaimsIsRemovedLater() async throws {
        let fixture = try await ModelFixture.make()
        let staging = FakePromiseStaging()
        fixture.app.dragPasteboard.staging = staging
        writePromises(["Invoice.pdf"], to: fixture, source: PromiseSource())
        fixture.fakes.pasteboard.actsAsDragPasteboard = true
        _ = fixture.app.dragPasteboard.content(of: fixture.fakes.pasteboard)
        #expect(staging.receptions.count == 1)
        fixture.scheduler.advance(by: DragPasteboard.unclaimedReceptionLifetime + 1)
        try await eventuallyOnMain("the unclaimed staging folder is removed") { staging.removed == [staging.stagingFolder] }
    }

    @Test func theCollectorWaitsForEveryPromiseOfTheDrop() async throws {
        let results = ResultBox()
        let collector = PromiseCollector(expected: 3) { results.set($0) }
        collector.add(URL(filePath: "/Staging/a.pdf"), error: nil)
        collector.add(URL(filePath: "/Staging/b.pdf"), error: ExplorerError(.readFailed))
        #expect(results.value == nil)
        collector.add(URL(filePath: "/Staging/c.pdf"), error: nil)
        #expect(results.value == .success([URL(filePath: "/Staging/a.pdf"), URL(filePath: "/Staging/c.pdf")]), "the files that arrived are moved")

        let failed = ResultBox()
        let failing = PromiseCollector(expected: 1) { failed.set($0) }
        failing.add(URL(filePath: "/Staging/x.pdf"), error: ExplorerError(.readFailed))
        guard case .failure? = failed.value else {
            Issue.record("no file arrived: the error is reported")
            return
        }
    }

    private nonisolated final class ResultBox: @unchecked Sendable {
        // @unchecked: every access goes through `lock`.
        private let lock = NSLock()
        private var stored: Result<[URL], ExplorerError>?
        var value: Result<[URL], ExplorerError>? { lock.withLock { stored } }
        func set(_ result: Result<[URL], ExplorerError>) { lock.withLock { stored = result } }
    }
}
