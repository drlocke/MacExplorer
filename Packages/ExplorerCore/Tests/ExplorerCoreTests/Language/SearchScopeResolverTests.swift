import Foundation
import Testing
@testable import ExplorerCore

/// SEARCH-G001 (setting) × SEARCH-G003 (location rules) with placeholders and segments.
@Suite("Search scope resolver")
struct SearchScopeResolverTests {
    typealias R = SearchScopeResolver

    static let documents = URL(fileURLWithPath: "/Users/test/Documents", isDirectory: true)
    static let share = URL(fileURLWithPath: "/Volumes/share/Projects", isDirectory: true)
    static let archive = URL(fileURLWithPath: "/Users/test/archive.zip")
    static let red = TagRef(name: "Red", color: .red)

    struct Row: CustomStringConvertible, Sendable {
        var name: String
        var location: Location
        var context: R.Context
        /// Expected scope per setting (currentFolder, thisMac, previous = nil).
        var scopes: [R.Setting: SearchScope]
        /// Placeholders per setting in English and German.
        var english: [R.Setting: String]
        var german: [R.Setting: String]
        var segments: [R.Segment.Kind]
        var description: String { name }
    }

    static let rows: [Row] = {
        let folder = SearchScope(location: .folder(documents))
        let all: [R.Setting] = R.Setting.allCases
        func same<T>(_ value: T) -> [R.Setting: T] { Dictionary(uniqueKeysWithValues: all.map { ($0, value) }) }
        return [
            Row(name: "local folder", location: .folder(documents), context: R.Context(locationName: "Documents"),
                scopes: [.currentFolder: folder, .thisMac: .thisMac, .previous: folder],
                english: [.currentFolder: "Search Documents", .thisMac: "Search This Mac", .previous: "Search Documents"],
                german: [.currentFolder: "Documents durchsuchen", .thisMac: "Diesen Mac durchsuchen", .previous: "Documents durchsuchen"],
                segments: [.thisMac, .currentFolder, .currentFolderOnly]),
            Row(name: "network folder", location: .folder(share), context: R.Context(locationName: "Projects", hasSharedVolumes: true),
                scopes: [.currentFolder: SearchScope(location: .folder(share)), .thisMac: .thisMac, .previous: SearchScope(location: .folder(share))],
                english: [.currentFolder: "Search Projects", .thisMac: "Search This Mac", .previous: "Search Projects"],
                german: [.currentFolder: "Projects durchsuchen", .thisMac: "Diesen Mac durchsuchen", .previous: "Projects durchsuchen"],
                segments: [.thisMac, .currentFolder, .currentFolderOnly, .shared]),
            Row(name: "library", location: .library(.documents), context: R.Context(locationName: "Documents"),
                scopes: [.currentFolder: SearchScope(location: .library(.documents)), .thisMac: .thisMac, .previous: SearchScope(location: .library(.documents))],
                english: [.currentFolder: "Search Documents", .thisMac: "Search This Mac", .previous: "Search Documents"],
                german: [.currentFolder: "Documents durchsuchen", .thisMac: "Diesen Mac durchsuchen", .previous: "Documents durchsuchen"],
                segments: [.thisMac, .currentFolder]),
            Row(name: "This Mac page", location: .thisMac, context: R.Context(locationName: "This Mac"),
                scopes: same(.thisMac), english: same("Search This Mac"), german: same("Diesen Mac durchsuchen"), segments: []),
            Row(name: "Home", location: .home, context: R.Context(locationName: "Home"),
                scopes: same(SearchScope(location: .home)), english: same("Search Home"), german: same("Start durchsuchen"), segments: [.thisMac, .location]),
            Row(name: "Gallery", location: .gallery, context: R.Context(locationName: "Gallery"),
                scopes: same(SearchScope(location: .gallery)), english: same("Search Gallery"), german: same("Katalog durchsuchen"), segments: [.thisMac, .location]),
            Row(name: "Trash", location: .trash, context: R.Context(locationName: "Trash"),
                scopes: same(SearchScope(location: .trash)), english: same("Search Trash"), german: same("Papierkorb durchsuchen"), segments: [.thisMac, .location]),
            Row(name: "archive", location: .archive(archiveURL: archive, innerPath: "docs"), context: R.Context(locationName: "archive.zip"),
                scopes: same(SearchScope(location: .archive(archiveURL: archive, innerPath: "docs"))), english: same("Search archive.zip"), german: same("archive.zip durchsuchen"), segments: [.thisMac, .location]),
            Row(name: "tag view", location: .tag(red), context: R.Context(locationName: "Red"),
                scopes: same(SearchScope(location: .tag(red))), english: same("Search “Red”"), german: same("„Red“ durchsuchen"), segments: [.thisMac, .location]),
            Row(name: "search results", location: .search(SearchRequest(query: "x", scope: .folder(documents), options: SearchOptions(includesSubfolders: false))), context: R.Context(locationName: "Documents"),
                scopes: same(SearchScope(location: .folder(documents), includesSubfolders: false)), english: same("Search Documents"), german: same("Documents durchsuchen"), segments: [.thisMac, .currentFolder, .currentFolderOnly]),
            Row(name: "device", location: .device(DeviceID(rawValue: "cam"), innerPath: ""), context: R.Context(locationName: "Camera"),
                scopes: [.currentFolder: SearchScope(location: .device(DeviceID(rawValue: "cam"), innerPath: "")), .thisMac: .thisMac, .previous: SearchScope(location: .device(DeviceID(rawValue: "cam"), innerPath: ""))],
                english: [.currentFolder: "Search Camera", .thisMac: "Search This Mac", .previous: "Search Camera"],
                german: [.currentFolder: "Camera durchsuchen", .thisMac: "Diesen Mac durchsuchen", .previous: "Camera durchsuchen"],
                segments: [.thisMac, .currentFolder]),
            Row(name: "Applications union", location: .special(.applications), context: R.Context(locationName: "Applications"),
                scopes: [.currentFolder: SearchScope(location: .special(.applications)), .thisMac: .thisMac, .previous: SearchScope(location: .special(.applications))],
                english: [.currentFolder: "Search Applications", .thisMac: "Search This Mac", .previous: "Search Applications"],
                german: [.currentFolder: "Applications durchsuchen", .thisMac: "Diesen Mac durchsuchen", .previous: "Applications durchsuchen"],
                segments: [.thisMac, .currentFolder, .currentFolderOnly]),
            Row(name: "Network page", location: .network, context: R.Context(locationName: "Network"),
                scopes: same(SearchScope(location: .network, includesSubfolders: false)), english: same("Search Network"), german: same("Netzwerk durchsuchen"), segments: []),
            Row(name: "network host", location: .networkHost(NetworkHost(name: "NAS")), context: R.Context(locationName: "NAS"),
                scopes: same(SearchScope(location: .networkHost(NetworkHost(name: "NAS")), includesSubfolders: false)), english: same("Search NAS"), german: same("NAS durchsuchen"), segments: []),
            Row(name: "Libraries", location: .libraries, context: R.Context(locationName: "Libraries"),
                scopes: same(SearchScope(location: .libraries, includesSubfolders: false)), english: same("Search Libraries"), german: same("Bibliotheken durchsuchen"), segments: []),
            Row(name: "All Tags", location: .allTags, context: R.Context(locationName: "Tags"),
                scopes: same(SearchScope(location: .allTags, includesSubfolders: false)), english: same("Search Tags"), german: same("Tags durchsuchen"), segments: []),
        ]
    }()

    @Test(arguments: rows)
    func tableRow(_ row: Row) {
        for setting in R.Setting.allCases {
            let english = LocalizationOverride.withLanguage("en") {
                R.initialScope(location: row.location, setting: setting, previous: nil, context: row.context)
            }
            let german = LocalizationOverride.withLanguage("de") {
                R.initialScope(location: row.location, setting: setting, previous: nil, context: row.context)
            }
            #expect(english.scope == row.scopes[setting], "\(row.name) \(setting)")
            #expect(english.placeholder == row.english[setting], "\(row.name) \(setting)")
            #expect(german.placeholder == row.german[setting], "\(row.name) \(setting) de")
            #expect(english.segments.map(\.kind) == row.segments, "\(row.name) segments")
            if !row.segments.isEmpty {
                #expect(english.selectedSegment != nil, "\(row.name) \(setting) selected segment")
            }
        }
    }

    @Test func ruleTable() {
        #expect(Location.folder(Self.documents).searchScopeRule == .followsSetting)
        #expect(Location.library(.music).searchScopeRule == .followsSetting)
        #expect(Location.thisMac.searchScopeRule == .fixed(.thisMac))
        #expect(Location.trash.searchScopeRule == .fixed(SearchScope(location: .trash)))
        #expect(Location.tag(Self.red).searchScopeRule == .fixed(SearchScope(location: .tag(Self.red))))
    }

    @Test func segmentTitles() {
        let context = R.Context(locationName: "Documents", hasSharedVolumes: true)
        let english = LocalizationOverride.withLanguage("en") { R.segments(for: .folder(Self.documents), context: context) }
        #expect(english.map(\.title) == ["This Mac", "“Documents”", "“Documents” only", "Shared"])
        #expect(english.first?.toolTip == "Search your entire computer")
        #expect(english.last?.toolTip == "Search in connected server volumes")
        let german = LocalizationOverride.withLanguage("de") { R.segments(for: .folder(Self.documents), context: R.Context(locationName: "Dokumente", hasSharedVolumes: true)) }
        #expect(german.map(\.title) == ["Diesen Mac", "„Dokumente“", "Nur „Dokumente“", "Geteilt"])
        #expect(german.first?.toolTip == "Deinen gesamten Computer durchsuchen")
        let tag = LocalizationOverride.withLanguage("de") { R.segments(for: .tag(TagRef(name: "Rot", color: .red)), context: R.Context(locationName: "Rot")) }
        #expect(tag.map(\.title) == ["Diesen Mac", "● „Rot“"])
        let home = LocalizationOverride.withLanguage("en") { R.segments(for: .home, context: R.Context(locationName: "Home")) }
        #expect(home.map(\.title) == ["This Mac", "Home"])
        let trash = LocalizationOverride.withLanguage("de") { R.segments(for: .trash, context: R.Context(locationName: "Papierkorb")) }
        #expect(trash.map(\.title) == ["Diesen Mac", "Papierkorb"])
    }

    @Test func previousScopeFallbacks() {
        let location = Location.folder(Self.documents)
        let context = R.Context(locationName: "Documents")
        #expect(R.initialScope(location: location, setting: .previous, previous: nil, context: context).scope == SearchScope(location: location))
        #expect(R.initialScope(location: location, setting: .previous, previous: .thisMac, context: context).scope == .thisMac)
        #expect(R.initialScope(location: location, setting: .previous, previous: .currentFolderOnly, context: context).scope == SearchScope(location: location, includesSubfolders: false))
        #expect(R.initialScope(location: location, setting: .previous, previous: .shared, context: context).scope == SearchScope(location: location))
        let withShares = R.Context(locationName: "Documents", hasSharedVolumes: true)
        #expect(R.initialScope(location: location, setting: .previous, previous: .shared, context: withShares).scope == .shared)
        // Fixed rules ignore the remembered kind.
        #expect(R.initialScope(location: .trash, setting: .previous, previous: .thisMac, context: context).scope == SearchScope(location: .trash))
    }

    @Test func kindsAndSelection() {
        let location = Location.folder(Self.documents)
        let context = R.Context(locationName: "Documents", hasSharedVolumes: true)
        #expect(R.kind(of: .thisMac, at: location) == .thisMac)
        #expect(R.kind(of: .shared, at: location) == .shared)
        #expect(R.kind(of: SearchScope(location: location), at: location) == .currentFolder)
        #expect(R.kind(of: SearchScope(location: location, includesSubfolders: false), at: location) == .currentFolderOnly)
        #expect(R.kind(of: SearchScope(location: .trash), at: .trash) == nil)
        let resolution = R.resolution(for: SearchScope(location: location, includesSubfolders: false), at: location, context: context)
        #expect(resolution.selectedSegment?.kind == .currentFolderOnly)
        #expect(resolution.kind == .currentFolderOnly)
        let shared = LocalizationOverride.withLanguage("en") { R.resolution(for: .shared, at: location, context: context) }
        #expect(shared.placeholder == "Search Connected Servers")
        #expect(shared.selectedSegment?.kind == .shared)
    }

    @Test func toolTips() {
        LocalizationOverride.withLanguage("en") {
            #expect(R.toolTip(for: SearchScope(location: .folder(Self.documents)), shortcut: "⌘F") == "Search the current folder and its subfolders (⌘F)")
            #expect(R.toolTip(for: .thisMac, shortcut: "⌘F") == "Search This Mac (⌘F)")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(R.toolTip(for: SearchScope(location: .folder(Self.documents)), shortcut: "⌘F") == "Aktuellen Ordner und Unterordner durchsuchen (⌘F)")
            #expect(R.toolTip(for: .thisMac, shortcut: "⌘F") == "Diesen Mac durchsuchen (⌘F)")
        }
    }

    @Test func requestsCarryTheScope() {
        let scope = SearchScope(location: .folder(Self.documents), includesSubfolders: false)
        let request = scope.request(query: "report", options: SearchOptions(includesFileContents: true))
        #expect(request.scope == .folder(Self.documents))
        #expect(!request.options.includesSubfolders)
        #expect(request.options.includesFileContents)
        #expect(SearchScope(request) == scope)
    }
}
