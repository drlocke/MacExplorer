import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerOperations

/// Extract All, Extract Here, Extract to “Name”, copying entries out of an archive, conflicts,
/// passwords, zip-slip and zip-bomb protection, quarantine and AppleDouble merging (DEV-081,
/// DEV-083, DEV-084, DEV-085, DEV-090, DEV-091, DEV-092, DEV-093).
@Suite(.timeLimit(.minutes(3)))
struct ExtractJobTests {
    struct Fixture {
        let directory: TemporaryDirectory
        let trash: TemporaryDirectory
        let passwords = ArchivePasswordStore()

        init() throws {
            directory = try TemporaryDirectory()
            trash = try TemporaryDirectory(prefix: "MacExplorerTrashTests")
        }

        func job(
            _ archive: URL, destination: ExtractJob.Destination, reader: any ArchiveReading = ZipTestArchiveReader(),
            entries: [String]? = nil, innerFolder: String = "", expansionConfirmed: Bool = false,
            ubiquity: (any UbiquityInfoProviding)? = nil, capacity: Int64? = 1 << 40, style: NameGenerator.Style = .windows
        ) -> ExtractJob {
            ExtractJob(archive: archive, destination: destination, entries: entries, innerFolder: innerFolder,
                       expansionConfirmed: expansionConfirmed, namingStyle: style, reader: reader, passwords: passwords,
                       trash: FolderReplacedItemTrash(folder: trash.url), ubiquity: ubiquity, capacity: { _ in capacity })
        }

        /// A ZIP of `tree` made by ditto (the Finder-compatible oracle).
        func zip(_ tree: [String: String], name: String = "Archive.zip", keepParent: String? = nil) throws -> URL {
            let source = try TemporaryDirectory(prefix: "MacExplorerZipSource")
            let root = keepParent.map { source.url.appending(component: $0) } ?? source.url
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            for (path, contents) in tree.sorted(by: { $0.key < $1.key }) {
                let url = root.appending(path: path)
                if path.hasSuffix("/") {
                    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                } else {
                    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try Data(contents.utf8).write(to: url)
                }
            }
            return try Fixtures.writeZip(of: root, to: directory.url(name), keepParent: keepParent != nil)
        }
    }

    func files(in folder: URL) throws -> [String] {
        ((FileManager.default.enumerator(atPath: folder.path)?.allObjects as? [String]) ?? []).sorted()
    }

    // MARK: Destinations

    @Test func defaultDestinationStripsArchiveExtensions() {
        let parent = URL(fileURLWithPath: "/tmp/parent")
        #expect(ExtractJob.defaultDestination(for: parent.appending(component: "Name.zip")).path == "/tmp/parent/Name")
        #expect(ExtractJob.defaultDestination(for: parent.appending(component: "Name.tar.gz")).path == "/tmp/parent/Name")
        #expect(ExtractJob.defaultDestination(for: parent.appending(component: "photos.tar.bz2")).path == "/tmp/parent/photos")
        #expect(ExtractJob.defaultDestination(for: parent.appending(component: "a.b.7z")).path == "/tmp/parent/a.b")
    }

    // MARK: Archives that are only in the cloud (DEV-067)

    @Test func aCloudOnlyArchiveIsDownloadedBeforeItIsListed() async throws {
        let fixture = try Fixture()
        let archive = try fixture.zip(["a.txt": "a"])
        let destination = ExtractJob.defaultDestination(for: archive)
        let ubiquity = FakeUbiquity()
        ubiquity.set(UbiquityInfo(isUbiquitous: true, isDataless: true, providerName: "OneDrive"), for: archive)
        let outcome = try await fixture.job(archive, destination: .folder(destination), ubiquity: ubiquity).run(in: WriterTestContext())
        #expect(outcome.failures.isEmpty && !outcome.wasCancelled)
        #expect(ubiquity.downloaded == [archive.standardizedFileURL.path])
        #expect(try files(in: destination) == ["a.txt"])
    }

    @Test func anArchiveOnThisMacIsNotDownloaded() async throws {
        let fixture = try Fixture()
        let archive = try fixture.zip(["a.txt": "a"])
        let ubiquity = FakeUbiquity()
        _ = try await fixture.job(archive, destination: .folder(ExtractJob.defaultDestination(for: archive)), ubiquity: ubiquity)
            .run(in: WriterTestContext())
        #expect(ubiquity.downloaded.isEmpty)
    }

    @Test func extractAllReproducesAThousandEntriesByteForByte() async throws {
        let fixture = try Fixture()
        var tree: [String: String] = [:]
        for index in 0..<1_000 { tree["folder\(index % 10)/file\(index).txt"] = "content \(index) " + String(repeating: "x", count: index) }
        let archive = try fixture.zip(tree)
        let destination = ExtractJob.defaultDestination(for: archive)
        let context = WriterTestContext()
        let outcome = try await fixture.job(archive, destination: .folder(destination)).run(in: context)
        #expect(!outcome.wasCancelled)
        #expect(outcome.failures.isEmpty)
        #expect(outcome.createdItems == [destination])
        let oracle = try TemporaryDirectory()
        try Fixtures.run("/usr/bin/ditto", ["-x", "-k", archive.path, oracle.url.path])
        let extractedFiles = try files(in: destination)
        #expect(extractedFiles == (try files(in: oracle.url)))
        for relative in extractedFiles where relative.hasSuffix(".txt") {
            #expect(try Data(contentsOf: destination.appending(path: relative)) == Data(contentsOf: oracle.url.appending(path: relative)))
        }
        #expect(context.reports.contains { $0.totalItems == 1_010 })
        #expect(context.reports.last?.phase == .finished)
        #expect(context.reports.last?.completedItems == 1_010)
        #expect(!(try files(in: fixture.directory.url)).contains { $0.contains(".mx-") })
        // Undo moves the new folder to the Trash.
        #expect(outcome.undo?.inverseSteps == [.moveToTrash(WriterItemState.capture(destination), confirmIfModified: true)])
        #expect(fixture.job(archive, destination: .folder(destination)).folderToShow(after: outcome) == destination)
    }

    @Test func extractHereDoesNotWrapASingleTopLevelFolder() async throws {
        let fixture = try Fixture()
        let archive = try fixture.zip(["a.txt": "A", "sub/b.txt": "B"], name: "Project.zip", keepParent: "Project")
        let target = try fixture.directory.createFolder("Here")
        let outcome = try await fixture.job(archive, destination: .here(target)).run(in: WriterTestContext())
        #expect(outcome.createdItems == [target.appending(component: "Project")])
        #expect(try fixture.directory.contents(of: "Here/Project/sub/b.txt") == "B")

        let loose = try fixture.zip(["one.txt": "1", "two.txt": "2"], name: "Loose.zip")
        let looseTarget = try fixture.directory.createFolder("LooseHere")
        let looseOutcome = try await fixture.job(loose, destination: .here(looseTarget)).run(in: WriterTestContext())
        #expect(Set(looseOutcome.createdItems.map(\.lastPathComponent)) == ["one.txt", "two.txt"])
        #expect(try fixture.directory.contents(of: "LooseHere/two.txt") == "2")
    }

    @Test func extractToNameUsesTheNextFreeName() async throws {
        let fixture = try Fixture()
        let archive = try fixture.zip(["a.txt": "A"], name: "Report.zip")
        try fixture.directory.createFolder("Report")
        let job = fixture.job(archive, destination: .newFolderNamedAfterArchive(in: fixture.directory.url))
        let outcome = try await job.run(in: WriterTestContext())
        #expect(outcome.createdItems.map(\.lastPathComponent) == ["Report (2)"])
        #expect(try fixture.directory.contents(of: "Report (2)/a.txt") == "A")
        #expect(job.folderToShow(after: outcome).lastPathComponent == "Report (2)")
        let finder = try await fixture.job(archive, destination: .newFolderNamedAfterArchive(in: fixture.directory.url), style: .finder)
            .run(in: WriterTestContext())
        #expect(finder.createdItems.map(\.lastPathComponent) == ["Report 2"])
    }

    @Test func copyingEntriesOutOfAnInnerFolderStripsItsPath() async throws {
        let fixture = try Fixture()
        let archive = try fixture.zip(["docs/a.txt": "A", "docs/sub/b.txt": "B", "docs/c.txt": "C", "other.txt": "O"])
        let target = try fixture.directory.createFolder("Desktop")
        let outcome = try await fixture.job(archive, destination: .here(target), entries: ["docs/a.txt", "docs/sub"], innerFolder: "docs")
            .run(in: WriterTestContext())
        #expect(Set(outcome.createdItems.map(\.lastPathComponent)) == ["a.txt", "sub"])
        #expect(try files(in: target) == ["a.txt", "sub", "sub/b.txt"])
    }

    /// DEV-081: ⌘C on two archive entries and ⌘V in a folder extracts both; the progress
    /// counts the extracted entries, so the row reads "Extracting 2 items from “Archive.zip” to
    /// “Desktop”" / „2 Objekte werden aus „Archive.zip“ nach „Desktop“ extrahiert“.
    @Test func pastedEntriesAreCountedInTheHeadline() async throws {
        let fixture = try Fixture()
        let archive = try fixture.zip(["a.txt": "A", "b.txt": "B", "c.txt": "C"])
        let target = try fixture.directory.createFolder("Desktop")
        let context = WriterTestContext()
        let job = fixture.job(archive, destination: .here(target), entries: ["a.txt", "b.txt"])
        let outcome = try await job.run(in: context)
        #expect(outcome.failures.isEmpty)
        #expect(try files(in: target) == ["a.txt", "b.txt"])
        let counted = try #require(context.reports.last { $0.totalItems == 2 })
        #expect(counted.sourceName == "Archive.zip")
        #expect(counted.destinationName == "Desktop")
        #expect(context.reports.last?.completedItems == 2)
        let headline = texts { counted.headline }
        #expect(headline.en == "Extracting 2 items from “Archive.zip” to “Desktop”")
        #expect(headline.de == "2 Objekte werden aus „Archive.zip“ nach „Desktop“ extrahiert")
        // Before the entries are listed, the row names only the archive.
        let initial = texts { job.initialProgress.headline }
        #expect(initial.en == "Extracting “Archive.zip” to “Desktop”")
        #expect(initial.de == "„Archive.zip“ wird nach „Desktop“ extrahiert")
    }

    // MARK: Conflicts (OPS-059, OPS-062)

    @Test func skipLeavesAnExistingFileUnchanged() async throws {
        let fixture = try Fixture()
        let archive = try fixture.zip(["a.txt": "new", "b.txt": "B"])
        let target = try fixture.directory.createFolder("Target")
        try fixture.directory.createFile("Target/a.txt", contents: "old")
        let context = WriterTestContext(conflicts: { _ in .skip })
        let outcome = try await fixture.job(archive, destination: .here(target)).run(in: context)
        #expect(context.conflicts.count == 1)
        #expect(context.conflicts.first?.kind == .fileOntoFile)
        #expect(context.conflicts.first?.sourceName == "a.txt")
        #expect(context.conflicts.first?.destinationSize == 3)
        #expect(try fixture.directory.contents(of: "Target/a.txt") == "old")
        #expect(try fixture.directory.contents(of: "Target/b.txt") == "B")
        #expect(outcome.skippedItems == [target.appending(component: "a.txt")])
    }

    @Test func replaceMovesTheOriginalToTheTrashAndUndoBringsItBack() async throws {
        let fixture = try Fixture()
        let archive = try fixture.zip(["a.txt": "new"])
        let target = try fixture.directory.createFolder("Target")
        try fixture.directory.createFile("Target/a.txt", contents: "old")
        let outcome = try await fixture.job(archive, destination: .here(target)).run(in: WriterTestContext(conflicts: { _ in .replace }))
        #expect(try fixture.directory.contents(of: "Target/a.txt") == "new")
        #expect(try fixture.trash.contents(of: "a.txt") == "old")
        let item = try #require(outcome.undo?.items.first)
        #expect(item.replacedOriginal?.path == target.appending(component: "a.txt").path)
        #expect(item.replacedOriginalInTrash?.path == fixture.trash.url("a.txt").path)
        #expect(outcome.undo?.inverseSteps.count == 2)
    }

    @Test func keepBothExtractsUnderTheNextFreeName() async throws {
        let fixture = try Fixture()
        let archive = try fixture.zip(["a.txt": "new", "docs/x.txt": "X"])
        let target = try fixture.directory.createFolder("Target")
        try fixture.directory.createFile("Target/a.txt", contents: "old")
        try fixture.directory.createFile("Target/docs", contents: "a file named like the folder")
        _ = try await fixture.job(archive, destination: .here(target)).run(in: WriterTestContext(conflicts: { _ in .keepBoth }))
        #expect(try fixture.directory.contents(of: "Target/a (2).txt") == "new")
        #expect(try fixture.directory.contents(of: "Target/a.txt") == "old")
        #expect(try fixture.directory.contents(of: "Target/docs (2)/x.txt") == "X")
    }

    @Test func existingFoldersMerge() async throws {
        let fixture = try Fixture()
        let archive = try fixture.zip(["docs/new.txt": "N"])
        let target = try fixture.directory.createFolder("Target")
        try fixture.directory.createFile("Target/docs/old.txt", contents: "O")
        let context = WriterTestContext(conflicts: { $0.kind == .folderOntoFolder ? .merge : .skip })
        let outcome = try await fixture.job(archive, destination: .here(target)).run(in: context)
        #expect(context.conflicts.map(\.kind) == [.folderOntoFolder])
        #expect(try files(in: target) == ["docs", "docs/new.txt", "docs/old.txt"])
        #expect(outcome.createdItems == [target.appending(path: "docs/new.txt")])
    }

    // MARK: Security (DEV-090)

    @Test func entriesOutsideTheDestinationAreSkippedAndReported() async throws {
        let fixture = try Fixture()
        let outside = try TemporaryDirectory(prefix: "MacExplorerOutside")
        let reader = ScriptedArchiveReader([
            .file("../evil.txt", "evil"), .file("/etc/evil.txt", "evil"), .link("link", to: outside.url.path),
            .file("link/evil.txt", "evil"), .link("relative", to: "../../escape"), .file("safe/ok.txt", "ok"),
        ])
        let target = try fixture.directory.createFolder("Target")
        let archive = fixture.directory.url("Evil.zip")
        let outcome = try await fixture.job(archive, destination: .here(target), reader: reader).run(in: WriterTestContext())
        #expect(try files(in: outside.url).isEmpty)
        #expect(try files(in: target) == ["safe", "safe/ok.txt"])
        let skipped = outcome.failures.filter { $0.error.kind == .archiveError(.unsafePath) }.compactMap(\.error.itemName)
        #expect(Set(skipped) == ["../evil.txt", "/etc/evil.txt", "link", "link/evil.txt", "relative"])
        let message = LocalizationOverride.withLanguage("en") { ArchiveFailureText.message(for: outcome.failures[0]) }
        #expect(message == "“../evil.txt” was skipped because it points outside the destination folder.")
        let german = LocalizationOverride.withLanguage("de") { ArchiveFailureText.message(for: outcome.failures[0]) }
        #expect(german == "„../evil.txt“ wurde übersprungen, da es auf einen Ort außerhalb des Zielordners verweist.")
    }

    @Test func aZipBombAsksFirstAndDecliningExtractsNothing() async throws {
        let fixture = try Fixture()
        let reader = ScriptedArchiveReader([.file("bomb.bin", "small", declaredSize: 5_000_000, compressedSize: 1_000)])
        let archive = fixture.directory.url("Bomb.zip")
        let target = try fixture.directory.createFolder("Target")
        let declining = WriterTestContext(recovery: { _ in .skip })
        let declined = try await fixture.job(archive, destination: .here(target), reader: reader).run(in: declining)
        #expect(declining.failures.map(\.error.kind) == [.archiveError(.tooLarge)])
        #expect(try files(in: target).isEmpty)
        #expect(declined.createdItems.isEmpty)
        #expect(try await fixture.job(archive, destination: .here(target), reader: reader).expansionAssessment() != nil)
        let accepting = WriterTestContext(recovery: { _ in .retry })
        _ = try await fixture.job(archive, destination: .here(target), reader: reader).run(in: accepting)
        #expect(try files(in: target) == ["bomb.bin"])
        let confirmed = WriterTestContext(recovery: { _ in .cancel })
        let target2 = try fixture.directory.createFolder("Target2")
        _ = try await fixture.job(archive, destination: .here(target2), reader: reader, expansionConfirmed: true).run(in: confirmed)
        #expect(confirmed.failures.isEmpty)
        let question = LocalizationOverride.withLanguage("en") {
            fixture.job(archive, destination: .here(target), reader: reader)
                .expansionQuestion(ArchivePathSanitizer.assessExpansion(uncompressedTotal: 2_644_325_464_801, compressedTotal: 1, availableCapacity: nil),
                                   formatter: SizeFormatter(units: .binary, locale: Locale(identifier: "en_US")))
        }
        #expect(question == "“Bomb.zip” would expand to 2.40 TB. Extract anyway?")
    }

    @Test func freeSpaceBelowATenthOfTheDeclaredSizeAsks() async throws {
        let fixture = try Fixture()
        let reader = ScriptedArchiveReader([.file("big.bin", "x", declaredSize: 2_000_000, compressedSize: 1_000_000)])
        let job = fixture.job(fixture.directory.url("Big.zip"), destination: .here(fixture.directory.url), reader: reader, capacity: 100_000)
        #expect(try await job.expansionAssessment()?.exceedsFreeSpace == true)
        let roomy = fixture.job(fixture.directory.url("Big.zip"), destination: .here(fixture.directory.url), reader: reader, capacity: 1 << 30)
        #expect(try await roomy.expansionAssessment() == nil)
    }

    @Test func anEntryLargerThanDeclaredIsAborted() async throws {
        let fixture = try Fixture()
        let reader = ScriptedArchiveReader([.file("liar.bin", String(repeating: "x", count: 1_000), declaredSize: 10, compressedSize: 10)])
        let target = try fixture.directory.createFolder("Target")
        let context = WriterTestContext(recovery: { _ in .skip })
        _ = try await fixture.job(fixture.directory.url("Liar.zip"), destination: .here(target), reader: reader).run(in: context)
        #expect(context.failures.map(\.error.kind) == [.archiveError(.tooLarge)])
        #expect(try files(in: target).isEmpty)
    }

    @Test func extractedItemsCarryTheArchivesQuarantine() async throws {
        let fixture = try Fixture()
        let archive = try fixture.zip(["a.txt": "A", "sub/b.txt": "B"])
        let quarantine = Data("0081;66f1f2a0;Safari;F1A2B3C4-0000-0000-0000-000000000000".utf8)
        try WriterXattr.set("com.apple.quarantine", quarantine, on: archive)
        let target = try fixture.directory.createFolder("Target")
        _ = try await fixture.job(archive, destination: .here(target)).run(in: WriterTestContext())
        for relative in ["a.txt", "sub", "sub/b.txt"] {
            #expect(try WriterXattr.get("com.apple.quarantine", of: target.appending(path: relative)) == quarantine, "\(relative)")
        }
    }

    // MARK: macOS metadata (DEV-091)

    @Test func finderMetadataIsMergedBackAndNoMacOSXFolderIsCreated() async throws {
        let fixture = try Fixture()
        let source = try TemporaryDirectory(prefix: "MacExplorerZipSource")
        let file = try source.createFile("Folder/Tagged.txt", contents: "tagged")
        try (file as NSURL).setResourceValue(["Blue"], forKey: .tagNamesKey)
        try WriterXattr.set("com.example.extract-test", Data("kept".utf8), on: file)
        let archive = try Fixtures.writeZip(of: source.url("Folder"), to: fixture.directory.url("Folder.zip"), keepParent: true)
        let names = try ZipArchiveFile(url: archive).entries.map { $0.name() }
        #expect(names.contains { $0.hasPrefix("__MACOSX/") })
        let target = try fixture.directory.createFolder("Target")
        _ = try await fixture.job(archive, destination: .here(target)).run(in: WriterTestContext())
        #expect(try files(in: target) == ["Folder", "Folder/Tagged.txt"])
        let extracted = target.appending(path: "Folder/Tagged.txt")
        #expect(try extracted.resourceValues(forKeys: [.tagNamesKey]).tagNames == ["Blue"])
        #expect(try WriterXattr.get("com.example.extract-test", of: extracted) == Data("kept".utf8))
    }

    // MARK: Passwords (DEV-085)

    @Test func encryptedEntriesAskForThePasswordThroughTheRecoveryFlow() async throws {
        let fixture = try Fixture()
        let file = try fixture.directory.createFile("src/secret.txt", contents: "the secret")
        var options = ArchiveCreationOptions(format: .zip)
        options.password = ArchivePassword("right")
        let archive = try #require(try await CompressJob(items: [file], destinationFolder: fixture.directory.url, options: options)
            .run(in: WriterTestContext()).createdItems.first)
        let passwords = fixture.passwords
        let attempts = Mutex(0)
        let context = WriterTestContext(recovery: { failure in
            guard failure.error.kind == .archiveError(.wrongPassword) else { return .cancel }
            let attempt = attempts.withLock { value -> Int in
                value += 1
                return value
            }
            // First a wrong password, then the right one.
            passwords.offer(ArchivePassword(attempt == 1 ? "wrong" : "right"), for: archive, rememberForSession: false)
            return .retry
        })
        let target = try fixture.directory.createFolder("Target")
        let outcome = try await fixture.job(archive, destination: .here(target)).run(in: context)
        #expect(outcome.failures.isEmpty)
        #expect(try fixture.directory.contents(of: "Target/secret.txt") == "the secret")
        #expect(context.failures.count == 2)
        #expect(context.failures.first?.item == archive)
        #expect(!passwords.hasRememberedPassword(for: archive))
        let incorrect = LocalizationOverride.withLanguage("de") { ArchiveFailureText.incorrectPassword }
        #expect(incorrect == "Das Passwort ist falsch.")
        let prompt = LocalizationOverride.withLanguage("en") { ArchiveFailureText.passwordPrompt(entryName: "secret.txt") }
        #expect(prompt == "The file “secret.txt” is password protected. Enter the password below.")
    }

    @Test func aRememberedPasswordIsUsedWithoutAsking() async throws {
        let fixture = try Fixture()
        let reader = ScriptedArchiveReader([.file("a.txt", "A", password: "pw"), .file("b.txt", "B", password: "pw")])
        let archive = try fixture.directory.createFile("Locked.zip", contents: "placeholder")
        fixture.passwords.offer(ArchivePassword("pw"), for: archive, rememberForSession: true)
        let context = WriterTestContext(recovery: { _ in .cancel })
        let target = try fixture.directory.createFolder("Target")
        _ = try await fixture.job(archive, destination: .here(target), reader: reader).run(in: context)
        #expect(context.failures.isEmpty)
        #expect(try files(in: target) == ["a.txt", "b.txt"])
        #expect(fixture.passwords.hasRememberedPassword(for: archive))
        // Quick Look reads the remembered password without taking a pending one (DEV-085).
        fixture.passwords.offer(ArchivePassword("once"), for: archive, rememberForSession: false)
        #expect(fixture.passwords.rememberedPassword(for: archive) == ArchivePassword("pw"))
        #expect(fixture.passwords.password(for: archive) == ArchivePassword("once"), "the pending password is still there")
        fixture.passwords.clear()
        #expect(fixture.passwords.rememberedPassword(for: archive) == nil)
        #expect(!fixture.passwords.hasRememberedPassword(for: archive))
    }

    @Test func encryptedSevenZipArchivesAreUnsupported() async throws {
        let fixture = try Fixture()
        let reader = ScriptedArchiveReader([], format: .sevenZip, hasEncryptedNames: true)
        let archive = fixture.directory.url("Secret.7z")
        await #expect(throws: ExplorerError.self) {
            _ = try await fixture.job(archive, destination: .here(fixture.directory.url), reader: reader).run(in: WriterTestContext())
        }
        let error = ExplorerError(.archiveError(.encryptionUnsupported), url: archive)
        let message = LocalizationOverride.withLanguage("en") {
            ArchiveFailureText.message(for: OperationFailure(error: error, item: archive, isRetryable: false))
        }
        #expect(message == "The archive “Secret.7z” is encrypted with a method MacExplorer can’t open.")
    }

    // MARK: Errors (DEV-093)

    @Test func damagedArchivesAndEntriesNameArchiveAndEntry() async throws {
        let fixture = try Fixture()
        let corrupt = try fixture.directory.createFile("Broken.zip", data: Data([0x50, 0x4B, 0x03, 0x04, 0, 0, 0]))
        await #expect(throws: ExplorerError.self) {
            _ = try await fixture.job(corrupt, destination: .here(fixture.directory.url)).run(in: WriterTestContext())
        }
        do {
            _ = try await fixture.job(corrupt, destination: .here(fixture.directory.url)).run(in: WriterTestContext())
        } catch {
            let failure = OperationFailure(error: ExplorerError(error), item: corrupt, isRetryable: false)
            #expect(LocalizationOverride.withLanguage("en") { ArchiveFailureText.message(for: failure) } == "The compressed folder “Broken.zip” is invalid.")
            #expect(LocalizationOverride.withLanguage("de") { ArchiveFailureText.message(for: failure) } == "Der komprimierte Ordner „Broken.zip“ ist ungültig.")
        }
        let reader = ScriptedArchiveReader([
            .file("bad.txt", "damaged", failure: ExplorerError(.archiveError(.corrupt), itemName: "bad.txt")),
            .file("deflate64.bin", "x", failure: ExplorerError(.archiveError(.unsupportedFormat), itemName: "deflate64.bin")),
            .file("good.txt", "good"),
        ])
        let archive = fixture.directory.url("Mixed.zip")
        let target = try fixture.directory.createFolder("Target")
        let context = WriterTestContext(recovery: { _ in .skip })
        let outcome = try await fixture.job(archive, destination: .here(target), reader: reader).run(in: context)
        #expect(try files(in: target) == ["good.txt"])
        #expect(outcome.failures.count == 2)
        let english = LocalizationOverride.withLanguage("en") { outcome.failures.map(ArchiveFailureText.message(for:)) }
        #expect(english == ["The compressed folder “Mixed.zip” is invalid or damaged. Item: “bad.txt”",
                            "“deflate64.bin” uses a compression method that isn’t supported. Archive: “Mixed.zip”"])
        let german = LocalizationOverride.withLanguage("de") { outcome.failures.map(ArchiveFailureText.message(for:)) }
        #expect(german == ["Der komprimierte Ordner „Mixed.zip“ ist ungültig oder beschädigt. Objekt: „bad.txt“",
                           "„deflate64.bin“ verwendet eine nicht unterstützte Komprimierungsmethode. Archiv: „Mixed.zip“"])
    }

    @Test func diskFullMessagesNameTheVolume() {
        let error = ExplorerError(.diskFull, url: URL(fileURLWithPath: "/"), posixCode: ENOSPC)
        let message = LocalizationOverride.withLanguage("en") { ArchiveFailureText.message(for: error, archiveName: "A.zip", entryName: nil) }
        #expect(message.hasPrefix("There isn’t enough space on “"))
        let written = LocalizationOverride.withLanguage("en") {
            ArchiveFailureText.message(for: ExplorerError(.writeFailed), archiveName: "A.zip", entryName: nil)
        }
        #expect(written == "The destination file couldn’t be created.")
    }

    /// A real full destination: an 8 MB disk image receives a 12 MB entry (DEV-093).
    @Test func aFullDiskImageNamesTheVolumeAndKeepsNoPartialFile() async throws {
        let fixture = try Fixture()
        guard let image = DiskImageFixture.attachFAT(in: fixture.directory.url(""), name: "SMALLDISK", megabytes: 8) else { return }
        defer { image.detach() }
        // Hexadecimal text of random bytes: compressible about 2:1, far from the zip-bomb ratio.
        var generator = SystemRandomNumberGenerator()
        let hex = Array("0123456789abcdef")
        let text = String((0..<12_000_000).map { _ in hex[Int(generator.next() & 15)] })
        let archive = try fixture.zip(["big.txt": text, "small.txt": "fits"], name: "Big.zip")
        let context = WriterTestContext(recovery: { _ in .skip })
        let outcome = try await fixture.job(archive, destination: .here(image.mountPoint)).run(in: context)
        let failure = try #require(outcome.failures.first { $0.error.kind == .diskFull })
        #expect(LocalizationOverride.withLanguage("en") { ArchiveFailureText.message(for: failure) }
            == "There isn’t enough space on “SMALLDISK”. Item: “big.txt”")
        #expect(LocalizationOverride.withLanguage("de") { ArchiveFailureText.message(for: failure) }
            == "Auf „SMALLDISK“ ist nicht genügend Speicherplatz. Objekt: „big.txt“")
        let left = try FileManager.default.contentsOfDirectory(atPath: image.mountPoint.path).filter { !$0.hasPrefix(".") || WriterTemporaryNames.isTemporaryName($0) }
        #expect(!left.contains("big.txt"))
        #expect(left.allSatisfy { !WriterTemporaryNames.isTemporaryName($0) })
    }

    @Test func cancellingRemovesPartiallyWrittenFiles() async throws {
        let fixture = try Fixture()
        var tree: [String: String] = [:]
        for index in 0..<30 { tree["f\(index).txt"] = String(repeating: "\(index)", count: 100_000) }
        let archive = try fixture.zip(tree)
        let target = try fixture.directory.createFolder("Target")
        let context = WriterTestContext(cancelAfterCheckpoints: 25)
        let outcome = try await fixture.job(archive, destination: .here(target), reader: ZipTestArchiveReader(chunkSize: 8_192)).run(in: context)
        #expect(outcome.wasCancelled)
        #expect(context.reports.last?.phase == .cancelled)
        let left = try files(in: target)
        #expect(!left.contains { $0.hasPrefix(".mx-") })
        for name in left {
            // Every file that exists is complete.
            #expect(try fixture.directory.contents(of: "Target/\(name)").count == 100_000 * (name.count - 5))
        }
    }

    // MARK: Other formats (staged)

    @Test func tarArchivesAreExtractedThroughStagingWithConflicts() async throws {
        let fixture = try Fixture()
        let source = try TemporaryDirectory(prefix: "MacExplorerTarSource")
        try source.createFile("t/a.txt", contents: "A")
        try source.createFile("t/b.txt", contents: "B")
        let archive = fixture.directory.url("Bundle.tar.gz")
        try Fixtures.run("/usr/bin/tar", ["-czf", archive.path, "-C", source.url.path, "t"])
        let target = try fixture.directory.createFolder("Target")
        try fixture.directory.createFile("Target/t/a.txt", contents: "old")
        let context = WriterTestContext(conflicts: { $0.kind == .folderOntoFolder ? .merge : .keepBoth })
        let outcome = try await fixture.job(archive, destination: .here(target)).run(in: context)
        #expect(try files(in: target) == ["t", "t/a (2).txt", "t/a.txt", "t/b.txt"])
        #expect(try fixture.directory.contents(of: "Target/t/a (2).txt") == "A")
        #expect(Set(outcome.createdItems.map(\.lastPathComponent)) == ["a (2).txt", "b.txt"])
        #expect(!(try files(in: target)).contains { $0.contains(".mx-") })
    }
}
