import ExplorerCore
import ExplorerSystem
import Foundation

/// The burn folders of optical drives with blank media (DEV-038): opening such a drive shows its
/// folder "Files Ready to Be Written to the Disc" / „Zum Schreiben auf das Medium bereite
/// Dateien“, a Finder burn folder (`.fpbf`) in MacExplorer's support folder, created when it is
/// first opened. Items dropped or pasted into a burn folder are collected as aliases (nothing is
/// copied until the disc is mastered); Finish Burning (ExplorerCommands) burns its contents.
public final class BurnFolders {
    /// The extension of burn folders (Finder's).
    public nonisolated static let folderExtension = "fpbf"

    private unowned let app: AppModel

    init(app: AppModel) {
        self.app = app
    }

    /// Whether a folder is a burn folder: drops and pastes into it create aliases.
    public nonisolated static func isBurnFolder(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == folderExtension
    }

    /// The burn folder of a drive inside `root` (one per drive; the name follows the drive's
    /// stable identity, so a renamed product string keeps its folder).
    public nonisolated static func folder(for drive: OpticalDrive, in root: URL) -> URL {
        let readable = drive.name.isEmpty ? "Optical Drive" : drive.name // lint:allow file name on disk, the shown name is localized
        let safe = readable.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        let suffix = String(UInt32(truncatingIfNeeded: drive.id.utf8.reduce(UInt64(5381)) { ($0 << 5) &+ $0 &+ UInt64($1) }), radix: 36)
        return root.appending(component: "\(safe) \(suffix).\(folderExtension)", directoryHint: .isDirectory) // posix-name: generated burn folder name
    }

    /// Opens the burn folder of a drive with blank media in `tab` (a new window without one),
    /// creating it when it does not exist. Returns `false` when the drive has no blank media.
    func open(driveID: String, in tab: TabModel?, window: WindowModel?) async -> Bool {
        guard let provider = app.services.locations.opticalDrives, let root = app.services.locations.burnFolderRoot else { return false }
        let drives = await ThisMacContents.opticalDrives(provider)
        guard let drive = drives.first(where: { $0.id == driveID }), drive.mediaState == .present, drive.isBlank, drive.isBurner else { return false }
        let folder = Self.folder(for: drive, in: root)
        guard await ensureExists(folder, windowID: window?.id) else { return true }
        app.setFolderDisplayName(BurnService.stagingFolderName, for: folder)
        let location = Location.folderLocation(folder)
        if let tab { await tab.navigate(to: location) } else { await app.openWindow(at: location) }
        return true
    }

    /// Creates the burn folder (and the folder of burn folders) when missing.
    private func ensureExists(_ folder: URL, windowID: UUID?) async -> Bool {
        let fileSystem = app.services.fileSystem
        if (try? await fileSystem.item(at: folder)) != nil { return true }
        let root = folder.deletingLastPathComponent()
        if (try? await fileSystem.item(at: root)) == nil {
            guard await create(root, windowID: windowID) else { return false }
        }
        return await create(folder, windowID: windowID)
    }

    private func create(_ folder: URL, windowID: UUID?) async -> Bool {
        let origin = OperationOrigin(windowID: windowID, selectsResults: false, registersUndo: false)
        let state = await app.operations.perform(.newFolder(in: folder.deletingLastPathComponent(), name: folder.lastPathComponent), origin: origin)
        guard let state, state.failure == nil, state.outcome?.wasCancelled == false else { return false }
        return true
    }
}
