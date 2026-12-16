import Foundation
import Testing
@testable import ExplorerCore

struct BreadcrumbModelTests {
    static let snapshot = LocationHierarchyTests.snapshot
    static func folder(_ path: String) -> Location { LocationHierarchyTests.folder(path) }

    private func context(
        style: AppSettings.NetworkPathStyle = .url,
        abbreviateHome: Bool = false,
        names: [String: String] = ["/Users/alex/Desktop": "Schreibtisch"]
    ) -> BreadcrumbModel.Context {
        BreadcrumbModel.Context(
            volumes: Self.snapshot,
            networkPathStyle: style,
            abbreviateHome: abbreviateHome,
            folderDisplayNames: names,
            libraryNames: ["user-lib": "Projects"],
            deviceNames: ["cam": "Alex's iPhone"]
        )
    }

    private func titles(_ location: Location, _ context: BreadcrumbModel.Context? = nil) -> [String] {
        BreadcrumbModel(location: location, context: context ?? self.context()).segments.map(\.title)
    }

    // MARK: Segments (NAV-010, NAV-002)

    @Test func localFolderSegments() {
        LocalizationOverride.withLanguage("en") {
            #expect(titles(Self.folder("/Users/alex/Documents")) == ["This Mac", "Macintosh HD", "Users", "alex", "Documents"])
        }
        LocalizationOverride.withLanguage("de") {
            #expect(titles(Self.folder("/Users/alex/Desktop")) == ["Dieser Mac", "Macintosh HD", "Users", "alex", "Schreibtisch"])
        }
    }

    @Test func segmentKindsAndCurrentSegment() {
        let model = BreadcrumbModel(location: Self.folder("/Users/alex/Documents"), context: context())
        #expect(model.segments.map(\.kind) == [.virtualRoot, .volume, .folder, .folder, .folder])
        #expect(model.segments.map(\.isCurrent) == [false, false, false, false, true])
        #expect(model.rootSegment?.location == .thisMac)
        #expect(model.currentSegment?.posixPath == "/Users/alex/Documents")
        #expect(model.segments[1].posixPath == "/")
        #expect(Set(model.segments.map(\.id)).count == model.segments.count)
        #expect(model.pathMenuLocations.map(\.title).first == "Documents")
        #expect(model.title == "Documents")
    }

    @Test func otherVolumesSkipTheVolumesFolder() {
        LocalizationOverride.withLanguage("en") {
            #expect(titles(Self.folder("/Volumes/USB/Photos")) == ["This Mac", "USB", "Photos"])
            #expect(titles(Self.folder("/Volumes")) == ["This Mac", "Macintosh HD", "Volumes"])
        }
    }

    @Test func networkSharesSitUnderNetwork() {
        LocalizationOverride.withLanguage("en") {
            let model = BreadcrumbModel(location: Self.folder("/Volumes/share/docs"), context: context())
            #expect(model.segments.map(\.title) == ["Network", "server", "share", "docs"])
            #expect(model.segments.map(\.kind) == [.virtualRoot, .networkHost, .networkShare, .folder])
            var off = context()
            off.serversUnderNetwork = false
            #expect(titles(Self.folder("/Volumes/share/docs"), off) == ["This Mac", "share", "docs"])
        }
    }

    @Test func cloudRootsStartTheBreadcrumb() {
        let path = "/Users/alex/Library/Mobile Documents/com~apple~CloudDocs/Projects"
        #expect(titles(Self.folder(path)) == ["iCloud Drive", "Projects"])
        #expect(BreadcrumbModel(location: Self.folder(path), context: context()).rootSegment?.kind == .cloudRoot)
    }

    @Test func virtualLocations() {
        LocalizationOverride.withLanguage("en") {
            #expect(titles(.home) == ["Home"])
            #expect(titles(.trash) == ["Trash"])
            #expect(titles(.gallery) == ["Gallery"])
            #expect(titles(.library(.documents)) == ["Libraries", "Documents"])
            #expect(titles(.library(LibraryID(rawValue: "user-lib"))) == ["Libraries", "Projects"])
            #expect(titles(.tag(TagRef(name: "Red", color: .red))) == ["Tags", "Red"])
            #expect(titles(.networkHost(NetworkHost(name: "NAS"))) == ["Network", "NAS"])
            #expect(titles(.special(.utilities)) == ["This Mac", "Macintosh HD", "Applications", "Utilities"])
            #expect(titles(.device(DeviceID(rawValue: "cam"), innerPath: "DCIM/100APPLE")) == ["This Mac", "Alex's iPhone", "DCIM", "100APPLE"])
        }
        LocalizationOverride.withLanguage("de") {
            #expect(titles(.library(.pictures)) == ["Bibliotheken", "Bilder"])
            #expect(titles(.tag(TagRef(name: "Rot"))) == ["Tags", "Rot"])
            #expect(titles(.special(.applications)) == ["Dieser Mac", "Macintosh HD", "Programme"])
        }
        let tag = BreadcrumbModel(location: .tag(TagRef(name: "Red", color: .red)), context: context())
        #expect(tag.currentSegment?.tagColor == .red)
        #expect(tag.currentSegment?.kind == .tag)
    }

    @Test func archivesContinueTheBreadcrumb() {
        let archive = URL(filePath: "/Users/alex/x/a.zip")
        let model = BreadcrumbModel(location: .archive(archiveURL: archive, innerPath: "docs/sub"), context: context())
        #expect(model.segments.map(\.title).suffix(4) == ["x", "a.zip", "docs", "sub"])
        #expect(model.segments.map(\.kind).suffix(3) == [.archive, .archiveFolder, .archiveFolder])
        #expect(model.segments.first { $0.kind == .archive }?.posixPath == "/Users/alex/x/a.zip")
    }

    @Test func searchResultsAddAFinalCrumb() {
        let request = SearchRequest(query: "invoice", scope: Self.folder("/Users/alex/Documents"))
        LocalizationOverride.withLanguage("en") {
            let model = BreadcrumbModel(location: .search(request), context: context())
            #expect(model.segments.map(\.title) == ["This Mac", "Macintosh HD", "Users", "alex", "Documents", "Search Results in Documents"])
            #expect(model.currentSegment?.kind == .searchResults)
            #expect(model.title == "invoice – Search Results in Documents")
            #expect(model.segments[4].location == Self.folder("/Users/alex/Documents"), "an earlier crumb leaves the search")
        }
        LocalizationOverride.withLanguage("de") {
            let model = BreadcrumbModel(location: .search(request), context: context())
            #expect(model.currentSegment?.title == "Suchergebnisse in Documents")
            #expect(model.title == "invoice – Suchergebnisse in Documents")
        }
    }

    @Test func multiFolderSearchesNameEveryFolder() {
        // SRCH-013: Search Again In ▸ Custom… with several folders.
        let roots = ["/Users/alex/Documents", "/Users/alex/Desktop", "/Users/alex/Music"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        let request = SearchScope.roots(roots).request(query: "invoice")
        LocalizationOverride.withLanguage("en") {
            let model = BreadcrumbModel(location: .search(request), context: context())
            #expect(model.currentSegment?.title == "Search Results in Documents, Schreibtisch, and Music")
        }
        LocalizationOverride.withLanguage("de") {
            let model = BreadcrumbModel(location: .search(request), context: context())
            #expect(model.currentSegment?.title == "Suchergebnisse in Documents, Schreibtisch und Music")
        }
    }

    @Test func connectorSearchesNameTheirConnector() throws {
        // SRCH-094: "report – Search Results in Contoso Docs".
        let connector = SearchConnector(shortName: "Contoso Docs", template: "https://docs.example.com/rss?q={searchTerms}")
        let request = SearchRequest.connectorSearch(query: "report", connector: connector)
        #expect(request.scope == .network && request.connector == connector)
        LocalizationOverride.withLanguage("en") {
            let model = BreadcrumbModel(location: .search(request), context: context())
            #expect(model.currentSegment?.title == "Search Results in Contoso Docs")
            #expect(model.title == "report – Search Results in Contoso Docs")
        }
        let coded = try JSONDecoder().decode(SearchRequest.self, from: try JSONEncoder().encode(request))
        #expect(coded == request, "the connector survives the session")
    }

    @Test func searchIdentitiesIncludeRootsRawQueriesAndConnectors() {
        // Search Again In ▸ Custom… with more folders, a smart folder or a connector is a new location.
        let documents = URL(fileURLWithPath: "/Users/alex/Documents", isDirectory: true)
        let pictures = URL(fileURLWithPath: "/Users/alex/Pictures", isDirectory: true)
        let single = Location.search(SearchRequest(query: "x", scope: .folder(documents)))
        let several = Location.search(SearchScope.roots([documents, pictures]).request(query: "x"))
        #expect(!single.isSameLocation(as: several))
        #expect(several.isSameLocation(as: .search(SearchScope.roots([documents, pictures]).request(query: "x"))))
        var raw = SearchRequest(query: "x", scope: .thisMac)
        raw.rawSpotlightQuery = "x"
        #expect(!Location.search(raw).isSameLocation(as: .search(SearchRequest(query: "x", scope: .thisMac))))
        let connector = SearchConnector(shortName: "C", template: "https://c.example.com/?q={searchTerms}")
        let other = SearchConnector(shortName: "D", template: "https://d.example.com/?q={searchTerms}")
        #expect(!Location.search(.connectorSearch(query: "x", connector: connector)).isSameLocation(as: .search(SearchRequest(query: "x", scope: .network))))
        #expect(!Location.search(.connectorSearch(query: "x", connector: connector)).isSameLocation(as: .search(.connectorSearch(query: "x", connector: other))))
        #expect(single.identityKey == "search:x|" + Location.folder(documents).identityKey + "|" + String(describing: SearchOptions()),
                "plain searches keep their identity")
    }

    @Test func searchRequestsWithoutRootsDecodeAndEncodeAsBefore() throws {
        let request = SearchRequest(query: "x", scope: Self.folder("/Users/alex/Documents"))
        let data = try JSONEncoder().encode(request)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == ["query", "scope", "options"], "documents of earlier versions stay identical")
        #expect(try JSONDecoder().decode(SearchRequest.self, from: data) == request)
        let multi = SearchScope.roots([URL(fileURLWithPath: "/a", isDirectory: true), URL(fileURLWithPath: "/b", isDirectory: true)]).request(query: "x")
        let decoded = try JSONDecoder().decode(SearchRequest.self, from: try JSONEncoder().encode(multi))
        #expect(decoded == multi && decoded.roots.map(\.path) == ["/a", "/b"])
        let scope = try JSONDecoder().decode(SearchScope.self, from: try JSONEncoder().encode(SearchScope(multi)))
        #expect(scope.isMultiRoot && scope.request(query: "x") == multi)
        // One root is an ordinary folder search.
        let single = SearchRequest(query: "x", scope: .thisMac, roots: [URL(fileURLWithPath: "/a", isDirectory: true)])
        #expect(!single.isMultiRoot && single.scope == .folder(URL(fileURLWithPath: "/a", isDirectory: true)) && single.roots.isEmpty)
        #expect(SearchRequest(query: "x", scope: .thisMac).searchedFolders.isEmpty)
    }

    @Test func colonNamesAreShownWithSlashes() {
        #expect(titles(Self.folder("/Users/alex/AC:DC")).last == "AC/DC")
        #expect(BreadcrumbModel.editText(for: Self.folder("/Users/alex/AC:DC"), context: context()) == "/Users/alex/AC:DC")
    }

    @Test func dropTargets() {
        let model = BreadcrumbModel(location: Self.folder("/Users/alex"), context: context())
        #expect(model.segments.map(\.acceptsDrops) == [false, true, true, true])
        #expect(BreadcrumbModel(location: .trash, context: context()).currentSegment?.acceptsDrops == true)
        #expect(BreadcrumbModel(location: .home, context: context()).currentSegment?.acceptsDrops == false)
        let search = BreadcrumbModel(location: .search(SearchRequest(query: "a", scope: .home)), context: context())
        #expect(search.currentSegment?.acceptsDrops == false)
        #expect(BreadcrumbModel(location: .special(.applications), context: context()).currentSegment?.acceptsDrops == true)
        let archive = BreadcrumbModel(location: .archive(archiveURL: URL(filePath: "/a.zip"), innerPath: "d"), context: context())
        #expect(archive.currentSegment?.acceptsDrops == false)
        #expect(BreadcrumbModel(location: .thisMac, context: context()).currentSegment?.isDragSource == false)
        #expect(model.currentSegment?.isDragSource == true)
    }

    // MARK: Edit text (NAV-031)

    @Test func editTextOfFolders() {
        #expect(BreadcrumbModel.editText(for: Self.folder("/Users/alex/Documents"), context: context()) == "/Users/alex/Documents")
        #expect(BreadcrumbModel.editText(for: Self.folder("/Users/alex/Documents"), context: context(abbreviateHome: true)) == "~/Documents")
        #expect(BreadcrumbModel.editText(for: Self.folder("/Users/alex"), context: context(abbreviateHome: true)) == "~")
        #expect(BreadcrumbModel.editText(for: Self.folder("/Users/alexandra"), context: context(abbreviateHome: true)) == "/Users/alexandra")
    }

    @Test func editTextOfVirtualLocations() {
        LocalizationOverride.withLanguage("en") {
            #expect(BreadcrumbModel.editText(for: .thisMac, context: context()) == "This Mac")
            #expect(BreadcrumbModel.editText(for: .trash, context: context()) == "Trash")
            #expect(BreadcrumbModel.editText(for: .allTags, context: context()) == "Tags")
            #expect(BreadcrumbModel.editText(for: .special(.applications), context: context()) == "Applications")
            #expect(BreadcrumbModel.editText(for: .library(.music), context: context()) == "Libraries/Music")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(BreadcrumbModel.editText(for: .thisMac, context: context()) == "Dieser Mac")
            #expect(BreadcrumbModel.editText(for: .trash, context: context()) == "Papierkorb")
            #expect(BreadcrumbModel.editText(for: .home, context: context()) == "Start")
            #expect(BreadcrumbModel.editText(for: .gallery, context: context()) == "Katalog")
            #expect(BreadcrumbModel.editText(for: .special(.utilities), context: context()) == "Dienstprogramme")
        }
    }

    @Test func editTextOfNetworkShares() {
        let path = Self.folder("/Volumes/share/sub/My Folder")
        #expect(BreadcrumbModel.editText(for: path, context: context()) == "smb://server/share/sub/My%20Folder")
        #expect(BreadcrumbModel.editText(for: path, context: context(style: .unc)) == "\\\\server\\share\\sub\\My Folder")
        #expect(BreadcrumbModel.editText(for: Self.folder("/Volumes/share"), context: context()) == "smb://server/share")
        #expect(BreadcrumbModel.editText(for: Self.folder("/Volumes/share"), context: context(style: .unc)) == "\\\\server\\share")
        let host = Location.networkHost(NetworkHost(name: "NAS", hostName: "nas.local", serviceTypes: ["_afpovertcp._tcp"]))
        #expect(BreadcrumbModel.editText(for: host, context: context()) == "afp://nas.local")
        #expect(BreadcrumbModel.editText(for: host, context: context(style: .unc)) == "\\\\nas.local")
    }

    @Test func editTextOfSearchesTagsArchivesAndDevices() {
        let search = SearchRequest(query: "kind:picture", scope: Self.folder("/Users/alex"))
        #expect(BreadcrumbModel.editText(for: .search(search), context: context()) == "macexplorer://search?q=kind%3Apicture&scope=%2FUsers%2Falex")
        #expect(BreadcrumbModel.editText(for: .tag(TagRef(name: "Project X")), context: context()) == "macexplorer://search?tag=Project%20X")
        let archive = Location.archive(archiveURL: URL(filePath: "/Users/alex/x/a.zip"), innerPath: "docs")
        #expect(BreadcrumbModel.editText(for: archive, context: context()) == "/Users/alex/x/a.zip/docs")
        #expect(BreadcrumbModel.editText(for: archive, context: context(abbreviateHome: true)) == "~/x/a.zip/docs")
        #expect(BreadcrumbModel.editText(for: .device(DeviceID(rawValue: "cam"), innerPath: "DCIM"), context: context()) == "Alex's iPhone/DCIM")
        var custom = context()
        custom.searchURI = { "custom:\($0.query)" }
        #expect(BreadcrumbModel.editText(for: .search(search), context: custom) == "custom:kind:picture")
    }

    @Test func computerNameReplacesThisMac() {
        var settings = AppSettings()
        settings.navigation.paneThisMacLabel = .computerName
        let named = BreadcrumbModel.Context(settings: settings, volumes: Self.snapshot, computerName: "Alex's Mac")
        #expect(BreadcrumbModel(location: .thisMac, context: named).title == "Alex's Mac")
        #expect(BreadcrumbModel.editText(for: .thisMac, context: named) == "Alex's Mac")
        let plain = BreadcrumbModel.Context(settings: AppSettings(), volumes: Self.snapshot, computerName: "Alex's Mac")
        LocalizationOverride.withLanguage("en") {
            #expect(BreadcrumbModel(location: .thisMac, context: plain).title == "This Mac")
        }
    }

    @Test func contextFromSettings() {
        var settings = AppSettings()
        settings.navigation.addressBarNetworkPathStyle = .unc
        settings.navigation.abbreviateHome = true
        settings.navigation.addressBarServersUnderNetwork = false
        let context = BreadcrumbModel.Context(settings: settings, volumes: Self.snapshot)
        #expect(context.networkPathStyle == .unc)
        #expect(context.abbreviateHome)
        #expect(!context.serversUnderNetwork)
    }

    // MARK: Overflow (NAV-014)

    @Test func overflowCollapsesAncestorsFromTheLeft() {
        let model = BreadcrumbModel(location: Self.folder("/Users/alex/Documents"), context: context())
        let widths: [Double] = [80, 110, 60, 50, 100]
        let fits = model.overflowLayout(segmentWidths: widths, availableWidth: 400, overflowButtonWidth: 24)
        #expect(fits.collapsed.isEmpty && fits.visible.count == 5 && !fits.showsOverflowButton)
        let tight = model.overflowLayout(segmentWidths: widths, availableWidth: 250, overflowButtonWidth: 24)
        #expect(tight.collapsed.map(\.location) == [.thisMac, Self.folder("/")])
        #expect(tight.collapsed.last?.title == "Macintosh HD")
        #expect(tight.visible.map(\.title) == ["Users", "alex", "Documents"])
        #expect(!tight.truncatesCurrent)
        let tiny = model.overflowLayout(segmentWidths: widths, availableWidth: 60, overflowButtonWidth: 24)
        #expect(tiny.visible.map(\.title) == ["Documents"], "the current folder never collapses")
        #expect(tiny.truncatesCurrent)
        #expect(tiny.collapsed.count == 4)
    }

    @Test func overflowAndRootMenus() {
        LocalizationOverride.withLanguage("en") {
            var settings = AppSettings()
            let model = BreadcrumbModel(location: Self.folder("/Users/alex/Documents"), context: context())
            let collapsed = Array(model.segments.prefix(2))
            let menu = BreadcrumbModel.overflowMenuItems(collapsed: collapsed, context: context(), settings: settings)
            #expect(menu.prefix(2).map(\.title) == ["This Mac", "Macintosh HD"])
            #expect(menu[1].isFollowedBySeparator)
            let root = BreadcrumbModel.rootMenuItems(context: context(), settings: settings).map(\.title)
            #expect(root == ["Home", "Gallery", "iCloud Drive", "This Mac", "alex", "Schreibtisch", "Documents", "Downloads", "Applications", "Macintosh HD", "USB", "Network", "Trash"])
            settings.navigation.paneShowLibraries = true
            settings.navigation.paneShowGallery = false
            settings.navigation.paneShowTrash = false
            let changed = BreadcrumbModel.rootMenuItems(context: context(), settings: settings).map(\.title)
            #expect(changed.contains("Libraries"))
            #expect(!changed.contains("Gallery"))
            #expect(!changed.contains("Trash"))
        }
    }
}
