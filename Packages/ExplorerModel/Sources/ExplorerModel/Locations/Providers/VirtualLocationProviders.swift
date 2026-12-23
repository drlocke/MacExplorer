import ExplorerCore
import Foundation

/// The providers of the virtual locations the app registers (plan §4.2), exposed so the UI and
/// command packages reach their facts (library save locations, the archive tree cache, tag
/// canonicalization) without casting through the registry.
public struct VirtualLocationProviders {
    /// `Location.home`.
    public var home: HomeLocationProvider?
    /// `Location.thisMac`.
    public var thisMac: ThisMacLocationProvider?
    /// `Location.network`.
    public var network: NetworkLocationProvider?
    /// `Location.networkHost`.
    public var networkHost: NetworkHostLocationProvider?
    /// `Location.trash`.
    public var trash: TrashLocationProvider?
    /// `Location.libraries` and `Location.library`.
    public var library: LibraryLocationProvider?
    /// `Location.gallery`.
    public var gallery: GalleryLocationProvider?
    /// `Location.archive`.
    public var archive: ArchiveLocationProvider?
    /// `Location.tag` and `Location.allTags`.
    public var tag: TagLocationProvider?
    /// `Location.special`.
    public var special: SpecialFolderLocationProvider?
    /// `Location.device`.
    public var device: DeviceLocationProvider?
    /// `Location.storage`.
    public var storage: StorageLocationProvider?
    /// `Location.servers`.
    public var servers: ServersLocationProvider?

    /// No providers.
    public init() {}

    /// Every provider that is set.
    public var all: [any LocationProvider] {
        let list: [(any LocationProvider)?] = [home, thisMac, network, networkHost, trash, library, gallery, archive, tag, special, device, storage, servers]
        return list.compactMap { $0 }
    }
}
