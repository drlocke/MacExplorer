import Darwin
import ExplorerCore
import ExplorerFileSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// The temporary files of Quick Look (MAC-G008): archive entries are extracted read-only with
/// the archive's quarantine into the session folder, which goes when the panel closes; folders of
/// earlier sessions older than 24 hours go at launch.
@Suite("Quick Look files", .timeLimit(.minutes(1))) struct QuickLookFilesTests {
    static let quarantine = Data("0083;66f00000;Safari;F0E1D2C3-0000-4000-8000-000000000000".utf8)

    private func makeFiles(in temp: TemporaryDirectory) -> LiveQuickLookFiles {
        LiveQuickLookFiles(temporaryDirectory: temp.url("tmp"), archives: ArchiveReader(), fileSystem: FileSystemService())
    }

    // MARK: MAC-G008

    @Test func archiveEntriesAreExtractedReadOnlyWithTheArchivesQuarantine() async throws {
        let temp = try TemporaryDirectory(prefix: "QuickLookFiles")
        let source = try temp.createFolder("source")
        try Data("hello".utf8).write(to: source.appending(component: "notes.txt"))
        try FileManager.default.createDirectory(at: source.appending(components: "Sub"), withIntermediateDirectories: true)
        try Data("deep".utf8).write(to: source.appending(components: "Sub", "deep.txt"))
        let archive = try Fixtures.writeZip(of: source, to: temp.url("docs.zip"))
        let written = Self.quarantine.withUnsafeBytes { setxattr(archive.path, "com.apple.quarantine", $0.baseAddress, Self.quarantine.count, 0, 0) }
        #expect(written == 0)
        let files = makeFiles(in: temp)

        let copy = try await files.extractArchiveEntry("Sub/deep.txt", of: archive)
        // …/MacExplorer/QuickLook/<session-uuid>/<archive-hash>/Sub/deep.txt
        let hashFolder = copy.deletingLastPathComponent().deletingLastPathComponent()
        #expect(hashFolder.deletingLastPathComponent().standardizedFileURL == files.sessionFolder.standardizedFileURL)
        #expect(hashFolder.lastPathComponent == LiveQuickLookFiles.folderName(for: archive))
        #expect(files.sessionFolder.deletingLastPathComponent().path(percentEncoded: false).hasSuffix("/MacExplorer/QuickLook/"))
        #expect(UUID(uuidString: files.sessionFolder.lastPathComponent) != nil)
        #expect(try String(contentsOf: copy, encoding: .utf8) == "deep")
        let mode = try #require(FileManager.default.attributesOfItem(atPath: copy.path)[.posixPermissions] as? Int)
        #expect(mode & 0o777 == 0o444, "read-only: \(String(mode, radix: 8))")
        let size = getxattr(copy.path, "com.apple.quarantine", nil, 0, 0, 0)
        #expect(size > 0, "the copy carries the archive's quarantine")

        // Extracting it again replaces the read-only copy.
        let again = try await files.extractArchiveEntry("Sub/deep.txt", of: archive)
        #expect(again == copy)

        // The panel closes: the session folder goes.
        await files.removeTemporaryFiles(olderThan: nil)
        #expect(!FileManager.default.fileExists(atPath: files.sessionFolder.path))
    }

    @Test func sessionFoldersOlderThanADayAreRemovedAtLaunch() async throws {
        let temp = try TemporaryDirectory(prefix: "QuickLookCleanup")
        let files = makeFiles(in: temp)
        let root = files.sessionFolder.deletingLastPathComponent()
        let old = root.appending(component: UUID().uuidString, directoryHint: .isDirectory)
        let recent = root.appending(component: UUID().uuidString, directoryHint: .isDirectory)
        for folder in [old, recent, files.sessionFolder] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-25 * 3600)], ofItemAtPath: old.path)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-25 * 3600)], ofItemAtPath: files.sessionFolder.path)

        await files.removeTemporaryFiles(olderThan: 24 * 3600)
        #expect(!FileManager.default.fileExists(atPath: old.path), "an old session's folder goes")
        #expect(FileManager.default.fileExists(atPath: recent.path), "a recent one stays")
        #expect(FileManager.default.fileExists(atPath: files.sessionFolder.path), "the running session's folder stays")
    }

    @MainActor
    @Test func launchesAndClosedPanelsClean() async throws {
        let fixture = try await ModelFixture.make()
        _ = await fixture.app.restoreSession(launch: .normal, shiftHeld: false, appVersion: "1.0")
        #expect(fixture.fakes.quickLook.recordedCalls.contains("cleanup:86400"), "launch removes folders older than 24 hours")
        await fixture.app.quickLook.panelDidClose()
        #expect(fixture.fakes.quickLook.recordedCalls.last == "cleanup:session")
    }
}
