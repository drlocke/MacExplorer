import Darwin
import ExplorerCore
import Foundation

/// One item that goes into a new archive.
struct ArchiveSourceEntry: Sendable, Hashable {
    enum Kind: Sendable, Hashable {
        case directory
        case file
        case symbolicLink(target: String)
    }

    /// The item on disk (for followed links: the link's path; the data comes from its target).
    var url: URL
    /// The folder the archive path is relative to (bsdtar `-C`).
    var baseFolder: URL
    /// The "/"-separated path inside the archive (POSIX names, no leading or trailing slash).
    var archivePath: String
    var kind: Kind
    var size: Int64
    var modificationDate: Date
    var accessDate: Date
    var creationDate: Date
    var permissions: UInt16
    /// `(st_dev, st_ino)` of files with more than one hard link.
    var hardLinkIdentity: HardLinkIdentity?

    struct HardLinkIdentity: Sendable, Hashable {
        var device: Int32
        var inode: UInt64
    }

    var isDirectory: Bool { kind == .directory }
}

/// Discovers the entries of a new archive (DEV-086, OPS-046): the selected items and everything
/// below them, depth first, folders before their contents. Empty folders and hidden files are
/// included; `.DS_Store` is excluded when requested; symbolic links are stored as links or
/// followed (with loop protection); packages are archived with their contents. Blocking calls
/// run on the job's I/O queue, one hop per folder.
struct ArchiveSourceWalker: Sendable {
    struct Options: Sendable {
        var excludesDSStore: Bool
        var followsSymbolicLinks: Bool
        /// Items never archived (the archive being written).
        var excludedPaths: Set<String>
    }

    /// What the walker does after a failure.
    enum FailureDecision: Sendable {
        case retry
        case skip
    }

    let options: Options
    let io: WriterIOQueue

    /// The archive root names of the items: the item names, made unique when items from
    /// different folders share a name ("a.txt", "a (2).txt").
    static func rootNames(for items: [URL]) -> [String] {
        var used = Set<String>()
        var names: [String] = []
        let generator = NameGenerator()
        for item in items {
            let name = item.lastPathComponent
            let isFolder = (try? WriterPOSIX.linkStatus(item)).map(WriterPOSIX.isDirectory) ?? false
            var chosen = name
            for candidate in generator.candidates(for: name, isFolder: isFolder, strategy: .numbered).prefix(10_000)
                where !used.contains(candidate.lowercased()) {
                chosen = candidate
                break
            }
            used.insert(chosen.lowercased())
            names.append(chosen)
        }
        return names
    }

    /// Walks one selected item. `visit` receives each entry; items that cannot be read are
    /// reported to `failure`, which retries or skips them and throws to cancel the job.
    func walk(
        _ item: URL,
        rootName: String,
        visit: (ArchiveSourceEntry) async throws -> Void,
        failure: (URL, ExplorerError) async throws -> FailureDecision
    ) async throws {
        var visited = Set<String>()
        try await walk(item, baseFolder: item.deletingLastPathComponent(), archivePath: rootName, depth: 0, visited: &visited,
                       visit: visit, failure: failure)
    }

    private struct Scanned: Sendable {
        var entry: ArchiveSourceEntry?
        var error: ExplorerError?
        /// Children of a folder (names in archive order), `nil` for non-folders.
        var children: [String]?
        var realPath: String?
    }

    private func walk(
        _ url: URL,
        baseFolder: URL,
        archivePath: String,
        depth: Int,
        visited: inout Set<String>,
        visit: (ArchiveSourceEntry) async throws -> Void,
        failure: (URL, ExplorerError) async throws -> FailureDecision
    ) async throws {
        try Task.checkCancellation()
        if options.excludedPaths.contains(url.path) { return }
        if options.excludesDSStore, url.lastPathComponent == ".DS_Store" { return }
        let options = options
        var scanned: Scanned
        while true {
            scanned = try await io.run { Self.scan(url, baseFolder: baseFolder, archivePath: archivePath, options: options) }
            guard let error = scanned.error else { break }
            switch try await failure(url, error) {
            case .retry: continue
            case .skip: return
            }
        }
        guard let entry = scanned.entry else { return }
        try await visit(entry)
        guard let children = scanned.children else { return }
        // Loop protection for followed links: each real folder is entered once per branch.
        let real = scanned.realPath ?? url.path
        guard !visited.contains(real), depth < 512 else { return }
        visited.insert(real)
        defer { visited.remove(real) }
        for name in children {
            try await walk(url.appending(component: name), baseFolder: baseFolder, archivePath: archivePath + "/" + name, // posix-name: readdir name
                           depth: depth + 1, visited: &visited, visit: visit, failure: failure)
        }
    }

    /// Stats one item and lists it when it is a folder (blocking).
    private static func scan(_ url: URL, baseFolder: URL, archivePath: String, options: Options) -> Scanned {
        let info: Darwin.stat
        do {
            info = try WriterPOSIX.linkStatus(url)
        } catch {
            return Scanned(error: error)
        }
        var dataInfo = info
        let kind: ArchiveSourceEntry.Kind
        if WriterPOSIX.isSymbolicLink(info) {
            if options.followsSymbolicLinks {
                // A dangling link cannot be followed.
                guard let target = try? WriterPOSIX.status(url) else { return Scanned(error: ExplorerError(.notFound, url: url)) }
                dataInfo = target
                kind = WriterPOSIX.isDirectory(target) ? .directory : .file
            } else {
                do {
                    kind = .symbolicLink(target: try WriterPOSIX.readLink(url))
                } catch {
                    return Scanned(error: error)
                }
            }
        } else if WriterPOSIX.isDirectory(info) {
            kind = .directory
        } else if WriterPOSIX.isRegularFile(info) {
            kind = .file
        } else {
            // Sockets, FIFOs and devices cannot be archived (OPS-056).
            return Scanned(error: ExplorerError(.specialFile, url: url))
        }
        if kind == .file, access(url.path, R_OK) != 0 {
            return Scanned(error: ExplorerError.posix(errno, url: url))
        }
        let hardLink = kind == .file && dataInfo.st_nlink > 1
            ? ArchiveSourceEntry.HardLinkIdentity(device: dataInfo.st_dev, inode: UInt64(dataInfo.st_ino)) : nil
        let entry = ArchiveSourceEntry(
            url: url, baseFolder: baseFolder, archivePath: archivePath, kind: kind,
            size: kind == .file ? Int64(dataInfo.st_size) : 0,
            modificationDate: WriterPOSIX.modificationDate(dataInfo), accessDate: WriterPOSIX.accessDate(dataInfo),
            creationDate: WriterPOSIX.creationDate(dataInfo), permissions: UInt16(dataInfo.st_mode & 0o7777),
            hardLinkIdentity: hardLink
        )
        guard kind == .directory else { return Scanned(entry: entry) }
        let names: [String]
        do {
            names = try FileManager().contentsOfDirectory(atPath: url.path)
        } catch {
            return Scanned(error: ExplorerError(error, url: url))
        }
        let posix = NaturalCompare(numeric: false, locale: Locale(identifier: "en_US_POSIX"))
        return Scanned(entry: entry, children: names.sorted { posix.compare($0, $1) == .orderedAscending },
                       realPath: try? WriterPOSIX.realPath(url))
    }
}
