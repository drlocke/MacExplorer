import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerPreview

/// PANE-082 picture geometry: the picture is centred above the bar with the same margin on every
/// side, and the transparency checkerboard covers exactly the picture (it used to spill 2–8 pt
/// over its top and right edge, up to the window edge).
@Suite(.timeLimit(.minutes(3)))
@MainActor
struct ImagePreviewGeometryTests {
    static let checkerLight = 0.97
    static let checkerDark = 0.85

    /// The sRGB grey and alpha of a pixel of a bitmap (y from the top).
    static func pixel(_ bitmap: NSBitmapImageRep, x: CGFloat, y: CGFloat, scale: CGFloat) -> (white: Double, alpha: Double)? {
        let column = Int((x * scale).rounded(.down)), row = Int((y * scale).rounded(.down))
        guard column >= 0, row >= 0, column < bitmap.pixelsWide, row < bitmap.pixelsHigh,
              let color = bitmap.colorAt(x: column, y: row)?.usingColorSpace(.sRGB) else { return nil }
        let white = Double(color.redComponent + color.greenComponent + color.blueComponent) / 3
        return (white, Double(color.alphaComponent))
    }

    static func isCheckerboard(_ sample: (white: Double, alpha: Double)?) -> Bool {
        guard let sample, sample.alpha > 0.5 else { return false }
        return abs(sample.white - checkerLight) < 0.02 || abs(sample.white - checkerDark) < 0.02
    }

    @Test func theCheckerboardNeverDrawsOutsideItsFrame() throws {
        // A frame that is no multiple of the 8-pt squares.
        let parent = NSView(frame: NSRect(x: 0, y: 0, width: 60, height: 60))
        let checkerboard = CheckerboardView(frame: NSRect(x: 10, y: 10, width: 21, height: 13))
        checkerboard.showsCheckerboard = true
        parent.addSubview(checkerboard)
        #expect(checkerboard.clipsToBounds)
        let bitmap = try #require(parent.bitmapImageRepForCachingDisplay(in: parent.bounds))
        parent.cacheDisplay(in: parent.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / parent.bounds.width
        // Inside: the squares (the parent is not flipped; bitmap rows count from the top).
        #expect(Self.isCheckerboard(Self.pixel(bitmap, x: 12, y: 60 - 12, scale: scale)))
        // Right of and above the frame: nothing.
        let outside: [(x: CGFloat, y: CGFloat)] = [(32, 45), (34, 40), (15, 36), (25, 34), (40, 30)]
        for point in outside {
            let sample = Self.pixel(bitmap, x: point.x, y: point.y, scale: scale)
            #expect(!Self.isCheckerboard(sample), "\(point.x), \(point.y)")
        }
    }

    @Test func theCheckerboardCoversOnlyThePicturesAspectRectangle() {
        let checkerboard = CheckerboardView(frame: NSRect(x: 0, y: 0, width: 100, height: 50))
        checkerboard.imageSize = CGSize(width: 50, height: 50)
        #expect(checkerboard.checkerRect == NSRect(x: 25, y: 0, width: 50, height: 50))
        checkerboard.imageSize = CGSize(width: 400, height: 200)
        #expect(checkerboard.checkerRect == checkerboard.bounds)
    }

    @Test(arguments: [NSSize(width: 360, height: 520), NSSize(width: 287, height: 431), NSSize(width: 520, height: 300)])
    func thePictureIsCentredAboveTheBarWithEqualMargins(paneSize: NSSize) async throws {
        let folder = try TemporaryDirectory()
        let url = try TestImages.writeTransparentPNG(to: folder.url("Beach.png"), width: 640, height: 427)
        let item = await PreviewItem.file(url)
        let content = try #require(try await ImagePreviewProvider().prepare(item, context: PreviewContext(pointSize: paneSize)) as? ImagePreviewContent)
        #expect(content.hasAlpha)
        let controller = try #require(content.makeViewController(context: .standalone(item: item, conditions: .testing(animatedImages: false))) as? ImagePreviewViewController)
        let window = ViewTesting.window(for: controller, size: paneSize)
        window.contentView?.layoutSubtreeIfNeeded()
        controller.view.layoutSubtreeIfNeeded()
        let checkerboard = controller.checkerboardForTesting
        let imageView = controller.imageView!
        let scroll = controller.scrollView!
        // One frame for the picture and its checkerboard, on whole points, the picture's aspect.
        #expect(imageView.frame == checkerboard.bounds)
        #expect(checkerboard.frame == checkerboard.frame.integral)
        #expect(abs(checkerboard.frame.width / checkerboard.frame.height - 640.0 / 427.0) < 0.02)
        #expect(checkerboard.checkerRect.insetBy(dx: -1, dy: -1).contains(checkerboard.bounds))
        // Centred in the scroll view with the same margin left and right, top and bottom.
        let inScroll = checkerboard.convert(checkerboard.bounds, to: scroll)
        let visible = scroll.contentView.frame
        #expect(abs((inScroll.minX - visible.minX) - (visible.maxX - inScroll.maxX)) <= 1, "\(inScroll) in \(visible)")
        #expect(abs((inScroll.minY - visible.minY) - (visible.maxY - inScroll.maxY)) <= 1, "\(inScroll) in \(visible)")
        #expect(inScroll.minX >= visible.minX + ImagePreviewViewController.margin - 1)
        #expect(inScroll.maxX <= visible.maxX - ImagePreviewViewController.margin + 1)
        // Fully above the bar.
        let inView = checkerboard.convert(checkerboard.bounds, to: controller.view)
        let scrollInView = scroll.convert(scroll.bounds, to: controller.view)
        #expect(controller.view.bounds.contains(inView))
        #expect(scrollInView.contains(inView))

        // No checkerboard square shows beside the picture.
        let root = try #require(window.contentView)
        let bitmap = try #require(root.bitmapImageRepForCachingDisplay(in: root.bounds))
        root.cacheDisplay(in: root.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / root.bounds.width
        let picture = checkerboard.convert(checkerboard.bounds, to: root)
        func topDown(_ y: CGFloat) -> CGFloat { root.isFlipped ? y : root.bounds.height - y }
        let outside: [(CGFloat, CGFloat)] = [
            (picture.maxX + 3, picture.midY), (picture.minX - 3, picture.midY),
            (picture.midX, picture.maxY + 3), (picture.midX, picture.minY - 3),
            (picture.maxX + 3, picture.maxY + 3),
        ]
        for (x, y) in outside {
            #expect(!Self.isCheckerboard(Self.pixel(bitmap, x: x, y: topDown(y), scale: scale)), "\(x), \(y) beside \(picture)")
        }
    }
}
