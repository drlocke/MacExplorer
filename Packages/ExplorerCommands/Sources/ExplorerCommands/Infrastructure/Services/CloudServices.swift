import AppKit
import ExplorerCore
import ExplorerSystem
import Foundation

// The cloud services of the `cloud.*` commands (DEV-062 … DEV-075, D-13): downloading,
// keeping and evicting files, pausing and excluding items and the providers' conflicts.

/// Cloud files of iCloud Drive and File Provider domains (ExplorerSystem's `CloudStatusService`
/// and `CloudConflictResolver`).
public nonisolated protocol CloudServicing: Sendable {
    /// The provider of the domain that contains `url` (a path lookup, no file-system access).
    func provider(for url: URL) -> CloudProvider?
    /// The state of an item (sync controls, pinned, excluded).
    func state(of url: URL) async -> CloudItemState?
    /// Download Now (DEV-062).
    func downloadNow(_ urls: [URL]) async -> CloudActionResult
    /// Always Keep on This Device on or off (DEV-064).
    func setKeepOnDevice(_ keep: Bool, for urls: [URL]) async -> CloudActionResult
    /// Free Up Space (DEV-065).
    func freeUpSpace(_ urls: [URL]) async -> CloudActionResult
    /// Don't Sync This Item on or off (DEV-073).
    func setExcludedFromSync(_ excluded: Bool, for urls: [URL]) async -> CloudActionResult
    /// Pause Syncing (DEV-069).
    func pauseSync(_ url: URL) async throws(ExplorerError)
    /// Resume Syncing; `choice` answers a conflict reported by an earlier call.
    func resumeSync(_ url: URL, choice: CloudResumeBehavior?) async throws(ExplorerError) -> CloudResumeOutcome
    /// The conflicting versions of an item (DEV-068).
    func conflictVersions(of url: URL) async throws(ExplorerError) -> [CloudFileVersion]
    /// Keeps every conflicting version as its own file ("Keep All", DEV-068); the new files.
    func keepAllVersions(of url: URL, namingStyle: NameGenerator.Style) async throws(ExplorerError) -> [URL]
    /// Keeps one version and resolves the conflict.
    func keepVersion(_ versionID: String, of url: URL) async throws(ExplorerError)
    /// Opens the provider's app (DEV-071); throws `notFound` when it is not installed.
    func openProviderApp(_ provider: CloudProvider) async throws(ExplorerError)
}

/// The production ``CloudServicing`` over ExplorerSystem.
public nonisolated final class LiveCloudServices: CloudServicing {
    private let service: CloudStatusService
    private let conflicts: CloudConflictResolver

    /// Services for the user's home folder.
    public init(homeDirectory: URL) {
        service = CloudStatusService(detector: CloudProviderDetector(homeDirectory: homeDirectory))
        conflicts = CloudConflictResolver()
    }

    public func provider(for url: URL) -> CloudProvider? { service.provider(for: url) }
    public func state(of url: URL) async -> CloudItemState? { await service.state(of: url) }
    public func downloadNow(_ urls: [URL]) async -> CloudActionResult { await service.downloadNow(urls) }
    public func setKeepOnDevice(_ keep: Bool, for urls: [URL]) async -> CloudActionResult { await service.setKeepOnDevice(keep, for: urls) }
    public func freeUpSpace(_ urls: [URL]) async -> CloudActionResult { await service.freeUpSpace(urls) }
    public func setExcludedFromSync(_ excluded: Bool, for urls: [URL]) async -> CloudActionResult {
        await service.setExcludedFromSync(excluded, for: urls)
    }

    public func pauseSync(_ url: URL) async throws(ExplorerError) {
        do {
            try await service.pauseSync(url)
        } catch {
            throw ExplorerError(error, url: url)
        }
    }

    public func resumeSync(_ url: URL, choice: CloudResumeBehavior?) async throws(ExplorerError) -> CloudResumeOutcome {
        do {
            return try await service.resumeSync(url, choice: choice)
        } catch {
            throw ExplorerError(error, url: url)
        }
    }

    public func conflictVersions(of url: URL) async throws(ExplorerError) -> [CloudFileVersion] {
        do {
            return try await conflicts.versions(of: url)
        } catch {
            throw ExplorerError(error, url: url)
        }
    }

    public func keepAllVersions(of url: URL, namingStyle: NameGenerator.Style) async throws(ExplorerError) -> [URL] {
        do {
            return try await conflicts.keepAll(of: url, namingStyle: namingStyle)
        } catch {
            throw ExplorerError(error, url: url)
        }
    }

    public func keepVersion(_ versionID: String, of url: URL) async throws(ExplorerError) {
        do {
            try await conflicts.keepVersion(versionID, of: url)
        } catch {
            throw ExplorerError(error, url: url)
        }
    }

    public func openProviderApp(_ provider: CloudProvider) async throws(ExplorerError) {
        guard let identifier = provider.appBundleIdentifier,
              let application = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) else {
            throw ExplorerError(.notFound, itemName: provider.providerName)
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        do {
            _ = try await NSWorkspace.shared.openApplication(at: application, configuration: configuration)
        } catch {
            throw ExplorerError(error, url: application)
        }
    }
}
