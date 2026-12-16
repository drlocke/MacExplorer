import Darwin
import ExplorerCore
import Foundation

/// The compression of one ZIP entry.
enum ZipEntryMethod: Hashable, Sendable {
    case stored
    /// Deflate with a zlib level 1…9.
    case deflated(level: Int)
}

/// What the writer needs to know about one entry.
struct ZipEntrySpec: Sendable {
    enum Kind: Sendable, Hashable {
        case directory
        case file
        case symbolicLink
    }

    /// The "/"-separated path inside the archive, without leading or trailing slash.
    var path: String
    var kind: Kind
    var modificationDate: Date
    var accessDate: Date?
    var creationDate: Date?
    /// The permission bits (`0o7777`).
    var permissions: UInt16
    var method: ZipEntryMethod
    /// The expected uncompressed size (decides whether the local header reserves ZIP64 fields).
    var expectedSize: UInt64
    /// Encrypt the entry with this password (never for folders).
    var password: ArchivePassword?
    var encryption: ZipEncryptionMethod

    init(
        path: String, kind: Kind, modificationDate: Date, accessDate: Date? = nil, creationDate: Date? = nil,
        permissions: UInt16 = 0o644, method: ZipEntryMethod = .deflated(level: 6), expectedSize: UInt64 = 0,
        password: ArchivePassword? = nil, encryption: ZipEncryptionMethod = .aes256
    ) {
        self.path = path
        self.kind = kind
        self.modificationDate = modificationDate
        self.accessDate = accessDate
        self.creationDate = creationDate
        self.permissions = permissions
        self.method = method
        self.expectedSize = expectedSize
        self.password = password
        self.encryption = encryption
    }
}

/// Thrown by ``ZipStreamWriter/finishEntry()`` when an entry grew beyond the classic 4 GiB
/// limit without a ZIP64 reservation; the caller abandons the entry and writes it again with a
/// large ``ZipEntrySpec/expectedSize``.
struct ZipNeedsZip64Error: Error {}

/// MacExplorer's own sequential ZIP writer (DEV-086, DEV-092, D-53): UTF-8 names with the
/// language-encoding flag, NFC-normalized; extended timestamps; the Unix mode in the external
/// attributes; symbolic links as links; raw deflate on the system zlib; WinZip AES-256 or
/// ZipCrypto encryption; ZIP64 where sizes, offsets or counts exceed the classic limits; raw
/// copies of existing entries with their compressed bytes unchanged (DEV-082).
///
/// Not thread-safe: one job drives it sequentially (on its private I/O queue).
final class ZipStreamWriter: @unchecked Sendable {
    /// Entries whose expected size reaches this get ZIP64 fields in their local header. The
    /// margin covers incompressible data growing slightly and the encryption overhead.
    static let defaultZip64Threshold: UInt64 = 0xFFFF_FFFF - 64 * 1_024 * 1_024
    /// "Version made by": Unix, APPNOTE 6.3.
    static let versionMadeBy: UInt16 = 0x033F

    let url: URL
    var zip64Threshold = ZipStreamWriter.defaultZip64Threshold
    /// The time zone of DOS timestamps (the local zone, like every ZIP tool).
    var timeZone = TimeZone.current

    private let descriptor: Int32
    private var pending = Data()
    private(set) var offset: UInt64 = 0
    private(set) var records: [ZipFormat.CentralDirectoryEntry] = []
    private var current: OpenEntry?
    private var rawCopy: RawCopy?
    private var isClosed = false

    /// Creates the archive file (`O_EXCL`: an existing file is never overwritten).
    init(creating url: URL, permissions: mode_t = 0o644) throws {
        self.url = url
        descriptor = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, permissions)
        guard descriptor >= 0 else { throw ExplorerError.posix(errno, url: url) }
    }

    deinit {
        if !isClosed { close(descriptor) }
    }

    /// The number of entries written so far.
    var entryCount: Int { records.count }

    // MARK: Entries

    /// Starts an entry; folders are complete immediately (call ``finishEntry()`` anyway).
    func begin(_ spec: ZipEntrySpec) throws {
        precondition(current == nil && rawCopy == nil, "An entry is already open")
        let isDirectory = spec.kind == .directory
        let rawName = ZipFormat.encodeName(spec.path, isDirectory: isDirectory)
        guard rawName.count <= Int(UInt16.max) else { throw ExplorerError(.nameTooLong, itemName: spec.path) }
        let encrypted = spec.password != nil && !isDirectory
        let isEmpty = isDirectory || spec.expectedSize == 0
        let method: ZipFormat.CompressionMethod
        var level = 0
        switch spec.method {
        case .deflated(let requested) where !isEmpty && spec.kind == .file && requested > 0:
            method = .deflated
            level = requested
        default:
            method = .stored
        }
        let usesZip64 = spec.expectedSize >= zip64Threshold
        let usesAES = encrypted && spec.encryption == .aes256
        let usesZipCrypto = encrypted && spec.encryption == .zipCrypto
        var flags: ZipFormat.GeneralPurposeFlags = [.utf8]
        if encrypted { flags.insert(.encrypted) }
        // ZipCrypto needs the check byte before the CRC is known: stream with a data descriptor.
        if usesZipCrypto { flags.insert(.dataDescriptor) }
        let (dosTime, dosDate) = ZipFormat.dosDateTime(from: spec.modificationDate, timeZone: timeZone)

        var versionNeeded: UInt16 = method == .deflated || usesZipCrypto ? 20 : 10
        if isDirectory { versionNeeded = 20 }
        if usesZip64 { versionNeeded = max(versionNeeded, 45) }
        if usesAES { versionNeeded = max(versionNeeded, 51) }

        let timestamp = ZipFormat.ExtendedTimestamp(modification: spec.modificationDate, access: spec.accessDate, creation: spec.creationDate)
        var localExtras: [ZipFormat.ExtraField] = []
        var centralExtras: [ZipFormat.ExtraField] = []
        if usesZip64 { localExtras.append(ZipFormat.ExtraField(id: ZipFormat.ExtraField.zip64ID, data: Data(count: 16))) }
        localExtras.append(ZipFormat.ExtraField(id: ZipFormat.ExtraField.extendedTimestampID, data: timestamp.serialized(includeAll: true)))
        centralExtras.append(ZipFormat.ExtraField(id: ZipFormat.ExtraField.extendedTimestampID, data: timestamp.serialized(includeAll: false)))
        let methodCode: ZipFormat.CompressionMethod
        if usesAES {
            let aes = ZipFormat.ExtraField(id: ZipFormat.ExtraField.aesID, data: ZipFormat.AESExtraField(vendorVersion: 2, strength: 3, actualMethod: method).serialized())
            localExtras.append(aes)
            centralExtras.append(aes)
            methodCode = .aes
        } else {
            methodCode = method
        }

        let fileType: UInt16 = switch spec.kind {
        case .directory: 0o040000
        case .file: 0o100000
        case .symbolicLink: 0o120000
        }
        let entry = OpenEntry(
            headerOffset: offset, rawName: rawName, flags: flags, method: methodCode, versionNeeded: versionNeeded,
            dosTime: dosTime, dosDate: dosDate, usesZip64: usesZip64, usesDescriptor: usesZipCrypto,
            isAESv2: usesAES, centralExtras: centralExtras,
            externalAttributes: ZipFormat.externalAttributes(unixMode: fileType | (spec.permissions & 0o7777), isDirectory: isDirectory)
        )
        if method == .deflated { entry.deflater = try ZipDeflater(level: level) }

        var header = LocalHeaderBytes(
            versionNeeded: versionNeeded, flags: flags.rawValue, method: methodCode.rawValue, dosTime: dosTime, dosDate: dosDate,
            crc32: 0, compressedSize: usesZip64 ? ZipFormat.zip64Marker32 : 0, uncompressedSize: usesZip64 ? ZipFormat.zip64Marker32 : 0,
            rawName: rawName, extras: localExtras
        )
        if usesZipCrypto, !usesZip64 {
            header.compressedSize = 0
            header.uncompressedSize = 0
        }
        entry.zip64ExtraDataOffset = usesZip64 ? ZipFormat.localFileHeaderLength + rawName.count + 4 : nil
        append(header.serialized())
        current = entry

        if usesAES, let password = spec.password {
            let encryptor = try ZipAESEncryptor(password: password)
            entry.encryptor = encryptor
            emitRaw(encryptor.header)
        } else if usesZipCrypto, let password = spec.password {
            let encryptor = ZipCryptoEncryptor(password: password, checkByte: UInt8(truncatingIfNeeded: dosTime >> 8))
            entry.encryptor = encryptor
            emitRaw(encryptor.header)
        }
    }

    /// Adds uncompressed bytes to the open entry.
    func write(_ bytes: UnsafeRawBufferPointer) throws {
        guard let entry = current else { preconditionFailure("No open entry") }
        guard !bytes.isEmpty else { return }
        entry.checksum.update(bytes)
        entry.uncompressed += UInt64(bytes.count)
        if let deflater = entry.deflater {
            try deflater.process(bytes, finish: false) { chunk in self.emit(chunk, entry: entry) }
        } else {
            emit(bytes, entry: entry)
        }
        try flushIfNeeded()
    }

    /// Adds uncompressed bytes to the open entry.
    func write(_ data: Data) throws {
        try data.withUnsafeBytes { try write($0) }
    }

    /// Completes the open entry and records it for the central directory.
    @discardableResult
    func finishEntry() throws -> (compressed: UInt64, uncompressed: UInt64) {
        guard let entry = current else { preconditionFailure("No open entry") }
        if let deflater = entry.deflater {
            try deflater.process(UnsafeRawBufferPointer(start: nil, count: 0), finish: true) { chunk in self.emit(chunk, entry: entry) }
        }
        if let encryptor = entry.encryptor { emitRaw(encryptor.trailer()) }
        let crc = entry.isAESv2 ? 0 : entry.checksum.value
        let limit = UInt64(ZipFormat.zip64Marker32)
        if !entry.usesZip64, entry.compressed >= limit || entry.uncompressed >= limit {
            throw ZipNeedsZip64Error()
        }
        if entry.usesDescriptor {
            append(Self.dataDescriptor(crc32: crc, compressed: entry.compressed, uncompressed: entry.uncompressed, zip64: entry.usesZip64))
        } else {
            try flush()
            try patch(zipLE32(crc), at: entry.headerOffset + 14)
            if let zip64Offset = entry.zip64ExtraDataOffset {
                try patch(zipLE64(entry.uncompressed) + zipLE64(entry.compressed), at: entry.headerOffset + UInt64(zip64Offset))
            } else {
                try patch(zipLE32(UInt32(entry.compressed)) + zipLE32(UInt32(entry.uncompressed)), at: entry.headerOffset + 18)
            }
        }
        records.append(ZipFormat.CentralDirectoryEntry(
            versionMadeBy: Self.versionMadeBy, versionNeeded: entry.versionNeeded, flags: entry.flags, method: entry.method,
            dosTime: entry.dosTime, dosDate: entry.dosDate, crc32: crc, compressedSize: entry.compressed,
            uncompressedSize: entry.uncompressed, externalAttributes: entry.externalAttributes,
            localHeaderOffset: entry.headerOffset, rawName: entry.rawName, extraFields: entry.centralExtras
        ))
        current = nil
        try flushIfNeeded()
        return (entry.compressed, entry.uncompressed)
    }

    /// Drops the open entry (for example an unreadable file the user skips): the file is
    /// truncated back to where the entry started.
    func abandonEntry() throws {
        guard let entry = current ?? rawCopy?.startEntry else { return }
        current = nil
        rawCopy = nil
        try truncate(to: entry.headerOffset)
    }

    /// Adds a whole entry from memory.
    func add(_ spec: ZipEntrySpec, data: Data) throws {
        var spec = spec
        spec.expectedSize = UInt64(data.count)
        try begin(spec)
        try write(data)
        try finishEntry()
    }

    // MARK: Raw copies (DEV-082)

    /// Starts copying an existing entry with its stored bytes unchanged. `newRawName` renames it
    /// (UTF-8 bytes, a folder name with trailing slash). Continue with ``copyRawChunk(maximum:)``.
    func beginRawCopy(_ entry: ZipFormat.CentralDirectoryEntry, from archive: ZipArchiveFile, newRawName: Data? = nil) throws {
        precondition(current == nil && rawCopy == nil, "An entry is already open")
        let (local, dataOffset) = try archive.localHeader(of: entry)
        var flags = entry.flags
        if newRawName != nil { flags.insert(.utf8) }
        let rawName = newRawName ?? entry.rawName
        let usesDescriptor = flags.contains(.dataDescriptor)
        let limit = UInt64(ZipFormat.zip64Marker32)
        let needsZip64 = entry.compressedSize >= limit || entry.uncompressedSize >= limit
        // A renamed entry drops the Unicode Path field of its old name.
        let dropped: Set<UInt16> = newRawName == nil ? [ZipFormat.ExtraField.zip64ID] : [ZipFormat.ExtraField.zip64ID, ZipFormat.ExtraField.unicodePathID]
        var localExtras = local.extraFields.filter { !dropped.contains($0.id) }
        if needsZip64 {
            var values = Data()
            values.append(usesDescriptor ? Data(count: 16) : zipLE64(entry.uncompressedSize) + zipLE64(entry.compressedSize))
            localExtras.insert(ZipFormat.ExtraField(id: ZipFormat.ExtraField.zip64ID, data: values), at: 0)
        }
        let header = LocalHeaderBytes(
            versionNeeded: needsZip64 ? max(entry.versionNeeded, 45) : entry.versionNeeded, flags: flags.rawValue, method: entry.method.rawValue,
            dosTime: entry.dosTime, dosDate: entry.dosDate,
            crc32: usesDescriptor ? 0 : entry.crc32,
            compressedSize: usesDescriptor ? 0 : (needsZip64 ? ZipFormat.zip64Marker32 : UInt32(entry.compressedSize)),
            uncompressedSize: usesDescriptor ? 0 : (needsZip64 ? ZipFormat.zip64Marker32 : UInt32(entry.uncompressedSize)),
            rawName: rawName, extras: localExtras
        )
        let start = OpenEntry(
            headerOffset: offset, rawName: rawName, flags: flags, method: entry.method, versionNeeded: entry.versionNeeded,
            dosTime: entry.dosTime, dosDate: entry.dosDate, usesZip64: needsZip64, usesDescriptor: usesDescriptor, isAESv2: false,
            centralExtras: entry.extraFields.filter { !dropped.contains($0.id) }, externalAttributes: entry.externalAttributes
        )
        append(header.serialized())
        var record = entry
        record.flags = flags
        record.rawName = rawName
        record.localHeaderOffset = start.headerOffset
        record.extraFields = start.centralExtras
        rawCopy = RawCopy(archive: archive, record: record, sourceOffset: dataOffset, remaining: entry.compressedSize,
                          usesDescriptor: usesDescriptor, zip64: needsZip64, startEntry: start)
    }

    /// Copies up to `maximum` stored bytes of the raw copy in progress; returns the number of
    /// bytes copied, 0 when the entry is complete.
    func copyRawChunk(maximum: Int = 1 << 20) throws -> Int {
        guard var copy = rawCopy else { return 0 }
        if copy.remaining > 0 {
            let count = Int(min(UInt64(maximum), copy.remaining))
            let data = try copy.archive.read(at: copy.sourceOffset, count: count)
            guard data.count == count else { throw ExplorerError(.archiveError(.corrupt), url: copy.archive.url) }
            append(data)
            copy.sourceOffset += UInt64(count)
            copy.remaining -= UInt64(count)
            rawCopy = copy
            try flushIfNeeded()
            return count
        }
        if copy.usesDescriptor {
            append(Self.dataDescriptor(crc32: copy.record.crc32, compressed: copy.record.compressedSize,
                                       uncompressed: copy.record.uncompressedSize, zip64: copy.zip64))
        }
        records.append(copy.record)
        rawCopy = nil
        try flushIfNeeded()
        return 0
    }

    // MARK: Finishing

    /// Writes the central directory and the end records, flushes to disk and closes the file.
    func finish(comment: Data = Data()) throws {
        precondition(current == nil && rawCopy == nil, "An entry is still open")
        let centralOffset = offset
        for record in records { append(record.serialized()) }
        let centralSize = offset - centralOffset
        var end = ZipFormat.EndOfCentralDirectory(
            entriesOnDisk: UInt64(records.count), totalEntries: UInt64(records.count), centralDirectorySize: centralSize,
            centralDirectoryOffset: centralOffset, comment: comment.prefix(Int(UInt16.max))
        )
        if end.needsZip64 {
            end.zip64RecordOffset = offset
            append(end.serializedZip64(recordOffset: offset))
        }
        append(end.serialized())
        try flush()
        WriterPOSIX.fullSync(descriptor)
        guard close(descriptor) == 0 else {
            isClosed = true
            throw ExplorerError.posix(errno, url: url)
        }
        isClosed = true
    }

    /// Closes and removes the unfinished archive file.
    func discard() {
        if !isClosed {
            close(descriptor)
            isClosed = true
        }
        unlink(url.path)
    }

    // MARK: Output

    private func emit(_ bytes: UnsafeRawBufferPointer, entry: OpenEntry) {
        guard !bytes.isEmpty else { return }
        if let encryptor = entry.encryptor {
            var copy = [UInt8](bytes)
            copy.withUnsafeMutableBytes { encryptor.encrypt($0) }
            pending.append(contentsOf: copy)
        } else {
            pending.append(contentsOf: bytes)
        }
        entry.compressed += UInt64(bytes.count)
        offset += UInt64(bytes.count)
    }

    /// Emits bytes that belong to the entry data but are not encrypted (encryption headers and trailers).
    private func emitRaw(_ bytes: [UInt8]) {
        guard !bytes.isEmpty else { return }
        pending.append(contentsOf: bytes)
        current?.compressed += UInt64(bytes.count)
        offset += UInt64(bytes.count)
    }

    private func append(_ data: Data) {
        pending.append(data)
        offset += UInt64(data.count)
    }

    private func flushIfNeeded() throws {
        if pending.count >= 1 << 20 { try flush() }
    }

    private func flush() throws {
        guard !pending.isEmpty else { return }
        let descriptor = descriptor
        let url = url
        try pending.withUnsafeBytes { buffer in
            var written = 0
            while written < buffer.count {
                let result = Darwin.write(descriptor, buffer.baseAddress! + written, buffer.count - written)
                if result < 0 {
                    if errno == EINTR { continue }
                    throw ExplorerError.posix(errno, url: url)
                }
                written += result
            }
        }
        pending.removeAll(keepingCapacity: true)
    }

    private func patch(_ bytes: Data, at position: UInt64) throws {
        let result = bytes.withUnsafeBytes { pwrite(descriptor, $0.baseAddress, bytes.count, off_t(position)) }
        guard result == bytes.count else { throw ExplorerError.posix(result < 0 ? errno : EIO, url: url) }
    }

    private func truncate(to position: UInt64) throws {
        try flush()
        guard ftruncate(descriptor, off_t(position)) == 0, lseek(descriptor, off_t(position), SEEK_SET) >= 0 else {
            throw ExplorerError.posix(errno, url: url)
        }
        offset = position
    }

    static func dataDescriptor(crc32: UInt32, compressed: UInt64, uncompressed: UInt64, zip64: Bool) -> Data {
        var data = zipLE32(ZipFormat.dataDescriptorSignature) + zipLE32(crc32)
        if zip64 {
            data += zipLE64(compressed) + zipLE64(uncompressed)
        } else {
            data += zipLE32(UInt32(truncatingIfNeeded: compressed)) + zipLE32(UInt32(truncatingIfNeeded: uncompressed))
        }
        return data
    }

    // MARK: Types

    private final class OpenEntry {
        let headerOffset: UInt64
        let rawName: Data
        let flags: ZipFormat.GeneralPurposeFlags
        let method: ZipFormat.CompressionMethod
        let versionNeeded: UInt16
        let dosTime: UInt16
        let dosDate: UInt16
        let usesZip64: Bool
        let usesDescriptor: Bool
        let isAESv2: Bool
        let centralExtras: [ZipFormat.ExtraField]
        let externalAttributes: UInt32
        var zip64ExtraDataOffset: Int?
        var deflater: ZipDeflater?
        var encryptor: (any ZipEntryEncryptor)?
        var checksum = ZipChecksum()
        var uncompressed: UInt64 = 0
        var compressed: UInt64 = 0

        init(
            headerOffset: UInt64, rawName: Data, flags: ZipFormat.GeneralPurposeFlags, method: ZipFormat.CompressionMethod,
            versionNeeded: UInt16, dosTime: UInt16, dosDate: UInt16, usesZip64: Bool, usesDescriptor: Bool, isAESv2: Bool,
            centralExtras: [ZipFormat.ExtraField], externalAttributes: UInt32
        ) {
            self.headerOffset = headerOffset
            self.rawName = rawName
            self.flags = flags
            self.method = method
            self.versionNeeded = versionNeeded
            self.dosTime = dosTime
            self.dosDate = dosDate
            self.usesZip64 = usesZip64
            self.usesDescriptor = usesDescriptor
            self.isAESv2 = isAESv2
            self.centralExtras = centralExtras
            self.externalAttributes = externalAttributes
        }
    }

    private struct RawCopy {
        let archive: ZipArchiveFile
        let record: ZipFormat.CentralDirectoryEntry
        var sourceOffset: UInt64
        var remaining: UInt64
        let usesDescriptor: Bool
        let zip64: Bool
        let startEntry: OpenEntry
    }

    /// A local file header with full control over the size fields.
    private struct LocalHeaderBytes {
        var versionNeeded: UInt16
        var flags: UInt16
        var method: UInt16
        var dosTime: UInt16
        var dosDate: UInt16
        var crc32: UInt32
        var compressedSize: UInt32
        var uncompressedSize: UInt32
        var rawName: Data
        var extras: [ZipFormat.ExtraField]

        func serialized() -> Data {
            let extraData = ZipFormat.ExtraField.serialize(extras)
            var data = zipLE32(ZipFormat.localFileHeaderSignature)
            data += zipLE16(versionNeeded) + zipLE16(flags) + zipLE16(method) + zipLE16(dosTime) + zipLE16(dosDate)
            data += zipLE32(crc32) + zipLE32(compressedSize) + zipLE32(uncompressedSize)
            data += zipLE16(UInt16(clamping: rawName.count)) + zipLE16(UInt16(clamping: extraData.count))
            data += rawName
            data += extraData
            return data
        }
    }
}

// MARK: - Little-endian helpers

func zipLE16(_ value: UInt16) -> Data { Data([UInt8(value & 0xFF), UInt8(value >> 8)]) }

func zipLE32(_ value: UInt32) -> Data {
    Data([UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF), UInt8((value >> 16) & 0xFF), UInt8(value >> 24)])
}

func zipLE64(_ value: UInt64) -> Data {
    Data((0..<8).map { UInt8((value >> (8 * UInt64($0))) & 0xFF) })
}
