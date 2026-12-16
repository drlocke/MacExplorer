import ExplorerCore
import Foundation

/// A self-contained implementation of ExplorerCore's `ArchiveListing` for the archive search
/// (SRCH-017) when the app does not inject ExplorerFileSystem's `ArchiveReader`, and for tests.
///
/// ZIP archives are read directly (central directory: sizes, compressed sizes, methods,
/// encryption flags); every other format is listed with `/usr/bin/tar` (bsdtar/libarchive, D-53)
/// in machine-readable mtree form through the injected `ProcessRunning`, and entry data is
/// streamed with `tar -xOf`.
public struct FallbackArchiveLister: ArchiveListing {
    let runner: any ProcessRunning
    let tar: URL
    let timeout: Duration

    /// - Parameters:
    ///   - runner: runs `tar` (bsdtar) for formats other than zip.
    ///   - tar: the bsdtar executable.
    ///   - timeout: the longest time one listing may take.
    public init(runner: any ProcessRunning = ProcessRunner(), tar: URL = URL(fileURLWithPath: "/usr/bin/tar"), timeout: Duration = .seconds(60)) {
        self.runner = runner
        self.tar = tar
        self.timeout = timeout
    }

    /// Lists the entries of an archive (zip natively, other formats through bsdtar).
    public func contents(of archive: URL, password: ArchivePassword?) async throws -> ArchiveContents {
        let format = ArchiveFormat(fileName: archive.lastPathComponent) ?? .zip
        if format == .zip || ZipReader.isZip(archive) {
            return try await Task.detached(priority: .utility) {
                try Self.zipContents(archive)
            }.value
        }
        let request = ProcessRequest(
            executable: tar, arguments: ["-c", "--format=mtree", "--options=!all,type,size,time,link", "-f", "-", "@" + archive.path(percentEncoded: false)],
            environment: ["LC_ALL": "en_US.UTF-8"], timeout: timeout
        )
        let result = try await runner.run(request)
        let listing = Self.parseMtree(result.standardOutputText)
        guard result.succeeded else {
            let message = result.standardErrorText.lowercased()
            if message.contains("encrypt") || message.contains("passphrase") || message.contains("password") {
                return ArchiveContents(archiveURL: archive, format: format, entries: listing, hasEncryptedNames: listing.isEmpty)
            }
            if !listing.isEmpty { return ArchiveContents(archiveURL: archive, format: format, entries: listing) }
            throw ExplorerError(.archiveError(.corrupt), url: archive, underlyingDescription: result.standardErrorText)
        }
        return ArchiveContents(archiveURL: archive, format: format, entries: listing)
    }

    public func entryData(_ entryPath: String, in archive: URL, password: ArchivePassword?, maximumSize: Int64?) -> AsyncThrowingStream<Data, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: Data.self, throwing: (any Error).self)
        let runner = runner
        let tar = tar
        let timeout = timeout
        let task = Task.detached(priority: .utility) {
            do {
                if ZipReader.isZip(archive) {
                    let reader = try ZipReader(url: archive)
                    guard let entry = reader.entry(entryPath) else { throw ExplorerError(.notFound, url: archive, itemName: entryPath) }
                    continuation.yield(try reader.data(of: entry, maximumSize: maximumSize ?? Int64.max))
                    continuation.finish()
                    return
                }
                let request = ProcessRequest(
                    executable: tar, arguments: ["-xOf", archive.path(percentEncoded: false), entryPath], timeout: timeout
                )
                var total: Int64 = 0
                for try await output in runner.stream(request) {
                    switch output {
                    case .standardOutput(let data):
                        total += Int64(data.count)
                        if let maximumSize, total > maximumSize { throw ExplorerError(.archiveError(.tooLarge), url: archive, itemName: entryPath) }
                        continuation.yield(data)
                    case .standardError:
                        break
                    case .exited(let status, _):
                        if status != 0 { throw ExplorerError(.archiveError(.corrupt), url: archive, itemName: entryPath) }
                    }
                }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    // MARK: - ZIP

    static func zipContents(_ archive: URL) throws -> ArchiveContents {
        let reader = try ZipReader(url: archive, maximumEntries: 10_000_000)
        let entries = reader.entries.map { entry -> ArchiveEntry in
            let record = entry.record
            let method: String
            switch record.effectiveMethod {
            case .stored: method = "Stored"
            case .deflated: method = "Deflate"
            case .deflate64: method = "Deflate64"
            case .bzip2: method = "BZip2"
            case .lzma: method = "LZMA"
            case .zstandard: method = "Zstandard"
            case .xz: method = "XZ"
            default: method = record.isEncrypted && record.method == .aes ? "AES" : "Method \(record.method.rawValue)"
            }
            var path = entry.path
            if path.hasSuffix("/") { path.removeLast() }
            return ArchiveEntry(
                path: path, isDirectory: entry.isDirectory, isSymbolicLink: record.isSymbolicLink,
                size: entry.isDirectory ? nil : Int64(record.uncompressedSize), compressedSize: entry.isDirectory ? nil : Int64(record.compressedSize),
                dateModified: record.modificationDate(), posixPermissions: record.unixMode, isEncrypted: record.isEncrypted,
                compressionMethod: entry.isDirectory ? nil : method, crc32: record.crc32
            )
        }
        return ArchiveContents(archiveURL: archive, format: .zip, entries: entries.filter { !$0.path.isEmpty })
    }

    // MARK: - mtree

    /// Parses bsdtar's mtree output (`./path time=… type=… size=… link=…`, octal escapes).
    static func parseMtree(_ text: String) -> [ArchiveEntry] {
        var entries: [ArchiveEntry] = []
        for line in text.split(whereSeparator: \.isNewline) {
            guard !line.hasPrefix("#"), let first = line.split(separator: " ").first else { continue }
            var path = unescapeMtree(String(first))
            if path.hasPrefix("./") { path.removeFirst(2) }
            if path.hasPrefix("/") { path.removeFirst() }
            if path == "." || path.isEmpty { continue }
            var type = "file"
            var size: Int64?
            var date: Date?
            var link: String?
            for field in line.split(separator: " ").dropFirst() {
                let parts = field.split(separator: "=", maxSplits: 1)
                guard parts.count == 2 else { continue }
                switch parts[0] {
                case "type": type = String(parts[1])
                case "size": size = Int64(parts[1])
                case "time": date = Double(parts[1]).map { Date(timeIntervalSince1970: $0) }
                case "link": link = unescapeMtree(String(parts[1]))
                default: break
                }
            }
            let isDirectory = type == "dir"
            entries.append(ArchiveEntry(
                path: path, isDirectory: isDirectory, isSymbolicLink: type == "link", linkTarget: link,
                size: isDirectory ? nil : (size ?? 0), dateModified: date
            ))
        }
        return entries
    }

    /// Decodes mtree's `\ooo` octal escapes (bytes of UTF-8 names) and `\\`. The name keeps its
    /// stored normalization, so it can be used to extract the entry.
    static func unescapeMtree(_ text: String) -> String {
        let backslash = UInt8(ascii: "\\")
        let utf8 = Array(text.utf8)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(utf8.count)
        var index = 0
        while index < utf8.count {
            if utf8[index] == backslash {
                if index + 3 < utf8.count {
                    let digits = utf8[(index + 1)...(index + 3)]
                    if digits.allSatisfy({ (UInt8(ascii: "0")...UInt8(ascii: "7")).contains($0) }),
                       let value = UInt8(String(decoding: digits, as: UTF8.self), radix: 8) {
                        bytes.append(value)
                        index += 4
                        continue
                    }
                }
                if index + 1 < utf8.count, utf8[index + 1] == backslash {
                    bytes.append(backslash)
                    index += 2
                    continue
                }
            }
            bytes.append(utf8[index])
            index += 1
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}
