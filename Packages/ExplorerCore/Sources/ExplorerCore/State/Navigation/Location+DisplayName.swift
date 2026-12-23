import Foundation

extension Location {
    /// The localized name of a virtual location (NAV-161): Home / Start, Gallery / Katalog,
    /// This Mac / Dieser Mac, Network / Netzwerk, Trash / Papierkorb, Libraries / Bibliotheken,
    /// Tags / Tags, Applications / Programme, Utilities / Dienstprogramme, and the names of the
    /// well-known libraries. `nil` for locations whose name comes from the file system, a device,
    /// a tag, a search or a network host.
    public var virtualDisplayName: String? {
        switch self {
        case .home: loc("location.home.title")
        case .thisMac: loc("location.thisMac.title")
        case .network: loc("location.network.title")
        case .trash: loc("location.trash.title")
        case .libraries: loc("location.libraries.title")
        case .gallery: loc("location.gallery.title")
        case .allTags: loc("location.allTags.title")
        case .special(let id): Self.specialFolderName(id)
        case .library(let id): Self.wellKnownLibraryName(id)
        case .servers(group: nil): loc("location.servers.title")
        case .folder, .networkHost, .search, .archive, .tag, .device, .storage, .comparison, .servers: nil
        }
    }

    /// The localized name of a union folder.
    public static func specialFolderName(_ id: SpecialFolderID) -> String {
        switch id {
        case .applications: loc("location.applications.title")
        case .utilities: loc("location.utilities.title")
        }
    }

    /// The localized name of a well-known library, or `nil` for user-created ones.
    public static func wellKnownLibraryName(_ id: LibraryID) -> String? {
        switch id {
        case .documents: loc("location.library.documents.title")
        case .music: loc("location.library.music.title")
        case .pictures: loc("location.library.pictures.title")
        case .videos: loc("location.library.videos.title")
        case .cameraRoll: loc("location.library.cameraRoll.title")
        case .savedPictures: loc("location.library.savedPictures.title")
        default: nil
        }
    }

    /// The SF Symbol of a virtual location (TAB-020); `nil` for file-system locations, whose icon
    /// comes from `IconService`.
    public var symbolName: String? {
        switch self {
        case .home: "house"
        case .gallery: "photo.on.rectangle"
        case .thisMac: "desktopcomputer"
        case .network, .networkHost: "network"
        case .trash: "trash"
        case .libraries, .library: "books.vertical"
        case .allTags, .tag: "tag"
        case .search: "magnifyingglass"
        case .device: "camera"
        case .storage: "chart.pie"
        case .comparison: "square.split.2x1"
        case .servers: "server.rack"
        case .folder, .archive, .special: nil
        }
    }

    /// The title of a disk space analysis: "Disk Space: Documents" (DEV-206).
    public static func storageTitle(folderName: String) -> String {
        loc("location.storage.title \(folderName)")
    }

    /// The title of a search location: "<query> – Search Results in <scope>" (SRCH-007).
    public static func searchTitle(query: String, scopeName: String) -> String {
        loc("location.search.title \(query) \(scopeName)")
    }

    /// The final breadcrumb of a search: "Search Results in <scope>" (SRCH-007).
    public static func searchResultsCrumbTitle(scopeName: String) -> String {
        loc("breadcrumb.searchResults.title \(scopeName)")
    }
}
