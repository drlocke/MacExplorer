import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerOperations

/// Attributes (PANE-114, PANE-115, PANE-136, DEV-163, DEV-164): Read-only ↔ Locked, Hidden,
/// Confirm Attribute Changes for folders with the two scopes, the safe order, per-item errors
/// with Ignore / Ignore All / Try Again / Cancel, backup exclusion and the Spotlight marker.
@Suite(.timeLimit(.minutes(3)))
struct AttributeJobTests {
    func run(_ targets: [URL], _ changes: [PropertyChange], scope: AttributeJob.Scope,
             context: WriterTestContext = WriterTestContext()) async throws -> OperationOutcome {
        try await AttributeJob(targets: targets, changes: changes, scope: scope).run(in: context)
    }

    func flags(_ url: URL) throws -> UInt32 { try WriterPOSIX.flags(url) }

    /// Whether the item itself carries the backup exclusion (items inside an excluded folder
    /// report `isExcludedFromBackup` too).
    func excludesItself(_ url: URL) throws -> Bool {
        try WriterXattr.get("com.apple.metadata:com_apple_backup_excludeItem", of: url, followLinks: false) != nil
    }

    /// A folder with two files and a subfolder with one file.
    func tree(_ directory: TemporaryDirectory) throws -> (folder: URL, items: [URL]) {
        try directory.createTree(["Folder/a.txt": "a", "Folder/b.txt": "b", "Folder/Sub/c.txt": "c"])
        let folder = directory.url("Folder")
        return (folder, [folder.appending(path: "a.txt"), folder.appending(path: "b.txt"), folder.appending(path: "Sub"),
                         folder.appending(path: "Sub/c.txt")])
    }

    // MARK: Read-only and Hidden (PANE-114, DEV-163, DEV-164)

    @Test func readOnlyIsTheLockedFlagAndBlocksRenaming() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("contract.pdf", contents: "c")
        let outcome = try await run([file], [.locked(true)], scope: .itemsOnly)
        #expect(try file.resourceValues(forKeys: [.isUserImmutableKey]).isUserImmutable == true)
        #expect(rename(file.path, directory.url("renamed.pdf").path) != 0)
        #expect(errno == EPERM)
        #expect(outcome.undo?.kind == .setAttributes)
        _ = try await run([file], [.locked(false)], scope: .itemsOnly)
        #expect(try flags(file) & UInt32(UF_IMMUTABLE) == 0)
    }

    @Test func hiddenSetsTheHiddenFlag() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("notes.txt", contents: "n")
        _ = try await run([file], [.hidden(true)], scope: .itemsOnly)
        #expect(try flags(file) & UInt32(UF_HIDDEN) != 0)
        #expect(try URL(fileURLWithPath: file.path).resourceValues(forKeys: [.isHiddenKey]).isHidden == true)
        _ = try await run([file], [.hidden(false)], scope: .itemsOnly)
        #expect(try flags(file) & UInt32(UF_HIDDEN) == 0)
        let env = try directory.createFile(".env", contents: "e")
        #expect(!PropertyWriter.writableFields(for: env).contains(.hidden))
    }

    // MARK: Confirm Attribute Changes (PANE-136)

    @Test func theQuestionReadsLikeWindowsInBothLanguages() {
        #expect(LocalizationOverride.withLanguage("en") { AttributeJob.confirmationTitle } == "Confirm Attribute Changes")
        #expect(LocalizationOverride.withLanguage("de") { AttributeJob.confirmationTitle } == "Änderungen der Attribute bestätigen")
        #expect(LocalizationOverride.withLanguage("en") { AttributeJob.confirmationMessage(for: [.hidden(true), .locked(true)]) }
            == "You have chosen to make the following attribute change(s): hide, lock. Do you want to apply this change to this folder only, or do you want to apply it to all subfolders and files as well?")
        #expect(LocalizationOverride.withLanguage("de") { AttributeJob.confirmationMessage(for: [.hidden(true)]) }
            == "Du hast folgende Attributänderung(en) ausgewählt: ausblenden. Möchtest du die Änderung nur für diesen Ordner übernehmen oder auch für alle Unterordner und Dateien?")
        #expect(LocalizationOverride.withLanguage("en") { [AttributeJob.thisFolderOnlyTitle, AttributeJob.enclosedItemsTitle] }
            == ["Apply changes to this folder only", "Apply changes to this folder, subfolders and files"])
        #expect(LocalizationOverride.withLanguage("de") { [AttributeJob.thisFolderOnlyTitle, AttributeJob.enclosedItemsTitle] }
            == ["Änderungen nur für diesen Ordner übernehmen", "Änderungen für diesen Ordner, Unterordner und Dateien übernehmen"])
        #expect(LocalizationOverride.withLanguage("de") { AttributeJob.progressStatus } == "Attribute werden übernommen\u{00A0}…")
        #expect(LocalizationOverride.withLanguage("en") { [AttributeJob.lockEnclosedItemsQuestion, AttributeJob.lockThisFolderOnlyTitle, AttributeJob.lockApplyToAllTitle] }
            == ["Apply to enclosed items too?", "This Folder Only", "Apply to All"])
        #expect(LocalizationOverride.withLanguage("en") { AttributeJob.confirmationMessage(for: [.spotlightIndexing(false), .excludedFromBackup(true)]) }
            .contains("don’t allow Spotlight to index, exclude from Time Machine backups"))
    }

    @Test func thisFolderOnlyHidesOnlyTheFolder() async throws {
        let directory = try TemporaryDirectory()
        let (folder, items) = try tree(directory)
        let outcome = try await run([folder], [.hidden(true)], scope: .itemsOnly)
        #expect(try flags(folder) & UInt32(UF_HIDDEN) != 0)
        for item in items { #expect(try flags(item) & UInt32(UF_HIDDEN) == 0) }
        #expect(outcome.affectedItems == [folder])
    }

    @Test func enclosedItemsAreAllHiddenWithProgressAndOneUndoStep() async throws {
        let directory = try TemporaryDirectory()
        let (folder, items) = try tree(directory)
        let context = WriterTestContext()
        let outcome = try await run([folder], [.hidden(true)], scope: .includingEnclosedItems, context: context)
        for item in [folder] + items { #expect(try flags(item) & UInt32(UF_HIDDEN) != 0, "\(item.lastPathComponent)") }
        #expect(outcome.affectedItems.count == 5)
        #expect(context.reports.first?.phase == .discovering)
        #expect(context.reports.contains { $0.totalItems == 5 })
        #expect(context.reports.last?.phase == .finished)
        #expect(context.reports.last?.completedItems == 5)
        let record = try #require(outcome.undo)
        #expect(record.items.count == 5)
        for step in record.inverseSteps {
            guard case .restoreMetadata(let state, let values) = step,
                  let job = WriterUndo.restorationJob(values: values, at: URL(fileURLWithPath: state.path), dependencies: .init(passwords: ArchivePasswordStore()))
            else { continue }
            _ = try await job.run(in: WriterTestContext())
        }
        for item in [folder] + items { #expect(try flags(item) & UInt32(UF_HIDDEN) == 0) }
    }

    @Test func packagesAndLinksAreItemsNotFolders() async throws {
        let directory = try TemporaryDirectory()
        try directory.createTree(["Folder/App.app/Contents/Info.plist": "p", "Folder/plain.txt": "x"])
        _ = try directory.createSymlink("Folder/link", to: "/etc/hosts")
        let items = AttributeJob.enclosedItems(of: directory.url("Folder")).map(\.lastPathComponent)
        #expect(Set(items) == ["App.app", "plain.txt", "link"])
    }

    @Test func lockingGoesChildrenFirstAndUnlockingParentsFirst() async throws {
        let paths = ["/r/F", "/r/F/a.txt", "/r/F/Sub", "/r/F/Sub/c.txt"].map { URL(fileURLWithPath: $0) }
        let locking = AttributeJob.ordered(paths, locking: true).map(\.path)
        #expect(locking == ["/r/F/Sub/c.txt", "/r/F/Sub", "/r/F/a.txt", "/r/F"])
        let unlocking = AttributeJob.ordered(paths, locking: false).map(\.path)
        #expect(unlocking == ["/r/F", "/r/F/Sub", "/r/F/a.txt", "/r/F/Sub/c.txt"])
        // Apply to All locks every enclosed item; unlocking everything works again.
        let directory = try TemporaryDirectory()
        let (folder, items) = try tree(directory)
        _ = try await run([folder], [.locked(true)], scope: .includingEnclosedItems)
        for item in [folder] + items { #expect(try flags(item) & UInt32(UF_IMMUTABLE) != 0) }
        _ = try await run([folder], [.locked(false)], scope: .includingEnclosedItems)
        for item in [folder] + items { #expect(try flags(item) & UInt32(UF_IMMUTABLE) == 0) }
    }

    @Test func aLockedChildOffersIgnoreAllAndTheRestIsDone() async throws {
        let directory = try TemporaryDirectory()
        let (folder, items) = try tree(directory)
        try directory.setLocked("Folder/b.txt")
        let context = WriterTestContext(recovery: { _ in .skipAll })
        let outcome = try await run([folder], [.excludedFromBackup(true)], scope: .includingEnclosedItems, context: context)
        #expect(outcome.skippedItems == [items[1]])
        #expect(outcome.affectedItems.count == 4)
        let failure = try #require(context.failures.first)
        #expect(failure.item == items[1])
        #expect(failure.isRetryable)
        let message = LocalizationOverride.withLanguage("en") { AttributeJob.errorMessage(for: failure) }
        #expect(message.hasPrefix("An error occurred applying attributes to the file: \(items[1].path)"))
        for item in [folder, items[0], items[2], items[3]] { #expect(try excludesItself(item), "\(item.lastPathComponent)") }
        #expect(try !excludesItself(items[1]))
    }

    @Test func tryAgainSucceedsOnceTheCauseIsGone() async throws {
        let directory = try TemporaryDirectory()
        let (folder, items) = try tree(directory)
        try directory.setLocked("Folder/a.txt")
        let attempts = Mutex(0)
        let context = WriterTestContext(recovery: { failure in
            attempts.withLock { $0 += 1 }
            if let item = failure.item { _ = lchflags(item.path, 0) }
            return .retry
        })
        let outcome = try await run([folder], [.excludedFromBackup(true)], scope: .includingEnclosedItems, context: context)
        #expect(attempts.withLock { $0 } == 1)
        #expect(outcome.skippedItems.isEmpty)
        #expect(try excludesItself(items[0]))
    }

    @Test func cancelStopsTheJob() async throws {
        let directory = try TemporaryDirectory()
        let (folder, items) = try tree(directory)
        try directory.setLocked("Folder/a.txt")
        let context = WriterTestContext(recovery: { _ in .cancel })
        let outcome = try await run([folder], [.excludedFromBackup(true)], scope: .includingEnclosedItems, context: context)
        #expect(outcome.wasCancelled)
        #expect(context.reports.last?.phase == .cancelled)
        #expect(try !excludesItself(items[3]))
    }

    @Test func onlyAttributeChangesAreAccepted() {
        let job = AttributeJob(targets: [], changes: [.hidden(true), .title("x"), .locked(true)], scope: .itemsOnly)
        #expect(job.changes == [.hidden(true), .locked(true)])
        #expect(job.kind == .setAttributes)
    }

    // MARK: Backup exclusion and Spotlight (PANE-115)

    @Test func backupExclusionIsSet() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Cache")
        _ = try await run([folder], [.excludedFromBackup(true)], scope: .itemsOnly)
        #expect(try URL(fileURLWithPath: folder.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test func spotlightIndexingWritesTheNeverIndexMarker() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Private")
        // The temporary folder lies on the startup volume: the UI shows the Spotlight settings link.
        #expect(PropertyWriter.isOnStartupVolume(folder))
        #expect(!PropertyWriter.writableFields(for: folder).contains(.spotlightIndexing))
        let outcome = try await PropertyWriteJob(targets: [folder], changes: [.spotlightIndexing(false)]).run(in: WriterTestContext())
        #expect(directory.exists("Private/.metadata_never_index"))
        #expect(try await PropertyWriter.current([.spotlightIndexing], of: folder, io: WriterIOQueue(label: "test")) == [.spotlightIndexing(false)])
        let record = try #require(outcome.undo)
        for step in record.inverseSteps {
            guard case .restoreMetadata(let state, let values) = step,
                  let job = WriterUndo.restorationJob(values: values, at: URL(fileURLWithPath: state.path), dependencies: .init(passwords: ArchivePasswordStore()))
            else { continue }
            _ = try await job.run(in: WriterTestContext())
        }
        #expect(!directory.exists("Private/.metadata_never_index"))
        // Files have no Spotlight marker.
        let file = try directory.createFile("file.txt", contents: "f")
        let failed = try await PropertyWriteJob(targets: [file], changes: [.spotlightIndexing(false)]).run(in: WriterTestContext())
        #expect(failed.failures.first?.error.kind == .unsupported)
    }

    @Test func externalVolumesOfferTheSpotlightBox() async throws {
        let directory = try TemporaryDirectory()
        guard let image = DiskImageFixture.attachFAT(in: directory.url("")) else { return }
        defer { image.detach() }
        let folder = image.mountPoint.appending(component: "Photos", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        #expect(!PropertyWriter.isOnStartupVolume(folder))
        #expect(PropertyWriter.writableFields(for: folder).contains(.spotlightIndexing))
        _ = try await PropertyWriteJob(targets: [folder], changes: [.spotlightIndexing(false)]).run(in: WriterTestContext())
        #expect(FileManager.default.fileExists(atPath: folder.appending(component: ".metadata_never_index").path))
    }
}
