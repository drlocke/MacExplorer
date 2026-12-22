import ExplorerCore
import ExplorerModelTestSupport
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// MAC-G020, SEARCH-G011, SEARCH-G014: tag views and All Tags.
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency)
@MainActor
struct TagLocationProviderTests {
    @Test func tagViewsQueryTheRegistrySpellingAndAcceptDrops() async throws {
        let fixture = try await ModelFixture.make()
        _ = fixture.app.stores.tags.add("Rot", color: .red)
        let tab = try await fixture.open(.tag(TagRef(name: "rot")), untilFinal: false)
        let request = try #require(fixture.fakes.search.startedRequests.last)
        #expect(request.scope == .tag(TagRef(name: "Rot")))
        guard case .tag(let queried) = request.scope else { return }
        #expect(queried.name == "Rot" && queried.color == .red)
        #expect(tab.capabilities.dropBehavior == .addTag(TagRef(name: "Rot")))
        #expect(tab.capabilities.viewTemplate == .tagResults && !tab.capabilities.canPaste)
        let crumbs = BreadcrumbModel(location: tab.location, context: fixture.app.breadcrumbContext).segments
        #expect(crumbs.last?.kind == .tag)
    }

    /// Spotlight reports tag names without colours: the hits get those of the tag registry.
    @Test(arguments: [Location.tag(TagRef(name: "Work")), .search(SearchRequest(query: "a", scope: .thisMac))])
    func hitsTakeTheColoursOfTheTagRegistry(location: Location) async throws {
        let fixture = try await ModelFixture.make()
        _ = fixture.app.stores.tags.add("Work", color: .blue)
        let tab = try await fixture.open(location, untilFinal: false)
        let tags = [FinderTag(name: "work"), FinderTag(name: "Unknown"), FinderTag(name: "Red", color: .red)]
        let item = FileItem(url: URL(filePath: fixture.home + "/a.txt"), kind: .file, tags: tags)
        fixture.fakes.search.send(.added([SearchHit(item: item, sources: [.spotlight])]))
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: 1)))
        try await fixture.waitForItems(of: tab) { $0.first?.tags.map(\.color) == [.blue, .none, .red] }
    }

    @Test func tagViewsStayLiveWithLiveResultsOff() async throws {
        let fixture = try await ModelFixture.make(settings: [AppSettings.Keys.searchLiveResults.name: .bool(false)])
        let tab = try await fixture.open(.tag(TagRef(name: "Work")), untilFinal: false)
        let first = FileItem(url: URL(filePath: fixture.home + "/a.txt"), kind: .file, tags: [FinderTag(name: "Work")])
        fixture.fakes.search.send(.added([SearchHit(item: first, sources: [.spotlight])]))
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: 1)))
        try await fixture.waitForItems(of: tab) { $0.count == 1 }
        let second = FileItem(url: URL(filePath: fixture.home + "/b.txt"), kind: .file, tags: [FinderTag(name: "Work")])
        fixture.fakes.search.send(.added([SearchHit(item: second, sources: [.spotlight])]))
        try await fixture.waitForItems(of: tab, "tagging in Finder adds the item") { $0.count == 2 }
        fixture.fakes.search.send(.removed([first.id]))
        try await fixture.waitForItems(of: tab, "untagging removes it") { $0.map(\.name) == ["b.txt"] }
    }

    @Test func tagViewsReportDrivesSpotlightDoesNotIndexAndScanThem() async throws {
        // SEARCH-G015: the banner lists local volumes without an index; Scan These Drives crawls them.
        let fixture = try await ModelFixture.make()
        let boot = FakeVolumeEvents.volume(name: "Macintosh HD", mountPoint: "/", kind: .startup)
        let usb = FakeVolumeEvents.volume(name: "USB", mountPoint: "/Volumes/USB")
        let backup = FakeVolumeEvents.volume(name: "Backup", mountPoint: "/Volumes/Backup")
        let share = FakeVolumeEvents.volume(name: "Share", mountPoint: "/Volumes/Share", kind: .network, remountURL: URL(string: "smb://nas/Share"),
                                            volumeClass: .network)
        fixture.fakes.volumes.send(.volumesChanged(VolumeList(volumes: [boot, usb, backup, share])))
        try await eventuallyOnMain("the volumes arrive") { fixture.app.volumes.volumes.count == 4 }
        fixture.fakes.indexState.setIndexed(false, volumeAt: "/Volumes/USB")
        fixture.fakes.indexState.setIndexed(false, volumeAt: "/Volumes/Share")
        let tab = try await fixture.open(.tag(TagRef(name: "Work")), untilFinal: false)
        let coverage = try #require(await tab.tagViewCoverage())
        #expect(coverage.unindexedVolumes.map(\.name) == ["USB"], "network shares are never listed")
        #expect(coverage.isStartupVolumeIndexed && coverage.startupNotIndexedMessage == nil)
        #expect(coverage.offersDriveScan)
        #expect(LocalizationOverride.withLanguage("en") { coverage.bannerText }
            == "Tagged items on drives Spotlight doesn’t index aren’t shown: USB.")
        #expect(LocalizationOverride.withLanguage("de") { TagViewCoverage.scanDrivesTitle } == "Diese Laufwerke durchsuchen (langsamer)")
        #expect(fixture.fakes.search.startedLocations.last?.tagScanRoots == [])
        let runs = fixture.fakes.search.startedRequests.count
        await tab.scanUnindexedDrivesForTag()
        try await eventuallyOnMain("the view runs again") { fixture.fakes.search.startedRequests.count > runs }
        #expect(fixture.fakes.search.startedLocations.last?.tagScanRoots.map(\.modelPath) == ["/Volumes/USB"])
        let scanned = try #require(await tab.tagViewCoverage())
        #expect(!scanned.offersDriveScan && scanned.bannerText == nil)
    }

    @Test func anUnindexedStartupVolumeOffersToScanTheHomeFolder() async throws {
        let fixture = try await ModelFixture.make()
        let boot = FakeVolumeEvents.volume(name: "Macintosh HD", mountPoint: "/", kind: .startup)
        fixture.fakes.volumes.send(.volumesChanged(VolumeList(volumes: [boot])))
        try await eventuallyOnMain("the volumes arrive") { !fixture.app.volumes.volumes.isEmpty }
        fixture.fakes.indexState.setIndexed(false, volumeAt: "/")
        let tab = try await fixture.open(.tag(TagRef(name: "Work")), untilFinal: false)
        let coverage = try #require(await tab.tagViewCoverage())
        #expect(!coverage.isStartupVolumeIndexed)
        #expect(LocalizationOverride.withLanguage("de") { coverage.startupNotIndexedMessage }
            == "Tags können nicht angezeigt werden, da die Spotlight-Indizierung für „Macintosh HD“ deaktiviert ist.")
        let runs = fixture.fakes.search.startedRequests.count
        tab.scanHomeFolderForTag()
        try await eventuallyOnMain("the view runs again") { fixture.fakes.search.startedRequests.count > runs }
        #expect(fixture.fakes.search.startedLocations.last?.tagScanRoots.map(\.modelPath) == [fixture.home])
        let allTags = try await fixture.open(.allTags)
        #expect(await allTags.tagViewCoverage() == nil, "only tag views have a coverage")
    }

    @Test func allTagsListsEveryTagWithItsCount() async throws {
        let fixture = try await ModelFixture.make()
        _ = fixture.app.stores.tags.add("Rot", color: .red)
        _ = fixture.app.stores.tags.add("Projekt X")
        fixture.fakes.tagUsage.set([TagRegistryStore.TagUsage(name: "rot", itemCount: 7)])
        let tab = try await fixture.open(.allTags)
        let rot = try #require(fixture.items(of: tab).first { $0.name == "Rot" })
        #expect(rot.extra[.itemCount] == .integer(7))
        #expect(rot.tags == [FinderTag(name: "Rot", color: .red)])
        #expect(VirtualItems.navigationLocation(of: rot) == .tag(TagRef(name: "Rot")))
        #expect(VirtualItems.symbolName(of: rot) == "circle.fill")
        let project = try #require(fixture.items(of: tab).first { $0.name == "Projekt X" })
        #expect(project.extra[.itemCount] == nil && VirtualItems.symbolName(of: project) == "circle")
        // MAC-G020: the All Tags template (Name, Colour, Items; by name), no Folder column.
        #expect(tab.capabilities.viewTemplate == .allTags)
        try await eventuallyOnMain("the view resolves") { tab.resolvedView.resolution != nil }
        #expect(tab.viewSettings.layout == .details)
        #expect(tab.viewSettings.columns.map(\.key) == [.name, .tagColor, .itemCount])
        #expect(tab.viewSettings.sort.first?.key == .name)
        #expect(rot.propertyValue(for: .tagColor) == .string(PropertyEnumeration.tagColorID(.red)), "the Colour cell shows the tag's colour")
        #expect(project.propertyValue(for: .tagColor) == .string(PropertyEnumeration.tagColorID(.none)))
        _ = fixture.app.stores.tags.add("Neu", color: .blue)
        try await fixture.advance(until: "a new tag appears") { fixture.items(of: tab).contains { $0.name == "Neu" } }
    }

    @Test func renamedTagsRetargetOpenViewsAndHistory() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        _ = await tab.navigate(to: .tag(TagRef(name: "Old")))
        _ = await tab.navigate(to: fixture.location("Downloads"))
        try await fixture.waitUntilLoaded(tab)
        _ = await tab.goBack()
        #expect(tab.location == .tag(TagRef(name: "Old")))
        fixture.app.tagRenamed(from: TagRef(name: "Old"), to: TagRef(name: "New"))
        try await eventuallyOnMain("the view follows") { tab.location == .tag(TagRef(name: "New")) }
        try await eventuallyOnMain("the query restarts") { fixture.fakes.search.startedRequests.last?.scope == .tag(TagRef(name: "New")) }
        #expect(tab.history.back.count == 1 && tab.history.forward.count == 1)
    }

    @Test func tagsNoLongerUsedAreDetected() async throws {
        let fixture = try await ModelFixture.make()
        let provider = try #require(fixture.app.virtualProviders.tag)
        fixture.fakes.tagUsage.set([TagRegistryStore.TagUsage(name: "Rot", itemCount: 2)])
        #expect(await provider.isTagInUse(TagRef(name: "rot")))
        #expect(await provider.isTagInUse(TagRef(name: "Gone")) == false)
        _ = fixture.app.stores.tags.add("Gone")
        _ = fixture.app.stores.tags.addToFavorites("Gone")
        #expect(await provider.isTagInUse(TagRef(name: "Gone")), "favourite tags count as used")
        #expect(LocalizationOverride.withLanguage("de") { TagLocationProvider.noLongerUsedMessage(tagName: "Rot") }
            == "Das Tag „Rot“ wird auf diesem Mac nicht mehr verwendet.")
        #expect(LocalizationOverride.withLanguage("en") { TagLocationProvider.showAllTagsTitle } == "Show All Tags")
    }
}

/// DEV-028, PANE-014: cameras and phones.
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency)
@MainActor
struct DeviceLocationProviderTests {
    static let device = CaptureDevice(id: DeviceID(rawValue: "CAM-1"), name: "EOS R6", kind: .camera)

    private func makeFixture() async throws -> ModelFixture {
        try await ModelFixture.make { fakes, _ in
            fakes.deviceBrowser.setDevices([Self.device])
            fakes.deviceBrowser.setContents([CaptureItem(path: "DCIM", name: "DCIM", isFolder: true)], of: Self.device.id)
            fakes.deviceBrowser.setContents([
                CaptureItem(path: "DCIM/100CANON", name: "100CANON", isFolder: true),
                CaptureItem(path: "DCIM/IMG_0001.JPG", name: "IMG_0001.JPG", isFolder: false, size: 4_000_000, contentType: "public.jpeg",
                            pixelWidth: 6_000, pixelHeight: 4_000),
            ], of: Self.device.id, innerPath: "DCIM")
        }
    }

    @Test func devicesAreBrowsableReadOnlyFolderTrees() async throws {
        let fixture = try await makeFixture()
        fixture.app.devices.activate()
        try await eventuallyOnMain("device list") { fixture.app.devices.device(Self.device.id) != nil }
        let tab = try await fixture.open(.device(Self.device.id, innerPath: ""))
        let folder = try #require(fixture.items(of: tab).first)
        #expect(folder.name == "DCIM" && folder.kind == .folder)
        #expect(fixture.app.openIntents.intent(for: folder, gesture: .primary) == .navigate(.device(Self.device.id, innerPath: "DCIM"), selecting: []))
        _ = await tab.navigate(to: .device(Self.device.id, innerPath: "DCIM"))
        try await fixture.waitForItems(of: tab) { $0.count == 2 }
        let photo = try #require(fixture.items(of: tab).first { $0.name == "IMG_0001.JPG" })
        #expect(photo.extra[.dimensions] == .dimensions(width: 6_000, height: 4_000))
        #expect(photo.flags.contains(.readOnly))
        let capabilities = tab.capabilities
        #expect(!capabilities.canCreateItems && !capabilities.canPaste && !capabilities.canRenameItems && capabilities.canDeleteItems)
        #expect(capabilities.viewTemplate == .device && capabilities.dropBehavior == .refuse)
        let crumbs = BreadcrumbModel(location: tab.location, context: fixture.app.breadcrumbContext).segments.map(\.title)
        #expect(crumbs.suffix(2) == ["EOS R6", "DCIM"])
    }

    @Test func openingADeviceFileDownloadsAndOpensTheCopy() async throws {
        let fixture = try await makeFixture()
        fixture.app.devices.activate()
        let tab = try await fixture.open(.device(Self.device.id, innerPath: "DCIM"))
        let photo = try #require(fixture.items(of: tab).first { $0.name == "IMG_0001.JPG" })
        await fixture.app.openIntents.open([photo], in: tab)
        #expect(fixture.fakes.deviceBrowser.requestedDownloads.map(\.path) == ["DCIM/IMG_0001.JPG"])
        #expect(fixture.fakes.applications.opened.map(\.lastPathComponent) == ["IMG_0001.JPG"])
    }

    @Test func disconnectingADeviceMovesItsTabsToThisMac() async throws {
        let fixture = try await makeFixture()
        fixture.app.devices.activate()
        try await eventuallyOnMain("device list") { fixture.app.devices.device(Self.device.id) != nil }
        let tab = try await fixture.open(.device(Self.device.id, innerPath: "DCIM"))
        fixture.fakes.deviceBrowser.setDevices([])
        try await eventuallyOnMain("the tab moves") { tab.location == .thisMac }
    }
}

/// SRCH-090: saved searches.
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency)
@MainActor
struct SavedSearchProviderTests {
    @Test func openingASavedSearchRerunsItsSearch() async throws {
        let fixture = try await ModelFixture.make()
        let request = SearchRequest(query: "kind:pdf invoice", scope: .folderLocation(URL(filePath: fixture.home + "/Documents")))
        let saved = SavedSearch(request: request, rawQuery: "(kMDItemContentTypeTree == \"com.adobe.pdf\")")
        let url = fixture.temp.url("Invoices.savedSearch")
        try await fixture.app.stores.savedSearches.write(saved, to: url)
        #expect(SavedSearchProvider.isSavedSearch(url))
        let opening = try await fixture.app.savedSearches.opening(ofSavedSearchAt: url)
        #expect(opening.location == .search(request))
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        await fixture.app.openIntents.open([FileItem(url: url, kind: .file)], in: tab)
        try await eventuallyOnMain("the search runs") { tab.location == .search(request) }
        #expect(fixture.fakes.search.startedRequests.last == request)
    }

    @Test func finderSmartFoldersRunTheirRawQueryAndShowItReadOnly() async throws {
        // SRCH-090, SRCH-091: a Finder smart folder runs its RawQuery verbatim in its scopes.
        let fixture = try await ModelFixture.make()
        let raw = #"(kMDItemContentTypeTree == "public.image") && (kMDItemFSSize > 1000000)"#
        let plist: [String: Any] = [
            "CompatibleVersion": 1, "RawQuery": raw,
            "RawQueryDict": ["RawQuery": raw, "SearchScopes": ["kMDQueryScopeHome"], "FinderFilesOnly": true],
        ]
        let url = fixture.temp.url("Big Pictures.savedSearch")
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: url)
        let opening = try await fixture.app.savedSearches.opening(ofSavedSearchAt: url)
        guard case .search(let request) = opening.location else {
            Issue.record("expected a search, got \(opening.location)")
            return
        }
        #expect(request.rawSpotlightQuery == raw)
        #expect(request.query == raw)
        #expect(request.scope.folderURL?.modelPath == fixture.home, "kMDQueryScopeHome is the home folder")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        #expect(tab.search.isQueryEditable)
        await fixture.app.openIntents.open([FileItem(url: url, kind: .file)], in: tab)
        try await eventuallyOnMain("the smart folder opens") { tab.location == .search(request) }
        #expect(fixture.fakes.search.startedRequests.last?.rawSpotlightQuery == raw)
        #expect(tab.search.rawSpotlightQuery == raw)
        #expect(!tab.search.isQueryEditable, "the raw query is shown read-only")
        #expect(tab.search.queryText == raw)
    }

    @Test func aFinderSmartFolderWithoutAQueryCannotBeOpened() async throws {
        let fixture = try await ModelFixture.make()
        let url = fixture.temp.url("Empty.savedSearch")
        try PropertyListSerialization.data(fromPropertyList: ["RawQuery": "   ", "CompatibleVersion": 1] as [String: Any], format: .xml, options: 0).write(to: url)
        await #expect(throws: ExplorerError.self) { _ = try await fixture.app.savedSearches.opening(ofSavedSearchAt: url) }
    }

    @Test func savedTagViewsReopenAsTagViews() async throws {
        let fixture = try await ModelFixture.make()
        let url = fixture.temp.url("Rot.savedSearch")
        try await fixture.app.stores.savedSearches.write(SavedSearch.tagView(TagRef(name: "Rot", color: .red)), to: url)
        let opening = try await fixture.app.savedSearches.opening(ofSavedSearchAt: url)
        #expect(opening.location == .tag(TagRef(name: "Rot")))
    }
}
