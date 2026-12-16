import AppKit
import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// Launch Services access for opening files, the Open With menus, the Choose Application sheet,
/// Properties "Opens with:" and the default-app settings (DEV-184, DEV-185, DEV-186, DEV-187,
/// DEV-188, DEV-205, CMD-201, CMD-202, CMD-203, NAV-046, NAV-048).
///
/// Rules:
/// - MacExplorer never changes a default app on its own (principle 5, CMD-203): only
///   ``setDefaultApplication(_:forContentTypeOf:fallsBackToFile:)``,
///   ``setDefaultApplication(_:for:)``, ``setDefaultApplication(_:forFile:)`` and
///   ``setDefaultApplication(_:forURLScheme:)`` do, and the command layer calls them only for the
///   explicit user actions of CMD-203. Opening never changes a default.
/// - Per-file defaults use the public `setDefaultApplication(at:toOpenFileAt:)`, never the
///   undocumented `com.apple.LaunchServices.OpenWith` extended attribute (DEV-186).
/// - Launch Services lookups run on a private serial queue.
public final class ApplicationService: Sendable {
    /// The default folders scanned for *All apps* in the Choose Application sheet (CMD-202).
    public static func defaultApplicationFolders(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> [URL] {
        [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
            homeDirectory.appendingPathComponent("Applications", isDirectory: true),
        ]
    }

    private let workspace: any WorkspaceClient
    private let metadata: ApplicationMetadataReader
    private let applicationFolders: [URL]
    private let queue = IntegrationSupport.makeQueue("applications")

    /// - Parameters:
    ///   - workspace: the Launch Services client (tests inject a recording fake).
    ///   - metadata: reads names and versions of app bundles.
    ///   - applicationFolders: the folders scanned for *All apps* (CMD-202); their subfolders
    ///     (Utilities, vendor folders) are scanned one level deep.
    public init(
        workspace: any WorkspaceClient = SystemWorkspace(),
        metadata: ApplicationMetadataReader = ApplicationMetadataReader(),
        applicationFolders: [URL] = ApplicationService.defaultApplicationFolders()
    ) {
        self.workspace = workspace
        self.metadata = metadata
        self.applicationFolders = applicationFolders
    }

    // MARK: - Lookups

    /// The default app of a file (its per-file default when one is set), `nil` when no app
    /// can open it (DEV-189).
    public func defaultApplication(for url: URL) async -> ApplicationInfo? {
        let workspace = workspace, metadata = metadata
        return await IntegrationSupport.run(on: queue) {
            workspace.applicationURL(toOpen: Self.resolvedTarget(url)).map(metadata.info(for:))
        }
    }

    /// Every app able to open a file, default first.
    public func applications(for url: URL) async -> [ApplicationInfo] {
        let workspace = workspace, metadata = metadata
        return await IntegrationSupport.run(on: queue) {
            OpenWithList.deduplicated(workspace.applicationURLs(toOpen: Self.resolvedTarget(url)).map(metadata.info(for:)))
        }
    }

    /// The default app of a content type (DEV-188).
    public func defaultApplication(for contentType: UTType) async -> ApplicationInfo? {
        let workspace = workspace, metadata = metadata
        return await IntegrationSupport.run(on: queue) { workspace.applicationURL(toOpen: contentType).map(metadata.info(for:)) }
    }

    /// Every app able to open a content type (DEV-188).
    public func applications(for contentType: UTType) async -> [ApplicationInfo] {
        let workspace = workspace, metadata = metadata
        return await IntegrationSupport.run(on: queue) {
            OpenWithList.deduplicated(workspace.applicationURLs(toOpen: contentType).map(metadata.info(for:)))
        }
    }

    /// The default handler of a URL scheme ("https", "mailto", DEV-188).
    public func defaultApplication(forURLScheme scheme: String) async -> ApplicationInfo? {
        guard let probe = Self.schemeProbeURL(scheme) else { return nil }
        let workspace = workspace, metadata = metadata
        return await IntegrationSupport.run(on: queue) { workspace.applicationURL(toOpen: probe).map(metadata.info(for:)) }
    }

    /// Every handler of a URL scheme, default first (DEV-188).
    public func applications(forURLScheme scheme: String) async -> [ApplicationInfo] {
        guard let probe = Self.schemeProbeURL(scheme) else { return [] }
        let workspace = workspace, metadata = metadata
        return await IntegrationSupport.run(on: queue) {
            OpenWithList.deduplicated(workspace.applicationURLs(toOpen: probe).map(metadata.info(for:)))
        }
    }

    /// The installed app with a bundle identifier.
    public func application(bundleIdentifier: String) async -> ApplicationInfo? {
        let workspace = workspace, metadata = metadata
        return await IntegrationSupport.run(on: queue) { workspace.applicationURL(bundleIdentifier: bundleIdentifier).map(metadata.info(for:)) }
    }

    /// The app to use for a configured bundle identifier (Terminal app, Compare files with, Edit
    /// with; DEV-205). A configured app that is not installed falls back to `fallbackBundleIdentifier`
    /// (the system default when `nil`) and reports the inline note.
    public func preferredApplication(bundleIdentifier: String?, fallbackBundleIdentifier: String? = nil) async -> PreferredApplication {
        if let bundleIdentifier, let configured = await application(bundleIdentifier: bundleIdentifier) {
            return PreferredApplication(application: configured, configuredBundleIdentifier: bundleIdentifier, isFallback: false)
        }
        let fallback: ApplicationInfo? = if let fallbackBundleIdentifier { await application(bundleIdentifier: fallbackBundleIdentifier) } else { nil }
        return PreferredApplication(application: fallback, configuredBundleIdentifier: bundleIdentifier, isFallback: bundleIdentifier != nil)
    }

    /// Every app in the application folders (*All apps* of the Choose Application sheet,
    /// CMD-202), sorted by display name. Folders that are not app bundles are searched one level
    /// deep (Utilities, vendor folders); packages inside app bundles are never entered.
    public func installedApplications() async -> [ApplicationInfo] {
        let folders = applicationFolders, metadata = metadata
        return await IntegrationSupport.run(on: queue) {
            var found: [ApplicationInfo] = []
            var seen = Set<String>()
            func scan(_ folder: URL, depth: Int) {
                let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey]
                guard let children = try? FileManager.default.contentsOfDirectory(
                    at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]
                ) else { return }
                for child in children {
                    if child.pathExtension.lowercased() == "app" {
                        let info = metadata.info(for: child)
                        if seen.insert(info.id).inserted { found.append(info) }
                    } else if depth > 0, (try? child.resourceValues(forKeys: Set(keys)))?.isDirectory == true {
                        scan(child, depth: depth - 1)
                    }
                }
            }
            for folder in folders { scan(folder, depth: 1) }
            return found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    // MARK: - Open With

    /// The Open With list for the targets (DEV-185, CMD-201): aliases and symbolic links are
    /// resolved first; packages count as files.
    public func openWithList(for urls: [URL]) async -> OpenWithList {
        guard !urls.isEmpty else { return OpenWithList(entries: [], defaultApplication: nil, appStoreSearchURL: nil) }
        let workspace = workspace, metadata = metadata
        return await IntegrationSupport.run(on: queue) {
            var perTarget: [(applications: [ApplicationInfo], defaultApplication: ApplicationInfo?)] = []
            var perFileDefaults: [ApplicationInfo?] = []
            for url in urls {
                let target = Self.resolvedTarget(url)
                let fileDefault = workspace.applicationURL(toOpen: target).map(metadata.info(for:))
                let applications = workspace.applicationURLs(toOpen: target).map(metadata.info(for:))
                perTarget.append((applications, fileDefault))
                // A per-file default differs from the type default (Always Open With check mark).
                let typeDefault = Self.contentType(of: target).flatMap { workspace.applicationURL(toOpen: $0) }.map(metadata.info(for:))
                if let fileDefault, let typeDefault, !fileDefault.isSameBundle(as: typeDefault) {
                    perFileDefaults.append(fileDefault)
                } else {
                    perFileDefaults.append(nil)
                }
            }
            return OpenWithList.build(perTarget: perTarget, perFileDefaults: perFileDefaults,
                                      appStoreSearchURL: Self.appStoreSearchURL(for: urls[0]))
        }
    }

    // MARK: - Opening

    /// The disk image extensions that mount (DEV-033, DEV-035) before they count as archives.
    public static let diskImageExtensions: Set<String> = ["dmg", "iso", "img", "cdr", "sparseimage", "sparsebundle", "toast", "dvdr"]

    /// How `file.open` handles an item (DEV-184): folders, volumes, archives (DEV-078) and disk
    /// images (DEV-033) stay inside MacExplorer, `.app` bundles launch, everything else (other
    /// packages included) opens with its default app. Aliases and symbolic links are resolved first.
    public static func openDisposition(
        for url: URL, archives: AppSettings.ArchiveOpenMode = .asFolder, diskImages: AppSettings.DiskImageOpenMode = .mountAndOpen
    ) -> OpenDisposition {
        let target = resolvedTarget(url)
        let values = try? target.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isVolumeKey])
        let pathExtension = target.pathExtension.lowercased()
        if values?.isVolume == true { return .browse(target) }
        if pathExtension == "app" { return .launch(target) }
        if diskImageExtensions.contains(pathExtension) {
            return diskImages == .mountAndOpen ? .mountDiskImage(target) : .openWithDefaultApp(target)
        }
        if values?.isDirectory == true {
            return values?.isPackage == true ? .openWithDefaultApp(target) : .browse(target)
        }
        if ArchiveFormat(fileName: target.lastPathComponent) != nil {
            return archives == .asFolder ? .browseArchive(target) : .openWithDefaultApp(target)
        }
        return .openWithDefaultApp(target)
    }

    /// Whether opening `count` items needs the confirmation of DEV-184 (`files.confirmOpeningMoreThan`).
    public static func requiresOpenConfirmation(count: Int, threshold: Int) -> Bool {
        count > threshold
    }

    /// "Are you sure you want to open 23 items?" / „Möchtest du wirklich 23 Objekte öffnen?“ (DEV-184).
    public static func openConfirmationMessage(count: Int) -> String {
        loc("apps.open.confirm \(count)")
    }

    /// Groups files by their default app (DEV-184): each app later receives its files in one call;
    /// files without an app are listed separately for the "no application" alert (DEV-189).
    public func openPlan(for urls: [URL]) async -> OpenPlan {
        let workspace = workspace, metadata = metadata
        return await IntegrationSupport.run(on: queue) {
            var groups: [OpenPlan.Group] = []
            var unassociated: [URL] = []
            for url in urls {
                guard let applicationURL = workspace.applicationURL(toOpen: url) else {
                    unassociated.append(url)
                    continue
                }
                let application = metadata.info(for: applicationURL)
                if let index = groups.firstIndex(where: { $0.application.isSameBundle(as: application) }) {
                    groups[index].urls.append(url)
                } else {
                    groups.append(OpenPlan.Group(application: application, urls: [url]))
                }
            }
            return OpenPlan(groups: groups, unassociated: unassociated)
        }
    }

    /// Opens every group of a plan with one request per app (`activates`, `promptsUserIfNeeded`);
    /// a failing app does not stop the others. Returns the failures.
    public func open(_ plan: OpenPlan) async -> [ApplicationOpenFailure] {
        var failures: [ApplicationOpenFailure] = []
        for group in plan.groups {
            do {
                try await workspace.open(group.urls, withApplicationAt: group.application.url, options: .userOpen)
            } catch {
                let explorerError = Self.mapped(error, application: group.application)
                Log.error(explorerError, category: .system, context: "Opening documents failed")
                failures.append(ApplicationOpenFailure(application: group.application, urls: group.urls, error: explorerError))
            }
        }
        return failures
    }

    /// Opens files with a chosen app in one request (Open With ▸, Just Once); changes no default.
    public func open(_ urls: [URL], with applicationURL: URL) async throws(ExplorerError) {
        do {
            try await workspace.open(urls, withApplicationAt: applicationURL, options: .userOpen)
        } catch {
            throw Self.mapped(error, application: metadata.info(for: applicationURL))
        }
    }

    /// *Always Open With ▸* (CMD-201): makes the app the per-file default of every target, then
    /// opens them. Per-file failures are reported after the files were opened.
    public func openAlways(_ urls: [URL], with applicationURL: URL) async throws(ExplorerError) {
        var firstFailure: ExplorerError?
        for url in urls {
            do throws(ExplorerError) {
                try await setDefaultApplication(applicationURL, forFile: url)
            } catch {
                if firstFailure == nil { firstFailure = error }
            }
        }
        try await open(urls, with: applicationURL)
        if let firstFailure { throw firstFailure }
    }

    /// Opens a URL (web, `mailto:`, `vnc:`, `x-apple.systempreferences:` …) or a file with its
    /// default handler (NAV-046, NAV-048). `false` when no handler exists.
    public func openWithDefaultHandler(_ url: URL) async -> Bool {
        let workspace = workspace
        return await IntegrationSupport.run(on: queue) { workspace.open(url) }
    }

    /// The app that would handle a URL scheme or file, for "The address was opened in “%@”" notes.
    public func handler(for url: URL) async -> ApplicationInfo? {
        let workspace = workspace, metadata = metadata
        return await IntegrationSupport.run(on: queue) { workspace.applicationURL(toOpen: url).map(metadata.info(for:)) }
    }

    /// Launches an app with optional arguments (NAV-047 step 3).
    public func launch(_ applicationURL: URL, arguments: [String] = []) async throws(ExplorerError) {
        do {
            try await workspace.openApplication(at: applicationURL, options: AppOpenOptions(arguments: arguments))
        } catch {
            throw Self.mapped(error, application: metadata.info(for: applicationURL))
        }
    }

    // MARK: - Changing defaults (explicit user actions only, CMD-203)

    /// [Always] of the Choose Application sheet and [Change All…] of Properties: makes the app the
    /// default for every file of the target's type.
    ///
    /// When macOS refuses the type-wide change (protected types, dynamic `dyn.*` types of unknown
    /// extensions) and `fallsBackToFile` is `true`, the app becomes the default of this file
    /// only (CMD-202) and the result says so. Otherwise the refusal is thrown, naming app and type.
    public func setDefaultApplication(
        _ applicationURL: URL, forContentTypeOf url: URL, fallsBackToFile: Bool
    ) async throws(ExplorerError) -> DefaultApplicationChange {
        let target = Self.resolvedTarget(url)
        let application = metadata.info(for: applicationURL)
        let contentType = Self.contentType(of: target)
        if let contentType, !contentType.isDynamic {
            do {
                try await workspace.setDefaultApplication(at: applicationURL, toOpen: contentType)
                Log.system.info("Default app for \(contentType.identifier, privacy: .public) set to \(application.bundleIdentifier ?? "-", privacy: .public)")
                return .allFilesOfType(contentType)
            } catch {
                guard fallsBackToFile else { throw Self.refusal(error, application: application, typeName: Self.typeName(contentType, url: target)) }
                Log.system.error("Type-wide default refused for \(contentType.identifier, privacy: .public): \(ExplorerError.logDescription(of: error), privacy: .public)")
            }
        } else if !fallsBackToFile {
            throw Self.refusal(nil, application: application, typeName: Self.typeName(contentType, url: target))
        }
        try await setDefaultApplication(applicationURL, forFile: target)
        return .thisFileOnly
    }

    /// Makes the app the default for every file of a content type (DEV-188 table rows).
    public func setDefaultApplication(_ applicationURL: URL, for contentType: UTType) async throws(ExplorerError) {
        do {
            try await workspace.setDefaultApplication(at: applicationURL, toOpen: contentType)
        } catch {
            throw Self.refusal(error, application: metadata.info(for: applicationURL), typeName: Self.typeName(contentType, url: nil))
        }
    }

    /// *Always Open With ▸* and the Properties pop-up: the default for one file only.
    public func setDefaultApplication(_ applicationURL: URL, forFile url: URL) async throws(ExplorerError) {
        let target = Self.resolvedTarget(url)
        do {
            try await workspace.setDefaultApplication(at: applicationURL, toOpenFileAt: target)
            Log.system.info("Per-file default set for \(target.path, privacy: .private)")
        } catch {
            throw Self.refusal(error, application: metadata.info(for: applicationURL), typeName: target.lastPathComponent)
        }
    }

    /// The default handler of a URL scheme (DEV-188); http(s) changes show the system's confirmation.
    public func setDefaultApplication(_ applicationURL: URL, forURLScheme scheme: String) async throws(ExplorerError) {
        do {
            try await workspace.setDefaultApplication(at: applicationURL, toOpenURLsWithScheme: scheme)
        } catch {
            throw Self.refusal(error, application: metadata.info(for: applicationURL), typeName: scheme + ":")
        }
    }

    /// "Are you sure you want to change all similar documents to open with the application “X”?"
    /// (CMD-203, Properties [Change All…]).
    public static func changeAllConfirmationMessage(applicationName: String) -> String {
        loc("apps.defaultApp.changeAllConfirm \(applicationName)")
    }

    /// The alert text of a refused change, naming the app and the type (CMD-203).
    public static func changeFailureMessage(applicationName: String, typeName: String) -> String {
        loc("apps.defaultApp.changeFailed \(applicationName) \(typeName)")
    }

    // MARK: - Icons

    /// The Finder icon of an app at `size` points (Open With menus, CMD-201).
    @MainActor
    public static func icon(for application: ApplicationInfo, size: CGFloat = 16) -> NSImage {
        let image = NSWorkspace.shared.icon(forFile: application.url.path)
        image.size = NSSize(width: size, height: size)
        return image
    }

    // MARK: - App Store

    /// `macappstore://apps.apple.com/search?term=<ext>` for the file's extension (CMD-201);
    /// `nil` for files without an extension.
    public static func appStoreSearchURL(for url: URL) -> URL? {
        let pathExtension = url.pathExtension
        guard !pathExtension.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = "macappstore"
        components.host = "apps.apple.com"
        components.path = "/search"
        components.queryItems = [URLQueryItem(name: "term", value: pathExtension)]
        return components.url
    }

    // MARK: - Helpers

    /// Resolves aliases (without UI, without mounting) and symbolic links before a lookup.
    static func resolvedTarget(_ url: URL) -> URL {
        guard url.isFileURL else { return url }
        let values = try? url.resourceValues(forKeys: [.isAliasFileKey, .isSymbolicLinkKey])
        if values?.isSymbolicLink == true { return url.resolvingSymlinksInPath() }
        if values?.isAliasFile == true, let resolved = try? URL(resolvingAliasFileAt: url, options: [.withoutUI, .withoutMounting]) {
            return resolved
        }
        return url
    }

    /// The content type of a file (resource value, then the extension).
    static func contentType(of url: URL) -> UTType? {
        if let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType { return type }
        return url.pathExtension.isEmpty ? nil : UTType(filenameExtension: url.pathExtension)
    }

    /// A URL that stands for a scheme in Launch Services lookups ("https:" → "https://example.invalid").
    static func schemeProbeURL(_ scheme: String) -> URL? {
        let cleaned = scheme.trimmingCharacters(in: CharacterSet(charactersIn: ":/ ")).lowercased()
        guard !cleaned.isEmpty else { return nil }
        switch cleaned {
        case "mailto": return URL(string: "mailto:someone@example.invalid")
        default: return URL(string: "\(cleaned)://example.invalid")
        }
    }

    /// The name of a type in failure messages ("PNG image", "Plain Text Document", "“.xyz” files"):
    /// the system kind text, like Finder's Kind.
    static func typeName(_ contentType: UTType?, url: URL?) -> String {
        if let contentType, !contentType.isDynamic,
           let description = TypeDescriptionResolver.shared.systemKind(fileExtension: url?.pathExtension ?? "", contentType: contentType) {
            return description
        }
        if let url, !url.pathExtension.isEmpty { return "." + url.pathExtension }
        return url?.lastPathComponent ?? contentType?.identifier ?? ""
    }

    static func mapped(_ error: any Error, application: ApplicationInfo) -> ExplorerError {
        var explorerError = ExplorerError(error)
        explorerError.itemName = application.name
        return explorerError
    }

    static func refusal(_ error: (any Error)?, application: ApplicationInfo, typeName: String) -> ExplorerError {
        var explorerError = error.map { ExplorerError($0) } ?? ExplorerError(.unsupported)
        if case .underlying = explorerError.kind { explorerError.kind = .unsupported }
        explorerError.itemName = application.name
        explorerError.underlyingDescription = changeFailureMessage(applicationName: application.name, typeName: typeName)
        return explorerError
    }
}

/// How an item opens (DEV-184).
public enum OpenDisposition: Sendable, Hashable {
    /// A folder or volume: navigate inside MacExplorer.
    case browse(URL)
    /// An archive browsed like a folder (DEV-078).
    case browseArchive(URL)
    /// A disk image that is mounted and opened (DEV-033).
    case mountDiskImage(URL)
    /// An app bundle that launches.
    case launch(URL)
    /// A document or package that opens with its default app.
    case openWithDefaultApp(URL)
}

/// Files grouped by their default app (DEV-184).
public struct OpenPlan: Sendable, Hashable {
    /// The files one app receives in one call.
    public struct Group: Sendable, Hashable {
        public var application: ApplicationInfo
        public var urls: [URL]

        public init(application: ApplicationInfo, urls: [URL]) {
            self.application = application
            self.urls = urls
        }
    }

    /// The groups in the order of their first file.
    public var groups: [Group]
    /// Files without a default app (DEV-189 alert).
    public var unassociated: [URL]

    public init(groups: [Group], unassociated: [URL]) {
        self.groups = groups
        self.unassociated = unassociated
    }

    /// The number of files in the plan.
    public var itemCount: Int { groups.reduce(0) { $0 + $1.urls.count } + unassociated.count }
}

/// One app that could not open its documents.
public struct ApplicationOpenFailure: Sendable, Hashable {
    public var application: ApplicationInfo
    public var urls: [URL]
    public var error: ExplorerError

    public init(application: ApplicationInfo, urls: [URL], error: ExplorerError) {
        self.application = application
        self.urls = urls
        self.error = error
    }
}

/// What a default-app change affected (CMD-202, CMD-203).
public enum DefaultApplicationChange: Sendable, Hashable {
    /// Every file of the type (system-wide Launch Services setting).
    case allFilesOfType(UTType)
    /// macOS refused the type-wide change; the app became the default of this file only.
    case thisFileOnly

    /// The note of the CMD-202 fallback, `nil` for a type-wide change.
    public var note: String? {
        switch self {
        case .allFilesOfType: nil
        case .thisFileOnly: loc("apps.defaultApp.fileOnly")
        }
    }
}

/// A configured external app resolved for use (DEV-205).
public struct PreferredApplication: Sendable, Hashable {
    /// The app to use: the configured one, or the fallback; `nil` = the system default.
    public var application: ApplicationInfo?
    /// The bundle identifier the user configured.
    public var configuredBundleIdentifier: String?
    /// The configured app is not installed and a fallback is used.
    public var isFallback: Bool

    public init(application: ApplicationInfo?, configuredBundleIdentifier: String?, isFallback: Bool) {
        self.application = application
        self.configuredBundleIdentifier = configuredBundleIdentifier
        self.isFallback = isFallback
    }

    /// The inline note of DEV-205 ("“X” isn’t installed. The system default is used.").
    public var note: String? {
        guard isFallback, let configuredBundleIdentifier else { return nil }
        return loc("apps.preferredMissing \(configuredBundleIdentifier)")
    }
}
