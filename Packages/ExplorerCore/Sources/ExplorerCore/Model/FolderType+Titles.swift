import Foundation

public extension FolderType {
    /// The String Catalog key of the name (`folderType.<raw value>`); the single set of folder
    /// type names used by `FolderTemplates`, `PropertyCatalog.ViewTemplate` and the UI.
    var titleKey: String {
        switch self {
        case .generalItems: locKey("folderType.generalItems")
        case .documents: locKey("folderType.documents")
        case .pictures: locKey("folderType.pictures")
        case .music: locKey("folderType.music")
        case .videos: locKey("folderType.videos")
        case .downloads: locKey("folderType.downloads")
        case .home: locKey("folderType.home")
        case .thisMac: locKey("folderType.thisMac")
        case .network: locKey("folderType.network")
        case .networkHost: locKey("folderType.networkHost")
        case .trash: locKey("folderType.trash")
        case .libraries: locKey("folderType.libraries")
        case .gallery: locKey("folderType.gallery")
        case .searchResults: locKey("folderType.searchResults")
        case .tagView: locKey("folderType.tagResults")
        case .archive: locKey("folderType.archive")
        case .device: locKey("folderType.device")
        case .allTags: locKey("folderType.allTags")
        case .storage: locKey("folderType.storage")
        case .largestFiles: locKey("folderType.largestFiles")
        case .duplicates: locKey("folderType.duplicates")
        }
    }

    /// The localized name of the folder type ("General items" / „Allgemeine Objekte“, VIEW-071).
    var title: String { locDynamic(titleKey) }
}
