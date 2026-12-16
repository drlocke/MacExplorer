import Compression
import ExplorerCore
import ExplorerTestSupport
import Foundation

/// Archive fixtures generated on demand: system tools where they exist (ditto, zip, bsdtar,
/// gzip, bzip2) and byte-level builders for formats macOS cannot write (RAR5 stored, CAB
/// uncompressed, a header-encrypted 7z).
enum ArchiveFixtures {
    /// A small source tree: `a b.txt`, `sub/Übersicht.txt` (1 000 bytes), an empty folder and a link.
    static func sourceTree(in directory: TemporaryDirectory, name: String = "src") throws -> URL {
        try directory.createFile("\(name)/a b.txt", contents: "hello")
        try directory.createFile("\(name)/sub/Übersicht.txt", contents: String(repeating: "x", count: 1_000))
        try directory.createFolder("\(name)/emptydir")
        try directory.createSymlink("\(name)/link", to: "a b.txt")
        return directory.url(name)
    }

    /// `zip -0` (stored) or `zip` (deflate) of a folder's contents, optionally with a password.
    @discardableResult
    static func infoZip(of source: URL, to archive: URL, stored: Bool = false, password: String? = nil) throws -> URL {
        var arguments = ["-q", "-r", "-y"]
        if stored { arguments.append("-0") }
        if let password { arguments += ["-P", password] }
        arguments += [archive.path, "."]
        try Fixtures.run("/usr/bin/zip", arguments, in: source)
        return archive
    }

    /// A WinZip AES-256 ZIP written by bsdtar.
    @discardableResult
    static func aesZip(of source: URL, to archive: URL, password: String) throws -> URL {
        try Fixtures.run("/usr/bin/tar", ["--format", "zip", "--options", "zip:encryption=aes256", "--passphrase", password, "-cf", archive.path,
                                          "-C", source.path, "."])
        return archive
    }

    /// A single-stream compressed copy of a file (`.gz`, `.bz2` with the tools, `.xz` in process).
    @discardableResult
    static func singleStream(_ file: URL, to archive: URL) throws -> URL {
        switch archive.pathExtension {
        case "gz":
            try Fixtures.run("/bin/sh", ["-c", "/usr/bin/gzip -c \"$0\" > \"$1\"", file.path, archive.path])
        case "bz2":
            try Fixtures.run("/bin/sh", ["-c", "/usr/bin/bzip2 -c \"$0\" > \"$1\"", file.path, archive.path])
        default:
            var compressed = Data()
            let filter = try OutputFilter(.compress, using: .lzma) { data in if let data { compressed.append(data) } }
            try filter.write(try Data(contentsOf: file))
            try filter.finalize()
            try compressed.write(to: archive)
        }
        return archive
    }

    /// A RAR5 archive with stored files.
    static func rar5(_ files: [(name: String, data: Data)], modified: UInt32 = 1_700_000_000) -> Data {
        func vint(_ value: Int) -> [UInt8] {
            var value = value
            var bytes: [UInt8] = []
            repeat {
                var byte = UInt8(value & 0x7F)
                value >>= 7
                if value != 0 { byte |= 0x80 }
                bytes.append(byte)
            } while value != 0
            return bytes
        }
        func le32(_ value: UInt32) -> [UInt8] { withUnsafeBytes(of: value.littleEndian) { Array($0) } }
        func header(_ body: [UInt8], data: Data = Data()) -> Data {
            let size = vint(body.count)
            let crc = ZipFormat.CRC32.checksum(Data(size + body))
            return Data(le32(crc) + size + body) + data
        }
        var archive = Data([0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x01, 0x00])
        archive += header(vint(1) + vint(0) + vint(0))
        for file in files {
            let name = Array(file.name.utf8)
            var fields = vint(0x2 | 0x4) + vint(file.data.count) + vint(0o100644) + le32(modified) + le32(ZipFormat.CRC32.checksum(file.data))
            fields += vint(0) + vint(1) + vint(name.count) + name
            archive += header(vint(2) + vint(0x0002) + vint(file.data.count) + fields, data: file.data)
        }
        archive += header(vint(5) + vint(0) + vint(0))
        return archive
    }

    /// An uncompressed CAB archive.
    static func cab(_ files: [(name: String, data: Data)]) -> Data {
        func le32(_ value: Int) -> [UInt8] { withUnsafeBytes(of: UInt32(value).littleEndian) { Array($0) } }
        func le16(_ value: Int) -> [UInt8] { withUnsafeBytes(of: UInt16(value).littleEndian) { Array($0) } }
        let (dosTime, dosDate) = ZipFormat.dosDateTime(from: Date(timeIntervalSince1970: 1_700_000_000))
        var fileSection: [UInt8] = []
        var offset = 0
        for file in files {
            fileSection += le32(file.data.count) + le32(offset) + le16(0) + le16(Int(dosDate)) + le16(Int(dosTime)) + le16(0x20 | 0x80)
            fileSection += Array(file.name.utf8) + [0]
            offset += file.data.count
        }
        let payload = files.reduce(Data()) { $0 + $1.data }
        let coffFiles = 36 + 8
        let coffData = coffFiles + fileSection.count
        var dataSection: [UInt8] = []
        var blocks = 0
        var start = 0
        repeat {
            let chunk = payload[payload.startIndex + start..<payload.startIndex + min(payload.count, start + 32_768)]
            dataSection += le32(0) + le16(chunk.count) + le16(chunk.count) + Array(chunk)
            blocks += 1
            start += 32_768
        } while start < payload.count
        let total = coffData + dataSection.count
        var header: [UInt8] = Array("MSCF".utf8) + le32(0) + le32(total) + le32(0) + le32(coffFiles) + le32(0) + [3, 1]
        header += le16(1) + le16(files.count) + le16(0) + le16(0x1234) + le16(0)
        let folder = le32(coffData) + le16(blocks) + le16(0)
        return Data(header + folder + fileSection + dataSection)
    }

    /// A 7z whose header is AES-encrypted (bsdtar: "The archive header is encrypted").
    static func headerEncrypted7z() -> Data {
        func le32(_ value: UInt32) -> [UInt8] { withUnsafeBytes(of: value.littleEndian) { Array($0) } }
        func le64(_ value: UInt64) -> [UInt8] { withUnsafeBytes(of: value.littleEndian) { Array($0) } }
        let packed = [UInt8](repeating: 0, count: 16)
        var next: [UInt8] = [0x17, 0x06, 0x00, 0x01, 0x09, 16, 0x00, 0x07, 0x0B, 0x01, 0x00, 0x01, 0x24, 0x06, 0xF1, 0x07, 0x01]
        let properties: [UInt8] = [0xD3, 0x1F] + [UInt8](repeating: 0, count: 16)
        next += [UInt8(properties.count)] + properties + [0x0C, 16, 0x00, 0x00]
        let start = le64(UInt64(packed.count)) + le64(UInt64(next.count)) + le32(ZipFormat.CRC32.checksum(Data(next)))
        let signature: [UInt8] = [0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C, 0x00, 0x04] + le32(ZipFormat.CRC32.checksum(Data(start))) + start
        return Data(signature + packed + next)
    }
}
