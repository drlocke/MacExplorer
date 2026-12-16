import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// "Compress contents to save disk space" (PANE-116, DEV-166): APFS transparent compression with
/// `ditto`, byte-identical contents, smaller allocation, decompression, undo, and volumes without
/// compression support.
@Suite(.timeLimit(.minutes(3)))
struct CompressionJobTests {
    /// A 10 MB compressible text file.
    func textFile(_ directory: TemporaryDirectory, _ name: String = "log.txt") throws -> URL {
        let line = Data("2026-09-26 12:00:00 INFO MacExplorer compression fixture line with repeated text\n".utf8)
        var data = Data(capacity: 10 * 1_024 * 1_024)
        while data.count < 10 * 1_024 * 1_024 { data.append(line) }
        return try directory.createFile(name, data: data)
    }

    func allocatedSize(_ url: URL) throws -> Int {
        try URL(fileURLWithPath: url.path).resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize ?? 0
    }

    @Test(.enabled(if: FileCompressionJob.isSupported(on: FileManager.default.temporaryDirectory)))
    func compressingKeepsTheBytesAndSavesSpace() async throws {
        let directory = try TemporaryDirectory()
        let file = try textFile(directory)
        let original = try Data(contentsOf: file)
        try WriterXattr.set("com.example.keep", Data("kept".utf8), on: file)
        let before = try allocatedSize(file)
        let runner = RecordingProcessRunner()
        let outcome = try await FileCompressionJob(targets: [file], compress: true, processRunner: runner).run(in: WriterTestContext())
        #expect(outcome.affectedItems == [file])
        #expect(FileCompressionJob.isCompressed(file))
        #expect(try Data(contentsOf: file) == original)
        #expect(try allocatedSize(file) < before / 2)
        #expect(try WriterXattr.get("com.example.keep", of: file) == Data("kept".utf8))
        // Archive and extract: a plain ditto copy would clone the file on APFS and stay uncompressed.
        #expect(runner.requests.map(\.executable.path) == ["/usr/bin/ditto", "/usr/bin/ditto"])
        #expect(runner.requests.first?.arguments.first == "-c")
        #expect(runner.requests.last?.arguments.prefix(2) == ["-x", "--hfsCompression"])
        #expect(runner.requests.allSatisfy { $0.timeout == nil })
        #expect(try directory.listing().allSatisfy { !WriterTemporaryNames.isTemporaryName(($0 as NSString).lastPathComponent) })
        // Undo decompresses.
        let record = try #require(outcome.undo)
        for step in record.inverseSteps {
            guard case .restoreMetadata(let state, let values) = step,
                  let job = WriterUndo.restorationJob(values: values, at: URL(fileURLWithPath: state.path), dependencies: .init(passwords: ArchivePasswordStore()))
            else { continue }
            _ = try await job.run(in: WriterTestContext())
        }
        #expect(!FileCompressionJob.isCompressed(file))
        #expect(try Data(contentsOf: file) == original)
    }

    @Test(.enabled(if: FileCompressionJob.isSupported(on: FileManager.default.temporaryDirectory)))
    func foldersApplyToTheirFilesAndFinishedFilesAreSkipped() async throws {
        let directory = try TemporaryDirectory()
        _ = try textFile(directory, "Logs/a.txt")
        _ = try textFile(directory, "Logs/Old/b.txt")
        let folder = directory.url("Logs")
        let context = WriterTestContext()
        let outcome = try await FileCompressionJob(targets: [folder], compress: true).run(in: context)
        #expect(outcome.affectedItems.count == 2)
        #expect(FileCompressionJob.isCompressed(directory.url("Logs/a.txt")))
        #expect(FileCompressionJob.isCompressed(directory.url("Logs/Old/b.txt")))
        let size = Int64(try Data(contentsOf: directory.url("Logs/a.txt")).count)
        #expect(context.reports.contains { $0.totalItems == 2 && $0.totalBytes == 2 * size })
        // Already compressed: nothing to do.
        let again = try await FileCompressionJob(targets: [folder], compress: true).run(in: WriterTestContext())
        #expect(again.affectedItems.isEmpty)
        #expect(again.undo == nil)
        // Decompressing clears the flag.
        _ = try await FileCompressionJob(targets: [folder], compress: false).run(in: WriterTestContext())
        #expect(!FileCompressionJob.isCompressed(directory.url("Logs/a.txt")))
    }

    @Test(.enabled(if: FileCompressionJob.isSupported(on: FileManager.default.temporaryDirectory)))
    func incompressibleFilesStayAsTheyAreWithoutAnError() async throws {
        let directory = try TemporaryDirectory()
        var generator = SystemRandomNumberGenerator()
        let random = Data((0..<262_144).map { _ in UInt8.random(in: 0...255, using: &generator) })
        let file = try directory.createFile("noise.bin", data: random)
        let outcome = try await FileCompressionJob(targets: [file], compress: true).run(in: WriterTestContext())
        #expect(outcome.failures.isEmpty)
        #expect(try Data(contentsOf: file) == random)
        if !FileCompressionJob.isCompressed(file) { #expect(outcome.affectedItems.isEmpty) }
        #expect(try directory.listing() == ["noise.bin"])
    }

    @Test func volumesWithoutCompressionRefuse() async throws {
        let directory = try TemporaryDirectory()
        guard let image = DiskImageFixture.attachFAT(in: directory.url("")) else { return }
        defer { image.detach() }
        let file = image.mountPoint.appending(component: "a.txt")
        try Data("fat".utf8).write(to: file)
        #expect(!FileCompressionJob.isSupported(on: file))
        let context = WriterTestContext(recovery: { _ in .skip })
        let outcome = try await FileCompressionJob(targets: [file], compress: true).run(in: context)
        #expect(outcome.skippedItems.map(\.path) == [file.path])
        #expect(outcome.failures.first?.error.kind == .unsupported)
    }

    @Test func theNoteExplainsRewrites() {
        #expect(LocalizationOverride.withLanguage("en") { FileCompressionJob.rewriteNote } == "Files are decompressed when an app rewrites them.")
        #expect(LocalizationOverride.withLanguage("de") { FileCompressionJob.rewriteNote } == "Dateien werden dekomprimiert, wenn eine App sie neu schreibt.")
    }
}
