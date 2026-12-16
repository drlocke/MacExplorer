import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Compress to ZIP / 7z / TAR and Create Archive options (DEV-086, DEV-087, DEV-088, DEV-091,
/// DEV-093) against real files, with bsdtar, unzip and ditto as oracles.
@Suite(.timeLimit(.minutes(3)))
struct ArchiveWriterTests {
    static let zipOptions = ArchiveCreationOptions(format: .zip, method: .deflate, level: 6)

    /// Reads the central directory of a ZIP written by the job.
    func centralDirectory(_ archive: URL) throws -> [ZipFormat.CentralDirectoryEntry] {
        try ZipArchiveFile(url: archive).entries
    }

    func compress(_ items: [URL], options: ArchiveCreationOptions = zipOptions, context: WriterTestContext = WriterTestContext(),
                  style: NameGenerator.Style = .windows, runner: any ProcessRunning = ProcessRunner(),
                  tools: ArchiveToolLocator = ArchiveToolLocator()) async throws -> OperationOutcome {
        let job = CompressJob(items: items, options: options, namingStyle: style, processRunner: runner, tools: tools)
        return try await job.run(in: context)
    }

    // MARK: Naming (DEV-086)

    @Test func compressToZipNamesTheArchiveAfterTheClickedItemAndNumbersFurtherRuns() async throws {
        let directory = try TemporaryDirectory()
        let report = try directory.createFile("Report.pdf", contents: "%PDF-1.4 fixture")
        let first = try await compress([report])
        #expect(first.createdItems.map(\.lastPathComponent) == ["Report.zip"])
        let second = try await compress([report])
        #expect(second.createdItems.map(\.lastPathComponent) == ["Report (2).zip"])
        let finder = try await compress([report], style: .finder)
        #expect(finder.createdItems.map(\.lastPathComponent) == ["Report 2.zip"])
        #expect(try directory.listing().filter { $0.hasPrefix(".mx-") }.isEmpty)
    }

    @Test func severalItemsUseTheClickedItemsName() async throws {
        let directory = try TemporaryDirectory()
        let a = try directory.createFile("a.txt", contents: "A")
        let b = try directory.createFile("b.txt", contents: "B")
        let job = CompressJob(items: [a, b], clickedItem: b, options: Self.zipOptions)
        let outcome = try await job.run(in: WriterTestContext())
        #expect(outcome.createdItems.map(\.lastPathComponent) == ["b.zip"])
        #expect(try archiveEntries(outcome.createdItems[0]).sorted() == ["a.txt", "b.txt"])
    }

    @Test func folderNamesKeepTheirDots() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("v1.2")
        try directory.createFile("v1.2/readme.txt", contents: "x")
        #expect(CompressJob.archiveBaseName(for: folder) == "v1.2")
        let outcome = try await compress([folder])
        #expect(outcome.createdItems.map(\.lastPathComponent) == ["v1.2.zip"])
    }

    // MARK: Contents (DEV-086)

    @Test func zipContainsEmptyFoldersAndHiddenFilesButNoDSStoreOrMacOSX() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Project")
        try directory.createFolder("Project/Empty")
        try directory.createFile("Project/.hidden", contents: "secret")
        try directory.createFile("Project/.DS_Store", contents: "junk")
        try directory.createFile("Project/Sub/file.txt", contents: "content")
        let outcome = try await compress([folder])
        let archive = try #require(outcome.createdItems.first)
        let names = try archiveEntries(archive).sorted()
        #expect(names == ["Project/", "Project/.hidden", "Project/Empty/", "Project/Sub/", "Project/Sub/file.txt"])
        let test = try runTool("/usr/bin/unzip", ["-t", archive.path])
        #expect(test.status == 0, "\(test.output)")
        let entries = try centralDirectory(archive)
        #expect(entries.allSatisfy { $0.flags.contains(.utf8) })
        #expect(entries.first { $0.name() == "Project/Sub/file.txt" }?.method == .deflated)
    }

    @Test func namesAreStoredPrecomposedInUTF8() async throws {
        let directory = try TemporaryDirectory()
        let decomposed = "Cafe\u{301}.txt"
        let file = try directory.createFile(decomposed, contents: "é")
        let outcome = try await compress([file])
        let entries = try centralDirectory(try #require(outcome.createdItems.first))
        let raw = try #require(entries.first).rawName
        #expect(raw == Data("Café.txt".precomposedStringWithCanonicalMapping.utf8))
        #expect(try #require(entries.first).flags.contains(.utf8))
    }

    @Test func symbolicLinksAreStoredAsLinksOrFollowed() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Links")
        try directory.createFile("Links/target.txt", contents: "target data")
        try directory.createSymlink("Links/link.txt", to: "target.txt")

        var options = Self.zipOptions
        options.retainsSymbolicLinks = true
        let kept = try await compress([folder], options: options)
        let keptEntry = try #require(try centralDirectory(kept.createdItems[0]).first { $0.name() == "Links/link.txt" })
        #expect(keptEntry.isSymbolicLink)
        let extractedKept = try TemporaryDirectory()
        try Fixtures.run("/usr/bin/unzip", ["-q", kept.createdItems[0].path, "-d", extractedKept.url.path])
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: extractedKept.url("Links/link.txt").path) == "target.txt")

        options.retainsSymbolicLinks = false
        let followed = try await compress([folder], options: options, style: .finder)
        let followedEntry = try #require(try centralDirectory(followed.createdItems[0]).first { $0.name() == "Links/link.txt" })
        #expect(!followedEntry.isSymbolicLink)
        let extractedFollowed = try TemporaryDirectory()
        try Fixtures.run("/usr/bin/unzip", ["-q", followed.createdItems[0].path, "-d", extractedFollowed.url.path])
        #expect(try extractedFollowed.contents(of: "Links/link.txt") == "target data")
    }

    @Test func extractedContentsMatchTheSourceByteForByte() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Data")
        var random = SystemRandomNumberGenerator()
        let payload = Data((0..<3_000_000).map { _ in UInt8.random(in: 0...255, using: &random) })
        try directory.createFile("Data/random.bin", data: payload)
        try directory.createFile("Data/text.txt", contents: String(repeating: "compressible text ", count: 50_000))
        try directory.createFile("Data/empty.txt", contents: "")
        let outcome = try await compress([folder])
        let extracted = try TemporaryDirectory()
        try Fixtures.run("/usr/bin/ditto", ["-x", "-k", outcome.createdItems[0].path, extracted.url.path])
        #expect(try Data(contentsOf: extracted.url("Data/random.bin")) == payload)
        #expect(try extracted.contents(of: "Data/text.txt") == String(repeating: "compressible text ", count: 50_000))
        #expect(try Data(contentsOf: extracted.url("Data/empty.txt")).isEmpty)
    }

    @Test func modificationDatesAndPermissionsSurviveTheRoundTrip() async throws {
        let directory = try TemporaryDirectory()
        let date = Date(timeIntervalSince1970: 1_600_000_000)
        let file = try directory.createFile("script.sh", contents: "#!/bin/sh\n", modified: date)
        try directory.setPermissions("script.sh", 0o755)
        let outcome = try await compress([file])
        let extracted = try TemporaryDirectory()
        try Fixtures.run("/usr/bin/unzip", ["-q", outcome.createdItems[0].path, "-d", extracted.url.path])
        let attributes = try FileManager.default.attributesOfItem(atPath: extracted.url("script.sh").path)
        #expect((attributes[.posixPermissions] as? Int) == 0o755)
        let extractedDate = try #require(attributes[.modificationDate] as? Date)
        #expect(abs(extractedDate.timeIntervalSince(date)) < 2)
    }

    @Test func undoMovesTheNewArchiveToTheTrash() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("a.txt", contents: "A")
        let outcome = try await compress([file])
        let undo = try #require(outcome.undo)
        #expect(undo.kind == .compress)
        #expect(undo.inverseSteps == [.moveToTrash(WriterItemState.capture(outcome.createdItems[0]), confirmIfModified: true)])
    }

    @Test func itemsFromDifferentFoldersWithTheSameNameGetUniqueRootNames() async throws {
        let directory = try TemporaryDirectory()
        let one = try directory.createFile("one/a.txt", contents: "1")
        let two = try directory.createFile("two/a.txt", contents: "2")
        let job = CompressJob(items: [one, two], destinationFolder: directory.url, options: Self.zipOptions)
        let outcome = try await job.run(in: WriterTestContext())
        #expect(try archiveEntries(outcome.createdItems[0]).sorted() == ["a (2).txt", "a.txt"])
        var tar = ArchiveCreationOptions.tar(settings: AppSettings())
        tar.retainsHardLinks = true
        let tarJob = CompressJob(items: [one, two], destinationFolder: directory.url, options: tar)
        let tarOutcome = try await tarJob.run(in: WriterTestContext())
        #expect(try archiveEntries(tarOutcome.createdItems[0]).sorted() == ["a (2).txt", "a.txt"])
        let extracted = try TemporaryDirectory()
        try Fixtures.run("/usr/bin/tar", ["-xf", tarOutcome.createdItems[0].path, "-C", extracted.url.path])
        #expect(try extracted.contents(of: "a (2).txt") == "2")
    }

    // MARK: Passwords (DEV-085, DEV-088)

    @Test func aesArchivesAreReadableWithThePasswordAndNoProcessSeesIt() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("secret.txt", contents: "top secret contents")
        var options = Self.zipOptions
        options.password = ArchivePassword("pa ss'word")
        options.encryption = .aes256
        let runner = RecordingProcessRunner()
        let outcome = try await compress([file], options: options, runner: runner)
        #expect(runner.requests.isEmpty)
        let archive = try #require(outcome.createdItems.first)
        let entry = try #require(try centralDirectory(archive).first)
        #expect(entry.isEncrypted)
        #expect(entry.method == .aes)
        #expect(entry.aes?.keyBits == 256)
        let output = try runTool("/usr/bin/tar", ["--passphrase", "pa ss'word", "-xOf", archive.path, "secret.txt"])
        #expect(output.status == 0, "\(output.error)")
        #expect(output.output == "top secret contents")
        let wrong = try runTool("/usr/bin/tar", ["--passphrase", "wrong", "-xOf", archive.path, "secret.txt"])
        #expect(wrong.status != 0)
    }

    @Test func zipCryptoArchivesAreReadableByUnzip() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("legacy.txt", contents: String(repeating: "legacy ", count: 1_000))
        var options = Self.zipOptions
        options.password = ArchivePassword("secret")
        options.encryption = .zipCrypto
        let outcome = try await compress([file], options: options)
        let archive = try #require(outcome.createdItems.first)
        let output = try runTool("/usr/bin/unzip", ["-P", "secret", "-p", archive.path, "legacy.txt"])
        #expect(output.status == 0, "\(output.error)")
        #expect(output.output == String(repeating: "legacy ", count: 1_000))
        let test = try runTool("/usr/bin/unzip", ["-P", "secret", "-t", archive.path])
        #expect(test.status == 0)
    }

    @Test func passwordsAreOnlyValidForZip() {
        var options = ArchiveCreationOptions(format: .sevenZip)
        options.password = ArchivePassword("x")
        #expect(throws: ExplorerError.self) { try options.validate() }
        #expect(!ArchiveCreationFormat.sevenZip.supportsPassword)
        #expect(ArchiveCreationFormat.zip.supportsPassword)
        var empty = ArchiveCreationOptions(format: .zip)
        empty.password = ArchivePassword("")
        #expect(throws: ExplorerError.self) { try empty.validate() }
    }

    // MARK: Methods and levels (DEV-088)

    @Test func storeWritesUncompressedEntries() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("plain.txt", contents: String(repeating: "a", count: 10_000))
        let outcome = try await compress([file], options: ArchiveCreationOptions(format: .zip, method: .store, level: 0))
        let entry = try #require(try centralDirectory(outcome.createdItems[0]).first)
        #expect(entry.method == .stored)
        #expect(entry.compressedSize == 10_000)
    }

    @Test func deflateLevelsCompressAndStoreDoesNot() async throws {
        let directory = try TemporaryDirectory()
        var text = ""
        for index in 0..<40_000 { text += "line \(index % 997) of a fairly repetitive text\n" }
        let file = try directory.createFile("text.txt", contents: text)
        let stored = try await compress([file], options: ArchiveCreationOptions(format: .zip, method: .store, level: 0))
        let fast = try await compress([file], options: ArchiveCreationOptions(format: .zip, method: .deflate, level: 1))
        let best = try await compress([file], options: ArchiveCreationOptions(format: .zip, method: .deflate, level: 9))
        let zeroLevel = try await compress([file], options: ArchiveCreationOptions(format: .zip, method: .deflate, level: 0))
        let storedSize = try #require(try centralDirectory(stored.createdItems[0]).first).compressedSize
        let fastSize = try #require(try centralDirectory(fast.createdItems[0]).first).compressedSize
        let bestSize = try #require(try centralDirectory(best.createdItems[0]).first).compressedSize
        #expect(storedSize == UInt64(text.utf8.count))
        #expect(fastSize < storedSize / 5)
        #expect(bestSize < storedSize / 5)
        // Level 0 of Deflate stores the data (zlib's level 0 would only add framing).
        #expect(try #require(try centralDirectory(zeroLevel.createdItems[0]).first).method == .stored)
    }

    @Test func formatsListTheirMethodsInSheetOrder() {
        #expect(ArchiveCreationFormat.allCases == [.sevenZip, .tarGNU, .tarPax, .tarPaxRestricted, .tarUstar, .zip])
        #expect(ArchiveCreationFormat.zip.methods == [.store, .deflate])
        #expect(ArchiveCreationFormat.sevenZip.methods == [.store, .deflate, .bzip2, .lzma1, .lzma2, .ppmd])
        #expect(ArchiveCreationFormat.sevenZip.defaultMethod == .lzma2)
        for tar in [ArchiveCreationFormat.tarGNU, .tarPax, .tarPaxRestricted, .tarUstar] {
            #expect(tar.methods == [.none, .bzip2, .gzip, .xz, .zstandard])
        }
        #expect(ArchiveCompressionMethod.bzip2.levelRange == 1...9)
        #expect(ArchiveCompressionMethod.store.levelRange == 0...0)
        #expect(ArchiveCreationOptions(format: .zip, method: .deflate, level: 42).effectiveLevel == 9)
    }

    @Test func rememberedOptionsNeverContainThePassword() {
        var options = ArchiveCreationOptions(format: .zip, method: .deflate, level: 3, password: ArchivePassword("x"), encryption: .zipCrypto,
                                             includesMacMetadata: true, excludesDSStore: false, retainsSymbolicLinks: false)
        options.retainsHardLinks = false
        let remembered = options.rememberable
        #expect(remembered == AppSettings.CreateArchiveOptions(format: .zip, method: .deflate, level: 3, encryption: .zipCrypto,
                                                                retainSymbolicLinks: false, retainHardLinks: false, excludeDSStoreFiles: false))
        let restored = ArchiveCreationOptions(sheet: remembered, includesMacMetadata: false)
        #expect(restored.password == nil)
        #expect(restored.level == 3)
        #expect(AppSettings.CreateArchiveOptions.default.format == .zip)
        #expect(AppSettings.CreateArchiveOptions.default.level == 6)
    }

    @Test func zstandardNeedsTheTool() throws {
        let missing = ArchiveToolLocator(isExecutable: { _ in false })
        #expect(!missing.isAvailable(.zstandard))
        #expect(missing.isAvailable(.xz))
        let options = ArchiveCreationOptions(format: .tarPax, method: .zstandard, level: 3)
        #expect(throws: ExplorerError.self) { try options.validate(tools: missing) }
        let present = ArchiveToolLocator(isExecutable: { $0 == "/usr/local/bin/zstd" })
        #expect(present.zstandardPath == "/usr/local/bin/zstd")
        try options.validate(tools: present)
        let english = LocalizationOverride.withLanguage("en") { ArchiveCompressionMethod.zstandardUnavailableToolTip }
        #expect(english == "Zstandard needs the “zstd” tool.")
    }

    @Test(arguments: [
        (ArchiveCreationFormat.sevenZip, ArchiveCompressionMethod.store), (.sevenZip, .deflate), (.sevenZip, .bzip2), (.sevenZip, .lzma1),
        (.sevenZip, .lzma2), (.sevenZip, .ppmd), (.tarGNU, .none), (.tarGNU, .bzip2), (.tarGNU, .gzip), (.tarGNU, .xz),
        (.tarPax, .none), (.tarPax, .gzip), (.tarPaxRestricted, .none), (.tarPaxRestricted, .xz), (.tarUstar, .none), (.tarUstar, .bzip2),
        (.zip, .store), (.zip, .deflate),
    ])
    func everyFormatAndMethodProducesAListableArchive(format: ArchiveCreationFormat, method: ArchiveCompressionMethod) async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Set")
        try directory.createFile("Set/a.txt", contents: String(repeating: "alpha ", count: 500))
        try directory.createFile("Set/Sub/b.txt", contents: "beta")
        let options = ArchiveCreationOptions(format: format, method: method, level: 5)
        let outcome = try await compress([folder], options: options)
        let archive = try #require(outcome.createdItems.first)
        #expect(archive.lastPathComponent == "Set." + options.fileExtension)
        let names = try archiveEntries(archive).map { $0.hasSuffix("/") ? String($0.dropLast()) : $0 }.sorted()
        #expect(names == ["Set", "Set/Sub", "Set/Sub/b.txt", "Set/a.txt"])
    }

    @Test func sevenZipUsesLZMA2AndTarIsUncompressedRestrictedPax() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("doc.txt", contents: String(repeating: "7z ", count: 2_000))
        let sevenZip = try await compress([file], options: .sevenZip(settings: AppSettings()))
        #expect(sevenZip.createdItems.map(\.lastPathComponent) == ["doc.7z"])
        let sevenZipHeader = try Data(contentsOf: sevenZip.createdItems[0]).prefix(6)
        #expect(sevenZipHeader == Data([0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C]))
        #expect(try archiveEntries(sevenZip.createdItems[0]) == ["doc.txt"])
        let tar = try await compress([file], options: .tar(settings: AppSettings()))
        #expect(tar.createdItems.map(\.lastPathComponent) == ["doc.tar"])
        let tarData = try Data(contentsOf: tar.createdItems[0])
        // ustar magic at offset 257 of the first header: an uncompressed tar.
        #expect(tarData[257..<262] == Data("ustar".utf8))
        let listing = try runTool("/usr/bin/tar", ["-tvf", tar.createdItems[0].path])
        #expect(listing.output.contains("doc.txt"))
        #expect(tar.undo?.kind == .compress)
    }

    @Test func tarWithoutHardLinksStoresFullCopies() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Links")
        let original = try directory.createFile("Links/original.txt", contents: "shared data")
        try FileManager.default.linkItem(at: original, to: directory.url("Links/hard.txt"))
        var options = ArchiveCreationOptions.tar(settings: AppSettings())
        options.retainsHardLinks = true
        let kept = try await compress([folder], options: options)
        let keptListing = try runTool("/usr/bin/tar", ["-tvf", kept.createdItems[0].path]).output
        #expect(keptListing.contains("link to"))
        options.retainsHardLinks = false
        let broken = try await compress([folder], options: options, style: .finder)
        let brokenListing = try runTool("/usr/bin/tar", ["-tvf", broken.createdItems[0].path]).output
        #expect(!brokenListing.contains("link to"))
        let extracted = try TemporaryDirectory()
        try Fixtures.run("/usr/bin/tar", ["-xf", broken.createdItems[0].path, "-C", extracted.url.path])
        #expect(try extracted.contents(of: "Links/hard.txt") == "shared data")
        #expect(try extracted.contents(of: "Links/original.txt") == "shared data")
    }

    // MARK: macOS metadata (DEV-091)

    @Test func macMetadataRoundTripsOnlyWhenIncluded() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("Tagged.txt", contents: "tagged")
        try (file as NSURL).setResourceValue(["Red"], forKey: .tagNamesKey)
        try WriterXattr.set("com.example.writer-test", Data("value".utf8), on: file)

        var options = Self.zipOptions
        options.includesMacMetadata = false
        let clean = try await compress([file], options: options)
        #expect(try centralDirectory(clean.createdItems[0]).map { $0.name() } == ["Tagged.txt"])

        options.includesMacMetadata = true
        let context = WriterTestContext()
        let rich = try await compress([file], options: options, context: context, style: .finder)
        #expect(context.failures.isEmpty, "\(context.failures)")
        // bsdtar hides AppleDouble entries of ZIPs (it applies them as metadata); read the central directory.
        let names = try centralDirectory(rich.createdItems[0]).map { $0.name() }
        #expect(names == ["Tagged.txt", "__MACOSX/", "__MACOSX/._Tagged.txt"])
        // ditto is the compatibility oracle: it merges __MACOSX back into the extracted file.
        let extracted = try TemporaryDirectory()
        try Fixtures.run("/usr/bin/ditto", ["-x", "-k", rich.createdItems[0].path, extracted.url.path])
        let tags = try extracted.url("Tagged.txt").resourceValues(forKeys: [.tagNamesKey]).tagNames
        #expect(tags == ["Red"])
        #expect(try WriterXattr.get("com.example.writer-test", of: extracted.url("Tagged.txt")) == Data("value".utf8))
        #expect(!extracted.exists("__MACOSX"))
    }

    // MARK: Errors, progress, cancellation (DEV-093)

    @Test func anUnreadableFileAsksAndCanBeSkipped() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Mixed")
        try directory.createFile("Mixed/ok.txt", contents: "ok")
        let locked = try directory.createFile("Mixed/unreadable.txt", contents: "no")
        try directory.setPermissions("Mixed/unreadable.txt", 0o000)
        defer { try? directory.setPermissions("Mixed/unreadable.txt", 0o644) }
        let context = WriterTestContext(recovery: { _ in .skip })
        let outcome = try await compress([folder], context: context)
        #expect(context.failures.count == 1)
        #expect(context.failures.first?.error.kind == .accessDenied)
        #expect(context.failures.first?.item == locked)
        #expect(outcome.skippedItems == [locked])
        #expect(try archiveEntries(outcome.createdItems[0]).sorted() == ["Mixed/", "Mixed/ok.txt"])
    }

    @Test func cancellingAtTheErrorLeavesNothingBehind() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Mixed")
        try directory.createFile("Mixed/unreadable.txt", contents: "no")
        try directory.setPermissions("Mixed/unreadable.txt", 0o000)
        defer { try? directory.setPermissions("Mixed/unreadable.txt", 0o644) }
        let outcome = try await compress([folder], context: WriterTestContext(recovery: { _ in .cancel }))
        #expect(outcome.wasCancelled)
        #expect(outcome.createdItems.isEmpty)
        #expect(try directory.listing() == ["Mixed/", "Mixed/unreadable.txt"])
    }

    @Test func cancellingWhileWritingRemovesTheTemporaryArchive() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Big")
        for index in 0..<20 { try directory.createFile("Big/file\(index).bin", size: 300_000) }
        let context = WriterTestContext(cancelAfterCheckpoints: 12)
        let outcome = try await compress([folder], context: context)
        #expect(outcome.wasCancelled)
        #expect(try directory.listing().allSatisfy { $0.hasPrefix("Big/") })
        #expect(context.reports.last?.phase == .cancelled)
    }

    @Test func progressReportsTotalsAndFinishes() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("P")
        try directory.createFile("P/a.bin", size: 100_000)
        try directory.createFile("P/b.bin", size: 50_000)
        let context = WriterTestContext()
        _ = try await compress([folder], context: context)
        let reports = context.reports
        #expect(reports.first?.phase == .discovering)
        #expect(reports.first?.id == context.jobID)
        #expect(reports.contains { $0.totalItems == 3 && $0.totalBytes == 150_000 })
        #expect(reports.last?.phase == .finished)
        #expect(reports.last?.completedBytes == 150_000)
        #expect(reports.last?.completedItems == 3)
        #expect(reports.last?.kind == .compress)
    }

    @Test func bsdtarFailuresAreReported() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("a.txt", contents: "a")
        let context = WriterTestContext(recovery: { _ in .skip })
        // A missing zstd tool is refused before anything runs.
        let options = ArchiveCreationOptions(format: .tarGNU, method: .zstandard, level: 3)
        await #expect(throws: ExplorerError.self) {
            _ = try await self.compress([file], options: options, context: context, tools: ArchiveToolLocator(isExecutable: { _ in false }))
        }
        let error = TarArchiveBuilder.error(exitStatus: 1, standardError: "tar: Can't open `x.txt': Permission denied\ntar: Error exit delayed from previous errors.\n",
                                            archive: directory.url("a.tar"))
        #expect(error.kind == .accessDenied)
        #expect(error.itemName == "x.txt")
        let full = TarArchiveBuilder.error(exitStatus: 1, standardError: "tar: Write error: No space left on device\n", archive: directory.url("a.tar"))
        #expect(full.kind == .diskFull)
    }

    @Test func bsdtarArgumentsFollowTheOptions() throws {
        let archive = URL(fileURLWithPath: "/tmp/out.tmp")
        let listFile = URL(fileURLWithPath: "/tmp/list.tmp")
        let list = try TarArchiveBuilder.entryList([.init(baseFolder: URL(fileURLWithPath: "/src"), archivePath: "a")])
        #expect(list.isNullSeparated)
        let sevenZip = try TarArchiveBuilder.arguments(options: ArchiveCreationOptions(format: .sevenZip, method: .lzma2, level: 7),
                                                       tools: ArchiveToolLocator(), archive: archive, list: list, listFile: listFile)
        #expect(sevenZip.contains("7zip:compression=lzma2,7zip:compression-level=7"))
        #expect(sevenZip.contains("--no-mac-metadata"))
        let gzip = try TarArchiveBuilder.arguments(options: ArchiveCreationOptions(format: .tarGNU, method: .gzip, level: 4, includesMacMetadata: true,
                                                                                    retainsSymbolicLinks: false),
                                                   tools: ArchiveToolLocator(), archive: archive, list: list, listFile: listFile)
        #expect(gzip.contains("-z"))
        #expect(gzip.contains("gzip:compression-level=4"))
        #expect(gzip.contains("--mac-metadata"))
        #expect(gzip.contains("-L"))
        #expect(Array(gzip.suffix(5)) == ["-C", "/src", "--null", "-T", "/tmp/list.tmp"])
        let zstd = try TarArchiveBuilder.arguments(options: ArchiveCreationOptions(format: .tarPax, method: .zstandard, level: 3),
                                                   tools: ArchiveToolLocator(isExecutable: { $0 == "/opt/homebrew/bin/zstd" }),
                                                   archive: archive, list: list, listFile: listFile)
        #expect(zstd.contains("/opt/homebrew/bin/zstd -3"))
        let multi = try TarArchiveBuilder.entryList([
            .init(baseFolder: URL(fileURLWithPath: "/one"), archivePath: "a"), .init(baseFolder: URL(fileURLWithPath: "/two"), archivePath: "b"),
        ])
        #expect(!multi.isNullSeparated)
        #expect(String(decoding: multi.data, as: UTF8.self) == "-C\n/one\na\n-C\n/two\nb\n")
        #expect(throws: ExplorerError.self) {
            try TarArchiveBuilder.entryList([
                .init(baseFolder: URL(fileURLWithPath: "/one"), archivePath: "a\nb"), .init(baseFolder: URL(fileURLWithPath: "/two"), archivePath: "c"),
            ])
        }
    }
}
