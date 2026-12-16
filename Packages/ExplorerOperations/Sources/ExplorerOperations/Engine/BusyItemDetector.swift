import Darwin
import ExplorerCore
import Foundation
import Synchronization

// MARK: - Processes holding files

/// A process that has an item open.
public struct OpenFileProcess: Hashable, Sendable {
    public var pid: Int32
    public var name: String

    public init(pid: Int32, name: String) {
        self.pid = pid
        self.name = name
    }
}

/// Finds the processes that hold files open (OPS-067, OPS-G016, OPS-G017). Blocking.
public protocol OpenFileInspecting: Sendable {
    /// Processes with `url` (or, for a folder or package, anything inside it) open.
    func processesUsing(_ url: URL) -> [OpenFileProcess]
    /// Processes with `url` open for writing.
    func processesWriting(_ url: URL) -> [OpenFileProcess]
}

/// libproc: `proc_listpidspath`, then `PROC_PIDLISTFDS` + `PROC_PIDFDVNODEPATHINFO` checking
/// `FWRITE`. Other users' processes return `EPERM` and are ignored. The own process is never
/// reported.
public struct LibprocOpenFileInspector: OpenFileInspecting {
    public init() {}

    public func processesUsing(_ url: URL) -> [OpenFileProcess] {
        pids(using: url.path).map { OpenFileProcess(pid: $0, name: Self.name(of: $0)) }
    }

    public func processesWriting(_ url: URL) -> [OpenFileProcess] {
        let path = url.standardizedFileURL.path
        return pids(using: path).filter { Self.isWriting(pid: $0, path: path) }.map { OpenFileProcess(pid: $0, name: Self.name(of: $0)) }
    }

    private func pids(using path: String) -> [pid_t] {
        var buffer = [pid_t](repeating: 0, count: 256)
        let bytes = buffer.withUnsafeMutableBytes { raw in
            proc_listpidspath(UInt32(PROC_ALL_PIDS), 0, path, UInt32(PROC_LISTPIDSPATH_EXCLUDE_EVTONLY), raw.baseAddress, Int32(raw.count))
        }
        guard bytes > 0 else { return [] }
        let count = Int(bytes) / MemoryLayout<pid_t>.size
        let own = getpid()
        return Array(Set(buffer.prefix(count).filter { $0 > 0 && $0 != own })).sorted()
    }

    static func name(of pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 256)
        let length = proc_name(pid, &buffer, UInt32(buffer.count))
        return length > 0 ? stringFromCBuffer(buffer) : "\(pid)"
    }

    static func isWriting(pid: pid_t, path: String) -> Bool {
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return false }
        let count = Int(size) / MemoryLayout<proc_fdinfo>.stride
        var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: count)
        let read = descriptors.withUnsafeMutableBytes { proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count)) }
        guard read > 0 else { return false }
        for descriptor in descriptors.prefix(Int(read) / MemoryLayout<proc_fdinfo>.stride) where descriptor.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) {
            var info = vnode_fdinfowithpath()
            let infoSize = proc_pidfdinfo(pid, descriptor.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, Int32(MemoryLayout<vnode_fdinfowithpath>.size))
            guard infoSize > 0 else { continue }
            let openPath = withUnsafePointer(to: info.pvip.vip_path) { pointer in
                pointer.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
            }
            if openPath == path, info.pfi.fi_openflags & UInt32(fileWriteFlag) != 0 { return true }
        }
        return false
    }

    /// `FWRITE` of `<sys/fcntl.h>`.
    static let fileWriteFlag: Int32 = 0x0002
}

// MARK: - Published progress

/// Finds items for which some process published a file `Progress` (a download or copy in
/// progress, OPS-G016). Blocking.
public protocol PublishedProgressProbing: Sendable {
    /// The subset of `urls` with a published progress right now.
    func itemsWithPublishedProgress(_ urls: [URL]) -> Set<URL>
}

/// `Progress.addSubscriber(forFileURL:withPublishingHandler:)` on each source; published
/// progresses are reported to the handler shortly after subscribing.
public struct SystemPublishedProgressProbe: PublishedProgressProbing {
    /// How long to collect announcements.
    public var collectionTime: Duration

    public init(collectionTime: Duration = .milliseconds(300)) {
        self.collectionTime = collectionTime
    }

    public func itemsWithPublishedProgress(_ urls: [URL]) -> Set<URL> {
        guard !urls.isEmpty else { return [] }
        let found = Mutex<Set<URL>>([])
        var subscribers: [Any] = []
        for url in urls {
            let key = url.standardizedFileURL
            let subscriber = Progress.addSubscriber(forFileURL: key) { progress in
                if !progress.isFinished, !progress.isCancelled { _ = found.withLock { $0.insert(key) } }
                return nil
            }
            subscribers.append(subscriber)
        }
        blockingSleep(collectionTime, isCancelled: { false })
        for subscriber in subscribers { Progress.removeSubscriber(subscriber) }
        return found.withLock { $0 }
    }
}

// MARK: - Detector

/// Why a source counts as busy (OPS-G016).
public enum BusyReason: Hashable, Sendable {
    /// A Safari `.download` package.
    case safariDownload
    /// A partial download of another browser or tool (`.crdownload`, `.part`, `.partial` …).
    case partialDownload
    /// An Office owner file or LibreOffice lock file next to the document.
    case documentLockFile
    /// A published `Progress` (a download or copy in progress).
    case publishedProgress
    /// iCloud or a File Provider is downloading it.
    case cloudDownloading
    /// Finder's busy markers (OPS-G013).
    case finderBusyMarker
    /// Another process has it open for writing.
    case openForWriting(application: String)
}

/// A busy source.
public struct BusyItem: Hashable, Sendable {
    public var url: URL
    public var reason: BusyReason

    public init(url: URL, reason: BusyReason) {
        self.url = url
        self.reason = reason
    }
}

/// Pre-flight detection of sources that another app is still writing (OPS-G016) and of
/// databases and libraries that are open (OPS-G017).
public struct BusyItemDetector: Sendable {
    /// Extensions of partial downloads.
    public static let partialDownloadExtensions: Set<String> = ["crdownload", "partial", "opdownload", "!qb", "!ut"]
    /// Extensions of SQLite databases whose `-wal`/`-shm` siblings belong to them (OPS-G017).
    public static let databaseExtensions: Set<String> = ["sqlite", "sqlite3", "db", "store"]
    /// Packages that apps keep open (Photos and Music libraries, virtual machines, OPS-G017).
    public static let libraryPackageExtensions: Set<String> = ["photoslibrary", "musiclibrary", "pvm", "utm", "vmwarevm", "tvlibrary", "aplibrary"]
    /// Files modified this recently are checked for writers (OPS-G016).
    public static let recentModificationWindow: TimeInterval = 5

    public var openFiles: any OpenFileInspecting
    public var progressProbe: (any PublishedProgressProbing)?
    public var ubiquity: any UbiquityInfoProviding
    public var now: @Sendable () -> Date

    public init(
        openFiles: any OpenFileInspecting, progressProbe: (any PublishedProgressProbing)?, ubiquity: any UbiquityInfoProviding,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.openFiles = openFiles
        self.progressProbe = progressProbe
        self.ubiquity = ubiquity
        self.now = now
    }

    /// The busy sources among `urls`. Blocking.
    public func busyItems(_ urls: [URL]) -> [BusyItem] {
        var result: [BusyItem] = []
        var needsWriterCheck: [URL] = []
        for url in urls {
            if let reason = staticReason(for: url) {
                result.append(BusyItem(url: url, reason: reason))
                continue
            }
            if let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
               now().timeIntervalSince(modified) < Self.recentModificationWindow {
                needsWriterCheck.append(url)
            }
        }
        let busyURLs = Set(result.map(\.url))
        let remaining = urls.filter { !busyURLs.contains($0) }
        if let progressProbe {
            for url in progressProbe.itemsWithPublishedProgress(remaining).sorted(by: { $0.path < $1.path }) {
                result.append(BusyItem(url: url, reason: .publishedProgress))
            }
        }
        let reported = Set(result.map { $0.url.standardizedFileURL })
        for url in needsWriterCheck where !reported.contains(url.standardizedFileURL) {
            if let writer = openFiles.processesWriting(url).first {
                result.append(BusyItem(url: url, reason: .openForWriting(application: writer.name)))
            }
        }
        return result
    }

    /// The reason that needs no process inspection, if any.
    public func staticReason(for url: URL) -> BusyReason? {
        let name = url.lastPathComponent
        let lowerExtension = url.pathExtension.lowercased()
        if lowerExtension == "download" { return .safariDownload }
        if Self.partialDownloadExtensions.contains(lowerExtension) { return .partialDownload }
        let folder = url.deletingLastPathComponent()
        if lowerExtension == "part" {
            // Firefox: "file.zip.part" next to a 0-byte "file.zip".
            let final = folder.appending(component: String(name.dropLast(5))) // posix-name: derived POSIX name
            if let size = (try? final.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size == 0 { return .partialDownload }
        }
        let fileManager = FileManager.default
        let ownerCandidates = ["~$" + name, "~$" + String(name.dropFirst(2)), ".~lock." + name + "#"]
        for candidate in ownerCandidates where fileManager.fileExists(atPath: folder.appending(component: candidate).path) { // posix-name: derived POSIX name
            return .documentLockFile
        }
        if (try? url.resourceValues(forKeys: [.ubiquitousItemIsDownloadingKey]))?.ubiquitousItemIsDownloading == true {
            return .cloudDownloading
        }
        if Self.hasFinderBusyMarker(url) { return .finderBusyMarker }
        return nil
    }

    /// Finder's busy markers (OPS-G013): file type `'bzy '`…`'bzy?'`, type `'brok'` with creator
    /// `'MACS'`, the extended flag `kExtendedFlagObjectIsBusy`, or the magic busy creation date.
    public static func hasFinderBusyMarker(_ url: URL) -> Bool {
        var info = [UInt8](repeating: 0, count: 32)
        let size = getxattr(url.path, "com.apple.FinderInfo", &info, 32, 0, XATTR_NOFOLLOW)
        if size == 32 {
            let type = Array(info[0..<4])
            let creator = Array(info[4..<8])
            if type[0...2] == [0x62, 0x7A, 0x79] { return true }  // "bzy"
            if type == Array("brok".utf8), creator == Array("MACS".utf8) { return true }
            let extendedFlags = UInt16(info[24]) << 8 | UInt16(info[25])
            if extendedFlags & FinderInfoFlags.objectIsBusy != 0 { return true }
        }
        if let created = (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate,
           abs(created.timeIntervalSince(FinderInfoFlags.magicBusyCreationDate)) < 1 {
            return true
        }
        return false
    }

    /// Non-empty `-wal`/`-shm` siblings of an SQLite file (OPS-G017).
    public func databaseSiblings(of url: URL) -> [URL] {
        guard Self.databaseExtensions.contains(url.pathExtension.lowercased()) else { return [] }
        return ["-wal", "-shm"].compactMap { suffix in
            let sibling = url.deletingLastPathComponent().appending(component: url.lastPathComponent + suffix) // posix-name: derived POSIX name
            guard let size = (try? sibling.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > 0 else { return nil }
            return sibling
        }
    }

    /// The app that has a library package open (OPS-G017), if any.
    public func applicationUsingLibrary(_ url: URL) -> String? {
        guard Self.libraryPackageExtensions.contains(url.pathExtension.lowercased()) else { return nil }
        return openFiles.processesUsing(url).first?.name
    }

    /// The app writing `url`, if any (named in the source-changed dialog, OPS-G015).
    public func writingApplication(for url: URL) -> String? {
        openFiles.processesWriting(url).first?.name
    }

    /// "Wait and Copy": waits until no progress is published for the items and their size and
    /// modification date were stable for `stableFor` (OPS-G016). Blocking.
    public func waitUntilStable(_ urls: [URL], stableFor: Duration = .seconds(2), isCancelled: @escaping @Sendable () -> Bool) throws {
        var lastSnapshot: [URL: String] = [:]
        var stableSince = ContinuousClock.now
        while true {
            if isCancelled() { throw CancellationError() }
            var snapshot: [URL: String] = [:]
            for url in urls {
                let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .totalFileSizeKey])
                snapshot[url] = "\(values?.totalFileSize ?? values?.fileSize ?? -1)|\(values?.contentModificationDate?.timeIntervalSince1970 ?? 0)"
            }
            let published = progressProbe?.itemsWithPublishedProgress(urls) ?? []
            if snapshot != lastSnapshot || !published.isEmpty {
                lastSnapshot = snapshot
                stableSince = ContinuousClock.now
            } else if ContinuousClock.now - stableSince >= stableFor {
                return
            }
            guard blockingSleep(.milliseconds(250), isCancelled: isCancelled) else { throw CancellationError() }
        }
    }
}

/// Finder metadata constants (OPS-G013).
enum FinderInfoFlags {
    /// `kExtendedFlagObjectIsBusy`.
    static let objectIsBusy: UInt16 = 0x0080
    /// `kMagicBusyCreationDate`: 0x4F3AFDB0 seconds after 1904-01-01.
    static let magicBusyCreationDate = Date(timeIntervalSince1970: TimeInterval(0x4F3A_FDB0) - 2_082_844_800)
}
