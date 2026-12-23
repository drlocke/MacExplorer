import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// The preview image that Pages, Keynote and Numbers embed in their documents (VIEW-153).
///
/// The iWork Quick Look thumbnail extension ships inside the iWork apps, so on a Mac without
/// them Quick Look has no thumbnail for these documents. Every iWork document carries its own
/// rendering of the first page or slide, which is what Quick Look shows as well:
/// `preview.jpg` (with the smaller `preview-web.jpg` and `preview-micro.jpg`) in the formats
/// since 2013, and `QuickLook/Thumbnail.jpg` in the '09 formats. Documents are stored either
/// as a single ZIP file or as a package folder; both are read.
///
/// All calls are blocking reads; callers run them on a ``BlockingWorkQueue`` (dataless policy
/// off), and never for dataless files.
enum EmbeddedDocumentPreview {
    /// The file name extensions of iWork documents.
    static let extensions: Set<String> = ["pages", "key", "numbers"]

    /// The embedded images in order of preference (largest first).
    static let candidatePaths = [
        "preview.jpg", "preview-web.jpg", "QuickLook/Thumbnail.jpg", "QuickLook/Thumbnail.png", "QuickLook/Preview.jpg", "preview-micro.jpg",
    ]

    /// The largest embedded image that is read (a first page is a few hundred kilobytes).
    static let maximumImageSize = 32 * 1_048_576

    /// Whether the document is an iWork document (by type identifier or extension; the types
    /// are declared by the iWork apps, so they may be dynamic on a Mac without them).
    static func handles(_ url: URL, contentType: UTType?) -> Bool {
        if let identifier = contentType?.identifier, identifier.hasPrefix("com.apple.iwork.") { return true }
        return extensions.contains(url.pathExtension.lowercased())
    }

    /// The bytes of the embedded preview image, `nil` when the document has none (or is not an
    /// iWork document at all, for example a `.key` certificate file).
    static func imageData(of url: URL) -> Data? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false), isDirectory: &isDirectory) else { return nil }
        if isDirectory.boolValue {
            for path in candidatePaths {
                let file = url.appending(path: path, directoryHint: .notDirectory)
                guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0, size <= maximumImageSize else { continue }
                if let data = try? Data(contentsOf: file, options: .mappedIfSafe) { return data }
            }
            return nil
        }
        guard let archive = try? EmbeddedZip(url: url) else { return nil }
        for path in candidatePaths {
            if let data = archive.data(at: path, maximumSize: maximumImageSize) { return data }
        }
        return nil
    }
}
