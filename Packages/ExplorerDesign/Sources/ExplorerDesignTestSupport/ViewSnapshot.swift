import AppKit
import Foundation

/// Renders views and windows into images for visual review: the snapshot mode of
/// `make snapshots`, Debug ▸ Render Window Snapshot and the review renders of the UI packages'
/// tests (plan §9 "Snapshots").
///
/// Views are rendered through their layer trees (`CALayer.render(in:)`): unlike
/// `cacheDisplay(in:to:)` this includes layer-hosted content such as `NSHostingView`, scroll view
/// contents and layer-backed controls. Materials that sample the screen behind the window (glass,
/// vibrancy, backdrops) cannot be captured, and Core Animation skips the content they host: a
/// view whose subtree holds such a material is therefore not rendered as a whole — the material
/// itself is left out (the background shows through) and its subviews are rendered one by one,
/// each clipped to its visible part. Flipped views get the flip applied to the context, because a
/// layer tree is laid out top-down only relative to its superlayer. Every image starts with the
/// window background colour of the view's appearance.
///
/// Limits (capture artefacts, not the on-screen look): vibrant SwiftUI styles (`.secondary` text
/// and bordered buttons over a material) come out in their base colours, and hosted AppKit
/// controls (macOS 26 buttons and pop-ups) that already drew through SwiftUI in a window that was
/// never on screen can be missing.
public enum ViewSnapshot {
    /// The PNG of a window's frame view (content, title-bar buttons), `nil` when it has no
    /// content or no bitmap could be allocated.
    public static func pngData(of window: NSWindow) -> Data? {
        guard let image = image(of: window) else { return nil }
        return png(image, pointSize: window.frame.size)
    }

    /// The PNG of a view (and its subviews) at `scale` (2 = Retina), `nil` for an empty view.
    public static func pngData(of view: NSView, scale: CGFloat = 2) -> Data? {
        guard let image = image(of: view, scale: scale) else { return nil }
        return png(image, pointSize: view.bounds.size)
    }

    /// The rendered image of a window at its backing scale: the window background, the content
    /// view's subtree, then the title-bar buttons.
    public static func image(of window: NSWindow) -> CGImage? {
        guard let content = window.contentView else { return nil }
        let frameView = content.superview ?? content
        frameView.layoutSubtreeIfNeeded()
        frameView.displayIfNeeded()
        drawLayerContents(of: content)
        let size = frameView.bounds.size
        return render(size: size, scale: max(window.backingScaleFactor, 1), appearance: window.effectiveAppearance) { context in
            for view in content.subviews {
                draw(view, in: context, relativeTo: nil)
            }
            if let buttons = window.standardWindowButton(.closeButton)?.superview, buttons !== content, !buttons.isDescendant(of: content) {
                draw(buttons, in: context, relativeTo: nil)
            }
        }
    }

    /// The rendered image of a view at `scale`, positioned at the image's origin.
    public static func image(of view: NSView, scale: CGFloat = 2) -> CGImage? {
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        drawLayerContents(of: view)
        return render(size: view.bounds.size, scale: max(scale, 1), appearance: view.effectiveAppearance) { context in
            draw(view, in: context, relativeTo: view)
        }
    }

    /// Draws the contents of every view-backed layer now. A window that was never on screen
    /// (off-screen review renders, deferred dialog windows) has layers without contents, and a
    /// layer-backed view draws its layer-less subviews (a table cell's labels, a progress row)
    /// into its own layer, which `CALayer.render(in:)` would otherwise show blank.
    private static func drawLayerContents(of view: NSView) {
        guard !view.isHidden else { return }
        if let layer = view.layer, (layer.delegate as AnyObject?) === view, !view.wantsUpdateLayer {
            layer.setNeedsDisplay()
            layer.displayIfNeeded()
        }
        for subview in view.subviews { drawLayerContents(of: subview) }
    }

    private static func render(size: NSSize, scale: CGFloat, appearance: NSAppearance, _ body: (CGContext) -> Void) -> CGImage? {
        let width = Int((size.width * scale).rounded())
        let height = Int((size.height * scale).rounded())
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else {
            return nil
        }
        context.scaleBy(x: scale, y: scale)
        let graphics = NSGraphicsContext(cgContext: context, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        appearance.performAsCurrentDrawingAppearance {
            NSColor.windowBackgroundColor.setFill()
            NSRect(origin: .zero, size: size).fill()
            body(context)
        }
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }

    private static func png(_ image: CGImage, pointSize: NSSize) -> Data? {
        let bitmap = NSBitmapImageRep(cgImage: image)
        bitmap.size = pointSize
        return bitmap.representation(using: .png, properties: [:])
    }

    /// The rectangle of `rect` (in `view`'s coordinates) in the image: window coordinates, or
    /// the coordinates of the rendered root view (bottom-left origin).
    private static func imageRect(_ rect: NSRect, of view: NSView, relativeTo root: NSView?) -> NSRect {
        guard let root else { return view.convert(rect, to: nil) }
        var converted = view.convert(rect, to: root)
        converted.origin.x -= root.bounds.minX
        converted.origin.y = root.isFlipped ? root.bounds.maxY - converted.maxY : converted.minY - root.bounds.minY
        return converted
    }

    /// Draws a view and its subviews at their positions.
    private static func draw(_ view: NSView, in context: CGContext, relativeTo root: NSView?) {
        guard !view.isHidden, view.alphaValue > 0.01 else { return }
        // Views do not clip to their bounds by default, so `visibleRect` alone can exceed them;
        // a root view that is not in a window has no visible rect of its own.
        let visible = (view.window == nil && view === root ? view.bounds : view.visibleRect).intersection(view.bounds)
        guard !visible.isEmpty else { return }
        let material = isMaterial(view)
        if material || containsMaterial(view) {
            if view is NSSearchField {
                // The glass capsule of the system search field, approximated.
                let rect = imageRect(view.bounds, of: view, relativeTo: root)
                context.saveGState()
                context.addPath(CGPath(roundedRect: rect, cornerWidth: rect.height / 2, cornerHeight: rect.height / 2, transform: nil))
                context.setFillColor(NSColor.quaternarySystemFill.cgColor)
                context.fillPath()
                context.restoreGState()
            } else if !material, let background = view.layer?.backgroundColor {
                context.saveGState()
                context.setFillColor(background)
                context.fill(imageRect(visible, of: view, relativeTo: root))
                context.restoreGState()
            }
            for subview in view.subviews where !(material && isMaterialRendering(subview)) {
                draw(subview, in: context, relativeTo: root)
            }
        } else {
            renderSubtree(view, visible: visible, in: context, relativeTo: root)
        }
    }

    /// Renders a view's whole subtree through its layer (or its drawing, without a layer),
    /// clipped to its visible part.
    private static func renderSubtree(_ view: NSView, visible: NSRect, in context: CGContext, relativeTo root: NSView?) {
        let frame = imageRect(view.bounds, of: view, relativeTo: root)
        context.saveGState()
        context.clip(to: imageRect(visible, of: view, relativeTo: root))
        context.translateBy(x: frame.minX, y: frame.minY)
        if view.isFlipped {
            context.translateBy(x: 0, y: frame.height)
            context.scaleBy(x: 1, y: -1)
        }
        // A scrolled or inset view (clip views) has its bounds origin away from zero; the layer
        // draws in its own coordinates, so its bounds origin goes to the view's corner.
        context.translateBy(x: -view.bounds.minX, y: -view.bounds.minY)
        if let layer = view.layer {
            view.effectiveAppearance.performAsCurrentDrawingAppearance { layer.render(in: context) }
        } else {
            let graphics = NSGraphicsContext(cgContext: context, flipped: view.isFlipped)
            let previous = NSGraphicsContext.current
            NSGraphicsContext.current = graphics
            view.displayIgnoringOpacity(view.bounds, in: graphics)
            NSGraphicsContext.current = previous
        }
        context.restoreGState()
    }

    /// Whether a subview of a material draws the material itself (the glass's own hosting view).
    private static func isMaterialRendering(_ view: NSView) -> Bool {
        String(describing: type(of: view)).hasPrefix("_NSCoreHostingView")
    }

    /// Whether a view is a material Core Animation cannot render (glass, vibrancy, backdrops).
    public static func isMaterial(_ view: NSView) -> Bool {
        if view is NSVisualEffectView || view is NSGlassEffectView { return true }
        // The system search field draws its glass capsule through a SwiftUI host.
        if String(describing: type(of: view)).hasPrefix("_NSCoreHostingView<AppKitSearchField") { return true }
        return view.layer.map { NSStringFromClass(type(of: $0)).contains("Backdrop") } ?? false
    }

    /// Whether a view's subtree holds such a material.
    private static func containsMaterial(_ view: NSView) -> Bool {
        view.subviews.contains { !$0.isHidden && (isMaterial($0) || containsMaterial($0)) }
    }
}
