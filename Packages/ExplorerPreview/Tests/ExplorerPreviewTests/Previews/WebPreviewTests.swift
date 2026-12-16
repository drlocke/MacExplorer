import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
import WebKit
@testable import ExplorerPreview

/// PANE-086: HTML, MHT and web archives with scripts off and remote loads blocked.
@Suite(.timeLimit(.minutes(3)))
struct WebPreviewTests {
    @Test func ruleListBlocksRemoteAndForeignFileLoads() throws {
        let json = WebContentRules.ruleList(allowingFolder: URL(fileURLWithPath: "/tmp/My Folder"))
        let rules = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: [String: String]]])
        let filters = rules.compactMap { $0["trigger"]?["url-filter"] }
        #expect(filters.contains("^https?://"))
        #expect(filters.contains("^file:"))
        #expect(rules.last?["action"]?["type"] == "ignore-previous-rules")
        #expect(filters.last?.hasPrefix("^file:///tmp/My Folder/") == true || filters.last?.contains("My") == true)
    }

    @Test func remoteReferencesAreDetected() {
        #expect(WebContentRules.referencesRemoteContent("<img src=\"https://x\">"))
        #expect(WebContentRules.referencesRemoteContent("<SCRIPT>1</SCRIPT>"))
        #expect(!WebContentRules.referencesRemoteContent("<p>local</p><img src=\"a.png\">"))
    }

    @Test func htmlIsAnActiveFormat() {
        let item = PreviewItem(url: URL(fileURLWithPath: "/tmp/a.html"))
        #expect(WebPreviewProvider().canPreview(item))
        #expect(WebPreviewProvider().isActiveContent(item))
        #expect(MarkdownPreviewProvider().isActiveContent(PreviewItem(url: URL(fileURLWithPath: "/tmp/a.md"))))
        #expect(SVGPreviewProvider().isActiveContent(PreviewItem(url: URL(fileURLWithPath: "/tmp/a.svg"))))
        #expect(WebPreviewProvider().canPreview(PreviewItem(url: URL(fileURLWithPath: "/tmp/a.mht"))))
        #expect(WebPreviewProvider().canPreview(PreviewItem(url: URL(fileURLWithPath: "/tmp/a.webarchive"))))
    }

    static let mht = """
    From: <Saved by a browser>
    Subject: Page
    MIME-Version: 1.0
    Content-Type: multipart/related; type="text/html"; boundary="----=_NextPart_000"

    ------=_NextPart_000
    Content-Type: text/html; charset="utf-8"
    Content-Transfer-Encoding: quoted-printable
    Content-Location: https://example.com/page.html

    <html><body><p>Gr=C3=BC=C3=9Fe</p><img src=3D"https://example.com/logo.png"></body></html>
    ------=_NextPart_000
    Content-Type: image/png
    Content-Transfer-Encoding: base64
    Content-Location: https://example.com/logo.png

    iVBORw0KGgo=
    ------=_NextPart_000--
    """

    @Test func mhtBecomesAWebArchiveWithLocalResources() throws {
        let data = Data(Self.mht.replacingOccurrences(of: "\n", with: "\r\n").utf8)
        let archive = try WebArchiveBuilder.archive(fromMHT: data, baseURL: URL(fileURLWithPath: "/tmp/page.mht"))
        let plist = try #require(try PropertyListSerialization.propertyList(from: archive, format: nil) as? [String: Any])
        let main = try #require(plist["WebMainResource"] as? [String: Any])
        let html = String(decoding: main["WebResourceData"] as? Data ?? Data(), as: UTF8.self)
        #expect(html.contains("Grüße"))
        #expect(!html.contains("https://example.com/logo.png"))
        #expect(html.contains(WebArchiveBuilder.resourceScheme))
        let resources = try #require(plist["WebSubresources"] as? [[String: Any]])
        #expect(resources.count == 1)
        #expect(resources.first?["WebResourceMIMEType"] as? String == "image/png")
        #expect((resources.first?["WebResourceData"] as? Data)?.starts(with: [0x89, 0x50, 0x4E, 0x47]) == true)
    }

    @Test func webArchivesAreSanitized() throws {
        let original: [String: Any] = [
            "WebMainResource": ["WebResourceURL": "https://example.com/", "WebResourceMIMEType": "text/html",
                                "WebResourceData": Data("<img src=\"https://example.com/a.png\">".utf8)],
            "WebSubresources": [["WebResourceURL": "https://example.com/a.png", "WebResourceMIMEType": "image/png", "WebResourceData": Data([1, 2])]],
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: original, format: .binary, options: 0)
        let sanitized = try WebArchiveBuilder.sanitizedArchive(data)
        let plist = try #require(try PropertyListSerialization.propertyList(from: sanitized, format: nil) as? [String: Any])
        let html = String(decoding: (plist["WebMainResource"] as? [String: Any])?["WebResourceData"] as? Data ?? Data(), as: UTF8.self)
        #expect(html.contains("x-preview-resource:/0/a.png"))
        #expect(throws: (any Error).self) { try WebArchiveBuilder.sanitizedArchive(Data("junk".utf8)) }
    }

    @Test func htmlProviderReportsTheBanner() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("page.html", contents: "<script>1</script><img src=\"https://example.com/x.png\">")
        let item = await PreviewItem.file(url)
        let content = try #require(try await WebPreviewProvider().prepare(item, context: PreviewContext()) as? WebPreviewContent)
        #expect(content.showsBlockedBanner)
        #expect(content.document == .file(url))
        #expect(content.readAccessFolder.standardizedFileURL == folder.url.standardizedFileURL)
        let local = try folder.createFile("local.html", contents: "<p>hi</p>")
        let localContent = try #require(try await WebPreviewProvider().prepare(await PreviewItem.file(local), context: PreviewContext()) as? WebPreviewContent)
        #expect(!localContent.showsBlockedBanner)
    }
}

/// The web view: no scripts, no network, no navigation (PANE-086).
@MainActor
@Suite(.timeLimit(.minutes(3)), .serialized)
struct WebPreviewViewTests {
    static func load(_ content: WebPreviewContent, item: PreviewItem) async throws -> WebPreviewViewController {
        let controller = content.makeViewController(context: .standalone(item: item)) as! WebPreviewViewController
        _ = ViewTesting.window(for: controller)
        var loaded = false
        controller.whenLoaded { loaded = true }
        try await eventuallyOnMain(timeout: .seconds(20), "web view finished loading") { loaded }
        return controller
    }

    @Test func scriptsDoNotRunAndNothingIsFetched() async throws {
        let http = try LocalHTTPServer()
        let port = try await http.start()
        defer { http.stop() }
        let folder = try TemporaryDirectory()
        let html = "<html><head><title>original</title></head><body><script>document.title = 'ran';</script>"
            + "<img src=\"http://127.0.0.1:\(port)/remote.gif\"><p>Body</p></body></html>"
        let url = try folder.createFile("page.html", contents: html)
        let item = await PreviewItem.file(url)
        let content = try #require(try await WebPreviewProvider().prepare(item, context: PreviewContext()) as? WebPreviewContent)
        let controller = try await Self.load(content, item: item)
        try await Task.sleep(for: .milliseconds(500))
        #expect(controller.webView.title == "original")
        #expect(http.hits == 0)
        #expect(controller.banner != nil)
        #expect(controller.webView.configuration.defaultWebpagePreferences.allowsContentJavaScript == false)

        // [Load Remote Content] loads the image (JavaScript stays off).
        let remote = try #require(try await WebPreviewProvider().prepare(item, context: PreviewContext(allowsRemoteContent: true)) as? WebPreviewContent)
        let remoteController = try await Self.load(remote, item: item)
        try await eventuallyOnMain(timeout: .seconds(10)) { http.hits > 0 }
        #expect(remoteController.webView.title == "original")
        #expect(remoteController.banner == nil)
    }

    @Test func linkClicksDoNotNavigateButCommandClickOpensTheBrowser() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("links.html", contents: "<a id=\"l\" href=\"https://example.com/\">x</a>")
        let item = await PreviewItem.file(url)
        let content = try #require(try await WebPreviewProvider().prepare(item, context: PreviewContext()) as? WebPreviewContent)
        let (registry, _, _) = Registries.standard()
        let pane = PreviewPaneViewController(registry: registry, conditions: .testing())
        let delegate = RecordingPaneDelegate()
        pane.delegate = delegate
        _ = ViewTesting.window(for: pane)
        pane.show(.single(item))
        await pane.waitForRender()
        let controller = try #require(pane.contentController as? WebPreviewViewController)
        await withCheckedContinuation { continuation in controller.whenLoaded { continuation.resume() } }
        let plain = FakeNavigationAction(url: URL(string: "https://example.com/")!, type: .linkActivated, modifiers: [])
        var decision: WKNavigationActionPolicy?
        controller.webView(controller.webView, decidePolicyFor: plain) { decision = $0 }
        #expect(decision == .cancel)
        #expect(delegate.external.isEmpty)
        let command = FakeNavigationAction(url: URL(string: "https://example.com/")!, type: .linkActivated, modifiers: .command)
        controller.webView(controller.webView, decidePolicyFor: command) { decision = $0 }
        #expect(decision == .cancel)
        #expect(delegate.external == [URL(string: "https://example.com/")!])
        #expect(content.document == .file(url))
    }

    @Test func webArchivesAndMHTRender() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("page.mht", contents: WebPreviewTests.mht.replacingOccurrences(of: "\n", with: "\r\n"))
        let item = await PreviewItem.file(url)
        let content = try #require(try await WebPreviewProvider().prepare(item, context: PreviewContext()) as? WebPreviewContent)
        guard case .webArchive = content.document else { Issue.record("expected a web archive"); return }
        let controller = try await Self.load(content, item: item)
        #expect(controller.didFinishLoading)
    }
}

/// A navigation action for policy tests.
final class FakeNavigationAction: WKNavigationAction {
    private let fakeRequest: URLRequest
    private let fakeType: WKNavigationType
    private let fakeModifiers: NSEvent.ModifierFlags

    init(url: URL, type: WKNavigationType, modifiers: NSEvent.ModifierFlags) {
        fakeRequest = URLRequest(url: url)
        fakeType = type
        fakeModifiers = modifiers
        super.init()
    }

    override var request: URLRequest { fakeRequest }
    override var navigationType: WKNavigationType { fakeType }
    override var modifierFlags: NSEvent.ModifierFlags { fakeModifiers }
    override var targetFrame: WKFrameInfo? { nil }
}
