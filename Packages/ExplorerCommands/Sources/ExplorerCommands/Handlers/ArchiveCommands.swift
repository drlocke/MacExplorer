import ExplorerCore
import ExplorerModel
import ExplorerOperations
import Foundation

/// The archive commands (DEV-081 … DEV-089, D-57): Compress To ▸ ZIP / 7z / TAR File, Additional
/// Options… (Create Archive), Extract All…, Extract Here, Extract to “Name”, Extract To ▸, Delete
/// from Archive… and Filename Encoding ▸. The jobs are ExplorerOperations' `CompressJob`,
/// `ExtractJob` and `ZipUpdateJob`.
final class ArchiveCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    let commandIDs: [CommandID] = [
        .archiveCompressToMenu, .archiveCompressToZip, .archiveCompressTo7z, .archiveCompressToTar, .archiveCompressWithOptions,
        .archiveExtractAll, .archiveExtractHere, .archiveExtractToFolderNamed, .archiveExtractToMenu, .archiveDeleteFromArchive,
        .archiveFilenameEncoding,
    ]

    /// The payload identifier of Extract To ▸ Choose Folder….
    static let chooseFolderPayload = "chooseFolder"

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        switch command {
        case .archiveCompressToMenu, .archiveCompressToZip, .archiveCompressTo7z, .archiveCompressToTar:
            let enabled = canCompress(context)
            return CommandState.enabledIf(enabled).titled(command == .archiveCompressToMenu && enabled ? context.itemTitle(command) : nil)
        case .archiveCompressWithOptions:
            return .enabledIf(canCompress(context) && context.app.dialogs != nil)
        case .archiveExtractAll:
            return .enabledIf(archive(in: context) != nil && context.app.dialogs != nil)
        case .archiveExtractHere, .archiveExtractToMenu:
            return .enabledIf(archive(in: context) != nil)
        case .archiveExtractToFolderNamed:
            guard let archive = archive(in: context) else { return .disabled }
            return CommandState(title: .selection(.name(Self.baseName(of: archive))))
        case .archiveDeleteFromArchive:
            guard Self.zipEntries(in: context) != nil else { return context.surface == .contextMenu ? .hidden : .disabled }
            return .enabledIf(context.app.dialogs != nil)
        case .archiveFilenameEncoding:
            guard let zip = Self.zipArchive(in: context), let encodings = encodings(in: context) else { return .disabled }
            if case .string(let raw)? = context.payload {
                guard let encoding = ZipFormat.NameEncoding(rawValue: raw) else { return .disabled }
                return .toggle(encodings.nameEncoding(for: zip) == encoding)
            }
            return .enabled
        default:
            return .disabled
        }
    }

    /// The ZIP archive whose names Filename Encoding changes: the browsed archive, else the one
    /// selected ZIP file.
    static func zipArchive(in context: CommandContext) -> URL? {
        if case .archive(let archive, _)? = context.tab?.location, ArchiveFormat(fileName: archive.lastPathComponent) == .zip { return archive }
        guard let item = context.singleItem, item.archivePath == nil, ArchiveFormat(fileName: item.name) == .zip else { return nil }
        return item.url
    }

    /// The selected entries of one browsed ZIP archive (Delete from Archive…, DEV-082).
    static func zipEntries(in context: CommandContext) -> (archive: URL, entries: [String])? {
        let entries = context.items.compactMap { item -> (URL, String)? in
            guard let path = item.archivePath else { return nil }
            return (item.url, path)
        }
        guard !entries.isEmpty, entries.count == context.items.count, let archive = entries.first?.0,
              entries.allSatisfy({ $0.0.commandPath == archive.commandPath }), ArchiveFormat(fileName: archive.lastPathComponent) == .zip else {
            return nil
        }
        return (archive, entries.map(\.1))
    }

    /// The name-encoding control of the archive reader.
    private func encodings(in context: CommandContext) -> (any ArchiveNameEncodingControlling)? {
        environment.archiveEncodings ?? (context.app.services.locations.archives as? any ArchiveNameEncodingControlling)
    }

    /// Items can be compressed next to themselves: real files outside archives and the Trash.
    private func canCompress(_ context: CommandContext) -> Bool {
        !context.fileItems.isEmpty && context.archiveFree && !context.isInTrash
            && (context.capabilities.canCreateItems || context.isSearchResults || context.isTagView || context.isStoragePage || context.location == .home)
    }

    /// The one archive file the extract commands act on.
    private func archive(in context: CommandContext) -> URL? {
        guard let item = context.singleItem, !item.isFolderLike || item.kind == .archiveFolder, item.archivePath == nil,
              ArchiveFormat(fileName: item.name) != nil, !context.isInTrash else { return nil }
        return item.url
    }

    /// "Photos" for "Photos.zip" and "Backup" for "Backup.tar.gz".
    static func baseName(of archive: URL) -> String {
        NameGenerator.archiveBaseName(FileNameCodec.displayName(of: archive))
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        let settings = app.settings
        switch command {
        case .archiveCompressToMenu:
            return .performed
        case .archiveCompressToZip:
            return await compress(options: .zip(settings: settings), in: context)
        case .archiveCompressTo7z:
            return await compress(options: .sevenZip(settings: settings), in: context)
        case .archiveCompressToTar:
            return await compress(options: .tar(settings: settings), in: context)
        case .archiveCompressWithOptions:
            return await createArchive(in: context)
        case .archiveExtractAll:
            return await extractAll(in: context)
        case .archiveExtractHere:
            guard let archive = archive(in: context) else { return .unavailable }
            return await extract(archive, to: .here(archive.parentFolder), in: context)
        case .archiveExtractToFolderNamed:
            guard let archive = archive(in: context) else { return .unavailable }
            return await extract(archive, to: .newFolderNamedAfterArchive(in: archive.parentFolder), in: context)
        case .archiveExtractToMenu:
            return await extractTo(in: context)
        case .archiveDeleteFromArchive:
            return await deleteFromArchive(in: context)
        case .archiveFilenameEncoding:
            return changeEncoding(in: context)
        default:
            return .unhandled
        }
    }

    /// Delete from Archive… (DEV-082): a confirmation, then a `ZipUpdateJob` rewrites the archive
    /// without the entries.
    private func deleteFromArchive(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let (archive, entries) = Self.zipEntries(in: context), let dialogs = app.dialogs else { return .unavailable }
        let message = entries.count == 1
            ? ZipUpdateJob.deleteConfirmation(entryName: FileNameCodec.display(fromPOSIX: (entries[0] as NSString).lastPathComponent))
            : ZipUpdateJob.deleteConfirmation(count: entries.count)
        let request = AlertRequest(message: message, buttons: [AlertButton(id: "delete", title: CommandTexts.deleteButton, role: .destructive), .cancel],
                                   style: .warning)
        guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "delete" else { return .cancelled }
        let passwords = (app.services.jobs as? LiveJobFactory)?.passwords ?? ArchivePasswordStore()
        let job = ZipUpdateJob(archive: archive, change: .delete(entries: entries), namingStyle: app.settings[AppSettings.Keys.filesCopyNaming],
                               passwords: passwords)
        let id = await app.operations.submit(.job(job), origin: context.origin(selects: false))
        if let id {
            // The views of the archive show the rewritten entries once the job has finished.
            Task { [weak app] in
                guard let finished = await app?.operations.completion(of: id), finished.outcome != nil, let app else { return }
                Self.reloadViews(of: archive, in: app)
            }
        }
        return .submitted(id)
    }

    /// Drops the cached entry tree of an archive and reloads the tabs that browse it.
    static func reloadViews(of archive: URL, in app: AppModel) {
        app.archiveTrees.invalidate(archive)
        for tab in app.allTabs {
            if case .archive(let shown, _) = tab.location, shown.commandPath == archive.commandPath { tab.refresh() }
        }
    }

    /// Filename Encoding ▸ (DEV-089, payload `.string(<encoding>)`): the archive's names are read
    /// with another code page for the rest of the session; open views of it reload.
    private func changeEncoding(in context: CommandContext) -> CommandResult {
        let app = context.app
        guard case .string(let raw)? = context.payload, let encoding = ZipFormat.NameEncoding(rawValue: raw) else { return .performed }
        guard let zip = Self.zipArchive(in: context), let encodings = encodings(in: context) else { return .unavailable }
        encodings.setNameEncoding(encoding, for: zip)
        Self.reloadViews(of: zip, in: app)
        return .performed
    }

    private func compress(options: ArchiveCreationOptions, in context: CommandContext) async -> CommandResult {
        let urls = context.fileItems.map(\.url)
        guard !urls.isEmpty else { return .unavailable }
        let intent = FileOperationIntent.compress(items: urls, clickedItem: context.clickedItem?.url, destination: nil, baseName: nil, options: options)
        return .submitted(await context.app.operations.submit(intent, origin: context.origin(renaming: true)))
    }

    /// Additional Options… (DEV-088): the Create Archive sheet; the options are remembered
    /// without the password.
    private func createArchive(in context: CommandContext) async -> CommandResult {
        let app = context.app
        let items = context.fileItems
        guard let dialogs = app.dialogs, let first = context.clickedItem ?? items.first else { return .unavailable }
        let folder = first.url.parentFolder
        let suggested = NameGenerator.split(first.displayName, isFolder: first.isFolderLike).base
        let request = CreateArchiveRequest(items: items.map(\.url), destinationFolder: folder, suggestedBaseName: suggested,
                                           lastOptions: app.settings[AppSettings.Keys.uiCreateArchiveLastOptions])
        guard let result = await dialogs.createArchive(request, anchor: context.dialogAnchor) else { return .cancelled }
        app.set(result.options, for: AppSettings.Keys.uiCreateArchiveLastOptions)
        let options = ArchiveCreationOptions(sheet: result.options, includesMacMetadata: result.includesMacMetadata, password: result.password)
        let intent = FileOperationIntent.compress(items: items.map(\.url), clickedItem: first.url, destination: folder, baseName: result.baseName, options: options)
        return .submitted(await app.operations.submit(intent, origin: context.origin(renaming: true)))
    }

    /// Extract All… (DEV-083): the sheet proposes a folder named after the archive.
    private func extractAll(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let archive = archive(in: context), let dialogs = app.dialogs else { return .unavailable }
        let suggested = FileNameCodec.appending(displayName: Self.baseName(of: archive), to: archive.parentFolder, isDirectory: true)
        let request = ExtractArchiveRequest(archive: archive, suggestedDestination: suggested,
                                            showsFilesWhenComplete: app.settings[AppSettings.Keys.uiExtractArchiveShowWhenComplete])
        guard let result = await dialogs.extractArchive(request, anchor: context.dialogAnchor) else { return .cancelled }
        app.set(result.showsFilesWhenComplete, for: AppSettings.Keys.uiExtractArchiveShowWhenComplete)
        return await extract(archive, to: .folder(result.destination), showsFiles: result.showsFilesWhenComplete, in: context)
    }

    /// Extract To ▸ (DEV-081): a destination folder or Choose Folder…; the destination is
    /// recorded for the next menu.
    private func extractTo(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let archive = archive(in: context) else { return .unavailable }
        let folder: URL
        switch context.payload {
        case .url(let url)?:
            folder = url
        case .string(Self.chooseFolderPayload)?:
            guard let dialogs = app.dialogs else { return .unavailable }
            let recent = await app.stores.recentDestinations.destinations().filter(\.isEnabled).map(\.url)
            let request = FolderPickerRequest(purpose: .extractTo, itemCount: 1, recentDestinations: recent, initialFolder: archive.parentFolder)
            guard let chosen = await dialogs.chooseFolder(request, anchor: context.dialogAnchor) else { return .cancelled }
            folder = chosen
        default:
            return .performed
        }
        let result = await extract(archive, to: .newFolderNamedAfterArchive(in: folder), in: context)
        if result == .performed {
            await app.stores.recentDestinations.record(folder, operation: .extractTo, displayName: app.displayName(ofFolder: folder))
        }
        return result
    }

    private func extract(_ archive: URL, to destination: ExtractJob.Destination, showsFiles: Bool = false, in context: CommandContext) async -> CommandResult {
        let intent = FileOperationIntent.extract(archive: archive, destination: destination, entries: nil, innerFolder: "", showsFilesWhenComplete: showsFiles)
        return .submitted(await context.app.operations.submit(intent, origin: context.origin()))
    }
}
