import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Windows-style attributes and Finder tags (DEV-163, DEV-164, PANE-136, VIEW-086, D-24).
@Suite(.timeLimit(.minutes(3)))
struct SetAttributesJobTests {
    static let hiddenAndLocked = UInt32(UF_HIDDEN | UF_IMMUTABLE)

    static func values(_ url: URL) throws -> URLResourceValues {
        var fresh = url
        fresh.removeAllCachedResourceValues()
        return try fresh.resourceValues(forKeys: [.hasHiddenExtensionKey, .isExcludedFromBackupKey, .isHiddenKey, .isUserImmutableKey])
    }

    // MARK: Attributes

    @Test func hiddenAndReadOnlyAreSetAndCleared() async throws {
        let harness = try EngineHarness()
        let file = try harness.file("A/a.txt", "a")
        let set = try await harness.run(SetAttributesJob(items: [file], change: AttributeChange(isHidden: true, isLocked: true), services: harness.services))
        #expect(harness.flags("A/a.txt") & Self.hiddenAndLocked == Self.hiddenAndLocked)
        #expect(set.affectedItems == [file])
        #expect(try Self.values(file).isUserImmutable == true)
        let undo = try #require(set.undo)
        #expect(undo.items.first?.metadataBefore == [AttributeChange.Key.isHidden: .bool(false), AttributeChange.Key.isLocked: .bool(false)])
        #expect(undo.items.first?.metadataAfter == [AttributeChange.Key.isHidden: .bool(true), AttributeChange.Key.isLocked: .bool(true)])
        let action = texts { undo.actionName }
        #expect(!action.en.isEmpty && action.en != action.de)
        _ = try await harness.run(SetAttributesJob(items: [file], change: AttributeChange(isHidden: false, isLocked: false), services: harness.services))
        #expect(harness.flags("A/a.txt") & Self.hiddenAndLocked == 0)
    }

    @Test func aLockedItemKeepsItsLockWhileOtherAttributesChange() async throws {
        let harness = try EngineHarness()
        let file = try harness.file("A/a.txt", "a")
        try harness.directory.setLocked("A/a.txt")
        defer { try? harness.directory.setLocked("A/a.txt", false) }
        let outcome = try await harness.run(SetAttributesJob(items: [file], change: AttributeChange(isHidden: true, hidesExtension: true), services: harness.services))
        #expect(outcome.failures.isEmpty)
        #expect(harness.flags("A/a.txt") & Self.hiddenAndLocked == Self.hiddenAndLocked, "hidden now, and still locked")
        #expect(try Self.values(file).hasHiddenExtension == true)
    }

    @Test func extensionAndBackupAttributes() async throws {
        let harness = try EngineHarness()
        let file = try harness.file("A/a.txt", "a")
        let change = AttributeChange(hidesExtension: true, isExcludedFromBackup: true)
        let outcome = try await harness.run(SetAttributesJob(items: [file], change: change, services: harness.services))
        #expect(try Self.values(file).hasHiddenExtension == true)
        #expect(try Self.values(file).isExcludedFromBackup == true)
        _ = try await harness.run(UndoExecutor(services: harness.services).job(for: try #require(outcome.undo)))
        #expect(try Self.values(file).hasHiddenExtension == false)
        #expect(try Self.values(file).isExcludedFromBackup == false)
    }

    @Test func applyingToContentsReachesEveryItem() async throws {
        let harness = try EngineHarness()
        let folder = try harness.folder("F")
        try harness.file("F/a.txt")
        try harness.file("F/Sub/b.txt")
        let job = SetAttributesJob(items: [folder], change: AttributeChange(isHidden: true), appliesToContents: true, services: harness.services)
        #expect(job.initialProgress.phase == .discovering)
        let outcome = try await harness.run(job)
        for path in ["F", "F/a.txt", "F/Sub", "F/Sub/b.txt"] {
            #expect(harness.flags(path) & UInt32(UF_HIDDEN) != 0, "\(path)")
        }
        #expect(outcome.affectedItems.count == 4)
        #expect(outcome.undo?.items.count == 4, "undo restores every item as one step")
        _ = try await harness.run(UndoExecutor(services: harness.services).job(for: try #require(outcome.undo)))
        for path in ["F", "F/a.txt", "F/Sub", "F/Sub/b.txt"] {
            #expect(harness.flags(path) & UInt32(UF_HIDDEN) == 0, "\(path)")
        }
    }

    @Test func lockingRecursivelyLocksChildrenBeforeParents() async throws {
        let harness = try EngineHarness()
        let folder = try harness.folder("F")
        try harness.file("F/a.txt")
        try harness.file("F/Sub/b.txt")
        let locking = AttributeWriter.orderedTree(folder, parentsFirst: false)
        #expect(locking.last?.lastPathComponent == "F", "the folder itself last")
        let unlocking = AttributeWriter.orderedTree(folder, parentsFirst: true)
        #expect(unlocking.first?.lastPathComponent == "F", "the folder itself first")
        let sub = try #require(locking.firstIndex { $0.lastPathComponent == "Sub" })
        let inner = try #require(locking.firstIndex { $0.lastPathComponent == "b.txt" })
        #expect(inner < sub)
        _ = try await harness.run(SetAttributesJob(items: [folder], change: AttributeChange(isLocked: true), appliesToContents: true, services: harness.services))
        #expect(harness.flags("F/Sub/b.txt") & UInt32(UF_IMMUTABLE) != 0)
        #expect(harness.flags("F") & UInt32(UF_IMMUTABLE) != 0)
        let unlocked = try await harness.run(SetAttributesJob(items: [folder], change: AttributeChange(isLocked: false), appliesToContents: true, services: harness.services))
        #expect(unlocked.failures.isEmpty)
        for path in ["F", "F/a.txt", "F/Sub", "F/Sub/b.txt"] {
            #expect(harness.flags(path) & UInt32(UF_IMMUTABLE) == 0, "\(path)")
        }
    }

    @Test func aFailureOffersIgnoreAndIgnoreAll() async throws {
        let harness = try EngineHarness()
        let a = try harness.file("Closed/a.txt")
        let b = try harness.file("Closed/b.txt")
        let c = try harness.file("Open/c.txt")
        try harness.directory.setPermissions("Closed", 0o000)
        defer { try? harness.directory.setPermissions("Closed", 0o755) }
        harness.interaction.onError { _ in ErrorRecoveryDecision(.skipAll) }
        let outcome = try await harness.run(SetAttributesJob(items: [a, b, c], change: AttributeChange(isHidden: true), services: harness.services))
        #expect(harness.interaction.askedFailures.count == 1, "Ignore All skips the next failure without asking")
        #expect(outcome.skippedItems == [a, b])
        #expect(outcome.affectedItems == [c], "the job goes on after Ignore")
        let failure = try #require(harness.interaction.askedFailures.first)
        let presentation = texts { FailurePresentation(failure) }
        #expect(presentation.en.message == "An error occurred applying attributes to the file: a.txt")
        #expect(presentation.de.message == "Beim Übernehmen der Attribute für die Datei ist ein Fehler aufgetreten: a.txt")
        #expect(presentation.en.buttons == [.ignore, .ignoreAll, .tryAgain, .cancel])
        #expect(presentation.en.informativeText?.isEmpty == false, "the reason is shown below")
        let buttons = texts { presentation.en.buttons.map { $0.title() } }
        #expect(buttons.en == ["Ignore", "Ignore All", "Try Again", "Cancel"])
    }

    // MARK: Confirmation (PANE-136)

    @Test func theConfirmationTexts() throws {
        let change = AttributeChange(isHidden: true, isLocked: true)
        let message = texts { AttributeChangeConfirmation(change: change).message }
        #expect(message.en == "You have chosen to make the following attribute change(s): hide, read-only (locked). Do you want to apply this change to this folder only, or do you want to apply it to all subfolders and files as well?")
        #expect(message.de == "Du hast folgende Attributänderungen ausgewählt: ausblenden, schreibgeschützt (geschützt). Möchtest du die Änderung nur auf diesen Ordner anwenden oder auch auf alle Unterordner und Dateien?")
        let title = LocalizationOverride.withLanguage("en") { AttributeChangeConfirmation.title }
        #expect(title == "Confirm Attribute Changes")
        let options = LocalizationOverride.withLanguage("de") { [AttributeChangeConfirmation.thisFolderOnly, AttributeChangeConfirmation.folderAndContents] }
        #expect(options == ["Änderungen nur für diesen Ordner übernehmen", "Änderungen für diesen Ordner, Unterordner und Dateien übernehmen"])
        let cleared = LocalizationOverride.withLanguage("en") { AttributeChange(isHidden: false, isLocked: false, hidesExtension: false, isExcludedFromBackup: false).summary }
        #expect(cleared == "unhide, not read-only, show extension, include in backups")
        #expect(AttributeChange().summary.isEmpty)
    }

    @Test func theConfirmationIsNeededForFoldersOnly() throws {
        let harness = try EngineHarness()
        let file = try harness.file("a.txt")
        let folder = try harness.folder("F")
        let package = try harness.folder("Doc.rtfd")
        #expect(!AttributeChangeConfirmation.isNeeded(for: [file]))
        #expect(AttributeChangeConfirmation.isNeeded(for: [file, folder]))
        #expect(!AttributeChangeConfirmation.isNeeded(for: [package]), "packages count as files")
    }

    // MARK: Tags (D-24)

    @Test func tagArithmetic() {
        #expect(SetTagsJob.tags(["Red"], applying: .set(["Blue", "blue", "Green"])) == ["Blue", "Green"])
        #expect(SetTagsJob.tags(["Red", "Work"], applying: .add(["red", "Blue"])) == ["Red", "Work", "Blue"], "existing tags are matched case-insensitively")
        #expect(SetTagsJob.tags(["Red", "Work"], applying: .remove(["WORK"])) == ["Red"])
        #expect(SetTagsJob.tags([], applying: .remove(["Red"])) == [])
    }

    @Test func addingTagsChangesOnlyItemsThatLackThem() async throws {
        let harness = try EngineHarness()
        let a = try harness.file("A/a.txt")
        let b = try harness.file("A/b.txt")
        try AttributeWriter.setTags(["Red"], on: b)
        let outcome = try await harness.run(SetTagsJob(items: [a, b], operation: .add(["Red"]), services: harness.services))
        #expect(MetadataPreservationTests.tags(a) == ["Red"])
        #expect(MetadataPreservationTests.tags(b) == ["Red"])
        #expect(outcome.affectedItems == [a], "b had the tag already")
        let undo = try #require(outcome.undo)
        #expect(undo.kind == .setTags)
        #expect(undo.items.count == 1)
        _ = try await harness.run(UndoExecutor(services: harness.services).job(for: undo))
        #expect(MetadataPreservationTests.tags(a).isEmpty)
        #expect(MetadataPreservationTests.tags(b) == ["Red"])
    }

    @Test func removingTags() async throws {
        let harness = try EngineHarness()
        let a = try harness.file("A/a.txt")
        try AttributeWriter.setTags(["Red", "Work"], on: a)
        let outcome = try await harness.run(SetTagsJob(items: [a], operation: .remove(["red"]), services: harness.services))
        #expect(MetadataPreservationTests.tags(a) == ["Work"])
        _ = try await harness.run(UndoExecutor(services: harness.services).job(for: try #require(outcome.undo)))
        #expect(MetadataPreservationTests.tags(a) == ["Red", "Work"])
    }

    /// SRCH-110, SEARCH-G009: the undo record names the tag edit: one removed tag is
    /// "Remove Tag “X”", one added tag "Add Tag “X”", anything else "Change Tags".
    @Test func tagUndoRecordsAreTitledByTheEdit() async throws {
        let harness = try EngineHarness()
        let a = try harness.file("A/a.txt")
        let b = try harness.file("A/b.txt")
        try AttributeWriter.setTags(["Red", "Work"], on: a)
        try AttributeWriter.setTags(["red"], on: b)
        // One tag removed from two items (spelled differently on them) is one removal.
        let removal = try await harness.run(SetTagsJob(items: [a, b], operation: .remove(["RED"]), services: harness.services))
        let removalUndo = try #require(removal.undo)
        #expect(removalUndo.action == .removeTag("Red"))
        #expect(removalUndo.kind == .setTags)
        #expect(LocalizationOverride.withLanguage("en") { removalUndo.action.name } == "Remove Tag “Red”")
        #expect(LocalizationOverride.withLanguage("de") { removalUndo.action.name } == "Tag „Red“ entfernen")
        // Undo of the titled removal restores the tags.
        _ = try await harness.run(UndoExecutor(services: harness.services).job(for: removalUndo))
        #expect(MetadataPreservationTests.tags(a) == ["Red", "Work"])
        #expect(MetadataPreservationTests.tags(b) == ["red"])
        // One tag added.
        let addition = try await harness.run(SetTagsJob(items: [a, b], operation: .add(["Blue"]), services: harness.services))
        #expect(addition.undo?.action == .addTag("Blue"))
        // Replacing the list adds and removes: "Change Tags".
        let replacement = try await harness.run(SetTagsJob(items: [a], operation: .set(["Green"]), services: harness.services))
        #expect(replacement.undo?.action == .changeTags)
        // Two tags added at once.
        let two = try await harness.run(SetTagsJob(items: [b], operation: .add(["Green", "Yellow"]), services: harness.services))
        #expect(two.undo?.action == .changeTags)
        // A respelling only ("green" → "Green") is a change, not an addition.
        try AttributeWriter.setTags(["green"], on: b)
        let respelling = try await harness.run(SetTagsJob(items: [b], operation: .set(["Green"]), services: harness.services))
        #expect(respelling.undo?.action == .changeTags)
    }

    @Test func tagEditCollectsTheAddedAndRemovedTagsOfEveryItem() {
        var edit = SetTagsJob.TagEdit()
        edit.record(from: ["Red", "Work"], to: ["Work"])
        edit.record(from: ["red"], to: [])
        #expect(edit.added.isEmpty && edit.removed == ["Red"])
        edit.record(from: [], to: ["Cafe\u{0301}"])
        edit.record(from: ["Work"], to: ["Work", "Café"])
        #expect(edit.added == ["Cafe\u{0301}"], "names compare without regard to case and Unicode form")
        #expect(UndoRecord.Action.tagEdit(adding: edit.added, removing: edit.removed) == .changeTags)
    }

    @Test func tagJobsKeepTagColoursAndUndoRestoresThem() async throws {
        // MAC-G021: the engine's tag jobs write `_kMDItemUserTags` themselves; the `tagNamesKey`
        // setter would drop every colour.
        let harness = try EngineHarness()
        let a = try harness.file("A/a.txt")
        try FinderMetadataWriter.setTags([FinderTag(name: "Rot", color: .red), FinderTag(name: "Work")], on: a)
        let outcome = try await harness.run(SetTagsJob(items: [a], operation: .add(["Blue"]), services: harness.services))
        #expect(try FinderMetadataWriter.tags(of: a) == [FinderTag(name: "Rot", color: .red), FinderTag(name: "Work"), FinderTag(name: "Blue")])
        #expect(FinderMetadataWriter.label(of: a) == .red)
        let removal = try await harness.run(SetTagsJob(items: [a], operation: .remove(["rot"]), services: harness.services))
        #expect(try FinderMetadataWriter.tags(of: a) == [FinderTag(name: "Work"), FinderTag(name: "Blue")])
        #expect(FinderMetadataWriter.label(of: a) == .none)
        _ = try await harness.run(UndoExecutor(services: harness.services).job(for: try #require(removal.undo)))
        #expect(try FinderMetadataWriter.tags(of: a) == [FinderTag(name: "Rot", color: .red), FinderTag(name: "Work"), FinderTag(name: "Blue")])
        _ = try await harness.run(UndoExecutor(services: harness.services).job(for: try #require(outcome.undo)))
        #expect(try FinderMetadataWriter.tags(of: a) == [FinderTag(name: "Rot", color: .red), FinderTag(name: "Work")])
    }

    @Test func undoRecordsOfBareNamesKeepTheCurrentColours() throws {
        let harness = try EngineHarness()
        let a = try harness.file("A/a.txt")
        try FinderMetadataWriter.setTags([FinderTag(name: "Rot", color: .red)], on: a)
        try AttributeWriter.restore([AttributeChange.Key.tags: .array([.string("rot"), .string("Neu")])], on: a)
        #expect(try FinderMetadataWriter.tags(of: a) == [FinderTag(name: "rot", color: .red), FinderTag(name: "Neu")])
    }

    @Test func labelOnlyFilesKeepTheirLabelAsATag() throws {
        let harness = try EngineHarness()
        let a = try harness.file("A/a.txt")
        var info = Data(count: 32)
        info[9] = UInt8(TagColor.green.rawValue << 1)
        _ = info.withUnsafeBytes { setxattr(a.path, "com.apple.FinderInfo", $0.baseAddress, 32, 0, XATTR_NOFOLLOW) }
        let tags = AttributeWriter.finderTags(of: a)
        #expect(tags.count == 1)
        #expect(tags.first?.color == .green)
        try AttributeWriter.setTags(tags.map(\.name) + ["Work"], on: a)
        #expect(try FinderMetadataWriter.tags(of: a).map(\.color) == [.green, .none])
    }
}
