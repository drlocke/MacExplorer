import ExplorerCore
import Foundation

/// What *Show in Finder* achieved (DEV-203).
public enum FinderRevealOutcome: Sendable, Hashable {
    /// Finder opened the folder(s) and selected the items (Automation granted).
    case revealed
    /// Finder opened the folder(s) only: Automation for Finder is not granted, so the items
    /// could not be selected. `permission` tells whether the user denied it.
    case folderOpened(permission: AutomationPermission)
}

/// The bridge to Finder for the gaps MacExplorer leaves (DEV-198, DEV-203): *Show in Finder*,
/// *Empty Trash with Finder* (DEV-106) and Finder comments (D-51).
///
/// `NSWorkspace.activateFileViewerSelecting(_:)` is never used: while MacExplorer is the
/// `NSFileViewer`, it would loop back to MacExplorer. Finder is addressed explicitly instead.
public final class FinderBridge: Sendable {
    private let workspace: any WorkspaceClient
    private let appleEvents: AppleEventsClient
    private let finderURLOverride: URL?
    private let queue = IntegrationSupport.makeQueue("finderBridge")

    /// - Parameters:
    ///   - workspace: opens folders with Finder (tests inject a recording fake).
    ///   - appleEvents: sends Finder's `reveal`, `activate`, `empty` and `set` events.
    ///   - finderURL: overrides the location of Finder (tests).
    public init(workspace: any WorkspaceClient = SystemWorkspace(), appleEvents: AppleEventsClient? = nil, finderURL: URL? = nil) {
        self.workspace = workspace
        self.appleEvents = appleEvents ?? AppleEventsClient(workspace: workspace)
        self.finderURLOverride = finderURL
    }

    /// Finder's bundle URL.
    public func finderURL() async -> URL {
        if let finderURLOverride { return finderURLOverride }
        let workspace = workspace
        return await IntegrationSupport.run(on: queue) {
            workspace.applicationURL(bundleIdentifier: AppleEventRequest.finderBundleIdentifier) ?? SystemApp.finder.standardLocation
        }
    }

    /// `file.showInFinder`: opens each item's folder in Finder and, when Automation for Finder is
    /// granted (asked lazily on first use, DEV-202), selects the items there. Items in the same
    /// folder are revealed together.
    @discardableResult
    public func showInFinder(_ urls: [URL]) async throws(ExplorerError) -> FinderRevealOutcome {
        guard !urls.isEmpty else { return .revealed }
        let finder = await finderURL()
        var folders: [URL] = []
        for url in urls {
            let folder = url.deletingLastPathComponent()
            if !folders.contains(where: { IntegrationSupport.canonicalPath($0) == IntegrationSupport.canonicalPath(folder) }) {
                folders.append(folder)
            }
        }
        do {
            try await workspace.open(folders, withApplicationAt: finder, options: .userOpen)
        } catch {
            throw ExplorerError(error, url: folders.first)
        }
        let permission = await appleEvents.requestPermission(forBundleIdentifier: AppleEventRequest.finderBundleIdentifier)
        guard permission == .granted else {
            Log.system.info("Show in Finder without selection (Automation: \(permission.rawValue, privacy: .public))")
            return .folderOpened(permission: permission)
        }
        do throws(ExplorerError) {
            try await appleEvents.send(.finderReveal(urls))
            try await appleEvents.send(.finderActivate())
            return .revealed
        } catch {
            if case .privacyDenied = error.kind { return .folderOpened(permission: .denied) }
            throw error
        }
    }

    /// "Empty Trash with Finder" (DEV-106): asks Finder to empty the Trash, which works without
    /// Full Disk Access for MacExplorer. Finder shows its own confirmation according to its settings.
    public func emptyTrashWithFinder() async throws(ExplorerError) {
        try await appleEvents.send(.finderEmptyTrash())
    }

    /// Sets the Finder comment through Finder (D-51), so Finder's Get Info shows it. Only used
    /// when Automation for Finder is already granted; returns `false` otherwise (the comment
    /// xattr written by PropertyWriter stays the source of truth).
    @discardableResult
    public func setFinderComment(_ comment: String, of url: URL) async throws(ExplorerError) -> Bool {
        guard await appleEvents.permission(forBundleIdentifier: AppleEventRequest.finderBundleIdentifier) == .granted else { return false }
        try await appleEvents.send(.finderSetComment(comment, of: url))
        return true
    }
}
