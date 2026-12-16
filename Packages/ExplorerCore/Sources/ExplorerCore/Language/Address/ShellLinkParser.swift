import Foundation

/// Reads Windows shortcut files (`.lnk`, MS-SHLLINK) and internet shortcuts (`.url`,
/// `.webloc`, `.inetloc`) from their bytes (DEV-181, DEV-180).
///
/// The `.lnk` parser reads the ShellLinkHeader, skips the LinkTargetIDList, reads LinkInfo
/// (LocalBasePath, CommonNetworkRelativeLink NetName + CommonPathSuffix, VolumeID), the
/// StringData section (name, relative path, working directory, arguments, icon location) and the
/// EnvironmentVariableDataBlock. Resolving the target against mounted volumes is ExplorerFileSystem's
/// `LinkResolver`; `.lnk` files are never created (plan §1.2).
public enum ShellLinkParser {
    /// Why a file could not be parsed.
    public enum ParseError: Error, Hashable, Sendable {
        /// The header size or class identifier is wrong: not a shell link.
        case notAShellLink
        /// The data ends inside a structure.
        case truncated
        /// An internet shortcut without a usable URL.
        case missingURL
    }

    /// The Windows drive type stored in a VolumeID structure.
    public enum DriveType: UInt32, Hashable, Sendable {
        /// DRIVE_UNKNOWN.
        case unknown = 0
        /// DRIVE_NO_ROOT_DIR.
        case noRootDirectory = 1
        /// DRIVE_REMOVABLE (USB sticks, memory cards).
        case removable = 2
        /// DRIVE_FIXED (internal and external disks).
        case fixed = 3
        /// DRIVE_REMOTE (network drives).
        case remote = 4
        /// DRIVE_CDROM.
        case cdrom = 5
        /// DRIVE_RAMDISK.
        case ramDisk = 6
    }

    /// A parsed `.lnk` file.
    public struct ShellLink: Hashable, Sendable {
        /// The raw `LinkFlags`.
        public var linkFlags: UInt32
        /// The target's Windows file attributes (`FILE_ATTRIBUTE_DIRECTORY` = 0x10).
        public var fileAttributes: UInt32
        /// The target's creation time from the header.
        public var creationTime: Date?
        /// The target's last access time from the header.
        public var accessTime: Date?
        /// The target's last write time from the header.
        public var writeTime: Date?
        /// The target's size from the header (lower 32 bits).
        public var fileSize: UInt32
        /// LinkInfo `LocalBasePath` (for example `C:\Users\anna\Documents`).
        public var localBasePath: String?
        /// LinkInfo `CommonPathSuffix`, appended to the base path or the network name.
        public var commonPathSuffix: String?
        /// CommonNetworkRelativeLink `NetName` (for example `\\server\share`).
        public var netName: String?
        /// CommonNetworkRelativeLink `DeviceName` (a mapped drive such as `Z:`).
        public var deviceName: String?
        /// VolumeID `DriveType`.
        public var driveType: DriveType?
        /// VolumeID `DriveSerialNumber`.
        public var driveSerialNumber: UInt32?
        /// VolumeID `VolumeLabel`.
        public var volumeLabel: String?
        /// StringData NAME_STRING (the shortcut's comment).
        public var name: String?
        /// StringData RELATIVE_PATH, relative to the `.lnk` file (for example `.\target.txt`).
        public var relativePath: String?
        /// StringData WORKING_DIR.
        public var workingDirectory: String?
        /// StringData COMMAND_LINE_ARGUMENTS.
        public var arguments: String?
        /// StringData ICON_LOCATION.
        public var iconLocation: String?
        /// EnvironmentVariableDataBlock target (for example `%USERPROFILE%\Desktop`).
        public var environmentTarget: String?

        /// Whether the target is a folder (`FILE_ATTRIBUTE_DIRECTORY`).
        public var targetIsDirectory: Bool { fileAttributes & 0x10 != 0 }

        /// The local target path: LocalBasePath + CommonPathSuffix.
        public var localPath: String? {
            guard let localBasePath, !localBasePath.isEmpty else { return nil }
            return Self.join(localBasePath, commonPathSuffix)
        }

        /// The network target path: NetName + `\` + CommonPathSuffix (`\\server\share\dir\file`).
        public var networkPath: String? {
            guard let netName, !netName.isEmpty else { return nil }
            return Self.join(netName, commonPathSuffix)
        }

        /// The target paths in the order `LinkResolver` tries them: relative path, network path,
        /// local path, environment target.
        public var targetCandidates: [String] {
            [relativePath, networkPath, localPath, environmentTarget].compactMap { value in
                guard let value, !value.isEmpty else { return nil }
                return value
            }
        }

        /// The raw target shown when nothing resolves (DEV-178 alert).
        public var displayTarget: String? {
            localPath ?? networkPath ?? environmentTarget ?? relativePath
        }

        static func join(_ base: String, _ suffix: String?) -> String {
            guard let suffix, !suffix.isEmpty else { return base }
            if base.hasSuffix("\\") { return base + suffix }
            return base + "\\" + suffix
        }
    }

    /// The shell link class identifier `00021401-0000-0000-C000-000000000046` as stored.
    static let linkCLSID: [UInt8] = [0x01, 0x14, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46]

    /// LinkFlags bits used by the parser.
    public struct LinkFlags: OptionSet, Hashable, Sendable {
        /// The flag bits.
        public let rawValue: UInt32
        /// Flags from their bits.
        public init(rawValue: UInt32) { self.rawValue = rawValue }

        /// A LinkTargetIDList follows the header.
        public static let hasLinkTargetIDList = LinkFlags(rawValue: 1 << 0)
        /// A LinkInfo structure is present.
        public static let hasLinkInfo = LinkFlags(rawValue: 1 << 1)
        /// StringData has NAME_STRING.
        public static let hasName = LinkFlags(rawValue: 1 << 2)
        /// StringData has RELATIVE_PATH.
        public static let hasRelativePath = LinkFlags(rawValue: 1 << 3)
        /// StringData has WORKING_DIR.
        public static let hasWorkingDir = LinkFlags(rawValue: 1 << 4)
        /// StringData has COMMAND_LINE_ARGUMENTS.
        public static let hasArguments = LinkFlags(rawValue: 1 << 5)
        /// StringData has ICON_LOCATION.
        public static let hasIconLocation = LinkFlags(rawValue: 1 << 6)
        /// StringData is UTF-16LE (otherwise the system code page).
        public static let isUnicode = LinkFlags(rawValue: 1 << 7)
        /// LinkInfo is ignored.
        public static let forceNoLinkInfo = LinkFlags(rawValue: 1 << 8)
    }

    /// Whether `data` starts with a shell link header.
    public static func isShellLink(_ data: Data) -> Bool {
        let bytes = [UInt8](data.prefix(20))
        guard bytes.count == 20 else { return false }
        return bytes[0..<4] == [0x4C, 0, 0, 0] && Array(bytes[4..<20]) == linkCLSID
    }

    /// Parses a `.lnk` file.
    ///
    /// - Parameter ansiEncoding: the code page of non-Unicode strings (default Windows-1252).
    public static func parse(_ data: Data, ansiEncoding: String.Encoding = .windowsCP1252) throws -> ShellLink {
        let bytes = [UInt8](data)
        guard isShellLink(data), bytes.count >= 76 else {
            throw bytes.count < 76 && bytes.starts(with: [0x4C, 0, 0, 0]) ? ParseError.truncated : ParseError.notAShellLink
        }
        var reader = ByteReader(bytes: bytes)
        reader.offset = 20
        let flagsValue = try reader.uint32()
        let flags = LinkFlags(rawValue: flagsValue)
        let attributes = try reader.uint32()
        let creation = try reader.uint64()
        let access = try reader.uint64()
        let write = try reader.uint64()
        let fileSize = try reader.uint32()
        reader.offset = 76

        var link = ShellLink(
            linkFlags: flagsValue,
            fileAttributes: attributes,
            creationTime: fileTime(creation),
            accessTime: fileTime(access),
            writeTime: fileTime(write),
            fileSize: fileSize
        )

        if flags.contains(.hasLinkTargetIDList) {
            let size = Int(try reader.uint16())
            try reader.skip(size)
        }
        if flags.contains(.hasLinkInfo), !flags.contains(.forceNoLinkInfo) {
            try parseLinkInfo(&reader, into: &link, ansiEncoding: ansiEncoding)
        }
        let unicode = flags.contains(.isUnicode)
        if flags.contains(.hasName) { link.name = try reader.countedString(unicode: unicode, encoding: ansiEncoding) }
        if flags.contains(.hasRelativePath) { link.relativePath = try reader.countedString(unicode: unicode, encoding: ansiEncoding) }
        if flags.contains(.hasWorkingDir) { link.workingDirectory = try reader.countedString(unicode: unicode, encoding: ansiEncoding) }
        if flags.contains(.hasArguments) { link.arguments = try reader.countedString(unicode: unicode, encoding: ansiEncoding) }
        if flags.contains(.hasIconLocation) { link.iconLocation = try reader.countedString(unicode: unicode, encoding: ansiEncoding) }
        parseExtraData(&reader, into: &link, ansiEncoding: ansiEncoding)
        return link
    }

    static func parseLinkInfo(_ reader: inout ByteReader, into link: inout ShellLink, ansiEncoding: String.Encoding) throws {
        let start = reader.offset
        let size = Int(try reader.uint32())
        guard size >= 0x1C, start + size <= reader.bytes.count else { throw ParseError.truncated }
        let headerSize = Int(try reader.uint32())
        let infoFlags = try reader.uint32()
        let volumeIDOffset = Int(try reader.uint32())
        let localBasePathOffset = Int(try reader.uint32())
        let networkOffset = Int(try reader.uint32())
        let suffixOffset = Int(try reader.uint32())
        var localBasePathUnicodeOffset = 0
        var suffixUnicodeOffset = 0
        if headerSize >= 0x24 {
            localBasePathUnicodeOffset = Int(try reader.uint32())
            suffixUnicodeOffset = Int(try reader.uint32())
        }
        let info = ByteReader(bytes: Array(reader.bytes[start..<(start + size)]))

        if infoFlags & 0x1 != 0 {
            if volumeIDOffset > 0 {
                parseVolumeID(info, at: volumeIDOffset, into: &link, ansiEncoding: ansiEncoding)
            }
            if localBasePathUnicodeOffset > 0 {
                link.localBasePath = info.unicodeString(at: localBasePathUnicodeOffset)
            } else if localBasePathOffset > 0 {
                link.localBasePath = info.ansiString(at: localBasePathOffset, encoding: ansiEncoding)
            }
        }
        if infoFlags & 0x2 != 0, networkOffset > 0 {
            parseNetworkLink(info, at: networkOffset, into: &link, ansiEncoding: ansiEncoding)
        }
        if suffixUnicodeOffset > 0 {
            link.commonPathSuffix = info.unicodeString(at: suffixUnicodeOffset)
        } else if suffixOffset > 0 {
            link.commonPathSuffix = info.ansiString(at: suffixOffset, encoding: ansiEncoding)
        }
        reader.offset = start + size
    }

    static func parseVolumeID(_ info: ByteReader, at offset: Int, into link: inout ShellLink, ansiEncoding: String.Encoding) {
        guard let driveType = info.uint32(at: offset + 4),
              let serial = info.uint32(at: offset + 8),
              let labelOffset = info.uint32(at: offset + 12) else { return }
        link.driveType = DriveType(rawValue: driveType) ?? .unknown
        link.driveSerialNumber = serial
        if labelOffset == 0x14, let unicodeOffset = info.uint32(at: offset + 16) {
            link.volumeLabel = info.unicodeString(at: offset + Int(unicodeOffset))
        } else {
            link.volumeLabel = info.ansiString(at: offset + Int(labelOffset), encoding: ansiEncoding)
        }
    }

    static func parseNetworkLink(_ info: ByteReader, at offset: Int, into link: inout ShellLink, ansiEncoding: String.Encoding) {
        guard let flags = info.uint32(at: offset + 4),
              let netNameOffset = info.uint32(at: offset + 8),
              let deviceNameOffset = info.uint32(at: offset + 12) else { return }
        if netNameOffset > 0x14,
           let netNameUnicode = info.uint32(at: offset + 20),
           let deviceNameUnicode = info.uint32(at: offset + 24) {
            link.netName = info.unicodeString(at: offset + Int(netNameUnicode))
            if flags & 0x1 != 0 { link.deviceName = info.unicodeString(at: offset + Int(deviceNameUnicode)) }
        } else {
            link.netName = info.ansiString(at: offset + Int(netNameOffset), encoding: ansiEncoding)
            if flags & 0x1 != 0, deviceNameOffset > 0 {
                link.deviceName = info.ansiString(at: offset + Int(deviceNameOffset), encoding: ansiEncoding)
            }
        }
    }

    static func parseExtraData(_ reader: inout ByteReader, into link: inout ShellLink, ansiEncoding: String.Encoding) {
        while let size = reader.uint32(at: reader.offset), size >= 8, reader.offset + Int(size) <= reader.bytes.count {
            let blockStart = reader.offset
            let signature = reader.uint32(at: blockStart + 4) ?? 0
            if signature == 0xA000_0001, size >= 0x314 {
                let unicode = reader.unicodeString(at: blockStart + 8 + 260, maximumBytes: 520)
                let ansi = reader.ansiString(at: blockStart + 8, encoding: ansiEncoding, maximumBytes: 260)
                link.environmentTarget = (unicode?.isEmpty == false ? unicode : ansi)
            }
            reader.offset = blockStart + Int(size)
        }
    }

    /// FILETIME (100 ns since 1601-01-01 UTC) → `Date`; `nil` for zero.
    static func fileTime(_ value: UInt64) -> Date? {
        guard value != 0 else { return nil }
        let secondsFrom1601 = Double(value) / 10_000_000
        let offset1601To1970 = 11_644_473_600.0
        return Date(timeIntervalSince1970: secondsFrom1601 - offset1601To1970)
    }

    // MARK: - Internet shortcuts

    /// A parsed internet shortcut.
    public struct InternetShortcut: Hashable, Sendable {
        /// The target URL.
        public var url: URL
        /// `.url` files only: `IconFile=`.
        public var iconFile: String?
        /// `.url` files only: `IconIndex=`.
        public var iconIndex: Int?
    }

    /// Parses a Windows `.url` file (INI: `[InternetShortcut]` with `URL=`).
    public static func parseInternetShortcut(_ data: Data) throws -> InternetShortcut {
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) ?? ""
        var inSection = false
        var url: URL?
        var iconFile: String?
        var iconIndex: Int?
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") {
                inSection = line.caseInsensitiveCompare("[InternetShortcut]") == .orderedSame
                continue
            }
            guard inSection, let equals = line.firstIndex(of: "=") else { continue }
            let key = line[..<equals].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            switch key {
            case "url": url = URL(string: value)
            case "iconfile": iconFile = value
            case "iconindex": iconIndex = Int(value)
            default: break
            }
        }
        guard let url, url.scheme != nil else { throw ParseError.missingURL }
        return InternetShortcut(url: url, iconFile: iconFile, iconIndex: iconIndex)
    }

    /// Parses a `.webloc` or `.inetloc` property list (key `URL`).
    public static func parseWebLocation(_ data: Data) throws -> InternetShortcut {
        let plist = try? PropertyListSerialization.propertyList(from: data, format: nil)
        guard let dictionary = plist as? [String: Any], let text = dictionary["URL"] as? String,
              let url = URL(string: text), url.scheme != nil else {
            throw ParseError.missingURL
        }
        return InternetShortcut(url: url, iconFile: nil, iconIndex: nil)
    }

    // MARK: - Byte reading

    /// Little-endian reading with bounds checks.
    struct ByteReader {
        let bytes: [UInt8]
        var offset = 0

        init(bytes: [UInt8]) { self.bytes = bytes }

        mutating func uint16() throws -> UInt16 {
            guard offset + 2 <= bytes.count else { throw ParseError.truncated }
            defer { offset += 2 }
            return UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8
        }

        mutating func uint32() throws -> UInt32 {
            guard let value = uint32(at: offset) else { throw ParseError.truncated }
            offset += 4
            return value
        }

        mutating func uint64() throws -> UInt64 {
            guard offset + 8 <= bytes.count else { throw ParseError.truncated }
            var value: UInt64 = 0
            for index in 0..<8 { value |= UInt64(bytes[offset + index]) << (8 * UInt64(index)) }
            offset += 8
            return value
        }

        mutating func skip(_ count: Int) throws {
            guard count >= 0, offset + count <= bytes.count else { throw ParseError.truncated }
            offset += count
        }

        func uint32(at position: Int) -> UInt32? {
            guard position >= 0, position + 4 <= bytes.count else { return nil }
            return UInt32(bytes[position]) | UInt32(bytes[position + 1]) << 8 | UInt32(bytes[position + 2]) << 16 | UInt32(bytes[position + 3]) << 24
        }

        /// A NUL-terminated string in the ANSI code page.
        func ansiString(at position: Int, encoding: String.Encoding, maximumBytes: Int = .max) -> String? {
            guard position >= 0, position < bytes.count else { return nil }
            var end = position
            while end < bytes.count, bytes[end] != 0, end - position < maximumBytes { end += 1 }
            return String(bytes: bytes[position..<end], encoding: encoding)
        }

        /// A NUL-terminated UTF-16LE string.
        func unicodeString(at position: Int, maximumBytes: Int = .max) -> String? {
            guard position >= 0, position < bytes.count else { return nil }
            var units: [UInt16] = []
            var index = position
            while index + 1 < bytes.count, index - position < maximumBytes {
                let unit = UInt16(bytes[index]) | UInt16(bytes[index + 1]) << 8
                if unit == 0 { break }
                units.append(unit)
                index += 2
            }
            return String(decoding: units, as: UTF16.self)
        }

        /// A StringData entry: a 16-bit character count followed by the characters.
        mutating func countedString(unicode: Bool, encoding: String.Encoding) throws -> String {
            let count = Int(try uint16())
            let length = unicode ? count * 2 : count
            guard offset + length <= bytes.count else { throw ParseError.truncated }
            let slice = bytes[offset..<(offset + length)]
            offset += length
            if unicode {
                var units: [UInt16] = []
                units.reserveCapacity(count)
                var index = slice.startIndex
                while index + 1 < slice.endIndex {
                    units.append(UInt16(slice[index]) | UInt16(slice[index + 1]) << 8)
                    index += 2
                }
                return String(decoding: units, as: UTF16.self)
            }
            return String(bytes: slice, encoding: encoding) ?? String(decoding: slice, as: UTF8.self)
        }
    }
}
