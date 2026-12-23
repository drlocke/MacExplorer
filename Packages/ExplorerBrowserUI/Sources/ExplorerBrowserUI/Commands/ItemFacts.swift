import ExplorerCore
import ExplorerModel
import Foundation
import UniformTypeIdentifiers

extension URL {
    /// The standardized POSIX path without a trailing slash (the model's comparison form).
    var browserPath: String {
        Location.normalizedPath(standardizedFileURL.path(percentEncoded: false))
    }
}

/// What the item views need to know about items to decide drops, menus and opening. Pure
/// functions over the item values; nothing here reads the file system.
enum ItemFacts {
    /// The disk-image extensions (mirrors the model's open rule).
    static let diskImageExtensions = OpenIntentResolver.diskImageExtensions

    /// Whether the item is an application bundle.
    static func isApplication(_ item: FileItem) -> Bool {
        item.kind == .package && item.url.pathExtension.lowercased() == "app"
    }

    /// Whether dropping onto the item puts the dragged items into a folder (OPS-026): folders,
    /// volumes, folders inside archives, and aliases and symbolic links to folders. Packages
    /// (except that apps are handled separately) count as files.
    static func isDropFolder(_ item: FileItem) -> Bool {
        switch item.kind {
        case .folder, .volume: true
        case .alias, .symlink: item.flags.contains(.linkTargetIsDirectory) && item.linkTarget != nil
        default: false
        }
    }

    /// The folder a drop onto `item` goes into (`nil` when the item is not a drop folder):
    /// aliases and symbolic links drop into their resolved folder (OPS-039), like the Model's
    /// `DragPasteboard.dropTarget(forItem:)` that the drop targets use.
    static func dropFolderURL(of item: FileItem) -> URL? {
        guard isDropFolder(item) else { return nil }
        switch item.kind {
        case .alias, .symlink: return item.linkTarget
        default: return item.url
        }
    }

    /// Whether the item is any archive MacExplorer can read.
    static func isArchive(_ item: FileItem) -> Bool {
        !item.isFolderLike && ArchiveFormat(fileName: item.name) != nil
    }

    /// Whether the item is an image (by its content type or extension).
    static func isImage(_ item: FileItem) -> Bool {
        let type = item.contentType ?? UTType(filenameExtension: item.url.pathExtension)
        return type?.conforms(to: .image) ?? false
    }

    /// The context-menu target kind of the clicked items (Appendix A §5.2–§5.16, §5.24): the
    /// multiple-items menu for several items, the Trash item menu in the Trash, otherwise the
    /// menu of the item's kind. Search results use their item's kind (the `searchResult` fact
    /// adds "Open File Location").
    static func targetKind(for items: [FileItem], in location: Location?, isRemovableVolume: (FileItem) -> Bool = { _ in false },
                           isNetworkVolume: (FileItem) -> Bool = { _ in false },
                           homeRole: (FileItem) -> HomeEntryRole? = { _ in nil }) -> ContextMenuLayout.TargetKind {
        if case .trash? = location { return items.isEmpty ? .trashBackground : .trashItem }
        guard let first = items.first else { return backgroundKind(for: location) }
        guard items.count == 1 else { return .multipleItems }
        let item = first
        if let target = ServerItems.target(of: item) { return target.menuKind }
        if let special = specialPageKind(of: item, in: location, homeRole: homeRole) { return special }
        switch item.kind {
        case .volume:
            if isNetworkVolume(item) { return .networkVolume }
            return isRemovableVolume(item) ? .removableVolume : .internalVolume
        case .archiveEntry, .archiveFolder:
            return .archiveEntry
        case .alias, .symlink:
            return .alias
        case .folder:
            return .folder
        case .package:
            return isApplication(item) ? .application : .file
        case .virtual:
            return .file
        case .file:
            break
        }
        let fileExtension = item.url.pathExtension.lowercased()
        if diskImageExtensions.contains(fileExtension) { return .diskImage }
        if isArchive(item) { return .archive }
        if isImage(item) { return .image }
        return .file
    }

    /// The menu of one item of a special page (Appendix A §5.14, §5.17, §5.18, §5.21, §5.27):
    /// Home entries by their role, the standard folders and saved network locations of This Mac,
    /// hosts of Network, Gallery pictures, libraries and tags; `nil` for the kind-based menus.
    static func specialPageKind(of item: FileItem, in location: Location?, homeRole: (FileItem) -> HomeEntryRole?) -> ContextMenuLayout.TargetKind? {
        switch location {
        case .home?:
            switch homeRole(item) {
            case .pinned?: return .homePinnedFolder
            case .frequent?: return .homeFrequentFolder
            case .favorite?: return .homeFavorite
            case .recent?: return .homeRecentItem
            case .recommended?: return .homeRecommended
            case .tag?: return .navigationTag
            case nil: return nil
            }
        case .thisMac?:
            if item.kind == .folder, !VirtualItems.isVirtual(item) { return .thisMacStandardFolder }
            if VirtualItems.isVirtual(item), case .mount? = VirtualItems.target(of: item) { return .savedNetworkLocation }
            return nil
        case .network?:
            return VirtualItems.isVirtual(item) ? .networkHost : nil
        case .gallery?:
            return .galleryItem
        case .libraries?:
            return VirtualItems.isVirtual(item) ? .library : nil
        case .allTags?:
            if VirtualItems.isVirtual(item), case .location(.tag)? = VirtualItems.target(of: item) { return .navigationTag }
            return nil
        default:
            return nil
        }
    }

    /// The background menu kind of a location (Appendix A §5.5, §5.15, §5.24, §5.26).
    static func backgroundKind(for location: Location?) -> ContextMenuLayout.TargetKind {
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
}
