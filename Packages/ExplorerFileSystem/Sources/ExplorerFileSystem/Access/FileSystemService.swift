import Darwin
import ExplorerCore
import Foundation

/// The production ``FileSystemAccess`` (VIEWS-G275): every file-system call of view and model
/// code goes through it.
///
/// Each call runs on a private serial queue of the ``IOScheduler`` for the item's volume (never
/// on the cooperative pool or the main thread) with the dataless policy off: content reads of
/// `SF_DATALESS` files fail with ``ExplorerError/Kind/notDownloaded`` before any byte is read
/// (VIEWS-G274) unless the caller explicitly asks to materialize. The blocking building blocks
/// report calls from the main thread through ``BlockingCallGuard`` (a debugger stop in Debug
/// builds).
public final class FileSystemService: FileSystemAccess, Sendable {
    public let scheduler: IOScheduler
    public let lister: DirectoryLister
    public let factory: FileItemFactory
    public let pathInfo: PathInfo
    public let linkResolver: LinkResolver
    let detailsLoader: ItemDetailsLoader

    public init(scheduler: IOScheduler = .shared, factory: FileItemFactory = FileItemFactory(), pathInfo: PathInfo = PathInfo(),
                linkResolver: LinkResolver = LinkResolver(), lister: DirectoryLister? = nil) {
        self.scheduler = scheduler
        self.factory = factory
        self.pathInfo = pathInfo
        self.linkResolver = linkResolver
        self.lister = lister ?? DirectoryLister(scheduler: scheduler, factory: factory)
        detailsLoader = ItemDetailsLoader()
    }

    // MARK: DirectoryEnumerating

    public func enumerate(_ directory: URL, options: DirectoryEnumerationOptions) -> AsyncThrowingStream<[FileItem], any Error> {
        lister.enumerate(directory, options: options)
    }

    // MARK: FileSystemAccess

    public func item(at url: URL) async throws -> FileItem {
        let factory = factory
        return try await scheduler.run(.metadata, for: url) { try factory.item(at: url, details: []) }
    }

    /// One item with T2 details (visible rows, the details pane, Properties).
    public func item(at url: URL, details keys: ItemDetailKeys) async throws -> FileItem {
        let factory = factory
        return try await scheduler.run(.metadata, for: url) { try factory.item(at: url, details: keys) }
    }

    /// Loads T2 details for an item of a listing (VIEWS-G271: visible rows only). The network
    /// policy of the item's volume applies unless `forcesLocalOnlyKeys` is set.
    public func details(of item: FileItem, keys: ItemDetailKeys, forcesLocalOnlyKeys: Bool = false) async throws -> ItemDetails {
        let loader = detailsLoader
        return try await scheduler.run(.metadata, for: item.url) {
            let usesNetworkPolicy = FileItemFactory.volumeContext(forPath: POSIX.path(item.url)).usesNetworkPolicy
            return loader.details(for: item, keys: keys, usesNetworkPolicy: usesNetworkPolicy, forcesLocalOnlyKeys: forcesLocalOnlyKeys)
        }
    }

    public func extendedAttribute(_ name: String, of url: URL) async throws -> Data? {
        try await scheduler.run(.metadata, for: url) {
            BlockingCallGuard.check()
            return try ExtendedAttributes.value(name, atPath: POSIX.path(url))
        }
    }

    public func extendedAttributeNames(of url: URL) async throws -> [String] {
        try await scheduler.run(.metadata, for: url) {
            BlockingCallGuard.check()
            return try ExtendedAttributes.names(atPath: POSIX.path(url))
        }
    }

    public func readBytes(of url: URL, in range: Range<Int64>) async throws -> Data {
        try await readBytes(of: url, in: range, policy: .doNotMaterialize)
    }

    /// Reads bytes with an explicit dataless policy (``DatalessIOPolicy/materialize`` only for
    /// user-initiated opens, copies and Quick Look with its setting).
    public func readBytes(of url: URL, in range: Range<Int64>, policy: DatalessIOPolicy) async throws -> Data {
        try await scheduler.run(.metadata, for: url, policy: policy) {
            try Self.readBytesSynchronously(of: url, in: range, policy: policy)
        }
    }

    static func readBytesSynchronously(of url: URL, in range: Range<Int64>, policy: DatalessIOPolicy) throws(ExplorerError) -> Data {
        BlockingCallGuard.check()
        let path = POSIX.path(url)
        let info = try POSIX.stat(path)
        if refusesContentRead(bsdFlags: info.st_flags, policy: policy) {
            throw ExplorerError(.notDownloaded, url: url, itemName: FileNameCodec.display(url.lastPathComponent))
        }
        guard range.lowerBound >= 0, !range.isEmpty else { return Data() }
        let reader = try ArchiveFileReader(path: path)
        return try reader.read(at: UInt64(range.lowerBound), count: min(range.count, Int(Int32.max)))
    }

    /// Whether a content read of an item with these BSD flags is refused before any byte is
    /// read: dataless (`SF_DATALESS`) files are only read by callers that materialize them
    /// explicitly (VIEWS-G274).
    public static func refusesContentRead(bsdFlags: UInt32, policy: DatalessIOPolicy) -> Bool {
        bsdFlags & FileFlags.systemDataless != 0 && policy != .materialize
    }

    public func volumeInfo(for url: URL) async throws -> VolumeInfo {
        let pathInfo = pathInfo
        return try await scheduler.run(.metadata, for: url) { try pathInfo.volumeInfo(for: url) }
    }

    public func capacity(of url: URL) async throws -> VolumeCapacity {
        let pathInfo = pathInfo
        return try await scheduler.run(.metadata, for: url) { try pathInfo.capacity(of: url) }
    }

    public func watch(_ directory: URL) -> AsyncStream<DirectoryChangeSet> {
        DirectoryWatcher.watch(directory, lister: lister)
    }

    public func resolveAlias(at url: URL, allowsMounting: Bool) async throws -> URL {
        let resolver = linkResolver
        return try await scheduler.run(.metadata, for: url) { try resolver.resolveAliasForOpening(at: url, allowsMounting: allowsMounting) }
    }

    public func destinationOfSymbolicLink(at url: URL) async throws -> String {
        try await scheduler.run(.metadata, for: url) { try LinkResolver.destinationOfSymbolicLink(at: url) }
    }

    /// Whether `folder` is owned by a user other than the one MacExplorer runs as (DEV-162);
    /// `nil` when its owner cannot be read (``FolderOwnership/isOwnedByAnotherUser(_:userID:scheduler:)``
    /// on this service's scheduler).
    public func isOwnedByAnotherUser(_ folder: URL, userID: uid_t = geteuid()) async -> Bool? {
        await FolderOwnership.isOwnedByAnotherUser(folder, userID: userID, scheduler: scheduler)
    }
}
