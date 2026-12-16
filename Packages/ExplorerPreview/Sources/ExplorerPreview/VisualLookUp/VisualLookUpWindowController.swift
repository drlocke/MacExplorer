import AppKit
import ExplorerCore
import Foundation
import ImageIO
import VisionKit

/// The outcome of analysing one image for Visual Look Up (DEV-131).
@MainActor
public struct ImageLookUpResult {
    /// Whether the image has Look Up subjects (landmarks, plants, animals, art, …).
    public var hasLookUpSubjects: Bool
    /// The VisionKit analysis the overlay shows; `nil` from analyzers without VisionKit (tests).
    public var analysis: ImageAnalysis?

    public init(hasLookUpSubjects: Bool, analysis: ImageAnalysis? = nil) {
        self.hasLookUpSubjects = hasLookUpSubjects
        self.analysis = analysis
    }
}

/// The image analysis behind Visual Look Up; production: ``VisionKitImageLookUp``, tests
/// inject a fake.
@MainActor
public protocol ImageLookUpAnalyzing: AnyObject {
    /// Whether this Mac supports image analysis.
    var isSupported: Bool { get }
    /// Analyses an upright image for Look Up subjects (and text, for Live Text in the viewer).
    func analyze(_ image: CGImage) async throws -> ImageLookUpResult
}

/// VisionKit's `ImageAnalyzer` with `.visualLookUp` and `.text` (DEV-131). Apple servers find
/// the results; the viewer shows the privacy note.
///
/// ExplorerSystem's `VisualLookUpService` takes its analysis from here through the app
/// (``hasResults(for:)`` matches its `VisualLookUpAnalyzing` requirement), because ExplorerSystem
/// must not link VisionKit (INSIGHTS: VisionKit loads ContactsUI).
@MainActor
public final class VisionKitImageLookUp: ImageLookUpAnalyzing {
    private let analyzer = ImageAnalyzer()

    public init() {}

    public var isSupported: Bool { ImageAnalyzer.isSupported }

    public func analyze(_ image: CGImage) async throws -> ImageLookUpResult {
        let configuration = ImageAnalyzer.Configuration([.visualLookUp, .text])
        let analysis = try await analyzer.analyze(image, orientation: .up, configuration: configuration)
        return ImageLookUpResult(hasLookUpSubjects: analysis.hasResults(for: .visualLookUp), analysis: analysis)
    }

    /// Whether the image at `url` has Look Up subjects (the command's availability check).
    public func hasResults(for url: URL) async throws -> Bool {
        guard isSupported else { return false }
        let image = try await VisualLookUpImageLoader.load(url)
        return try await analyze(image).hasLookUpSubjects
    }
}

/// Decodes the image to analyse: upright (EXIF orientation applied) and at most 4096 pixels on
/// its long edge, off the main thread with the dataless policy off.
enum VisualLookUpImageLoader {
    static let maximumPixelSize = 4096

    static func load(_ url: URL) async throws -> CGImage {
        try await PreviewWork.shared.run { _ in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                  CGImageSourceGetCount(source) > 0 else { throw ExplorerError(.unsupported, url: url) }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: maximumPixelSize,
                kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true,
            ]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                throw ExplorerError(.corrupt, url: url)
            }
            return image
        }
    }
}

/// The content view of the viewer: ⎋ closes the window.
@MainActor
final class VisualLookUpContentView: NSView {
    var onCancel: (() -> Void)?

    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// MacExplorer's image viewer for `image.visualLookUp` (DEV-131): the image with VisionKit's
/// Look Up overlay (subjects highlighted, clicking one shows Apple's results). Without
/// subjects it says "No results found for this image." and, when the host supplies a web
/// search, offers [Search the Web…], which uploads nothing before the explicit consent "This
/// uploads the image to the search engine.".
@MainActor
public final class VisualLookUpWindowController: NSWindowController, NSWindowDelegate {
    /// What the viewer shows.
    public enum Phase: Equatable, Sendable {
        /// The image is decoded and analysed.
        case analyzing
        /// The overlay shows the subjects.
        case results
        /// Nothing was recognized.
        case noResults
        /// This Mac does not support image analysis.
        case unsupported
        /// The image could not be read or analysed.
        case failed
    }

    /// Asks for the consent before the image is uploaded; `true` = upload.
    public typealias ConsentHandler = @MainActor (_ message: String, _ window: NSWindow?) async -> Bool

    /// The image.
    public let imageURL: URL
    /// The phase (tests, VoiceOver).
    public private(set) var phase: Phase = .analyzing
    /// The last outcome announced (tests).
    public private(set) var lastAnnouncement: String?
    /// Called after the window closed.
    public var onClose: (() -> Void)?
    /// The app's announcements (A11Y-G020): the outcome of the analysis is announced through the
    /// host's `AnnouncementCenter`, never posted directly.
    public var feedback: PreviewFeedback
    /// The app text scale (A11Y-G081); the host sets `TextScale.factor` and updates it live.
    public var textScale: Double = 1 {
        didSet {
            // Assigning inside didSet does not call the observer again.
            textScale = PreviewTextScaling.clamped(textScale)
            if textScale != oldValue, let content = window?.contentView { PreviewTextScaling.apply(textScale, to: content) }
        }
    }

    private let analyzer: any ImageLookUpAnalyzing
    private let webSearch: (@MainActor (URL) -> Void)?
    private let consent: ConsentHandler
    private let contentView = VisualLookUpContentView()
    let imageView = NSImageView()
    let overlayView = ImageAnalysisOverlayView()
    let statusField = PreviewUI.label("", font: .systemFont(ofSize: NSFont.systemFontSize), color: .secondaryLabelColor, lines: 2)
    let privacyField = PreviewUI.label("", font: .systemFont(ofSize: NSFont.smallSystemFontSize), color: .tertiaryLabelColor, lines: 2)
    private(set) var searchWebButton: ClosureButton?
    private let spinner = NSProgressIndicator()
    private var analysisTask: Task<Void, Never>?

    /// - Parameters:
    ///   - imageURL: the image to look up.
    ///   - analyzer: the analysis (production ``VisionKitImageLookUp``).
    ///   - webSearch: the reverse-image search the host performs after the consent; `nil`
    ///     hides [Search the Web…].
    ///   - consent: asks before the upload (default: a sheet with [Search the Web] and [Cancel]).
    ///   - feedback: the app's announcements (the host's `AnnouncementCenter`).
    ///   - textScale: the app text scale (`TextScale.factor`).
    public init(imageURL: URL, analyzer: any ImageLookUpAnalyzing, webSearch: (@MainActor (URL) -> Void)? = nil,
                consent: ConsentHandler? = nil, feedback: PreviewFeedback = .none, textScale: Double = 1) {
        self.imageURL = imageURL
        self.analyzer = analyzer
        self.webSearch = webSearch
        self.consent = consent ?? VisualLookUpWindowController.askForConsent
        self.feedback = feedback
        self.textScale = PreviewTextScaling.clamped(textScale)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 600), styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 360, height: 300)
        window.title = FileManager.default.displayName(atPath: imageURL.path(percentEncoded: false))
        window.subtitle = loc("preview.lookUp.title")
        window.tabbingMode = .disallowed
        super.init(window: window)
        window.delegate = self
        buildContent()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    isolated deinit {
        analysisTask?.cancel()
    }

    private func buildContent() {
        guard let window else { return }
        contentView.onCancel = { [weak self] in self?.close() }
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.imageAlignment = .alignCenter
        imageView.setAccessibilityLabel(window.title)
        imageView.setAccessibilityRole(.image)
        overlayView.trackingImageView = imageView
        overlayView.preferredInteractionTypes = [.visualLookUp]
        overlayView.autoresizingMask = [.width, .height]
        imageView.addSubview(overlayView)

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        privacyField.stringValue = loc("preview.lookUp.privacyNote")
        statusField.setAccessibilityRole(.staticText)
        let bottom = NSStackView(views: [spinner, statusField, PreviewUI.spacer()])
        bottom.orientation = .horizontal
        bottom.alignment = .centerY
        bottom.spacing = 8
        if webSearch != nil {
            let button = PreviewUI.button(loc("preview.lookUp.searchWeb")) { [weak self] in
                guard let self else { return }
                Task { await self.searchTheWeb() }
            }
            button.isHidden = true
            bottom.addArrangedSubview(button)
            searchWebButton = button
        }
        let footer = NSStackView(views: [bottom, privacyField])
        footer.orientation = .vertical
        footer.alignment = .leading
        footer.spacing = 4
        footer.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 10, right: 12)
        for view in [imageView, footer] {
            view.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(view)
        }
        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: contentView.topAnchor),
            imageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            imageView.bottomAnchor.constraint(equalTo: footer.topAnchor),
            footer.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            bottom.widthAnchor.constraint(equalTo: footer.widthAnchor, constant: -24),
        ])
        imageView.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        window.contentView = contentView
        window.initialFirstResponder = imageView
        apply(.analyzing)
        PreviewTextScaling.apply(textScale, to: contentView)
    }

    // MARK: - Showing

    /// Shows the window and starts the analysis.
    public func present() {
        showWindow(nil)
        window?.center()
        start()
    }

    /// Starts decoding and analysing the image (idempotent while it runs).
    public func start() {
        guard analysisTask == nil else { return }
        analysisTask = Task { [weak self] in await self?.analyze() }
    }

    /// Waits until the analysis finished (tests).
    public func waitForAnalysis() async {
        start()
        await analysisTask?.value
    }

    private func analyze() async {
        guard analyzer.isSupported else {
            apply(.unsupported)
            return
        }
        apply(.analyzing)
        do {
            let image = try await VisualLookUpImageLoader.load(imageURL)
            guard !Task.isCancelled else { return }
            imageView.image = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
            let result = try await analyzer.analyze(image)
            guard !Task.isCancelled else { return }
            overlayView.analysis = result.analysis
            overlayView.selectableItemsHighlighted = result.hasLookUpSubjects
            apply(result.hasLookUpSubjects ? .results : .noResults)
        } catch {
            if Task.isCancelled { return }
            Log.preview.error("Visual Look Up failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
            apply(.failed)
        }
    }

    private func apply(_ newPhase: Phase) {
        phase = newPhase
        switch newPhase {
        case .analyzing:
            spinner.startAnimation(nil)
            statusField.stringValue = loc("preview.lookUp.analyzing")
        case .results:
            spinner.stopAnimation(nil)
            statusField.stringValue = loc("preview.lookUp.results")
        case .noResults:
            spinner.stopAnimation(nil)
            statusField.stringValue = loc("preview.lookUp.noResults")
        case .unsupported:
            spinner.stopAnimation(nil)
            statusField.stringValue = loc("preview.lookUp.unsupported")
        case .failed:
            spinner.stopAnimation(nil)
            statusField.stringValue = loc("preview.lookUp.failed")
        }
        searchWebButton?.isHidden = !(newPhase == .noResults || newPhase == .failed)
        statusField.setAccessibilityLabel(statusField.stringValue)
        if newPhase != .analyzing {
            // The outcome is announced once (VoiceOver users do not see the highlights).
            lastAnnouncement = statusField.stringValue
            feedback.announce(statusField.stringValue, .medium)
        }
    }

    // MARK: - Web search fallback

    /// [Search the Web…]: asks for the consent first; nothing is uploaded without it.
    /// Returns whether the search ran.
    @discardableResult
    public func searchTheWeb() async -> Bool {
        guard let webSearch else { return false }
        guard await consent(loc("preview.lookUp.webSearchConsent"), window) else { return false }
        webSearch(imageURL)
        return true
    }

    /// The default consent: a sheet with the upload warning, [Search the Web] and [Cancel]
    /// (Cancel is the default, so ↩ never uploads by accident).
    static func askForConsent(_ message: String, _ window: NSWindow?) async -> Bool {
        let alert = NSAlert()
        alert.messageText = loc("preview.lookUp.searchWeb.title")
        alert.informativeText = message
        alert.alertStyle = .informational
        alert.addButton(withTitle: loc("preview.lookUp.cancel"))
        let upload = alert.addButton(withTitle: loc("preview.lookUp.searchWeb.confirm"))
        upload.keyEquivalent = ""
        alert.buttons.first?.keyEquivalent = "\r"
        guard let window, window.isVisible else { return alert.runModal() == .alertSecondButtonReturn }
        return await withCheckedContinuation { continuation in
            alert.beginSheetModal(for: window) { response in
                continuation.resume(returning: response == .alertSecondButtonReturn)
            }
        }
    }

    // MARK: - NSWindowDelegate

    public func windowWillClose(_ notification: Notification) {
        analysisTask?.cancel()
        onClose?()
    }
}
