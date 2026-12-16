import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// The one confirmation per delete operation (D-10, OPS-076, OPS-077, OPS-067, DEVICES-G6) and
/// the cloud warnings in the plan (MAC-G042).
@Suite(.timeLimit(.minutes(3)))
struct DeletePlannerTests {
    // MARK: Confirmations

    @Test func plansCanBeBuiltWithoutThePlanner() throws {
        // The model builds the plans of its delete requests itself (DeleteRequestPlan).
        let harness = try EngineHarness()
        let file = try harness.file("A/a.txt")
        let trash = DeletePlan(trashItems: [file])
        #expect(trash.registersUndo && trash.confirmation == nil && trash.removableDriveTipVolumeName == nil)
        #expect(trash.job(services: harness.services) is MoveToTrashJob)
        let confirmation = DeleteConfirmation(kind: .deletePermanently, names: ["a.txt"])
        let permanent = DeletePlan(immediateItems: [file], confirmation: confirmation, removableDriveTipVolumeName: "KINGSTON")
        #expect(!permanent.registersUndo)
        #expect(permanent.confirmation == confirmation && permanent.removableDriveTipVolumeName == "KINGSTON")
        #expect(permanent.job(services: harness.services) is DeletePermanentlyJob)
    }

    @Test func moveToTrashAsksOnlyWithTheSetting() async throws {
        let harness = try EngineHarness()
        let file = try harness.file("A/a.txt")
        let plain = await DeletePlanner.plan([file], permanently: false, settings: AppSettings(), services: harness.services)
        #expect(plain.confirmation == nil, "files.confirmTrash is off by default (D-10)")
        #expect(plain.trashItems == [file] && plain.immediateItems.isEmpty)
        #expect(plain.registersUndo)
        #expect(plain.job(services: harness.services) is MoveToTrashJob)
        let confirming = await DeletePlanner.plan([file, try harness.file("A/b.txt")], permanently: false,
                                                  settings: settings { $0.files.confirmTrash = true }, services: harness.services)
        let confirmation = try #require(confirming.confirmation)
        let text = texts { (confirmation.message, confirmation.confirmTitle, confirmation.cancelTitle) }
        #expect(text.en.0 == "Are you sure you want to move these 2 items to the Trash?")
        #expect(text.de.0 == "Möchtest du diese 2 Objekte wirklich in den Papierkorb legen?")
        #expect(text.en.1 == "Move to Trash" && text.de.1 == "In den Papierkorb legen")
        #expect(text.en.2 == "Cancel" && text.de.2 == "Abbrechen")
        #expect(!confirmation.isDestructive && !confirmation.cancelIsDefault, "Move to Trash is the default button")
        #expect(confirmation.informativeText == nil)
        let one = DeleteConfirmation(kind: .moveToTrash, names: ["a.txt"])
        #expect(texts { one.message }.en == "Are you sure you want to move “a.txt” to the Trash?")
    }

    @Test func deletePermanentlyAlwaysAsks() async throws {
        let harness = try EngineHarness()
        let file = try harness.file("A/a.txt")
        harness.openFiles.setUsing(file, "Preview")
        let plan = await DeletePlanner.plan([file], permanently: true, settings: AppSettings(), services: harness.services)
        #expect(plan.trashItems.isEmpty && plan.immediateItems == [file])
        #expect(!plan.registersUndo)
        #expect(plan.job(services: harness.services) is DeletePermanentlyJob)
        let confirmation = try #require(plan.confirmation)
        let text = texts { (confirmation.message, confirmation.informativeText, confirmation.confirmTitle) }
        #expect(text.en.0 == "Are you sure you want to permanently delete “a.txt”?")
        #expect(text.de.0 == "Möchtest du „a.txt“ wirklich endgültig löschen?")
        #expect(text.en.1 == "You can’t undo this action. “a.txt” is open in Preview.")
        #expect(text.de.1 == "Du kannst diese Aktion nicht widerrufen. „a.txt“ ist in Preview geöffnet.")
        #expect(text.en.2 == "Delete" && text.de.2 == "Löschen")
        #expect(confirmation.isDestructive && confirmation.cancelIsDefault, "Cancel is the default (D-10)")
        #expect(!confirmation.offersSuppression)
        let many = DeleteConfirmation(kind: .deletePermanently, names: ["a", "b", "c"])
        #expect(texts { many.message }.en == "Are you sure you want to permanently delete these 3 items?")
    }

    @Test func removableDrivesDeleteImmediatelyAndShowTheTipOtherwise() async throws {
        let harness = try EngineHarness(settings: settings { $0.files.trashRemovableDrives = .deleteImmediately })
        harness.rebuild { $0.driveClassifier = ClosureDriveClassifier { _ in true } }
        let file = try harness.file("A/a.txt")
        let immediate = await DeletePlanner.plan([file], permanently: false, settings: harness.settings, services: harness.services)
        #expect(immediate.immediateItems == [file])
        #expect(immediate.confirmation?.kind == .deletePermanently, "the permanent-delete confirmation, even without files.confirmTrash")
        let moving = await DeletePlanner.plan([file], permanently: false, settings: AppSettings(), services: harness.services)
        #expect(moving.trashItems == [file])
        let volume = try harness.services.volumes.capability(for: harness.url("A"))
        #expect(moving.removableDriveTipVolumeName == volume.name)
        let tip = texts { DeletePlanner.removableDriveTip(volumeName: "KINGSTON") }
        #expect(tip.en == "Items deleted from “KINGSTON” stay on the drive until you empty the Trash.")
        #expect(tip.de == "Objekte, die du von „KINGSTON“ löschst, bleiben auf dem Laufwerk, bis du den Papierkorb entleerst.")
        let dismissed = await DeletePlanner.plan([file], permanently: false, settings: AppSettings(), services: harness.services,
                                                 dismissedTipVolumes: [volume.uuid ?? ""])
        #expect(dismissed.removableDriveTipVolumeName == nil, "the tip appears only until it is dismissed")
    }

    // MARK: Cloud warnings in the plan (MAC-G042)

    @Test func aCloudWarningReplacesTheGenericConfirmation() async throws {
        let harness = try EngineHarness()
        let file = try harness.file("Cloud/a.txt")
        harness.ubiquity.set(UbiquityInfo(isInICloudDrive: true), for: file)
        let plan = await DeletePlanner.plan([file], permanently: false, settings: settings { $0.files.confirmTrash = true }, services: harness.services)
        let confirmation = try #require(plan.confirmation)
        guard case .cloud(let warning) = confirmation.kind else {
            Issue.record("expected the iCloud warning")
            return
        }
        #expect(warning.kind == .moveToTrash)
        let text = texts { (confirmation.title, confirmation.message) }
        #expect(text.en.0 == "Delete “a.txt” from iCloud Drive?")
        #expect(text.de.0 == "„a.txt“ aus iCloud Drive löschen?")
        #expect(text.en.1 == "It will be moved to the Trash on this Mac and deleted from iCloud Drive and your other devices. You can recover it from the Trash for 30 days.")
        #expect(confirmation.isDestructive && confirmation.offersSuppression)
        #expect(texts { confirmation.confirmTitle }.en == "Delete")
        let off = await DeletePlanner.plan([file], permanently: false, settings: settings { $0.files.iCloudWarnBeforeRemoving = false }, services: harness.services)
        #expect(off.confirmation == nil)
    }

    @Test func permanentDeletesOfICloudItemsAlwaysWarn() async throws {
        let harness = try EngineHarness()
        let file = try harness.file("Cloud/a.txt")
        harness.ubiquity.set(UbiquityInfo(isInICloudDrive: true), for: file)
        let plan = await DeletePlanner.plan([file], permanently: true, settings: settings { $0.files.iCloudWarnBeforeRemoving = false }, services: harness.services)
        guard case .cloud(let warning)? = plan.confirmation?.kind else {
            Issue.record("expected the iCloud warning")
            return
        }
        #expect(warning.kind == .deletePermanently)
        #expect(!warning.isSuppressible, "no Don't ask again (D-10)")
        let text = texts { warning.message }
        #expect(text.en == "It will be deleted immediately from iCloud Drive and all your devices. You can’t undo this action.")
        #expect(text.de == "Das Objekt wird sofort aus iCloud Drive und von allen deinen Geräten gelöscht. Du kannst diese Aktion nicht widerrufen.")
    }

    @Test func aMoveToTrashJobAsksTheCloudWarningItself() async throws {
        let harness = try EngineHarness()
        let file = try harness.file("Cloud/a.txt")
        harness.ubiquity.set(UbiquityInfo(isInICloudDrive: true), for: file)
        harness.interaction.answer(["cloudRemoval": .cancel])
        let outcome = try await harness.run(MoveToTrashJob(items: [file], services: harness.services))
        #expect(outcome.wasCancelled)
        #expect(harness.exists("Cloud/a.txt"), "Cancel leaves the file in place")
        harness.interaction.answer(["cloudRemoval": .delete])
        _ = try await harness.run(MoveToTrashJob(items: [file], services: harness.services))
        #expect(!harness.exists("Cloud/a.txt"))
        #expect(harness.interaction.askedQuestions.count == 2, "one dialog per operation")
    }
}
