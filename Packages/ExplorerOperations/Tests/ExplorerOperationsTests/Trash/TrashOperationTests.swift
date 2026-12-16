import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Move to Trash, Delete Permanently, items that can't go to the Trash, locked items and the
/// delete policy of volumes (OPS-075 … OPS-081, DEV-095, DEVICES-G6).
@Suite(.timeLimit(.minutes(3)))
struct TrashOperationTests {
    // MARK: Move to Trash (OPS-075, DEV-095)

    @Test func movingToTheTrashRecordsEveryItemAndIsUndoable() async throws {
        let harness = try EngineHarness()
        try harness.file("A/a.txt", "a")
        try harness.file("A/F/inner.txt", "i")
        let outcome = try await harness.run(MoveToTrashJob(items: [harness.url("A/a.txt"), harness.url("A/F")], services: harness.services))
        #expect(harness.names("A").isEmpty)
        #expect(harness.names("Trash").sorted() == ["F", "a.txt"])
        #expect(outcome.affectedItems.map(\.lastPathComponent).sorted() == ["F", "a.txt"])
        let records = harness.ledger.records
        #expect(records.count == 2)
        let file = try #require(records.first { $0.originalName == "a.txt" })
        let volume = try harness.services.volumes.capability(for: harness.url("A"))
        #expect(file.originalVolumeUUID == volume.uuid)
        #expect(file.trashVolumeUUID == volume.uuid)
        #expect(!file.originalPath.hasPrefix("/"), "volume-relative")
        #expect(file.originalAbsolutePath(volumeRoot: volume.rootPath) == TrashLedger.canonicalPath(harness.url("A/a.txt").path))
        #expect(file.size == 1)
        #expect(!file.isDirectory)
        #expect(records.first { $0.originalName == "F" }?.isDirectory == true)
        #expect(records.first { $0.originalName == "F" }?.size == 1, "folders record their summed size")
        #expect(abs(file.dateDeleted.timeIntervalSinceNow) < 60)
        #expect(harness.ledger.volumeName(forUUID: file.originalVolumeUUID) == volume.name)
        let note = try #require(outcome.notes.first)
        let text = texts { note.text }
        #expect(text.en == "2 items moved to the Trash" && text.de == "2 Objekte in den Papierkorb gelegt")
        // Undo puts them back and removes the records.
        let undo = try #require(outcome.undo)
        #expect(undo.kind == .moveToTrash)
        #expect(await UndoExecutor(services: harness.services).validate(undo) == .ready)
        _ = try await harness.run(UndoExecutor(services: harness.services).job(for: undo))
        #expect(harness.names("A") == ["F", "a.txt"])
        #expect(harness.contents("A/F/inner.txt") == "i")
        #expect(harness.ledger.records.isEmpty, "restored items leave the ledger")
        #expect(harness.names("Trash").isEmpty)
    }

    @Test func twoHundredItemsGetTwoHundredRecords() async throws {
        let harness = try EngineHarness()
        let items = try (0..<200).map { try harness.file("A/f\($0).txt", "\($0)") }
        let outcome = try await harness.run(MoveToTrashJob(items: items, services: harness.services))
        #expect(harness.ledger.records.count == 200)
        #expect(Set(harness.ledger.records.map(\.originalName)).count == 200)
        // The ledger file on disk holds them too (written in batches, race-free).
        let reloaded = TrashLedger(fileURL: harness.ledger.fileURL)
        #expect(reloaded.records.count == 200)
        let text = texts { outcome.notes.first?.text }
        #expect(text.en == "200 items moved to the Trash")
        #expect(text.de == "200 Objekte in den Papierkorb gelegt")
    }

    @Test(.enabled(if: DiskImage.isSupported)) func itemsGoToTheTrashOfTheirOwnVolume() async throws {
        let image = try await DiskImage.make(.hfs)
        let manager = FileManager()
        // Only when the system puts this image's Trash on the image itself (never the user's).
        guard let trash = try? manager.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: image.mountPoint, create: true),
              trash.standardizedFileURL.path.hasPrefix(image.mountPoint.standardizedFileURL.path) else { return }
        let harness = try EngineHarness(trash: SystemTrash())
        let file = try image.file("doc.txt", "d")
        let outcome = try await harness.run(MoveToTrashJob(items: [file], services: harness.services))
        let trashed = try #require(outcome.affectedItems.first)
        #expect(trashed.resolvingSymlinksInPath().path.hasPrefix(image.mountPoint.resolvingSymlinksInPath().path + "/.Trashes/\(getuid())/"))
        let record = try #require(harness.ledger.records.first)
        #expect(record.trashedPath.hasPrefix(".Trashes/\(getuid())/"))
        #expect(record.originalPath == "doc.txt")
        #expect(SystemTrash().trashFolders(onVolumeOf: image.mountPoint).map(\.path).contains { $0.hasPrefix(image.mountPoint.path) })
    }

    @Test func aLockedItemAsksAndStaysLockedInTheTrash() async throws {
        let harness = try EngineHarness()
        try harness.file("A/locked.txt", "l")
        try harness.directory.setLocked("A/locked.txt")
        harness.interaction.answer(["lockedItem": .continue])
        _ = try await harness.run(MoveToTrashJob(items: [harness.url("A/locked.txt")], services: harness.services))
        let question = try #require(harness.interaction.askedQuestions.first)
        let text = texts { question.message }
        #expect(text.en == "“locked.txt” is locked. Do you want to move it to the Trash anyway?")
        #expect(text.de == "„locked.txt“ ist geschützt. Möchtest du es trotzdem in den Papierkorb legen?")
        #expect(question.offersApplyToAll)
        #expect(harness.names("Trash") == ["locked.txt"])
        #expect(harness.flags("Trash/locked.txt") & UInt32(UF_IMMUTABLE) != 0)
    }

    @Test func stopKeepsTheLockedItemInPlace() async throws {
        let harness = try EngineHarness()
        try harness.file("A/locked.txt", "l")
        try harness.directory.setLocked("A/locked.txt")
        harness.interaction.answer(["lockedItem": .stop])
        let outcome = try await harness.run(MoveToTrashJob(items: [harness.url("A/locked.txt")], services: harness.services))
        #expect(harness.exists("A/locked.txt"))
        #expect(harness.flags("A/locked.txt") & UInt32(UF_IMMUTABLE) != 0)
        #expect(outcome.undo == nil)
        #expect(outcome.skippedItems.count == 1)
    }

    @Test func aMissingItemIsReported() async throws {
        let harness = try EngineHarness()
        try harness.file("A/there.txt")
        let outcome = try await harness.run(MoveToTrashJob(items: [harness.url("A/gone.txt"), harness.url("A/there.txt")], services: harness.services))
        #expect(harness.interaction.askedFailures.first?.error.kind == .notFound)
        #expect(harness.names("Trash") == ["there.txt"])
        #expect(outcome.skippedItems.map(\.lastPathComponent) == ["gone.txt"])
    }

    @Test func cancellingATrashJobKeepsTrashedItemsUndoable() async throws {
        let harness = try EngineHarness()
        let items = try ["a", "b", "c"].map { try harness.file("A/\($0).txt") }
        let gate = BlockingGate()
        harness.hooks.before(.trash, matching: "b.txt") { _ in gate.arriveAndWait() }
        let id = await harness.submit(MoveToTrashJob(items: items, services: harness.services))
        try await eventually(timeout: .seconds(30)) { gate.hasArrived }
        await harness.engine.cancel(id)
        gate.open()
        let outcome = try await harness.outcome(of: id)
        #expect(outcome.wasCancelled)
        #expect(harness.exists("A/c.txt"))
        let undo = try #require(outcome.undo)
        #expect(undo.items.count == harness.names("Trash").count)
    }

    // MARK: Volumes without a Trash (OPS-078)

    @Test func itemsThatCantGoToTheTrashCanBeDeletedImmediately() async throws {
        let harness = try EngineHarness(unavailableTrash: { $0.lastPathComponent != "normal.txt" })
        try harness.file("A/a.txt", "a")
        try harness.file("A/b.txt", "b")
        try harness.file("A/normal.txt", "n")
        harness.interaction.onQuestion { question in
            guard case .trashUnavailable = question.kind else { return OperationAnswer(question.safeChoice) }
            return OperationAnswer(.delete, appliesToAll: true)
        }
        let outcome = try await harness.run(MoveToTrashJob(items: ["a", "b", "normal"].map { harness.url("A/\($0).txt") }, services: harness.services))
        #expect(harness.names("A").isEmpty)
        #expect(harness.names("Trash") == ["normal.txt"])
        #expect(harness.interaction.askedQuestions.count == 1, "Do this for all current items")
        let question = try #require(harness.interaction.askedQuestions.first)
        let text = texts { (question.message, question.informativeText) }
        #expect(text.en.0 == "“a.txt” can’t be moved to the Trash. Do you want to delete it immediately?")
        #expect(text.de.0 == "„a.txt“ kann nicht in den Papierkorb gelegt werden. Möchtest du es sofort löschen?")
        #expect(text.en.1 == "You can’t undo this action.")
        #expect(question.choices == [.delete, .skip, .cancel])
        #expect(question.defaultChoice == .cancel)
        #expect(OperationChoice.delete.isDestructive)
        #expect(outcome.undo?.items.count == 1, "only the trashed item is undoable")
    }

    @Test func cancelLeavesItemsThatCantGoToTheTrash() async throws {
        let harness = try EngineHarness(unavailableTrash: { _ in true })
        try harness.file("A/a.txt", "a")
        harness.interaction.answer(["trashUnavailable": .cancel])
        let outcome = try await harness.run(MoveToTrashJob(items: [harness.url("A/a.txt")], services: harness.services))
        #expect(outcome.wasCancelled)
        #expect(harness.exists("A/a.txt"))
        #expect(outcome.undo == nil)
    }

    @Test func systemTrashErrorsMapToTrashUnavailable() {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
        let unsupported = SystemTrash.map(NSError(domain: NSCocoaErrorDomain, code: NSFeatureUnsupportedError), url: url.appending(component: "x"))
        #expect(unsupported.kind == .trashUnavailable)
        let posix = SystemTrash.map(NSError(domain: NSPOSIXErrorDomain, code: Int(ENOTSUP)), url: url.appending(component: "x"))
        #expect(posix.kind == .trashUnavailable)
        let other = SystemTrash.map(NSError(domain: NSPOSIXErrorDomain, code: Int(ENOENT)), url: url.appending(component: "x"))
        #expect(other.kind == .notFound)
    }

    // MARK: Delete Permanently (OPS-076, OPS-080, OPS-081)

    @Test func deletePermanentlyDiscoversThenDeletesEverything() async throws {
        let harness = try EngineHarness()
        for index in 0..<30 { try harness.file("A/T/f\(index).txt") }
        try harness.file("A/T/Sub/.hidden", "h")
        try harness.file("A/single.txt")
        let recorder = UpdateRecorder(harness.engine.updates())
        let id = await harness.submit(DeletePermanentlyJob(items: [harness.url("A/T"), harness.url("A/single.txt")], services: harness.services))
        let outcome = try await harness.outcome(of: id)
        #expect(harness.names("A").isEmpty)
        #expect(harness.names("Trash").isEmpty, "never through the Trash")
        #expect(outcome.undo == nil, "not undoable")
        #expect(outcome.affectedItems.count == 2)
        try await eventually(timeout: .seconds(30)) { recorder.all.contains { if case .finished = $0 { return true }; return false } }
        #expect(recorder.progress(of: id).contains { $0.totalItems == 34 }, "the totals are published at once")
        let final = try #require(await harness.engine.progress(of: id))
        #expect(final.totalItems == 34, "30 files, Sub, .hidden, T and single.txt")
        #expect(recorder.phases(of: id).first == .discovering)
        let headline = texts { final.headline }
        #expect(headline.en == "Deleting 34 items")
    }

    @Test func cancellingAPermanentDeleteLeavesTheRestIntact() async throws {
        let harness = try EngineHarness()
        try harness.file("A/a.txt")
        try harness.file("A/b.txt")
        try harness.file("A/c.txt")
        let gate = BlockingGate()
        harness.hooks.before(.unlink, matching: "b.txt") { _ in gate.arriveAndWait() }
        let id = await harness.submit(DeletePermanentlyJob(items: ["a", "b", "c"].map { harness.url("A/\($0).txt") }, services: harness.services))
        try await eventually(timeout: .seconds(30)) { gate.hasArrived }
        await harness.engine.cancel(id)
        gate.open()
        #expect(try await harness.outcome(of: id).wasCancelled)
        #expect(harness.exists("A/c.txt"))
        #expect(!harness.exists("A/a.txt"))
    }

    @Test func lockedItemsAreAskedAboutBeforeDeleting() async throws {
        let harness = try EngineHarness()
        try harness.file("A/T/locked.txt", "l")
        try harness.directory.setLocked("A/T/locked.txt")
        harness.interaction.answer(["lockedItem": .continue])
        _ = try await harness.run(DeletePermanentlyJob(items: [harness.url("A/T")], services: harness.services))
        let text = texts { harness.interaction.askedQuestions.first?.message }
        #expect(text.en == "“T” is locked. Do you want to delete it anyway?")
        #expect(!harness.exists("A/T"))
        let stop = try EngineHarness()
        try stop.file("A/locked.txt", "l")
        try stop.directory.setLocked("A/locked.txt")
        stop.interaction.answer(["lockedItem": .stop])
        _ = try await stop.run(DeletePermanentlyJob(items: [stop.url("A/locked.txt")], services: stop.services))
        #expect(stop.exists("A/locked.txt"))
    }

    // MARK: Delete policy (DEVICES-G6, DEV-101)

    @Test func removableDrivesCanDeleteImmediately() async throws {
        let harness = try EngineHarness(settings: settings { $0.files.trashRemovableDrives = .deleteImmediately })
        harness.rebuild { $0.driveClassifier = ClosureDriveClassifier { _ in true } }
        try harness.file("A/a.txt")
        harness.interaction.answer(["deleteImmediately": .delete])
        let outcome = try await harness.run(MoveToTrashJob(items: [harness.url("A/a.txt")], services: harness.services))
        #expect(!harness.exists("A/a.txt"))
        #expect(harness.names("Trash").isEmpty)
        #expect(outcome.undo == nil, "no undo is registered")
        let question = try #require(harness.interaction.askedQuestions.first)
        let text = texts { question.message }
        #expect(text.en == "Are you sure you want to permanently delete “a.txt”?")
        #expect(question.choices == [.delete, .cancel])
    }

    @Test func aPerVolumeOverrideWinsOverTheDriveClass() async throws {
        let directory = try TemporaryDirectory()
        let volumes = VolumeCapabilities()
        let uuid = try #require(try volumes.capability(for: directory.url).uuid)
        let harness = try EngineHarness(settings: settings {
            $0.files.trashRemovableDrives = .deleteImmediately
            $0.files.trashRemoveImmediately = [uuid: false]
        })
        harness.rebuild { $0.driveClassifier = ClosureDriveClassifier { _ in true } }
        try harness.file("A/a.txt")
        _ = try await harness.run(MoveToTrashJob(items: [harness.url("A/a.txt")], services: harness.services))
        #expect(harness.names("Trash") == ["a.txt"])
        let immediately = try EngineHarness(settings: settings { $0.files.trashRemoveImmediately = [uuid: true] })
        try immediately.file("A/a.txt")
        immediately.interaction.answer(["deleteImmediately": .delete])
        _ = try await immediately.run(MoveToTrashJob(items: [immediately.url("A/a.txt")], services: immediately.services))
        #expect(immediately.names("Trash").isEmpty && !immediately.exists("A/a.txt"))
    }

    @Test func aConfirmedPlanDoesNotAskAgain() async throws {
        let harness = try EngineHarness(settings: settings { $0.files.trashRemovableDrives = .deleteImmediately })
        harness.rebuild { $0.driveClassifier = ClosureDriveClassifier { _ in true } }
        try harness.file("A/a.txt")
        let plan = await DeletePlanner.plan([harness.url("A/a.txt")], permanently: false, settings: harness.settings, services: harness.services)
        #expect(plan.immediateItems.count == 1)
        #expect(!plan.registersUndo)
        #expect(plan.confirmation?.kind == .deletePermanently)
        _ = try await harness.run(plan.job(services: harness.services))
        #expect(harness.interaction.askedQuestions.isEmpty)
        #expect(!harness.exists("A/a.txt"))
    }

    @Test func removableDriveClassification() {
        #expect(!DiskArbitrationDriveClassifier.classify(mediaRemovable: true, deviceProtocol: "Virtual Interface", deviceModel: "Disk Image"))
        #expect(DiskArbitrationDriveClassifier.classify(mediaRemovable: false, deviceProtocol: "Secure Digital", deviceModel: "SD Card Reader"))
        #expect(DiskArbitrationDriveClassifier.classify(mediaRemovable: true, deviceProtocol: "USB", deviceModel: "Cruzer"))
        #expect(!DiskArbitrationDriveClassifier.classify(mediaRemovable: false, deviceProtocol: "USB", deviceModel: "Portable SSD"))
        let network = VolumeCapability(mountPoint: "/Volumes/S", device: 1, name: "S", fileSystemType: "smbfs", isRemovable: true)
        #expect(!DiskArbitrationDriveClassifier().isRemovableDrive(network))
    }

    @Test(.enabled(if: DiskImage.isSupported)) func aDiskImageIsNoRemovableDrive() async throws {
        let image = try await DiskImage.make(.fat32)
        let capability = try VolumeCapabilities().capability(for: image.mountPoint)
        #expect(!DiskArbitrationDriveClassifier().isRemovableDrive(capability))
    }
}
