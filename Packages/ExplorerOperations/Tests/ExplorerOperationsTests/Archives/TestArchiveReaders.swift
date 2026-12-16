import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
@testable import ExplorerOperations

/// An `ArchiveReading` for tests of the extract and update jobs: ZIP listing and entry data from
/// the central directory (ExplorerCore's `ZipFormat`), encrypted ZIP entries and other formats
/// through bsdtar. It stands in for ExplorerFileSystem's `ArchiveReader`, which
/// ExplorerOperations may not import.
final class ZipTestArchiveReader: ArchiveReading, Sendable {
    /// Chunk size of entry streams (small, so the jobs stream several chunks).
    let chunkSize: Int
    private let listings = Mutex(0)

    init(chunkSize: Int = 16 * 1_024) {
        self.chunkSize = chunkSize
    }

    var listingCount: Int { listings.withLock { $0 } }

    static func isZip(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let magic = (try? handle.read(upToCount: 4)) ?? Data()
        return magic == Data([0x50, 0x4B, 0x03, 0x04]) || magic == Data([0x50, 0x4B, 0x05, 0x06])
    }

    func contents(of archive: URL, password: ArchivePassword?) async throws -> ArchiveContents {
        listings.withLock { $0 += 1 }
        if Self.isZip(archive) {
            let file = try ZipArchiveFile(url: archive)
            let entries = file.entries.map { entry in
                ArchiveEntry(
                    path: entry.name().split(separator: "/").joined(separator: "/"), isDirectory: entry.isDirectory,
                    isSymbolicLink: entry.isSymbolicLink, size: Int64(entry.uncompressedSize), compressedSize: Int64(entry.compressedSize),
                    dateModified: entry.modificationDate(), posixPermissions: entry.unixMode.map { $0 & 0o7777 },
                    isEncrypted: entry.isEncrypted, compressionMethod: String(entry.effectiveMethod.rawValue), crc32: entry.crc32
                )
            }
            return ArchiveContents(archiveURL: archive, format: .zip, entries: entries)
        }
        // Other formats: list by extracting into a temporary folder.
        let directory = try TemporaryDirectory(prefix: "MacExplorerReaderTests")
        let result = try runTool("/usr/bin/tar", ["-xf", archive.path, "-C", directory.url.path])
        guard result.status == 0 else { throw ExplorerError(.archiveError(.corrupt), url: archive, underlyingDescription: result.error) }
        var entries: [ArchiveEntry] = []
        let base = directory.url.path + "/"
        if let enumerator = FileManager.default.enumerator(atPath: directory.url.path) {
            for relative in (enumerator.allObjects as? [String]) ?? [] {
                let path = base + relative
                let attributes = try FileManager.default.attributesOfItem(atPath: path)
                let type = attributes[.type] as? FileAttributeType
                entries.append(ArchiveEntry(path: relative, isDirectory: type == .typeDirectory, isSymbolicLink: type == .typeSymbolicLink,
                                            size: (attributes[.size] as? NSNumber)?.int64Value, dateModified: attributes[.modificationDate] as? Date))
            }
        }
        return ArchiveContents(archiveURL: archive, format: ArchiveFormat(fileName: archive.lastPathComponent) ?? .tar, entries: entries)
    }

    func entryData(_ entryPath: String, in archive: URL, password: ArchivePassword?, maximumSize: Int64?) -> AsyncThrowingStream<Data, any Error> {
        let chunkSize = chunkSize
        return AsyncThrowingStream { continuation in
            do {
                let data = try Self.data(of: entryPath, in: archive, password: password)
                var offset = 0
                repeat {
                    let end = min(offset + chunkSize, data.count)
                    continuation.yield(data[offset..<end])
                    offset = end
                } while offset < data.count
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
    }

    static func data(of entryPath: String, in archive: URL, password: ArchivePassword?) throws -> Data {
        if isZip(archive) {
            let file = try ZipArchiveFile(url: archive)
            guard let entry = file.entries.first(where: { $0.name().split(separator: "/").joined(separator: "/") == entryPath }) else {
                throw ExplorerError(.notFound, url: archive, itemName: entryPath)
            }
            if entry.isEncrypted {
                guard let password else { throw ExplorerError(.archiveError(.wrongPassword), url: archive, itemName: entryPath) }
                let (status, data) = try toolData(["--passphrase", password.value, "-xOf", archive.path, entry.name()])
                guard status == 0 else { throw ExplorerError(.archiveError(.wrongPassword), url: archive, itemName: entryPath) }
                return data
            }
            return try file.data(of: entry)
        }
        return try toolData(["-xOf", archive.path, entryPath]).1
    }

    /// Runs bsdtar and returns its exit status and binary standard output.
    static func toolData(_ arguments: [String]) throws -> (Int32, Data) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, data)
    }

    func rawEntry(_ entryPath: String, in archive: URL) async throws -> (ArchiveRawEntry, AsyncThrowingStream<Data, any Error>) {
        throw ExplorerError(.unsupported)
    }

    func extract(_ archive: URL, to destination: URL, options: ArchiveExtractionOptions,
                 progress: @escaping @Sendable (ArchiveProgress) -> Void) async throws -> ArchiveExtractionResult {
        var arguments = ["-xf", archive.path, "-C", destination.path]
        if let entries = options.entries { arguments += entries }
        let result = try runTool("/usr/bin/tar", arguments)
        guard result.status == 0 else { throw ExplorerError(.archiveError(.corrupt), url: archive, underlyingDescription: result.error) }
        if let quarantine = options.quarantineValue, let enumerator = FileManager.default.enumerator(atPath: destination.path) {
            for relative in (enumerator.allObjects as? [String]) ?? [] {
                try? WriterXattr.set("com.apple.quarantine", quarantine, on: destination.appending(path: relative))
            }
        }
        progress(ArchiveProgress(completedBytes: 0, completedEntries: 1))
        let top = try FileManager.default.contentsOfDirectory(atPath: destination.path).map { destination.appending(component: $0) }
        return ArchiveExtractionResult(extractedItems: top)
    }
}

/// An in-memory `ArchiveReading` with scripted entries and failures (unsafe paths, zip bombs,
/// wrong passwords, damaged entries, unsupported methods).
final class ScriptedArchiveReader: ArchiveReading, Sendable {
    struct Item: Sendable {
        var entry: ArchiveEntry
        var data: Data
        /// The password the entry needs.
        var password: String?
        /// A failure while reading the entry's data.
        var failure: ExplorerError?
    }

    let items: [Item]
    let format: ArchiveFormat
    let listingFailure: ExplorerError?
    let hasEncryptedNames: Bool
    private let reads = Mutex<[String]>([])

    init(_ items: [Item], format: ArchiveFormat = .zip, listingFailure: ExplorerError? = nil, hasEncryptedNames: Bool = false) {
        self.items = items
        self.format = format
        self.listingFailure = listingFailure
        self.hasEncryptedNames = hasEncryptedNames
    }

    var readPaths: [String] { reads.withLock { $0 } }

    func contents(of archive: URL, password: ArchivePassword?) async throws -> ArchiveContents {
        if let listingFailure { throw listingFailure }
        return ArchiveContents(archiveURL: archive, format: format, entries: items.map(\.entry), hasEncryptedNames: hasEncryptedNames)
    }

    func entryData(_ entryPath: String, in archive: URL, password: ArchivePassword?, maximumSize: Int64?) -> AsyncThrowingStream<Data, any Error> {
        reads.withLock { $0.append(entryPath) }
        let item = items.first { $0.entry.path == entryPath }
        return AsyncThrowingStream { continuation in
            guard let item else {
                continuation.finish(throwing: ExplorerError(.notFound, itemName: entryPath))
                return
            }
            if let required = item.password, password?.value != required {
                continuation.finish(throwing: ExplorerError(.archiveError(.wrongPassword), url: archive, itemName: entryPath))
                return
            }
            if let failure = item.failure {
                continuation.yield(item.data.prefix(1))
                continuation.finish(throwing: failure)
                return
            }
            continuation.yield(item.data)
            continuation.finish()
        }
    }

    func rawEntry(_ entryPath: String, in archive: URL) async throws -> (ArchiveRawEntry, AsyncThrowingStream<Data, any Error>) {
        throw ExplorerError(.unsupported)
    }

    func extract(_ archive: URL, to destination: URL, options: ArchiveExtractionOptions,
                 progress: @escaping @Sendable (ArchiveProgress) -> Void) async throws -> ArchiveExtractionResult {
        if let listingFailure { throw listingFailure }
        var skipped: [ArchiveExtractionResult.SkippedEntry] = []
        for item in items where options.entries == nil || options.entries!.contains(item.entry.path) {
            guard case .success(let sanitized) = ArchivePathSanitizer.sanitize(item.entry.path) else {
                skipped.append(.init(path: item.entry.path, reason: ExplorerError(.archiveError(.unsafePath))))
                continue
            }
            let url = sanitized.url(in: destination)
            try FileManager.default.createDirectory(at: item.entry.isDirectory ? url : url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !item.entry.isDirectory { try item.data.write(to: url) }
        }
        progress(ArchiveProgress(completedBytes: 0, completedEntries: items.count))
        return ArchiveExtractionResult(extractedItems: [], skippedEntries: skipped)
    }
}

extension ScriptedArchiveReader.Item {
    /// A file item.
    static func file(_ path: String, _ text: String, declaredSize: Int64? = nil, compressedSize: Int64? = nil,
                     password: String? = nil, failure: ExplorerError? = nil) -> ScriptedArchiveReader.Item {
        let data = Data(text.utf8)
        return ScriptedArchiveReader.Item(entry: ArchiveEntry(path: path, size: declaredSize ?? Int64(data.count), compressedSize: compressedSize ?? Int64(data.count),
                                        dateModified: Date(timeIntervalSince1970: 1_500_000_000), posixPermissions: 0o644, isEncrypted: password != nil),
                    data: data, password: password, failure: failure)
    }

    static func folder(_ path: String) -> ScriptedArchiveReader.Item {
        ScriptedArchiveReader.Item(entry: ArchiveEntry(path: path, isDirectory: true, size: 0, compressedSize: 0, posixPermissions: 0o755), data: Data())
    }

    static func link(_ path: String, to target: String) -> ScriptedArchiveReader.Item {
        ScriptedArchiveReader.Item(entry: ArchiveEntry(path: path, isSymbolicLink: true, linkTarget: target, size: Int64(target.utf8.count),
                                 compressedSize: Int64(target.utf8.count)), data: Data(target.utf8))
    }

}
