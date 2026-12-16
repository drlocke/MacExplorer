import ExplorerCore
import ExplorerModel
import ExplorerOperations
import Foundation

/// The buttons of the "You don't currently have permission to access this folder" page
/// (DEV-162): Open as Administrator (Read-Only) and Get Access Permanently…. Both act on the
/// folder the page shows (payload `.url(folder)`, else the folder of a tab that shows the
/// access-denied placeholder). Privacy-protected folders show the DEV-200 guidance instead and
/// never reach these commands; they are not in the menu bar (`MenuLayout.menuBarExclusions`).
final class FolderAccessCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    let commandIDs: [CommandID] = [.fileOpenAsAdministrator, .fileGetAccessPermanently]

    /// The folder the access-denied page shows: the payload's folder, else the folder of the
    /// tab while it shows the access-denied placeholder.
    static func deniedFolder(in context: CommandContext) -> URL? {
        if case .url(let url)? = context.payload, url.isFileURL { return url }
        guard let tab = context.tab, case .accessDenied? = tab.placeholder else { return nil }
        return tab.folderURL
    }

    /// Whether the permissions of `folder` can be changed: not on a network or read-only volume
    /// (an ACL entry cannot be added there).
    static func canChangePermissions(of folder: URL, in app: AppModel) -> Bool {
        guard let volume = app.volumes.volume(containing: folder) else { return true }
        return !volume.isNetworkVolume && !volume.isReadOnly
    }

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        guard let folder = Self.deniedFolder(in: context) else { return .hidden }
        switch command {
        case .fileOpenAsAdministrator:
            return .enabledIf(environment.administratorFolders != nil && context.tab != nil)
        case .fileGetAccessPermanently:
            return .enabledIf(environment.privileged != nil && context.app.dialogs != nil && Self.canChangePermissions(of: folder, in: context.app))
        default:
            return .disabled
        }
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        switch command {
        case .fileOpenAsAdministrator:
            return await openAsAdministrator(in: context)
        case .fileGetAccessPermanently:
            return await getAccessPermanently(in: context)
        default:
            return .unhandled
        }
    }

    /// Open as Administrator (Read-Only): the tab lists the folder through the administrator
    /// helper; the system asks for the password.
    private func openAsAdministrator(in context: CommandContext) async -> CommandResult {
        guard let folder = Self.deniedFolder(in: context), let tab = context.tab, let browsing = environment.administratorFolders else {
            return .unavailable
        }
        do throws(ExplorerError) {
            try await browsing.showReadOnly(folder, in: tab)
        } catch {
            if error.kind == .cancelled { return .cancelled }
            context.report(error)
        }
        return .performed
    }

    /// Get Access Permanently…: after the warning "This changes the permissions of “X”." an ACL
    /// entry lets the current user list and read the folder (inherited by its contents), written
    /// with administrator rights by `PermissionsJob` as a job of the File Operations window. The
    /// tabs that show the folder load it again once the entry is there.
    private func getAccessPermanently(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let folder = Self.deniedFolder(in: context), let privileged = environment.privileged, let dialogs = app.dialogs,
              Self.canChangePermissions(of: folder, in: app) else { return .unavailable }
        let request = AlertRequest(message: PermissionsJob.grantAccessWarning(for: folder), informativeText: CommandTexts.grantAccessDetail, buttons: [
            AlertButton(id: "continue", title: CommandTexts.continueButton, role: .default), .cancel,
        ], style: .warning)
        guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "continue" else { return .cancelled }
        let job = PermissionsJob.grantAccessPermanently(to: folder, user: Self.currentUser, privileged: privileged)
        guard let id = await app.operations.submit(.job(job), origin: context.origin(selects: false), checksDestination: false) else {
            return .cancelled
        }
        let path = folder.commandPath
        Task { [weak app] in
            guard let app, let state = await app.operations.completion(of: id), state.failure == nil, let outcome = state.outcome,
                  !outcome.wasCancelled, outcome.affectedItems.contains(where: { $0.commandPath == path }) else { return }
            for tab in app.allTabs where tab.folderURL?.commandPath == path { tab.refresh() }
        }
        return .performed
    }

    /// The user MacExplorer runs as.
    static var currentUser: PermissionPrincipal { PermissionPrincipal(kind: .user, id: getuid()) }
}
