import ExplorerCore
import Foundation

/// The standard user folders and the Mac special locations (DEV-113, DEV-114, DEV-116): where
/// they are, how they are opened, their symbols, and the roots of the union folders.
///
/// The Go menu (`go.desktop`, `go.documents`, `go.downloads`, `go.homeFolder`, `go.pictures`,
/// `go.music`, `go.movies`, `go.applications`, `go.utilities`, `go.library`), This Mac's Folders
/// group, the default Quick access pins and the navigation tree read this one table.
public nonisolated struct SpecialFolders: Sendable {
    /// A standard or special folder.
    public enum Folder: String, CaseIterable, Hashable, Sendable {
        case desktop, documents, downloads, music, pictures, movies, home, library, publicFolder, applications, utilities, screenshots
    }

    /// The Folders group of This Mac, in the fixed order of DEV-001.
    public static let thisMacFolders: [Folder] = [.desktop, .documents, .downloads, .music, .pictures, .movies]
    /// The default Quick access pins, in the order of PANE-006.
    public static let defaultPins: [Folder] = [.home, .desktop, .downloads, .documents, .pictures, .music, .movies]
    /// The AirDrop window (`go.airDrop`).
    public static let airDropApplication = URL(filePath: "/System/Library/CoreServices/Finder.app/Contents/Applications/AirDrop.app",
                                                directoryHint: .isDirectory)
    /// System Settings (the "System Settings" leaf of Show All Folders, PANE-013).
    public static let systemSettingsURL = URL(string: "x-apple.systempreferences:") ?? URL(filePath: "/System/Applications/System Settings.app")
    /// Printers & Scanners (printer shares of a server, DEV-043).
    public static let printersSettingsURL = URL(string: "x-apple.systempreferences:com.apple.Print-Scan-Settings.extension")
        ?? URL(filePath: "/System/Applications/System Settings.app")

    /// The home folder.
    public let homeDirectory: URL
    /// The known folders (Desktop … Movies).
    public let knownFolders: FolderTypeDetector.KnownFolders
    /// The roots of the union folders.
    public let unionRoots: [SpecialFolderID: [URL]]
    /// Where new items and pastes of Applications go.
    public let applicationsDestination: URL
    /// The screenshot preference.
    public let screenshots: (any ScreenshotLocationReading)?

    /// The table for a home folder.
    ///
    /// - Parameters:
    ///   - homeDirectory: the home folder.
    ///   - knownFolders: the known folders (`nil` members fall back to `~/Desktop` …).
    ///   - unionRoots: the union roots; `nil` uses ``defaultRoots(for:homeDirectory:)``.
    ///   - applicationsDestination: `/Applications`.
    ///   - screenshots: the screenshot folder preference.
    public init(homeDirectory: URL, knownFolders: FolderTypeDetector.KnownFolders, unionRoots: [SpecialFolderID: [URL]]? = nil,
                applicationsDestination: URL = URL(filePath: "/Applications", directoryHint: .isDirectory),
                screenshots: (any ScreenshotLocationReading)? = nil) {
        self.homeDirectory = homeDirectory
        self.knownFolders = knownFolders
        self.applicationsDestination = applicationsDestination
        self.screenshots = screenshots
        var roots: [SpecialFolderID: [URL]] = [:]
        for id in SpecialFolderID.allCases { roots[id] = unionRoots?[id] ?? Self.defaultRoots(for: id, homeDirectory: homeDirectory) }
        self.unionRoots = roots
    }

    /// Finder's union roots: Applications = /Applications ∪ ~/Applications ∪ /System/Applications;
    /// Utilities = /Applications/Utilities ∪ /System/Applications/Utilities (D-52).
    public static func defaultRoots(for id: SpecialFolderID, homeDirectory: URL) -> [URL] {
        switch id {
        case .applications:
            [URL(filePath: "/Applications", directoryHint: .isDirectory),
             homeDirectory.appending(component: "Applications", directoryHint: .isDirectory),
             URL(filePath: "/System/Applications", directoryHint: .isDirectory)]
        case .utilities:
            [URL(filePath: "/Applications/Utilities", directoryHint: .isDirectory),
             URL(filePath: "/System/Applications/Utilities", directoryHint: .isDirectory)]
        }
    }

    /// The roots of a union folder.
    public func roots(for id: SpecialFolderID) -> [URL] { unionRoots[id] ?? [] }

    /// The folder that receives new items, pastes and drops of a union folder.
    public func pasteDestination(for id: SpecialFolderID) -> URL {
        switch id {
        case .applications: applicationsDestination
        case .utilities: roots(for: .utilities).first ?? applicationsDestination.appending(component: "Utilities", directoryHint: .isDirectory)
        }
    }

    private func child(_ name: String) -> URL { homeDirectory.appending(component: name, directoryHint: .isDirectory) } // posix-name: the literal names of the standard home folders

    /// The file-system folder of a standard folder (`nil` for the union folders).
    public func url(for folder: Folder) -> URL? {
        switch folder {
        case .desktop: knownFolders.desktop ?? child("Desktop")
        case .documents: knownFolders.documents ?? child("Documents")
        case .downloads: knownFolders.downloads ?? child("Downloads")
        case .music: knownFolders.music ?? child("Music")
        case .pictures: knownFolders.pictures ?? child("Pictures")
        case .movies: knownFolders.movies ?? child("Movies")
        case .home: homeDirectory
        case .library: child("Library")
        case .publicFolder: child("Public")
        case .screenshots: screenshotFolder()
        case .applications, .utilities: nil
        }
    }

    /// The location that opening a folder shows (the union folders for Applications and
    /// Utilities, §4.11 note 2).
    public func location(for folder: Folder) -> Location {
        switch folder {
        case .applications: .special(.applications)
        case .utilities: .special(.utilities)
        default: .folderLocation(url(for: folder) ?? homeDirectory)
        }
    }

    /// The folder of a known location, when `url` is one (symbols of pins and tree rows).
    public func folder(at url: URL) -> Folder? {
        let path = url.modelPath
        let candidates: [Folder] = [.desktop, .documents, .downloads, .music, .pictures, .movies, .home, .library, .publicFolder]
        return candidates.first { self.url(for: $0)?.modelPath == path }
    }

    /// The SF Symbol of a folder (DEV-113, PANE-006).
    public static func symbolName(for folder: Folder) -> String {
        switch folder {
        case .desktop: "menubar.dock.rectangle"
        case .documents: "doc"
        case .downloads: "arrow.down.circle"
        case .music: "music.note"
        case .pictures: "photo"
        case .movies: "film"
        case .home: "house"
        case .library: "building.columns"
        case .publicFolder: "person.2"
        case .applications: "square.grid.3x3"
        case .utilities: "wrench.and.screwdriver"
        case .screenshots: "camera.viewfinder"
        }
    }

    /// The SF Symbol of a known folder, `nil` for other folders (the icon service draws those).
    public func symbolName(forFolderAt url: URL) -> String? {
        folder(at: url).map(Self.symbolName(for:))
    }

    /// The screenshot folder: the `com.apple.screencapture location` preference, else the
    /// Desktop (DEV-116).
    public func screenshotFolder() -> URL {
        screenshots?.screenshotFolder() ?? url(for: .desktop) ?? homeDirectory
    }

    /// The folder of a `com.apple.screencapture location` value (`~` expanded, trailing slashes
    /// removed); `nil` for values that are not absolute paths.
    public static func screenshotFolder(fromPreference value: String, homeDirectory: URL) -> URL? {
        var path = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if path == "~" { return homeDirectory }
        if path.hasPrefix("~/") { path = homeDirectory.modelPath + "/" + path.dropFirst(2) }
        guard path.hasPrefix("/") else { return nil }
        return URL(filePath: Location.normalizedPath(path), directoryHint: .isDirectory)
    }

    /// Whether an item is the Photos library package, which opens in Photos and is never
    /// browsed as a folder (DEV-116).
    public static func isPhotosLibrary(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "photoslibrary"
    }
}
