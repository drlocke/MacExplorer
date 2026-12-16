import AppKit
import ExplorerCore
import Foundation
import Quartz
import Synchronization
import UniformTypeIdentifiers

/// The content types that installed Quick Look preview extensions declare
/// (`QLSupportedContentTypes`), discovered with `pluginkit` through the injected process runner.
public final class QuickLookExtensionCatalog: Sendable {
    private let types = Mutex<Set<String>>([])
    private let loaded = Mutex(false)

    public init(types: Set<String> = []) {
        self.types.withLock { $0 = types }
        loaded.withLock { $0 = !types.isEmpty }
    }

    /// The discovered content type identifiers.
    public var contentTypes: Set<String> { types.withLock { $0 } }

    /// Whether a discovery ran.
    public var isLoaded: Bool { loaded.withLock { $0 } }

    /// Discovers the preview extensions (`pluginkit -m -A -v -p com.apple.quicklook.preview`).
    public func refresh(using runner: any ProcessRunning) async {
        let request = ProcessRequest(executable: URL(fileURLWithPath: "/usr/bin/pluginkit"),
                                     arguments: ["-m", "-A", "-v", "-p", "com.apple.quicklook.preview"], timeout: .seconds(10))
        guard let result = try? await runner.run(request), result.succeeded else {
            Log.preview.notice("Quick Look extension discovery failed")
            return
        }
        let bundles = Self.extensionPaths(inPluginKitOutput: result.standardOutputText)
        let discovered = await PreviewWork.shared.probe { _ in
            Set(bundles.flatMap { Self.supportedContentTypes(ofExtensionAt: URL(fileURLWithPath: $0)) })
        }
        types.withLock { $0 = discovered }
        loaded.withLock { $0 = true }
    }

    /// The `.appex` paths of `pluginkit -v` output (tab-separated, the path is the last field).
    static func extensionPaths(inPluginKitOutput output: String) -> [String] {
        output.split(separator: "\n").compactMap { line in
            guard let path = line.split(separator: "\t").last.map({ $0.trimmingCharacters(in: .whitespaces) }), path.hasSuffix(".appex") else { return nil }
            return path
        }
    }

    /// `NSExtension.NSExtensionAttributes.QLSupportedContentTypes` of an extension bundle.
    static func supportedContentTypes(ofExtensionAt url: URL) -> [String] {
        let plistURL = url.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let extensionInfo = plist["NSExtension"] as? [String: Any],
              let attributes = extensionInfo["NSExtensionAttributes"] as? [String: Any] else { return [] }
        return attributes["QLSupportedContentTypes"] as? [String] ?? []
    }
}

/// Which types the generic Quick Look renderer takes (PANE-085): Office, iWork, RTF,
/// OpenDocument, contacts and calendars, plus every type of an installed preview extension.
public struct QuickLookSupport: Sendable {
    /// Types Quick Look previews without any extension.
    public static let systemExtensions: Set<String> = [
        "doc", "docx", "docm", "dot", "dotx", "dotm", "xls", "xlsx", "xlsm", "xlsb", "xlt", "xltx", "xltm", "ppt", "pptx", "pptm", "pps",
        "ppsx", "pot", "potx", "pages", "numbers", "key", "rtf", "rtfd", "odt", "ods", "odp", "ott", "sxw", "wordml", "vcf", "ics",
        "usdz", "reality", "usd", "usda", "usdc", "webarchive", "numbers-tef", "pages-tef", "key-tef",
    ]

    static let systemTypes: [UTType] = [.rtf, .rtfd, .flatRTFD, .usdz, .vCard, .calendarEvent, .spreadsheet, .presentation]

    public var catalog: QuickLookExtensionCatalog

    public init(catalog: QuickLookExtensionCatalog = QuickLookExtensionCatalog()) {
        self.catalog = catalog
    }

    /// Whether Quick Look renders the item.
    public func supports(_ item: PreviewItem) -> Bool {
        if Self.systemExtensions.contains(item.fileExtension) { return true }
        if Self.systemTypes.contains(where: { item.conforms(to: $0) }) { return true }
        let identifiers = catalog.contentTypes
        guard !identifiers.isEmpty, let type = item.contentType else { return false }
        if identifiers.contains(type.identifier) { return true }
        return identifiers.contains { identifier in
            guard let declared = UTType(identifier) else { return false }
            return type.conforms(to: declared) && declared != .data && declared != .item && declared != .content
        }
    }
}

/// A file rendered by Quick Look inside the pane (PANE-085).
public struct QuickLookPreviewContent: PreviewContent {
    public let providerID: PreviewProviderID = .quickLook
    public var item: PreviewItem
    /// The document text for VoiceOver when the Quick Look view is not readable (A11Y-G016
    /// fallback: a hidden text area).
    public var accessibilityText: String?

    @MainActor
    public func makeViewController(context: PreviewViewContext) -> PreviewContentViewController {
        QuickLookPreviewViewController(content: self, context: context)
    }
}

/// The generic Quick Look renderer (PANE-085): Word, Excel (sheet tabs), PowerPoint (slide
/// navigation), RTF, Pages, Numbers, Keynote, OpenDocument and every type with an installed
/// preview extension, without Office.
public struct QuickLookPreviewProvider: PreviewProvider {
    public let id: PreviewProviderID = .quickLook
    public let support: QuickLookSupport
    public init(support: QuickLookSupport = QuickLookSupport()) { self.support = support }
    public var displayName: String { loc("preview.previewer.quickLook") }

    /// Formats that get the accessibility fallback: `NSAttributedString` can extract their text
    /// and Quick Look renders them in a view VoiceOver cannot read in-process (A11Y-G016, probed
    /// on macOS 27: Word documents in a WebKit-based view, web archives out of process). RTF and
    /// OpenDocument text render in a readable text view (an AXTextArea with the document text),
    /// so a second text area would only repeat it.
    static let textExtractable: Set<String> = ["rtfd", "doc", "docx", "wordml", "webarchive"]

    public func canPreview(_ item: PreviewItem) -> Bool { support.supports(item) }

    public func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent {
        let url = item.url
        guard Self.textExtractable.contains(item.fileExtension) else { return QuickLookPreviewContent(item: item, accessibilityText: nil) }
        let text = await PreviewWork.shared.probe { _ -> String? in
            guard let attributed = try? NSAttributedString(url: url, options: [:], documentAttributes: nil) else { return nil }
            // Word converters end the text with a paragraph break VoiceOver would read as a blank line.
            let text = String(attributed.string.prefix(200_000)).trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }
        return QuickLookPreviewContent(item: item, accessibilityText: text)
    }
}

/// Counts the live Quick Look views of the pane (PANE-085: switching the selection 50 times
/// leaks no `QLPreviewView`).
public enum QuickLookViewCounter {
    static let live = Atomic<Int>(0)

    /// The number of Quick Look preview views alive.
    public static var liveCount: Int { live.load(ordering: .relaxed) }
}

/// A `QLPreviewView` that counts its instances.
@MainActor
final class CountingQuickLookView: QLPreviewView {
    override init?(frame: NSRect, style: QLPreviewViewStyle) {
        super.init(frame: frame, style: style)
        QuickLookViewCounter.live.add(1, ordering: .relaxed)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        QuickLookViewCounter.live.add(1, ordering: .relaxed)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        QuickLookViewCounter.live.add(1, ordering: .relaxed)
    }

    deinit {
        QuickLookViewCounter.live.subtract(1, ordering: .relaxed)
    }
}

@MainActor
final class QuickLookPreviewViewController: PreviewContentViewController {
    let content: QuickLookPreviewContent
    private(set) var previewView: QLPreviewView?
    private var textElement: NSView?

    init(content: QuickLookPreviewContent, context: PreviewViewContext) {
        self.content = content
        super.init(context: context)
    }

    override func loadView() {
        let container = PreviewContainerView()
        if let preview = CountingQuickLookView(frame: .zero, style: .normal) {
            preview.shouldCloseWithWindow = false
            preview.autostarts = false
            preview.previewItem = content.item.url as NSURL
            container.addSubview(preview)
            preview.pin(to: container)
            previewView = preview
        }
        if let text = content.accessibilityText, !text.isEmpty {
            let element = NSView()
            element.setAccessibilityElement(true)
            element.setAccessibilityRole(.textArea)
            element.setAccessibilityLabel(loc("preview.quickLook.documentText \(content.item.displayName)"))
            element.setAccessibilityValue(text)
            container.addSubview(element)
            element.frame = NSRect(x: 0, y: 0, width: 1, height: 1)
            textElement = element
        }
        view = container
    }

    override var preferredFocusView: NSView? { previewView }

    /// Reloads the item (its content changed on disk).
    func refresh() { previewView?.refreshPreviewItem() }

    override func tearDown() {
        previewView?.previewItem = nil
        previewView?.close()
        previewView?.removeFromSuperview()
        previewView = nil
    }
}
