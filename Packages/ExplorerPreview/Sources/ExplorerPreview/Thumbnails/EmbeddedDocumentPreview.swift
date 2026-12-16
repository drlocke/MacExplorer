import Compression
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

/// A minimal read-only ZIP reader for the embedded preview of iWork documents: the central
/// directory is parsed with ExplorerCore's `ZipFormat`, stored and deflated entries are read.
struct EmbeddedZip {
    enum ReaderError: Error {
        case notZip
        case truncated
        case corrupt
    }

    let url: URL
    let fileSize: UInt64
    private let records: [String: ZipFormat.CentralDirectoryEntry]

    /// Reads the central directory (blocking).
    init(url: URL) throws {
        self.url = url
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let head = try handle.read(upToCount: 4), head.elementsEqual([0x50, 0x4B, 0x03, 0x04]) else { throw ReaderError.notZip }
        let size = try handle.seekToEnd()
        fileSize = size
        let tailLength = min(UInt64(ZipFormat.maximumTailLength), size)
        try handle.seek(toOffset: size - tailLength)
        let tail = try handle.read(upToCount: Int(tailLength)) ?? Data()
        var end = try ZipFormat.locateEndOfCentralDirectory(inTail: tail, tailOffset: size - tailLength)
        if let zip64Offset = end.zip64RecordOffset {
            try handle.seek(toOffset: zip64Offset)
            let record = try handle.read(upToCount: ZipFormat.zip64EndOfCentralDirectoryLength) ?? Data()
            try end.applyZip64EndOfCentralDirectory(record)
        }
        guard end.centralDirectoryOffset + end.centralDirectorySize <= size else { throw ReaderError.truncated }
        try handle.seek(toOffset: end.centralDirectoryOffset)
        let directory = try handle.read(upToCount: Int(end.centralDirectorySize)) ?? Data()
        var records: [String: ZipFormat.CentralDirectoryEntry] = [:]
        for record in try ZipFormat.parseCentralDirectory(directory, expectedCount: Int(end.totalEntries)) {
            let name = record.name()
            records[name.hasPrefix("/") ? String(name.drop { $0 == "/" }) : name] = record
        }
        self.records = records
    }

    /// The uncompressed bytes of the entry at `path`; `nil` when it is missing, encrypted,
    /// larger than `maximumSize` or unreadable.
    func data(at path: String, maximumSize: Int) -> Data? {
        guard let record = records[path], !record.isEncrypted, record.uncompressedSize <= UInt64(maximumSize) else { return nil }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        do {
            try handle.seek(toOffset: record.localHeaderOffset)
            guard let header = try handle.read(upToCount: ZipFormat.localFileHeaderLength), header.count == ZipFormat.localFileHeaderLength,
                  header.prefix(4).elementsEqual([0x50, 0x4B, 0x03, 0x04]) else { return nil }
            let nameLength = UInt64(header[header.startIndex + 26]) | UInt64(header[header.startIndex + 27]) << 8
            let extraLength = UInt64(header[header.startIndex + 28]) | UInt64(header[header.startIndex + 29]) << 8
            let dataOffset = record.localHeaderOffset + UInt64(ZipFormat.localFileHeaderLength) + nameLength + extraLength
            guard dataOffset + record.compressedSize <= fileSize else { return nil }
            try handle.seek(toOffset: dataOffset)
            let compressed = try handle.read(upToCount: Int(record.compressedSize)) ?? Data()
            guard compressed.count == Int(record.compressedSize) else { return nil }
            switch record.method {
            case .stored: return compressed
            case .deflated: return try Self.inflate(compressed, maximumSize: maximumSize)
            default: return nil
            }
        } catch {
            return nil
        }
    }

    /// Inflates a raw DEFLATE stream (RFC 1951, `COMPRESSION_ZLIB`).
    static func inflate(_ data: Data, maximumSize: Int) throws -> Data {
        var output = Data()
        let filter = try OutputFilter(.decompress, using: .zlib) { chunk in
            if let chunk { output.append(chunk) }
        }
        var offset = 0
        let step = 256 * 1_024
        while offset < data.count {
            let end = min(offset + step, data.count)
            try filter.write(data[data.startIndex + offset..<data.startIndex + end])
            offset = end
            guard output.count <= maximumSize else { throw ReaderError.corrupt }
        }
        try filter.finalize()
        guard output.count <= maximumSize else { throw ReaderError.corrupt }
        return output
    }
}
