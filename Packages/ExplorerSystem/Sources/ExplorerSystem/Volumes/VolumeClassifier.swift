import ExplorerCore
import Foundation
import Synchronization

/// Classifies volumes into performance classes (VIEWS-G270) and decides whether folders on them
/// may be probed for subfolders (VIEWS-G262).
///
/// The static rules are pure: file-system type (`f_fstypename`), `MNT_LOCAL`, FSKit, the IOKit
/// medium type and path prefixes. On top, an adaptive override treats a local volume whose
/// moving median of single-item metadata latency exceeds 20 ms as `network` for policy
/// purposes; the latency samples come from `FileSystemAccess` (ExplorerFileSystem) through
/// ``recordLatency(_:forVolume:)``.
public final class VolumeClassifier: Sendable {
    /// Latency above which a local volume is treated as a network volume.
    public static let slowLatencyThreshold: Duration = .milliseconds(20)
    /// The number of most recent samples in the moving median.
    public static let sampleWindow = 15
    /// Samples needed before the adaptive override applies.
    public static let minimumSamples = 5

    /// File-system types of slow local media: FAT/exFAT flash, user-space and optical file systems.
    static let slowLocalTypes: Set<String> = [
        "msdos", "exfat", "fat", "fat32", "vfat", "ntfs", "macfuse", "osxfuse", "fusefs", "fuse", "fskit", "cd9660", "udf", "cddafs",
    ]

    private let samples = Mutex<[String: [Duration]]>([:])

    public init() {}

    /// The static class of a volume.
    ///
    /// - Parameters:
    ///   - fileSystemType: `f_fstypename`.
    ///   - isLocal: `MNT_LOCAL` (and not a network type).
    ///   - isFSKit: an FSKit mount (`MNT_EXT_FSKIT`).
    ///   - mediumType: the IOKit medium type.
    public static func staticClass(fileSystemType: String, isLocal: Bool, isFSKit: Bool = false,
                                   mediumType: MediumType = .unknown) -> VolumeClass {
        let type = fileSystemType.lowercased()
        if !isLocal || MountEntry.networkFileSystemTypes.contains(type) { return .network }
        if isFSKit || slowLocalTypes.contains(type) || type.hasPrefix("fuse") { return .localSlow }
        if mediumType == .rotational { return .localRotational }
        return .localFast
    }

    /// The class of a path: `cloud` inside iCloud Drive and File Provider domains (local APFS,
    /// possibly dataless), otherwise the class of its volume.
    public static func pathClass(_ path: String, volumeClass: VolumeClass, homeDirectory: String) -> VolumeClass {
        let home = homeDirectory.hasSuffix("/") ? String(homeDirectory.dropLast()) : homeDirectory
        let cloudPrefixes = [home + "/Library/CloudStorage/", home + "/Library/Mobile Documents/"]
        if cloudPrefixes.contains(where: { path.hasPrefix($0) }) { return .cloud }
        return volumeClass
    }

    /// The effective class: the static class, or `network` when the adaptive override applies.
    public func effectiveClass(_ staticClass: VolumeClass, volumeKey: String) -> VolumeClass {
        guard staticClass != .network, let median = medianLatency(forVolume: volumeKey),
              median > Self.slowLatencyThreshold else { return staticClass }
        return .network
    }

    /// Records one single-item metadata latency sample (a `stat` or attribute read).
    public func recordLatency(_ latency: Duration, forVolume volumeKey: String) {
        samples.withLock { table in
            var values = table[volumeKey, default: []]
            values.append(latency)
            if values.count > Self.sampleWindow { values.removeFirst(values.count - Self.sampleWindow) }
            table[volumeKey] = values
        }
    }

    /// The moving median of the recorded samples, `nil` before ``minimumSamples`` samples.
    public func medianLatency(forVolume volumeKey: String) -> Duration? {
        let values = samples.withLock { $0[volumeKey] ?? [] }
        guard values.count >= Self.minimumSamples else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        if sorted.count.isMultiple(of: 2) { return (sorted[middle - 1] + sorted[middle]) / 2 }
        return sorted[middle]
    }

    /// Forgets the samples of a volume (it was unmounted; a remount starts fresh).
    public func resetSamples(forVolume volumeKey: String) {
        _ = samples.withLock { $0.removeValue(forKey: volumeKey) }
    }

    // MARK: Disclosure triangles (VIEWS-G262)

    /// How the navigation tree and Details expansion decide whether a folder shows a disclosure
    /// triangle.
    public enum DisclosurePolicy: String, Sendable, Hashable {
        /// Always show the triangle without looking (network, rotational, slow and cloud volumes).
        case alwaysShow
        /// A cheap "has subfolders" probe is allowed for visible rows only, and its result is cached.
        case probeVisibleRows
    }

    /// The disclosure policy of a class: never enumerate a folder on a sleeping, slow or network
    /// volume just to decide about a triangle.
    public static func disclosurePolicy(for volumeClass: VolumeClass) -> DisclosurePolicy {
        volumeClass == .localFast ? .probeVisibleRows : .alwaysShow
    }
}
