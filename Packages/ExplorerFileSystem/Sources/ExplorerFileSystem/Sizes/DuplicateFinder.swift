import CryptoKit
import Darwin
import ExplorerCore
import Foundation
import Synchronization

/// One file of a group of duplicates.
public struct DuplicateFile: Sendable, Hashable, Identifiable {
    public var path: String
    /// The logical size (the same for the whole group).
    public var size: Int64
    /// What deleting this file alone frees: less than its size for APFS clones, 0 when another
    /// hard link keeps the contents.
    public var freeableSize: Int64
    public var dateCreated: Date?
    public var dateModified: Date?
    /// The file has further names (hard links) somewhere on the volume.
    public var hasHardLinks: Bool
    let identity: FileIdentity

    public var id: String { path }
    public var url: URL { URL(filePath: path, directoryHint: .notDirectory) }
    public var name: String { POSIX.lastComponent(path) }

    init(path: String, size: Int64, freeableSize: Int64, dateCreated: Date?, dateModified: Date?, hasHardLinks: Bool, identity: FileIdentity) {
        self.path = path
        self.size = size
        self.freeableSize = freeableSize
        self.dateCreated = dateCreated
        self.dateModified = dateModified
        self.hasHardLinks = hasHardLinks
        self.identity = identity
    }
}

/// Files with the same contents.
public struct DuplicateGroup: Sendable, Hashable, Identifiable {
    /// The SHA-256 digest of the contents.
    public var id: String
    /// The size of each file.
    public var fileSize: Int64
    /// The files; the first one is the suggestion to keep (``DuplicateFinder/keepOrder(_:_:downloads:)``).
    public var files: [DuplicateFile]

    /// What is freed when only the suggested file stays.
    public var reclaimableSize: Int64 { files.dropFirst().reduce(0) { $0 + $1.freeableSize } }

    public init(id: String, fileSize: Int64, files: [DuplicateFile]) {
        self.id = id
        self.fileSize = fileSize
        self.files = files
    }
}

/// The result of a duplicate search.
public struct DuplicateResult: Sendable, Hashable {
    /// The groups, the one with the most space to regain first.
    public var groups: [DuplicateGroup] = []
    /// Files that are only in the cloud; they were not compared.
    public var cloudOnlyFileCount = 0
    /// Files and folders that could not be read or changed during the search.
    public var skippedItemCount = 0

    public init() {}
}

/// What a duplicate search reports.
public enum DuplicateSearchEvent: Sendable {
    /// Collecting files; the number seen so far.
    case collecting(fileCount: Int)
    /// Comparing contents.
    case comparing(doneBytes: Int64, totalBytes: Int64)
    /// The search finished.
    case finished(DuplicateResult)
    /// The folder could not be read.
    case failed(ExplorerError)
}

/// What a duplicate search looks at.
public struct DuplicateSearchOptions: Sendable, Hashable {
    /// Smaller files are ignored.
    public var minimumSize: Int64
    /// Folders that are not searched, unless the searched folder is inside one of them.
    public var excludedPaths: [String]
    /// The Downloads folder: files there are not the suggestion to keep.
    public var downloadsPath: String?

    public init(minimumSize: Int64 = 100_000, excludedPaths: [String] = [], downloadsPath: String? = nil) {
        self.minimumSize = minimumSize
        self.excludedPaths = excludedPaths
        self.downloadsPath = downloadsPath
    }

    /// The defaults for a user: system folders, applications and the user's Library hold
    /// identical files on purpose and are left out.
    public static func standard(home: URL) -> DuplicateSearchOptions {
        let homePath = Location.normalizedPath(POSIX.path(home))
        return DuplicateSearchOptions(
            excludedPaths: ["/System", "/Library", "/usr", "/bin", "/sbin", "/private", "/opt", "/Applications", "/cores", "/dev", homePath + "/Library"],
            downloadsPath: homePath + "/Downloads"
        )
    }
}

/// Finds files with identical contents in a folder (DEV-208). It runs only when it is called.
///
/// Files are grouped by size, then by a digest of three small samples, then by the SHA-256
/// digest of the whole contents. Hard links to one file are one file, not duplicates. Cloud-only
/// files are never opened (and the dataless policy would refuse the download). Packages, hidden
/// folders and other volumes are not searched. A file that changes while it is read is left out.
public final class DuplicateFinder: Sendable {
    public let scheduler: IOScheduler
    let workerCount: Int
    let reportInterval: Duration
    let types: TypeDescriptions

    private static let sampleSize = 16 * 1024
    private static let chunkSize = 1 << 20

    public init(scheduler: IOScheduler = .shared, workerCount: Int = 4, reportInterval: Duration = .milliseconds(200),
                typeDescriptions: TypeDescriptions = .shared) {
        self.scheduler = scheduler
        self.workerCount = max(1, workerCount)
        self.reportInterval = reportInterval
        types = typeDescriptions
    }

    /// Searches `folder`. Ending the iteration cancels the search.
    public func search(_ folder: URL, options: DuplicateSearchOptions) -> AsyncStream<DuplicateSearchEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: DuplicateSearchEvent.self, bufferingPolicy: .bufferingNewest(8))
        let cancelled = CancellationFlag()
        let task = Task { [self] in
            do {
                let events: @Sendable (DuplicateSearchEvent) -> Void = { continuation.yield($0) }
                let collected = try await scheduler.run(.analysis, for: folder) { [self] in
                    try collect(Location.normalizedPath(POSIX.path(folder)), options: options, cancelled: cancelled, report: events)
                }
                let result = try await compare(collected, folder: folder, options: options, cancelled: cancelled, report: events)
                if !cancelled.isCancelled { continuation.yield(.finished(result)) }
            } catch let error as ExplorerError {
                continuation.yield(.failed(error))
            } catch {
                // Cancelled: the consumer is gone.
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in
            cancelled.cancel()
            task.cancel()
        }
        return stream
    }

    /// The files that are no longer what the search saw (changed, replaced, moved or deleted).
    /// Ask right before files are removed.
    public func changedFiles(among files: [DuplicateFile]) async -> Set<String> {
        guard let first = files.first else { return [] }
        let all = Set(files.map(\.path))
        return (try? await scheduler.run(.analysis, for: first.url) {
            BlockingCallGuard.check()
            return Set(files.filter { !Self.isUnchanged($0) }.map(\.path))
        }) ?? all
    }

    static func isUnchanged(_ file: DuplicateFile) -> Bool {
        guard let info = try? POSIX.lstat(file.path) else { return false }
        return matches(info, file)
    }

    private static func matches(_ info: stat, _ file: DuplicateFile) -> Bool {
        info.st_mode & S_IFMT == S_IFREG && info.st_size == file.size && info.st_ino == file.identity.inode
            && POSIX.date(info.st_mtimespec) == file.dateModified && info.st_flags & FileFlags.systemDataless == 0
    }

    // MARK: - The suggestion to keep

    /// Whether `lhs` is the better file to keep: outside Downloads, without "copy" or "(2)" in its
    /// name, with further hard links (deleting it frees nothing), older, with the shorter path.
    public static func keepOrder(_ lhs: DuplicateFile, _ rhs: DuplicateFile, downloads: String?) -> Bool {
        func penalty(_ file: DuplicateFile) -> Int {
            var value = 0
            if let downloads, Location.path(file.path, isInside: downloads) { value += 2 }
            if isCopyName(file.name) { value += 1 }
            return value
        }
        if lhs.hasHardLinks != rhs.hasHardLinks { return lhs.hasHardLinks }
        let left = penalty(lhs), right = penalty(rhs)
        if left != right { return left < right }
        let leftDate = lhs.dateCreated ?? .distantFuture, rightDate = rhs.dateCreated ?? .distantFuture
        if leftDate != rightDate { return leftDate < rightDate }
        if lhs.path.count != rhs.path.count { return lhs.path.count < rhs.path.count }
        return lhs.path < rhs.path
    }

    /// Whether a name looks like a copy made by the Finder, Windows or a browser.
    static func isCopyName(_ name: String) -> Bool {
        let stem = (name as NSString).deletingPathExtension
        let words = stem.lowercased().split { !$0.isLetter }
        if words.dropFirst().contains(where: { $0 == "copy" || $0 == "kopie" }) { return true }
        return stem.range(of: #"\(\d{1,3}\)$"#, options: .regularExpression) != nil
    }

    // MARK: - Collecting

    struct Collected: Sendable {
        var files: [DuplicateFile] = []
        var cloudOnlyFileCount = 0
        var skippedItemCount = 0
    }

    func collect(_ root: String, options: DuplicateSearchOptions, cancelled: CancellationFlag,
                 report: (DuplicateSearchEvent) -> Void) throws -> Collected {
        BlockingCallGuard.check()
        let excluded = Set(options.excludedPaths.filter { $0 != root && !Location.path(root, isInside: $0) })
        var collected = Collected()
        var seen: [FileIdentity: Bool] = [:]
        var pending = [root]
        var fileCount = 0
        var lastReport = ContinuousClock.now
        report(.collecting(fileCount: 0))
        while let folder = pending.popLast() {
            if cancelled.isCancelled { throw CancellationError() }
            let descriptor = open(folder, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard descriptor >= 0 else {
                let code = errno
                if folder == root { throw DirectoryLister.listingError(code, path: root) }
                if code != EDEADLK { collected.skippedItemCount += 1 }
                continue
            }
            let handle: (AttributeRecord) -> Void = { [types] record in
                let path = POSIX.child(folder, record.name)
                switch record.objectType {
                case .directory:
                    let isHidden = record.name.hasPrefix(".") || record.flags & FileFlags.userHidden != 0
                    let isPackage = record.finderInfo?.hasBundle == true || types.isPackageExtension((record.name as NSString).pathExtension)
                    let isLibrary = record.name == "Library" && POSIX.parent(folder) == "/Users"
                    guard !isHidden, !isPackage, !isLibrary, !record.isMountPoint, !record.isDataless, !excluded.contains(path) else { return }
                    pending.append(path)
                case .regular:
                    fileCount += 1
                    guard let size = record.totalSize, size >= max(1, options.minimumSize) else { return }
                    if record.isDataless {
                        collected.cloudOnlyFileCount += 1
                        return
                    }
                    guard let device = record.deviceID, let fileID = record.fileID else { return }
                    let identity = FileIdentity(device: device, inode: fileID)
                    let hasLinks = (record.linkCount ?? 1) > 1
                    if hasLinks, seen.updateValue(true, forKey: identity) != nil { return }
                    let allocated = record.allocatedSize ?? size
                    let freeable = record.mayShareBlocks ? record.privateSize ?? allocated : allocated
                    collected.files.append(DuplicateFile(path: path, size: size, freeableSize: hasLinks ? 0 : max(0, freeable),
                                                         dateCreated: record.creationDate, dateModified: record.modificationDate,
                                                         hasHardLinks: hasLinks, identity: identity))
                default:
                    return
                }
            }
            var request = AttributeList.storageRequest()
            request.commonattr |= attrgroup_t(ATTR_CMN_CRTIME)
            var result = DirectoryLister.bulkRead(descriptor: descriptor, bufferSize: 128 * 1024, request: request,
                                                  options: UInt64(FSOPT_ATTR_CMN_EXTENDED), cancelled: cancelled, counters: nil, handle)
            if case .failed(let code) = result, code == EINVAL || code == ENOTSUP {
                request.forkattr = 0
                lseek(descriptor, 0, SEEK_SET)
                result = DirectoryLister.bulkRead(descriptor: descriptor, bufferSize: 128 * 1024, request: request, cancelled: cancelled,
                                                  counters: nil, handle)
            }
            close(descriptor)
            if case .failed(let code) = result {
                if folder == root { throw DirectoryLister.listingError(code, path: root) }
                collected.skippedItemCount += 1
            }
            let now = ContinuousClock.now
            if now - lastReport >= reportInterval {
                lastReport = now
                report(.collecting(fileCount: fileCount))
            }
        }
        return collected
    }

    // MARK: - Comparing

    private enum Pass: Sendable { case samples, contents }

    private func compare(_ collected: Collected, folder: URL, options: DuplicateSearchOptions, cancelled: CancellationFlag,
                         report: @escaping @Sendable (DuplicateSearchEvent) -> Void) async throws -> DuplicateResult {
        var result = DuplicateResult()
        result.cloudOnlyFileCount = collected.cloudOnlyFileCount
        result.skippedItemCount = collected.skippedItemCount
        let bySize = Dictionary(grouping: collected.files, by: \.size).values.filter { $0.count > 1 }.flatMap { $0 }
        let samples = try await digests(of: bySize, pass: .samples, folder: folder, cancelled: cancelled) { _ in }
        result.skippedItemCount += bySize.count - samples.count
        let candidates = Self.groups(bySize, by: samples).flatMap(\.files)
        let total = candidates.reduce(Int64(0)) { $0 + $1.size }
        report(.comparing(doneBytes: 0, totalBytes: total))
        let progress = Mutex((done: Int64(0), last: ContinuousClock.now))
        let interval = reportInterval
        let contents = try await digests(of: candidates, pass: .contents, folder: folder, cancelled: cancelled) { bytes in
            let due = progress.withLock { progress -> Int64? in
                progress.done += bytes
                let now = ContinuousClock.now
                guard now - progress.last >= interval else { return nil }
                progress.last = now
                return progress.done
            }
            if let due { report(.comparing(doneBytes: min(due, total), totalBytes: total)) }
        }
        result.skippedItemCount += candidates.count - contents.count
        result.groups = Self.groups(candidates, by: contents)
            .map { group in
                var group = group
                group.files.sort { Self.keepOrder($0, $1, downloads: options.downloadsPath) }
                return group
            }
            .sorted { lhs, rhs in
                let left = lhs.reclaimableSize, right = rhs.reclaimableSize
                return left != right ? left > right : lhs.id < rhs.id
            }
        return result
    }

    private static func groups(_ files: [DuplicateFile], by digests: [String: String]) -> [DuplicateGroup] {
        struct Key: Hashable { let size: Int64, digest: String }
        var groups: [Key: [DuplicateFile]] = [:]
        for file in files {
            guard let digest = digests[file.path] else { continue }
            groups[Key(size: file.size, digest: digest), default: []].append(file)
        }
        return groups.filter { $0.value.count > 1 }.map { DuplicateGroup(id: $0.key.digest, fileSize: $0.key.size, files: $0.value) }
    }

    /// What the workers of ``digests(of:pass:folder:cancelled:advanced:)`` share. An object, because
    /// Swift 6.3 does not let the tasks of a group capture a local `Mutex`.
    private final class DigestWork: Sendable {
        let next = Mutex(0)
        let found = Mutex<[String: String]>([:])
    }

    /// The digests by path; files that cannot be read or changed are missing.
    private func digests(of files: [DuplicateFile], pass: Pass, folder: URL, cancelled: CancellationFlag,
                         advanced: @escaping @Sendable (Int64) -> Void) async throws -> [String: String] {
        guard !files.isEmpty else { return [:] }
        let work = DigestWork()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<min(workerCount, files.count) {
                group.addTask { [scheduler] in
                    try await scheduler.run(.analysis, for: folder) {
                        while !cancelled.isCancelled {
                            let index = work.next.withLock { next in
                                defer { next += 1 }
                                return next
                            }
                            guard index < files.count else { return }
                            let digest = Self.digest(of: files[index], pass: pass, cancelled: cancelled, advanced: advanced)
                            if let digest { work.found.withLock { $0[files[index].path] = digest } }
                        }
                        throw CancellationError()
                    }
                }
            }
            try await group.waitForAll()
        }
        return work.found.withLock { $0 }
    }

    private static func digest(of file: DuplicateFile, pass: Pass, cancelled: CancellationFlag, advanced: (Int64) -> Void) -> String? {
        BlockingCallGuard.check()
        let descriptor = open(file.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        // Large reads must not push the caches of other programs out of memory.
        _ = fcntl(descriptor, F_NOCACHE, 1)
        func isUnchanged() -> Bool {
            var info = stat()
            return fstat(descriptor, &info) == 0 && matches(info, file)
        }
        guard isUnchanged() else { return nil }
        var hasher = SHA256()
        let capacity = pass == .samples ? sampleSize : chunkSize
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: capacity, alignment: 16 * 1024)
        defer { buffer.deallocate() }
        /// Hashes up to `capacity` bytes at `offset`; `nil` on a read error, 0 at the end.
        func read(at offset: Int64) -> Int? {
            while true {
                let count = pread(descriptor, buffer, capacity, offset)
                if count < 0, errno == EINTR { continue }
                guard count >= 0 else { return nil }
                hasher.update(bufferPointer: UnsafeRawBufferPointer(start: buffer, count: count))
                return count
            }
        }
        switch pass {
        case .samples:
            for offset in [0, file.size / 2, max(0, file.size - Int64(capacity))] {
                guard read(at: offset) != nil else { return nil }
            }
        case .contents:
            var offset: Int64 = 0
            while true {
                if cancelled.isCancelled { return nil }
                guard let count = read(at: offset) else { return nil }
                if count == 0 { break }
                offset += Int64(count)
                advanced(Int64(count))
            }
            guard offset == file.size else { return nil }
        }
        guard isUnchanged() else { return nil }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
