import AppKit
import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// Settings ▸ Integrations ▸ Apps (DEV-205): the configured Terminal app, per-type editors, the
/// compare tool and the Screen Sharing app, with the fallback to the system default when a
/// configured app is not installed (the Settings window shows the inline note).
public struct PreferredApplications: Sendable {
    /// Finds an installed application by bundle identifier (`nil` = not installed).
    public typealias Lookup = @Sendable (String) -> URL?

    /// What a pop-up resolves to.
    public struct Choice: Hashable, Sendable {
        /// The configured bundle identifier (`nil` = the system default was chosen).
        public var configuredBundleIdentifier: String?
        /// The application to use (`nil` = the system default).
        public var applicationURL: URL?

        /// Whether a configured app is missing and the system default is used.
        public var isFallback: Bool { configuredBundleIdentifier != nil && applicationURL == nil }

        /// The inline note of a missing app, or `nil`.
        public var note: String? {
            guard isFallback, let configuredBundleIdentifier else { return nil }
            return loc("settings.preferredApp.missing \(configuredBundleIdentifier)")
        }
    }

    /// The Screen Sharing app's bundle identifier.
    public static let screenSharingBundleIdentifier = "com.apple.ScreenSharing"

    private let lookup: Lookup

    /// Uses `lookup` to find installed apps (production: LaunchServices through `NSWorkspace`;
    /// call off the main actor).
    public init(lookup: @escaping Lookup = PreferredApplications.installedApplication) {
        self.lookup = lookup
    }

    /// The installed application with `bundleIdentifier` (`NSWorkspace.urlForApplication(withBundleIdentifier:)`).
    public static let installedApplication: Lookup = { bundleIdentifier in
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
    }

    private func choice(_ bundleIdentifier: String?) -> Choice {
        guard let bundleIdentifier, !bundleIdentifier.isEmpty else { return Choice(configuredBundleIdentifier: nil, applicationURL: nil) }
        return Choice(configuredBundleIdentifier: bundleIdentifier, applicationURL: lookup(bundleIdentifier))
    }

    /// `integrations.terminalApp` (DEV-128).
    public func terminal(_ settings: AppSettings) -> Choice {
        choice(settings[AppSettings.Keys.integrationsTerminalApp])
    }

    /// `integrations.editors` for a content type (DEV-150): the most specific configured type
    /// the file conforms to.
    public func editor(for contentType: UTType, settings: AppSettings) -> Choice {
        let editors = settings[AppSettings.Keys.integrationsEditors]
        let candidates = editors.compactMap { identifier, bundle -> (UTType, String)? in
            guard let type = UTType(identifier), contentType.conforms(to: type) else { return nil }
            return (type, bundle)
        }
        // The most specific type is the one that conforms to the others.
        let best = candidates.min { lhs, rhs in
            if lhs.0.conforms(to: rhs.0) && !rhs.0.conforms(to: lhs.0) { return true }
            if rhs.0.conforms(to: lhs.0) && !lhs.0.conforms(to: rhs.0) { return false }
            return lhs.0.identifier < rhs.0.identifier
        }
        return choice(best?.1)
    }

    /// `integrations.diffTool` (default none).
    public func diffTool(_ settings: AppSettings) -> Choice {
        choice(settings[AppSettings.Keys.integrationsDiffTool])
    }

    /// `integrations.screenSharingApp` (DEVICES-G2): the system default or Screen Sharing.
    public func screenSharing(_ settings: AppSettings) -> Choice {
        switch settings[AppSettings.Keys.integrationsScreenSharingApp] {
        case .systemDefault: choice(nil)
        case .screenSharing: choice(Self.screenSharingBundleIdentifier)
        }
    }
}
