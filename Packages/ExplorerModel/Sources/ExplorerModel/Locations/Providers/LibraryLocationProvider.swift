import ExplorerCore
import ExplorerSearch
import ExplorerStores
import Foundation

/// The provider of `Location.libraries` and `Location.library` (DEV-107, DEV-110, DEV-112).
///
/// - The Libraries root lists every library as a virtual item (Large icons; Name, Type).
/// - A library shows the union of the top-level contents of its available locations, each item
///   marked with its `libraryLocation` ("Arrange by: Folder", the default grouping of the
///   library preset), live from every location; the members follow the library's definition.
/// - Arranged by metadata (every Arrange By choice except Folder: Month, Day, Rating, Author,
///   Album, Artist, Genre, Year, Length …), a library shows the files of its locations and all
///   their subfolders, from a live query over the locations (Spotlight with the crawler
///   fallback of ExplorerSearch); switching the arrangement switches the listing.
/// - Pastes, drops and new items in a library go to its default save location; without one the
///   paste reports ``noSaveLocationMessage(libraryName:)`` and writes nothing (ExplorerCommands).
public final class LibraryLocationProvider: LocationProvider {
    public let identifier = "library"
    /// The folder provider whose dependencies list and watch the locations.
    public let folders: FolderLocationProvider
    /// Runs the queries of metadata arrangements; without one, libraries list only the top
    /// level of their locations.
    public var runner: (any SearchRunning)?
    /// The settings those queries follow (hidden items, the index).
    public var settings: () -> AppSettings = { AppSettings() }
    /// The colour of a tag name (the tag registry), for the hits of those queries.
    public var tagColor: (String) -> TagColor = { _ in .none }
    private let store: LibraryStore
    private let scheduler: any ModelScheduling
    private let homeDirectory: URL
    /// The libraries whose arrangement lists every subfolder.
    private var subfolderLibraries: Set<LibraryID> = []
    private let scopeChanges = ObserverList<LibraryID>()

    /// A provider.
    public init(folders: FolderLocationProvider, store: LibraryStore, scheduler: any ModelScheduling, homeDirectory: URL) {
        self.folders = folders
        self.store = store
        self.scheduler = scheduler
        self.homeDirectory = homeDirectory
    }

    public func handles(_ location: Location) -> Bool {
        switch location {
        case .libraries, .library: true
        default: false
        }
    }

    public func capabilities(for location: Location) -> LocationCapabilities {
        switch location {
        case .library(let id):
            let library = store.library(id)
            let destination = saveDestination(for: id)
            let template = FolderTemplates.TemplateID(folderType: library?.optimizeFor.folderType ?? .generalItems)
            return LocationCapabilities(
                canCreateItems: true, canPaste: true, canRenameItems: true, canMoveItemsToTrash: true, canDeleteItems: true, canCutItems: true,
                dropBehavior: destination == nil ? .refuse : .transfer, pasteDestination: destination, isSpringTarget: destination != nil,
                supportsSearch: true, supportsFilters: true, supportsHiddenItems: true, isLive: true, hasSections: false, viewTemplate: template,
                itemsComeFromSeveralFolders: true
            )
        default:
            return LocationCapabilities(
                canCreateItems: false, canPaste: false, canRenameItems: false, canMoveItemsToTrash: false, canDeleteItems: false, canCutItems: false,
                dropBehavior: .refuse, pasteDestination: nil, isSpringTarget: false, supportsSearch: true, supportsFilters: true,
                supportsHiddenItems: false, isLive: true, hasSections: false, viewTemplate: .libraries, itemsComeFromSeveralFolders: false
            )
        }
    }

    public func makeSession(for location: Location, configuration: LocationLoadConfiguration) -> any LocationSession {
        let store = store
        switch location {
        case .libraries:
            return ComputedLocationSession(scheduler: scheduler, observe: { changed in
                [.observing(store.changes(), skipsFirst: true) { _ in changed() }]
            }, compute: {
                LocationSnapshot(items: store.libraries.map(Self.item(for:)))
            })
        case .library(let id):
            // The listing follows the arrangement: the top level for Folder, every subfolder for
            // a metadata arrangement; a switch lists again and replaces the items at once.
            var includesSubfolders = listsSubfolders(id)
            let scopeChanges = scopeChanges
            return WrappingLocationSession(observe: { [weak self] changed in
                [scopeChanges.add { changedID in
                    guard changedID == id, let self else { return }
                    let now = self.listsSubfolders(id)
                    guard now != includesSubfolders else { return }
                    includesSubfolders = now
                    changed()
                }]
            }, make: { [weak self] in
                guard let self else { return EmptyLocationSession() }
                if includesSubfolders, let runner = self.runner { return self.subfolderSession(of: id, runner: runner) }
                return self.topLevelSession(of: id, configuration: configuration)
            })
        default:
            return EmptyLocationSession()
        }
    }

    /// The union of the top-level contents of the library's available locations, each item
    /// marked with its location ("Arrange by: Folder").
    private func topLevelSession(of id: LibraryID, configuration: LocationLoadConfiguration) -> any LocationSession {
        let store = store
        let dependencies = folders.dependencies
        let home = homeDirectory.modelPath
        return UnionLocationSession(observe: { changed in
            [.observing(store.changes(), skipsFirst: true) { _ in changed() }]
        }, resolve: {
            guard let resolved = await store.resolvedLibrary(id) else {
                return .failure(LocationFailure(kind: .unavailable(remountURL: nil), error: ExplorerError(.notFound, itemName: id.rawValue)))
            }
            let members = resolved.locations.filter(\.isAvailable).map { resolution in
                let text = Self.locationText(of: resolution.url, home: home)
                return UnionLocationSession.Member(
                    key: resolution.url.modelPath, session: FolderSession(url: resolution.url, configuration: configuration, dependencies: dependencies)
                ) { item in
                    var copy = item
                    copy.extra[.libraryLocation] = .string(text)
                    return copy
                }
            }
            return .success(members)
        })
    }

    /// Every file of the library's locations and their subfolders: a live query over the
    /// locations (``subfolderRequest(of:)``), without the folders themselves; a change of the
    /// library's locations runs the query again.
    private func subfolderSession(of id: LibraryID, runner: any SearchRunning) -> any LocationSession {
        let store = store
        let scheduler = scheduler
        let settings = settings
        let home = homeDirectory
        let request = Self.subfolderRequest(of: id)
        let tagColor = tagColor
        return WrappingLocationSession(observe: { changed in
            [.observing(store.changes(), skipsFirst: true) { _ in changed() }]
        }, isIncluded: { !$0.isFolderLike }, make: {
            let roots = store.library(id)?.locations.map { Self.url(of: $0, home: home) } ?? []
            let session = SearchResultsSession(request: request, run: SearchRun(request: request), runner: runner, scheduler: scheduler,
                                               settings: settings, locations: SearchEngine.Locations(libraryRoots: [id: roots]), seed: nil,
                                               alwaysLive: true)
            session.tagColor = tagColor
            return session
        })
    }

    // MARK: Arrangements (DEV-110)

    /// The query of a metadata arrangement: everything in the library's locations and their
    /// subfolders.
    public nonisolated static func subfolderRequest(of id: LibraryID) -> SearchRequest {
        SearchRequest(query: "", scope: .library(id), options: SearchOptions(includesSubfolders: true))
    }

    /// Whether a library grouped by `groupBy` (in `bucketKind` buckets) is arranged by metadata:
    /// one of the Arrange By choices of its type (Appendix C §C.2.2) other than Folder.
    public nonisolated static func listsSubfolders(_ library: Library, groupBy: PropertyKey?, bucketKind: BucketKind?) -> Bool {
        guard let groupBy, groupBy != .libraryLocation else { return false }
        let template = PropertyCatalog.ViewTemplate(folderType: library.optimizeFor.folderType)
        return PropertyCatalog.libraryArrangements(for: template).contains { $0.key == groupBy && $0.bucketKind == bucketKind }
    }

    /// Whether a library currently lists every subfolder (a metadata arrangement, and a runner
    /// for its query).
    public func listsSubfolders(_ id: LibraryID) -> Bool {
        runner != nil && subfolderLibraries.contains(id)
    }

    /// The arrangement of a library's view changed (its tabs follow the shared view record):
    /// running sessions of the library switch their listing.
    public func setListsSubfolders(_ lists: Bool, for id: LibraryID) {
        guard lists != subfolderLibraries.contains(id) else { return }
        if lists { subfolderLibraries.insert(id) } else { subfolderLibraries.remove(id) }
        scopeChanges.send(id)
    }

    // MARK: Library facts

    /// The item of a library (the Libraries root, the navigation tree).
    public nonisolated static func item(for library: Library) -> FileItem {
        VirtualItems.item(id: VirtualItems.id("library", library.id.rawValue), target: .location(.library(library.id)), name: library.displayName,
                          symbolName: library.symbolName, typeDescription: loc("location.library.type"))
    }

    /// The default save location of a library (its path, `~` expanded).
    public func saveDestination(for id: LibraryID) -> URL? {
        guard let bookmark = store.library(id)?.defaultSaveLocation else { return nil }
        return Self.url(of: bookmark, home: homeDirectory)
    }

    /// "Saving to: ~/Documents" / „Speichern in: ~/Dokumente“ (the status bar of a library).
    public func savingToText(for id: LibraryID) -> String? {
        guard let url = saveDestination(for: id) else { return nil }
        return loc("location.library.savingTo \(PathText.abbreviated(url.modelPath, home: homeDirectory.modelPath))")
    }

    /// "The library “X” has no default save location. Choose one in the library's properties."
    public nonisolated static func noSaveLocationMessage(libraryName: String) -> String {
        loc("location.library.noSaveLocation \(libraryName)")
    }

    /// The URL of a stored bookmark's last known path (`~` expanded).
    nonisolated static func url(of bookmark: StoredBookmark, home: URL) -> URL {
        let path = bookmark.path
        if path == "~" { return home }
        if path.hasPrefix("~/") { return URL(filePath: home.modelPath + "/" + path.dropFirst(2), directoryHint: .isDirectory) }
        return URL(filePath: path, directoryHint: .isDirectory)
    }

    /// The `libraryLocation` value: the folder name and its `~`-abbreviated path.
    nonisolated static func locationText(of url: URL, home: String) -> String {
        FileNameCodec.displayName(of: url) + " (" + PathText.abbreviated(url.modelPath, home: home) + ")"
    }
}
