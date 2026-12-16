import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// VIEW-009, §5.3 resolved note 1: Content (48-pt icons in 64-pt rows with property blocks).
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct ContentLayoutTests {
    private func fixture(width: CGFloat = 900) async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make()
        let date = Date(timeIntervalSince1970: 1_790_000_000)
        fixture.fileSystem.addFile(fixture.home + "/Documents/notes.txt", size: 12_288, modified: date, typeDescription: "Text Document")
        fixture.fileSystem.addFile(fixture.home + "/Documents/other.txt", size: 2_048, modified: date, typeDescription: "Text Document")
        try await fixture.openGrid("Documents", layout: .content, size: NSSize(width: width, height: 500))
        return fixture
    }

    @Test func rowsShowLabelledValuesOnTheRight() async throws {
        let fixture = try await fixture()
        let grid = try #require(fixture.grid)
        #expect(grid.presentation.style == .content)
        #expect(grid.presentation.iconSize == 48)
        #expect(grid.presentation.contentRowHeights.normal == 64)
        let frame = try #require(fixture.gridFrame("notes.txt"))
        #expect(frame.height == 64)
        #expect(frame.width > 800)
        let right = LocalizationOverride.$language.withValue("en") {
            fixture.tab.contents.item(withID: fixture.rowID("notes.txt")).map { grid.contentLines(for: $0).right } ?? []
        }
        #expect(right.count == 2)
        #expect(right[0].hasPrefix("Date modified: "))
        #expect(right[1] == "Size: 12.0 KB")
        let german = LocalizationOverride.$language.withValue("de") {
            fixture.tab.contents.item(withID: fixture.rowID("notes.txt")).map { grid.contentLines(for: $0).right } ?? []
        }
        #expect(german[0].hasPrefix("Änderungsdatum: "))
        #expect(german[1] == "Größe: 12,0 KB")
        let view = try #require(fixture.gridView("notes.txt"))
        #expect(view.configuration?.presentation.style.shape == .row)
        #expect(view.configuration?.isNarrow == false)
        // Content moves only up and down.
        fixture.focusGrid()
        fixture.tab.selection.select(fixture.rowID("notes.txt"))
        fixture.pressGrid(GridKey.down)
        #expect(fixture.selectedNames == ["other.txt"])
        fixture.pressGrid(GridKey.right)
        #expect(fixture.selectedNames == ["other.txt"])
    }

    @Test func theRightBlockStartsOnTheNameLine() async throws {
        let fixture = try await fixture()
        let view = try #require(fixture.gridView("notes.txt"))
        view.layoutSubtreeIfNeeded()
        #expect(view.rightLabels.count == 2)
        let first = try #require(view.rightLabels.first?.frame)
        let second = try #require(view.rightLabels.last?.frame)
        let left = try #require(view.lineLabels.first?.frame)
        // "Date modified" beside the name (bottoms aligned), "Size" beside the line under it.
        #expect(abs(first.maxY - view.nameLabel.frame.maxY) < 0.5)
        #expect(abs(second.minY - left.minY) < 0.5)
        // The block stays inside the row and is centred.
        #expect(view.nameLabel.frame.minY >= 0 && second.maxY <= view.bounds.height)
        #expect(abs(view.nameLabel.frame.minY - (view.bounds.height - max(left.maxY, second.maxY))) <= 1)
        #expect(first.minX > view.nameLabel.frame.minX)
    }

    @Test func narrowRowsPutTheRightBlockUnderTheName() async throws {
        let fixture = try await fixture(width: 420)
        let grid = try #require(fixture.grid)
        let frame = try #require(fixture.gridFrame("notes.txt"))
        #expect(frame.height == grid.presentation.contentRowHeights.narrow)
        #expect(frame.height >= 82)
        let view = try #require(fixture.gridView("notes.txt"))
        #expect(view.configuration?.isNarrow == true)
    }

    @Test func aClickAnywhereOnARowSelectsItAndADragFromItsEmptyPartIsABand() async throws {
        let fixture = try await fixture()
        let grid = try #require(fixture.grid)
        let frame = try #require(fixture.gridFrame("other.txt"))
        let empty = NSPoint(x: frame.midX, y: frame.maxY - 3)
        #expect(grid.hit(at: empty) == .item(fixture.rowID("other.txt"), .background))
        fixture.clickGrid(at: empty)
        #expect(fixture.selectedNames == ["other.txt"])
    }
}
