import AppKit
import Foundation

/// The zoom transition of the Quick Look panel (MAC-G004): the rectangle of a transition image
/// its content covers, so the zoom starts from the drawn shape and not from the transparent
/// margin of an icon. Thumbnails are opaque, so their rectangle is the drawn image.
@MainActor
enum QuickLookTransition {
    /// The longest side the image is measured at (the box is scaled back to the image's size).
    static let measuringSide = 128

    /// The alpha bounding box of `image` in its own coordinates (origin bottom left); the whole
    /// image when it has no transparent margin or cannot be read.
    static func contentRect(of image: NSImage) -> NSRect {
        let full = NSRect(origin: .zero, size: image.size)
        guard image.size.width > 0, image.size.height > 0 else { return full }
        let scale = CGFloat(measuringSide) / max(image.size.width, image.size.height)
        let width = max(1, Int((image.size.width * scale).rounded()))
        let height = max(1, Int((image.size.height * scale).rounded()))
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                                            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: width * 4, bitsPerPixel: 32),
              let graphics = NSGraphicsContext(bitmapImageRep: bitmap), let data = bitmap.bitmapData else { return full }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        NSColor.clear.set()
        NSRect(x: 0, y: 0, width: width, height: height).fill(using: .copy)
        image.draw(in: NSRect(x: 0, y: 0, width: width, height: height), from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        // Rows of the bitmap run top-down.
        var minX = width, maxX = -1, minRow = height, maxRow = -1
        for row in 0..<height {
            for column in 0..<width where data[row * width * 4 + column * 4 + 3] > 8 {
                minX = min(minX, column)
                maxX = max(maxX, column)
                minRow = min(minRow, row)
                maxRow = max(maxRow, row)
            }
        }
        guard maxX >= minX, maxRow >= minRow else { return full }
        let x = CGFloat(minX) / scale
        let y = CGFloat(height - 1 - maxRow) / scale
        let rect = NSRect(x: x, y: y, width: CGFloat(maxX - minX + 1) / scale, height: CGFloat(maxRow - minRow + 1) / scale)
        return rect.intersection(full).integral.intersection(full)
    }
}
