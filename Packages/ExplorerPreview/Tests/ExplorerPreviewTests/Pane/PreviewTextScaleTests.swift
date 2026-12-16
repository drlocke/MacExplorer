import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
import WebKit
@testable import ExplorerPreview

/// A11Y-G081 in the preview pane: the app text scale (85–225 %) reaches the state messages,
/// labels, bars, tables, the text preview and web previews, live and without compounding.
@Suite(.timeLimit(.minutes(3)))
@MainActor
struct PreviewTextScaleTests {
    static func pane(_ providers: [any PreviewProvider]) -> (PreviewPaneViewController, NSWindow) {
        let pane = PreviewPaneViewController(registry: PreviewProviderRegistry(providers: providers), conditions: .testing())
        return (pane, ViewTesting.window(for: pane, size: NSSize(width: 520, height: 560)))
    }

    static func size(_ control: NSControl?) -> CGFloat? { control?.font?.pointSize }

    @Test func sizesFollowTheTypographyFormulas() {
        #expect(PreviewTextScaling.scaledSize(13, factor: 2.25) == 29.25)
        #expect(PreviewTextScaling.scaledSize(13, factor: 0.85) == 13 * 0.85)
        // Text below the body never goes below 10 pt (or below its own design size).
        #expect(PreviewTextScaling.scaledSize(11, factor: 0.85) == 10)
        #expect(PreviewTextScaling.scaledSize(9, factor: 0.85) == 9)
        #expect(PreviewTextScaling.scaledSize(11, factor: 2) == 22)
        #expect(PreviewTextScaling.clamped(5) == 2.25)
        #expect(PreviewTextScaling.clamped(0.1) == 0.85)
        #expect(PreviewTextScaling.clamped(.nan) == 1)
    }

    @Test func stateMessagesFollowALiveChangeWithoutCompounding() async throws {
        let folder = try TemporaryDirectory()
        let (pane, _) = Self.pane([FakeProvider()])
        var item = try await PreviewPaneViewControllerTests.file(folder)
        item.isLimitedAccess = true
        pane.show(.single(item))
        await pane.waitForRender()
        let state = pane.stateViewForTesting
        #expect(Self.size(state.messageField) == 13)
        #expect(Self.size(state.detailField) == 11)
        pane.textScale = 2.25
        #expect(Self.size(state.messageField) == 29.25)
        #expect(Self.size(state.detailField) == 24.75)
        pane.textScale = 0.85
        #expect(Self.size(state.messageField) == 13 * 0.85)
        #expect(Self.size(state.detailField) == 10)
        pane.textScale = 1.25
        pane.textScale = 1
        #expect(Self.size(state.messageField) == 13)
        #expect(Self.size(state.detailField) == 11)
        // Out-of-range values are clamped.
        pane.textScale = 9
        #expect(pane.textScale == 2.25)
    }

    @Test func aNewStateTakesTheCurrentScaleAndButtonsAreNotClipped() async throws {
        let folder = try TemporaryDirectory()
        let (pane, _) = Self.pane([FakeProvider(error: PreviewError.failed(ExplorerError(.corrupt)))])
        pane.textScale = 2.25
        pane.show(.single(try await PreviewPaneViewControllerTests.file(folder)))
        await pane.waitForRender()
        #expect(pane.state.name == "error")
        #expect(Self.size(pane.stateViewForTesting.messageField) == 29.25)
        let button = try #require(pane.stateViewForTesting.button(for: .tryAgain))
        let font = try #require(button.font)
        #expect(font.pointSize == 29.25)
        // The push button moved to a control size tall enough for one line of its title.
        #expect(button.intrinsicContentSize.height >= NSLayoutManager().defaultLineHeight(for: font) + 2)
        pane.textScale = 1
        #expect(button.font?.pointSize == 13)
        #expect(button.controlSize == .regular)
    }

    @Test func theTextPreviewRelayoutsItsTextLive() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("notes.txt", contents: "line 1\nline 2\n")
        let (pane, _) = Self.pane([TextPreviewProvider()])
        pane.show(.single(await PreviewItem.file(url)))
        await pane.waitForRender()
        let controller = try #require(pane.contentController as? TextPreviewViewController)
        func textSize() -> CGFloat? { (controller.textView.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize }
        #expect(textSize() == 11)
        #expect(controller.ruler?.font.pointSize == 10)
        #expect(Self.size(controller.headerLabel) == 11)
        #expect(Self.size(controller.wrapToggle) == 11)
        pane.textScale = 2
        #expect(textSize() == 22)
        #expect(controller.ruler?.font.pointSize == 20)
        #expect(Self.size(controller.headerLabel) == 22)
        #expect(Self.size(controller.lineNumbersToggle) == 22)
        #expect(controller.displayedText == "line 1\nline 2\n")
        pane.textScale = 1
        #expect(textSize() == 11)
        #expect(Self.size(controller.headerLabel) == 11)
    }

    @Test func tableRowsHeadersAndCellsGrowWithTheText() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("people.csv", contents: "Name,City\nAda,London\nGrace,Arlington\n")
        let (pane, window) = Self.pane([TablePreviewProvider()])
        pane.show(.single(await PreviewItem.file(url)))
        await pane.waitForRender()
        let controller = try #require(pane.contentController as? TablePreviewViewController)
        window.contentView?.layoutSubtreeIfNeeded()
        let baseHeight = controller.tableView.rowHeight
        #expect(baseHeight > 0)
        pane.textScale = 2
        #expect(controller.tableView.rowHeight == (baseHeight * 2).rounded(.up))
        #expect(controller.tableView.tableColumns.first?.headerCell.font?.pointSize ?? 0 > 13)
        controller.tableView.reloadData()
        window.contentView?.layoutSubtreeIfNeeded()
        let cell = try #require(controller.tableView.view(atColumn: 0, row: 0, makeIfNecessary: true) as? NSTextField)
        #expect(cell.font?.pointSize == 22)
        #expect(cell.stringValue == "Ada")
        pane.textScale = 1
        #expect(controller.tableView.rowHeight == baseHeight)
        #expect(cell.font?.pointSize == 11)
    }

    @Test func webPreviewsZoomWithTheText() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("page.html", contents: "<html><body><p>Hello</p></body></html>")
        let (pane, _) = Self.pane([WebPreviewProvider()])
        pane.textScale = 1.25
        pane.show(.single(await PreviewItem.file(url)))
        await pane.waitForRender()
        let controller = try #require(pane.contentController as? WebPreviewViewController)
        #expect(controller.webView.pageZoom == 1.25)
        pane.textScale = 2
        #expect(controller.webView.pageZoom == 2)
        controller.tearDown()
    }

    @Test func visualLookUpFollowsTheTextScale() throws {
        let folder = try TemporaryDirectory()
        let url = try Fixtures.writeImage(to: folder.url("flower.jpg"), width: 32, height: 24, type: .jpeg)
        let viewer = VisualLookUpWindowController(imageURL: url, analyzer: VisualLookUpWindowControllerTests.FakeAnalyzer(), textScale: 1.5)
        #expect(Self.size(viewer.statusField) == 19.5)
        #expect(Self.size(viewer.privacyField) == 16.5)
        viewer.textScale = 1
        #expect(Self.size(viewer.statusField) == 13)
        #expect(Self.size(viewer.privacyField) == 11)
        viewer.close()
    }
}
