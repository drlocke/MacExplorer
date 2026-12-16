import Foundation
import Testing
@testable import ExplorerCore

struct UndoRecordTests {
    typealias State = UndoRecord.ItemState
    let date = Date(timeIntervalSince1970: 2_000_000_000)

    private func state(_ path: String, id: UInt64? = nil, size: Int64? = 10, volume: String = "BOOT", modified: TimeInterval = 100) -> State {
        State(path: path, volumeUUID: volume, fileID: id, size: size, modificationDate: Date(timeIntervalSince1970: modified))
    }

    // MARK: Action names and menu titles (OPS-108)

    static let actionNames: [(UndoRecord.Action, String, String)] = [
        (.rename, "Rename", "Umbenennen"), (.move, "Move", "Verschieben"), (.copy, "Copy", "Kopieren"), (.paste, "Paste", "Einsetzen"),
        (.duplicate, "Duplicate", "Duplizieren"), (.moveToTrash, "Move to Trash", "In den Papierkorb legen"),
        (.newFolder, "New Folder", "Neuer Ordner"), (.newDocument, "New Document", "Neues Dokument"),
        (.createAlias, "Create Alias", "Alias erstellen"), (.pasteAlias, "Paste Alias", "Alias einsetzen"),
        (.newFolderWithSelection, "New Folder with Selection", "Neuer Ordner mit Auswahl"), (.batchRename, "Batch Rename", "Stapelumbenennung"),
        (.restore, "Restore", "Wiederherstellen"), (.compress, "Compress", "Komprimieren"), (.extract, "Extract", "Extrahieren"),
        (.addTag("Red"), "Add Tag “Red”", "Tag „Red“ hinzufügen"), (.changeTags, "Change Tags", "Tags ändern"),
        (.removeTag("Rot"), "Remove Tag “Rot”", "Tag „Rot“ entfernen"),
    ]

    /// SEARCH-G009, SRCH-110: one added tag is "Add Tag “X”", one removed tag "Remove Tag “X”",
    /// anything else "Change Tags"; names compare like Finder (case and Unicode form).
    @Test func tagEditsAreNamedByWhatChanged() {
        #expect(UndoRecord.Action.tagEdit(adding: ["Red"], removing: []) == .addTag("Red"))
        #expect(UndoRecord.Action.tagEdit(adding: ["Red", "red"], removing: []) == .addTag("Red"))
        #expect(UndoRecord.Action.tagEdit(adding: [], removing: ["Grün"]) == .removeTag("Grün"))
        #expect(UndoRecord.Action.tagEdit(adding: [], removing: ["Gru\u{0308}n", "Grün"]) == .removeTag("Gru\u{0308}n"))
        #expect(UndoRecord.Action.tagEdit(adding: ["Red"], removing: ["Blue"]) == .changeTags)
        #expect(UndoRecord.Action.tagEdit(adding: ["Red", "Blue"], removing: []) == .changeTags)
        #expect(UndoRecord.Action.tagEdit(adding: ["red"], removing: ["Red"]) == .changeTags, "a respelling is a change")
        #expect(UndoRecord.Action.tagEdit(adding: [], removing: []) == .changeTags)
        LocalizationOverride.withLanguage("en") {
            #expect(UndoRecord.Action.tagEdit(adding: [], removing: ["Work"]).name == "Remove Tag “Work”")
            #expect(UndoRecord.undoMenuTitle(actionName: UndoRecord.Action.removeTag("Work").name) == "Undo Remove Tag “Work”")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(UndoRecord.Action.tagEdit(adding: [], removing: ["Arbeit"]).name == "Tag „Arbeit“ entfernen")
        }
    }

    @Test func tagActionsSurviveCoding() throws {
        for action: UndoRecord.Action in [.removeTag("Rot"), .addTag("Blau"), .changeTags] {
            let data = try JSONEncoder().encode(action)
            #expect(try JSONDecoder().decode(UndoRecord.Action.self, from: data) == action)
        }
    }

    @Test(arguments: actionNames)
    func actionNamesInBothLanguages(action: UndoRecord.Action, english: String, german: String) {
        LocalizationOverride.withLanguage("en") { #expect(action.name == english) }
        LocalizationOverride.withLanguage("de") { #expect(action.name == german) }
    }

    @Test func menuTitlesFollowTheCatalogPatterns() {
        let record = UndoRecord(kind: .rename, items: [.init(before: .path(state("/a/old")), after: .path(state("/a/new")))], date: date)
        LocalizationOverride.withLanguage("en") {
            #expect(record.undoMenuTitle == "Undo Rename")
            #expect(record.redoMenuTitle == "Redo Rename")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(record.undoMenuTitle == "„Umbenennen“ widerrufen")
            #expect(record.redoMenuTitle == "„Umbenennen“ wiederholen")
            #expect(UndoRecord(kind: .moveToTrash, items: [], date: date).undoMenuTitle == "„In den Papierkorb legen“ widerrufen")
        }
    }

    @Test func everyActionHasANameInBothLanguages() {
        let actions: [UndoRecord.Action] = FileOperationKind.allCases.map(\.undoAction) + [.addTag("x")]
        for language in ["en", "de"] {
            LocalizationOverride.withLanguage(language) {
                for action in actions {
                    #expect(!action.name.hasPrefix("operation."), "\(action) \(language)")
                }
            }
        }
    }

    @Test func clipboardOperationsRegisterMoveAndCopy() {
        #expect(FileOperationKind.move.undoAction == .move)
        #expect(FileOperationKind.copy.undoAction == .copy)
        #expect(FileOperationKind.pasteAsNewFile.undoAction == .paste)
        #expect(FileOperationKind.pasteAlias.undoAction == .pasteAlias)
    }

    @Test func registration() {
        #expect(!UndoRecord.isRegistered(kind: .deletePermanently, neededAdministratorRights: false))
        #expect(!UndoRecord.isRegistered(kind: .emptyTrash, neededAdministratorRights: false))
        #expect(!UndoRecord.isRegistered(kind: .copy, neededAdministratorRights: true))
        #expect(UndoRecord.isRegistered(kind: .copy, neededAdministratorRights: false))
        LocalizationOverride.withLanguage("en") {
            #expect(UndoRecord.administratorRightsNotice == "This operation can’t be undone because it needed administrator rights.")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(UndoRecord.administratorRightsNotice == "Dieser Vorgang kann nicht widerrufen werden, da er Administratorrechte benötigt hat.")
        }
    }

    // MARK: Inverses (OPS-109)

    @Test func renameBack() {
        let record = UndoRecord(kind: .batchRename, items: [
            .init(before: .path(state("/d/a.txt")), after: .path(state("/d/b.txt"))),
            .init(before: .path(state("/d/c.txt")), after: .path(state("/d/d.txt"))),
        ], date: date)
        #expect(record.inverseSteps == [.rename(from: state("/d/b.txt"), to: state("/d/a.txt")), .rename(from: state("/d/d.txt"), to: state("/d/c.txt"))])
    }

    @Test func moveBack() {
        let record = UndoRecord(kind: .move, items: [.init(before: .path(state("/a/x", volume: "A")), after: .path(state("/b/x", volume: "B")))], date: date)
        #expect(record.inverseSteps == [.move(from: state("/b/x", volume: "B"), to: state("/a/x", volume: "A"))])
        #expect(record.volumeUUIDs == ["A", "B"], "moves touch source and destination")
    }

    @Test func copiesGoToTheTrashAndReplacedOriginalsComeBack() {
        let record = UndoRecord(kind: .copy, items: [
            .init(before: .absent, after: .path(state("/dst/a.txt")), replacedOriginal: state("/dst/a.txt", size: 5),
                  replacedOriginalInTrash: state("/.Trash/a.txt", size: 5)),
            .init(before: .absent, after: .path(state("/dst/b.txt"))),
        ], date: date)
        #expect(record.inverseSteps == [
            .moveToTrash(state("/dst/a.txt"), confirmIfModified: true),
            .putBack(fromTrash: state("/.Trash/a.txt", size: 5), to: state("/dst/a.txt", size: 5)),
            .moveToTrash(state("/dst/b.txt"), confirmIfModified: true),
        ])
    }

    @Test func trashedItemsArePutBackAndRestoredItemsGoBackToTheTrash() {
        let trash = UndoRecord(kind: .moveToTrash, items: [.init(before: .path(state("/d/a")), after: .trash(state("/.Trash/a")))], date: date)
        #expect(trash.inverseSteps == [.putBack(fromTrash: state("/.Trash/a"), to: state("/d/a"))])
        let restore = UndoRecord(kind: .restoreFromTrash, items: [.init(before: .trash(state("/.Trash/a")), after: .path(state("/d/a")))], date: date)
        #expect(restore.action == .restore)
        #expect(restore.inverseSteps == [.moveToTrash(state("/d/a"), confirmIfModified: false)])
    }

    @Test func newFolderWithSelectionMovesItemsBackThenTrashesTheFolder() {
        let folder = state("/d/New Folder With Items")
        let record = UndoRecord(kind: .newFolderWithSelection, items: [
            .init(before: .path(state("/d/a")), after: .path(state("/d/New Folder With Items/a"))),
        ], createdContainer: folder, date: date)
        #expect(record.inverseSteps == [.move(from: state("/d/New Folder With Items/a"), to: state("/d/a")), .trashFolderIfEmpty(folder)])
    }

    @Test func metadataWritesRestoreTheOldValues() {
        let record = UndoRecord(kind: .setTags, items: [
            .init(before: .path(state("/d/a")), after: .path(state("/d/a")), metadataBefore: ["tags": .array([.string("Red")])], metadataAfter: ["tags": .array([])]),
        ], date: date)
        #expect(record.inverseSteps == [.restoreMetadata(state("/d/a"), values: ["tags": .array([.string("Red")])])])
        let redo = record.redoRecord(date: date)
        #expect(redo.inverseSteps == [.restoreMetadata(state("/d/a"), values: ["tags": .array([])])])
    }

    // MARK: Redo (OPS-107)

    @Test func redoOfAMoveMovesForwardAgain() {
        let record = UndoRecord(kind: .move, items: [.init(before: .path(state("/a/x")), after: .path(state("/b/x")))], date: date)
        let redo = record.redoRecord(date: date)
        #expect(redo.action == .move)
        #expect(redo.inverseSteps == [.move(from: state("/a/x"), to: state("/b/x"))])
        #expect(redo.redoRecord(date: date).inverseSteps == record.inverseSteps)
    }

    @Test func redoOfACopyPutsTheCopiesBackFromTheTrash() {
        let record = UndoRecord(kind: .copy, items: [
            .init(before: .absent, after: .path(state("/dst/a.txt")), replacedOriginal: state("/dst/a.txt", size: 5),
                  replacedOriginalInTrash: state("/.Trash/a 2.txt", size: 5)),
        ], date: date)
        let redo = record.redoRecord(trashLocations: ["/dst/a.txt": state("/.Trash/a.txt")], date: date)
        #expect(redo.inverseSteps == [
            .moveToTrash(state("/dst/a.txt", size: 5), confirmIfModified: false),
            .putBack(fromTrash: state("/.Trash/a.txt"), to: state("/dst/a.txt")),
        ])
    }

    @Test func redoOfMoveToTrashAndRestore() {
        let trash = UndoRecord(kind: .moveToTrash, items: [.init(before: .path(state("/d/a")), after: .trash(state("/.Trash/a")))], date: date)
        #expect(trash.redoRecord(date: date).inverseSteps == [.moveToTrash(state("/d/a"), confirmIfModified: false)])
        let restore = UndoRecord(kind: .restoreFromTrash, items: [.init(before: .trash(state("/.Trash/a")), after: .path(state("/d/a")))], date: date)
        let redo = restore.redoRecord(trashLocations: ["/d/a": state("/.Trash/a 3")], date: date)
        #expect(redo.inverseSteps == [.putBack(fromTrash: state("/.Trash/a 3"), to: state("/d/a"))])
    }

    @Test func redoOfNewFolderWithSelectionRecreatesTheFolderFirst() {
        let folder = state("/d/F")
        let record = UndoRecord(kind: .newFolderWithSelection, items: [.init(before: .path(state("/d/a")), after: .path(state("/d/F/a")))],
                                createdContainer: folder, date: date)
        let redo = record.redoRecord(trashLocations: ["/d/F": state("/.Trash/F")], date: date)
        #expect(redo.inverseSteps == [.putBack(fromTrash: state("/.Trash/F"), to: folder), .move(from: state("/d/a"), to: state("/d/F/a"))])
    }

    // MARK: Validation (OPS-110, DEVICES-G9)

    @Test func everythingInPlaceIsReady() {
        let record = UndoRecord(kind: .move, items: [.init(before: .path(state("/a/x", id: 1)), after: .path(state("/b/x", id: 1)))], date: date)
        #expect(record.validate(observations: [.init(found: state("/b/x", id: 1, modified: 999))]) == .ready, "identity by file ID")
    }

    @Test func movedOrDeletedItemsAllowUndoRemaining() {
        let record = UndoRecord(kind: .move, items: [
            .init(before: .path(state("/a/1")), after: .path(state("/b/1"))),
            .init(before: .path(state("/a/2")), after: .path(state("/b/2"))),
            .init(before: .path(state("/a/3")), after: .path(state("/b/3"))),
        ], date: date)
        let validation = record.validate(observations: [.init(found: state("/b/1")), .init(found: nil), .init(found: state("/b/3", size: 99))])
        #expect(validation == .partial(remaining: [0]))
        #expect(record.validate(observations: [.init(found: nil), .init(found: nil), .init(found: nil)]) == .impossible)
        LocalizationOverride.withLanguage("en") {
            #expect(record.message(for: validation) == "Can’t undo “Move” because some items were moved, renamed or deleted.")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(record.message(for: validation) == "„Verschieben“ kann nicht widerrufen werden, da einige Objekte bewegt, umbenannt oder gelöscht wurden.")
        }
    }

    @Test func itemsNoLongerInTheTrash() {
        let record = UndoRecord(kind: .moveToTrash, items: [.init(before: .path(state("/d/a")), after: .trash(state("/.Trash/a")))], date: date)
        let validation = record.validate(observations: [.init(found: nil)])
        #expect(validation == .noLongerInTrash)
        LocalizationOverride.withLanguage("en") {
            #expect(record.message(for: validation) == "Can’t undo because the item is no longer in the Trash.")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(record.message(for: validation) == "Widerrufen nicht möglich, da das Objekt nicht mehr im Papierkorb ist.")
        }
    }

    @Test func modifiedCopiesNeedAConfirmation() {
        let record = UndoRecord(kind: .copy, items: [
            .init(before: .absent, after: .path(state("/dst/report.pdf"))),
            .init(before: .absent, after: .path(state("/dst/b.txt"))),
        ], date: date)
        let validation = record.validate(observations: [.init(found: state("/dst/report.pdf", size: 20)), .init(found: state("/dst/b.txt"))])
        #expect(validation == .needsConfirmation(modified: [0]))
        LocalizationOverride.withLanguage("en") {
            #expect(record.message(for: validation) == "“report.pdf” was changed after it was copied. Do you want to move it to the Trash anyway?")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(record.message(for: validation) == "„report.pdf“ wurde nach dem Kopieren geändert. Möchtest du es trotzdem in den Papierkorb legen?")
        }
        #expect(record.message(for: .ready) == nil)
    }

    @Test func disconnectedVolumes() {
        let record = UndoRecord(kind: .moveToTrash, items: [
            .init(before: .path(state("/Volumes/K/a", volume: "K")), after: .trash(state("/Volumes/K/.Trashes/501/a", volume: "K"))),
            .init(before: .path(state("/Users/alex/b")), after: .trash(state("/Users/alex/.Trash/b"))),
        ], date: date)
        #expect(record.volumeUUIDs == ["K", "BOOT"])
        let all = record.validate(observations: [.init(found: nil, disconnectedVolumeName: "KINGSTON"), .init(found: nil, disconnectedVolumeName: "KINGSTON")])
        #expect(all == .volumeDisconnected(name: "KINGSTON"))
        let mixed = record.validate(observations: [.init(found: nil, disconnectedVolumeName: "KINGSTON"), .init(found: state("/Users/alex/.Trash/b"))])
        #expect(mixed == .volumePartlyDisconnected(name: "KINGSTON", remaining: [1]))
        LocalizationOverride.withLanguage("en") {
            #expect(record.message(for: all) == "Can’t undo “Move to Trash”. The items are on “KINGSTON”, which isn’t connected. Connect the drive and try again, or skip this step to undo earlier actions.")
            #expect(record.message(for: mixed) == "Some items are on “KINGSTON”, which isn’t connected.")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(record.message(for: all) == "„In den Papierkorb legen“ kann nicht widerrufen werden. Die Objekte befinden sich auf „KINGSTON“, das nicht verbunden ist. Schließe das Laufwerk an und versuche es erneut, oder überspringe diesen Schritt, um frühere Aktionen zu widerrufen.")
        }
    }

    @Test func identityRules() {
        #expect(state("/a", id: 5).matches(state("/b", id: 5, size: 1, modified: 1)))
        #expect(!state("/a", id: 5).matches(state("/a", id: 6)))
        #expect(state("/a").matches(state("/a")))
        #expect(!state("/a").matches(state("/a", modified: 101)))
        #expect(state("/a").wasModified(comparedTo: state("/a", size: 11)))
        #expect(!state("/a").wasModified(comparedTo: state("/a")))
        #expect(state("/x/file.txt").name == "file.txt")
    }

    @Test func codable() throws {
        let record = UndoRecord(kind: .copy, items: [.init(before: .absent, after: .path(state("/a"))),
                                                      .init(before: .path(state("/b")), after: .trash(state("/t")))],
                                createdContainer: state("/c"), date: date)
        #expect(try JSONDecoder().decode(UndoRecord.self, from: JSONEncoder().encode(record)) == record)
        let tagged = UndoRecord(action: .addTag("Red"), kind: .setTags, items: [], date: date)
        #expect(try JSONDecoder().decode(UndoRecord.self, from: JSONEncoder().encode(tagged)).action == .addTag("Red"))
    }
}

struct FileOperationKindTests {
    @Test func undoability() {
        let notUndoable = FileOperationKind.allCases.filter { !$0.isUndoable }
        #expect(notUndoable == [.deletePermanently, .emptyTrash])
    }

    @Test func traits() {
        #expect(FileOperationKind.copy.discoversItems && FileOperationKind.deletePermanently.discoversItems)
        #expect(!FileOperationKind.moveToTrash.discoversItems, "one rename per top-level item, no discovery (OPS-080)")
        #expect(FileOperationKind.copy.usesVolumeAdmission && !FileOperationKind.rename.usesVolumeAdmission)
        #expect(FileOperationKind.move.canConflict && !FileOperationKind.moveToTrash.canConflict)
        #expect(FileOperationKind.duplicate.createsItems && !FileOperationKind.move.createsItems)
        #expect(FileOperationKind.writeProperties.changesMetadataOnly && !FileOperationKind.copy.changesMetadataOnly)
    }
}

struct ConflictPolicyTests {
    @Test func firstLevelChoices() {
        #expect(ConflictResolution.choices(for: .fileOntoFile) == [.replace, .skip])
        #expect(ConflictResolution.choices(for: .folderOntoFolder) == [.merge, .skip, .cancel])
        #expect(ConflictResolution.choices(for: .typeMismatch) == [.skip, .keepBoth, .cancel])
    }

    @Test func detailedDialogRows() {
        // OPS-060, D-41: rows with neither box checked are skipped.
        #expect(ConflictResolution.fromDetailedDialog(keepIncoming: true, keepExisting: false) == .replace)
        #expect(ConflictResolution.fromDetailedDialog(keepIncoming: false, keepExisting: true) == .skip)
        #expect(ConflictResolution.fromDetailedDialog(keepIncoming: true, keepExisting: true) == .keepBoth)
        #expect(ConflictResolution.fromDetailedDialog(keepIncoming: false, keepExisting: false) == .skip)
    }

    @Test func foldersMergeSilentlyByDefault() {
        let policy = ConflictPolicy(settings: AppSettings())
        #expect(policy.automaticResolution(for: .folderOntoFolder) == .merge)
        #expect(policy.automaticResolution(for: .fileOntoFile) == nil)
        #expect(policy.automaticResolution(for: .typeMismatch) == nil)
        var settings = AppSettings()
        settings.view.hideFolderMergeConflicts = false
        #expect(ConflictPolicy(settings: settings).automaticResolution(for: .folderOntoFolder) == nil)
    }

    @Test func doThisForAllCurrentItems() {
        var policy = ConflictPolicy()
        policy.applyToAll(.replace, for: .fileOntoFile)
        #expect(policy.automaticResolution(for: .fileOntoFile) == .replace)
        policy.applyToAll(.keepBoth, for: .typeMismatch)
        #expect(policy.automaticResolution(for: .typeMismatch) == .keepBoth)
        policy.applyToAll(.replace, for: .typeMismatch)
        #expect(policy.automaticResolution(for: .typeMismatch) == .keepBoth, "Replace across types only in the detailed dialog")
        policy.applyToAll(.cancel, for: .folderOntoFolder)
        #expect(policy.automaticResolution(for: .folderOntoFolder) == nil)
        policy.applyToAll(.skip, for: .folderOntoFolder)
        #expect(policy.automaticResolution(for: .folderOntoFolder) == .skip)
    }

    @Test func identicalFilesAreSkippedWhenAsked() {
        var policy = ConflictPolicy(fileConflicts: .always(.replace))
        #expect(policy.automaticResolution(for: .fileOntoFile, identicalDateAndSize: true) == .replace)
        policy.skipIdenticalFiles = true
        #expect(policy.automaticResolution(for: .fileOntoFile, identicalDateAndSize: true) == .skip)
        #expect(policy.automaticResolution(for: .fileOntoFile, identicalDateAndSize: false) == .replace)
    }

    @Test func sameDateAndSize() {
        let date = Date(timeIntervalSince1970: 1000)
        #expect(ConflictPolicy.haveSameDateAndSize(incomingSize: 5, existingSize: 5, incomingDate: date, existingDate: date.addingTimeInterval(1), onFATVolume: false))
        #expect(!ConflictPolicy.haveSameDateAndSize(incomingSize: 5, existingSize: 5, incomingDate: date, existingDate: date.addingTimeInterval(1.5), onFATVolume: false))
        #expect(ConflictPolicy.haveSameDateAndSize(incomingSize: 5, existingSize: 5, incomingDate: date, existingDate: date.addingTimeInterval(2), onFATVolume: true))
        #expect(!ConflictPolicy.haveSameDateAndSize(incomingSize: 5, existingSize: 6, incomingDate: date, existingDate: date, onFATVolume: false))
        #expect(!ConflictPolicy.haveSameDateAndSize(incomingSize: nil, existingSize: 6, incomingDate: date, existingDate: date, onFATVolume: false))
    }

    @Test func comparisonMarksNewerAndLarger() {
        let old = Date(timeIntervalSince1970: 0), new = Date(timeIntervalSince1970: 10)
        let comparison = ConflictPolicy.Comparison(incomingSize: 10, existingSize: 5, incomingDate: old, existingDate: new)
        #expect(comparison.incomingIsLarger && !comparison.existingIsLarger)
        #expect(comparison.existingIsNewer && !comparison.incomingIsNewer)
        let equal = ConflictPolicy.Comparison(incomingSize: 5, existingSize: 5, incomingDate: old, existingDate: old)
        #expect(!equal.incomingIsLarger && !equal.existingIsLarger && !equal.incomingIsNewer && !equal.existingIsNewer)
    }

    @Test func summary() {
        let summary = ConflictPolicy.Summary(resolutions: [.replace, .replace, .skip, .keepBoth, .cancel])
        #expect(summary.replaced == 2 && summary.skipped == 2 && summary.keptBoth == 1)
    }

    @Test func codable() throws {
        let policy = ConflictPolicy(fileConflicts: .always(.keepBoth), folderMerges: .ask, typeMismatches: .always(.skip), skipIdenticalFiles: true)
        #expect(try JSONDecoder().decode(ConflictPolicy.self, from: JSONEncoder().encode(policy)) == policy)
    }
}

struct TrashRecordTests {
    let date = Date(timeIntervalSince1970: 1_900_000_000)

    @Test func volumeRelativePaths() {
        #expect(TrashRecord.volumeRelativePath("/Volumes/KINGSTON/.Trashes/501/a.txt", volumeRoot: "/Volumes/KINGSTON") == ".Trashes/501/a.txt")
        #expect(TrashRecord.volumeRelativePath("/Users/alex/.Trash/a.txt", volumeRoot: "/") == "Users/alex/.Trash/a.txt")
        #expect(TrashRecord.volumeRelativePath("/Volumes/K", volumeRoot: "/Volumes/K") == "")
        #expect(TrashRecord.absolutePath(".Trashes/501/a", volumeRoot: "/Volumes/KINGSTON 1") == "/Volumes/KINGSTON 1/.Trashes/501/a")
        #expect(TrashRecord.absolutePath("Users/a", volumeRoot: "/") == "/Users/a")
        #expect(TrashRecord.absolutePath("", volumeRoot: "/Volumes/K") == "/Volumes/K")
    }

    @Test func recordsSurviveARemountUnderAnotherPath() {
        let record = TrashRecord(
            trashedAbsolutePath: "/Volumes/KINGSTON/.Trashes/501/report.pdf", trashVolumeRoot: "/Volumes/KINGSTON", trashVolumeUUID: "K",
            originalAbsolutePath: "/Volumes/KINGSTON/Docs/report.pdf", originalVolumeRoot: "/Volumes/KINGSTON", originalVolumeUUID: "K",
            dateDeleted: date, size: 1234, fileResourceIdentifier: 77
        )
        #expect(record.trashedPath == ".Trashes/501/report.pdf")
        #expect(record.originalPath == "Docs/report.pdf")
        #expect(record.originalName == "report.pdf")
        #expect(record.trashedAbsolutePath(volumeRoot: "/Volumes/KINGSTON 1") == "/Volumes/KINGSTON 1/.Trashes/501/report.pdf")
        #expect(record.originalFolderPath(volumeRoot: "/Volumes/KINGSTON 1") == "/Volumes/KINGSTON 1/Docs")
        #expect(record.needsDisconnectedVolume(mountedVolumeUUIDs: ["BOOT"]))
        #expect(!record.needsDisconnectedVolume(mountedVolumeUUIDs: ["K"]))
    }

    @Test func partitionByMountedVolumes() {
        let onBoot = TrashRecord(trashedPath: "/Users/a/.Trash/x", trashVolumeUUID: "BOOT", originalPath: "Users/a/x", originalVolumeUUID: "BOOT", dateDeleted: date)
        let onUSB = TrashRecord(trashedPath: ".Trashes/501/y", trashVolumeUUID: "K", originalPath: "y", originalVolumeUUID: "K", dateDeleted: date)
        let parts = TrashRecord.partition([onBoot, onUSB], mountedVolumeUUIDs: ["BOOT"])
        #expect(parts.connected == [onBoot])
        #expect(parts.disconnected == ["K": [onUSB]])
        #expect(onBoot.trashedPath == "Users/a/.Trash/x", "stored without a leading slash")
    }

    @Test func codable() throws {
        let record = TrashRecord(trashedPath: "a", trashVolumeUUID: "V", originalPath: "b/c", originalVolumeUUID: "V", dateDeleted: date, isDirectory: true)
        #expect(try JSONDecoder().decode(TrashRecord.self, from: JSONEncoder().encode(record)) == record)
    }
}

struct TrashPolicyTests {
    let volume = "8C2B1A70-1C1B-4B6C-9F0E-6C1B7F0A1D11"

    @Test func defaultsMoveToTheTrash() {
        let settings = AppSettings()
        #expect(TrashPolicy.effectiveMode(volumeUUID: volume, isRemovable: false, hasTrash: true, settings: settings) == .moveToTrash)
        #expect(TrashPolicy.effectiveMode(volumeUUID: volume, isRemovable: true, hasTrash: true, settings: settings) == .moveToTrash, "≠ Win: removable drives keep the Trash")
        #expect(TrashPolicy.effectiveMode(volumeUUID: volume, isRemovable: false, hasTrash: false, settings: settings) == .askToDeleteImmediately)
    }

    @Test func removableDrivesDeleteImmediatelyWhenConfigured() {
        var settings = AppSettings()
        settings.files.trashRemovableDrives = .deleteImmediately
        #expect(TrashPolicy.effectiveMode(volumeUUID: volume, isRemovable: true, hasTrash: true, settings: settings) == .deleteImmediately(.removableDrive))
        #expect(TrashPolicy.effectiveMode(volumeUUID: volume, isRemovable: false, hasTrash: true, settings: settings) == .moveToTrash)
    }

    @Test func perVolumeOverrideWinsOverTheClassDefault() {
        var settings = AppSettings()
        settings.files.trashRemovableDrives = .deleteImmediately
        settings.files.setRemovesImmediately(false, onVolume: volume)
        #expect(TrashPolicy.effectiveMode(volumeUUID: volume, isRemovable: true, hasTrash: true, settings: settings) == .moveToTrash)
        settings.files.setRemovesImmediately(true, onVolume: volume)
        #expect(TrashPolicy.effectiveMode(volumeUUID: volume, isRemovable: false, hasTrash: true, settings: settings) == .deleteImmediately(.volumeSetting))
    }

    @Test func confirmations() {
        var settings = AppSettings()
        #expect(!TrashPolicy.confirmsDeletion(mode: .moveToTrash, settings: settings), "D-10: Move to Trash asks only with files.confirmTrash")
        #expect(TrashPolicy.confirmsDeletion(mode: .deleteImmediately(.removableDrive), settings: settings))
        settings.files.confirmTrash = true
        #expect(TrashPolicy.confirmsDeletion(mode: .moveToTrash, settings: settings))
    }

    @Test func sizeLimit() {
        var settings = AppSettings()
        #expect(TrashPolicy.sizeLimitInBytes(settings: settings) == nil)
        settings.files.trashMaxSizeGB = 1
        #expect(TrashPolicy.sizeLimitInBytes(settings: settings) == 1_073_741_824)
        settings.view.sizeUnits = .decimal
        #expect(TrashPolicy.sizeLimitInBytes(settings: settings) == 1_000_000_000)
    }

    @Test func oldestItemsAreDeletedUntilBelowTheLimit() {
        func record(_ name: String, _ day: Double, _ size: Int64) -> TrashRecord {
            TrashRecord(trashedPath: name, trashVolumeUUID: "V", originalPath: name, originalVolumeUUID: "V",
                        dateDeleted: Date(timeIntervalSince1970: day * 86_400), size: size)
        }
        let records = [record("c", 3, 500), record("a", 1, 400), record("b", 2, 300), record("d", 4, 300)]
        let total: Int64 = 1500
        #expect(TrashPolicy.recordsToDelete(records, totalBytes: total, limit: 1000).map(\.trashedPath) == ["a", "b"])
        #expect(TrashPolicy.recordsToDelete(records, totalBytes: total, limit: 1100).map(\.trashedPath) == ["a", "b"], "until the total is below the limit")
        #expect(TrashPolicy.recordsToDelete(records, totalBytes: total, limit: 1200).map(\.trashedPath) == ["a"])
        #expect(TrashPolicy.recordsToDelete(records, totalBytes: total, limit: 1500).isEmpty, "a Trash at its limit is not exceeded")
        #expect(TrashPolicy.recordsToDelete(records, totalBytes: total, limit: 2000).isEmpty)
    }
}
