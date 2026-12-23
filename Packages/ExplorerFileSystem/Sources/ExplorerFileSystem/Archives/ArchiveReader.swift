import Compression
import Darwin
import ExplorerCore
import Foundation
import Synchronization

/// Reads archives (DEV-078, DEV-079, DEV-080, DEV-085, DEV-089, DEV-092); the production
/// implementation of Core's ``ArchiveReading`` and ``ArchiveListing``.
///
/// - **ZIP** is read natively: the central directory once, entries decoded on demand (stored and
///   deflate through the Compression framework, ZipCrypto and WinZip AES through CommonCrypto),
///   names decoded per DEV-089 with a per-archive code page choice.
/// - **7z, tar (+ gz/bz2/xz), rar, iso, cab** go through bsdtar via the injected
///   ``ProcessRunning``: an `mtree` listing, `-xOf` entry streams and `-x` extraction with
///   literal patterns. bsdtar never gets a password (`--passphrase` is never used) and is never
///   driven interactively: a "passphrase" prompt on standard error stops it with
///   ``ExplorerError/ArchiveFailure/encryptionUnsupported``.
/// - **Single-stream `.gz`, `.bz2`, `.xz`** are one entry named after the file (gzip and bzip2
///   through their tools, xz in process).
/// - **`.tar.zst`** needs a `zstd` executable (Homebrew paths); without it browsing fails with
///   ``ArchiveMessages/zstandardToolMissing``.
///
/// Every extraction passes each entry through Core's `ArchivePathSanitizer.ExtractionGuard`
/// (zip-slip protection), reports progress at most 10 times per second and stops within 250 ms
/// of cancellation. Listings are cached per archive identity (path, modification date, size).
public final class ArchiveReader: ArchiveReading, Sendable {
    let processRunner: any ProcessRunning
    public let tools: ArchiveTools
    let scheduler: IOScheduler
    /// The session folder for opened entries.
    public let temporaryStore: ArchiveTemporaryStore
    let defaultNameEncoding: @Sendable () -> ZipFormat.NameEncoding

    private struct CachedListing: Sendable {
        var contents: ArchiveContents
        /// The path of each entry as stored in the archive (decoded, not normalized), in the
        /// order of `contents.entries`; zip-slip checks and bsdtar patterns use it.
        var rawPaths: [String]
        var usesLegacyNames: Bool

        /// The stored path of the entry whose normalized path is `path`.
        func rawPath(of path: String) -> String {
            guard let index = contents.entries.firstIndex(where: { $0.path == path }), index < rawPaths.count else { return path }
            return rawPaths[index]
        }
    }

    private let cache = Mutex<[String: CachedListing]>([:])
    private let cacheOrder = Mutex<[String]>([])
    private let nameEncodings = Mutex<[String: ZipFormat.NameEncoding]>([:])
    private static let cacheLimit = 16

    public init(
        processRunner: any ProcessRunning = ProcessRunner(), tools: ArchiveTools = ArchiveTools(), scheduler: IOScheduler = .shared,
        temporaryStore: ArchiveTemporaryStore = .shared,
        defaultNameEncoding: @escaping @Sendable () -> ZipFormat.NameEncoding = { ZipFormat.NameEncoding.defaultLegacy }
    ) {
        self.processRunner = processRunner
        self.tools = tools
        self.scheduler = scheduler
        self.temporaryStore = temporaryStore
        self.defaultNameEncoding = defaultNameEncoding
    }

    // MARK: - Capabilities

    /// The format of an archive file from its name.
    public static func format(of url: URL) -> ArchiveFormat? { ArchiveFormat(fileName: url.lastPathComponent) }

    /// Whether items can be added to archives of `format` (ZIP only, DEV-079, DEV-082).
    public static func acceptsNewItems(_ format: ArchiveFormat) -> Bool { format == .zip }

    /// Whether the archive can be browsed on this Mac; `.tar.zst` needs `zstd` (DEV-079).
    public func canBrowse(_ format: ArchiveFormat) -> Bool {
        format != .tarZstandard || tools.zstd != nil
    }

    // MARK: - Name encodings (DEV-089)

    /// Chooses the code page for non-UTF-8 names of one archive for the rest of the session.
    public func setNameEncoding(_ encoding: ZipFormat.NameEncoding?, for archive: URL) {
        let path = Location.normalizedPath(POSIX.path(archive))
        nameEncodings.withLock { $0[path] = encoding }
    }

    /// The code page used for an archive's non-UTF-8 names.
    public func nameEncoding(for archive: URL) -> ZipFormat.NameEncoding {
        let path = Location.normalizedPath(POSIX.path(archive))
        return nameEncodings.withLock { $0[path] } ?? defaultNameEncoding()
    }

    /// Whether the archive has names without the UTF-8 flag (the "Filename encoding" pop-up
    /// appears only then, DEV-089).
    public func usesLegacyNames(_ archive: URL) async throws -> Bool {
        try await listing(of: archive).usesLegacyNames
    }

    // MARK: - ArchiveListing

    public func contents(of archive: URL, password: ArchivePassword?) async throws -> ArchiveContents {
        try await listing(of: archive).contents
    }

    public func entryData(_ entryPath: String, in archive: URL, password: ArchivePassword?, maximumSize: Int64?) -> AsyncThrowingStream<Data, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: Data.self, throwing: (any Error).self)
        let task = Task.detached(priority: .userInitiated) { [self] in
            do {
                try await streamEntry(entryPath, in: archive, password: password, maximumSize: maximumSize) { data in
                    continuation.yield(data)
                }
                continuation.finish()
            } catch {
                continuation.finish(throwing: ExplorerError(error, url: archive))
            }
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    // MARK: - ArchiveReading

    public func rawEntry(_ entryPath: String, in archive: URL) async throws -> (ArchiveRawEntry, AsyncThrowingStream<Data, any Error>) {
        guard Self.format(of: archive) == .zip else { throw ExplorerError(.archiveError(.unsupportedFormat), url: archive) }
        let path = Location.normalizedPath(POSIX.path(archive))
        let encoding = nameEncoding(for: archive)
        let (zip, entry) = try await scheduler.run(.archives, for: archive) { () throws -> (ZipArchive, ZipFormat.CentralDirectoryEntry) in
            let zip = try ZipArchive.open(path: path)
            guard let entry = zip.entry(entryPath, nameEncoding: encoding) else {
                throw ExplorerError(.notFound, url: archive, itemName: entryPath)
            }
            return (zip, entry)
        }
        let raw = ArchiveRawEntry(entry: ZipArchive.archiveEntry(entry, nameEncoding: encoding), methodCode: entry.method.rawValue,
                                  crc32: entry.crc32, compressedSize: Int64(clamping: entry.compressedSize),
                                  uncompressedSize: Int64(clamping: entry.uncompressedSize), flags: entry.flags.rawValue)
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: Data.self, throwing: (any Error).self)
        let cancelled = CancellationFlag()
        continuation.onTermination = { _ in cancelled.cancel() }
        scheduler.perform(.archives, for: archive) {
            do {
                let reader = try ArchiveFileReader(path: zip.path)
                let decoder = ZipEntryDecoder(reader: reader, entry: entry, displayName: entryPath)
                try decoder.streamRaw(cancelled: cancelled) { continuation.yield($0) }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        return (raw, stream)
    }

    public func extract(_ archive: URL, to destination: URL, options: ArchiveExtractionOptions,
                        progress: @escaping @Sendable (ArchiveProgress) -> Void) async throws -> ArchiveExtractionResult {
        guard let format = Self.format(of: archive) else { throw ExplorerError(.archiveError(.unsupportedFormat), url: archive) }
        let listing = try await listing(of: archive)
        let plan = ExtractionPlan(listing: listing.contents, rawPaths: listing.rawPaths, requested: options.entries,
                                  mergesAppleDouble: format == .zip)
        let result: ArchiveExtractionResult
        switch format {
        case .zip:
            result = try await extractZip(archive, plan: plan, to: destination, options: options, progress: progress)
        case .gzip, .bzip2, .xz:
            result = try await extractSingleStream(archive, format: format, plan: plan, to: destination, options: options, progress: progress)
        default:
            result = try await extractWithBsdtar(archive, format: format, plan: plan, to: destination, options: options, progress: progress)
        }
        if let quarantine = options.quarantineValue {
            let items = result.extractedItems
            try await scheduler.run(.archives, for: destination) { Self.applyQuarantine(quarantine, to: items) }
        }
        return result
    }

    // MARK: - Opening entries (DEV-080)

    /// Whether opening `entry` first asks "This app might need other files in the archive.
    /// Extract all files first?" (apps and executables).
    public static func asksToExtractAllBeforeOpening(_ entry: ArchiveEntry) -> Bool {
        let components = entry.path.split(separator: "/")
        if components.contains(where: { ($0 as Substring).lowercased().hasSuffix(".app") }) { return true }
        guard !entry.isDirectory else { return false }
        let fileExtension = (entry.name as NSString).pathExtension.lowercased()
        if ["command", "tool", "sh", "exe", "pkg", "mpkg"].contains(fileExtension) { return true }
        return fileExtension.isEmpty && (entry.posixPermissions ?? 0) & 0o111 != 0
    }

    /// Extracts an entry for opening with its default app (DEV-080): into the session
    /// temporary folder, read-only (`chmod a-w`), with the archive's quarantine. For `.app`
    /// bundles the whole bundle and for HTML files the whole enclosing folder is extracted
    /// first. Returns the copy's URL.
    public func openableCopy(of entryPath: String, in archive: URL, password: ArchivePassword?) async throws -> URL {
        let listing = try await listing(of: archive)
        let wanted = ZipArchive.normalizedEntryPath(entryPath)
        guard let entry = listing.contents.entries.first(where: { $0.path == wanted })
            ?? (ArchiveTree(contents: listing.contents).isFolder(wanted) ? ArchiveEntry(path: wanted, isDirectory: true) : nil) else {
            throw ExplorerError(.notFound, url: archive, itemName: FileNameCodec.display((entryPath as NSString).lastPathComponent))
        }
        let components = wanted.split(separator: "/").map(String.init)
        var extractRoot = wanted
        if let appIndex = components.firstIndex(where: { $0.lowercased().hasSuffix(".app") }) {
            extractRoot = components[...appIndex].joined(separator: "/")
        } else if ["html", "htm", "xhtml"].contains((entry.name as NSString).pathExtension.lowercased()) {
            extractRoot = components.dropLast().joined(separator: "/")
        }
        let store = temporaryStore
        let directory = try await scheduler.run(.archives, for: archive) { try store.directory(for: archive) }
        let quarantine = await quarantineValue(of: archive)
        let entries = extractRoot.isEmpty ? nil : [extractRoot]
        let copy = components.reduce(directory) { $0.appending(component: $1) } // posix-name: archive entry components
        let rootCopy = extractRoot.isEmpty ? directory : extractRoot.split(separator: "/").reduce(directory) {
            $0.appending(component: String($1)) // posix-name: archive entry components
        }
        // A copy opened before is read-only; it is replaced by a fresh one.
        try await scheduler.run(.archives, for: directory) {
            let rootPath = POSIX.path(rootCopy)
            if POSIX.exists(rootPath) { ArchiveTemporaryStore.makeWritable(rootPath) }
        }
        _ = try await extract(archive, to: directory,
                              options: ArchiveExtractionOptions(entries: entries, password: password, quarantineValue: quarantine,
                                                                replacesExistingItems: true)) { _ in }
        try await scheduler.run(.archives, for: directory) { Self.makeReadOnly(POSIX.path(rootCopy)) }
        return copy
    }

    /// The archive's `com.apple.quarantine` value, if any (copied onto extracted items, DEV-090).
    public func quarantineValue(of archive: URL) async -> Data? {
        try? await scheduler.run(.archives, for: archive) {
            try ExtendedAttributes.value(QuarantineInfo.attributeName, atPath: POSIX.path(archive))
        }
    }

    // MARK: - Listing

    private func listing(of archive: URL) async throws -> CachedListing {
        let path = Location.normalizedPath(POSIX.path(archive))
        guard let format = Self.format(of: archive) else { throw ExplorerError(.archiveError(.unsupportedFormat), url: archive) }
        let encoding = nameEncoding(for: archive)
        let (key, isCloudOnly) = try await scheduler.run(.archives, for: archive) { () throws -> (String, Bool) in
            guard POSIX.exists(path) else { throw ExplorerError.posix(ENOENT, url: archive) }
            let flags = try POSIX.stat(path).st_flags
            return (ArchiveIdentity.key(for: archive) + "|" + encoding.rawValue, FileSystemService.refusesContentRead(bsdFlags: flags, policy: .doNotMaterialize))
        }
        if let cached = cache.withLock({ $0[key] }) { return cached }
        // bsdtar and zstd are child processes, which do not inherit the thread's dataless policy:
        // they would download the archive (DEV-067). Who opens or extracts one downloads it first.
        if isCloudOnly {
            throw ExplorerError(.notDownloaded, url: archive, itemName: FileNameCodec.display(archive.lastPathComponent))
        }
        let listing: CachedListing
        switch format {
        case .zip:
            listing = try await scheduler.run(.archives, for: archive) { () throws -> CachedListing in
                let zip = try ZipArchive.open(path: path)
                return CachedListing(contents: zip.contents(nameEncoding: encoding), rawPaths: zip.entries.map { $0.name(legacyEncoding: encoding) },
                                     usesLegacyNames: zip.usesLegacyNames)
            }
        case .gzip, .bzip2, .xz:
            listing = try await scheduler.run(.archives, for: archive) { () throws -> CachedListing in
                let contents = try Self.singleStreamContents(archive, format: format)
                return CachedListing(contents: contents, rawPaths: contents.entries.map(\.path), usesLegacyNames: false)
            }
        default:
            listing = try await bsdtarListing(archive, format: format)
        }
        store(listing, key: key)
        return listing
    }

    private func store(_ listing: CachedListing, key: String) {
        cache.withLock { $0[key] = listing }
        let evicted = cacheOrder.withLock { order -> [String] in
            order.removeAll { $0 == key }
            order.append(key)
            guard order.count > Self.cacheLimit else { return [] }
            let removed = Array(order.prefix(order.count - Self.cacheLimit))
            order.removeFirst(removed.count)
            return removed
        }
        if !evicted.isEmpty { cache.withLock { cache in evicted.forEach { cache[$0] = nil } } }
    }

    private func bsdtarListing(_ archive: URL, format: ArchiveFormat) async throws -> CachedListing {
        let source = try await readableArchive(archive, format: format)
        let request = ProcessRequest(
            executable: tools.bsdtar,
            arguments: ["-cf", "-", "--format=mtree", "--options=!all,type,mode,size,time,link", "@" + POSIX.path(source)],
            timeout: nil, terminationGracePeriod: .milliseconds(200)
        )
        let (output, errorText, status) = try await runGuarded(request, archive: archive)
        if status != 0 || Self.mentionsEncryption(errorText) {
            if Self.mentionsEncryption(errorText) {
                return CachedListing(contents: ArchiveContents(archiveURL: archive, format: format, entries: [], hasEncryptedNames: true),
                                     rawPaths: [], usesLegacyNames: false)
            }
            throw Self.bsdtarError(errorText, status: status, archive: archive)
        }
        let parsed = BsdtarListing(mtree: String(decoding: output, as: UTF8.self))
        return CachedListing(contents: ArchiveContents(archiveURL: archive, format: format, entries: parsed.entries),
                             rawPaths: parsed.rawPaths, usesLegacyNames: false)
    }

    /// The file bsdtar reads: the archive itself, or for `.tar.zst` a decompressed copy in the
    /// session temporary folder (bsdtar lacks zstd; the tool writes the copy once per identity).
    private func readableArchive(_ archive: URL, format: ArchiveFormat) async throws -> URL {
        guard format == .tarZstandard else { return archive }
        guard let zstd = tools.zstd else {
            throw ExplorerError(.archiveError(.unsupportedFormat), url: archive, itemName: FileNameCodec.display(archive.lastPathComponent),
                                domain: ZipEntryDecoder.errorDomain, code: 10, underlyingDescription: ArchiveMessages.zstandardToolMissing)
        }
        let store = temporaryStore
        let (target, partial, exists) = try await scheduler.run(.archives, for: archive) { () throws -> (URL, URL, Bool) in
            let directory = try store.directory(for: archive)
            let target = directory.appending(component: "decompressed.tar") // posix-name: fixed name
            let partial = directory.appending(component: "decompressed.tar.partial") // posix-name: fixed name
            return (target, partial, POSIX.exists(POSIX.path(target)))
        }
        if exists { return target }
        let request = ProcessRequest(executable: zstd, arguments: ["-d", "-q", "-f", "-o", POSIX.path(partial), "--", POSIX.path(archive)],
                                     timeout: nil, terminationGracePeriod: .milliseconds(200))
        let result = try await processRunner.run(request)
        guard result.succeeded else { throw Self.bsdtarError(result.standardErrorText, status: result.exitStatus, archive: archive) }
        try await scheduler.run(.archives, for: archive) {
            guard rename(POSIX.path(partial), POSIX.path(target)) == 0 else { throw POSIX.error(path: POSIX.path(target)) }
        }
        return target
    }

    /// Runs bsdtar and stops it as soon as it asks for a passphrase (it would loop forever
    /// without a terminal).
    private func runGuarded(_ request: ProcessRequest, archive: URL, onOutput: ((Data) throws -> Void)? = nil,
                            onError: ((String) -> Void)? = nil) async throws -> (Data, String, Int32) {
        var output = Data()
        var errorText = ""
        var status: Int32 = 0
        for try await chunk in processRunner.stream(request) {
            try Task.checkCancellation()
            switch chunk {
            case .standardOutput(let data):
                if let onOutput { try onOutput(data) } else { output.append(data) }
            case .standardError(let data):
                let text = String(decoding: data, as: UTF8.self)
                errorText += text
                onError?(text)
                if errorText.localizedCaseInsensitiveContains("passphrase") {
                    throw ExplorerError(.archiveError(.encryptionUnsupported), url: archive,
                                        itemName: FileNameCodec.display(archive.lastPathComponent))
                }
            case .exited(let exitStatus, let bySignal):
                status = bySignal ? -1 : exitStatus
            }
        }
        try Task.checkCancellation()
        return (output, errorText, status)
    }

    static func mentionsEncryption(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("encrypt") || lower.contains("passphrase")
    }

    static func bsdtarError(_ text: String, status: Int32, archive: URL) -> ExplorerError {
        let name = FileNameCodec.display(archive.lastPathComponent)
        if mentionsEncryption(text) { return ExplorerError(.archiveError(.encryptionUnsupported), url: archive, itemName: name) }
        let lower = text.lowercased()
        let kind: ExplorerError.Kind = lower.contains("unrecognized archive format") || lower.contains("unsupported")
            ? .archiveError(.unsupportedFormat) : .archiveError(.corrupt)
        return ExplorerError(kind, url: archive, itemName: name, domain: "de.macexplorer.Process", code: Int(status),
                             underlyingDescription: text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // MARK: - Single-stream archives

    /// The one entry of a `.gz`, `.bz2` or `.xz` file: named after the file without its
    /// extension; `.gz` records its size (ISIZE) and date (MTIME).
    static func singleStreamContents(_ archive: URL, format: ArchiveFormat) throws(ExplorerError) -> ArchiveContents {
        let path = POSIX.path(archive)
        let info = try POSIX.stat(path)
        let name = (archive.lastPathComponent as NSString).deletingPathExtension
        var size: Int64?
        var date = POSIX.date(info.st_mtimespec)
        if format == .gzip {
            let reader = try ArchiveFileReader(path: path)
            let header = try reader.read(at: 0, count: 10)
            guard header.count == 10, header[header.startIndex] == 0x1F, header[header.startIndex + 1] == 0x8B else {
                throw ExplorerError(.archiveError(.corrupt), url: archive)
            }
            let mtime = Self.littleEndianUInt32(header, at: 4)
            if mtime != 0 { date = Date(timeIntervalSince1970: TimeInterval(mtime)) }
            if reader.size >= 18 {
                let trailer = try reader.read(at: reader.size - 4, count: 4)
                size = Int64(Self.littleEndianUInt32(trailer, at: 0))
            }
        }
        let entry = ArchiveEntry(path: name.isEmpty ? "data" : name, size: size, compressedSize: Int64(info.st_size), dateModified: date,
                                 posixPermissions: 0o644, compressionMethod: format.rawValue)
        return ArchiveContents(archiveURL: archive, format: format, entries: [entry])
    }

    static func littleEndianUInt32(_ data: Data, at offset: Int) -> UInt32 {
        var value: UInt32 = 0
        for index in (0..<4).reversed() {
            let byte: UInt8 = data[data.startIndex + offset + index]
            value = value << 8 | UInt32(byte)
        }
        return value
    }

    private func streamSingleStream(_ archive: URL, format: ArchiveFormat, maximumSize: Int64?,
                                    sink: @escaping @Sendable (Data) async throws -> Void) async throws {
        var produced: Int64 = 0
        func deliver(_ data: Data) async throws {
            produced += Int64(data.count)
            if let maximumSize, produced > maximumSize { throw ExplorerError(.archiveError(.tooLarge), url: archive) }
            try await sink(data)
        }
        switch format {
        case .xz:
            // Decoded on an archives queue; the chunks are handed over through a stream.
            let (chunks, continuation) = AsyncThrowingStream.makeStream(of: Data.self, throwing: (any Error).self)
            let cancelled = CancellationFlag()
            continuation.onTermination = { _ in cancelled.cancel() }
            scheduler.perform(.archives, for: archive) {
                do {
                    try Self.decodeXZ(POSIX.path(archive), cancelled: cancelled) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            for try await chunk in chunks { try await deliver(chunk) }
            try Task.checkCancellation()
        default:
            let tool = format == .gzip ? tools.gzip : tools.bzip2
            let request = ProcessRequest(executable: tool, arguments: ["-d", "-c", "--", POSIX.path(archive)], timeout: nil,
                                         terminationGracePeriod: .milliseconds(200))
            var errorText = ""
            var status: Int32 = 0
            for try await chunk in processRunner.stream(request) {
                try Task.checkCancellation()
                switch chunk {
                case .standardOutput(let data): try await deliver(data)
                case .standardError(let data): errorText += String(decoding: data, as: UTF8.self)
                case .exited(let exitStatus, let bySignal): status = bySignal ? -1 : exitStatus
                }
            }
            try Task.checkCancellation()
            if status != 0 { throw ExplorerError(.archiveError(.corrupt), url: archive, underlyingDescription: errorText) }
        }
    }

    static func decodeXZ(_ path: String, cancelled: CancellationFlag, sink: @escaping (Data) throws -> Void) throws {
        let reader = try ArchiveFileReader(path: path)
        var sinkError: (any Error)?
        let filter = try OutputFilter(.decompress, using: .lzma) { data in
            guard let data, sinkError == nil else { return }
            do { try sink(data.detachedCopy) } catch { sinkError = error }
        }
        var offset: UInt64 = 0
        while offset < reader.size {
            if cancelled.isCancelled { throw CancellationError() }
            let chunk = try reader.read(at: offset, count: ZipEntryDecoder.chunkSize)
            if chunk.isEmpty { break }
            do { try filter.write(chunk) } catch { throw ExplorerError(.archiveError(.corrupt), url: URL(filePath: path)) }
            if let sinkError { throw sinkError }
            offset += UInt64(chunk.count)
        }
        do { try filter.finalize() } catch { throw ExplorerError(.archiveError(.corrupt), url: URL(filePath: path)) }
        if let sinkError { throw sinkError }
    }

    // MARK: - Entry streams

    private func streamEntry(_ entryPath: String, in archive: URL, password: ArchivePassword?, maximumSize: Int64?,
                             sink: @escaping @Sendable (Data) -> Void) async throws {
        guard let format = Self.format(of: archive) else { throw ExplorerError(.archiveError(.unsupportedFormat), url: archive) }
        let listing = try await listing(of: archive)
        let wanted = ZipArchive.normalizedEntryPath(entryPath)
        guard let entry = listing.contents.entries.first(where: { $0.path == wanted }), !entry.isDirectory else {
            throw ExplorerError(.notFound, url: archive, itemName: FileNameCodec.display((entryPath as NSString).lastPathComponent))
        }
        switch format {
        case .zip:
            let path = POSIX.path(archive)
            let encoding = nameEncoding(for: archive)
            let cancelled = CancellationFlag()
            try await withTaskCancellationHandler {
                try await scheduler.run(.archives, for: archive) {
                    let reader = try ArchiveFileReader(path: path)
                    let zip = try ZipArchive.open(reader: reader)
                    guard let central = zip.entry(wanted, nameEncoding: encoding) else { throw ExplorerError(.notFound, url: archive) }
                    let decoder = ZipEntryDecoder(reader: reader, entry: central, displayName: FileNameCodec.display(entry.name))
                    try decoder.decode(password: password, maximumSize: maximumSize, cancelled: cancelled) { sink($0) }
                }
            } onCancel: {
                cancelled.cancel()
            }
        case .gzip, .bzip2, .xz:
            try await streamSingleStream(archive, format: format, maximumSize: maximumSize) { sink($0) }
        default:
            let source = try await readableArchive(archive, format: format)
            let stored = Self.patternPath(listing.rawPath(of: wanted))
            let request = ProcessRequest(executable: tools.bsdtar, arguments: ["-xOf", POSIX.path(source), "--", stored], timeout: nil,
                                         terminationGracePeriod: .milliseconds(200))
            var produced: Int64 = 0
            let (_, errorText, status) = try await runGuarded(request, archive: archive, onOutput: { data in
                produced += Int64(data.count)
                if let maximumSize, produced > maximumSize { throw ExplorerError(.archiveError(.tooLarge), url: archive) }
                sink(data)
            })
            if status != 0 || Self.mentionsEncryption(errorText) { throw Self.bsdtarError(errorText, status: status, archive: archive) }
        }
    }

    /// The literal bsdtar pattern of a stored path (without the "./" prefix bsdtar ignores).
    static func patternPath(_ stored: String) -> String {
        var path = stored
        while path.hasPrefix("./") { path.removeFirst(2) }
        while path.hasPrefix("/") { path.removeFirst() }
        return BsdtarListing.literalPattern(path)
    }

    // MARK: - Extraction

    /// The entries of one extraction after the zip-slip checks.
    struct ExtractionPlan {
        /// One entry to extract.
        struct Item {
            /// The index in the listing (and in the ZIP's central directory).
            var index: Int
            var entry: ArchiveEntry
            /// Where it goes, relative to the destination.
            var path: ArchivePathSanitizer.SanitizedPath
            /// The path as stored in the archive.
            var rawPath: String
        }

        var safe: [Item] = []
        /// AppleDouble entries (`__MACOSX/…/._name`) whose metadata is merged into the extracted
        /// item at ``Item/path`` instead of being written (DEV-091, ZIP only).
        var appleDouble: [Item] = []
        var skipped: [ArchiveExtractionResult.SkippedEntry] = []
        var isComplete: Bool
        var totalBytes: Int64 = 0

        init(listing: ArchiveContents, rawPaths: [String], requested: [String]?, mergesAppleDouble: Bool) {
            let wanted = requested.map { Set($0.map(ZipArchive.normalizedEntryPath)) }
            isComplete = wanted == nil
            func isWanted(_ path: String) -> Bool {
                guard let wanted else { return true }
                return wanted.contains { $0.isEmpty || path == $0 || path.hasPrefix($0 + "/") }
            }
            var guardian = ArchivePathSanitizer.ExtractionGuard()
            for (index, entry) in listing.entries.enumerated() {
                let rawPath = index < rawPaths.count ? rawPaths[index] : entry.path
                if mergesAppleDouble {
                    switch ArchiveMacMetadata.role(of: entry.path) {
                    case .content:
                        break
                    case .container:
                        continue
                    case .appleDouble(let target):
                        if !entry.isDirectory, !entry.isSymbolicLink, isWanted(target),
                           case .success(let path) = ArchivePathSanitizer.sanitize(target) {
                            appleDouble.append(Item(index: index, entry: entry, path: path, rawPath: rawPath))
                        }
                        continue
                    }
                }
                guard isWanted(entry.path) else { continue }
                switch guardian.check(rawPath, isSymbolicLink: entry.isSymbolicLink, linkTarget: entry.linkTarget) {
                case .success(let path):
                    safe.append(Item(index: index, entry: entry, path: path, rawPath: rawPath))
                    totalBytes += entry.size ?? 0
                case .failure:
                    skipped.append(.init(path: rawPath, reason: ExplorerError(.archiveError(.unsafePath), url: listing.archiveURL,
                                                                              itemName: rawPath)))
                }
            }
        }

        /// The top-level items the extraction creates in `destination`.
        func topLevelItems(in destination: URL) -> [URL] {
            var seen = Set<String>()
            var result: [URL] = []
            for item in safe {
                guard let first = item.path.components.first, seen.insert(first).inserted else { continue }
                let url = destination.appending(component: first) // posix-name: sanitized archive component
                if POSIX.exists(POSIX.path(url)) { result.append(url) }
            }
            return result
        }
    }

    private func extractZip(_ archive: URL, plan: ExtractionPlan, to destination: URL, options: ArchiveExtractionOptions,
                            progress: @escaping @Sendable (ArchiveProgress) -> Void) async throws -> ArchiveExtractionResult {
        let path = POSIX.path(archive)
        let encoding = nameEncoding(for: archive)
        let cancelled = CancellationFlag()
        let store = temporaryStore
        return try await withTaskCancellationHandler {
            try await scheduler.run(.archives, for: archive, policy: .materialize) {
                let reader = try ArchiveFileReader(path: path)
                let zip = try ZipArchive.open(reader: reader)
                func central(for item: ExtractionPlan.Item) -> ZipFormat.CentralDirectoryEntry? {
                    if item.index < zip.entries.count,
                       ZipArchive.normalizedEntryPath(zip.entries[item.index].name(legacyEncoding: encoding)) == item.entry.path {
                        return zip.entries[item.index]
                    }
                    return zip.entry(item.entry.path, nameEncoding: encoding)
                }
                var throttle = ProgressThrottle()
                var completedBytes: Int64 = 0
                var completedEntries = 0
                var skipped = plan.skipped
                let root = Location.normalizedPath(POSIX.path(destination))
                try Self.createDirectory(root)
                let realRoot = (try? POSIX.realPath(root)) ?? root
                func report(_ entry: String?) {
                    progress(ArchiveProgress(completedBytes: completedBytes, totalBytes: plan.totalBytes, completedEntries: completedEntries,
                                             totalEntries: plan.safe.count, currentEntry: entry))
                }
                func unsafe(_ item: ExtractionPlan.Item) -> ArchiveExtractionResult.SkippedEntry {
                    .init(path: item.rawPath, reason: ExplorerError(.archiveError(.unsafePath), url: archive, itemName: item.rawPath))
                }
                for item in plan.safe {
                    if cancelled.isCancelled { throw ExplorerError(.cancelled, url: archive) }
                    guard let central = central(for: item) else { continue }
                    let target = Location.normalizedPath(POSIX.path(item.path.url(in: destination)))
                    try Self.createDirectory(POSIX.parent(target))
                    guard let realParent = try? POSIX.realPath(POSIX.parent(target)), ArchivePathSanitizer.isInside(realParent, destination: realRoot) else {
                        skipped.append(unsafe(item))
                        continue
                    }
                    let decoder = ZipEntryDecoder(reader: reader, entry: central, displayName: FileNameCodec.display(item.entry.name))
                    if item.entry.isDirectory {
                        try Self.createDirectory(target)
                    } else if item.entry.isSymbolicLink {
                        var linkData = Data()
                        try decoder.decode(password: options.password, maximumSize: 4_096, cancelled: cancelled) { linkData.append($0) }
                        let destinationText = String(decoding: linkData, as: UTF8.self)
                        guard ArchivePathSanitizer.resolvedTarget(of: item.path, target: destinationText) != nil else {
                            skipped.append(unsafe(item))
                            continue
                        }
                        if options.replacesExistingItems { unlink(target) }
                        guard symlink(destinationText, target) == 0 else { throw POSIX.error(path: target) }
                    } else {
                        try Self.writeFile(target, mode: item.entry.posixPermissions, date: item.entry.dateModified,
                                           replaces: options.replacesExistingItems) { write in
                            try decoder.decode(password: options.password, maximumSize: nil, cancelled: cancelled) { data in
                                try write(data)
                                completedBytes += Int64(data.count)
                                if throttle.allows() { report(item.entry.path) }
                            }
                        }
                    }
                    completedEntries += 1
                    if throttle.allows() { report(item.entry.path) }
                }
                for item in plan.appleDouble {
                    if cancelled.isCancelled { throw ExplorerError(.cancelled, url: archive) }
                    guard let central = central(for: item) else { continue }
                    let target = Location.normalizedPath(POSIX.path(item.path.url(in: destination)))
                    let decoder = ZipEntryDecoder(reader: reader, entry: central, displayName: FileNameCodec.display(item.entry.name))
                    Self.mergeAppleDouble(decoder, password: options.password, into: target, store: store, archive: archive, cancelled: cancelled)
                }
                report(nil)
                return ArchiveExtractionResult(extractedItems: plan.topLevelItems(in: destination), skippedEntries: skipped)
            }
        } onCancel: {
            cancelled.cancel()
        }
    }

    /// The largest AppleDouble entry that is merged (resource forks beyond it are dropped).
    static let maximumAppleDoubleSize: Int64 = 64 * 1_048_576

    /// Merges an AppleDouble entry (`__MACOSX/…/._name`) into the extracted item `target`:
    /// extended attributes, Finder info, tags and resource fork, as Archive Utility does
    /// (DEV-091, `copyfile(COPYFILE_UNPACK | COPYFILE_XATTR)`). `COPYFILE_SECURITY` is not used:
    /// it would give the item the staged AppleDouble file's mode (folders lost their search
    /// bit in tests), and ACLs of another Mac mean nothing here. The item's mode is restored
    /// afterwards. Metadata is best effort: a failure is logged and the extraction continues.
    static func mergeAppleDouble(_ decoder: ZipEntryDecoder, password: ArchivePassword?, into target: String, store: ArchiveTemporaryStore,
                                 archive: URL, cancelled: CancellationFlag) {
        var info = Darwin.stat()
        guard systemLstat(target, &info) == 0, info.st_mode & S_IFMT != S_IFLNK else { return }
        var data = Data()
        do {
            try decoder.decode(password: password, maximumSize: maximumAppleDoubleSize, cancelled: cancelled) { data.append($0) }
        } catch {
            Log.fs.error("Skipping the macOS metadata of \(target, privacy: .private): \(error.kind.classID, privacy: .public)")
            return
        }
        guard AppleDouble.isAppleDouble(data) else { return }
        let temporary: URL
        do {
            temporary = try store.directory(for: archive).appending(component: ".appledouble-\(UUID().uuidString)") // posix-name: generated
            try data.write(to: temporary)
        } catch {
            Log.fs.error("Could not stage macOS metadata: \(ExplorerError.logDescription(of: error), privacy: .public)")
            return
        }
        defer { unlink(POSIX.path(temporary)) }
        // Extended attributes of a read-only file can only be written with the owner's write bit.
        let mode = mode_t(info.st_mode & 0o7777)
        if info.st_mode & S_IWUSR == 0 { chmod(target, mode | S_IWUSR) }
        defer { chmod(target, mode) }
        let status = copyfile(POSIX.path(temporary), target, nil, copyfile_flags_t(COPYFILE_UNPACK | COPYFILE_XATTR))
        if status != 0 {
            Log.fs.error("Could not merge macOS metadata into \(target, privacy: .private): errno \(errno, privacy: .public)")
        }
    }

    private func extractSingleStream(_ archive: URL, format: ArchiveFormat, plan: ExtractionPlan, to destination: URL,
                                     options: ArchiveExtractionOptions,
                                     progress: @escaping @Sendable (ArchiveProgress) -> Void) async throws -> ArchiveExtractionResult {
        guard let item = plan.safe.first else { return ArchiveExtractionResult(extractedItems: [], skippedEntries: plan.skipped) }
        let target = Location.normalizedPath(POSIX.path(item.path.url(in: destination)))
        let replaces = options.replacesExistingItems
        let file = try await scheduler.run(.archives, for: destination) { () throws -> OutputFile in
            try Self.createDirectory(POSIX.parent(target))
            return try OutputFile(path: target, replaces: replaces)
        }
        let totalBytes = item.entry.size
        let counter = Mutex<(bytes: Int64, throttle: ProgressThrottle)>((0, ProgressThrottle()))
        let scheduler = scheduler
        do {
            try await streamSingleStream(archive, format: format, maximumSize: nil) { data in
                try await scheduler.run(.archives, for: destination) { try file.write(data) }
                let report = counter.withLock { state -> ArchiveProgress? in
                    state.bytes += Int64(data.count)
                    guard state.throttle.allows() else { return nil }
                    return ArchiveProgress(completedBytes: state.bytes, totalBytes: totalBytes, completedEntries: 0, totalEntries: 1,
                                           currentEntry: item.entry.path)
                }
                if let report { progress(report) }
            }
            let date = item.entry.dateModified
            try await scheduler.run(.archives, for: destination) {
                try file.close()
                if let date { Self.setModificationDate(target, date) }
            }
        } catch {
            try? await scheduler.run(.archives, for: destination) { file.discard() }
            throw ExplorerError(error, url: archive)
        }
        let bytes = counter.withLock { $0.bytes }
        progress(ArchiveProgress(completedBytes: bytes, totalBytes: totalBytes, completedEntries: 1, totalEntries: 1, currentEntry: nil))
        return ArchiveExtractionResult(extractedItems: [URL(filePath: target)], skippedEntries: plan.skipped)
    }

    private func extractWithBsdtar(_ archive: URL, format: ArchiveFormat, plan: ExtractionPlan, to destination: URL,
                                   options: ArchiveExtractionOptions,
                                   progress: @escaping @Sendable (ArchiveProgress) -> Void) async throws -> ArchiveExtractionResult {
        let source = try await readableArchive(archive, format: format)
        let root = Location.normalizedPath(POSIX.path(destination))
        try await scheduler.run(.archives, for: destination) { try Self.createDirectory(root) }
        var arguments = ["-x", "-v", "-f", POSIX.path(source), "-C", root, "--no-same-owner"]
        if !options.replacesExistingItems { arguments.append("-k") }
        var listFile: URL?
        if !plan.isComplete || !plan.skipped.isEmpty {
            let patterns = plan.safe.map { Self.patternPath($0.rawPath) }
            guard !patterns.isEmpty else { return ArchiveExtractionResult(extractedItems: [], skippedEntries: plan.skipped) }
            var data = Data()
            for pattern in patterns {
                data.append(Data(pattern.utf8))
                data.append(0)
            }
            let store = temporaryStore
            let listData = data
            let file = try await scheduler.run(.archives, for: archive) { () throws -> URL in
                let file = try store.directory(for: archive).appending(component: "patterns-\(UUID().uuidString)") // posix-name: generated
                do { try listData.write(to: file) } catch { throw ExplorerError(error, url: file) }
                return file
            }
            listFile = file
            arguments += ["--null", "-T", POSIX.path(file)]
        }
        let scheduler = scheduler
        func removeListFile() async {
            guard let listFile else { return }
            _ = try? await scheduler.run(.archives, for: archive) { unlink(POSIX.path(listFile)) }
        }
        let sizes = Dictionary(plan.safe.map { ($0.entry.path, $0.entry.size ?? 0) }, uniquingKeysWith: { first, _ in first })
        let state = Mutex<(bytes: Int64, entries: Int, throttle: ProgressThrottle, partial: String)>((0, 0, ProgressThrottle(), ""))
        let total = plan.totalBytes
        let entryCount = plan.safe.count
        let request = ProcessRequest(executable: tools.bsdtar, arguments: arguments, timeout: nil, terminationGracePeriod: .milliseconds(200))
        let outcome: (Data, String, Int32)
        do {
            outcome = try await runGuarded(request, archive: archive, onError: { text in
            let report = state.withLock { state -> ArchiveProgress? in
                let combined = state.partial + text
                var lines = combined.components(separatedBy: "\n")
                state.partial = lines.removeLast()
                for line in lines where line.hasPrefix("x ") {
                    let path = BsdtarListing.normalizedPath(BsdtarListing.unescape(String(line.dropFirst(2))))
                    state.entries += 1
                    state.bytes += sizes[path] ?? 0
                }
                guard state.throttle.allows() else { return nil }
                return ArchiveProgress(completedBytes: state.bytes, totalBytes: total, completedEntries: state.entries, totalEntries: entryCount,
                                       currentEntry: nil)
            }
            if let report { progress(report) }
            })
        } catch {
            await removeListFile()
            throw error
        }
        await removeListFile()
        let (errorText, status) = (outcome.1, outcome.2)
        if status != 0 {
            throw Self.bsdtarError(errorText, status: status, archive: archive)
        }
        let final = state.withLock { ($0.bytes, $0.entries) }
        progress(ArchiveProgress(completedBytes: final.0, totalBytes: total, completedEntries: final.1, totalEntries: entryCount, currentEntry: nil))
        return ArchiveExtractionResult(extractedItems: plan.topLevelItems(in: destination), skippedEntries: plan.skipped)
    }

    // MARK: - File helpers

    /// A file being written by an extraction; used from one scheduler queue at a time.
    final class OutputFile: Sendable {
        let path: String
        private let handle: FileHandle

        init(path: String, replaces: Bool) throws(ExplorerError) {
            self.path = path
            let flags = O_WRONLY | O_CREAT | O_CLOEXEC | O_NOFOLLOW | (replaces ? O_TRUNC : O_EXCL)
            let descriptor = open(path, flags, 0o644) // lint:allow O_CLOEXEC is part of flags
            guard descriptor >= 0 else { throw POSIX.error(path: path) }
            handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        }

        func write(_ data: Data) throws {
            try handle.write(contentsOf: data)
        }

        func close() throws {
            try handle.close()
        }

        func discard() {
            try? handle.close()
            unlink(path)
        }
    }

    static func createDirectory(_ path: String) throws(ExplorerError) {
        do {
            try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        } catch {
            throw ExplorerError(error, url: URL(filePath: path))
        }
    }

    static func writeFile(_ path: String, mode: UInt16?, date: Date?, replaces: Bool,
                          body: (_ write: @escaping (Data) throws -> Void) throws -> Void) throws {
        let flags = O_WRONLY | O_CREAT | O_CLOEXEC | O_NOFOLLOW | (replaces ? O_TRUNC : O_EXCL)
        if replaces {
            var info = Darwin.stat()
            if systemLstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFLNK { unlink(path) }
        }
        let descriptor = open(path, flags, 0o600) // lint:allow O_CLOEXEC is part of flags
        guard descriptor >= 0 else { throw POSIX.error(path: path) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do {
            try body { data in try handle.write(contentsOf: data) }
            let permissions = mode_t((mode ?? 0o644) & 0o777)
            fchmod(descriptor, permissions == 0 ? 0o644 : permissions)
            try handle.close()
        } catch {
            try? handle.close()
            unlink(path)
            throw error
        }
        if let date { setModificationDate(path, date) }
    }

    static func setModificationDate(_ path: String, _ date: Date) {
        let seconds = date.timeIntervalSince1970
        var times = [timespec(tv_sec: Int(seconds), tv_nsec: Int((seconds - seconds.rounded(.down)) * 1_000_000_000)),
                     timespec(tv_sec: Int(seconds), tv_nsec: Int((seconds - seconds.rounded(.down)) * 1_000_000_000))]
        _ = utimensat(AT_FDCWD, path, &times, AT_SYMLINK_NOFOLLOW)
    }

    /// Copies the archive's quarantine onto every extracted item (DEV-090).
    static func applyQuarantine(_ value: Data, to items: [URL]) {
        for item in items {
            let path = POSIX.path(item)
            setQuarantine(value, path)
            guard let enumerator = FileManager.default.enumerator(atPath: path) else { continue }
            while let relative = enumerator.nextObject() as? String { setQuarantine(value, POSIX.child(path, relative)) }
        }
    }

    private static func setQuarantine(_ value: Data, _ path: String) {
        _ = value.withUnsafeBytes { raw in
            setxattr(path, QuarantineInfo.attributeName, raw.baseAddress, raw.count, 0, XATTR_NOFOLLOW)
        }
    }

    /// `chmod a-w` on a copy and everything inside it (DEV-080).
    static func makeReadOnly(_ path: String) {
        var items = [path]
        if let enumerator = FileManager.default.enumerator(atPath: path) {
            while let relative = enumerator.nextObject() as? String { items.append(POSIX.child(path, relative)) }
        }
        // Children first, so folders are still writable while their contents change.
        for item in items.reversed() {
            var info = Darwin.stat()
            guard systemLstat(item, &info) == 0, info.st_mode & S_IFMT != S_IFLNK else { continue }
            chmod(item, mode_t(info.st_mode & 0o7777) & ~0o222)
        }
    }
}
