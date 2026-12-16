import CoreGraphics
import CoreImage
import CoreVideo
import ExplorerCore
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

/// Produces a foreground (subject) mask of an image; tests inject a fake mask.
public protocol ForegroundMaskGenerating: Sendable {
    /// A grayscale mask of the image's size (white = subject), `nil` when no subject was found.
    func foregroundMask(for image: CGImage) async throws -> CGImage?
}

/// The production mask generator: Vision `GenerateForegroundInstanceMaskRequest` with all
/// instances, scaled to the image (on-device).
public struct VisionForegroundMaskGenerator: ForegroundMaskGenerating {
    public init() {}

    public func foregroundMask(for image: CGImage) async throws -> CGImage? {
        let handler = ImageRequestHandler(image)
        guard let observation = try await handler.perform(GenerateForegroundInstanceMaskRequest()), !observation.allInstances.isEmpty else {
            return nil
        }
        let buffer = try observation.generateScaledMask(for: observation.allInstances, scaledToImageFrom: handler)
        let mask = CIImage(cvPixelBuffer: buffer)
        return BackgroundActions.context.createCGImage(mask, from: mask.extent)
    }
}

/// The result of an action that wrote a new file next to the original.
public struct ImageActionOutput: Sendable, Hashable {
    /// The source image.
    public var source: URL
    /// The new file (selected in rename mode; undo moves it to the Trash).
    public var output: URL

    public init(source: URL, output: URL) {
        self.source = source
        self.output = output
    }
}

/// The result of Replace Original.
public struct ImageReplacement: Sendable, Hashable {
    public var url: URL
    /// The original, now in the Trash (undo puts it back).
    public var originalInTrash: URL

    public init(url: URL, originalInTrash: URL) {
        self.url = url
        self.originalInTrash = originalInTrash
    }
}

/// Remove Background (DEV-134) and Blur Background (DEV-132), on-device with Vision and
/// Core Image.
///
/// Output names follow the duplicate naming style: "Name - no background.png" /
/// „Name - ohne Hintergrund.png“ and "Name - blurred.jpg" / „Name - weichgezeichnet.jpg“, then
/// " (2)" (Windows style) or " 2" (Finder style) (§6.8.20 rule 4). Images are processed upright
/// (the orientation is applied) and written with orientation 1.
public final class BackgroundActions: Sendable {
    /// The default intensity of Blur Background (50 %).
    public static let defaultBlurIntensity = 0.5

    /// The image types of the AI Actions image group (JPEG, PNG, HEIC, TIFF, WebP; DEV-130).
    public static let supportedTypes: [UTType] = [.jpeg, .png, .heic, .heif, .tiff, .webP]

    static let context = CIContext(options: [.cacheIntermediates: false])

    private let maskGenerator: any ForegroundMaskGenerating
    private let trash: any ItemTrashing
    private let queue = IntegrationSupport.makeQueue("backgroundActions")

    public init(maskGenerator: any ForegroundMaskGenerating = VisionForegroundMaskGenerator(), trash: any ItemTrashing = FileManagerTrash()) {
        self.maskGenerator = maskGenerator
        self.trash = trash
    }

    /// Whether a file is one of the supported image types.
    public static func supports(_ url: URL) -> Bool {
        guard let type = ImageRotator.contentType(of: url) else { return false }
        return supportedTypes.contains { type.conforms(to: $0) }
    }

    /// "No subject was found in this image." / „In diesem Bild wurde kein Motiv gefunden.“
    public static var noSubjectMessage: String { loc("image.noSubject") }

    // MARK: - Remove Background (DEV-134)

    /// Creates "Name - no background.png" (PNG with alpha) next to each image; one job with
    /// progress. Images without a subject fail with `unsupported` and ``noSubjectMessage``.
    public func removeBackground(from urls: [URL], naming style: NameGenerator.Style,
                                 progress: @escaping @Sendable (Int, Int) -> Void = { _, _ in }) async -> [URL: Result<ImageActionOutput, ExplorerError>] {
        var results: [URL: Result<ImageActionOutput, ExplorerError>] = [:]
        for (index, url) in urls.enumerated() {
            do throws(ExplorerError) {
                results[url] = .success(try await removeBackground(from: url, naming: style))
            } catch {
                results[url] = .failure(error)
            }
            progress(index + 1, urls.count)
        }
        return results
    }

    /// Remove Background for one image.
    public func removeBackground(from url: URL, naming style: NameGenerator.Style) async throws(ExplorerError) -> ImageActionOutput {
        let image = try await uprightImage(of: url)
        let mask = try await mask(for: image, url: url)
        let base = NameGenerator.split(url.lastPathComponent, isFolder: false).base + loc("image.suffix.noBackground") // lint:allow file name: base name, then the localized suffix
        let queue = queue
        do {
            let output: URL = try await IntegrationSupport.run(on: queue) {
                let cutOut = try Self.cutOut(image, mask: mask)
                let destination = ActionOutputNaming.uniqueURL(in: url.deletingLastPathComponent(), baseName: base, pathExtension: "png", style: style)
                try Self.write(cutOut, to: destination, type: .png, properties: nil)
                return destination
            }
            return ImageActionOutput(source: url, output: output)
        } catch {
            throw ExplorerError(error, url: url)
        }
    }

    // MARK: - Blur Background (DEV-132)

    /// The blurred image for the sheet's before/after preview.
    public func blurredImage(of url: URL, intensity: Double = BackgroundActions.defaultBlurIntensity) async throws(ExplorerError) -> CGImage {
        let image = try await uprightImage(of: url)
        let mask = try await mask(for: image, url: url)
        do {
            return try await IntegrationSupport.run(on: queue) { try Self.blur(image, mask: mask, intensity: intensity) }
        } catch {
            throw ExplorerError(error, url: url)
        }
    }

    /// [Save as Copy] (default): "Name - blurred.jpg" next to the original, in the source format
    /// with its metadata.
    public func saveBlurredCopy(of url: URL, intensity: Double = BackgroundActions.defaultBlurIntensity,
                                naming style: NameGenerator.Style) async throws(ExplorerError) -> ImageActionOutput {
        let blurred = try await blurredImage(of: url, intensity: intensity)
        let split = NameGenerator.split(url.lastPathComponent, isFolder: false)
        let base = split.base + loc("image.suffix.blurred") // lint:allow file name: base name, then the localized suffix
        do {
            let output: URL = try await IntegrationSupport.run(on: queue) {
                let (type, properties) = Self.formatAndProperties(of: url)
                let destination = ActionOutputNaming.uniqueURL(in: url.deletingLastPathComponent(), baseName: base,
                                                               pathExtension: split.pathExtension ?? (type.preferredFilenameExtension ?? "png"), style: style)
                try Self.write(blurred, to: destination, type: type, properties: properties)
                return destination
            }
            return ImageActionOutput(source: url, output: output)
        } catch {
            throw ExplorerError(error, url: url)
        }
    }

    /// [Replace Original] (after the confirmation): writes the blurred image over the original;
    /// the original goes to the Trash so undo can restore it.
    public func replaceWithBlurred(_ url: URL, intensity: Double = BackgroundActions.defaultBlurIntensity) async throws(ExplorerError) -> ImageReplacement {
        let blurred = try await blurredImage(of: url, intensity: intensity)
        let trash = trash
        do {
            let trashed: URL = try await IntegrationSupport.run(on: queue) {
                let (type, properties) = Self.formatAndProperties(of: url)
                let folder = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true)
                defer { try? FileManager.default.removeItem(at: folder) }
                let temporary = folder.appendingPathComponent(url.lastPathComponent) // posix-name: the item's on-disk name
                try Self.write(blurred, to: temporary, type: type, properties: properties)
                let original = try trash.trashItem(at: url)
                try FileManager.default.moveItem(at: temporary, to: url)
                return original
            }
            return ImageReplacement(url: url, originalInTrash: trashed)
        } catch {
            throw ExplorerError(error, url: url)
        }
    }

    // MARK: - Image processing

    private func uprightImage(of url: URL) async throws(ExplorerError) -> CGImage {
        do {
            return try await IntegrationSupport.runWithoutMaterializing(on: queue) { try Self.loadUpright(url) }
        } catch {
            throw ExplorerError(error, url: url)
        }
    }

    private func mask(for image: CGImage, url: URL) async throws(ExplorerError) -> CGImage {
        let found: CGImage?
        do {
            found = try await maskGenerator.foregroundMask(for: image)
        } catch {
            throw ExplorerError(error, url: url)
        }
        guard let found else {
            throw ExplorerError(.unsupported, url: url, underlyingDescription: Self.noSubjectMessage)
        }
        return found
    }

    /// The image with its orientation applied.
    static func loadUpright(_ url: URL) throws -> CGImage {
        guard let image = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]),
              let cgImage = context.createCGImage(image, from: image.extent)
        else { throw ExplorerError(.readFailed, url: url) }
        return cgImage
    }

    /// The image with the background made transparent.
    static func cutOut(_ image: CGImage, mask: CGImage) throws -> CGImage {
        let input = CIImage(cgImage: image)
        let scaledMask = scaled(CIImage(cgImage: mask), to: input.extent)
        let clear = CIImage(color: .clear).cropped(to: input.extent)
        guard let filter = CIFilter(name: "CIBlendWithMask") else { throw ExplorerError(.unsupported) }
        filter.setValue(input, forKey: kCIInputImageKey)
        filter.setValue(clear, forKey: kCIInputBackgroundImageKey)
        filter.setValue(scaledMask, forKey: kCIInputMaskImageKey)
        guard let output = filter.outputImage,
              let result = context.createCGImage(output, from: input.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        else { throw ExplorerError(.writeFailed) }
        return result
    }

    /// The image with the background blurred (`CIMaskedVariableBlur` on the inverted mask).
    static func blur(_ image: CGImage, mask: CGImage, intensity: Double) throws -> CGImage {
        let input = CIImage(cgImage: image)
        let background = scaled(CIImage(cgImage: mask), to: input.extent).applyingFilter("CIColorInvert")
        let radius = max(1, min(1, max(0, intensity)) * 0.05 * Double(min(image.width, image.height)))
        guard let filter = CIFilter(name: "CIMaskedVariableBlur") else { throw ExplorerError(.unsupported) }
        filter.setValue(input.clampedToExtent(), forKey: kCIInputImageKey)
        filter.setValue(background, forKey: "inputMask")
        filter.setValue(radius, forKey: kCIInputRadiusKey)
        guard let output = filter.outputImage?.cropped(to: input.extent),
              let result = context.createCGImage(output, from: input.extent)
        else { throw ExplorerError(.writeFailed) }
        return result
    }

    static func scaled(_ mask: CIImage, to extent: CGRect) -> CIImage {
        guard mask.extent.width > 0, mask.extent.height > 0 else { return mask }
        return mask.transformed(by: CGAffineTransform(scaleX: extent.width / mask.extent.width, y: extent.height / mask.extent.height))
    }

    /// The source format and its metadata (orientation reset to 1, since pixels are upright).
    static func formatAndProperties(of url: URL) -> (UTType, [CFString: Any]?) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let identifier = CGImageSourceGetType(source) as String?,
              let type = UTType(identifier), ((CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? []).contains(identifier)
        else { return (.png, nil) }
        var properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        properties?[kCGImagePropertyOrientation] = 1
        if var tiff = properties?[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = 1
            properties?[kCGImagePropertyTIFFDictionary] = tiff
        }
        properties?[kCGImagePropertyPixelWidth] = nil
        properties?[kCGImagePropertyPixelHeight] = nil
        if type.conforms(to: .jpeg) || type.conforms(to: .heic) { properties?[kCGImageDestinationLossyCompressionQuality] = 0.92 }
        return (type, properties)
    }

    static func write(_ image: CGImage, to url: URL, type: UTType, properties: [CFString: Any]?) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
            throw ExplorerError(.writeFailed, url: url)
        }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary?)
        guard CGImageDestinationFinalize(destination) else { throw ExplorerError(.writeFailed, url: url) }
    }
}
