import Darwin
import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// One discovered source item (OPS-046, OPS-117, OPS-119). Directories keep their children;
/// packages are one item whose size is summed recursively.
final class SourceNode {
    enum Kind: Equatable {
        case file
        case directory
        /// A bundle presented as one item (`.app`, `.rtfd` …, OPS-119).
        case package
        case symbolicLink
        /// FIFO, socket or device node (skipped, OPS-056).
        case special
    }

    /// The POSIX name.
    let name: String
    let kind: Kind
    let status: stat
    var children: [SourceNode] = []
    /// Logical bytes (the file size, or the recursive sum).
    var totalBytes: Int64 = 0
    /// Allocated bytes (free-space check, OPS-046).
    var allocatedBytes: Int64 = 0
    /// Items for progress: files, folders and packages (a package counts once, OPS-119).
    var itemCount: Int = 1
    /// The item could not be read completely (the discovery error is kept for the copy).
    var discoveryError: EngineIOError?

    init(name: String, kind: Kind, status: stat) {
        self.name = name
        self.kind = kind
        self.status = status
        if kind == .file || kind == .symbolicLink {
            totalBytes = Int64(status.st_size)
            allocatedBytes = Int64(status.st_blocks) * 512
        }
    }

    var isContainer: Bool { kind == .directory || kind == .package }

    /// Folders for conflicts; packages count as files (OPS-119).
    var isFolderForConflicts: Bool { kind == .directory }

    var isSparse: Bool { kind == .file && Int64(status.st_blocks) * 512 < Int64(status.st_size) }

    /// Every descendant (depth-first), including itself.
    func forEach(_ body: (SourceNode) -> Void) {
        body(self)
        for child in children { child.forEach(body) }
    }
}

/// Discovers source trees with a bounded descriptor stack (OPS-046, OPS-G020): every item,
/// hidden items and `.DS_Store` included (OPS-117), in a predictable order (names sorted like
/// the view's default order, depth-first, OPS-047).
struct SourceDiscovery {
    let runtime: JobRuntime
    var posix: EnginePOSIX { runtime.posix }
    /// Discovered items since the last progress report.
    private let reportInterval = 256

    init(runtime: JobRuntime) {
        self.runtime = runtime
    }

    /// Whether a folder name is a package by its type (OPS-119): the directory type registered
    /// for the extension conforms to `com.apple.package` (`.app`, `.rtfd`, `.pages`,
    /// `.photoslibrary` …). Bundles that Finder shows as folders (`.framework`) are no packages.
    /// (`UTType(filenameExtension:)` alone yields the file type of an extension, never the
    /// package.)
    static func isPackage(name: String) -> Bool {
        let pathExtension = (name as NSString).pathExtension
        guard !pathExtension.isEmpty, let type = UTType(filenameExtension: pathExtension, conformingTo: .directory) else { return false }
        return type.conforms(to: .package)
    }

    /// The kind of an item from its `lstat` and name.
    static func kind(of info: stat, name: String) -> SourceNode.Kind {
        if info.isSymbolicLink { return .symbolicLink }
        if info.isDirectory { return isPackage(name: name) ? .package : .directory }
        if info.isSpecialFile { return .special }
        return .file
    }

    /// Discovers the item at `url`; `nil` when it does not exist.
    func discover(_ url: URL, counters: inout (items: Int, bytes: Int64)) throws(EngineIOError) -> SourceNode? {
        guard let info = try posix.status(path: url.path) else { return nil }
        let name = url.lastPathComponent
        let node = SourceNode(name: name, kind: Self.kind(of: info, name: name), status: info)
        if node.isContainer {
            let cursor = try DirectoryCursor(rootPath: url.path, posix: posix)
            runtime.releaseCachedDescriptors = { cursor.releaseCached() }
            defer { runtime.releaseCachedDescriptors = {} }
            try fill(node, cursor: cursor, counters: &counters, insidePackage: false)
        } else {
            counters.items += 1
            counters.bytes += node.totalBytes
        }
        return node
    }

    private func fill(_ node: SourceNode, cursor: DirectoryCursor, counters: inout (items: Int, bytes: Int64), insidePackage: Bool) throws(EngineIOError) {
        if runtime.isCancelled { throw .posix(ECANCELED, call: .readMetadata, path: cursor.currentPath) }
        let directory = try cursor.descriptor()
        let names = NaturalCompare().sorted(try posix.directoryNames(directory, path: cursor.currentPath))
        let countsChildren = !insidePackage && node.kind != .package
        var children: [SourceNode] = []
        children.reserveCapacity(names.count)
        for name in names {
            guard let info = try posix.status(directory, name) else { continue }
            let child = SourceNode(name: name, kind: Self.kind(of: info, name: name), status: info)
            if child.isContainer {
                do {
                    try cursor.descend(name)
                    defer { cursor.ascend() }
                    try fill(child, cursor: cursor, counters: &counters, insidePackage: !countsChildren)
                } catch {
                    if case .crash = error { throw error }
                    child.discoveryError = error
                }
            } else {
                if countsChildren { counters.items += 1 }
                counters.bytes += child.totalBytes
                if children.count % reportInterval == reportInterval - 1 {
                    runtime.reportDiscovering(items: counters.items, bytes: counters.bytes)
                }
            }
            children.append(child)
        }
        node.children = children
        node.totalBytes = children.reduce(0) { $0 + $1.totalBytes }
        node.allocatedBytes = children.reduce(Int64(node.status.st_blocks) * 512) { $0 + $1.allocatedBytes }
        if node.kind == .package || insidePackage {
            node.itemCount = 1
            if !insidePackage { counters.items += 1 }
        } else {
            node.itemCount = 1 + children.reduce(0) { $0 + $1.itemCount }
            counters.items += 1
        }
    }
}
