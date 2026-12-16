import AppKit
import ExplorerCore
import ExplorerSystem
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

// The image services of the `image.*` commands (DEV-131 … DEV-146, MAC-G009, CMD-257): lossless
// rotation, the Vision background actions, desktop pictures, Convert Image… and Create PDF.

/// A target format of Convert Image… (CMD-257).
public nonisolated enum ImageConversionFormat: String, Hashable, Sendable, CaseIterable {
    case jpeg, png, heic, tiff

    /// The file type written.
    public var contentType: UTType {
        switch self {
        case .jpeg: .jpeg
        case .png: .png
        case .heic: .heic
        case .tiff: .tiff
        }
    }

    /// The file name extension.
    public var pathExtension: String {
        switch self {
        case .jpeg: "jpg"
        case .png: "png"
        case .heic: "heic"
        case .tiff: "tiff"
        }
    }

    /// The button title (the format's common name, identical in English and German).
    public var title: String {
        switch self {
        case .jpeg: "JPEG"
        case .png: "PNG"
        case .heic: "HEIF"
        case .tiff: "TIFF"
        }
    }
}

/// A picture size of Mail Recipient's Attach Files sheet (DEV-141), in Windows order.
public nonisolated enum MailPictureSize: String, Hashable, Sendable, CaseIterable {
    case smaller, small, medium, large, original

    /// The nominal size of the choice (`nil`: the originals).
    public var dimensions: (width: Int, height: Int)? {
        switch self {
        case .smaller: (640, 480)
        case .small: (800, 600)
        case .medium: (1_024, 768)
        case .large: (1_280, 1_024)
        case .original: nil
        }
    }

    /// The longer edge of the resized copies (`nil`: the originals are attached).
    public var longerEdge: Int? { dimensions?.width }

    /// "Medium: 1024 × 768" / „Mittel: 1024 × 768“, "Original Size" / „Originalgröße“.
    public var title: String {
        guard let (width, height) = dimensions else { return loc("share.mail.pictureSize.original") }
        let size = "\(width) × \(height)"
        return switch self {
        case .smaller: loc("share.mail.pictureSize.smaller \(size)")
        case .small: loc("share.mail.pictureSize.small \(size)")
        case .medium: loc("share.mail.pictureSize.medium \(size)")
        default: loc("share.mail.pictureSize.large \(size)")
        }
    }
}

/// What the Attach Files sheet of Mail Recipient shows (DEV-141): the pictures that can be
/// sent smaller, the other files and the estimated total of the attachments per choice.
public nonisolated struct AttachFilesRequest: Hashable, Sendable {
    /// The pictures of the selection.
    public var pictures: [URL]
    /// The other selected files (attached unchanged).
    public var otherFiles: [URL]
    /// The estimated total size of all attachments per choice, in bytes.
    public var estimatedTotals: [MailPictureSize: Int64]
    /// The preselected choice (Medium, as in Windows).
    public var defaultSize: MailPictureSize

    /// A request.
    public init(pictures: [URL], otherFiles: [URL], estimatedTotals: [MailPictureSize: Int64], defaultSize: MailPictureSize = .medium) {
        self.pictures = pictures
        self.otherFiles = otherFiles
        self.estimatedTotals = estimatedTotals
        self.defaultSize = defaultSize
    }

    /// "Attach Files" / „Dateien anhängen“.
    public static var title: String { loc("share.mail.attachFiles.title") }
    /// "Picture size:" / „Bildgröße:“.
    public static var pictureSizeLabel: String { loc("share.mail.attachFiles.pictureSize") }
    /// "Attach" / „Anhängen“.
    public static var attachButton: String { loc("share.mail.attachFiles.attach") }
    /// "Total estimated size: 1.2 MB" / „Geschätzte Gesamtgröße: 1,2 MB“ for a formatted size.
    public static func estimatedSizeText(_ formattedSize: String) -> String { loc("share.mail.attachFiles.estimatedSize \(formattedSize)") }
}

/// Image files: rotation, background actions, desktop pictures and conversions (ExplorerSystem's
/// `ImageRotator`, `BackgroundActions`, `DesktopPictureService` and ImageIO/PDFKit writers).
public nonisolated protocol ImageServicing: Sendable {
    /// Rotates images in place; `progress(completed, total)` after each file.
    func rotate(_ urls: [URL], direction: ImageRotationDirection,
                progress: @escaping @Sendable (Int, Int) -> Void) async -> [URL: Result<ImageRotationMethod, ExplorerError>]
    /// Remove Background: "Name - no background.png" next to each image (DEV-134).
    func removeBackground(from urls: [URL], naming: NameGenerator.Style,
                          progress: @escaping @Sendable (Int, Int) -> Void) async -> [URL: Result<ImageActionOutput, ExplorerError>]
    /// Blur Background ▸ Save as Copy (DEV-132).
    func saveBlurredCopy(of url: URL, naming: NameGenerator.Style) async throws(ExplorerError) -> URL
    /// Blur Background ▸ Replace Original (the original goes to the Trash).
    func replaceWithBlurred(_ url: URL) async throws(ExplorerError) -> ImageReplacement
    /// Set as Desktop Picture (DEV-144).
    func setDesktopPicture(_ images: [URL], target: DesktopPictureTarget, mode: DesktopPictureMode) async throws(ExplorerError)
    /// Convert Image…: a copy in `format` next to each image ("Photo.jpg" → "Photo.png").
    func convert(_ urls: [URL], to format: ImageConversionFormat, naming: NameGenerator.Style,
                 progress: @escaping @Sendable (Int, Int) -> Void) async -> [URL: Result<URL, ExplorerError>]
    /// Create PDF: one PDF with a page per image, named after the first image.
    func createPDF(from urls: [URL], naming: NameGenerator.Style) async throws(ExplorerError) -> URL
    /// The estimated total size of Mail Recipient's attachments per picture size (DEV-141).
    func mailAttachmentEstimates(pictures: [URL], otherFiles: [URL]) async -> [MailPictureSize: Int64]
    /// Copies of pictures whose longer edge is at most `size.longerEdge`, with the EXIF
    /// orientation applied, in a new temporary folder, in the order of `pictures` (pictures that
    /// are small enough are attached as they are).
    func resizeForMail(_ pictures: [URL], size: MailPictureSize) async throws(ExplorerError) -> [URL]
}

/// The production ``ImageServicing``.
public nonisolated final class LiveImageServices: ImageServicing {
    private let rotator = ImageRotator()
    private let background = BackgroundActions()
    private let desktop: DesktopPictureService
    private let queue = DispatchQueue(label: "de.macexplorer.commands.images")

    /// The services; `desktop` keeps the desktop-picture rotation of the running app.
    public init(desktop: DesktopPictureService = DesktopPictureService()) {
        self.desktop = desktop
    }

    public func rotate(_ urls: [URL], direction: ImageRotationDirection,
                       progress: @escaping @Sendable (Int, Int) -> Void) async -> [URL: Result<ImageRotationMethod, ExplorerError>] {
        await rotator.rotate(urls, direction, progress: progress)
    }

    public func removeBackground(from urls: [URL], naming: NameGenerator.Style,
                                 progress: @escaping @Sendable (Int, Int) -> Void) async -> [URL: Result<ImageActionOutput, ExplorerError>] {
        await background.removeBackground(from: urls, naming: naming, progress: progress)
    }

    public func saveBlurredCopy(of url: URL, naming: NameGenerator.Style) async throws(ExplorerError) -> URL {
        try await background.saveBlurredCopy(of: url, naming: naming).output
    }

    public func replaceWithBlurred(_ url: URL) async throws(ExplorerError) -> ImageReplacement {
        try await background.replaceWithBlurred(url)
    }

    public func setDesktopPicture(_ images: [URL], target: DesktopPictureTarget, mode: DesktopPictureMode) async throws(ExplorerError) {
        try await desktop.setDesktopPicture(images, target: target, mode: mode)
    }

    public func convert(_ urls: [URL], to format: ImageConversionFormat, naming: NameGenerator.Style,
                        progress: @escaping @Sendable (Int, Int) -> Void) async -> [URL: Result<URL, ExplorerError>] {
        var results: [URL: Result<URL, ExplorerError>] = [:]
        for (index, url) in urls.enumerated() {
            let result: Result<URL, ExplorerError> = await withCheckedContinuation { continuation in
                queue.async {
                    do {
                        continuation.resume(returning: .success(try ImageConversion.convert(url, to: format, naming: naming)))
                    } catch {
                        continuation.resume(returning: .failure(ExplorerError(error, url: url)))
                    }
                }
            }
            results[url] = result
            progress(index + 1, urls.count)
        }
        return results
    }

    public func createPDF(from urls: [URL], naming: NameGenerator.Style) async throws(ExplorerError) -> URL {
        let result: Result<URL, ExplorerError> = await withCheckedContinuation { continuation in
            queue.async {
                do {
                    continuation.resume(returning: .success(try ImageConversion.makePDF(from: urls, naming: naming)))
                } catch {
                    continuation.resume(returning: .failure(ExplorerError(error, url: urls.first)))
                }
            }
        }
        return try result.get()
    }

    public func mailAttachmentEstimates(pictures: [URL], otherFiles: [URL]) async -> [MailPictureSize: Int64] {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: MailPictureResizer.estimates(pictures: pictures, otherFiles: otherFiles))
            }
        }
    }

    public func resizeForMail(_ pictures: [URL], size: MailPictureSize) async throws(ExplorerError) -> [URL] {
        let result: Result<[URL], ExplorerError> = await withCheckedContinuation { continuation in
            queue.async {
                do {
                    continuation.resume(returning: .success(try MailPictureResizer.resize(pictures, size: size)))
                } catch let error as ExplorerError {
                    continuation.resume(returning: .failure(error))
                } catch {
                    continuation.resume(returning: .failure(ExplorerError(error, url: pictures.first)))
                }
            }
        }
        return try result.get()
    }
}

/// The ImageIO resizing of Mail Recipient (DEV-141, blocking; called on a private serial
/// queue): `CGImageSourceCreateThumbnailAtIndex` with the longer edge as maximum pixel size and
/// the EXIF transform applied, written as JPEG (PNG for pictures with transparency).
nonisolated enum MailPictureResizer {
    /// The bytes per pixel of the size estimate of a resized JPEG copy (quality 0.8).
    static let estimatedBytesPerPixel = 0.25
    /// The JPEG quality of the resized copies.
    static let jpegQuality = 0.8

    /// The pixel size of an image, `nil` when ImageIO cannot read it.
    static func pixelSize(of url: URL) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int else {
            return nil
        }
        return (width, height)
    }

    private static func fileSize(of url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }

    /// The estimated size of one picture sent at a size.
    static func estimatedSize(fileSize: Int64, pixels: (width: Int, height: Int)?, size: MailPictureSize) -> Int64 {
        guard let edge = size.longerEdge, let pixels, max(pixels.width, pixels.height) > edge else { return fileSize }
        let scale = Double(edge) / Double(max(pixels.width, pixels.height))
        let resizedPixels = Double(pixels.width) * Double(pixels.height) * scale * scale
        return min(fileSize, Int64(resizedPixels * estimatedBytesPerPixel))
    }

    /// The estimated totals per choice.
    static func estimates(pictures: [URL], otherFiles: [URL]) -> [MailPictureSize: Int64] {
        let others = otherFiles.reduce(Int64(0)) { $0 + fileSize(of: $1) }
        let facts = pictures.map { (fileSize(of: $0), pixelSize(of: $0)) }
        var totals: [MailPictureSize: Int64] = [:]
        for size in MailPictureSize.allCases {
            totals[size] = others + facts.reduce(Int64(0)) { $0 + estimatedSize(fileSize: $1.0, pixels: $1.1, size: size) }
        }
        return totals
    }

    /// Writes the resized copies into a new folder in the temporary directory.
    static func resize(_ pictures: [URL], size: MailPictureSize) throws -> [URL] {
        guard let edge = size.longerEdge else { return pictures }
        let folder = FileManager.default.temporaryDirectory.appending(component: "MacExplorer Mail Attachments", directoryHint: .isDirectory)
            .appending(component: UUID().uuidString, directoryHint: .isDirectory) // posix-name: generated UUID
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var used: Set<String> = []
        return try pictures.map { picture in
            guard let pixels = pixelSize(of: picture), max(pixels.width, pixels.height) > edge,
                  let source = CGImageSourceCreateWithURL(picture as CFURL, nil) else { return picture }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: edge,
                kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true,
            ]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw ExplorerError(.unsupported, url: picture) }
            let hasAlpha = ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
            let type: UTType = hasAlpha ? .png : .jpeg
            let pathExtension = hasAlpha ? "png" : "jpg"
            let base = NameGenerator.split(picture.lastPathComponent, isFolder: false).base
            var name = base + "." + pathExtension
            var counter = 2
            while used.contains(name.lowercased()) {
                name = "\(base) (\(counter))." + pathExtension
                counter += 1
            }
            used.insert(name.lowercased())
            let output = folder.appending(component: name) // posix-name: built from the picture's POSIX name
            guard let writer = CGImageDestinationCreateWithURL(output as CFURL, type.identifier as CFString, 1, nil) else {
                throw ExplorerError(.writeFailed, url: output)
            }
            CGImageDestinationAddImage(writer, image, hasAlpha ? nil : [kCGImageDestinationLossyCompressionQuality: jpegQuality] as CFDictionary)
            guard CGImageDestinationFinalize(writer) else { throw ExplorerError(.writeFailed, url: output) }
            return output
        }
    }
}

/// ImageIO and PDFKit writers of Convert Image… and Create PDF (blocking; called on a private
/// serial queue).
nonisolated enum ImageConversion {
    /// The name of a converted copy: the source's base name with the new extension, unique in
    /// the folder ("Photo.png", "Photo (2).png").
    static func destination(for url: URL, pathExtension: String, naming: NameGenerator.Style) -> URL {
        let folder = url.deletingLastPathComponent()
        let base = NameGenerator.split(url.lastPathComponent, isFolder: false).base
        let name = NameGenerator(style: naming).uniqueName(for: base + "." + pathExtension, isFolder: false, strategy: .numbered) { candidate in
            FileManager.default.fileExists(atPath: folder.appending(component: candidate).path(percentEncoded: false)) // posix-name: from the POSIX base name
        }
        return folder.appending(component: name) // posix-name: from the POSIX base name
    }

    /// Writes a copy of an image in another format; EXIF orientation and the metadata are kept.
    static func convert(_ url: URL, to format: ImageConversionFormat, naming: NameGenerator.Style) throws -> URL {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 else {
            throw ExplorerError(.unsupported, url: url)
        }
        let output = destination(for: url, pathExtension: format.pathExtension, naming: naming)
        let temporary = output.deletingLastPathComponent().appending(component: "." + UUID().uuidString + "." + format.pathExtension) // posix-name: generated UUID
        guard let writer = CGImageDestinationCreateWithURL(temporary as CFURL, format.contentType.identifier as CFString, 1, nil) else {
            throw ExplorerError(.unsupported, url: url)
        }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)
        CGImageDestinationAddImageFromSource(writer, source, 0, properties)
        guard CGImageDestinationFinalize(writer) else {
            try? FileManager.default.removeItem(at: temporary)
            throw ExplorerError(.writeFailed, url: output)
        }
        try FileManager.default.moveItem(at: temporary, to: output)
        return output
    }

    /// Writes one PDF with a page per image (each page has the image's pixel size in points).
    static func makePDF(from urls: [URL], naming: NameGenerator.Style) throws -> URL {
        guard let first = urls.first else { throw ExplorerError(.notFound) }
        let document = PDFDocument()
        for url in urls {
            guard let image = NSImage(contentsOf: url), let page = PDFPage(image: image) else { throw ExplorerError(.unsupported, url: url) }
            document.insert(page, at: document.pageCount)
        }
        let output = destination(for: first, pathExtension: "pdf", naming: naming)
        guard document.write(to: output) else { throw ExplorerError(.writeFailed, url: output) }
        return output
    }
}
