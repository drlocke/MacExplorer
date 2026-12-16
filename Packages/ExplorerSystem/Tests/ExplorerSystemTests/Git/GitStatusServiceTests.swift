import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

/// Parser, model and locator tests with fixture records.
struct GitPorcelainTests {
    static func records(_ parts: [String]) -> Data {
        Data(parts.map { $0 + "\0" }.joined().utf8)
    }

    static let fixture = records([
        "# branch.oid 1234567890abcdef1234567890abcdef12345678",
        "# branch.head main",
        "# branch.upstream origin/main",
        "# branch.ab +2 -1",
        "1 .M N... 100644 100644 100644 aaaa bbbb src/modified file.swift",
        "1 M. N... 100644 100644 100644 aaaa bbbb src/staged.swift",
        "1 A. N... 000000 100644 100644 0000 bbbb docs/added.md",
        "2 R. N... 100644 100644 100644 aaaa bbbb R100 docs/new name.md", "docs/old name.md",
        "2 .R N... 100644 100644 100644 aaaa bbbb R090 lib/renamed.swift", "lib/original.swift",
        "u UU N... 100644 100644 100644 100644 aaaa bbbb cccc conflict.txt",
        "? notes/untracked.txt",
        "? build tmp/",
        "! ignored.log",
        "! Pods/",
        "1 .D N... 100644 100644 000000 aaaa aaaa gone.txt",
    ])

    @Test func recordsMapToTheSpecifiedStatuses() {
        let (branch, entries) = GitPorcelainParser.parse(Self.fixture)
        #expect(branch.commit == "1234567890abcdef1234567890abcdef12345678")
        #expect(branch.head == "main")
        #expect(branch.upstream == "origin/main")
        #expect(branch.ahead == 2 && branch.behind == 1)
        let byPath = Dictionary(entries.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        #expect(byPath["src/modified file.swift"]?.status == .modified)
        #expect(byPath["src/staged.swift"]?.status == .staged)
        #expect(byPath["docs/added.md"]?.status == .added)
        #expect(byPath["docs/new name.md"]?.status == .stagedRenamed)
        #expect(byPath["docs/new name.md"]?.originalPath == "docs/old name.md")
        #expect(byPath["lib/renamed.swift"]?.status == .renamed)
        #expect(byPath["conflict.txt"]?.status == .mergeConflict)
        #expect(byPath["notes/untracked.txt"]?.status == .untracked)
        #expect(byPath["ignored.log"]?.status == nil)
        #expect(byPath["gone.txt"]?.status == .modified)
    }

    @Test func foldersShowTheHighestPriorityStatusOfTheirContents() {
        let root = URL(fileURLWithPath: "/repo", isDirectory: true)
        let (branch, entries) = GitPorcelainParser.parse(Self.fixture)
        let status = GitRepositoryStatus(root: root, branch: branch, entries: entries)
        #expect(status.status(ofRelativePath: "src", isDirectory: true) == .staged)
        #expect(status.status(ofRelativePath: "docs", isDirectory: true) == .added)
        #expect(status.status(ofRelativePath: "", isDirectory: true) == .mergeConflict)
        #expect(status.status(ofRelativePath: "build tmp", isDirectory: true) == .untracked)
        #expect(status.status(ofRelativePath: "build tmp/deep/file.o", isDirectory: false) == .untracked)
        #expect(status.status(ofRelativePath: "Pods/x.swift", isDirectory: false) == nil)
        #expect(status.status(ofRelativePath: "clean", isDirectory: true) == nil)
        #expect(status.status(ofRelativePath: "src/clean.swift", isDirectory: false) == nil)
        #expect(status.status(of: URL(fileURLWithPath: "/repo/src/staged.swift"), isDirectory: false) == .staged)
        #expect(status.status(of: URL(fileURLWithPath: "/elsewhere/x"), isDirectory: false) == nil)
        #expect(status.changedItems(in: URL(fileURLWithPath: "/repo/src")).map(\.lastPathComponent) == ["modified file.swift", "staged.swift"])
    }

    @Test func aFolderWithAModifiedAndAnUntrackedFileShowsUntracked() {
        let entries = GitPorcelainParser.parse(Self.records(["1 .M N... 100644 100644 100644 a b dir/a.txt", "? dir/b.txt"])).entries
        let status = GitRepositoryStatus(root: URL(fileURLWithPath: "/r"), branch: GitBranchInfo(), entries: entries)
        #expect(status.status(ofRelativePath: "dir", isDirectory: true) == .untracked)
    }

    @Test func countsAndSummaries() {
        let (branch, entries) = GitPorcelainParser.parse(Self.fixture)
        let status = GitRepositoryStatus(root: URL(fileURLWithPath: "/repo"), branch: branch, entries: entries)
        #expect(status.indexChanges == GitChangeCounts(added: 1, modified: 2, deleted: 0))
        #expect(status.worktreeChanges == GitChangeCounts(added: 2, modified: 2, deleted: 1))
        #expect(status.conflicts == 1)
        #expect(status.statusBarSummary == "main \u{2191}2 | +1 ~2 \u{2212}0 | +2 ~2 \u{2212}1")
        #expect(status.branch.aheadBehindText == "\u{2191}2 \u{2193}1")
        #expect(!status.isClean)
    }

    @Test func statusLabelsAndBadges() {
        LocalizationOverride.withLanguage("en") {
            #expect(GitFileStatus.allCases.map(\.label) == ["Merge Conflict", "Untracked", "Added", "Staged", "Staged (renamed)", "Modified", "Renamed"])
        }
        LocalizationOverride.withLanguage("de") {
            #expect(GitFileStatus.allCases.map(\.label)
                == ["Zusammenführungskonflikt", "Nicht nachverfolgt", "Hinzugefügt", "Bereitgestellt", "Bereitgestellt (umbenannt)", "Geändert", "Umbenannt"])
        }
        #expect(GitFileStatus.allCases.map(\.badgeLetter) == ["C", "U", "A", "S", "R", "M", "R"])
        #expect(GitFileStatus.mergeConflict < GitFileStatus.renamed)
        #expect(GitFileStatus.modified.propertyValue == .string("modified"))
        for status in GitFileStatus.allCases {
            #expect(PropertyEnumeration.enumeration(.gitStatus).contains(status.rawValue))
        }
    }

    @Test func detachedHeadAndInitialCommit() {
        let (branch, _) = GitPorcelainParser.parse(Self.records(["# branch.oid (initial)", "# branch.head (detached)"]))
        #expect(branch.commit == nil)
        #expect(branch.head == nil)
        LocalizationOverride.withLanguage("en") { #expect(branch.displayName == "(detached)") }
        LocalizationOverride.withLanguage("de") { #expect(branch.displayName == "(losgelöst)") }
        #expect(branch.aheadBehindText.isEmpty)
    }

    @Test func malformedRecordsAreSkipped() {
        let entries = GitPorcelainParser.parse(Self.records(["1 .M short", "x unknown", "?", "", "2 R. N... 1 2 3 a b R100"])).entries
        #expect(entries.isEmpty)
    }

    @Test func commitLines() {
        let commit = GitPorcelainParser.parseCommit("abc\u{0}Alex\u{0}2026-09-25T10:02:03+02:00\u{0}Fix the thing\n", includesHash: true)
        #expect(commit?.hash == "abc")
        #expect(commit?.author == "Alex")
        #expect(commit?.message == "Fix the thing")
        #expect(commit?.date == ISO8601DateFormatter().date(from: "2026-09-25T08:02:03Z"))
        let path = GitPorcelainParser.parseCommit("Subject\u{0}Alex\u{0}2026-09-25T10:02:03Z\n", includesHash: false)
        #expect(path?.message == "Subject")
        #expect(GitPorcelainParser.parseCommit("", includesHash: false) == nil)
    }

    @Test func unavailableTexts() {
        LocalizationOverride.withLanguage("en") {
            #expect(GitUnavailableReason.gitNotInstalled.message == "Git isn’t installed. Install the Command Line Tools to show Git status.")
            #expect(GitUnavailableReason.timeout.message == "Git status unavailable (timeout)")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(GitUnavailableReason.gitNotInstalled.message == "Git ist nicht installiert. Installiere die Command Line Tools, um den Git-Status anzuzeigen.")
            #expect(GitUnavailableReason.timeout.message == "Git-Status nicht verfügbar (Zeitüberschreitung)")
        }
    }
}

@Suite(.timeLimit(.minutes(3)))
struct GitToolLocatorTests {
    @Test func withoutDeveloperToolsNoGitIsFoundAndUsrBinGitIsNeverUsed() async {
        let runner = ProcessScript { _ in .failure(2, error: "xcode-select: error: unable to get active developer directory") }
        let locator = GitToolLocator(processRunner: runner, isExecutable: { $0.path == "/usr/bin/git" })
        #expect(await locator.locate() == nil)
        #expect(runner.requests.allSatisfy { $0.executable.path == "/usr/bin/xcode-select" })
    }

    @Test func candidatesInOrder() async {
        let clt = GitToolLocator(processRunner: ProcessScript(), isExecutable: { _ in true })
        #expect(await clt.locate() == GitToolLocator.commandLineToolsGit)
        let xcode = GitToolLocator(processRunner: ProcessScript { _ in .text("/Applications/Xcode-beta.app/Contents/Developer\n") },
                                   isExecutable: { $0.path == "/Applications/Xcode-beta.app/Contents/Developer/usr/bin/git" })
        #expect(await xcode.locate()?.path == "/Applications/Xcode-beta.app/Contents/Developer/usr/bin/git")
        let brew = GitToolLocator(processRunner: ProcessScript { _ in .failure(2, error: "") }, isExecutable: { $0.path == "/usr/local/bin/git" })
        #expect(await brew.locate()?.path == "/usr/local/bin/git")
    }

    @Test func aMissingGitShowsTheSettingsHint() async {
        let runner = ProcessScript { _ in .failure(2, error: "") }
        let service = GitStatusService(processRunner: runner, toolLocator: GitToolLocator(processRunner: runner, isExecutable: { _ in false }))
        #expect(await service.unavailableReason() == .gitNotInstalled)
        let repository = GitRepository(root: URL(fileURLWithPath: "/tmp/none"), gitDirectory: URL(fileURLWithPath: "/tmp/none/.git"), isListed: true)
        #expect(await service.status(of: repository) == .failure(.gitNotInstalled))
        #expect(!runner.requests.contains { $0.executable.lastPathComponent == "git" })
    }
}

struct GitRepositoryLocatorTests {
    struct Fixture {
        let directory: TemporaryDirectory
        let repo: URL, worktree: URL, submodule: URL, plain: URL
        init() throws {
            directory = try TemporaryDirectory()
            repo = try directory.createFolder("repo")
            _ = try directory.createFile("repo/.git/HEAD", contents: "ref: refs/heads/main\n")
            _ = try directory.createFolder("repo/src/deep")
            _ = try directory.createFolder("repo/.git/worktrees/feature")
            _ = try directory.createFile("repo/.git/worktrees/feature/HEAD", contents: "ref: refs/heads/feature\n")
            worktree = try directory.createFolder("feature")
            _ = try directory.createFile("feature/.git", contents: "gitdir: ../repo/.git/worktrees/feature\n")
            _ = try directory.createFolder("repo/.git/modules/lib")
            submodule = try directory.createFolder("repo/lib")
            _ = try directory.createFile("repo/lib/.git", contents: "gitdir: ../.git/modules/lib\n")
            plain = try directory.createFolder("plain")
        }
    }

    @Test func withoutDetectionAndListingThereIsNoRepository() throws {
        let fixture = try Fixture()
        let locator = GitRepositoryLocator(isRemoteOrCloud: { _ in false })
        #expect(locator.repository(for: fixture.repo.appendingPathComponent("src"), settings: GitIntegrationSettings()) == nil)
        let listed = GitIntegrationSettings(listedRepositories: [fixture.repo])
        let found = locator.repository(for: fixture.repo.appendingPathComponent("src/deep"), settings: listed)
        #expect(found.map { IntegrationSupport.canonicalPath($0.root) } == IntegrationSupport.canonicalPath(fixture.repo))
        #expect(found?.isListed == true)
        #expect(locator.repository(for: fixture.repo, settings: GitIntegrationSettings(showsStatus: false, listedRepositories: [fixture.repo])) == nil)
        #expect(locator.repository(for: fixture.plain, settings: listed) == nil)
    }

    @Test func detectionFindsWorktreesAndSubmodules() throws {
        let fixture = try Fixture()
        let locator = GitRepositoryLocator(isRemoteOrCloud: { _ in false })
        let settings = GitIntegrationSettings(detectsRepositories: true)
        let worktree = try #require(locator.repository(for: fixture.worktree, settings: settings))
        #expect(IntegrationSupport.canonicalPath(worktree.gitDirectory) == IntegrationSupport.canonicalPath(fixture.repo.appendingPathComponent(".git/worktrees/feature")))
        let submodule = try #require(locator.repository(for: fixture.submodule, settings: settings))
        #expect(IntegrationSupport.canonicalPath(submodule.root) == IntegrationSupport.canonicalPath(fixture.submodule))
        #expect(submodule.gitDirectory.path.hasSuffix(".git/modules/lib"))
        #expect(locator.repository(for: fixture.plain, settings: settings) == nil)
        #expect(!submodule.isListed)
    }

    @Test func remoteRootsAreSkippedUnlessListed() throws {
        let fixture = try Fixture()
        let locator = GitRepositoryLocator(isRemoteOrCloud: { _ in true })
        #expect(locator.repository(for: fixture.repo, settings: GitIntegrationSettings(detectsRepositories: true)) == nil)
        #expect(locator.repository(for: fixture.repo, settings: GitIntegrationSettings(detectsRepositories: true, listedRepositories: [fixture.repo])) != nil)
        #expect(GitRepositoryLocator.isRemoteOrCloud(URL(fileURLWithPath: "/Users/alex/Library/Mobile Documents/com~apple~CloudDocs/x")))
    }

    @Test func aListedSubfolderUsesTheEnclosingRepository() throws {
        let fixture = try Fixture()
        let locator = GitRepositoryLocator(isRemoteOrCloud: { _ in false })
        let found = locator.repository(for: fixture.repo.appendingPathComponent("src/deep"),
                                       settings: GitIntegrationSettings(listedRepositories: [fixture.repo.appendingPathComponent("src")]))
        #expect(found.map { IntegrationSupport.canonicalPath($0.root) } == IntegrationSupport.canonicalPath(fixture.repo))
    }

    @Test func metadataPathsAndWatcherRelevance() {
        let repository = GitRepository(root: URL(fileURLWithPath: "/r"), gitDirectory: URL(fileURLWithPath: "/r/.git"), isListed: false)
        #expect(repository.metadataPaths.map(\.lastPathComponent) == ["HEAD", "index", "refs"])
        #expect(GitMetadataWatcher.isRelevant("/r/.git/HEAD", gitDirectory: "/r/.git"))
        #expect(GitMetadataWatcher.isRelevant("/r/.git/refs/heads/main", gitDirectory: "/r/.git"))
        #expect(GitMetadataWatcher.isRelevant("/r/.git/index", gitDirectory: "/r/.git"))
        #expect(!GitMetadataWatcher.isRelevant("/r/.git/index.lock", gitDirectory: "/r/.git"))
        #expect(!GitMetadataWatcher.isRelevant("/r/.git/objects/ab/cdef", gitDirectory: "/r/.git"))
        #expect(!GitMetadataWatcher.isRelevant("/r/src/file", gitDirectory: "/r/.git"))
    }
}

/// Service tests with a scripted process runner.
@Suite(.timeLimit(.minutes(3)))
struct GitStatusServiceScriptedTests {
    static let git = URL(fileURLWithPath: "/opt/homebrew/bin/git")

    func service(_ runner: ProcessScript, timeout: Duration = GitStatusService.statusTimeout) -> GitStatusService {
        GitStatusService(processRunner: runner, toolLocator: GitToolLocator(processRunner: runner, isExecutable: { $0 == Self.git }),
                         statusTimeout: timeout, watchesMetadata: false)
    }

    func repository(in directory: TemporaryDirectory) throws -> GitRepository {
        _ = try directory.createFile(".git/HEAD", contents: "ref: refs/heads/main\n")
        _ = try directory.createFile(".git/refs/heads/main", contents: "abc\n")
        _ = try directory.createFile(".git/index", contents: "index")
        return GitRepository(root: directory.url, gitDirectory: directory.url(".git"), isListed: true)
    }

    @Test func everyCallUsesTheSafetyEnvironmentAndArguments() async throws {
        let directory = try TemporaryDirectory()
        let repository = try repository(in: directory)
        let runner = ProcessScript { request in
            request.arguments.contains("status") ? ProcessScript.Response(output: GitPorcelainTests.fixture) : .text("")
        }
        let service = service(runner)
        guard case .success(let status) = await service.status(of: repository) else {
            Issue.record("expected a status")
            return
        }
        #expect(status.branch.head == "main")
        let request = try #require(runner.requests.first { $0.executable == Self.git })
        #expect(request.environment?["GIT_OPTIONAL_LOCKS"] == "0")
        #expect(request.environment?["GIT_TERMINAL_PROMPT"] == "0")
        #expect(Array(request.arguments.prefix(6)) == ["-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null", "-C", directory.url.path])
        #expect(request.arguments.suffix(5) == ["status", "--porcelain=v2", "--branch", "-z", "--untracked-files=normal"])
        #expect(request.timeout == .seconds(2))
    }

    @Test func statusIsCachedUntilHEADOrTheIndexChangeOrItIsInvalidated() async throws {
        let directory = try TemporaryDirectory()
        let repository = try repository(in: directory)
        let runner = ProcessScript { _ in ProcessScript.Response(output: GitPorcelainTests.fixture) }
        let service = service(runner)
        _ = await service.status(of: repository)
        _ = await service.status(of: repository)
        #expect(runner.requests.filter { $0.arguments.contains("status") }.count == 1)
        try Data("changed index".utf8).write(to: directory.url(".git/index"))
        _ = await service.status(of: repository)
        #expect(runner.requests.filter { $0.arguments.contains("status") }.count == 2)
        await service.invalidate(repositoryAt: directory.url)
        _ = await service.status(of: repository)
        #expect(runner.requests.filter { $0.arguments.contains("status") }.count == 3)
        await service.releaseVolume(URL(fileURLWithPath: "/"))
        _ = await service.status(of: repository)
        #expect(runner.requests.filter { $0.arguments.contains("status") }.count == 4)
        // As a VolumeUser the service releases the volume of a record (DEVICES-G10).
        let user: any VolumeUser = service
        await user.releaseVolume(DeviceFixtures.record(.startup, name: "Macintosh HD"))
        _ = await service.status(of: repository)
        #expect(runner.requests.filter { $0.arguments.contains("status") }.count == 5)
    }

    @Test func theStatusJobReadsTheRepositoryWithMaterializationOff() async throws {
        // DEV-067: HEAD, the current ref, commondir and the index are read on the service's
        // work queue, which runs with the dataless-file policy "do not materialize" and never
        // on the cooperative pool; the status and last-commit jobs work through it.
        let directory = try TemporaryDirectory()
        let repository = try repository(in: directory)
        let runner = ProcessScript { request in
            request.arguments.contains("status") ? ProcessScript.Response(output: GitPorcelainTests.fixture) : .text("")
        }
        let service = service(runner)
        #expect(await service.workerPolicy() == .doNotMaterialize)
        guard case .success = await service.status(of: repository) else {
            Issue.record("expected a status")
            return
        }
        _ = await service.lastCommit(of: repository)
        _ = await service.lastCommits(for: [directory.url("src/file.swift")], in: repository)
        #expect(await service.workerPolicy() == .doNotMaterialize, "the policy holds for every work item")
        #expect(runner.requests.filter { $0.arguments.contains("status") }.count == 1)
    }

    @Test func timeoutsAndRefusalsAreReported() async throws {
        let directory = try TemporaryDirectory()
        let repository = try repository(in: directory)
        let slow = ProcessScript { _ in .init(thrown: ExplorerError(.timeout)) }
        #expect(await service(slow).status(of: repository) == .failure(.timeout))
        let refused = ProcessScript { _ in .failure(128, error: "fatal: detected dubious ownership in repository at '/x'\nTo add an exception … safe.directory") }
        #expect(await service(refused).status(of: repository) == .failure(.refused))
        let broken = ProcessScript { _ in .failure(128, error: "fatal: not a git repository") }
        #expect(await service(broken).status(of: repository) == .failure(.failed))
    }

    @Test func lastCommitsAreComputedOnlyForTheRequestedRowsWithAtMostFourWorkers() async throws {
        let directory = try TemporaryDirectory()
        let repository = try repository(in: directory)
        let runner = ProcessScript { request in
            guard request.arguments.contains("log") else { return .init() }
            var response = ProcessScript.Response.text("Change \(request.arguments.last ?? "")\u{0}Alex\u{0}2026-09-25T10:00:00Z\n")
            response.delay = .milliseconds(30)
            return response
        }
        let service = service(runner)
        let visible = (1...10).map { directory.url("file\($0).txt") }
        let commits = await service.lastCommits(for: visible, in: repository)
        #expect(commits.count == 10)
        #expect(commits[visible[0]]?.message == "Change file1.txt")
        let logCalls = runner.requests.filter { $0.arguments.contains("log") }
        #expect(logCalls.count == 10)
        #expect(runner.maximumConcurrency <= GitStatusService.maximumLogWorkers)
        #expect(logCalls.allSatisfy { $0.arguments.suffix(2).first == "--" })
        _ = await service.lastCommits(for: Array(visible.prefix(3)), in: repository)
        #expect(runner.requests.filter { $0.arguments.contains("log") }.count == 10, "cached by (HEAD, path)")
        try Data("def\n".utf8).write(to: directory.url(".git/refs/heads/main"))
        _ = await service.lastCommits(for: [visible[0]], in: repository)
        #expect(runner.requests.filter { $0.arguments.contains("log") }.count == 11, "a new HEAD invalidates")
    }

    @Test func repositoryInfoCombinesStatusAndTheLastCommit() async throws {
        let directory = try TemporaryDirectory()
        let repository = try repository(in: directory)
        let runner = ProcessScript { request in
            if request.arguments.contains("status") { return ProcessScript.Response(output: GitPorcelainTests.fixture) }
            return .text("abc\u{0}Alex\u{0}2026-09-25T10:00:00Z\u{0}Initial commit\n")
        }
        guard case .success(let info) = await service(runner).repositoryInfo(of: repository) else {
            Issue.record("expected info")
            return
        }
        #expect(info.branch.head == "main")
        #expect(info.lastCommit?.message == "Initial commit")
        #expect(info.lastCommit?.author == "Alex")
    }

    @Test func changeNotifications() async throws {
        let directory = try TemporaryDirectory()
        let service = service(ProcessScript())
        let stream = await service.changes()
        await service.invalidate(repositoryAt: directory.url)
        var iterator = stream.makeAsyncIterator()
        #expect(await iterator.next() == directory.url)
    }
}

/// End-to-end tests against temporary repositories created with the real git.
@Suite(.timeLimit(.minutes(3)))
struct GitStatusServiceTests {
    static let git: URL? = [GitToolLocator.commandLineToolsGit, GitToolLocator.xcodeDefaultGit].first { FileManager.default.isExecutableFile(atPath: $0.path) }
    static var hasGit: Bool { git != nil }

    @discardableResult
    static func run(_ arguments: [String], in directory: URL) throws -> String {
        try Fixtures.run(git?.path ?? "/usr/bin/false", ["-c", "user.name=Alex", "-c", "user.email=alex@example.com", "-c", "init.defaultBranch=main",
                                                         "-c", "commit.gpgsign=false"] + arguments, in: directory)
    }

    static func makeRepository() throws -> (TemporaryDirectory, GitRepository) {
        let directory = try TemporaryDirectory()
        try run(["init", "-q"], in: directory.url)
        _ = try directory.createFile("tracked1.txt", contents: "one\n")
        _ = try directory.createFile("tracked2.txt", contents: "two\n")
        _ = try directory.createFile("src/code.swift", contents: "let x = 1\n")
        try run(["add", "."], in: directory.url)
        try run(["commit", "-q", "-m", "Initial commit"], in: directory.url)
        let repository = try #require(GitRepositoryLocator(isRemoteOrCloud: { _ in false })
            .repository(for: directory.url, settings: GitIntegrationSettings(detectsRepositories: true)))
        return (directory, repository)
    }

    func service() -> GitStatusService {
        GitStatusService(watchesMetadata: false)
    }

    @Test(.enabled(if: GitStatusServiceTests.hasGit))
    func aRepositoryWithOneStagedAndTwoModifiedFiles() async throws {
        let (directory, repository) = try Self.makeRepository()
        _ = try directory.createFile("new.txt", contents: "new\n")
        try Self.run(["add", "new.txt"], in: directory.url)
        try "changed\n".write(to: directory.url("tracked1.txt"), atomically: true, encoding: .utf8)
        try "changed\n".write(to: directory.url("src/code.swift"), atomically: true, encoding: .utf8)
        _ = try directory.createFile("untracked/file.txt", contents: "u")
        guard case .success(let info) = await service().repositoryInfo(of: repository) else {
            Issue.record("git status failed")
            return
        }
        #expect(info.branch.head == "main")
        #expect(info.status.indexChanges == GitChangeCounts(added: 1))
        #expect(info.status.worktreeChanges == GitChangeCounts(added: 1, modified: 2))
        #expect(info.lastCommit?.message == "Initial commit")
        #expect(info.lastCommit?.author == "Alex")
        #expect(info.status.status(of: directory.url("new.txt"), isDirectory: false) == .added)
        #expect(info.status.status(of: directory.url("tracked1.txt"), isDirectory: false) == .modified)
        #expect(info.status.status(of: directory.url("tracked2.txt"), isDirectory: false) == nil)
        #expect(info.status.status(of: directory.url("src"), isDirectory: true) == .modified)
        #expect(info.status.status(of: directory.url("untracked/file.txt"), isDirectory: false) == .untracked)
        #expect(info.status.status(of: directory.url("untracked"), isDirectory: true) == .untracked)
        let commits = await service().lastCommits(for: [directory.url("tracked2.txt")], in: repository)
        #expect(commits[directory.url("tracked2.txt")]?.message == "Initial commit")
    }

    @Test(.enabled(if: GitStatusServiceTests.hasGit))
    func renamesAndConflicts() async throws {
        let (directory, repository) = try Self.makeRepository()
        try Self.run(["mv", "tracked2.txt", "renamed.txt"], in: directory.url)
        guard case .success(let status) = await service().status(of: repository) else {
            Issue.record("git status failed")
            return
        }
        let entry = try #require(status.entries.first { $0.path == "renamed.txt" })
        #expect(entry.status == .stagedRenamed)
        #expect(entry.originalPath == "tracked2.txt")
    }

    @Test(.enabled(if: GitStatusServiceTests.hasGit))
    func fsmonitorCommandsAndHooksNeverRun() async throws {
        let (directory, repository) = try Self.makeRepository()
        let marker = directory.url("marker")
        let script = try directory.createFile("fsmonitor.sh", contents: "#!/bin/sh\ntouch '\(marker.path)'\nexit 0\n")
        try directory.setPermissions("fsmonitor.sh", 0o755)
        try Self.run(["config", "core.fsmonitor", script.path], in: directory.url)
        let hook = try directory.createFile(".git/hooks/post-index-change", contents: "#!/bin/sh\ntouch '\(marker.path)'\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hook.path)
        try "changed\n".write(to: directory.url("tracked1.txt"), atomically: true, encoding: .utf8)
        guard case .success = await service().status(of: repository) else {
            Issue.record("git status failed")
            return
        }
        #expect(!FileManager.default.fileExists(atPath: marker.path))
    }

    @Test(.enabled(if: GitStatusServiceTests.hasGit))
    func statusWorksWhileAnotherGitHoldsTheIndexLock() async throws {
        let (directory, repository) = try Self.makeRepository()
        let lock = try directory.createFile(".git/index.lock", contents: "held by another git")
        try "changed\n".write(to: directory.url("tracked1.txt"), atomically: true, encoding: .utf8)
        guard case .success(let status) = await service().status(of: repository) else {
            Issue.record("git status failed")
            return
        }
        #expect(status.status(of: directory.url("tracked1.txt"), isDirectory: false) == .modified)
        #expect(try String(contentsOf: lock, encoding: .utf8) == "held by another git")
    }

    @Test(.enabled(if: GitStatusServiceTests.hasGit))
    func metadataChangesAreReportedThroughFSEvents() async throws {
        let (directory, repository) = try Self.makeRepository()
        let service = GitStatusService(watchesMetadata: true)
        let stream = await service.changes()
        _ = await service.status(of: repository)
        try Self.run(["commit", "-q", "--allow-empty", "-m", "Second"], in: directory.url)
        let received = try await IntegrationSupport.withTimeout(.seconds(10)) {
            var iterator = stream.makeAsyncIterator()
            return await iterator.next()
        }
        #expect(received.map(IntegrationSupport.canonicalPath) == IntegrationSupport.canonicalPath(directory.url))
        await service.stopWatching()
    }
}
