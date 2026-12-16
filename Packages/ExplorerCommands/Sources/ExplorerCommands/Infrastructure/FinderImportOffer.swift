import ExplorerCore
import ExplorerModel
import ExplorerStores
import ExplorerSystem
import Foundation

/// What Import Finder Sidebar Favorites… offers (MAC-G030, MAC-G031) and how the checked rows
/// are applied: favourites that are not pinned yet become Quick access pins (an unmounted one as
/// an unavailable pin), checked Locations rows show their navigation-pane node (unchecked rows
/// leave the setting unchanged), and the Connect to Server lists are merged into
/// `NetworkLocationStore` without duplicates and without credentials.
struct FinderImportOffer {
    /// The favourites that are not pinned yet, in Finder order.
    var favorites: [FinderFavorite]
    /// The Locations rows that map to a navigation-pane setting.
    var locations: [FinderLocationSetting]
    /// Connect to Server favourites that MacExplorer does not have yet.
    var serverFavorites: [URL]
    /// Recent servers that MacExplorer does not have yet (most recent first).
    var recentServers: [URL]

    /// The row identifier of a favourite.
    static func favoriteID(_ index: Int) -> String { "favorite.\(index)" }
    /// The row identifier of a location.
    static func locationID(_ key: String) -> String { "location." + key }
    /// The row of the Connect to Server favourites.
    static let serverFavoritesID = "servers.favorites"
    /// The row of the recent servers.
    static let recentServersID = "servers.recent"

    /// The offer of a sidebar read, without what MacExplorer already has.
    init(sidebar: FinderSidebarImport, app: AppModel) async {
        let pins = await app.stores.quickAccess.resolvedPins().compactMap(\.url)
        favorites = FinderSidebarReader.newFavorites(sidebar.favorites, existingPins: pins)
        locations = sidebar.locations
        let store = app.stores.networkLocations
        let knownFavorites = Set(store.favoriteServers.compactMap { FinderSidebarReader.normalizedServerURL($0)?.absoluteString.lowercased() })
        let knownRecents = Set(store.recentServers.compactMap { FinderSidebarReader.normalizedServerURL($0)?.absoluteString.lowercased() })
        serverFavorites = sidebar.serverFavorites.filter { !knownFavorites.contains($0.absoluteString.lowercased()) }
        recentServers = sidebar.recentServers.filter { !knownRecents.contains($0.absoluteString.lowercased()) }
    }

    /// An offer from explicit parts (tests).
    init(favorites: [FinderFavorite], locations: [FinderLocationSetting], serverFavorites: [URL], recentServers: [URL]) {
        self.favorites = favorites
        self.locations = locations
        self.serverFavorites = serverFavorites
        self.recentServers = recentServers
    }

    /// Nothing new to offer.
    var isEmpty: Bool { favorites.isEmpty && locations.isEmpty && serverFavorites.isEmpty && recentServers.isEmpty }

    /// The checklist: "Favorites" (all checked), "Locations" (Finder's state) and "Connect to
    /// Server" with "Server favorites (n)" and "Recent servers (n)" (hidden when n = 0).
    func checklist(isOnboarding: Bool, home: URL) -> ChecklistRequest {
        var groups: [ChecklistRequest.Group] = []
        if !favorites.isEmpty {
            let home = home.path(percentEncoded: false)
            groups.append(ChecklistRequest.Group(id: "favorites", title: CommandTexts.finderImportFavoritesGroup, rows: favorites.enumerated().map { index, favorite in
                ChecklistRequest.Row(id: Self.favoriteID(index), title: favorite.name,
                                     detail: PathText.abbreviated(favorite.url.path(percentEncoded: false), home: home)
                                         + (favorite.isAvailable ? "" : " – " + CommandTexts.finderImportUnavailable),
                                     symbolName: "folder", isChecked: true)
            }))
        }
        if !locations.isEmpty {
            groups.append(ChecklistRequest.Group(id: "locations", title: CommandTexts.finderImportLocationsGroup, rows: locations.map { location in
                ChecklistRequest.Row(id: Self.locationID(location.settingKey), title: location.title, isChecked: location.isShownInFinder)
            }))
        }
        let sidebar = FinderSidebarImport(serverFavorites: serverFavorites, recentServers: recentServers)
        var servers: [ChecklistRequest.Row] = []
        if let title = sidebar.serverFavoritesRowTitle {
            servers.append(ChecklistRequest.Row(id: Self.serverFavoritesID, title: title, detail: serverFavorites.map(\.absoluteString).joined(separator: ", "),
                                                symbolName: "server.rack"))
        }
        if let title = sidebar.recentServersRowTitle {
            servers.append(ChecklistRequest.Row(id: Self.recentServersID, title: title, detail: recentServers.map(\.absoluteString).joined(separator: ", "),
                                                symbolName: "clock"))
        }
        if !servers.isEmpty {
            groups.append(ChecklistRequest.Group(id: "servers", title: CommandTexts.finderImportServersGroup, rows: servers))
        }
        return ChecklistRequest(title: CommandTexts.finderImportTitle, message: CommandTexts.finderImportMessage, groups: groups,
                                confirmTitle: CommandTexts.importButton, cancelTitle: isOnboarding ? CommandTexts.skipButton : AlertButton.cancel.title)
    }

    /// The navigation-pane setting a Locations row shows.
    static func settingKey(named name: String) -> SettingKey<Bool>? {
        switch name {
        case AppSettings.Keys.navigationPaneShowTrash.name: AppSettings.Keys.navigationPaneShowTrash
        case AppSettings.Keys.navigationPaneShowCloudProviders.name: AppSettings.Keys.navigationPaneShowCloudProviders
        case AppSettings.Keys.navigationPaneShowThisMac.name: AppSettings.Keys.navigationPaneShowThisMac
        case AppSettings.Keys.navigationPaneShowNetwork.name: AppSettings.Keys.navigationPaneShowNetwork
        default: nil
        }
    }

    /// Applies the checked rows; returns the number of new pins.
    func apply(_ chosen: Set<String>, app: AppModel) async -> Int {
        let folders = favorites.enumerated().filter { chosen.contains(Self.favoriteID($0.offset)) }.map(\.element.url)
        var pinned = 0
        if !folders.isEmpty { pinned = await app.stores.quickAccess.importFolders(folders).added.count }
        for location in locations where chosen.contains(Self.locationID(location.settingKey)) {
            guard let key = Self.settingKey(named: location.settingKey), !app.settings[key] else { continue }
            app.set(true, for: key)
        }
        let store = app.stores.networkLocations
        if chosen.contains(Self.serverFavoritesID), !serverFavorites.isEmpty {
            store.importFavoriteServers(serverFavorites, replacing: false)
        }
        if chosen.contains(Self.recentServersID) {
            // Oldest first, so Finder's most recent server ends up first.
            for server in recentServers.reversed() { store.recordRecentServer(server) }
        }
        Log.system.info("Imported \(folders.count, privacy: .public) favorites and \(chosen.count, privacy: .public) rows from Finder's sidebar")
        return pinned
    }
}
