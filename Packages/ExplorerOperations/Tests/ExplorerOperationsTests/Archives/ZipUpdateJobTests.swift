import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Add, delete, rename and create folders inside a ZIP (DEV-082) with raw copies of the kept
/// entries and an atomic replace.
@Suite(.timeLimit(.minutes(3)))
struct ZipUpdateJobTests {
    let passwords = ArchivePasswordStore()

    func makeArchive(_ directory: TemporaryDirectory, _ tree: [String: String], name: String = "Archive.zip") throws -> URL {
        let source = try TemporaryDirectory(prefix: "MacExplorerZipSource")
        try source.createTree(tree)
        return try Fixtures.writeZip(of: source.url, to: directory.url(name))
    }

    /// The stored bytes (local header data) of every entry by name.
    func storedBytes(_ archive: URL) throws -> [String: Data] {
        let file = try ZipArchiveFile(url: archive)
        var result: [String: Data] = [:]
        for entry in file.entries {
            let (_, offset) = try file.localHeader(of: entry)
            result[entry.name()] = try file.read(at: offset, count: Int(entry.compressedSize))
        }
        return result
    }

    /// The entry names without ditto's `__MACOSX` AppleDouble entries.
    func names(_ archive: URL) throws -> [String] {
        try ZipArchiveFile(url: archive).entries.map { $0.name() }.filter { !AppleDouble.isMetadataEntry($0) }.sorted()
    }

    func run(_ archive: URL, _ change: ZipUpdateJob.Change, context: WriterTestContext = WriterTestContext()) async throws -> OperationOutcome {
        try await ZipUpdateJob(archive: archive, change: change, passwords: passwords).run(in: context)
    }

    @Test func addingKeepsTheStoredBytesOfUntouchedEntries() async throws {
        let directory = try TemporaryDirectory()
        let archive = try makeArchive(directory, ["a.txt": String(repeating: "alpha ", count: 1_000), "docs/b.txt": "beta"])
        let before = try storedBytes(archive)
        let new = try directory.createFile("new.txt", contents: "fresh")
        let outcome = try await run(archive, .add(items: [new], innerFolder: "docs"))
        #expect(outcome.affectedItems == [archive])
        let after = try storedBytes(archive)
        for (name, data) in before { #expect(after[name] == data, "\(name)") }
        #expect(try names(archive).contains("docs/new.txt"))
        #expect(try runTool("/usr/bin/unzip", ["-t", archive.path]).status == 0)
        #expect(try runTool("/usr/bin/unzip", ["-p", archive.path, "docs/new.txt"]).output == "fresh")
        // Undo removes the added entries again.
        let item = try #require(outcome.undo?.items.first)
        #expect(item.metadataBefore == [ZipUpdateJob.removeEntriesUndoKey: .array([.string("docs/new.txt")])])
        #expect(outcome.undo?.action == .addToArchive)
    }

    @Test func addingAFolderAddsItsContents() async throws {
        let directory = try TemporaryDirectory()
        let archive = try makeArchive(directory, ["a.txt": "A"])
        let folder = try directory.createFolder("Pics")
        try directory.createFile("Pics/one.txt", contents: "1")
        try directory.createFile("Pics/Deep/two.txt", contents: "2")
        let outcome = try await run(archive, .add(items: [folder], innerFolder: ""))
        #expect(try names(archive) == ["Pics/", "Pics/Deep/", "Pics/Deep/two.txt", "Pics/one.txt", "a.txt"])
        #expect(outcome.undo?.items.first?.metadataBefore == [ZipUpdateJob.removeEntriesUndoKey: .array([.string("Pics")])])
    }

    @Test func deletingRemovesEntriesAndKeepsTheArchiveValid() async throws {
        let directory = try TemporaryDirectory()
        let archive = try makeArchive(directory, ["a.txt": "A", "docs/b.txt": "B", "docs/c.txt": "C", "keep.txt": "K"])
        let job = ZipUpdateJob(archive: archive, change: .delete(entries: ["docs", "a.txt"]), passwords: passwords)
        #expect(job.kind == .deletePermanently)
        let outcome = try await job.run(in: WriterTestContext())
        #expect(outcome.undo == nil)
        #expect(try names(archive) == ["keep.txt"])
        #expect(try runTool("/usr/bin/unzip", ["-t", archive.path]).status == 0)
        #expect(LocalizationOverride.withLanguage("en") { ZipUpdateJob.deleteConfirmation(entryName: "a.txt") }
            == "Are you sure you want to permanently delete “a.txt” from the archive?")
        #expect(LocalizationOverride.withLanguage("de") { ZipUpdateJob.deleteConfirmation(entryName: "a.txt") }
            == "Möchtest du „a.txt“ wirklich endgültig aus dem Archiv löschen?")
        #expect(LocalizationOverride.withLanguage("de") { ZipUpdateJob.deleteConfirmation(count: 3) }
            == "Möchtest du diese 3 Objekte wirklich endgültig aus dem Archiv löschen?")
    }

    @Test func renamingMovesFolderContentsAlong() async throws {
        let directory = try TemporaryDirectory()
        let archive = try makeArchive(directory, ["docs/b.txt": "B", "docs/sub/c.txt": "C", "top.txt": "T"])
        let before = try storedBytes(archive)
        _ = try await run(archive, .rename(entry: "docs", newName: "Documents"))
        #expect(try names(archive) == ["Documents/", "Documents/b.txt", "Documents/sub/", "Documents/sub/c.txt", "top.txt"])
        #expect(try storedBytes(archive)["Documents/b.txt"] == before["docs/b.txt"])
        _ = try await run(archive, .rename(entry: "top.txt", newName: "Top.txt"))
        #expect(try names(archive).contains("Top.txt"))
        await #expect(throws: ExplorerError.self) { _ = try await self.run(archive, .rename(entry: "Top.txt", newName: "Documents")) }
        await #expect(throws: ExplorerError.self) { _ = try await self.run(archive, .rename(entry: "Top.txt", newName: "")) }
        await #expect(throws: ExplorerError.self) { _ = try await self.run(archive, .rename(entry: "missing.txt", newName: "x")) }
        #expect(try runTool("/usr/bin/unzip", ["-t", archive.path]).status == 0)
    }

    @Test func newFolderUsesTheUniqueNameRule() async throws {
        let directory = try TemporaryDirectory()
        let archive = try makeArchive(directory, ["docs/a.txt": "A"])
        let first = try await LocalizationOverride.withLanguage("en") { try await run(archive, .newFolder(innerFolder: "docs", name: nil)) }
        let second = try await LocalizationOverride.withLanguage("en") { try await run(archive, .newFolder(innerFolder: "docs", name: nil)) }
        #expect(try names(archive) == ["docs/", "docs/New folder (2)/", "docs/New folder/", "docs/a.txt"])
        #expect(first.undo?.action == .newFolder)
        #expect(second.undo?.items.first?.metadataBefore == [ZipUpdateJob.removeEntriesUndoKey: .array([.string("docs/New folder (2)")])])
    }

    @Test func conflictsInsideTheArchiveAsk() async throws {
        let directory = try TemporaryDirectory()
        let archive = try makeArchive(directory, ["a.txt": "old", "b.txt": "old b"])
        let incomingA = try directory.createFile("in/a.txt", contents: "new")
        let incomingB = try directory.createFile("in/b.txt", contents: "new b")
        let context = WriterTestContext(conflicts: { $0.sourceName == "a.txt" ? .replace : .keepBoth })
        _ = try await run(archive, .add(items: [incomingA, incomingB], innerFolder: ""), context: context)
        #expect(context.conflicts.map(\.kind) == [.fileOntoFile, .fileOntoFile])
        #expect(context.conflicts.first?.destinationSize == 3)
        #expect(try names(archive) == ["a.txt", "b (2).txt", "b.txt"])
        #expect(try runTool("/usr/bin/unzip", ["-p", archive.path, "a.txt"]).output == "new")
        #expect(try runTool("/usr/bin/unzip", ["-p", archive.path, "b.txt"]).output == "old b")
        let skip = WriterTestContext(conflicts: { _ in .skip })
        let outcome = try await run(archive, .add(items: [incomingA], innerFolder: ""), context: skip)
        #expect(outcome.skippedItems == [incomingA])
        #expect(outcome.undo == nil)
    }

    @Test func aCancelledUpdateLeavesTheOriginalUntouched() async throws {
        let directory = try TemporaryDirectory()
        let archive = try makeArchive(directory, ["a.txt": "A", "b.txt": "B", "c.txt": "C"])
        let original = try Data(contentsOf: archive)
        let new = try directory.createFile("new.bin", size: 3_000_000)
        let outcome = try await run(archive, .add(items: [new], innerFolder: ""), context: WriterTestContext(cancelAfterCheckpoints: 4))
        #expect(outcome.wasCancelled)
        #expect(try Data(contentsOf: archive) == original)
        #expect(try directory.listing().filter { $0.hasPrefix(".mx-") }.isEmpty)
    }

    @Test func theArchiveKeepsItsExtendedAttributes() async throws {
        let directory = try TemporaryDirectory()
        let archive = try makeArchive(directory, ["a.txt": "A"])
        let quarantine = Data("0081;66f1f2a0;Safari;".utf8)
        try WriterXattr.set("com.apple.quarantine", quarantine, on: archive)
        _ = try await run(archive, .newFolder(innerFolder: "", name: "Extra"))
        #expect(try WriterXattr.get("com.apple.quarantine", of: archive) == quarantine)
        #expect(try names(archive) == ["Extra/", "a.txt"])
    }

    @Test func newEntriesOfAnEncryptedArchiveUseItsPassword() async throws {
        let directory = try TemporaryDirectory()
        let secret = try directory.createFile("src/secret.txt", contents: "secret")
        var options = ArchiveCreationOptions(format: .zip)
        options.password = ArchivePassword("pw")
        let archive = try #require(try await CompressJob(items: [secret], destinationFolder: directory.url, options: options)
            .run(in: WriterTestContext()).createdItems.first)
        let added = try directory.createFile("more.txt", contents: "more")
        let passwords = passwords
        let context = WriterTestContext(recovery: { failure in
            guard failure.error.kind == .archiveError(.wrongPassword) else { return .cancel }
            passwords.offer(ArchivePassword("pw"), for: archive, rememberForSession: true)
            return .retry
        })
        _ = try await run(archive, .add(items: [added], innerFolder: ""), context: context)
        #expect(context.failures.count == 1)
        let entry = try #require(try ZipArchiveFile(url: archive).entries.first { $0.name() == "more.txt" })
        #expect(entry.isEncrypted)
        #expect(try runTool("/usr/bin/tar", ["--passphrase", "pw", "-xOf", archive.path, "more.txt"]).output == "more")
        // A second addition uses the remembered password without asking.
        let again = WriterTestContext(recovery: { _ in .cancel })
        let third = try directory.createFile("third.txt", contents: "3")
        _ = try await run(archive, .add(items: [third], innerFolder: ""), context: again)
        #expect(again.failures.isEmpty)
    }

    @Test func zipCryptoPasswordsAreVerified() async throws {
        let directory = try TemporaryDirectory()
        let secret = try directory.createFile("src/s.txt", contents: "s")
        var options = ArchiveCreationOptions(format: .zip)
        options.password = ArchivePassword("legacy")
        options.encryption = .zipCrypto
        let archive = try #require(try await CompressJob(items: [secret], destinationFolder: directory.url, options: options)
            .run(in: WriterTestContext()).createdItems.first)
        let file = try ZipArchiveFile(url: archive)
        let entry = try #require(file.entries.first)
        #expect(try ZipPasswordVerifier.verify(ArchivePassword("legacy"), entry: entry, in: file))
        #expect(try !ZipPasswordVerifier.verify(ArchivePassword("other"), entry: entry, in: file))
    }

    @Test func statusTextNamesTheArchive() {
        let job = ZipUpdateJob(archive: URL(fileURLWithPath: "/tmp/Archive.zip"), change: .delete(entries: ["a"]), passwords: passwords)
        #expect(LocalizationOverride.withLanguage("en") { job.statusText } == "Updating “Archive.zip”…")
        #expect(LocalizationOverride.withLanguage("de") { job.statusText } == "„Archive.zip“ wird aktualisiert\u{00A0}…")
    }
}
