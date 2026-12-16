import AppKit
import ExplorerChromeUI
import ExplorerCore
import ExplorerModel
import ExplorerPreview
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import MacExplorer

/// A process runner that answers from a table (no tool and no shell of the user ever runs).
nonisolated final class FakeProcessRunner: ProcessRunning, Sendable {
    private let answers: [String: Result<ProcessResult, ExplorerError>]
    private let recorded = Mutex<[ProcessRequest]>([])

    /// Answers by executable path; other tools fail with status 1.
    init(_ answers: [String: Result<ProcessResult, ExplorerError>]) {
        self.answers = answers
    }

    var requests: [ProcessRequest] { recorded.withLock { $0 } }

    func run(_ request: ProcessRequest) async throws -> ProcessResult {
        recorded.withLock { $0.append(request) }
        switch answers[request.executable.path] {
        case .success(let result)?: return result
        case .failure(let error)?: throw error
        case nil: return ProcessResult(exitStatus: 1)
        }
    }

    func stream(_ request: ProcessRequest) -> AsyncThrowingStream<ProcessOutput, any Error> {
        AsyncThrowingStream { continuation in
            Task {
                do {
                    let result = try await self.run(request)
                    continuation.yield(.standardOutput(result.standardOutput))
                    continuation.yield(.exited(status: result.exitStatus, terminatedBySignal: result.wasTerminatedBySignal))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }
}

/// A Spotlight fake: file queries return the configured results, value-list queries the
/// configured tag counts. Records every request.
nonisolated final class FakeSpotlight: SpotlightQuerying, Sendable {
    private let state = Mutex<(results: [SpotlightResult], tagCounts: [SpotlightValueCount], requests: [SpotlightQueryRequest])>(([], [], []))

    init(results: [SpotlightResult] = [], tagCounts: [SpotlightValueCount] = []) {
        state.withLock { $0 = (results, tagCounts, []) }
    }

    var requests: [SpotlightQueryRequest] { state.withLock { $0.requests } }

    /// The results of file queries.
    var results: [SpotlightResult] {
        get { state.withLock { $0.results } }
        set { state.withLock { $0.results = newValue } }
    }

    func run(_ request: SpotlightQueryRequest, control: SpotlightQueryControl?) -> AsyncThrowingStream<SpotlightEvent, any Error> {
        let (results, counts) = state.withLock { state -> ([SpotlightResult], [SpotlightValueCount]) in
            state.requests.append(request)
            return (state.results, state.tagCounts)
        }
        return AsyncThrowingStream { continuation in
            if request.valueListAttributes.isEmpty {
                continuation.yield(.results(results))
                continuation.yield(.finishedGathering(valueLists: [:]))
            } else {
                continuation.yield(.finishedGathering(valueLists: [request.valueListAttributes[0]: counts]))
            }
            continuation.finish()
        }
    }
}

/// The login-shell environment reader (NAV-043).
@Suite(.timeLimit(.minutes(2))) struct LoginShellEnvironmentTests {
    static func output(_ text: String) -> Data { Data(text.utf8) }

    @Test func variablesAfterTheMarkerAreRead() {
        let marker = LoginShellEnvironment.marker
        let data = Self.output("Welcome!\n\(marker) is not a marker line\n\n\(marker)\nPATH=/opt/homebrew/bin:/usr/bin\u{0}PROJECT_ROOT=/Users/alex/Code\u{0}MULTI=one\ntwo\u{0}_=/usr/bin/env\u{0}SHLVL=2\u{0}")
        let variables = LoginShellEnvironment.parse(data)
        #expect(variables["PATH"] == "/opt/homebrew/bin:/usr/bin")
        #expect(variables["PROJECT_ROOT"] == "/Users/alex/Code")
        #expect(variables["MULTI"] == "one\ntwo", "values keep their newlines")
        #expect(variables["_"] == nil && variables["SHLVL"] == nil, "the helper shell's own variables are dropped")
        #expect(variables.count == 3)
    }

    @Test func outputWithoutTheMarkerYieldsNothing() {
        #expect(LoginShellEnvironment.parse(Self.output("PATH=/usr/bin\u{0}")).isEmpty)
        #expect(LoginShellEnvironment.parse(Data()).isEmpty)
    }

    @Test func invalidNamesAreSkipped() {
        let data = Self.output("\n\(LoginShellEnvironment.marker)\n1BAD=x\u{0}GOOD_1=y\u{0}with space=z\u{0}=empty\u{0}NOEQUALS\u{0}")
        #expect(LoginShellEnvironment.parse(data) == ["GOOD_1": "y"])
        #expect(LoginShellEnvironment.isValidName("_private"))
        #expect(!LoginShellEnvironment.isValidName("ÄPFEL"))
    }

    @Test func theShellRunsAsALoginShellWithAnEmptyInputAndATimeLimit() {
        let shell = URL(fileURLWithPath: "/bin/zsh")
        let request = LoginShellEnvironment.request(shell: shell, homeDirectory: URL(fileURLWithPath: "/Users/alex", isDirectory: true))
        #expect(request.executable == shell)
        #expect(request.arguments.prefix(3) == ["-l", "-i", "-c"])
        #expect(request.arguments.last?.contains("/usr/bin/env -0") == true)
        #expect(request.arguments.last?.contains(LoginShellEnvironment.marker) == true)
        #expect(request.standardInput == Data())
        #expect(request.timeout == LoginShellEnvironment.timeout)
        #expect(request.environment?["TERM"] == "dumb")
        #expect(request.environment?["HOME"] == "/Users/alex")
        #expect(request.currentDirectory?.path == "/Users/alex")
    }

    @Test func theUserShellIsAnAbsoluteExecutablePath() {
        #expect(LoginShellEnvironment.userShell(environment: ["SHELL": "/opt/fish"], isExecutable: { $0 == "/opt/fish" }).path == "/opt/fish")
        let fallback = LoginShellEnvironment.userShell(environment: ["SHELL": "fish"], isExecutable: { _ in false })
        #expect(fallback.path == "/bin/zsh", "relative or missing shells fall back to zsh")
    }

    @Test func aFailingShellYieldsAnEmptyEnvironment() async {
        let shell = URL(fileURLWithPath: "/bin/zsh")
        let failing = FakeProcessRunner([shell.path: .failure(ExplorerError(.timeout))])
        #expect(await LoginShellEnvironment.read(runner: failing, shell: shell).isEmpty)
        let working = FakeProcessRunner([shell.path: .success(ProcessResult(exitStatus: 0, standardOutput: Self.output("\n\(LoginShellEnvironment.marker)\nFOO=bar\u{0}")))])
        #expect(await LoginShellEnvironment.read(runner: working, shell: shell) == ["FOO": "bar"])
        #expect(working.requests.count == 1)
    }
}

extension AppE2E {
    /// The background work after the session restore and the services it feeds (NAV-043,
    /// MAC-G022, PANE-085, DEVICES-G2, SRCH-088, SEARCH-G017).
    @Suite(.timeLimit(.minutes(2))) struct LaunchMaintenanceE2ETests {
        @Test func theMaintenanceFeedsTheModelAndCleansUp() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let shell = URL(fileURLWithPath: "/bin/zsh")
            let output = Data("\n\(LoginShellEnvironment.marker)\nPROJECTS=/Users/alex/Projects\u{0}".utf8)
            let runner = FakeProcessRunner([
                shell.path: .success(ProcessResult(exitStatus: 0, standardOutput: output)),
                "/usr/bin/pluginkit": .success(ProcessResult(exitStatus: 0)),
            ])
            let caches = fixture.directory.url.appending(component: "Caches", directoryHint: .isDirectory)
            let rdp = RemoteAccessLauncher.defaultTemporaryDirectory(cachesDirectory: caches)
            try FileManager.default.createDirectory(at: rdp, withIntermediateDirectories: true)
            try Data("full address:s:office".utf8).write(to: rdp.appending(component: "office.rdp"))
            try Data("keep".utf8).write(to: rdp.appending(component: "notes.txt"))
            let maintenance = LaunchMaintenance(processRunner: runner, loginShell: shell, favoriteTagNames: { ["Work", " "] }, cachesDirectory: caches,
                                                refreshesQuickLookCatalog: true)
            let report = await maintenance.run(in: fixture.environment)
            #expect(fixture.app.loginShellEnvironment == ["PROJECTS": "/Users/alex/Projects"])
            #expect(report.loginShellVariables == 1)
            #expect(report.addedTags.contains("Work"))
            #expect(fixture.app.stores.tags.entry(named: "Work") != nil)
            #expect(report.refreshedQuickLookCatalog && fixture.environment.quickLookCatalog.isLoaded)
            #expect(runner.requests.contains { $0.executable.path == "/usr/bin/pluginkit" })
            #expect(report.removedRemoteDesktopFiles == 1)
            #expect(FileManager.default.fileExists(atPath: rdp.appending(component: "notes.txt").path), "only .rdp files are removed")
            #expect(!FileManager.default.fileExists(atPath: rdp.appending(component: "office.rdp").path))
        }

        @Test func stepsWithoutTheirInputsAreSkipped() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let runner = FakeProcessRunner([:])
            let maintenance = LaunchMaintenance(processRunner: runner, loginShell: nil, favoriteTagNames: { [] }, cachesDirectory: nil,
                                                refreshesQuickLookCatalog: false)
            let report = await maintenance.run(in: fixture.environment)
            #expect(report.loginShellVariables == nil && report.removedRemoteDesktopFiles == nil && !report.refreshedQuickLookCatalog)
            #expect(runner.requests.isEmpty, "no process runs")
            #expect(fixture.environment.configuration.launchMaintenance == nil, "hosted tests configure no launch maintenance")
        }

        @Test func thePreviewPaneServicesShareTheItemViewServices() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let dependencies = fixture.environment.previewDependencies
            #expect(dependencies.thumbnailService === fixture.environment.thumbnailService)
            #expect(dependencies.iconService === fixture.environment.iconService)
            #expect(dependencies.archiveListing != nil, "archives preview through ExplorerFileSystem's reader")
            #expect(dependencies.quickLookSupport.catalog === fixture.environment.quickLookCatalog)
        }

        @Test func fileSuggestionsComeFromTheTabsScope() async throws {
            let spotlight = FakeSpotlight()
            let fixture = try await AppTestFixture.make { $0.spotlight = spotlight }
            defer { fixture.tearDown() }
            #expect(fixture.environment.chromeDependencies.searchSuggestions === fixture.environment.searchSuggestions)
            let budget = try fixture.file("Documents/Budget 2026.csv")
            let notes = try fixture.file("Documents/Notes.txt")
            let budgets = try fixture.folder("Documents/Budgets")
            // Spotlight's answer for an indexed scope equals the listing of a crawled one.
            spotlight.results = [
                SpotlightResult(url: budget, attributes: ["kMDItemContentType": .string("public.comma-separated-values-text")]),
                SpotlightResult(url: budgets, attributes: ["kMDItemContentTypeTree": .strings(["public.folder", "public.directory"])]),
                SpotlightResult(url: notes, attributes: ["kMDItemContentType": .string("public.plain-text")]),
            ]
            let window = try await fixture.openWindow(at: fixture.home.appending(component: "Documents", directoryHint: .isDirectory))
            let tab = try #require(window.activeTab)
            let suggestions = await fixture.environment.searchSuggestions.fileSuggestions(for: "bud", in: tab)
            let names = suggestions.map(\.displayName)
            #expect(Set(names) == ["Budget 2026.csv", "Budgets"], "the loaded items of a crawled scope, or Spotlight's answer for an indexed one")
            let folder = try #require(suggestions.first { $0.displayName == "Budgets" })
            #expect(folder.isFolder)
            let range = try #require(folder.matchedRange)
            #expect(folder.displayName[range].lowercased() == "bud")
            #expect(await fixture.environment.searchSuggestions.fileSuggestions(for: "  ", in: tab).isEmpty)
        }

        @Test func tagSuggestionsMergeTheRegistryWithTheTagsInUse() async throws {
            let spotlight = FakeSpotlight(tagCounts: [SpotlightValueCount(value: "Project X", count: 4), SpotlightValueCount(value: "Private", count: 9)])
            let fixture = try await AppTestFixture.make { $0.spotlight = spotlight }
            defer { fixture.tearDown() }
            _ = await fixture.app.stores.tags.merge(TagRegistryStore.Seed(favoriteNames: ["Projects"]))
            let suggestions = await fixture.environment.searchSuggestions.tagSuggestions(for: "pro")
            #expect(suggestions.map(\.tag.name) == ["Project X", "Projects"], "most used first")
            #expect(suggestions.first?.count == 4)
            #expect(spotlight.requests.contains { $0.valueListAttributes == ["kMDItemUserTags"] })
        }
    }

    /// The lifecycle notifications reach the model and the stores (requests of waves 1–3).
    @Suite(.timeLimit(.minutes(2))) struct LifecycleObserverE2ETests {
        struct Centers {
            let center = NotificationCenter()
            let workspace = NotificationCenter()
            let distributed = NotificationCenter()
        }

        @Test func notificationsReachTheModel() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let centers = Centers()
            let observer = LifecycleObserver(environment: fixture.environment, center: centers.center, workspace: centers.workspace,
                                             distributed: centers.distributed)
            observer.start()
            defer { observer.stop() }
            centers.center.post(name: NSApplication.didHideNotification, object: nil)
            #expect(fixture.app.activity.isApplicationHidden)
            centers.center.post(name: NSApplication.didUnhideNotification, object: nil)
            #expect(!fixture.app.activity.isApplicationHidden)
            centers.workspace.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
            #expect(fixture.app.activity.areScreensAsleep)
            centers.workspace.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
            #expect(!fixture.app.activity.areScreensAsleep)
            centers.workspace.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
            #expect(fixture.app.activity.isSessionInactive)
            centers.workspace.post(name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
            #expect(!fixture.app.activity.isSessionInactive)
            centers.center.post(name: NSApplication.didResignActiveNotification, object: nil)
            #expect(!fixture.app.isApplicationActive)
        }

        @Test func powerOffWritesTheSessionSynchronously() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let centers = Centers()
            let observer = LifecycleObserver(environment: fixture.environment, center: centers.center, workspace: centers.workspace,
                                             distributed: centers.distributed)
            observer.start()
            defer { observer.stop() }
            let window = try await fixture.openWindow(at: fixture.home)
            let file = fixture.directory.url.appending(components: "Stores", StoreFileName.session)
            try? FileManager.default.removeItem(at: file)
            centers.workspace.post(name: NSWorkspace.willPowerOffNotification, object: nil)
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(text.contains(window.id.uuidString), "the session names the open window right after the notification")
        }

        @Test func defaultsChangesRefreshTheManagedValuesOncePerBurst() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let centers = Centers()
            let observer = LifecycleObserver(environment: fixture.environment, center: centers.center, workspace: centers.workspace,
                                             distributed: centers.distributed)
            observer.start()
            defer { observer.stop() }
            for _ in 0..<5 { centers.center.post(name: UserDefaults.didChangeNotification, object: nil) }
            try await eventuallyOnMain(timeout: .seconds(2), "the managed values are re-read") { observer.managedRefreshCount == 1 }
            await settle(50)
            #expect(observer.managedRefreshCount == 1, "a burst is handled once")
            centers.center.post(name: UserDefaults.didChangeNotification, object: nil)
            try await eventuallyOnMain(timeout: .seconds(2), "a later change is handled again") { observer.managedRefreshCount == 2 }
        }

        @Test func criticalMemoryPressureFlushesTheStores() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            _ = try await fixture.openWindow(at: fixture.home)
            let file = fixture.directory.url.appending(components: "Stores", StoreFileName.session)
            fixture.app.saveSessionSynchronously()
            try FileManager.default.removeItem(at: file)
            fixture.app.stores.session.update { $0.windows = [] }
            fixture.environment.memoryPressureChanged(.warning)
            #expect(!FileManager.default.fileExists(atPath: file.path), "warnings only shrink the caches")
            fixture.environment.memoryPressureChanged(.critical)
            #expect(FileManager.default.fileExists(atPath: file.path), "critical pressure writes the stores synchronously")
        }
    }
}
