import AppKit
import CoreGraphics
import ExplorerCore
import ExplorerDesign
import Foundation
import ImageIO

/// The icon-view background of a folder (VIEWS-G246): the system background, a colour, or a
/// picture drawn at its actual size from the top-left corner (it scrolls with the items). Only
/// the icon layouts use it; nothing is ever written into the folder. Labels get a translucent
/// plate when Increase Contrast is on or their contrast against the background is below 4.5 : 1.
@MainActor
final class GridBackgroundView: NSView {
    /// The fill behind the picture.
    var fillColor: NSColor = Theme.contentBackground {
        didSet { needsDisplay = true }
    }
    /// The picture and its size in points.
    var picture: (image: CGImage, size: CGSize)? {
        didSet { needsDisplay = true }
    }

    nonisolated override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setAccessibilityElement(false)
    }

    override func draw(_ dirtyRect: NSRect) {
        fillColor.setFill()
        dirtyRect.fill()
        guard let picture, let context = NSGraphicsContext.current?.cgContext else { return }
        let rect = CGRect(origin: .zero, size: picture.size)
        guard rect.intersects(dirtyRect) else { return }
        context.saveGState()
        // The view is flipped: draw the image upright from the top-left corner.
        context.translateBy(x: 0, y: rect.height)
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = .high
        context.draw(picture.image, in: rect)
        context.restoreGState()
    }
}

/// The background decisions of VIEWS-G246 as pure functions.
nonisolated enum GridBackground {
    /// The minimum label contrast without a plate (WCAG AA).
    static let minimumLabelContrast = 4.5
    /// The largest picture file read (bytes).
    static let maximumPictureBytes: Int64 = 48 * 1024 * 1024

    /// The colour of a background colour setting.
    static func color(_ color: ViewSettings.Color) -> NSColor {
        NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: color.alpha) // lint:allow the folder's chosen background colour
    }

    /// Whether labels need a plate: Increase Contrast on a custom background, or the label
    /// colour's contrast against the background (a colour, or the picture's average colour) is
    /// below 4.5 : 1.
    @MainActor
    static func needsPlates(background: ViewSettings.Background, pictureAverage: NSColor?, increasesContrast: Bool, appearance: NSAppearance) -> Bool {
        let backgroundColor: NSColor
        switch background {
        case .default:
            return false
        case .color(let value):
            backgroundColor = color(value)
        case .picture:
            guard let pictureAverage else { return true }
            backgroundColor = pictureAverage
        }
        if increasesContrast { return true }
        let kind = Theme.AppearanceKind(appearance)
        guard let contrast = Theme.contrast(of: Theme.primaryText, on: backgroundColor, in: kind) else { return true }
        return contrast < minimumLabelContrast
    }

    /// The plate colour behind labels.
    @MainActor static var plateColor: NSColor { NSColor.controlBackgroundColor.withAlphaComponent(0.78) }

    /// Decodes a picture and its point size (pixels at the image's resolution, 72 dpi by default).
    static func decode(_ data: Data) -> (image: CGImage, size: CGSize, average: CGColor?)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let dpiX = (properties?[kCGImagePropertyDPIWidth] as? Double).flatMap { $0 > 0 ? $0 : nil } ?? 72
        let dpiY = (properties?[kCGImagePropertyDPIHeight] as? Double).flatMap { $0 > 0 ? $0 : nil } ?? 72
        let size = CGSize(width: (Double(image.width) * 72 / dpiX).rounded(), height: (Double(image.height) * 72 / dpiY).rounded())
        return (image, size, averageColor(of: image))
    }

    /// The average colour of an image (a 1 × 1 downsample).
    static func averageColor(of image: CGImage) -> CGColor? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        guard let data = context.data else { return nil }
        let pixel = data.bindMemory(to: UInt8.self, capacity: 4)
        let alpha = CGFloat(pixel[3]) / 255
        guard alpha > 0 else { return CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1) } // lint:allow average colour of the background picture
        return CGColor(srgbRed: CGFloat(pixel[0]) / 255 / alpha, green: CGFloat(pixel[1]) / 255 / alpha, blue: CGFloat(pixel[2]) / 255 / alpha, alpha: 1) // lint:allow average colour of the background picture
    }

    /// The file URL of a stored picture: the bookmark when it resolves, else its last path.
    static func url(of bookmark: StoredBookmark, homeDirectory: URL) -> URL {
        if bookmark.hasBookmarkData {
            var stale = false
            if let url = try? URL(resolvingBookmarkData: bookmark.data, options: [.withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &stale) {
                return url
            }
        }
        return URL(fileURLWithPath: bookmark.expandedPath(homeDirectory: homeDirectory))
    }

    /// Loads a picture through the file-system layer (VIEWS-G275), off the main actor.
    static func loadPicture(_ bookmark: StoredBookmark, homeDirectory: URL, fileSystem: any FileSystemAccess) async -> (image: CGImage, size: CGSize, average: CGColor?)? {
        let url = self.url(of: bookmark, homeDirectory: homeDirectory)
        guard let data = try? await fileSystem.readBytes(of: url, in: 0..<maximumPictureBytes), !data.isEmpty else { return nil }
        return decode(data)
    }
}
