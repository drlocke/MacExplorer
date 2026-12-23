import ExplorerCore
import Foundation
import Synchronization

/// What an entry of a disk space analysis is.
public enum StorageEntryKind: UInt8, Sendable, Hashable {
    /// A folder; its size is the sum of its contents.
    case folder
    /// A package, measured as a whole and shown as one file.
    case package
    /// A file.
    case file
    /// Everything too small to be shown on its own (chart only).
    case rest
}

/// One measured item of a ``StorageTree``.
public struct StorageEntry: Sendable, Hashable, Identifiable {
    /// The POSIX path (the folder's path for ``StorageEntryKind/rest``).
    public var path: String
    public var name: String
    public var kind: StorageEntryKind
    /// The space the item takes on the disk.
    public var allocatedSize: Int64
    /// The files counted inside (1 for a file).
    public var fileCount: Int

    public var id: String { kind == .rest ? path + "/\u{0}" : path }

    public init(path: String, name: String, kind: StorageEntryKind, allocatedSize: Int64, fileCount: Int) {
        self.path = path
        self.name = name
        self.kind = kind
        self.allocatedSize = allocatedSize
        self.fileCount = fileCount
    }
}

/// One segment of the disk space chart with the segments of the next ring.
public struct StorageChartNode: Sendable, Hashable, Identifiable {
    public var entry: StorageEntry
    /// The visible contents, largest first; a ``StorageEntryKind/rest`` entry is always last.
    public var children: [StorageChartNode]

    public var id: String { entry.id }

    public init(entry: StorageEntry, children: [StorageChartNode] = []) {
        self.entry = entry
        self.children = children
    }
}

/// The totals of an analysed folder and what they leave out.
public struct StorageSummary: Sendable, Hashable {
    /// The space taken on the disk; hard-linked files count once.
    public var allocatedSize: Int64 = 0
    /// Files counted (a package counts as one).
    public var fileCount = 0
    /// Bytes shared with APFS clones or snapshots: deleting the files does not free them.
    public var sharedSize: Int64 = 0
    /// The logical size of files whose contents are only in the cloud (they take no space).
    public var cloudOnlySize: Int64 = 0
    /// Cloud-only folders that were not opened, so their contents are unknown.
    public var cloudOnlyFolderCount = 0
    /// Folders that could not be read.
    public var unreadableFolderCount = 0
    /// The first unreadable folders (at most ``StorageTree/maximumUnreadablePaths``).
    public var unreadablePaths: [String] = []
    /// Other volumes mounted inside the folder; they are not part of the analysis.
    public var skippedVolumePaths: [String] = []

    public init() {}
}

/// The result of a disk space analysis: every folder below the root with its allocated size,
/// packages as single items, and the files that matter for the chart and the list of largest
/// files. Small files are only part of their folder's total, which keeps the tree of a whole
/// disk compact. The tree can be read while the analysis is still filling it.
public final class StorageTree: Sendable {
    /// The most unreadable folders kept by path.
    public static let maximumUnreadablePaths = 500
    /// Files of at least this size always have an entry of their own.
    static let ownEntrySize: Int64 = 1 << 20
    /// Smaller files with an entry per folder, while the tree has fewer than
    /// ``smallFileEntryLimit`` entries.
    static let smallFilesPerFolder = 8
    static let smallFileEntryLimit = 200_000

    /// The path of the analysed folder.
    public let rootPath: String

    static let none: Int32 = -1

    struct Node {
        var parent: Int32
        var firstChild: Int32 = StorageTree.none
        var nextSibling: Int32 = StorageTree.none
        var nameOffset: UInt32
        var nameLength: UInt16
        var kind: StorageEntryKind
        var totals = Totals()
    }

    struct Totals: Sendable, Equatable {
        var allocated: Int64 = 0
        var shared: Int64 = 0
        var cloudOnly: Int64 = 0
        var files: Int32 = 0
        var cloudFolders: Int32 = 0

        static func += (lhs: inout Totals, rhs: Totals) {
            lhs.allocated += rhs.allocated
            lhs.shared += rhs.shared
            lhs.cloudOnly += rhs.cloudOnly
            lhs.files += rhs.files
            lhs.cloudFolders += rhs.cloudFolders
        }

        static func -= (lhs: inout Totals, rhs: Totals) {
            lhs.allocated -= rhs.allocated
            lhs.shared -= rhs.shared
            lhs.cloudOnly -= rhs.cloudOnly
            lhs.files -= rhs.files
            lhs.cloudFolders -= rhs.cloudFolders
        }
    }

    /// What one directory read found.
    struct FolderContents {
        /// The direct files, inside a package everything that is not a folder.
        var totals = Totals()
        var files: [(name: String, totals: Totals)] = []
        var folders: [(name: String, isPackage: Bool)] = []
        /// Hard-linked files with what they add if nothing counted them yet.
        var hardLinks: [(identity: FileIdentity, name: String, totals: Totals)] = []
        var skippedVolumes: [String] = []
    }

    struct State {
        var nodes: [Node] = []
        var names: [UInt8] = []
        /// The node that counted a hard-linked file.
        var hardLinkOwners: [FileIdentity: Int32] = [:]
        var unreadable: Set<String> = []
        var skippedVolumes: Set<String> = []
        var revision = 0
    }

    let state = Mutex(State())

    init(rootPath: String, rootKind: StorageEntryKind = .folder) {
        self.rootPath = rootPath
        state.withLock { _ = $0.addNode(name: POSIX.lastComponent(rootPath), kind: rootKind, parent: Self.none) }
    }

    /// Increases with every change of the tree.
    public var revision: Int { state.withLock { $0.revision } }

    // MARK: Queries

    /// The totals of `path` (the root by default); `nil` when the analysis does not cover it.
    public func summary(of path: String? = nil) -> StorageSummary? {
        let path = path.map(Location.normalizedPath) ?? rootPath
        return state.withLock { state in
            guard let index = state.node(at: path, root: rootPath) else { return nil }
            let totals = state.nodes[Int(index)].totals
            var summary = StorageSummary()
            summary.allocatedSize = totals.allocated
            summary.fileCount = Int(totals.files)
            summary.sharedSize = totals.shared
            summary.cloudOnlySize = totals.cloudOnly
            summary.cloudOnlyFolderCount = Int(totals.cloudFolders)
            func isBelow(_ other: String) -> Bool { other == path || Location.path(other, isInside: path) }
            let unreadable = state.unreadable.filter(isBelow)
            summary.unreadableFolderCount = unreadable.count
            summary.unreadablePaths = Array(unreadable.sorted().prefix(Self.maximumUnreadablePaths))
            summary.skippedVolumePaths = state.skippedVolumes.filter(isBelow).sorted()
            return summary
        }
    }

    /// The measured sizes of the folders and packages directly inside `path`, by name. Files
    /// carry their own size in the folder's listing.
    public func folderSizes(in path: String) -> [String: Int64] {
        let path = Location.normalizedPath(path)
        return state.withLock { state in
            guard let index = state.node(at: path, root: rootPath) else { return [:] }
            var result: [String: Int64] = [:]
            state.forEachChild(of: index) { child in
                let node = state.nodes[Int(child)]
                if node.kind != .file { result[state.name(of: child)] = node.totals.allocated }
            }
            return result
        }
    }

    /// The chart of `path`: `depth` rings, without items smaller than `minimumShare` of the
    /// whole (they are combined into one rest segment per folder).
    public func chart(of path: String? = nil, depth: Int = 4, minimumShare: Double = 0.004) -> StorageChartNode? {
        let path = path.map(Location.normalizedPath) ?? rootPath
        return state.withLock { state in
            guard let index = state.node(at: path, root: rootPath) else { return nil }
            let total = state.nodes[Int(index)].totals.allocated
            let minimum = max(1, Int64(Double(total) * minimumShare))
            return state.chartNode(index, path: path, depth: depth, minimum: minimum)
        }
    }

    /// The largest files and packages below `path`, largest first.
    public func largestFiles(in path: String? = nil, limit: Int = 500) -> [StorageEntry] {
        let path = path.map(Location.normalizedPath) ?? rootPath
        return state.withLock { state in
            guard let start = state.node(at: path, root: rootPath) else { return [] }
            var found: [(index: Int32, size: Int64)] = []
            var pending = [start]
            while let current = pending.popLast() {
                state.forEachChild(of: current) { child in
                    let node = state.nodes[Int(child)]
                    if node.kind == .folder {
                        pending.append(child)
                    } else if node.totals.allocated > 0 {
                        found.append((child, node.totals.allocated))
                    }
                }
            }
            found.sort { $0.size != $1.size ? $0.size > $1.size : $0.index < $1.index }
            return found.prefix(limit).map { state.entry($0.index, path: state.path(of: $0.index, root: rootPath)) }
        }
    }
}

// MARK: - Building

extension StorageTree.State {
    mutating func addNode(name: String, kind: StorageEntryKind, parent: Int32) -> Int32 {
        let index = Int32(nodes.count)
        let bytes = Array(name.utf8)
        var node = StorageTree.Node(parent: parent, nameOffset: UInt32(names.count), nameLength: UInt16(clamping: bytes.count), kind: kind)
        names.append(contentsOf: bytes)
        if parent >= 0 {
            node.nextSibling = nodes[Int(parent)].firstChild
            nodes[Int(parent)].firstChild = index
        }
        nodes.append(node)
        return index
    }

    /// Adds `totals` to a node and every folder above it.
    mutating func add(_ totals: StorageTree.Totals, to index: Int32) {
        var current = index
        while current >= 0 {
            nodes[Int(current)].totals += totals
            current = nodes[Int(current)].parent
        }
    }

    mutating func subtract(_ totals: StorageTree.Totals, from index: Int32) {
        var current = index
        while current >= 0 {
            nodes[Int(current)].totals -= totals
            current = nodes[Int(current)].parent
        }
    }

    /// Merges one directory read into `index` and returns the new entries of its subfolders.
    mutating func merge(_ contents: StorageTree.FolderContents, into index: Int32, addsFolders: Bool = true) -> [(name: String, node: Int32)] {
        let isPackage = nodes[Int(index)].kind == .package
        var totals = contents.totals
        var files = contents.files
        for link in contents.hardLinks where hardLinkOwners[link.identity] == nil {
            hardLinkOwners[link.identity] = index
            totals += link.totals
            files.append((link.name, link.totals))
        }
        if isPackage {
            // A package counts as one file whatever is inside.
            totals.files = 0
        } else {
            addFileEntries(files, to: index)
        }
        add(totals, to: index)
        skippedVolumes.formUnion(contents.skippedVolumes)
        revision += 1
        guard addsFolders else { return [] }
        return contents.folders.map { folder in
            if isPackage { return (folder.name, index) }
            let child = addNode(name: folder.name, kind: folder.isPackage ? .package : .folder, parent: index)
            if folder.isPackage { add(StorageTree.Totals(files: 1), to: child) }
            return (folder.name, child)
        }
    }

    private mutating func addFileEntries(_ files: [(name: String, totals: StorageTree.Totals)], to index: Int32) {
        func add(_ file: (name: String, totals: StorageTree.Totals)) {
            let node = addNode(name: file.name, kind: .file, parent: index)
            nodes[Int(node)].totals = file.totals
        }
        var small: [(name: String, totals: StorageTree.Totals)] = []
        for file in files {
            if file.totals.allocated >= StorageTree.ownEntrySize { add(file) } else if file.totals.allocated > 0 { small.append(file) }
        }
        guard nodes.count < StorageTree.smallFileEntryLimit else { return }
        if small.count > StorageTree.smallFilesPerFolder {
            small.sort { $0.totals.allocated > $1.totals.allocated }
            small.removeLast(small.count - StorageTree.smallFilesPerFolder)
        }
        small.forEach(add)
    }

    /// Replaces the direct contents of a folder after a change: vanished items are dropped, files
    /// are counted again, known subfolders keep their sizes. Returns the subfolders that are
    /// new and still have to be read.
    mutating func update(_ index: Int32, path: String, with contents: StorageTree.FolderContents) -> [(name: String, node: Int32)] {
        let present = Set(contents.folders.map(\.name))
        var kept: [Int32] = []
        var keptNames = Set<String>()
        var folderTotals = StorageTree.Totals()
        forEachChild(of: index) { child in
            guard nodes[Int(child)].kind != .file else { return }
            let name = name(of: child)
            guard present.contains(name) else { return }
            kept.append(child)
            keptNames.insert(name)
            folderTotals += nodes[Int(child)].totals
        }
        var removed = nodes[Int(index)].totals
        removed -= folderTotals
        subtract(removed, from: index)
        nodes[Int(index)].firstChild = StorageTree.none
        for child in kept {
            nodes[Int(child)].nextSibling = nodes[Int(index)].firstChild
            nodes[Int(index)].firstChild = child
        }
        // Links counted here, or in an item that is gone, may be counted again.
        for (identity, owner) in hardLinkOwners where owner == index || !isAttached(owner) { hardLinkOwners[identity] = nil }
        func isGone(_ other: String) -> Bool {
            guard Location.path(other, isInside: path) else { return other == path }
            let first = other.dropFirst(path == "/" ? 1 : path.count + 1).prefix { $0 != "/" }
            return !keptNames.contains(String(first))
        }
        unreadable = unreadable.filter { !isGone($0) }
        skippedVolumes = skippedVolumes.filter { !isGone($0) }
        var added = contents
        added.folders = contents.folders.filter { !keptNames.contains($0.name) }
        return merge(added, into: index)
    }

    /// Empties a package so it can be measured again.
    mutating func reset(_ index: Int32) {
        var totals = nodes[Int(index)].totals
        totals.files -= 1
        subtract(totals, from: index)
        for (identity, owner) in hardLinkOwners where owner == index { hardLinkOwners[identity] = nil }
        revision += 1
    }

    private func isAttached(_ index: Int32) -> Bool {
        var current = index
        while nodes[Int(current)].parent >= 0 {
            var isListed = false
            forEachChild(of: nodes[Int(current)].parent) { if $0 == current { isListed = true } }
            guard isListed else { return false }
            current = nodes[Int(current)].parent
        }
        return true
    }
}

// MARK: - Reading

extension StorageTree.State {
    func forEachChild(of index: Int32, _ body: (Int32) -> Void) {
        var child = nodes[Int(index)].firstChild
        while child >= 0 {
            // Read first: the caller may relink the child.
            let next = nodes[Int(child)].nextSibling
            body(child)
            child = next
        }
    }

    func name(of index: Int32) -> String {
        let node = nodes[Int(index)]
        let start = Int(node.nameOffset)
        return String(decoding: names[start..<(start + Int(node.nameLength))], as: UTF8.self)
    }

    func path(of index: Int32, root: String) -> String {
        var components: [String] = []
        var current = index
        while nodes[Int(current)].parent >= 0 {
            components.append(name(of: current))
            current = nodes[Int(current)].parent
        }
        return components.reversed().reduce(root, POSIX.child)
    }

    /// The node of a path; `nil` outside the root, for items without an entry and inside packages.
    func node(at path: String, root: String) -> Int32? {
        guard path != root else { return 0 }
        guard Location.path(path, isInside: root) else { return nil }
        var current: Int32 = 0
        for component in path.dropFirst(root == "/" ? 1 : root.count + 1).split(separator: "/") {
            guard let child = child(named: component, of: current) else { return nil }
            current = child
        }
        return current
    }

    func child(named name: Substring, of index: Int32) -> Int32? {
        let wanted = Array(name.utf8)
        var match: Int32?
        var equivalent: Int32?
        forEachChild(of: index) { child in
            guard match == nil else { return }
            let node = nodes[Int(child)]
            let start = Int(node.nameOffset)
            if Int(node.nameLength) == wanted.count, names[start..<(start + wanted.count)].elementsEqual(wanted) {
                match = child
            } else if wanted.contains(where: { $0 >= 0x80 }), self.name(of: child) == name {
                // The same name in another Unicode normalization.
                equivalent = child
            }
        }
        return match ?? equivalent
    }

    func entry(_ index: Int32, path: String) -> StorageEntry {
        let node = nodes[Int(index)]
        return StorageEntry(path: path, name: name(of: index), kind: node.kind, allocatedSize: node.totals.allocated, fileCount: Int(node.totals.files))
    }

    func chartNode(_ index: Int32, path: String, depth: Int, minimum: Int64) -> StorageChartNode {
        let entry = entry(index, path: path)
        guard depth > 0, entry.kind == .folder else { return StorageChartNode(entry: entry) }
        var visible: [Int32] = []
        forEachChild(of: index) { if nodes[Int($0)].totals.allocated >= minimum { visible.append($0) } }
        visible.sort { lhs, rhs in
            let left = nodes[Int(lhs)].totals.allocated, right = nodes[Int(rhs)].totals.allocated
            return left != right ? left > right : name(of: lhs) < name(of: rhs)
        }
        var children = visible.map { chartNode($0, path: POSIX.child(path, name(of: $0)), depth: depth - 1, minimum: minimum) }
        let shown = children.reduce(Int64(0)) { $0 + $1.entry.allocatedSize }
        let shownFiles = children.reduce(0) { $0 + $1.entry.fileCount }
        if entry.allocatedSize - shown >= minimum {
            children.append(StorageChartNode(entry: StorageEntry(path: path, name: "", kind: .rest, allocatedSize: entry.allocatedSize - shown,
                                                                 fileCount: max(0, entry.fileCount - shownFiles))))
        }
        return StorageChartNode(entry: entry, children: children)
    }
}
