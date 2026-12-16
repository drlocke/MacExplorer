import AppKit
import CoreGraphics
import ExplorerCore
import Foundation

extension TagColor {
    /// The system colour of a Finder tag colour (the same colours Finder uses); `nil` for
    /// `.none`, which has no dot.
    public var systemColor: NSColor? {
        switch self {
        case .none: nil
        case .gray: .systemGray
        case .green: .systemGreen
        case .purple: .systemPurple
        case .blue: .systemBlue
        case .yellow: .systemYellow
        case .red: .systemRed
        case .orange: .systemOrange
        }
    }
}

/// The geometry of Finder tag dots (VIEW-210): up to three overlapping coloured dots, the later
/// ones on top. ``IconService/tagDots(_:diameter:scale:appearance:)`` renders them for surfaces
/// that composite bitmaps (tab icons, menus, drag images); ExplorerDesign's `TagDotsView` uses
/// the same layout for live views.
public enum TagDotsLayout {
    /// The most dots shown.
    public static let maximumDots = 3
    /// The horizontal distance between dot centres as a fraction of the diameter.
    public static let overlap: CGFloat = 0.55

    /// The colours shown for tags: the colours of the last three coloured tags in tag order,
    /// each colour once. Colourless tags have no dot.
    public static func colors(of tags: [FinderTag]) -> [TagColor] {
        var result: [TagColor] = []
        for tag in tags.reversed() where tag.color != .none && !result.contains(tag.color) {
            result.insert(tag.color, at: 0)
            if result.count == maximumDots { break }
        }
        return result
    }

    /// The size of a strip of `count` dots.
    public static func size(dotCount count: Int, diameter: CGFloat) -> CGSize {
        guard count > 0 else { return .zero }
        let shown = CGFloat(min(count, maximumDots))
        return CGSize(width: diameter + (shown - 1) * diameter * overlap, height: diameter)
    }

    /// The dot rectangles from left to right (non-flipped coordinates).
    public static func frames(dotCount count: Int, diameter: CGFloat) -> [CGRect] {
        (0..<min(max(0, count), maximumDots)).map { index in
            CGRect(x: CGFloat(index) * diameter * overlap, y: 0, width: diameter, height: diameter)
        }
    }

    /// The spoken description ("Red and Blue" / „Rot und Blau“), `nil` without dots.
    public static func accessibilityDescription(of colors: [TagColor]) -> String? {
        let names = colors.compactMap { TagMatcher.colorName(for: $0) }
        return names.isEmpty ? nil : names.formatted(.list(type: .and).locale(LocalizationOverride.formattingLocale))
    }
}

/// A rendered strip of tag dots.
public struct TagDotsImage: Sendable, Hashable {
    /// The bitmap (size × scale pixels).
    public var cgImage: CGImage
    /// The size in points.
    public var size: CGSize
    /// The backing scale the bitmap was rendered for.
    public var scale: CGFloat
    /// The colours of the dots, left to right.
    public var colors: [TagColor]

    /// Wraps a rendered strip.
    public init(cgImage: CGImage, size: CGSize, scale: CGFloat, colors: [TagColor]) {
        self.cgImage = cgImage
        self.size = size
        self.scale = scale
        self.colors = colors
    }

    /// An `NSImage` of the strip's point size.
    public func makeNSImage() -> NSImage { NSImage(cgImage: cgImage, size: size) }

    /// The memory cost (bytes per row × height).
    public var cost: Int { cgImage.bytesPerRow * cgImage.height }

    public static func == (lhs: TagDotsImage, rhs: TagDotsImage) -> Bool {
        lhs.cgImage === rhs.cgImage && lhs.size == rhs.size && lhs.scale == rhs.scale && lhs.colors == rhs.colors
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(cgImage))
        hasher.combine(colors)
    }
}

extension IconRenderer {
    /// Draws the dots with a ring in the window background colour, so overlapping dots stay
    /// distinguishable (also with Increase Contrast).
    static func renderTagDots(_ colors: [TagColor], diameter: CGFloat, scale: CGFloat, appearance: IconAppearance) -> CGImage? {
        let shown = Array(colors.filter { $0 != .none }.prefix(TagDotsLayout.maximumDots))
        guard !shown.isEmpty else { return nil }
        let size = TagDotsLayout.size(dotCount: shown.count, diameter: diameter)
        let width = max(1, Int((size.width * scale).rounded(.up)))
        let height = max(1, Int((size.height * scale).rounded(.up)))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        withAppKit(context, appearance: appearance) {
            let ring = max(0.5, diameter * 0.12)
            for (color, frame) in zip(shown, TagDotsLayout.frames(dotCount: shown.count, diameter: diameter)) {
                NSColor.windowBackgroundColor.setFill()
                NSBezierPath(ovalIn: frame).fill()
                (color.systemColor ?? .systemGray).setFill()
                NSBezierPath(ovalIn: frame.insetBy(dx: ring, dy: ring)).fill()
            }
        }
        return context.makeImage()
    }
}
