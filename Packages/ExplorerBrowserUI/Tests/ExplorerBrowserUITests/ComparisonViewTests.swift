import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// The page of a comparison tab (CMP-002 … CMP-012) on real files in a temporary folder.
@MainActor
@Suite(.timeLimit(.minutes(3)), .serialized) struct ComparisonViewTests {
    let directory: TemporaryDirectory
    private let old = Date(timeIntervalSince1970: 1_780_000_000)
    private let new = Date(timeIntervalSince1970: 1_790_000_000)

    init() throws { directory = try TemporaryDirectory() }

    private func makeProject() throws {
        let offer = "# Offer\n\nThe price is 1200 euros.\nDelivery in March.\n\nWith kind regards\n"
        try directory.createFile("Project/Texts/Offer.md", contents: offer, modified: old)
        try directory.createFile("Backup/Texts/Offer.md", contents: offer.replacingOccurrences(of: "1200", with: "1450") + "Payment within 30 days.\n", modified: new)
        try directory.createFile("Project/Texts/Notes.md", contents: "same", modified: old)
        try directory.createFile("Backup/Texts/Notes.md", contents: "same", modified: new)
        try directory.createFile("Project/Same/x.txt", contents: "x", modified: old)
        try directory.createFile("Backup/Same/x.txt", contents: "x", modified: old)
        try directory.createFile("Project/Draft.txt", contents: "left", modified: old)
        try directory.createFile("Backup/Invoice.txt", contents: "right", modified: old)
        try directory.createFile("Project/data.bin", contents: "\0\u{1}\u{2}abcdefghijklmnopqrstuvwxyz", modified: old)
        try directory.createFile("Backup/data.bin", contents: "\0\u{1}\u{2}abcdefghijXlmnopqrstuvwxyz", modified: old)
    }

    private var folders: ComparisonRequest { ComparisonRequest(left: directory.url("Project"), right: directory.url("Backup")) }

    private func open(_ request: ComparisonRequest, size: NSSize = NSSize(width: 980, height: 520)) async throws -> (BrowserFixture, ComparisonViewController) {
        let fixture = try await BrowserFixture.make()
        let window = await fixture.app.openWindow(at: fixture.location("Documents"))
        let tab = try #require(window.activeTab)
        _ = await tab.navigate(to: .comparison(request))
        let controller = try await fixture.present(window, size: size)
        let page = try #require(controller.activeLayout as? ComparisonViewController)
        let model = try #require(tab.comparison)
        try await eventuallyOnMain("comparison completes") { !model.isWorking && page.model === model }
        await fixture.settle()
        return (fixture, page)
    }

    private func press(_ fixture: BrowserFixture, _ page: ComparisonViewController, _ keyCode: UInt16, _ characters: String = "", modifiers: NSEvent.ModifierFlags = []) {
        page.itemView.keyDown(with: fixture.key(keyCode, characters, modifiers: modifiers))
    }

    private func select(_ page: ComparisonViewController, _ path: String) throws {
        let model = try #require(page.model)
        let row = try #require(model.rows.firstIndex { model.tree.pairs[$0].relativePath == path })
        page.table?.selectRowIndexes([row], byExtendingSelection: false)
    }

    @Test func foldersShowTheirPairsAndFilters() async throws {
        try makeProject()
        try await ReviewRendering.inLanguage("en") {
            let (fixture, page) = try await open(folders)
            let model = try #require(page.model)
            #expect(page.table?.numberOfRows == model.rows.count)
            #expect(page.header.content?.left.title == "Project")
            #expect(page.header.content?.columns?.left.date != nil)
            let shown = page.filterBar.chips.filter { !$0.isHidden }
            #expect(shown.count == ComparisonFilter.allCases.count)
            shown.first { $0.filter == .onlyLeft }?.performClick(nil)
            await fixture.settle()
            #expect(page.table?.numberOfRows == 1)
            #expect(page.folders?.spokenText(row: 0).hasPrefix("Draft.txt, only on the left. Left: 4 bytes") == true)
        }
    }

    @Test func narrowSidesDropTheDateThenTheSize() {
        func columns(_ width: CGFloat) -> ComparisonColumns { ComparisonColumns(width: width, height: 24, sizeWidth: 80, dateWidth: 130, scale: 1) }
        #expect(columns(900).left.date != nil)
        #expect(columns(600).left.date == nil)
        #expect(columns(600).left.size != nil)
        #expect(columns(400).left.size == nil)
        #expect(columns(400).right.name.width > 100)
    }

    @Test func arrowKeysOpenAndCloseFoldersAndReturnOpensAPair() async throws {
        try makeProject()
        let (fixture, page) = try await open(folders)
        let model = try #require(page.model)
        try select(page, "Same")
        #expect(!model.expanded.contains("Same"))
        press(fixture, page, 124)
        #expect(model.expanded.contains("Same"))
        press(fixture, page, 123)
        #expect(!model.expanded.contains("Same"))
        await fixture.settle()
        try select(page, "Texts/Offer.md")
        press(fixture, page, 36, "\r")
        try await eventuallyOnMain("the pair opens") { page.textController != nil && page.model?.isWorking == false }
        guard case .comparison(let request) = fixture.tab.location else { return #expect(Bool(false)) }
        #expect(request.innerPath == "Texts/Offer.md")
        #expect(fixture.tab.canGoBack)
    }

    @Test func textRevealsTheDifferenceAndReadsLines() async throws {
        try makeProject()
        try await ReviewRendering.inLanguage("en") {
            let (fixture, page) = try await open(folders.inner("Texts/Offer.md"))
            // The fixture tears the app down when it is released.
            defer { withExtendedLifetime(fixture) {} }
            let model = try #require(page.model), text = try #require(page.textController)
            #expect(text.ruler.marks.count == 2)
            #expect(text.spokenText(row: 2) == "Line 3 changed. Left: The price is 1200 euros.. Right: The price is 1450 euros.")
            model.step(forward: true)
            try await eventuallyOnMain("the first difference is selected") { text.table.selectedRowIndexes.contains(2) }
            model.step(forward: true)
            try await eventuallyOnMain("the second difference is selected") { text.table.selectedRowIndexes.contains(6) }
            text.styleChanged()
            #expect(text.table.selectedRowIndexes == [6], "a new text size keeps the current difference")
        }
    }

    @Test func bytesAndMenus() async throws {
        try makeProject()
        try await ReviewRendering.inLanguage("en") {
            let (fixture, page) = try await open(folders.inner("data.bin"))
            defer { withExtendedLifetime(fixture) {} }
            let bytes = try #require(page.byteController)
            #expect(bytes.bytes.differingBytes == 1)
            #expect(page.header.content?.result?.isEqual == false)
            #expect(bytes.spokenText(row: 0).contains("6B"))
            #expect(page.makeMenu(row: 0).items.contains { $0.title == "Open Left Item" })
        }
    }

    @Test func tabsAndLongLinesKeepTheirPositions() {
        let line = ComparisonLineText("a\tb")
        #expect(line.text == "a   b")
        #expect(line.displayRange(NSRange(location: 2, length: 1)) == NSRange(location: 4, length: 1))
        #expect(ComparisonLineText(String(repeating: "x", count: 9_000)).text.utf16.count == ComparisonTextController.displayLimit + 1)
    }

    /// Renders the pages for review (`MX_RENDER_DIR`).
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MX_RENDER_DIR"] != nil)) func render() async throws {
        try makeProject()
        for (name, color) in [("Project", NSColor.systemBlue), ("Backup", NSColor.systemTeal)] {
            let image = NSImage(size: NSSize(width: 300, height: 200), flipped: false) { rect in
                color.setFill()
                rect.fill()
                NSColor.white.setFill()
                NSBezierPath(ovalIn: NSRect(x: name == "Project" ? 60 : 90, y: 50, width: 100, height: 100)).fill()
                return true
            }
            let data = image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:])
            try data?.write(to: directory.url("\(name)/logo.png"))
        }
        for language in ["de", "en"] {
            try await ReviewRendering.inLanguage(language) {
                for (name, request) in [("folders", folders), ("text", folders.inner("Texts/Offer.md")), ("bytes", folders.inner("data.bin")), ("images", folders.inner("logo.png"))] {
                    let (fixture, page) = try await open(request)
                    if name == "folders" { try select(page, "Draft.txt") }
                    if let images = page.imageView { try await eventuallyOnMain("images load") { images.isLoaded } }
                    try await ReviewRendering.write(fixture, name: "comparison-\(name)", language: language)
                    if let images = page.imageView {
                        images.setMode(.overlay)
                        try await ReviewRendering.write(fixture, name: "comparison-overlay", language: language)
                    }
                }
            }
        }
    }
}
