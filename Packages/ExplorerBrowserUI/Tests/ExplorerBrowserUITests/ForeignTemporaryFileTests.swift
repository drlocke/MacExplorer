import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// OPS-G011: with hidden items shown, a temp file no running operation owns is listed dimmed and
/// its tip says "Temporary file of a MacExplorer operation".
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct ForeignTemporaryFileTests {
    static let foreignTemp = ".mx-QRSTUVWX-AAAAAC.bak"

    @Test func aForeignTempIsDimmedAndItsTipSaysWhatItIs() async throws {
        let fixture = try await BrowserFixture.make(settings: [AppSettings.Keys.viewShowHiddenItems.name: .bool(true)])
        let documents = fixture.home + "/Documents"
        fixture.fileSystem.addFile(documents + "/" + Self.foreignTemp, flags: [.hidden])
        fixture.fileSystem.add(FileItem(url: URL(filePath: documents + "/report.pdf"), kind: .file, typeDescription: "PDF document", size: 2_048))
        try await fixture.open("Documents")
        #expect(Set(fixture.rowNames) == [Self.foreignTemp, "report.pdf"])
        let temp = try #require(fixture.tab.contents.item(withID: fixture.rowID(Self.foreignTemp)))
        let report = try #require(fixture.tab.contents.item(withID: fixture.rowID("report.pdf")))
        let tips = fixture.context.infoTips

        let english = LocalizationOverride.$language.withValue("en") { tips.content(for: temp, nameIsTruncated: false) }
        #expect(english.lines.first == "Temporary file of a MacExplorer operation")
        let german = LocalizationOverride.$language.withValue("de") { tips.content(for: temp, nameIsTruncated: false) }
        #expect(german.lines.first == "Temporäre Datei eines MacExplorer-Vorgangs")
        // A truncated name stays the first line.
        let truncated = LocalizationOverride.$language.withValue("en") { tips.content(for: temp, nameIsTruncated: true) }
        #expect(Array(truncated.lines.prefix(2)) == [Self.foreignTemp, "Temporary file of a MacExplorer operation"])
        // Other items say nothing about temps.
        let other = LocalizationOverride.$language.withValue("en") { tips.content(for: report, nameIsTruncated: false) }
        #expect(!other.lines.contains("Temporary file of a MacExplorer operation"))

        // The temp is drawn dimmed (hidden-item ghosting), the other row is not.
        let details = try #require(fixture.details)
        func iconAlpha(_ name: String) throws -> CGFloat {
            let row = try #require(details.tree.firstRow(of: fixture.rowID(name)))
            let cell = try #require(fixture.outline.view(atColumn: 0, row: row, makeIfNecessary: true) as? NameCellView)
            return cell.iconView.imageAlpha
        }
        #expect(try iconAlpha(Self.foreignTemp) < 1)
        #expect(try iconAlpha("report.pdf") == 1)
    }

    @Test func theTipOfTheTempIsShownOnHover() async throws {
        let fixture = try await BrowserFixture.make(settings: [AppSettings.Keys.viewShowHiddenItems.name: .bool(true)])
        fixture.fileSystem.addFile(fixture.home + "/Documents/" + Self.foreignTemp, flags: [.hidden])
        try await fixture.open("Documents")
        let tips = fixture.context.infoTips
        let id = fixture.rowID(Self.foreignTemp)
        tips.pointerMoved(over: id, frame: NSRect(x: 100, y: 100, width: 200, height: 20), nameIsTruncated: false)
        try await eventuallyOnMain("the tip opens") { tips.isShown }
        let item = try #require(fixture.tab.contents.item(withID: id))
        let expected = try #require(fixture.app.operations.foreignTemporaryFileToolTip(for: item))
        #expect(tips.content?.lines.first == expected)
        tips.hide()
    }
}
