import CoreGraphics
import ExplorerCore
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// ImageIO helpers shared by thumbnails, the image preview, the slide show and folder previews.
/// Synchronous; call them on a work queue.
public enum ImageDecoding {
    /// An image source that does not cache decoded data.
    public static func source(for url: URL) -> CGImageSource? {
        CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
    }

    /// An image source over data.
    public static func source(for data: Data) -> CGImageSource? {
        CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
    }

    /// The properties of one image of a source.
    public static func properties(of source: CGImageSource, at index: Int = 0) -> [CFString: Any] {
        (CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]) ?? [:]
    }

    /// The EXIF orientation (1…8) of an image.
    public static func orientation(_ properties: [CFString: Any]) -> Int {
        (properties[kCGImagePropertyOrientation] as? Int) ?? 1
    }

    /// The pixel size as displayed (orientations 5–8 swap width and height).
    public static func orientedPixelSize(_ properties: [CFString: Any]) -> CGSize {
        let width = (properties[kCGImagePropertyPixelWidth] as? Int) ?? 0
        let height = (properties[kCGImagePropertyPixelHeight] as? Int) ?? 0
        return orientation(properties) >= 5 ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }

    /// A decoded image fitted into `maximumPixelSize` with the EXIF orientation applied.
    /// `preferEmbedded` uses an embedded preview when present (camera RAW, PANE-082).
    public static func image(from source: CGImageSource, at index: Int = 0, maximumPixelSize: Int, preferEmbedded: Bool = false) -> CGImage? {
        var options: [CFString: Any] = [
            kCGImageSourceThumbnailMaxPixelSize: max(1, maximumPixelSize),
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        if preferEmbedded {
            options[kCGImageSourceCreateThumbnailFromImageIfAbsent] = true
            if let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary),
               max(image.width, image.height) * 2 >= min(maximumPixelSize, largestEdge(source, index)) {
                return image
            }
            options[kCGImageSourceCreateThumbnailFromImageIfAbsent] = nil
        }
        options[kCGImageSourceCreateThumbnailFromImageAlways] = true
        return CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary)
    }

    static func largestEdge(_ source: CGImageSource, _ index: Int) -> Int {
        let size = orientedPixelSize(properties(of: source, at: index))
        return Int(max(size.width, size.height))
    }

    /// The frame delays of an animated image in seconds (GIF, APNG, WebP, HEICS); empty for
    /// still images. Delays below 20 ms are treated as 100 ms, like browsers.
    public static func frameDelays(of source: CGImageSource) -> [Double] {
        let count = CGImageSourceGetCount(source)
        guard count > 1 else { return [] }
        let dictionaries: [(CFString, CFString, CFString)] = [
            (kCGImagePropertyGIFDictionary, kCGImagePropertyGIFUnclampedDelayTime, kCGImagePropertyGIFDelayTime),
            (kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGUnclampedDelayTime, kCGImagePropertyAPNGDelayTime),
            (kCGImagePropertyWebPDictionary, kCGImagePropertyWebPUnclampedDelayTime, kCGImagePropertyWebPDelayTime),
            (kCGImagePropertyHEICSDictionary, kCGImagePropertyHEICSUnclampedDelayTime, kCGImagePropertyHEICSDelayTime),
        ]
        var delays: [Double] = []
        var animated = false
        for index in 0..<count {
            let frame = properties(of: source, at: index)
            var delay: Double?
            for (dictionaryKey, unclamped, clamped) in dictionaries {
                guard let dictionary = frame[dictionaryKey] as? [CFString: Any] else { continue }
                if let value = (dictionary[unclamped] as? Double) ?? (dictionary[clamped] as? Double) {
                    delay = value
                    animated = true
                    break
                }
            }
            let value = delay ?? 0.1
            delays.append(value < 0.02 ? 0.1 : value)
        }
        return animated ? delays : []
    }

    /// Whether the source's type stores pages rather than frames (multi-page TIFF).
    public static func isPaged(_ source: CGImageSource) -> Bool {
        guard let identifier = CGImageSourceGetType(source) as String?, let type = UTType(identifier) else { return false }
        return type.conforms(to: .tiff) && CGImageSourceGetCount(source) > 1
    }

    /// Whether ImageIO can decode a type.
    public static func canDecode(_ type: UTType) -> Bool { decodableTypes.contains(type.identifier) }

    static let decodableTypes: Set<String> = Set((CGImageSourceCopyTypeIdentifiers() as? [String]) ?? [])

    /// The name of the embedded colour profile ("Display P3").
    public static func profileName(_ properties: [CFString: Any]) -> String? {
        properties[kCGImagePropertyProfileName] as? String
    }

    /// Whether the image has an alpha channel.
    public static func hasAlpha(_ properties: [CFString: Any]) -> Bool {
        (properties[kCGImagePropertyHasAlpha] as? Bool) ?? false
    }

    /// Whether the image looks like a photo (camera EXIF data), for the spoken "Photo" (A11Y-G122).
    public static func isPhoto(_ properties: [CFString: Any]) -> Bool {
        if let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any], exif[kCGImagePropertyExifDateTimeOriginal] != nil { return true }
        if let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any], tiff[kCGImagePropertyTIFFModel] != nil { return true }
        return false
    }
}

/// A decoder for the Quite OK Image format (qoiformat.org), which ImageIO does not read
/// (PANE-091). Own implementation of the published specification, no third-party code.
public enum QOIDecoder {
    public enum DecodeError: Error, Sendable, Hashable {
        case notQOI
        case invalidSize
        case truncated
    }

    /// The largest accepted image (400 megapixels, like the reference decoder).
    public static let maximumPixels = 400_000_000

    /// Whether data starts with the QOI magic "qoif".
    public static func isQOI(_ data: Data) -> Bool { data.starts(with: Array("qoif".utf8)) }

    /// Decodes a QOI image into an RGBA bitmap.
    public static func decode(_ data: Data) throws(DecodeError) -> CGImage {
        let bytes = [UInt8](data)
        guard bytes.count >= 22, isQOI(data) else { throw .notQOI }
        func be32(_ offset: Int) -> Int { Int(bytes[offset]) << 24 | Int(bytes[offset + 1]) << 16 | Int(bytes[offset + 2]) << 8 | Int(bytes[offset + 3]) }
        let width = be32(4), height = be32(8)
        let channels = bytes[12]
        guard width > 0, height > 0, width * height <= maximumPixels, channels == 3 || channels == 4 else { throw .invalidSize }
        let pixelCount = width * height
        var pixels = [UInt8](repeating: 0, count: pixelCount * 4)
        var index = [UInt8](repeating: 0, count: 64 * 4)
        var r: UInt8 = 0, g: UInt8 = 0, b: UInt8 = 0, a: UInt8 = 255
        var position = 14
        var run = 0
        let end = bytes.count - 8
        for pixel in 0..<pixelCount {
            if run > 0 {
                run -= 1
            } else {
                guard position < end else { throw .truncated }
                let byte = bytes[position]
                position += 1
                if byte == 0xFE {
                    guard position + 3 <= end else { throw .truncated }
                    r = bytes[position]; g = bytes[position + 1]; b = bytes[position + 2]
                    position += 3
                } else if byte == 0xFF {
                    guard position + 4 <= end else { throw .truncated }
                    r = bytes[position]; g = bytes[position + 1]; b = bytes[position + 2]; a = bytes[position + 3]
                    position += 4
                } else {
                    switch byte >> 6 {
                    case 0: // QOI_OP_INDEX
                        let slot = Int(byte & 0x3F) * 4
                        r = index[slot]; g = index[slot + 1]; b = index[slot + 2]; a = index[slot + 3]
                    case 1: // QOI_OP_DIFF
                        r = r &+ ((byte >> 4) & 0x03) &- 2
                        g = g &+ ((byte >> 2) & 0x03) &- 2
                        b = b &+ (byte & 0x03) &- 2
                    case 2: // QOI_OP_LUMA
                        guard position < end else { throw .truncated }
                        let second = bytes[position]
                        position += 1
                        let greenDiff = (byte & 0x3F) &- 32
                        g = g &+ greenDiff
                        r = r &+ greenDiff &- 8 &+ ((second >> 4) & 0x0F)
                        b = b &+ greenDiff &- 8 &+ (second & 0x0F)
                    default: // QOI_OP_RUN
                        run = Int(byte & 0x3F)
                    }
                }
                let hash = (Int(r) * 3 + Int(g) * 5 + Int(b) * 7 + Int(a) * 11) % 64 * 4
                index[hash] = r; index[hash + 1] = g; index[hash + 2] = b; index[hash + 3] = a
            }
            let offset = pixel * 4
            pixels[offset] = r; pixels[offset + 1] = g; pixels[offset + 2] = b; pixels[offset + 3] = a
        }
        let alphaInfo: CGImageAlphaInfo = channels == 4 ? .last : .noneSkipLast
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: alphaInfo.rawValue), provider: provider, decode: nil,
                                  shouldInterpolate: true, intent: .defaultIntent) else { throw .invalidSize }
        return image
    }

    /// Scales an image down to fit `maximumPixelSize` (QOI and G-code thumbnails).
    public static func downsample(_ image: CGImage, maximumPixelSize: Int) -> CGImage {
        let longest = max(image.width, image.height)
        guard longest > maximumPixelSize, maximumPixelSize > 0 else { return image }
        let scale = Double(maximumPixelSize) / Double(longest)
        let width = max(1, Int(Double(image.width) * scale)), height = max(1, Int(Double(image.height) * scale))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }
}
