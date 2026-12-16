import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// MAC-G020 in Details: All Tags draws every tag in its colour (Tiles and Content show the same
/// colours), and path columns of the virtual tag items stay empty instead of "()".
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct AllTagsDetailsTests {
    /// The red, green and blue share of the pixel in the middle of an image.
    private func centreColour(of image: CGImage) -> (red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat)? {
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: -CGFloat(image.width) / 2 + 0.5, y: -CGFloat(image.height) / 2 + 0.5, width: CGFloat(image.width),
                                       height: CGFloat(image.height)))
        return (CGFloat(pixel[0]) / 255, CGFloat(pixel[1]) / 255, CGFloat(pixel[2]) / 255, CGFloat(pixel[3]) / 255)
    }

    @Test func tagsAreDrawnInTheirColoursAndHaveNoFolder() async throws {
        let fixture = try await BrowserFixture.make()
        _ = fixture.app.stores.tags.add("Finance", color: .green)
        _ = fixture.app.stores.tags.add("Work", color: .blue)
        _ = fixture.app.stores.tags.add("Plain", color: .none)
        fixture.fakes.tagUsage.set([.init(name: "Finance", itemCount: 3), .init(name: "Work", itemCount: 1)])
        try await fixture.open(location: .allTags)
        try await eventuallyOnMain("All Tags lists the tags") { Set(fixture.tab.contents.snapshot.items.map(\.name)).isSuperset(of: ["Finance", "Work", "Plain"]) }
        let details = try #require(fixture.details)
        fixture.tab.updateView { settings in
            if !settings.columns.contains(where: { $0.key == .folder }) { settings.columns.append(ColumnSetting(.folder, width: 160)) }
        }
        try await eventuallyOnMain("the Folder column is shown") {
            fixture.outline.tableColumns.contains { $0.identifier.rawValue == PropertyKey.folder.rawValue }
        }
        await fixture.settle()

        func nameCell(_ name: String) throws -> NameCellView {
            let id = try #require(fixture.tab.contents.snapshot.items.first { $0.name == name }?.id)
            let row = try #require(details.tree.firstRow(of: id))
            return try #require(fixture.outline.view(atColumn: 0, row: row, makeIfNecessary: true) as? NameCellView)
        }
        try await eventuallyOnMain("the icons are drawn") { (try? nameCell("Finance"))?.iconView.displayedImage != nil }
        let financeImage = try #require(try nameCell("Finance").iconView.displayedImage)
        let finance = try #require(centreColour(of: financeImage))
        #expect(finance.alpha > 0.9)
        #expect(finance.green > finance.red + 0.2 && finance.green > finance.blue, "Finance is green: \(finance)")
        let workImage = try #require(try nameCell("Work").iconView.displayedImage)
        let work = try #require(centreColour(of: workImage))
        #expect(work.blue > work.red + 0.2, "Work is blue: \(work)")
        let plain = try #require(fixture.tab.contents.snapshot.items.first { $0.name == "Plain" })
        #expect(VirtualItemImageProvider.style(of: IconRequest(item: plain, pointSize: 16, scale: 2, appearance: .light)) == .symbol("circle"))

        // The Folder cells of the tags are empty.
        let folderColumn = try #require(fixture.outline.tableColumns.firstIndex { $0.identifier.rawValue == PropertyKey.folder.rawValue })
        for name in ["Finance", "Work", "Plain"] {
            let id = try #require(fixture.tab.contents.snapshot.items.first { $0.name == name }?.id)
            let row = try #require(details.tree.firstRow(of: id))
            let cell = try #require(fixture.outline.view(atColumn: folderColumn, row: row, makeIfNecessary: true) as? ValueCellView)
            #expect(cell.label.stringValue.isEmpty, "\(name): \(cell.label.stringValue)")
            #expect(cell.label.toolTip == nil)
        }
    }
}
