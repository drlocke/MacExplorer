import Foundation
import Testing
@testable import ExplorerCore

/// Windows `.lnk` (MS-SHLLINK) and internet shortcut parsing (DEV-181, DEV-180). Most fixtures
/// are built byte by byte following the MS-SHLLINK structure definitions; one is the shortcut
/// that Windows created for the specification's own example (MS-SHLLINK §3.1).
@Suite("Shell link parser")
struct ShellLinkParserTests {
    /// Builds `.lnk` bytes.
    struct Builder {
        var flags: UInt32 = 0
        var attributes: UInt32 = 0x20
        var writeTime: UInt64 = 0
        var fileSize: UInt32 = 0
        var idList = false
        var linkInfo: [UInt8]?
        var strings: [(ShellLinkParser.LinkFlags, String)] = []
        var unicode = true
        var environmentTarget: String?

        static func le16(_ value: UInt16) -> [UInt8] { [UInt8(value & 0xFF), UInt8(value >> 8)] }
        static func le32(_ value: UInt32) -> [UInt8] { (0..<4).map { UInt8((value >> (8 * UInt32($0))) & 0xFF) } }
        static func le64(_ value: UInt64) -> [UInt8] { (0..<8).map { UInt8((value >> (8 * UInt64($0))) & 0xFF) } }
        static func ansi(_ text: String) -> [UInt8] { Array(text.data(using: .windowsCP1252) ?? Data()) + [0] }
        static func utf16(_ text: String) -> [UInt8] { text.utf16.flatMap { le16($0) } + [0, 0] }

        /// LinkInfo with VolumeID + LocalBasePath (and optionally the Unicode offsets).
        static func localInfo(base: String, suffix: String = "", unicodeOffsets: Bool = false, label: String = "OS") -> [UInt8] {
            let headerSize: UInt32 = unicodeOffsets ? 0x24 : 0x1C
            var volume = le32(0) + le32(3) + le32(0x1234_5678) + le32(0x10) + ansi(label)
            volume.replaceSubrange(0..<4, with: le32(UInt32(volume.count)))
            let volumeOffset = headerSize
            let baseOffset = volumeOffset + UInt32(volume.count)
            let baseBytes = ansi(base)
            let suffixOffset = baseOffset + UInt32(baseBytes.count)
            let suffixBytes = ansi(suffix)
            var body = volume + baseBytes + suffixBytes
            var baseUnicodeOffset: UInt32 = 0
            var suffixUnicodeOffset: UInt32 = 0
            if unicodeOffsets {
                baseUnicodeOffset = headerSize + UInt32(body.count)
                body += utf16(base)
                suffixUnicodeOffset = headerSize + UInt32(body.count)
                body += utf16(suffix)
            }
            var header = le32(0) + le32(headerSize) + le32(0x1) + le32(volumeOffset) + le32(baseOffset) + le32(0) + le32(suffixOffset)
            if unicodeOffsets { header += le32(baseUnicodeOffset) + le32(suffixUnicodeOffset) }
            var info = header + body
            info.replaceSubrange(0..<4, with: le32(UInt32(info.count)))
            return info
        }

        /// LinkInfo with CommonNetworkRelativeLink + CommonPathSuffix.
        static func networkInfo(netName: String, device: String?, suffix: String) -> [UInt8] {
            let headerSize: UInt32 = 0x1C
            let netNameBytes = ansi(netName)
            let deviceBytes = device.map(ansi) ?? []
            var network = le32(0) + le32(device == nil ? 0 : 1) + le32(0x14) + le32(device == nil ? 0 : 0x14 + UInt32(netNameBytes.count)) + le32(0x0002_0000) + netNameBytes + deviceBytes
            network.replaceSubrange(0..<4, with: le32(UInt32(network.count)))
            let networkOffset = headerSize
            let suffixOffset = networkOffset + UInt32(network.count)
            let body = network + ansi(suffix)
            var info = le32(0) + le32(headerSize) + le32(0x2) + le32(0) + le32(0) + le32(networkOffset) + le32(suffixOffset) + body
            info.replaceSubrange(0..<4, with: le32(UInt32(info.count)))
            return info
        }

        func build() -> Data {
            var flags = self.flags
            if idList { flags |= ShellLinkParser.LinkFlags.hasLinkTargetIDList.rawValue }
            if linkInfo != nil { flags |= ShellLinkParser.LinkFlags.hasLinkInfo.rawValue }
            if unicode { flags |= ShellLinkParser.LinkFlags.isUnicode.rawValue }
            for (flag, _) in strings { flags |= flag.rawValue }
            var bytes: [UInt8] = Self.le32(0x4C) + ShellLinkParser.linkCLSID + Self.le32(flags) + Self.le32(attributes)
            bytes += Self.le64(writeTime) + Self.le64(writeTime) + Self.le64(writeTime) + Self.le32(fileSize)
            bytes += Self.le32(0) + Self.le32(1) + Self.le16(0) + Self.le16(0) + Self.le32(0) + Self.le32(0)
            if idList {
                let item: [UInt8] = Self.le16(6) + [0x1F, 0x50, 0xE0, 0x4F] + Self.le16(0)
                bytes += Self.le16(UInt16(item.count)) + item
            }
            if let linkInfo { bytes += linkInfo }
            let order: [ShellLinkParser.LinkFlags] = [.hasName, .hasRelativePath, .hasWorkingDir, .hasArguments, .hasIconLocation]
            for flag in order {
                guard let text = strings.first(where: { $0.0 == flag })?.1 else { continue }
                if unicode {
                    bytes += Self.le16(UInt16(text.utf16.count)) + text.utf16.flatMap { Self.le16($0) }
                } else {
                    let ansi = Array(text.data(using: .windowsCP1252) ?? Data())
                    bytes += Self.le16(UInt16(ansi.count)) + ansi
                }
            }
            if let environmentTarget {
                var block = Self.le32(0x314) + Self.le32(0xA000_0001)
                var ansi = Array(environmentTarget.data(using: .windowsCP1252) ?? Data())
                ansi += [UInt8](repeating: 0, count: 260 - ansi.count)
                var wide = environmentTarget.utf16.flatMap { Self.le16($0) }
                wide += [UInt8](repeating: 0, count: 520 - wide.count)
                block += ansi + wide
                bytes += block
            }
            bytes += Self.le32(0)
            return Data(bytes)
        }
    }

    @Test func localTargetWithANSILinkInfo() throws {
        var builder = Builder()
        builder.idList = true
        builder.linkInfo = Builder.localInfo(base: "C:\\Users\\anna\\Documents\\report.docx")
        builder.strings = [(.hasRelativePath, "..\\Documents\\report.docx"), (.hasWorkingDir, "C:\\Users\\anna\\Documents")]
        builder.writeTime = 133_000_000_000_000_000
        builder.fileSize = 4_096
        let link = try ShellLinkParser.parse(builder.build())
        #expect(link.localBasePath == "C:\\Users\\anna\\Documents\\report.docx")
        #expect(link.localPath == "C:\\Users\\anna\\Documents\\report.docx")
        #expect(link.relativePath == "..\\Documents\\report.docx")
        #expect(link.workingDirectory == "C:\\Users\\anna\\Documents")
        #expect(link.driveType == .fixed)
        #expect(link.driveSerialNumber == 0x1234_5678)
        #expect(link.volumeLabel == "OS")
        #expect(link.fileSize == 4_096)
        #expect(!link.targetIsDirectory)
        #expect(link.writeTime.map { Int($0.timeIntervalSince1970) } == 1_655_526_400)
        #expect(link.targetCandidates == ["..\\Documents\\report.docx", "C:\\Users\\anna\\Documents\\report.docx"])
        #expect(link.displayTarget == "C:\\Users\\anna\\Documents\\report.docx")
    }

    @Test func unicodeLinkInfoWithSuffix() throws {
        var builder = Builder()
        builder.linkInfo = Builder.localInfo(base: "D:\\Fotos\\Überblick", suffix: "Jahr 2024", unicodeOffsets: true)
        builder.attributes = 0x10
        let link = try ShellLinkParser.parse(builder.build())
        #expect(link.localBasePath == "D:\\Fotos\\Überblick")
        #expect(link.commonPathSuffix == "Jahr 2024")
        #expect(link.localPath == "D:\\Fotos\\Überblick\\Jahr 2024")
        #expect(link.targetIsDirectory)
    }

    @Test func networkTarget() throws {
        var builder = Builder()
        builder.idList = true
        builder.linkInfo = Builder.networkInfo(netName: "\\\\server\\share", device: "Z:", suffix: "folder\\file.txt")
        builder.strings = [(.hasName, "Shared report")]
        let link = try ShellLinkParser.parse(builder.build())
        #expect(link.netName == "\\\\server\\share")
        #expect(link.deviceName == "Z:")
        #expect(link.networkPath == "\\\\server\\share\\folder\\file.txt")
        #expect(link.localPath == nil)
        #expect(link.name == "Shared report")
        #expect(link.targetCandidates == ["\\\\server\\share\\folder\\file.txt"])
        guard case .address(let address)? = NetworkPathParser.parse(link.networkPath ?? "") else {
            Issue.record("network path should parse")
            return
        }
        #expect(address.mountURL?.absoluteString == "smb://server/share")
        #expect(address.innerPath == "folder/file.txt")
    }

    @Test func relativeOnlyANSIStringsAndEnvironmentBlock() throws {
        var builder = Builder()
        builder.unicode = false
        builder.strings = [(.hasRelativePath, ".\\target.txt"), (.hasArguments, "--flag"), (.hasIconLocation, "%SystemRoot%\\icon.ico")]
        builder.environmentTarget = "%USERPROFILE%\\Desktop\\x.txt"
        let link = try ShellLinkParser.parse(builder.build())
        #expect(link.relativePath == ".\\target.txt")
        #expect(link.arguments == "--flag")
        #expect(link.iconLocation == "%SystemRoot%\\icon.ico")
        #expect(link.environmentTarget == "%USERPROFILE%\\Desktop\\x.txt")
        #expect(link.targetCandidates == [".\\target.txt", "%USERPROFILE%\\Desktop\\x.txt"])
        #expect(link.displayTarget == "%USERPROFILE%\\Desktop\\x.txt")
    }

    @Test func invalidData() {
        #expect(throws: ShellLinkParser.ParseError.notAShellLink) { try ShellLinkParser.parse(Data("hello".utf8)) }
        #expect(throws: ShellLinkParser.ParseError.notAShellLink) { try ShellLinkParser.parse(Data()) }
        var truncated = Builder()
        truncated.linkInfo = Builder.localInfo(base: "C:\\x")
        let full = truncated.build()
        #expect(throws: ShellLinkParser.ParseError.self) { try ShellLinkParser.parse(full.prefix(90)) }
        #expect(!ShellLinkParser.isShellLink(Data([0x4C, 0, 0, 0])))
        #expect(ShellLinkParser.isShellLink(full))
        var badStrings = Builder()
        badStrings.strings = [(.hasName, "abc")]
        let data = badStrings.build()
        #expect(throws: ShellLinkParser.ParseError.truncated) { try ShellLinkParser.parse(data.prefix(data.count - 6)) }
    }

    /// The shortcut of MS-SHLLINK §3.1 ("Shortcut to a File"), as Windows wrote it: a link to
    /// `C:\test\a.txt` with a LinkTargetIDList (My Computer › C:\ › test › a.txt), LinkInfo with
    /// VolumeID and LocalBasePath, a relative path and working directory in Unicode StringData
    /// and a TrackerDataBlock (machine "chris-xps") before the terminal block.
    static let specificationExample: String = """
        4C 00 00 00 01 14 02 00 00 00 00 00 C0 00 00 00 00 00 00 46 9B 00 08 00 20 00 00 00 D0 E9 EE F2
        15 15 C9 01 D0 E9 EE F2 15 15 C9 01 D0 E9 EE F2 15 15 C9 01 00 00 00 00 00 00 00 00 01 00 00 00
        00 00 00 00 00 00 00 00 00 00 00 00 BD 00 14 00 1F 50 E0 4F D0 20 EA 3A 69 10 A2 D8 08 00 2B 30
        30 9D 19 00 2F 43 3A 5C 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 46 00 31 00 00
        00 00 00 2C 39 69 A3 10 00 74 65 73 74 00 00 32 00 07 00 04 00 EF BE 2C 39 65 A3 2C 39 69 A3 26
        00 00 00 03 1E 00 00 00 00 F5 1E 00 00 00 00 00 00 00 00 00 00 74 00 65 00 73 00 74 00 00 00 14
        00 48 00 32 00 00 00 00 00 2C 39 69 A3 20 00 61 2E 74 78 74 00 34 00 07 00 04 00 EF BE 2C 39 69
        A3 2C 39 69 A3 26 00 00 00 2D 6E 00 00 00 00 96 01 00 00 00 00 00 00 00 00 00 00 61 00 2E 00 74
        00 78 00 74 00 00 00 14 00 00 00 3C 00 00 00 1C 00 00 00 01 00 00 00 1C 00 00 00 2D 00 00 00 00
        00 00 00 3B 00 00 00 11 00 00 00 03 00 00 00 81 8A 7A 30 10 00 00 00 00 43 3A 5C 74 65 73 74 5C
        61 2E 74 78 74 00 00 07 00 2E 00 5C 00 61 00 2E 00 74 00 78 00 74 00 07 00 43 00 3A 00 5C 00 74
        00 65 00 73 00 74 00 60 00 00 00 03 00 00 A0 58 00 00 00 00 00 00 00 63 68 72 69 73 2D 78 70 73
        00 00 00 00 00 00 00 40 78 C7 94 47 FA C7 46 B3 56 5C 2D C6 B6 D1 15 EC 46 CD 7B 22 7F DD 11 94
        99 00 13 72 16 87 4A 40 78 C7 94 47 FA C7 46 B3 56 5C 2D C6 B6 D1 15 EC 46 CD 7B 22 7F DD 11 94
        99 00 13 72 16 87 4A 00 00 00 00
        """

    static func bytes(fromHex hex: String) throws -> Data {
        try Data(hex.split(whereSeparator: \.isWhitespace).map { try #require(UInt8($0, radix: 16)) })
    }

    @Test func theSpecificationExampleCreatedOnWindowsIsParsed() throws {
        let data = try Self.bytes(fromHex: Self.specificationExample)
        #expect(data.count == 0x1CB)
        #expect(ShellLinkParser.isShellLink(data))
        let link = try ShellLinkParser.parse(data)
        let flags = ShellLinkParser.LinkFlags(rawValue: link.linkFlags)
        #expect(flags.isSuperset(of: [.hasLinkTargetIDList, .hasLinkInfo, .hasRelativePath, .hasWorkingDir, .isUnicode]))
        #expect(!flags.contains(.hasName) && !flags.contains(.hasArguments) && !flags.contains(.hasIconLocation))
        #expect(link.linkFlags == 0x0008_009B, "EnableTargetMetadata is set too")
        #expect(link.fileAttributes == 0x20, "FILE_ATTRIBUTE_ARCHIVE")
        #expect(!link.targetIsDirectory)
        #expect(link.fileSize == 0)
        // FILETIME 0x01C91515F2EEE9D0 = 2008-09-12 20:27:17.101 UTC for all three times.
        let written = try #require(link.writeTime)
        #expect(abs(written.timeIntervalSince1970 - 1_221_251_237.101) < 0.001)
        #expect(link.creationTime == link.writeTime && link.accessTime == link.writeTime)
        // LinkInfo: VolumeID (fixed disk, serial 307A8A81, no label) and LocalBasePath.
        #expect(link.localBasePath == "C:\\test\\a.txt")
        #expect(link.commonPathSuffix == "")
        #expect(link.localPath == "C:\\test\\a.txt")
        #expect(link.driveType == .fixed)
        #expect(link.driveSerialNumber == 0x307A_8A81)
        #expect(link.volumeLabel == "")
        #expect(link.netName == nil && link.networkPath == nil && link.deviceName == nil)
        // StringData.
        #expect(link.relativePath == ".\\a.txt")
        #expect(link.workingDirectory == "C:\\test")
        #expect(link.name == nil && link.arguments == nil && link.iconLocation == nil)
        // The TrackerDataBlock is skipped; there is no EnvironmentVariableDataBlock.
        #expect(link.environmentTarget == nil)
        // What LinkResolver tries, and what the can't-be-found alert shows.
        #expect(link.targetCandidates == [".\\a.txt", "C:\\test\\a.txt"])
        #expect(link.displayTarget == "C:\\test\\a.txt")
        // Cut inside the IDList, LinkInfo and StringData, the file is truncated; cut inside the
        // extra data, the parsed fields stay complete.
        for cut in [80, 0x100, 0x140, 0x150] {
            #expect(throws: ShellLinkParser.ParseError.truncated, "cut at \(cut)") { try ShellLinkParser.parse(data.prefix(cut)) }
        }
        let withoutExtraData = try ShellLinkParser.parse(data.prefix(0x180))
        #expect(withoutExtraData.relativePath == link.relativePath && withoutExtraData.localPath == link.localPath)
    }

    @Test func fileTimes() {
        #expect(ShellLinkParser.fileTime(0) == nil)
        #expect(ShellLinkParser.fileTime(116_444_736_000_000_000) == Date(timeIntervalSince1970: 0))
    }

    // MARK: Internet shortcuts (DEV-180)

    @Test func windowsURLFiles() throws {
        let text = "[{000214A0-0000-0000-C000-000000000046}]\r\nProp3=19,11\r\n[InternetShortcut]\r\nIDList=\r\nURL=https://example.com/a?b=c\r\nIconFile=C:\\icon.ico\r\nIconIndex=3\r\n"
        let shortcut = try ShellLinkParser.parseInternetShortcut(Data(text.utf8))
        #expect(shortcut.url.absoluteString == "https://example.com/a?b=c")
        #expect(shortcut.iconFile == "C:\\icon.ico")
        #expect(shortcut.iconIndex == 3)
        #expect(throws: ShellLinkParser.ParseError.missingURL) { try ShellLinkParser.parseInternetShortcut(Data("[Other]\nURL=https://x".utf8)) }
        #expect(throws: ShellLinkParser.ParseError.missingURL) { try ShellLinkParser.parseInternetShortcut(Data("[InternetShortcut]\nURL=not a url".utf8)) }
        let lower = try ShellLinkParser.parseInternetShortcut(Data("[internetshortcut]\nurl = smb://server/share".utf8))
        #expect(lower.url.absoluteString == "smb://server/share")
    }

    @Test func weblocAndInetloc() throws {
        let plist = try PropertyListSerialization.data(fromPropertyList: ["URL": "https://example.com"], format: .xml, options: 0)
        #expect(try ShellLinkParser.parseWebLocation(plist).url.absoluteString == "https://example.com")
        let binary = try PropertyListSerialization.data(fromPropertyList: ["URL": "afp://server/Public"], format: .binary, options: 0)
        #expect(try ShellLinkParser.parseWebLocation(binary).url.absoluteString == "afp://server/Public")
        #expect(throws: ShellLinkParser.ParseError.missingURL) { try ShellLinkParser.parseWebLocation(Data("x".utf8)) }
        let noURL = try PropertyListSerialization.data(fromPropertyList: ["Name": "x"], format: .xml, options: 0)
        #expect(throws: ShellLinkParser.ParseError.missingURL) { try ShellLinkParser.parseWebLocation(noURL) }
    }
}
