import Foundation

/// Pure helpers for the ZIP file format (APPNOTE 6.3.x): signatures, the End of Central
/// Directory and its ZIP64 variants, central and local headers, extra fields, CRC-32, DOS
/// timestamps and entry-name decoding (DEV-089, DEV-092).
///
/// ZIP is handled in-process by MacExplorer's own implementation: ExplorerFileSystem's
/// `ArchiveReader` reads with these structures and the system zlib, ExplorerOperations'
/// `ArchiveWriter` writes with the `serialized()` forms. Nothing here performs I/O; callers pass
/// the bytes they read.
public enum ZipFormat {
    // MARK: - Signatures and limits

    /// `PK\u{3}\u{4}`: the start of a local file header.
    public static let localFileHeaderSignature: UInt32 = 0x0403_4B50
    /// `PK\u{1}\u{2}`: the start of a central directory file header.
    public static let centralDirectorySignature: UInt32 = 0x0201_4B50
    /// `PK\u{5}\u{6}`: the start of the End of Central Directory record.
    public static let endOfCentralDirectorySignature: UInt32 = 0x0605_4B50
    /// `PK\u{6}\u{6}`: the start of the ZIP64 End of Central Directory record.
    public static let zip64EndOfCentralDirectorySignature: UInt32 = 0x0606_4B50
    /// `PK\u{6}\u{7}`: the start of the ZIP64 End of Central Directory locator.
    public static let zip64LocatorSignature: UInt32 = 0x0706_4B50
    /// `PK\u{7}\u{8}`: the optional signature of a data descriptor.
    public static let dataDescriptorSignature: UInt32 = 0x0807_4B50

    /// Fixed sizes of the structures.
    public static let endOfCentralDirectoryLength = 22
    /// The size of the ZIP64 End of Central Directory locator.
    public static let zip64LocatorLength = 20
    /// The size of the ZIP64 End of Central Directory record without extensible data.
    public static let zip64EndOfCentralDirectoryLength = 56
    /// The fixed part of a central directory file header (before name, extra and comment).
    public static let centralDirectoryHeaderLength = 46
    /// The fixed part of a local file header (before name and extra).
    public static let localFileHeaderLength = 30

    /// How many trailing bytes a reader must pass to ``locateEndOfCentralDirectory(inTail:tailOffset:)``
    /// to find the record behind the longest possible comment, plus the ZIP64 locator.
    public static let maximumTailLength = endOfCentralDirectoryLength + 65_535 + zip64LocatorLength

    /// The marker value of a 32-bit field whose real value is in the ZIP64 extra field.
    public static let zip64Marker32: UInt32 = 0xFFFF_FFFF
    /// The marker value of a 16-bit count whose real value is in the ZIP64 record.
    public static let zip64Marker16: UInt16 = 0xFFFF

    /// A valid empty archive: only the 22-byte End of Central Directory record (OPS-096,
    /// `file.newCompressedFolder`).
    public static let emptyArchive = Data([0x50, 0x4B, 0x05, 0x06] + [UInt8](repeating: 0, count: 18))

    // MARK: - Errors

    /// A structural problem; ExplorerOperations maps it to "The compressed folder “X” is invalid
    /// or damaged." (DEV-093).
    public enum FormatError: Error, Hashable, Sendable {
        /// The data ends inside a structure.
        case truncated
        /// A structure does not start with its signature.
        case badSignature(expected: UInt32, found: UInt32)
        /// No End of Central Directory record in the tail.
        case missingEndOfCentralDirectory
        /// The ZIP64 locator or record is inconsistent.
        case invalidZip64
        /// Spanned (multi-disk) archives are not supported.
        case multiDiskArchive
        /// The central directory holds fewer entries than the end record declares.
        case entryCountMismatch(expected: Int, found: Int)
    }

    // MARK: - Flags and methods

    /// General purpose bit flags.
    public struct GeneralPurposeFlags: OptionSet, Hashable, Sendable {
        /// The flag bits.
        public let rawValue: UInt16
        /// Flags from their bits.
        public init(rawValue: UInt16) { self.rawValue = rawValue }

        /// The entry is encrypted (ZipCrypto or WinZip AES).
        public static let encrypted = GeneralPurposeFlags(rawValue: 1 << 0)
        /// CRC and sizes follow the data in a data descriptor.
        public static let dataDescriptor = GeneralPurposeFlags(rawValue: 1 << 3)
        /// PKWARE strong encryption (unsupported).
        public static let strongEncryption = GeneralPurposeFlags(rawValue: 1 << 6)
        /// Name and comment are UTF-8 (language encoding flag, bit 11).
        public static let utf8 = GeneralPurposeFlags(rawValue: 1 << 11)
    }

    /// The compression method of an entry.
    public struct CompressionMethod: RawRepresentable, Hashable, Sendable {
        /// The method number of the header.
        public let rawValue: UInt16
        /// A method from its number.
        public init(rawValue: UInt16) { self.rawValue = rawValue }

        /// 0: no compression.
        public static let stored = CompressionMethod(rawValue: 0)
        /// 8: Deflate (the default).
        public static let deflated = CompressionMethod(rawValue: 8)
        /// 9: Deflate64 (read support not implemented).
        public static let deflate64 = CompressionMethod(rawValue: 9)
        /// 12: bzip2 (read support not implemented).
        public static let bzip2 = CompressionMethod(rawValue: 12)
        /// 14: LZMA (read support not implemented).
        public static let lzma = CompressionMethod(rawValue: 14)
        /// 93: Zstandard (read support not implemented).
        public static let zstandard = CompressionMethod(rawValue: 93)
        /// 95: XZ (read support not implemented).
        public static let xz = CompressionMethod(rawValue: 95)
        /// WinZip AES: the real method is in the 0x9901 extra field.
        public static let aes = CompressionMethod(rawValue: 99)

        /// Whether MacExplorer's reader can decompress the method (system zlib only).
        public var isSupported: Bool { self == .stored || self == .deflated }
    }

    /// The host system in the upper byte of "version made by".
    public enum HostSystem: UInt8, Hashable, Sendable {
        /// MS-DOS and Windows FAT (DOS attributes in the external attributes).
        case msdos = 0
        /// Unix (POSIX mode in the upper 16 bits of the external attributes).
        case unix = 3
        /// Windows NTFS.
        case ntfs = 10
        /// Windows VFAT.
        case vfat = 14
        /// macOS (Darwin).
        case macOSX = 19
    }

    // MARK: - End of Central Directory

    /// The End of Central Directory, with ZIP64 values applied where present.
    public struct EndOfCentralDirectory: Hashable, Sendable {
        /// The number of this disk (0; spanned archives are rejected).
        public var diskNumber: UInt32
        /// The disk on which the central directory starts.
        public var centralDirectoryDisk: UInt32
        /// The number of central directory entries on this disk.
        public var entriesOnDisk: UInt64
        /// The total number of central directory entries.
        public var totalEntries: UInt64
        /// The size of the central directory in bytes.
        public var centralDirectorySize: UInt64
        /// The file offset of the first central directory header.
        public var centralDirectoryOffset: UInt64
        /// The archive comment bytes (at most 65,535).
        public var comment: Data
        /// The file offset of the classic record.
        public var recordOffset: UInt64
        /// The file offset of the ZIP64 record, when the archive has one; the reader must then
        /// read ``zip64EndOfCentralDirectoryLength`` bytes there and call
        /// ``applyZip64EndOfCentralDirectory(_:)``.
        public var zip64RecordOffset: UInt64?

        /// A record; the disk numbers default to 0.
        public init(
            diskNumber: UInt32 = 0,
            centralDirectoryDisk: UInt32 = 0,
            entriesOnDisk: UInt64,
            totalEntries: UInt64,
            centralDirectorySize: UInt64,
            centralDirectoryOffset: UInt64,
            comment: Data = Data(),
            recordOffset: UInt64 = 0,
            zip64RecordOffset: UInt64? = nil
        ) {
            self.diskNumber = diskNumber
            self.centralDirectoryDisk = centralDirectoryDisk
            self.entriesOnDisk = entriesOnDisk
            self.totalEntries = totalEntries
            self.centralDirectorySize = centralDirectorySize
            self.centralDirectoryOffset = centralDirectoryOffset
            self.comment = comment
            self.recordOffset = recordOffset
            self.zip64RecordOffset = zip64RecordOffset
        }

        /// Whether any value needs ZIP64 records when written.
        public var needsZip64: Bool {
            totalEntries >= UInt64(zip64Marker16) || entriesOnDisk >= UInt64(zip64Marker16)
                || centralDirectorySize >= UInt64(zip64Marker32) || centralDirectoryOffset >= UInt64(zip64Marker32)
        }

        /// Replaces the classic values by those of a ZIP64 End of Central Directory record.
        public mutating func applyZip64EndOfCentralDirectory(_ data: Data) throws {
            let reader = ByteReader(data)
            guard data.count >= zip64EndOfCentralDirectoryLength else { throw FormatError.truncated }
            let signature = try reader.uint32(at: 0)
            guard signature == zip64EndOfCentralDirectorySignature else {
                throw FormatError.badSignature(expected: zip64EndOfCentralDirectorySignature, found: signature)
            }
            diskNumber = try reader.uint32(at: 16)
            centralDirectoryDisk = try reader.uint32(at: 20)
            entriesOnDisk = try reader.uint64(at: 24)
            totalEntries = try reader.uint64(at: 32)
            centralDirectorySize = try reader.uint64(at: 40)
            centralDirectoryOffset = try reader.uint64(at: 48)
        }

        /// The classic 22-byte record (with ZIP64 markers where values overflow).
        public func serialized() -> Data {
            var writer = ByteWriter()
            writer.uint32(endOfCentralDirectorySignature)
            writer.uint16(UInt16(clamping: min(UInt64(diskNumber), UInt64(zip64Marker16))))
            writer.uint16(UInt16(clamping: min(UInt64(centralDirectoryDisk), UInt64(zip64Marker16))))
            writer.uint16(entriesOnDisk >= UInt64(zip64Marker16) ? zip64Marker16 : UInt16(entriesOnDisk))
            writer.uint16(totalEntries >= UInt64(zip64Marker16) ? zip64Marker16 : UInt16(totalEntries))
            writer.uint32(centralDirectorySize >= UInt64(zip64Marker32) ? zip64Marker32 : UInt32(centralDirectorySize))
            writer.uint32(centralDirectoryOffset >= UInt64(zip64Marker32) ? zip64Marker32 : UInt32(centralDirectoryOffset))
            writer.uint16(UInt16(clamping: comment.count))
            writer.data(comment.prefix(Int(UInt16.max)))
            return writer.data
        }

        /// The ZIP64 End of Central Directory record followed by its locator; write them before
        /// the classic record when ``needsZip64`` is true. `recordOffset` is the file offset at
        /// which the ZIP64 record starts.
        public func serializedZip64(recordOffset: UInt64, versionMadeBy: UInt16 = 0x032D, versionNeeded: UInt16 = 45) -> Data {
            var writer = ByteWriter()
            writer.uint32(zip64EndOfCentralDirectorySignature)
            writer.uint64(UInt64(zip64EndOfCentralDirectoryLength - 12))
            writer.uint16(versionMadeBy)
            writer.uint16(versionNeeded)
            writer.uint32(diskNumber)
            writer.uint32(centralDirectoryDisk)
            writer.uint64(entriesOnDisk)
            writer.uint64(totalEntries)
            writer.uint64(centralDirectorySize)
            writer.uint64(centralDirectoryOffset)
            writer.uint32(zip64LocatorSignature)
            writer.uint32(0)
            writer.uint64(recordOffset)
            writer.uint32(1)
            return writer.data
        }
    }

    /// Finds the End of Central Directory in the last bytes of an archive.
    ///
    /// - Parameters:
    ///   - tail: the last ``maximumTailLength`` bytes of the file (or the whole file when smaller).
    ///   - tailOffset: the file offset of the first byte of `tail`.
    public static func locateEndOfCentralDirectory(inTail tail: Data, tailOffset: UInt64) throws -> EndOfCentralDirectory {
        let bytes = [UInt8](tail)
        guard bytes.count >= endOfCentralDirectoryLength else { throw FormatError.missingEndOfCentralDirectory }
        let reader = ByteReader(tail)
        var position = bytes.count - endOfCentralDirectoryLength
        while position >= 0 {
            if bytes[position] == 0x50, bytes[position + 1] == 0x4B, bytes[position + 2] == 0x05, bytes[position + 3] == 0x06 {
                let commentLength = Int(try reader.uint16(at: position + 20))
                if position + endOfCentralDirectoryLength + commentLength <= bytes.count {
                    var record = EndOfCentralDirectory(
                        diskNumber: UInt32(try reader.uint16(at: position + 4)),
                        centralDirectoryDisk: UInt32(try reader.uint16(at: position + 6)),
                        entriesOnDisk: UInt64(try reader.uint16(at: position + 8)),
                        totalEntries: UInt64(try reader.uint16(at: position + 10)),
                        centralDirectorySize: UInt64(try reader.uint32(at: position + 12)),
                        centralDirectoryOffset: UInt64(try reader.uint32(at: position + 16)),
                        comment: Data(bytes[(position + endOfCentralDirectoryLength)..<(position + endOfCentralDirectoryLength + commentLength)]),
                        recordOffset: tailOffset + UInt64(position)
                    )
                    let locator = position - zip64LocatorLength
                    if locator >= 0, try reader.uint32(at: locator) == zip64LocatorSignature {
                        record.zip64RecordOffset = try reader.uint64(at: locator + 8)
                    } else if record.diskNumber != 0 || record.centralDirectoryDisk != 0 {
                        throw FormatError.multiDiskArchive
                    }
                    return record
                }
            }
            position -= 1
        }
        throw FormatError.missingEndOfCentralDirectory
    }

    // MARK: - Central directory

    /// One central directory file header.
    public struct CentralDirectoryEntry: Hashable, Sendable {
        /// "Version made by": the host system in the upper byte, the APPNOTE version in the lower.
        public var versionMadeBy: UInt16
        /// The APPNOTE version needed to extract (20 = 2.0, 45 = ZIP64).
        public var versionNeeded: UInt16
        /// The general purpose bit flags.
        public var flags: GeneralPurposeFlags
        /// The compression method.
        public var method: CompressionMethod
        /// The modification time in MS-DOS format (local time, 2-second resolution).
        public var dosTime: UInt16
        /// The modification date in MS-DOS format.
        public var dosDate: UInt16
        /// The CRC-32 of the uncompressed data.
        public var crc32: UInt32
        /// The compressed size; sizes, disk and offset have the ZIP64 extra field applied.
        public var compressedSize: UInt64
        /// The uncompressed size (ZIP64 value applied).
        public var uncompressedSize: UInt64
        /// The disk on which the entry starts (ZIP64 value applied).
        public var diskNumberStart: UInt32
        /// The internal file attributes (bit 0: text file).
        public var internalAttributes: UInt16
        /// The external attributes: POSIX mode in the upper 16 bits (Unix hosts), DOS attributes in the lower byte.
        public var externalAttributes: UInt32
        /// The file offset of the entry's local header (ZIP64 value applied).
        public var localHeaderOffset: UInt64
        /// The name bytes as stored (decode with ``name(legacyEncoding:)``).
        public var rawName: Data
        /// The extra fields in stored order.
        public var extraFields: [ExtraField]
        /// The entry comment bytes as stored.
        public var rawComment: Data

        /// A header; the defaults describe a UTF-8 named Deflate entry made on macOS.
        public init(
            versionMadeBy: UInt16 = 0x031E,
            versionNeeded: UInt16 = 20,
            flags: GeneralPurposeFlags = [.utf8],
            method: CompressionMethod = .deflated,
            dosTime: UInt16 = 0,
            dosDate: UInt16 = 0,
            crc32: UInt32 = 0,
            compressedSize: UInt64 = 0,
            uncompressedSize: UInt64 = 0,
            diskNumberStart: UInt32 = 0,
            internalAttributes: UInt16 = 0,
            externalAttributes: UInt32 = 0,
            localHeaderOffset: UInt64 = 0,
            rawName: Data,
            extraFields: [ExtraField] = [],
            rawComment: Data = Data()
        ) {
            self.versionMadeBy = versionMadeBy
            self.versionNeeded = versionNeeded
            self.flags = flags
            self.method = method
            self.dosTime = dosTime
            self.dosDate = dosDate
            self.crc32 = crc32
            self.compressedSize = compressedSize
            self.uncompressedSize = uncompressedSize
            self.diskNumberStart = diskNumberStart
            self.internalAttributes = internalAttributes
            self.externalAttributes = externalAttributes
            self.localHeaderOffset = localHeaderOffset
            self.rawName = rawName
            self.extraFields = extraFields
            self.rawComment = rawComment
        }

        /// The host system that created the entry.
        public var hostSystem: HostSystem? { HostSystem(rawValue: UInt8(versionMadeBy >> 8)) }

        /// The Unix mode from the external attributes (Unix and macOS hosts), if present.
        public var unixMode: UInt16? {
            guard hostSystem == .unix || hostSystem == .macOSX else { return nil }
            let mode = UInt16(truncatingIfNeeded: externalAttributes >> 16)
            return mode == 0 ? nil : mode
        }

        /// Whether the entry is a folder (trailing `/` or the DOS directory attribute).
        public var isDirectory: Bool {
            if rawName.last == UInt8(ascii: "/") { return true }
            if let unixMode, unixMode & 0o170000 == 0o040000 { return true }
            return externalAttributes & 0x10 != 0
        }

        /// Whether the entry is a symbolic link (Unix mode `S_IFLNK`); its data is the target.
        public var isSymbolicLink: Bool {
            guard let unixMode else { return false }
            return unixMode & 0o170000 == 0o120000
        }

        /// Whether the entry is encrypted.
        public var isEncrypted: Bool { flags.contains(.encrypted) }

        /// The WinZip AES parameters, if the entry uses AES.
        public var aes: AESExtraField? {
            extraFields.first { $0.id == ExtraField.aesID }.flatMap { AESExtraField(data: $0.data) }
        }

        /// The method the data is compressed with (AES entries store it in the extra field).
        public var effectiveMethod: CompressionMethod {
            if method == .aes, let aes { return aes.actualMethod }
            return method
        }

        /// The modification date: the extended timestamp (0x5455) when present, otherwise the
        /// DOS date and time in `timeZone`.
        public func modificationDate(timeZone: TimeZone = .autoupdatingCurrent) -> Date? {
            if let stamp = extraFields.first(where: { $0.id == ExtraField.extendedTimestampID }).flatMap({ ExtendedTimestamp(data: $0.data) }),
               let modification = stamp.modification {
                return modification
            }
            return ZipFormat.date(dosTime: dosTime, dosDate: dosDate, timeZone: timeZone)
        }

        /// The decoded entry name (DEV-089): UTF-8 when flagged or valid, else the Info-ZIP
        /// Unicode Path extra field when its CRC matches, else `legacyEncoding`.
        public func name(legacyEncoding: NameEncoding = .defaultLegacy) -> String {
            let unicodePath = extraFields.first { $0.id == ExtraField.unicodePathID }.flatMap { UnicodePathExtraField(data: $0.data) }
            return ZipFormat.decodeName(rawName, flags: flags, unicodePath: unicodePath, legacyEncoding: legacyEncoding)
        }

        /// Whether the name needs a legacy code page (no UTF-8 flag, not valid UTF-8, no Unicode
        /// Path field): the archive's status bar then offers the encoding pop-up.
        public var needsLegacyNameDecoding: Bool {
            if flags.contains(.utf8) { return false }
            if extraFields.contains(where: { $0.id == ExtraField.unicodePathID }) { return false }
            return String(data: rawName, encoding: .utf8) == nil
        }

        /// Declared uncompressed / compressed size (for the zip-bomb check, DEV-090).
        public var compressionRatio: Double {
            guard compressedSize > 0 else { return uncompressedSize > 0 ? .infinity : 1 }
            return Double(uncompressedSize) / Double(compressedSize)
        }

        /// The 46-byte header, name, extra fields (ZIP64 added when needed) and comment.
        public func serialized() -> Data {
            var extras = extraFields.filter { $0.id != ExtraField.zip64ID }
            let needsSizes = compressedSize >= UInt64(zip64Marker32) || uncompressedSize >= UInt64(zip64Marker32)
            let needsOffset = localHeaderOffset >= UInt64(zip64Marker32)
            if needsSizes || needsOffset {
                var zip64 = ByteWriter()
                if needsSizes {
                    zip64.uint64(uncompressedSize)
                    zip64.uint64(compressedSize)
                }
                if needsOffset { zip64.uint64(localHeaderOffset) }
                extras.insert(ExtraField(id: ExtraField.zip64ID, data: zip64.data), at: 0)
            }
            var writer = ByteWriter()
            writer.uint32(centralDirectorySignature)
            writer.uint16(versionMadeBy)
            writer.uint16((needsSizes || needsOffset) ? max(versionNeeded, 45) : versionNeeded)
            writer.uint16(flags.rawValue)
            writer.uint16(method.rawValue)
            writer.uint16(dosTime)
            writer.uint16(dosDate)
            writer.uint32(crc32)
            writer.uint32(needsSizes ? zip64Marker32 : UInt32(compressedSize))
            writer.uint32(needsSizes ? zip64Marker32 : UInt32(uncompressedSize))
            let extraData = ExtraField.serialize(extras)
            writer.uint16(UInt16(clamping: rawName.count))
            writer.uint16(UInt16(clamping: extraData.count))
            writer.uint16(UInt16(clamping: rawComment.count))
            writer.uint16(UInt16(clamping: min(UInt64(diskNumberStart), UInt64(zip64Marker16))))
            writer.uint16(internalAttributes)
            writer.uint32(externalAttributes)
            writer.uint32(needsOffset ? zip64Marker32 : UInt32(localHeaderOffset))
            writer.data(rawName)
            writer.data(extraData)
            writer.data(rawComment)
            return writer.data
        }
    }

    /// Parses the central directory (the bytes from ``EndOfCentralDirectory/centralDirectoryOffset``
    /// for ``EndOfCentralDirectory/centralDirectorySize`` bytes).
    public static func parseCentralDirectory(_ data: Data, expectedCount: Int? = nil) throws -> [CentralDirectoryEntry] {
        let reader = ByteReader(data)
        var entries: [CentralDirectoryEntry] = []
        if let expectedCount { entries.reserveCapacity(min(expectedCount, 1_000_000)) }
        var position = 0
        while position + 4 <= data.count {
            let signature = try reader.uint32(at: position)
            guard signature == centralDirectorySignature else {
                if signature == zip64EndOfCentralDirectorySignature || signature == endOfCentralDirectorySignature { break }
                throw FormatError.badSignature(expected: centralDirectorySignature, found: signature)
            }
            guard position + centralDirectoryHeaderLength <= data.count else { throw FormatError.truncated }
            let nameLength = Int(try reader.uint16(at: position + 28))
            let extraLength = Int(try reader.uint16(at: position + 30))
            let commentLength = Int(try reader.uint16(at: position + 32))
            let end = position + centralDirectoryHeaderLength + nameLength + extraLength + commentLength
            guard end <= data.count else { throw FormatError.truncated }
            let nameStart = position + centralDirectoryHeaderLength
            let extraStart = nameStart + nameLength
            let commentStart = extraStart + extraLength
            let extras = ExtraField.parse(reader.slice(extraStart, extraLength))
            var compressed = UInt64(try reader.uint32(at: position + 20))
            var uncompressed = UInt64(try reader.uint32(at: position + 24))
            var disk = UInt32(try reader.uint16(at: position + 34))
            var offset = UInt64(try reader.uint32(at: position + 42))
            if let zip64 = extras.first(where: { $0.id == ExtraField.zip64ID }) {
                let values = try Zip64ExtraField.parse(
                    zip64.data,
                    hasUncompressed: uncompressed == UInt64(zip64Marker32),
                    hasCompressed: compressed == UInt64(zip64Marker32),
                    hasOffset: offset == UInt64(zip64Marker32),
                    hasDisk: disk == UInt32(zip64Marker16)
                )
                uncompressed = values.uncompressedSize ?? uncompressed
                compressed = values.compressedSize ?? compressed
                offset = values.localHeaderOffset ?? offset
                disk = values.diskNumberStart ?? disk
            }
            entries.append(CentralDirectoryEntry(
                versionMadeBy: try reader.uint16(at: position + 4),
                versionNeeded: try reader.uint16(at: position + 6),
                flags: GeneralPurposeFlags(rawValue: try reader.uint16(at: position + 8)),
                method: CompressionMethod(rawValue: try reader.uint16(at: position + 10)),
                dosTime: try reader.uint16(at: position + 12),
                dosDate: try reader.uint16(at: position + 14),
                crc32: try reader.uint32(at: position + 16),
                compressedSize: compressed,
                uncompressedSize: uncompressed,
                diskNumberStart: disk,
                internalAttributes: try reader.uint16(at: position + 36),
                externalAttributes: try reader.uint32(at: position + 38),
                localHeaderOffset: offset,
                rawName: reader.slice(nameStart, nameLength),
                extraFields: extras,
                rawComment: reader.slice(commentStart, commentLength)
            ))
            position = end
        }
        if let expectedCount, entries.count < expectedCount {
            throw FormatError.entryCountMismatch(expected: expectedCount, found: entries.count)
        }
        return entries
    }

    // MARK: - Local file header

    /// A local file header (before each entry's data).
    public struct LocalFileHeader: Hashable, Sendable {
        /// The APPNOTE version needed to extract.
        public var versionNeeded: UInt16
        /// The general purpose bit flags.
        public var flags: GeneralPurposeFlags
        /// The compression method.
        public var method: CompressionMethod
        /// The modification time in MS-DOS format.
        public var dosTime: UInt16
        /// The modification date in MS-DOS format.
        public var dosDate: UInt16
        /// The CRC-32 (0 when a data descriptor follows the data).
        public var crc32: UInt32
        /// The compressed size (from the ZIP64 extra field when marked).
        public var compressedSize: UInt64
        /// The uncompressed size (from the ZIP64 extra field when marked).
        public var uncompressedSize: UInt64
        /// The name bytes as stored.
        public var rawName: Data
        /// The extra fields in stored order.
        public var extraFields: [ExtraField]

        /// A header; the defaults describe a UTF-8 named Deflate entry.
        public init(
            versionNeeded: UInt16 = 20,
            flags: GeneralPurposeFlags = [.utf8],
            method: CompressionMethod = .deflated,
            dosTime: UInt16 = 0,
            dosDate: UInt16 = 0,
            crc32: UInt32 = 0,
            compressedSize: UInt64 = 0,
            uncompressedSize: UInt64 = 0,
            rawName: Data,
            extraFields: [ExtraField] = []
        ) {
            self.versionNeeded = versionNeeded
            self.flags = flags
            self.method = method
            self.dosTime = dosTime
            self.dosDate = dosDate
            self.crc32 = crc32
            self.compressedSize = compressedSize
            self.uncompressedSize = uncompressedSize
            self.rawName = rawName
            self.extraFields = extraFields
        }

        /// The number of bytes of the header including name and extra fields: the entry data
        /// starts at `localHeaderOffset + headerLength`.
        public var headerLength: Int {
            localFileHeaderLength + rawName.count + ExtraField.serialize(serializedExtras).count
        }

        var needsZip64: Bool {
            compressedSize >= UInt64(zip64Marker32) || uncompressedSize >= UInt64(zip64Marker32)
        }

        var serializedExtras: [ExtraField] {
            var extras = extraFields.filter { $0.id != ExtraField.zip64ID }
            if needsZip64 {
                var zip64 = ByteWriter()
                zip64.uint64(uncompressedSize)
                zip64.uint64(compressedSize)
                extras.insert(ExtraField(id: ExtraField.zip64ID, data: zip64.data), at: 0)
            }
            return extras
        }

        /// The header bytes (ZIP64 extra field added when a size overflows 32 bits).
        public func serialized() -> Data {
            var writer = ByteWriter()
            writer.uint32(localFileHeaderSignature)
            writer.uint16(needsZip64 ? max(versionNeeded, 45) : versionNeeded)
            writer.uint16(flags.rawValue)
            writer.uint16(method.rawValue)
            writer.uint16(dosTime)
            writer.uint16(dosDate)
            writer.uint32(crc32)
            writer.uint32(needsZip64 ? zip64Marker32 : UInt32(compressedSize))
            writer.uint32(needsZip64 ? zip64Marker32 : UInt32(uncompressedSize))
            let extraData = ExtraField.serialize(serializedExtras)
            writer.uint16(UInt16(clamping: rawName.count))
            writer.uint16(UInt16(clamping: extraData.count))
            writer.data(rawName)
            writer.data(extraData)
            return writer.data
        }
    }

    /// Parses a local file header from the bytes at its offset (at least the fixed 30 bytes plus
    /// name and extra field).
    public static func parseLocalFileHeader(_ data: Data) throws -> LocalFileHeader {
        let reader = ByteReader(data)
        guard data.count >= localFileHeaderLength else { throw FormatError.truncated }
        let signature = try reader.uint32(at: 0)
        guard signature == localFileHeaderSignature else {
            throw FormatError.badSignature(expected: localFileHeaderSignature, found: signature)
        }
        let nameLength = Int(try reader.uint16(at: 26))
        let extraLength = Int(try reader.uint16(at: 28))
        guard data.count >= localFileHeaderLength + nameLength + extraLength else { throw FormatError.truncated }
        let extras = ExtraField.parse(reader.slice(localFileHeaderLength + nameLength, extraLength))
        var compressed = UInt64(try reader.uint32(at: 18))
        var uncompressed = UInt64(try reader.uint32(at: 22))
        if let zip64 = extras.first(where: { $0.id == ExtraField.zip64ID }) {
            let values = try Zip64ExtraField.parse(
                zip64.data,
                hasUncompressed: uncompressed == UInt64(zip64Marker32),
                hasCompressed: compressed == UInt64(zip64Marker32),
                hasOffset: false,
                hasDisk: false
            )
            uncompressed = values.uncompressedSize ?? uncompressed
            compressed = values.compressedSize ?? compressed
        }
        return LocalFileHeader(
            versionNeeded: try reader.uint16(at: 4),
            flags: GeneralPurposeFlags(rawValue: try reader.uint16(at: 6)),
            method: CompressionMethod(rawValue: try reader.uint16(at: 8)),
            dosTime: try reader.uint16(at: 10),
            dosDate: try reader.uint16(at: 12),
            crc32: try reader.uint32(at: 14),
            compressedSize: compressed,
            uncompressedSize: uncompressed,
            rawName: reader.slice(localFileHeaderLength, nameLength),
            extraFields: extras
        )
    }

    /// A data descriptor written after streamed entry data (general purpose bit 3).
    public static func serializedDataDescriptor(crc32: UInt32, compressedSize: UInt64, uncompressedSize: UInt64) -> Data {
        var writer = ByteWriter()
        writer.uint32(dataDescriptorSignature)
        writer.uint32(crc32)
        if compressedSize >= UInt64(zip64Marker32) || uncompressedSize >= UInt64(zip64Marker32) {
            writer.uint64(compressedSize)
            writer.uint64(uncompressedSize)
        } else {
            writer.uint32(UInt32(compressedSize))
            writer.uint32(UInt32(uncompressedSize))
        }
        return writer.data
    }

    // MARK: - DOS date and time

    /// Converts DOS date and time fields to a date in `timeZone`; `nil` for invalid fields.
    public static func date(dosTime: UInt16, dosDate: UInt16, timeZone: TimeZone = .autoupdatingCurrent) -> Date? {
        var components = DateComponents()
        components.year = 1980 + Int(dosDate >> 9)
        components.month = Int((dosDate >> 5) & 0x0F)
        components.day = Int(dosDate & 0x1F)
        components.hour = Int(dosTime >> 11)
        components.minute = Int((dosTime >> 5) & 0x3F)
        components.second = Int(dosTime & 0x1F) * 2
        guard let month = components.month, (1...12).contains(month),
              let day = components.day, (1...31).contains(day),
              let hour = components.hour, hour < 24,
              let minute = components.minute, minute < 60,
              let second = components.second, second < 60 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard let date = calendar.date(from: components),
              calendar.component(.day, from: date) == day else { return nil }
        return date
    }

    /// Converts a date to DOS date and time fields in `timeZone` (2-second resolution; dates
    /// before 1980 are clamped to 1980-01-01 00:00, after 2107 to 2107-12-31 23:59:58).
    public static func dosDateTime(from date: Date, timeZone: TimeZone = .autoupdatingCurrent) -> (time: UInt16, date: UInt16) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        guard let year = parts.year, year >= 1980 else { return (0, (1 << 5) | 1) }
        guard year <= 2107 else { return ((23 << 11) | (59 << 5) | 29, (127 << 9) | (12 << 5) | 31) }
        let time = UInt16((parts.hour ?? 0) << 11 | (parts.minute ?? 0) << 5 | (parts.second ?? 0) / 2)
        let day = UInt16((year - 1980) << 9 | (parts.month ?? 1) << 5 | (parts.day ?? 1))
        return (time, day)
    }
}

// MARK: - Byte helpers

extension ZipFormat {
    /// Little-endian reads with bounds checks.
    struct ByteReader {
        let bytes: [UInt8]

        init(_ data: Data) { bytes = [UInt8](data) }

        func uint16(at offset: Int) throws -> UInt16 {
            guard offset >= 0, offset + 2 <= bytes.count else { throw ZipFormat.FormatError.truncated }
            return UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8
        }

        func uint32(at offset: Int) throws -> UInt32 {
            guard offset >= 0, offset + 4 <= bytes.count else { throw ZipFormat.FormatError.truncated }
            return UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8 | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24
        }

        func uint64(at offset: Int) throws -> UInt64 {
            guard offset >= 0, offset + 8 <= bytes.count else { throw ZipFormat.FormatError.truncated }
            var value: UInt64 = 0
            for index in 0..<8 { value |= UInt64(bytes[offset + index]) << (8 * UInt64(index)) }
            return value
        }

        func slice(_ offset: Int, _ length: Int) -> Data {
            guard length > 0, offset >= 0, offset + length <= bytes.count else { return Data() }
            return Data(bytes[offset..<(offset + length)])
        }
    }

    /// Little-endian writes.
    struct ByteWriter {
        var data = Data()

        mutating func uint16(_ value: UInt16) {
            data.append(UInt8(value & 0xFF))
            data.append(UInt8(value >> 8))
        }

        mutating func uint32(_ value: UInt32) {
            for shift in stride(from: 0, to: 32, by: 8) { data.append(UInt8((value >> UInt32(shift)) & 0xFF)) }
        }

        mutating func uint64(_ value: UInt64) {
            for shift in stride(from: 0, to: 64, by: 8) { data.append(UInt8((value >> UInt64(shift)) & 0xFF)) }
        }

        mutating func data(_ bytes: Data) { data.append(bytes) }
    }
}
