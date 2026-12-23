import ExplorerCore
import ExplorerModel
import Foundation
import Synchronization

/// ``RuleServicing`` for tests: change signals are sent by the test, scripts and shortcuts are
/// only recorded.
public nonisolated final class FakeRuleServices: RuleServicing {
    /// A script or shortcut that would have run.
    public struct Run: Hashable, Sendable {
        /// `shortcut`, `shell` or `appleScript`.
        public var kind: String
        /// The name or text.
        public var text: String
        /// The path of the item.
        public var path: String

        /// A run.
        public init(kind: String, text: String, path: String) {
            self.kind = kind
            self.text = text
            self.path = path
        }
    }

    private struct State {
        var watchers: [UUID: (folder: String, continuation: AsyncStream<Void>.Continuation)] = [:]
        var runs: [Run] = []
        var failure: ExplorerError?
        var shortcuts = ["Resize", "Upload"]
    }

    private let state = Mutex(State())

    /// Services without watchers and runs.
    public init() {}

    /// The folders watched right now.
    public var watchedFolders: [String] { state.withLock { $0.watchers.values.map(\.folder).sorted() } }
    /// What ran, in order.
    public var runs: [Run] { state.withLock { $0.runs } }
    /// Makes every script and shortcut fail.
    public func setFailure(_ error: ExplorerError?) { state.withLock { $0.failure = error } }

    /// Reports a change to every watcher.
    public func signalChange() {
        state.withLock { $0.watchers.values.map(\.continuation) }.forEach { $0.yield() }
    }

    public func changes(in folder: URL, includesSubfolders: Bool) -> AsyncStream<Void> {
        let id = UUID()
        return AsyncStream { continuation in
            state.withLock { $0.watchers[id] = (Location.normalizedPath(folder.path(percentEncoded: false)), continuation) }
            continuation.onTermination = { [weak self] _ in self?.state.withLock { _ = $0.watchers.removeValue(forKey: id) } }
        }
    }

    public func shortcutNames() async -> [String] { state.withLock { $0.shortcuts } }

    private func record(_ kind: String, _ text: String, _ item: URL) throws(ExplorerError) {
        let failure = state.withLock { state -> ExplorerError? in
            state.runs.append(Run(kind: kind, text: text, path: Location.normalizedPath(item.path(percentEncoded: false))))
            return state.failure
        }
        if let failure { throw failure }
    }

    public func runShortcut(named name: String, item: URL) async throws(ExplorerError) { try record("shortcut", name, item) }
    public func runShellScript(_ script: String, item: URL) async throws(ExplorerError) { try record("shell", script, item) }
    public func runAppleScript(_ script: String, item: URL) async throws(ExplorerError) { try record("appleScript", script, item) }
}
