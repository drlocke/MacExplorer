import ExplorerCore
import ExplorerFileSystem
import Foundation

/// The drop-box warning (NAV-G022): one warning per operation before items go into a folder
/// that is write-only for the current user (paste, Paste Into Folder, Move Item Here, Copy To,
/// Move To, drops, file promises). `files.warnBeforeDropBox` turns it off; the folder's owner
/// never sees it because the folder is not write-only for them.
public final class DestinationPreflight {
    private unowned let app: AppModel

    init(app: AppModel) {
        self.app = app
    }

    /// Whether items may go into `destination`; asks once when it is a drop box. Returns
    /// `false` when the user cancelled.
    public func confirm(destination: URL, itemCount: Int, windowID: UUID?) async -> Bool {
        guard app.settings[AppSettings.Keys.filesWarnBeforeDropBox] else { return true }
        guard await app.services.folderAccess.accessClass(of: destination) == .writeOnly else { return true }
        guard let dialogs = app.dialogs else { return true }
        let name = app.displayName(ofFolder: destination)
        let request = DropBoxWarningRequest(destination: destination, message: Self.message(folderName: name), itemCount: itemCount)
        return await dialogs.confirmDropBox(request, anchor: .window(windowID))
    }

    /// "You can put items into “%@”, but you won’t be able to see them. Do you want to continue?"
    public nonisolated static func message(folderName: String) -> String {
        loc("dropBox.warning \(folderName)")
    }
}
