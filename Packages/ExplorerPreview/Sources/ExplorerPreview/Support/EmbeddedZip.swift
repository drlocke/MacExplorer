import Compression
import ExplorerCore
import Foundation

/// A minimal read-only ZIP reader for documents that are ZIP packages (the embedded preview of
/// iWork documents, 3MF models): the central directory is parsed with ExplorerCore's `ZipFormat`,
/// stored and deflated entries are read. Every offset and size comes from an untrusted file and is
/// checked against the file's size and the caller's limit.
struct EmbeddedZip {
    enum ReaderError: Error {
        case notZip
        case truncated
        case corrupt
    }

    /// The largest central directory that is read (about 500,000 entries).
    static let maximumDirectorySize: UInt64 = 32 << 20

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
            guard zip64Offset < size else { throw ReaderError.truncated }
            try handle.seek(toOffset: zip64Offset)
            let record = try handle.read(upToCount: ZipFormat.zip64EndOfCentralDirectoryLength) ?? Data()
            try end.applyZip64EndOfCentralDirectory(record)
        }
        guard end.centralDirectorySize <= Self.maximumDirectorySize, end.totalEntries <= end.centralDirectorySize else { throw ReaderError.corrupt }
        guard end.centralDirectoryOffset <= size, end.centralDirectorySize <= size - end.centralDirectoryOffset else { throw ReaderError.truncated }
        try handle.seek(toOffset: end.centralDirectoryOffset)
        let directory = try handle.read(upToCount: Int(end.centralDirectorySize)) ?? Data()
        var records: [String: ZipFormat.CentralDirectoryEntry] = [:]
        for record in try ZipFormat.parseCentralDirectory(directory, expectedCount: Int(end.totalEntries)) {
            let name = record.name()
            records[name.hasPrefix("/") ? String(name.drop { $0 == "/" }) : name] = record
        }
        self.records = records
    }

    /// The size an entry declares, `nil` when it is missing.
    func uncompressedSize(at path: String) -> UInt64? { records[path]?.uncompressedSize }

    /// The uncompressed bytes of the entry at `path`; `nil` when it is missing, encrypted,
    /// larger than `maximumSize` or unreadable, or when the work was cancelled.
    func data(at path: String, maximumSize: Int, flag: BlockingWorkQueue.CancellationFlag? = nil) -> Data? {
        guard let record = records[path], !record.isEncrypted, record.uncompressedSize <= UInt64(maximumSize),
              record.localHeaderOffset < fileSize, record.compressedSize <= min(fileSize, UInt64(maximumSize) + 65_536) else { return nil }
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
            case .stored: return compressed.count <= maximumSize ? compressed : nil
            case .deflated: return try Self.inflate(compressed, maximumSize: maximumSize, flag: flag)
            default: return nil
            }
        } catch {
            return nil
        }
    }

    /// Inflates a raw DEFLATE stream (RFC 1951, `COMPRESSION_ZLIB`).
    static func inflate(_ data: Data, maximumSize: Int, flag: BlockingWorkQueue.CancellationFlag? = nil) throws -> Data {
        var output = Data()
        let filter = try OutputFilter(.decompress, using: .zlib) { chunk in
            guard let chunk else { return }
            // Checked per chunk: one input step can inflate to a thousand times its size.
            guard output.count + chunk.count <= maximumSize else { throw ReaderError.corrupt }
            output.append(chunk)
        }
        var offset = 0
        let step = 256 * 1_024
        while offset < data.count {
            let end = min(offset + step, data.count)
            try filter.write(data[data.startIndex + offset..<data.startIndex + end])
            offset = end
            try flag?.check()
        }
        try filter.finalize()
        return output
    }
}
