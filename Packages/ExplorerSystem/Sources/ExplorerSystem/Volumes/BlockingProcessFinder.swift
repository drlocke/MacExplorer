import AppKit
import Darwin
import ExplorerCore
import Foundation

/// A process that keeps files open on a volume and so blocks its eject (DEV-014, DEV-048).
public struct BlockingProcess: Sendable, Hashable, Identifiable {
    /// The process identifier.
    public var pid: Int32
    /// The app name ("Preview") or the process name ("mdworker_shared").
    public var name: String
    /// The app's bundle identifier, when the process is an app.
    public var bundleIdentifier: String?
    /// The process is MacExplorer itself.
    public var isCurrentProcess: Bool
    /// Example paths the process holds open on the volume (at most a few).
    public var openPaths: [String]

    public var id: Int32 { pid }

    public init(pid: Int32, name: String, bundleIdentifier: String? = nil, isCurrentProcess: Bool = false, openPaths: [String] = []) {
        self.pid = pid
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.isCurrentProcess = isCurrentProcess
        self.openPaths = openPaths
    }

    /// "“Preview” is using it." (the lines of the busy alert, DEV-014).
    public var usageLine: String { loc("eject.busy.processLine \(name)") }
}

/// Finds the processes that hold files open on a volume.
public protocol BlockingProcessFinding: Sendable {
    /// The processes with open files, a current directory or mapped files on the volume at
    /// `mountPoint`, sorted by name.
    func processes(usingVolumeAt mountPoint: URL) async -> [BlockingProcess]
}

/// The production finder: libproc (`proc_listpids`, `PROC_PIDLISTFDS`,
/// `PROC_PIDFDVNODEPATHINFO`, `PROC_PIDVNODEPATHINFO`) over the processes the user may inspect,
/// with `lsof -Fpcn +f -- <mount>` through the process runner as fallback; app names from
/// `NSRunningApplication`.
public struct SystemBlockingProcessFinder: BlockingProcessFinding {
    /// Resolves a pid to an app name and bundle identifier (`nil` for non-app processes).
    public typealias ApplicationResolver = @Sendable (Int32) -> (name: String, bundleIdentifier: String?)?

    private let runner: any ProcessRunning
    private let resolveApplication: ApplicationResolver
    private let queue = DeviceWorkQueue(label: "de.macexplorer.system.libproc")

    public init(runner: any ProcessRunning, resolveApplication: @escaping ApplicationResolver = SystemBlockingProcessFinder.runningApplication) {
        self.runner = runner
        self.resolveApplication = resolveApplication
    }

    /// `NSRunningApplication(processIdentifier:)`.
    public static let runningApplication: ApplicationResolver = { pid in
        guard let app = NSRunningApplication(processIdentifier: pid), let name = app.localizedName else { return nil }
        return (name, app.bundleIdentifier)
    }

    public func processes(usingVolumeAt mountPoint: URL) async -> [BlockingProcess] {
        let path = DeviceSupport.normalizedPath(mountPoint)
        // The kernel reports real paths ("/private/var/…" where the URL says "/var/…").
        let (root, libproc) = await queue.perform { () -> (String, [Int32: Set<String>]) in
            let root = Self.realPath(path)
            return (root, Self.libprocScan(root: root))
        }
        var found = libproc
        if found.isEmpty {
            found = await lsofScan(root: root)
        }
        let current = getpid()
        return found.map { pid, paths in
            let app = resolveApplication(pid)
            return BlockingProcess(pid: pid, name: app?.name ?? Self.processName(pid) ?? String(pid), bundleIdentifier: app?.bundleIdentifier,
                                   isCurrentProcess: pid == current, openPaths: Array(paths.sorted().prefix(3)))
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The path with every symbolic link resolved (`realpath`), or the path itself when it
    /// cannot be resolved.
    static func realPath(_ path: String) -> String {
        guard let resolved = realpath(path, nil) else { return path }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    // MARK: libproc

    /// Every pid with an open vnode or its current directory under `root`, with the paths.
    static func libprocScan(root: String) -> [Int32: Set<String>] {
        let count = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
        guard count > 0 else { return [:] }
        var pids = [Int32](repeating: 0, count: Int(count) / MemoryLayout<Int32>.stride + 32)
        let filled = pids.withUnsafeMutableBytes { buffer in
            proc_listpids(UInt32(PROC_ALL_PIDS), 0, buffer.baseAddress, Int32(buffer.count))
        }
        guard filled > 0 else { return [:] }
        var result: [Int32: Set<String>] = [:]
        for pid in pids.prefix(Int(filled) / MemoryLayout<Int32>.stride) where pid > 0 {
            var paths = Set<String>()
            if let cwd = currentDirectory(of: pid), DeviceSupport.isPath(cwd, inside: root) { paths.insert(cwd) }
            for path in openVnodePaths(of: pid) where DeviceSupport.isPath(path, inside: root) { paths.insert(path) }
            if !paths.isEmpty { result[pid] = paths }
        }
        return result
    }

    private static func currentDirectory(of pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.stride)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = DeviceSupport.string(fixedCString: info.pvi_cdir.vip_path)
        return path.isEmpty ? nil : path
    }

    private static func openVnodePaths(of pid: Int32) -> [String] {
        let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard bytes > 0 else { return [] }
        let capacity = Int(bytes) / MemoryLayout<proc_fdinfo>.stride + 16
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: capacity)
        let used = fds.withUnsafeMutableBytes { buffer in
            proc_pidinfo(pid, PROC_PIDLISTFDS, 0, buffer.baseAddress, Int32(buffer.count))
        }
        guard used > 0 else { return [] }
        var paths: [String] = []
        for fd in fds.prefix(Int(used) / MemoryLayout<proc_fdinfo>.stride) where fd.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) {
            var info = vnode_fdinfowithpath()
            let size = Int32(MemoryLayout<vnode_fdinfowithpath>.stride)
            guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, size) == size else { continue }
            let path = DeviceSupport.string(fixedCString: info.pvip.vip_path)
            if !path.isEmpty { paths.append(path) }
        }
        return paths
    }

    private static func processName(_ pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: 1024)
        let length = proc_name(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    // MARK: lsof

    private func lsofScan(root: String) async -> [Int32: Set<String>] {
        let request = ProcessRequest(executable: URL(fileURLWithPath: "/usr/sbin/lsof"), arguments: ["-Fpcn", "+f", "--", root],
                                     timeout: .seconds(10))
        guard let result = try? await runner.run(request) else { return [:] }
        return Self.parseLsof(result.standardOutputText, root: root)
    }

    /// Parses `lsof -Fpcn` field output ("p123", "cPreview", "n/Volumes/X/file").
    static func parseLsof(_ output: String, root: String) -> [Int32: Set<String>] {
        var result: [Int32: Set<String>] = [:]
        var pid: Int32?
        for line in output.split(whereSeparator: \.isNewline) {
            guard let field = line.first else { continue }
            let value = String(line.dropFirst())
            switch field {
            case "p": pid = Int32(value)
            case "n":
                guard let pid, DeviceSupport.isPath(value, inside: root) else { continue }
                result[pid, default: []].insert(value)
            default: continue
            }
        }
        return result
    }
}
