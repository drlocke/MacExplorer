import Foundation
import Testing
@testable import ExplorerCore

/// Parent rules (NAV-002, NAV-173) and location identity (NAV-001, NAV-008) against a fake
/// volume snapshot.
struct LocationHierarchyTests {
    static let snapshot = Location.VolumeSnapshot(
        volumes: [
            .init(rootPath: "/", name: "Macintosh HD", uuid: "BOOT"),
            .init(rootPath: "/Volumes/USB", name: "USB", uuid: "USB-UUID", bsdName: "disk4s1"),
            .init(rootPath: "/Volumes/share", name: "share", remountURL: URL(string: "smb://server/share"), uuid: "SMB"),
        ],
        cloudRoots: [.init(path: "/Users/alex/Library/Mobile Documents/com~apple~CloudDocs", name: "iCloud Drive")],
        homeDirectory: "/Users/alex"
    )

    static func folder(_ path: String) -> Location { .folder(URL(filePath: path, directoryHint: .isDirectory)) }

    static let parentCases: [(Location, Location?)] = [
        (folder("/Users/alex/Documents"), folder("/Users/alex")),
        (folder("/Users/alex"), folder("/Users")),
        (folder("/Users"), folder("/")),
        (folder("/"), .thisMac),
        (folder("/Volumes/USB/x"), folder("/Volumes/USB")),
        (folder("/Volumes/USB"), .thisMac),
        (folder("/Volumes"), folder("/")),
        (folder("/Volumes/share/docs"), folder("/Volumes/share")),
        (folder("/Volumes/share"), .networkHost(NetworkHost(name: "server", hostName: "server", serviceTypes: ["_smb._tcp"]))),
        (folder("/Users/alex/Library/Mobile Documents/com~apple~CloudDocs/Projects"), folder("/Users/alex/Library/Mobile Documents/com~apple~CloudDocs")),
        (folder("/Users/alex/Library/Mobile Documents/com~apple~CloudDocs"), .thisMac),
        (.networkHost(NetworkHost(name: "NAS")), .network),
        (.library(.documents), .libraries),
        (.archive(archiveURL: URL(filePath: "/Users/alex/x/a.zip"), innerPath: "docs/sub"), .archive(archiveURL: URL(filePath: "/Users/alex/x/a.zip"), innerPath: "docs")),
        (.archive(archiveURL: URL(filePath: "/Users/alex/x/a.zip"), innerPath: "docs"), .archive(archiveURL: URL(filePath: "/Users/alex/x/a.zip"), innerPath: "")),
        (.archive(archiveURL: URL(filePath: "/Users/alex/x/a.zip"), innerPath: ""), folder("/Users/alex/x")),
        (.search(SearchRequest(query: "q", scope: folder("/Users/alex"))), folder("/Users/alex")),
        (.tag(TagRef(name: "Red", color: .red)), .allTags),
        (.device(DeviceID(rawValue: "cam"), innerPath: "DCIM/100APPLE"), .device(DeviceID(rawValue: "cam"), innerPath: "DCIM")),
        (.device(DeviceID(rawValue: "cam"), innerPath: "DCIM"), .device(DeviceID(rawValue: "cam"), innerPath: "")),
        (.device(DeviceID(rawValue: "cam"), innerPath: ""), .thisMac),
        (.special(.applications), folder("/")),
        (.special(.utilities), .special(.applications)),
        (.home, nil), (.gallery, nil), (.thisMac, nil), (.network, nil), (.trash, nil), (.libraries, nil), (.allTags, nil),
    ]

    @Test(arguments: parentCases)
    func parent(of location: Location, expected: Location?) {
        #expect(location.parent(in: Self.snapshot) == expected)
        #expect(location.hasParent(in: Self.snapshot) == (expected != nil))
    }

    @Test func serversUnderNetworkOffMakesShareRootsChildrenOfThisMac() {
        #expect(Self.folder("/Volumes/share").parent(in: Self.snapshot, serversUnderNetwork: false) == .thisMac)
    }

    @Test func parentChainOfTheHomeDocumentsFolder() {
        let chain = Self.folder("/Users/alex/Documents").ancestors(in: Self.snapshot)
        #expect(chain == [Self.folder("/Users/alex"), Self.folder("/Users"), Self.folder("/"), .thisMac])
        #expect(!chain.contains(Self.folder("/Volumes")))
        #expect(Self.folder("/Volumes/USB/x").ancestors(in: Self.snapshot) == [Self.folder("/Volumes/USB"), .thisMac])
        #expect(Location.special(.utilities).ancestors(in: Self.snapshot) == [.special(.applications), Self.folder("/"), .thisMac])
        #expect(Self.folder("/Volumes/share/a").ancestors(in: Self.snapshot).suffix(2) == [.networkHost(NetworkHost(name: "server", hostName: "server", serviceTypes: ["_smb._tcp"])), .network])
    }

    @Test func pathNormalization() {
        #expect(Location.normalizedPath("/a/b/") == "/a/b")
        #expect(Location.normalizedPath("/a/./b/../c") == "/a/c")
        #expect(Location.normalizedPath("//a///b") == "/a/b")
        #expect(Location.normalizedPath("") == "/")
        #expect(Location.normalizedPath("/..") == "/")
        #expect(Location.path("/a/b", isInside: "/a"))
        #expect(!Location.path("/ab", isInside: "/a"))
        #expect(Location.path("/x", isInside: "/"))
        #expect(Location.normalizedInnerPath("/a//b/") == "a/b")
    }

    @Test func tmpAndPrivateTmpAreTheSameLocation() {
        // NAV-001, NAV-008: history, tab reuse and selection treat them as equal.
        #expect(Self.folder("/tmp/x").isSameLocation(as: Self.folder("/private/tmp/x")))
        #expect(Self.folder("/var/log").isSameLocation(as: Self.folder("/private/var/log")))
        #expect(Self.folder("/System/Volumes/Data/Users/alex").isSameLocation(as: Self.folder("/Users/alex")))
        #expect(!Self.folder("/System/Volumes/Data/private").isSameLocation(as: Self.folder("/other")))
        #expect(!Self.folder("/tmp/x").isSameLocation(as: Self.folder("/tmp/y")))
        #expect(Self.folder("/a/b/").isSameLocation(as: Self.folder("/a/b")))
    }

    @Test func tagViewsCompareCaseAndNormalizationInsensitively() {
        #expect(Location.tag(TagRef(name: "Work")).isSameLocation(as: .tag(TagRef(name: "work", color: .red))))
        #expect(Location.tag(TagRef(name: "Gr\u{00FC}n")).isSameLocation(as: .tag(TagRef(name: "Gru\u{0308}n"))))
        #expect(!Location.tag(TagRef(name: "Work")).isSameLocation(as: .tag(TagRef(name: "Home"))))
    }

    @Test func distinctVirtualLocations() {
        let all: [Location] = [.home, .thisMac, .network, .trash, .libraries, .gallery, .allTags, .special(.applications), .special(.utilities),
                               .library(.documents), .library(.music), .device(DeviceID(rawValue: "a"), innerPath: ""),
                               .search(SearchRequest(query: "a", scope: .home)), .search(SearchRequest(query: "b", scope: .home))]
        #expect(Set(all.map(\.identityKey)).count == all.count)
    }

    @Test func networkHostsFromRemountURLs() {
        #expect(Location.networkHost(forRemountURL: URL(string: "afp://mac.local/Data")!)?.serviceTypes == ["_afpovertcp._tcp"])
        #expect(Location.networkHost(forRemountURL: URL(string: "https://dav.example.com/files")!)?.name == "dav.example.com")
        #expect(Location.networkHost(forRemountURL: URL(string: "file:///x")!) == nil)
    }

    @Test func snapshotLookups() {
        #expect(Self.snapshot.startupVolume?.name == "Macintosh HD")
        #expect(Self.snapshot.volume(containing: "/Volumes/USB/a/b")?.name == "USB")
        #expect(Self.snapshot.volume(containing: "/Users/alex")?.name == "Macintosh HD")
        #expect(Self.snapshot.volume(rootedAt: "/Volumes/USB/")?.uuid == "USB-UUID")
        #expect(Self.snapshot.volumes[1].mountPointName == "USB")
        #expect(Self.snapshot.cloudRoot(containing: "/Users/alex/Library/Mobile Documents/com~apple~CloudDocs/a")?.name == "iCloud Drive")
        #expect(Self.snapshot.volumes[2].isNetworkVolume)
    }

    @Test func virtualNamesInEnglishAndGerman() {
        let locations: [Location] = [.home, .gallery, .thisMac, .network, .trash, .libraries, .allTags, .special(.applications), .special(.utilities)]
        LocalizationOverride.withLanguage("en") {
            #expect(locations.map(\.virtualDisplayName) == ["Home", "Gallery", "This Mac", "Network", "Trash", "Libraries", "Tags", "Applications", "Utilities"])
            #expect(Location.library(.cameraRoll).virtualDisplayName == "Camera Roll")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(locations.map(\.virtualDisplayName) == ["Start", "Katalog", "Dieser Mac", "Netzwerk", "Papierkorb", "Bibliotheken", "Tags", "Programme", "Dienstprogramme"])
            #expect(Location.library(.documents).virtualDisplayName == "Dokumente")
            #expect(Location.library(.savedPictures).virtualDisplayName == "Gespeicherte Bilder")
        }
        #expect(Location.library(LibraryID(rawValue: "user-1")).virtualDisplayName == nil)
        #expect(Self.folder("/x").virtualDisplayName == nil)
    }

    @Test func symbols() {
        #expect(Location.home.symbolName == "house")
        #expect(Location.gallery.symbolName == "photo.on.rectangle")
        #expect(Location.thisMac.symbolName == "desktopcomputer")
        #expect(Location.trash.symbolName == "trash")
        #expect(Location.allTags.symbolName == "tag")
        #expect(Self.folder("/x").symbolName == nil)
    }

    @Test func displayCodec() {
        #expect(BreadcrumbModel.displayName(fromPOSIXName: "AC:DC") == "AC/DC")
    }
}
