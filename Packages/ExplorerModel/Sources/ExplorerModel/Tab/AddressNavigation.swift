import AppKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerSystem
import Foundation

/// Core's `AddressResolver.FileSystemProbe` over the file-system services (the request of
/// wp1b): true-case canonical URLs (NAV-004), localized names of children, other users' home
/// folders, apps by (localized) name, tools on the login-shell `PATH` and URL scheme handlers.
/// Every call runs off the main actor.
public nonisolated struct LiveAddressProbe: AddressResolver.FileSystemProbe {
    /// Stat and alias resolution.
    public let fileSystem: any FileSystemAccess
    /// Children listing.
    public let lister: any FolderListing
    /// Localized names of children.
    public let details: any ItemDetailsLoading
    /// True-case canonicalization.
    public let paths: PathInfo
    /// The `PATH` of the login shell (merged with the process `PATH`).
    public let searchPath: [String]
    /// The application folders searched by name.
    public let applicationFolders: [URL]

    /// A probe.
    public init(fileSystem: any FileSystemAccess, lister: any FolderListing, details: any ItemDetailsLoading, paths: PathInfo = PathInfo(),
                searchPath: [String] = LiveAddressProbe.defaultSearchPath(), applicationFolders: [URL] = ApplicationService.defaultApplicationFolders()) {
        self.fileSystem = fileSystem
        self.lister = lister
        self.details = details
        self.paths = paths
        self.searchPath = searchPath
        self.applicationFolders = applicationFolders
    }

    /// The process `PATH` plus the usual tool folders.
    public static func defaultSearchPath() -> [String] {
        let process = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        var result: [String] = []
        for folder in process + ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"] where !result.contains(folder) {
            result.append(folder)
        }
        return result
    }

    public func item(at url: URL) async -> AddressResolver.ProbedItem? {
        guard let item = try? await fileSystem.item(at: url) else { return nil }
        let canonical = (try? await paths.canonicalCasePath(url.path(percentEncoded: false), scheduler: .shared)).map {
            URL(filePath: $0, directoryHint: item.isFolderLike ? .isDirectory : .notDirectory)
        }
        switch item.kind {
        case .folder, .volume, .archiveFolder:
            return AddressResolver.ProbedItem(kind: .folder, canonicalURL: canonical)
        case .package:
            return AddressResolver.ProbedItem(kind: .package, canonicalURL: canonical)
        case .alias:
            let target = try? await fileSystem.resolveAlias(at: url, allowsMounting: false)
            var isFolder = false
            if let target, let resolved = try? await fileSystem.item(at: target) { isFolder = resolved.isFolderLike }
            return AddressResolver.ProbedItem(kind: .alias(target: target, targetIsFolder: isFolder), canonicalURL: canonical)
        case .symlink:
            if item.flags.contains(.linkTargetIsDirectory) { return AddressResolver.ProbedItem(kind: .folder, canonicalURL: canonical) }
            return AddressResolver.ProbedItem(kind: .file, canonicalURL: canonical)
        case .file, .archiveEntry, .virtual:
            return AddressResolver.ProbedItem(kind: .file, canonicalURL: canonical)
        }
    }

    public func children(of folder: URL) async -> [AddressResolver.ProbedChild] {
        var children: [AddressResolver.ProbedChild] = []
        do {
            for try await batch in lister.list(folder, options: ListingOptions(includesHiddenItems: false)) {
                for item in batch.items {
                    var localized: String?
                    if item.isFolderLike, let details = try? await details.details(of: item, keys: .localizedName),
                       let name = details.localizedDisplayName, name != item.name {
                        localized = name
                    }
                    children.append(AddressResolver.ProbedChild(name: item.name, localizedName: localized, isFolder: item.isFolderLike))
                }
            }
        } catch {
            return children
        }
        return children
    }

    public func homeDirectory(forUser name: String) async -> URL? {
        await withCheckedContinuation { continuation in
            DispatchQueue(label: "de.macexplorer.model.address.home").async {
                continuation.resume(returning: FileManager.default.homeDirectory(forUser: name)) // lint:allow directory services lookup of ~user (NAV-040)
            }
        }
    }

    public func applicationURL(named name: String) async -> URL? {
        let wanted = name.lowercased().replacingOccurrences(of: ".app", with: "")
        for folder in applicationFolders {
            let direct = folder.appending(component: FileNameCodec.posix(fromDisplay: name.hasSuffix(".app") ? name : name + ".app"), directoryHint: .isDirectory)
            if let item = try? await fileSystem.item(at: direct), item.kind == .package { return direct }
            do {
                for try await batch in lister.list(folder, options: ListingOptions(includesHiddenItems: false)) {
                    for item in batch.items where item.kind == .package && item.url.pathExtension == "app" {
                        let base = (item.name as NSString).deletingPathExtension.lowercased()
                        if base == wanted { return item.url }
                        if let details = try? await details.details(of: item, keys: .localizedName), let localized = details.localizedDisplayName,
                           (localized as NSString).deletingPathExtension.lowercased() == wanted {
                            return item.url
                        }
                    }
                }
            } catch {
                continue
            }
        }
        return nil
    }

    public func executableURL(named name: String) async -> URL? {
        guard !name.contains("/") else { return nil }
        for folder in searchPath {
            let candidate = URL(filePath: folder, directoryHint: .isDirectory).appending(component: name) // posix-name: a command name without “/” looked up in $PATH
            if let item = try? await fileSystem.item(at: candidate), item.flags.contains(.executable), !item.isFolderLike { return candidate }
        }
        return nil
    }

    public func canOpenURLs(withScheme scheme: String) async -> Bool {
        guard let url = URL(string: scheme + ":") else { return false }
        return await MainActor.run { NSWorkspace.shared.urlForApplication(toOpen: url) != nil }
    }
}

/// What performing an address resolution did in the model.
public enum AddressPerformResult: Hashable, Sendable {
    /// The tab navigated (or reloaded, or a window opened).
    case navigated
    /// A file or app was opened.
    case opened
    /// The resolution needs a service outside the model (terminal, System Settings, AirDrop,
    /// mounting, URL handlers); the address-bar command handler performs it.
    case needsHandler(AddressResolution)
    /// The can't-find error; the caller shows it (the address bar keeps the text, NAV-052).
    case notFound(AddressResolution.NotFound)
}

extension AppModel {
    /// The drive letters (NAV-053): `C` = the boot volume, `advanced.driveLetters` (volume UUIDs)
    /// for assigned volumes, the other mounted volumes from `D` onwards in mount order.
    public func driveLetters() -> [String: URL] {
        var result: [String: URL] = ["C": URL(filePath: "/", directoryHint: .isDirectory)]
        let assigned = settings[AppSettings.Keys.advancedDriveLetters]
        var used: Set<String> = ["C"]
        var unassigned: [URL] = []
        for volume in volumes.volumes where volume.mountPoint.modelPath != "/" {
            if let uuid = volume.uuid, let letter = assigned.first(where: { $0.value == uuid })?.key.uppercased() {
                result[letter] = volume.mountPoint
                used.insert(letter)
            } else {
                unassigned.append(volume.mountPoint)
            }
        }
        var letters = "DEFGHIJKLMNOPQRSTUVWXYZ".map(String.init).filter { !used.contains($0) }.makeIterator()
        for mountPoint in unassigned {
            guard let letter = letters.next() else { break }
            result[letter] = mountPoint
        }
        return result
    }

    /// The folders only known at run time (NAV-043): SendTo, Templates, Saved Searches,
    /// Screenshots, OneDrive and iCloud Drive.
    public func providedFolders() -> [KnownFolderTable.ProvidedFolder: URL] {
        let support = stores.environment.directory.url
        var result: [KnownFolderTable.ProvidedFolder: URL] = [
            .sendTo: support.appending(component: "SendTo", directoryHint: .isDirectory),
            .templates: support.appending(component: "Templates", directoryHint: .isDirectory),
            .savedSearches: homeDirectory.appending(components: "Library", "Saved Searches", directoryHint: .isDirectory),
        ]
        // The `com.apple.screencapture location` preference, else the Desktop (DEV-116).
        result[.screenshots] = specialFolders.screenshotFolder()
        if let oneDrive = cloudRoots.first(where: { ($0.path as NSString).lastPathComponent.hasPrefix("OneDrive") }) {
            result[.oneDrive] = URL(filePath: oneDrive.path, directoryHint: .isDirectory)
        }
        let iCloud = homeDirectory.appending(components: "Library", "Mobile Documents", "com~apple~CloudDocs", directoryHint: .isDirectory)
        if cloudRoots.contains(where: { $0.path == iCloud.modelPath }) { result[.iCloudDrive] = iCloud }
        return result
    }

    /// The resolver context of a tab (the request of wp1b): the tab's location, the merged
    /// environment, drive letters, mounted shares, volume names, provided folders, known tags,
    /// the default search scope and `files.archives.open`.
    public func addressContext(for tab: TabModel?) -> AddressResolver.Context {
        var environment = loginShellEnvironment
        environment.merge(ProcessInfo.processInfo.environment) { _, process in process }
        let shares = volumes.volumes.compactMap { volume in
            volume.remountURL.map { NetworkPathParser.MountedShare(mountPoint: volume.mountPoint, remountURL: $0) }
        }
        var volumeNames: [String: URL] = [:]
        for volume in volumes.volumes { volumeNames[volume.name] = volume.mountPoint }
        var libraryNames: [String: String] = [:]
        for library in stores.libraries.libraries { libraryNames[library.id.rawValue] = library.displayName }
        let defaultScope: SearchScope? = settings[AppSettings.Keys.searchDefaultScope] == .thisMac ? .thisMac : nil
        return AddressResolver.Context(
            currentLocation: tab?.location ?? .home, homeDirectory: homeDirectory,
            temporaryDirectory: URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true), userName: NSUserName(),
            computerName: services.computerName ?? "", environment: environment,
            interpretsDriveLetters: settings[AppSettings.Keys.advancedInterpretDriveLetters], driveLetters: driveLetters(),
            mountedShares: shares, volumes: volumeNames, archiveOpenMode: settings[AppSettings.Keys.filesArchivesOpen],
            providedFolders: providedFolders(), knownTags: stores.tags.tagRefs, defaultSearchScope: defaultScope,
            searchOptions: SearchOptions(snapshotOf: settings), libraryNames: libraryNames
        )
    }
}

extension TabModel {
    /// Resolves text typed into the address bar or Go to Folder (NAV-040 … NAV-053) against this
    /// tab's location; the file system is only touched off the main actor.
    public func resolveAddress(_ text: String) async -> AddressResolution {
        let resolver = AddressResolver(probe: app.services.addressProbe)
        return await resolver.resolve(text, context: app.addressContext(for: self))
    }

    /// Performs the part of a resolution the model owns: navigations (push), `.` reload, opening
    /// files and apps, `explorer <path>` windows. Everything else is returned for the address-bar
    /// command handler.
    public func perform(_ resolution: AddressResolution, recordsHistoryText text: String? = nil) async -> AddressPerformResult {
        switch resolution {
        case .navigate(let location, let selecting, let section):
            // "Recents" and "Quick access" open Home with that section focused (D-33, NAV-076).
            if let section, let homeSection = Self.homeSection(for: section) {
                app.home.setExpanded(true, section: homeSection)
                requestedHomeSection = homeSection
            }
            let outcome = await navigate(to: location, selecting: selecting, origin: .user)
            if let text, outcome != .ignored { _ = app.stores.addressHistory.record(text, resolvedTarget: app.editText(for: location)) }
            return .navigated
        case .reload:
            refresh()
            return .navigated
        case .openFile(let url):
            await app.openIntents.openFiles([url], window: window)
            return .opened
        case .launchApp(let url, let arguments) where arguments.isEmpty:
            await app.openIntents.openFiles([url], window: window)
            return .opened
        case .newWindow(let location):
            await app.openWindow(at: location)
            return .navigated
        case .notFound(let notFound):
            return .notFound(notFound)
        case .launchApp, .openTerminal, .runInTerminal, .openURL, .mount, .openSystemSettings, .openAirDrop:
            return .needsHandler(resolution)
        }
    }

    /// The Home page section of an address resolution's section (D-33).
    nonisolated static func homeSection(for section: KnownFolderTable.HomeSection) -> AppSettings.HomeSectionID? {
        switch section {
        case .recent: .recent
        case .quickAccess: .quickAccess
        }
    }
}
