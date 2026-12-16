import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// A `FileManager`-based implementation of ExplorerCore's `DirectoryEnumerating`.
///
/// The production implementation is ExplorerFileSystem's bulk lister (`getattrlistbulk`),
/// injected by the app; this fallback is used when nothing is injected and in tests. It lists
/// with prefetched resource keys on private serial queues with the dataless policy off, never
/// follows symbolic links or aliases, reports every item once and stops when the consumer
/// cancels. Errors of the listed directory itself end the stream; errors below it (recursive
/// mode) are skipped.
public struct FileManagerDirectoryEnumerator: DirectoryEnumerating {
    private let pool: BlockingWorkPool

    /// - Parameter parallelism: the number of private queues (concurrent listings).
    public init(parallelism: Int = 8) {
        pool = BlockingWorkPool(label: "enumerate", width: parallelism, qos: .userInitiated)
    }

    /// The dataless policy of the listing threads (DEV-067; tests, diagnostics).
    func workerPolicy() async -> DatalessIOPolicy {
        await pool.workerPolicy()
    }

    /// The resource keys read for every item.
    public static let resourceKeys: [URLResourceKey] = [
        .nameKey, .localizedNameKey, .isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .isAliasFileKey, .isHiddenKey, .isVolumeKey,
        .totalFileSizeKey, .fileSizeKey, .totalFileAllocatedSizeKey, .creationDateKey, .contentModificationDateKey,
        .contentAccessDateKey, .addedToDirectoryDateKey, .contentTypeKey, .tagNamesKey,
        .isExecutableKey, .isUserImmutableKey, .isWritableKey, .isReadableKey, .hasHiddenExtensionKey, .labelNumberKey,
        .ubiquitousItemDownloadingStatusKey,
    ]

    /// Lists `directory` in batches on a private queue.
    public func enumerate(_ directory: URL, options: DirectoryEnumerationOptions) -> AsyncThrowingStream<[FileItem], any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: [FileItem].self, throwing: (any Error).self)
        let flag = CancellationFlag()
        continuation.onTermination = { _ in flag.cancel() }
        let pool = pool
        Task.detached {
            do {
                try await pool.run { _ in
                    try withIOPolicy(.doNotMaterialize) {
                        try Self.list(directory, options: options, cancellation: flag) { batch in
                            continuation.yield(batch)
                        }
                    }
                }
                continuation.finish()
            } catch {
                continuation.finish(throwing: ExplorerError(error, url: directory))
            }
        }
        return stream
    }

    /// Lists synchronously and delivers batches.
    static func list(_ directory: URL, options: DirectoryEnumerationOptions, cancellation: CancellationFlag, deliver: ([FileItem]) -> Void) throws {
        let keys = resourceKeys
        var batch: [FileItem] = []
        var delivered = 0
        func flush(force: Bool) {
            let limit = delivered == 0 ? options.firstBatchSize : options.batchSize
            guard !batch.isEmpty, force || batch.count >= limit else { return }
            deliver(batch)
            delivered += batch.count
            batch.removeAll(keepingCapacity: true)
        }
        var fileOptions: FileManager.DirectoryEnumerationOptions = []
        if !options.includesHiddenItems { fileOptions.insert(.skipsHiddenFiles) }
        if !options.isRecursive {
            let urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys, options: fileOptions)
            for url in urls {
                if cancellation.isCancelled { return }
                guard let item = makeItem(url) else { continue }
                batch.append(item)
                flush(force: false)
            }
            flush(force: true)
            return
        }
        // Recursive mode: the directory itself must be readable.
        _ = try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))
        if !options.descendsIntoPackages { fileOptions.insert(.skipsPackageDescendants) }
        guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: keys, options: fileOptions, errorHandler: { url, error in
            Log.search.debug("Skipping \(url.path(percentEncoded: false), privacy: .private): \(ExplorerError.logDescription(of: error), privacy: .public)")
            return true
        }) else { return }
        var seen = Set<String>()
        for case let url as URL in enumerator {
            if cancellation.isCancelled { return }
            let path = SearchPaths.path(of: url)
            if options.excludedPaths.contains(path) {
                enumerator.skipDescendants()
                continue
            }
            guard let item = makeItem(url) else { continue }
            if item.isFolderLike, !options.crossesMountPoints, item.flags.contains(.mountPoint) {
                enumerator.skipDescendants()
            }
            guard seen.insert(path).inserted else { continue }
            batch.append(item)
            flush(force: false)
        }
        flush(force: true)
    }

    /// A `FileItem` with the T0 values of the resource keys (plus tags and the label).
    public static func makeItem(_ url: URL) -> FileItem? {
        guard let values = try? url.resourceValues(forKeys: Set(resourceKeys)) else { return nil }
        let name = values.name ?? url.lastPathComponent
        let kind: ItemKind
        if values.isSymbolicLink == true {
            kind = .symlink
        } else if values.isAliasFile == true, values.isDirectory != true {
            kind = .alias
        } else if values.isPackage == true {
            kind = .package
        } else if values.isVolume == true {
            kind = .folder
        } else if values.isDirectory == true {
            kind = .folder
        } else {
            kind = .file
        }
        var flags: ItemFlags = []
        if values.isHidden == true || name.hasPrefix(".") { flags.insert(.hidden) }
        if values.isUserImmutable == true { flags.insert(.locked) }
        if values.isWritable == false { flags.insert(.readOnly) }
        if values.isReadable == false { flags.insert(.unreadable) }
        if kind == .package { flags.insert(.package) }
        if values.isExecutable == true, kind == .file { flags.insert(.executable) }
        if values.hasHiddenExtension == true { flags.insert(.extensionHidden) }
        if values.isVolume == true { flags.insert(.mountPoint) }
        if values.ubiquitousItemDownloadingStatus == .notDownloaded { flags.insert(.dataless) }
        let displayName: String
        if let localized = values.localizedName, localized != name, kind == .folder || kind == .package {
            displayName = localized
        } else {
            displayName = FileNameCodec.display(fromPOSIX: name)
        }
        var extra: [PropertyKey: PropertyValue] = [:]
        if let label = values.labelNumber, label > 0 { extra[Self.legacyLabelKey] = .integer(Int64(label)) }
        let size: Int64? = kind == .folder ? nil : (values.totalFileSize ?? values.fileSize).map(Int64.init)
        return FileItem(
            url: url, name: name, displayName: displayName, kind: kind, contentType: values.contentType,
            typeDescription: TypeDescriptionResolver.shared.typeDescription(kind: kind, name: name, contentType: values.contentType), size: size,
            allocatedSize: values.totalFileAllocatedSize.map(Int64.init), dateCreated: values.creationDate,
            dateModified: values.contentModificationDate, dateAccessed: values.contentAccessDate, dateAdded: values.addedToDirectoryDate,
            flags: flags, tags: tags(of: url, fallback: values.tagNames ?? []), extra: extra
        )
    }

    /// The Finder tags with their colours from `com.apple.metadata:_kMDItemUserTags`
    /// ("Name\n6" strings). `tagNamesKey` alone is not used: prefetched in a listing it can
    /// miss tags written moments before (INSIGHTS), and it has no colours. Files without the
    /// attribute use the synthesized names (label-only files show their colour name).
    static func tags(of url: URL, fallback: [String]) -> [FinderTag] {
        guard let data = ExtendedAttributeReader.attribute(FinderTag.userTagsAttributeName, of: url) else {
            return fallback.map { FinderTag(name: $0) }
        }
        return FinderTag.tags(fromUserTagsAttribute: data)
    }

    /// The Finder label number of label-only files (SEARCH-G013), stored in `extra` (Core's
    /// ``PropertyKey/legacyFinderLabel``, which ExplorerFileSystem's bulk lister fills too).
    public static let legacyLabelKey = PropertyKey.legacyFinderLabel
}
