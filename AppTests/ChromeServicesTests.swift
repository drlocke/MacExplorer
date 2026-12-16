import AppKit
import ExplorerChromeUI
import ExplorerCommands
import ExplorerCore
import ExplorerModel
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import MacExplorer

/// The adapters behind the chrome's panes and bars (PANE-077, PANE-102, DEV-124, DEV-126).
@Suite(.timeLimit(.minutes(2))) struct ChromeServicesTests {
    @Test func folderSizesEndWithTheCompleteCount() async throws {
        let directory = try TemporaryDirectory(prefix: "MacExplorerFolderSizes")
        let folder = directory.url.appending(component: "Project", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder.appending(component: "Sources", directoryHint: .isDirectory), withIntermediateDirectories: true)
        try Data(repeating: 1, count: 1000).write(to: folder.appending(component: "a.bin"))
        try Data(repeating: 2, count: 500).write(to: folder.appending(components: "Sources", "b.bin"))
        let service = FolderSizeService()
        var last: FolderSizeProgress?
        for await progress in service.sizes(of: folder) { last = progress }
        let final = try #require(last)
        #expect(final.isComplete)
        #expect(final.logicalSize == 1500)
        #expect(final.fileCount == 2)
        #expect(final.folderCount == 1)
        #expect(!final.hasUnreadableItems)
    }

    @Test func gitSummariesCountTheChangesAndListTheFolderItems() {
        let root = URL(fileURLWithPath: "/Users/alex/Code/App", isDirectory: true)
        let entries = [
            GitStatusEntry(kind: .changed, indexStatus: "M", worktreeStatus: ".", path: "README.md"),
            GitStatusEntry(kind: .changed, indexStatus: ".", worktreeStatus: "M", path: "Sources/main.swift"),
            GitStatusEntry(kind: .untracked, path: "Sources/New.swift"),
            GitStatusEntry(kind: .untracked, path: "Assets/"),
            GitStatusEntry(kind: .ignored, path: "build/"),
        ]
        let status = GitRepositoryStatus(root: root, branch: GitBranchInfo(commit: "abc", head: "main", upstream: "origin/main", ahead: 2, behind: 1),
                                         entries: entries)
        let date = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let info = GitRepositoryInfo(status: status, lastCommit: GitCommitInfo(hash: "abc", message: "Ship it", author: "Alex", date: date))
        let rootSummary = GitSummaryService.summary(of: info, folder: root)
        #expect(rootSummary.branch == "main" && rootSummary.upstream == "origin/main")
        #expect(rootSummary.ahead == 2 && rootSummary.behind == 1)
        #expect(rootSummary.index.modified == status.indexChanges.modified)
        #expect(rootSummary.workingTree.added == status.worktreeChanges.added)
        #expect(rootSummary.lastCommitMessage == "Ship it" && rootSummary.lastCommitAuthor == "Alex" && rootSummary.lastCommitDate == date)
        #expect(Set(rootSummary.changedItems.map(\.lastPathComponent)) == ["README.md", "Assets"], "only the items directly inside the folder")
        #expect(!rootSummary.isTimedOut)
        let sources = GitSummaryService.summary(of: info, folder: root.appending(component: "Sources", directoryHint: .isDirectory))
        #expect(Set(sources.changedItems.map(\.lastPathComponent)) == ["main.swift", "New.swift"])
    }

    @Test func gitSettingsFollowAppendixB() {
        var settings = AppSettings()
        settings[AppSettings.Keys.integrationsGitShowStatus] = false
        settings[AppSettings.Keys.integrationsGitDetectRepositories] = true
        settings[AppSettings.Keys.integrationsGitRepositories] = [.path("/Users/alex/Code/App")]
        let options = GitSummaryService.integrationSettings(settings)
        #expect(!options.showsStatus)
        #expect(options.detectsRepositories)
        #expect(options.listedRepositories.map(\.path) == ["/Users/alex/Code/App"])
    }

    @Test func foldersOutsideRepositoriesHaveNoGitSummary() async throws {
        let directory = try TemporaryDirectory(prefix: "MacExplorerGit")
        let service = GitSummaryService(service: GitStatusService(watchesMetadata: false)) { AppSettings() }
        #expect(await service.summary(for: directory.url) == nil, "without listed or detected repositories no git runs")
    }

    /// DEV-127: the details pane and the status bar query a folder's Git summary again when its
    /// repository changes. `changes(for:)` yields for changes of the folder's repository
    /// (ExplorerSystem's metadata watchers report them through `invalidate(repositoryAt:)`), not
    /// for other repositories and not while `integrations.git.showStatus` is off; outside
    /// repositories it ends at once.
    @Test func gitChangesFollowTheFoldersRepository() async throws {
        let directory = try TemporaryDirectory(prefix: "MacExplorerGitChanges")
        let repository = directory.url.appending(component: "Repo", directoryHint: .isDirectory)
        let other = directory.url.appending(component: "Other", directoryHint: .isDirectory)
        for root in [repository, other] {
            try FileManager.default.createDirectory(at: root.appending(components: ".git", "refs", directoryHint: .isDirectory), withIntermediateDirectories: true)
            try Data("ref: refs/heads/main\n".utf8).write(to: root.appending(components: ".git", "HEAD"))
        }
        let sources = repository.appending(component: "Sources", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        let status = GitStatusService(watchesMetadata: false)
        let holder = SettingsHolder(AppSettings())
        holder.update {
            $0[AppSettings.Keys.integrationsGitShowStatus] = true
            $0[AppSettings.Keys.integrationsGitDetectRepositories] = true
        }
        let service = GitSummaryService(service: status) { holder.current }

        // Outside repositories nothing is watched: the stream ends.
        var outside = service.changes(for: directory.url).makeAsyncIterator()
        #expect(await outside.next() == nil, "a folder outside repositories has no changes to follow")

        let stream = service.changes(for: sources)
        let yields = YieldCounter()
        let consumer = Task {
            for await _ in stream { yields.count += 1 }
        }
        defer { consumer.cancel() }
        // The subscription starts asynchronously: report changes until the first one arrives.
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while yields.count == 0, ContinuousClock.now < deadline {
            await status.invalidate(repositoryAt: repository)
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(yields.count > 0, "a change of the folder's repository is reported")
        try await Task.sleep(for: .milliseconds(200))
        yields.count = 0
        await status.invalidate(repositoryAt: other)
        try await Task.sleep(for: .milliseconds(500))
        #expect(yields.count == 0, "another repository's change is not reported")
        holder.update { $0[AppSettings.Keys.integrationsGitShowStatus] = false }
        await status.invalidate(repositoryAt: repository)
        try await Task.sleep(for: .milliseconds(500))
        #expect(yields.count == 0, "nothing is reported while Git status is off")
        holder.update { $0[AppSettings.Keys.integrationsGitShowStatus] = true }
        await status.invalidate(repositoryAt: repository)
        try await eventuallyOnMain(timeout: .seconds(10), "changes are reported again once Git status is on") { yields.count > 0 }
    }

    /// The repository comparison of `changes(for:)` never touches the disk: `/private/var` and
    /// `/var` are the same folder, a trailing slash does not matter.
    @Test func gitChangePathsAreComparedAsText() {
        let root = GitSummaryService.comparablePath(of: URL(fileURLWithPath: "/private/var/folders/x/Repo/", isDirectory: true))
        #expect(root == "/var/folders/x/Repo")
        #expect(GitSummaryService.comparablePath(of: URL(fileURLWithPath: "/var/folders/x/Repo", isDirectory: true)) == root)
        #expect(GitSummaryService.comparablePath(of: URL(fileURLWithPath: "/private/tmp/Repo", isDirectory: true)) == "/tmp/Repo")
        #expect(GitSummaryService.comparablePath(of: URL(fileURLWithPath: "/Users/alex/Repository", isDirectory: true)) != root)
        #expect(GitSummaryService.comparablePath(of: URL(fileURLWithPath: "/", isDirectory: true)) == "/")
    }

    @Test func commandMenuEntriesKeepTheirFields() {
        #expect(ChromeMenuEntries.entry(.separator).kind == .separator)
        #expect(ChromeMenuEntries.entry(.header("Columns")) == .header("Columns"))
        var entry = CommandMenuEntry(command: .sortByName, title: "Name", payload: .string("name"))
        entry.check = .on
        entry.isDefault = true
        entry.toolTip = "Sort by name"
        entry.symbolName = "textformat"
        entry.tagColorIndex = TagColor.red.rawValue
        let chrome = ChromeMenuEntries.entry(entry)
        #expect(chrome.kind == .item && chrome.command == .sortByName && chrome.title == "Name" && chrome.payload == .string("name"))
        #expect(chrome.check == .on && chrome.isDefault && chrome.toolTip == "Sort by name" && chrome.symbolName == "textformat")
        #expect(chrome.tagColor == .red)
    }

    /// PANE-016, PANE-074: the chrome's shared folders are the share points `sharing -l` lists
    /// as shared over SMB; AFP-only and unshared points are left out.
    @Test func networkSharingListsTheSMBSharePoints() async throws {
        let runner = ScriptedSharingRunner()
        runner.output = ScriptedSharingRunner.listing([("Team Files", "/Users/alex/Projects", true), ("Old", "/Users/alex/Old", false)])
        let provider = NetworkSharingService(service: FileSharingService(runner: runner, administrator: nil, cacheLifetime: .zero))
        #expect(await provider.sharedFolders() == [NetworkSharedFolder(path: "/Users/alex/Projects", name: "Team Files")])
        #expect(runner.requests.map(\.executable.path) == ["/usr/sbin/sharing"])
        #expect(runner.requests.map(\.arguments) == [["-l"]], "only the read-only listing runs (no administrator path)")
    }
}

/// `sharing -l` with a listing the test sets (nothing else runs; the real tool is never called).
nonisolated final class ScriptedSharingRunner: ProcessRunning {
    private let state = Mutex<(output: String, requests: [ProcessRequest])>(("", []))

    /// The listing `sharing -l` prints.
    var output: String {
        get { state.withLock { $0.output } }
        set { state.withLock { $0.output = newValue } }
    }

    /// The requests in order.
    var requests: [ProcessRequest] { state.withLock { $0.requests } }

    /// `sharing -l` output for share points (name, path, shared over SMB).
    static func listing(_ points: [(name: String, path: String, smb: Bool)]) -> String {
        var lines = ["List of Share Points"]
        for point in points {
            lines += ["name:\t\t\(point.name)", "path:\t\t\(point.path)", "\tafp:\t{", "\t\tname:\t\(point.name)", "\t\tshared:\t1", "\t}",
                      "\tsmb:\t{", "\t\tname:\t\(point.name)", "\t\tshared:\t\(point.smb ? 1 : 0)", "\t\tguest access:\t0", "\t}"]
        }
        return lines.joined(separator: "\n")
    }

    func run(_ request: ProcessRequest) async throws -> ProcessResult {
        let output = state.withLock { state -> String in
            state.requests.append(request)
            return state.output
        }
        guard request.executable.path == "/usr/sbin/sharing" else { return ProcessResult(exitStatus: 1) }
        return ProcessResult(exitStatus: 0, standardOutput: Data(output.utf8))
    }

    func stream(_ request: ProcessRequest) -> AsyncThrowingStream<ProcessOutput, any Error> {
        AsyncThrowingStream { continuation in
            Task {
                let result = try await self.run(request)
                continuation.yield(.standardOutput(result.standardOutput))
                continuation.yield(.exited(status: result.exitStatus, terminatedBySignal: false))
                continuation.finish()
            }
        }
    }
}

/// Settings a test changes while a service reads them from another task.
nonisolated final class SettingsHolder: Sendable {
    private let settings: Mutex<AppSettings>

    init(_ settings: AppSettings) {
        self.settings = Mutex(settings)
    }

    var current: AppSettings { settings.withLock { $0 } }

    func update(_ change: (inout AppSettings) -> Void) {
        settings.withLock { change(&$0) }
    }
}

/// Counts the values a main-actor consumer received.
final class YieldCounter {
    var count = 0
}
