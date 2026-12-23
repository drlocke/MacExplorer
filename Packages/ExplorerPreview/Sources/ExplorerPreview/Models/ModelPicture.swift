import CoreGraphics
import ExplorerCore
import Foundation
import ImageIO

/// The picture that slicers store in a 3MF package (VIEW-159): the plate in its real filament
/// colours, which the mesh alone does not tell.
enum ModelPicture {
    /// Smaller pictures look blurred as thumbnails; the model is drawn instead.
    private static let minimumEdge = 128
    /// The largest picture that is decoded, in pixels.
    private static let maximumPixels = 64_000_000

    /// Reads and decodes the picture (blocking); `nil` when the package has none worth showing.
    static func read(url: URL, pixelSize: Int, flag: BlockingWorkQueue.CancellationFlag? = nil) throws -> CGImage? {
        guard let data = try ThreeMFPackage(url: url, flag: flag).pictureData() else { return nil }
        try flag?.check()
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
              max(width, height) >= minimumEdge, width > 0, height > 0, width <= maximumPixels / height else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: pixelSize,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary), !isBlank(image) else { return nil }
        return image
    }

    /// Whether the picture is transparent everywhere or a single colour: command-line slicers and
    /// some websites store such placeholders.
    static func isBlank(_ image: CGImage) -> Bool {
        let edge = 32
        var pixels = [UInt8](repeating: 0, count: edge * edge * 4)
        let isDrawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: edge, height: edge, bitsPerComponent: 8, bytesPerRow: edge * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: edge, height: edge))
            return true
        }
        guard isDrawn else { return true }
        return stride(from: 4, to: pixels.count, by: 4).allSatisfy { offset in
            (0..<4).allSatisfy { abs(Int(pixels[offset + $0]) - Int(pixels[$0])) <= 2 }
        }
    }
}
