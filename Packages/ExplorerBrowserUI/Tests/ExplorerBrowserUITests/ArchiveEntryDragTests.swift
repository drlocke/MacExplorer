import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerBrowserUI

/// DEV-081: dragging an entry out of an archive promises the file; the receiver's request
/// extracts the entry and writes it under its name.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct ArchiveEntryDragTests {
    /// Asks the promise's delegate to write the file, like a receiver; the completion is built
    /// outside the main actor because the delegate calls it on its own queue.
    nonisolated static func requestWrite(of promise: NSFilePromiseProvider, to url: URL, completion: @escaping @Sendable ((any Error)?) -> Void) {
        promise.delegate?.filePromiseProvider(promise, writePromiseTo: url) { error in completion(error) }
    }

    @Test func draggingAnArchiveEntryPromisesTheExtractedFile() async throws {
        let fixture = try await BrowserFixture.make { fakes, root in
            let archive = URL(filePath: root + "/Users/alex/Downloads/Archive.zip")
            fakes.fileSystem.addFile(archive.path(percentEncoded: false), size: 4_096)
            fakes.archiveListing.setEntries([ArchiveEntry(path: "notes.txt", size: 1_000), ArchiveEntry(path: "docs/plan.pdf", size: 2_000)], of: archive)
        }
        let archive = URL(filePath: fixture.home + "/Downloads/Archive.zip")
        try await fixture.open(location: .archive(archiveURL: archive, innerPath: ""))
        try await eventuallyOnMain("the entries are listed") { fixture.tab.contents.snapshot.items.contains { $0.name == "notes.txt" } }
        let entry = try #require(fixture.tab.contents.snapshot.items.first { $0.name == "notes.txt" })
        #expect(entry.kind == .archiveEntry)

        let view = try #require(fixture.controller?.activeSurface?.itemView)
        let items = fixture.context.dragSource.draggingItems(for: [entry], in: view, iconFrame: { _ in nil }, image: { _ in nil })
        #expect(items.count == 1)
        let promise = try #require(fixture.context.dragSource.lastWriters.first as? NSFilePromiseProvider)
        #expect(promise.fileType == UTType.plainText.identifier)
        let delegate = try #require(promise.delegate)
        #expect(delegate.filePromiseProvider(promise, fileNameForType: promise.fileType) == "notes.txt")
        _ = delegate

        // The receiver asks for the file: the entry is extracted (the fake's extraction folder
        // does not exist, so the copy then reports an error instead of writing a stale file).
        let destination = fixture.temp.url("drop/notes.txt")
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let error: (any Error)? = await withCheckedContinuation { continuation in
            Self.requestWrite(of: promise, to: destination) { continuation.resume(returning: $0) }
        }
        #expect(fixture.fakes.quickLook.recordedCalls.contains("extract:notes.txt"))
        #expect(error != nil)
        #expect(!FileManager.default.fileExists(atPath: destination.path))
    }
    /// The whole way of a promised archive entry: the receiver's request extracts the entry
    /// (into the Quick Look session folder) and the file it gets has the entry's contents under
    /// the entry's name.
    @Test func aPromisedArchiveEntryArrivesWithItsContents() async throws {
        let fixture = try await BrowserFixture.make { fakes, root in
            let archive = URL(filePath: root + "/Users/alex/Downloads/Archive.zip")
            fakes.fileSystem.addFile(archive.path(percentEncoded: false), size: 4_096)
            fakes.archiveListing.setEntries([ArchiveEntry(path: "notes.txt", size: 18)], of: archive)
        }
        let session = fixture.temp.url("session")
        try FileManager.default.createDirectory(at: session, withIntermediateDirectories: true)
        fixture.fakes.quickLook.sessionFolder = session
        fixture.fakes.quickLook.setExtraction { entry, _, destination in
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("contents of \(entry)".utf8).write(to: destination)
        }
        let archive = URL(filePath: fixture.home + "/Downloads/Archive.zip")
        try await fixture.open(location: .archive(archiveURL: archive, innerPath: ""))
        try await eventuallyOnMain("the entries are listed") { fixture.tab.contents.snapshot.items.contains { $0.name == "notes.txt" } }
        let entry = try #require(fixture.tab.contents.snapshot.items.first { $0.name == "notes.txt" })
        let view = try #require(fixture.controller?.activeSurface?.itemView)
        _ = fixture.context.dragSource.draggingItems(for: [entry], in: view, iconFrame: { _ in nil }, image: { _ in nil })
        let promise = try #require(fixture.context.dragSource.lastWriters.first as? NSFilePromiseProvider)

        let destination = fixture.temp.url("drop/notes.txt")
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let error: (any Error)? = await withCheckedContinuation { continuation in
            Self.requestWrite(of: promise, to: destination) { continuation.resume(returning: $0) }
        }
        #expect(error == nil)
        #expect(fixture.fakes.quickLook.recordedCalls.contains("extract:notes.txt"))
        #expect(try String(contentsOf: destination, encoding: .utf8) == "contents of notes.txt")
    }
}
