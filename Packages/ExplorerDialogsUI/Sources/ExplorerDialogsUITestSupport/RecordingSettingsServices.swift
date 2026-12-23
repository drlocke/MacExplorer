import AppKit
import ExplorerCore
import ExplorerDialogsUI
import ExplorerSearch
import ExplorerSystem
import Foundation
import UniformTypeIdentifiers

/// ``SettingsSystemServicing`` that records every call and answers from settable state (tests
/// of this package and the App's hosted tests). Nothing reaches macOS: no login item, no
/// LaunchServices change, no System Settings link.
public final class RecordingSettingsSystemServices: SettingsSystemServicing {
    /// One recorded call.
    public enum Call: Hashable, Sendable {
        case setOpenAtLogin(Bool)
        case makeDefaultFileViewer
        case restoreFinder
        case open(SystemSettingsPane)
        case openLanguageSettings
        case openSystemSettings(URL)
        case openFinderSettings
        case playSound(String)
        case rebuildIndex(URL)
        case clearThumbnailCache
        case relaunch
    }

    /// The calls in order.
    public private(set) var calls: [Call] = []
    /// The login item state.
    public var loginItem: LoginItemStatus = .disabled
    /// The error the next login item change throws.
    public var loginItemError: ExplorerError?
    /// The default file manager state.
    public var defaultFileManager = DefaultFileViewerStatus(folderHandler: .finder, fileViewer: nil, fileViewerIsMacExplorer: false)
    /// The error the next default file manager change throws.
    public var defaultFileManagerError: ExplorerError?
    /// Why this copy may not change system defaults (MAC-G077), `nil` = it may.
    public var launchIssue: LaunchLocationIssue?
    /// Finder's 30-day removal.
    public var removesOldTrashItems = false
    /// Finder's search scope.
    public var finderSearchScope: AppSettings.SearchDefaultScope?
    /// The system sounds.
    public var sounds = ["Basso", "Pop", "Tink"]
    /// Whether UI sounds play.
    public var playsUserInterfaceSounds = true
    /// Apple Intelligence.
    public var appleIntelligence: AIModelAvailability = .available
    /// Spotlight states by mount point path.
    public var indexStatuses: [String: IndexStatus] = [:]
    /// The thumbnail cache use (`nil` = no cache).
    public var thumbnailCacheUsage: Int64?
    /// Applications by bundle identifier.
    public var applications: [String: ApplicationInfo] = [:]
    /// Applications per type identifier.
    public var applicationsByType: [String: [ApplicationInfo]] = [:]
    /// The answer of the indexing probe.
    public var probeResult: IndexStatusService.ProbeResult = .upToDate
    /// Why Git status is unavailable (`nil` = git is installed).
    public var gitReason: GitUnavailableReason?
    /// How often the index statuses were read.
    public private(set) var indexStatusReads = 0

    /// Services.
    public init() {}

    public func loginItemStatus() async -> LoginItemStatus { loginItem }

    public func setOpenAtLogin(_ enabled: Bool) async throws(ExplorerError) {
        calls.append(.setOpenAtLogin(enabled))
        if let loginItemError {
            self.loginItemError = nil
            throw loginItemError
        }
        loginItem = enabled ? .enabled : .disabled
    }

    public func defaultFileManagerStatus() async -> DefaultFileViewerStatus { defaultFileManager }

    public func launchLocationIssue() async -> LaunchLocationIssue? { launchIssue }

    public func makeDefaultFileViewer() async throws(ExplorerError) {
        calls.append(.makeDefaultFileViewer)
        if let defaultFileManagerError {
            self.defaultFileManagerError = nil
            throw defaultFileManagerError
        }
        defaultFileManager = DefaultFileViewerStatus(folderHandler: .thisCopy, fileViewer: "de.macexplorer.MacExplorer", fileViewerIsMacExplorer: true)
    }

    public func restoreFinderAsDefault() async throws(ExplorerError) {
        calls.append(.restoreFinder)
        if let defaultFileManagerError {
            self.defaultFileManagerError = nil
            throw defaultFileManagerError
        }
        defaultFileManager = DefaultFileViewerStatus(folderHandler: .finder, fileViewer: nil, fileViewerIsMacExplorer: false)
    }

    public func open(_ pane: SystemSettingsPane) { calls.append(.open(pane)) }
    public func openLanguageSettings() { calls.append(.openLanguageSettings) }
    public func openSystemSettings(_ url: URL) { calls.append(.openSystemSettings(url)) }
    public func openFinderSettings() { calls.append(.openFinderSettings) }
    public func systemSoundNames() -> [String] { sounds }
    public func playSound(_ settingValue: String) { calls.append(.playSound(settingValue)) }

    public func indexStatus(of mountPoint: URL, isLocal: Bool) async -> IndexStatus {
        indexStatusReads += 1
        return indexStatuses[Location.normalizedPath(mountPoint.path(percentEncoded: false))] ?? (isLocal ? .enabled : .serverSearch)
    }

    public func rebuildIndex(of mountPoint: URL) async throws(ExplorerError) { calls.append(.rebuildIndex(mountPoint)) }

    public func probeIndexing() async -> IndexStatusService.ProbeResult { probeResult }

    public func gitUnavailableReason() async -> GitUnavailableReason? { gitReason }

    public func clearThumbnailCache() async {
        calls.append(.clearThumbnailCache)
        if thumbnailCacheUsage != nil { thumbnailCacheUsage = 0 }
    }

    public func application(bundleIdentifier: String) async -> ApplicationInfo? { applications[bundleIdentifier] }

    public func applications(for contentType: UTType) async -> [ApplicationInfo] { applicationsByType[contentType.identifier] ?? [] }

    public func relaunch() { calls.append(.relaunch) }
}
