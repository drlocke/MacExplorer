import ExplorerCore
import ExplorerModel
import ExplorerSystem
import Foundation

/// Mounting a network share under the connection progress sheet (NAV-049, DEV-044):
/// "Connecting to “server”…" / „Verbindung zu „server“ wird hergestellt …“ with an
/// indeterminate bar and [Cancel]. Cancel cancels the mount (NetFS's cancellable request); the
/// sheet closes when the mount ends either way. Without the app's sheet the mount runs alone.
enum ConnectionProgress {
    /// The server the sheet names: the host of the address ("nas"), else the address.
    static func serverName(of url: URL) -> String {
        guard let host = url.host(percentEncoded: false), !host.isEmpty else { return url.absoluteString }
        return host
    }

    /// Mounts `url` and returns its mount point and the folder it names; throws the mounter's error, `cancelled` when
    /// the user pressed Cancel.
    static func mount(_ url: URL, usingDifferentCredentials: Bool = false, mounter: any NetworkMounting, environment: CommandEnvironment,
                      anchor: DialogAnchor) async throws -> MountedAddress {
        let work = Task { try await mounter.connect(to: url, usingDifferentCredentials: usingDifferentCredentials) }
        let request = ProgressSheetRequest(message: NetworkMounter.connectingText(server: serverName(of: url)))
        let sheet = environment.panels?.showProgress(request, anchor: anchor) { work.cancel() }
        defer { sheet?.close() }
        do {
            return try await withTaskCancellationHandler {
                try await work.value
            } onCancel: {
                work.cancel()
            }
        } catch is CancellationError {
            throw ExplorerError(.cancelled, url: url)
        }
    }
}
