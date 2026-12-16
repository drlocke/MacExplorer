import ExplorerCore
import Foundation

/// Which mounted file systems are user-relevant volumes (DEV-006, VIEWS-G264).
///
/// A pure rule set over mount-table entries and the cached `volumeIsBrowsable` value, so every
/// combination is unit-testable without disks. Only user-relevant volumes appear in This Mac and
/// the navigation pane: the APFS system/data pair appears once as "/", helper volumes under
/// `/System/Volumes`, Time Machine snapshot mounts, `nobrowse` mounts and non-browsable volumes
/// are hidden unless `navigation.thisMac.showAllVolumes` is on. Automounter trigger points
/// (`autofs`, `/net`, `/Network/Servers`) and device file systems are never listed, not even
/// with "show all", because touching them would mount servers (VIEWS-G264).
public enum VolumeFilter {
    /// Why a mount is not shown.
    public enum Exclusion: String, Sendable, Hashable, CaseIterable {
        /// `autofs` trigger points, `/net`, `/Network/Servers` (never listed).
        case automounter
        /// `devfs`, `fdesc` and other pseudo file systems (never listed).
        case pseudoFileSystem
        /// Helper volumes of the startup disk (`/System/Volumes/*`, the Data volume, Recovery).
        case systemHelperVolume
        /// Time Machine snapshot and backup mounts.
        case timeMachine
        /// Mounted with `nobrowse` (`MNT_DONTBROWSE`).
        case notBrowsable
        /// A mount inside a system or developer location (cryptexes, simulator runtimes).
        case privateLocation
    }

    /// File-system types that are never volumes.
    static let pseudoFileSystemTypes: Set<String> = ["devfs", "fdesc", "kernfs", "procfs", "nullfs", "bindfs", "lifs-private"]

    /// Mount-point prefixes of automounter trigger points.
    static let automounterPrefixes = ["/net", "/Network/Servers", "/home", "/System/Volumes/Data/home"]

    /// Mount-point prefixes of helper volumes of the startup disk.
    static let systemPrefixes = ["/System/Volumes"]

    /// Mount-point prefixes of Time Machine mounts.
    static let timeMachinePrefixes = ["/Volumes/.timemachine", "/Volumes/com.apple.TimeMachine.localsnapshots", "/.timemachine"]

    /// Mount-point prefixes of private system locations.
    static let privatePrefixes = ["/private/var", "/var", "/Library/Developer/CoreSimulator", "/dev"]

    /// The reason a mount is hidden, `nil` when it is a user-relevant volume.
    ///
    /// - Parameters:
    ///   - entry: The mount-table entry.
    ///   - isBrowsable: The cached `volumeIsBrowsableKey`, `nil` when unknown (not read).
    public static func exclusion(for entry: MountEntry, isBrowsable: Bool? = nil) -> Exclusion? {
        let type = entry.fileSystemType.lowercased()
        let path = entry.mountPoint
        if type == "autofs" || entry.mountedFrom.hasPrefix("map ") || automounterPrefixes.contains(where: { isPath(path, inside: $0) }) {
            return .automounter
        }
        if pseudoFileSystemTypes.contains(type) { return .pseudoFileSystem }
        if timeMachinePrefixes.contains(where: { isPath(path, inside: $0) }) || entry.mountedFrom.contains("com.apple.TimeMachine") {
            return .timeMachine
        }
        if systemPrefixes.contains(where: { isPath(path, inside: $0) }) || path == "/Volumes/Recovery" {
            return .systemHelperVolume
        }
        if privatePrefixes.contains(where: { isPath(path, inside: $0) }) { return .privateLocation }
        if entry.flags.contains(.dontBrowse) || isBrowsable == false { return .notBrowsable }
        return nil
    }

    /// Whether a mount is listed.
    ///
    /// - Parameter showsAllVolumes: `navigation.thisMac.showAllVolumes`; lists hidden helper,
    ///   Time Machine, `nobrowse` and private mounts, but never automounter or pseudo file systems.
    public static func isListed(_ entry: MountEntry, isBrowsable: Bool? = nil, showsAllVolumes: Bool = false) -> Bool {
        guard let exclusion = exclusion(for: entry, isBrowsable: isBrowsable) else { return true }
        switch exclusion {
        case .automounter, .pseudoFileSystem: return false
        case .systemHelperVolume, .timeMachine, .notBrowsable, .privateLocation: return showsAllVolumes
        }
    }

    /// Whether a path must never be stat'ed or enumerated by background work because it is an
    /// automounter trigger point (VIEWS-G264). The user may still navigate there explicitly.
    public static func isAutomounterPath(_ path: String, mounts: [MountEntry]) -> Bool {
        if automounterPrefixes.contains(where: { isPath(path, inside: $0) }) { return true }
        return mounts.contains { $0.fileSystemType.lowercased() == "autofs" && isPath(path, inside: $0.mountPoint) }
    }

    /// Whether `path` equals `prefix` or lies below it (component-wise).
    static func isPath(_ path: String, inside prefix: String) -> Bool {
        path == prefix || path.hasPrefix(prefix.hasSuffix("/") ? prefix : prefix + "/")
    }
}
