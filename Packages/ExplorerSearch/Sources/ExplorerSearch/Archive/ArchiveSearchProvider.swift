import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// Searches the entries of archives (SRCH-017, SRCH-068): zip, tar, tar.gz/bz2/xz, 7z, rar, cab,
/// iso, through ExplorerCore's `ArchiveListing` (production: ExplorerFileSystem `ArchiveReader`;
/// fallback: ``FallbackArchiveLister``).
///
/// Entries match by name, extension, size and date through the evaluator. Results are virtual
/// archive-entry items: the archive's URL, the entry path in `archivePath`, `extra[.folder]` =
/// "archive.zip/sub" (the Folder column, SRCH-023). Archives with encrypted entry names, more
/// than 100,000 entries or a declared uncompressed/compressed ratio above 1,000 (the DEV-090
/// zip-bomb threshold) are skipped and reported, and so are archives that are only in the cloud:
/// the listing refuses them instead of downloading them (DEV-067). Content search inside archives
/// is not offered (P2).
public struct ArchiveSearchProvider: Sendable {
    /// The safety limits (SRCH-017).
    public struct Limits: Sendable, Hashable {
        /// Archives with more entries are skipped (SRCH-017).
        public var maximumEntries: Int
        /// Archives with a higher declared compression ratio are skipped (DEV-090).
        public var maximumCompressionRatio: Double

        /// Creates limits (defaults of SRCH-017 and DEV-090).
        public init(maximumEntries: Int = 100_000, maximumCompressionRatio: Double = 1_000) {
            self.maximumEntries = maximumEntries
            self.maximumCompressionRatio = maximumCompressionRatio
        }
    }

    /// The outcome of searching one archive.
    public enum Outcome: Sendable {
        case hits([SearchHit])
        case skipped(SkippedArchive)
    }

    /// Lists archives (production: ExplorerFileSystem `ArchiveReader`).
    public let listing: any ArchiveListing
    /// The skip limits.
    public let limits: Limits

    /// Creates a provider.
    public init(listing: any ArchiveListing = FallbackArchiveLister(), limits: Limits = Limits()) {
        self.listing = listing
        self.limits = limits
    }

    /// Whether an item is an archive the search looks into (by name; Office and OpenDocument
    /// packages, disk images and app bundles are not archives).
    public static func isSearchableArchive(_ item: FileItem) -> Bool {
        guard item.kind == .file, item.archivePath == nil else { return false }
        guard ArchiveFormat(fileName: item.name) != nil else { return false }
        let ext = item.fileExtension.lowercased()
        return !OfficeDocumentReader.ooxmlExtensions.contains(ext) && !OfficeDocumentReader.odfExtensions.contains(ext)
    }

    /// Searches one archive; `innerPath` limits the search to a folder inside it ("" = root).
    public func search(
        _ archive: URL, innerPath: String = "", recursive: Bool = true, matcher: SearchMatcher, showsHiddenItems: Bool
    ) async -> Outcome {
        let contents: ArchiveContents
        do {
            contents = try await listing.contents(of: archive, password: nil)
        } catch {
            Log.search.info("Archive not searchable \(archive.path(percentEncoded: false), privacy: .private): \(ExplorerError.logDescription(of: error), privacy: .public)")
            let explorerError = ExplorerError(error, url: archive)
            if case .archiveError(.encryptionUnsupported) = explorerError.kind { return .skipped(SkippedArchive(url: archive, reason: .encrypted)) }
            if case .archiveError(.wrongPassword) = explorerError.kind { return .skipped(SkippedArchive(url: archive, reason: .encrypted)) }
            if explorerError.kind == .notDownloaded { return .skipped(SkippedArchive(url: archive, reason: .cloudOnly)) }
            return .skipped(SkippedArchive(url: archive, reason: .unreadable))
        }
        if let reason = skipReason(for: contents) { return .skipped(SkippedArchive(url: archive, reason: reason)) }
        let items = Self.items(of: contents, innerPath: innerPath, recursive: recursive)
        var hits: [SearchHit] = []
        for item in items {
            if Task.isCancelled { break }
            if !showsHiddenItems, ResultFilter.isHidden(item) { continue }
            if let hit = matcher.hit(for: item, source: .archive) { hits.append(hit) }
        }
        return .hits(hits)
    }

    /// Why an archive is skipped, `nil` when it can be searched.
    public func skipReason(for contents: ArchiveContents) -> SkippedArchiveReason? {
        if contents.hasEncryptedNames { return .encrypted }
        if contents.entries.count > limits.maximumEntries { return .tooManyEntries }
        if let declared = contents.declaredUncompressedSize {
            let compressed = contents.compressedSize ?? Self.fileSize(contents.archiveURL)
            if let compressed, compressed > 0, Double(declared) / Double(compressed) > limits.maximumCompressionRatio {
                return .suspiciousCompressionRatio
            }
        }
        return nil
    }

    static func fileSize(_ url: URL) -> Int64? {
        (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map(Int64.init)
    }

    /// The items of an archive listing below `innerPath`, with the folders that entries imply
    /// but the listing omits. AppleDouble metadata (`__MACOSX/`) is left out.
    public static func items(of contents: ArchiveContents, innerPath: String = "", recursive: Bool = true) -> [FileItem] {
        let prefix = innerPath.isEmpty ? "" : innerPath + "/"
        var entries: [String: ArchiveEntry] = [:]
        for entry in contents.entries {
            let path = entry.path.hasSuffix("/") ? String(entry.path.dropLast()) : entry.path
            guard !path.isEmpty, !path.hasPrefix("__MACOSX/"), path != "__MACOSX" else { continue }
            var normalized = entry
            normalized.path = path
            entries[path] = normalized
            // Implied parent folders.
            var components = path.split(separator: "/").dropLast()
            while !components.isEmpty {
                let folder = components.joined(separator: "/")
                if entries[folder] == nil { entries[folder] = ArchiveEntry(path: folder, isDirectory: true) }
                components = components.dropLast()
            }
        }
        let archiveName = FileNameCodec.displayName(of: contents.archiveURL)
        return entries.values
            .filter { entry in
                guard prefix.isEmpty || entry.path.hasPrefix(prefix) else { return false }
                guard !recursive else { return true }
                return !entry.path.dropFirst(prefix.count).contains("/")
            }
            .sorted { $0.path < $1.path }
            .map { item(for: $0, archive: contents.archiveURL, archiveName: archiveName) }
    }

    /// The virtual item of one entry.
    public static func item(for entry: ArchiveEntry, archive: URL, archiveName: String) -> FileItem {
        let name = entry.name
        let ext = (name as NSString).pathExtension
        let type: UTType? = entry.isDirectory ? .folder : UTType(filenameExtension: ext)
        let parent = entry.parentPath
        let folder = parent.isEmpty ? archiveName : archiveName + "/" + parent.split(separator: "/").map { FileNameCodec.display(fromPOSIX: String($0)) }.joined(separator: "/")
        var extra: [PropertyKey: PropertyValue] = [.folder: .string(folder)]
        if let compressed = entry.compressedSize { extra[.compressedSize] = .size(compressed) }
        if !entry.isDirectory { extra[.passwordProtected] = .bool(entry.isEncrypted) }
        if let method = entry.compressionMethod { extra[.compressionMethod] = .string(method) }
        var flags: ItemFlags = []
        if name.hasPrefix(".") { flags.insert(.hidden) }
        let description = TypeDescriptionResolver.shared.typeDescription(
            kind: entry.isDirectory ? .archiveFolder : .archiveEntry, name: name, contentType: type
        )
        return FileItem(
            id: ItemID(rawValue: "archive:" + archive.standardizedFileURL.path(percentEncoded: false) + "#" + entry.path), url: archive,
            name: name, displayName: FileNameCodec.display(fromPOSIX: name), kind: entry.isDirectory ? .archiveFolder : .archiveEntry,
            contentType: type, typeDescription: description, size: entry.isDirectory ? nil : entry.size, dateModified: entry.dateModified,
            flags: flags, archivePath: entry.path, extra: extra
        )
    }
}
