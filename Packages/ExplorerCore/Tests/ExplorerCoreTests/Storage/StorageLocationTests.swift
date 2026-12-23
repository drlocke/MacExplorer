import Foundation
import Testing
@testable import ExplorerCore

/// The disk space analysis as a location: DEV-206 (page, breadcrumb, Up), DEV-207 and DEV-208
/// (lists and groups).
struct StorageLocationTests {
    private let root = URL(filePath: "/Users/alex", directoryHint: .isDirectory)
    private let inner = URL(filePath: "/Users/alex/Movies/Raw", directoryHint: .isDirectory)
    private let volumes = Location.VolumeSnapshot(volumes: [], cloudRoots: [], homeDirectory: "/Users/alex")

    @Test func breadcrumbStartsAtTheAnalysedFolder() {
        LocalizationOverride.withLanguage("en") {
            let model = BreadcrumbModel(location: .storage(StorageView(root: root, folder: inner)), context: .init(volumes: volumes))
            #expect(model.segments.map(\.title) == ["Disk Space", "alex", "Movies", "Raw"])
            #expect(model.title == "Disk Space: Raw")
            #expect(Set(model.segments.map(\.id)).count == 4)
            #expect(model.segments[2].location == .storage(StorageView(root: root, folder: URL(filePath: "/Users/alex/Movies", directoryHint: .isDirectory))))
            #expect(!model.segments[2].acceptsDrops)
        }
        LocalizationOverride.withLanguage("de") {
            #expect(BreadcrumbModel(location: .storage(StorageView(root: root)), context: .init(volumes: volumes)).title == "Speicherplatz: alex")
        }
    }

    @Test func upStaysInTheAnalysisAndLeavesItAtItsRoot() {
        let location = Location.storage(StorageView(root: root, folder: inner, mode: .largestFiles))
        let parent = location.parent(in: volumes)
        #expect(parent == .storage(StorageView(root: root, folder: URL(filePath: "/Users/alex/Movies", directoryHint: .isDirectory), mode: .largestFiles)))
        #expect(NavigationHistory.upTarget(from: location, in: volumes)?.selecting == ItemID(url: inner))
        #expect(Location.storage(StorageView(root: root)).parent(in: volumes)?.folderPath == "/Users/alex")
    }

    @Test func identityAndCoding() throws {
        let view = StorageView(root: root, folder: inner, mode: .duplicates)
        let location = Location.storage(view)
        #expect(try JSONDecoder().decode(Location.self, from: JSONEncoder().encode(location)) == location)
        #expect(!location.isSameLocation(as: .storage(view.listing(.folders))))
        #expect(location.isSameLocation(as: .storage(StorageView(root: URL(filePath: "/Users/alex"), folder: URL(filePath: "/Users/alex/Movies/Raw/"), mode: .duplicates))))
        #expect(location.folderURL == nil)
    }

    @Test func everyListHasItsOwnView() {
        let sizes = FolderTemplates.builtInPreset(for: .folderType(.storage))
        #expect(sizes?.sort == [SortDescriptor(key: .storageSize, ascending: false)])
        #expect(sizes?.columns.map(\.key) == [.name, .storageShare, .storageSize])
        #expect(FolderTemplates.builtInPreset(for: .folderType(.duplicates))?.groupBy == .duplicateGroup)
        #expect(FolderTemplates.templateID(for: .storage(StorageView(root: root, mode: .largestFiles))) == .folderType(.largestFiles))
    }

    @Test func measuredSizesCompareFoldersWithFiles() {
        func item(_ name: String, _ kind: ItemKind, _ size: Int64) -> FileItem {
            FileItem(url: root.appending(component: name), kind: kind, extra: [.storageSize: .size(size)])
        }
        let items = [item("Small folder", .folder, 1), item("file", .file, 5), item("Large folder", .folder, 9)]
        let sorter = ItemSorter(options: .init(sort: [SortDescriptor(key: .storageSize, ascending: false)], keepsFoldersOnTop: false))
        #expect(sorter.sorted(items).map(\.name) == ["Large folder", "file", "Small folder"])
        // What is not measured yet comes last.
        let unmeasured = FileItem(url: root.appending(component: "New folder"), kind: .folder)
        #expect(sorter.sorted([unmeasured] + items).map(\.name) == ["Large folder", "file", "Small folder", "New folder"])
    }

    @Test func duplicateGroupsKeepTheirRank() {
        func item(_ name: String, _ label: RankedLabel?) -> FileItem {
            FileItem(url: root.appending(component: name), kind: .file, extra: label.map { [.duplicateGroup: $0.value] } ?? [:])
        }
        let large = RankedLabel(rank: 0, id: "a", label: "9 GB each"), small = RankedLabel(rank: 1, id: "b", label: "1 GB each")
        let items = [item("1", small), item("2", large), item("3", small), item("4", large)]
        let groups = ItemGrouper(key: .duplicateGroup, ascending: true).groups(for: items)
        #expect(groups.map(\.bucket.label) == ["9 GB each", "1 GB each"])
        #expect(groups.map(\.itemIndices) == [[1, 3], [0, 2]])
        #expect(groups[0].bucket.id == "value:a")
    }
}
