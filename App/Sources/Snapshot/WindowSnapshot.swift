import AppKit
import ExplorerCore
import ExplorerDesign
import Foundation
import WebKit

/// Renders a window's content into a PNG (the snapshot mode of `make snapshots` and Debug ▸
/// Render Window Snapshot).
///
/// Views are rendered through their layer trees (`CALayer.render(in:)`): unlike
/// `cacheDisplay(in:to:)` this includes layer-hosted content such as `NSHostingView` and
/// layer-backed controls. Materials that sample the screen behind the window (glass, vibrancy,
/// backdrops) cannot be captured, and Core Animation skips the content they host: a view whose
/// subtree holds such a material is therefore not rendered as a whole — the material itself is
/// left out (the window background shows through) and its subviews are rendered one by one, each
/// clipped to its visible part. Flipped views get the flip applied to the context, because a
/// layer tree is laid out top-down only relative to its superlayer. The image starts with the
/// window background colour. Web views draw in another process, so their layers are empty here;
/// ``webPictures(in:)`` asks WebKit for their pictures.
enum WindowSnapshot {
    /// The picture of a web view and its place in the window.
    struct WebPicture {
        var frame: NSRect
        var image: CGImage
    }

    /// The pictures of the window's visible web views (rendered web and Markdown previews).
    static func webPictures(in window: NSWindow) async -> [WebPicture] {
        func webViews(in view: NSView) -> [WKWebView] {
            if view.isHidden { return [] }
            if let web = view as? WKWebView { return [web] }
            return view.subviews.flatMap(webViews)
        }
        var pictures: [WebPicture] = []
        for view in window.contentView.map(webViews) ?? [] {
            // The page loads once its process runs and the content rules are compiled, which takes
            // long on a busy Mac.
            let deadline = ContinuousClock.now + .seconds(60)
            while view.url == nil || view.isLoading, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(50)) }
            if view.url == nil || view.isLoading { Log.app.error("Snapshot: a web view did not finish loading") }
            do {
                let picture = try await view.takeSnapshot(configuration: nil)
                guard let image = picture.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
                pictures.append(WebPicture(frame: view.convert(view.bounds, to: nil), image: image))
            } catch {
                Log.app.error("A web view could not be rendered: \(ExplorerError.logDescription(of: error), privacy: .public)")
            }
        }
        return pictures
    }

    /// The PNG of a window, `nil` when it has no content or no bitmap could be allocated.
    static func pngData(of window: NSWindow) -> Data? { pngData(of: window, webPictures: []) }

    /// The PNG of a window with the pictures of its web views.
    static func pngData(of window: NSWindow, webPictures: [WebPicture]) -> Data? {
        guard let image = image(of: window, webPictures: webPictures) else { return nil }
        let bitmap = NSBitmapImageRep(cgImage: image)
        bitmap.size = window.frame.size
        return bitmap.representation(using: .png, properties: [:])
    }

    /// The rendered image of a window at its backing scale: the window background, the content
    /// view's subtree, then the pictures of its web views and the title-bar buttons.
    static func image(of window: NSWindow, webPictures: [WebPicture] = []) -> CGImage? {
        guard let content = window.contentView, let frameView = content.superview ?? Optional(content) else { return nil }
        frameView.layoutSubtreeIfNeeded()
        frameView.displayIfNeeded()
        let size = frameView.bounds.size
        let scale = max(window.backingScaleFactor, 1)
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
        window.effectiveAppearance.performAsCurrentDrawingAppearance {
            NSColor.windowBackgroundColor.setFill()
            NSRect(origin: .zero, size: size).fill()
            for view in content.subviews {
                draw(view, in: context)
            }
            for picture in webPictures { context.draw(picture.image, in: picture.frame) }
            if let buttons = window.standardWindowButton(.closeButton)?.superview, buttons !== content, !buttons.isDescendant(of: content) {
                draw(buttons, in: context)
            }
            // A panel that takes the keyboard (Find Command or Folder…) belongs to the picture.
            for panel in window.childWindows ?? [] where panel.isVisible && panel.canBecomeKey {
                draw(panel, over: window, in: context)
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }

    /// Draws a child panel at its place over the window, with a shadow.
    private static func draw(_ panel: NSWindow, over window: NSWindow, in context: CGContext) {
        guard let content = panel.contentView else { return }
        content.layoutSubtreeIfNeeded()
        content.displayIfNeeded()
        let bounds = NSRect(origin: .zero, size: panel.frame.size)
        let radius = (content as? GlassSurfaceView)?.cornerRadius ?? 0
        let shape = CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
        context.saveGState()
        context.translateBy(x: panel.frame.minX - window.frame.minX, y: panel.frame.minY - window.frame.minY)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -10), blur: 50, color: NSColor.black.withAlphaComponent(0.45).cgColor)
        context.addPath(shape)
        context.setFillColor(NSColor.windowBackgroundColor.cgColor)
        context.fillPath()
        context.restoreGState()
        context.addPath(shape)
        context.clip()
        draw(content, in: context)
        context.restoreGState()
    }

    /// Draws a view and its subviews at their window positions.
    private static func draw(_ view: NSView, in context: CGContext) {
        guard !view.isHidden, view.alphaValue > 0.01 else { return }
        // Views do not clip to their bounds by default, so `visibleRect` alone can exceed them.
        let visible = view.visibleRect.intersection(view.bounds)
        guard !visible.isEmpty else { return }
        let material = isMaterial(view)
        if material || containsMaterial(view) {
            if view is NSSearchField {
                // The glass capsule of the system search field, approximated.
                let rect = view.convert(view.bounds, to: nil)
                context.saveGState()
                context.addPath(CGPath(roundedRect: rect, cornerWidth: rect.height / 2, cornerHeight: rect.height / 2, transform: nil))
                context.setFillColor(NSColor.quaternarySystemFill.cgColor)
                context.fillPath()
                context.restoreGState()
            } else if !material, let background = view.layer?.backgroundColor {
                fill(view.convert(visible, to: nil), with: background, in: context)
            }
            for subview in view.subviews where !(material && isMaterialRendering(subview)) {
                draw(subview, in: context)
            }
        } else {
            render(view, visible: visible, in: context)
        }
    }

    /// Renders a view's whole subtree through its layer (or its drawing, without a layer),
    /// clipped to its visible part.
    private static func render(_ view: NSView, visible: NSRect, in context: CGContext) {
        let frame = view.convert(view.bounds, to: nil)
        context.saveGState()
        context.clip(to: view.convert(visible, to: nil))
        context.translateBy(x: frame.minX, y: frame.minY)
        // A flipped view's layer tree is laid out top-down only relative to its superlayer; as
        // the root of a render it needs the flip applied to the context.
        if view.isFlipped {
            context.translateBy(x: 0, y: frame.height)
            context.scaleBy(x: 1, y: -1)
        }
        // A scrolled or inset view (clip views) has its bounds origin away from zero; the layer
        // draws in its own coordinates, so its bounds origin goes to the view's corner.
        context.translateBy(x: -view.bounds.minX, y: -view.bounds.minY)
        if let layer = view.layer {
            layer.render(in: context)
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

    private static func fill(_ rect: NSRect, with color: CGColor, in context: CGContext) {
        context.saveGState()
        context.setFillColor(color)
        context.fill(rect)
        context.restoreGState()
    }

    /// Whether a view is a material Core Animation cannot render (glass, vibrancy, backdrops).
    static func isMaterial(_ view: NSView) -> Bool {
        if view is NSVisualEffectView || view is NSGlassEffectView { return true }
        // The system search field draws its glass capsule through a SwiftUI host.
        if String(describing: type(of: view)).hasPrefix("_NSCoreHostingView<AppKitSearchField") { return true }
        return view.layer.map { NSStringFromClass(type(of: $0)).contains("Backdrop") } ?? false
    }

    /// Whether a view's subtree holds such a material.
    private static func containsMaterial(_ view: NSView) -> Bool {
        view.subviews.contains { !$0.isHidden && (isMaterial($0) || containsMaterial($0)) }
    }

    /// Writes the PNG of a window to `url`; returns whether it was written.
    @discardableResult
    static func write(_ window: NSWindow, to url: URL, webPictures: [WebPicture] = []) -> Bool {
        guard let data = pngData(of: window, webPictures: webPictures) else {
            Log.app.error("The window snapshot could not be rendered")
            return false
        }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            Log.app.error("Writing the window snapshot failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}

/// The accessibility state of the snapshot mode: the system's values with opaque chrome
/// surfaces, because glass and vibrancy sample the screen and cannot be rendered into an image.
final class SnapshotAccessibilitySource: AccessibilityEnvironment.Source {
    private let system = AccessibilityEnvironment.SystemSource()

    func snapshot() -> AccessibilityEnvironment.Snapshot {
        var snapshot = system.snapshot()
        snapshot.reduceTransparency = true
        return snapshot
    }

    func observeChanges(_ handler: @escaping @MainActor () -> Void) -> AnyObject {
        system.observeChanges(handler)
    }
}
