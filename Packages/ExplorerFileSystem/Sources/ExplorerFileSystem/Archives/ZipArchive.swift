import Compression
import Darwin
import ExplorerCore
import Foundation

extension Data {
    /// A copy with storage of its own. The Compression framework's `OutputFilter` hands its
    /// callback data that points into the filter's reusable output buffer, so whatever keeps
    /// the data beyond the callback (an `AsyncThrowingStream` buffer, for one) must copy it, or
    /// it later reads the bytes of a following buffer fill.
    var detachedCopy: Data { withUnsafeBytes { Data($0) } }
}

/// Positional reads from an archive file (`pread`), closed when released.
final class ArchiveFileReader {
    let path: String
    let size: UInt64
    private let descriptor: Int32

    init(path: String) throws(ExplorerError) {
        self.path = path
        let descriptor = open(path, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else { throw POSIX.error(path: path) }
        var info = Darwin.stat()
        guard fstat(descriptor, &info) == 0 else {
            let code = errno
            close(descriptor)
            throw POSIX.error(path: path, code: code)
        }
        self.descriptor = descriptor
        size = UInt64(max(0, info.st_size))
    }

    deinit {
        close(descriptor)
    }

    /// Reads exactly `count` bytes at `offset` (fewer only at the end of the file).
    func read(at offset: UInt64, count: Int) throws(ExplorerError) -> Data {
        guard count > 0 else { return Data() }
        var data = Data(count: count)
        var filled = 0
        let result: Int = data.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress else { return 0 }
            while filled < count {
                let read = pread(descriptor, base + filled, count - filled, off_t(offset) + off_t(filled))
                if read < 0 {
                    if errno == EINTR { continue }
                    return -Int(errno)
                }
                if read == 0 { break }
                filled += read
            }
            return filled
        }
        if result < 0 { throw POSIX.error(path: path, code: Int32(-result)) }
        return data.prefix(filled)
    }
}

/// A ZIP archive's central directory, read once (DEV-078): EOCD (and the ZIP64 locator and
/// record) from the tail, then the central directory. Entry data is decoded on demand by
/// ``ZipEntryDecoder``.
struct ZipArchive: Sendable {
    let path: String
    let entries: [ZipFormat.CentralDirectoryEntry]
    /// The targets of unencrypted symbolic link entries (their data), by entry index; read with
    /// the directory so extraction can check them (zip-slip, DEV-090).
    var linkTargets: [Int: String] = [:]

    /// Reads the directory of the ZIP at `path` (blocking).
    static func open(path: String) throws(ExplorerError) -> ZipArchive {
        let reader = try ArchiveFileReader(path: path)
        return try open(reader: reader)
    }

    static func open(reader: ArchiveFileReader) throws(ExplorerError) -> ZipArchive {
        let url = URL(filePath: reader.path)
        let tailLength = UInt64(min(UInt64(ZipFormat.maximumTailLength), reader.size))
        let tailOffset = reader.size - tailLength
        let tail = try reader.read(at: tailOffset, count: Int(tailLength))
        do {
            var end = try ZipFormat.locateEndOfCentralDirectory(inTail: tail, tailOffset: tailOffset)
            if let zip64Offset = end.zip64RecordOffset {
                let record = try reader.read(at: zip64Offset, count: ZipFormat.zip64EndOfCentralDirectoryLength)
                try end.applyZip64EndOfCentralDirectory(record)
            }
            guard end.centralDirectoryOffset + end.centralDirectorySize <= reader.size, end.centralDirectorySize < 1 << 32 else {
                throw ZipFormat.FormatError.truncated
            }
            let directory = try reader.read(at: end.centralDirectoryOffset, count: Int(end.centralDirectorySize))
            let entries = try ZipFormat.parseCentralDirectory(directory, expectedCount: Int(min(end.totalEntries, 10_000_000)))
            var archive = ZipArchive(path: reader.path, entries: entries)
            archive.linkTargets = readLinkTargets(entries, reader: reader)
            return archive
        } catch let error as ExplorerError {
            throw error
        } catch {
            throw ExplorerError(.archiveError(.corrupt), url: url, domain: "de.macexplorer.Zip", code: 1,
                                underlyingDescription: String(describing: error))
        }
    }

    /// Reads the (small) data of symbolic link entries.
    static func readLinkTargets(_ entries: [ZipFormat.CentralDirectoryEntry], reader: ArchiveFileReader) -> [Int: String] {
        var targets: [Int: String] = [:]
        for (index, entry) in entries.enumerated() where entry.isSymbolicLink && !entry.isEncrypted && entry.uncompressedSize <= 4_096 {
            var data = Data()
            let decoder = ZipEntryDecoder(reader: reader, entry: entry, displayName: "")
            if (try? decoder.decode(password: nil, maximumSize: 4_096, cancelled: CancellationFlag()) { data.append($0) }) != nil {
                targets[index] = String(decoding: data, as: UTF8.self)
            }
        }
        return targets
    }

    /// Whether any entry needs a legacy code page (the "Filename encoding" pop-up, DEV-089).
    var usesLegacyNames: Bool { entries.contains { $0.needsLegacyNameDecoding } }

    /// The listing with names decoded in `encoding` for non-UTF-8 names.
    func contents(nameEncoding: ZipFormat.NameEncoding) -> ArchiveContents {
        let url = URL(filePath: path)
        let list = entries.enumerated().map { index, entry in
            var archiveEntry = Self.archiveEntry(entry, nameEncoding: nameEncoding)
            archiveEntry.linkTarget = linkTargets[index]
            return archiveEntry
        }
        return ArchiveContents(archiveURL: url, format: .zip, entries: list)
    }

    /// The entry whose (decoded) path is `entryPath`.
    func entry(_ entryPath: String, nameEncoding: ZipFormat.NameEncoding) -> ZipFormat.CentralDirectoryEntry? {
        let wanted = Self.normalizedEntryPath(entryPath)
        return entries.first { Self.normalizedEntryPath($0.name(legacyEncoding: nameEncoding)) == wanted }
    }

    static func normalizedEntryPath(_ path: String) -> String {
        path.split(separator: "/", omittingEmptySubsequences: true).filter { $0 != "." }.joined(separator: "/")
            .precomposedStringWithCanonicalMapping
    }

    static func archiveEntry(_ entry: ZipFormat.CentralDirectoryEntry, nameEncoding: ZipFormat.NameEncoding) -> ArchiveEntry {
        let name = normalizedEntryPath(entry.name(legacyEncoding: nameEncoding))
        return ArchiveEntry(
            path: name,
            isDirectory: entry.isDirectory,
            isSymbolicLink: entry.isSymbolicLink,
            size: entry.isDirectory ? nil : Int64(clamping: entry.uncompressedSize),
            compressedSize: entry.isDirectory ? nil : Int64(clamping: entry.compressedSize),
            dateModified: entry.modificationDate(),
            posixPermissions: entry.unixMode.map { $0 & 0o7777 },
            isEncrypted: entry.isEncrypted,
            compressionMethod: entry.isDirectory ? nil : methodName(entry),
            crc32: entry.isDirectory ? nil : entry.crc32
        )
    }

    /// The Method column value (Appendix C `compressionMethod`).
    static func methodName(_ entry: ZipFormat.CentralDirectoryEntry) -> String {
        if entry.method == .aes { return "AES" }
        switch entry.method {
        case .stored: return "Stored"
        case .deflated: return "Deflate"
        case .deflate64: return "Deflate64"
        case .bzip2: return "BZip2"
        case .lzma: return "LZMA"
        case .zstandard: return "Zstandard"
        case .xz: return "XZ"
        default: return "Method \(entry.method.rawValue)"
        }
    }
}

/// Decodes one ZIP entry's data: decryption (ZipCrypto, WinZip AES), inflation (stored,
/// deflate through the Compression framework's raw DEFLATE), CRC and authentication checks and
/// the size limits (DEV-085, DEV-090, DEV-092).
struct ZipEntryDecoder {
    /// The bytes read per step (cancellation is checked between steps, well within 250 ms).
    static let chunkSize = 256 * 1024

    /// The domain and codes that tell "password needed" apart from "wrong password".
    static let errorDomain = "de.macexplorer.Archive"
    static let passwordRequiredCode = 1
    static let wrongPasswordCode = 2

    let reader: ArchiveFileReader
    let entry: ZipFormat.CentralDirectoryEntry
    let displayName: String

    /// The offset of the entry's stored data (after the local header).
    func dataOffset() throws(ExplorerError) -> UInt64 {
        let header = try reader.read(at: entry.localHeaderOffset, count: ZipFormat.localFileHeaderLength)
        guard header.count == ZipFormat.localFileHeaderLength,
              header.withUnsafeBytes({ $0.loadUnaligned(as: UInt32.self) }) == ZipFormat.localFileHeaderSignature else {
            throw corrupt("local header")
        }
        let nameLength = UInt64(header[header.startIndex + 26]) | UInt64(header[header.startIndex + 27]) << 8
        let extraLength = UInt64(header[header.startIndex + 28]) | UInt64(header[header.startIndex + 29]) << 8
        return entry.localHeaderOffset + UInt64(ZipFormat.localFileHeaderLength) + nameLength + extraLength
    }

    /// Streams the stored bytes unchanged (raw entries for rewriting).
    func streamRaw(cancelled: CancellationFlag, sink: (Data) throws -> Void) throws(ExplorerError) {
        var offset = try dataOffset()
        var remaining = entry.compressedSize
        while remaining > 0 {
            if cancelled.isCancelled { throw ExplorerError(.cancelled, url: URL(filePath: reader.path)) }
            let count = Int(min(UInt64(Self.chunkSize), remaining))
            let chunk = try reader.read(at: offset, count: count)
            guard chunk.count == count else { throw corrupt("truncated data") }
            do { try sink(chunk) } catch { throw ExplorerError(error, url: URL(filePath: reader.path)) }
            offset += UInt64(count)
            remaining -= UInt64(count)
        }
    }

    /// Streams the uncompressed bytes.
    func decode(password: ArchivePassword?, maximumSize: Int64?, cancelled: CancellationFlag, sink: @escaping (Data) throws -> Void) throws(ExplorerError) {
        let url = URL(filePath: reader.path)
        if entry.flags.contains(.strongEncryption) {
            throw ExplorerError(.archiveError(.encryptionUnsupported), url: url, itemName: displayName)
        }
        let method = entry.effectiveMethod
        guard method == .stored || method == .deflated else {
            throw ExplorerError(.archiveError(.unsupportedFormat), url: url, itemName: displayName, domain: Self.errorDomain,
                                code: Int(method.rawValue))
        }
        var offset = try dataOffset()
        var remaining = entry.compressedSize
        func readChunk(_ count: Int) throws(ExplorerError) -> Data {
            let data = try reader.read(at: offset, count: count)
            guard data.count == count else { throw corrupt("truncated data") }
            offset += UInt64(count)
            remaining -= UInt64(count)
            return data
        }

        var zipCrypto: ZipCrypto?
        var aes: WinZipAESDecryptor?
        var trailerLength: UInt64 = 0
        var checksCRC = true
        if entry.isEncrypted {
            guard let password else {
                throw ExplorerError(.archiveError(.wrongPassword), url: url, itemName: displayName, domain: Self.errorDomain,
                                    code: Self.passwordRequiredCode)
            }
            if entry.method == .aes {
                guard let parameters = entry.aes, let keyBits = parameters.keyBits, let saltLength = parameters.saltLength else {
                    throw ExplorerError(.archiveError(.encryptionUnsupported), url: url, itemName: displayName)
                }
                let overhead = UInt64(saltLength + WinZipAESDecryptor.verifierLength + WinZipAESDecryptor.authenticationCodeLength)
                guard remaining >= overhead else { throw corrupt("AES header") }
                let salt = try readChunk(saltLength)
                let verifier = try readChunk(WinZipAESDecryptor.verifierLength)
                let decryptor = Self.passwordEncodings(password.value).lazy.compactMap { candidate in
                    WinZipAESDecryptor(password: candidate, salt: salt, verifier: verifier, keyBits: keyBits)
                }.first
                guard let decryptor else { throw wrongPassword() }
                aes = decryptor
                trailerLength = UInt64(WinZipAESDecryptor.authenticationCodeLength)
                checksCRC = parameters.vendorVersion != 2
            } else {
                guard remaining >= UInt64(ZipCrypto.headerLength) else { throw corrupt("encryption header") }
                let header = try readChunk(ZipCrypto.headerLength)
                let checkByte = entry.flags.contains(.dataDescriptor)
                    ? UInt8(truncatingIfNeeded: entry.dosTime >> 8) : UInt8(truncatingIfNeeded: entry.crc32 >> 24)
                var matched: ZipCrypto?
                for candidate in Self.passwordEncodings(password.value) {
                    var cipher = ZipCrypto(password: candidate)
                    if cipher.verifyHeader(header, checkByte: checkByte) {
                        matched = cipher
                        break
                    }
                }
                guard let matched else { throw wrongPassword() }
                zipCrypto = matched
            }
        }

        var crc: UInt32 = 0
        var produced: Int64 = 0
        // The first error raised while producing output (cancellation, limits, the sink). It is
        // thrown from the inflater's output callback too, so a highly compressed chunk (256 KB
        // of deflated zeros inflate to 256 MB) stops within one output buffer, well within
        // 250 ms of cancellation (DEV-092).
        var stopError: ExplorerError?
        let emit: (Data) throws -> Void = { data in
            guard stopError == nil, !data.isEmpty else { return }
            if cancelled.isCancelled {
                stopError = ExplorerError(.cancelled, url: url)
            } else if let maximumSize, produced + Int64(data.count) > maximumSize {
                stopError = ExplorerError(.archiveError(.tooLarge), url: url, itemName: displayName)
            } else if UInt64(produced) + UInt64(data.count) > entry.uncompressedSize {
                // Zip-bomb guard (DEV-090): never produce more than the declared size.
                stopError = corrupt("entry larger than declared")
            } else {
                crc = ZipCRC.update(crc, data: data)
                produced += Int64(data.count)
                do { try sink(data) } catch { stopError = ExplorerError(error, url: url) }
            }
            if let stopError { throw stopError }
        }

        let filter: OutputFilter?
        do {
            filter = method == .deflated ? try OutputFilter(.decompress, using: .zlib, bufferCapacity: 64 * 1024) { data in
                if let data { try emit(data.detachedCopy) }
            } : nil
        } catch {
            throw corrupt("inflater")
        }
        while remaining > trailerLength {
            if cancelled.isCancelled { throw ExplorerError(.cancelled, url: url) }
            let count = Int(min(UInt64(Self.chunkSize), remaining - trailerLength))
            var chunk = try readChunk(count)
            if let aes { chunk = aes.decrypt(chunk) }
            if var cipher = zipCrypto {
                chunk = cipher.decrypt(chunk)
                zipCrypto = cipher
            }
            do {
                if let filter { try filter.write(chunk) } else { try emit(chunk) }
            } catch {
                if let stopError { throw stopError }
                throw entry.isEncrypted ? wrongPassword() : corrupt("deflate data")
            }
        }
        if let filter {
            do {
                try filter.finalize()
            } catch {
                if let stopError { throw stopError }
                throw entry.isEncrypted ? wrongPassword() : corrupt("deflate end")
            }
        }
        if let stopError { throw stopError }
        if let aes {
            let code = try readChunk(Int(trailerLength))
            guard aes.verify(authenticationCode: code) else { throw corrupt("authentication code") }
        }
        if checksCRC, crc != entry.crc32 {
            throw zipCrypto != nil ? wrongPassword() : corrupt("CRC mismatch")
        }
    }

    /// The byte forms a password may have been written with: UTF-8 as typed, precomposed (NFC)
    /// and decomposed (NFD; command-line tools started through Foundation receive their
    /// arguments decomposed), then the legacy code pages Windows tools use (CP437, CP1252).
    /// ASCII passwords have one form only.
    static func passwordEncodings(_ password: String) -> [[UInt8]] {
        var result: [[UInt8]] = []
        func add(_ bytes: [UInt8]) {
            if !result.contains(bytes) { result.append(bytes) }
        }
        add(Array(password.utf8))
        guard password.unicodeScalars.contains(where: { !$0.isASCII }) else { return result }
        add(Array(password.precomposedStringWithCanonicalMapping.utf8))
        add(Array(password.decomposedStringWithCanonicalMapping.utf8))
        for encoding in [ZipFormat.NameEncoding.cp437, .cp1252] {
            if let data = password.precomposedStringWithCanonicalMapping.data(using: encoding.stringEncoding) { add(Array(data)) }
        }
        return result
    }

    private func corrupt(_ detail: String) -> ExplorerError {
        ExplorerError(.archiveError(.corrupt), url: URL(filePath: reader.path), itemName: displayName, domain: Self.errorDomain, code: 3,
                      underlyingDescription: detail)
    }

    private func wrongPassword() -> ExplorerError {
        ExplorerError(.archiveError(.wrongPassword), url: URL(filePath: reader.path), itemName: displayName, domain: Self.errorDomain,
                      code: Self.wrongPasswordCode)
    }
}

public extension ExplorerError {
    /// The archive entry is encrypted and no password was given ("Password needed", DEV-085).
    var isArchivePasswordRequired: Bool {
        kind == .archiveError(.wrongPassword) && domain == ZipEntryDecoder.errorDomain && code == ZipEntryDecoder.passwordRequiredCode
    }

    /// A password was given but is wrong ("The password is incorrect.").
    var isArchivePasswordWrong: Bool {
        kind == .archiveError(.wrongPassword) && !isArchivePasswordRequired
    }
}
