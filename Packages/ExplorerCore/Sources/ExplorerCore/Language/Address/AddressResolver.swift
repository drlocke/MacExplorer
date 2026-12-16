import Foundation
import UniformTypeIdentifiers

/// Resolves text typed into the address bar, the Go to Folder sheet or Paste and Go (NAV-040 …
/// NAV-053, NAV-G004, NAV-007, DEV-115, SEARCH-G011).
///
/// The pipeline is deterministic and the first match wins (NAV-051):
/// 1. normalize (``normalize(_:)``),
/// 2. expand variables (``expandVariables(in:context:)``),
/// 3. special forms: known-scheme URLs, `shell:`, `::{GUID}`, UNC `\\`, `tag:`, drive letters in
///    drive-letter mode,
/// 4. absolute paths (`/`, `~`, `~user`),
/// 5. relative paths that exist below the current folder,
/// 6. known location names ("This Mac", „Papierkorb“ …),
/// 7. program names (`cmd`, `notepad`, app names, tools on the login-shell `PATH`),
/// 8. `www.` and domain-like input, unknown schemes with a handler,
/// 9. the can't-find error with the colon fallback and a close-match suggestion.
///
/// All file-system access goes through the injected ``FileSystemProbe`` (implemented in
/// ExplorerModel on top of `FileSystemAccess`), so the resolver is table-tested without disks.
public struct AddressResolver: Sendable {
    // MARK: - Probe

    /// What the resolver needs to know about the file system and installed apps. Every call runs
    /// off the main actor and must never trigger a privacy prompt for folders the user did not
    /// type.
    public protocol FileSystemProbe: Sendable {
        /// The item at `url` (following nothing), or `nil` when it does not exist.
        func item(at url: URL) async -> ProbedItem?
        /// The children of a folder (for localized names and close matches); empty when the
        /// folder cannot be listed.
        func children(of folder: URL) async -> [ProbedChild]
        /// The home folder of another user (`~user`).
        func homeDirectory(forUser name: String) async -> URL?
        /// An app by name, case-insensitive, including localized display names.
        func applicationURL(named name: String) async -> URL?
        /// A command-line tool on the login-shell `PATH`.
        func executableURL(named name: String) async -> URL?
        /// Whether some app handles URLs with this scheme.
        func canOpenURLs(withScheme scheme: String) async -> Bool
    }

    /// A probed file-system item.
    public struct ProbedItem: Hashable, Sendable {
        /// What the item is.
        public enum Kind: Hashable, Sendable {
            /// A folder (packages count as packages).
            case folder
            /// A bundle shown as a file (`.app`, `.rtfd` …).
            case package
            /// A regular file.
            case file
            /// A Finder alias; `target` is its resolved target (if resolvable).
            case alias(target: URL?, targetIsFolder: Bool)
        }

        /// What the item is.
        public var kind: Kind
        /// The on-disk (true-case) URL, when the probe canonicalized it (NAV-004).
        public var canonicalURL: URL?

        /// A probed item.
        public init(kind: Kind, canonicalURL: URL? = nil) {
            self.kind = kind
            self.canonicalURL = canonicalURL
        }
    }

    /// A child of a folder.
    public struct ProbedChild: Hashable, Sendable {
        /// The POSIX name.
        public var name: String
        /// The localized name (`Schreibtisch` for `Desktop`), if it differs.
        public var localizedName: String?
        /// Whether the child is a folder.
        public var isFolder: Bool

        /// A child.
        public init(name: String, localizedName: String? = nil, isFolder: Bool) {
            self.name = name
            self.localizedName = localizedName
            self.isFolder = isFolder
        }
    }

    /// How archives open (`files.archives.open`).
    public enum ArchiveOpenMode: String, Hashable, Codable, Sendable, CaseIterable {
        /// Browse the archive like a folder (NAV-007, default).
        case asFolder
        /// Open the archive with its default app (Archive Utility).
        case archiveUtility
    }

    // MARK: - Context

    /// Everything the pure resolver needs besides the probe.
    public struct Context: Sendable {
        /// The location of the tab (relative input resolves against it).
        public var currentLocation: Location
        /// The user's home folder (`~`).
        public var homeDirectory: URL
        /// The temporary folder (`%TEMP%`, `shell:Temporary`).
        public var temporaryDirectory: URL
        /// The account name (`%USERNAME%`, typing the name opens the home folder).
        public var userName: String
        /// The computer name (`%COMPUTERNAME%`).
        public var computerName: String
        /// The process environment merged with the login-shell environment (real values win).
        public var environment: [String: String]
        /// The UI language for location names (English is always accepted too).
        public var language: String
        /// `advanced.interpretDriveLetters`.
        public var interpretsDriveLetters: Bool
        /// Drive letters (upper case, without colon) → volume roots; `C` defaults to `/`.
        public var driveLetters: [String: URL]
        /// Mounted network shares (already mounted shares navigate at once, NAV-049).
        public var mountedShares: [NetworkPathParser.MountedShare]
        /// The names of mounted volumes → their roots (NAV-045).
        public var volumes: [String: URL]
        /// `files.archives.open`.
        public var archiveOpenMode: ArchiveOpenMode
        /// Folders known only at run time (SendTo, Templates, Saved Searches, Screenshots,
        /// OneDrive, iCloud Drive).
        public var providedFolders: [KnownFolderTable.ProvidedFolder: URL]
        /// The tag registry (typed `tag:red` resolves to the registry spelling).
        public var knownTags: [TagRef]
        /// The scope of new searches from URLs without scope; `nil` = the current folder.
        public var defaultSearchScope: SearchScope?
        /// The search option snapshot for searches opened from URLs.
        public var searchOptions: SearchOptions
        /// Names of user-created libraries by `LibraryID` raw value, so the library edit text
        /// `Libraries/<name>` resolves (NAV-031); the four well-known libraries need no entry.
        public var libraryNames: [String: String]

        /// A context; only the current location and the home folder are required.
        public init(
            currentLocation: Location,
            homeDirectory: URL,
            temporaryDirectory: URL = URL(fileURLWithPath: "/tmp", isDirectory: true),
            userName: String = "",
            computerName: String = "",
            environment: [String: String] = [:],
            language: String = AQSKeywordTable.Language.current.rawValue,
            interpretsDriveLetters: Bool = false,
            driveLetters: [String: URL] = ["C": URL(fileURLWithPath: "/", isDirectory: true)],
            mountedShares: [NetworkPathParser.MountedShare] = [],
            volumes: [String: URL] = [:],
            archiveOpenMode: ArchiveOpenMode = .asFolder,
            providedFolders: [KnownFolderTable.ProvidedFolder: URL] = [:],
            knownTags: [TagRef] = [],
            defaultSearchScope: SearchScope? = nil,
            searchOptions: SearchOptions = SearchOptions(),
            libraryNames: [String: String] = [:]
        ) {
            self.currentLocation = currentLocation
            self.homeDirectory = homeDirectory
            self.temporaryDirectory = temporaryDirectory
            self.userName = userName
            self.computerName = computerName
            self.environment = environment
            self.language = language
            self.interpretsDriveLetters = interpretsDriveLetters
            self.driveLetters = driveLetters
            self.mountedShares = mountedShares
            self.volumes = volumes
            self.archiveOpenMode = archiveOpenMode
            self.providedFolders = providedFolders
            self.knownTags = knownTags
            self.defaultSearchScope = defaultSearchScope
            self.searchOptions = searchOptions
            self.libraryNames = libraryNames
        }

        /// The folder relative input resolves against (NAV-041): the current folder; the search
        /// scope folder in search results; the folder that contains an archive; the home folder
        /// in virtual locations.
        public var baseFolder: URL {
            switch currentLocation {
            case .folder(let url): return url
            case .search(let request):
                if case .folder(let url) = request.scope { return url }
                return homeDirectory
            case .archive(let url, _): return url.deletingLastPathComponent()
            case .special(.applications): return URL(fileURLWithPath: "/Applications", isDirectory: true)
            case .special(.utilities): return URL(fileURLWithPath: "/Applications/Utilities", isDirectory: true)
            default: return homeDirectory
            }
        }
    }

    /// The file-system and app probe.
    public let probe: any FileSystemProbe

    /// A resolver over `probe`.
    public init(probe: any FileSystemProbe) {
        self.probe = probe
    }

    // MARK: - Resolution

    /// Resolves an input (NAV-051).
    public func resolve(_ input: String, context: Context) async -> AddressResolution {
        let normalized = Self.normalize(input)
        let original = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.text.isEmpty else { return .notFound(.init(input: original)) }

        let expansion = Self.expandVariables(in: normalized.text, context: context)
        var text = expansion.text
        var trailingSlash = normalized.hadTrailingSlash
        if expansion.didExpand {
            let renormalized = Self.normalize(text)
            text = renormalized.text
            trailingSlash = trailingSlash || renormalized.hadTrailingSlash
        }

        if !normalized.isForcedRelative, let special = await resolveSpecialForm(text, original: original, context: context) {
            return special
        }

        if text.hasPrefix("/") || text.hasPrefix("~") {
            if let url = await absoluteURL(for: text, context: context) {
                if let resolution = await resolvePath(url, trailingSlash: trailingSlash, context: context) { return resolution }
                if text.contains("\\"), let unescaped = await absoluteURL(for: Self.shellUnescaped(text), context: context),
                   let resolution = await resolvePath(unescaped, trailingSlash: trailingSlash, context: context) {
                    return resolution
                }
                return .notFound(.init(input: original, suggestion: await notFoundSuggestion(for: url, context: context)))
            }
            // `~name` without such a user is an ordinary relative name (`~$draft.docx`).
            if text.hasPrefix("/") { return .notFound(.init(input: original)) }
        }

        let relative = normalized.isForcedRelative ? String(text.dropFirst(2)) : text
        if relative == "." || relative.isEmpty { return .reload }
        let base = context.baseFolder
        let joined = Self.join(base, relative)
        if let resolution = await resolvePath(joined, trailingSlash: trailingSlash, context: context) {
            return resolution
        }
        if relative.contains("\\"), let resolution = await resolvePath(Self.join(base, Self.shellUnescaped(relative)), trailingSlash: trailingSlash, context: context) {
            return resolution
        }
        if normalized.isForcedRelative {
            return .notFound(.init(input: original, suggestion: await notFoundSuggestion(for: joined, context: context)))
        }

        if let named = resolveNamespaceName(text, context: context) { return named }
        if let program = await resolveProgram(text, context: context) { return program }
        if let web = await resolveWebOrHandler(text) { return web }

        return .notFound(.init(input: original, suggestion: await notFoundSuggestion(relative: relative, joined: joined, base: base, context: context)))
    }

    static func join(_ base: URL, _ relative: String) -> URL {
        let path = base.path(percentEncoded: false)
        let combined = (path.hasSuffix("/") ? path : path + "/") + relative
        return URL(fileURLWithPath: logicallyStandardized(collapsedSlashes(combined)))
    }

    /// Expands `~` and `~user`.
    func absoluteURL(for text: String, context: Context) async -> URL? {
        if text == "~" { return context.homeDirectory }
        if text.hasPrefix("~/") {
            return Self.join(context.homeDirectory, String(text.dropFirst(2)))
        }
        if text.hasPrefix("~") {
            let rest = text.dropFirst()
            let user = rest.prefix { $0 != "/" }
            guard let home = await probe.homeDirectory(forUser: String(user)) else { return nil }
            let remainder = rest.dropFirst(user.count).drop { $0 == "/" }
            return remainder.isEmpty ? home : Self.join(home, String(remainder))
        }
        return URL(fileURLWithPath: Self.logicallyStandardized(text))
    }

    // MARK: Paths

    /// Resolves an absolute path, walking component by component when the literal path does not
    /// exist: archives end the file-system part (NAV-007) and components may be typed in their
    /// localized form (DEV-115, NAV-041).
    func resolvePath(_ url: URL, trailingSlash: Bool, context: Context) async -> AddressResolution? {
        if let item = await probe.item(at: url) {
            return resolution(for: item, at: item.canonicalURL ?? url, trailingSlash: trailingSlash, context: context)
        }
        let components = url.pathComponents.dropFirst()
        var current = URL(fileURLWithPath: "/", isDirectory: true)
        var position = components.startIndex
        while position < components.endIndex {
            let component = components[position]
            let candidate = current.appending(component: component) // posix-name: a component of the typed POSIX path
            let remaining = components[components.index(after: position)...]
            if let item = await probe.item(at: candidate) {
                switch item.kind {
                case .folder:
                    current = item.canonicalURL ?? candidate
                case .alias(let target?, true):
                    current = target
                case .file where Self.isArchive(candidate) && !remaining.isEmpty:
                    return .navigate(.archive(archiveURL: item.canonicalURL ?? candidate, innerPath: remaining.joined(separator: "/")))
                case .package where !remaining.isEmpty:
                    current = item.canonicalURL ?? candidate
                default:
                    guard remaining.isEmpty else { return nil }
                    return resolution(for: item, at: item.canonicalURL ?? candidate, trailingSlash: trailingSlash, context: context)
                }
            } else {
                let children = await probe.children(of: current)
                let wanted = component.precomposedStringWithCanonicalMapping
                guard let match = children.first(where: { child in
                    guard let localized = child.localizedName else { return false }
                    return localized.precomposedStringWithCanonicalMapping.compare(wanted, options: [.caseInsensitive]) == .orderedSame
                }) else { return nil }
                let next = current.appending(component: match.name) // posix-name: the on-disk name of the matched child
                if remaining.isEmpty {
                    if let item = await probe.item(at: next) {
                        return resolution(for: item, at: item.canonicalURL ?? next, trailingSlash: trailingSlash, context: context)
                    }
                    return match.isFolder ? .navigate(.folder(next)) : .openFile(next)
                }
                current = next
            }
            position = components.index(after: position)
        }
        return .navigate(.folder(current))
    }

    func resolution(for item: ProbedItem, at url: URL, trailingSlash: Bool, context: Context) -> AddressResolution {
        switch item.kind {
        case .folder:
            return .navigate(.folder(url))
        case .package:
            return trailingSlash ? .navigate(.folder(url)) : .openFile(url)
        case .file:
            if Self.isArchive(url), context.archiveOpenMode == .asFolder {
                return .navigate(.archive(archiveURL: url, innerPath: ""))
            }
            return .openFile(url)
        case .alias(let target, let targetIsFolder):
            if let target, targetIsFolder { return .navigate(.folder(target)) }
            return .openFile(url)
        }
    }

    /// Whether a file is an archive MacExplorer browses (NAV-007, DEV-078, DEV-079).
    public static func isArchive(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        let multipart = [".tar.gz", ".tar.bz2", ".tar.xz", ".tar.zst", ".tgz", ".tbz2", ".txz", ".tzst"]
        if multipart.contains(where: { name.hasSuffix($0) }) { return true }
        let ext = url.pathExtension.lowercased()
        let known: Set<String> = ["zip", "7z", "tar", "gz", "bz2", "xz", "rar", "cab", "xar", "cpio", "lha", "lzh", "ar"]
        if known.contains(ext) { return true }
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext) else { return false }
        if type.conforms(to: .diskImage) { return false }
        return type.conforms(to: .archive)
    }

    // MARK: Special forms

    func resolveSpecialForm(_ text: String, original: String, context: Context) async -> AddressResolution? {
        if NetworkPathParser.isUNC(text) {
            if text == "\\\\" { return .navigate(.network) }
            return resolveNetwork(text, original: original, context: context)
        }
        if text.hasPrefix("::{") {
            guard let location = KnownFolderTable.clsidLocation(String(text.dropFirst(2))) else {
                return .notFound(.init(input: original))
            }
            return .navigate(location)
        }
        if context.interpretsDriveLetters, Self.isDriveLetterInput(text) {
            guard let url = driveURL(text, context: context) else { return .notFound(.init(input: original)) }
            if let resolution = await resolvePath(url, trailingSlash: false, context: context) { return resolution }
            return .notFound(.init(input: original, suggestion: await notFoundSuggestion(for: url, context: context)))
        }
        guard let scheme = Self.scheme(of: text) else { return nil }
        let lower = scheme.lowercased()
        let rest = String(text.dropFirst(scheme.count + 1))
        switch lower {
        case "http", "https", "ftp", "sftp", "mailto":
            return URL(string: text).map { .openURL($0) } ?? .notFound(.init(input: original))
        case "vnc", "rdp", "ssh":
            guard let url = URL(string: text) else { return .notFound(.init(input: original)) }
            return await probe.canOpenURLs(withScheme: lower) ? .openURL(url) : .notFound(.init(input: original, reason: .noHandler))
        case "smb", "cifs", "afp", "nfs", "file":
            return resolveNetwork(text, original: original, context: context)
        case "shell":
            return await resolveShell(rest, original: original, context: context)
        case "search-ms":
            return resolveSearchURL(text, context: context).map { .navigate($0) } ?? .notFound(.init(input: original))
        case "macexplorer":
            return await resolveMacExplorerURL(text, original: original, context: context)
        case "tag":
            var name = rest.trimmingCharacters(in: .whitespaces)
            name = Self.unquoted(name)
            guard !name.isEmpty else { return .notFound(.init(input: original)) }
            let wanted = TagRef(name: name)
            let tag = context.knownTags.first { $0 == wanted } ?? wanted
            return .navigate(.tag(tag))
        case "x-apple.systempreferences":
            return URL(string: text).map { .openSystemSettings($0) } ?? .notFound(.init(input: original))
        default:
            if lower.hasPrefix("x-apple-") {
                return URL(string: text).map { .openURL($0) } ?? .notFound(.init(input: original))
            }
            return nil
        }
    }

    func resolveNetwork(_ text: String, original: String, context: Context) -> AddressResolution {
        switch NetworkPathParser.parse(text) {
        case .rejectedDevicePath?:
            return .notFound(.init(input: original, reason: .windowsDevicePath))
        case .remoteAccess(let url)?:
            return .openURL(url)
        case .address(let address)?:
            if address.isHostOnly {
                let host = NetworkHost(name: address.host, hostName: address.host, serviceTypes: address.scheme == "smb" ? ["_smb._tcp"] : [])
                return .navigate(.networkHost(host))
            }
            if let local = NetworkPathParser.mountedURL(for: address, mounts: context.mountedShares) {
                return .navigate(.folder(local))
            }
            if address.scheme == "ftp" || address.scheme == "http" || address.scheme == "https", !NetworkPathParser.isUNC(text) {
                return address.fullURL.map { .openURL($0) } ?? .notFound(.init(input: original))
            }
            guard let mount = address.mountURL else { return .notFound(.init(input: original)) }
            return .mount(mount, innerPath: address.innerPath)
        case nil:
            return .notFound(.init(input: original))
        }
    }

    func resolveShell(_ rest: String, original: String, context: Context) async -> AddressResolution {
        let body = rest.trimmingCharacters(in: .whitespaces)
        if body.hasPrefix("::{") {
            guard let location = KnownFolderTable.clsidLocation(String(body.dropFirst(2))) else { return .notFound(.init(input: original)) }
            return .navigate(location)
        }
        let separator = body.firstIndex { $0 == "/" || $0 == "\\" }
        let name = separator.map { String(body[..<$0]) } ?? body
        let subpath = separator.map { String(body[body.index(after: $0)...]).replacingOccurrences(of: "\\", with: "/") } ?? ""
        guard let entry = KnownFolderTable.shellEntry(named: name) else {
            return .notFound(.init(input: original, reason: .noWindowsEquivalent))
        }
        guard let resolved = target(entry.target, context: context) else {
            return .notFound(.init(input: original, reason: .noWindowsEquivalent))
        }
        if case .navigate(.folder(let url), _, _) = resolved, !subpath.isEmpty {
            let joined = Self.join(url, subpath)
            return await resolvePath(joined, trailingSlash: false, context: context) ?? .notFound(.init(input: original))
        }
        return resolved
    }

    /// The resolution of a known-folder target.
    func target(_ target: KnownFolderTable.Target, context: Context) -> AddressResolution? {
        switch target {
        case .home(let relative):
            return .navigate(.folder(relative.isEmpty ? context.homeDirectory : Self.join(context.homeDirectory, relative)))
        case .absolute(let path):
            return .navigate(.folder(URL(fileURLWithPath: path, isDirectory: true)))
        case .location(let location):
            return .navigate(location)
        case .homeSection(let section):
            return .navigate(.home, section: section)
        case .systemSettings(let text):
            return URL(string: text).map { .openSystemSettings($0) }
        case .provided(let folder):
            guard let url = context.providedFolders[folder] else {
                return folder == .screenshots ? .navigate(.folder(Self.join(context.homeDirectory, "Desktop"))) : nil
            }
            return .navigate(.folder(url))
        case .airDrop:
            return .openAirDrop
        case .noEquivalent:
            return nil
        }
    }

    // MARK: Search and app URLs (NAV-050, plan §7)

    func resolveSearchURL(_ text: String, context: Context) -> Location? {
        guard let decoded = SearchURLCodec.decode(text, windowsPathMapper: { windowsPath($0, context: context) }) else { return nil }
        let defaultScope = context.defaultSearchScope ?? SearchScope(location: context.currentLocation.searchBaseLocation, includesSubfolders: true)
        return decoded.location(defaultScope: defaultScope, options: context.searchOptions)
    }

    /// Maps a Windows path of a `search-ms:` crumb: drive letters (when that mode is on and the
    /// letter is assigned), known-folder GUIDs and mounted UNC shares.
    func windowsPath(_ path: String, context: Context) -> URL? {
        let trimmed = path.trimmingCharacters(in: .whitespaces)
        if let guid = trimmed.range(of: #"\{[0-9A-Fa-f-]{36}\}"#, options: .regularExpression),
           let target = KnownFolderTable.knownFolder(String(trimmed[guid])),
           case .navigate(.folder(let url), _, _)? = self.target(target, context: context) {
            return url
        }
        if NetworkPathParser.isUNC(trimmed), case .address(let address)? = NetworkPathParser.parse(trimmed) {
            return NetworkPathParser.mountedURL(for: address, mounts: context.mountedShares)
        }
        if context.interpretsDriveLetters, let url = driveURL(trimmed, context: context) {
            return url
        }
        return nil
    }

    func resolveMacExplorerURL(_ text: String, original: String, context: Context) async -> AddressResolution {
        if let location = resolveSearchURL(text, context: context) { return .navigate(location) }
        guard let components = URLComponents(string: text) else { return .notFound(.init(input: original)) }
        let path = components.queryItems?.first { $0.name == "path" }?.value
        switch components.host?.lowercased() {
        case "open":
            guard let path, path.hasPrefix("/") || path.hasPrefix("~") else { return .notFound(.init(input: original)) }
            guard let url = await absoluteURL(for: path, context: context) else { return .notFound(.init(input: original)) }
            return await resolvePath(url, trailingSlash: false, context: context) ?? .notFound(.init(input: original))
        case "reveal":
            guard let path, path.hasPrefix("/") || path.hasPrefix("~") else { return .notFound(.init(input: original)) }
            guard let url = await absoluteURL(for: path, context: context), await probe.item(at: url) != nil else {
                return .notFound(.init(input: original))
            }
            return .navigate(.folder(url.deletingLastPathComponent()), selecting: [ItemID(url: url)])
        default:
            return .notFound(.init(input: original))
        }
    }

    // MARK: Drive letters (NAV-053)

    /// `C:\…`, `C:/…` or a bare `C:` (only these forms are drive letters, NAV-G004).
    public static func isDriveLetterInput(_ text: String) -> Bool {
        let scalars = Array(text.unicodeScalars.prefix(3))
        guard scalars.count >= 2, scalars[0].isASCII, CharacterSet.letters.contains(scalars[0]), scalars[1] == ":" else { return false }
        return scalars.count == 2 || scalars[2] == "\\" || scalars[2] == "/"
    }

    func driveURL(_ text: String, context: Context) -> URL? {
        let scalars = Array(text.unicodeScalars)
        guard scalars.count >= 2, scalars[0].isASCII, CharacterSet.letters.contains(scalars[0]), scalars[1] == ":" else { return nil }
        guard scalars.count == 2 || scalars[2] == "\\" || scalars[2] == "/" else { return nil }
        let letter = String(scalars[0]).uppercased()
        guard let root = context.driveLetters[letter] else { return nil }
        let rest = String(text.dropFirst(2)).replacingOccurrences(of: "\\", with: "/")
        let trimmed = rest.drop { $0 == "/" }
        return trimmed.isEmpty ? root : Self.join(root, String(trimmed))
    }

    // MARK: Namespace names (NAV-045)

    func resolveNamespaceName(_ text: String, context: Context) -> AddressResolution? {
        if let library = resolveLibraryPath(text, context: context) { return library }
        if let entry = KnownFolderTable.namespaceEntry(named: text, language: context.language),
           let resolution = target(entry.target, context: context) {
            return resolution
        }
        let wanted = text.precomposedStringWithCanonicalMapping
        func same(_ name: String) -> Bool {
            name.precomposedStringWithCanonicalMapping.compare(wanted, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
        if same(context.homeDirectory.lastPathComponent) || (!context.userName.isEmpty && same(context.userName)) {
            return .navigate(.folder(context.homeDirectory))
        }
        if let volume = context.volumes.first(where: { same($0.key) }) {
            return .navigate(.folder(volume.value))
        }
        return nil
    }

    /// `Libraries/<name>` (also `Bibliotheken/Musik` and `Libraries\<name>`): the edit text of
    /// a library (NAV-031). The library name is compared with the well-known library names in
    /// English and the UI language and with ``Context/libraryNames``, ignoring case and
    /// diacritics; `Libraries/` alone opens the Libraries root.
    func resolveLibraryPath(_ text: String, context: Context) -> AddressResolution? {
        guard let separator = text.firstIndex(where: { $0 == "/" || $0 == "\\" }) else { return nil }
        guard let entry = KnownFolderTable.namespaceEntry(named: String(text[..<separator]), language: context.language),
              entry.target == .location(.libraries) else { return nil }
        let name = text[text.index(after: separator)...].trimmingCharacters(in: CharacterSet(charactersIn: "/\\").union(.whitespaces))
        if name.isEmpty { return .navigate(.libraries) }
        return Self.libraryID(named: name, context: context).map { .navigate(.library($0)) }
    }

    /// The library called `name` (English or UI-language name of a well-known library, or a
    /// user-created library of ``Context/libraryNames``).
    static func libraryID(named name: String, context: Context) -> LibraryID? {
        let wanted = name.precomposedStringWithCanonicalMapping
        func same(_ candidate: String) -> Bool {
            candidate.precomposedStringWithCanonicalMapping.compare(wanted, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
        for id in LibraryID.wellKnown {
            let english = LocalizationOverride.withLanguage("en") { Location.wellKnownLibraryName(id) }
            let localized = LocalizationOverride.withLanguage(context.language) { Location.wellKnownLibraryName(id) }
            if [english, localized].contains(where: { $0.map(same) ?? false }) { return id }
        }
        return context.libraryNames
            .sorted { $0.key < $1.key }
            .first { same($0.value) }
            .map { LibraryID(rawValue: $0.key) }
    }

    // MARK: Programs (NAV-047)

    /// Shell aliases that open the terminal app at the current folder.
    public static let terminalAliases: Set<String> = ["cmd", "powershell", "pwsh", "wt", "terminal", "term", "bash", "zsh", "sh"]

    /// Windows program aliases and the Mac apps they launch.
    public static let windowsAppAliases: [String: String] = [
        "notepad": "TextEdit",
        "calc": "Calculator",
        "taskmgr": "Activity Monitor",
        "mspaint": "Preview",
    ]

    func resolveProgram(_ text: String, context: Context) async -> AddressResolution? {
        let tokens = Self.commandTokens(text)
        guard let command = tokens.first else { return nil }
        let arguments = Array(tokens.dropFirst())
        let lower = command.lowercased()
        let folder = context.baseFolder
        if Self.terminalAliases.contains(lower) {
            return arguments.isEmpty ? .openTerminal(folder: folder) : .runInTerminal(command: text, folder: folder)
        }
        switch lower {
        case "control":
            // `control printers` opens Devices and Printers on Windows; everything else the
            // Control Panel (NAV-170).
            let printers = arguments.first?.caseInsensitiveCompare("printers") == .orderedSame
            return URL(string: printers ? KnownFolderTable.printersSettingsURL : KnownFolderTable.systemSettingsURL).map { .openSystemSettings($0) }
        case "regedit":
            return .notFound(.init(input: text, reason: .noWindowsEquivalent))
        case "explorer":
            guard let path = arguments.first else { return .newWindow(context.currentLocation) }
            let resolved = await resolve(path, context: context)
            if case .navigate(let location, _, _) = resolved { return .newWindow(location) }
            return resolved
        default:
            break
        }
        if let appName = Self.windowsAppAliases[lower] {
            guard let app = await probe.applicationURL(named: appName) else { return nil }
            return .launchApp(app, arguments: arguments)
        }
        if !arguments.isEmpty, let app = await probe.applicationURL(named: text) {
            return .launchApp(app, arguments: [])
        }
        if let app = await probe.applicationURL(named: command) {
            return .launchApp(app, arguments: arguments)
        }
        if await probe.executableURL(named: command) != nil {
            return .runInTerminal(command: text, folder: folder)
        }
        return nil
    }

    // MARK: Web and handlers (NAV-048)

    /// Top-level domains that make `name.tld` input open in the browser. Domains that collide
    /// with common file extensions (`.md`, `.sh`, `.py`, `.rs`, `.pl`, `.ps`, `.so`, `.app`,
    /// `.zip`, `.mov`) are left out so file names never go to the browser.
    public static let webTopLevelDomains: Set<String> = [
        "com", "org", "net", "edu", "gov", "mil", "int", "info", "biz", "io", "dev", "ai", "co", "me", "tv", "cc",
        "de", "at", "ch", "uk", "fr", "it", "es", "nl", "be", "lu", "dk", "se", "no", "fi", "is", "pl", "cz",
        "sk", "hu", "ro", "bg", "gr", "pt", "ie", "ee", "lv", "lt", "si", "hr", "rs", "ru", "ua", "tr", "il",
        "us", "ca", "mx", "br", "ar", "cl", "au", "nz", "jp", "cn", "kr", "in", "sg", "hk", "tw", "za",
        "eu", "online", "site", "shop", "store", "tech", "cloud", "blog", "news", "xyz", "page",
    ]

    func resolveWebOrHandler(_ text: String) async -> AddressResolution? {
        let lower = text.lowercased()
        if lower.hasPrefix("www."), !text.contains(" ") {
            return URL(string: "https://" + text).map { .openURL($0) }
        }
        if !text.contains(" "), !text.contains("\\") {
            let host = lower.split(separator: "/", maxSplits: 1).first.map(String.init) ?? lower
            let labels = host.split(separator: ".")
            if labels.count >= 2, let tld = labels.last, Self.webTopLevelDomains.contains(String(tld)),
               labels.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" } }) {
                return URL(string: "https://" + text).map { .openURL($0) }
            }
        }
        if let scheme = Self.scheme(of: text), !Self.isKnownScheme(scheme), await probe.canOpenURLs(withScheme: scheme.lowercased()) {
            return URL(string: text).map { .openURL($0) }
        }
        return nil
    }

    // MARK: Can't find (NAV-052, NAV-G004)

    /// The suggestion for relative input that matched nothing: the whole input as one display
    /// name below the base folder (`AC/DC` → `AC:DC`, NAV-G004), then the fallbacks of
    /// ``notFoundSuggestion(for:context:)``.
    func notFoundSuggestion(relative: String, joined: URL, base: URL, context: Context) async -> AddressResolution.NotFound.Suggestion? {
        if relative.contains("/") {
            let colonName = FileNameCodec.posix(fromDisplay: relative)
            let candidate = base.appending(component: colonName) // posix-name: FileNameCodec.posix(fromDisplay:) above
            if let item = await probe.item(at: candidate) {
                return AddressResolution.NotFound.Suggestion(displayName: relative, target: suggestionTarget(item, candidate), url: candidate)
            }
        }
        return await notFoundSuggestion(for: joined, context: context)
    }

    /// The suggestion for a path that does not exist (absolute, `~`, drive letter, `./` or
    /// relative): the colon fallback of NAV-G004 first, then a close match (NAV-052).
    func notFoundSuggestion(for url: URL, context: Context) async -> AddressResolution.NotFound.Suggestion? {
        if let colon = await colonSuggestion(for: url) { return colon }
        return await suggestion(for: url, context: context)
    }

    func suggestionTarget(_ item: ProbedItem, _ url: URL) -> Location {
        switch item.kind {
        case .folder: return .folder(url)
        case .alias(let target?, true): return .folder(target)
        case .alias(nil, true): return .folder(url)
        default: return .folder(url.deletingLastPathComponent())
        }
    }

    /// The most typed components the colon fallback joins back into names, counted from the
    /// folder it starts in.
    static let colonFallbackComponentLimit = 8
    /// The most items the colon fallback probes for one input (the ancestor walk not counted).
    static let colonFallbackProbeLimit = 64

    /// The colon fallback of NAV-G004 for a path that does not exist.
    ///
    /// A typed `/` is always a separator, but a path copied from a name surface uses the display
    /// form, in which `/` stands for the `:` of the POSIX name (`…/Q1/Q2 Folder` for the folder
    /// `Q1:Q2 Folder`). Below the deepest existing ancestor, the missing components are joined
    /// back into POSIX names with `:`, the longest join first, until a grouping names an existing
    /// item (`Reports/ 2025/Summary/ Final.pdf` → `Reports: 2025` › `Summary: Final.pdf`). When
    /// nothing matches there, the walk moves one ancestor up and joins that ancestor's own name
    /// with the next components, so `Q1/Q2 Folder` is found even where a folder `Q1` exists too.
    ///
    /// The result is only offered as "Go to “Q1/Q2 Folder”" on the can't-find sheet; MacExplorer
    /// never navigates there silently, so the separator rule stays absolute. Both the number of
    /// joined components and the number of probes are bounded.
    func colonSuggestion(for url: URL) async -> AddressResolution.NotFound.Suggestion? {
        var components = url.pathComponents
        guard components.count > 2 else { return nil }
        // The deepest existing ancestor and the missing components below it.
        var missing: [String] = []
        var ancestor = url
        var ancestorItem: ProbedItem?
        while components.count > 1 {
            missing.insert(components.removeLast(), at: 0)
            ancestor = ancestor.deletingLastPathComponent()
            if let item = await probe.item(at: ancestor) {
                ancestorItem = item
                break
            }
        }
        var budget = Self.colonFallbackProbeLimit
        // The folder the joins start in: the existing ancestor (an alias's folder target; none
        // below a file), or the root when no ancestor was found.
        var start: URL? = ancestor
        if let ancestorItem { start = Self.container(of: ancestorItem, at: ancestorItem.canonicalURL ?? ancestor) }
        while missing.count <= Self.colonFallbackComponentLimit {
            if let folder = start, missing.count >= 2,
               let found = await colonNames(missing[...], in: folder, shortestFirstJoin: 2, budget: &budget) {
                let displayNames = found.names.map(FileNameCodec.display(fromPOSIX:))
                return AddressResolution.NotFound.Suggestion(
                    displayName: FileNameCodec.displayPath(displayNames),
                    target: suggestionTarget(found.item, found.url),
                    url: found.url
                )
            }
            // One ancestor up: its own name becomes the first missing component. The ancestors
            // of an existing item are folders.
            guard components.count > 1, budget > 0 else { return nil }
            missing.insert(components.removeLast(), at: 0)
            ancestor = ancestor.deletingLastPathComponent()
            start = ancestor
        }
        return nil
    }

    /// POSIX names for `tail` below `folder`: each name joins one or more typed components with
    /// `:`, the longest join first; the first name joins at least `shortestFirstJoin`
    /// components. Returns the on-disk names, the URL of the last one and its item.
    func colonNames(_ tail: ArraySlice<String>, in folder: URL, shortestFirstJoin: Int, budget: inout Int) async -> (names: [String], url: URL, item: ProbedItem)? {
        var length = tail.count
        while length >= max(shortestFirstJoin, 1), budget > 0 {
            let name = tail.prefix(length).joined(separator: ":")
            let candidate = folder.appending(component: name) // posix-name: typed display components joined with ":" (NAV-G004)
            budget -= 1
            if let item = await probe.item(at: candidate) {
                let found = item.canonicalURL ?? candidate
                let rest = tail.dropFirst(length)
                if rest.isEmpty { return ([found.lastPathComponent], found, item) }
                if let container = Self.container(of: item, at: found),
                   let deeper = await colonNames(rest, in: container, shortestFirstJoin: 1, budget: &budget) {
                    return ([found.lastPathComponent] + deeper.names, deeper.url, deeper.item)
                }
            }
            length -= 1
        }
        return nil
    }

    /// The folder whose children an existing item has: folders and packages themselves, an
    /// alias its folder target; `nil` for files.
    static func container(of item: ProbedItem, at url: URL) -> URL? {
        switch item.kind {
        case .folder, .package: return url
        case .alias(let target?, true): return target
        default: return nil
        }
    }

    /// A close match among the siblings of the last existing ancestor: a case-insensitive match
    /// or a Levenshtein distance of at most 2.
    func suggestion(for url: URL, context: Context) async -> AddressResolution.NotFound.Suggestion? {
        var components = url.pathComponents
        guard components.count > 1 else { return nil }
        var missing: [String] = []
        var ancestor = url
        while components.count > 1 {
            missing.insert(components.removeLast(), at: 0)
            ancestor = ancestor.deletingLastPathComponent()
            if await probe.item(at: ancestor) != nil { break }
        }
        guard let wanted = missing.first else { return nil }
        let children = await probe.children(of: ancestor)
        let lowerWanted = wanted.lowercased()
        let best = children
            .map { child -> (ProbedChild, Int) in
                let distance = child.name.lowercased() == lowerWanted ? 0 : Self.levenshtein(child.name.lowercased(), lowerWanted)
                return (child, distance)
            }
            .filter { $0.1 <= 2 }
            .min { $0.1 < $1.1 }
        guard let (child, _) = best else { return nil }
        var target = ancestor.appending(component: child.name) // posix-name: the on-disk name of the closest sibling
        for part in missing.dropFirst() { target.append(component: part) }
        let exists = missing.count == 1 ? true : await probe.item(at: target) != nil
        guard exists else { return nil }
        let displayName = FileNameCodec.display(fromPOSIX: child.name)
        return AddressResolution.NotFound.Suggestion(
            displayName: missing.count == 1 ? displayName : FileNameCodec.displayPath([displayName] + missing.dropFirst().map { FileNameCodec.display(fromPOSIX: $0) }),
            target: child.isFolder || missing.count > 1 ? .folder(target) : .folder(ancestor),
            url: target
        )
    }

    /// The Levenshtein distance of two strings (by Character).
    public static func levenshtein(_ lhs: String, _ rhs: String) -> Int {
        let a = Array(lhs)
        let b = Array(rhs)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var previous = Array(0...b.count)
        var current = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            current[0] = i
            for j in 1...b.count {
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            swap(&previous, &current)
        }
        return previous[b.count]
    }
}

fileprivate extension Location {
    /// The location a new search from a URL without scope uses: search results search their own
    /// scope, everything else searches itself.
    var searchBaseLocation: Location {
        if case .search(let request) = self { return request.scope }
        return self
    }
}
