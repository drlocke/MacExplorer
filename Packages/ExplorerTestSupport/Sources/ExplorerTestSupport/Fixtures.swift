import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Generates small but real media fixtures on demand (no binary files in the repository).
public enum Fixtures {
    /// Writes a PNG or JPEG image of `width` × `height` pixels. JPEGs get EXIF metadata
    /// (camera make/model, date taken, orientation) so metadata extraction can be tested.
    @discardableResult
    public static func writeImage(
        to url: URL,
        width: Int = 64,
        height: Int = 48,
        type: UTType = .png,
        cameraModel: String? = "FixtureCam 1",
        dateTaken: String? = "2024:05:17 10:30:00",
        orientation: Int = 1
    ) throws -> URL {
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw CocoaError(.fileWriteUnknown) }
        context.setFillColor(CGColor(srgbRed: 0.2, green: 0.5, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(srgbRed: 1, green: 0.8, blue: 0.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height / 2))
        guard let image = context.makeImage() else { throw CocoaError(.fileWriteUnknown) }

        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        var properties: [CFString: Any] = [kCGImagePropertyOrientation: orientation]
        if type == .jpeg {
            var tiff: [CFString: Any] = [kCGImagePropertyTIFFMake: "Fixture"]
            if let cameraModel { tiff[kCGImagePropertyTIFFModel] = cameraModel }
            properties[kCGImagePropertyTIFFDictionary] = tiff
            if let dateTaken { properties[kCGImagePropertyExifDictionary] = [kCGImagePropertyExifDateTimeOriginal: dateTaken] }
        }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        return url
    }

    /// Writes a PDF with `pages` pages, each showing its page number.
    @discardableResult
    public static func writePDF(to url: URL, pages: Int = 2, title: String = "Fixture") throws -> URL {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var box = CGRect(x: 0, y: 0, width: 200, height: 280)
        let info: [CFString: Any] = [kCGPDFContextTitle: title, kCGPDFContextAuthor: "MacExplorer Tests"]
        guard let context = CGContext(url as CFURL, mediaBox: &box, info as CFDictionary) else {
            throw CocoaError(.fileWriteUnknown)
        }
        for page in 1...max(1, pages) {
            context.beginPDFPage(nil)
            let graphics = NSGraphicsContext(cgContext: context, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = graphics
            ("Page \(page)" as NSString).draw(at: CGPoint(x: 20, y: 240), withAttributes: [.font: NSFont.systemFont(ofSize: 18)])
            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
        }
        context.closePDF()
        return url
    }

    /// Creates a ZIP archive of `sourceDirectory`'s contents at `archiveURL` with `ditto`.
    @discardableResult
    public static func writeZip(of sourceDirectory: URL, to archiveURL: URL, keepParent: Bool = false) throws -> URL {
        var arguments = ["-c", "-k", "--sequesterRsrc"]
        if keepParent { arguments.append("--keepParent") }
        arguments += [sourceDirectory.path, archiveURL.path]
        try run("/usr/bin/ditto", arguments)
        return archiveURL
    }

    /// Creates an archive with bsdtar; the format follows the extension (.7z, .tar.gz, .tar.xz, .zip).
    @discardableResult
    public static func writeArchive(of sourceDirectory: URL, to archiveURL: URL) throws -> URL {
        try run("/usr/bin/tar", ["-a", "-cf", archiveURL.path, "-C", sourceDirectory.path, "."])
        return archiveURL
    }

    /// Runs a command-line tool and throws when it exits with a non-zero status.
    @discardableResult
    public static func run(_ executable: String, _ arguments: [String], in directory: URL? = nil) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let directory { process.currentDirectoryURL = directory }
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self)
        guard process.terminationStatus == 0 else {
            throw NSError(domain: "Fixtures", code: Int(process.terminationStatus),
                          userInfo: [NSLocalizedDescriptionKey: "\(executable) \(arguments.joined(separator: " ")) failed: \(text)"])
        }
        return text
    }
}

/// A uniquely named pasteboard for clipboard tests; it never touches the general pasteboard.
public final class TestPasteboard: @unchecked Sendable {
    public let pasteboard: NSPasteboard

    public init() {
        pasteboard = NSPasteboard(name: NSPasteboard.Name("MacExplorerTests-\(UUID().uuidString)"))
        pasteboard.clearContents()
    }

    deinit {
        pasteboard.releaseGlobally()
    }
}
