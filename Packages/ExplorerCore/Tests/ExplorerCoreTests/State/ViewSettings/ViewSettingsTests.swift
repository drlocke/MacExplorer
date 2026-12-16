import Foundation
import Testing
@testable import ExplorerCore

struct ViewSettingsTests {
    private func generalItems() throws -> ViewSettings {
        try #require(ViewSettings(builtIn: .generalItems, source: .detected))
    }

    @Test func layoutHasExactlyTheEightWindowsLayouts() {
        // VIEW-001, D-15: no Columns (Miller) layout.
        #expect(ViewLayout.allCases == [.extraLargeIcons, .largeIcons, .mediumIcons, .smallIcons, .list, .details, .tiles, .content])
    }

    static let bands: [(Double, ViewLayout)] = [
        (16, .smallIcons), (20, .smallIcons), (24, .smallIcons), (31, .smallIcons),
        (32, .mediumIcons), (48, .mediumIcons), (72, .mediumIcons),
        (80, .largeIcons), (96, .largeIcons), (176, .largeIcons),
        (192, .extraLargeIcons), (256, .extraLargeIcons), (400, .extraLargeIcons), (4, .smallIcons),
    ]

    @Test(arguments: bands)
    func iconSizeBands(size: Double, layout: ViewLayout) {
        #expect(ViewSettings.iconLayout(forIconSize: size) == layout)
    }

    @Test func menuLayoutsSetThePresetSizes() throws {
        var settings = try generalItems()
        settings.setLayout(.extraLargeIcons)
        #expect(settings.iconSize == 256)
        settings.setLayout(.largeIcons)
        #expect(settings.iconSize == 96)
        settings.setLayout(.mediumIcons)
        #expect(settings.iconSize == 48)
        settings.setLayout(.smallIcons)
        #expect(settings.iconSize == 16)
        settings.setLayout(.details)
        #expect(settings.iconSize == 16, "non-icon layouts keep the icon size")
        settings.layout = .largeIcons
        settings.iconSize = 128
        #expect(settings.checkedLayout == .largeIcons)
        settings.iconSize = 200
        #expect(settings.checkedLayout == .extraLargeIcons)
    }

    private func zoom(_ layout: ViewLayout, _ size: Double, in zoomIn: Bool) -> String {
        guard let result = ViewSettings.zoom(from: layout, iconSize: size, zoomIn: zoomIn) else { return "none" }
        return "\(result.layout.rawValue)@\(Int(result.iconSize))"
    }

    @Test func zoomWalksTheStepTableAndTheLayouts() {
        #expect(ViewSettings.zoomSteps.count == 21)
        #expect(zoom(.mediumIcons, 48, in: true) == "mediumIcons@56")
        #expect(zoom(.mediumIcons, 72, in: true) == "largeIcons@80")
        #expect(zoom(.extraLargeIcons, 256, in: true) == "none")
        #expect(zoom(.smallIcons, 20, in: false) == "smallIcons@16")
        #expect(zoom(.smallIcons, 16, in: false) == "list@16")
        #expect(zoom(.list, 16, in: false) == "details@16")
        #expect(zoom(.details, 16, in: false) == "tiles@16")
        #expect(zoom(.tiles, 16, in: false) == "content@16")
        #expect(zoom(.content, 16, in: false) == "none")
        #expect(zoom(.content, 16, in: true) == "tiles@16")
        #expect(zoom(.list, 16, in: true) == "smallIcons@16")
        #expect(zoom(.largeIcons, 100, in: true) == "largeIcons@112")
        #expect(zoom(.largeIcons, 100, in: false) == "largeIcons@96")
        #expect(zoom(.largeIcons, 176, in: true) == "extraLargeIcons@192")
    }

    @Test func actualSize() {
        #expect(ViewSettings.actualSize(for: .largeIcons, iconSize: 144) == 96)
        #expect(ViewSettings.actualSize(for: .mediumIcons, iconSize: 200) == 256)
        #expect(ViewSettings.actualSize(for: .details, iconSize: 48) == nil)
        #expect(ViewSettings.actualSize(for: .list, iconSize: 16) == nil)
        #expect(ViewSettings.actualSize(for: .tiles, iconSize: 16) == nil)
        #expect(ViewSettings.actualSize(for: .content, iconSize: 16) == nil)
    }

    @Test func presetValuesAreNormalized() {
        let preset = ViewSettings.Preset(
            layout: .largeIcons, iconSize: 999,
            sort: [ExplorerCore.SortDescriptor(key: .size), ExplorerCore.SortDescriptor(key: .size, ascending: false), ExplorerCore.SortDescriptor(key: .type), ExplorerCore.SortDescriptor(key: .dateModified), ExplorerCore.SortDescriptor(key: .name)],
            columns: [ColumnSetting(.size, width: 5), ColumnSetting(.name, width: 3000), ColumnSetting(.size, width: 90)],
            gridSpacing: 7, detailsIconSize: 20
        )
        #expect(preset.iconSize == 256)
        #expect(preset.sort.map(\.key) == [.size, .type, .dateModified])
        #expect(preset.columns.map(\.key) == [.name, .size])
        #expect(preset.columns.map(\.width) == [2000, 20])
        #expect(preset.gridSpacing == 2.0)
        #expect(preset.detailsIconSize == 16)
        let empty = ViewSettings.Preset(layout: .details, sort: [], columns: [], gridSpacing: 0.1, detailsIconSize: 40)
        #expect(empty.sort == [ExplorerCore.SortDescriptor(key: .name)])
        #expect(empty.columns == [ColumnSetting(.name, width: 250)])
        #expect(empty.gridSpacing == 0.5)
        #expect(empty.detailsIconSize == 32)
    }

    @Test func outOfRangeValuesAreClampedOnLoad() throws {
        let json = #"{"layout":"largeIcons","iconSize":1000,"sort":[],"columns":[{"key":"size","width":1}],"gridSpacing":3.5,"detailsIconSize":64}"#
        let preset = try JSONDecoder().decode(ViewSettings.Preset.self, from: Data(json.utf8))
        #expect(preset.iconSize == 256)
        #expect(preset.gridSpacing == 2.0)
        #expect(preset.detailsIconSize == 32)
        #expect(preset.columns.map(\.key) == [.name, .size])
        #expect(preset.columns[1].width == 20)
    }

    @Test func columnEditing() throws {
        var settings = try generalItems()
        settings.addColumn(.tags, width: 140)
        settings.addColumn(.tags, width: 90)
        #expect(settings.columns.map(\.key) == [.name, .dateModified, .type, .size, .tags])
        settings.removeColumn(.name)
        #expect(settings.columns.first?.key == .name, "Name can't be removed")
        let movedLeft = settings.moveColumn(.tags, by: -10)
        #expect(movedLeft)
        #expect(settings.columns.map(\.key) == [.name, .tags, .dateModified, .type, .size], "no column moves before Name")
        let movedName = settings.moveColumn(.name, by: 1)
        let movedBeforeName = settings.moveColumn(.tags, by: -1)
        #expect(!movedName)
        #expect(!movedBeforeName)
        settings.moveColumn(.tags, by: 10)
        #expect(settings.columns.last?.key == .tags)
        settings.setWidth(5000, forColumn: .tags)
        #expect(settings.columns.last?.width == 2000)
        settings.removeColumn(.tags)
        #expect(!settings.columns.contains { $0.key == .tags })
    }

    @Test func expandedFoldersAreCappedAt200() throws {
        var settings = try generalItems()
        settings.expandedFolders = (0..<250).map { ViewSettings.ExpandedEntry(relativePath: "f\($0)") }
        #expect(settings.expandedFolders.count == 200)
        #expect(ViewSettings.ExpandedEntry(relativePath: "a/b/c").level == 3)
    }

    @Test func codableRoundTrip() throws {
        var settings = try generalItems()
        settings.layout = .tiles
        settings.sort = [ExplorerCore.SortDescriptor(key: .size, ascending: false)]
        settings.groupBy = .type
        settings.collapsedGroups = ["type:public.png"]
        settings.pinned = true
        settings.background = .color(ViewSettings.Color(red: 0.2, green: 2, blue: -1))
        settings.folderPicture = StoredBookmark(data: Data([1]), path: "/pic.png")
        settings.calculateFolderSizes = true
        settings.lastUsed = Date(timeIntervalSince1970: 1_000)
        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(ViewSettings.self, from: data)
        #expect(decoded == settings)
        #expect(settings.background == .color(ViewSettings.Color(red: 0.2, green: 1, blue: 0)))
        let pictureBackground = ViewSettings.Background.picture(.path("/bg.png"))
        #expect(try JSONDecoder().decode(ViewSettings.Background.self, from: JSONEncoder().encode(pictureBackground)) == pictureBackground)
    }

    @Test func sortDescriptorAndPropertyKeysEncodeAsStrings() throws {
        let json = String(decoding: try JSONEncoder().encode(ColumnSetting(.dateModified, width: 130)), as: UTF8.self)
        #expect(json.contains(#""key":"dateModified""#))
    }

    @Test func patchesStoreOnlyDifferences() throws {
        let base = try #require(FolderTemplates.builtInPreset(for: .generalItems))
        var target = base
        target.layout = .tiles
        target.groupBy = .type
        target.calculateFolderSizes = false
        let patch = ViewSettings.PresetPatch(from: base, to: target)
        #expect(patch.layout == .tiles)
        #expect(patch.groupBy == .some(.type))
        #expect(patch.sort == nil && patch.columns == nil && patch.iconSize == nil)
        #expect(patch.applied(to: base) == target)
        #expect(ViewSettings.PresetPatch(from: base, to: base).isEmpty)
        #expect(ViewSettings.PresetPatch(complete: base).isComplete)
        #expect(ViewSettings.PresetPatch(complete: base).applied(to: try #require(FolderTemplates.builtInPreset(for: .music))) == base)

        // An explicit "(None)" grouping and "follow the global setting" survive coding.
        let downloads = try #require(FolderTemplates.builtInPreset(for: .downloads))
        var ungrouped = downloads
        ungrouped.groupBy = nil
        ungrouped.calculateFolderSizes = nil
        var withSizes = downloads
        withSizes.calculateFolderSizes = true
        let nonePatch = ViewSettings.PresetPatch(from: downloads, to: ungrouped)
        #expect(nonePatch.groupBy == .some(nil))
        let decoded = try JSONDecoder().decode(ViewSettings.PresetPatch.self, from: JSONEncoder().encode(nonePatch))
        #expect(decoded == nonePatch)
        #expect(decoded.applied(to: downloads).groupBy == nil)
        let globalPatch = ViewSettings.PresetPatch(from: withSizes, to: downloads)
        #expect(globalPatch.calculateFolderSizes == .some(nil))
        #expect(try JSONDecoder().decode(ViewSettings.PresetPatch.self, from: JSONEncoder().encode(globalPatch)) == globalPatch)
    }

    @Test func folderTypeSources() {
        #expect(ViewSettings.FolderTypeSource.undetermined.allowsRedetection)
        #expect(!ViewSettings.FolderTypeSource.detected.allowsRedetection)
        #expect(!ViewSettings.FolderTypeSource.user.allowsRedetection)
        #expect(ViewSettings.FolderTypeSource.allCases.map(\.rawValue) == ["known", "detected", "undetermined", "user", "subtreeRule", "library", "fixed"])
    }

    @Test func downloadsIsItsOwnFolderType() throws {
        let settings = try #require(ViewSettings(builtIn: .downloads, source: .known))
        #expect(settings.folderType == .downloads)
        #expect(settings.folderType.optimizeForChoice == .generalItems, "Properties ▸ Customize shows General items")
        #expect(settings.template == .downloads)
    }
}
