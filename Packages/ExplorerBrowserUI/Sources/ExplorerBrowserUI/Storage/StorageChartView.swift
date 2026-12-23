import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// What a ``StorageChartView`` shows.
struct StorageChartContent: Equatable {
    /// The folder shown with its contents.
    var root: StorageChart
    /// The hues of the items of the folder, by path.
    var slots: [String: Int]
    /// The folder's display name.
    var title: String
    /// Whether the centre leads to the enclosing folder.
    var canGoUp: Bool
}

/// The disk space chart (DEV-206): the folder in the centre, its contents as rings around it. A
/// click on a folder goes into it, a click on the centre back up; the segment under the pointer is
/// named in the centre and highlighted together with its row in the list. The list offers the same
/// with the keyboard; for VoiceOver the centre and the items of the first ring are buttons.
@MainActor
final class StorageChartView: NSView {
    /// The content shown.
    private(set) var content: StorageChartContent?
    /// The segments drawn, inner rings first.
    private(set) var segments: [StorageChartSegment] = []
    /// The path highlighted by the pointer in the chart or in the list.
    private(set) var highlightedPath: String?
    /// The typography of the text scale.
    var typography = Typography() {
        didSet { if typography != oldValue { needsDisplay = true } }
    }
    /// The colours of the contrast settings.
    var palette = Theme.Palette() {
        didSet { if palette != oldValue { needsDisplay = true } }
    }
    /// Formats sizes with the user's units.
    var sizeText: (Int64) -> String = { SizeFormatter().string(fromByteCount: $0) }

    /// A segment was clicked.
    var onOpen: (@MainActor (StorageChartSegment) -> Void)?
    /// A segment was clicked with the secondary button.
    var onMenu: (@MainActor (StorageChartSegment, NSEvent) -> Void)?
    /// The centre was clicked.
    var onGoUp: (@MainActor () -> Void)?
    /// The pointer moved to another item (`nil`: to none).
    var onHighlight: (@MainActor (String?) -> Void)?

    private var trackingArea: NSTrackingArea?
    private var elements: [NSAccessibilityElement] = []
    /// The space around the chart.
    static let margin: CGFloat = 16

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityIdentifier("storage.chart")
        setAccessibilityLabel(loc("storage.chart.accessibility"))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    /// Shows new content.
    func apply(_ content: StorageChartContent) {
        guard content != self.content else { return }
        if content.root.entry.path != self.content?.root.entry.path { highlightedPath = nil }
        self.content = content
        segments = StorageChartLayout.segments(of: content.root, slots: content.slots)
        rebuildElements()
        needsDisplay = true
    }

    /// Highlights the segment of a row of the list.
    func highlight(_ path: String?) {
        guard path != highlightedPath else { return }
        highlightedPath = path
        needsDisplay = true
    }

    // MARK: Geometry

    var center: CGPoint { CGPoint(x: bounds.midX, y: bounds.midY) }
    var radius: CGFloat { max(0, min(bounds.width, bounds.height) / 2 - Self.margin) }

    private func hit(_ event: NSEvent) -> StorageChartLayout.Hit {
        let point = convert(event.locationInWindow, from: nil)
        return StorageChartLayout.hit(CGPoint(x: point.x - center.x, y: point.y - center.y), radius: radius, in: segments)
    }

    /// The outline of a segment.
    func path(of segment: StorageChartSegment) -> NSBezierPath {
        let inner = CGFloat(StorageChartLayout.ringEdges[segment.ring]) * radius
        let outer = CGFloat(StorageChartLayout.ringEdges[segment.ring + 1]) * radius
        let path = NSBezierPath()
        if segment.end - segment.start > 0.9999 {
            path.appendArc(withCenter: center, radius: outer, startAngle: 0, endAngle: 360)
            path.close()
            path.move(to: CGPoint(x: center.x + inner, y: center.y))
            path.appendArc(withCenter: center, radius: inner, startAngle: 0, endAngle: 360)
            path.close()
            path.windingRule = .evenOdd
            return path
        }
        let start = 90 - segment.start * 360, end = 90 - segment.end * 360
        path.appendArc(withCenter: center, radius: outer, startAngle: start, endAngle: end, clockwise: true)
        path.appendArc(withCenter: center, radius: inner, startAngle: end, endAngle: start, clockwise: false)
        path.close()
        return path
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        Theme.contentBackground.setFill()
        bounds.fill()
        palette.separator.setFill()
        // The line to the list: on the trailing edge beside it, on the bottom above it.
        if let items = (superview as? BrowserContainerView)?.itemArea, items.minX <= 0 {
            NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
        } else {
            NSRect(x: userInterfaceLayoutDirection == .rightToLeft ? 0 : bounds.maxX - 1, y: 0, width: 1, height: bounds.height).fill()
        }
        guard let content, radius > 0 else { return }
        if segments.isEmpty {
            StorageChartPalette.color(slot: nil, ring: StorageChartPalette.ringCount - 1).setFill()
            path(of: StorageChartSegment(node: content.root, ring: 0, start: 0, end: 1, slot: nil)).fill()
        }
        let highlighted = highlightedPath.flatMap { path in segments.firstIndex { $0.node.entry.path == path && $0.node.entry.kind != .rest } }
        for (index, segment) in segments.enumerated() {
            let outline = path(of: segment)
            StorageChartPalette.color(slot: segment.slot, ring: segment.ring).setFill()
            outline.fill()
            if index == highlighted {
                Theme.primaryText.withAlphaComponent(0.22).setFill()
                outline.fill()
            }
            Theme.contentBackground.setStroke()
            outline.lineWidth = 1.5
            outline.stroke()
        }
        drawCenter(content, highlighted: highlighted.map { segments[$0] })
    }

    /// The lines of the centre: name, size, and the share or the way up.
    func centerLines(_ content: StorageChartContent, highlighted: StorageChartSegment?) -> [String] {
        let entry = highlighted?.node.entry ?? content.root.entry
        var lines = [highlighted.map { displayName(of: $0) } ?? content.title, sizeText(entry.allocatedSize)]
        if highlighted != nil {
            lines.append(Self.percent(entry.allocatedSize, of: content.root.entry.allocatedSize))
        } else if content.canGoUp {
            lines.append(loc("storage.chart.up"))
        }
        return lines
    }

    private func drawCenter(_ content: StorageChartContent, highlighted: StorageChartSegment?) {
        let lines = centerLines(content, highlighted: highlighted)
        let width = CGFloat(StorageChartLayout.ringEdges[0]) * radius * 1.7
        // A small chart (one half of a split tab) keeps the whole size readable: the text shrinks.
        let sizeWidth = NSAttributedString(string: lines[1], attributes: [.font: NSFont.systemFont(ofSize: typography.pointSize(.body) * 1.55, weight: .semibold)]).size().width
        let size = typography.pointSize(.body) * min(1, max(0.6, width / max(1, ceil(sizeWidth) + 4)))
        let secondary = palette.secondaryText
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingMiddle
        let fonts = [NSFont.systemFont(ofSize: (size * 0.92).rounded()), NSFont.systemFont(ofSize: (size * 1.55).rounded(), weight: .semibold),
                     NSFont.systemFont(ofSize: (size * 0.92).rounded())]
        let texts = zip(lines, fonts).enumerated().map { index, line in
            NSAttributedString(string: line.0, attributes: [
                .font: line.1, .foregroundColor: index == 1 ? Theme.primaryText : secondary, .paragraphStyle: paragraph,
            ])
        }
        let heights = texts.map { ceil($0.size().height) }
        var y = center.y + heights.reduce(0, +) / 2
        for (text, height) in zip(texts, heights) {
            y -= height
            text.draw(with: NSRect(x: center.x - width / 2, y: y, width: width, height: height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
    }

    private func displayName(of segment: StorageChartSegment) -> String {
        segment.node.entry.kind == .rest ? loc("storage.chart.rest") : segment.node.entry.name
    }

    /// "45%" / „45 %“; less than one percent says so.
    static func percent(_ size: Int64, of total: Int64) -> String {
        let share = total > 0 ? Double(size) / Double(total) : 0
        let style = FloatingPointFormatStyle<Double>.Percent(locale: LocalizationOverride.formattingLocale).precision(.fractionLength(0))
        return share > 0 && share < 0.01 ? "< " + 0.01.formatted(style) : share.formatted(style)
    }

    // MARK: Pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        let hit = hit(event)
        var path: String?
        if case .segment(let index) = hit, segments[index].node.entry.kind != .rest { path = segments[index].node.entry.path }
        (isActionable(hit) ? NSCursor.pointingHand : NSCursor.arrow).set()
        guard path != highlightedPath else { return }
        highlight(path)
        onHighlight?(path)
    }

    override func mouseExited(with event: NSEvent) {
        NSCursor.arrow.set()
        guard highlightedPath != nil else { return }
        highlight(nil)
        onHighlight?(nil)
    }

    private func isActionable(_ hit: StorageChartLayout.Hit) -> Bool {
        switch hit {
        case .center: content?.canGoUp ?? false
        case .segment(let index): segments[index].node.entry.kind != .rest
        case .nothing: false
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { false }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        perform(hit(event))
    }

    override func rightMouseDown(with event: NSEvent) {
        guard case .segment(let index) = hit(event), segments[index].node.entry.kind != .rest else { return }
        onMenu?(segments[index], event)
    }

    /// Does what a click does.
    func perform(_ hit: StorageChartLayout.Hit) {
        guard isActionable(hit) else { return }
        switch hit {
        case .center: onGoUp?()
        case .segment(let index): onOpen?(segments[index])
        case .nothing: break
        }
    }

    // MARK: Accessibility

    private func rebuildElements() {
        guard let content else { return }
        let total = content.root.entry.allocatedSize
        var elements: [NSAccessibilityElement] = []
        let center = StorageChartElement(label: [content.title, sizeText(total)].joined(separator: ", "), role: content.canGoUp ? .button : .staticText) { [weak self] in
            self?.perform(.center)
        }
        if content.canGoUp { center.setAccessibilityHelp(loc("storage.chart.up.help")) }
        elements.append(center)
        for (index, segment) in segments.enumerated() where segment.ring == 0 {
            let entry = segment.node.entry
            let label = [displayName(of: segment), sizeText(entry.allocatedSize), Self.percent(entry.allocatedSize, of: total)].joined(separator: ", ")
            elements.append(StorageChartElement(label: label, role: entry.kind == .rest ? .staticText : .button) { [weak self] in
                self?.perform(.segment(index))
            })
        }
        self.elements = elements
        updateElementFrames()
    }

    private func updateElementFrames() {
        let hole = CGFloat(StorageChartLayout.ringEdges[0]) * radius
        let inner = segments.enumerated().filter { $0.element.ring == 0 }
        for (index, element) in elements.enumerated() {
            element.setAccessibilityParent(self)
            let frame = index == 0 ? NSRect(x: center.x - hole, y: center.y - hole, width: hole * 2, height: hole * 2)
                : (inner.indices.contains(index - 1) ? path(of: inner[index - 1].element).bounds : .zero)
            element.setAccessibilityFrameInParentSpace(frame)
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
        updateElementFrames()
    }

    override func accessibilityChildren() -> [Any]? { elements }
}

/// The centre or a segment of the chart for VoiceOver.
private nonisolated final class StorageChartElement: NSAccessibilityElement, @unchecked Sendable {
    private let press: @MainActor @Sendable () -> Void
    private let isButton: Bool

    @MainActor
    init(label: String, role: NSAccessibility.Role, press: @escaping @MainActor @Sendable () -> Void) {
        self.press = press
        isButton = role == .button
        super.init()
        setAccessibilityElement(true)
        setAccessibilityLabel(label)
        setAccessibilityRole(role)
    }

    override func accessibilityPerformPress() -> Bool {
        guard isButton else { return false }
        let press = self.press
        MainActor.assumeIsolated { press() }
        return true
    }
}
