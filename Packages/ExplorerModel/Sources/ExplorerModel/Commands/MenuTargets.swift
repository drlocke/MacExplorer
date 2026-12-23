import ExplorerCore
import ExplorerSystem
import Foundation
import UniformTypeIdentifiers

/// The context-menu target kind of clicked or selected items (Appendix A §5.2–§5.16, §5.24,
/// §5.27), shared by every surface that shows item menus (the item list, the navigation pane's
/// item rows, the details pane, the breadcrumb), so they all build the same menu for the same
/// items. Pure functions over item values; nothing reads the file system.
public nonisolated enum MenuTargets {
    /// What the item-kind rules need to know about a volume item.
    public enum VolumeKind: Hashable, Sendable {
        /// The startup disk or another internal volume.
        case `internal`
        /// A removable or ejectable volume (USB, SD card, disk image).
        case removable
        /// A mounted network share.
        case network
    }

    /// The disk-image extensions (the open rule of ``OpenIntentResolver``).
    public static var diskImageExtensions: Set<String> { OpenIntentResolver.diskImageExtensions }

    /// The target kind of items in a location: nothing clicked gives the background menu of the
    /// location; several items give the multiple-items menu; the Trash has its own item menu;
    /// Gallery items their own; otherwise the menu of the item's kind (search results use their
    /// item's kind, the `searchResult` fact adds "Open File Location").
    public static func kind(for items: [FileItem], in location: Location?, volumeKind: (FileItem) -> VolumeKind = { _ in .internal })
        -> ContextMenuLayout.TargetKind {
        if case .trash? = location { return items.isEmpty ? .trashBackground : .trashItem }
        guard let item = items.first else { return backgroundKind(for: location) }
        guard items.count == 1 else { return .multipleItems }
        if let target = ServerItems.target(of: item) { return target.menuKind }
        if case .gallery? = location { return .galleryItem }
        switch item.kind {
        case .volume:
            switch volumeKind(item) {
            case .internal: return .internalVolume
            case .removable: return .removableVolume
            case .network: return .networkVolume
            }
        case .archiveEntry, .archiveFolder:
            return .archiveEntry
        case .alias, .symlink:
            return .alias
        case .folder:
            return .folder
        case .package:
            return isApplication(item) ? .application : .file
        case .virtual, .file:
            break
        }
        // A camera, iPhone or iPad of This Mac or the tree (DEV-028, DEV-029).
        if isDevice(item) { return .device }
        let fileExtension = item.url.pathExtension.lowercased()
        if diskImageExtensions.contains(fileExtension) { return .diskImage }
        if ArchiveFormat(fileName: item.name) != nil { return .archive }
        if isImage(item) { return .image }
        return .file
    }

    /// The background menu of a location (Appendix A §5.5, §5.14, §5.15, §5.17, §5.18, §5.24,
    /// §5.26, §5.27).
    public static func backgroundKind(for location: Location?) -> ContextMenuLayout.TargetKind {
        switch location {
        case .trash?: .trashBackground
        case .search?: .searchResultsBackground
        case .tag?, .allTags?: .tagViewBackground
        case .home?: .homeBackground
        case .thisMac?: .thisMacBackground
        case .network?, .networkHost?: .networkBackground
        case .servers(group: let group)?: group == nil ? .serversHeader : .serverGroup
        default: .folderBackground
        }
    }

    /// Whether the item is a camera or phone browsed through Image Capture (it opens the
    /// device's root, `Location.device(id, innerPath: "")`).
    public static func isDevice(_ item: FileItem) -> Bool {
        guard case .location(.device(_, let innerPath))? = VirtualItems.target(of: item) else { return false }
        return innerPath.isEmpty
    }

    /// Whether the item is an application bundle.
    public static func isApplication(_ item: FileItem) -> Bool {
        item.kind == .package && item.url.pathExtension.lowercased() == "app"
    }

    /// Whether the item is an image (by its content type or extension).
    public static func isImage(_ item: FileItem) -> Bool {
        let type = item.contentType ?? UTType(filenameExtension: item.url.pathExtension)
        return type?.conforms(to: .image) ?? false
    }

    /// The volume kind of a volume record.
    public static func volumeKind(of volume: VolumeRecord?) -> VolumeKind {
        guard let volume else { return .internal }
        if volume.isNetworkVolume { return .network }
        if !volume.isStartupVolume, volume.isRemovable || volume.capabilities.isEjectable { return .removable }
        return .internal
    }
}

extension AppModel {
    /// The context-menu target kind of items in a location, with volume items classified from
    /// the app's volume list (``MenuTargets/kind(for:in:volumeKind:)``).
    public func contextMenuTargetKind(for items: [FileItem], in location: Location?) -> ContextMenuLayout.TargetKind {
        let volumes = self.volumes
        return MenuTargets.kind(for: items, in: location) { item in
            MenuTargets.volumeKind(of: volumes.volume(containing: item.url))
        }
    }
}
