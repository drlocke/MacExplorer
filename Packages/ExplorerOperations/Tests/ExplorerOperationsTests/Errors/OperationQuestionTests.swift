import ExplorerCore
import Foundation
import Testing
@testable import ExplorerOperations

/// The questions of running jobs: buttons, defaults, safe answers and texts (OPS-078, OPS-081,
/// OPS-118, OPS-G015 … OPS-G017, OPS-054, OPS-073, DEV-013, DEV-055, OPS-101, OPS-109, OPS-G032,
/// OPS-G033, MAC-G041 … MAC-G044).
struct OperationQuestionTests {
    typealias Kind = OperationQuestion.Kind

    static func text(_ kind: Kind, _ language: String) -> (String?, String, String?) {
        LocalizationOverride.withLanguage(language) {
            let question = OperationQuestion(kind)
            return (question.title, question.message, question.informativeText)
        }
    }

    @Test func lockedItemQuestions() {
        #expect(Self.text(.lockedItem(name: "a.txt", action: .trash), "en").1 == "“a.txt” is locked. Do you want to move it to the Trash anyway?")
        #expect(Self.text(.lockedItem(name: "a.txt", action: .trash), "de").1 == "„a.txt“ ist geschützt. Möchtest du es trotzdem in den Papierkorb legen?")
        #expect(Self.text(.lockedItem(name: "a.txt", action: .rename), "en").1 == "“a.txt” is locked. Do you want to rename it anyway?")
        #expect(Self.text(.lockedItem(name: "a.txt", action: .move), "de").1 == "„a.txt“ ist geschützt. Möchtest du es trotzdem bewegen?")
        #expect(Self.text(.lockedItem(name: "a.txt", action: .delete), "en").1 == "“a.txt” is locked. Do you want to delete it anyway?")
        let question = OperationQuestion(.lockedItem(name: "a.txt", action: .trash))
        #expect(question.choices == [.continue, .stop])
        #expect(question.defaultChoice == .continue)
        #expect(question.safeChoice == .stop)
        #expect(question.offersApplyToAll)
        #expect(Self.text(.lockedItemsInTrash(count: 3), "de").1 == "Einige Objekte sind geschützt. Trotzdem löschen?")
    }

    @Test func trashUnavailableAndImmediateDeletes() {
        let one = OperationQuestion(.trashUnavailable(names: ["a.txt"], count: 1))
        #expect(one.choices == [.delete, .skip, .cancel])
        #expect(one.defaultChoice == .cancel)
        #expect(one.offersApplyToAll)
        #expect(Self.text(one.kind, "en").1 == "“a.txt” can’t be moved to the Trash. Do you want to delete it immediately?")
        #expect(Self.text(one.kind, "en").2 == "You can’t undo this action.")
        #expect(Self.text(.trashUnavailable(names: ["a", "b", "c"], count: 3), "de").1 == "Diese 3 Objekte können nicht in den Papierkorb gelegt werden. Möchtest du sie sofort löschen?")
        #expect(Self.text(.deleteImmediately(names: ["a.txt"], count: 1), "de").1 == "Möchtest du „a.txt“ wirklich endgültig löschen?")
        #expect(OperationChoice.delete.isDestructive)
    }

    @Test func busyItemsListFiveNamesAndMore() {
        let names = (1...7).map { "file\($0).crdownload" }
        let en = Self.text(.busyItems(names: Array(names.prefix(5)), count: 7), "en")
        #expect(en.1 == "7 items are still being downloaded or written.")
        #expect(en.2?.components(separatedBy: "\n").count == 6)
        #expect(en.2?.hasSuffix("and 2 more") == true)
        let de = Self.text(.busyItems(names: ["a"], count: 1), "de")
        #expect(de.1 == "1 Objekt wird noch geladen oder geschrieben.")
        let question = OperationQuestion(.busyItems(names: names, count: 7))
        #expect(question.choices == [.waitAndCopy, .copyAnyway, .skipThese])
        #expect(question.defaultChoice == .waitAndCopy)
        #expect(LocalizationOverride.withLanguage("de") { OperationQuestion.nameList(["a", "b"], total: 9) } == "a\nb\nund 7 weitere")
    }

    @Test func databaseAndPackageWarnings() {
        #expect(Self.text(.databaseSiblings(name: "x.sqlite", sibling: "x.sqlite-wal"), "en").1 == "“x.sqlite” has recent changes in “x.sqlite-wal” that are not included.")
        #expect(OperationQuestion(.databaseSiblings(name: "a", sibling: "b")).choices == [.includeThem, .copyOnlySelected, .cancel])
        #expect(Self.text(.packageInUse(name: "Photos Library.photoslibrary", application: "Photos"), "de").1.hasPrefix("„Photos Library.photoslibrary“ ist in Photos geöffnet."))
        #expect(OperationQuestion(.itemsInUseDuringMove).choices == [.moveAnyway, .cancel])
    }

    @Test func invalidNamesAndConstraints() {
        let one = Self.text(.invalidNames(names: ["a:b.txt"], count: 1, canKeep: true), "en")
        #expect(one.1 == "“a:b.txt” contains characters that Windows doesn’t allow.")
        #expect(OperationQuestion(.invalidNames(names: ["a"], count: 1, canKeep: true)).choices == [.renameAutomatically, .keep, .skip, .cancel])
        #expect(OperationQuestion(.invalidNames(names: ["a"], count: 1, canKeep: false)).choices == [.renameAutomatically, .skip, .cancel])
        let tooLarge = OperationQuestion.ConstraintIssue(name: "big.iso", violation: .fileTooLarge)
        #expect(Self.text(.constraintViolations(issues: [tooLarge], destinationName: "USB"), "de").1 == "Die Datei „big.iso“ ist zu groß für das Zieldateisystem.")
        let link = OperationQuestion.ConstraintIssue(name: "link", violation: .symbolicLinksUnsupported)
        let many = Self.text(.constraintViolations(issues: [tooLarge, link], destinationName: "USB"), "en")
        #expect(many.1 == "2 items can’t be copied to “USB”.")
        #expect(many.2?.contains("big.iso") == true)
    }

    @Test func propertiesSourceChangesAndDevices() {
        let properties = Self.text(.copyWithoutProperties(name: "a.txt"), "de")
        #expect(properties.0 == "Möchtest du diese Datei wirklich ohne ihre Eigenschaften kopieren?")
        #expect(properties.1 == "Die Datei „a.txt“ hat Eigenschaften, die nicht an den neuen Ort kopiert werden können.")
        let changed = Self.text(.sourceChanged(name: "log.txt", writer: "Terminal"), "en")
        #expect(changed.0 == "File Changed While Copying")
        #expect(changed.1 == "It looks like “log.txt” is still being downloaded or written by Terminal.")
        #expect(OperationQuestion(.sourceChanged(name: "a", writer: nil)).choices == [.tryAgain, .skip, .keepCopy])
        let disconnected = Self.text(.deviceDisconnected(volumeName: "IMG"), "de")
        #expect(disconnected.1 == "„IMG“ wurde getrennt.")
        #expect(disconnected.2 == "Schließe es wieder an, um fortzufahren, oder stoppe den Vorgang und behalte die bisher kopierten Objekte.")
        #expect(OperationQuestion(.deviceDisconnected(volumeName: "IMG")).choices == [.keepResumableCopy, .stop])
        #expect(Self.text(.failingDisk(volumeName: "IMG"), "en").1 == "Several items on “IMG” can’t be read. The disk might be failing.")
        #expect(OperationQuestion(.failingDisk(volumeName: "IMG")).choices == [.skipAllUnreadable, .stop, .openDiskUtility])
    }

    @Test func aliasAndUndoQuestions() {
        let alias = OperationQuestion(.aliasDestinationNotWritable)
        #expect(alias.choices == [.yes, .no])
        #expect(Self.text(alias.kind, "de").1 == "MacExplorer kann hier keinen Alias erstellen. Möchtest du den Alias stattdessen auf dem Schreibtisch ablegen?")
        #expect(LocalizationOverride.withLanguage("de") { OperationChoice.yes.title } == "Ja")
        let undo = Self.text(.undoModifiedItem(name: "a.txt"), "en")
        #expect(undo.1 == "“a.txt” was changed after it was copied. Do you want to move it to the Trash anyway?")
        #expect(OperationQuestion(.undoModifiedItem(name: "a")).choices == [.moveToTrash, .skip])
    }

    @Test func everyChoiceHasTitlesInBothLanguages() {
        for choice in OperationChoice.allCases {
            let en = LocalizationOverride.withLanguage("en") { choice.title }
            let de = LocalizationOverride.withLanguage("de") { choice.title }
            #expect(!en.hasPrefix("ops.") && !de.hasPrefix("ops."), "\(choice)")
            #expect(!de.contains("Wiederholen"), "Try Again is „Erneut versuchen“, never Redo")
        }
        #expect(LocalizationOverride.withLanguage("de") { OperationChoice.tryAgain.title } == "Erneut versuchen")
    }

    @Test func standingKeysGroupQuestionsOfOneKind() {
        let first = OperationQuestion(.lockedItem(name: "a", action: .trash))
        let second = OperationQuestion(.lockedItem(name: "b", action: .trash))
        let rename = OperationQuestion(.lockedItem(name: "a", action: .rename))
        #expect(first.standingKey == second.standingKey)
        #expect(first.standingKey != rename.standingKey)
    }
}

/// Delete confirmations and cloud warnings (OPS-076, OPS-077, DEV-099, DEV-100,
/// MAC-G041 … MAC-G044).
struct DeleteConfirmationTests {
    @Test func permanentDeleteAlwaysDefaultsToCancel() {
        let one = DeleteConfirmation(kind: .deletePermanently, names: ["a.txt"])
        LocalizationOverride.withLanguage("en") {
            #expect(one.message == "Are you sure you want to permanently delete “a.txt”?")
            #expect(one.informativeText == "You can’t undo this action.")
            #expect(one.confirmTitle == "Delete")
            #expect(one.cancelTitle == "Cancel")
        }
        #expect(one.isDestructive)
        #expect(one.cancelIsDefault)
        let many = DeleteConfirmation(kind: .deletePermanently, names: ["a", "b", "c"])
        #expect(LocalizationOverride.withLanguage("de") { many.message } == "Möchtest du diese 3 Objekte wirklich endgültig löschen?")
        let open = DeleteConfirmation(kind: .deletePermanently, names: ["a.txt"], openItems: [.init(itemName: "a.txt", applicationName: "Preview")])
        #expect(LocalizationOverride.withLanguage("en") { open.informativeText } == "You can’t undo this action. “a.txt” is open in Preview.")
    }

    @Test func trashConfirmation() {
        let one = DeleteConfirmation(kind: .moveToTrash, names: ["a.txt"])
        #expect(LocalizationOverride.withLanguage("de") { one.message } == "Möchtest du „a.txt“ wirklich in den Papierkorb legen?")
        #expect(LocalizationOverride.withLanguage("de") { one.confirmTitle } == "In den Papierkorb legen")
        #expect(!one.isDestructive)
        #expect(!one.cancelIsDefault)
        #expect(LocalizationOverride.withLanguage("en") { DeleteConfirmation(kind: .moveToTrash, names: ["a", "b"]).message } == "Are you sure you want to move these 2 items to the Trash?")
    }

    @Test func emptyTrashAndRestoreAll() {
        let empty = DeleteConfirmation(kind: .emptyTrash, names: [], count: 42, hasItemsOnDisconnectedDrives: true)
        LocalizationOverride.withLanguage("en") {
            #expect(empty.message == "Are you sure you want to permanently delete these 42 items?")
            #expect(empty.confirmTitle == "Empty Trash")
            #expect(empty.informativeText == "You can’t undo this action. Items on drives that aren’t connected aren’t affected.")
        }
        #expect(LocalizationOverride.withLanguage("en") { DeleteConfirmation(kind: .emptyTrash, names: [], count: 1).message } == "Are you sure you want to permanently delete this item?")
        #expect(empty.isDestructive && empty.cancelIsDefault)
        #expect(!DeleteConfirmation.restoreAllNeedsConfirmation(count: 10))
        #expect(DeleteConfirmation.restoreAllNeedsConfirmation(count: 11))
        #expect(LocalizationOverride.withLanguage("de") { DeleteConfirmation(kind: .restoreAll, names: [], count: 42).message } == "Alle 42 Objekte wiederherstellen?")
    }

    @Test func cloudWarningsReplaceTheGenericConfirmation() {
        let moveOut = CloudRemovalWarning(kind: .moveOut, names: ["a.txt"], includesKeptDownloadedItems: true)
        LocalizationOverride.withLanguage("en") {
            #expect(moveOut.title == "Move “a.txt” out of iCloud Drive?")
            #expect(moveOut.message == "It will be removed from iCloud Drive and from your other devices. It will no longer be kept downloaded.")
            #expect(moveOut.confirmChoice.title == "Move")
        }
        #expect(moveOut.isSuppressible)
        #expect(!moveOut.isDestructive)
        let three = CloudRemovalWarning(kind: .moveOut, names: ["a", "b", "c"])
        #expect(LocalizationOverride.withLanguage("de") { three.title } == "3 Objekte aus iCloud Drive bewegen?")
        let trash = CloudRemovalWarning(kind: .moveToTrash, names: ["a.txt"])
        LocalizationOverride.withLanguage("de") {
            #expect(trash.title == "„a.txt“ aus iCloud Drive löschen?")
            #expect(trash.message.hasPrefix("Das Objekt wird in den Papierkorb dieses Mac bewegt"))
        }
        #expect(trash.isDestructive && trash.isSuppressible)
        let permanent = CloudRemovalWarning(kind: .deletePermanently, names: ["a.txt"])
        #expect(LocalizationOverride.withLanguage("en") { permanent.message } == "It will be deleted immediately from iCloud Drive and all your devices. You can’t undo this action.")
        #expect(!permanent.isSuppressible)
        let confirmation = DeleteConfirmation(kind: .cloud(trash), names: ["a.txt"])
        #expect(confirmation.title == trash.title)
        #expect(confirmation.offersSuppression)
    }

    @Test func sharedItemWarnings() {
        let owner = CloudRemovalWarning(kind: .sharedDelete(role: .owner, isFolder: true), names: ["Team"])
        LocalizationOverride.withLanguage("en") {
            #expect(owner.title == "Delete Shared Folder?")
            #expect(owner.message == "People you shared it with will lose access, and it will be deleted from their devices.")
        }
        let participant = CloudRemovalWarning(kind: .sharedDelete(role: .participant, isFolder: false), names: ["Doc"])
        LocalizationOverride.withLanguage("de") {
            #expect(participant.title == "Geteiltes Objekt löschen?")
            #expect(participant.message == "Es wird von deinen Geräten entfernt. Über den Einladungslink kannst du wieder teilnehmen.")
        }
        let moveOut = CloudRemovalWarning(kind: .sharedMoveOut, names: ["Team"], containsSharedItems: true)
        #expect(LocalizationOverride.withLanguage("en") { moveOut.message } == "Sharing stops, and other people lose access. It contains shared items. They are affected too.")
        #expect(LocalizationOverride.withLanguage("de") { moveOut.confirmChoice.title } == "Trotzdem bewegen")
        let into = CloudRemovalWarning(kind: .sharedMoveInto(shareRootName: "Family"), names: ["Doc"])
        #expect(LocalizationOverride.withLanguage("en") { into.message } == "Only the participants of “Family” will have access.")
        #expect(!owner.isSuppressible && !into.isSuppressible)
        let names = (1...7).map { "n\($0)" }
        #expect(CloudRemovalWarning(kind: .sharedMoveOut, names: names).informativeText?.components(separatedBy: "\n").count == 6)
        let desktop = CloudRemovalWarning(kind: .moveToTrash, names: ["Desktop - Studio Mac"], includesDesktopAndDocumentsFolder: true)
        #expect(LocalizationOverride.withLanguage("de") { desktop.message }.hasSuffix("Ein anderer Mac, der seinen Schreibtisch und seine Dokumente in iCloud Drive speichert, benötigt diesen Ordner möglicherweise."))
    }
}
