import ExplorerCore
import ExplorerOperations
import Foundation

/// What the user wants done; ``FileOperationCenter`` turns it into an `OperationJob` through
/// an ``OperationJobBuilding`` and submits it to the engine.
public nonisolated enum FileOperationIntent: Sendable {
    /// Copy items into a folder (Paste of a copy, ⌥-drop, Copy To).
    case copy(sources: [URL], destination: URL)
    /// Move items into a folder (Paste of a cut, drop on the same volume, Move To, ⌥⌘V).
    case move(sources: [URL], destination: URL)
    /// Duplicate items in place (`file.duplicate`, ⌥-drag within the folder).
    case duplicate(items: [URL])
    /// A transfer with explicit destination names (rename merges, promises from a staging folder).
    case transfer(mode: TransferJob.Mode, items: [TransferItem])
    /// Copy items of a comparison to the other side (CMP-008): missing folders are created, and
    /// the files in `replacements` (by path) are replaced without another question while they
    /// are still the ones the preview showed.
    case comparisonCopy(items: [TransferItem], replacements: [String: TransferJob.ApprovedReplacement])
    /// Move or copy items for an automatic rule and create the target folders that are missing
    /// (RULE-005: one folder per month).
    case ruleTransfer(mode: TransferJob.Mode, items: [TransferItem])
    /// Move to Trash; `confirmed` when the one confirmation was already shown.
    case moveToTrash(items: [URL], confirmed: Bool)
    /// Delete permanently (confirmed by the caller).
    case deletePermanently(items: [URL])
    /// Restore items from the Trash (to their original locations or a folder).
    case restore(items: [RestoreItem], destination: URL?)
    /// Empty the Trash (of one volume or all).
    case emptyTrash(volume: URL?)
    /// New Folder (⇧⌘N); `name` nil = "New folder".
    case newFolder(in: URL, name: String?)
    /// New Folder with Selection.
    case newFolderWithSelection(items: [URL], in: URL)
    /// A new document with contents (Paste as New File, built-in templates).
    case newDocument(in: URL, name: String, content: NewDocumentJob.Content, kind: FileOperationKind)
    /// A new item from a template (New ▸, D-44).
    case newItem(template: NewItemTemplate, in: URL)
    /// Rename one item.
    case rename(item: URL, newName: String)
    /// Rename several items as one undo step (OPS-091, OPS-094).
    case batchRename([BatchRenameEntry])
    /// Aliases (Create Alias, Paste Alias) or, with `files.aliasKind = symbolicLink`, symbolic links.
    case createAliases(targets: [URL], in: URL?, kind: FileOperationKind)
    /// One alias with a typed name (File ▸ New ▸ Alias…, OPS-102): validated like every new
    /// name and numbered when taken ("Report (2)"); with `files.aliasKind = symbolicLink` a
    /// symbolic link, like Create Alias. Built by ``createAliases(targets:in:kind:name:)``.
    case createNamedAlias(target: URL, in: URL, name: String)
    /// A symbolic link.
    case createSymbolicLink(target: URL, in: URL, name: String?)
    /// A hard link to a file (`file.newHardLink`, OPS-104; `name` nil = "<name> - Link").
    case createHardLink(target: URL, in: URL, name: String?)
    /// An internet shortcut (dropped web URLs, OPS-035).
    case createInternetShortcut(link: URL, title: String?, in: URL)
    /// An internet shortcut with a typed name (File ▸ New ▸ Alias… for a web address,
    /// OPS-102): validated like every new name (an invalid one fails with `.invalidName`) and
    /// numbered when taken. Built by ``createInternetShortcut(link:title:in:name:)``.
    case createNamedInternetShortcut(link: URL, title: String?, in: URL, name: String)
    /// A location file for an address that is not a web page (`smb://`, `afp://`, `ftp://`,
    /// `vnc://` …; File ▸ New ▸ Alias…, OPS-102): `name` is the typed name (`nil` uses the host).
    /// Its kind is that of an internet shortcut; Undo moves the file to the Trash. Choose it with
    /// `LocationFileJob.isLocationAddress(_:)`.
    case createLocationFile(address: URL, in: URL, name: String?)
    /// Compress to an archive.
    case compress(items: [URL], clickedItem: URL?, destination: URL?, baseName: String?, options: ArchiveCreationOptions)
    /// Add items to a ZIP archive as entries of `innerFolder` ("" = the archive root): a drop
    /// onto a ZIP item (OPS-032) or a paste into a browsed archive (DEV-082).
    case addToArchive(archive: URL, items: [URL], innerFolder: String)
    /// Extract an archive or some of its entries (DEV-081, DEV-083).
    case extract(archive: URL, destination: ExtractJob.Destination, entries: [String]?, innerFolder: String, showsFilesWhenComplete: Bool)
    /// Write properties: tags, comments, ratings, embedded metadata (D-26).
    case writeProperties(targets: [URL], changes: [PropertyChange])
    /// Change attributes with a scope (Confirm Attribute Changes).
    case setAttributes(targets: [URL], changes: [PropertyChange], scope: AttributeJob.Scope)
    /// Change permissions (Properties ▸ Security).
    case setPermissions(targets: [URL], operation: PermissionsJob.Operation)
    /// Point an alias at a new original under the same name (Fix Alias…, Select New Original…,
    /// the Alias tab's [Change Target…]; DEV-177, DEV-178, PANE-154). Undoable.
    case replaceAliasTarget(alias: URL, newTarget: URL)
    /// Point a symbolic link at a new target under the same name (the editable Target field of
    /// a symbolic link, Fix Alias… of a link; PANE-154, DEV-177). A relative link stays relative.
    case retargetSymbolicLink(link: URL, newTarget: URL)
    /// Change the address of an Internet shortcut (`.webloc`, `.url` …; the editable URL field
    /// of Properties ▸ Link, PANE-158). Check the typed text with
    /// `InternetShortcutUpdateJob.validatedURL(_:)` first.
    case updateInternetShortcut(file: URL, url: URL)
    /// A job built elsewhere (undo jobs, jobs with passwords).
    case job(any OperationJob)

    /// The operation kind.
    public var kind: FileOperationKind {
        switch self {
        case .copy: .copy
        case .move: .move
        case .duplicate: .duplicate
        case .comparisonCopy: .copy
        case .transfer(let mode, _), .ruleTransfer(let mode, _): mode == .move ? .move : (mode == .duplicate ? .duplicate : .copy)
        case .moveToTrash: .moveToTrash
        case .deletePermanently: .deletePermanently
        case .restore: .restoreFromTrash
        case .emptyTrash: .emptyTrash
        case .newFolder: .newFolder
        case .newFolderWithSelection: .newFolderWithSelection
        case .newDocument(_, _, _, let kind): kind
        case .newItem: .newDocument
        case .rename: .rename
        case .batchRename: .batchRename
        case .createAliases(_, _, let kind): kind
        case .createNamedAlias: .createAlias
        case .createSymbolicLink: .createSymbolicLink
        case .createHardLink: .createHardLink
        case .createInternetShortcut, .createNamedInternetShortcut, .createLocationFile: .createInternetShortcut
        case .compress: .compress
        case .addToArchive: .addToArchive
        case .extract: .extract
        case .writeProperties: .writeProperties
        case .setAttributes: .setAttributes
        case .setPermissions: .setPermissions
        case .replaceAliasTarget, .retargetSymbolicLink, .updateInternetShortcut: .writeProperties
        case .job(let job): job.kind
        }
    }

    /// The folder the operation writes into (drop-box preflight, selection after paste).
    public var destinationFolder: URL? {
        switch self {
        case .copy(_, let destination), .move(_, let destination): destination
        case .transfer(_, let items), .ruleTransfer(_, let items), .comparisonCopy(let items, _): items.first?.destinationFolder
        case .duplicate(let items): items.first?.deletingLastPathComponent()
        case .newFolder(let folder, _), .newFolderWithSelection(_, let folder), .newDocument(let folder, _, _, _), .newItem(_, let folder): folder
        case .createAliases(let targets, let folder, _): folder ?? targets.first?.deletingLastPathComponent()
        case .createNamedAlias(_, let folder, _): folder
        case .createSymbolicLink(_, let folder, _), .createHardLink(_, let folder, _), .createInternetShortcut(_, _, let folder): folder
        case .createNamedInternetShortcut(_, _, let folder, _), .createLocationFile(_, let folder, _): folder
        case .addToArchive(let archive, _, _): archive.deletingLastPathComponent()
        case .compress(let items, let clicked, let destination, _, _): destination ?? (clicked ?? items.first)?.deletingLastPathComponent()
        case .extract(_, let destination, _, _, _): destination.folder
        case .restore(_, let destination): destination
        case .moveToTrash, .deletePermanently, .emptyTrash, .rename, .batchRename, .writeProperties, .setAttributes, .setPermissions, .job,
             .replaceAliasTarget, .retargetSymbolicLink, .updateInternetShortcut:
            nil
        }
    }

    /// The number of items the operation concerns (announcements, the drop-box warning).
    public var itemCount: Int {
        switch self {
        case .copy(let sources, _), .move(let sources, _): sources.count
        case .transfer(_, let items), .ruleTransfer(_, let items), .comparisonCopy(let items, _): items.count
        case .duplicate(let items), .moveToTrash(let items, _), .deletePermanently(let items): items.count
        case .restore(let items, _): items.count
        case .newFolderWithSelection(let items, _): items.count
        case .batchRename(let entries): entries.count
        case .createAliases(let targets, _, _): targets.count
        case .compress(let items, _, _, _, _): items.count
        case .addToArchive(_, let items, _): items.count
        case .extract(_, _, let entries, _, _): entries?.count ?? 1
        case .writeProperties(let targets, _), .setAttributes(let targets, _, _), .setPermissions(let targets, _): targets.count
        case .emptyTrash, .newFolder, .newDocument, .newItem, .rename, .createNamedAlias, .createSymbolicLink, .createHardLink,
             .createInternetShortcut, .createNamedInternetShortcut, .createLocationFile, .job, .replaceAliasTarget, .retargetSymbolicLink,
             .updateInternetShortcut: 1
        }
    }

    /// Aliases with an optional typed name (OPS-102): a name applies to exactly one target in a
    /// known folder (``createNamedAlias(target:in:name:)``); otherwise, and without a name, the
    /// aliases are named in the alias style like ``createAliases(targets:in:kind:)``.
    public static func createAliases(targets: [URL], in folder: URL?, kind: FileOperationKind, name: String?) -> FileOperationIntent {
        if let name, targets.count == 1, let target = targets.first, let folder, kind == .createAlias {
            return .createNamedAlias(target: target, in: folder, name: name)
        }
        return .createAliases(targets: targets, in: folder, kind: kind)
    }

    /// An internet shortcut with an optional typed name (OPS-102): with a name,
    /// ``createNamedInternetShortcut(link:title:in:name:)``; without one, the title or the host
    /// names it like ``createInternetShortcut(link:title:in:)``.
    public static func createInternetShortcut(link: URL, title: String?, in folder: URL, name: String?) -> FileOperationIntent {
        if let name { return .createNamedInternetShortcut(link: link, title: title, in: folder, name: name) }
        return .createInternetShortcut(link: link, title: title, in: folder)
    }
}

/// Where an operation was started (selection after paste, sheets, announcements).
public nonisolated struct OperationOrigin: Hashable, Sendable {
    /// The window the operation belongs to (sheets appear on it while the job is fast).
    public var windowID: UUID?
    /// The tab that selects the results (OPS-011).
    public var tabID: UUID?
    /// Whether the results are selected and revealed afterwards.
    public var selectsResults: Bool
    /// Whether new items enter rename mode (New Folder, Paste as New File, OPS-095).
    public var renamesResult: Bool
    /// An undo action name that replaces the job's own (multi-item rename is "Rename", OPS-091).
    public var undoActionOverride: UndoRecord.Action?
    /// Whether the outcome's undo record is registered (undo and redo jobs register through
    /// the ``UndoCoordinator`` themselves).
    public var registersUndo: Bool
    /// An automatic rule started the operation (RULE-007): the File Operations window does not
    /// open by itself and VoiceOver does not announce it.
    public var isAutomatic = false

    /// An origin.
    public init(windowID: UUID? = nil, tabID: UUID? = nil, selectsResults: Bool = true, renamesResult: Bool = false,
                undoActionOverride: UndoRecord.Action? = nil, registersUndo: Bool = true) {
        self.windowID = windowID
        self.tabID = tabID
        self.selectsResults = selectsResults
        self.renamesResult = renamesResult
        self.undoActionOverride = undoActionOverride
        self.registersUndo = registersUndo
    }

    /// No window or tab (Dock menu, Apple Events).
    public static let none = OperationOrigin(selectsResults: false)
    /// An automatic rule (RULE-007).
    public static let automaticRule: OperationOrigin = {
        var origin = OperationOrigin(selectsResults: false, registersUndo: false)
        origin.isAutomatic = true
        return origin
    }()
}

/// A planned Move to Trash or Delete Permanently: the one confirmation to show and the job to
/// submit after it (OPS-076, OPS-077, DEVICES-G6, MAC-G041).
public nonisolated struct DeleteRequestPlan: Sendable {
    /// The confirmation to show first, `nil` when the operation starts without asking.
    public var confirmation: DeleteConfirmation?
    /// The volume of the one-time removable-drive tip (DEVICES-G6), if it applies.
    public var removableDriveTipVolumeName: String?
    /// The job to submit after the confirmation was accepted.
    public var job: any OperationJob

    /// A plan.
    public init(confirmation: DeleteConfirmation?, removableDriveTipVolumeName: String? = nil, job: any OperationJob) {
        self.confirmation = confirmation
        self.removableDriveTipVolumeName = removableDriveTipVolumeName
        self.job = job
    }
}

/// Builds jobs from intents (ExplorerOperations' job types over the engine's services).
public nonisolated protocol OperationJobBuilding: Sendable {
    /// The job for an intent under the current settings.
    func makeJob(for intent: FileOperationIntent, settings: AppSettings) throws -> any OperationJob
    /// Plans a delete (one confirmation per operation, OPS-076, OPS-077, MAC-G041 …).
    func planDelete(_ items: [URL], permanently: Bool, settings: AppSettings) async -> DeleteRequestPlan
}

/// The production job factory.
public nonisolated struct LiveJobFactory: OperationJobBuilding {
    /// The engine's services.
    public let services: OperationServices
    /// The archive reader for extraction (ExplorerFileSystem's `ArchiveReader`).
    public let archiveReader: any ArchiveReading
    /// Runs archive tools.
    public let processRunner: any ProcessRunning
    /// Session passwords of archives.
    public let passwords: ArchivePasswordStore
    /// Where Replace sends overwritten items during extraction.
    public let replacedItemTrash: any ReplacedItemTrash

    /// A factory.
    public init(services: OperationServices, archiveReader: any ArchiveReading, processRunner: any ProcessRunning,
                passwords: ArchivePasswordStore = ArchivePasswordStore(), replacedItemTrash: any ReplacedItemTrash = SystemReplacedItemTrash()) {
        self.services = services
        self.archiveReader = archiveReader
        self.processRunner = processRunner
        self.passwords = passwords
        self.replacedItemTrash = replacedItemTrash
    }

    public func makeJob(for intent: FileOperationIntent, settings: AppSettings) throws -> any OperationJob {
        let naming = settings[AppSettings.Keys.filesCopyNaming]
        switch intent {
        case .copy(let sources, let destination):
            return TransferJob(mode: .copy, sources: sources, destination: destination, services: services)
        case .move(let sources, let destination):
            return TransferJob(mode: .move, sources: sources, destination: destination, services: services)
        case .duplicate(let items):
            return TransferJob.duplicate(items, services: services)
        case .transfer(let mode, let items):
            return TransferJob(mode: mode, items: items, services: services)
        case .comparisonCopy(let items, let replacements):
            return TransferJob(mode: .copy, items: items, services: services,
                               options: TransferJob.Options(createsMissingFolders: true, approvedReplacements: replacements))
        case .ruleTransfer(let mode, let items):
            return TransferJob(mode: mode, items: items, services: services, options: TransferJob.Options(createsMissingFolders: true))
        case .moveToTrash(let items, let confirmed):
            return MoveToTrashJob(items: items, services: services, confirmation: confirmed ? .alreadyConfirmed : .askInJob)
        case .deletePermanently(let items):
            return DeletePermanentlyJob(items: items, services: services)
        case .restore(let items, let destination):
            return RestoreJob(items: items, destinationFolder: destination, services: services)
        case .emptyTrash(let volume):
            return EmptyTrashJob(volume: volume, services: services)
        case .newFolder(let folder, let name):
            return NewFolderJob(in: folder, baseName: name, services: services)
        case .newFolderWithSelection(let items, let folder):
            return NewFolderWithSelectionJob(items: items, in: folder, services: services)
        case .newDocument(let folder, let name, let content, let kind):
            return NewDocumentJob(in: folder, name: name, content: content, kind: kind, services: services)
        case .newItem(let template, let folder):
            return NewItemJob(template: template, destination: folder, namingStyle: naming)
        case .rename(let item, let newName):
            return RenameJob(item: item, newName: newName, services: services)
        case .batchRename(let entries):
            return BatchRenameJob(renames: entries.map { (url: $0.url, name: $0.newName) }, services: services)
        case .createAliases(let targets, let folder, let kind):
            if settings[AppSettings.Keys.filesAliasKind] == .symbolicLink, let folder, targets.count == 1, let target = targets.first {
                return SymbolicLinkJob(target: target, in: folder, services: services)
            }
            return CreateAliasJob(targets: targets, in: folder, kind: kind, services: services)
        case .createNamedAlias(let target, let folder, let name):
            // The alias job validates and numbers the typed name; it also writes a symbolic link
            // with `files.aliasKind = symbolicLink` and offers the Desktop for a folder that is
            // not writable.
            return CreateAliasJob(targets: [target], in: folder, kind: .createAlias, name: name, services: services)
        case .createSymbolicLink(let target, let folder, let name):
            return SymbolicLinkJob(target: target, in: folder, name: name, services: services)
        case .createHardLink(let target, let folder, let name):
            return HardLinkJob(target: target, in: folder, name: name, services: services)
        case .createInternetShortcut(let link, let title, let folder):
            return InternetShortcutJob(link: link, title: title, in: folder, services: services)
        case .createNamedInternetShortcut(let link, let title, let folder, let name):
            return InternetShortcutJob(link: link, title: title, in: folder, name: name, services: services)
        case .createLocationFile(let address, let folder, let name):
            return LocationFileJob(address: address, in: folder, name: name, services: services)
        case .compress(let items, let clicked, let destination, let baseName, let options):
            return CompressJob(items: items, clickedItem: clicked, destinationFolder: destination, baseName: baseName, options: options,
                               namingStyle: naming, processRunner: processRunner)
        case .addToArchive(let archive, let items, let innerFolder):
            return ZipUpdateJob(archive: archive, change: .add(items: items, innerFolder: innerFolder), namingStyle: naming, passwords: passwords)
        case .extract(let archive, let destination, let entries, let innerFolder, let shows):
            return ExtractJob(archive: archive, destination: destination, entries: entries, innerFolder: innerFolder,
                              showsExtractedFilesWhenComplete: shows, namingStyle: naming, reader: archiveReader, passwords: passwords,
                              trash: replacedItemTrash, ubiquity: services.ubiquity)
        case .writeProperties(let targets, let changes):
            return PropertyWriteJob(targets: targets, changes: changes)
        case .setAttributes(let targets, let changes, let scope):
            return AttributeJob(targets: targets, changes: changes, scope: scope)
        case .setPermissions(let targets, let operation):
            return PermissionsJob(targets: targets, operation: operation)
        case .replaceAliasTarget(let alias, let newTarget):
            return ReplaceAliasJob(alias: alias, newTarget: newTarget)
        case .retargetSymbolicLink(let link, let newTarget):
            return SymbolicLinkRetargetJob(link: link, newTarget: newTarget)
        case .updateInternetShortcut(let file, let url):
            return InternetShortcutUpdateJob(file: file, url: url)
        case .job(let job):
            return job
        }
    }

    public func planDelete(_ items: [URL], permanently: Bool, settings: AppSettings) async -> DeleteRequestPlan {
        let plan = await DeletePlanner.plan(items, permanently: permanently, settings: settings, services: services)
        return DeleteRequestPlan(confirmation: plan.confirmation, removableDriveTipVolumeName: plan.removableDriveTipVolumeName,
                                 job: plan.job(services: services))
    }
}
