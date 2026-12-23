import ExplorerCore
import ExplorerFileSystem
import ExplorerModel
import Foundation

/// A gate that holds a fake listing until it is opened (slow volumes, NAV-022, VIEW-202).
public nonisolated final class ListingGate: @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    /// A closed gate.
    public init() {}

    /// Opens the gate; waiting listings continue.
    public func open() {
        let resumed: [CheckedContinuation<Void, Never>] = lock.withLock {
            isOpen = true
            let list = waiters
            waiters = []
            return list
        }
        for waiter in resumed { waiter.resume() }
    }

    /// Waits until the gate is open.
    public func wait() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let proceed: Bool = lock.withLock {
                if isOpen { return true }
                waiters.append(continuation)
                return false
            }
            if proceed { continuation.resume() }
        }
    }
}

/// An in-memory file system for model tests (test-support API): it implements the listing,
/// stat, T2 details and access-class protocols of the model over a tree of ``FileItem``s, with
/// scriptable errors, held listings, volumes and call counters. Nothing touches the disk.
public nonisolated final class FakeFileSystem: FileSystemAccess, FolderListing, ItemDetailsLoading, FolderAccessChecking, @unchecked Sendable {
    // @unchecked: every access to the mutable state goes through `lock`.
    private let lock = NSLock()
    private var items: [String: FileItem] = [:]
    /// The paths of every folder's direct children (listings cost their folder, not the tree).
    private var childPaths: [String: Set<String>] = [:]
    private var listingErrors: [String: ExplorerError] = [:]
    private var itemErrors: [String: ExplorerError] = [:]
    private var gates: [String: ListingGate] = [:]
    private var volumes: [String: VolumeInfo] = [:]
    private var accessClasses: [String: FolderAccessClass] = [:]
    private var detailOverrides: [String: ItemDetails] = [:]
    private var xattrs: [String: [String: Data]] = [:]
    private var unreadable: Set<String> = []
    private var counters: [String: Int] = [:]
    private var listedFolders: [String] = []
    private var cloudOnlyFolders: Set<String> = []
    private var loadedCloudFolders: [String] = []
    private var nextEventID: UInt64 = 1_000
    private var listingAnchors: [String: UInt64] = [:]
    private var contents: [String: Data] = [:]
    private var volumeInfoGate: ListingGate?

    /// An empty file system with a local APFS volume at `/`.
    public init() {
        volumes["/"] = VolumeInfo(mountPoint: URL(filePath: "/", directoryHint: .isDirectory), name: "Macintosh HD", fileSystemType: "apfs",
                                  volumeUUID: "BOOT-UUID")
    }

    // MARK: Building the tree

    private static func path(_ url: URL) -> String { url.supportPath }

    /// Adds a folder (and its missing ancestors).
    @discardableResult
    public func addFolder(_ path: String, modified: Date? = nil, flags: ItemFlags = []) -> FileItem {
        let url = URL(filePath: path, directoryHint: .isDirectory)
        let item = FileItem(url: url, kind: .folder, typeDescription: "Folder", dateCreated: modified, dateModified: modified, flags: flags)
        add(item)
        return item
    }

    /// Adds a file.
    @discardableResult
    public func addFile(_ path: String, size: Int64 = 1_024, modified: Date? = nil, kind: ItemKind = .file, flags: ItemFlags = [],
                        typeDescription: String? = nil, tags: [FinderTag] = []) -> FileItem {
        let url = URL(filePath: path, directoryHint: .notDirectory)
        let description = typeDescription ?? (url.pathExtension.isEmpty ? "Document" : url.pathExtension.uppercased() + " file")
        var itemFlags = flags
        if url.lastPathComponent.hasPrefix(".") { itemFlags.insert(.hidden) }
        let item = FileItem(url: url, kind: kind, typeDescription: description, size: size, allocatedSize: size, dateCreated: modified,
                            dateModified: modified, flags: itemFlags, tags: tags)
        add(item)
        return item
    }

    /// Adds an item as it is (creating missing ancestor folders).
    public func add(_ item: FileItem) {
        let path = Self.path(item.url)
        lock.withLock { store(item, at: path) }
        let parent = (path as NSString).deletingLastPathComponent
        if parent != path, !parent.isEmpty, parent != "/", lock.withLock({ items[parent] == nil }) {
            addFolder(parent)
        }
    }

    /// Removes an item and its descendants.
    public func remove(_ path: String) {
        let normalized = Location.normalizedPath(path)
        lock.withLock {
            // The subtree through the children index (a removal costs the subtree, not the tree).
            var subtree: [String] = []
            var pending = [normalized]
            while let next = pending.popLast() {
                subtree.append(next)
                if let children = childPaths[next] { pending.append(contentsOf: children.filter { $0 != next }) }
            }
            for key in subtree { discard(at: key) }
        }
    }

    /// Stores an item and indexes it under its parent (call with `lock` held).
    private func store(_ item: FileItem, at path: String) {
        items[path] = item
        let parent = (path as NSString).deletingLastPathComponent
        if parent != path { childPaths[parent, default: []].insert(path) }
    }

    /// Removes the item at a path from the tree and its parent's index (call with `lock` held).
    private func discard(at path: String) {
        items[path] = nil
        let parent = (path as NSString).deletingLastPathComponent
        childPaths[parent]?.remove(path)
        if childPaths[parent]?.isEmpty == true { childPaths[parent] = nil }
    }

    /// The direct children of a folder (call with `lock` held).
    private func storedChildren(of parent: String) -> [FileItem] {
        (childPaths[parent] ?? []).compactMap { $0 == parent ? nil : items[$0] }
    }

    /// Renames or moves an item (its descendants follow).
    public func move(_ path: String, to newPath: String) {
        let old = Location.normalizedPath(path)
        let new = Location.normalizedPath(newPath)
        lock.withLock {
            var moved: [String: FileItem] = [:]
            for (key, item) in items where key == old || key.hasPrefix(old + "/") {
                let target = new + key.dropFirst(old.count)
                let url = URL(filePath: target, directoryHint: item.isFolderLike ? .isDirectory : .notDirectory)
                moved[target] = FileItem(url: url, kind: item.kind, contentType: item.contentType, typeDescription: item.typeDescription,
                                         size: item.size, allocatedSize: item.allocatedSize, dateCreated: item.dateCreated,
                                         dateModified: item.dateModified, flags: item.flags, tags: item.tags, cloudStatus: item.cloudStatus,
                                         linkTarget: item.linkTarget)
                discard(at: key)
            }
            for (key, item) in moved { store(item, at: key) }
        }
    }

    /// The item at a path.
    public func storedItem(_ path: String) -> FileItem? { lock.withLock { items[Location.normalizedPath(path)] } }

    /// The direct children of a folder, in name order.
    public func children(of folder: String) -> [FileItem] {
        let parent = Location.normalizedPath(folder)
        return lock.withLock { storedChildren(of: parent) }.sorted { $0.name < $1.name }
    }

    // MARK: Scripting

    /// Makes listing a folder fail.
    public func setListingError(_ error: ExplorerError?, for folder: String) {
        lock.withLock { listingErrors[Location.normalizedPath(folder)] = error }
    }

    /// Makes stat of an item fail.
    public func setItemError(_ error: ExplorerError?, for path: String) {
        lock.withLock { itemErrors[Location.normalizedPath(path)] = error }
    }

    /// Holds listings of a folder until the returned gate opens.
    @discardableResult
    public func holdListing(of folder: String) -> ListingGate {
        let gate = ListingGate()
        lock.withLock { gates[Location.normalizedPath(folder)] = gate }
        return gate
    }

    /// Stops holding listings of a folder.
    public func releaseHold(of folder: String) {
        let gate = lock.withLock { gates.removeValue(forKey: Location.normalizedPath(folder)) }
        gate?.open()
    }

    /// Holds every `volumeInfo(for:)` (a network volume whose `statfs` does not answer) until
    /// the returned gate opens.
    @discardableResult
    public func holdVolumeInfo() -> ListingGate {
        let gate = ListingGate()
        lock.withLock { volumeInfoGate = gate }
        return gate
    }

    /// Declares a volume at a mount point.
    public func setVolume(_ volume: VolumeInfo) {
        lock.withLock { volumes[Self.path(volume.mountPoint)] = volume }
    }

    /// Adds a folder that is only in the cloud (DEV-067): its listing fails with `notDownloaded`
    /// until one is requested with `ListingOptions.loadsCloudOnlyFolder`. Its children are added
    /// like any others.
    @discardableResult
    public func addCloudOnlyFolder(_ path: String) -> FileItem {
        let item = addFolder(path, flags: .dataless)
        lock.withLock { _ = cloudOnlyFolders.insert(Location.normalizedPath(path)) }
        return item
    }

    /// Whether a folder is still only in the cloud.
    public func isCloudOnly(_ folder: String) -> Bool { lock.withLock { cloudOnlyFolders.contains(Location.normalizedPath(folder)) } }

    /// The cloud-only folders whose listing was loaded, in order.
    public var loadedCloudFolderPaths: [String] { lock.withLock { loadedCloudFolders } }

    /// Sets the access class of a folder (drop boxes, NAV-G022).
    public func setAccessClass(_ accessClass: FolderAccessClass?, for folder: String) {
        lock.withLock { accessClasses[Location.normalizedPath(folder)] = accessClass }
    }

    /// Sets the T2 details returned for an item.
    public func setDetails(_ details: ItemDetails, for path: String) {
        lock.withLock { detailOverrides[Location.normalizedPath(path)] = details }
    }

    /// Sets an extended attribute.
    public func setExtendedAttribute(_ name: String, _ value: Data?, of path: String) {
        lock.withLock { xattrs[Location.normalizedPath(path), default: [:]][name] = value }
    }

    /// Sets the bytes ``readBytes(of:in:)`` returns for a file (default: `A`s).
    public func setContents(_ data: Data?, of path: String) {
        lock.withLock { contents[Location.normalizedPath(path)] = data }
    }

    /// Makes reading a file's bytes fail (Trash items without Full Disk Access).
    public func setUnreadable(_ unreadableFlag: Bool, path: String) {
        lock.withLock {
            if unreadableFlag { unreadable.insert(Location.normalizedPath(path)) } else { unreadable.remove(Location.normalizedPath(path)) }
        }
    }

    // MARK: Counters

    private func count(_ call: String) {
        lock.withLock { counters[call, default: 0] += 1 }
    }

    /// How often a call was made ("list", "item", "details", "volumeInfo" …).
    public func callCount(_ call: String) -> Int { lock.withLock { counters[call] ?? 0 } }

    /// The folders listed, in order.
    public var listedFolderPaths: [String] { lock.withLock { listedFolders } }

    /// The event anchor the latest listing of a folder carried (`ListingBatch.eventAnchor`).
    public func lastListingAnchor(of folder: String) -> UInt64? {
        lock.withLock { listingAnchors[Location.normalizedPath(folder)] }
    }

    /// Resets the counters.
    public func resetCounters() {
        lock.withLock {
            counters.removeAll()
            listedFolders.removeAll()
        }
    }

    // MARK: FolderListing

    public func list(_ directory: URL, options: ListingOptions) -> AsyncThrowingStream<ListingBatch, any Error> {
        let path = Self.path(directory)
        count("list")
        // The tree as it is now (copy-on-write: nothing is copied while the lock is held).
        let (gate, error, folderExists, accessClass, children, tree, volume, anchor): (ListingGate?, ExplorerError?, Bool, FolderAccessClass?, Set<String>, [String: FileItem], VolumeInfo?, UInt64) = lock.withLock {
            listedFolders.append(path)
            var error = listingErrors[path]
            if cloudOnlyFolders.contains(path) {
                if options.loadsCloudOnlyFolder, error == nil {
                    cloudOnlyFolders.remove(path)
                    loadedCloudFolders.append(path)
                    items[path]?.flags.remove(.dataless)
                } else if !options.loadsCloudOnlyFolder {
                    error = ExplorerError(.notDownloaded, url: directory)
                }
            }
            // Like FSEvents' current event ID taken before a real listing reads the folder.
            nextEventID += 1
            listingAnchors[path] = nextEventID
            return (gates[path], error, items[path] != nil || path == "/", accessClasses[path], childPaths[path] ?? [], items,
                    volumeLocked(for: path), nextEventID)
        }
        let networkPolicy = volume.map { $0.volumeClass.usesNetworkPolicy } ?? false
        return AsyncThrowingStream { continuation in
            // Like a real listing, the folder is read off the main actor (the items as they were
            // when the listing started).
            let task = Task.detached {
                let shown = children.compactMap { $0 == path ? nil : tree[$0] }.filter { options.includesHiddenItems || !$0.flags.contains(.hidden) }
                let names = shown.map(\.name)
                let sorted = shown.indices.sorted { names[$0] < names[$1] }.map { shown[$0] }
                if let gate { await gate.wait() }
                if Task.isCancelled {
                    continuation.finish(throwing: CancellationError())
                    return
                }
                if let error {
                    continuation.finish(throwing: error)
                    return
                }
                guard folderExists else {
                    continuation.finish(throwing: ExplorerError(.notFound, url: directory))
                    return
                }
                var index = 0
                var first = true
                repeat {
                    let size = first ? options.firstBatchSize : options.batchSize
                    let slice = Array(sorted[index..<min(sorted.count, index + size)])
                    index += slice.count
                    let isFinal = index >= sorted.count
                    continuation.yield(ListingBatch(items: slice, isFirstBatch: first, isFinal: isFinal, accessClass: accessClass,
                                                    isLimitedAccess: accessClass == .listOnly, usesNetworkPolicy: networkPolicy, eventAnchor: anchor))
                    first = false
                    await Task.yield()
                } while index < sorted.count
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: FileSystemAccess

    public func enumerate(_ directory: URL, options: DirectoryEnumerationOptions) -> AsyncThrowingStream<[FileItem], any Error> {
        let stream = list(directory, options: ListingOptions(includesHiddenItems: options.includesHiddenItems, firstBatchSize: options.firstBatchSize,
                                                              batchSize: options.batchSize))
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await batch in stream { continuation.yield(batch.items) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    public func item(at url: URL) async throws -> FileItem {
        count("item")
        let path = Self.path(url)
        let result: Result<FileItem, ExplorerError> = lock.withLock {
            if let error = itemErrors[path] { return .failure(error) }
            if path == "/" { return .success(FileItem(url: URL(filePath: "/", directoryHint: .isDirectory), kind: .folder)) }
            guard let item = items[path] else { return .failure(ExplorerError(.notFound, url: url)) }
            return .success(item)
        }
        return try result.get()
    }

    public func extendedAttribute(_ name: String, of url: URL) async throws -> Data? {
        count("xattr")
        return lock.withLock { xattrs[Self.path(url)]?[name] }
    }

    public func extendedAttributeNames(of url: URL) async throws -> [String] {
        lock.withLock { xattrs[Self.path(url)].map { Array($0.keys) } ?? [] }
    }

    public func readBytes(of url: URL, in range: Range<Int64>) async throws -> Data {
        count("readBytes")
        let path = Self.path(url)
        let blocked = lock.withLock { unreadable.contains(path) }
        if blocked { throw ExplorerError(.privacyDenied, url: url) }
        guard lock.withLock({ items[path] }) != nil else { throw ExplorerError(.notFound, url: url) }
        if let data = lock.withLock({ contents[path] }) {
            let lower = Int(min(max(range.lowerBound, 0), Int64(data.count)))
            let upper = Int(min(max(range.upperBound, Int64(lower)), Int64(data.count)))
            return data.subdata(in: lower..<upper)
        }
        return Data(repeating: 0x41, count: Int(max(0, min(range.count, 64))))
    }

    private func volumeLocked(for path: String) -> VolumeInfo? {
        let candidates = volumes.keys.filter { $0 == "/" || path == $0 || path.hasPrefix($0 + "/") }
        return candidates.max { $0.count < $1.count }.flatMap { volumes[$0] }
    }

    public func volumeInfo(for url: URL) async throws -> VolumeInfo {
        count("volumeInfo")
        if let gate = lock.withLock({ volumeInfoGate }) { await gate.wait() }
        let path = Self.path(url)
        guard let volume = lock.withLock({ volumeLocked(for: path) }) else { throw ExplorerError(.notFound, url: url) }
        return volume
    }

    public func capacity(of url: URL) async throws -> VolumeCapacity {
        VolumeCapacity(total: 500_000_000_000, available: 200_000_000_000)
    }

    public func watch(_ directory: URL) -> AsyncStream<DirectoryChangeSet> {
        AsyncStream { $0.finish() }
    }

    public func resolveAlias(at url: URL, allowsMounting: Bool) async throws -> URL {
        throw ExplorerError(.notFound, url: url)
    }

    public func destinationOfSymbolicLink(at url: URL) async throws -> String {
        guard let target = lock.withLock({ items[Self.path(url)]?.linkTarget }) else { throw ExplorerError(.notFound, url: url) }
        return target.path(percentEncoded: false)
    }

    // MARK: ItemDetailsLoading

    public func item(at url: URL, details keys: ItemDetailKeys) async throws -> FileItem {
        var item = try await item(at: url)
        if let details = lock.withLock({ detailOverrides[Self.path(url)] }) { details.apply(to: &item) }
        return item
    }

    public func details(of item: FileItem, keys: ItemDetailKeys) async throws -> ItemDetails {
        count("details")
        var details = lock.withLock { detailOverrides[Self.path(item.url)] } ?? ItemDetails()
        details.loadedKeys.formUnion(keys)
        return details
    }

    // MARK: FolderAccessChecking

    public func accessClass(of folder: URL) async -> FolderAccessClass? {
        count("accessClass")
        return lock.withLock { accessClasses[Self.path(folder)] } ?? .normal
    }
}
