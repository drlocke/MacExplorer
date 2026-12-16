import AppKit
import ExplorerCore
import ExplorerPreview
import Foundation

/// The shape of a Finder tag dot. With Differentiate Without Colour every colour has its own
/// shape (A11Y-G092): red circle, orange square, yellow triangle, green diamond, blue hexagon,
/// purple star, gray ring.
public nonisolated enum TagDotShape: String, Hashable, Sendable, CaseIterable {
    /// A filled circle (every colour without Differentiate Without Colour).
    case circle
    /// A square.
    case square
    /// A triangle.
    case triangle
    /// A diamond.
    case diamond
    /// A hexagon.
    case hexagon
    /// A five-pointed star.
    case star
    /// A ring.
    case ring

    /// The shape of a colour with Differentiate Without Colour.
    public init(_ color: TagColor) {
        switch color {
        case .red, .none: self = .circle
        case .orange: self = .square
        case .yellow: self = .triangle
        case .green: self = .diamond
        case .blue: self = .hexagon
        case .purple: self = .star
        case .gray: self = .ring
        }
    }

    /// The shape's outline in `rect` (the ring is an even-odd annulus).
    public func path(in rect: CGRect) -> NSBezierPath {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        func polygon(_ points: [CGPoint]) -> NSBezierPath {
            let path = NSBezierPath()
            guard let first = points.first else { return path }
            path.move(to: first)
            for point in points.dropFirst() { path.line(to: point) }
            path.close()
            return path
        }
        func regular(_ sides: Int, rotation: CGFloat) -> [CGPoint] {
            (0..<sides).map { index in
                let angle = rotation + CGFloat(index) * 2 * .pi / CGFloat(sides)
                return CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
            }
        }
        switch self {
        case .circle:
            return NSBezierPath(ovalIn: rect)
        case .square:
            return NSBezierPath(rect: rect.insetBy(dx: radius * 0.12, dy: radius * 0.12))
        case .triangle:
            return polygon(regular(3, rotation: .pi / 2))
        case .diamond:
            return polygon(regular(4, rotation: .pi / 2))
        case .hexagon:
            return polygon(regular(6, rotation: 0))
        case .star:
            let points = (0..<10).map { index -> CGPoint in
                let angle = .pi / 2 + CGFloat(index) * .pi / 5
                let length = index.isMultiple(of: 2) ? radius : radius * 0.45
                return CGPoint(x: center.x + length * cos(angle), y: center.y + length * sin(angle))
            }
            return polygon(points)
        case .ring:
            let path = NSBezierPath(ovalIn: rect)
            path.append(NSBezierPath(ovalIn: rect.insetBy(dx: radius * 0.45, dy: radius * 0.45)))
            path.windingRule = .evenOdd
            return path
        }
    }
}

/// Finder tag dots after an item name (VIEW-210): up to three overlapping dots of the last three
/// coloured tags (ExplorerPreview's `TagDotsLayout`), each with a ring in the window background
/// colour so overlaps stay distinguishable. With Differentiate Without Colour the dots take one
/// shape per colour.
///
/// The view is an accessibility image labelled with the tag names ("Tags: Red, Work"); the
/// tooltip lists the names too (VIEW-146). Hidden when no tag has a colour.
@MainActor
public final class TagDotsView: NSView {
    /// The item's tags in stored order.
    public var tags: [FinderTag] = [] {
        didSet { if tags != oldValue { tagsDidChange() } }
    }

    /// The dot diameter (``Metrics/tagDotDiameter(forFontSize:)`` of the name font).
    public var diameter: CGFloat = 8 {
        didSet { if diameter != oldValue { invalidateIntrinsicContentSize(); needsDisplay = true } }
    }

    /// Draw one shape per colour (Differentiate Without Colour).
    public var differentiatesWithoutColor = false {
        didSet { if differentiatesWithoutColor != oldValue { needsDisplay = true } }
    }

    /// A tag dots view.
    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configure()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    private func configure() {
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        tagsDidChange()
    }

    /// The colours drawn, left to right.
    public var colors: [TagColor] { TagDotsLayout.colors(of: tags) }

    /// The shape drawn for a colour.
    public func shape(for color: TagColor) -> TagDotShape { differentiatesWithoutColor ? TagDotShape(color) : .circle }

    /// The spoken and tooltip text: the tag names ("Tags: Red, Work").
    public static func accessibilityLabel(for tags: [FinderTag]) -> String? {
        let names = tags.map(\.name).filter { !$0.isEmpty }
        guard !names.isEmpty else { return nil }
        return loc("design.tags.label \(names.joined(separator: ", "))")
    }

    public override var intrinsicContentSize: NSSize {
        let size = TagDotsLayout.size(dotCount: colors.count, diameter: diameter)
        return NSSize(width: size.width, height: max(size.height, diameter))
    }

    nonisolated public override var isFlipped: Bool { false }

    public override func draw(_ dirtyRect: NSRect) {
        let shown = colors
        guard !shown.isEmpty else { return }
        let size = TagDotsLayout.size(dotCount: shown.count, diameter: diameter)
        let origin = CGPoint(x: bounds.minX, y: bounds.midY - size.height / 2)
        let ring = max(0.5, diameter * 0.12)
        for (color, frame) in zip(shown, TagDotsLayout.frames(dotCount: shown.count, diameter: diameter)) {
            let rect = frame.offsetBy(dx: origin.x, dy: origin.y)
            let shapeKind = shape(for: color)
            NSColor.windowBackgroundColor.setFill()
            shapeKind.path(in: rect).fill()
            (color.systemColor ?? .systemGray).setFill()
            shapeKind.path(in: rect.insetBy(dx: ring, dy: ring)).fill()
        }
    }

    private func tagsDidChange() {
        let label = Self.accessibilityLabel(for: tags)
        setAccessibilityLabel(label)
        toolTip = label
        isHidden = colors.isEmpty
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }
}
