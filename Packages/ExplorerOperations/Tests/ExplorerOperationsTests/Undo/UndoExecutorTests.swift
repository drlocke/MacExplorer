import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerOperations

/// Undo semantics per operation, validation and confirmations, redo (OPS-106 … OPS-110,
/// DEVICES-G9, NAV-G025). The undo of trashing, restoring, renaming and new items is also
/// checked next to those jobs.
@Suite(.timeLimit(.minutes(3)))
struct UndoExecutorTests {
    static func undo(_ harness: EngineHarness, _ record: UndoRecord, only: [Int]? = nil) async throws -> OperationOutcome {
        try await harness.run(UndoExecutor(services: harness.services).job(for: record, onlyItems: only))
    }

    static func validate(_ harness: EngineHarness, _ record: UndoRecord) async -> UndoRecord.Validation {
        await UndoExecutor(services: harness.services).validate(record)
    }

    // MARK: Copies and created items

    @Test func undoingACopyMovesTheCopiesToTheTrashAndRedoPutsThemBack() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/a.txt", "a")
        try harness.file("A/F/b.txt", "b")
        try harness.folder("B")
        let record = try #require(try await harness.copy(["A/a.txt", "A/F"], to: "B").undo)
        let title = texts { record.undoMenuTitle }
        #expect(title.en == "Undo Copy" && title.de == "„Kopieren“ widerrufen")
        #expect(record.items.count == 2, "the folder's contents go with the folder")
        #expect(await Self.validate(harness, record) == .ready)
        let undone = try await Self.undo(harness, record)
        #expect(harness.names("B").isEmpty)
        #expect(harness.names("Trash") == ["F", "a.txt"], "copies go to the Trash, never deleted permanently")
        #expect(harness.names("A") == ["F", "a.txt"], "the sources stay")
        // Redo puts the copies back from the Trash.
        let redo = try #require(undone.undo)
        #expect(UndoJob(record: redo, services: harness.services).kind == .restoreFromTrash)
        #expect(await Self.validate(harness, redo) == .ready)
        let redone = try await Self.undo(harness, redo)
        #expect(harness.names("B") == ["F", "a.txt"])
        #expect(harness.contents("B/F/b.txt") == "b")
        #expect(harness.names("Trash").isEmpty)
        #expect(harness.ledger.records.isEmpty, "the put-back items leave the ledger")
        // And undo again after the redo.
        _ = try await Self.undo(harness, try #require(redone.undo))
        #expect(harness.names("B").isEmpty)
    }

    @Test func aModifiedCopyIsConfirmedBeforeItGoesToTheTrash() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/a.txt", "a")
        try harness.file("A/b.txt", "b")
        try harness.folder("B")
        let record = try #require(try await harness.copy(["A/a.txt", "A/b.txt"], to: "B").undo)
        try harness.file("B/a.txt", "edited after the copy")
        let validation = await Self.validate(harness, record)
        let index = try #require(record.items.firstIndex { $0.after.state?.name == "a.txt" })
        #expect(validation == .needsConfirmation(modified: [index]))
        let message = texts { record.message(for: validation) }
        #expect(message.en == "“a.txt” was changed after it was copied. Do you want to move it to the Trash anyway?")
        #expect(message.de == "„a.txt“ wurde nach dem Kopieren geändert. Möchtest du es trotzdem in den Papierkorb legen?")
        harness.interaction.answer(["undoModifiedItem": .skip])
        let outcome = try await Self.undo(harness, record)
        let question = try #require(harness.interaction.askedQuestions.first)
        #expect(question.choices == [.moveToTrash, .skip])
        #expect(question.defaultChoice == .moveToTrash)
        let text = texts { question.message }
        #expect(text.en == "“a.txt” was changed after it was copied. Do you want to move it to the Trash anyway?")
        #expect(harness.names("B") == ["a.txt"], "Skip keeps the modified copy")
        #expect(harness.names("Trash") == ["b.txt"])
        #expect(outcome.skippedItems == [harness.url("B/a.txt")])
    }

    @Test func aConfirmedModifiedCopyGoesToTheTrash() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/a.txt", "a")
        try harness.folder("B")
        let record = try #require(try await harness.copy(["A/a.txt"], to: "B").undo)
        try harness.file("B/a.txt", "edited")
        harness.interaction.answer(["undoModifiedItem": .moveToTrash])
        _ = try await Self.undo(harness, record)
        #expect(harness.names("B").isEmpty)
        #expect(harness.contents("Trash/a.txt") == "edited")
    }

    // MARK: Moves

    @Test func undoingAMoveMovesTheItemsBack() async throws {
        let harness = try EngineHarness()
        try harness.file("A/a.txt", "a")
        try harness.file("A/F/b.txt", "b")
        try harness.folder("B")
        let record = try #require(try await harness.move(["A/a.txt", "A/F"], to: "B").undo)
        #expect(record.kind == .move)
        #expect(UndoJob(record: record, services: harness.services).kind == .move)
        let outcome = try await Self.undo(harness, record)
        #expect(harness.names("A") == ["F", "a.txt"])
        #expect(harness.contents("A/F/b.txt") == "b")
        #expect(harness.names("B").isEmpty)
        #expect(harness.names("Trash").isEmpty)
        #expect(harness.interaction.askedQuestions.isEmpty, "moves back need no confirmation")
        // Redo moves them to B again.
        _ = try await Self.undo(harness, try #require(outcome.undo))
        #expect(harness.names("B") == ["F", "a.txt"])
        #expect(harness.names("A").isEmpty)
    }

    @Test func aMovedBackItemMeetsAConflict() async throws {
        let harness = try EngineHarness()
        try harness.file("A/a.txt", "moved")
        try harness.folder("B")
        let record = try #require(try await harness.move(["A/a.txt"], to: "B").undo)
        try harness.file("A/a.txt", "a new file in the old place")
        harness.interaction.resolveAll(.keepBoth)
        _ = try await Self.undo(harness, record)
        #expect(harness.interaction.askedConflicts.count == 1, "undo runs with the normal conflict handling")
        #expect(harness.contents("A/a.txt") == "a new file in the old place")
        #expect(harness.contents("A/a (2).txt") == "moved")
    }

    @Test func somethingChangedExternallyOffersUndoRemaining() async throws {
        let harness = try EngineHarness()
        for name in ["a", "b", "c"] { try harness.file("A/\(name).txt", name) }
        try harness.folder("B")
        let record = try #require(try await harness.move(["A/a.txt", "A/b.txt", "A/c.txt"], to: "B").undo)
        try FileManager.default.moveItem(at: harness.url("B/b.txt"), to: harness.url("B/renamed.txt"))
        let validation = await Self.validate(harness, record)
        let moved = record.items.firstIndex { $0.after.state?.name == "b.txt" }
        let expected = record.items.indices.filter { $0 != moved }
        #expect(validation == .partial(remaining: expected))
        let message = texts { record.message(for: validation) }
        #expect(message.en == "Can’t undo “Move” because some items were moved, renamed or deleted.")
        #expect(message.de == "„Verschieben“ kann nicht widerrufen werden, da einige Objekte bewegt, umbenannt oder gelöscht wurden.")
        guard case .partial(let remaining) = validation else { return }
        let job = UndoExecutor(services: harness.services).job(for: record, onlyItems: remaining)
        #expect(job.effectiveRecord.items.count == 2)
        _ = try await harness.run(job)
        #expect(harness.names("A") == ["a.txt", "c.txt"], "Undo Remaining moves the other two back")
        #expect(harness.names("B") == ["renamed.txt"])
    }

    @Test func nothingLeftToUndoIsImpossible() async throws {
        let harness = try EngineHarness()
        try harness.file("A/a.txt", "a")
        try harness.folder("B")
        let record = try #require(try await harness.move(["A/a.txt"], to: "B").undo)
        try FileManager.default.removeItem(at: harness.url("B/a.txt"))
        #expect(await Self.validate(harness, record) == .impossible)
    }

    // MARK: Replace

    @Test func undoingAReplaceBringsTheOriginalBack() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/x.txt", "new")
        try harness.file("B/x.txt", "original")
        harness.interaction.resolveAll(.replace)
        let record = try #require(try await harness.copy(["A/x.txt"], to: "B").undo)
        #expect(harness.contents("Trash/x.txt") == "original")
        #expect(record.items.first?.replacedOriginalInTrash != nil)
        _ = try await Self.undo(harness, record)
        #expect(harness.contents("B/x.txt") == "original", "the replaced original comes back from the Trash")
        let trash = harness.names("Trash")
        #expect(trash.count == 1)
        #expect(harness.contents("Trash/" + (trash.first ?? "")) == "new", "the copy went to the Trash first")
        #expect(harness.interaction.askedConflicts.count == 1, "the put-back met no conflict")
    }

    // MARK: Trash

    @Test func anEmptiedTrashCantBeUndone() async throws {
        let harness = try EngineHarness()
        try harness.file("A/a.txt", "a")
        let record = try #require(try await harness.run(MoveToTrashJob(items: [harness.url("A/a.txt")], services: harness.services)).undo)
        _ = try await harness.run(EmptyTrashJob(services: harness.services))
        let validation = await Self.validate(harness, record)
        #expect(validation == .noLongerInTrash)
        let message = texts { record.message(for: validation) }
        #expect(message.en == "Can’t undo because the item is no longer in the Trash.")
        #expect(message.de == "Widerrufen nicht möglich, da das Objekt nicht mehr im Papierkorb ist.")
    }

    @Test func redoOfAMoveToTrashTrashesAgain() async throws {
        let harness = try EngineHarness()
        try harness.file("A/a.txt", "a")
        let record = try #require(try await harness.run(MoveToTrashJob(items: [harness.url("A/a.txt")], services: harness.services)).undo)
        let undone = try await Self.undo(harness, record)
        #expect(harness.names("A") == ["a.txt"])
        let redo = try #require(undone.undo)
        #expect(UndoJob(record: redo, services: harness.services).kind == .moveToTrash)
        _ = try await Self.undo(harness, redo)
        #expect(harness.names("A").isEmpty)
        #expect(harness.names("Trash") == ["a.txt"])
        #expect(harness.ledger.records.count == 1, "the trashed item is recorded again")
        #expect(harness.interaction.askedQuestions.isEmpty, "trashing a put-back item is not confirmed")
    }

    // MARK: New Folder with Selection

    @Test func redoOfNewFolderWithSelectionBringsTheFolderBackFirst() async throws {
        let harness = try EngineHarness()
        let a = try harness.file("A/a.txt", "a")
        let b = try harness.file("A/b.txt", "b")
        let outcome = try await LocalizationOverride.withLanguage("en") {
            try await harness.run(NewFolderWithSelectionJob(items: [a, b], in: harness.url("A"), services: harness.services))
        }
        let record = try #require(outcome.undo)
        let undone = try await Self.undo(harness, record)
        #expect(harness.names("A") == ["a.txt", "b.txt"])
        #expect(harness.names("Trash") == ["New Folder With Items"])
        let redo = try #require(undone.undo)
        #expect(await Self.validate(harness, redo) == .ready)
        let redone = try await Self.undo(harness, redo)
        #expect(harness.names("A") == ["New Folder With Items"])
        #expect(harness.names("A/New Folder With Items") == ["a.txt", "b.txt"], "the items moved into the folder from the Trash")
        #expect(harness.names("Trash").isEmpty)
        #expect(harness.interaction.askedConflicts.isEmpty)
        // Undo after the redo empties and trashes the folder again.
        _ = try await Self.undo(harness, try #require(redone.undo))
        #expect(harness.names("A") == ["a.txt", "b.txt"])
        #expect(harness.names("Trash") == ["New Folder With Items"])
    }

    @Test func aContainerOnlyRecordTrashesTheEmptyFolder() async throws {
        let harness = try EngineHarness()
        let folder = try harness.folder("A/New Folder With Items")
        let record = UndoRecord(kind: .newFolderWithSelection, items: [], createdContainer: UndoRecord.ItemState(path: folder.path), date: Date())
        #expect(await Self.validate(harness, record) == .ready)
        _ = try await Self.undo(harness, record)
        #expect(harness.names("Trash") == ["New Folder With Items"])
    }

    @Test func aContainerWithOtherItemsStays() async throws {
        let harness = try EngineHarness()
        let folder = try harness.folder("A/New Folder With Items")
        try harness.file("A/New Folder With Items/added later.txt")
        let record = UndoRecord(kind: .newFolderWithSelection, items: [], createdContainer: UndoRecord.ItemState(path: folder.path), date: Date())
        _ = try await Self.undo(harness, record)
        #expect(harness.names("Trash").isEmpty, "only an empty folder goes to the Trash")
        let onlyStore = try EngineHarness()
        let other = try onlyStore.folder("A/New Folder With Items")
        try onlyStore.file("A/New Folder With Items/.DS_Store")
        _ = try await Self.undo(onlyStore, UndoRecord(kind: .newFolderWithSelection, items: [], createdContainer: UndoRecord.ItemState(path: other.path), date: Date()))
        #expect(onlyStore.names("Trash") == ["New Folder With Items"], ".DS_Store does not count")
    }

    // MARK: Disconnected volumes (DEVICES-G9)

    @Test(.enabled(if: DiskImage.isSupported)) func itemsOnADisconnectedVolume() async throws {
        let image = try await DiskImage.make(.apfs)
        let harness = try EngineHarness()
        try harness.file("A/a.txt", "a")
        let copy = TransferJob(mode: .copy, sources: [harness.url("A/a.txt")], destination: image.mountPoint, services: harness.services)
        let record = try #require(try await harness.run(copy).undo)
        #expect(!record.volumeUUIDs.isEmpty)
        try await image.detach()
        let validation = await Self.validate(harness, record)
        #expect(validation == .volumeDisconnected(name: "APFSIMG"))
        let message = texts { record.message(for: validation) }
        #expect(message.en == "Can’t undo “Copy”. The items are on “APFSIMG”, which isn’t connected. Connect the drive and try again, or skip this step to undo earlier actions.")
        try await image.attach()
        #expect(await Self.validate(harness, record) == .ready, "the entry works again once the drive is back")
        _ = try await Self.undo(harness, record)
        #expect(!FileManager.default.fileExists(atPath: image.url("a.txt").path))
    }

    @Test(.enabled(if: DiskImage.isSupported)) func itemsPartlyOnADisconnectedVolume() async throws {
        let image = try await DiskImage.make(.hfs)
        let harness = try EngineHarness()
        try harness.file("A/a.txt", "a")
        try harness.file("A/b.txt", "b")
        try harness.folder("B")
        let copy = TransferJob(mode: .copy, items: [TransferItem(source: harness.url("A/a.txt"), destinationFolder: image.mountPoint),
                                                     TransferItem(source: harness.url("A/b.txt"), destinationFolder: harness.url("B"))],
                               services: harness.services)
        let record = try #require(try await harness.run(copy).undo)
        try await image.detach()
        let validation = await Self.validate(harness, record)
        guard case .volumePartlyDisconnected(let name, let remaining) = validation else {
            Issue.record("expected a partly disconnected volume, got \(validation)")
            return
        }
        #expect(name == "HFSIMG")
        #expect(remaining.map { record.items[$0].after.state?.name } == ["b.txt"])
        let message = texts { record.message(for: validation) }
        #expect(message.en == "Some items are on “HFSIMG”, which isn’t connected.")
        _ = try await Self.undo(harness, record, only: remaining)
        #expect(harness.names("B").isEmpty)
    }

    // MARK: Metadata

    @Test func undoingAttributesAndTagsRestoresTheOldValues() async throws {
        let harness = try EngineHarness()
        let file = try harness.file("A/a.txt", "a")
        let both = UInt32(UF_HIDDEN | UF_IMMUTABLE)
        let change = AttributeChange(isHidden: true, isLocked: true)
        let attributes = try #require(try await harness.run(SetAttributesJob(items: [file], change: change, services: harness.services)).undo)
        #expect(harness.flags("A/a.txt") & both == both)
        #expect(attributes.kind == .setAttributes)
        #expect(await Self.validate(harness, attributes) == .ready)
        let undone = try await Self.undo(harness, attributes)
        #expect(harness.flags("A/a.txt") & both == 0)
        // Redo sets them again; undoing once more unlocks the file for the tag change.
        _ = try await Self.undo(harness, try #require(undone.undo))
        #expect(harness.flags("A/a.txt") & both == both)
        _ = try await Self.undo(harness, attributes)
        #expect(harness.flags("A/a.txt") & both == 0)
        let tags = try #require(try await harness.run(SetTagsJob(items: [file], operation: .set(["Red"]), services: harness.services)).undo)
        #expect(MetadataPreservationTests.tags(file) == ["Red"])
        _ = try await Self.undo(harness, tags)
        #expect(MetadataPreservationTests.tags(file).isEmpty)
    }

    /// A restorer whose jobs record the values and ask one question through the undo job.
    final class RecordingRestorer: UndoMetadataRestoring {
        struct Job: OperationJob {
            let values: [String: SettingValue]
            let url: URL
            let restorer: RecordingRestorer
            var kind: FileOperationKind { .writeProperties }
            var initialProgress: OperationProgress { OperationProgress(kind: .writeProperties, phase: .running, totalItems: 99, totalBytes: 0, startedAt: Date()) }
            var involvedVolumeURLs: [URL] { [url] }

            func run(in context: any OperationContext) async throws -> OperationOutcome {
                context.report(initialProgress)
                _ = try await context.ask(OperationQuestion(.copyWithoutProperties(name: url.lastPathComponent), items: [url]))
                restorer.restored.withLock { $0.append(values) }
                return OperationOutcome(affectedItems: [url])
            }
        }

        let restored = Mutex<[[String: SettingValue]]>([])

        func restorationJob(for values: [String: SettingValue], at url: URL) -> (any OperationJob)? {
            values["rating"] == nil ? nil : Job(values: values, url: url, restorer: self)
        }
    }

    @Test func otherMetadataIsRestoredByTheInjectedRestorersJob() async throws {
        let harness = try EngineHarness()
        let file = try harness.file("A/a.txt")
        let state = UndoRecord.ItemState(path: file.path)
        let record = UndoRecord(kind: .writeProperties, items: [UndoRecord.Item(
            before: .path(state), after: .path(state),
            metadataBefore: ["rating": .int(3), AttributeChange.Key.isHidden: .bool(true)], metadataAfter: ["rating": .int(5), AttributeChange.Key.isHidden: .bool(false)]
        )], date: Date())
        let failed = try await Self.undo(harness, record)
        #expect(failed.failures.first?.error.kind == .unsupported, "without a restorer the step fails visibly")
        let restorer = RecordingRestorer()
        harness.rebuild { $0.metadataRestorer = restorer }
        harness.interaction.answer(["copyWithoutProperties": .copyWithoutProperties])
        let recorder = UpdateRecorder(harness.engine.updates())
        let id = await harness.submit(UndoExecutor(services: harness.services).job(for: record))
        let outcome = try await harness.outcome(of: id)
        #expect(outcome.failures.isEmpty)
        #expect(restorer.restored.withLock { $0 } == [["rating": .int(3)]], "the restorer gets only the values the undo doesn't write itself")
        #expect(harness.flags("A/a.txt") & UInt32(UF_HIDDEN) != 0, "the attribute was restored directly")
        #expect(harness.interaction.askedQuestions.count == 1, "the nested job asks through the undo job")
        try await eventually(timeout: .seconds(30)) { recorder.phases(of: id).last == .finished }
        #expect(!recorder.progress(of: id).contains { $0.totalItems == 99 }, "the nested job's progress stays hidden")
        // Redo hands the values after the change to the restorer.
        _ = try await Self.undo(harness, try #require(outcome.undo))
        #expect(restorer.restored.withLock { $0.last } == ["rating": .int(5)])
        #expect(harness.flags("A/a.txt") & UInt32(UF_HIDDEN) == 0)
    }

    @Test func tagUndoValuesDoNotCollideWithPropertyWriterTags() async throws {
        #expect(AttributeChange.Key.tags != "tags", "the PropertyWriter's \"tags\" values carry colors")
        let harness = try EngineHarness()
        let file = try harness.file("A/a.txt")
        try harness.directory.setLocked("A/a.txt")
        defer { try? harness.directory.setLocked("A/a.txt", false) }
        let state = UndoRecord.ItemState(path: file.path)
        let record = UndoRecord(kind: .setTags, items: [UndoRecord.Item(before: .path(state), after: .path(state),
                                                                        metadataBefore: [AttributeChange.Key.tags: .array([.string("Blue")])])], date: Date())
        let outcome = try await Self.undo(harness, record)
        #expect(outcome.failures.isEmpty)
        #expect(MetadataPreservationTests.tags(file) == ["Blue"], "a locked item gets its tags back")
        #expect(harness.flags("A/a.txt") & UInt32(UF_IMMUTABLE) != 0, "and stays locked")
    }

    // MARK: Drop boxes (NAV-G025)

    @Test func anUndoBlockedInADropBoxSaysSo() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/a.txt", "a")
        try harness.folder("Box")
        let record = try #require(try await harness.copy(["A/a.txt"], to: "Box").undo)
        try harness.directory.setPermissions("Box", 0o333)
        defer { try? harness.directory.setPermissions("Box", 0o755) }
        // A real drop box belongs to another user; the kernel's refusal is injected.
        harness.hooks.inject(EACCES, into: .trash, times: 1)
        let outcome = try await Self.undo(harness, record)
        let failure = try #require(harness.interaction.askedFailures.first)
        #expect(failure.context?.special == .undoInDropBox)
        let presentation = texts { FailurePresentation(failure) }
        #expect(presentation.en.message == "Can’t undo because the items are in a drop box.")
        #expect(presentation.de.message == "Widerrufen nicht möglich, da sich die Objekte in einem Briefkasten befinden.")
        #expect(presentation.en.buttons == [.ok])
        #expect(outcome.skippedItems == [harness.url("Box/a.txt")])
    }

    @Test func accessDeniedInAnOrdinaryFolderIsNotADropBox() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/a.txt", "a")
        try harness.folder("B")
        let record = try #require(try await harness.copy(["A/a.txt"], to: "B").undo)
        harness.hooks.inject(EACCES, into: .trash, times: 1)
        _ = try await Self.undo(harness, record)
        let failure = try #require(harness.interaction.askedFailures.first)
        #expect(failure.context?.special == nil)
        #expect(failure.error.kind == .accessDenied)
    }

    // MARK: Jobs

    @Test func undoJobKindsFollowTheirSteps() throws {
        let harness = try EngineHarness()
        let services = harness.services
        let a = UndoRecord.ItemState(path: "/tmp/undo-kinds/a")
        let c = UndoRecord.ItemState(path: "/tmp/undo-kinds/c")
        let moved = UndoRecord.ItemState(path: "/tmp/undo-kinds/b/a")
        func kind(_ record: UndoRecord) -> FileOperationKind { UndoJob(record: record, services: services).kind }
        #expect(kind(UndoRecord(kind: .rename, items: [.init(before: .path(a), after: .path(c))], date: Date())) == .rename)
        #expect(kind(UndoRecord(kind: .batchRename, items: [.init(before: .path(a), after: .path(c))], date: Date())) == .batchRename)
        #expect(kind(UndoRecord(kind: .move, items: [.init(before: .path(a), after: .path(moved))], date: Date())) == .move)
        #expect(kind(UndoRecord(kind: .copy, items: [.init(before: .absent, after: .path(moved))], date: Date())) == .moveToTrash)
        #expect(kind(UndoRecord(kind: .moveToTrash, items: [.init(before: .path(a), after: .trash(moved))], date: Date())) == .restoreFromTrash)
        #expect(kind(UndoRecord(kind: .setTags, items: [.init(before: .path(a), after: .path(a), metadataBefore: [:])], date: Date())) == .setTags)
        let partial = UndoJob(record: UndoRecord(kind: .copy, items: [.init(before: .absent, after: .path(moved)), .init(before: .absent, after: .path(a))], date: Date()),
                              onlyItems: [1, 7], services: services)
        #expect(partial.effectiveRecord.items == [.init(before: .absent, after: .path(a))], "out-of-range indices are ignored")
        #expect(partial.initialProgress.totalItems == 1)
    }

    @Test func stepsRunInTheirOrder() {
        let a = UndoRecord.ItemState(path: "/a")
        let steps: [UndoRecord.InverseStep] = [
            .trashFolderIfEmpty(a), .putBack(fromTrash: a, to: a), .moveToTrash(a, confirmIfModified: true), .move(from: a, to: a), .rename(from: a, to: a),
        ]
        #expect(UndoWorker.ordered(steps) == Array(steps.reversed()), "items leave their places before originals come back (OPS-G007)")
        let folder = UndoRecord.ItemState(path: "/x/Folder")
        let inside = UndoRecord.ItemState(path: "/x/Folder/a")
        let containers = UndoWorker.containerPutBacks([.move(from: a, to: inside), .putBack(fromTrash: a, to: folder), .putBack(fromTrash: a, to: inside)])
        #expect(containers.map(\.1) == [folder], "only the folder that items move into comes back first")
    }
}
