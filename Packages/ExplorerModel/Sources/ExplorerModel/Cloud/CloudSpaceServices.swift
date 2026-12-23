import AppKit
import ExplorerCore
import ExplorerSystem
import Foundation

/// Freeing the local copies of cloud files (DEV-210 … DEV-212, RULE-013). Production:
/// ``LiveCloudSpace``. Nothing here downloads a file, and nothing deletes one.
public nonisolated protocol CloudSpaceServicing: Sendable {
    /// iCloud Drive and the clouds of `~/Library/CloudStorage`.
    func clouds() async -> [CloudProvider]
    /// The folders a cloud stores.
    func roots(of cloud: CloudProvider) async -> [URL]
    /// Why a file or package has to stay on this Mac; `nil` when it could be freed, or is only in
    /// the cloud already.
    func obstacle(for url: URL) async -> CloudSpaceObstacle?
    /// Frees one file or package, if everything is known to be safe.
    func free(_ url: URL) async -> CloudSpaceOutcome
    /// Looks at everything below some folders, or at single files.
    func survey(_ urls: [URL], progress: (@Sendable (CloudSpaceSurvey.Tally) -> Void)?) async throws(CancellationError) -> CloudSpaceSurvey
    /// Opens the app of a cloud; `false` when there is none.
    func openApp(of cloud: CloudProvider) async -> Bool
}

/// ``CloudSpaceServicing`` over ExplorerSystem's `CloudSpaceReclaimer`.
public nonisolated struct LiveCloudSpace: CloudSpaceServicing {
    private let status: CloudStatusService
    private let reclaimer: CloudSpaceReclaimer

    /// The clouds of the user's home folder.
    public init(status: CloudStatusService) {
        self.status = status
        reclaimer = CloudSpaceReclaimer(status: status)
    }

    public func clouds() async -> [CloudProvider] { await status.providers() }

    public func roots(of cloud: CloudProvider) async -> [URL] { await reclaimer.roots(of: cloud) }

    public func obstacle(for url: URL) async -> CloudSpaceObstacle? { await reclaimer.obstacle(for: url) }

    public func free(_ url: URL) async -> CloudSpaceOutcome { await reclaimer.free(url) }

    public func survey(_ urls: [URL], progress: (@Sendable (CloudSpaceSurvey.Tally) -> Void)?) async throws(CancellationError) -> CloudSpaceSurvey {
        try await reclaimer.survey(urls, progress: progress)
    }

    public func openApp(of cloud: CloudProvider) async -> Bool {
        guard let identifier = cloud.appBundleIdentifier,
              let application = await MainActor.run(body: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) }) else { return false }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        return (try? await NSWorkspace.shared.openApplication(at: application, configuration: configuration)) != nil
    }
}
