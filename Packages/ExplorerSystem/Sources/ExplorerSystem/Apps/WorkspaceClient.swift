import AppKit
import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// How an app is launched or asked to open documents (`NSWorkspace.OpenConfiguration`).
public struct AppOpenOptions: Sendable, Hashable {
    /// Bring the app to the front.
    public var activates: Bool
    /// Let the system ask the user when needed (Gatekeeper, first launch).
    public var promptsUserIfNeeded: Bool
    /// Command-line arguments passed to a newly launched app.
    public var arguments: [String]
    /// Launch a new instance even when the app is running (terminal apps with arguments).
    public var createsNewApplicationInstance: Bool
    /// Add the opened documents to the system's recent items.
    public var addsToRecentItems: Bool
    /// Environment variables for a newly launched app.
    public var environment: [String: String]

    public init(
        activates: Bool = true, promptsUserIfNeeded: Bool = true, arguments: [String] = [],
        createsNewApplicationInstance: Bool = false, addsToRecentItems: Bool = true, environment: [String: String] = [:]
    ) {
        self.activates = activates
        self.promptsUserIfNeeded = promptsUserIfNeeded
        self.arguments = arguments
        self.createsNewApplicationInstance = createsNewApplicationInstance
        self.addsToRecentItems = addsToRecentItems
        self.environment = environment
    }

    /// The standard options for opening documents the user chose (DEV-184).
    public static let userOpen = AppOpenOptions()

    /// The `NSWorkspace` configuration for these options.
    func configuration() -> NSWorkspace.OpenConfiguration {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = activates
        configuration.promptsUserIfNeeded = promptsUserIfNeeded
        configuration.arguments = arguments
        configuration.createsNewApplicationInstance = createsNewApplicationInstance
        configuration.addsToRecentItems = addsToRecentItems
        if !environment.isEmpty { configuration.environment = environment }
        return configuration
    }
}

/// Launch Services and app-launching calls of `NSWorkspace`, behind a protocol so that tests
/// never open apps or change a default app of the user (CMD-203, DEV-192).
///
/// The synchronous lookups talk to Launch Services and may block briefly; callers run them on a
/// private queue (``ApplicationService`` does).
public protocol WorkspaceClient: Sendable {
    /// The default app for a file or URL (`urlForApplication(toOpen: URL)`); per-file defaults win.
    func applicationURL(toOpen url: URL) -> URL?
    /// Every app able to open a file or URL, default first (`urlsForApplications(toOpen: URL)`).
    func applicationURLs(toOpen url: URL) -> [URL]
    /// The default app for a content type (`urlForApplication(toOpen: UTType)`).
    func applicationURL(toOpen contentType: UTType) -> URL?
    /// Every app able to open a content type.
    func applicationURLs(toOpen contentType: UTType) -> [URL]
    /// The URL of the app with a bundle identifier, `nil` when it is not installed.
    func applicationURL(bundleIdentifier: String) -> URL?
    /// Makes `applicationURL` the default for every file of `contentType` (system-wide).
    func setDefaultApplication(at applicationURL: URL, toOpen contentType: UTType) async throws
    /// Makes `applicationURL` the default for one file only.
    func setDefaultApplication(at applicationURL: URL, toOpenFileAt url: URL) async throws
    /// Makes `applicationURL` the default handler of a URL scheme (http(s) changes trigger the
    /// system's own confirmation).
    func setDefaultApplication(at applicationURL: URL, toOpenURLsWithScheme scheme: String) async throws
    /// Opens `urls` with one app in one request (the app receives all documents at once).
    func open(_ urls: [URL], withApplicationAt applicationURL: URL, options: AppOpenOptions) async throws
    /// Launches (or activates) an app.
    func openApplication(at applicationURL: URL, options: AppOpenOptions) async throws
    /// Opens a URL with its default handler (`NSWorkspace.open(_:)`); `false` when none exists.
    func open(_ url: URL) -> Bool
    /// Moves items to the Trash through Finder's mechanism; returns the new URLs.
    func recycle(_ urls: [URL]) async throws -> [URL: URL]
}

/// The production ``WorkspaceClient`` on `NSWorkspace.shared`.
public struct SystemWorkspace: WorkspaceClient {
    public init() {}

    public func applicationURL(toOpen url: URL) -> URL? {
        NSWorkspace.shared.urlForApplication(toOpen: url)
    }

    public func applicationURLs(toOpen url: URL) -> [URL] {
        NSWorkspace.shared.urlsForApplications(toOpen: url)
    }

    public func applicationURL(toOpen contentType: UTType) -> URL? {
        NSWorkspace.shared.urlForApplication(toOpen: contentType)
    }

    public func applicationURLs(toOpen contentType: UTType) -> [URL] {
        NSWorkspace.shared.urlsForApplications(toOpen: contentType)
    }

    public func applicationURL(bundleIdentifier: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
    }

    public func setDefaultApplication(at applicationURL: URL, toOpen contentType: UTType) async throws {
        try await NSWorkspace.shared.setDefaultApplication(at: applicationURL, toOpen: contentType)
    }

    public func setDefaultApplication(at applicationURL: URL, toOpenFileAt url: URL) async throws {
        try await NSWorkspace.shared.setDefaultApplication(at: applicationURL, toOpenFileAt: url)
    }

    public func setDefaultApplication(at applicationURL: URL, toOpenURLsWithScheme scheme: String) async throws {
        try await NSWorkspace.shared.setDefaultApplication(at: applicationURL, toOpenURLsWithScheme: scheme)
    }

    public func open(_ urls: [URL], withApplicationAt applicationURL: URL, options: AppOpenOptions) async throws {
        _ = try await NSWorkspace.shared.open(urls, withApplicationAt: applicationURL, configuration: options.configuration())
    }

    public func openApplication(at applicationURL: URL, options: AppOpenOptions) async throws {
        _ = try await NSWorkspace.shared.openApplication(at: applicationURL, configuration: options.configuration())
    }

    public func open(_ url: URL) -> Bool {
        NSWorkspace.shared.open(url)
    }

    public func recycle(_ urls: [URL]) async throws -> [URL: URL] {
        try await NSWorkspace.shared.recycle(urls)
    }
}
