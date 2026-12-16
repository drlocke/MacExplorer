import AppKit
import CoreGraphics
import ExplorerCore
import Foundation

/// Draws icons and badges into bitmaps off the main thread.
///
/// `NSImage` drawing into a private bitmap context is thread-safe; the drawing appearance is
/// set for the current thread with `performAsCurrentDrawingAppearance`.
enum IconRenderer {
    static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    /// A transparent bitmap context of `pointSize` × `scale` pixels whose CTM is scaled, so
    /// drawing happens in points.
    static func makeContext(pointSize: CGFloat, scale: CGFloat) -> CGContext? {
        let pixels = max(1, Int((pointSize * scale).rounded()))
        guard let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: CGFloat(pixels) / pointSize, y: CGFloat(pixels) / pointSize)
        context.interpolationQuality = .high
        return context
    }

    /// Runs AppKit drawing into a Core Graphics context with an appearance.
    static func withAppKit(_ context: CGContext, appearance: IconAppearance, _ body: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        appearance.nsAppearance.performAsCurrentDrawingAppearance(body)
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Renders an `NSImage` (a system icon) at a point size with badges.
    static func render(_ image: NSImage, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance, badges: [IconBadge]) -> CGImage? {
        guard let context = makeContext(pointSize: pointSize, scale: scale) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: pointSize, height: pointSize)
        withAppKit(context, appearance: appearance) {
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            for badge in badges { drawBadge(badge, in: IconBadgeLayout.frame(for: badge.position, in: rect), appearance: appearance) }
        }
        return context.makeImage()
    }

    /// Renders a `CGImage` (for example a thumbnail) with badges.
    static func render(_ base: CGImage, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance, badges: [IconBadge]) -> CGImage? {
        guard let context = makeContext(pointSize: pointSize, scale: scale) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: pointSize, height: pointSize)
        context.draw(base, in: aspectFit(CGSize(width: base.width, height: base.height), in: rect))
        withAppKit(context, appearance: appearance) {
            for badge in badges { drawBadge(badge, in: IconBadgeLayout.frame(for: badge.position, in: rect), appearance: appearance) }
        }
        return context.makeImage()
    }

    /// Renders one badge on its own (item views lay it over icons and thumbnails).
    static func renderBadge(_ badge: IconBadge, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) -> CGImage? {
        guard let context = makeContext(pointSize: pointSize, scale: scale) else { return nil }
        withAppKit(context, appearance: appearance) {
            drawBadge(badge, in: CGRect(x: 0, y: 0, width: pointSize, height: pointSize), appearance: appearance)
        }
        return context.makeImage()
    }

    static func aspectFit(_ size: CGSize, in rect: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0 else { return rect }
        let fit = min(rect.width / size.width, rect.height / size.height)
        let width = size.width * fit, height = size.height * fit
        return CGRect(x: rect.midX - width / 2, y: rect.midY - height / 2, width: width, height: height)
    }

    // MARK: - Badges

    /// Draws a badge into `rect` in the current AppKit context.
    static func drawBadge(_ badge: IconBadge, in rect: CGRect, appearance: IconAppearance) {
        switch badge {
        case .aliasArrow, .symbolicLinkArrow:
            drawAliasArrow(in: rect, broken: false)
        case .brokenLink:
            drawAliasArrow(in: rect, broken: true)
        case .dropBox:
            drawSymbol("arrow.down.circle.fill", in: rect, colors: [.white, .systemBlue], plate: true)
        case .noAccess:
            drawSymbol("minus.circle.fill", in: rect, colors: [.white, .systemRed], plate: true)
        case .locked:
            drawSymbol("lock.fill", in: rect, colors: [appearance.isDark ? .white : .black], plate: true)
        case .quarantined:
            drawSymbol("exclamationmark.shield.fill", in: rect, colors: [.white, .systemOrange], plate: true)
        case .cloud(let state):
            let colors: [NSColor]
            switch state {
            case .pinned: colors = [.white, .systemGreen]
            case .available: colors = [.systemGreen]
            case .cloudOnly: colors = [.systemBlue]
            case .syncing, .waitingToUpload: colors = [.systemBlue]
            case .paused: colors = [.secondaryLabelColor]
            case .error: colors = [.white, .systemRed]
            case .conflict: colors = [.black, .systemYellow]
            case .excluded: colors = [.secondaryLabelColor]
            }
            drawSymbol(state.symbolName, in: rect, colors: colors, plate: true)
        case .shared:
            drawSymbol("person.2.fill", in: rect, colors: [.systemBlue], plate: true)
        case .gitStatus(let status):
            drawGitBadge(status, in: rect)
        case .hidden:
            drawSymbol("eye.slash", in: rect, colors: [.secondaryLabelColor], plate: true)
        case .disconnected:
            drawSymbol("xmark.circle.fill", in: rect, colors: [.white, .systemGray], plate: true)
        }
    }

    /// An SF Symbol badge on a round plate (so it stays visible on any icon, Increase Contrast).
    private static func drawSymbol(_ name: String, in rect: CGRect, colors: [NSColor], plate: Bool) {
        if plate {
            NSColor.windowBackgroundColor.withAlphaComponent(0.95).setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: rect.width * 0.02, dy: rect.height * 0.02)).fill()
        }
        let configuration = NSImage.SymbolConfiguration(pointSize: rect.height * 0.8, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: colors))
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) else { return }
        let target = aspectFit(symbol.size, in: rect.insetBy(dx: rect.width * 0.08, dy: rect.height * 0.08))
        symbol.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    /// The Finder-style curved arrow on a white rounded square. The system `AliasBadgeIcon`
    /// resource is private, so the arrow is drawn here (VIEW-160).
    private static func drawAliasArrow(in rect: CGRect, broken: Bool) {
        let plate = rect.insetBy(dx: rect.width * 0.06, dy: rect.height * 0.06)
        let radius = plate.width * 0.22
        let background = NSBezierPath(roundedRect: plate, xRadius: radius, yRadius: radius)
        NSColor.white.setFill()
        background.fill()
        NSColor(white: 0, alpha: 0.35).setStroke() // lint:allow alias badge artwork drawn into the icon image (VIEW-160)
        background.lineWidth = max(0.5, plate.width * 0.04)
        background.stroke()

        let inset = plate.insetBy(dx: plate.width * 0.2, dy: plate.height * 0.2)
        let arrow = NSBezierPath()
        arrow.lineWidth = max(1, plate.width * 0.13)
        arrow.lineCapStyle = .round
        arrow.lineJoinStyle = .round
        // Shaft: from the bottom-left curving up to the top-right.
        let start = CGPoint(x: inset.minX, y: inset.minY)
        let end = CGPoint(x: inset.maxX - inset.width * 0.12, y: inset.maxY - inset.height * 0.12)
        arrow.move(to: start)
        arrow.curve(to: end, controlPoint1: CGPoint(x: inset.minX, y: inset.midY + inset.height * 0.2),
                    controlPoint2: CGPoint(x: inset.midX - inset.width * 0.1, y: end.y))
        NSColor.black.setStroke()
        arrow.stroke()
        // Head.
        let head = NSBezierPath()
        let size = inset.width * 0.45
        head.move(to: CGPoint(x: inset.maxX, y: end.y))
        head.line(to: CGPoint(x: inset.maxX - size, y: end.y + size * 0.55))
        head.line(to: CGPoint(x: inset.maxX - size, y: end.y - size * 0.55))
        head.close()
        NSColor.black.setFill()
        head.fill()

        if broken {
            let slash = NSBezierPath()
            slash.lineWidth = max(1, plate.width * 0.12)
            slash.lineCapStyle = .round
            slash.move(to: CGPoint(x: plate.minX + plate.width * 0.18, y: plate.maxY - plate.height * 0.18))
            slash.line(to: CGPoint(x: plate.maxX - plate.width * 0.18, y: plate.minY + plate.height * 0.18))
            NSColor.systemRed.setStroke()
            slash.stroke()
        }
    }

    /// A colored circle with the Git status letter (D-29).
    private static func drawGitBadge(_ status: GitBadgeStatus, in rect: CGRect) {
        let color: NSColor
        switch status {
        case .mergeConflict: color = .systemRed
        case .untracked, .added: color = .systemGreen
        case .staged, .stagedRenamed: color = .systemTeal
        case .modified: color = .systemOrange
        case .renamed: color = .systemPurple
        }
        let circle = rect.insetBy(dx: rect.width * 0.04, dy: rect.height * 0.04)
        color.setFill()
        NSBezierPath(ovalIn: circle).fill()
        let font = NSFont.systemFont(ofSize: circle.height * 0.62, weight: .bold)
        let text = NSAttributedString(string: status.letter, attributes: [.font: font, .foregroundColor: NSColor.white])
        let size = text.size()
        text.draw(at: CGPoint(x: circle.midX - size.width / 2, y: circle.midY - size.height / 2))
    }
}
