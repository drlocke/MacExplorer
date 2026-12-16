import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The drop tray (DEV-140): with "Show the drop tray while dragging" (`files.drag.dropTray`,
/// default off), dragging files within 40 pt of the command bar reveals AirDrop, Mail and
/// Messages at the top of the content area; dropping on one shares the files with that service.
/// macOS has no global drop targets, so the tray exists inside MacExplorer windows only. The tray
/// is a drag destination of its own; it hides when the drag leaves it and the zone, or ends.
@MainActor
final class DropTrayView: NSView {
    /// A share target of the tray.
    enum Target: String, CaseIterable, Hashable, Sendable {
        case airDrop, mail, messages

        /// The system sharing service.
        var serviceName: NSSharingService.Name {
            switch self {
            case .airDrop: .sendViaAirDrop
            case .mail: .composeEmail
            case .messages: .composeMessage
            }
        }

        /// The title and accessibility label ("AirDrop", "Mail", "Messages" / „Nachrichten“).
        var title: String {
            switch self {
            case .airDrop: loc("dropTray.airDrop")
            case .mail: loc("dropTray.mail")
            case .messages: loc("dropTray.messages")
            }
        }

        /// The symbol when the service has no image.
        var symbolName: String {
            switch self {
            case .airDrop: "dot.radiowaves.left.and.right"
            case .mail: "envelope"
            case .messages: "message"
            }
        }
    }

    /// The height of the zone below the command bar that reveals the tray.
    static let zoneHeight: CGFloat = 40
    /// The size of one target.
    static let targetSize = NSSize(width: 84, height: 60)

    /// Shares dropped files with a target; returns whether the service took them.
    var onShare: (@MainActor (Target, [URL]) -> Bool)?
    /// The drag left the tray (the controller decides whether the zone still holds it).
    var onDragExited: (@MainActor (any NSDraggingInfo) -> Void)?
    /// The target under the pointer while dragging.
    private(set) var highlightedTarget: Target? {
        didSet { if highlightedTarget != oldValue { needsDisplay = true } }
    }
    private let typography: Typography
    private let palette: Theme.Palette
    /// The accessibility elements of the targets: drop-only buttons labelled with the service.
    private var targetElements: [Target: NSAccessibilityElement] = [:]

    init(typography: Typography, palette: Theme.Palette) {
        self.typography = typography
        self.palette = palette
        super.init(frame: NSRect(origin: .zero, size: Self.preferredSize))
        registerForDraggedTypes([.fileURL])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(loc("dropTray.accessibility.label"))
        for target in Target.allCases {
            let element = NSAccessibilityElement.element(withRole: .button, frame: .zero, label: target.title, parent: self) as? NSAccessibilityElement
                ?? NSAccessibilityElement()
            element.setAccessibilityRole(.button)
            element.setAccessibilityLabel(target.title)
            element.setAccessibilityHelp(loc("dropTray.accessibility.help"))
            element.setAccessibilityFrameInParentSpace(frame(of: target))
            targetElements[target] = element
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    nonisolated override var isFlipped: Bool { true }

    /// The size of the tray.
    static var preferredSize: NSSize {
        NSSize(width: CGFloat(Target.allCases.count) * targetSize.width + 16, height: targetSize.height + 12)
    }

    /// The frame of a target in the tray.
    func frame(of target: Target) -> NSRect {
        guard let index = Target.allCases.firstIndex(of: target) else { return .zero }
        return NSRect(x: 8 + CGFloat(index) * Self.targetSize.width, y: 6, width: Self.targetSize.width, height: Self.targetSize.height)
    }

    /// The target at a point of the tray.
    func target(at point: NSPoint) -> Target? {
        Target.allCases.first { frame(of: $0).contains(point) }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        let plate = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 10, yRadius: 10)
        Theme.opaqueHUD.setFill()
        plate.fill()
        palette.separator.setStroke()
        plate.lineWidth = 1
        plate.stroke()
        let font = typography.font(.secondary)
        for target in Target.allCases {
            let frame = frame(of: target)
            if target == highlightedTarget {
                Theme.dropTargetFill.setFill()
                NSBezierPath(roundedRect: frame.insetBy(dx: 2, dy: 2), xRadius: 8, yRadius: 8).fill()
                Theme.dropTargetBorder.setStroke()
                let ring = NSBezierPath(roundedRect: frame.insetBy(dx: 3, dy: 3), xRadius: 7, yRadius: 7)
                ring.lineWidth = 2
                ring.stroke()
            }
            let side: CGFloat = 26
            let image = NSSharingService(named: target.serviceName)?.image ?? SymbolCatalog.image(target.symbolName, pointSize: side * 0.75)
            image.draw(in: NSRect(x: frame.midX - side / 2, y: frame.minY + 6, width: side, height: side), from: .zero, operation: .sourceOver,
                       fraction: 1, respectFlipped: true, hints: nil)
            let title = NSAttributedString(string: target.title, attributes: [.font: font, .foregroundColor: Theme.primaryText])
            let size = title.size()
            title.draw(at: NSPoint(x: frame.midX - min(size.width, frame.width - 4) / 2, y: frame.maxY - size.height - 4))
        }
    }

    // MARK: Dragging

    private func update(_ info: any NSDraggingInfo) -> NSDragOperation {
        let point = convert(info.draggingLocation, from: nil)
        highlightedTarget = target(at: point)
        return highlightedTarget == nil || DropTargetController.fileURLs(of: info.draggingPasteboard).isEmpty ? [] : .copy
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { update(sender) }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation { update(sender) }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        highlightedTarget = nil
        if let sender { onDragExited?(sender) }
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        target(at: convert(sender.draggingLocation, from: nil)) != nil
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let urls = DropTargetController.fileURLs(of: sender.draggingPasteboard)
        guard let target = target(at: convert(sender.draggingLocation, from: nil)), !urls.isEmpty else { return false }
        highlightedTarget = nil
        return onShare?(target, urls) ?? false
    }

    // MARK: Accessibility

    override func accessibilityChildren() -> [Any]? {
        Target.allCases.compactMap { targetElements[$0] }
    }

    /// The accessibility element of a target (tests).
    func accessibilityElement(of target: Target) -> NSAccessibilityElement? { targetElements[target] }
}

extension DropTargetController {
    /// Shares files with a tray target through the system's sharing service (Mail and Messages
    /// open a new message with the files attached, AirDrop shows its picker).
    static func share(_ target: DropTrayView.Target, urls: [URL]) -> Bool {
        guard let service = NSSharingService(named: target.serviceName), service.canPerform(withItems: urls) else { return false }
        service.perform(withItems: urls)
        return true
    }
}
