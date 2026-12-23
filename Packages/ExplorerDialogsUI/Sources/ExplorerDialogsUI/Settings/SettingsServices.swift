import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import Foundation
import ServiceManagement
import UniformTypeIdentifiers

/// The state of "Open MacExplorer at login" (`general.openAtLogin`, a `System` row read from
/// `SMAppService.mainApp`, DEV-196).
public enum LoginItemStatus: String, Hashable, Sendable {
    /// Not registered.
    case disabled
    /// Registered and enabled.
    case enabled
    /// Registered, but the user must allow it in System Settings ▸ General ▸ Login Items.
    case requiresApproval
    /// The login item cannot be registered from this copy of the app (for example a translocated
    /// or unsigned build).
    case unavailable

    /// Whether the switch shows on.
    public var isOn: Bool { self == .enabled || self == .requiresApproval }
}

/// The Spotlight state of one volume of Settings ▸ Search ▸ Index (SRCH-100).
public struct SettingsIndexVolume: Hashable, Sendable, Identifiable {
    /// The mount point.
    public var mountPoint: URL
    /// The volume name.
    public var name: String
    /// Whether the volume is local (network volumes report server search).
    public var isLocal: Bool
    /// The Spotlight status (`nil` while it is being read).
    public var status: IndexStatus?

    /// A volume.
    public init(mountPoint: URL, name: String, isLocal: Bool, status: IndexStatus? = nil) {
        self.mountPoint = mountPoint
        self.name = name
        self.isLocal = isLocal
        self.status = status
    }

    public var id: String { mountPoint.dialogPath }
}

/// Everything the Settings window reads from or changes in macOS: the `System` rows (login item,
/// default file manager), System Settings and Finder links, sounds, Spotlight, Apple
/// Intelligence, the thumbnail cache and the relaunch after Reset All Settings.
///
/// Nothing here changes a system default on its own (§2 principle 5, §7): every mutating call is
/// the direct result of a click in the Settings window. Tests use
/// `RecordingSettingsSystemServices` (ExplorerDialogsUITestSupport); the production implementation is
/// ``LiveSettingsSystemServices``.
@MainActor
public protocol SettingsSystemServicing: AnyObject {
    /// The login item state (`SMAppService.mainApp.status`).
    func loginItemStatus() async -> LoginItemStatus
    /// Registers or unregisters the login item (only on the user's click, D-09).
    func setOpenAtLogin(_ enabled: Bool) async throws(ExplorerError)
    /// The default file manager state (LaunchServices folder handler and `NSFileViewer`, DEV-192).
    func defaultFileManagerStatus() async -> DefaultFileViewerStatus
    /// Makes MacExplorer the default file manager (both mechanisms, §7).
    func makeDefaultFileViewer() async throws(ExplorerError)
    /// Why this copy may not change system defaults (a disk image or an App Translocation path,
    /// MAC-G077), `nil` when it may.
    func launchLocationIssue() async -> LaunchLocationIssue?
    /// Restores Finder as the default file manager.
    func restoreFinderAsDefault() async throws(ExplorerError)
    /// Opens a pane of System Settings.
    func open(_ pane: SystemSettingsPane)
    /// Opens System Settings ▸ General ▸ Language & Region (MAC-G086).
    func openLanguageSettings()
    /// Opens a page of System Settings by its address (PAL-005).
    func openSystemSettings(_ url: URL)
    /// Activates Finder so its settings can be changed (DEV-102).
    func openFinderSettings()
    /// Finder's "Remove items from the Trash after 30 days" (`FXRemoveOldTrashItems`, DEV-102).
    var removesOldTrashItems: Bool { get }
    /// Finder's default search scope, when it is known (SEARCH-G006).
    var finderSearchScope: AppSettings.SearchDefaultScope? { get }
    /// The names of the system alert sounds (`/System/Library/Sounds`, NAV-G030).
    func systemSoundNames() -> [String]
    /// Plays a navigation click sound (the preview button next to the pop-up).
    func playSound(_ settingValue: String)
    /// Whether macOS plays user interface sound effects (NAV-G030 note).
    var playsUserInterfaceSounds: Bool { get }
    /// Apple Intelligence (DEV-137).
    var appleIntelligence: AIModelAvailability { get }
    /// The Spotlight status of a volume (`mdutil -s`, SRCH-100).
    func indexStatus(of mountPoint: URL, isLocal: Bool) async -> IndexStatus
    /// Erases and rebuilds a volume's Spotlight index with administrator rights (SRCH-103).
    func rebuildIndex(of mountPoint: URL) async throws(ExplorerError)
    /// Creates a probe file and waits up to 30 s for Spotlight to report it (SRCH-100).
    func probeIndexing() async -> IndexStatusService.ProbeResult
    /// Why Git status cannot be shown, `nil` when git is usable (DEV-127); never runs git
    /// when it is not installed.
    func gitUnavailableReason() async -> GitUnavailableReason?
    /// The memory the thumbnail cache uses, `nil` when the app did not provide the cache.
    var thumbnailCacheUsage: Int64? { get }
    /// Empties the thumbnail cache (VIEWS-G282).
    func clearThumbnailCache() async
    /// An installed application by bundle identifier.
    func application(bundleIdentifier: String) async -> ApplicationInfo?
    /// The applications that open a type (Edit with, DEV-150).
    func applications(for contentType: UTType) async -> [ApplicationInfo]
    /// Relaunches MacExplorer (after Reset All Settings, MAC-G074).
    func relaunch()
}

public extension SettingsSystemServicing {
    /// Without a probe the index counts as current.
    func probeIndexing() async -> IndexStatusService.ProbeResult { .upToDate }

    /// Without a Git service Git counts as usable.
    func gitUnavailableReason() async -> GitUnavailableReason? { nil }

    /// Without the health check every copy may change the defaults.
    func launchLocationIssue() async -> LaunchLocationIssue? { nil }
}

/// The thumbnail cache of the app (ExplorerPreview's `ThumbnailService`), as the Settings window
/// needs it.
public protocol ThumbnailCacheControlling: AnyObject, Sendable {
    /// The bytes in use.
    nonisolated var cacheByteCount: Int64 { get }
    /// Empties the cache.
    func clearCache() async
}

/// The production ``SettingsSystemServicing`` over ServiceManagement, ExplorerSystem
/// (`DefaultFileViewerService`, `SystemLinks`, `UISoundPlayer`, `ApplicationService`, Apple
/// Intelligence), ExplorerSearch (`IndexStatusService`) and ExplorerStores' preference reader.
public final class LiveSettingsSystemServices: SettingsSystemServicing {
    private let defaultViewer: DefaultFileViewerService
    private let links: SystemLinks
    private let sounds: UISoundPlayer
    private let applicationsService: ApplicationService
    private let index: IndexStatusService
    private let finder: FinderPreferencesReader
    private let preferences: any PreferenceDomainReading
    private let languageModel: any LanguageModelProviding
    private let privileged: (any PrivilegedExecuting)?
    private let git: GitStatusService
    private let queue = DispatchQueue(label: "de.macexplorer.dialogs.settings", qos: .userInitiated)
    /// The thumbnail cache (set by the app, which owns the `ThumbnailService`).
    public var thumbnailCache: (any ThumbnailCacheControlling)?
    /// Relaunches the app (the app installs its own relauncher).
    public var relauncher: () -> Void = { LiveSettingsSystemServices.defaultRelaunch() }

    /// Services over the system.
    public init(defaultViewer: DefaultFileViewerService = DefaultFileViewerService(), links: SystemLinks = SystemLinks(),
                sounds: UISoundPlayer = UISoundPlayer(), applications: ApplicationService = ApplicationService(),
                index: IndexStatusService = IndexStatusService(), finder: FinderPreferencesReader = FinderPreferencesReader(),
                preferences: any PreferenceDomainReading = SystemPreferenceDomains(),
                languageModel: any LanguageModelProviding = SystemLanguageModelProvider(),
                privileged: (any PrivilegedExecuting)? = nil, git: GitStatusService? = nil) {
        self.defaultViewer = defaultViewer
        self.links = links
        self.sounds = sounds
        applicationsService = applications
        self.index = index
        self.finder = finder
        self.preferences = preferences
        self.languageModel = languageModel
        self.privileged = privileged
        self.git = git ?? GitStatusService(watchesMetadata: false)
    }

    public func loginItemStatus() async -> LoginItemStatus {
        await withCheckedContinuation { continuation in
            queue.async {
                let status: LoginItemStatus = switch SMAppService.mainApp.status {
                case .enabled: .enabled
                case .requiresApproval: .requiresApproval
                case .notRegistered: .disabled
                case .notFound: .unavailable
                @unknown default: .unavailable
                }
                continuation.resume(returning: status)
            }
        }
    }

    public func setOpenAtLogin(_ enabled: Bool) async throws(ExplorerError) {
        let result: Result<Void, ExplorerError> = await withCheckedContinuation { continuation in
            queue.async {
                do {
                    if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                    continuation.resume(returning: .success(()))
                } catch {
                    continuation.resume(returning: .failure(ExplorerError(error)))
                }
            }
        }
        if case .failure(let error) = result {
            Log.system.error("Changing the login item failed: \(String(describing: error.kind), privacy: .public)")
            throw error
        }
        Log.system.notice("Login item \(enabled ? "registered" : "unregistered", privacy: .public) by the user")
    }

    public func defaultFileManagerStatus() async -> DefaultFileViewerStatus { await defaultViewer.status() }

    public func makeDefaultFileViewer() async throws(ExplorerError) { try await defaultViewer.makeDefault() }

    public func launchLocationIssue() async -> LaunchLocationIssue? {
        let defaultViewer = defaultViewer
        return await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: defaultViewer.launchLocationIssue()) }
        }
    }

    public func restoreFinderAsDefault() async throws(ExplorerError) { try await defaultViewer.restoreFinder() }

    public func open(_ pane: SystemSettingsPane) {
        let links = links
        Task { _ = await links.open(pane) }
    }

    public func openLanguageSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Localization-Settings.extension") else { return }
        openSystemSettings(url)
    }

    public func openSystemSettings(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    public func openFinderSettings() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        guard let finder = NSWorkspace.shared.urlForApplication(withBundleIdentifier: DefaultFileViewerService.finderBundleIdentifier) else { return }
        NSWorkspace.shared.openApplication(at: finder, configuration: configuration) { _, error in
            if let error { Log.ui.error("Opening Finder failed: \(error.localizedDescription, privacy: .public)") }
        }
    }

    public var removesOldTrashItems: Bool {
        switch preferences.value(forKey: "FXRemoveOldTrashItems", inDomain: FinderPreferencesReader.finderDomain) {
        case let number as NSNumber: number.boolValue
        case let string as String: ["1", "yes", "true"].contains(string.lowercased())
        default: false
        }
    }

    public var finderSearchScope: AppSettings.SearchDefaultScope? { finder.defaultSearchScope?.settingValue }

    public func systemSoundNames() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: UISoundPlayer.systemSoundsFolder.path)) ?? [] // lint:allow system sound list, not user data
        return names.filter { $0.hasSuffix(".aiff") }.map { String($0.dropLast(5)) }.sorted()
    }

    public func playSound(_ settingValue: String) {
        guard let url = sounds.fileURL(for: NavigationClickSound(settingValue: settingValue)) else {
            _ = sounds.playNavigationClick(enabled: true, sound: .click)
            return
        }
        NSSound(contentsOf: url, byReference: true)?.play()
    }

    public var playsUserInterfaceSounds: Bool { sounds.isUISoundEffectsEnabled }

    public var appleIntelligence: AIModelAvailability { languageModel.availability }

    public func indexStatus(of mountPoint: URL, isLocal: Bool) async -> IndexStatus {
        await index.status(ofVolumeAt: mountPoint, isLocal: isLocal)
    }

    public func rebuildIndex(of mountPoint: URL) async throws(ExplorerError) {
        guard let privileged else { throw ExplorerError(.unsupported, url: mountPoint) }
        // The vetted `mdutil -E` of the privileged path (D-55), after the user's confirmation.
        let request = PrivilegedRequest(PrivilegedCommand(.eraseIndex(volume: mountPoint)), reason: loc("settings.index.rebuildReason"))
        do {
            _ = try await privileged.execute(request)
        } catch {
            throw ExplorerError(error, url: mountPoint)
        }
        await index.invalidate(volumeAt: mountPoint)
    }

    public func probeIndexing() async -> IndexStatusService.ProbeResult { await index.probeIndexing() }

    public func gitUnavailableReason() async -> GitUnavailableReason? { await git.unavailableReason() }

    public var thumbnailCacheUsage: Int64? { thumbnailCache?.cacheByteCount }

    public func clearThumbnailCache() async { await thumbnailCache?.clearCache() }

    public func application(bundleIdentifier: String) async -> ApplicationInfo? {
        await applicationsService.application(bundleIdentifier: bundleIdentifier)
    }

    public func applications(for contentType: UTType) async -> [ApplicationInfo] {
        await applicationsService.applications(for: contentType)
    }

    public func relaunch() { relauncher() }

    /// Opens a new instance of the app, then quits this one.
    public static func defaultRelaunch() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            if let error { Log.app.error("Relaunching failed: \(error.localizedDescription, privacy: .public)") }
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}
