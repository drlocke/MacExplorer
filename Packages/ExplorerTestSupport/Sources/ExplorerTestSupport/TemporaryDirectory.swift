import Foundation

/// A uniquely named directory below the system temporary directory that is removed when the
/// instance is deallocated.
///
/// Every file system test works inside its own `TemporaryDirectory`, so tests never touch the
/// user's real folders, Trash or settings and can run in parallel.
///
/// ```swift
/// let directory = try TemporaryDirectory()
/// let file = try directory.createFile("Folder/Notes.txt", contents: "Hello")
/// ```
public final class TemporaryDirectory: @unchecked Sendable {
    /// The directory URL with symbolic links resolved (`/private/var/…` instead of `/var/…`),
    /// matching the URLs that `FileManager` enumeration returns.
    public let url: URL

    /// Set to `true` to keep the directory after the test (for debugging).
    public var keepsContents = false

    private let fileManager = FileManager.default

    /// Creates a new empty directory. `prefix` makes the directory easy to spot in `/tmp`.
    public init(prefix: String = "MacExplorerTests") throws {
        let base = fileManager.temporaryDirectory
            .appendingPathComponent(prefix, isDirectory: true) // posix-name: a folder name chosen by the test
            .appendingPathComponent(UUID().uuidString, isDirectory: true) // posix-name: generated UUID
        try fileManager.createDirectory(at: base, withIntermediateDirectories: true)
        url = base.resolvingSymlinksInPath()
    }

    deinit {
        guard !keepsContents else { return }
        // Locked items cannot be removed; unlock everything first. Application bundles that
        // the test created were registered with Launch Services when anything read them:
        // unregister them while they still exist, so no stale registration outlives the test.
        var applications: [URL] = []
        if let enumerator = fileManager.enumerator(at: url, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]) {
            for case let item as URL in enumerator {
                try? fileManager.setAttributes([.immutable: false], ofItemAtPath: item.path)
                if LaunchServicesCleanup.isApplicationBundle(item),
                   let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                   values.isDirectory == true, values.isSymbolicLink != true {
                    applications.append(item)
                }
            }
        }
        LaunchServicesCleanup.unregister(applications)
        try? fileManager.removeItem(at: url)
    }

    /// Returns the URL for a relative path inside the directory (nothing is created). The path
    /// is POSIX: its components are on-disk names (`:` stays `:`), separated by `/`.
    public func url(_ relativePath: String) -> URL {
        relativePath.isEmpty ? url : url.appendingPathComponent(relativePath) // posix-name: relative POSIX path given by the test
    }

    /// Creates a file (and its intermediate folders) with UTF-8 text contents.
    @discardableResult
    public func createFile(_ relativePath: String, contents: String = "", modified: Date? = nil) throws -> URL {
        try createFile(relativePath, data: Data(contents.utf8), modified: modified)
    }

    /// Creates a file (and its intermediate folders) with binary contents.
    @discardableResult
    public func createFile(_ relativePath: String, data: Data, modified: Date? = nil) throws -> URL {
        let fileURL = url(relativePath)
        try fileManager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL)
        if let modified {
            try fileManager.setAttributes([.modificationDate: modified], ofItemAtPath: fileURL.path)
        }
        return fileURL
    }

    /// Creates a file of `size` bytes filled with a repeating pattern (fast, sparse-free).
    @discardableResult
    public func createFile(_ relativePath: String, size: Int) throws -> URL {
        var data = Data(count: size)
        data.withUnsafeMutableBytes { buffer in
            for index in 0..<buffer.count { buffer[index] = UInt8(truncatingIfNeeded: index &* 31) }
        }
        return try createFile(relativePath, data: data)
    }

    /// Creates a folder (and its intermediate folders).
    @discardableResult
    public func createFolder(_ relativePath: String) throws -> URL {
        let folderURL = url(relativePath)
        try fileManager.createDirectory(at: folderURL, withIntermediateDirectories: true)
        return folderURL
    }

    /// Creates a symbolic link at `relativePath` pointing to `destination` (absolute or relative).
    @discardableResult
    public func createSymlink(_ relativePath: String, to destination: String) throws -> URL {
        let linkURL = url(relativePath)
        try fileManager.createDirectory(at: linkURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fileManager.createSymbolicLink(atPath: linkURL.path, withDestinationPath: destination)
        return linkURL
    }

    /// Creates a Finder alias file at `relativePath` that resolves to `target`.
    @discardableResult
    public func createAlias(_ relativePath: String, to target: URL) throws -> URL {
        let aliasURL = url(relativePath)
        try fileManager.createDirectory(at: aliasURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let bookmark = try target.bookmarkData(options: [.suitableForBookmarkFile], includingResourceValuesForKeys: nil, relativeTo: nil)
        try URL.writeBookmarkData(bookmark, to: aliasURL)
        return aliasURL
    }

    /// Creates a file tree from a dictionary: keys are relative paths, a trailing "/" creates a
    /// folder, values are text contents.
    ///
    /// ```swift
    /// try directory.createTree(["Docs/": "", "Docs/a.txt": "A", "b.md": "# B"])
    /// ```
    public func createTree(_ entries: [String: String]) throws {
        for (path, contents) in entries.sorted(by: { $0.key < $1.key }) {
            if path.hasSuffix("/") {
                try createFolder(String(path.dropLast()))
            } else {
                try createFile(path, contents: contents)
            }
        }
    }

    /// Sets or clears the hidden flag (`UF_HIDDEN`) of an item.
    public func setHidden(_ relativePath: String, _ hidden: Bool = true) throws {
        var values = URLResourceValues()
        values.isHidden = hidden
        var itemURL = url(relativePath)
        try itemURL.setResourceValues(values)
    }

    /// Sets or clears the locked flag (`UF_IMMUTABLE`) of an item.
    public func setLocked(_ relativePath: String, _ locked: Bool = true) throws {
        try fileManager.setAttributes([.immutable: locked], ofItemAtPath: url(relativePath).path)
    }

    /// Sets POSIX permissions of an item (for example `0o444`).
    public func setPermissions(_ relativePath: String, _ permissions: Int) throws {
        try fileManager.setAttributes([.posixPermissions: permissions], ofItemAtPath: url(relativePath).path)
    }

    /// Sets the modification (and optionally creation) date of an item.
    public func setDates(_ relativePath: String, modified: Date, created: Date? = nil) throws {
        var attributes: [FileAttributeKey: Any] = [.modificationDate: modified]
        if let created { attributes[.creationDate] = created }
        try fileManager.setAttributes(attributes, ofItemAtPath: url(relativePath).path)
    }

    /// Returns the sorted relative paths of everything inside the directory (folders end in "/").
    public func listing(includeHidden: Bool = true) throws -> [String] {
        var result: [String] = []
        let keys: [URLResourceKey] = [.isDirectoryKey, .isHiddenKey]
        guard let enumerator = fileManager.enumerator(at: url, includingPropertiesForKeys: keys) else { return [] }
        let basePath = url.path.hasSuffix("/") ? url.path : url.path + "/"
        for case let item as URL in enumerator {
            let values = try item.resourceValues(forKeys: Set(keys))
            if !includeHidden, values.isHidden == true { continue }
            let relative = item.standardizedFileURL.path.replacingOccurrences(of: basePath, with: "")
            result.append(values.isDirectory == true ? relative + "/" : relative)
        }
        return result.sorted()
    }

    /// Reads a text file inside the directory.
    public func contents(of relativePath: String) throws -> String {
        try String(contentsOf: url(relativePath), encoding: .utf8)
    }

    /// Whether an item exists at the relative path (without following a final symbolic link).
    public func exists(_ relativePath: String) -> Bool {
        (try? fileManager.attributesOfItem(atPath: url(relativePath).path)) != nil
    }
}
