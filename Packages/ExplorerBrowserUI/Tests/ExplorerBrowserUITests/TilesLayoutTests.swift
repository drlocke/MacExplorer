import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// VIEW-008, Appendix C §C.2.4: Tiles.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct TilesLayoutTests {
    private func fixture() async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make()
        fixture.fileSystem.addFile(fixture.home + "/Documents/notes.txt", size: 12_288, typeDescription: "Text Document")
        fixture.fileSystem.addFile(fixture.home + "/Documents/photo.png", size: 2_048, typeDescription: "PNG image")
        fixture.fileSystem.addFile(fixture.home + "/Documents/song.mp3", size: 4_096, typeDescription: "MP3 audio")
        fixture.fileSystem.addFile(fixture.home + "/Documents/untitled.mp3", size: 4_096, typeDescription: "MP3 audio")
        fixture.fakes.metadata.setValues([.dimensions: .dimensions(width: 640, height: 480)], for: fixture.home + "/Documents/photo.png")
        fixture.fakes.metadata.setValues([.artist: .strings(["Anna"]), .album: .string("Songs")], for: fixture.home + "/Documents/song.mp3")
        fixture.fakes.metadata.setValues([.album: .string("Demos")], for: fixture.home + "/Documents/untitled.mp3")
        try await fixture.openGrid("Documents", layout: .tiles)
        return fixture
    }

    @Test func tilesShowA48PointIconAndTheFamilysPropertyLines() async throws {
        let fixture = try await fixture()
        let grid = try #require(fixture.grid)
        #expect(grid.presentation.style == .tiles)
        #expect(grid.presentation.iconSize == 48)
        #expect(grid.presentation.metrics.itemSize == GridPresentation.tileSize)
        try await eventuallyOnMain("values arrive") {
            fixture.gridView("song.mp3")?.configuration?.lines.count == 2 && fixture.gridView("photo.png")?.configuration?.lines.first?.contains("640") == true
        }
        let lines = LocalizationOverride.$language.withValue("en") { () -> [String: [String]] in
            var result: [String: [String]] = [:]
            for name in ["notes.txt", "photo.png", "song.mp3", "untitled.mp3"] {
                result[name] = fixture.tab.contents.item(withID: fixture.rowID(name)).map { grid.tileLines(for: $0).texts } ?? []
            }
            return result
        }
        #expect(lines["notes.txt"] == ["Text Document", "12.0 KB"])
        #expect(lines["photo.png"]?.count == 2)
        #expect(lines["photo.png"]?.first?.contains("640") == true)
        #expect(lines["song.mp3"] == ["Anna", "Songs"])
        // A missing artist leaves no gap: the album moves up.
        #expect(lines["untitled.mp3"] == ["Demos"])
        let german = LocalizationOverride.$language.withValue("de") {
            fixture.tab.contents.item(withID: fixture.rowID("notes.txt")).map { grid.tileLines(for: $0).texts }
        }
        #expect(german == ["Text Document", "12,0 KB"])
        #expect(grid.metadataKeys.isSuperset(of: [.artist, .album, .dimensions]))
    }

    @Test func tilesSelectAsRoundedRectanglesAndNavigateAsAGrid() async throws {
        let fixture = try await fixture()
        let view = try #require(fixture.gridView("notes.txt"))
        #expect(view.configuration?.presentation.style.shape == .tile)
        #expect(view.nameLabel.frame.minX > view.iconFrame.maxX)
        let names = fixture.tab.contents.snapshot.items.map(\.name)
        fixture.focusGrid()
        fixture.tab.selection.select(fixture.rowID(names[0]))
        fixture.pressGrid(GridKey.right)
        #expect(fixture.selectedNames == [names[1]])
    }

    @Test func renamingATileMovesItsPropertyLinesBelowTheEditor() async throws {
        let fixture = try await fixture()
        let id = fixture.rowID("notes.txt")
        fixture.tab.selection.select(id)
        #expect(fixture.tab.rename.begin(item: id))
        let field = try #require(fixture.context.rename.field)
        let view = try #require(field.superview as? GridItemView)
        #expect(field.usesSingleLineMode)
        let lines = view.lineLabels.filter { !$0.isHidden }
        #expect(lines.count == 2)
        // The editor sits where the name was and pushes the lines down instead of covering them.
        #expect(lines.allSatisfy { $0.frame.minY >= field.frame.maxY - 0.5 })
        #expect(field.frame.minY >= 0 && field.frame.minX > view.iconFrame.maxX)
        fixture.tab.rename.cancel()
        await fixture.settleGrid()
        let restored = try #require(fixture.gridView("notes.txt"))
        #expect(restored.lineLabels.first.map { $0.frame.minY - restored.nameLabel.frame.maxY } == 0)
    }

    @Test func volumeTilesShowACapacityBarAndTheFreeSpace() async throws {
        let fixture = try await fixture()
        let grid = try #require(fixture.grid)
        let mount = fixture.root + "/Volumes/Backup"
        var volume = FakeVolumeEvents.volume(name: "Backup", mountPoint: mount)
        volume.capacity = VolumeCapacity(total: 500_000_000_000, available: 20_000_000_000)
        fixture.fakes.volumes.send(.volumesChanged(.init(volumes: [volume])))
        try await eventuallyOnMain("the volume is listed") {
            fixture.app.volumes.volume(mountedAt: URL(filePath: mount, directoryHint: .isDirectory)) != nil
        }
        var item = fixture.fileSystem.addFolder(mount)
        item.kind = .volume
        let english = LocalizationOverride.$language.withValue("en") { grid.tileLines(for: item) }
        let capacity = try #require(english.capacity)
        #expect(capacity.totalBytes == 500_000_000_000 && capacity.freeBytes == 20_000_000_000)
        #expect(capacity.isLowOnSpace)
        #expect(english.texts.count == 1)
        #expect(english.texts.first?.contains("free of") == true)
        let german = LocalizationOverride.$language.withValue("de") { grid.tileLines(for: item).texts.first }
        #expect(german?.contains("frei von") == true)
        // Content: the bar under the name and the labelled free and total space on the right.
        let content = LocalizationOverride.$language.withValue("en") { grid.contentLines(for: item) }
        #expect(content.capacity != nil)
        #expect(content.right.count == 2)
        // The view draws the bar in the first line under the name.
        let view = try #require(fixture.gridView("notes.txt"))
        var configuration = try #require(view.configuration)
        configuration.item = item
        configuration.displayName = "Backup"
        configuration.lines = english.texts
        configuration.capacity = english.capacity
        view.configure(configuration, imageProvider: nil, accessibility: fixture.accessibility)
        view.layoutSubtreeIfNeeded()
        let bar = try #require(view.capacityBar)
        #expect(bar.model == capacity)
        #expect(bar.frame.minY >= view.nameLabel.frame.maxY)
        #expect(bar.frame.minX == view.nameLabel.frame.minX)
        #expect(view.lineLabels.first.map { $0.frame.minY >= bar.frame.maxY } == true)
    }
}
