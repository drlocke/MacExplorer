import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Discovery and pre-flight checks (OPS-046, OPS-069 … OPS-072, DEV-013, DEV-055, OPS-054
/// AppleDouble,
/// OPS-073) and errors while writing. Busy items and cloud items have their own suites.
@Suite(.timeLimit(.minutes(3)))
struct PreflightTests {
    // MARK: Free space and file size (OPS-046, OPS-069)

    @Test func notEnoughSpaceIsReportedBeforeAnyByteIsWritten() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.bigFile("A/big.bin", size: 300_000)
        try harness.folder("B")
        harness.hooks.setAvailableSpace(1_000, forFolder: harness.url("B"))
        let tries = Counter()
        let hooks = harness.hooks
        let folder = harness.url("B")
        harness.interaction.onError { failure in
            tries.increment()
            if tries.value == 1 {
                #expect(failure.error.kind == .diskFull)
                hooks.setAvailableSpace(nil, forFolder: folder)
                return ErrorRecoveryDecision(.retry)
            }
            return ErrorRecoveryDecision(.cancel)
        }
        harness.hooks.clearEvents()
        _ = try await harness.copy(["A/big.bin"], to: "B")
        let failure = try #require(harness.interaction.askedFailures.first)
        #expect(failure.context?.requiredBytes ?? 0 >= 300_000)
        let presentation = texts { FailurePresentation(failure, sizeFormatter: SizeFormatter(locale: Locale(identifier: "en_US"))) }
        #expect(presentation.en.message.hasPrefix("There is not enough space on “"))
        #expect(presentation.en.message.contains("is needed to copy these items. Delete or move files so you have enough space."))
        #expect(presentation.de.message.contains("Zum Kopieren dieser Objekte werden"))
        #expect(presentation.en.buttons == [.tryAgain, .cancel, .openStorageSettings])
        #expect(harness.contents("B/big.bin")?.count == 300_000, "Try Again after freeing space continues")
    }

    @Test func cancellingTheSpaceSheetWritesNothing() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.bigFile("A/big.bin", size: 300_000)
        try harness.folder("B")
        harness.hooks.setAvailableSpace(1_000, forFolder: harness.url("B"))
        harness.interaction.onError { _ in ErrorRecoveryDecision(.cancel) }
        let outcome = try await harness.copy(["A/big.bin"], to: "B")
        #expect(outcome.wasCancelled)
        #expect(harness.names("B").isEmpty)
        #expect(harness.hooks.events(of: .create).allSatisfy { !TemporaryNames.isTemporaryName($0.path) }, "not even a temp")
    }

    @Test func sameVolumeClonesAndMovesSkipTheSpaceCheck() async throws {
        let harness = try EngineHarness()
        try harness.bigFile("A/big.bin", size: 300_000)
        try harness.folder("B")
        harness.hooks.setAvailableSpace(1_000, forFolder: harness.url("B"))
        _ = try await harness.copy(["A/big.bin"], to: "B")
        try harness.folder("C")
        harness.hooks.setAvailableSpace(1_000, forFolder: harness.url("C"))
        _ = try await harness.move(["A/big.bin"], to: "C")
        #expect(harness.interaction.askedFailures.isEmpty)
        #expect(harness.exists("B/big.bin") && harness.exists("C/big.bin"))
    }

    @Test func runningOutOfSpaceWhileCopyingAsksToTryAgain() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.bigFile("A/big.bin", size: 100_000)
        try harness.folder("B")
        harness.hooks.inject(ENOSPC, into: .write)
        harness.interaction.onError { _ in ErrorRecoveryDecision(.retry) }
        _ = try await harness.copy(["A/big.bin"], to: "B")
        let failure = try #require(harness.interaction.askedFailures.first)
        #expect(failure.error.kind == .diskFull)
        #expect(failure.context?.requiredBytes == 100_000)
        #expect(harness.contents("B/big.bin")?.count == 100_000)
        #expect(CrashSafetyTests.leftovers(harness, "B").isEmpty)
    }

    @Test func aFileTooLargeForTheFileSystemIsSkipped() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.bigFile("A/big.bin", size: 1_000)
        try harness.file("A/small.txt", "s")
        try harness.folder("B")
        harness.hooks.inject(EFBIG, into: .write, matching: nil)
        let outcome = try await harness.copy(["A/big.bin", "A/small.txt"], to: "B")
        let failure = try #require(harness.interaction.askedFailures.first)
        #expect(failure.error.kind == .fileTooLarge)
        let presentation = texts { FailurePresentation(failure) }
        #expect(presentation.en.title == "File Too Large" && presentation.de.title == "Datei zu groß")
        #expect(presentation.en.message == "The file “big.bin” is too large for the destination file system.")
        #expect(presentation.en.buttons == [.skip, .cancel])
        #expect(harness.names("B") == ["small.txt"])
        #expect(outcome.skippedItems.map(\.lastPathComponent) == ["big.bin"])
    }

    @Test(.enabled(if: DiskImage.isSupported)) func aFileOver4GBIsReportedBeforeCopyingToFAT32() async throws {
        let image = try await DiskImage.make(.fat32)
        let harness = try EngineHarness()
        try harness.folder("A")
        let sparse = harness.url("A/huge.bin")
        let fd = open(sparse.path, O_CREAT | O_WRONLY | O_CLOEXEC, 0o644)
        #expect(ftruncate(fd, 5 << 30) == 0)
        close(fd)
        try harness.file("A/fine.txt", "f")
        harness.interaction.answer(["constraintViolations": .skip])
        _ = try await harness.run(TransferJob(mode: .copy, sources: [sparse, harness.url("A/fine.txt")], destination: image.mountPoint, services: harness.services))
        let question = try #require(harness.interaction.askedQuestions.first)
        guard case .constraintViolations(let issues, _) = question.kind else {
            Issue.record("expected the constraint list, got \(question.kind)")
            return
        }
        #expect(issues.count == 1)
        let message = texts { question.message }
        #expect(message.en == "The file “huge.bin” is too large for the destination file system.")
        #expect(message.de == "Die Datei „huge.bin“ ist zu groß für das Zieldateisystem.")
        #expect(question.choices == [.skip, .cancel])
        #expect(!FileManager.default.fileExists(atPath: image.url("huge.bin").path), "nothing of it was written")
        #expect(FileManager.default.fileExists(atPath: image.url("fine.txt").path))
    }

    // MARK: Names on Windows file systems (DEV-013, DEV-055, OPS-073)

    static let windowsNames = ["a:b.txt", "what?.txt", "dot.", "space ", "CON.txt", "fine.txt"]

    static func makeWindowsNames(_ harness: EngineHarness) throws -> [URL] {
        try windowsNames.map { try harness.file("A/\($0)", $0) }
    }

    @Test func invalidNamesAreRenamedAutomaticallyOnSMB() async throws {
        let harness = try EngineHarness(adjust: { $0.fileSystemType = "smbfs"; $0.supportsCloning = false })
        let sources = try Self.makeWindowsNames(harness)
        try harness.folder("B")
        harness.interaction.answer(["invalidNames": .renameAutomatically])
        let outcome = try await harness.run(TransferJob(mode: .copy, sources: sources, destination: harness.url("B"), services: harness.services))
        let question = try #require(harness.interaction.askedQuestions.first { if case .invalidNames = $0.kind { return true }; return false })
        guard case .invalidNames(let names, let count, let canKeep) = question.kind else { return }
        #expect(count == 5)
        #expect(names.count == 5)
        #expect(canKeep)
        #expect(question.choices == [.renameAutomatically, .keep, .skip, .cancel])
        let message = texts { question.message }
        #expect(message.en.contains("5"))
        #expect(harness.names("B") == ["CON_.txt", "a_b.txt", "dot", "fine.txt", "space", "what_.txt"])
        #expect(harness.contents("B/a_b.txt") == "a:b.txt")
        #expect(outcome.notes.filter { if case .renamed = $0 { return true }; return false }.count == 5)
    }

    @Test func keepCopiesTheNamesUnchangedAndReplaceNeverAsks() async throws {
        let keep = try EngineHarness(adjust: { $0.fileSystemType = "smbfs"; $0.supportsCloning = false })
        let sources = try Self.makeWindowsNames(keep)
        try keep.folder("B")
        keep.interaction.answer(["invalidNames": .keep])
        _ = try await keep.run(TransferJob(mode: .copy, sources: sources, destination: keep.url("B"), services: keep.services))
        #expect(keep.names("B") == Self.windowsNames.sorted())
        let replace = try EngineHarness(adjust: { $0.fileSystemType = "smbfs"; $0.supportsCloning = false },
                                        settings: settings { $0.files.windowsInvalidCharacters = .replace })
        let replaceSources = try Self.makeWindowsNames(replace)
        try replace.folder("B")
        _ = try await replace.run(TransferJob(mode: .copy, sources: replaceSources, destination: replace.url("B"), services: replace.services))
        #expect(replace.interaction.askedQuestions.isEmpty)
        #expect(replace.names("B").contains("a_b.txt"))
        let keepSetting = try EngineHarness(adjust: { $0.fileSystemType = "exfat"; $0.supportsCloning = false },
                                            settings: settings { $0.files.windowsInvalidCharacters = .keep })
        let keepSources = try Self.makeWindowsNames(keepSetting)
        try keepSetting.folder("B")
        _ = try await keepSetting.run(TransferJob(mode: .copy, sources: keepSources, destination: keepSetting.url("B"), services: keepSetting.services))
        #expect(keepSetting.interaction.askedQuestions.isEmpty)
        #expect(keepSetting.names("B").count == Self.windowsNames.count)
    }

    @Test func fatOffersNoKeepAndSkipLeavesTheNamesOut() async throws {
        let harness = try EngineHarness(adjust: { $0.fileSystemType = "msdos"; $0.supportsCloning = false })
        let sources = try Self.makeWindowsNames(harness)
        try harness.folder("B")
        harness.interaction.answer(["invalidNames": .skip])
        _ = try await harness.run(TransferJob(mode: .copy, sources: sources, destination: harness.url("B"), services: harness.services))
        let question = try #require(harness.interaction.askedQuestions.first)
        #expect(question.choices == [.renameAutomatically, .skip, .cancel])
        #expect(harness.names("B") == ["fine.txt"])
    }

    @Test func namesWrittenToSMBAreNFC() async throws {
        let harness = try EngineHarness(adjust: { $0.fileSystemType = "smbfs"; $0.supportsCloning = false })
        let decomposed = "Cafe\u{301}.txt"
        try harness.folder("A")
        let fd = open(harness.url("A").path + "/" + decomposed, O_CREAT | O_WRONLY | O_CLOEXEC, 0o644)
        close(fd)
        try harness.folder("B")
        _ = try await harness.run(TransferJob(mode: .copy, sources: [URL(fileURLWithPath: harness.url("A").path + "/" + decomposed)],
                                              destination: harness.url("B"), services: harness.services))
        let names = try FileManager.default.contentsOfDirectory(atPath: harness.url("B").path)
        #expect(names.count == 1)
        #expect(names.first.map { Array($0.unicodeScalars) } == Array("Caf\u{E9}.txt".unicodeScalars))
    }

    @Test(.enabled(if: DiskImage.isSupported)) func invalidNamesAreListedForAFATImage() async throws {
        let image = try await DiskImage.make(.exfat)
        let harness = try EngineHarness()
        let sources = try Self.makeWindowsNames(harness)
        harness.interaction.answer(["invalidNames": .renameAutomatically])
        _ = try await harness.run(TransferJob(mode: .copy, sources: sources, destination: image.mountPoint, services: harness.services))
        let names = try FileManager.default.contentsOfDirectory(atPath: image.mountPoint.path).filter { !$0.hasPrefix(".") }.sorted()
        #expect(names == ["CON_.txt", "a_b.txt", "dot", "fine.txt", "space", "what_.txt"])
    }

    // MARK: Properties that AppleDouble would carry (OPS-054)

    @Test func copyingWithoutPropertiesAsksFirstAndWritesNoAppleDoubleFile() async throws {
        let harness = try EngineHarness(adjust: { $0.fileSystemType = "msdos"; $0.supportsCloning = false },
                                        settings: settings { $0.files.avoidAppleDoubleFiles = true })
        let tagged = try harness.file("A/tagged.txt", "t")
        try (tagged as NSURL).setResourceValue(["Red"] as NSArray, forKey: .tagNamesKey)
        try harness.file("A/plain.txt", "p")
        try harness.folder("B")
        harness.interaction.answer(["copyWithoutProperties": .copyWithoutProperties])
        _ = try await harness.copy(["A/tagged.txt", "A/plain.txt"], to: "B")
        let questions = harness.interaction.askedQuestions
        #expect(questions.count == 1)
        let question = try #require(questions.first)
        let text = texts { (question.title, question.message) }
        #expect(text.en.0 == "Are you sure you want to copy this file without its properties?")
        #expect(text.de.0 == "Möchtest du diese Datei wirklich ohne ihre Eigenschaften kopieren?")
        #expect(text.en.1 == "The file “tagged.txt” has properties that can’t be copied to the new location.")
        #expect(question.choices == [.copyWithoutProperties, .skip, .cancel])
        #expect(question.offersApplyToAll)
        #expect(harness.names("B") == ["plain.txt", "tagged.txt"])
        #expect(harness.xattr("B/tagged.txt", "com.apple.metadata:_kMDItemUserTags") == nil, "copied without extended attributes")
    }

    @Test(.enabled(if: DiskImage.isSupported)) func aFATImageGetsNoAppleDoubleFilesWithTheSetting() async throws {
        let image = try await DiskImage.make(.fat32)
        let harness = try EngineHarness(settings: settings { $0.files.avoidAppleDoubleFiles = true })
        let tagged = try harness.file("A/tagged.txt", "t")
        try (tagged as NSURL).setResourceValue(["Red"] as NSArray, forKey: .tagNamesKey)
        harness.interaction.answer(["copyWithoutProperties": .copyWithoutProperties])
        _ = try await harness.run(TransferJob(mode: .copy, sources: [tagged], destination: image.mountPoint, services: harness.services))
        let names = try FileManager.default.contentsOfDirectory(atPath: image.mountPoint.path)
        #expect(names.contains("tagged.txt"))
        #expect(!names.contains("._tagged.txt"), "no AppleDouble file")
    }

    // MARK: Read-only destinations, privacy, missing sources (OPS-070 … OPS-072)

    @Test func aReadOnlyDestinationIsRefusedWithTheVolumeName() async throws {
        let harness = try EngineHarness(adjust: { $0.isReadOnly = true; $0.name = "IMG" })
        try harness.file("A/a.txt")
        try harness.folder("B")
        let outcome = try await harness.copy(["A/a.txt"], to: "B")
        #expect(outcome.wasCancelled)
        let failure = try #require(harness.interaction.askedFailures.first)
        let presentation = texts { FailurePresentation(failure) }
        #expect(presentation.en.message == "The volume “IMG” is read-only.")
        #expect(presentation.de.message == "Das Volume „IMG“ ist schreibgeschützt.")
        #expect(presentation.en.buttons == [.ok])
        #expect(presentation.en.informativeText == nil)
        let ntfs = try EngineHarness(adjust: { $0.isReadOnly = true; $0.name = "WIN"; $0.fileSystemType = "ntfs" })
        try ntfs.file("A/a.txt")
        try ntfs.folder("B")
        _ = try await ntfs.copy(["A/a.txt"], to: "B")
        let ntfsFailure = try #require(ntfs.interaction.askedFailures.first)
        let ntfsText = texts { FailurePresentation(ntfsFailure).informativeText }
        #expect(ntfsText.en == "macOS can read NTFS volumes but can’t write to them.")
        #expect(ntfsText.de == "macOS kann NTFS-Volumes lesen, aber nicht darauf schreiben.")
    }

    @Test func privacyDenialsNameTheProtectedFolder() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/a.txt", "a")
        try harness.folder("Home/Documents")
        harness.hooks.inject(EPERM, into: .create, matching: ".tmp")
        let outcome = try await harness.copy(["A/a.txt"], to: "Home/Documents")
        let failure = try #require(harness.interaction.askedFailures.first)
        #expect(failure.error.kind == .privacyDenied)
        #expect(!failure.canRetryAsAdministrator, "TCC is never bypassed")
        let presentation = texts { FailurePresentation(failure) }
        #expect(presentation.en.message == "MacExplorer doesn’t have permission to access “Documents”.")
        #expect(presentation.de.message == "MacExplorer hat keine Berechtigung, auf „Documents“ zuzugreifen.")
        #expect(presentation.en.buttons == [.openPrivacySettings, .skip, .cancel])
        #expect(outcome.skippedItems.count == 1)
    }

    @Test func aMissingSourceIsReportedAndTheOthersContinue() async throws {
        let harness = try EngineHarness()
        try harness.file("Cut/a.txt", "a")
        try harness.file("Cut/b.txt", "b")
        try harness.folder("Target")
        let job = harness.moveJob(["Cut/a.txt", "Cut/gone.txt", "Cut/b.txt"], to: "Target")
        let outcome = try await harness.run(job)
        let failure = try #require(harness.interaction.askedFailures.first)
        #expect(failure.error.kind == .notFound)
        let presentation = texts { FailurePresentation(failure) }
        #expect(presentation.en.title == "Item Not Found")
        #expect(presentation.en.message == "Could not find this item. This is no longer located in “Cut”. Verify the item’s location and try again.")
        #expect(presentation.de.title == "Objekt nicht gefunden")
        #expect(presentation.de.message.contains("„Cut“"))
        #expect(presentation.en.buttons == [.tryAgain, .skip, .cancel])
        #expect(harness.names("Target") == ["a.txt", "b.txt"])
        #expect(outcome.skippedItems.map(\.lastPathComponent) == ["gone.txt"])
    }

    @Test func accessDeniedOffersTheAdministratorPathAndElevatedWorkIsNotUndoable() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/a.txt", "a")
        try harness.folder("B")
        harness.hooks.inject(EACCES, into: .create, matching: ".tmp")
        harness.interaction.onError { failure in
            #expect(failure.canRetryAsAdministrator)
            return ErrorRecoveryDecision(.retryAsAdministrator)
        }
        let target = harness.url("B/a.txt")
        let source = harness.url("A/a.txt")
        harness.interaction.onPrivileged { primitive in
            guard case .copy(let from, let to) = primitive else { throw ExplorerError(.unsupported) }
            #expect(from.path == source.path)
            #expect(to.path == target.path)
            try FileManager.default.copyItem(at: from, to: to)
        }
        let outcome = try await harness.copy(["A/a.txt"], to: "B")
        let failure = try #require(harness.interaction.askedFailures.first)
        let presentation = texts { FailurePresentation(failure) }
        #expect(presentation.en.title == "Destination Folder Access Denied")
        #expect(presentation.de.title == "Zugriff auf den Zielordner verweigert")
        #expect(presentation.en.buttons == [.continueAsAdministrator, .skip, .cancel])
        #expect(RecoveryButton.continueAsAdministrator.recovery == .retryAsAdministrator)
        #expect(harness.contents("B/a.txt") == "a")
        #expect(outcome.undo == nil, "elevated operations are not undoable (OPS-111)")
        #expect(outcome.notes.contains(.administratorRightsUsed))
    }

    @Test func systemProtectedPathsOfferNoAdministrator() {
        let failure = ErrorClassifier.failure(errno: EPERM, phase: .create, url: URL(fileURLWithPath: "/System/Library/x"))
        #expect(failure.error.kind == .protectedBySystem)
        #expect(!failure.canRetryAsAdministrator)
        let presentation = texts { FailurePresentation(failure) }
        #expect(presentation.en.message == "“x” can’t be modified because it’s protected by macOS.")
        #expect(presentation.en.buttons == [.skip, .cancel])
    }

    // MARK: Discovery (OPS-046)

    @Test func totalsStreamWhileDiscoveryRuns() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        for index in 0..<700 { try harness.file("A/F/f\(String(format: "%04d", index)).txt", "x") }
        try harness.folder("B")
        let gate = BlockingGate()
        harness.hooks.before(.readMetadata, matching: "f0600.txt") { _ in gate.arriveAndWait() }
        let recorder = UpdateRecorder(harness.engine.updates())
        let id = await harness.submit(harness.copyJob(["A/F"], to: "B"))
        try await eventually(timeout: .seconds(30)) { gate.hasArrived }
        try await eventually(timeout: .seconds(30)) {
            recorder.details(of: id).contains { detail in
                if case .discovering(let items, let bytes)? = detail { return items >= 256 && bytes >= 256 }
                return false
            }
        }
        #expect(await harness.engine.progress(of: id)?.phase == .discovering)
        let text = texts { OperationStatusDetail.discovering(items: 1, bytes: 1).text }
        #expect(text.en == "Discovering items…" && text.de == "Objekte werden ermittelt\u{00A0}…")
        gate.open()
        _ = try await harness.outcome(of: id)
        #expect(harness.names("B/F").count == 700)
    }
}
