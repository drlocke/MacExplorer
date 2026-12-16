import AppKit
import Darwin
import ExplorerBrowserUI
import ExplorerCommands
import ExplorerCore
import ExplorerDesign
import ExplorerDialogsUI
import ExplorerModel
import ExplorerOperations
import ExplorerSystem
import Foundation
import Synchronization

// Small adapters between the packages that the composition root owns (plan §4.1 rule 8).

// MARK: - Text scale (A11Y-G081)

/// ExplorerDesign's `TextScale` has exactly the members View ▸ Text Size needs.
extension TextScale: @retroactive TextScaleControlling {}

// MARK: - Dialog system links (OPS-G026, OPS-G030, OPS-069, OPS-072, NAV-151)

/// The system places the dialogs link to, over ExplorerSystem's `SystemLinks` and the cloud
/// provider detector.
final class SystemDialogActions: DialogSystemActions {
    private let links: SystemLinks
    private let cloud: CloudProviderDetector
    private let workspace: NSWorkspace

    /// Actions for the user's home folder.
    init(homeDirectory: URL, links: SystemLinks = SystemLinks(), workspace: NSWorkspace = .shared) {
        self.links = links
        cloud = CloudProviderDetector(homeDirectory: homeDirectory)
        self.workspace = workspace
    }

    func openPrivacySettings(fullDiskAccess: Bool) {
        let links = links
        Task { await links.open(fullDiskAccess ? .fullDiskAccess : .filesAndFolders) }
    }

    func openStorageSettings() {
        let links = links
        Task { await links.open(.storage) }
    }

    func openDiskUtility() {
        let links = links
        Task {
            do throws(ExplorerError) {
                try await links.open(.diskUtility)
            } catch {
                Log.error(error, category: .system, context: "Opening Disk Utility")
            }
        }
    }

    func openFileProviderSettings() {
        let links = links
        Task { await links.open(.loginItems) }
    }

    func openProviderApplication(providerName: String?, managesStorage: Bool) {
        guard let application = providerApplicationURL(named: providerName) else {
            if managesStorage { openStorageSettings() }
            return
        }
        workspace.openApplication(at: application, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error { Log.app.error("Opening the provider app failed: \(error.localizedDescription, privacy: .public)") }
        }
    }

    /// Privacy & Security ▸ App Management (OPS-066: "MacExplorer was prevented from modifying
    /// apps on your Mac."), where the user lets MacExplorer change other apps.
    func openAppManagementSettings() {
        workspace.open(Self.appManagementSettingsURL, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error { Log.app.error("Opening the App Management settings failed: \(error.localizedDescription, privacy: .public)") }
        }
    }

    /// The System Settings link of Privacy & Security ▸ App Management (the legacy security pane
    /// with the `Privacy_AppBundles` anchor, which System Settings resolves on macOS 26 and 27).
    static let appManagementSettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles")
        ?? URL(fileURLWithPath: "/System/Applications/System Settings.app")

    func showInProvider(_ item: URL?, providerName: String?) {
        guard let application = providerApplicationURL(named: providerName) else { return }
        let items = item.map { [$0] } ?? []
        workspace.open(items, withApplicationAt: application, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error { Log.app.error("Showing an item in the provider app failed: \(error.localizedDescription, privacy: .public)") }
        }
    }

    /// The app of a cloud provider by its display or provider name.
    private func providerApplicationURL(named name: String?) -> URL? {
        let providers = cloud.providers()
        let provider = name.flatMap { name in providers.first { $0.providerName == name || $0.displayName == name } } ?? providers.first
        guard let identifier = provider?.appBundleIdentifier else { return nil }
        return workspace.urlForApplication(withBundleIdentifier: identifier)
    }
}

// MARK: - Administrator operations (D-55, OPS-066)

/// The engine's privileged primitives over ExplorerOperations' `AppleScriptPrivilegedExecutor`
/// (`do shell script … with administrator privileges`). The engine calls it only after the user
/// chose *Continue as Administrator* (`OperationContext.runPrivileged`), so that choice is the
/// confirmation.
struct EnginePrivilegedExecutor: PrivilegedPrimitiveExecuting {
    /// Confirms the requests of the engine's explicit administrator path.
    struct ChosenByUser: PrivilegedConfirming {
        func isConfirmed(_ request: PrivilegedRequest) async -> Bool { true }
    }

    private let executor: any PrivilegedExecuting

    /// An adapter over an executor (production: the AppleScript executor).
    init(executor: any PrivilegedExecuting = AppleScriptPrivilegedExecutor(confirmation: ChosenByUser())) {
        self.executor = executor
    }

    func perform(_ primitive: PrivilegedPrimitive, reason: String) async throws {
        _ = try await executor.execute(PrivilegedRequest(PrivilegedCommand(Self.operation(for: primitive)), reason: reason))
    }

    /// The vetted command of a primitive (`chflags` for flag changes).
    static func operation(for primitive: PrivilegedPrimitive) -> PrivilegedCommand.Operation {
        switch primitive {
        case .copy(let source, let destination): .copy(source: source, destination: destination)
        case .move(let source, let destination): .move(source: source, destination: destination)
        case .remove(let url): .delete(url)
        case .createFolder(let url): .makeDirectory(url)
        case .setFlags(let url, let flags): .setFlagBits(url, flags: flags)
        }
    }
}

// MARK: - Folders of other users (DEV-162)

/// Open as Administrator (Read-Only) of the access-denied page (DEV-162): the model's read-only
/// administrator listing of the folder in the tab, listed through the administrator helper
/// (D-55's vetted `ls`, `PrivilegedExecuting.listDirectory`). The user's click on the button is
/// the confirmation; the system then asks for the password, and declining it throws
/// `cancelled`, as does a tab that moved on meanwhile.
final class AdministratorFolderBrowser: AdministratorFolderBrowsing {
    private let privileged: any PrivilegedExecuting

    /// A browser over an administrator helper (production: the AppleScript executor).
    init(privileged: any PrivilegedExecuting) {
        self.privileged = privileged
    }

    func showReadOnly(_ folder: URL, in tab: TabModel) async throws(ExplorerError) {
        try await tab.showReadOnlyAsAdministrator(folder, using: privileged)
    }
}

/// Whether a denied folder belongs to another user (DEV-162): the owner `stat` reports, which
/// needs only search permission on the parent folder, so it also answers for another user's
/// `drwx------` home folder. The call runs on a private serial queue (never on the main thread or
/// the cooperative pool) and gives up after ``timeout`` (a stalled network volume); `nil` (owner
/// unknown) keeps the NAV-G023 placeholder.
nonisolated struct FolderOwnerLookup: FolderOwnershipChecking {
    /// How long an answer may take.
    static let timeout: DispatchTimeInterval = .seconds(2)
    private static let queue = DispatchQueue(label: "de.macexplorer.app.folderOwner", qos: .userInitiated)
    private static let timer = DispatchQueue(label: "de.macexplorer.app.folderOwner.timeout")

    /// The user MacExplorer runs as.
    let userID: uid_t

    init(userID: uid_t = getuid()) {
        self.userID = userID
    }

    func isOwnedByAnotherUser(_ folder: URL) async -> Bool? {
        guard folder.isFileURL else { return nil }
        let userID = userID
        return await withCheckedContinuation { (continuation: CheckedContinuation<Bool?, Never>) in
            let answer = SingleAnswer(continuation)
            Self.queue.async {
                answer.resume(Self.owner(of: folder).map { $0 != userID })
            }
            Self.timer.asyncAfter(deadline: .now() + Self.timeout) { answer.resume(nil) }
        }
    }

    /// The owner of a file-system object (`stat`, following a symbolic link), `nil` when it
    /// cannot be read.
    static func owner(of url: URL) -> uid_t? {
        var info = stat()
        let status = url.withUnsafeFileSystemRepresentation { path in path.map { stat($0, &info) } ?? -1 }
        return status == 0 ? info.st_uid : nil
    }

    /// Resumes a continuation once: with the owner's answer or, after the timeout, with `nil`.
    private final class SingleAnswer: Sendable {
        private let continuation: Mutex<CheckedContinuation<Bool?, Never>?>

        init(_ continuation: CheckedContinuation<Bool?, Never>) {
            self.continuation = Mutex(continuation)
        }

        func resume(_ value: Bool?) {
            continuation.withLock { $0.take() }?.resume(returning: value)
        }
    }
}

// MARK: - The administrator path of ExplorerSystem (D-55, DEV-056, DEV-016, DEV-168)

/// ExplorerSystem's administrator path (`AdministratorCommandRunning`: folder sharing in
/// Properties ▸ Sharing, disk ownership, formatting, indexing) over ExplorerOperations' vetted
/// allow-list executor (D-55): a request runs only when it is exactly one command of the
/// allow-list (`sharing -a …/-r …`, the listed `diskutil` subcommands, `mdutil -i on|off` and
/// `mdutil -E`). Anything else is refused before any password prompt. The caller's explicit
/// click is the confirmation; the prompt names what MacExplorer is about to change.
nonisolated struct VettedAdministratorCommands: AdministratorCommandRunning {
    private let executor: any PrivilegedExecuting

    /// An adapter over an executor (production: the AppleScript executor).
    init(executor: any PrivilegedExecuting = AppleScriptPrivilegedExecutor(confirmation: EnginePrivilegedExecutor.ChosenByUser())) {
        self.executor = executor
    }

    func runAsAdministrator(_ request: ProcessRequest) async throws -> ProcessResult {
        guard let command = Self.command(for: request) else {
            Log.app.error("Refused an administrator request outside the allow-list: \(request.executable.lastPathComponent, privacy: .public)")
            throw ExplorerError(.unsupported, itemName: request.executable.lastPathComponent,
                                underlyingDescription: "not a command of the administrator allow-list")
        }
        let output = try await executor.execute(PrivilegedRequest(command, reason: Self.reason(for: command)))
        return ProcessResult(exitStatus: 0, standardOutput: Data(output.utf8))
    }

    /// The allow-list command a request spells out exactly, `nil` for anything else.
    static func command(for request: ProcessRequest) -> PrivilegedCommand? {
        let arguments = request.arguments
        var operation: PrivilegedCommand.Operation?
        switch request.executable.path {
        case "/usr/sbin/sharing":
            if arguments.count == 6, arguments[0] == "-a", arguments[2] == "-S", arguments[4] == "-s" {
                operation = .shareFolder(URL(fileURLWithPath: arguments[1], isDirectory: true), name: arguments[3])
            } else if arguments.count == 2, arguments[0] == "-r" {
                operation = .stopSharing(name: arguments[1])
            }
        case "/usr/sbin/diskutil":
            if let first = arguments.first, let subcommand = PrivilegedCommand.DiskutilSubcommand(rawValue: first) {
                operation = .diskutil(subcommand, arguments: Array(arguments.dropFirst()))
            }
        case "/usr/bin/mdutil":
            if arguments.count == 3, arguments[0] == "-i", arguments[1] == "on" || arguments[1] == "off" {
                operation = .setIndexing(volume: URL(fileURLWithPath: arguments[2], isDirectory: true), enabled: arguments[1] == "on")
            } else if arguments.count == 2, arguments[0] == "-E" {
                operation = .eraseIndex(volume: URL(fileURLWithPath: arguments[1], isDirectory: true))
            }
        default:
            break
        }
        guard let operation else { return nil }
        let command = PrivilegedCommand(operation)
        // The vetted command must spell the request exactly (no extra or reordered options).
        guard command.executable == request.executable.path, command.arguments == arguments else { return nil }
        do {
            try command.validate()
        } catch {
            return nil
        }
        return command
    }

    /// The text of the password prompt.
    static func reason(for command: PrivilegedCommand) -> String {
        switch command.operation {
        case .shareFolder, .stopSharing: loc("administrator.reason.sharing")
        case .setIndexing, .eraseIndex: loc("administrator.reason.indexing")
        default: loc("administrator.reason.disk")
        }
    }
}
