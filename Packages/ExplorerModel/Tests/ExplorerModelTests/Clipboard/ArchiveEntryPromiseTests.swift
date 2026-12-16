import AppKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerTestSupport
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerModel

/// DEV-081: dragging an entry out of a browsed archive writes a file promise; when the receiver
/// (Finder, Mail …) asks, the entry is extracted from the real archive and written under its name.
@MainActor
@Suite("Archive entry promises", .timeLimit(.minutes(3)), .limitedConcurrency) struct ArchiveEntryPromiseTests {
    /// Waits for a promise to be written into `target`.
    private func fulfil(_ provider: NSFilePromiseProvider, into target: URL) async throws {
        let delegate = try #require(provider.delegate)
        let error: (any Error)? = await withCheckedContinuation { continuation in
            delegate.filePromiseProvider(provider, writePromiseTo: target) { continuation.resume(returning: $0) }
        }
        if let error { throw error }
    }

    @Test func anArchiveEntryIsDraggedOutAsAPromiseOfTheExtractedFile() async throws {
        let fixture = try await LiveModelFixture.make { services, temp in
            services.quickLook = LiveQuickLookFiles(temporaryDirectory: try temp.createFolder("Temporary"),
                                                    archives: ArchiveReader(processRunner: ProcessRunner()), fileSystem: FileSystemService())
        }
        // A real ZIP with one entry.
        let source = try fixture.temp.createFolder("Source")
        _ = try fixture.temp.createFile("Source/Report.txt", contents: "quarterly numbers")
        let archive = fixture.url("Documents/Reports.zip")
        let zip = Process()
        zip.executableURL = URL(filePath: "/usr/bin/ditto")
        zip.arguments = ["-c", "-k", "--sequesterRsrc", source.appending(component: "Report.txt").path, archive.path]
        try zip.run()
        zip.waitUntilExit()
        try #require(zip.terminationStatus == 0)

        let entry = FileItem(url: archive, name: "Report.txt", kind: .archiveEntry, contentType: .plainText, size: 17, archivePath: "Report.txt")
        let writers = fixture.app.dragPasteboard.draggingWriters(for: [entry, FileItem(url: fixture.url("Documents/plain.txt"), kind: .file)])
        #expect(writers.count == 2)
        #expect(writers[1] is NSURL, "an ordinary item is dragged as its file URL")
        let provider = try #require(writers[0] as? NSFilePromiseProvider)
        #expect(provider.fileType == UTType.plainText.identifier)
        #expect(provider.delegate?.filePromiseProvider(provider, fileNameForType: provider.fileType) == "Report.txt", "the promised name")

        // The receiver asks: the entry is extracted and written to its destination.
        let destination = try fixture.temp.createFolder("Receiver")
        let target = destination.appending(component: "Report.txt")
        try await fulfil(provider, into: target)
        #expect(try String(contentsOf: target, encoding: .utf8) == "quarterly numbers")
    }

    @Test func aMissingEntryFailsThePromise() async throws {
        let fixture = try await LiveModelFixture.make { services, temp in
            services.quickLook = LiveQuickLookFiles(temporaryDirectory: try temp.createFolder("Temporary"),
                                                    archives: ArchiveReader(processRunner: ProcessRunner()), fileSystem: FileSystemService())
        }
        let entry = FileItem(url: fixture.url("Documents/Missing.zip"), name: "Gone.txt", kind: .archiveEntry, archivePath: "Gone.txt")
        let provider = fixture.app.dragPasteboard.promiseProvider(forArchiveEntry: entry)
        let target = try fixture.temp.createFolder("Receiver").appending(component: "Gone.txt")
        await #expect(throws: (any Error).self) { try await fulfil(provider, into: target) }
        #expect(!FileManager.default.fileExists(atPath: target.path))
    }
}
