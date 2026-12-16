import AppKit
import CoreGraphics
import ExplorerCore
import Foundation

/// What a renderer needs besides the item (PANE-082, PANE-099).
public struct PreviewContext: Sendable {
    /// The pane settings.
    public var settings: PreviewSettings
    /// The pane's content size in points; images and thumbnails are decoded for it.
    public var pointSize: CGSize
    /// The backing scale factor of the pane's window.
    public var scale: CGFloat
    /// Remote content may load ([Load Remote Content] for this file, PANE-086).
    public var allowsRemoteContent: Bool
    /// The system state (animated images, Reduce Motion).
    public var conditions: PreviewSystemConditions

    /// A context; sizes are clamped to at least one point and the scale to at least 1.
    public init(
        settings: PreviewSettings = PreviewSettings(), pointSize: CGSize = CGSize(width: 360, height: 480), scale: CGFloat = 2,
        allowsRemoteContent: Bool = false, conditions: PreviewSystemConditions = PreviewSystemConditions()
    ) {
        self.settings = settings
        self.pointSize = CGSize(width: max(1, pointSize.width), height: max(1, pointSize.height))
        self.scale = max(1, scale)
        self.allowsRemoteContent = allowsRemoteContent
        self.conditions = conditions
    }

    /// The longest edge of the pane in pixels (`kCGImageSourceThumbnailMaxPixelSize` = pane size ×
    /// backing scale, PANE-082).
    public var maximumPixelSize: Int { Int((max(pointSize.width, pointSize.height) * scale).rounded(.up)) }
}

/// How a render deviates from the automatic choice.
public struct PreviewRenderOptions: OptionSet, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    /// "Rendered | Source" is on Source: the text renderer shows the file (PANE-091).
    public static let showsSource = PreviewRenderOptions(rawValue: 1 << 0)
    /// [Load Preview]: the network auto-load limit is ignored (PANE-099).
    public static let ignoresSizeLimit = PreviewRenderOptions(rawValue: 1 << 1)
}

/// Why a renderer produced no content.
public enum PreviewError: Error, Sendable, Hashable {
    /// The format is not supported after all (unplayable media, unloadable model).
    case unsupported(PreviewUnsupportedReason)
    /// Reading or decoding failed.
    case failed(ExplorerError)
}

/// A renderer of the preview pane (PANE-082…PANE-093).
///
/// Providers are `Sendable` values: ``prepare(_:context:)`` loads and decodes everything off
/// the main actor (without locking the file, PANE-099) and returns a ``PreviewContent`` that
/// builds its view on the main actor.
public protocol PreviewProvider: Sendable {
    var id: PreviewProviderID { get }
    /// The previewer's name in the error message ("…an error in the %@ previewer.").
    var displayName: String { get }
    /// Whether the renderer is a rich preview that `view.showRichPreviews = off` disables
    /// (PANE-096). Only the image renderer and the thumbnail fallback are not.
    var isRichPreview: Bool { get }
    /// Whether the renderer handles the item. Cheap: no file access beyond metadata.
    func canPreview(_ item: PreviewItem) -> Bool
    /// Whether the item is an active format that is blocked when quarantined (HTML, MHT, web
    /// archives, SVG, Markdown, PANE-095).
    func isActiveContent(_ item: PreviewItem) -> Bool
    /// Loads the content. Throws ``PreviewError``, ``ExplorerError`` or `CancellationError`.
    func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent
}

public extension PreviewProvider {
    var isRichPreview: Bool { true }
    func isActiveContent(_ item: PreviewItem) -> Bool { false }
}

/// The loaded result of a renderer; builds its view on the main actor.
public protocol PreviewContent: Sendable {
    var providerID: PreviewProviderID { get }
    /// The view controller showing the content.
    @MainActor func makeViewController(context: PreviewViewContext) -> PreviewContentViewController
}

/// The actions a preview can ask for; implemented by the pane's host (ChromeUI through the
/// model), all optional for the renderers.
@MainActor
public protocol PreviewPaneDelegate: AnyObject {
    /// [Open], a double-click on an image or media poster: open in the default app (PANE-098).
    func previewPane(_ pane: PreviewPaneViewController, open url: URL)
    /// [Show Original] of an alias or symbolic link (`file.openFileLocation`, PANE-090).
    func previewPane(_ pane: PreviewPaneViewController, revealOriginalOf url: URL)
    /// [Download Now] of a dataless file (PANE-094).
    func previewPane(_ pane: PreviewPaneViewController, download item: PreviewItem)
    /// [Open Privacy Settings] after a TCC denial (PANE-094).
    func previewPaneOpenPrivacySettings(_ pane: PreviewPaneViewController)
    /// [Extract All…] of an archive (PANE-093, `archive.extractAll`).
    func previewPane(_ pane: PreviewPaneViewController, extractAll archiveURL: URL)
    /// ⌘-click on a link or [Open] on a link card: open in the default browser (PANE-086).
    func previewPane(_ pane: PreviewPaneViewController, openExternal url: URL)
    /// ⎋ inside the pane: focus goes back to the item list (PANE-098).
    func previewPaneReturnFocusToItemList(_ pane: PreviewPaneViewController)
}

/// The main-actor environment of a content view: the item, the host's actions and the pane
/// services.
@MainActor
public final class PreviewViewContext {
    /// The previewed item (for links: the target, with ``linkSource`` set).
    public let item: PreviewItem
    /// The alias or link whose target is previewed.
    public let linkSource: PreviewItem?
    /// Reduce Motion and animated images.
    public let conditions: PreviewSystemConditions
    /// The session allow-lists ([Load Remote Content]).
    public let permissions: PreviewSessionPermissions
    /// The pane that hosts the view (weak).
    public private(set) weak var pane: PreviewPaneViewController?
    /// The app text scale (A11Y-G081); the pane updates it live. Content that creates text
    /// later (table cells) styles it with ``PreviewTextScaling/setFont(_:of:factor:)``.
    public internal(set) var textScale: Double
    let rerender: (PreviewRenderOptions) -> Void
    /// The feedback of a context without a pane.
    private let standaloneFeedback: PreviewFeedback

    init(item: PreviewItem, linkSource: PreviewItem?, conditions: PreviewSystemConditions, permissions: PreviewSessionPermissions,
         pane: PreviewPaneViewController?, textScale: Double = 1, feedback: PreviewFeedback = .none,
         rerender: @escaping (PreviewRenderOptions) -> Void) {
        self.item = item
        self.linkSource = linkSource
        self.conditions = conditions
        self.permissions = permissions
        self.pane = pane
        self.textScale = PreviewTextScaling.clamped(textScale)
        self.standaloneFeedback = feedback
        self.rerender = rerender
    }

    /// A context without a pane (tests and standalone views).
    public static func standalone(item: PreviewItem, conditions: PreviewSystemConditions = PreviewSystemConditions(),
                                  permissions: PreviewSessionPermissions = PreviewSessionPermissions(), textScale: Double = 1,
                                  feedback: PreviewFeedback = .none) -> PreviewViewContext {
        PreviewViewContext(item: item, linkSource: nil, conditions: conditions, permissions: permissions, pane: nil, textScale: textScale,
                           feedback: feedback, rerender: { _ in })
    }

    /// The app's announcements and user feedback: the pane's (connected by its host), else the
    /// standalone context's own.
    public var feedback: PreviewFeedback { pane?.feedback ?? standaloneFeedback }

    /// Reports a failed action through the host's user feedback (A11Y-G121: the status-bar
    /// message, its announcement and the alert sound). The content view shows the message too.
    public func reportFailure(_ message: String) {
        feedback.reportFailure(message)
    }

    /// Asks the host to open a file in its default app.
    public func open(_ url: URL) {
        guard let pane else { return }
        pane.delegate?.previewPane(pane, open: url)
    }

    /// Asks the host to open a link in the default browser.
    public func openExternal(_ url: URL) {
        guard let pane else { return }
        pane.delegate?.previewPane(pane, openExternal: url)
    }

    /// Asks the host to reveal the original of a link.
    public func revealOriginal(of url: URL) {
        guard let pane else { return }
        pane.delegate?.previewPane(pane, revealOriginalOf: url)
    }

    /// Asks the host to start [Extract All…].
    public func extractAll(_ archiveURL: URL) {
        guard let pane else { return }
        pane.delegate?.previewPane(pane, extractAll: archiveURL)
    }

    /// Switches between the rendered view and the source text (PANE-091).
    public func showSource(_ showsSource: Bool) {
        rerender(showsSource ? [.showsSource] : [])
    }

    /// Allows remote content for the file for this session and renders again (PANE-086).
    public func loadRemoteContent() {
        permissions.allowRemoteContent(for: item.url)
        rerender([])
    }
}

/// The base class of every content view controller. The pane calls ``tearDown()`` before it
/// replaces the content, so players stop, Quick Look views close and animations end (PANE-085,
/// PANE-087).
@MainActor
public class PreviewContentViewController: NSViewController {
    /// The item and the host's actions.
    public let context: PreviewViewContext

    /// Creates the controller; subclasses build their view in `loadView()`.
    public init(context: PreviewViewContext) {
        self.context = context
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// Releases resources (players, Quick Look views, timers). Called once.
    public func tearDown() {}

    /// The URL of the playing media, if any (MAC-G011).
    public var mediaURL: URL? { nil }

    /// Pauses playback (the Quick Look panel opened on the same item, MAC-G011).
    public func pauseMedia() {}

    /// Space while the pane has focus: plays or pauses media (PANE-087); `false` when the
    /// content has no media.
    public func togglePlayback() -> Bool { false }

    /// The view that receives keyboard focus when the pane is entered (F6, click, PANE-098).
    public var preferredFocusView: NSView? { nil }

    /// Whether the content consumes Space itself (text fields, players).
    public var handlesSpace: Bool { mediaURL != nil }

    // MARK: Text size (A11Y-G081)

    /// The app text scale changed (``PreviewViewContext/textScale``); the labels, buttons and
    /// tables are re-scaled already. Content with its own text (the text preview) re-applies it.
    public func textScaleDidChange() {}

    /// Scales the view's texts to the context's text scale again, after views were added.
    public func rescaleText() {
        guard isViewLoaded else { return }
        PreviewTextScaling.apply(context.textScale, to: view)
    }

    // MARK: Failures (A11Y-G121)

    /// The notice of the last failed action, while it is shown.
    public private(set) var failureNotice: PreviewNoticeView?

    /// Shows why an action failed at the bottom of the content and reports it through the host's
    /// user feedback (status-bar message, announcement and alert sound). The notice stays until
    /// it is closed or the next failure replaces it.
    public func showFailure(_ message: String) {
        context.reportFailure(message)
        guard isViewLoaded else { return }
        let notice = failureNotice ?? {
            let notice = PreviewNoticeView(symbol: "exclamationmark.triangle.fill")
            notice.onClose = { [weak self] in self?.hideFailure() }
            notice.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(notice)
            NSLayoutConstraint.activate([
                notice.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
                notice.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
                notice.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -8),
            ])
            failureNotice = notice
            return notice
        }()
        notice.message = message
        PreviewTextScaling.apply(context.textScale, to: notice)
    }

    /// Removes the failure notice.
    public func hideFailure() {
        failureNotice?.removeFromSuperview()
        failureNotice = nil
    }
}

/// A plain container view that draws nothing and fills its superview.
@MainActor
class PreviewContainerView: NSView {
    nonisolated override var isFlipped: Bool { true }
}

extension NSView {
    /// Pins the view to all edges of `container`.
    @MainActor
    func pin(to container: NSView, insets: NSEdgeInsets = NSEdgeInsets()) {
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: insets.left),
            trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -insets.right),
            topAnchor.constraint(equalTo: container.topAnchor, constant: insets.top),
            bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -insets.bottom),
        ])
    }
}
