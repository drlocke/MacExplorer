import AppKit
import ExplorerCore
import Foundation
import UniformTypeIdentifiers
import WebKit

/// The content rules of every web preview (PANE-086): every `http(s)`, `ws(s)` and `file:`
/// request is blocked except files inside the previewed file's folder.
public enum WebContentRules {
    /// The rule list JSON for a folder.
    public static func ruleList(allowingFolder folder: URL) -> String {
        let path = folder.standardizedFileURL.path
        let prefix = "file://" + (path.hasSuffix("/") ? path : path + "/")
        let escaped = NSRegularExpression.escapedPattern(for: prefix)
            .replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return """
        [{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}},\
        {"trigger":{"url-filter":"^wss?://"},"action":{"type":"block"}},\
        {"trigger":{"url-filter":"^ftp://"},"action":{"type":"block"}},\
        {"trigger":{"url-filter":"^file:"},"action":{"type":"block"}},\
        {"trigger":{"url-filter":"^\(escaped)"},"action":{"type":"ignore-previous-rules"}}]
        """
    }

    /// Whether HTML text references remote content or contains scripts (the banner of PANE-086).
    public static func referencesRemoteContent(_ html: String) -> Bool {
        let lower = html.lowercased()
        return lower.contains("http://") || lower.contains("https://") || lower.contains("<script") || lower.contains("//cdn")
    }

    @MainActor private static var compiled: [String: WKContentRuleList] = [:]

    /// The store of compiled rule lists: a temporary folder, never the user's Library.
    @MainActor static let store: WKContentRuleListStore? = {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MacExplorer/WebContentRules", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return WKContentRuleListStore(url: url)
    }()

    /// The compiled rule list for a folder (cached for the session).
    @MainActor
    static func compiledRuleList(allowingFolder folder: URL) async -> WKContentRuleList? {
        let key = folder.standardizedFileURL.path
        if let cached = compiled[key] { return cached }
        guard let store else { return nil }
        let identifier = "preview-" + String(UInt(bitPattern: key.hashValue), radix: 16)
        do {
            let list = try await store.compileContentRuleList(forIdentifier: identifier, encodedContentRuleList: ruleList(allowingFolder: folder))
            if let list { compiled[key] = list }
            return list
        } catch {
            Log.preview.error("Compiling the preview content rules failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
            return nil
        }
    }
}

/// A document for the sandboxed web view (HTML, web archives, MHT, Markdown, SVG, mail bodies).
public struct WebPreviewContent: PreviewContent {
    public enum Document: Sendable, Hashable {
        /// A local file loaded with read access to its folder.
        case file(URL)
        /// HTML text with a base URL (Markdown, plain-text mail bodies).
        case html(String, baseURL: URL)
        /// A web archive (`.webarchive`, converted MHT, mails with inline images).
        case webArchive(Data, baseURL: URL)
    }

    public var providerID: PreviewProviderID
    public var item: PreviewItem
    public var document: Document
    /// The folder the document may read local files from.
    public var readAccessFolder: URL
    /// [Load Remote Content] was chosen for this file (PANE-086).
    public var allowsRemoteContent: Bool
    /// Whether the banner "Remote content and scripts are blocked…" is shown.
    public var showsBlockedBanner: Bool
    /// Whether the "Rendered | Source" control appears (Markdown, SVG, PANE-091).
    public var offersSourceToggle: Bool

    public init(providerID: PreviewProviderID, item: PreviewItem, document: Document, readAccessFolder: URL, allowsRemoteContent: Bool,
                showsBlockedBanner: Bool, offersSourceToggle: Bool = false) {
        self.providerID = providerID
        self.item = item
        self.document = document
        self.readAccessFolder = readAccessFolder
        self.allowsRemoteContent = allowsRemoteContent
        self.showsBlockedBanner = showsBlockedBanner
        self.offersSourceToggle = offersSourceToggle
    }

    @MainActor
    public func makeViewController(context: PreviewViewContext) -> PreviewContentViewController {
        WebPreviewViewController(content: self, context: context)
    }
}

/// `.htm`, `.html`, `.xhtml`, `.webarchive`, `.mht`/`.mhtml` with scripts off and remote loads
/// blocked (PANE-086); an active format for the quarantine rule (PANE-095).
public struct WebPreviewProvider: PreviewProvider {
    public let id: PreviewProviderID = .web
    public init() {}
    public var displayName: String { loc("preview.previewer.web") }

    static let htmlExtensions: Set<String> = ["htm", "html", "xhtml", "shtml"]
    static let mhtExtensions: Set<String> = ["mht", "mhtml"]

    public func canPreview(_ item: PreviewItem) -> Bool {
        let ext = item.fileExtension
        return Self.htmlExtensions.contains(ext) || Self.mhtExtensions.contains(ext) || ext == "webarchive"
            || item.conforms(to: .html) || item.conforms(to: .webArchive)
    }

    public func isActiveContent(_ item: PreviewItem) -> Bool { true }

    public func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent {
        let url = item.url
        let folder = url.deletingLastPathComponent()
        let remote = context.allowsRemoteContent
        let ext = item.fileExtension
        if Self.mhtExtensions.contains(ext) || ext == "webarchive" || item.conforms(to: .webArchive) {
            let isMHT = Self.mhtExtensions.contains(ext)
            let archive = try await PreviewWork.shared.run { flag -> (Data, Bool) in
                let data = try FileProbe.readAll(of: url, maximumLength: 256 * 1024 * 1024, cancellation: flag)
                let converted = isMHT ? try WebArchiveBuilder.archive(fromMHT: data, baseURL: url) : try WebArchiveBuilder.sanitizedArchive(data)
                let text = String(decoding: data.prefix(2 * 1024 * 1024), as: UTF8.self)
                return (converted, WebContentRules.referencesRemoteContent(text))
            }
            return WebPreviewContent(providerID: id, item: item, document: .webArchive(archive.0, baseURL: folder), readAccessFolder: folder,
                                     allowsRemoteContent: remote, showsBlockedBanner: !remote && archive.1)
        }
        let referencesRemote = try await PreviewWork.shared.run { flag -> Bool in
            let data = try FileProbe.readPrefix(of: url, maximumLength: 2 * 1024 * 1024, cancellation: flag)
            return WebContentRules.referencesRemoteContent(String(decoding: data, as: UTF8.self))
        }
        return WebPreviewContent(providerID: id, item: item, document: .file(url), readAccessFolder: folder, allowsRemoteContent: remote,
                                 showsBlockedBanner: !remote && referencesRemote)
    }
}

/// Markdown rendered by the own renderer into the sandboxed web view (PANE-091); an active
/// format for the quarantine rule (PANE-095).
public struct MarkdownPreviewProvider: PreviewProvider {
    public let id: PreviewProviderID = .markdown
    public init() {}
    public var displayName: String { loc("preview.previewer.markdown") }

    public func canPreview(_ item: PreviewItem) -> Bool {
        ["md", "markdown", "mdown", "mkd", "mkdn", "mdwn"].contains(item.fileExtension) || item.contentType?.identifier == "net.daringfireball.markdown"
    }

    public func isActiveContent(_ item: PreviewItem) -> Bool { true }

    public func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent {
        let url = item.url
        let title = item.displayName
        let limit = context.settings.textByteLimit
        let html = try await PreviewWork.shared.run { flag -> String in
            let data = try FileProbe.readPrefix(of: url, maximumLength: limit, cancellation: flag)
            let text = TextDecoder.decode(data, isTruncated: true)?.text ?? String(decoding: data, as: UTF8.self)
            return MarkdownRenderer.document(text, title: title)
        }
        let remote = context.allowsRemoteContent
        let folder = url.deletingLastPathComponent()
        return WebPreviewContent(providerID: id, item: item, document: .html(html, baseURL: folder), readAccessFolder: folder,
                                 allowsRemoteContent: remote, showsBlockedBanner: !remote && WebContentRules.referencesRemoteContent(html),
                                 offersSourceToggle: true)
    }
}

/// SVG with scripts off (PANE-091); an active format for the quarantine rule (PANE-095).
public struct SVGPreviewProvider: PreviewProvider {
    public let id: PreviewProviderID = .svg
    public init() {}
    public var displayName: String { loc("preview.previewer.svg") }

    public func canPreview(_ item: PreviewItem) -> Bool { item.fileExtension == "svg" || item.fileExtension == "svgz" || item.conforms(to: .svg) }

    public func isActiveContent(_ item: PreviewItem) -> Bool { true }

    public func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent {
        let url = item.url
        let remote = context.allowsRemoteContent
        let referencesRemote = try await PreviewWork.shared.run { flag -> Bool in
            let data = try FileProbe.readPrefix(of: url, maximumLength: 2 * 1024 * 1024, cancellation: flag)
            return WebContentRules.referencesRemoteContent(String(decoding: data, as: UTF8.self).replacingOccurrences(of: "http://www.w3.org", with: ""))
        }
        return WebPreviewContent(providerID: id, item: item, document: .file(url), readAccessFolder: url.deletingLastPathComponent(),
                                 allowsRemoteContent: remote, showsBlockedBanner: !remote && referencesRemote, offersSourceToggle: true)
    }
}

// MARK: - View

/// The sandboxed web view: no JavaScript, no navigation, remote loads blocked by content rules.
@MainActor
final class WebPreviewViewController: PreviewContentViewController, WKNavigationDelegate, WKUIDelegate {
    let content: WebPreviewContent
    private(set) var webView: WKWebView!
    private(set) var banner: PreviewBannerView?
    private(set) var loadButton: ClosureButton?
    private(set) var sourceControl: ClosureSegmentedControl?
    private(set) var didFinishLoading = false
    private(set) var blockedNavigations = 0
    private var loadTask: Task<Void, Never>?
    private var initialNavigation: WKNavigation?
    private var loadCompletions: [@MainActor () -> Void] = []

    init(content: WebPreviewContent, context: PreviewViewContext) {
        self.content = content
        super.init(context: context)
    }

    static func makeConfiguration() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.preferences.isElementFullscreenEnabled = false
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        configuration.suppressesIncrementalRendering = false
        return configuration
    }

    override func loadView() {
        let web = WKWebView(frame: .zero, configuration: Self.makeConfiguration())
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = false
        web.allowsLinkPreview = false
        web.setAccessibilityLabel(loc("preview.web.accessibility \(content.item.displayName)"))
        webView = web
        var top: [NSView] = []
        var barViews: [NSView] = []
        if content.offersSourceToggle {
            let control = ClosureSegmentedControl(labels: [loc("preview.structured.rendered"), loc("preview.structured.source")], selected: 0) { [weak self] index in
                self?.context.showSource(index == 1)
            }
            control.setAccessibilityLabel(loc("preview.structured.renderedOrSource"))
            sourceControl = control
            barViews += [control, PreviewUI.spacer()]
            top.append(PreviewUI.bar(barViews))
        }
        if content.showsBlockedBanner {
            let button = PreviewUI.button(loc("preview.web.loadRemoteContent")) { [weak self] in self?.context.loadRemoteContent() }
            loadButton = button
            let banner = PreviewBannerView(symbol: "shield.lefthalf.filled", message: loc("preview.web.blocked"), buttons: [button])
            self.banner = banner
            top.append(banner)
        }
        view = PreviewUI.column(top, content: web)
        loadTask = Task { [weak self] in await self?.load() }
    }

    override var preferredFocusView: NSView? { webView }

    override func tearDown() {
        loadTask?.cancel()
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView?.uiDelegate = nil
    }

    /// Calls `completion` once the document finished loading (tests).
    func whenLoaded(_ completion: @escaping @MainActor () -> Void) {
        if didFinishLoading { completion() } else { loadCompletions.append(completion) }
    }

    private func load() async {
        if !content.allowsRemoteContent {
            guard let rules = await WebContentRules.compiledRuleList(allowingFolder: content.readAccessFolder) else {
                // Without rules nothing may load: fail closed.
                Log.preview.error("Web preview not loaded: content rules unavailable")
                webView.loadHTMLString("", baseURL: nil)
                return
            }
            webView.configuration.userContentController.add(rules)
        }
        guard !Task.isCancelled else { return }
        switch content.document {
        case .file(let url):
            initialNavigation = webView.loadFileURL(url, allowingReadAccessTo: content.readAccessFolder)
        case .html(let html, let baseURL):
            initialNavigation = webView.loadHTMLString(html, baseURL: baseURL)
        case .webArchive(let data, let baseURL):
            initialNavigation = webView.load(data, mimeType: "application/x-webarchive", characterEncodingName: "utf-8", baseURL: baseURL)
        }
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        if navigationAction.navigationType == .linkActivated {
            blockedNavigations += 1
            if navigationAction.modifierFlags.contains(.command), let url = navigationAction.request.url, ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") {
                context.openExternal(url)
            }
            decisionHandler(.cancel)
            return
        }
        guard navigationAction.targetFrame?.isMainFrame ?? false else {
            decisionHandler(navigationAction.targetFrame == nil ? .cancel : .allow)
            return
        }
        if didFinishLoading, !isSameDocument(navigationAction.request.url) {
            blockedNavigations += 1
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    private func isSameDocument(_ url: URL?) -> Bool {
        guard let url, let current = webView.url else { return false }
        var lhs = URLComponents(url: url, resolvingAgainstBaseURL: false)
        var rhs = URLComponents(url: current, resolvingAgainstBaseURL: false)
        lhs?.fragment = nil
        rhs?.fragment = nil
        return lhs?.url == rhs?.url
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finishLoading() }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        Log.preview.debug("Web preview navigation failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
        finishLoading()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        Log.preview.debug("Web preview load failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
        finishLoading()
    }

    private func finishLoading() {
        didFinishLoading = true
        let completions = loadCompletions
        loadCompletions.removeAll()
        for completion in completions { completion() }
    }

    // MARK: WKUIDelegate

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        blockedNavigations += 1
        return nil
    }
}
