import ExplorerCore
import Foundation

/// A pane of System Settings that MacExplorer links to.
///
/// This is the **single** table of System Settings deep links of the app (MENUS-G15, DEV-199,
/// DEV-202, NAV-151, OPS-072, DEV-137, DEV-156, NAV-G030, DEV-072, DEV-075). Every link uses the
/// `x-apple.systempreferences:` scheme with either a settings extension identifier (verified on
/// macOS 26/27 against `/System/Library/ExtensionKit/Extensions`) or the legacy security pane
/// identifier with a privacy anchor, which System Settings still resolves.
public enum SystemSettingsPane: String, Sendable, Hashable, CaseIterable {
    /// Privacy & Security ▸ Full Disk Access (DEV-199).
    case fullDiskAccess
    /// Privacy & Security ▸ Files and Folders (OPS-072, NAV-151).
    case filesAndFolders
    /// Privacy & Security ▸ Automation (DEV-202).
    case automation
    /// Privacy & Security ▸ Local Network (DEV-201).
    case localNetwork
    /// Privacy & Security ▸ App Management, which allows changing other apps' bundles (OPS-066;
    /// anchor verified in the macOS 27 Privacy & Security extension's search terms).
    case appManagement
    /// Privacy & Security (top level).
    case privacyAndSecurity
    /// Privacy & Security ▸ FileVault (DEV-024).
    case fileVault
    /// Keyboard (with Keyboard Shortcuts…, MENUS-G15).
    case keyboard
    /// General ▸ Login Items & Extensions (DEV-196, DEV-204).
    case loginItems
    /// General ▸ Time Machine (DEV-156).
    case timeMachine
    /// Apple Intelligence & Siri (DEV-137).
    case appleIntelligence
    /// Sound ("Play user interface sound effects", NAV-G030).
    case sound
    /// Accessibility (Display ▸ Text size, A11Y-G080).
    case accessibility
    /// General ▸ Storage (DEV-021, DEV-077).
    case storage
    /// General ▸ Sharing (DEV-056).
    case sharing
    /// Network (DEV-042).
    case network
    /// Printers & Scanners.
    case printersAndScanners
    /// Wallpaper (DEV-144).
    case wallpaper
    /// General ▸ AirDrop & Handoff (DEV-139).
    case airDropAndHandoff
    /// Spotlight (DEV-168).
    case spotlight
    /// General ▸ About (About This Mac).
    case about
    /// General.
    case general
    /// Displays.
    case displays
    /// Apple Account ▸ iCloud (iCloud Settings…, DEV-072; "Desktop & Documents Folders" in the
    /// iCloud Drive options, DEV-075).
    case iCloud
    /// System Settings at its last pane.
    case systemSettings

    /// The settings extension identifier or legacy pane identifier of the link.
    public var paneIdentifier: String? {
        switch self {
        case .fullDiskAccess, .filesAndFolders, .automation, .localNetwork, .appManagement, .privacyAndSecurity, .fileVault:
            "com.apple.preference.security"
        case .keyboard: "com.apple.Keyboard-Settings.extension"
        case .loginItems: "com.apple.LoginItems-Settings.extension"
        case .timeMachine: "com.apple.Time-Machine-Settings.extension"
        case .appleIntelligence: "com.apple.Siri-Settings.extension"
        case .sound: "com.apple.Sound-Settings.extension"
        case .accessibility: "com.apple.Accessibility-Settings.extension"
        case .storage: "com.apple.settings.Storage"
        case .sharing: "com.apple.Sharing-Settings.extension"
        case .network: "com.apple.Network-Settings.extension"
        case .printersAndScanners: "com.apple.Print-Scan-Settings.extension"
        case .wallpaper: "com.apple.Wallpaper-Settings.extension"
        case .airDropAndHandoff: "com.apple.AirDrop-Handoff-Settings.extension"
        case .spotlight: "com.apple.Spotlight-Settings.extension"
        case .about: "com.apple.SystemProfiler.AboutExtension"
        case .general: "com.apple.systempreferences.GeneralSettings"
        case .displays: "com.apple.Displays-Settings.extension"
        case .iCloud: "com.apple.systempreferences.AppleIDSettings"
        case .systemSettings: nil
        }
    }

    /// The anchor inside the pane (`Privacy_AllFiles` …).
    public var anchor: String? {
        switch self {
        case .fullDiskAccess: "Privacy_AllFiles"
        case .filesAndFolders: "Privacy_FilesAndFolders"
        case .automation: "Privacy_Automation"
        case .localNetwork: "Privacy_LocalNetwork"
        case .appManagement: "Privacy_AppBundles"
        case .fileVault: "FileVault"
        default: nil
        }
    }

    /// Whether ``paneIdentifier`` is the bundle identifier of a settings extension (as opposed
    /// to the legacy security pane identifier), so tests can verify it on the running system.
    public var usesSettingsExtension: Bool {
        paneIdentifier != nil && paneIdentifier != "com.apple.preference.security"
    }

    /// The deep link (`x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles`).
    public var url: URL {
        var text = "x-apple.systempreferences:"
        if let paneIdentifier { text += paneIdentifier }
        if let anchor { text += "?" + anchor }
        return URL(string: text) ?? URL(fileURLWithPath: "/System/Applications/System Settings.app")
    }
}

/// A system app that MacExplorer opens from its menus (Tools ▸ System, DEV-008, DEV-154, CMD-155).
public enum SystemApp: String, Sendable, Hashable, CaseIterable {
    case systemSettings, diskUtility, activityMonitor, systemInformation, timeMachine, terminal, finder,
         screenSharing, console, photos, archiveUtility

    /// The bundle identifier.
    public var bundleIdentifier: String {
        switch self {
        case .systemSettings: "com.apple.systempreferences"
        case .diskUtility: "com.apple.DiskUtility"
        case .activityMonitor: "com.apple.ActivityMonitor"
        case .systemInformation: "com.apple.SystemProfiler"
        case .timeMachine: "com.apple.backup.launcher"
        case .terminal: "com.apple.Terminal"
        case .finder: "com.apple.finder"
        case .screenSharing: "com.apple.ScreenSharing"
        case .console: "com.apple.Console"
        case .photos: "com.apple.Photos"
        case .archiveUtility: "com.apple.archiveutility"
        }
    }

    /// The standard location, used when Launch Services does not know the app.
    public var standardLocation: URL {
        let path = switch self {
        case .systemSettings: "/System/Applications/System Settings.app"
        case .diskUtility: "/System/Applications/Utilities/Disk Utility.app"
        case .activityMonitor: "/System/Applications/Utilities/Activity Monitor.app"
        case .systemInformation: "/System/Applications/Utilities/System Information.app"
        case .timeMachine: "/System/Applications/Time Machine.app"
        case .terminal: "/System/Applications/Utilities/Terminal.app"
        case .finder: "/System/Library/CoreServices/Finder.app"
        case .screenSharing: "/System/Applications/Utilities/Screen Sharing.app"
        case .console: "/System/Applications/Utilities/Console.app"
        case .photos: "/System/Applications/Photos.app"
        case .archiveUtility: "/System/Library/CoreServices/Applications/Archive Utility.app"
        }
        return URL(fileURLWithPath: path, isDirectory: true)
    }
}

/// Opens System Settings panes and system apps (`SystemLinks`, §4.2).
public final class SystemLinks: Sendable {
    private let workspace: any WorkspaceClient
    private let metadata: ApplicationMetadataReader
    private let fileExists: @Sendable (String) -> Bool
    private let queue = IntegrationSupport.makeQueue("systemLinks")

    /// - Parameters:
    ///   - workspace: opens URLs and apps (tests inject a recording fake).
    ///   - fileExists: checks the standard app locations.
    public init(
        workspace: any WorkspaceClient = SystemWorkspace(),
        metadata: ApplicationMetadataReader = ApplicationMetadataReader(),
        fileExists: @escaping @Sendable (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) {
        self.workspace = workspace
        self.metadata = metadata
        self.fileExists = fileExists
    }

    /// Opens a System Settings pane; `false` when System Settings did not accept the link.
    @discardableResult
    public func open(_ pane: SystemSettingsPane) async -> Bool {
        let workspace = workspace
        let url = pane.url
        let opened = await IntegrationSupport.run(on: queue) { workspace.open(url) }
        if !opened { Log.system.error("System Settings link \(pane.rawValue, privacy: .public) was not opened") }
        return opened
    }

    /// The URL of a system app: Launch Services first, then its standard location.
    public func applicationURL(of app: SystemApp) async -> URL? {
        let workspace = workspace, fileExists = fileExists
        return await IntegrationSupport.run(on: queue) {
            if let url = workspace.applicationURL(bundleIdentifier: app.bundleIdentifier) { return url }
            return fileExists(app.standardLocation.path) ? app.standardLocation : nil
        }
    }

    /// The localized name of a system app ("Disk Utility" / „Festplattendienstprogramm“), for
    /// menu items and messages that name it (OPS area, CMD-155).
    public func displayName(of app: SystemApp) async -> String {
        guard let url = await applicationURL(of: app) else { return app.standardLocation.deletingPathExtension().lastPathComponent }
        let metadata = metadata
        return await IntegrationSupport.run(on: queue) { metadata.info(for: url).name }
    }

    /// Whether a system app is installed (Tools menu items are hidden otherwise).
    public func isInstalled(_ app: SystemApp) async -> Bool {
        await applicationURL(of: app) != nil
    }

    /// Launches (or activates) a system app.
    public func open(_ app: SystemApp) async throws(ExplorerError) {
        guard let url = await applicationURL(of: app) else {
            throw ExplorerError(.notFound, itemName: app.standardLocation.deletingPathExtension().lastPathComponent)
        }
        do {
            try await workspace.openApplication(at: url, options: .userOpen)
        } catch {
            throw ExplorerError(error, url: url)
        }
    }

    /// Opens documents or folders with a system app (Time Machine at a folder, Photos import).
    public func open(_ urls: [URL], with app: SystemApp) async throws(ExplorerError) {
        guard let applicationURL = await applicationURL(of: app) else {
            throw ExplorerError(.notFound, itemName: app.standardLocation.deletingPathExtension().lastPathComponent)
        }
        do {
            try await workspace.open(urls, withApplicationAt: applicationURL, options: .userOpen)
        } catch {
            throw ExplorerError(error, url: urls.first)
        }
    }
}
