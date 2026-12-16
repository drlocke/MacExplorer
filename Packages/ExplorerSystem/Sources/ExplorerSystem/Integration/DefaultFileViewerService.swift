import AppKit
import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// The identity of the running MacExplorer copy (injected so tests never use the test runner's bundle).
public struct AppIdentity: Sendable, Hashable {
    /// The app bundle (`/Applications/MacExplorer.app`).
    public var bundleURL: URL
    /// `de.macexplorer.MacExplorer`.
    public var bundleIdentifier: String
    /// `CFBundleVersion` (build number).
    public var buildVersion: String

    public init(bundleURL: URL, bundleIdentifier: String, buildVersion: String) {
        self.bundleURL = bundleURL
        self.bundleIdentifier = bundleIdentifier
        self.buildVersion = buildVersion
    }

    /// The running app (`Bundle.main`).
    public static var current: AppIdentity {
        AppIdentity(
            bundleURL: Bundle.main.bundleURL,
            bundleIdentifier: Bundle.main.bundleIdentifier ?? "de.macexplorer.MacExplorer",
            buildVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        )
    }
}

/// Registers the app's services with the system (`NSUpdateDynamicServices`, MAC-G077, MAC-G076).
public protocol DynamicServicesUpdating: Sendable {
    func updateDynamicServices() async
}

/// The production implementation on AppKit.
public struct SystemDynamicServices: DynamicServicesUpdating {
    public init() {}

    public func updateDynamicServices() async {
        await MainActor.run { NSUpdateDynamicServices() }
    }
}

/// Which app handles folders and reveal requests (DEV-192, DEV-193).
public struct DefaultFileViewerStatus: Sendable, Hashable {
    /// The LaunchServices handler of `public.folder`.
    public enum FolderHandler: Sendable, Hashable {
        /// This copy of MacExplorer.
        case thisCopy
        /// Another copy of MacExplorer at a different path (MAC-G077).
        case otherCopy(URL)
        /// Finder (the system default).
        case finder
        /// Another app.
        case otherApp(ApplicationInfo)
        /// No handler could be read.
        case unknown
    }

    public var folderHandler: FolderHandler
    /// The global `NSFileViewer` value (a bundle identifier), `nil` when unset (Finder).
    public var fileViewer: String?
    /// Whether `NSFileViewer` names MacExplorer.
    public var fileViewerIsMacExplorer: Bool

    public init(folderHandler: FolderHandler, fileViewer: String?, fileViewerIsMacExplorer: Bool) {
        self.folderHandler = folderHandler
        self.fileViewer = fileViewer
        self.fileViewerIsMacExplorer = fileViewerIsMacExplorer
    }

    /// Both mechanisms point at this copy: `advanced.defaultFileManager` is on.
    public var isDefault: Bool { folderHandler == .thisCopy && fileViewerIsMacExplorer }

    /// MacExplorer handles reveal requests while Finder keeps opening folders: what
    /// [Make Default] achieves where macOS refuses other folder handlers (macOS 26.6.2 and later).
    public var handlesRevealRequestsOnly: Bool {
        if case .finder = folderHandler { return fileViewerIsMacExplorer }
        return false
    }

    /// Only one of the two mechanisms points at MacExplorer (another app changed the other).
    public var isPartiallyDefault: Bool {
        let handlerIsOurs = if case .thisCopy = folderHandler { true } else { false }
        return handlerIsOurs != fileViewerIsMacExplorer
    }
}

/// Why this copy may not change system defaults (MAC-G077).
public enum LaunchLocationIssue: String, Sendable, Hashable {
    /// The app runs from a read-only volume (a mounted disk image).
    case readOnlyVolume
    /// The app runs from an App Translocation path (quarantined download).
    case appTranslocation

    /// The info-bar text.
    public var message: String { loc("defaultViewer.health.runningFromTemporaryLocation") }
}

/// The result of the launch-time integration health check (MAC-G077). No modal alert: the app
/// shows info bars for ``launchLocationIssue`` and ``otherRegisteredCopy``.
public struct IntegrationHealth: Sendable, Hashable {
    /// The copy runs from a disk image or a translocated path; [Make Default] is disabled.
    public var launchLocationIssue: LaunchLocationIssue?
    /// Another copy of MacExplorer is the folder handler.
    public var otherRegisteredCopy: URL?
    /// The system state read back: the value `advanced.defaultFileManager` must show
    /// (updated silently when the integration was switched off externally).
    public var status: DefaultFileViewerStatus
    /// `NSUpdateDynamicServices()` ran because this is the first launch of a new build.
    public var updatedDynamicServices: Bool

    public init(launchLocationIssue: LaunchLocationIssue?, otherRegisteredCopy: URL?, status: DefaultFileViewerStatus, updatedDynamicServices: Bool) {
        self.launchLocationIssue = launchLocationIssue
        self.otherRegisteredCopy = otherRegisteredCopy
        self.status = status
        self.updatedDynamicServices = updatedDynamicServices
    }

    /// Whether this copy may change system defaults.
    public var canChangeSystemDefaults: Bool { launchLocationIssue == nil }

    /// The value of `advanced.defaultFileManager`.
    public var defaultFileManagerSetting: Bool { status.isDefault }

    /// "Another copy of MacExplorer at %@ is set as the default file manager. Use this copy?"
    public var otherCopyMessage: String? {
        otherRegisteredCopy.map { loc("defaultViewer.health.otherCopy \($0.path)") }
    }
}

/// Makes MacExplorer the default file browser and restores Finder (DEV-192, DEV-193) and runs
/// the launch-time health check (MAC-G077).
///
/// Both mechanisms are switched together: the LaunchServices handler of `public.folder` and the
/// global `NSFileViewer` preference. Nothing changes without the user's click: only
/// ``makeDefault()`` and ``restoreFinder()`` write, and the command layer calls them only from
/// [Make Default] / [Restore Finder] / [Use This Copy]. `com.apple.launchservices.secure` is never
/// written directly.
public final class DefaultFileViewerService: Sendable {
    /// The global preference key read by AppKit's reveal API.
    public static let fileViewerKey = "NSFileViewer"
    /// Finder's bundle identifier.
    public static let finderBundleIdentifier = "com.apple.finder"

    private let identity: AppIdentity
    private let workspace: any WorkspaceClient
    private let preferences: any SystemPreferencesStore
    private let dynamicServices: any DynamicServicesUpdating
    private let metadata: ApplicationMetadataReader
    private let finderURL: URL
    private let isReadOnlyVolume: @Sendable (URL) -> Bool
    private let roleHandlerFallback: @Sendable (_ bundleIdentifier: String, _ contentType: String) -> OSStatus
    private let queue = IntegrationSupport.makeQueue("defaultViewer")

    /// - Parameters:
    ///   - identity: the running copy (tests inject a fixture bundle).
    ///   - workspace: LaunchServices (tests inject a fake; the real system default is never
    ///     changed from tests).
    ///   - preferences: the preference store for `NSFileViewer` (tests use memory).
    ///   - dynamicServices: `NSUpdateDynamicServices` hook.
    ///   - finderURL: Finder's bundle.
    ///   - isReadOnlyVolume: whether a URL lies on a read-only volume.
    ///   - roleHandlerFallback: `LSSetDefaultRoleHandlerForContentType`, used when `NSWorkspace`
    ///     refuses the change (tests inject a recorder so no real default ever changes).
    public init(
        identity: AppIdentity = .current,
        workspace: any WorkspaceClient = SystemWorkspace(),
        preferences: any SystemPreferencesStore = CFPreferencesStore(),
        dynamicServices: any DynamicServicesUpdating = SystemDynamicServices(),
        metadata: ApplicationMetadataReader = ApplicationMetadataReader(),
        finderURL: URL = SystemApp.finder.standardLocation,
        isReadOnlyVolume: @escaping @Sendable (URL) -> Bool = DefaultFileViewerService.isOnReadOnlyVolume,
        roleHandlerFallback: @escaping @Sendable (_ bundleIdentifier: String, _ contentType: String) -> OSStatus
            = LaunchServicesFallback.setDefaultRoleHandler
    ) {
        self.identity = identity
        self.workspace = workspace
        self.preferences = preferences
        self.dynamicServices = dynamicServices
        self.metadata = metadata
        self.finderURL = finderURL
        self.isReadOnlyVolume = isReadOnlyVolume
        self.roleHandlerFallback = roleHandlerFallback
    }

    // MARK: - State

    /// Reads the current state from the system (re-read on app activation: another app may have
    /// changed it).
    public func status() async -> DefaultFileViewerStatus {
        let workspace = workspace, preferences = preferences, identity = identity, metadata = metadata
        return await IntegrationSupport.run(on: queue) {
            let handler = workspace.applicationURL(toOpen: .folder)
            let viewer = PreferenceValue.string(preferences.value(forKey: Self.fileViewerKey, in: .global))
            return DefaultFileViewerStatus(
                folderHandler: Self.classify(handler, identity: identity, metadata: metadata),
                fileViewer: viewer,
                fileViewerIsMacExplorer: viewer?.caseInsensitiveCompare(identity.bundleIdentifier) == .orderedSame
            )
        }
    }

    static func classify(_ handler: URL?, identity: AppIdentity, metadata: ApplicationMetadataReader) -> DefaultFileViewerStatus.FolderHandler {
        guard let handler else { return .unknown }
        if IntegrationSupport.canonicalPath(handler) == IntegrationSupport.canonicalPath(identity.bundleURL) { return .thisCopy }
        let info = metadata.info(for: handler)
        if info.bundleIdentifier?.caseInsensitiveCompare(identity.bundleIdentifier) == .orderedSame { return .otherCopy(handler) }
        if info.bundleIdentifier == finderBundleIdentifier || handler.lastPathComponent == "Finder.app" { return .finder }
        return .otherApp(info)
    }

    /// Why this copy may not change system defaults, `nil` when it may.
    public func launchLocationIssue() -> LaunchLocationIssue? {
        if identity.bundleURL.path.contains("/AppTranslocation/") { return .appTranslocation }
        if isReadOnlyVolume(identity.bundleURL) { return .readOnlyVolume }
        return nil
    }

    // MARK: - Changing the defaults (explicit user action only)

    /// [Make Default] / [Use This Copy]: makes this copy the folder handler and the `NSFileViewer`.
    ///
    /// Throws `unsupported` (naming the reason) when running from a disk image or translocated
    /// path; LaunchServices refusals fall back to `LSSetDefaultRoleHandlerForContentType`.
    ///
    /// Since macOS 26.6.2 LaunchServices refuses `public.folder` for every app except Finder
    /// ("bindable public.folder failed validation", INSIGHTS.md). Reveal requests still go to
    /// `NSFileViewer`, so it is set anyway, and the method throws `protectedBySystem`: the caller
    /// reports that MacExplorer handles reveal requests while folders stay with Finder.
    public func makeDefault() async throws(ExplorerError) {
        if let issue = launchLocationIssue() {
            throw ExplorerError(.unsupported, url: identity.bundleURL, itemName: identity.bundleURL.lastPathComponent,
                                underlyingDescription: issue.message)
        }
        do {
            try await workspace.setDefaultApplication(at: identity.bundleURL, toOpen: .folder)
        } catch {
            let fallbackStatus = roleHandlerFallback(identity.bundleIdentifier, UTType.folder.identifier)
            guard fallbackStatus == noErr else {
                let mapped = ExplorerError(error, url: identity.bundleURL)
                Log.error(mapped, category: .system,
                          context: "macOS refused MacExplorer as the folder handler (role handler fallback: \(fallbackStatus))")
                try await setFileViewer(identity.bundleIdentifier)
                Log.system.info("MacExplorer handles reveal requests; folders stay with Finder")
                throw ExplorerError(.protectedBySystem, url: identity.bundleURL, itemName: identity.bundleURL.lastPathComponent,
                                    domain: mapped.domain, code: mapped.code, underlyingDescription: mapped.underlyingDescription)
            }
        }
        try await setFileViewer(identity.bundleIdentifier)
        Log.system.info("MacExplorer is now the default file browser")
    }

    /// [Restore Finder]: makes Finder the folder handler again and removes `NSFileViewer` when it
    /// names MacExplorer (a value another app set is left alone).
    public func restoreFinder() async throws(ExplorerError) {
        var firstError: ExplorerError?
        do {
            try await workspace.setDefaultApplication(at: finderURL, toOpen: .folder)
        } catch {
            let fallbackStatus = roleHandlerFallback(Self.finderBundleIdentifier, UTType.folder.identifier)
            if fallbackStatus != noErr { firstError = ExplorerError(error, url: finderURL) }
        }
        do throws(ExplorerError) {
            try await removeFileViewerIfMacExplorer()
        } catch {
            if firstError == nil { firstError = error }
        }
        if let firstError {
            Log.error(firstError, category: .system, context: "Restoring Finder as default failed")
            throw firstError
        }
        Log.system.info("Finder is the default file browser again")
    }

    /// Removes the global `NSFileViewer` when it names MacExplorer (MAC-G076 step 2). Returns
    /// whether a value was removed.
    @discardableResult
    public func removeFileViewerIfMacExplorer() async throws(ExplorerError) -> Bool {
        let preferences = preferences, identity = identity
        let removed: Bool = await IntegrationSupport.run(on: queue) {
            let viewer = PreferenceValue.string(preferences.value(forKey: Self.fileViewerKey, in: .global))
            guard viewer?.caseInsensitiveCompare(identity.bundleIdentifier) == .orderedSame else { return false }
            preferences.setValue(nil, forKey: Self.fileViewerKey, in: .global)
            return true
        }
        guard removed else { return false }
        try await synchronizeGlobalDomain()
        return true
    }

    private func setFileViewer(_ bundleIdentifier: String) async throws(ExplorerError) {
        let preferences = preferences
        await IntegrationSupport.run(on: queue) { preferences.setValue(bundleIdentifier, forKey: Self.fileViewerKey, in: .global) }
        try await synchronizeGlobalDomain()
    }

    private func synchronizeGlobalDomain() async throws(ExplorerError) {
        let preferences = preferences
        let synchronized = await IntegrationSupport.run(on: queue) { preferences.synchronize(.global) }
        guard synchronized else { throw ExplorerError(.writeFailed, itemName: Self.fileViewerKey) }
    }

    // MARK: - Launch-time health check (MAC-G077)

    /// Runs at every launch: reads the state, detects a translocated or disk-image copy and
    /// another registered copy, and runs `NSUpdateDynamicServices()` on the first launch of a new
    /// build (`lastLaunchedBuild` comes from `SessionStore`; the caller stores the new build).
    /// Never changes a default.
    public func healthCheck(lastLaunchedBuild: String?) async -> IntegrationHealth {
        let status = await status()
        var otherCopy: URL?
        if case .otherCopy(let url) = status.folderHandler { otherCopy = url }
        let isNewBuild = lastLaunchedBuild != identity.buildVersion
        if isNewBuild { await dynamicServices.updateDynamicServices() }
        return IntegrationHealth(launchLocationIssue: launchLocationIssue(), otherRegisteredCopy: otherCopy, status: status,
                                 updatedDynamicServices: isNewBuild)
    }

    /// "Move to Applications": copies this copy into `applicationsFolder` (an existing copy
    /// there is replaced) and launches it; the caller quits afterwards. Throws `accessDenied` when
    /// administrator rights are needed (the caller then uses the privileged route).
    public func moveToApplications(applicationsFolder: URL = URL(fileURLWithPath: "/Applications", isDirectory: true)) async throws(ExplorerError) -> URL {
        let source = identity.bundleURL
        let destination = applicationsFolder.appendingPathComponent(source.lastPathComponent, isDirectory: true) // posix-name: the bundle's own on-disk name
        do {
            try await IntegrationSupport.run(on: queue) {
                let fileManager = FileManager.default
                let staging = applicationsFolder.appendingPathComponent(".\(source.lastPathComponent).\(UUID().uuidString)", isDirectory: true) // posix-name: the bundle's on-disk name plus a UUID
                try fileManager.copyItem(at: source, to: staging)
                if fileManager.fileExists(atPath: destination.path) {
                    _ = try fileManager.replaceItemAt(destination, withItemAt: staging)
                } else {
                    try fileManager.moveItem(at: staging, to: destination)
                }
            }
        } catch {
            throw ExplorerError(error, url: destination)
        }
        do {
            try await workspace.openApplication(at: destination, options: AppOpenOptions(createsNewApplicationInstance: true))
        } catch {
            throw ExplorerError(error, url: destination)
        }
        return destination
    }

    // MARK: - Texts

    /// What changes when MacExplorer becomes the default (DEV-192 sheet).
    public static var changedBehaviours: [String] {
        [loc("defaultViewer.changes.folders"), loc("defaultViewer.changes.reveal")]
    }

    /// What stays with Finder (DEV-198).
    public static var behavioursStayingWithFinder: [String] {
        [
            loc("defaultViewer.stays.desktop"), loc("defaultViewer.stays.dock"), loc("defaultViewer.stays.airDrop"),
            loc("defaultViewer.stays.timeMachine"), loc("defaultViewer.stays.devices"), loc("defaultViewer.stays.fileProvider"),
            loc("defaultViewer.stays.openSavePanels"),
        ]
    }

    /// Whether a URL lies on a read-only volume (a mounted disk image).
    public static func isOnReadOnlyVolume(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true
    }
}

/// `LSSetDefaultRoleHandlerForContentType`, resolved at run time (deprecated since macOS 12; the
/// build stays free of deprecation warnings). Used only when `NSWorkspace` refuses a change.
public enum LaunchServicesFallback {
    private typealias SetRoleHandler = @convention(c) (CFString, UInt32, CFString) -> OSStatus

    /// `kLSRolesViewer | kLSRolesEditor`… : `kLSRolesAll`.
    static let rolesAll: UInt32 = 0xFFFF_FFFF

    /// Sets the handler; returns `unimpErr` when the function is unavailable.
    public static func setDefaultRoleHandler(bundleIdentifier: String, contentType: String) -> OSStatus {
        guard let handle = dlopen(nil, RTLD_NOW), let symbol = dlsym(handle, "LSSetDefaultRoleHandlerForContentType") else {
            return OSStatus(unimpErr)
        }
        let function = unsafeBitCast(symbol, to: SetRoleHandler.self)
        return function(contentType as CFString, rolesAll, bundleIdentifier as CFString)
    }
}
