import Darwin
import ExplorerCore
import Foundation

/// A chain of open directories from a root to the current directory that holds at most
/// ``maximumOpen`` descriptors, however deep the tree is (OPS-057, OPS-G020).
///
/// Beyond the limit the oldest ancestor descriptors are closed; when the walk returns to such a
/// directory it is re-opened component by component from the deepest retained ancestor
/// (`openat(…, O_DIRECTORY | O_NOFOLLOW)`), and each re-opened directory is checked against its
/// recorded `(st_dev, st_ino)`. A mismatch means the tree changed under the job and is reported
/// as `ENOENT` ("Item Not Found", OPS-070). Paths are never built, so trees deeper than
/// `PATH_MAX` work. Confined to the job's private queue.
final class DirectoryCursor {
    private struct Level {
        var name: String
        var identity: FileIdentity
        var descriptor: OwnedDescriptor?
    }

    /// The absolute path of the root.
    let rootPath: String
    /// The most descriptors held at the same time.
    let maximumOpen: Int
    private let posix: EnginePOSIX
    private var levels: [Level]
    /// The call re-opened directories are attributed to (destinations open for search only).
    private let call: IOCall

    /// The default cap: 15 held plus 1 while a directory is opened, so a source and a destination
    /// cursor together stay within the 32-level budget of OPS-G020.
    static let defaultMaximumOpen = 15

    /// The cap of each of a job's cursors for a reservation of `allowance` descriptors: two in
    /// flight (source and temp) and one for the journal, the rest shared by a source and a
    /// destination cursor (each holds its cap plus one while it opens a directory). 35 gives
    /// the default 15; a smaller reservation collapses the stacks (OPS-G019).
    static func maximumOpen(forAllowance allowance: Int) -> Int {
        min(defaultMaximumOpen, max(2, (allowance - 3) / 2 - 1))
    }

    /// The descriptors a job needs at least: the smallest cursors (2 + 1 each), two in flight
    /// and the journal.
    static let minimumAllowance = 2 * (2 + 1) + 2 + 1

    /// Opens the directory at `rootPath`. `maximumOpen` defaults to the job's limit
    /// (``EnginePOSIX/directoryCursorLimit``); an explicit cap never exceeds it.
    init(rootPath: String, posix: EnginePOSIX, maximumOpen: Int? = nil, call: IOCall = .openSource) throws(EngineIOError) {
        self.rootPath = rootPath
        self.posix = posix
        self.call = call
        self.maximumOpen = max(2, min(maximumOpen ?? posix.directoryCursorLimit, posix.directoryCursorLimit))
        let descriptor = try posix.openDirectory(path: rootPath, call: call)
        let info = try posix.status(descriptor.fd, path: rootPath)
        levels = [Level(name: "", identity: info.identity, descriptor: descriptor)]
    }

    /// The depth below the root (0 at the root).
    var depth: Int { levels.count - 1 }

    /// The names from the root to the current directory.
    var components: [String] { levels.dropFirst().map(\.name) }

    /// The path of the current directory (may exceed `PATH_MAX`; for messages and the journal).
    var currentPath: String {
        components.reduce(rootPath) { ($0 as NSString).appendingPathComponent($1) } // posix-name: readdir names
    }

    /// The path of `name` in the current directory.
    func path(of name: String) -> String {
        (currentPath as NSString).appendingPathComponent(name) // posix-name: POSIX name
    }

    /// The URL of `name` in the current directory.
    func url(of name: String, isDirectory: Bool = false) -> URL {
        URL(fileURLWithPath: path(of: name), isDirectory: isDirectory)
    }

    /// The identity of the current directory.
    var currentIdentity: FileIdentity { levels[levels.count - 1].identity }

    /// The descriptor of the current directory (re-opened when it was closed).
    func descriptor() throws(EngineIOError) -> Int32 {
        try descriptor(at: levels.count - 1)
    }

    /// Enters the subdirectory `name` of the current directory.
    func descend(_ name: String, call: IOCall = .openSource) throws(EngineIOError) {
        let parent = try descriptor()
        let child = try posix.openSubdirectory(parent, name, call: call)
        let info = try posix.status(child.fd, path: name)
        levels.append(Level(name: name, identity: info.identity, descriptor: child))
        trim()
    }

    /// Returns to the parent directory.
    func ascend() {
        guard levels.count > 1 else { return }
        levels.removeLast()
    }

    /// Closes every cached descriptor except the root and the current directory (`EMFILE`,
    /// OPS-G021).
    func releaseCached() {
        guard levels.count > 2 else { return }
        for index in 1..<(levels.count - 1) {
            levels[index].descriptor?.close()
            levels[index].descriptor = nil
        }
    }

    /// The number of open descriptors.
    var openCount: Int { levels.filter { $0.descriptor != nil }.count }

    // MARK: Private

    private func descriptor(at index: Int) throws(EngineIOError) -> Int32 {
        if let descriptor = levels[index].descriptor { return descriptor.fd }
        var anchor = index - 1
        while anchor > 0, levels[anchor].descriptor == nil { anchor -= 1 }
        guard let anchorDescriptor = levels[anchor].descriptor else {
            throw .posix(EBADF, call: .openSource, path: rootPath)
        }
        var current = anchorDescriptor
        for position in (anchor + 1)...index {
            let level = levels[position]
            let next = try posix.openSubdirectory(current.fd, level.name, call: call)
            let info = try posix.status(next.fd, path: level.name)
            guard info.identity == level.identity else {
                // The tree changed under the job (renamed or replaced folder).
                throw .posix(ENOENT, call: call, path: level.name)
            }
            if position != anchor, current !== anchorDescriptor { current.close() }
            current = next
        }
        levels[index].descriptor = current
        trim()
        return current.fd
    }

    private func trim() {
        var open = openCount
        var index = 1
        while open > maximumOpen, index < levels.count - 1 {
            if levels[index].descriptor != nil {
                levels[index].descriptor?.close()
                levels[index].descriptor = nil
                open -= 1
            }
            index += 1
        }
    }
}
