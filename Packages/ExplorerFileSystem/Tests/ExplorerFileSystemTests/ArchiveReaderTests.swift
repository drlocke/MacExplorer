import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerFileSystem

/// ArchiveReader (DEV-078, DEV-079, DEV-080, DEV-085, DEV-089, DEV-092).
@Suite(.timeLimit(.minutes(3)))
struct ArchiveReaderTests {
    func reader(runner: any ProcessRunning = ProcessRunner(), tools: ArchiveTools = ArchiveTools(zstdCandidates: []),
                store: ArchiveTemporaryStore? = nil, encoding: ZipFormat.NameEncoding = .cp850) throws -> ArchiveReader {
        let root = try store ?? ArchiveTemporaryStore(root: TemporaryDirectory(prefix: "MacExplorerArchiveTemp").url)
        return ArchiveReader(processRunner: runner, tools: tools, temporaryStore: root, defaultNameEncoding: { encoding })
    }

    func data(_ reader: ArchiveReader, _ entry: String, in archive: URL, password: ArchivePassword? = nil, maximumSize: Int64? = nil) async throws -> Data {
        var result = Data()
        for try await chunk in reader.entryData(entry, in: archive, password: password, maximumSize: maximumSize) { result.append(chunk) }
        return result
    }

    // MARK: Decoded chunks own their bytes

    /// A large, compressible but not repetitive payload: many 64 KB inflater buffer fills.
    static func photoLikePayload() -> Data {
        var bytes = [UInt8](repeating: 0, count: 3 * 1_024 * 1_024)
        var state: UInt32 = 0x1234_5678
        for index in bytes.indices {
            state = state &* 1_664_525 &+ 1_013_904_223
            bytes[index] = UInt8(truncatingIfNeeded: (index / 97) &+ Int(state >> 29))
        }
        return Data(bytes)
    }

    /// Chunks read after the decoder has run ahead (a slow consumer, such as a copy into a
    /// folder) still hold their own bytes: the inflater reuses its output buffer.
    @Test(arguments: ["deflate", "xz"])
    func decodedChunksStayIntactWhenTheConsumerLagsBehind(_ format: String) async throws {
        let directory = try TemporaryDirectory()
        let payload = Self.photoLikePayload()
        try directory.createFile("src/photo.raw", data: payload)
        let reader = try reader()
        let archive: URL
        let entry: String
        if format == "xz" {
            archive = try ArchiveFixtures.singleStream(directory.url("src/photo.raw"), to: directory.url("photo.raw.xz"))
            entry = "photo.raw"
        } else {
            archive = try Fixtures.writeZip(of: directory.url("src"), to: directory.url("Photos.zip"))
            entry = "photo.raw"
            let listed = try await reader.contents(of: archive, password: nil)
            #expect(listed.entries.first { $0.path == entry }?.compressionMethod == "Deflate")
        }
        let stream = reader.entryData(entry, in: archive, password: nil, maximumSize: nil)
        try await Task.sleep(for: .milliseconds(500))
        var result = Data()
        for try await chunk in stream { result.append(chunk) }
        #expect(result.count == payload.count)
        #expect(result == payload)
    }

    // MARK: DEV-078 ZIP

    @Test func zipListingHasExactValues() async throws {
        let directory = try TemporaryDirectory()
        let source = try ArchiveFixtures.sourceTree(in: directory)
        let deflated = try Fixtures.writeZip(of: source, to: directory.url("Archive.zip"))
        let stored = try ArchiveFixtures.infoZip(of: source, to: directory.url("Stored.zip"), stored: true)
        let reader = try reader()
        let contents = try await reader.contents(of: deflated, password: nil)
        #expect(contents.format == .zip)
        let text = try #require(contents.entries.first { $0.path == "sub/Übersicht.txt" })
        #expect(text.size == 1_000)
        #expect((text.compressedSize ?? 0) < 1_000)
        #expect(text.compressionMethod == "Deflate")
        #expect(!text.isEncrypted)
        #expect(text.crc32 == ZipFormat.CRC32.checksum(Data(String(repeating: "x", count: 1_000).utf8)))
        let sourceDate = try FileManager.default.attributesOfItem(atPath: source.appendingPathComponent("sub/Übersicht.txt").path)[.modificationDate] as? Date
        #expect(abs((text.dateModified ?? .distantPast).timeIntervalSince(sourceDate ?? .distantFuture)) < 2.5)
        #expect(contents.entries.first { $0.path == "link" }?.isSymbolicLink == true)

        let storedContents = try await reader.contents(of: stored, password: nil)
        let storedText = try #require(storedContents.entries.first { $0.path == "sub/Übersicht.txt" })
        #expect(storedText.compressionMethod == "Stored")
        #expect(storedText.compressedSize == 1_000)
        let tree = ArchiveTree(contents: storedContents)
        let item = try #require(tree.items(in: "sub")?.first { $0.name == "Übersicht.txt" })
        #expect(item.propertyValue(for: .compressionRatio) == .number(0))
        #expect(item.extra[.passwordProtected] == .bool(false))
        #expect(item.extra[.compressionMethod] == .string("Stored"))
        #expect(item.extra[.compressedSize] == .size(1_000))
        #expect(item.kind == .archiveEntry)
        #expect(item.archivePath == "sub/Übersicht.txt")
        #expect(item.id.rawValue == "archive:" + stored.path + "#sub/Übersicht.txt")
        #expect(item.url == storedContents.archiveURL)
        let deflatedItem = try #require(ArchiveTree(contents: contents).items(in: "sub")?.first)
        if case .number(let ratio) = deflatedItem.propertyValue(for: .compressionRatio) { #expect(ratio > 0.5) } else { Issue.record("ratio") }
    }

    @Test func impliedFoldersAreSynthesized() async throws {
        var builder = ZipFixtureBuilder()
        builder.add(name: "docs/a/readme.txt", data: Data("r".utf8))
        builder.add(name: "top.txt", data: Data("t".utf8))
        let directory = try TemporaryDirectory()
        let archive = try directory.createFile("implied.zip", data: builder.build())
        let tree = ArchiveTree(contents: try await reader().contents(of: archive, password: nil))
        #expect(tree.items(in: "")?.map(\.name).sorted() == ["docs", "top.txt"])
        #expect(tree.items(in: "")?.first { $0.name == "docs" }?.kind == .archiveFolder)
        #expect(tree.items(in: "docs")?.map(\.name) == ["a"])
        #expect(tree.items(in: "docs/a")?.map(\.name) == ["readme.txt"])
        #expect(tree.items(in: "top.txt") == nil)
        #expect(tree.isFolder("docs/a"))
        #expect(tree.nodeCount == 4)
        #expect(LocalizationOverride.withLanguage("de") { tree.items(in: "")?.first { $0.name == "docs" }?.typeDescription } == "Ordner")
    }

    @Test func zipEntryDataAndExtraction() async throws {
        let directory = try TemporaryDirectory()
        let source = try ArchiveFixtures.sourceTree(in: directory)
        // Finder's Compress stores extended attributes and tags as AppleDouble files in __MACOSX.
        let tags = try TestFiles.plist(["Red\n6"])
        try TestFiles.setXattr(TagReader.attributeName, tags, at: source.appendingPathComponent("a b.txt"))
        try TestFiles.setXattr("de.macexplorer.test", Data("meta".utf8), at: source.appendingPathComponent("sub/Übersicht.txt"))
        let archive = try Fixtures.writeZip(of: source, to: directory.url("Archive.zip"))
        let reader = try reader()
        #expect(try await data(reader, "a b.txt", in: archive) == Data("hello".utf8))
        let contents = try await reader.contents(of: archive, password: nil)
        #expect(contents.entries.contains { $0.path.hasPrefix("__MACOSX/") })
        // Browsing hides the metadata (DEV-091, files.archives.hideMacMetadata).
        let tree = ArchiveTree(contents: contents)
        #expect(tree.items(in: "")?.map(\.name).sorted() == ["a b.txt", "emptydir", "link", "sub"])
        #expect(tree.items(in: "", hidesMacMetadata: false)?.contains { $0.name == "__MACOSX" } == true)
        let destination = try directory.createFolder("out")
        let progress = Collector<ArchiveProgress>()
        let result = try await reader.extract(archive, to: destination, options: ArchiveExtractionOptions()) { progress.append($0) }
        #expect(Set(result.extractedItems.map(\.lastPathComponent)) == ["a b.txt", "sub", "emptydir", "link"])
        #expect(result.skippedEntries.isEmpty)
        // The metadata is merged back and no __MACOSX folder is created.
        #expect(!FileManager.default.fileExists(atPath: destination.appendingPathComponent("__MACOSX").path))
        #expect(try ExtendedAttributes.value(TagReader.attributeName, atPath: destination.appendingPathComponent("a b.txt").path) == tags)
        #expect(try ExtendedAttributes.value("de.macexplorer.test", atPath: destination.appendingPathComponent("sub/Übersicht.txt").path)
            == Data("meta".utf8))
        #expect(try String(contentsOf: destination.appendingPathComponent("sub/Übersicht.txt"), encoding: .utf8).count == 1_000)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: destination.appendingPathComponent("link").path) == "a b.txt")
        #expect((progress.values.last?.completedEntries ?? 0) >= result.extractedItems.count)
        #expect(progress.values.last?.completedBytes == 1_005)
        // A selection extracts only that folder.
        let partial = try directory.createFolder("partial")
        let selected = try await reader.extract(archive, to: partial, options: ArchiveExtractionOptions(entries: ["sub"])) { _ in }
        #expect(selected.extractedItems.map(\.lastPathComponent) == ["sub"])
        #expect(!FileManager.default.fileExists(atPath: partial.appendingPathComponent("a b.txt").path))
        // Existing files are kept unless replacing is requested.
        await #expect(throws: (any Error).self) {
            try await reader.extract(archive, to: destination, options: ArchiveExtractionOptions(entries: ["a b.txt"])) { _ in }
        }
        _ = try await reader.extract(archive, to: destination, options: ArchiveExtractionOptions(entries: ["a b.txt"], replacesExistingItems: true)) { _ in }
    }

    @Test func zipSlipEntriesAreSkipped() async throws {
        var builder = ZipFixtureBuilder()
        builder.add(name: "../evil.txt", data: Data("evil".utf8))
        builder.add(name: "/absolute.txt", data: Data("abs".utf8))
        builder.add(name: "C:/drive.txt", data: Data("c".utf8))
        builder.add(name: "outlink", data: Data("/tmp".utf8), unixMode: 0o120755)
        builder.add(name: "outlink/escape.txt", data: Data("x".utf8))
        builder.add(name: "safe/ok.txt", data: Data("ok".utf8))
        let directory = try TemporaryDirectory()
        let archive = try directory.createFile("slip.zip", data: builder.build())
        let destination = try directory.createFolder("dest/inner")
        let result = try await reader().extract(archive, to: destination, options: ArchiveExtractionOptions()) { _ in }
        #expect(Set(result.skippedEntries.map(\.path)) == ["../evil.txt", "/absolute.txt", "C:/drive.txt", "outlink", "outlink/escape.txt"])
        #expect(result.skippedEntries.allSatisfy { $0.reason.kind == .archiveError(.unsafePath) })
        #expect(result.extractedItems.map(\.lastPathComponent) == ["safe"])
        #expect(!FileManager.default.fileExists(atPath: directory.url("dest/evil.txt").path))
        #expect(try String(contentsOf: destination.appendingPathComponent("safe/ok.txt"), encoding: .utf8) == "ok")
    }

    @Test func rawEntriesAreTheStoredBytes() async throws {
        let directory = try TemporaryDirectory()
        let source = try ArchiveFixtures.sourceTree(in: directory)
        let archive = try Fixtures.writeZip(of: source, to: directory.url("Raw.zip"))
        let (raw, stream) = try await reader().rawEntry("sub/Übersicht.txt", in: archive)
        var bytes = Data()
        for try await chunk in stream { bytes.append(chunk) }
        #expect(Int64(bytes.count) == raw.compressedSize)
        #expect(raw.methodCode == 8)
        #expect(raw.uncompressedSize == 1_000)
        #expect(raw.entry.path == "sub/Übersicht.txt")
        await #expect(throws: ExplorerError.self) { _ = try await reader().rawEntry("missing", in: archive) }
    }

    @Test func maximumSizeIsEnforced() async throws {
        let directory = try TemporaryDirectory()
        let source = try ArchiveFixtures.sourceTree(in: directory)
        let archive = try Fixtures.writeZip(of: source, to: directory.url("Limit.zip"))
        do {
            _ = try await data(try reader(), "sub/Übersicht.txt", in: archive, maximumSize: 100)
            Issue.record("The limit must stop the stream")
        } catch let error as ExplorerError {
            #expect(error.kind == .archiveError(.tooLarge))
        }
    }

    @Test func corruptZipsFail() async throws {
        let directory = try TemporaryDirectory()
        let garbage = try directory.createFile("broken.zip", contents: "PK not really")
        await #expect(throws: ExplorerError.self) { _ = try await reader().contents(of: garbage, password: nil) }
        let empty = try directory.createFile("empty.zip", data: ZipFormat.emptyArchive)
        #expect(try await reader().contents(of: empty, password: nil).entries.isEmpty)
    }

    // MARK: DEV-085

    @Test func zipCryptoArchivesNeedThePassword() async throws {
        let directory = try TemporaryDirectory()
        let source = try ArchiveFixtures.sourceTree(in: directory)
        let archive = try ArchiveFixtures.infoZip(of: source, to: directory.url("ZipCrypto.zip"), password: "secret")
        let runner = RecordingProcessRunner()
        let reader = try reader(runner: runner)
        let contents = try await reader.contents(of: archive, password: nil)
        let files = contents.entries.filter { !$0.isDirectory && !$0.isSymbolicLink }
        let allEncrypted = files.allSatisfy { $0.isEncrypted }
        #expect(!files.isEmpty)
        #expect(allEncrypted)
        let item = try #require(ArchiveTree(contents: contents).items(in: "")?.first { $0.name == "a b.txt" })
        #expect(item.extra[.passwordProtected] == .bool(true))
        do {
            _ = try await data(reader, "a b.txt", in: archive)
            Issue.record("A password is needed")
        } catch let error as ExplorerError {
            #expect(error.isArchivePasswordRequired)
            #expect(!error.isArchivePasswordWrong)
        }
        do {
            _ = try await data(reader, "a b.txt", in: archive, password: ArchivePassword("wrong"))
            Issue.record("The password is wrong")
        } catch let error as ExplorerError {
            #expect(error.isArchivePasswordWrong)
        }
        #expect(try await data(reader, "a b.txt", in: archive, password: ArchivePassword("secret")) == Data("hello".utf8))
        #expect(try await data(reader, "sub/Übersicht.txt", in: archive, password: ArchivePassword("secret")).count == 1_000)
        let destination = try directory.createFolder("out")
        _ = try await reader.extract(archive, to: destination, options: ArchiveExtractionOptions(password: ArchivePassword("secret"))) { _ in }
        #expect(try String(contentsOf: destination.appendingPathComponent("a b.txt"), encoding: .utf8) == "hello")
        #expect(runner.recorded.allSatisfy { !$0.arguments.contains { $0.contains("secret") } })
        #expect(ArchivePassword("secret").description == "••••")
    }

    @Test func aes256ArchivesDecrypt() async throws {
        let directory = try TemporaryDirectory()
        let source = try ArchiveFixtures.sourceTree(in: directory)
        let archive = try ArchiveFixtures.aesZip(of: source, to: directory.url("AES.zip"), password: "pa55wörd")
        let reader = try reader()
        let contents = try await reader.contents(of: archive, password: nil)
        let text = try #require(contents.entries.first { $0.path == "a b.txt" })
        #expect(text.isEncrypted)
        #expect(text.compressionMethod == "AES")
        #expect(try await data(reader, "a b.txt", in: archive, password: ArchivePassword("pa55wörd")) == Data("hello".utf8))
        #expect(try await data(reader, "sub/Übersicht.txt", in: archive, password: ArchivePassword("pa55wörd")).count == 1_000)
        do {
            _ = try await data(reader, "a b.txt", in: archive, password: ArchivePassword("nope"))
            Issue.record("Wrong AES password must fail")
        } catch let error as ExplorerError {
            #expect(error.isArchivePasswordWrong)
        }
    }

    @Test func encrypted7zIsUnsupported() async throws {
        let directory = try TemporaryDirectory()
        let archive = try directory.createFile("secret.7z", data: ArchiveFixtures.headerEncrypted7z())
        let reader = try reader()
        let contents = try await reader.contents(of: archive, password: nil)
        #expect(contents.hasEncryptedNames)
        #expect(contents.entries.isEmpty)
    }

    /// The fake tool asks for a passphrase forever (bsdtar without a terminal); the reader has no
    /// timeout of its own, so returning at all proves that the prompt stopped it. The tool's
    /// process is gone afterwards, and the time stays within 3 s (a busy machine turns an overrun
    /// into a known issue; 30 s is a hang under any load, TimeBudget).
    @Test func aPassphrasePromptStopsBsdtarAtOnce() async throws {
        let directory = try TemporaryDirectory()
        let pidFile = directory.url("bsdtar.pid")
        let script = "#!/bin/sh\necho $$ > '\(pidFile.path)'\nwhile true; do printf 'Enter passphrase:' >&2; sleep 0.01; done\n"
        let fake = try directory.createFile("fake-bsdtar", contents: script)
        TestFiles.chmod(fake, 0o755)
        let archive = try directory.createFile("x.7z", contents: "x")
        let reader = try reader(tools: ArchiveTools(bsdtar: fake, zstdCandidates: []))
        let start = ContinuousClock.now
        do {
            _ = try await reader.contents(of: archive, password: nil)
            Issue.record("The prompt must stop the tool")
        } catch let error as ExplorerError {
            #expect(error.kind == .archiveError(.encryptionUnsupported))
        }
        expectWithinBudget(ContinuousClock.now - start, budget: .seconds(3), hardLimit: .seconds(30), "Stopping bsdtar at its passphrase prompt")
        let pid = try #require(Int32(String(decoding: try Data(contentsOf: pidFile), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)))
        try await eventually(timeout: .seconds(10), "the tool's process is gone") { kill(pid, 0) != 0 }
    }

    // MARK: DEV-079

    @Test(arguments: ["Archive.7z", "Archive.tar", "Archive.tar.gz", "Archive.tgz", "Archive.tar.bz2", "Archive.tar.xz"])
    func bsdtarFormatsBrowseAndExtract(name: String) async throws {
        let directory = try TemporaryDirectory()
        let source = try ArchiveFixtures.sourceTree(in: directory)
        let archive = try Fixtures.writeArchive(of: source, to: directory.url(name))
        let runner = RecordingProcessRunner()
        let reader = try reader(runner: runner)
        let contents = try await reader.contents(of: archive, password: nil)
        let paths = Set(contents.entries.map(\.path))
        #expect(paths.isSuperset(of: ["a b.txt", "sub", "sub/Übersicht.txt", "emptydir", "link"]), "\(paths)")
        let text = try #require(contents.entries.first { $0.path == "sub/Übersicht.txt" })
        #expect(text.size == 1_000)
        #expect(text.compressedSize == nil)
        #expect(text.posixPermissions == 0o644)
        let sourceDate = try FileManager.default.attributesOfItem(atPath: source.appendingPathComponent("sub/Übersicht.txt").path)[.modificationDate] as? Date
        #expect(abs((text.dateModified ?? .distantPast).timeIntervalSince(sourceDate ?? .distantFuture)) < 1.1)
        #expect(contents.entries.first { $0.path == "link" }?.linkTarget == "a b.txt")
        #expect(try await data(reader, "sub/Übersicht.txt", in: archive).count == 1_000)
        #expect(try await data(reader, "a b.txt", in: archive) == Data("hello".utf8))
        // The listing is cached per archive identity.
        let listings = runner.recorded.filter { $0.arguments.contains("--format=mtree") }.count
        _ = try await reader.contents(of: archive, password: nil)
        #expect(runner.recorded.filter { $0.arguments.contains("--format=mtree") }.count == listings)
        let destination = try directory.createFolder("out")
        let result = try await reader.extract(archive, to: destination, options: ArchiveExtractionOptions()) { _ in }
        #expect(Set(result.extractedItems.map(\.lastPathComponent)).isSuperset(of: ["a b.txt", "sub"]))
        #expect(try String(contentsOf: destination.appendingPathComponent("a b.txt"), encoding: .utf8) == "hello")
        let partial = try directory.createFolder("partial")
        _ = try await reader.extract(archive, to: partial, options: ArchiveExtractionOptions(entries: ["sub/Übersicht.txt"])) { _ in }
        #expect(FileManager.default.fileExists(atPath: partial.appendingPathComponent("sub/Übersicht.txt").path))
        #expect(!FileManager.default.fileExists(atPath: partial.appendingPathComponent("a b.txt").path))
        let tree = ArchiveTree(contents: contents)
        #expect(tree.items(in: "")?.allSatisfy { $0.flags.contains(.readOnly) } == true)
    }

    @Test func namesWithSpecialCharactersRoundTrip() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("special/back\\slash.txt", contents: "b")
        try directory.createFile("special/new\nline.txt", contents: "n")
        try directory.createFile("special/star*[1].txt", contents: "s")
        let archive = try Fixtures.writeArchive(of: directory.url("special"), to: directory.url("special.7z"))
        let reader = try reader()
        let paths = Set(try await reader.contents(of: archive, password: nil).entries.map(\.path))
        #expect(paths == ["back\\slash.txt", "new\nline.txt", "star*[1].txt"])
        #expect(try await data(reader, "star*[1].txt", in: archive) == Data("s".utf8))
        #expect(try await data(reader, "back\\slash.txt", in: archive) == Data("b".utf8))
    }

    @Test(arguments: ["notes.txt.gz", "notes.txt.bz2", "notes.txt.xz"])
    func singleStreamArchivesHaveOneEntry(name: String) async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("notes.txt", contents: String(repeating: "note ", count: 500))
        let archive = try ArchiveFixtures.singleStream(file, to: directory.url(name))
        let reader = try reader()
        let contents = try await reader.contents(of: archive, password: nil)
        #expect(contents.entries.count == 1)
        let entry = try #require(contents.entries.first)
        #expect(entry.path == "notes.txt")
        if name.hasSuffix(".gz") {
            #expect(entry.size == 2_500)
            #expect(entry.dateModified != nil)
        }
        #expect(try await data(reader, "notes.txt", in: archive).count == 2_500)
        let destination = try directory.createFolder("out")
        let result = try await reader.extract(archive, to: destination, options: ArchiveExtractionOptions()) { _ in }
        #expect(result.extractedItems.map(\.lastPathComponent) == ["notes.txt"])
        #expect(try Data(contentsOf: destination.appendingPathComponent("notes.txt")).count == 2_500)
    }

    @Test func rarCabAndIsoBrowse() async throws {
        let directory = try TemporaryDirectory()
        let reader = try reader()
        let rar = try directory.createFile("Archive.rar", data: ArchiveFixtures.rar5([("hello.txt", Data("hello rar\n".utf8)), ("dir/sub.txt", Data("sub".utf8))]))
        let rarContents = try await reader.contents(of: rar, password: nil)
        #expect(Set(rarContents.entries.map(\.path)) == ["hello.txt", "dir/sub.txt"])
        #expect(rarContents.entries.first { $0.path == "hello.txt" }?.size == 10)
        #expect(rarContents.entries.first { $0.path == "hello.txt" }?.dateModified == Date(timeIntervalSince1970: 1_700_000_000))
        #expect(try await data(reader, "dir/sub.txt", in: rar) == Data("sub".utf8))
        #expect(rarContents.format == .rar)

        let cab = try directory.createFile("Archive.cab", data: ArchiveFixtures.cab([("a.txt", Data("cab data\n".utf8)), ("b.txt", Data("bbb".utf8))]))
        let cabContents = try await reader.contents(of: cab, password: nil)
        #expect(Set(cabContents.entries.map(\.path)) == ["a.txt", "b.txt"])
        #expect(cabContents.entries.first { $0.path == "a.txt" }?.size == 9)
        #expect(try await data(reader, "b.txt", in: cab) == Data("bbb".utf8))

        let source = try ArchiveFixtures.sourceTree(in: directory, name: "isosrc")
        let iso = directory.url("Disc.iso")
        if (try? Fixtures.run("/usr/bin/tar", ["--format", "iso9660", "-cf", iso.path, "-C", source.path, "."])) != nil {
            let isoContents = try await reader.contents(of: iso, password: nil)
            #expect(isoContents.entries.contains { $0.path.lowercased() == "a b.txt" })
            #expect(try await data(reader, isoContents.entries.first { $0.path.lowercased() == "a b.txt" }?.path ?? "", in: iso) == Data("hello".utf8))
        }
    }

    @Test func zstandardNeedsTheTool() async throws {
        let directory = try TemporaryDirectory()
        let source = try ArchiveFixtures.sourceTree(in: directory)
        // The fixture is a plain tar named .tar.zst; the fake zstd copies it.
        let tar = try Fixtures.writeArchive(of: source, to: directory.url("plain.tar"))
        let archive = directory.url("Archive.tar.zst")
        try FileManager.default.copyItem(at: tar, to: archive)
        let without = try reader(tools: ArchiveTools(zstdCandidates: [directory.url("missing-zstd")]))
        #expect(!without.canBrowse(.tarZstandard))
        do {
            _ = try await without.contents(of: archive, password: nil)
            Issue.record("Browsing .tar.zst needs zstd")
        } catch let error as ExplorerError {
            #expect(error.underlyingDescription == ArchiveMessages.zstandardToolMissing)
        }
        let fake = try directory.createFile("zstd", contents: """
        #!/bin/sh
        out=""; in=""
        while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift 2;; --) in="$2"; shift 2;; *) shift;; esac; done
        /bin/cp "$in" "$out"
        """)
        TestFiles.chmod(fake, 0o755)
        let with = try reader(tools: ArchiveTools(zstdCandidates: [fake]))
        #expect(with.canBrowse(.tarZstandard))
        let contents = try await with.contents(of: archive, password: nil)
        #expect(contents.entries.contains { $0.path == "sub/Übersicht.txt" })
        #expect(try await data(with, "a b.txt", in: archive) == Data("hello".utf8))
    }

    @Test func onlyZipAcceptsNewItems() {
        #expect(ArchiveReader.acceptsNewItems(.zip))
        for format in ArchiveFormat.allCases where format != .zip { #expect(!ArchiveReader.acceptsNewItems(format)) }
        #expect(ArchiveReader.format(of: URL(filePath: "/x/a.tar.gz")) == .tarGzip)
        #expect(ArchiveReader.format(of: URL(filePath: "/x/a.txt")) == nil)
    }

    // MARK: DEV-089

    @Test func legacyCodePageNames() async throws {
        var builder = ZipFixtureBuilder()
        builder.add(rawName: Data([0x9A] + Array("bersicht.txt".utf8)), data: Data("u".utf8))
        builder.add(rawName: Data([0x9D] + Array(".txt".utf8)), data: Data("o".utf8))
        let directory = try TemporaryDirectory()
        let archive = try directory.createFile("legacy.zip", data: builder.build())
        let german = try reader(encoding: ZipFormat.NameEncoding.legacyEncoding(forLanguage: "de"))
        #expect(try await german.usesLegacyNames(archive))
        let names = try await german.contents(of: archive, password: nil).entries.map(\.path)
        #expect(names == ["Übersicht.txt", "Ø.txt"])
        #expect(try await data(german, "Übersicht.txt", in: archive) == Data("u".utf8))
        german.setNameEncoding(.cp437, for: archive)
        #expect(german.nameEncoding(for: archive) == .cp437)
        #expect(try await german.contents(of: archive, password: nil).entries.map(\.path) == ["Übersicht.txt", "¥.txt"])
        let english = try reader(encoding: ZipFormat.NameEncoding.legacyEncoding(forLanguage: "en-US"))
        #expect(try await english.contents(of: archive, password: nil).entries.first?.path == "Übersicht.txt")

        var utf8 = ZipFixtureBuilder()
        utf8.add(name: "Café.txt", data: Data())
        let modern = try directory.createFile("utf8.zip", data: utf8.build())
        #expect(try await !german.usesLegacyNames(modern))
        #expect(LocalizationOverride.withLanguage("de") { ArchiveMessages.filenameEncodingTitle } == "Dateinamencodierung")
    }

    // MARK: DEV-080

    @Test func openingAnEntryMakesAReadOnlyQuarantinedCopy() async throws {
        let directory = try TemporaryDirectory()
        let source = try ArchiveFixtures.sourceTree(in: directory)
        try directory.createFile("src/site/index.html", contents: "<html></html>")
        try directory.createFile("src/site/style.css", contents: "body{}")
        try directory.createFile("src/Tool.app/Contents/Info.plist", contents: "<plist/>")
        let archive = try Fixtures.writeZip(of: source, to: directory.url("Open.zip"))
        let quarantine = Data("0083;66f2a1b0;Safari;".utf8)
        try TestFiles.setXattr(QuarantineInfo.attributeName, quarantine, at: archive)
        let storeRoot = try TemporaryDirectory(prefix: "MacExplorerOpen")
        let store = ArchiveTemporaryStore(root: storeRoot.url.appendingPathComponent("archives"))
        let reader = try reader(store: store)
        let copy = try await reader.openableCopy(of: "a b.txt", in: archive, password: nil)
        #expect(copy.path.hasPrefix(store.root.path))
        #expect(try String(contentsOf: copy, encoding: .utf8) == "hello")
        let mode = try FileManager.default.attributesOfItem(atPath: copy.path)[.posixPermissions] as? Int ?? 0o777
        #expect(mode & 0o222 == 0)
        #expect(try ExtendedAttributes.value(QuarantineInfo.attributeName, atPath: copy.path) == quarantine)

        let page = try await reader.openableCopy(of: "site/index.html", in: archive, password: nil)
        #expect(FileManager.default.fileExists(atPath: page.deletingLastPathComponent().appendingPathComponent("style.css").path))
        // Opening the same entries again replaces the read-only copies.
        #expect(try await reader.openableCopy(of: "site/index.html", in: archive, password: nil) == page)
        #expect(try await reader.openableCopy(of: "a b.txt", in: archive, password: nil) == copy)

        let app = try await reader.openableCopy(of: "Tool.app/Contents/Info.plist", in: archive, password: nil)
        #expect(FileManager.default.fileExists(atPath: app.path))
        #expect(ArchiveReader.asksToExtractAllBeforeOpening(ArchiveEntry(path: "Tool.app", isDirectory: true)))
        #expect(ArchiveReader.asksToExtractAllBeforeOpening(ArchiveEntry(path: "bin/run", posixPermissions: 0o755)))
        #expect(ArchiveReader.asksToExtractAllBeforeOpening(ArchiveEntry(path: "setup.command")))
        #expect(!ArchiveReader.asksToExtractAllBeforeOpening(ArchiveEntry(path: "readme.txt", posixPermissions: 0o644)))

        store.removeAll()
        #expect(!FileManager.default.fileExists(atPath: store.root.path))
    }

    // MARK: DEV-092

    @Test func cancellingAnExtractionStopsWritingQuickly() async throws {
        let directory = try TemporaryDirectory()
        let big = try directory.createFolder("big")
        let descriptor = open(big.appendingPathComponent("zeros.bin").path, O_WRONLY | O_CREAT, 0o644)
        ftruncate(descriptor, 600 * 1_048_576)
        close(descriptor)
        let archive = try ArchiveFixtures.infoZip(of: big, to: directory.url("big.zip"))
        let reader = try reader()
        let destination = try directory.createFolder("out")
        let progress = Collector<ContinuousClock.Instant>()
        let task = Task {
            try await reader.extract(archive, to: destination, options: ArchiveExtractionOptions()) { _ in progress.append(.now) }
        }
        try await eventually(timeout: .seconds(10)) { progress.count >= 2 }
        let cancelled = ContinuousClock.now
        task.cancel()
        _ = await task.result
        let stopped = ContinuousClock.now
        #expect(stopped - cancelled < .milliseconds(250) * TestFiles.timeFactor)
        let output = destination.appendingPathComponent("zeros.bin")
        let sizeAfter = (try? FileManager.default.attributesOfItem(atPath: output.path)[.size] as? Int) ?? 0
        try await Task.sleep(for: .milliseconds(300))
        let sizeLater = (try? FileManager.default.attributesOfItem(atPath: output.path)[.size] as? Int) ?? 0
        #expect(sizeLater == sizeAfter)
        // Progress arrived at most 10 times per second.
        let times = progress.values
        if let first = times.first, let last = times.last, times.count > 2 {
            let seconds = Double((last - first).components.seconds) + Double((last - first).components.attoseconds) / 1e18
            #expect(Double(times.count) <= seconds * 10 + 2)
        }
    }

    @Test func throttleAllowsTenReportsPerSecond() {
        var throttle = ProgressThrottle(interval: .milliseconds(100))
        let first = throttle.allows()
        let second = throttle.allows()
        let forced = throttle.allows(force: true)
        #expect(first)
        #expect(!second)
        #expect(forced)
    }

    @Test func mtreeParsing() {
        let listing = BsdtarListing(mtree: """
        #mtree
        /set type=file mode=644
        . time=1.0 mode=755 type=dir
        ./a\\040b.txt time=1790401923.278948600 size=5
        ./dir time=2.0 mode=755 type=dir
        ./dir/U\\314\\210bersicht.txt time=3.5 size=1000
        ./link time=4.0 mode=755 type=link link=a\\040b.txt
        ./new\\012line.txt size=1
        ./back\\134slash.txt size=2
        ./fifo type=fifo
        """)
        #expect(listing.entries.map(\.path) == ["a b.txt", "dir", "dir/Übersicht.txt", "link", "new\nline.txt", "back\\slash.txt"])
        #expect(listing.entries[0].size == 5)
        #expect(listing.entries[0].posixPermissions == 0o644)
        #expect(listing.entries[1].isDirectory)
        #expect(listing.entries[3].linkTarget == "a b.txt")
        #expect(listing.entries[2].dateModified == Date(timeIntervalSince1970: 3.5))
        #expect(listing.storedPaths["dir/Übersicht.txt"] == "./dir/U\u{0308}bersicht.txt")
        #expect(BsdtarListing.literalPattern("a*[1]?.txt") == "a\\*\\[1]\\?.txt")
        #expect(ArchiveReader.patternPath("./x/y") == "x/y")
    }
}
