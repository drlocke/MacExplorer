import ExplorerCore
import Foundation
import Testing
@testable import ExplorerSearch

/// Backend selection per root (SRCH-010 … SRCH-017, SRCH-063, SRCH-067 … SRCH-070, SRCH-099,
/// SRCH-101, SEARCH-G005, SEARCH-G007) against fake volume tables.
struct SearchPlannerTests {
    let home = URL(fileURLWithPath: "/Users/alex", isDirectory: true)
    let planner = SearchPlanner()

    var volumes: [SearchVolume] {
        [
            TestSupport.bootVolume(),
            TestSupport.volume("/System/Volumes/Data", name: "Data", status: .enabled, isInternal: true),
            TestSupport.volume("/Volumes/USB", name: "USB", status: .disabled, volumeClass: .localSlow),
            TestSupport.volume("/Volumes/Backup", name: "Backup", status: .enabled, volumeClass: .localRotational),
            TestSupport.volume("/Volumes/Share", name: "Share", status: .disabled, isLocal: false, volumeClass: .network),
            TestSupport.volume("/Volumes/Server", name: "Server", status: .serverSearch, isLocal: false, volumeClass: .network),
        ]
    }

    func plan(
        _ query: String, scope: Location, recursive: Bool = true, options: SearchOptions = SearchOptions(includesSystemFiles: true),
        settings: SearchSettings = SearchSettings(), context: SearchPlanner.Context? = nil
    ) -> SearchPlan {
        var options = options
        options.includesSubfolders = recursive
        let request = SearchRequest(query: query, scope: scope, options: options)
        return planner.plan(request, query: TestSupport.parse(query), settings: settings, context: context ?? SearchPlanner.Context(volumes: volumes, homeDirectory: home))
    }

    let documents = URL(fileURLWithPath: "/Users/alex/Documents", isDirectory: true)

    @Test func indexedFolderUsesSpotlightRecursively() {
        // SRCH-010
        let result = plan("report", scope: .folder(documents))
        #expect(result.backends == [.spotlight])
        #expect(result.subPlans[0].spotlightScopes == [.folder(documents)])
        #expect(result.subPlans[0].isRecursive)
        #expect(result.subPlans[0].matchesContentsForTerms)
        #expect(result.nonIndexedRoots.isEmpty)
    }

    @Test func nonIndexedFolderIsCrawledAndReported() {
        // SRCH-099, SRCH-022
        let usb = URL(fileURLWithPath: "/Volumes/USB/Photos", isDirectory: true)
        let result = plan("report", scope: .folder(usb))
        #expect(result.backends == [.crawler])
        #expect(result.nonIndexedRoots == [usb])
        #expect(result.subPlans[0].matchesContentsForTerms == false)
        #expect(result.subPlans[0].parallelism == 2)
        #expect(result.subPlans[0].volumeRoot?.path == "/Volumes/USB")
    }

    @Test func temporaryFoldersAreCrawledOnAnIndexedVolume() {
        // SRCH-022: Spotlight never indexes the temporary folders, so Spotlight would find nothing.
        for path in ["/private/var/folders/y7/abc/T/Fixture/Documents", "/var/folders/y7/abc/T", "/private/tmp/build", "/tmp"] {
            let folder = URL(fileURLWithPath: path, isDirectory: true)
            let result = plan("report", scope: .folder(folder))
            #expect(result.backends == [.crawler], "\(path)")
            #expect(result.nonIndexedRoots.map { SearchPaths.path(of: $0) } == [SearchPaths.path(of: folder)], "\(path)")
        }
        #expect(SearchPlanner.isIndexed(documents, context: SearchPlanner.Context(volumes: volumes, homeDirectory: home)))
    }

    @Test func fileContentsMakesTheCrawlerSearchContents() {
        // SRCH-066
        let usb = URL(fileURLWithPath: "/Volumes/USB", isDirectory: true)
        let result = plan("report", scope: .folder(usb), options: SearchOptions(includesFileContents: true, includesSystemFiles: true))
        #expect(result.subPlans[0].matchesContentsForTerms)
    }

    @Test func bypassingTheIndexCrawlsEverythingButHomeAndTags() {
        // SRCH-070
        var settings = SearchSettings()
        settings.bypassesIndex = true
        let folder = plan("report", scope: .folder(documents), settings: settings)
        #expect(folder.backends == [.crawler])
        #expect(folder.nonIndexedRoots.isEmpty)
        let requestBypass = plan("report", scope: .folder(documents), options: SearchOptions(includesSystemFiles: true, usesIndex: false))
        #expect(requestBypass.backends == [.crawler])
        #expect(plan("report", scope: .home, settings: settings).backends == [.spotlight])
        #expect(plan("", scope: .tag(TagRef(name: "Red", color: .red)), settings: settings).backends == [.tag])
        let thisMac = plan("report", scope: .thisMac, settings: settings)
        #expect(Set(thisMac.backends) == [.crawler])
    }

    @Test func currentFolderOnlyListsChildrenWithTheCrawlerUnlessContentsAreNeeded() {
        // SRCH-011
        let names = plan("kind:picture", scope: .folder(documents), recursive: false)
        #expect(names.backends == [.crawler])
        #expect(names.subPlans[0].isRecursive == false)
        #expect(names.nonIndexedRoots.isEmpty)
        let contents = plan("content:invoice", scope: .folder(documents), recursive: false)
        #expect(contents.backends == [.spotlight])
        #expect(contents.subPlans[0].isRecursive == false)
        let terms = plan("invoice", scope: .folder(documents), recursive: false)
        #expect(terms.backends == [.spotlight])
    }

    @Test func thisMacUsesSpotlightAndCrawlsNonIndexedLocalVolumes() {
        // SRCH-012
        let result = plan("report", scope: .thisMac)
        #expect(result.subPlans(.spotlight).count == 1)
        #expect(result.subPlans(.spotlight)[0].spotlightScopes == [.localComputer])
        #expect(result.subPlans(.crawler).map(\.roots) == [[URL(fileURLWithPath: "/Volumes/USB", isDirectory: true)]])
        #expect(result.nonIndexedRoots.map(\.path) == ["/Volumes/USB"])
        // Network volumes are never part of This Mac; the data volume never appears separately.
        let roots = result.subPlans.flatMap(\.roots).map(\.path)
        #expect(!roots.contains("/Volumes/Share") && !roots.contains("/Volumes/Server") && !roots.contains("/System/Volumes/Data"))
        #expect(!result.searchesNetwork)
    }

    @Test func thisMacSkipsNonIndexedDrivesWhenTheSettingIsOff() {
        var settings = SearchSettings()
        settings.thisMacIncludesNonIndexedDrives = false
        let result = plan("report", scope: .thisMac, settings: settings)
        #expect(result.backends == [.spotlight])
    }

    @Test func personalFoldersOnlyPlansHomeAndExternalVolumes() {
        // SRCH-101
        var settings = SearchSettings()
        settings.thisMacPersonalFoldersOnly = true
        let result = plan("report", scope: .thisMac, settings: settings)
        let roots = Set(result.subPlans.flatMap(\.roots).map(\.path))
        #expect(roots == ["/Users/alex", "/Volumes/USB", "/Volumes/Backup"])
        #expect(!roots.contains("/Applications") && !roots.contains("/Library"))
        #expect(result.subPlans.first { $0.roots.map(\.path).contains("/Users/alex") }?.backend == .spotlight)
        #expect(result.subPlans.first { $0.roots.map(\.path).contains("/Volumes/USB") }?.backend == .crawler)
    }

    @Test func sharedSearchesEveryNetworkVolumeAndNoLocalOne() {
        // SEARCH-G005, SRCH-016
        let result = plan("report", scope: .network)
        let roots = Set(result.subPlans.flatMap(\.roots).map(\.path))
        #expect(roots == ["/Volumes/Share", "/Volumes/Server"])
        #expect(result.subPlans.first { $0.roots.map(\.path) == ["/Volumes/Server"] }?.backend == .spotlight)
        let share = result.subPlans.first { $0.roots.map(\.path) == ["/Volumes/Share"] }
        #expect(share?.backend == .crawler)
        #expect(share?.parallelism == 2)
        #expect(result.searchesNetwork)
        // The Network page itself filters its own listing (no recursion).
        #expect(plan("report", scope: .network, recursive: false).isEmpty)
    }

    @Test func libraryWithIndexedAndNonIndexedRootsGetsOneSubPlanEach() {
        // SRCH-015, SRCH-099
        let library = LibraryID(rawValue: "work")
        let context = SearchPlanner.Context(volumes: volumes, homeDirectory: home, libraryRoots: [library: [documents, URL(fileURLWithPath: "/Volumes/USB/Work", isDirectory: true)]])
        let result = plan("report", scope: .library(library), context: context)
        #expect(Set(result.backends) == [.spotlight, .crawler])
        #expect(result.subPlans(.spotlight)[0].spotlightScopes == [.folder(documents)])
        #expect(result.subPlans(.crawler)[0].roots.map(\.path) == ["/Volumes/USB/Work"])
    }

    @Test func homeLibraryAndNoindexFoldersAreNotIndexed() {
        let library = plan("x", scope: .folder(home.appending(path: "Library/Mail")))
        #expect(library.backends == [.crawler])
        let noindex = plan("x", scope: .folder(URL(fileURLWithPath: "/Users/alex/Build.noindex/sub")))
        #expect(noindex.backends == [.crawler])
        let known = SearchPlanner.Context(volumes: volumes, homeDirectory: home, knownUnindexedFolders: [documents])
        #expect(plan("x", scope: .folder(documents), context: known).backends == [.crawler])
    }

    @Test func absolutePathRestrictionBecomesTheScope() {
        // SRCH-063
        let result = plan("path:/Users/alex/Documents/sub report", scope: .folder(documents))
        #expect(result.pathRestriction?.path == "/Users/alex/Documents/sub")
        #expect(result.subPlans[0].spotlightScopes == [.folder(URL(fileURLWithPath: "/Users/alex/Documents/sub", isDirectory: true))])
        let outside = plan("path:/Volumes/USB/x", scope: .folder(documents))
        #expect(outside.isEmpty)
        let thisMac = plan("path:/Volumes/USB/x", scope: .thisMac)
        #expect(thisMac.backends == [.crawler])
    }

    @Test func systemFilesAndArchivesFlowIntoSubPlans() {
        // SRCH-067, SRCH-068
        let off = plan("x", scope: .folder(documents), options: SearchOptions(includesSystemFiles: false, includesArchives: true))
        #expect(off.subPlans[0].includesSystemFiles == false)
        #expect(off.subPlans[0].includesArchives)
    }

    @Test func hiddenItemsFollowTheSettingOrTheRequest() {
        var settings = SearchSettings()
        #expect(plan("x", scope: .folder(documents), settings: settings).subPlans[0].includesHiddenItems == false)
        settings.showsHiddenItems = true
        #expect(plan("x", scope: .folder(documents), settings: settings).subPlans[0].includesHiddenItems)
        #expect(plan("x", scope: .folder(documents), options: SearchOptions(includesSystemFiles: true, includesHiddenItems: true)).subPlans[0].includesHiddenItems)
    }

    @Test func archiveLocationsSearchTheArchive() {
        // SRCH-017: searching while inside an archive searches that archive.
        let archive = URL(fileURLWithPath: "/Users/alex/Downloads/a.zip")
        let result = plan("invoice", scope: .archive(archiveURL: archive, innerPath: "docs"))
        #expect(result.backends == [.archive])
        #expect(result.subPlans[0].roots == [archive])
        #expect(result.subPlans[0].archiveInnerPath == "docs")
    }

    @Test func tagViewsQueryThisMacAndOptionallyServers() {
        // SEARCH-G007
        let red = TagRef(name: "Rot", color: .red)
        let result = plan("", scope: .tag(red))
        #expect(result.backends == [.tag])
        #expect(result.subPlans[0].spotlightScopes == [.localComputer])
        #expect(result.subPlans[0].tag == red)
        var settings = SearchSettings()
        settings.tagViewsIncludeServers = true
        #expect(plan("", scope: .tag(red), settings: settings).subPlans[0].spotlightScopes == [.localComputer, .indexedNetwork])
        let scan = SearchPlanner.Context(volumes: volumes, homeDirectory: home, tagScanRoots: [URL(fileURLWithPath: "/Volumes/USB", isDirectory: true)])
        let scanned = plan("", scope: .tag(red), context: scan)
        #expect(scanned.backends == [.tag, .crawler])
        #expect(scanned.subPlans[1].tag == red)
    }

    @Test func homeIsIndexOnly() {
        // SRCH-014
        let result = plan("report", scope: .home)
        #expect(result.backends == [.spotlight])
        #expect(result.subPlans[0].spotlightScopes == [.indexedLocalComputer])
    }

    @Test func trashAndGalleryHaveTheirOwnRoots() {
        // SRCH-018
        let trash = home.appending(path: ".Trash", directoryHint: .isDirectory)
        let context = SearchPlanner.Context(volumes: volumes, homeDirectory: home, trashRoots: [trash], galleryRoots: [home.appending(path: "Pictures")])
        let trashPlan = plan("x", scope: .trash, context: context)
        #expect(trashPlan.backends == [.crawler])
        #expect(trashPlan.subPlans[0].searchesTrash)
        let gallery = plan("x", scope: .gallery, context: context)
        #expect(gallery.implicitFilter != nil)
        #expect(gallery.backends == [.spotlight])
    }

    @Test func defaultTrashAndSpecialRoots() {
        let trash = SearchPlanner.Context.defaultTrashRoots(homeDirectory: home, volumes: volumes, userID: 501)
        #expect(trash.map(\.path) == ["/Users/alex/.Trash", "/Volumes/USB/.Trashes/501", "/Volumes/Backup/.Trashes/501"])
        let special = SearchPlanner.Context.defaultSpecialFolderRoots(homeDirectory: home)
        #expect(special[.applications]?.map(\.path) == ["/Applications", "/Users/alex/Applications", "/System/Applications"])
        let applications = plan("safari", scope: .special(.applications), context: SearchPlanner.Context(volumes: volumes, homeDirectory: home, specialFolderRoots: special))
        #expect(applications.backends == [.spotlight])
    }

    @Test func customRootsReplaceTheScope() {
        // SRCH-013 Custom…
        let context = SearchPlanner.Context(volumes: volumes, homeDirectory: home, customRoots: [documents, URL(fileURLWithPath: "/Volumes/USB/A", isDirectory: true)])
        let result = plan("x", scope: .folder(home), context: context)
        #expect(Set(result.backends) == [.spotlight, .crawler])
    }

    @Test func multiFolderRequestsSearchEachFolderOnly() {
        // SRCH-013: the roots of the request replace its scope; nothing outside them is searched.
        let usb = URL(fileURLWithPath: "/Volumes/USB/A", isDirectory: true)
        let request = SearchScope.roots([documents, usb]).request(query: "x", options: SearchOptions(includesSystemFiles: true))
        let result = planner.plan(request, query: TestSupport.parse("x"), settings: SearchSettings(), context: SearchPlanner.Context(volumes: volumes, homeDirectory: home))
        #expect(Set(result.backends) == [.spotlight, .crawler])
        let crawled = result.subPlans.filter { $0.backend == .crawler }.flatMap(\.roots).map(\.path)
        #expect(crawled == [usb.path])
        let spotlight = result.subPlans.filter { $0.backend == .spotlight }.flatMap(\.spotlightScopes)
        #expect(spotlight == [.folder(documents)])
        // A search nested in a search keeps its roots.
        let nested = planner.plan(SearchRequest(query: "y", scope: .search(request)), query: TestSupport.parse("y"), settings: SearchSettings(),
                                  context: SearchPlanner.Context(volumes: volumes, homeDirectory: home))
        #expect(Set(nested.backends) == [.spotlight, .crawler])
    }

    @Test func finderSmartFoldersPlanOneSpotlightQuery() {
        // SRCH-091: raw Finder queries cannot be crawled; they go to Spotlight in their scopes.
        let context = SearchPlanner.Context(volumes: volumes, homeDirectory: home)
        let usb = URL(fileURLWithPath: "/Volumes/USB/A", isDirectory: true)
        let folders = SearchRequest.finderSmartFolder(rawQuery: "(kMDItemFSName == \"*.pdf\"c)", searchScopes: [documents.path, usb.path],
                                                     homeDirectory: home)
        let plan = planner.plan(folders, query: .all, settings: SearchSettings(), context: context)
        #expect(plan.subPlans.count == 1 && plan.backends == [.spotlight])
        #expect(plan.subPlans.first?.spotlightScopes == [.folder(documents), .folder(usb)])
        let computer = SearchRequest.finderSmartFolder(rawQuery: "(true)", searchScopes: ["kMDQueryScopeComputer"], homeDirectory: home)
        #expect(planner.plan(computer, query: .all, settings: SearchSettings(), context: context).subPlans.first?.spotlightScopes == [.localComputer])
        let homeScope = SearchRequest.finderSmartFolder(rawQuery: "(true)", searchScopes: ["kMDQueryScopeHome"], homeDirectory: home)
        #expect(planner.plan(homeScope, query: .all, settings: SearchSettings(), context: context).subPlans.first?.spotlightScopes == [.folder(home)])
    }

    @Test func nameIndexAnswersCrawledRootsInsideItsLocations() {
        // SRCH-106
        var settings = SearchSettings()
        settings.usesNameIndex = true
        let context = SearchPlanner.Context(volumes: volumes, homeDirectory: home, nameIndexLocations: [URL(fileURLWithPath: "/Volumes/USB", isDirectory: true)])
        #expect(plan("x", scope: .folder(URL(fileURLWithPath: "/Volumes/USB/Photos")), settings: settings, context: context).backends == [.nameIndex])
        settings.usesNameIndex = false
        #expect(plan("x", scope: .folder(URL(fileURLWithPath: "/Volumes/USB/Photos")), settings: settings, context: context).backends == [.crawler])
    }

    @Test func parallelismPerVolumeClass() {
        // SRCH-033: SSD 8, rotational 2, network 2.
        #expect(SearchPlanner.parallelism(for: .localFast) == 8)
        #expect(SearchPlanner.parallelism(for: .localRotational) == 2)
        #expect(SearchPlanner.parallelism(for: .network) == 2)
    }

    @Test func virtualLocationsWithoutSearchablesPlanNothing() {
        #expect(plan("x", scope: .libraries).isEmpty)
        #expect(plan("x", scope: .allTags).isEmpty)
        #expect(plan("x", scope: .networkHost(NetworkHost(name: "NAS"))).isEmpty)
    }

    @Test func volumeLookupPicksTheLongestMountPoint() {
        let context = SearchPlanner.Context(volumes: volumes, homeDirectory: home)
        #expect(context.volume(containing: URL(fileURLWithPath: "/Volumes/USB/a/b"))?.mountPath == "/Volumes/USB")
        #expect(context.volume(containing: URL(fileURLWithPath: "/Users/alex"))?.mountPath == "/")
        #expect(context.volume(containing: URL(fileURLWithPath: "/System/Volumes/Data/Users/alex"))?.mountPath == "/")
    }

    @Test func volumeClassification() {
        let usb = TestSupport.volume("/Volumes/USB", name: "USB", status: .disabled)
        #expect(usb.isExternal && !usb.isNetwork)
        let share = TestSupport.volume("/Volumes/Share", name: "Share", status: .disabled, isLocal: false, volumeClass: .network)
        #expect(share.isNetwork && !share.isExternal)
        #expect(TestSupport.bootVolume().isBootVolume)
        #expect(TestSupport.volume("/System/Volumes/Data", name: "Data", status: .enabled).isSystemVolumeGroupMember)
        #expect(IndexStatus.serverSearch.answersQueries && IndexStatus.enabled.answersQueries)
        #expect(!IndexStatus.disabled.answersQueries && !IndexStatus.unknown.answersQueries)
    }
}
