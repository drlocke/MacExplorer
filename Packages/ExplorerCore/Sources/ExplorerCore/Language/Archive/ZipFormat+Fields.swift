import Foundation

extension ZipFormat {
    // MARK: - Extra fields

    /// One extra field (header ID + data).
    public struct ExtraField: Hashable, Sendable {
        /// ZIP64 extended information.
        public static let zip64ID: UInt16 = 0x0001
        /// Extended timestamp (UT).
        public static let extendedTimestampID: UInt16 = 0x5455
        /// Info-ZIP Unicode Path.
        public static let unicodePathID: UInt16 = 0x7075
        /// WinZip AES encryption.
        public static let aesID: UInt16 = 0x9901

        /// The header ID (``zip64ID``, ``extendedTimestampID`` …).
        public var id: UInt16
        /// The field data without the 4-byte header.
        public var data: Data

        /// A field.
        public init(id: UInt16, data: Data) {
            self.id = id
            self.data = data
        }

        /// Splits an extra-field block into fields; a truncated trailing field is ignored.
        public static func parse(_ data: Data) -> [ExtraField] {
            let bytes = [UInt8](data)
            var fields: [ExtraField] = []
            var position = 0
            while position + 4 <= bytes.count {
                let id = UInt16(bytes[position]) | UInt16(bytes[position + 1]) << 8
                let length = Int(UInt16(bytes[position + 2]) | UInt16(bytes[position + 3]) << 8)
                let start = position + 4
                guard start + length <= bytes.count else { break }
                fields.append(ExtraField(id: id, data: Data(bytes[start..<(start + length)])))
                position = start + length
            }
            return fields
        }

        /// Joins fields into an extra-field block.
        public static func serialize(_ fields: [ExtraField]) -> Data {
            var writer = ByteWriter()
            for field in fields {
                writer.uint16(field.id)
                writer.uint16(UInt16(clamping: field.data.count))
                writer.data(field.data.prefix(Int(UInt16.max)))
            }
            return writer.data
        }
    }

    /// The values of a ZIP64 extended information field; only the fields whose 32-bit (or
    /// 16-bit) counterpart holds the marker are present, in this order.
    public struct Zip64ExtraField: Hashable, Sendable {
        /// The 64-bit uncompressed size.
        public var uncompressedSize: UInt64?
        /// The 64-bit compressed size.
        public var compressedSize: UInt64?
        /// The 64-bit offset of the local header.
        public var localHeaderOffset: UInt64?
        /// The 32-bit number of the disk on which the entry starts.
        public var diskNumberStart: UInt32?

        /// Reads the values whose 32-bit counterparts hold the marker, in APPNOTE order; throws ``ZipFormat/FormatError/truncated`` when the data is too short.
        public static func parse(_ data: Data, hasUncompressed: Bool, hasCompressed: Bool, hasOffset: Bool, hasDisk: Bool) throws -> Zip64ExtraField {
            let reader = ByteReader(data)
            var position = 0
            var result = Zip64ExtraField()
            if hasUncompressed {
                result.uncompressedSize = try reader.uint64(at: position)
                position += 8
            }
            if hasCompressed {
                result.compressedSize = try reader.uint64(at: position)
                position += 8
            }
            if hasOffset {
                result.localHeaderOffset = try reader.uint64(at: position)
                position += 8
            }
            if hasDisk {
                result.diskNumberStart = try reader.uint32(at: position)
            }
            return result
        }
    }

    /// The extended timestamp field (0x5455): Unix times in seconds.
    public struct ExtendedTimestamp: Hashable, Sendable {
        /// The modification time.
        public var modification: Date?
        /// The last access time (local header copy only).
        public var access: Date?
        /// The creation time (local header copy only).
        public var creation: Date?

        /// A timestamp field.
        public init(modification: Date? = nil, access: Date? = nil, creation: Date? = nil) {
            self.modification = modification
            self.access = access
            self.creation = creation
        }

        /// Parses the field; the central directory copy carries only the modification time.
        public init?(data: Data) {
            let bytes = [UInt8](data)
            guard let flags = bytes.first else { return nil }
            var position = 1
            func next() -> Date? {
                guard position + 4 <= bytes.count else { return nil }
                let raw = UInt32(bytes[position]) | UInt32(bytes[position + 1]) << 8 | UInt32(bytes[position + 2]) << 16 | UInt32(bytes[position + 3]) << 24
                position += 4
                return Date(timeIntervalSince1970: TimeInterval(Int32(bitPattern: raw)))
            }
            if flags & 0x1 != 0 { modification = next() }
            if flags & 0x2 != 0 { access = next() }
            if flags & 0x4 != 0 { creation = next() }
        }

        /// The field data; `includeAll` = local header form (all present times), otherwise the
        /// central directory form (flags for all present times, only the modification time).
        public func serialized(includeAll: Bool = true) -> Data {
            var flags: UInt8 = 0
            if modification != nil { flags |= 0x1 }
            if access != nil { flags |= 0x2 }
            if creation != nil { flags |= 0x4 }
            var writer = ByteWriter()
            writer.data(Data([flags]))
            func append(_ date: Date?) {
                guard let date else { return }
                let seconds = Int32(clamping: Int64(date.timeIntervalSince1970.rounded(.down)))
                writer.uint32(UInt32(bitPattern: seconds))
            }
            append(modification)
            if includeAll {
                append(access)
                append(creation)
            }
            return writer.data
        }
    }

    /// The WinZip AES field (0x9901).
    public struct AESExtraField: Hashable, Sendable {
        /// AE-1 (1) stores the CRC, AE-2 (2) does not.
        public var vendorVersion: UInt16
        /// 1 = AES-128, 2 = AES-192, 3 = AES-256.
        public var strength: UInt8
        /// The compression method of the decrypted data.
        public var actualMethod: CompressionMethod

        /// An AES field; the default is AE-2 with AES-256 over Deflate.
        public init(vendorVersion: UInt16 = 2, strength: UInt8 = 3, actualMethod: CompressionMethod = .deflated) {
            self.vendorVersion = vendorVersion
            self.strength = strength
            self.actualMethod = actualMethod
        }

        /// Parses the 7-byte field.
        public init?(data: Data) {
            let bytes = [UInt8](data)
            guard bytes.count >= 7, bytes[2] == UInt8(ascii: "A"), bytes[3] == UInt8(ascii: "E") else { return nil }
            vendorVersion = UInt16(bytes[0]) | UInt16(bytes[1]) << 8
            strength = bytes[4]
            actualMethod = CompressionMethod(rawValue: UInt16(bytes[5]) | UInt16(bytes[6]) << 8)
        }

        /// The key length in bits (128, 192 or 256), `nil` for an unknown strength.
        public var keyBits: Int? {
            switch strength {
            case 1: 128
            case 2: 192
            case 3: 256
            default: nil
            }
        }

        /// The salt length that precedes the encrypted data.
        public var saltLength: Int? { keyBits.map { $0 / 16 } }

        /// The 7-byte field data.
        public func serialized() -> Data {
            var writer = ByteWriter()
            writer.uint16(vendorVersion)
            writer.data(Data([UInt8(ascii: "A"), UInt8(ascii: "E"), strength]))
            writer.uint16(actualMethod.rawValue)
            return writer.data
        }
    }

    /// The Info-ZIP Unicode Path field (0x7075): a UTF-8 name valid while the CRC of the stored
    /// name matches.
    public struct UnicodePathExtraField: Hashable, Sendable {
        /// The CRC-32 of the stored (legacy-encoded) name.
        public var nameCRC32: UInt32
        /// The UTF-8 name.
        public var name: String

        /// Parses version 1 of the field.
        public init?(data: Data) {
            let bytes = [UInt8](data)
            guard bytes.count >= 5, bytes[0] == 1 else { return nil }
            nameCRC32 = UInt32(bytes[1]) | UInt32(bytes[2]) << 8 | UInt32(bytes[3]) << 16 | UInt32(bytes[4]) << 24
            guard let decoded = String(bytes: bytes[5...], encoding: .utf8) else { return nil }
            name = decoded
        }
    }

    // MARK: - CRC-32

    /// The ZIP CRC-32 (polynomial 0xEDB88320), computable incrementally.
    public struct CRC32: Hashable, Sendable {
        static let table: [UInt32] = (0..<256).map { index in
            var value = UInt32(index)
            for _ in 0..<8 {
                value = value & 1 != 0 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1
            }
            return value
        }

        private var state: UInt32 = 0xFFFF_FFFF

        /// A checksum of no data.
        public init() {}

        /// Adds bytes to the checksum.
        public mutating func update(_ data: Data) {
            data.withUnsafeBytes { buffer in
                update(buffer.bindMemory(to: UInt8.self))
            }
        }

        /// Adds bytes to the checksum.
        public mutating func update(_ bytes: UnsafeBufferPointer<UInt8>) {
            var crc = state
            let table = Self.table
            for byte in bytes {
                crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
            }
            state = crc
        }

        /// The checksum of the bytes added so far.
        public var value: UInt32 { state ^ 0xFFFF_FFFF }

        /// The checksum of `data`.
        public static func checksum(_ data: Data) -> UInt32 {
            var crc = CRC32()
            crc.update(data)
            return crc.value
        }
    }

    // MARK: - Entry names (DEV-089)

    /// A code page for names without the UTF-8 flag ("Filename encoding" pop-up).
    public enum NameEncoding: String, Hashable, Codable, Sendable, CaseIterable {
        /// IBM PC (DOS Latin US), the ZIP default.
        case cp437
        /// DOS Latin 1 (Western Europe).
        case cp850
        /// DOS Latin 2 (Central Europe).
        case cp852
        /// DOS Cyrillic.
        case cp866
        /// Shift JIS (Japanese Windows).
        case cp932
        /// GBK (Simplified Chinese Windows).
        case cp936
        /// Unified Hangul (Korean Windows).
        case cp949
        /// Windows Latin 1.
        case cp1252
        /// UTF-8 without the language encoding flag.
        case utf8

        /// The Foundation encoding.
        public var stringEncoding: String.Encoding {
            let cfEncoding: UInt32
            switch self {
            case .cp437: cfEncoding = 0x0400
            case .cp850: cfEncoding = 0x0410
            case .cp852: cfEncoding = 0x0412
            case .cp866: cfEncoding = 0x0413
            case .cp932: cfEncoding = 0x0420
            case .cp936: cfEncoding = 0x0421
            case .cp949: cfEncoding = 0x0422
            case .cp1252: cfEncoding = 0x0500
            case .utf8: return .utf8
            }
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEncoding))
        }

        /// The name shown in the pop-up.
        public var localizedName: String {
            switch self {
            case .cp437: loc("archive.encoding.cp437")
            case .cp850: loc("archive.encoding.cp850")
            case .cp852: loc("archive.encoding.cp852")
            case .cp866: loc("archive.encoding.cp866")
            case .cp932: loc("archive.encoding.cp932")
            case .cp936: loc("archive.encoding.cp936")
            case .cp949: loc("archive.encoding.cp949")
            case .cp1252: loc("archive.encoding.cp1252")
            case .utf8: loc("archive.encoding.utf8")
            }
        }

        /// The legacy code page for a system language (DEV-089): de/fr/es/it → CP850,
        /// en → CP437, ja → CP932, zh-Hans → CP936, ru → CP866; Central European languages
        /// → CP852, ko → CP949; anything else CP437.
        public static func legacyEncoding(forLanguage identifier: String) -> NameEncoding {
            let lower = identifier.lowercased().replacingOccurrences(of: "_", with: "-")
            let language = lower.split(separator: "-").first.map(String.init) ?? lower
            switch language {
            case "de", "fr", "es", "it", "pt", "nl", "da", "sv", "nb", "no", "fi", "is", "ca": return .cp850
            case "cs", "pl", "hu", "sk", "sl", "hr", "ro", "bs", "sr": return .cp852
            case "ru", "uk", "be", "bg": return .cp866
            case "ja": return .cp932
            case "zh": return lower.contains("hant") || lower.contains("tw") || lower.contains("hk") ? .cp437 : .cp936
            case "ko": return .cp949
            default: return .cp437
            }
        }

        /// The legacy code page for the current system language.
        public static var defaultLegacy: NameEncoding {
            legacyEncoding(forLanguage: Locale.preferredLanguages.first ?? "en")
        }
    }

    /// Decodes a stored entry name: UTF-8 when the flag is set or the bytes are valid UTF-8;
    /// otherwise the Unicode Path extra field when its CRC matches the stored bytes; otherwise
    /// the legacy code page. The result is NFC-normalized.
    public static func decodeName(_ raw: Data, flags: GeneralPurposeFlags, unicodePath: UnicodePathExtraField? = nil, legacyEncoding: NameEncoding) -> String {
        if flags.contains(.utf8) || legacyEncoding == .utf8, let text = String(data: raw, encoding: .utf8) {
            return text.precomposedStringWithCanonicalMapping
        }
        if let unicodePath, unicodePath.nameCRC32 == CRC32.checksum(raw) {
            return unicodePath.name.precomposedStringWithCanonicalMapping
        }
        if let text = String(data: raw, encoding: .utf8) {
            return text.precomposedStringWithCanonicalMapping
        }
        if let text = String(data: raw, encoding: legacyEncoding.stringEncoding) {
            return text.precomposedStringWithCanonicalMapping
        }
        return String(decoding: raw, as: UTF8.self)
    }

    /// Decodes a name with an explicitly chosen encoding (the pop-up re-decodes every name).
    public static func decodeName(_ raw: Data, using encoding: NameEncoding) -> String? {
        String(data: raw, encoding: encoding.stringEncoding)?.precomposedStringWithCanonicalMapping
    }

    /// The bytes MacExplorer writes for a name: NFC-normalized UTF-8 (set the ``GeneralPurposeFlags/utf8``
    /// flag). Folder names get a trailing `/`.
    public static func encodeName(_ name: String, isDirectory: Bool = false) -> Data {
        var text = name.precomposedStringWithCanonicalMapping
        if isDirectory, !text.hasSuffix("/") { text += "/" }
        return Data(text.utf8)
    }

    /// External attributes for a Unix mode (upper 16 bits) plus the DOS directory bit.
    public static func externalAttributes(unixMode: UInt16, isDirectory: Bool) -> UInt32 {
        (UInt32(unixMode) << 16) | (isDirectory ? 0x10 : 0)
    }
}
