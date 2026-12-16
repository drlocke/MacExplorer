import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Name conflicts, folder merges, type mismatches, packages, source collisions and copy names
/// (OPS-005, OPS-013, OPS-059 … OPS-064, OPS-119, NAV-G025).
@Suite(.timeLimit(.minutes(3)))
struct ConflictResolverTests {
    // MARK: Batching (OPS-059)

    @Test func fileConflictsAreAskedInOneBatchWithRemainingCounts() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        for name in ["a", "b", "c"] {
            try harness.file("S/\(name).txt", "new \(name)")
            try harness.file("D/\(name).txt", "old")
        }
        try harness.file("S/d.txt", "d")
        harness.interaction.onConflicts { conflicts in
            ConflictAnswer(resolutions: conflicts.map { $0.sourceName == "b.txt" ? .skip : .replace })
        }
        let outcome = try await harness.copy(["S/a.txt", "S/b.txt", "S/c.txt", "S/d.txt"], to: "D")
        let batches = harness.interaction.askedConflicts
        #expect(batches.count == 1, "one sheet per job")
        #expect(batches.first?.map(\.sourceName) == ["a.txt", "b.txt", "c.txt"])
        #expect(batches.first?.map(\.remainingConflictsOfSameKind) == [2, 1, 0])
        let first = try #require(batches.first?.first)
        #expect(first.sourceSize == 5 && first.destinationSize == 3)
        #expect(first.sourceDateModified != nil && first.destinationDateModified != nil)
        #expect(first.destination == harness.url("D/a.txt"))
        #expect(harness.contents("D/a.txt") == "new a")
        #expect(harness.contents("D/b.txt") == "old")
        #expect(harness.contents("D/c.txt") == "new c")
        #expect(harness.contents("D/d.txt") == "d")
        #expect(outcome.skippedItems == [harness.url("S/b.txt")])
        #expect(harness.names("Trash").sorted() == ["a.txt", "c.txt"], "replaced originals go to the Trash (OPS-G007)")
    }

    @Test func keepBothGivesTheIncomingItemANumber() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("S/photo.jpg", "new")
        try harness.file("D/photo.jpg", "old")
        try harness.file("D/photo (2).jpg", "older copy")
        harness.interaction.resolveAll(.keepBoth)
        let outcome = try await harness.copy(["S/photo.jpg"], to: "D")
        #expect(harness.contents("D/photo.jpg") == "old")
        #expect(harness.contents("D/photo (3).jpg") == "new", "the lowest free n ≥ 2")
        #expect(outcome.createdItems == [harness.url("D/photo (3).jpg")])
    }

    @Test func keepBothInFinderStyle() async throws {
        let harness = try EngineHarness(adjust: withoutClones, settings: settings { $0.files.copyNaming = .finder })
        try harness.file("S/photo.jpg", "new")
        try harness.file("D/photo.jpg", "old")
        harness.interaction.resolveAll(.keepBoth)
        _ = try await harness.copy(["S/photo.jpg"], to: "D")
        #expect(harness.contents("D/photo 2.jpg") == "new")
    }

    @Test func aKeptBothMoveMovesUnderTheNewName() async throws {
        let harness = try EngineHarness()
        try harness.file("S/a.txt", "incoming")
        try harness.file("D/a.txt", "existing")
        harness.interaction.resolveAll(.keepBoth)
        let outcome = try await harness.move(["S/a.txt"], to: "D")
        #expect(!harness.exists("S/a.txt"))
        #expect(harness.contents("D/a (2).txt") == "incoming")
        #expect(harness.contents("D/a.txt") == "existing")
        #expect(outcome.affectedItems == [harness.url("D/a (2).txt")])
    }

    @Test func cancellingTheConflictSheetStopsTheJob() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("S/a.txt", "new")
        try harness.file("S/b.txt", "b")
        try harness.file("D/a.txt", "old")
        harness.interaction.onConflicts { ConflictAnswer(resolutions: $0.map { _ in .cancel }) }
        let outcome = try await harness.copy(["S/a.txt", "S/b.txt"], to: "D")
        #expect(outcome.wasCancelled)
        #expect(harness.names("D") == ["a.txt"])
        #expect(harness.contents("D/a.txt") == "old")
    }

    @Test func skipIdenticalFilesSkipsWithoutReplacing() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        let date = Date(timeIntervalSince1970: 1_600_000_000)
        try harness.file("S/same.txt", "12345", modified: date)
        try harness.file("D/same.txt", "abcde", modified: date.addingTimeInterval(0.4))
        try harness.file("S/other.txt", "new")
        try harness.file("D/other.txt", "older content")
        harness.interaction.onConflicts { conflicts in
            #expect(conflicts.first { $0.sourceName == "same.txt" }?.hasSameDateAndSize == true)
            return ConflictAnswer(resolutions: conflicts.map { $0.hasSameDateAndSize ? .skip : .replace }, skipsIdenticalFiles: true)
        }
        _ = try await harness.copy(["S/same.txt", "S/other.txt"], to: "D")
        #expect(harness.contents("D/same.txt") == "abcde")
        #expect(harness.contents("D/other.txt") == "new")
    }

    // MARK: Folder merge (OPS-062)

    @Test func foldersMergeRecursivelyAndNeverLoseExistingFiles() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("S/P/a.txt", "a")
        try harness.file("S/P/Sub/x.txt", "new x")
        try harness.file("S/P/Sub/y.txt", "y")
        try harness.file("D/P/c.txt", "c")
        try harness.file("D/P/Sub/x.txt", "old x")
        try harness.file("D/P/Sub/z.txt", "z")
        harness.interaction.resolveAll(.skip)
        let outcome = try await harness.copy(["S/P"], to: "D")
        #expect(harness.listing("D/P") == ["Sub/", "Sub/x.txt", "Sub/y.txt", "Sub/z.txt", "a.txt", "c.txt"])
        #expect(harness.contents("D/P/Sub/x.txt") == "old x")
        #expect(harness.interaction.askedConflicts.flatMap { $0 }.map(\.kind) == [.fileOntoFile], "the merges were silent")
        #expect(outcome.skippedItems == [harness.url("S/P/Sub/x.txt")])
        // Undo trashes only what the copy created.
        let undo = try #require(outcome.undo)
        let trashed = undo.inverseSteps.compactMap { step -> String? in
            if case .moveToTrash(let state, _) = step { return state.path }
            return nil
        }
        #expect(Set(trashed) == [harness.url("D/P/a.txt").path, harness.url("D/P/Sub/y.txt").path])
    }

    @Test func confirmFolderReplaceIsAskedWhenMergesAreNotHidden() async throws {
        let harness = try EngineHarness(adjust: withoutClones, settings: settings { $0.view.hideFolderMergeConflicts = false })
        try harness.file("S/P/a.txt", "a")
        try harness.file("S/Q/b.txt", "b")
        try harness.file("D/P/old.txt", "o")
        try harness.file("D/Q/old.txt", "o")
        harness.interaction.onConflicts { conflicts in
            ConflictAnswer(resolutions: conflicts.map { $0.sourceName == "P" ? .merge : .skip })
        }
        _ = try await harness.copy(["S/P", "S/Q"], to: "D")
        let asked = harness.interaction.askedConflicts.flatMap { $0 }
        #expect(asked.map(\.kind) == [.folderOntoFolder, .folderOntoFolder])
        #expect(harness.names("D/P") == ["a.txt", "old.txt"])
        #expect(harness.names("D/Q") == ["old.txt"], "a skipped folder is not merged")
    }

    @Test func movingMergesFoldersAndRemovesTheEmptiedSource() async throws {
        let harness = try EngineHarness()
        try harness.file("S/P/a.txt", "a")
        try harness.file("S/P/.hidden", "h")
        try harness.file("D/P/b.txt", "b")
        let outcome = try await harness.move(["S/P"], to: "D")
        #expect(!harness.exists("S/P"), "the emptied source folder goes, hidden files moved too (OPS-117)")
        #expect(harness.names("D/P") == [".hidden", "a.txt", "b.txt"])
        #expect(outcome.affectedItems == [harness.url("D/P")])
        let undo = try #require(outcome.undo)
        #expect(undo.items.count == 2, "each merged item moves back on its own")
    }

    @Test func aMergedMoveWithASkippedFileKeepsTheSourceFolder() async throws {
        let harness = try EngineHarness()
        try harness.file("S/P/a.txt", "a")
        try harness.file("S/P/b.txt", "new b")
        try harness.file("D/P/b.txt", "old b")
        harness.interaction.resolveAll(.skip)
        _ = try await harness.move(["S/P"], to: "D")
        #expect(harness.names("S/P") == ["b.txt"], "skipped items keep their folder (OPS-053)")
        #expect(harness.names("D/P") == ["a.txt", "b.txt"])
        #expect(harness.contents("D/P/b.txt") == "old b")
    }

    // MARK: Packages and type mismatches (OPS-063, OPS-119)

    @Test func packagesAreFilesInConflictsAndNeverMerged() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("S/Doc.rtfd/TXT.rtf", "new")
        try harness.file("D/Doc.rtfd/TXT.rtf", "old")
        try harness.file("D/Doc.rtfd/extra.png", "keep?")
        harness.interaction.onConflicts { conflicts in
            #expect(conflicts.map(\.kind) == [.fileOntoFile])
            #expect(conflicts.first?.sourceSize == 3)
            return ConflictAnswer(resolutions: conflicts.map { _ in .replace })
        }
        let outcome = try await harness.copy(["S/Doc.rtfd"], to: "D")
        #expect(harness.names("D/Doc.rtfd") == ["TXT.rtf"], "the package was replaced as a whole")
        #expect(harness.contents("D/Doc.rtfd/TXT.rtf") == "new")
        #expect(harness.names("Trash") == ["Doc.rtfd"])
        #expect(harness.names("Trash/Doc.rtfd").sorted() == ["TXT.rtf", "extra.png"])
        #expect(outcome.createdItems.map(\.path) == [harness.url("D/Doc.rtfd").path])
    }

    @Test func aPackageCountsAsOneItemWithItsRecursiveSize() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        for index in 0..<50 { try harness.file("S/Tool.app/Contents/Resources/r\(index).dat", "12345") }
        try harness.file("S/Tool.app/Contents/Info.plist", "0123456789")
        try harness.folder("D")
        let recorder = UpdateRecorder(harness.engine.updates())
        let id = await harness.submit(harness.copyJob(["S/Tool.app"], to: "D"))
        _ = try await harness.outcome(of: id)
        try await eventually(timeout: .seconds(30)) { recorder.all.contains { if case .finished = $0 { return true }; return false } }
        let final = try #require(recorder.progress(of: id).last { $0.totalItems != nil })
        #expect(final.totalItems == 1)
        #expect(final.totalBytes == Int64(50 * 5 + 10))
        #expect(harness.listing("D/Tool.app").count == harness.listing("S/Tool.app").count)
        #expect(CrashSafetyTests.leftovers(harness, "D").isEmpty)
        #expect(harness.flags("D/Tool.app") & UInt32(UF_HIDDEN) == 0)
    }

    @Test func fileOntoFolderOffersSkipKeepBothCancel() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("S/X", "a file")
        try harness.file("D/X/inside.txt", "i")
        harness.interaction.onConflicts { conflicts in
            #expect(conflicts.map(\.kind) == [.typeMismatch])
            #expect(ConflictResolution.choices(for: .typeMismatch) == [.skip, .keepBoth, .cancel])
            return ConflictAnswer(resolutions: conflicts.map { _ in .keepBoth })
        }
        _ = try await harness.copy(["S/X"], to: "D")
        #expect(harness.contents("D/X (2)") == "a file")
        #expect(harness.names("D/X") == ["inside.txt"])
    }

    @Test func conflictsNameTheFolderSideAndCarryBothCreationDates() async throws {
        // OPS-062 shows "Created:" for both folders; OPS-063 must know which side is the folder.
        let harness = try EngineHarness(adjust: withoutClones)
        let created = Date(timeIntervalSince1970: 1_700_000_000)
        try harness.file("S/X", "a file")
        try harness.file("D/X/inside.txt", "i")
        try harness.file("S/Y/new.txt", "n")
        try harness.file("D/Y", "a file in the way")
        try harness.file("S/a.txt", "new")
        try harness.file("D/a.txt", "old")
        try harness.directory.setDates("D/a.txt", modified: created, created: created)
        harness.interaction.onConflicts { ConflictAnswer(resolutions: $0.map { _ in .skip }) }
        _ = try await harness.copy(["S/X", "S/Y", "S/a.txt"], to: "D")
        let conflicts = Dictionary(uniqueKeysWithValues: harness.interaction.askedConflicts.flatMap { $0 }.map { ($0.sourceName, $0) })
        let fileOntoFolder = try #require(conflicts["X"])
        #expect(fileOntoFolder.kind == .typeMismatch)
        #expect(!fileOntoFolder.sourceIsFolder && fileOntoFolder.destinationIsFolder)
        let folderOntoFile = try #require(conflicts["Y"])
        #expect(folderOntoFile.kind == .typeMismatch)
        #expect(folderOntoFile.sourceIsFolder && !folderOntoFile.destinationIsFolder)
        let files = try #require(conflicts["a.txt"])
        #expect(!files.sourceIsFolder && !files.destinationIsFolder)
        #expect(files.sourceDateCreated != nil)
        #expect(files.destinationDateCreated == created)
    }

    @Test func conflictSidesDefaultFromTheKind() {
        let url = URL(fileURLWithPath: "/tmp/x")
        let files = FileConflict(kind: .fileOntoFile, source: url, destination: url, sourceName: "x")
        #expect(!files.sourceIsFolder && !files.destinationIsFolder)
        let folders = FileConflict(kind: .folderOntoFolder, source: url, destination: url, sourceName: "x")
        #expect(folders.sourceIsFolder && folders.destinationIsFolder)
        // Without explicit sides a type mismatch falls back to the sizes (folders have none).
        let fileOntoFolder = FileConflict(kind: .typeMismatch, source: url, destination: url, sourceName: "x", sourceSize: 3, destinationSize: nil)
        #expect(!fileOntoFolder.sourceIsFolder && fileOntoFolder.destinationIsFolder)
        let folderOntoFile = FileConflict(kind: .typeMismatch, source: url, destination: url, sourceName: "x", sourceSize: nil, destinationSize: 3)
        #expect(folderOntoFile.sourceIsFolder && !folderOntoFile.destinationIsFolder)
        let explicit = FileConflict(kind: .typeMismatch, source: url, destination: url, sourceName: "x", destinationIsFolder: false)
        #expect(explicit.sourceIsFolder && !explicit.destinationIsFolder)
    }

    @Test func aFileReplacingAFolderTrashesTheFolder() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("S/X", "a file")
        try harness.file("D/X/inside.txt", "i")
        harness.interaction.onConflicts { ConflictAnswer(resolutions: $0.map { _ in .replace }) }
        _ = try await harness.copy(["S/X"], to: "D")
        #expect(harness.contents("D/X") == "a file")
        #expect(harness.names("Trash/X") == ["inside.txt"])
    }

    @Test func renameCollisionMessages() {
        let folder = texts { RenameCollision.typeMismatchMessage(renamingFolder: true) }
        #expect(folder.en == "There is already a file with the same name as the folder name you specified. Specify a different name.")
        #expect(folder.de == "Es ist bereits eine Datei mit dem Namen vorhanden, den du für den Ordner angegeben hast. Gib einen anderen Namen ein.")
        let file = texts { RenameCollision.typeMismatchMessage(renamingFolder: false) }
        #expect(file.en == "There is already a folder with the same name as the file name you specified.")
        #expect(file.de == "Es ist bereits ein Ordner mit dem Namen vorhanden, den du für die Datei angegeben hast.")
    }

    // MARK: Same folder and nesting (OPS-005, OPS-064)

    @Test func copiesIntoTheOwnFolderGetCopyNames() async throws {
        let harness = try EngineHarness()
        try harness.file("A/Report.docx", "r")
        try harness.file("A/Photos/p.jpg", "p")
        for _ in 0..<3 {
            let outcome = try await LocalizationOverride.withLanguage("en") { try await harness.copy(["A/Report.docx"], to: "A") }
            #expect(outcome.createdItems.count == 1)
        }
        _ = try await LocalizationOverride.withLanguage("en") { try await harness.copy(["A/Photos"], to: "A") }
        #expect(harness.names("A") == ["Photos", "Photos - Copy", "Report - Copy (2).docx", "Report - Copy (3).docx", "Report - Copy.docx", "Report.docx"])
        #expect(harness.interaction.askedConflicts.isEmpty)
        #expect(harness.contents("A/Photos - Copy/p.jpg") == "p")
    }

    @Test func copyNamesFollowTheLanguageAndTheStyle() async throws {
        let german = try EngineHarness()
        try german.file("A/Report.docx", "r")
        for _ in 0..<2 { _ = try await LocalizationOverride.withLanguage("de") { try await german.copy(["A/Report.docx"], to: "A") } }
        #expect(german.names("A") == ["Report - Kopie (2).docx", "Report - Kopie.docx", "Report.docx"])
        let finder = try EngineHarness(settings: settings { $0.files.copyNaming = .finder })
        try finder.file("A/Report.docx", "r")
        for _ in 0..<2 { _ = try await LocalizationOverride.withLanguage("en") { try await finder.copy(["A/Report.docx"], to: "A") } }
        #expect(finder.names("A") == ["Report copy 2.docx", "Report copy.docx", "Report.docx"])
        let finderGerman = try EngineHarness(settings: settings { $0.files.copyNaming = .finder })
        try finderGerman.file("A/Report.docx", "r")
        _ = try await LocalizationOverride.withLanguage("de") { try await finderGerman.copy(["A/Report.docx"], to: "A") }
        #expect(finderGerman.names("A") == ["Report Kopie.docx", "Report.docx"])
    }

    @Test func duplicateCopiesIntoTheOwnFolderAsOneUndoStep() async throws {
        let harness = try EngineHarness()
        try harness.file("A/a.txt", "a")
        try harness.file("A/b.txt", "b")
        let outcome = try await LocalizationOverride.withLanguage("en") {
            try await harness.run(TransferJob.duplicate([harness.url("A/a.txt"), harness.url("A/b.txt")], services: harness.services))
        }
        #expect(harness.names("A") == ["a - Copy.txt", "a.txt", "b - Copy.txt", "b.txt"])
        let undo = try #require(outcome.undo)
        #expect(undo.kind == .duplicate)
        #expect(undo.items.count == 2)
        #expect(outcome.createdItems.map(\.lastPathComponent) == ["a - Copy.txt", "b - Copy.txt"])
    }

    @Test(.enabled(if: DiskImage.isSupported)) func aCopyIntoTheOwnFolderIsAClone() async throws {
        let image = try await DiskImage.make(.apfs, sizeMB: 64)
        let harness = try EngineHarness()
        let big = image.url("big.bin")
        try Data(repeating: 7, count: 20 << 20).write(to: big)
        let before = try #require(try image.mountPoint.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity)
        _ = try await harness.run(TransferJob(mode: .copy, sources: [big], destination: image.mountPoint, services: harness.services))
        var fresh = image.mountPoint
        fresh.removeAllCachedResourceValues()
        let after = try #require(try fresh.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity)
        #expect(before - after < 2 << 20, "a clone takes no space")
        let names = try FileManager.default.contentsOfDirectory(atPath: image.mountPoint.path).filter { !$0.hasPrefix(".") }.sorted()
        #expect(names.count == 2)
    }

    @Test func copyingAFileOntoItselfThroughALinkIsRefused() async throws {
        let harness = try EngineHarness()
        try harness.file("A/a.txt", "a")
        try harness.directory.createSymlink("Link", to: harness.url("A").path)
        harness.interaction.onError { _ in ErrorRecoveryDecision(.skip) }
        let outcome = try await harness.run(TransferJob(mode: .copy, items: [TransferItem(source: harness.url("Link/a.txt"), destinationFolder: harness.url("A"), destinationName: "a.txt")],
                                                        services: harness.services))
        let failure = try #require(harness.interaction.askedFailures.first)
        #expect(failure.context?.special == .sameSourceAndDestination)
        let presentation = LocalizationOverride.withLanguage("en") { FailurePresentation(failure) }
        #expect(presentation.message == "The source and destination file names are the same.")
        #expect(presentation.buttons == [.skip, .cancel])
        #expect(outcome.createdItems.isEmpty)
        #expect(harness.contents("A/a.txt") == "a")
    }

    @Test func copyingAFolderIntoItsSubfolderIsRefusedWithTheText() async throws {
        let harness = try EngineHarness()
        try harness.file("A/B/x.txt")
        let outcome = try await harness.copy(["A"], to: "A/B")
        let failure = try #require(harness.interaction.askedFailures.first)
        let presentation = texts { FailurePresentation(failure) }
        #expect(presentation.en.message == "The destination folder is a subfolder of the source folder.")
        #expect(presentation.de.message == "Der Zielordner ist ein Unterordner des Quellordners.")
        #expect(presentation.en.buttons == [.skip, .cancel])
        #expect(harness.names("A/B") == ["x.txt"], "nothing is written")
        #expect(outcome.skippedItems == [harness.url("A")])
    }

    @Test func movingAFolderIntoItselfIsRefused() async throws {
        let harness = try EngineHarness()
        try harness.file("A/B/x.txt")
        harness.interaction.onError { _ in ErrorRecoveryDecision(.cancel) }
        let outcome = try await harness.move(["A"], to: "A/B")
        #expect(outcome.wasCancelled)
        #expect(harness.exists("A/B/x.txt"))
    }

    // MARK: Collisions between sources (OPS-013) and case rules (DEV-013)

    @Test func sourcesFromDifferentFoldersCollideWithEachOther() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("X/a.txt", "from X")
        try harness.file("Y/a.txt", "from Y")
        try harness.folder("Z")
        harness.interaction.onConflicts { conflicts in
            #expect(conflicts.count == 1)
            #expect(conflicts.first?.isSourceCollision == true)
            return ConflictAnswer(resolutions: conflicts.map { _ in .keepBoth })
        }
        _ = try await harness.copy(["X/a.txt", "Y/a.txt"], to: "Z")
        #expect(harness.names("Z") == ["a (2).txt", "a.txt"])
        #expect(harness.contents("Z/a.txt") == "from X")
        #expect(harness.contents("Z/a (2).txt") == "from Y")
    }

    @Test func aSourceCollisionReplacedMeansTheLaterSourceWins() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("X/a.txt", "from X")
        try harness.file("Y/a.txt", "from Y")
        try harness.folder("Z")
        harness.interaction.resolveAll(.replace)
        let outcome = try await harness.copy(["X/a.txt", "Y/a.txt"], to: "Z")
        #expect(harness.names("Z") == ["a.txt"])
        #expect(harness.contents("Z/a.txt") == "from Y")
        #expect(outcome.skippedItems == [harness.url("X/a.txt")])
    }

    @Test func aCutFromSearchResultsMovesItemsOutOfManyFolders() async throws {
        let harness = try EngineHarness()
        try harness.file("One/a.txt", "a")
        try harness.file("Two/b.txt", "b")
        try harness.file("Three/c.txt", "c")
        try harness.folder("Target")
        _ = try await harness.move(["One/a.txt", "Two/b.txt", "Three/c.txt"], to: "Target")
        #expect(harness.names("Target") == ["a.txt", "b.txt", "c.txt"])
        #expect(harness.names("One").isEmpty && harness.names("Two").isEmpty && harness.names("Three").isEmpty)
    }

    @Test(.enabled(if: DiskImage.isSupported)) func caseOnlyDifferentNamesCollideOnlyOnCaseInsensitiveVolumes() async throws {
        let sensitive = try await DiskImage.make(.caseSensitiveAPFS)
        try sensitive.file("S/a.txt", "lower")
        try sensitive.file("S/A.txt", "upper")
        let harness = try EngineHarness()
        let sources = [sensitive.url("S/a.txt"), sensitive.url("S/A.txt")]
        // Onto the case-sensitive volume both names fit.
        try FileManager.default.createDirectory(at: sensitive.url("T"), withIntermediateDirectories: true)
        _ = try await harness.run(TransferJob(mode: .copy, sources: sources, destination: sensitive.url("T"), services: harness.services))
        #expect(try FileManager.default.contentsOfDirectory(atPath: sensitive.url("T").path).sorted() == ["A.txt", "a.txt"])
        #expect(harness.interaction.askedConflicts.isEmpty)
        // Onto the case-insensitive temp volume they collide before any byte is written.
        try harness.folder("D")
        harness.interaction.resolveAll(.keepBoth)
        _ = try await harness.run(TransferJob(mode: .copy, sources: sources, destination: harness.url("D"), services: harness.services))
        #expect(harness.interaction.askedConflicts.first?.first?.isSourceCollision == true)
        #expect(harness.names("D").count == 2)
    }

    // MARK: Drop boxes (NAV-G025)

    @Test func copiesIntoADropBoxProbeNamesAndAreNotSelected() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("S/a.txt", "new")
        try harness.file("Box/a.txt", "old")
        try harness.directory.setPermissions("Box", 0o333)
        defer { try? harness.directory.setPermissions("Box", 0o755) }
        harness.interaction.resolveAll(.keepBoth)
        let outcome = try await harness.copy(["S/a.txt"], to: "Box")
        #expect(outcome.suppressesSelection)
        let note = try #require(outcome.notes.first { if case .putIntoDropBox = $0 { return true }; return false })
        let text = texts { note.text }
        #expect(text.en == "Put 1 item into “Box”.")
        #expect(text.de == "1 Objekt in „Box“ abgelegt.")
        try harness.directory.setPermissions("Box", 0o755)
        #expect(harness.names("Box") == ["a (2).txt", "a.txt"])
        #expect(harness.hooks.events(of: .readMetadata).allSatisfy { !$0.path.hasSuffix("/Box") }, "no listing of the destination")
    }
}
