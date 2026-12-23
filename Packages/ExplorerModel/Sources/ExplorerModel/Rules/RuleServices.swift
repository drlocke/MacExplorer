import ExplorerCore
import ExplorerFileSystem
import ExplorerSystem
import Foundation

/// What automatic rules need from the system beyond the services every window uses: change
/// signals of whole folder trees, shortcuts and scripts (RULE-002, RULE-005).
public nonisolated protocol RuleServicing: Sendable {
    /// Signals changes in a folder until the consumer stops.
    func changes(in folder: URL, includesSubfolders: Bool) -> AsyncStream<Void>
    /// The names of the shortcuts of the Shortcuts app.
    func shortcutNames() async -> [String]
    /// Runs a shortcut with an item as input.
    func runShortcut(named name: String, item: URL) async throws(ExplorerError)
    /// Runs a shell script; the item's path is `$1`.
    func runShellScript(_ script: String, item: URL) async throws(ExplorerError)
    /// Runs an AppleScript; the item's path is the first argument of `on run`.
    func runAppleScript(_ script: String, item: URL) async throws(ExplorerError)
}

/// ``RuleServicing`` for the app, on ExplorerFileSystem's directory watcher and ExplorerSystem's
/// Quick Actions.
public nonisolated struct LiveRuleServices: RuleServicing {
    private let actions: QuickActionService

    /// The time after which a script or shortcut is stopped, so it cannot block the other rules.
    static let timeout: Duration = .seconds(300)

    /// The services of the app.
    public init(actions: QuickActionService = QuickActionService()) {
        self.actions = actions
    }

    public func changes(in folder: URL, includesSubfolders: Bool) -> AsyncStream<Void> {
        DirectoryWatcher.changeSignals(in: folder, includesSubfolders: includesSubfolders)
    }

    public func shortcutNames() async -> [String] {
        await actions.availableShortcuts().map(\.name)
    }

    public func runShortcut(named name: String, item: URL) async throws(ExplorerError) {
        try await actions.runShortcut(named: name, with: [item], timeout: Self.timeout)
    }

    public func runShellScript(_ script: String, item: URL) async throws(ExplorerError) {
        // The path is an argument, never part of the script text, so no file name can be read as
        // a command.
        try await actions.runCustomCommand(
            named: loc("rules.script.shell"), executable: URL(filePath: "/bin/zsh"), arguments: ["-c", script, "MacExplorer", item.modelPath],
            workingDirectory: item.deletingLastPathComponent(), timeout: Self.timeout
        )
    }

    public func runAppleScript(_ script: String, item: URL) async throws(ExplorerError) {
        try await actions.runCustomCommand(
            named: loc("rules.script.appleScript"), executable: URL(filePath: "/usr/bin/osascript"), arguments: ["-e", script, item.modelPath],
            workingDirectory: item.deletingLastPathComponent(), timeout: Self.timeout
        )
    }
}

/// ``RuleServicing`` that watches and runs nothing (tests, snapshots, headless modes).
public nonisolated struct InactiveRuleServices: RuleServicing {
    /// The services.
    public init() {}

    public func changes(in folder: URL, includesSubfolders: Bool) -> AsyncStream<Void> { AsyncStream { $0.finish() } }
    public func shortcutNames() async -> [String] { [] }
    public func runShortcut(named name: String, item: URL) async throws(ExplorerError) { throw ExplorerError(.unsupported) }
    public func runShellScript(_ script: String, item: URL) async throws(ExplorerError) { throw ExplorerError(.unsupported) }
    public func runAppleScript(_ script: String, item: URL) async throws(ExplorerError) { throw ExplorerError(.unsupported) }
}
