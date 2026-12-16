import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerSystem

/// An in-memory stand-in for Finder's shared file lists; the real sidebar is never read or
/// changed by these tests.
final class SharedFileListFixture: SharedFileListAccessing, @unchecked Sendable {
    private let lock = NSLock()
    var lists: [SharedFileListName: [SharedFileListItem]]
    var isAvailable = true
    var failsSnapshot = false
    var failsInsert = false
    var delay: TimeInterval = 0
    private(set) var inserted: [URL] = []

    init(_ lists: [SharedFileListName: [SharedFileListItem]] = [:]) {
        self.lists = lists
    }

    func snapshot(of list: SharedFileListName) throws(ExplorerError) -> [SharedFileListItem] {
        if delay > 0 { Thread.sleep(forTimeInterval: delay) }
        if failsSnapshot { throw ExplorerError(.unsupported) }
        return lock.withLock { lists[list] ?? [] }
    }

    func insert(_ url: URL, into list: SharedFileListName) throws(ExplorerError) {
        if failsInsert { throw ExplorerError(.writeFailed, url: url) }
        lock.withLock {
            inserted.append(url)
            lists[list, default: []].append(SharedFileListItem(name: url.lastPathComponent, url: url))
        }
    }

    func remove(_ url: URL, from list: SharedFileListName) throws(ExplorerError) -> Bool {
        lock.withLock {
            let before = lists[list]?.count ?? 0
            lists[list]?.removeAll { $0.url.map(IntegrationSupport.canonicalPath) == IntegrationSupport.canonicalPath(url) }
            return (lists[list]?.count ?? 0) < before
        }
    }
}

@Suite(.timeLimit(.minutes(3)))
struct FinderSidebarReaderTests {
    struct Fixture {
        let directory: TemporaryDirectory
        let applications: URL, documents: URL, downloads: URL, missing: URL
        init() throws {
            directory = try TemporaryDirectory()
            applications = try directory.createFolder("Applications")
            documents = try directory.createFolder("Documents")
            downloads = try directory.createFolder("Downloads")
            missing = URL(fileURLWithPath: "/Volumes/Unplugged Disk/Projects", isDirectory: true)
        }

        var favorites: [SharedFileListItem] {
            [
                SharedFileListItem(name: "Programme", url: applications),
                SharedFileListItem(name: nil, url: URL(string: "nwnode://domain-AirDrop"), specialIdentifier: "com.apple.LSSharedFileList.IsMeetingRoom"),
                SharedFileListItem(name: "Zuletzt benutzt", url: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app/Contents/Resources/MyLibraries/myDocuments.cannedSearch")),
                SharedFileListItem(name: "Dokumente", url: documents),
                SharedFileListItem(name: "Downloads", url: downloads),
                SharedFileListItem(name: "Dokumente", url: documents),
                SharedFileListItem(name: "Projects", url: missing),
                SharedFileListItem(name: "Tags", url: URL(string: "x-finder:tags")),
                SharedFileListItem(name: "Remote", url: URL(string: "com-apple-sfl://com.apple.LSSharedFileList.IsRemoteDisc")),
            ]
        }
    }

    @Test func favoritesKeepFinderOrderAndNamesAndSkipSpecialItems() throws {
        let fixture = try Fixture()
        let favorites = FinderSidebarReader.favorites(from: fixture.favorites) { FileManager.default.fileExists(atPath: $0.path) }
        #expect(favorites.map(\.name) == ["Programme", "Dokumente", "Downloads", "Projects"])
        #expect(favorites.map(\.isAvailable) == [true, true, true, false])
    }

    @Test func aSecondImportAddsNothingNew() throws {
        let fixture = try Fixture()
        let favorites = FinderSidebarReader.favorites(from: fixture.favorites) { _ in true }
        let first = FinderSidebarReader.newFavorites(favorites, existingPins: [fixture.documents])
        #expect(first.map(\.name) == ["Programme", "Downloads", "Projects"])
        let second = FinderSidebarReader.newFavorites(favorites, existingPins: favorites.map(\.url))
        #expect(second.isEmpty)
        // Identity, not spelling: a pin through a symbolic link is the same folder.
        let link = try fixture.directory.createSymlink("DocsLink", to: fixture.documents.path)
        #expect(FinderSidebarReader.newFavorites([FinderFavorite(name: "D", url: fixture.documents, isAvailable: true)], existingPins: [link]).isEmpty)
    }

    @Test func locationsMapToNavigationPaneSettings() {
        let items = [
            SharedFileListItem(name: "Google Drive", url: URL(fileURLWithPath: "/Users/alex/Library/CloudStorage/GoogleDrive-alex"), specialIdentifier: "FileProvider"),
            SharedFileListItem(name: nil, url: URL(string: "nwnode://domain-AirDrop"), specialIdentifier: "com.apple.LSSharedFileList.IsMeetingRoom"),
            SharedFileListItem(name: "Macintosh HD", url: URL(fileURLWithPath: "/")),
            SharedFileListItem(name: "/", url: URL(string: "x-finder:Trash"), specialIdentifier: "com.apple.LSSharedFileList.IsTrash"),
            SharedFileListItem(name: "alex", url: URL(fileURLWithPath: "/Users/alex"), specialIdentifier: "com.apple.LSSharedFileList.IsHome"),
            SharedFileListItem(name: "Network", url: URL(string: "nwnode://domain-local"), specialIdentifier: "com.apple.LSSharedFileList.IsNetwork"),
            SharedFileListItem(name: "Computer", url: nil, specialIdentifier: "com.apple.LSSharedFileList.IsComputer"),
        ]
        let locations = FinderSidebarReader.locations(from: items)
        #expect(locations.map(\.settingKey) == ["navigation.pane.showCloudProviders", "navigation.pane.showTrash", "navigation.pane.showNetwork",
                                                "navigation.pane.showThisMac"])
        #expect(locations.allSatisfy { $0.isShownInFinder })
        LocalizationOverride.withLanguage("de") {
            #expect(FinderSidebarReader.locations(from: items).map(\.title) == ["Cloud-Speicher", "Papierkorb", "Netzwerk", "Dieser Mac"])
        }
    }

    @Test func serversAreFilteredNormalizedAndStrippedOfCredentials() {
        let items = [
            "smb://alex:secret@NAS.local/Share/", "SMB://nas.local/Share", "afp://old.local/Share", "nfs://server/export",
            "ftp://ftp.example.com", "https://dav.example.com/files/", "vnc://mac.local", "smb://", "file:///Volumes/x",
        ].map { SharedFileListItem(name: nil, url: URL(string: $0)) }
        let servers = FinderSidebarReader.servers(from: items).map(\.absoluteString)
        #expect(servers == ["smb://nas.local/Share", "nfs://server/export", "ftp://ftp.example.com", "https://dav.example.com/files"])
        #expect(!servers.joined().contains("secret"))
    }

    @Test func serverRowsAreHiddenWhenEmpty() {
        #expect(FinderSidebarImport().serverFavoritesRowTitle == nil)
        #expect(FinderSidebarImport().recentServersRowTitle == nil)
        let import1 = FinderSidebarImport(serverFavorites: [URL(string: "smb://a/b")!, URL(string: "smb://c/d")!], recentServers: [URL(string: "nfs://e/f")!])
        LocalizationOverride.withLanguage("en") {
            #expect(import1.serverFavoritesRowTitle == "Server favorites (2)")
            #expect(import1.recentServersRowTitle == "Recent servers (1)")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(import1.serverFavoritesRowTitle == "Serverfavoriten (2)")
            #expect(import1.recentServersRowTitle == "Zuletzt verwendete Server (1)")
        }
    }

    /// Writes a fixture store the way Finder keeps it: an NSKeyedArchiver root dictionary with
    /// `items`, each with `Bookmark`, optional `Name` and `CustomItemProperties`.
    static func writeStore(_ list: SharedFileListName, _ items: [[String: Any]], home: URL, fileExtension: String = "sfl3") throws {
        let store = SharedFileListArchiveReader.storeFolder(homeDirectory: home)
        try FileManager.default.createDirectory(at: store, withIntermediateDirectories: true)
        let root: NSDictionary = ["items": items, "properties": [:]]
        let archive = try NSKeyedArchiver.archivedData(withRootObject: root, requiringSecureCoding: false)
        try archive.write(to: store.appendingPathComponent("\(list.rawValue).\(fileExtension)"))
    }

    static func storeItem(_ url: URL?, name: String? = nil, special: String? = nil, hidden: Bool = false) throws -> [String: Any] {
        var item: [String: Any] = [:]
        if let url { item["Bookmark"] = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) }
        if let name { item["Name"] = name }
        var properties: [String: Any] = [:]
        if let special { properties["com.apple.LSSharedFileList.SpecialItemIdentifier"] = special }
        if hidden { properties["com.apple.LSSharedFileList.ItemIsHidden"] = true }
        if !properties.isEmpty { item["CustomItemProperties"] = properties }
        return item
    }

    /// A home folder with Favorites, Locations and server stores.
    static func writeStores(_ fixture: Fixture) throws {
        let home = fixture.directory.url
        try writeStore(.favoriteItems, [
            storeItem(fixture.applications, name: "Programme"),
            storeItem(URL(string: "nwnode://domain-AirDrop"), name: "AirDrop", special: "com.apple.LSSharedFileList.IsMeetingRoom"),
            storeItem(fixture.documents, name: "Dokumente"),
            storeItem(fixture.downloads, name: "Downloads", hidden: true),
            storeItem(fixture.documents, name: "Dokumente"),
            storeItem(URL(string: "x-finder:tags"), name: "Tags"),
            ["Bookmark": Data([1, 2, 3]), "Name": "Broken"],
        ], home: home, fileExtension: "sfl4")
        try writeStore(.favoriteVolumes, [
            storeItem(URL(string: "x-finder:Trash"), name: "/", special: "com.apple.LSSharedFileList.IsTrash"),
            storeItem(nil, name: "Computer", special: "com.apple.LSSharedFileList.IsComputer", hidden: true),
            storeItem(URL(fileURLWithPath: "/"), name: "Macintosh HD"),
        ], home: home)
        try writeStore(.favoriteServers, [storeItem(URL(string: "smb://alex@NAS.local/Media/"), name: nil)], home: home)
        try writeStore(.recentServers, [storeItem(URL(string: "afp://old.local/Share")), storeItem(URL(string: "nfs://server/export"))], home: home)
    }

    @Test func theImportDecodesFindersStoreFiles() async throws {
        let fixture = try Fixture()
        try Self.writeStores(fixture)
        let reader = FinderSidebarReader(homeDirectory: fixture.directory.url, mayReadStore: { true })
        let result = try #require(await reader.read())
        #expect(result.favorites.map(\.name) == ["Programme", "Dokumente"], "Finder order; AirDrop, x-finder:, hidden and broken entries skipped")
        #expect(result.favorites.first?.url.resolvingSymlinksInPath() == fixture.applications.resolvingSymlinksInPath())
        #expect(result.locations.map(\.settingKey) == ["navigation.pane.showTrash", "navigation.pane.showThisMac"])
        #expect(result.locations.map(\.isShownInFinder) == [true, false], "preset to Finder's state")
        #expect(result.serverFavorites.map(\.absoluteString) == ["smb://nas.local/Media"])
        #expect(result.recentServers.map(\.absoluteString) == ["nfs://server/export"], "afp is skipped")
    }

    @Test func theNewestStoreFormatWins() throws {
        let fixture = try Fixture()
        try Self.writeStore(.favoriteItems, [Self.storeItem(fixture.documents, name: "Old")], home: fixture.directory.url, fileExtension: "sfl2")
        try Self.writeStore(.favoriteItems, [Self.storeItem(fixture.documents, name: "New")], home: fixture.directory.url, fileExtension: "sfl4")
        let items = try SharedFileListArchiveReader.items(of: .favoriteItems, homeDirectory: fixture.directory.url)
        #expect(items.map(\.name) == ["New"])
        #expect(throws: ExplorerError.self) { try SharedFileListArchiveReader.items(of: .recentServers, homeDirectory: fixture.directory.url) }
        #expect(throws: ExplorerError.self) { try SharedFileListArchiveReader.items(fromArchive: Data("garbage".utf8)) }
        let wrongRoot = try NSKeyedArchiver.archivedData(withRootObject: ["no items"] as NSArray, requiringSecureCoding: false)
        #expect(throws: ExplorerError.self) { try SharedFileListArchiveReader.items(fromArchive: wrongRoot) }
    }

    @Test func withoutAccessTheStoreIsNotRead() async throws {
        let fixture = try Fixture()
        try Self.writeStores(fixture)
        let asked = Mutex(0)
        let denied = FinderSidebarReader(homeDirectory: fixture.directory.url, mayReadStore: {
            asked.withLock { $0 += 1 }
            return false
        })
        #expect(await denied.read() == nil)
        #expect(asked.withLock { $0 } == 1)
        // The default asks the Full Disk Access probe of the injected home, whose protected
        // folders do not exist there, so the result is undetermined and the store is read.
        #expect(await FinderSidebarReader(homeDirectory: fixture.directory.url).read() != nil)
    }

    @Test func failuresAndTimeoutsSkipTheStepSilently() async throws {
        let fixture = try Fixture()
        let home = fixture.directory.url
        #expect(await FinderSidebarReader(homeDirectory: home, mayReadStore: { true }).read() == nil, "no store")
        try Self.writeStore(.favoriteItems, [], home: home)
        #expect(await FinderSidebarReader(homeDirectory: home, mayReadStore: { true }).read() == nil, "no items")
        let store = SharedFileListArchiveReader.storeFolder(homeDirectory: home)
        try Data("garbage".utf8).write(to: store.appendingPathComponent("com.apple.LSSharedFileList.FavoriteItems.sfl4"))
        #expect(await FinderSidebarReader(homeDirectory: home, mayReadStore: { true }).read() == nil, "undecodable store")

        // A store that blocks (a FIFO without a writer) hits the time limit. Opening the FIFO
        // never returns until the test releases it below, so a result at all proves the time
        // limit; the wall-clock bound only tells it from a hang and leaves headroom for a loaded
        // parallel test run (a stalled run once took 1.7 s for the 200-ms limit).
        #expect(FinderSidebarReader.timeout == .seconds(2))
        let slowHome = try TemporaryDirectory()
        let slowStore = SharedFileListArchiveReader.storeFolder(homeDirectory: slowHome.url)
        try FileManager.default.createDirectory(at: slowStore, withIntermediateDirectories: true)
        let fifo = slowStore.appendingPathComponent("com.apple.LSSharedFileList.FavoriteItems.sfl4")
        #expect(mkfifo(fifo.path, 0o600) == 0)
        let clock = ContinuousClock()
        let start = clock.now
        #expect(await FinderSidebarReader(homeDirectory: slowHome.url, mayReadStore: { true }, timeout: .milliseconds(200)).read() == nil)
        #expect(start.duration(to: clock.now) < .seconds(10))
        // Release the blocked read.
        let writer = open(fifo.path, O_WRONLY | O_NONBLOCK)
        if writer >= 0 { close(writer) }
    }

    @Test func theDeprecatedAPIIsResolvedAtRunTime() {
        // Only symbol resolution: the user's real sidebar is not read.
        let api = DeprecatedSharedFileListAPI()
        #expect(api.isAvailable == (dlsym(dlopen(nil, RTLD_NOW), "LSSharedFileListCreate") != nil))
        #expect(SharedFileListName.favoriteItems.rawValue == "com.apple.LSSharedFileList.FavoriteItems")
        #expect(SharedFileListName.favoriteItems.storeFileNames().contains("com.apple.LSSharedFileList.FavoriteItems.sfl3"))
    }
}

@Suite(.timeLimit(.minutes(3)))
struct FinderSidebarWriterTests {
    @Test func theSelfTestInsertsReadsAndRemovesATemporaryItem() async throws {
        let directory = try TemporaryDirectory()
        let api = SharedFileListFixture([.favoriteItems: [SharedFileListItem(name: "Documents", url: directory.url)]])
        let writer = FinderSidebarWriter(api: api, temporaryDirectory: directory.url)
        #expect(await writer.selfTest())
        #expect(api.inserted.count == 1)
        #expect(api.lists[.favoriteItems]?.count == 1, "the temporary item is removed again")
        #expect(!FileManager.default.fileExists(atPath: api.inserted[0].path))
    }

    @Test func aFailingSelfTestTurnsTheSettingOff() async throws {
        let directory = try TemporaryDirectory()
        let api = SharedFileListFixture()
        api.failsInsert = true
        #expect(await FinderSidebarWriter(api: api, temporaryDirectory: directory.url).selfTest() == false)
        let unavailable = SharedFileListFixture()
        unavailable.isAvailable = false
        #expect(await FinderSidebarWriter(api: unavailable, temporaryDirectory: directory.url).selfTest() == false)
        LocalizationOverride.withLanguage("en") { #expect(FinderSidebarWriter.selfTestFailedMessage == "Finder’s sidebar can’t be changed on this Mac.") }
        LocalizationOverride.withLanguage("de") {
            #expect(FinderSidebarWriter.selfTestFailedMessage == "Die Finder-Seitenleiste kann auf diesem Mac nicht geändert werden.")
            #expect(FinderSidebarWriter.firstPinTip.contains("„Im Finder zeigen“"))
        }
    }

    @Test func pinsAreAddedOnce() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Project")
        let api = SharedFileListFixture()
        let writer = FinderSidebarWriter(api: api, temporaryDirectory: directory.url)
        try await writer.addPin(folder)
        try await writer.addPin(folder)
        #expect(api.inserted == [folder])
    }
}

@Suite(.timeLimit(.minutes(3)))
struct DockIntegrationTests {
    @Test func appsGoToTheAppSideAndFoldersNextToTheTrash() async throws {
        let directory = try TemporaryDirectory()
        let app = try AppBundleFixture.make(in: directory.url, name: "Tool", bundleIdentifier: "com.example.tool")
        let folder = try directory.createFolder("Projects")
        let preferences = PreferencesInMemory()
        let runner = ProcessScript()
        let dock = DockIntegration(preferences: preferences, processRunner: runner)
        #expect(try await dock.add(app) == .added)
        #expect(try await dock.add(folder) == .added)
        let apps = try #require(preferences.value(forKey: "persistent-apps", in: .dock) as? [[String: Any]])
        let others = try #require(preferences.value(forKey: "persistent-others", in: .dock) as? [[String: Any]])
        #expect(apps.count == 1 && others.count == 1)
        #expect(apps[0]["tile-type"] as? String == "file-tile")
        #expect(others[0]["tile-type"] as? String == "directory-tile")
        #expect(DockIntegration.tileURL(apps[0]).map(IntegrationSupport.canonicalPath) == IntegrationSupport.canonicalPath(app))
        #expect(((apps[0]["tile-data"] as? [String: Any])?["file-label"] as? String) == "Tool")
        #expect(runner.requests.map { ([$0.executable.path] + $0.arguments).joined(separator: " ") } == ["/usr/bin/killall Dock", "/usr/bin/killall Dock"])
        #expect(preferences.synchronizedDomains == [.dock, .dock])
        #expect(await dock.contains(folder))
    }

    @Test func anItemAlreadyInTheDockIsNotAddedTwice() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("Report.pdf", contents: "x")
        let preferences = PreferencesInMemory([.dock: ["persistent-others": [["tile-data": ["file-data": ["_CFURLString": file.path, "_CFURLStringType": 0]]]]]])
        let runner = ProcessScript()
        #expect(try await DockIntegration(preferences: preferences, processRunner: runner).add(file) == .alreadyInDock)
        #expect(runner.requests.isEmpty, "the Dock does not restart")
    }

    @Test func confirmationText() {
        LocalizationOverride.withLanguage("en") { #expect(DockIntegration.confirmationMessage == "The Dock will restart.") }
        LocalizationOverride.withLanguage("de") { #expect(DockIntegration.confirmationMessage == "Das Dock wird neu gestartet.") }
        #expect(DockIntegration.section(for: URL(fileURLWithPath: "/Applications/Tool.app")) == .apps)
        #expect(DockIntegration.section(for: URL(fileURLWithPath: "/Users/alex/Documents")) == .others)
    }
}
