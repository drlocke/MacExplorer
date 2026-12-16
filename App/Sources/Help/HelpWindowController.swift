import AppKit
import ExplorerCore
import Foundation
import WebKit

/// Help ▸ MacExplorer Help (MAC-G084, CMD-043, CMD-356): one help window that shows the bundled
/// HTML pages of the app's language (English for languages without help). An anchor (the
/// "search-syntax" link of the search options, context help buttons) opens the page of that
/// topic at the anchor. Links to other pages stay in the window; web links open in the default
/// browser. The window is an ordinary document-style window: ⌘W closes it, ⌘[ and ⌘] go back
/// and forward, ⌘F finds on the page. After every page load the generated parts (menu paths,
/// chords, the ribbon mapping and the shortcut reference) are filled from the command catalog
/// (``HelpGeneratedContent``).
final class HelpWindowController: NSWindowController, WKNavigationDelegate {
    /// The pages shown.
    let library: HelpLibrary
    /// The generated parts of the pages (`nil` = the pages' static text).
    var generatedContent: (() -> HelpGeneratedContent?)?
    /// Called after a loaded page was filled (tests await it).
    var onPageFilled: ((URL?) -> Void)?
    /// The URL requested last (tests read it; the web view loads it asynchronously).
    private(set) var requestedURL: URL?
    /// The language of the pages shown.
    private(set) var language: String
    /// Whether the window frame is autosaved (the running app only).
    var autosavesFrame = false {
        didSet { if autosavesFrame { window?.setFrameAutosaveName("MacExplorerHelp") } }
    }

    private var webView: WKWebView?
    private let emptyState = NSTextField(wrappingLabelWithString: "")

    /// A help window over a library.
    init(library: HelpLibrary = .bundled) {
        self.library = library
        language = HelpLibrary.currentLanguage
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 640),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
        window.minSize = NSSize(width: 480, height: 360)
        window.isReleasedWhenClosed = false
        window.identifier = NSUserInterfaceItemIdentifier("help.window")
        window.tabbingMode = .disallowed
        super.init(window: window)
        window.title = loc("help.window.title")
        window.setAccessibilityLabel(loc("help.window.title"))
        emptyState.alignment = .center
        emptyState.textColor = .secondaryLabelColor
        emptyState.stringValue = loc("help.missing")
        emptyState.translatesAutoresizingMaskIntoConstraints = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// Shows the help at a topic anchor (`nil` = the start page) and brings the window front.
    func show(anchor: String?) {
        language = HelpLibrary.currentLanguage
        window?.title = loc("help.window.title")
        let url = library.url(forAnchor: anchor, language: language)
        requestedURL = url
        guard let url else {
            showEmptyState()
            return
        }
        load(url)
        present()
    }

    /// Resolves the page of an anchor without showing the window (tests of the routing).
    func prepare(anchor: String?) {
        language = HelpLibrary.currentLanguage
        requestedURL = library.url(forAnchor: anchor, language: language)
    }

    /// Shows a topic of the index.
    func show(_ topic: HelpLibrary.Topic) {
        language = HelpLibrary.currentLanguage
        let url = library.url(for: topic, language: language)
        requestedURL = url
        guard let url else {
            showEmptyState()
            return
        }
        load(url)
        present()
    }

    private func present() {
        guard let window else { return }
        if !window.isVisible, !autosavesFrame || !window.setFrameUsingName("MacExplorerHelp") { window.center() }
        window.makeKeyAndOrderFront(nil)
    }

    /// The web view showing the pages (`nil` before the first page).
    var contentView: WKWebView? { webView }

    /// Loads a URL without bringing the window front (tests of the generated content).
    func loadWithoutShowing(_ url: URL) {
        requestedURL = url
        load(url)
    }

    private func load(_ url: URL) {
        let view = webView ?? makeWebView()
        if let current = view.url, current.path == url.path, current.fragment != url.fragment {
            // Same page: jump to the anchor without reloading.
            let anchor = (url.fragment ?? "").replacingOccurrences(of: "'", with: "\\'")
            view.evaluateJavaScript("location.hash = '\(anchor)'") { _, _ in }
            return
        }
        view.loadFileURL(url, allowingReadAccessTo: library.root)
    }

    private func makeWebView() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: window?.contentView?.bounds ?? .zero, configuration: configuration)
        view.navigationDelegate = self
        view.allowsBackForwardNavigationGestures = true
        view.setAccessibilityIdentifier("help.content")
        window?.contentView = view
        webView = view
        return view
    }

    private func showEmptyState() {
        let container = NSView()
        container.addSubview(emptyState)
        NSLayoutConstraint.activate([
            emptyState.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            emptyState.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            emptyState.widthAnchor.constraint(lessThanOrEqualTo: container.widthAnchor, constant: -40),
        ])
        window?.contentView = container
        webView = nil
        present()
    }

    // MARK: Navigation

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        fillGeneratedContent(in: webView)
    }

    /// Fills the generated parts of the shown page.
    private func fillGeneratedContent(in webView: WKWebView) {
        guard let content = generatedContent?(), let script = HelpGeneratedContent.fillScript(content) else {
            onPageFilled?(webView.url)
            return
        }
        webView.evaluateJavaScript(script) { [weak self, weak webView] _, error in
            MainActor.assumeIsolated {
                if let error { Log.app.error("Filling the help page failed: \(ExplorerError.logDescription(of: error), privacy: .public)") }
                self?.onPageFilled?(webView?.url)
            }
        }
    }

    @objc func goBack(_ sender: Any?) { webView?.goBack() }
    @objc func goForward(_ sender: Any?) { webView?.goForward() }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { return decisionHandler(.cancel) }
        if url.isFileURL {
            // Pages of the bundle only.
            let root = library.root.standardizedFileURL.path
            decisionHandler(url.standardizedFileURL.path.hasPrefix(root) ? .allow : .cancel)
            return
        }
        if ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") {
            NSWorkspace.shared.open(url)
        }
        decisionHandler(.cancel)
    }
}

/// The Help menu's search field (MAC-G084): besides the menu commands macOS finds, the topics of
/// the bundled help's index in the app's language; choosing one opens its page.
final class HelpSearchHandler: NSObject, NSUserInterfaceItemSearching {
    /// The help library.
    let library: HelpLibrary
    /// Opens a chosen topic.
    private let open: (HelpLibrary.Topic) -> Void

    /// A handler over a library.
    init(library: HelpLibrary, open: @escaping (HelpLibrary.Topic) -> Void) {
        self.library = library
        self.open = open
    }

    /// Registers the handler with the application (once per process).
    func register(in application: NSApplication = .shared) {
        application.registerUserInterfaceItemSearchHandler(self)
    }

    /// Removes the handler (tests).
    func unregister(from application: NSApplication = .shared) {
        application.unregisterUserInterfaceItemSearchHandler(self)
    }

    func searchForItems(withSearch searchString: String, resultLimit: Int, matchedItemHandler handleMatchedItems: @escaping ([Any]) -> Void) {
        handleMatchedItems(library.search(searchString, language: HelpLibrary.currentLanguage, limit: resultLimit).map(HelpTopicItem.init))
    }

    func localizedTitles(forItem item: Any) -> [String] {
        guard let item = item as? HelpTopicItem else { return [] }
        return [item.topic.title]
    }

    func performAction(forItem item: Any) {
        guard let item = item as? HelpTopicItem else { return }
        open(item.topic)
    }

    func showAllHelpTopics(forSearch searchString: String) {
        guard let first = library.search(searchString, language: HelpLibrary.currentLanguage, limit: 1).first else {
            if let start = library.topics(language: HelpLibrary.currentLanguage).first { open(start) }
            return
        }
        open(first)
    }
}

/// A topic as an item of the Help menu search (an Objective-C object).
final class HelpTopicItem: NSObject {
    /// The topic.
    let topic: HelpLibrary.Topic

    init(_ topic: HelpLibrary.Topic) {
        self.topic = topic
    }
}
