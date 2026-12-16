import AppKit
import CoreText
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// VIEW-014, VIEWS-G242, VIEW-173: icon labels (wrapping, truncation, the expanded label of the
/// only selected item) and the item info line.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct IconGridItemViewTests {
    private let longName = "A very long document name for testing truncation.pdf"
    private var font: CTFont { NSFont.systemFont(ofSize: 12) as CTFont }

    @Test func longNamesWrapToTwoLinesAndKeepTheExtensionVisible() {
        let middle = NameLabelLayout.make(longName, font: font, width: 90, maximumLines: 2, truncation: .middle, lineHeight: 15)
        #expect(middle.lines.count == 2)
        #expect(middle.isTruncated)
        #expect(middle.lines[1].text.hasSuffix("….pdf"))
        #expect(middle.lines.allSatisfy { $0.width <= 90 })
        let tail = NameLabelLayout.make(longName, font: font, width: 90, maximumLines: 2, truncation: .tail, lineHeight: 15)
        #expect(tail.lines.count == 2)
        #expect(tail.lines[1].text.hasSuffix("…"))
        #expect(!tail.lines[1].text.hasSuffix(".pdf"))
        let short = NameLabelLayout.make("Notes.txt", font: font, width: 90, maximumLines: 2, truncation: .middle, lineHeight: 15)
        #expect(short.lines.map(\.text) == ["Notes.txt"])
        #expect(!short.isTruncated)
        // Without a line limit the whole name is shown (the expanded label).
        let full = NameLabelLayout.make(longName, font: font, width: 90, maximumLines: 0, truncation: .middle, lineHeight: 15)
        #expect(!full.isTruncated)
        #expect(full.lines.count > 2)
        #expect(full.lines.map(\.text).joined(separator: " ") == longName)
        // One line (Small icons, List, Tiles, Content) follows the same rule.
        let single = NameLabelLayout.make(longName, font: font, width: 120, maximumLines: 1, truncation: .middle, lineHeight: 15)
        #expect(single.lines.count == 1)
        #expect(single.lines[0].text.hasSuffix("….pdf"))
        #expect(single.lines[0].text.hasPrefix("A very"))
        // Names without an extension lose their middle.
        let folder = NameLabelLayout.make("Quarterly reports for the whole company", font: font, width: 100, maximumLines: 1, truncation: .middle,
                                          lineHeight: 15)
        #expect(folder.lines[0].text.contains("…"))
        #expect(folder.lines[0].text.hasPrefix("Qua"))
        #expect(folder.lines[0].text.hasSuffix("y"))
    }

    @Test func theIconLayoutsTruncatePerTheSettingAndExpandTheOnlySelectedItem() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files([longName, "b.txt", "c.txt", "d.txt", "e.txt", "f.txt", "g.txt", "h.txt"], in: "Documents")
        let grid = try await fixture.openGrid("Documents", layout: .largeIcons)
        let view = try #require(fixture.gridView(longName))
        #expect(view.nameLabel.layout.lines.count == 2)
        #expect(view.isNameTruncated)
        #expect(view.nameLabel.layout.lines.last?.text.hasSuffix("….pdf") == true)
        #expect(view.nameLabel.centersLines)
        // The only selected item shows its full name above its neighbours.
        let cell = try #require(fixture.gridFrame("b.txt"))
        fixture.tab.selection.select(fixture.rowID(longName))
        await fixture.settleGrid()
        let expanded = try #require(grid.gridLayout.expandedItem)
        #expect(expanded.height > cell.height)
        let attributes = try #require(grid.gridLayout.layoutAttributesForItem(at: expanded.indexPath))
        #expect(attributes.zIndex == 10)
        #expect(attributes.frame.height == expanded.height)
        let selectedView = try #require(fixture.gridView(longName))
        #expect(!selectedView.isNameTruncated)
        #expect(selectedView.nameLabel.layout.lines.count > 2)
        // Two selected items: nothing expands.
        fixture.tab.selection.setSelection([fixture.rowID(longName), fixture.rowID("b.txt")])
        await fixture.settleGrid()
        #expect(grid.gridLayout.expandedItem == nil)
        // Windows end truncation with "Shorten long names in the middle" off.
        try await fixture.set(false, for: AppSettings.Keys.viewTruncateInMiddle)
        await fixture.settleGrid()
        let tail = try #require(fixture.gridView(longName))
        #expect(tail.nameLabel.layout.lines.last?.text.hasSuffix("…") == true)
        #expect(tail.nameLabel.layout.lines.last?.text.hasSuffix(".pdf") == false)
    }

    @Test func showItemInfoAddsCountsDimensionsAndLengths() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.folders(["Projects"], in: "Documents")
        fixture.fileSystem.addFile(fixture.home + "/Documents/photo.png", typeDescription: "PNG image")
        fixture.fileSystem.addFile(fixture.home + "/Documents/song.mp3", typeDescription: "MP3 audio")
        fixture.fileSystem.addFile(fixture.home + "/Documents/notes.txt", typeDescription: "Plain Text")
        fixture.fakes.metadata.setValues([.dimensions: .dimensions(width: 1920, height: 1080)], for: fixture.home + "/Documents/photo.png")
        fixture.fakes.metadata.setValues([.duration: .duration(192)], for: fixture.home + "/Documents/song.mp3")
        let grid = try await fixture.openGrid("Documents", layout: .largeIcons) { $0.preset.showItemInfo = true }
        #expect(grid.presentation.showsItemInfo)
        #expect(grid.metadataKeys.isSuperset(of: [.dimensions, .duration]))
        fixture.tab.directory?.storeExtendedValues([fixture.rowID("Projects"): [.itemCount: .integer(12)]])
        try await eventuallyOnMain("values arrive") {
            fixture.gridView("photo.png")?.configuration?.infoText != nil && fixture.gridView("song.mp3")?.configuration?.infoText != nil
                && fixture.gridView("Projects")?.configuration?.infoText != nil
        }
        let texts = LocalizationOverride.$language.withValue("en") {
            ["Projects", "photo.png", "song.mp3", "notes.txt"].map { name in
                fixture.tab.contents.item(withID: fixture.rowID(name)).flatMap { grid.itemInfo(for: $0) }
            }
        }
        #expect(texts[0] == "12 items")
        #expect(texts[1]?.contains("1920") == true)
        #expect(texts[1]?.contains("1080") == true)
        #expect(texts[2] == "3:12")
        #expect(texts[3] == nil)
        let german = LocalizationOverride.$language.withValue("de") {
            fixture.tab.contents.item(withID: fixture.rowID("Projects")).flatMap { grid.itemInfo(for: $0) }
        }
        #expect(german == "12 Objekte")
        // The line is blue and 2 pt smaller than the name; the cell has room for it.
        #expect(grid.presentation.infoFont.pointSize == grid.presentation.nameFontSize - 2)
        let photo = try #require(fixture.gridView("photo.png"))
        photo.layoutSubtreeIfNeeded()
        #expect(photo.configuration?.infoText != nil)
        #expect(!(fixture.gridView("notes.txt")?.configuration?.infoText != nil))
    }

    @Test func truncatedNamesGetATooltipWhenInfoTipsAreOff() async throws {
        let fixture = try await BrowserFixture.make(settings: [AppSettings.Keys.viewShowInfoTips.name: .bool(false)])
        fixture.files([longName, "short.txt"], in: "Documents")
        let grid = try await fixture.openGrid("Documents", layout: .smallIcons)
        grid.updateToolTips()
        let point = try #require(fixture.gridIconPoint(longName))
        #expect(grid.fullNameToolTip(at: point) == longName)
        #expect(fixture.gridView(longName)?.isNameTruncated == true)
        #expect(fixture.gridView("short.txt")?.isNameTruncated == false)
    }
}
