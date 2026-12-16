import ExplorerCore
import ExplorerSystem
import Foundation

/// The automounter's trigger points: `/home` (with an `auto_home` map), `/net`,
/// `/Network/Servers` and every `autofs` mount. Opening one blocks until the automounter
/// answers, indefinitely when a directory service maps it and does not respond; a blocked
/// listing holds one of its volume's listing lanes for good, and later listings of the volume
/// hang behind it.
///
/// Background work of the folder trees (subfolder probes, listings of expanded rows, folder
/// watches) therefore never touches them: a trigger is a folder without subfolders there. The
/// user can still navigate to it explicitly.
public nonisolated struct AutomountTriggers: Sendable {
    private let autofsMountPoints: @Sendable () -> [String]

    /// The triggers of a mount table (the kernel's cached list by default: no device, server or
    /// automounter I/O).
    public init(mountTable: any MountTableReading = SystemMountTable()) {
        autofsMountPoints = {
            mountTable.mounts().filter { $0.fileSystemType.lowercased() == "autofs" }.map(\.mountPoint)
        }
    }

    /// Triggers at fixed `autofs` mount points (besides the standard trigger paths), for tests.
    public init(autofsMountPoints: [String]) {
        let points = autofsMountPoints
        self.autofsMountPoints = { points }
    }

    /// Whether `path` is one of the standard trigger paths or lies below one: a pure path check
    /// that is safe on the main actor.
    public static func isStandardTrigger(_ path: String) -> Bool {
        VolumeFilter.isAutomounterPath(Location.normalizedPath(path), mounts: [])
    }

    /// Whether `path` is a trigger or lies inside one. Reads the mount table: call it off the
    /// main actor.
    public func contains(_ path: String) -> Bool {
        snapshot().contains(path)
    }

    /// A checker over one read of the mount table, for checking many paths at once.
    func snapshot() -> Snapshot {
        Snapshot(autofsMountPoints: autofsMountPoints().map(Location.normalizedPath))
    }

    /// The triggers of one mount table read.
    struct Snapshot: Sendable {
        let autofsMountPoints: [String]

        func contains(_ path: String) -> Bool {
            let normalized = Location.normalizedPath(path)
            if AutomountTriggers.isStandardTrigger(normalized) { return true }
            return autofsMountPoints.contains { normalized == $0 || normalized.hasPrefix($0 == "/" ? "/" : $0 + "/") }
        }
    }
}
