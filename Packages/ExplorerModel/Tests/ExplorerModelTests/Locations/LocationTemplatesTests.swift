import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// Appendix C §C.2.2: every virtual location resolves its default view; breadcrumbs work for
/// every location kind.
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency)
@MainActor
struct LocationTemplatesTests {
    private func columns(_ location: Location, _ fixture: ModelFixture) async -> ([PropertyKey], PropertyKey?) {
        let capabilities = fixture.app.locationProviders.capabilities(for: location)
        let resolved = await fixture.app.viewSettingsService.resolve(location, capabilities: capabilities, children: nil, volumeClass: nil)
        return (resolved.settings.columns.map(\.key), resolved.settings.groupBy)
    }

    @Test func virtualLocationsUseTheirAppendixCColumns() async throws {
        let fixture = try await ModelFixture.make()
        let archive = Location.archive(archiveURL: URL(filePath: fixture.home + "/a.zip"), innerPath: "")
        let expectations: [(Location, [PropertyKey])] = [
            (.trash, [.name, .originalLocation, .dateDeleted, .size, .type, .dateModified]),
            (.thisMac, [.name, .type, .totalSize, .freeSpace]),
            (.network, [.name, .networkCategory, .workgroup, .networkLocation]),
            (.networkHost(NetworkHost(name: "NAS")), [.name, .type, .comments]),
            (archive, [.name, .type, .compressedSize, .passwordProtected, .size, .compressionRatio, .dateModified]),
            (.libraries, [.name, .type]),
            (.tag(TagRef(name: "Red")), [.name, .dateModified, .type, .size, .folder, .tags]),
        ]
        for (location, expected) in expectations {
            let (keys, _) = await columns(location, fixture)
            #expect(keys == expected, "\(location)")
        }
        let (libraryColumns, libraryGroup) = await columns(.library(.documents), fixture)
        #expect(libraryColumns == [.name, .dateModified, .type, .size])
        #expect(libraryGroup == .libraryLocation)
        let (thisMacColumns, thisMacGroup) = await columns(.thisMac, fixture)
        #expect(thisMacColumns.first == .name && thisMacGroup == .thisMacGroup)
    }

    @Test func everyLocationKindHasAProviderAndCapabilities() async throws {
        let fixture = try await ModelFixture.make()
        let locations: [Location] = [
            .folderLocation(URL(filePath: fixture.home)), .home, .thisMac, .network, .networkHost(NetworkHost(name: "NAS")), .trash, .libraries,
            .library(.documents), .gallery, .search(SearchRequest(query: "x", scope: .thisMac)),
            .archive(archiveURL: URL(filePath: fixture.home + "/a.zip"), innerPath: "sub"), .tag(TagRef(name: "Red")), .allTags,
            .device(DeviceID(rawValue: "CAM"), innerPath: ""), .special(.applications), .special(.utilities),
            .comparison(ComparisonRequest(left: URL(filePath: fixture.home + "/A"), right: URL(filePath: fixture.home + "/B"))),
            .storage(StorageView(root: URL(filePath: fixture.home))), .servers(group: nil),
        ]
        for location in locations {
            let provider = try #require(fixture.app.locationProviders.provider(for: location), "\(location)")
            #expect(provider.handles(location))
            #expect(fixture.app.locationProviders.capabilities(for: location) != .none, "\(location)")
        }
        #expect(Set(fixture.app.locationProviders.providers.map(\.identifier)) == [
            "folder", "search", "home", "thisMac", "network", "networkHost", "trash", "library", "gallery", "archive", "tag", "special", "device", "storage", "comparison", "servers",
        ])
    }

    @Test func breadcrumbsWorkForEveryLocation() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fakes.deviceBrowser.setDevices([.init(id: DeviceID(rawValue: "CAM"), name: "EOS R6", kind: .camera)])
        fixture.app.devices.activate()
        try await eventuallyOnMain("devices") { !fixture.app.devices.devices.isEmpty }
        let custom = fixture.app.stores.libraries.createLibrary(named: "Projekte")
        let locations: [Location] = [
            .home, .thisMac, .network, .networkHost(NetworkHost(name: "NAS", hostName: "nas.local")), .trash, .libraries, .library(custom.id),
            .gallery, .archive(archiveURL: URL(filePath: fixture.home + "/Downloads/a.zip"), innerPath: "sub"), .tag(TagRef(name: "Rot", color: .red)),
            .allTags, .device(DeviceID(rawValue: "CAM"), innerPath: "DCIM"), .special(.applications),
            .search(SearchRequest(query: "invoice", scope: .trash)),
            .comparison(ComparisonRequest(left: URL(filePath: fixture.home + "/A"), right: URL(filePath: fixture.home + "/B"), innerPath: "Texts/Offer.md")),
            .storage(StorageView(root: URL(filePath: fixture.home))),
        ]
        for location in locations {
            let model = BreadcrumbModel(location: location, context: fixture.app.breadcrumbContext)
            #expect(!model.segments.isEmpty && !model.title.isEmpty, "\(location)")
            #expect(!fixture.app.editText(for: location).isEmpty, "\(location)")
        }
        #expect(BreadcrumbModel(location: .library(custom.id), context: fixture.app.breadcrumbContext).title == "Projekte")
        #expect(BreadcrumbModel(location: .device(DeviceID(rawValue: "CAM"), innerPath: ""), context: fixture.app.breadcrumbContext).title == "EOS R6")
    }

    @Test func searchesGetTheRootsOfTheVirtualLocations() async throws {
        let fixture = try await ModelFixture.make { fakes, root in
            fakes.specialFolderRoots = [.applications: [URL(filePath: root + "/Apps")], .utilities: [URL(filePath: root + "/Utils")]]
        }
        let locations = fixture.app.searchLocations()
        #expect(locations.galleryRoots.map(\.modelPath) == [fixture.home + "/Pictures", fixture.home + "/Desktop", fixture.home + "/Downloads"])
        #expect(locations.specialFolderRoots?[.applications]?.map(\.modelPath) == [fixture.root + "/Apps"])
        #expect(locations.trashRoots == [] || locations.trashRoots == nil)
    }
}
