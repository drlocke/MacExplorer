import ExplorerCore
import Foundation
import ServiceManagement

/// Registers and unregisters the login item and the privileged helper (`SMAppService`).
public protocol ServiceRegistrationControlling: Sendable {
    /// Unregisters the main app as login item; `false` when it was not registered.
    func unregisterLoginItem() async throws -> Bool
    /// Unregisters the privileged helper daemon; `false` when it was not registered.
    func unregisterHelper(plistName: String) async throws -> Bool
}

/// The production implementation on `SMAppService`.
public struct SystemServiceRegistration: ServiceRegistrationControlling {
    public init() {}

    public func unregisterLoginItem() async throws -> Bool {
        let service = SMAppService.mainApp
        guard service.status == .enabled || service.status == .requiresApproval else { return false }
        try await service.unregister()
        return true
    }

    public func unregisterHelper(plistName: String) async throws -> Bool {
        let service = SMAppService.daemon(plistName: plistName)
        guard service.status == .enabled || service.status == .requiresApproval else { return false }
        try await service.unregister()
        return true
    }
}

/// One step of the uninstall flow, in execution order (MAC-G076).
public enum IntegrationResetStep: String, Sendable, Hashable, CaseIterable {
    case restoreFolderHandler
    case removeFileViewer
    case unregisterLoginItem
    case unregisterHelper
    case unregisterLaunchServices
    case resetPrivacyGrants
    case removeUserData
    case removeKeychainItems
    case moveAppToTrash

    /// The line of the confirmation and the summary ("Restore Finder as the default file browser").
    public var title: String {
        switch self {
        case .restoreFolderHandler: loc("reset.step.restoreFolderHandler")
        case .removeFileViewer: loc("reset.step.removeFileViewer")
        case .unregisterLoginItem: loc("reset.step.unregisterLoginItem")
        case .unregisterHelper: loc("reset.step.unregisterHelper")
        case .unregisterLaunchServices: loc("reset.step.unregisterLaunchServices")
        case .resetPrivacyGrants: loc("reset.step.resetPrivacyGrants")
        case .removeUserData: loc("reset.step.removeUserData")
        case .removeKeychainItems: loc("reset.step.removeKeychainItems")
        case .moveAppToTrash: loc("reset.step.moveAppToTrash")
        }
    }
}

/// What the uninstall flow does besides the always-run steps 1–5.
public struct IntegrationResetOptions: Sendable, Hashable {
    /// "Also remove my data" (default off; `PURGE=1` for `make uninstall`).
    public var removesUserData: Bool
    /// Remove the Keychain items MacExplorer created itself: the remembered passwords of disk
    /// images, encrypted volumes and servers (``MacExplorerKeychain``). Network passwords saved in
    /// the macOS dialog are shared with Finder and stay. Set only on the user's explicit request: the purge variant (`--purge`,
    /// `PURGE=1`) or the in-app confirmation.
    public var removesKeychainItems: Bool
    /// The in-app flow moves the app to the Trash at the end; the headless form does not.
    public var movesAppToTrash: Bool

    public init(removesUserData: Bool = false, removesKeychainItems: Bool = false, movesAppToTrash: Bool = false) {
        self.removesUserData = removesUserData
        self.removesKeychainItems = removesKeychainItems
        self.movesAppToTrash = movesAppToTrash
    }

    /// The steps these options run, in order (the confirmation lists exactly these).
    public var steps: [IntegrationResetStep] {
        IntegrationResetStep.allCases.filter { step in
            switch step {
            case .removeUserData: removesUserData
            case .removeKeychainItems: removesKeychainItems
            case .moveAppToTrash: movesAppToTrash
            default: true
            }
        }
    }
}

/// The result of one step.
public enum IntegrationResetOutcome: Sendable, Hashable {
    case done
    /// Nothing to do (for example no login item was registered).
    case notNeeded
    case failed(ExplorerError)

    public var succeeded: Bool {
        if case .failed = self { return false }
        return true
    }
}

/// The summary of the uninstall flow.
public struct IntegrationResetReport: Sendable, Hashable {
    public var results: [(step: IntegrationResetStep, outcome: IntegrationResetOutcome)] {
        get { entries.map { ($0.step, $0.outcome) } }
        set { entries = newValue.map { Entry(step: $0.step, outcome: $0.outcome) } }
    }

    struct Entry: Sendable, Hashable {
        var step: IntegrationResetStep
        var outcome: IntegrationResetOutcome
    }

    var entries: [Entry] = []

    public init() {}

    /// The outcome of a step, `nil` when it did not run.
    public func outcome(of step: IntegrationResetStep) -> IntegrationResetOutcome? {
        entries.first { $0.step == step }?.outcome
    }

    /// Whether every step succeeded.
    public var succeeded: Bool { entries.allSatisfy(\.outcome.succeeded) }

    /// `tccutil reset` failed: the summary names the remaining grants and links to Privacy & Security.
    public var privacyGrantsRemain: Bool { outcome(of: .resetPrivacyGrants)?.succeeded == false }

    /// The summary lines ("✓ Restore Finder as the default file browser", "✗ … (reason)").
    public var summaryLines: [String] {
        entries.map { entry in
            switch entry.outcome {
            case .done, .notNeeded: loc("reset.summary.done \(entry.step.title)")
            case .failed(let error): loc("reset.summary.failed \(entry.step.title) \(error.message)")
            }
        }
    }
}

/// The uninstall routine shared by Settings ▸ Advanced ▸ Maintenance [Uninstall MacExplorer…],
/// `MacExplorer --reset-integration` (headless) and `make uninstall` (MAC-G076, D-70).
///
/// Steps, in order: restore Finder as folder handler; remove `NSFileViewer` if it names
/// MacExplorer; unregister the login item and the helper; unregister from LaunchServices and
/// refresh the services; `tccutil reset All`; optionally remove the user's data and MacExplorer's
/// own Keychain items (never network passwords); the in-app flow finally moves the app to the
/// Trash. A failing step never stops the
/// following ones. The global shortcut needs no reset: its registration ends with the process.
public final class IntegrationReset: Sendable {
    /// The command-line switch of the headless form, handled in `main.swift`.
    public static let headlessArgument = "--reset-integration"
    /// With this switch the headless form also removes the user's data (`make uninstall PURGE=1`).
    public static let purgeArgument = "--purge"
    /// The helper's LaunchDaemon plist name (DEV-204).
    public static let helperPlistName = "de.macexplorer.MacExplorer.helper.plist"
    /// `lsregister`.
    public static let lsregisterURL = URL(fileURLWithPath:
        "/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister")
    public static let tccutilURL = URL(fileURLWithPath: "/usr/bin/tccutil")
    public static let defaultsURL = URL(fileURLWithPath: "/usr/bin/defaults")

    private let identity: AppIdentity
    private let defaultViewer: DefaultFileViewerService
    private let registration: any ServiceRegistrationControlling
    private let processRunner: any ProcessRunning
    private let dynamicServices: any DynamicServicesUpdating
    private let workspace: any WorkspaceClient
    private let homeDirectory: URL
    private let temporaryDirectory: URL
    private let keychainCleaner: (@Sendable () async throws -> Void)?
    private let queue = IntegrationSupport.makeQueue("integrationReset")

    /// - Parameters:
    ///   - identity: the app copy to reset.
    ///   - defaultViewer: restores Finder and removes `NSFileViewer`.
    ///   - registration: `SMAppService` access.
    ///   - processRunner: runs `lsregister`, `tccutil` and `defaults`.
    ///   - dynamicServices: `NSUpdateDynamicServices`.
    ///   - workspace: moves the app to the Trash.
    ///   - homeDirectory, temporaryDirectory: the roots of the data locations (tests: temporary folders).
    ///   - keychainCleaner: removes the Keychain items MacExplorer created (the disk image,
    ///     volume and server passwords of ``MacExplorerKeychain``; network passwords shared with Finder are
    ///     never touched). It runs only for options with `removesKeychainItems`; tests inject a
    ///     fake or `nil` (the step then reports "not needed").
    public init(
        identity: AppIdentity = .current,
        defaultViewer: DefaultFileViewerService? = nil,
        registration: any ServiceRegistrationControlling = SystemServiceRegistration(),
        processRunner: any ProcessRunning = ProcessRunner(),
        dynamicServices: any DynamicServicesUpdating = SystemDynamicServices(),
        workspace: any WorkspaceClient = SystemWorkspace(),
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        temporaryDirectory: URL = FileManager.default.temporaryDirectory,
        keychainCleaner: (@Sendable () async throws -> Void)? = MacExplorerKeychain().cleaner
    ) {
        self.identity = identity
        self.defaultViewer = defaultViewer ?? DefaultFileViewerService(identity: identity, workspace: workspace, dynamicServices: dynamicServices)
        self.registration = registration
        self.processRunner = processRunner
        self.dynamicServices = dynamicServices
        self.workspace = workspace
        self.homeDirectory = homeDirectory
        self.temporaryDirectory = temporaryDirectory
        self.keychainCleaner = keychainCleaner
    }

    /// The options of the headless form: `--purge` or `PURGE=1` remove the user's data and the
    /// Keychain items MacExplorer created (the explicit request of `make uninstall PURGE=1`);
    /// the headless form never moves the app to the Trash (`make uninstall` deletes it).
    public static func headlessOptions(arguments: [String], environment: [String: String]) -> IntegrationResetOptions {
        let purge = arguments.contains(purgeArgument) || ["1", "yes", "true"].contains(environment["PURGE"]?.lowercased() ?? "")
        return IntegrationResetOptions(removesUserData: purge, removesKeychainItems: purge, movesAppToTrash: false)
    }

    /// The data locations removed with "Also remove my data".
    public static func userDataLocations(homeDirectory: URL, temporaryDirectory: URL, bundleIdentifier: String) -> [URL] {
        let library = homeDirectory.appendingPathComponent("Library", isDirectory: true)
        return [
            library.appendingPathComponent("Application Support/MacExplorer", isDirectory: true),
            library.appendingPathComponent("Caches/\(bundleIdentifier)", isDirectory: true), // posix-name: fixed Library path plus the reverse-DNS bundle identifier
            library.appendingPathComponent("Saved Application State/\(bundleIdentifier).savedState", isDirectory: true), // posix-name: fixed Library path plus the reverse-DNS bundle identifier
            library.appendingPathComponent("HTTPStorages/\(bundleIdentifier)", isDirectory: true), // posix-name: fixed Library path plus the reverse-DNS bundle identifier
            library.appendingPathComponent("HTTPStorages/\(bundleIdentifier).binarycookies", isDirectory: false), // posix-name: fixed Library path plus the reverse-DNS bundle identifier
            library.appendingPathComponent("WebKit/\(bundleIdentifier)", isDirectory: true), // posix-name: fixed Library path plus the reverse-DNS bundle identifier
            library.appendingPathComponent("Logs/MacExplorer", isDirectory: true),
            temporaryDirectory.appendingPathComponent("MacExplorer", isDirectory: true),
        ]
    }

    /// Runs the steps of `options` and reports each one.
    public func run(_ options: IntegrationResetOptions) async -> IntegrationResetReport {
        var report = IntegrationResetReport()
        for step in options.steps {
            let outcome = await perform(step)
            if case .failed(let error) = outcome { Log.error(error, category: .system, context: "Uninstall step \(step.rawValue) failed") }
            report.entries.append(.init(step: step, outcome: outcome))
        }
        return report
    }

    private func perform(_ step: IntegrationResetStep) async -> IntegrationResetOutcome {
        do {
            switch step {
            case .restoreFolderHandler:
                let status = await defaultViewer.status()
                if case .finder = status.folderHandler { return .notNeeded }
                if case .otherApp = status.folderHandler { return .notNeeded }
                try await defaultViewer.restoreFinder()
                return .done
            case .removeFileViewer:
                return try await defaultViewer.removeFileViewerIfMacExplorer() ? .done : .notNeeded
            case .unregisterLoginItem:
                return try await registration.unregisterLoginItem() ? .done : .notNeeded
            case .unregisterHelper:
                return try await registration.unregisterHelper(plistName: Self.helperPlistName) ? .done : .notNeeded
            case .unregisterLaunchServices:
                try await runTool(Self.lsregisterURL, ["-u", identity.bundleURL.path])
                await dynamicServices.updateDynamicServices()
                return .done
            case .resetPrivacyGrants:
                try await runTool(Self.tccutilURL, ["reset", "All", identity.bundleIdentifier])
                return .done
            case .removeUserData:
                try? await runTool(Self.defaultsURL, ["delete", identity.bundleIdentifier])
                try await removeDataLocations()
                return .done
            case .removeKeychainItems:
                guard let keychainCleaner else { return .notNeeded }
                try await keychainCleaner()
                return .done
            case .moveAppToTrash:
                _ = try await workspace.recycle([identity.bundleURL])
                return .done
            }
        } catch {
            return .failed(ExplorerError(error))
        }
    }

    private func runTool(_ tool: URL, _ arguments: [String]) async throws {
        let result = try await processRunner.run(ProcessRequest(executable: tool, arguments: arguments, timeout: .seconds(30)))
        _ = try result.checked(tool: tool.lastPathComponent)
    }

    private func removeDataLocations() async throws {
        let locations = Self.userDataLocations(homeDirectory: homeDirectory, temporaryDirectory: temporaryDirectory,
                                               bundleIdentifier: identity.bundleIdentifier)
        try await IntegrationSupport.run(on: queue) {
            var firstError: (any Error)?
            for location in locations where FileManager.default.fileExists(atPath: location.path) {
                do {
                    try FileManager.default.removeItem(at: location)
                } catch {
                    if firstError == nil { firstError = error }
                }
            }
            if let firstError { throw firstError }
        }
    }
}
