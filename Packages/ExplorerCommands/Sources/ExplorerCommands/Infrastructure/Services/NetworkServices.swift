import ExplorerCore
import ExplorerSystem
import Foundation

// The network services of the `network.*` commands (DEV-043 … DEV-057, DEVICES-G1 … G5):
// disconnecting shares, Connect As…, saved passwords and the remote-access apps. Authentication
// happens in the system dialogs and the client apps; ``ServerPasswords`` holds those of the list.

/// Network shares and remote access (ExplorerSystem's `NetworkMounter`, `NetworkCredentials`
/// and `RemoteAccessLauncher`).
public nonisolated protocol NetworkServicing: Sendable {
    /// Unmounts network volumes (Disconnect, DEV-048); the failures per volume.
    func disconnect(_ volumes: [VolumeRecord], force: Bool) async -> [VolumeID: ExplorerError]
    /// Connect As… (DEVICES-G1): a new authenticated session with the system dialog; the mount
    /// points of the shares the user chose.
    func connectAs(host: String) async throws(ExplorerError) -> [URL]
    /// Whether the keychain holds a password for a server (Forget Password…).
    func hasSavedPassword(for server: URL) async -> Bool
    /// Removes the saved passwords of a server; the number of removed items.
    func forgetPassword(for server: URL) async throws(ExplorerError) -> Int
    /// Opens Screen Sharing sessions (DEVICES-G2).
    func shareScreen(_ urls: [URL], app: AppSettings.ScreenSharingApp) async throws(RemoteAccessFailure)
    /// Opens a Remote Desktop session with the installed client (DEVICES-G3).
    func remoteDesktop(host: String, port: UInt16?, user: String?) async throws(RemoteAccessFailure)
    /// Opens a remote-access address (`ssh://`, `vnc://`, `rdp://`) with its handler (DEVICES-G5).
    func openRemoteAddress(_ url: URL, screenSharingApp: AppSettings.ScreenSharingApp) async throws(RemoteAccessFailure)
}

/// The production ``NetworkServicing`` over ExplorerSystem.
public nonisolated final class LiveNetworkServices: NetworkServicing {
    private let mounter: NetworkMounter
    private let credentials: NetworkCredentials
    private let remote: RemoteAccessLauncher
    private let queue = DispatchQueue(label: "de.macexplorer.commands.keychain")

    /// The services.
    ///
    /// - Parameters:
    ///   - runner: Runs `diskutil unmount force` for forced disconnects.
    ///   - mountedShares: The shares mounted now (reused instead of a second mount).
    ///   - rdpDirectory: Where temporary `.rdp` files are written (emptied at launch by the app).
    public init(runner: any ProcessRunning = ProcessRunner(),
                mountedShares: @escaping NetworkMounter.MountedSharesProvider = { [] },
                rdpDirectory: URL = RemoteAccessLauncher.defaultTemporaryDirectory(
                    cachesDirectory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory)) {
        mounter = NetworkMounter(unmounter: SystemVolumeUnmounter(runner: runner), mountedShares: mountedShares)
        credentials = NetworkCredentials()
        remote = RemoteAccessLauncher(temporaryDirectory: rdpDirectory)
    }

    public func disconnect(_ volumes: [VolumeRecord], force: Bool) async -> [VolumeID: ExplorerError] {
        await mounter.disconnect(volumes, force: force)
    }

    public func connectAs(host: String) async throws(ExplorerError) -> [URL] {
        do {
            return try await mounter.connectAs(host: host)
        } catch {
            throw error.asExplorerError
        }
    }

    public func hasSavedPassword(for server: URL) async -> Bool {
        let credentials = credentials
        return await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: credentials.hasSavedPassword(for: server)) }
        }
    }

    public func forgetPassword(for server: URL) async throws(ExplorerError) -> Int {
        let credentials = credentials
        let result: Result<Int, ExplorerError> = await withCheckedContinuation { continuation in
            queue.async {
                do {
                    continuation.resume(returning: .success(try credentials.forgetPassword(for: server)))
                } catch {
                    continuation.resume(returning: .failure(ExplorerError(error, url: server)))
                }
            }
        }
        return try result.get()
    }

    public func shareScreen(_ urls: [URL], app: AppSettings.ScreenSharingApp) async throws(RemoteAccessFailure) {
        try await remote.shareScreen(urls, app: app)
    }

    public func remoteDesktop(host: String, port: UInt16?, user: String?) async throws(RemoteAccessFailure) {
        _ = try await remote.remoteDesktop(host: host, port: port, user: user)
    }

    public func openRemoteAddress(_ url: URL, screenSharingApp: AppSettings.ScreenSharingApp) async throws(RemoteAccessFailure) {
        try await remote.openRemoteAddress(url, screenSharingApp: screenSharingApp)
    }
}

// MARK: - Folder sharing (DEV-056, PANE-137)

/// Network sharing of folders (ExplorerSystem's `FileSharingService`; Give Access To ▸).
public nonisolated protocol FolderSharingServicing: Sendable {
    /// Whether a folder is shared over SMB.
    func isShared(_ folder: URL) async -> Bool
    /// Stops sharing a folder (`sharing -r`, after the administrator authentication).
    func stopSharing(_ folder: URL) async throws(ExplorerError)
}

/// The production ``FolderSharingServicing``; `administrator` runs `sharing` as root.
public nonisolated final class LiveFolderSharing: FolderSharingServicing {
    private let service: FileSharingService

    /// A sharing service over the process runner and the administrator path.
    public init(runner: any ProcessRunning = ProcessRunner(), administrator: any AdministratorCommandRunning) {
        service = FileSharingService(runner: runner, administrator: administrator)
    }

    public func isShared(_ folder: URL) async -> Bool {
        await service.sharePoint(for: folder) != nil
    }

    public func stopSharing(_ folder: URL) async throws(ExplorerError) {
        do {
            try await service.stopSharing(folder)
        } catch {
            throw ExplorerError(error, url: folder)
        }
    }
}
