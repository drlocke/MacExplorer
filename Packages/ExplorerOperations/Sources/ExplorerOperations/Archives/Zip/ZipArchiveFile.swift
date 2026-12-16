import Darwin
import ExplorerCore
import Foundation

/// Read access to an existing ZIP for rewriting it (DEV-082, OOXML core properties): the
/// central directory through ExplorerCore's `ZipFormat`, the stored bytes of entries for raw
/// copies, and the uncompressed data of small unencrypted entries.
///
/// Browsing and extraction use ExplorerFileSystem's `ArchiveReader` through the
/// `ArchiveReading` protocol; this type only serves the writers. Immutable after opening; reads
/// use `pread`, so it may be shared between the job's task and its I/O queue.
final class ZipArchiveFile: Sendable {
    let url: URL
    let fileSize: UInt64
    let endRecord: ZipFormat.EndOfCentralDirectory
    let entries: [ZipFormat.CentralDirectoryEntry]
    /// Bytes in front of the archive (self-extracting stubs); added to every stored offset.
    let prefixLength: UInt64
    private let descriptor: Int32

    /// Opens and indexes an archive. Structural problems throw `archiveError(.corrupt)` naming
    /// the archive (DEV-093).
    init(url: URL) throws {
        self.url = url
        descriptor = open(url.path, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else { throw ExplorerError.posix(errno, url: url) }
        do {
            var info = stat()
            guard fstat(descriptor, &info) == 0 else { throw ExplorerError.posix(errno, url: url) }
            fileSize = UInt64(info.st_size)
            let tailLength = min(UInt64(ZipFormat.maximumTailLength), fileSize)
            let tail = try Self.read(descriptor, url: url, at: fileSize - tailLength, count: Int(tailLength))
            var record = try ZipFormat.locateEndOfCentralDirectory(inTail: tail, tailOffset: fileSize - tailLength)
            if let zip64Offset = record.zip64RecordOffset {
                let data = try Self.read(descriptor, url: url, at: zip64Offset, count: ZipFormat.zip64EndOfCentralDirectoryLength)
                try record.applyZip64EndOfCentralDirectory(data)
            }
            guard record.diskNumber == 0, record.centralDirectoryDisk == 0 else { throw ZipFormat.FormatError.multiDiskArchive }
            // A self-extracting stub shifts every offset by its length.
            let expectedEnd = record.centralDirectoryOffset + record.centralDirectorySize
            let actualEnd = record.zip64RecordOffset ?? record.recordOffset
            prefixLength = record.zip64RecordOffset == nil && actualEnd > expectedEnd ? actualEnd - expectedEnd : 0
            guard record.centralDirectoryOffset + prefixLength + record.centralDirectorySize <= fileSize,
                  record.centralDirectorySize < 1 << 32 else {
                throw ZipFormat.FormatError.truncated
            }
            let central = try Self.read(descriptor, url: url, at: record.centralDirectoryOffset + prefixLength, count: Int(record.centralDirectorySize))
            entries = try ZipFormat.parseCentralDirectory(central, expectedCount: Int(clamping: record.totalEntries))
            endRecord = record
        } catch {
            close(descriptor)
            throw Self.map(error, url: url)
        }
    }

    deinit { close(descriptor) }

    /// Maps structural errors to "The compressed folder “X” is invalid or damaged." (DEV-093).
    static func map(_ error: any Error, url: URL) -> ExplorerError {
        if let formatError = error as? ZipFormat.FormatError {
            return ExplorerError(.archiveError(.corrupt), url: url, domain: "de.macexplorer.ZipFormat",
                                 underlyingDescription: String(describing: formatError))
        }
        return ExplorerError(error, url: url)
    }

    /// The decoded name of an entry (UTF-8, Unicode Path field or the legacy code page).
    func name(of entry: ZipFormat.CentralDirectoryEntry) -> String {
        entry.name()
    }

    /// Reads `count` bytes at `position`.
    func read(at position: UInt64, count: Int) throws -> Data {
        try Self.read(descriptor, url: url, at: position, count: count)
    }

    /// The local header of an entry and the file offset of its stored data.
    func localHeader(of entry: ZipFormat.CentralDirectoryEntry) throws -> (ZipFormat.LocalFileHeader, UInt64) {
        let start = entry.localHeaderOffset + prefixLength
        guard start + UInt64(ZipFormat.localFileHeaderLength) <= fileSize else {
            throw ExplorerError(.archiveError(.corrupt), url: url, underlyingDescription: "local header outside the file")
        }
        let fixed = try read(at: start, count: ZipFormat.localFileHeaderLength)
        guard fixed.count == ZipFormat.localFileHeaderLength else { throw ExplorerError(.archiveError(.corrupt), url: url) }
        let nameLength = Int(fixed[fixed.startIndex + 26]) | Int(fixed[fixed.startIndex + 27]) << 8
        let extraLength = Int(fixed[fixed.startIndex + 28]) | Int(fixed[fixed.startIndex + 29]) << 8
        let full = try read(at: start, count: ZipFormat.localFileHeaderLength + nameLength + extraLength)
        do {
            let header = try ZipFormat.parseLocalFileHeader(full)
            let dataOffset = start + UInt64(ZipFormat.localFileHeaderLength + nameLength + extraLength)
            guard dataOffset + entry.compressedSize <= fileSize else { throw ZipFormat.FormatError.truncated }
            return (header, dataOffset)
        } catch {
            throw Self.map(error, url: url)
        }
    }

    /// The uncompressed data of a stored or deflated, unencrypted entry of at most `limit` bytes.
    func data(of entry: ZipFormat.CentralDirectoryEntry, limit: Int = 64 * 1_024 * 1_024) throws -> Data {
        guard !entry.isEncrypted else { throw ExplorerError(.archiveError(.encryptionUnsupported), url: url, itemName: entry.name()) }
        guard entry.uncompressedSize <= UInt64(limit) else { throw ExplorerError(.archiveError(.tooLarge), url: url, itemName: entry.name()) }
        let (_, dataOffset) = try localHeader(of: entry)
        let stored = try read(at: dataOffset, count: Int(entry.compressedSize))
        let result: Data
        switch entry.method {
        case .stored: result = stored
        case .deflated: result = try ZipInflater.decompress(stored, limit: limit)
        default: throw ExplorerError(.archiveError(.unsupportedFormat), url: url, itemName: entry.name())
        }
        guard ZipChecksum.checksum(result) == entry.crc32 else {
            throw ExplorerError(.archiveError(.corrupt), url: url, itemName: entry.name(), underlyingDescription: "CRC mismatch")
        }
        return result
    }

    private static func read(_ descriptor: Int32, url: URL, at position: UInt64, count: Int) throws -> Data {
        guard count > 0 else { return Data() }
        var data = Data(count: count)
        var total = 0
        try data.withUnsafeMutableBytes { buffer in
            while total < count {
                let result = pread(descriptor, buffer.baseAddress! + total, count - total, off_t(position) + off_t(total))
                if result < 0 {
                    if errno == EINTR { continue }
                    throw ExplorerError.posix(errno, url: url)
                }
                if result == 0 { break }
                total += result
            }
        }
        guard total == count else { throw ExplorerError(.archiveError(.corrupt), url: url, underlyingDescription: "unexpected end of file") }
        return data
    }
}
