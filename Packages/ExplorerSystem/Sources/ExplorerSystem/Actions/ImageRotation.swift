import CoreGraphics
import ExplorerCore
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// `image.rotateLeft` / `image.rotateRight` (DEV-145).
public enum ImageRotationDirection: String, Sendable, Hashable, CaseIterable {
    /// 90° counter-clockwise.
    case left
    /// 90° clockwise.
    case right

    /// The rotation that undoes this one.
    public var inverse: ImageRotationDirection { self == .left ? .right : .left }
}

/// How a format is rotated.
public enum ImageRotationMethod: String, Sendable, Hashable {
    /// Only the EXIF/TIFF orientation changes; the compressed pixel data stays byte-identical
    /// (JPEG, HEIC, TIFF).
    case orientationTag
    /// The pixels are rotated and re-encoded losslessly (PNG, GIF with all frames, BMP).
    case losslessReencode
}

/// The EXIF orientation arithmetic (values 1…8). An orientation is "mirror horizontally
/// (optional), then rotate clockwise by r": 1 = (no, 0°), 2 = (yes, 0°), 3 = (no, 180°),
/// 4 = (yes, 180°), 5 = (yes, 270°), 6 = (no, 90°), 7 = (yes, 90°), 8 = (no, 270°).
public enum ImageOrientation {
    static let components: [Int: (mirrored: Bool, degrees: Int)] = [
        1: (false, 0), 2: (true, 0), 3: (false, 180), 4: (true, 180), 5: (true, 270), 6: (false, 90), 7: (true, 90), 8: (false, 270),
    ]

    /// The orientation after rotating the displayed image by 90° in `direction`; invalid input counts as 1.
    public static func rotated(_ orientation: Int, _ direction: ImageRotationDirection) -> Int {
        let (mirrored, degrees) = components[orientation] ?? (false, 0)
        let target = (degrees + (direction == .right ? 90 : 270)) % 360
        return components.first { $0.value.mirrored == mirrored && $0.value.degrees == target }?.key ?? 1
    }
}

/// Lossless image rotation (DEV-145): JPEG, HEIC and TIFF change only the orientation; PNG, GIF
/// (all frames) and BMP are decoded, rotated and re-encoded losslessly. The file is replaced
/// atomically; undo is the inverse rotation.
public final class ImageRotator: Sendable {
    private let queue = IntegrationSupport.makeQueue("imageRotation", qos: .userInitiated)

    public init() {}

    /// The rotation method of a content type, `nil` when rotation is not supported (the
    /// commands are disabled).
    public static func method(for contentType: UTType) -> ImageRotationMethod? {
        if contentType.conforms(to: .jpeg) || contentType.conforms(to: .heic) || contentType.conforms(to: .heif)
            || contentType.conforms(to: .tiff) {
            return .orientationTag
        }
        if contentType.conforms(to: .png) || contentType.conforms(to: .gif) || contentType.conforms(to: .bmp) {
            return .losslessReencode
        }
        return nil
    }

    /// Whether a file can be rotated (Rotate Left/Right are enabled).
    public static func canRotate(_ url: URL) -> Bool {
        guard let type = contentType(of: url) else { return false }
        return method(for: type) != nil
    }

    static func contentType(of url: URL) -> UTType? {
        if let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType { return type }
        return UTType(filenameExtension: url.pathExtension)
    }

    /// Rotates several images as one job; `progress(completed, total)` after each file. Failed
    /// files do not stop the others.
    public func rotate(_ urls: [URL], _ direction: ImageRotationDirection,
                       progress: @escaping @Sendable (Int, Int) -> Void = { _, _ in }) async -> [URL: Result<ImageRotationMethod, ExplorerError>] {
        var results: [URL: Result<ImageRotationMethod, ExplorerError>] = [:]
        for (index, url) in urls.enumerated() {
            if Task.isCancelled {
                results[url] = .failure(ExplorerError(.cancelled, url: url))
                continue
            }
            do throws(ExplorerError) {
                results[url] = .success(try await rotate(url, direction))
            } catch {
                results[url] = .failure(error)
            }
            progress(index + 1, urls.count)
        }
        return results
    }

    /// Rotates one image in place.
    @discardableResult
    public func rotate(_ url: URL, _ direction: ImageRotationDirection) async throws(ExplorerError) -> ImageRotationMethod {
        guard let type = Self.contentType(of: url), let method = Self.method(for: type) else {
            throw ExplorerError(.unsupported, url: url)
        }
        do {
            try await IntegrationSupport.runWithoutMaterializing(on: queue) {
                try Self.replaceAtomically(url) { temporary in
                    switch method {
                    case .orientationTag: try Self.writeWithRotatedOrientation(source: url, destination: temporary, type: type, direction: direction)
                    case .losslessReencode: try Self.writeRotatedPixels(source: url, destination: temporary, type: type, direction: direction)
                    }
                }
            }
        } catch {
            throw ExplorerError(error, url: url)
        }
        Log.system.info("Rotated \(url.lastPathComponent, privacy: .private) \(direction.rawValue, privacy: .public)")
        return method
    }

    // MARK: - Writers

    /// Writes `url`'s replacement into a temporary file next to it and swaps it in atomically
    /// (the original's metadata such as the creation date is kept).
    static func replaceAtomically(_ url: URL, write: (URL) throws -> Void) throws {
        let folder = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let temporary = folder.appendingPathComponent(url.lastPathComponent) // posix-name: the item's on-disk name
        try write(temporary)
        _ = try FileManager.default.replaceItemAt(url, withItemAt: temporary)
    }

    /// Changes only the orientation with `CGImageDestinationCopyImageSource` (no re-encoding).
    static func writeWithRotatedOrientation(source url: URL, destination: URL, type: UTType, direction: ImageRotationDirection) throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let sourceType = CGImageSourceGetType(source),
              let target = CGImageDestinationCreateWithURL(destination as CFURL, sourceType, CGImageSourceGetCount(source), nil)
        else { throw ExplorerError(.readFailed, url: url) }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let current = (properties?[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        let options: [CFString: Any] = [
            kCGImageDestinationOrientation: ImageOrientation.rotated(current, direction),
            kCGImageDestinationMergeMetadata: true,
        ]
        var error: Unmanaged<CFError>?
        guard CGImageDestinationCopyImageSource(target, source, options as CFDictionary, &error) else {
            let underlying = error?.takeRetainedValue()
            throw ExplorerError(.unsupported, url: url, underlyingDescription: underlying.map { String(describing: $0) })
        }
    }

    /// Rotates the pixels of every frame and re-encodes them in the same format.
    static func writeRotatedPixels(source url: URL, destination: URL, type: UTType, direction: ImageRotationDirection) throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let sourceType = CGImageSourceGetType(source) else {
            throw ExplorerError(.readFailed, url: url)
        }
        let count = CGImageSourceGetCount(source)
        guard count > 0, let target = CGImageDestinationCreateWithURL(destination as CFURL, sourceType, count, nil) else {
            throw ExplorerError(.writeFailed, url: destination)
        }
        if let containerProperties = CGImageSourceCopyProperties(source, nil) {
            CGImageDestinationSetProperties(target, containerProperties)
        }
        for index in 0..<count {
            guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { throw ExplorerError(.corrupt, url: url) }
            let rotated = try rotatePixels(image, direction)
            var properties = (CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]) ?? [:]
            properties[kCGImagePropertyPixelWidth] = rotated.width
            properties[kCGImagePropertyPixelHeight] = rotated.height
            properties[kCGImagePropertyOrientation] = nil
            CGImageDestinationAddImage(target, rotated, properties as CFDictionary)
        }
        guard CGImageDestinationFinalize(target) else { throw ExplorerError(.writeFailed, url: destination) }
    }

    /// Rotates the pixels of an image by 90° without resampling: the stored pixel values are
    /// moved, so the pixel format (bit depth, palette, alpha) stays exactly as it was.
    public static func rotatePixels(_ image: CGImage, _ direction: ImageRotationDirection) throws -> CGImage {
        let width = image.width, height = image.height
        let bytesPerPixel = image.bitsPerPixel / 8
        guard image.bitsPerPixel % 8 == 0, bytesPerPixel > 0, let colorSpace = image.colorSpace,
              let data = image.dataProvider?.data, CFDataGetLength(data) >= image.bytesPerRow * height
        else { return try drawRotated(image, direction) }
        let sourceRowBytes = image.bytesPerRow
        let targetRowBytes = height * bytesPerPixel
        var output = Data(count: targetRowBytes * width)
        guard let sourceBase = CFDataGetBytePtr(data) else { return try drawRotated(image, direction) }
        output.withUnsafeMutableBytes { (target: UnsafeMutableRawBufferPointer) in
            guard let targetBase = target.baseAddress else { return }
            for y in 0..<height {
                let sourceRow = sourceBase + y * sourceRowBytes
                for x in 0..<width {
                    let (newX, newY) = direction == .right ? (height - 1 - y, x) : (y, width - 1 - x)
                    memcpy(targetBase + newY * targetRowBytes + newX * bytesPerPixel, sourceRow + x * bytesPerPixel, bytesPerPixel)
                }
            }
        }
        guard let provider = CGDataProvider(data: output as CFData),
              let rotated = CGImage(width: height, height: width, bitsPerComponent: image.bitsPerComponent, bitsPerPixel: image.bitsPerPixel,
                                    bytesPerRow: targetRowBytes, space: colorSpace, bitmapInfo: image.bitmapInfo, provider: provider,
                                    decode: image.decode, shouldInterpolate: false, intent: image.renderingIntent)
        else { return try drawRotated(image, direction) }
        return rotated
    }

    /// The drawing fallback for pixel formats below one byte per pixel.
    static func drawRotated(_ image: CGImage, _ direction: ImageRotationDirection) throws -> CGImage {
        let width = image.height, height = image.width
        let hasAlpha = ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                      bitmapInfo: (hasAlpha ? CGImageAlphaInfo.premultipliedLast : CGImageAlphaInfo.noneSkipLast).rawValue)
        else { throw ExplorerError(.unsupported) }
        context.interpolationQuality = .none
        switch direction {
        case .right:
            context.translateBy(x: 0, y: CGFloat(height))
            context.rotate(by: -.pi / 2)
        case .left:
            context.translateBy(x: CGFloat(width), y: 0)
            context.rotate(by: .pi / 2)
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let result = context.makeImage() else { throw ExplorerError(.writeFailed) }
        return result
    }

    // MARK: - Metadata

    /// Writes a copy of an image without GPS, EXIF maker data and XMP (no re-encoding where
    /// ImageIO can copy the image source; otherwise the pixels are re-encoded without properties).
    public func writeCopyWithoutMetadata(of url: URL, to destination: URL) async throws(ExplorerError) {
        do {
            try await IntegrationSupport.runWithoutMaterializing(on: queue) {
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let type = CGImageSourceGetType(source),
                      let target = CGImageDestinationCreateWithURL(destination as CFURL, type, CGImageSourceGetCount(source), nil)
                else { throw ExplorerError(.readFailed, url: url) }
                let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
                let orientation = (properties?[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
                let options: [CFString: Any] = [
                    kCGImageDestinationMetadata: CGImageMetadataCreateMutable(),
                    kCGImageDestinationMergeMetadata: false,
                    kCGImageMetadataShouldExcludeGPS: true,
                    kCGImageMetadataShouldExcludeXMP: true,
                    kCGImageDestinationOrientation: orientation,
                ]
                if CGImageDestinationCopyImageSource(target, source, options as CFDictionary, nil) { return }
                guard let fallback = CGImageDestinationCreateWithURL(destination as CFURL, type, 1, nil),
                      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
                else { throw ExplorerError(.writeFailed, url: destination) }
                CGImageDestinationAddImage(fallback, image, [kCGImagePropertyOrientation: orientation] as CFDictionary)
                guard CGImageDestinationFinalize(fallback) else { throw ExplorerError(.writeFailed, url: destination) }
            }
        } catch {
            throw ExplorerError(error, url: url)
        }
    }
}
