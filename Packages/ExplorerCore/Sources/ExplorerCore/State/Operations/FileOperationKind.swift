import Foundation

/// The job kinds of the file operation engine (§4.2 ExplorerOperations, OPS-041…OPS-111, D-26).
public enum FileOperationKind: String, Hashable, Codable, Sendable, CaseIterable {
    /// Copy (paste of copied items, drag with ⌥, Copy To).
    case copy
    /// Move (paste of cut items, drag on the same volume, Move To).
    case move
    /// Duplicate (`Name - Copy`, OPS-005).
    case duplicate
    /// Move to the Trash.
    case moveToTrash
    /// Delete permanently (never undoable).
    case deletePermanently
    /// Restore from the Trash (D-47).
    case restoreFromTrash
    /// Empty the Trash (never undoable).
    case emptyTrash
    /// New Folder.
    case newFolder
    /// New Folder with Selection (OPS-100).
    case newFolderWithSelection
    /// New ▸ Text Document, templates … (OPS-096).
    case newDocument
    /// Paste as New File (OPS-008).
    case pasteAsNewFile
    /// Create an alias (D-11 naming).
    case createAlias
    /// Paste Alias (Windows "Paste shortcut", OPS-009).
    case pasteAlias
    /// Create a symbolic link.
    case createSymbolicLink
    /// Create a hard link (D-56).
    case createHardLink
    /// Create an internet shortcut (`.webloc`/`.url`, DEV-180).
    case createInternetShortcut
    /// Rename one item.
    case rename
    /// Several items renamed at once or with the Batch Rename sheet (OPS-091, OPS-094).
    case batchRename
    /// Create an archive.
    case compress
    /// Extract an archive.
    case extract
    /// Adding items to a ZIP archive that is browsed as a folder (DEV-082).
    case addToArchive
    /// Hidden, locked and other flags (VIEW-086, VIEWS-G250).
    case setAttributes
    /// Set Finder tags.
    case setTags
    /// Change owner, group or permissions.
    case setPermissions
    /// Metadata writes of the `PropertyWriter` (D-26).
    case writeProperties

    /// Whether a completed job registers an undo record (OPS-106, OPS-109). Permanent deletes and
    /// emptying the Trash are never undoable; elevated jobs are excluded by the caller (OPS-111).
    public var isUndoable: Bool {
        switch self {
        case .deletePermanently, .emptyTrash: false
        default: true
        }
    }

    /// Whether the job enumerates its sources first ("Discovering items…", OPS-046, OPS-080).
    public var discoversItems: Bool {
        switch self {
        case .copy, .move, .duplicate, .deletePermanently, .emptyTrash, .compress, .extract, .addToArchive, .restoreFromTrash: true
        default: false
        }
    }

    /// Whether the job transfers data and counts against `files.parallelJobsPerVolume`
    /// (OPS-047).
    public var usesVolumeAdmission: Bool {
        switch self {
        case .copy, .move, .duplicate, .compress, .extract, .addToArchive, .restoreFromTrash: true
        default: false
        }
    }

    /// Whether the job can raise name conflicts (OPS-059).
    public var canConflict: Bool {
        switch self {
        case .copy, .move, .duplicate, .restoreFromTrash, .extract, .addToArchive, .rename, .batchRename: true
        default: false
        }
    }

    /// Whether the job creates new items (undo moves them to the Trash, OPS-109).
    public var createsItems: Bool {
        switch self {
        case .copy, .duplicate, .newFolder, .newFolderWithSelection, .newDocument, .pasteAsNewFile, .createAlias,
             .pasteAlias, .createSymbolicLink, .createHardLink, .createInternetShortcut, .compress, .extract:
            true
        default: false
        }
    }

    /// Whether the job only changes metadata in place.
    public var changesMetadataOnly: Bool {
        switch self {
        case .setAttributes, .setTags, .setPermissions, .writeProperties: true
        default: false
        }
    }

    /// The undo action registered for the kind (OPS-108). A cut-paste registers Move and a
    /// copy-paste Copy, so the clipboard needs no kind of its own.
    public var undoAction: UndoRecord.Action {
        switch self {
        case .copy: .copy
        case .move: .move
        case .duplicate: .duplicate
        case .moveToTrash: .moveToTrash
        case .deletePermanently, .emptyTrash: .moveToTrash
        case .restoreFromTrash: .restore
        case .newFolder: .newFolder
        case .newFolderWithSelection: .newFolderWithSelection
        case .newDocument: .newDocument
        case .pasteAsNewFile: .paste
        case .createAlias: .createAlias
        case .pasteAlias: .pasteAlias
        case .createSymbolicLink: .createSymbolicLink
        case .createHardLink: .createHardLink
        case .createInternetShortcut: .createInternetShortcut
        case .rename: .rename
        case .batchRename: .batchRename
        case .compress: .compress
        case .extract: .extract
        case .addToArchive: .addToArchive
        case .setAttributes: .changeAttributes
        case .setTags: .changeTags
        case .setPermissions: .changePermissions
        case .writeProperties: .changeProperties
        }
    }

    /// The row header of the File Operations window (OPS-041): "Copying 3 items from “A” to
    /// “B”" / „3 Objekte werden von „A“ nach „B“ kopiert“. For ``extract`` the source is the
    /// archive's name.
    public func headline(itemCount: Int, sourceName: String?, destinationName: String?) -> String {
        let source = sourceName ?? ""
        let destination = destinationName ?? ""
        switch self {
        case .copy: return loc("operation.headline.copy \(itemCount) \(source) \(destination)")
        case .move: return loc("operation.headline.move \(itemCount) \(source) \(destination)")
        case .duplicate: return loc("operation.headline.duplicate \(itemCount) \(destination)")
        case .moveToTrash: return loc("operation.headline.moveToTrash \(itemCount)")
        case .deletePermanently: return loc("operation.headline.delete \(itemCount)")
        case .emptyTrash: return loc("operation.headline.emptyTrash")
        case .restoreFromTrash: return loc("operation.headline.restore \(itemCount)")
        case .compress: return loc("operation.headline.compress \(itemCount) \(destination)")
        case .extract:
            // "Extracting 2 items from “Archive.zip” to “Desktop”" (DEV-081); before the entries
            // are counted (Extract All of a large archive) the header names only the archive.
            guard itemCount > 0 else { return loc("operation.headline.extract \(source) \(destination)") }
            return loc("operation.headline.extract \(itemCount) \(source) \(destination)")
        case .addToArchive: return loc("operation.headline.addToArchive \(itemCount) \(destination)")
        case .rename, .batchRename: return loc("operation.headline.rename \(itemCount)")
        case .newFolder, .newFolderWithSelection, .newDocument, .pasteAsNewFile, .createAlias, .pasteAlias,
             .createSymbolicLink, .createHardLink, .createInternetShortcut:
            return loc("operation.headline.create \(itemCount) \(destination)")
        case .setAttributes, .setTags, .setPermissions, .writeProperties:
            return loc("operation.headline.changeProperties \(itemCount)")
        }
    }
}
