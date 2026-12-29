import AppKit
import ExplorerCore
import ExplorerOperations
import ExplorerSystem
import Foundation
@testable import ExplorerCommands

/// Records the app and window actions instead of touching `NSApplication`.
final class RecordingApplicationActions: ApplicationActionPerforming {
    /// The calls in order ("hide", "minimize:<id>", …).
    private(set) var calls: [String] = []
    /// The windows reported as full screen.
    var fullScreenWindows: Set<UUID> = []

    func activate() { calls.append("activate") }
    func hide() { calls.append("hide") }
    func hideOthers() { calls.append("hideOthers") }
    func unhideAll() { calls.append("unhideAll") }
    func terminate() { calls.append("terminate") }
    func minimize(windowID: UUID) { calls.append("minimize:\(windowID)") }
    func minimizeAll() { calls.append("minimizeAll") }
    func zoom(windowID: UUID) { calls.append("zoom:\(windowID)") }
    func toggleFullScreen(windowID: UUID) { calls.append("fullScreen:\(windowID)") }
    func isFullScreen(windowID: UUID) -> Bool { fullScreenWindows.contains(windowID) }
    func moveToMainDisplay(windowID: UUID) { calls.append("moveToMainDisplay:\(windowID)") }
    func gatherWindows() { calls.append("gatherWindows") }
    func bringAllToFront() { calls.append("bringAllToFront") }
    func bringToFront(windowID: UUID) { calls.append("bringToFront:\(windowID)") }
    func relaunch() { calls.append("relaunch") }
    /// The window order ``frontToBackWindowIDs()`` reports (front first).
    var frontToBack: [UUID] = []
    func frontToBackWindowIDs() -> [UUID] { frontToBack }
    /// The windows whose `NSWindow` exists (``cascade(windowID:from:)`` waits for them).
    var existingWindows: Set<UUID>?
    /// The cascades placed: (window, source).
    private(set) var cascades: [(window: UUID, source: UUID)] = []
    func cascade(windowID: UUID, from sourceID: UUID) -> Bool {
        if let existingWindows, !existingWindows.contains(windowID) || !existingWindows.contains(sourceID) { return false }
        cascades.append((windowID, sourceID))
        return true
    }
    /// The PNG returned by ``snapshotPNG(windowID:)``.
    var snapshot: Data? = Data([0x89, 0x50, 0x4E, 0x47])
    func snapshotPNG(windowID: UUID) -> Data? {
        calls.append("snapshot:\(windowID)")
        return snapshot
    }
}

/// A default file browser whose state the test sets.
final class FakeDefaultFileBrowser: DefaultFileBrowserControlling {
    var isDefault: Bool?
    /// Where this copy runs (MAC-G077); `nil` = an installed copy.
    var launchLocationIssue: LaunchLocationIssue?
    /// Thrown by the next ``makeDefault()`` (for example `protectedBySystem`).
    var makeDefaultError: ExplorerError?
    private(set) var calls: [String] = []

    init(isDefault: Bool) {
        self.isDefault = isDefault
    }

    func refresh() async { calls.append("refresh") }

    func makeDefault() async throws(ExplorerError) {
        calls.append("makeDefault")
        if let makeDefaultError { throw makeDefaultError }
        isDefault = true
    }

    func restoreFinder() async throws(ExplorerError) {
        calls.append("restoreFinder")
        isDefault = false
    }
}

/// Records terminal launches.
final class RecordingTerminal: TerminalLaunching {
    private(set) var windows: [(folder: URL, terminal: String)] = []
    private(set) var tabs: [(folder: URL, terminal: String)] = []
    private(set) var commands: [(command: String, folder: URL, terminal: String)] = []

    func openWindow(at folder: URL, terminalBundleIdentifier: String) async throws(ExplorerError) {
        windows.append((folder, terminalBundleIdentifier))
    }

    func openTab(at folder: URL, terminalBundleIdentifier: String) async throws(ExplorerError) {
        tabs.append((folder, terminalBundleIdentifier))
    }

    func runCommand(_ commandLine: String, in folder: URL, terminalBundleIdentifier: String) async throws(ExplorerError) {
        commands.append((commandLine, folder, terminalBundleIdentifier))
    }

    private(set) var logins: [(account: String, port: Int?, password: ServerPassword)] = []

    func openSSH(_ key: ServerPasswordKey, port: Int?, password: ServerPassword, terminalBundleIdentifier: String) async throws(ExplorerError) {
        logins.append((key.account, port, password))
    }
}

/// Fixed templates and a Templates folder.
final class FakeTemplates: TemplateProviding {
    var list: [NewItemTemplate]
    let folder: URL
    private(set) var ensuredFolder = false

    init(list: [NewItemTemplate], folder: URL) {
        self.list = list
        self.folder = folder
    }

    func templates() async throws -> [NewItemTemplate] { list }

    func ensureTemplatesFolder() async throws -> URL {
        ensuredFolder = true
        return folder
    }
}

/// Records Show in Finder.
final class RecordingFinder: FinderRevealing {
    private(set) var revealed: [[URL]] = []
    private(set) var emptiedTrash = 0
    func showInFinder(_ urls: [URL]) async throws(ExplorerError) { revealed.append(urls) }
    func emptyTrashWithFinder() async throws(ExplorerError) { emptiedTrash += 1 }
    private(set) var openedFinder = 0
    func openFinder() async throws(ExplorerError) { openedFinder += 1 }
}

/// Records printing.
final class RecordingPrinter: DocumentPrinting {
    private(set) var printed: [[URL]] = []
    func printDocuments(_ urls: [URL]) async throws(ExplorerError) { printed.append(urls) }
}

/// Records app launches with arguments.
final class RecordingLauncher: ApplicationLaunching {
    private(set) var launches: [(url: URL, arguments: [String])] = []
    func launch(_ applicationURL: URL, arguments: [String]) async throws(ExplorerError) { launches.append((applicationURL, arguments)) }
}

/// Records services (nonisolated: `ServicePerforming` is a Sendable service protocol).
nonisolated final class RecordingServices: ServicePerforming, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var storage: [(name: String, folder: URL)] = []

    /// The services performed.
    var performed: [(name: String, folder: URL)] { lock.withLock { storage } }

    func perform(service serviceName: String, withFolder folder: URL) async -> Bool {
        lock.withLock { storage.append((serviceName, folder)) }
        return true
    }
}

/// The D-66 text scale steps, like ExplorerDesign's `TextScale`.
final class FakeTextScale: TextScaleControlling {
    static let steps: [Double] = [0.85, 1.0, 1.25, 1.5, 1.75, 2.0, 2.25]
    var customFactor: Double?

    var factor: Double { customFactor ?? 1 }
    var followsSystem: Bool { customFactor == nil }
    var canIncrease: Bool { Self.steps.contains { $0 > factor + 0.001 } }
    var canDecrease: Bool { Self.steps.contains { $0 < factor - 0.001 } }

    func increase() -> Double? {
        guard let next = Self.steps.first(where: { $0 > factor + 0.001 }) else { return nil }
        customFactor = next
        return next
    }

    func decrease() -> Double? {
        guard let previous = Self.steps.last(where: { $0 < factor - 0.001 }) else { return nil }
        customFactor = previous
        return previous
    }

    func resetToDefault() { customFactor = nil }
}
