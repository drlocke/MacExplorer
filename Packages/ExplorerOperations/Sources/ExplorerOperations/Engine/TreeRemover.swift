import Darwin
import ExplorerCore
import Foundation

/// Removes items permanently, descriptor-relative and without a path limit (OPS-057, OPS-076,
/// OPS-080, OPS-081, DEV-100). Hidden files go with their folder; user-locked items are
/// unlocked first when the user agreed. Confined to the job's private queue.
struct TreeRemover {
    let runtime: JobRuntime
    var posix: EnginePOSIX { runtime.posix }

    /// Removes `url` (file, link, package or folder tree).
    ///
    /// - Parameters:
    ///   - unlockLocked: clear `uchg` on locked items (the user answered Continue, OPS-081).
    ///   - onRemoved: called after each removed item (progress).
    func remove(_ url: URL, unlockLocked: Bool, onRemoved: () -> Void = {}) throws {
        let parentPath = url.deletingLastPathComponent().path
        let name = url.lastPathComponent
        let parent = try posix.openDirectory(path: parentPath, call: .readMetadata)
        guard let info = try posix.status(parent.fd, name) else { return }
        if info.isDirectory {
            if unlockLocked, info.isUserImmutable { try posix.setFlags(parent.fd, name, info.st_flags & ~UInt32(UF_IMMUTABLE), isSymbolicLink: false) }
            let cursor = try DirectoryCursor(rootPath: url.path, posix: posix, call: .readMetadata)
            runtime.releaseCachedDescriptors = { cursor.releaseCached() }
            defer { runtime.releaseCachedDescriptors = {} }
            try removeContents(cursor: cursor, unlockLocked: unlockLocked, onRemoved: onRemoved)
            try posix.removeDirectory(parent.fd, name)
        } else {
            try removeEntry(parent.fd, name, info: info, unlockLocked: unlockLocked)
        }
        onRemoved()
    }

    private func removeContents(cursor: DirectoryCursor, unlockLocked: Bool, onRemoved: () -> Void) throws {
        try runtime.checkpoint()
        let directory = try cursor.descriptor()
        for name in try posix.directoryNames(directory, path: cursor.currentPath) {
            try runtime.checkpoint()
            guard let info = try posix.status(directory, name) else { continue }
            if info.isDirectory {
                if unlockLocked, info.isUserImmutable { try posix.setFlags(directory, name, info.st_flags & ~UInt32(UF_IMMUTABLE), isSymbolicLink: false) }
                try cursor.descend(name, call: .readMetadata)
                do {
                    try removeContents(cursor: cursor, unlockLocked: unlockLocked, onRemoved: onRemoved)
                } catch {
                    cursor.ascend()
                    throw error
                }
                cursor.ascend()
                try posix.removeDirectory(try cursor.descriptor(), name)
            } else {
                try removeEntry(directory, name, info: info, unlockLocked: unlockLocked)
            }
            onRemoved()
        }
    }

    private func removeEntry(_ directory: Int32, _ name: String, info: stat, unlockLocked: Bool) throws {
        if unlockLocked, info.isUserImmutable || info.st_flags & UInt32(UF_APPEND) != 0 {
            try posix.setFlags(directory, name, info.st_flags & ~UInt32(UF_IMMUTABLE | UF_APPEND), isSymbolicLink: info.isSymbolicLink)
        }
        try posix.unlink(directory, name)
    }

    /// Removes an own temp, placeholder or holder; failures are logged, never shown.
    func removeQuietly(_ url: URL) {
        do {
            try remove(url, unlockLocked: true)
        } catch {
            Log.ops.error("Cleanup of \(url.path, privacy: .private) failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
        }
    }

    /// Whether the tree at `url` contains a user-locked item (Empty Trash asks once, DEV-100).
    /// Stops at the first hit; bounded by `limit` visited items.
    func containsLockedItem(_ url: URL, limit: Int = 200_000) -> Bool {
        guard let info = try? posix.status(path: url.path) else { return false }
        if info.isUserImmutable { return true }
        guard info.isDirectory, let cursor = try? DirectoryCursor(rootPath: url.path, posix: posix, call: .readMetadata) else { return false }
        var visited = 0
        return (try? containsLocked(cursor: cursor, visited: &visited, limit: limit)) ?? false
    }

    private func containsLocked(cursor: DirectoryCursor, visited: inout Int, limit: Int) throws -> Bool {
        let directory = try cursor.descriptor()
        for name in try posix.directoryNames(directory, path: cursor.currentPath) {
            visited += 1
            if visited > limit { return false }
            guard let info = try posix.status(directory, name) else { continue }
            if info.isUserImmutable { return true }
            if info.isDirectory {
                try cursor.descend(name, call: .readMetadata)
                defer { cursor.ascend() }
                if try containsLocked(cursor: cursor, visited: &visited, limit: limit) { return true }
            }
        }
        return false
    }

    /// Counts the items of a tree (discovery of permanent deletes, OPS-080).
    func countItems(_ url: URL) throws -> Int {
        guard let info = try posix.status(path: url.path) else { return 0 }
        guard info.isDirectory else { return 1 }
        let cursor = try DirectoryCursor(rootPath: url.path, posix: posix, call: .readMetadata)
        return try count(cursor: cursor) + 1
    }

    private func count(cursor: DirectoryCursor) throws -> Int {
        try runtime.checkpoint()
        let directory = try cursor.descriptor()
        var total = 0
        for name in try posix.directoryNames(directory, path: cursor.currentPath) {
            total += 1
            guard let info = try posix.status(directory, name), info.isDirectory else { continue }
            try cursor.descend(name, call: .readMetadata)
            defer { cursor.ascend() }
            total += try count(cursor: cursor)
        }
        return total
    }
}
