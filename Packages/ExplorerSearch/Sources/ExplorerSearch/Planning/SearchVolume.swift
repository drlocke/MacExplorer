import ExplorerCore
import Foundation

/// The Spotlight state of a volume as `mdutil -s` reports it (SRCH-022, SRCH-100).
public enum IndexStatus: String, Sendable, Hashable, Codable, CaseIterable {
    /// "Indexing enabled." — Spotlight answers queries for the volume.
    case enabled
    /// "Indexing disabled.", "Indexing and searching disabled.", "No index." or a volume with
    /// `.metadata_never_index`.
    case disabled
    /// "Server search enabled." — a network share whose server runs Spotlight (SRCH-016).
    case serverSearch
    /// The state could not be determined; treated as not indexed.
    case unknown

    /// Whether Spotlight answers queries for the volume.
    public var answersQueries: Bool { self == .enabled || self == .serverSearch }

    /// "Indexing on", "Indexing off", "Server search", "Unknown" (Settings ▸ Search ▸ Index, SRCH-100).
    public var localizedTitle: String {
        switch self {
        case .enabled: loc("search.ui.index.status.enabled")
        case .disabled: loc("search.ui.index.status.disabled")
        case .serverSearch: loc("search.ui.index.status.serverSearch")
        case .unknown: loc("search.ui.index.status.unknown")
        }
    }
}

/// A mounted volume as the search planner sees it.
public struct SearchVolume: Sendable, Hashable {
    /// The volume facts (mount point, name, locality, class).
    public var info: VolumeInfo
    /// The Spotlight state.
    public var indexStatus: IndexStatus
    /// Whether this is the boot volume (`/`).
    public var isBootVolume: Bool

    /// Creates a volume; `isBootVolume` defaults to whether the mount point is `/`.
    public init(info: VolumeInfo, indexStatus: IndexStatus, isBootVolume: Bool? = nil) {
        self.info = info
        self.indexStatus = indexStatus
        self.isBootVolume = isBootVolume ?? (SearchPaths.path(of: info.mountPoint) == "/")
    }

    /// The mount point.
    public var mountPoint: URL { info.mountPoint }

    /// The mount point as a POSIX path.
    public var mountPath: String { SearchPaths.path(of: info.mountPoint) }

    /// A server volume (smbfs, afpfs, nfs, webdav …); never part of This Mac (SRCH-012).
    public var isNetwork: Bool { !info.isLocal || info.volumeClass == .network }

    /// An external local volume (USB disk, card, disk image), part of the personal This Mac
    /// scope (SRCH-101).
    public var isExternal: Bool { !isNetwork && !isBootVolume && (!info.isInternal || info.isRemovable || info.isEjectable) }

    /// Hidden system volumes of the boot volume group (`/System/Volumes/Data`, `…/Preboot`,
    /// `…/VM` …); the data volume's content already appears under `/` (SRCH-012).
    public var isSystemVolumeGroupMember: Bool {
        SearchPaths.isPath(mountPath, inside: "/System/Volumes")
    }
}

/// The source of the mounted volumes and their index state.
public protocol SearchVolumeProviding: Sendable {
    /// The mounted volumes.
    func volumes() async -> [SearchVolume]
}

/// A fixed volume table (tests, previews and callers that already know the volumes).
public struct StaticVolumeProvider: SearchVolumeProviding {
    /// The volumes returned.
    public var table: [SearchVolume]

    /// Creates a provider returning `table`.
    public init(_ table: [SearchVolume]) {
        self.table = table
    }

    /// The fixed table.
    public func volumes() async -> [SearchVolume] { table }
}

/// The mounted volumes of this Mac (`FileManager.mountedVolumeURLs`) with their Spotlight state
/// from ``IndexStatusService``. Hidden volumes are skipped; the data volume of the boot volume
/// group never appears separately (SRCH-012).
public struct MountedVolumeProvider: SearchVolumeProviding {
    /// Determines the Spotlight state of each volume.
    public let indexStatus: IndexStatusService
    private let pool = BlockingWorkPool(label: "volumes", width: 1)

    /// Creates a provider.
    public init(indexStatus: IndexStatusService) {
        self.indexStatus = indexStatus
    }

    /// Reads the mounted volumes off the cooperative pool and adds their index state. The
    /// states are read concurrently: each `mdutil -s` is bounded by its own timeout, so a slow
    /// volume delays the plan by that bound at most, not by the sum over every volume.
    public func volumes() async -> [SearchVolume] {
        let infos = await pool.perform { _ in Self.mountedVolumeInfos() }
        let indexStatus = indexStatus
        let statuses = await withTaskGroup(of: (Int, IndexStatus).self) { group in
            for (index, info) in infos.enumerated() {
                group.addTask { (index, await indexStatus.status(ofVolumeAt: info.mountPoint, isLocal: info.isLocal)) }
            }
            var statuses: [Int: IndexStatus] = [:]
            for await (index, status) in group { statuses[index] = status }
            return statuses
        }
        return infos.enumerated().map { index, info in SearchVolume(info: info, indexStatus: statuses[index] ?? .unknown) }
    }

    static let resourceKeys: [URLResourceKey] = [
        .volumeNameKey, .volumeIsLocalKey, .volumeIsReadOnlyKey, .volumeIsRemovableKey, .volumeIsEjectableKey,
        .volumeIsInternalKey, .volumeUUIDStringKey, .volumeSupportsCaseSensitiveNamesKey, .volumeTypeNameKey,
    ]

    /// Reads the mounted volumes (blocking).
    static func mountedVolumeInfos() -> [VolumeInfo] {
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: resourceKeys, options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap { url -> VolumeInfo? in
            guard let values = try? url.resourceValues(forKeys: Set(resourceKeys)) else { return nil }
            var fileSystem = statfs()
            let type: String = statfs(url.path, &fileSystem) == 0
                ? withUnsafePointer(to: &fileSystem.f_fstypename) { pointer in
                    pointer.withMemoryRebound(to: CChar.self, capacity: Int(MFSTYPENAMELEN)) { String(cString: $0) }
                }
                : (values.volumeTypeName ?? "")
            let isLocal = values.volumeIsLocal ?? true
            let networkTypes: Set<String> = ["smbfs", "afpfs", "nfs", "webdav", "ftp", "cifs"]
            let volumeClass: VolumeClass
            if !isLocal || networkTypes.contains(type) {
                volumeClass = .network
            } else if ["msdos", "exfat", "fskit"].contains(type) {
                volumeClass = .localSlow
            } else {
                volumeClass = .localFast
            }
            return VolumeInfo(
                mountPoint: url, name: values.volumeName ?? url.lastPathComponent, fileSystemType: type,
                volumeUUID: values.volumeUUIDString, isLocal: isLocal && !networkTypes.contains(type),
                isReadOnly: values.volumeIsReadOnly ?? false, isRemovable: values.volumeIsRemovable ?? false,
                isEjectable: values.volumeIsEjectable ?? false, isInternal: values.volumeIsInternal ?? false,
                isCaseSensitive: values.volumeSupportsCaseSensitiveNames ?? false, volumeClass: volumeClass
            )
        }
    }
}
