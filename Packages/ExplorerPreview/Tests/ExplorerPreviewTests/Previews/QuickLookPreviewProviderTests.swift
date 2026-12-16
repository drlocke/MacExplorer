import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Quartz
import Testing
import UniformTypeIdentifiers
@testable import ExplorerPreview

/// PANE-085: Office and iWork through Quick Look.
@Suite(.timeLimit(.minutes(3)))
struct QuickLookPreviewProviderTests {
    @Test(arguments: ["report.docx", "old.doc", "sheet.xlsx", "slides.pptx", "letter.pages", "table.numbers", "talk.key", "note.rtf",
                      "text.odt", "card.vcf", "model.usdz"])
    func officeAndIWorkTypesUseQuickLook(name: String) {
        #expect(QuickLookSupport().supports(PreviewItem(url: URL(fileURLWithPath: "/tmp/\(name)"))))
    }

    @Test func unknownBinariesDoNot() {
        #expect(!QuickLookSupport().supports(PreviewItem(url: URL(fileURLWithPath: "/tmp/blob.bin"))))
        #expect(!QuickLookSupport().supports(PreviewItem(url: URL(fileURLWithPath: "/tmp/noext"))))
    }

    @Test func installedExtensionsAddTheirTypes() {
        let catalog = QuickLookExtensionCatalog(types: ["com.example.fixture"])
        let type = UTType(exportedAs: "com.example.fixture")
        let item = PreviewItem(url: URL(fileURLWithPath: "/tmp/a.fixture"), contentType: type)
        #expect(QuickLookSupport(catalog: catalog).supports(item))
        #expect(!QuickLookSupport().supports(item))
    }

    @Test func pluginKitOutputIsParsed() throws {
        let output = """
             com.example.one(1.0)\tAAAA\t2026-09-21 10:04:22 +0000\t/Applications/One.app/Contents/PlugIns/One.appex
             com.example.two(2)\tBBBB\t2026-09-21 10:04:22 +0000\t/Applications/Two App.app/Contents/PlugIns/Two.appex

        """
        #expect(QuickLookExtensionCatalog.extensionPaths(inPluginKitOutput: output) == [
            "/Applications/One.app/Contents/PlugIns/One.appex", "/Applications/Two App.app/Contents/PlugIns/Two.appex",
        ])
        let folder = try TemporaryDirectory()
        let appex = try folder.createFolder("Fixture.appex/Contents")
        let plist: [String: Any] = ["NSExtension": ["NSExtensionAttributes": ["QLSupportedContentTypes": ["net.daringfireball.markdown"]]]]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: appex.appendingPathComponent("Info.plist"))
        #expect(QuickLookExtensionCatalog.supportedContentTypes(ofExtensionAt: folder.url("Fixture.appex")) == ["net.daringfireball.markdown"])
    }

    @Test func discoveryRunsPluginKitThroughTheProcessRunner() async throws {
        let catalog = QuickLookExtensionCatalog()
        #expect(!catalog.isLoaded)
        await catalog.refresh(using: ProcessRunner())
        #expect(catalog.isLoaded)
    }

    @Test(arguments: [("report.docx", NSAttributedString.DocumentType.officeOpenXML), ("letter.doc", .docFormat)])
    func accessibleTextFallbackForWordDocuments(name: String, type: NSAttributedString.DocumentType) async throws {
        // A11Y-G016: Quick Look renders Word documents in a WebKit-based view that VoiceOver
        // cannot read in-process, so the text is offered in a hidden text area.
        let folder = try TemporaryDirectory()
        let url = folder.url(name)
        let text = NSAttributedString(string: "Accessible body text")
        let data = try text.data(from: NSRange(location: 0, length: text.length), documentAttributes: [.documentType: type])
        try data.write(to: url)
        let item = await PreviewItem.file(url)
        let content = try #require(try await QuickLookPreviewProvider().prepare(item, context: PreviewContext()) as? QuickLookPreviewContent)
        #expect(content.accessibilityText == "Accessible body text")
    }

    @Test(arguments: [("note.rtf", NSAttributedString.DocumentType.rtf), ("text.odt", .openDocument)])
    func readableQuickLookTextGetsNoSecondTextArea(name: String, type: NSAttributedString.DocumentType) async throws {
        // A11Y-G016: RTF and OpenDocument text render in Quick Look's own text view, an
        // AXTextArea with the document text; the fallback would repeat it.
        let folder = try TemporaryDirectory()
        let url = folder.url(name)
        let text = NSAttributedString(string: "Readable body text")
        try text.data(from: NSRange(location: 0, length: text.length), documentAttributes: [.documentType: type]).write(to: url)
        let item = await PreviewItem.file(url)
        let content = try #require(try await QuickLookPreviewProvider().prepare(item, context: PreviewContext()) as? QuickLookPreviewContent)
        #expect(content.accessibilityText == nil)
    }
}

@Suite(.timeLimit(.minutes(3)))
@MainActor
struct QuickLookPreviewViewTests {
    @Test func switchingFiftyTimesLeaksNoQuickLookViews() async throws {
        let folder = try TemporaryDirectory()
        let first = folder.url("a.rtf"), second = folder.url("b.rtf")
        for url in [first, second] {
            let text = NSAttributedString(string: url.lastPathComponent)
            try text.data(from: NSRange(location: 0, length: text.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]).write(to: url)
        }
        let (registry, _, _) = Registries.standard()
        let pane = PreviewPaneViewController(registry: registry, conditions: .testing())
        _ = ViewTesting.window(for: pane)
        let baseline = QuickLookViewCounter.liveCount
        let items = [await PreviewItem.file(first), await PreviewItem.file(second)]
        for index in 0..<50 {
            pane.show(.single(items[index % 2]))
            await pane.waitForRender()
            #expect(pane.contentController is QuickLookPreviewViewController)
        }
        pane.clear()
        await pane.waitForRender()
        for _ in 0..<20 where QuickLookViewCounter.liveCount > baseline {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(QuickLookViewCounter.liveCount <= baseline)
    }

    @Test(arguments: [("report.docx", NSAttributedString.DocumentType.officeOpenXML), ("text.odt", .openDocument), ("note.rtf", .rtf),
                      ("letter.doc", .docFormat)])
    func officeDocumentsRenderInThePaneWithoutOffice(name: String, type: NSAttributedString.DocumentType) async throws {
        // PANE-085: real Word, OpenDocument and RTF fixtures (written by AppKit) render through
        // Quick Look; no Office installation is involved.
        let folder = try TemporaryDirectory()
        let url = folder.url(name)
        let text = NSAttributedString(string: "Quarterly report \(name)")
        try text.data(from: NSRange(location: 0, length: text.length), documentAttributes: [.documentType: type]).write(to: url)
        let (registry, _, _) = Registries.standard()
        let pane = PreviewPaneViewController(registry: registry, conditions: .testing())
        let window = ViewTesting.window(for: pane)
        pane.show(.single(await PreviewItem.file(url)))
        await pane.waitForRender()
        let controller = try #require(pane.contentController as? QuickLookPreviewViewController)
        #expect((controller.previewView?.previewItem as? NSURL) as URL? == url)
        pane.clear()
        withExtendedLifetime(window) {}
    }

    @Test func quickLookViewIsConfiguredWithoutAutoplay() async throws {
        let folder = try TemporaryDirectory()
        let url = folder.url("a.rtf")
        let text = NSAttributedString(string: "x")
        try text.data(from: NSRange(location: 0, length: 1), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]).write(to: url)
        let item = await PreviewItem.file(url)
        let controller = QuickLookPreviewContent(item: item, accessibilityText: "x").makeViewController(context: .standalone(item: item)) as! QuickLookPreviewViewController
        _ = ViewTesting.window(for: controller)
        let view = try #require(controller.previewView)
        #expect(!view.shouldCloseWithWindow)
        #expect(!view.autostarts)
        #expect((view.previewItem as? NSURL) as URL? == url)
        controller.tearDown()
        #expect(controller.previewView == nil)
    }
}
