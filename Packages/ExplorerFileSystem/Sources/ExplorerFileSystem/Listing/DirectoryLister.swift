import CoreServices
import Darwin
import ExplorerCore
import Foundation
import Synchronization

/// Fast directory enumeration (VIEW-205, VIEWS-G271, DEV-060, NAV-G026, DEV-074).
///
/// Listing uses `getattrlistbulk(2)` with a 256 KB buffer and the T0 attribute set only
/// (name, type, sizes, dates, flags, IDs, mode, owner, link count, FinderInfo, user access):
/// no per-item extended attributes, `readlink`, aliases or `.localized` reads, so a batch is
/// one round trip on SMB. Items stream in batches: the first holds at most
/// ``ListingOptions/firstBatchSize`` items (fast first paint), the following
/// ``ListingOptions/batchSize`` (§4.4). The work runs on the listing lane of the
/// ``IOScheduler`` (never on the cooperative pool) with the dataless policy off, and stops
/// promptly when the consumer cancels. A folder that is only in the cloud therefore fails with
/// `notDownloaded`; ``ListingOptions/loadsCloudOnlyFolder`` loads its listing first (DEV-067).
///
/// Special folders:
/// - A folder with read but without search permission (list-only, `dr--------`) is listed by
///   name through `opendir`/`readdir` (NAV-G026): items carry ``ItemFlags/unreadable`` and no
///   attributes, and the batch reports ``ListingBatch/isLimitedAccess``.
/// - File systems without `getattrlistbulk` fall back to `readdir` plus one `lstat` per item.
/// - Legacy iCloud stubs `.Name.icloud` are presented as the real item (DEV-074).
/// - On network and slow volumes the network policy applies (VIEWS-G273): no per-item reads at
///   all (symbolic link targets are not probed, stubs are not read).
public final class DirectoryLister: DirectoryEnumerating, Sendable {
    /// The scheduler whose listing lane runs the enumeration.
    public let scheduler: IOScheduler
    let factory: FileItemFactory
    let counters: ListingCounters?

    /// Creates a lister. `counters` records the system calls of each listing (tests of the
    /// VIEWS-G271 rules).
    public init(scheduler: IOScheduler = .shared, factory: FileItemFactory = FileItemFactory(), counters: ListingCounters? = nil) {
        self.scheduler = scheduler
        self.factory = factory
        self.counters = counters
    }

    // MARK: - Listing a folder

    /// Streams the items of `directory` in batches. The stream finishes after the batch with
    /// ``ListingBatch/isFinal`` set, or throws an ``ExplorerError`` (access denied, not found,
    /// privacy denied, not downloaded).
    public func list(_ directory: URL, options: ListingOptions = ListingOptions()) -> AsyncThrowingStream<ListingBatch, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: ListingBatch.self, throwing: (any Error).self)
        let cancelled = CancellationFlag()
        continuation.onTermination = { _ in cancelled.cancel() }
        let path = Location.normalizedPath(POSIX.path(directory))
        scheduler.perform(.listing, for: directory, policy: .doNotMaterialize) { [self] in
            do {
                try self.listSynchronously(path: path, options: options, cancelled: cancelled) { batch in
                    continuation.yield(batch)
                }
                continuation.finish()
            } catch {
                guard options.loadsCloudOnlyFolder, (error as? ExplorerError)?.kind == .notDownloaded else { return continuation.finish(throwing: error) }
                self.listCloudOnlyFolder(directory, path: path, options: options, cancelled: cancelled, continuation: continuation)
            }
        }
        return stream
    }

    /// Lists a folder that is only in the cloud: the provider delivers its entries first, on a
    /// lane of its own because that can take long. The files in it stay in the cloud, and
    /// everything after the entries arrived runs with the policy off again.
    private func listCloudOnlyFolder(_ directory: URL, path: String, options: ListingOptions, cancelled: CancellationFlag,
                                     continuation: AsyncThrowingStream<ListingBatch, any Error>.Continuation) {
        scheduler.perform(.cloudListing, for: directory, policy: .doNotMaterialize) { [self] in
            guard !cancelled.isCancelled else { return continuation.finish() }
            do {
                try Self.loadCloudOnlyEntries(path: path)
                try self.listSynchronously(path: path, options: options, cancelled: cancelled) { batch in
                    continuation.yield(batch)
                }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
    }

    /// Reads the names in a folder with the dataless policy on, which makes the provider deliver
    /// the listing of the folder (and of cloud-only folders on the way to it).
    static func loadCloudOnlyEntries(path: String) throws(ExplorerError) {
        try withIOPolicy(.materialize) { () throws(ExplorerError) -> Void in _ = try POSIX.directoryEntries(path) }
    }

    /// Lists a folder completely (convenience for small folders, tests and single refreshes).
    public func items(in directory: URL, options: ListingOptions = ListingOptions()) async throws -> [FileItem] {
        var items: [FileItem] = []
        for try await batch in list(directory, options: options) { items += batch.items }
        try Task.checkCancellation()
        return items
    }

    /// The synchronous listing loop (runs on a scheduler queue).
    func listSynchronously(path: String, options: ListingOptions, cancelled: CancellationFlag,
                           deliver: @escaping (ListingBatch) -> Void) throws(ExplorerError) {
        BlockingCallGuard.check()
        // Taken before anything is read: a content watch started after the listing replays the
        // changes since this point (``ListingBatch/eventAnchor``).
        let anchor = FSEventsGetCurrentEventId()
        let facts = try? VolumeClassifier.mountFacts(forPath: path)
        counters?.record(.statfs)
        let usesNetworkPolicy = options.volumePolicy.usesNetworkPolicy(facts: facts)
        let volume = FileItemFactory.VolumeContext(
            isReadOnly: (facts?.isReadOnly ?? false) && facts?.mountPoint != "/", usesNetworkPolicy: usesNetworkPolicy
        )
        let folderRecord = try? AttributeList.record(atPath: path)
        counters?.record(.getattrlist)
        if let folderRecord, !folderRecord.isDirectory, !folderRecord.isSymbolicLink {
            throw ExplorerError.posix(ENOTDIR, url: URL(filePath: path))
        }
        let access = folderRecord?.userAccess.map(FolderAccessClass.classify(userAccess:))
        var batcher = Batcher(options: options, access: access, usesNetworkPolicy: usesNetworkPolicy, eventAnchor: anchor, deliver: deliver)

        let descriptor = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        counters?.record(.open)
        guard descriptor >= 0 else {
            let code = errno
            throw Self.listingError(code, path: path)
        }
        defer { close(descriptor) }

        var context = RecordContext(path: path, volume: volume, options: options)
        let result = Self.bulkRead(descriptor: descriptor, bufferSize: options.bufferSize, cancelled: cancelled, counters: counters) { record in
            if let item = makeItem(record, context: &context) { batcher.add(item) }
        }
        switch result {
        case .completed:
            break
        case .cancelled:
            return
        case .failed(let code) where code == EACCES && batcher.deliveredCount == 0 && POSIX.access(path, R_OK):
            // Read without search permission: names only (NAV-G026).
            try listNamesOnly(path: path, options: options, cancelled: cancelled, batcher: &batcher)
            return
        case .failed(let code) where (code == ENOTSUP || code == EINVAL) && batcher.deliveredCount == 0:
            try listWithStat(path: path, context: &context, cancelled: cancelled, batcher: &batcher)
        case .failed(let code):
            throw Self.listingError(code, path: path)
        }
        batcher.finish(appending: context.pendingPlaceholders(factory: factory, counters: counters))
    }

    private func makeItem(_ record: AttributeRecord, context: inout RecordContext) -> FileItem? {
        if record.error != 0, record.objectType == .none {
            // The entry could not be read; show it with a generic kind.
            return factory.makeLimitedItem(name: record.name, directoryType: UInt8(DT_UNKNOWN), parentPath: context.path)
        }
        if context.options.presentsLegacyCloudPlaceholders, LegacyCloudPlaceholder.isStubName(record.name), record.objectType == .regular {
            context.placeholderRecords.append(record)
            return nil
        }
        context.realNames.insert(record.name)
        let item = factory.makeItem(
            from: record, parentPath: context.path, volume: context.volume, extraProperties: context.options.extraProperties,
            resolvesLinkTargetKinds: context.options.resolvesLinkTargetKinds && !context.volume.usesNetworkPolicy
        )
        if item.kind == .symlink, context.options.resolvesLinkTargetKinds, !context.volume.usesNetworkPolicy { counters?.record(.stat) }
        if !context.options.includesHiddenItems, ProtectedItems.isHidden(item) { return nil }
        return item
    }

    private func listNamesOnly(path: String, options: ListingOptions, cancelled: CancellationFlag, batcher: inout Batcher) throws(ExplorerError) {
        batcher.isLimitedAccess = true
        let entries = try POSIX.directoryEntries(path)
        counters?.record(.readdir)
        for entry in entries {
            if cancelled.isCancelled { return }
            let item = factory.makeLimitedItem(name: entry.name, directoryType: entry.type, parentPath: path)
            if !options.includesHiddenItems, ProtectedItems.isHidden(item) { continue }
            batcher.add(item)
        }
        batcher.finish(appending: [])
    }

    private func listWithStat(path: String, context: inout RecordContext, cancelled: CancellationFlag, batcher: inout Batcher) throws(ExplorerError) {
        let entries = try POSIX.directoryEntries(path)
        counters?.record(.readdir)
        for entry in entries {
            if cancelled.isCancelled { return }
            let childPath = POSIX.child(path, entry.name)
            var info = Darwin.stat()
            counters?.record(.stat)
            guard systemLstat(childPath, &info) == 0 else {
                batcher.add(factory.makeLimitedItem(name: entry.name, directoryType: entry.type, parentPath: path))
                continue
            }
            let record = AttributeRecord(name: entry.name, stat: info, userAccess: FileItemFactory.userAccess(atPath: childPath))
            if let item = makeItem(record, context: &context) { batcher.add(item) }
        }
    }

    static func listingError(_ code: Int32, path: String) -> ExplorerError {
        let context: ExplorerError.MappingContext = code == EPERM ? .privacyProtectedLocation : .fileSystem
        return ExplorerError.posix(code, url: URL(filePath: path), itemName: FileNameCodec.display(POSIX.lastComponent(path)), context: context)
    }

    // MARK: - Bulk reads

    enum BulkResult {
        case completed
        case cancelled
        case failed(Int32)
    }

    /// Reads every entry of an open directory with `getattrlistbulk`.
    static func bulkRead(descriptor: Int32, bufferSize: Int, request: attrlist = AttributeList.listingRequest(bulk: true),
                         options: UInt64 = 0, cancelled: CancellationFlag, counters: ListingCounters?, _ handle: (AttributeRecord) -> Void) -> BulkResult {
        var list = request
        let size = max(16 * 1024, bufferSize)
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        defer { buffer.deallocate() }
        while true {
            if cancelled.isCancelled { return .cancelled }
            let count = getattrlistbulk(descriptor, &list, buffer, size, options)
            counters?.record(.getattrlistbulk)
            if count < 0 {
                let code = errno
                if code == EINTR { continue }
                return .failed(code)
            }
            if count == 0 { return .completed }
            var offset = 0
            for _ in 0..<Int(count) {
                guard offset + 4 <= size else { break }
                let length = Int(buffer.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
                guard length > 0, offset + length <= size else { break }
                let entry = UnsafeRawBufferPointer(start: buffer + offset, count: length)
                let record = AttributeList.parse(entry: entry)
                if !record.name.isEmpty { handle(record) }
                offset += length
            }
        }
    }

    // MARK: - Recursive enumeration (DirectoryEnumerating)

    /// Streams the items of `directory` (recursively when requested) for the search crawler
    /// (SRCH-011, SRCH-033). T0 data only; links and aliases are never followed; each item is
    /// reported once (device + file ID); unreadable subfolders are skipped; dataless folders
    /// are not entered.
    public func enumerate(_ directory: URL, options: DirectoryEnumerationOptions) -> AsyncThrowingStream<[FileItem], any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: [FileItem].self, throwing: (any Error).self)
        let cancelled = CancellationFlag()
        continuation.onTermination = { _ in cancelled.cancel() }
        let root = Location.normalizedPath(POSIX.path(directory))
        scheduler.perform(.listing, for: directory, policy: .doNotMaterialize) { [self] in
            do {
                try self.enumerateSynchronously(root: root, options: options, cancelled: cancelled) { continuation.yield($0) }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        return stream
    }

    func enumerateSynchronously(root: String, options: DirectoryEnumerationOptions, cancelled: CancellationFlag,
                                deliver: ([FileItem]) -> Void) throws(ExplorerError) {
        BlockingCallGuard.check()
        let listing = ListingOptions(includesHiddenItems: options.includesHiddenItems, firstBatchSize: options.firstBatchSize,
                                     batchSize: options.batchSize, resolvesLinkTargetKinds: false)
        let rootDevice = (try? POSIX.lstat(root))?.st_dev
        var seen = Set<FileIdentity>()
        var pending = [root]
        var buffer: [FileItem] = []
        var delivered = 0
        func flush(force: Bool) {
            let limit = delivered == 0 ? options.firstBatchSize : options.batchSize
            while buffer.count >= limit || force && !buffer.isEmpty {
                let chunk = Array(buffer.prefix(limit))
                buffer.removeFirst(chunk.count)
                delivered += 1
                deliver(chunk)
            }
        }
        var isRoot = true
        while let folder = pending.popLast() {
            if cancelled.isCancelled { return }
            var children: [(item: FileItem, device: Int32?)] = []
            do {
                try listFolderRecords(path: folder, options: listing, includesTags: options.includesTags, cancelled: cancelled) { item, device, fileID in
                    if let device, let fileID, !seen.insert(FileIdentity(device: device, inode: fileID)).inserted { return }
                    children.append((item, device))
                }
            } catch {
                if isRoot { throw error }
                Log.fs.debug("Skipping unreadable folder \(folder, privacy: .private): \(error.kind.classID, privacy: .public)")
                isRoot = false
                continue
            }
            isRoot = false
            for child in children {
                buffer.append(child.item)
                guard options.isRecursive else { continue }
                let item = child.item
                guard item.kind == .folder || item.kind == .package && options.descendsIntoPackages || item.kind == .volume && options.crossesMountPoints else {
                    continue
                }
                let childPath = POSIX.path(item.url)
                if options.excludedPaths.contains(where: { Location.path(childPath, isInside: $0) }) { continue }
                if item.flags.contains(.dataless) { continue }
                if !options.crossesMountPoints, let rootDevice, let device = child.device, device != rootDevice { continue }
                pending.append(Location.normalizedPath(childPath))
            }
            flush(force: false)
        }
        flush(force: true)
    }

    /// Lists the records of one folder for the crawler: the item plus its device and file ID;
    /// with `includesTags` also its Finder tags (``DirectoryEnumerationOptions/includesTags``).
    private func listFolderRecords(path: String, options: ListingOptions, includesTags: Bool, cancelled: CancellationFlag,
                                   handle: (FileItem, Int32?, UInt64?) -> Void) throws(ExplorerError) {
        let facts = try? VolumeClassifier.mountFacts(forPath: path)
        let volume = FileItemFactory.VolumeContext(isReadOnly: (facts?.isReadOnly ?? false) && facts?.mountPoint != "/",
                                                   usesNetworkPolicy: facts?.usesNetworkPolicy ?? false)
        let descriptor = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard descriptor >= 0 else { throw Self.listingError(errno, path: path) }
        defer { close(descriptor) }
        let result = Self.bulkRead(descriptor: descriptor, bufferSize: options.bufferSize, cancelled: cancelled, counters: counters) { record in
            guard record.error == 0 || record.objectType != .none else { return }
            var item = factory.makeItem(from: record, parentPath: path, volume: volume, extraProperties: [], resolvesLinkTargetKinds: false)
            if !options.includesHiddenItems, ProtectedItems.isHidden(item) { return }
            if includesTags {
                counters?.record(.getxattr)
                Self.addTags(to: &item, colorLabel: record.finderInfo?.colorLabel ?? 0)
            }
            handle(item, record.deviceID, record.fileID)
        }
        switch result {
        case .completed, .cancelled: return
        case .failed(let code): throw Self.listingError(code, path: path)
        }
    }
}

extension DirectoryLister {
    /// Fills the Finder tags of a listed item from `_kMDItemUserTags` (names and colours, never
    /// the colourless `tagNamesKey`); a file with a Finder label but without the attribute gets
    /// the label number in `extra[.legacyFinderLabel]` (SEARCH-G013). Blocking: one `getxattr`.
    static func addTags(to item: inout FileItem, colorLabel: Int) {
        let path = POSIX.path(item.url)
        if let data = try? ExtendedAttributes.value(TagReader.attributeName, atPath: path) {
            item.tags = TagReader.parse(data)
        } else if colorLabel > 0 {
            item.extra[.legacyFinderLabel] = .integer(Int64(colorLabel))
        }
    }
}

/// Options of ``DirectoryLister/list(_:options:)``.
public struct ListingOptions: Sendable, Hashable {
    /// Which loading policy applies.
    public enum VolumePolicy: String, Sendable, Hashable {
        /// From the volume's type (network and slow volumes use the network policy).
        case automatic
        /// Force the local policy.
        case local
        /// Force the network policy (tests, user override).
        case network

        func usesNetworkPolicy(facts: VolumeClassifier.MountFacts?) -> Bool {
            switch self {
            case .automatic: facts?.usesNetworkPolicy ?? false
            case .local: false
            case .network: true
            }
        }
    }

    /// Report hidden items (dot files, `UF_HIDDEN`, metadata files).
    public var includesHiddenItems: Bool
    /// The size of the first batch (fast first paint) and of the following ones (§4.4).
    public var firstBatchSize: Int
    public var batchSize: Int
    /// T0 properties copied into ``FileItem/extra`` because their columns are visible
    /// (``FileItemFactory/listingExtraProperties``; DEV-060: only visible columns).
    public var extraProperties: Set<PropertyKey>
    /// Whether symbolic links get one `stat` each so links to folders sort with folders
    /// (VIEW-044; local volumes only).
    public var resolvesLinkTargetKinds: Bool
    /// Present legacy iCloud stubs as the real items (DEV-074; local volumes only).
    public var presentsLegacyCloudPlaceholders: Bool
    public var volumePolicy: VolumePolicy
    /// The `getattrlistbulk` buffer size.
    public var bufferSize: Int
    /// The user opened or expanded this folder: when it is only in the cloud, the provider
    /// delivers its listing (never the contents of its files, DEV-067). Off for everything that
    /// runs by itself (probes, searches, sizes, background tabs): such a listing fails with
    /// `notDownloaded`.
    public var loadsCloudOnlyFolder: Bool

    public init(
        includesHiddenItems: Bool = true, firstBatchSize: Int = 500, batchSize: Int = 2_000, extraProperties: Set<PropertyKey> = [],
        resolvesLinkTargetKinds: Bool = true, presentsLegacyCloudPlaceholders: Bool = true, volumePolicy: VolumePolicy = .automatic,
        bufferSize: Int = 256 * 1024, loadsCloudOnlyFolder: Bool = false
    ) {
        self.includesHiddenItems = includesHiddenItems
        self.firstBatchSize = max(1, firstBatchSize)
        self.batchSize = max(1, batchSize)
        self.extraProperties = extraProperties
        self.resolvesLinkTargetKinds = resolvesLinkTargetKinds
        self.presentsLegacyCloudPlaceholders = presentsLegacyCloudPlaceholders
        self.volumePolicy = volumePolicy
        self.bufferSize = bufferSize
        self.loadsCloudOnlyFolder = loadsCloudOnlyFolder
    }
}

/// One batch of a listing.
public struct ListingBatch: Sendable {
    public var items: [FileItem]
    /// The first batch (the model paints it immediately).
    public var isFirstBatch: Bool
    /// The last batch: the listing is complete.
    public var isFinal: Bool
    /// The access class of the listed folder for the current user (NAV-G020).
    public var accessClass: FolderAccessClass?
    /// The folder is list-only: names without attributes (NAV-G026, "Limited access").
    public var isLimitedAccess: Bool
    /// The network and slow-volume policy applied (DEV-060: "Loading…" while batches arrive).
    public var usesNetworkPolicy: Bool
    /// The FSEvents event ID taken before the folder was read. Pass it to
    /// ``DirectoryWatchHub/watchContents(of:tier:since:)`` when the content watch starts after
    /// the listing, so changes made in between are delivered. `nil` for listings without one.
    public var eventAnchor: UInt64?

    public init(items: [FileItem], isFirstBatch: Bool, isFinal: Bool, accessClass: FolderAccessClass?, isLimitedAccess: Bool,
                usesNetworkPolicy: Bool, eventAnchor: UInt64? = nil) {
        self.items = items
        self.isFirstBatch = isFirstBatch
        self.isFinal = isFinal
        self.accessClass = accessClass
        self.isLimitedAccess = isLimitedAccess
        self.usesNetworkPolicy = usesNetworkPolicy
        self.eventAnchor = eventAnchor
    }

    /// The status bar text of a list-only folder: "Limited access" / „Eingeschränkter Zugriff“.
    public static var limitedAccessText: String { loc("fs.access.limited") }
    /// The breadcrumb chevron text of a traverse-only folder: "Contents not visible" /
    /// „Inhalt nicht sichtbar“ (NAV-G024).
    public static var contentsNotVisibleText: String { loc("fs.access.contentsNotVisible") }
}

/// Counts the system calls of listings (VIEWS-G271 audit: no per-item T2 reads).
public final class ListingCounters: Sendable {
    /// The counted calls.
    public enum Call: String, Sendable, Hashable, CaseIterable {
        case statfs, getattrlist, open, getattrlistbulk, readdir, stat, stubRead
        /// One `getxattr` of the Finder tags (``DirectoryEnumerationOptions/includesTags``).
        case getxattr
    }

    private let counts = Mutex<[Call: Int]>([:])

    public init() {}

    func record(_ call: Call) {
        counts.withLock { $0[call, default: 0] += 1 }
    }

    /// The number of calls of one kind.
    public func count(_ call: Call) -> Int { counts.withLock { $0[call, default: 0] } }

    /// Every count.
    public var snapshot: [Call: Int] { counts.withLock { $0 } }
}

/// A thread-safe cancellation flag shared by a stream and its producer.
final class CancellationFlag: Sendable {
    private let state = Mutex(false)

    var isCancelled: Bool { state.withLock { $0 } }

    func cancel() { state.withLock { $0 = true } }
}

/// Splits the listing into batches (first ≤ firstBatchSize, then batchSize).
private struct Batcher {
    let options: ListingOptions
    let access: FolderAccessClass?
    let usesNetworkPolicy: Bool
    let eventAnchor: UInt64?
    let deliver: (ListingBatch) -> Void
    var buffer: [FileItem] = []
    var deliveredCount = 0
    var isLimitedAccess = false

    init(options: ListingOptions, access: FolderAccessClass?, usesNetworkPolicy: Bool, eventAnchor: UInt64?, deliver: @escaping (ListingBatch) -> Void) {
        self.options = options
        self.access = access
        self.usesNetworkPolicy = usesNetworkPolicy
        self.eventAnchor = eventAnchor
        self.deliver = deliver
        buffer.reserveCapacity(options.firstBatchSize)
    }

    mutating func add(_ item: FileItem) {
        buffer.append(item)
        let limit = deliveredCount == 0 ? options.firstBatchSize : options.batchSize
        if buffer.count >= limit { emit(isFinal: false) }
    }

    mutating func finish(appending items: [FileItem]) {
        for item in items { add(item) }
        emit(isFinal: true)
    }

    private mutating func emit(isFinal: Bool) {
        let batch = ListingBatch(items: buffer, isFirstBatch: deliveredCount == 0, isFinal: isFinal, accessClass: access,
                                 isLimitedAccess: isLimitedAccess, usesNetworkPolicy: usesNetworkPolicy, eventAnchor: eventAnchor)
        deliveredCount += 1
        buffer = []
        buffer.reserveCapacity(options.batchSize)
        deliver(batch)
    }
}

/// Per-listing state for legacy iCloud stubs.
private struct RecordContext {
    let path: String
    let volume: FileItemFactory.VolumeContext
    let options: ListingOptions
    var realNames = Set<String>()
    var placeholderRecords: [AttributeRecord] = []

    init(path: String, volume: FileItemFactory.VolumeContext, options: ListingOptions) {
        self.path = path
        self.volume = volume
        self.options = options
    }

    /// The presented items of stubs whose real item is not present (DEV-074).
    func pendingPlaceholders(factory: FileItemFactory, counters: ListingCounters?) -> [FileItem] {
        placeholderRecords.compactMap { record in
            guard let realName = LegacyCloudPlaceholder.realName(fromStubName: record.name), !realNames.contains(realName) else { return nil }
            let stub: LegacyCloudPlaceholder.Stub
            if volume.usesNetworkPolicy {
                stub = LegacyCloudPlaceholder.Stub(name: realName, size: nil, isDirectory: false)
            } else {
                counters?.record(.stubRead)
                stub = LegacyCloudPlaceholder.read(atPath: POSIX.child(path, record.name))
                    ?? LegacyCloudPlaceholder.Stub(name: realName, size: nil, isDirectory: false)
            }
            guard !realNames.contains(stub.name) else { return nil }
            let item = factory.makePlaceholderItem(stub: stub, stubRecord: record, parentPath: path)
            if !options.includesHiddenItems, ProtectedItems.isHidden(item) { return nil }
            return item
        }
    }
}
