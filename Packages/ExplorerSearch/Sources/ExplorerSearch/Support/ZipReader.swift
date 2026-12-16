import Compression
import ExplorerCore
import Foundation

/// A minimal read-only ZIP reader for the metadata and text readers (OOXML, ODF) and the
/// fallback archive lister: it parses the central directory with ExplorerCore's `ZipFormat` and
/// inflates stored and deflated entries with the Compression framework.
///
/// All calls are blocking; callers run them on private dispatch queues.
struct ZipReader {
    /// One entry of the central directory with its decoded name.
    struct Entry: Hashable, Sendable {
        var path: String
        var record: ZipFormat.CentralDirectoryEntry

        var isDirectory: Bool { record.isDirectory || path.hasSuffix("/") }
    }

    enum ReaderError: Error {
        case unsupportedMethod
        case encrypted
        case tooLarge
        case truncated
        case corrupt
    }

    let url: URL
    let entries: [Entry]
    let fileSize: UInt64
    private let entryIndex: [String: Int]

    /// Reads the central directory of the archive at `url`.
    init(url: URL, maximumEntries: Int = 1_000_000) throws {
        self.url = url
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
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
        guard end.totalEntries <= UInt64(maximumEntries) else { throw ReaderError.tooLarge }
        guard end.centralDirectoryOffset + end.centralDirectorySize <= size else { throw ReaderError.truncated }
        try handle.seek(toOffset: end.centralDirectoryOffset)
        let directory = try handle.read(upToCount: Int(end.centralDirectorySize)) ?? Data()
        let records = try ZipFormat.parseCentralDirectory(directory, expectedCount: Int(end.totalEntries))
        var entries: [Entry] = []
        entries.reserveCapacity(records.count)
        var index: [String: Int] = [:]
        for record in records {
            let name = record.name()
            let path = name.hasPrefix("/") ? String(name.drop { $0 == "/" }) : name
            index[path] = entries.count
            entries.append(Entry(path: path, record: record))
        }
        self.entries = entries
        entryIndex = index
    }

    /// Whether the file starts with a ZIP local header or is an empty archive.
    static func isZip(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 4), head.count == 4 else { return false }
        return head.elementsEqual([0x50, 0x4B, 0x03, 0x04]) || head.elementsEqual([0x50, 0x4B, 0x05, 0x06])
    }

    /// The entry at `path` ("word/document.xml").
    func entry(_ path: String) -> Entry? {
        entryIndex[path].map { entries[$0] }
    }

    /// The entries whose path matches `predicate`, in archive order.
    func entries(where predicate: (String) -> Bool) -> [Entry] {
        entries.filter { predicate($0.path) }
    }

    /// The uncompressed bytes of an entry, at most `maximumSize` bytes.
    func data(of entry: Entry, maximumSize: Int64 = 64 * 1_048_576) throws -> Data {
        let record = entry.record
        guard !record.isEncrypted else { throw ReaderError.encrypted }
        guard record.uncompressedSize <= UInt64(maximumSize) else { throw ReaderError.tooLarge }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        try handle.seek(toOffset: record.localHeaderOffset)
        guard let header = try handle.read(upToCount: ZipFormat.localFileHeaderLength), header.count == ZipFormat.localFileHeaderLength,
              header.prefix(4).elementsEqual([0x50, 0x4B, 0x03, 0x04]) else { throw ReaderError.corrupt }
        let nameLength = UInt64(header[header.startIndex + 26]) | UInt64(header[header.startIndex + 27]) << 8
        let extraLength = UInt64(header[header.startIndex + 28]) | UInt64(header[header.startIndex + 29]) << 8
        let dataOffset = record.localHeaderOffset + UInt64(ZipFormat.localFileHeaderLength) + nameLength + extraLength
        guard dataOffset + record.compressedSize <= fileSize else { throw ReaderError.truncated }
        try handle.seek(toOffset: dataOffset)
        let compressed = try handle.read(upToCount: Int(record.compressedSize)) ?? Data()
        guard compressed.count == Int(record.compressedSize) else { throw ReaderError.truncated }
        switch record.method {
        case .stored:
            return compressed
        case .deflated:
            return try Self.inflate(compressed, expectedSize: Int(record.uncompressedSize), maximumSize: Int(maximumSize))
        default:
            throw ReaderError.unsupportedMethod
        }
    }

    /// The uncompressed bytes of the entry at `path`, `nil` when it does not exist or cannot be read.
    func data(at path: String, maximumSize: Int64 = 64 * 1_048_576) -> Data? {
        guard let entry = entry(path) else { return nil }
        return try? data(of: entry, maximumSize: maximumSize)
    }

    /// Inflates a raw DEFLATE stream (RFC 1951, `COMPRESSION_ZLIB`).
    static func inflate(_ data: Data, expectedSize: Int, maximumSize: Int) throws -> Data {
        var output = Data()
        output.reserveCapacity(min(max(expectedSize, 0), maximumSize))
        let filter = try OutputFilter(.decompress, using: .zlib) { chunk in
            if let chunk { output.append(chunk) }
        }
        var offset = 0
        let step = 256 * 1_024
        while offset < data.count {
            let end = min(offset + step, data.count)
            try filter.write(data[data.startIndex + offset..<data.startIndex + end])
            offset = end
            guard output.count <= maximumSize else { throw ReaderError.tooLarge }
        }
        try filter.finalize()
        guard output.count <= maximumSize else { throw ReaderError.tooLarge }
        return output
    }
}
