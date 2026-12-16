import Darwin
import ExplorerCore
import Foundation

/// Resolves symbolic links, Finder aliases, Windows `.lnk` files and internet shortcuts
/// (NAV-005, DEV-176, DEV-178, DEV-179, DEV-180, DEV-181).
///
/// Semantics (Windows and Finder):
/// - An alias to a folder navigates to the resolved target and the address bar shows the
///   target path (`.lnk` semantics); an alias to a file opens the target.
/// - A symbolic link to a folder keeps the link path (Up goes to the logical parent); only
///   operations that need the physical path resolve it.
/// - Resolution for display never shows UI or mounts volumes (`.withoutUI`, `.withoutMounting`);
///   when the user opens an alias whose server volume is not mounted, the caller asks
///   "Connect to “server” to open “X”?" first and then resolves with mounting allowed.
/// - A symlink chain stops after ``maximumHops`` links or when a (device, inode) pair repeats.
///
/// All methods are blocking; run them on an ``IOScheduler`` queue.
public struct LinkResolver: Sendable {
    /// The largest number of symbolic links followed in one chain (NAV-005).
    public static let maximumHops = 32

    /// Resolves a Finder alias file. Injectable for tests (default: Foundation).
    public typealias AliasResolving = @Sendable (_ url: URL, _ options: URL.BookmarkResolutionOptions) throws -> URL

    let resolveAliasFile: AliasResolving
    /// Reads an alias file's recorded target facts; injectable for tests.
    let aliasTargetInfo: @Sendable (URL) -> AliasTargetInfo
    /// The mounted volumes (alias volumes, Windows `.lnk` network targets); injectable for tests.
    let mountedVolumes: @Sendable () -> [VolumeClassifier.MountFacts]

    /// Creates a resolver; the defaults use Foundation's alias resolution and the kernel's
    /// mount table.
    public init(
        resolveAliasFile: @escaping AliasResolving = { url, options in try URL(resolvingAliasFileAt: url, options: options) },
        aliasTargetInfo: @escaping @Sendable (URL) -> AliasTargetInfo = { LinkResolver.targetInfo(ofAliasAt: $0) },
        mountedVolumes: @escaping @Sendable () -> [VolumeClassifier.MountFacts] = { VolumeClassifier.mountedVolumes() }
    ) {
        self.resolveAliasFile = resolveAliasFile
        self.aliasTargetInfo = aliasTargetInfo
        self.mountedVolumes = mountedVolumes
    }

    // MARK: - Symbolic links

    /// The destination of a symbolic link as stored (`readlink`, POSIX form, may be relative).
    public static func destinationOfSymbolicLink(at url: URL) throws(ExplorerError) -> String {
        BlockingCallGuard.check()
        return try POSIX.readLink(POSIX.path(url))
    }

    /// An absolute, logically normalized destination for a stored link destination.
    public static func absoluteDestination(_ destination: String, ofLinkAt linkPath: String) -> String {
        if destination.hasPrefix("/") { return Location.normalizedPath(destination) }
        return Location.normalizedPath(POSIX.parent(Location.normalizedPath(linkPath)) + "/" + destination)
    }

    /// Follows a chain of symbolic links to the first item that is not a link. Throws
    /// ``ExplorerError/Kind/notFound`` for a broken link or a loop (more than ``maximumHops``
    /// links, or a repeated (device, inode) pair), so the caller shows the can't-find error.
    public static func resolveSymbolicLinkChain(at url: URL) throws(ExplorerError) -> URL {
        BlockingCallGuard.check()
        var path = Location.normalizedPath(POSIX.path(url))
        var seen = Set<FileIdentity>()
        for _ in 0...maximumHops {
            let info: stat
            do {
                info = try POSIX.lstat(path)
            } catch {
                throw ExplorerError(.notFound, url: URL(filePath: path), itemName: FileNameCodec.display(url.lastPathComponent),
                                    domain: error.domain, code: error.code, posixCode: error.posixCode)
            }
            guard info.st_mode & S_IFMT == S_IFLNK else { return URL(filePath: path, directoryHint: info.st_mode & S_IFMT == S_IFDIR ? .isDirectory : .notDirectory) }
            let identity = FileIdentity(device: info.st_dev, inode: info.st_ino)
            guard seen.insert(identity).inserted else { break }
            let destination = try POSIX.readLink(path)
            path = absoluteDestination(destination, ofLinkAt: path)
        }
        throw ExplorerError(.notFound, url: url, itemName: FileNameCodec.display(url.lastPathComponent), domain: NSPOSIXErrorDomain,
                            code: Int(ELOOP), posixCode: ELOOP, underlyingDescription: String(cString: strerror(ELOOP)))
    }

    // MARK: - Aliases

    /// What is known about an alias's target without resolving it (bookmark resource values).
    public struct AliasTargetInfo: Sendable, Hashable {
        /// The target's POSIX path as recorded.
        public var targetPath: String?
        /// The target volume's name ("Projects").
        public var volumeName: String?
        /// The target volume's URL as recorded (`file:///Volumes/Projects/`).
        public var volumeURL: URL?
        /// The server the volume is mounted from (`smb://server/share`), when recorded.
        public var serverURL: URL?
        /// Whether the target was a folder.
        public var targetIsDirectory: Bool?

        public init(targetPath: String? = nil, volumeName: String? = nil, volumeURL: URL? = nil, serverURL: URL? = nil,
                    targetIsDirectory: Bool? = nil) {
            self.targetPath = targetPath
            self.volumeName = volumeName
            self.volumeURL = volumeURL
            self.serverURL = serverURL
            self.targetIsDirectory = targetIsDirectory
        }

        /// The name shown in "Connect to “server”": the server host, else the volume name.
        public var serverName: String? { serverURL?.host(percentEncoded: false) ?? volumeName }
    }

    /// The outcome of resolving an alias.
    public enum AliasResolution: Sendable, Hashable {
        /// The target; `isStale` asks the caller to refresh the alias file's bookmark.
        case resolved(URL, isStale: Bool)
        /// The target's volume is not mounted; opening needs "Connect to “server”…" (DEV-176).
        case needsMount(AliasTargetInfo)
        /// The target cannot be found (DEV-178); the recorded facts help Fix Alias.
        case broken(AliasTargetInfo)
    }

    /// Resolves an alias for display and validation: no UI, no mounting (DEV-176).
    public func resolveAliasForDisplay(at url: URL) -> AliasResolution {
        BlockingCallGuard.check()
        do {
            let target = try resolveAliasFile(url, [.withoutUI, .withoutMounting])
            return .resolved(target.standardizedFileURL, isStale: Self.isBookmarkStale(at: url))
        } catch {
            let info = aliasTargetInfo(url)
            // Only server volumes can be connected on demand; a missing local disk is broken.
            if info.serverURL != nil, let volume = info.volumeURL, !isMounted(volume) {
                return .needsMount(info)
            }
            return .broken(info)
        }
    }

    /// Resolves an alias the user opens. With `allowsMounting`, a target on an unmounted server
    /// volume is mounted through the system UI (the caller asked "Connect to …?" first).
    public func resolveAliasForOpening(at url: URL, allowsMounting: Bool) throws(ExplorerError) -> URL {
        BlockingCallGuard.check()
        switch resolveAliasForDisplay(at: url) {
        case .resolved(let target, _):
            return target
        case .needsMount(let info):
            guard allowsMounting else {
                throw ExplorerError(.network(.unreachable), url: url, itemName: info.serverName ?? FileNameCodec.display(url.lastPathComponent))
            }
            do {
                return try resolveAliasFile(url, []).standardizedFileURL
            } catch {
                throw ExplorerError(error, url: url)
            }
        case .broken(let info):
            throw ExplorerError(.notFound, url: info.targetPath.map { URL(filePath: $0) } ?? url,
                                itemName: FileNameCodec.display(url.lastPathComponent))
        }
    }

    /// The bookmark facts of an alias file (never resolves, never mounts).
    public static func targetInfo(ofAliasAt url: URL) -> AliasTargetInfo {
        guard let data = try? URL.bookmarkData(withContentsOf: url) else { return AliasTargetInfo() }
        let keys: Set<URLResourceKey> = [.pathKey, .volumeNameKey, .volumeURLKey, .isDirectoryKey, .volumeURLForRemountingKey]
        guard let values = URL.resourceValues(forKeys: keys, fromBookmarkData: data) else { return AliasTargetInfo() }
        return AliasTargetInfo(targetPath: values.path, volumeName: values.volumeName, volumeURL: values.volume,
                               serverURL: values.volumeURLForRemounting, targetIsDirectory: values.isDirectory)
    }

    static func isBookmarkStale(at url: URL) -> Bool {
        guard let data = try? URL.bookmarkData(withContentsOf: url) else { return false }
        var isStale = false
        _ = try? URL(resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &isStale)
        return isStale
    }

    func isMounted(_ volumeURL: URL) -> Bool {
        let path = Location.normalizedPath(POSIX.path(volumeURL))
        return mountedVolumes().contains { Location.normalizedPath($0.mountPoint) == path }
    }

    // MARK: - Windows shortcuts (DEV-181)

    /// The outcome of resolving a Windows `.lnk` file.
    public enum ShellLinkResolution: Sendable, Hashable {
        /// The target exists on this Mac.
        case resolved(URL)
        /// The target is on a server share that is not mounted (`\\server\share\…`).
        case needsConnection(server: String, share: String, remainder: String)
        /// The target cannot be found; `rawTarget` is shown in the alert (without Fix Alias).
        case unresolved(rawTarget: String)
    }

    /// Resolves a `.lnk` file: relative paths against the `.lnk` location, `\\server\share\…`
    /// against mounted SMB volumes, drive-letter paths against the volume that contains the
    /// `.lnk` or the user's drive-letter mapping (`advanced.driveLetters`, best effort).
    public func resolveShellLink(at url: URL, driveLetters: [String: URL] = [:]) throws(ExplorerError) -> ShellLinkResolution {
        BlockingCallGuard.check()
        let path = POSIX.path(url)
        guard let handle = FileHandle(forReadingAtPath: path) else { throw POSIX.error(path: path) }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: 1 << 20)) ?? Data()
        let link: ShellLinkParser.ShellLink
        do {
            link = try ShellLinkParser.parse(data)
        } catch {
            throw ExplorerError(.corrupt, url: url, domain: "de.macexplorer.ShellLink", code: 1, underlyingDescription: String(describing: error))
        }
        return resolve(link, linkPath: path, driveLetters: driveLetters)
    }

    /// Resolution of a parsed link (pure apart from existence checks).
    public func resolve(_ link: ShellLinkParser.ShellLink, linkPath: String, driveLetters: [String: URL] = [:]) -> ShellLinkResolution {
        let raw = link.displayTarget ?? link.relativePath ?? ""
        let folder = POSIX.parent(Location.normalizedPath(linkPath))
        if let relative = link.relativePath, !relative.isEmpty {
            let candidate = Location.normalizedPath(folder + "/" + Self.posixComponents(ofWindowsPath: relative).joined(separator: "/"))
            if POSIX.exists(candidate) { return .resolved(URL(filePath: candidate)) }
        }
        if let network = link.networkPath, let unc = Self.parseUNC(network) {
            if let mount = mountedVolumes().first(where: { Self.mountMatches($0, server: unc.server, share: unc.share) }) {
                let candidate = Location.normalizedPath(mount.mountPoint + "/" + Self.posixComponents(ofWindowsPath: unc.remainder).joined(separator: "/"))
                if POSIX.exists(candidate) { return .resolved(URL(filePath: candidate)) }
                return .unresolved(rawTarget: raw)
            }
            return .needsConnection(server: unc.server, share: unc.share, remainder: unc.remainder)
        }
        if let local = link.localPath, let drive = Self.driveLetterPath(local) {
            var roots: [String] = []
            if let mapped = driveLetters[drive.letter.uppercased()] { roots.append(Location.normalizedPath(POSIX.path(mapped))) }
            if let facts = try? VolumeClassifier.mountFacts(forPath: linkPath) {
                // The startup disk is one volume group: "/" reaches the Data volume's folders
                // through firmlinks (C:\Users\alex → /Users/alex), the Data mount point the rest.
                if facts.mountPoint == "/" || facts.mountPoint == FirmlinkTable.dataVolumeRoot {
                    roots += ["/", FirmlinkTable.dataVolumeRoot]
                } else {
                    roots.append(facts.mountPoint)
                }
            }
            for root in roots {
                let candidate = Location.normalizedPath(root + "/" + drive.components.joined(separator: "/"))
                if POSIX.exists(candidate) { return .resolved(URL(filePath: FirmlinkTable.current.userFacingPath(candidate))) }
            }
        }
        return .unresolved(rawTarget: raw)
    }

    /// `\\server\share\rest` split into its parts.
    static func parseUNC(_ path: String) -> (server: String, share: String, remainder: String)? {
        guard path.hasPrefix("\\\\") else { return nil }
        let parts = path.dropFirst(2).split(separator: "\\", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        return (parts[0], parts[1], parts.count > 2 ? parts[2] : "")
    }

    /// `C:\Photos\x.jpg` → letter "C", components ["Photos", "x.jpg"].
    static func driveLetterPath(_ path: String) -> (letter: String, components: [String])? {
        let characters = Array(path)
        guard characters.count >= 2, characters[0].isLetter, characters[1] == ":" else { return nil }
        return (String(characters[0]), posixComponents(ofWindowsPath: String(path.dropFirst(2))))
    }

    /// The POSIX components of a Windows path (backslashes and slashes separate components; a
    /// component's `/`… none occur in Windows names).
    static func posixComponents(ofWindowsPath path: String) -> [String] {
        path.split(whereSeparator: { $0 == "\\" || $0 == "/" }).map(String.init).filter { !$0.isEmpty }
    }

    /// Whether a mounted SMB volume serves `\\server\share` (`//user@server/share`).
    static func mountMatches(_ facts: VolumeClassifier.MountFacts, server: String, share: String) -> Bool {
        guard !facts.isLocal else { return false }
        var from = facts.mountedFrom
        guard from.hasPrefix("//") else { return false }
        from.removeFirst(2)
        if let at = from.firstIndex(of: "@") { from = String(from[from.index(after: at)...]) }
        let parts = from.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return false }
        func host(_ name: String) -> String {
            var name = name.lowercased()
            for suffix in ["._smb._tcp.local", ".local"] where name.hasSuffix(suffix) { name.removeLast(suffix.count) }
            return name
        }
        let mountedShare = parts[1].removingPercentEncoding ?? parts[1]
        return host(parts[0]) == host(server) && mountedShare.caseInsensitiveCompare(share) == .orderedSame
    }

    // MARK: - Opening (DEV-176)

    /// What opening an item does.
    public enum OpenAction: Sendable, Hashable {
        /// Navigate to a folder. `keepsLinkPath` is true for symbolic links (the address bar
        /// keeps the link path) and false for aliases (it shows the target path).
        case navigate(URL, keepsLinkPath: Bool)
        /// Open a file with its default app.
        case openFile(URL)
        /// Open an address with the default handler; `requiresConfirmation` for schemes outside
        /// the allowlist (DEV-180).
        case openAddress(URL, requiresConfirmation: Bool)
        /// Ask "Connect to “server” to open “X”?" and resolve again with mounting allowed.
        case connect(server: String, AliasTargetInfo)
        /// Ask to connect to a Windows share (`\\server\share`).
        case connectToShare(server: String, share: String, remainder: String)
        /// The target is missing (DEV-178): show the alert with the raw target.
        case broken(rawTarget: String?)
    }

    /// Decides what opening `item` does (aliases, symbolic links, `.lnk`, internet shortcuts;
    /// any other item opens or navigates to itself).
    public func openAction(for item: FileItem, driveLetters: [String: URL] = [:]) -> OpenAction {
        BlockingCallGuard.check()
        switch item.kind {
        case .alias:
            switch resolveAliasForDisplay(at: item.url) {
            case .resolved(let target, _):
                return Self.isDirectory(target) ? .navigate(target, keepsLinkPath: false) : .openFile(target)
            case .needsMount(let info):
                return .connect(server: info.serverName ?? "", info)
            case .broken(let info):
                return .broken(rawTarget: info.targetPath)
            }
        case .symlink:
            do {
                let target = try Self.resolveSymbolicLinkChain(at: item.url)
                return Self.isDirectory(target) ? .navigate(item.url, keepsLinkPath: true) : .openFile(item.url)
            } catch {
                return .broken(rawTarget: try? POSIX.readLink(POSIX.path(item.url)))
            }
        case .folder, .volume:
            return .navigate(item.url, keepsLinkPath: false)
        default:
            let fileExtension = item.fileExtension.lowercased()
            if InternetShortcutReader.fileExtensions.contains(fileExtension) {
                guard let shortcut = try? InternetShortcutReader.read(at: item.url) else { return .broken(rawTarget: nil) }
                return .openAddress(shortcut.url, requiresConfirmation: shortcut.requiresConfirmation)
            }
            if fileExtension == "lnk" {
                switch (try? resolveShellLink(at: item.url, driveLetters: driveLetters)) ?? .unresolved(rawTarget: "") {
                case .resolved(let target):
                    return Self.isDirectory(target) ? .navigate(target, keepsLinkPath: false) : .openFile(target)
                case .needsConnection(let server, let share, let remainder):
                    return .connectToShare(server: server, share: share, remainder: remainder)
                case .unresolved(let raw):
                    return .broken(rawTarget: raw)
                }
            }
            return .openFile(item.url)
        }
    }

    /// "Connect to “server” to open “X”?" / „Mit „server“ verbinden, um „X“ zu öffnen?“ (DEV-176).
    public static func connectPrompt(server: String, itemName: String) -> String {
        loc("fs.link.connectPrompt \(server) \(itemName)")
    }

    /// The title of `file.openFileLocation` for aliases and links: "Show Original" / „Original zeigen“.
    public static var showOriginalTitle: String { loc("fs.link.showOriginal") }

    static func isDirectory(_ url: URL) -> Bool {
        var info = stat()
        return systemStat(POSIX.path(url), &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
    }
}

/// The identity of a file-system object: device and inode (resource identity, NAV-001).
public struct FileIdentity: Sendable, Hashable, Codable {
    public var device: Int32
    public var inode: UInt64

    public init(device: Int32, inode: UInt64) {
        self.device = device
        self.inode = inode
    }

    /// The identity of the item at `path` (`lstat`; `followsLinks` uses `stat`).
    public static func of(path: String, followsLinks: Bool = false) throws(ExplorerError) -> FileIdentity {
        let info = followsLinks ? try POSIX.stat(path) : try POSIX.lstat(path)
        return FileIdentity(device: info.st_dev, inode: info.st_ino)
    }
}
