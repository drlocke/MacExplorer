import ExplorerCore
import ExplorerFileSystem
import ExplorerModel
import ExplorerOperations
import ExplorerSystem
import Foundation

/// The Trash commands (DEV-099 … DEV-106, DEVICES-G7, DEVICES-G8, PANE-034, D-47): Empty Trash…,
/// Empty Trash on This Volume…, Restore / Restore Selected Items, Restore All Items, Restore
/// To… and Trash Settings…. Show Delete Confirmation is a file command (``FileCommands``).
///
/// Restore uses the original location the Trash inventory found (MacExplorer's ledger, then
/// Finder's put-back records); items whose original volume is not connected offer Restore To….
/// Without Full Disk Access the Trash is emptied through Finder (DEV-106).
final class TrashCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    let commandIDs: [CommandID] = [.trashEmpty, .trashEmptyVolume, .trashRestore, .trashRestoreAll, .trashRestoreTo, .trashSettings]

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        let app = context.app
        switch command {
        case .trashEmpty:
            if app.trash.needsFullDiskAccess { return .enabledIf(environment.finder != nil) }
            return .enabledIf(!app.trash.isEmpty)
        case .trashEmptyVolume:
            guard let volume = trashVolume(in: context) else { return context.surface == .contextMenu ? .hidden : .disabled }
            return CommandState(isEnabled: true, title: .selection(.name(VolumeNaming.displayName(for: volume))))
        case .trashRestore:
            let items = trashItems(in: context)
            guard !items.isEmpty else { return .disabled }
            var state = CommandState.enabled
            if context.surface == .commandBar || context.targetKind == nil {
                state.title = items.count > 1 ? .selection(.count(items.count)) : .selection(.variant(.restoreSelected))
            }
            return state
        case .trashRestoreAll:
            return .enabledIf(context.isInTrash && !app.trash.isEmpty)
        case .trashRestoreTo:
            return .enabledIf(!trashItems(in: context).isEmpty && app.dialogs != nil)
        case .trashSettings:
            return .enabledIf(app.dialogs != nil)
        default:
            return .disabled
        }
    }

    /// The selected items of the Trash view.
    private func trashItems(in context: CommandContext) -> [FileItem] {
        guard context.isInTrash else { return [] }
        return context.fileItems
    }

    /// The volume Empty Trash on This Volume… empties: a clicked volume, or the one volume the
    /// selected Trash items are on.
    private func trashVolume(in context: CommandContext) -> VolumeRecord? {
        let app = context.app
        if let item = context.clickedItem ?? context.singleItem, item.kind == .volume {
            guard let volume = app.volumes.volume(mountedAt: item.url), !volume.isNetworkVolume, volume.capabilities.supportsTrash else { return nil }
            return volume
        }
        guard context.isInTrash, !context.fileItems.isEmpty else { return nil }
        let roots = Set(context.fileItems.compactMap { app.trash.trashItem(for: $0.id)?.root.volumeRoot.commandPath })
        guard roots.count == 1, let root = roots.first else { return nil }
        return app.volumes.volume(mountedAt: URL(filePath: root, directoryHint: .isDirectory))
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        switch command {
        case .trashEmpty:
            return await emptyTrash(in: context)
        case .trashEmptyVolume:
            return await emptyVolumeTrash(in: context)
        case .trashRestore:
            return await restore(trashItems(in: context), to: nil, in: context)
        case .trashRestoreAll:
            let items = app.trash.items
            guard !items.isEmpty else { return .unavailable }
            if DeleteConfirmation.restoreAllNeedsConfirmation(count: items.count), let dialogs = app.dialogs {
                let confirmation = DeleteConfirmation(kind: .restoreAll, names: items.prefix(1).map(\.displayName), count: items.count)
                guard await dialogs.confirmDelete(confirmation, anchor: context.dialogAnchor).confirmed else { return .cancelled }
            }
            return await restore(items, to: nil, in: context)
        case .trashRestoreTo:
            return await restoreTo(in: context)
        case .trashSettings:
            app.dialogs?.showSettings(tab: .files)
        default:
            return .unhandled
        }
        return .performed
    }

    /// Empty Trash… (DEV-100): the engine's confirmation with the item count; without Full Disk
    /// Access Finder empties it after the same confirmation (DEV-106).
    private func emptyTrash(in context: CommandContext) async -> CommandResult {
        let app = context.app
        let trash = app.trash
        if trash.needsFullDiskAccess {
            guard let finder = environment.finder else { return .unavailable }
            if let dialogs = app.dialogs {
                let confirmation = DeletePlanner.emptyTrashConfirmation(itemCount: max(trash.itemCount, 1), hasItemsOnDisconnectedDrives: false)
                guard await dialogs.confirmDelete(confirmation, anchor: context.dialogAnchor).confirmed else { return .cancelled }
            }
            do throws(ExplorerError) {
                try await finder.emptyTrashWithFinder()
            } catch {
                context.report(error)
            }
            trash.setNeedsRescan()
            return .performed
        }
        guard !trash.isEmpty else { return .unavailable }
        let id = await app.operations.emptyTrash(volume: nil, itemCount: trash.itemCount, hasItemsOnDisconnectedDrives: trash.hasItemsOnDisconnectedDrives,
                                                 origin: context.origin(selects: false))
        return .submitted(id)
    }

    /// Empty Trash on This Volume… (DEV-100, DEVICES-G7): the volume's Trash only.
    private func emptyVolumeTrash(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let volume = trashVolume(in: context) else { return .unavailable }
        var count = app.trash.snapshot?.items.filter { $0.root.volumeRoot.commandPath == volume.mountPoint.commandPath }.count ?? 0
        if count == 0, let drives = environment.drives { count = await drives.trashSummary(of: volume)?.itemCount ?? 0 }
        guard count > 0 else {
            context.report(CommandTexts.volumeTrashEmpty(VolumeNaming.displayName(for: volume)))
            return .performed
        }
        let id = await app.operations.emptyTrash(volume: volume.mountPoint, itemCount: count, origin: context.origin(selects: false))
        return .submitted(id)
    }

    /// Restores items to their original folders (or into `folder`); items whose original volume
    /// is disconnected or unknown ask for Restore To… first (DEV-099).
    private func restore(_ items: [FileItem], to folder: URL?, in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard !items.isEmpty else { return .unavailable }
        let restoreItems = items.map { item -> RestoreItem in
            let trashItem = app.trash.trashItem(for: item.id)
            // DEVICES-G11: items deleted on other computers ask once; a Windows Recycle Bin item
            // takes its `$I…` information file with it.
            return RestoreItem(trashedURL: item.url, originalURL: trashItem?.restorePath.map { URL(filePath: $0) }, ledgerRecordID: trashItem?.record?.id,
                               windowsInfoURL: trashItem?.windowsInfoURL, isFromOtherComputer: trashItem?.isFromOtherComputer ?? false)
        }
        if folder == nil, let services = environment.operationServices ?? (app.services.jobs as? LiveJobFactory)?.services {
            let availability = await Task.detached { RestorePlanner.availability(of: restoreItems, services: services) }.value
            if let (index, blocked) = availability.enumerated().first(where: { $0.element.isBlocked }),
               let message = blocked.message(itemName: items[index].displayName) {
                guard let dialogs = app.dialogs else {
                    context.report(message, error: true)
                    return .performed
                }
                let request = AlertRequest(message: message, buttons: [AlertButton(id: "restoreTo", title: CommandCatalog.title(of: .trashRestoreTo), role: .default),
                                                                        .cancel], style: .warning)
                guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "restoreTo" else { return .cancelled }
                return await restoreTo(items, in: context)
            }
        }
        return .submitted(await app.operations.submit(.restore(items: restoreItems, destination: folder), origin: context.origin(selects: false)))
    }

    /// Restore To…: the folder picker, then everything goes into the chosen folder.
    private func restoreTo(in context: CommandContext) async -> CommandResult {
        await restoreTo(trashItems(in: context), in: context)
    }

    private func restoreTo(_ items: [FileItem], in context: CommandContext) async -> CommandResult {
        guard !items.isEmpty, let dialogs = context.app.dialogs else { return .unavailable }
        let request = FolderPickerRequest(purpose: .chooseFolder, itemCount: items.count, initialFolder: context.app.homeDirectory)
        guard let folder = await dialogs.chooseFolder(request, anchor: context.dialogAnchor) else { return .cancelled }
        return await restore(items, to: folder, in: context)
    }
}

extension RestoreAvailability {
    /// Whether Restore cannot proceed without a destination.
    var isBlocked: Bool {
        if case .ready = self { return false }
        return true
    }
}
