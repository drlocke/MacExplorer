import AppKit
import ExplorerCore
import Foundation

/// Forwards `NSWorkspace.willUnmountNotification` to a ``DirectoryWatchHub`` so every watcher
/// on a volume is dropped before the volume unmounts (TABS-G11 rule 6, DEV-014), and
/// `didMountNotification` / `didUnmountNotification` to optional handlers (the Trash view
/// re-scans, DEVICES-G8).
///
/// The notification center is injected: the app passes `NSWorkspace.shared.notificationCenter`,
/// tests a private center. Volume URLs come from `NSWorkspace.volumeURLUserInfoKey` (or the
/// legacy `NSDevicePath`).
public final class WorkspaceVolumeObserver: Sendable {
    private let observer = NotificationObserver()

    /// The user-info key of the volume URL (`NSWorkspace.volumeURLUserInfoKey`).
    public static let volumeURLKey = NSWorkspace.volumeURLUserInfoKey

    /// Starts observing `center`.
    public init(
        hub: DirectoryWatchHub, notificationCenter center: NotificationCenter,
        didMount: (@Sendable (URL) -> Void)? = nil, didUnmount: (@Sendable (URL) -> Void)? = nil
    ) {
        observer.observeVolumeNotification(NSWorkspace.willUnmountNotification, in: center) { url in
            Task { await hub.volumeWillUnmount(url) }
        }
        if let didMount {
            observer.observeVolumeNotification(NSWorkspace.didMountNotification, in: center) { url in didMount(url) }
        }
        observer.observeVolumeNotification(NSWorkspace.didUnmountNotification, in: center) { url in
            Task { await hub.volumeWillUnmount(url) }
            didUnmount?(url)
        }
    }
}
