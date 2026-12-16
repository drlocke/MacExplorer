import AppKit
import Foundation

/// The transient balloon below a name field that explains refused characters (OPS-086, the
/// Windows "A file name can't contain any of the following characters" tooltip balloon).
///
/// It never takes focus and closes on the next valid key (``close()`` from the field) or when
/// editing ends; it has no time limit unless ``closesAutomatically`` is set (A11Y-G026: nothing
/// that explains an error disappears on its own). It posts a VoiceOver announcement with the
/// same text. Its fade follows the system popover behaviour (and Reduce Motion).
@MainActor
public final class ValidationBalloon {
    /// How long the balloon stays open when ``closesAutomatically`` is on.
    public var displayDuration: Duration = .seconds(5)

    /// Whether the balloon closes by itself after ``displayDuration`` (off by default,
    /// A11Y-G026; the Windows balloon's 5 s timeout is opt-in).
    public var closesAutomatically = false

    /// The message shown, `nil` while closed.
    public private(set) var message: String?

    /// Whether the balloon is open.
    public var isShown: Bool { message != nil }

    /// The text size of the message (A11Y-G081, A11Y-G083): the body size of the app's text
    /// scale, wrapping to a width that grows with it. An open balloon follows a change.
    public var typography = Typography() {
        didSet {
            guard typography != oldValue, let popover, let controller = popover.contentViewController as? BalloonViewController else { return }
            controller.apply(typography)
            popover.contentSize = controller.view.fittingSize
        }
    }

    /// Posts the VoiceOver announcement (tests replace it).
    public var announce: @MainActor (String) -> Void = { message in
        guard let element = NSApp?.keyWindow ?? NSApp?.mainWindow else { return }
        NSAccessibility.post(element: element, notification: .announcementRequested, userInfo: [
            .announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    private var popover: NSPopover?
    private var closeTask: Task<Void, Never>?

    /// The label of the balloon's message, once the balloon was shown (tests).
    var messageLabel: NSTextField? { (popover?.contentViewController as? BalloonViewController)?.label }

    /// A balloon.
    public init() {}

    /// Shows `message` below `view` (replacing an open balloon); with ``closesAutomatically``
    /// the timer of ``displayDuration`` starts.
    public func show(_ message: String, below view: NSView) {
        self.message = message
        announce(message)
        closeTask?.cancel()
        closeTask = nil
        if closesAutomatically {
            let duration = displayDuration
            closeTask = Task { [weak self] in
                try? await Task.sleep(for: duration)
                guard !Task.isCancelled else { return }
                self?.close()
            }
        }
        guard view.window != nil else { return }
        let popover = popover ?? makePopover()
        if let controller = popover.contentViewController as? BalloonViewController {
            controller.label.stringValue = message
            controller.apply(typography)
            popover.contentSize = controller.view.fittingSize
        }
        if !popover.isShown {
            popover.show(relativeTo: view.bounds, of: view, preferredEdge: view.isFlipped ? .maxY : .minY)
        }
    }

    /// Closes the balloon.
    public func close() {
        closeTask?.cancel()
        closeTask = nil
        message = nil
        popover?.performClose(nil)
    }

    private func makePopover() -> NSPopover {
        let popover = NSPopover()
        popover.behavior = .applicationDefined
        popover.contentViewController = BalloonViewController()
        self.popover = popover
        return popover
    }
}

/// The balloon content: a wrapping label with the message.
@MainActor
final class BalloonViewController: NSViewController {
    let label = NSTextField(wrappingLabelWithString: "")

    /// The widest the message wraps to at 100 % (it grows with the text size).
    static let textWidth: CGFloat = 280

    /// The text size of the message.
    private(set) var typography = Typography()

    /// Gives the message the body font of a text scale and its wrapping width.
    func apply(_ typography: Typography) {
        self.typography = typography
        label.font = typography.font(.body)
        label.preferredMaxLayoutWidth = (Self.textWidth * max(1, CGFloat(typography.scale))).rounded()
        label.invalidateIntrinsicContentSize()
    }

    override func loadView() {
        apply(typography)
        label.textColor = .labelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView()
        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 8),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -8),
        ])
        view = container
    }
}
