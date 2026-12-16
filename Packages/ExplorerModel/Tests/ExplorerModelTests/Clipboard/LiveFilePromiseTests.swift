import AppKit
import ExplorerCore
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerModel

/// File promises received by the production staging over the real file system and operation
/// engine (OPS-007): the staging folder is created on the destination's volume, the promised
/// files arrive under their promised names and move into the destination through the conflict
/// pipeline ("Replace or Skip Files" for a name that exists), and the real staging folder is
/// removed after the job, also after a cancelled one. AppKit receives promises only during a real
/// drag, so the test fulfils them the way a promise source does: it writes each promised file
/// into the folder the staging hands out and reports it to the staging's reader.
@MainActor
@Suite("Live file promises", .timeLimit(.minutes(3)), .limitedConcurrency) struct LiveFilePromiseTests {
    /// Fulfils one promise per receiver, in order, with `names` and `contents`.
    nonisolated final class PromiseFulfiller: Sendable {
        private let pending: Mutex<[(name: String, contents: String)]>
        private let folders = Mutex<[URL]>([])

        init(_ files: [(name: String, contents: String)]) {
            pending = Mutex(files)
        }

        /// The staging folders the promises were written into.
        var stagingFolders: [URL] { folders.withLock { $0 } }

        /// ``LiveFilePromiseStaging/Receive``: writes the next promised file on the queue and
        /// reports it.
        func receive(_ receiver: NSFilePromiseReceiver, into folder: URL, queue: OperationQueue, reader: @escaping @Sendable (URL, (any Error)?) -> Void) {
            guard let file = pending.withLock({ $0.isEmpty ? nil : $0.removeFirst() }) else { return }
            folders.withLock { $0.append(folder) }
            queue.addOperation {
                let target = folder.appending(component: file.name) // posix-name: the promised file's POSIX name
                do {
                    try Data(file.contents.utf8).write(to: target)
                    reader(target, nil)
                } catch {
                    reader(target, error)
                }
            }
        }
    }

    /// A promise source like Mail or Photos (only its names reach the pasteboard).
    private nonisolated final class PromiseSource: NSObject, NSFilePromiseProviderDelegate, @unchecked Sendable {
        // @unchecked: stateless; AppKit calls the delegate on its queues.
        func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
            filePromiseProvider.userInfo as? String ?? "Untitled"
        }

        func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, writePromiseTo url: URL, completionHandler: @escaping ((any Error)?) -> Void) {
            completionHandler(nil)
        }
    }

    private static func volumeIdentifier(of url: URL) throws -> NSObject? {
        try url.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
    }

    /// Puts promises of `names` on the fixture's private pasteboard and makes it a drag's.
    private func writePromises(_ names: [String], to fixture: LiveModelFixture, source: PromiseSource) {
        let providers = names.map { name in
            let provider = NSFilePromiseProvider(fileType: "com.adobe.pdf", delegate: source)
            provider.userInfo = name
            return provider
        }
        fixture.testPasteboard.pasteboard.clearContents()
        fixture.testPasteboard.pasteboard.writeObjects(providers)
        fixture.fakes.pasteboard.actsAsDragPasteboard = true
    }

    /// Installs the production staging with the fulfiller.
    private func installStaging(_ fulfiller: PromiseFulfiller, in fixture: LiveModelFixture) throws {
        let fallback = try fixture.temp.createFolder("Temporary")
        fixture.app.dragPasteboard.staging = LiveFilePromiseStaging(temporaryDirectory: fallback) { receiver, folder, queue, reader in
            fulfiller.receive(receiver, into: folder, queue: queue, reader: reader)
        }
    }

    // MARK: OPS-007

    @Test func theStagingFolderIsCreatedOnTheDestinationsVolumeAndRemovedAgain() async throws {
        let directory = try TemporaryDirectory(prefix: "ExplorerModelPromiseStaging")
        let destination = try directory.createFolder("Inbox")
        let staging = try LiveFilePromiseStaging.makeStagingFolder(appropriateFor: destination, fallback: directory.url)
        var isFolder: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: staging.path, isDirectory: &isFolder) && isFolder.boolValue)
        #expect(try Self.volumeIdentifier(of: staging) == Self.volumeIdentifier(of: destination), "the move into the destination is a rename")
        #expect(staging.modelPath != destination.modelPath)
        // Without a destination the fallback's volume is used.
        let fallback = try LiveFilePromiseStaging.makeStagingFolder(appropriateFor: nil, fallback: directory.url)
        #expect(try Self.volumeIdentifier(of: fallback) == Self.volumeIdentifier(of: directory.url))

        let service = LiveFilePromiseStaging(temporaryDirectory: directory.url)
        await service.removeStaging(staging)
        await service.removeStaging(fallback)
        #expect(!FileManager.default.fileExists(atPath: staging.path))
        #expect(!FileManager.default.fileExists(atPath: fallback.path))
    }

    @Test func promisedFilesArriveUnderTheirNamesAndAnExistingNameAsksReplaceOrSkip() async throws {
        let fixture = try await LiveModelFixture.make()
        _ = try fixture.temp.createFile("Users/alex/Documents/Invoice.pdf", contents: "old invoice")
        let destination = fixture.url("Documents", isDirectory: true)
        let fulfiller = PromiseFulfiller([("Invoice.pdf", "new invoice"), ("Photo.pdf", "photo")])
        try installStaging(fulfiller, in: fixture)
        writePromises(["Invoice.pdf", "Photo.pdf"], to: fixture, source: PromiseSource())

        // Inside performDragOperation: the contents are read and receiving begins.
        let content = fixture.app.dragPasteboard.content(of: fixture.fakes.pasteboard, destination: destination)
        guard case .promises(let receivers) = content else {
            Issue.record("promises: \(content)")
            return
        }
        #expect(receivers.count == 2)
        let id = try #require(await fixture.app.dragPasteboard.perform(content, operation: .copy, into: destination, origin: .none))
        let state = await fixture.app.operations.completion(of: id)
        #expect(state?.failure == nil)

        // The existing name asked "Replace or Skip Files" (answered Skip): the old file stays.
        #expect(fixture.dialogs.callNames.contains("resolveConflicts"), "\(fixture.dialogs.callNames)")
        guard case .resolveConflicts(let conflicts, _)? = fixture.dialogs.calls.first(where: { $0.name == "resolveConflicts" }) else { return }
        #expect(conflicts.map { $0.destination.lastPathComponent } == ["Invoice.pdf"])
        #expect(try String(contentsOf: destination.appending(component: "Invoice.pdf"), encoding: .utf8) == "old invoice")
        #expect(try String(contentsOf: destination.appending(component: "Photo.pdf"), encoding: .utf8) == "photo", "the promised file under its name")

        // The real staging folder was on the destination's volume and is gone after the job.
        let staging = try #require(fulfiller.stagingFolders.first)
        #expect(Set(fulfiller.stagingFolders.map(\.modelPath)).count == 1, "one staging folder per drop")
        #expect(!staging.modelPath.hasPrefix(destination.modelPath + "/"), "nothing is staged inside the destination")
        try await eventuallyOnMain("the staging folder is removed") { !FileManager.default.fileExists(atPath: staging.path) }
    }

    @Test func aCancelledJobRemovesTheRealStagingFolder() async throws {
        let fixture = try await LiveModelFixture.make()
        _ = try fixture.temp.createFile("Users/alex/Documents/Invoice.pdf", contents: "old invoice")
        let destination = fixture.url("Documents", isDirectory: true)
        let fulfiller = PromiseFulfiller([("Invoice.pdf", "new invoice")])
        try installStaging(fulfiller, in: fixture)
        writePromises(["Invoice.pdf"], to: fixture, source: PromiseSource())
        fixture.dialogs.conflictAnswer = { ConflictAnswer.all(.cancel, for: $0) }

        let content = fixture.app.dragPasteboard.content(of: fixture.fakes.pasteboard, destination: destination)
        let id = try #require(await fixture.app.dragPasteboard.perform(content, operation: .copy, into: destination, origin: .none))
        let state = await fixture.app.operations.completion(of: id)
        #expect(state?.outcome?.wasCancelled == true, "Cancel in Replace or Skip Files cancels the job")
        #expect(try String(contentsOf: destination.appending(component: "Invoice.pdf"), encoding: .utf8) == "old invoice")
        let staging = try #require(fulfiller.stagingFolders.first)
        try await eventuallyOnMain("the staging folder of the cancelled job is removed") { !FileManager.default.fileExists(atPath: staging.path) }
    }
}
