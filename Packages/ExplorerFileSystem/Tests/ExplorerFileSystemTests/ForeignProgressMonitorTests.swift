import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerFileSystem

/// ForeignProgressMonitor: file progress that other apps publish for items in visible folders
/// (MAC-G050). Publishers run in this process (`Progress.publish()`) and, where `osascript` is
/// available, in a helper process (a JavaScript for Automation script, like a browser download).
@Suite(.timeLimit(.minutes(3)))
@MainActor
struct ForeignProgressMonitorTests {
    typealias Snapshot = ForeignProgressMonitor.Snapshot

    /// The bound for waits that do not assert a latency: `Progress.addSubscriber(forFileURL:)`
    /// deliveries take 0.2 s alone but several seconds while many test processes run (INSIGHTS).
    nonisolated static let deliveryBound: Duration = .seconds(60)

    /// A monitor and the snapshots it delivered.
    @MainActor
    final class Harness {
        let monitor: ForeignProgressMonitor
        private(set) var snapshots: [Snapshot] = []
        private var task: Task<Void, Never>?

        init(isOwnPublication: @escaping @MainActor (URL) -> Bool = { _ in false }) {
            monitor = ForeignProgressMonitor(isOwnPublication: isOwnPublication)
            let updates = monitor.updates
            task = Task { @MainActor [weak self] in
                for await snapshot in updates { self?.snapshots.append(snapshot) }
            }
        }

        func latest(for file: URL) -> Snapshot? {
            let path = ForeignProgressMonitor.normalizedPath(file)
            return snapshots.last { $0.fileURL.path(percentEncoded: false) == path }
        }

        func stop() {
            monitor.removeAllSubscriptions()
            task?.cancel()
        }
    }

    static func publish(_ file: URL, completed: Int64 = 30, onCancel: (@Sendable () -> Void)? = nil) -> Progress {
        let progress = Progress(totalUnitCount: 100)
        progress.kind = .file
        progress.fileOperationKind = .downloading
        progress.fileURL = file
        progress.isCancellable = true
        progress.cancellationHandler = onCancel
        progress.completedUnitCount = completed
        progress.publish()
        return progress
    }

    @Test func progressInAVisibleFolderIsReportedWithinOneSecond() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("download.bin")
        let harness = Harness()
        defer { harness.stop() }
        harness.monitor.setVisibleFolders([directory.url])
        let start = ContinuousClock.now
        let progress = Self.publish(file)
        try await eventuallyOnMain(timeout: Self.deliveryBound) { harness.latest(for: file) != nil }
        // The system's own delivery takes several seconds while many test processes run: a busy
        // machine turns an overrun into a known issue (TimeBudget).
        expectWithinBudget(ContinuousClock.now - start, budget: .seconds(1) * TestFiles.timeFactor, hardLimit: Self.deliveryBound,
                           "Reporting a progress in a visible folder")
        let snapshot = try #require(harness.latest(for: file))
        #expect(abs(snapshot.fraction - 0.3) < 0.001)
        #expect(!snapshot.isOld)
        #expect(snapshot.isCancellable)
        #expect(!snapshot.isIndeterminate)
        #expect(snapshot.kind == ProgressKind.file.rawValue)
        #expect(snapshot.fileOperationKind == Progress.FileOperationKind.downloading.rawValue)
        #expect(harness.monitor.activeSnapshots.count == 1)
        // Changes arrive as new snapshots of the same progress.
        progress.completedUnitCount = 60
        try await eventuallyOnMain(timeout: Self.deliveryBound) { (harness.latest(for: file)?.fraction ?? 0) > 0.59 }
        #expect(harness.latest(for: file)?.id == snapshot.id)
        progress.unpublish()
        try await eventuallyOnMain(timeout: Self.deliveryBound) { harness.latest(for: file)?.isFinished == true }
        #expect(harness.monitor.activeSnapshots.isEmpty)
    }

    @Test func progressPublishedBeforeTheFolderWasShownIsOld() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("early.bin")
        let progress = Self.publish(file, completed: 10)
        defer { progress.unpublish() }
        let harness = Harness()
        defer { harness.stop() }
        harness.monitor.setVisibleFolders([directory.url])
        try await eventuallyOnMain(timeout: Self.deliveryBound) { harness.latest(for: file) != nil }
        #expect(harness.latest(for: file)?.isOld == true)
    }

    @Test func ownPublicationsAreIgnored() async throws {
        let directory = try TemporaryDirectory()
        let own = try directory.createFile("own-copy.bin")
        let registered = try directory.createFile("registered.bin")
        let foreign = try directory.createFile("foreign.bin")
        let harness = Harness(isOwnPublication: { $0.lastPathComponent == "own-copy.bin" })
        defer { harness.stop() }
        harness.monitor.registerOwnPublication(registered)
        harness.monitor.setVisibleFolders([directory.url])
        let progresses = [Self.publish(own), Self.publish(registered), Self.publish(foreign)]
        defer { progresses.forEach { $0.unpublish() } }
        try await eventuallyOnMain(timeout: Self.deliveryBound) { harness.latest(for: foreign) != nil }
        try await Task.sleep(for: .milliseconds(200))
        #expect(harness.latest(for: own) == nil)
        #expect(harness.latest(for: registered) == nil)
        harness.monitor.unregisterOwnPublication(registered)
        #expect(!harness.monitor.isOwnPublication(registered))
        #expect(harness.monitor.isOwnPublication(own))
    }

    @Test func atMost64FoldersAreSubscribedAndHiddenFoldersAreDropped() async throws {
        let directory = try TemporaryDirectory()
        var folders: [URL] = []
        for index in 0..<70 { folders.append(try directory.createFolder("F\(index)")) }
        let harness = Harness()
        defer { harness.stop() }
        harness.monitor.setVisibleFolders(folders + [folders[0]])
        #expect(harness.monitor.subscribedFolders.count == ForeignProgressMonitor.maximumSubscriptions)
        #expect(harness.monitor.subscribedFolders.map(\.lastPathComponent) == (0..<64).map { "F\($0)" })
        // Navigating away unsubscribes the old folder: its progress is not reported.
        let other = try directory.createFolder("Other")
        harness.monitor.setVisibleFolders([other])
        #expect(harness.monitor.subscribedFolders.map(\.lastPathComponent) == ["Other"])
        let hiddenFile = try directory.createFile("F1/late.bin")
        let visibleFile = try directory.createFile("Other/shown.bin")
        let progresses = [Self.publish(hiddenFile), Self.publish(visibleFile)]
        defer { progresses.forEach { $0.unpublish() } }
        try await eventuallyOnMain(timeout: Self.deliveryBound) { harness.latest(for: visibleFile) != nil }
        try await Task.sleep(for: .milliseconds(200))
        #expect(harness.latest(for: hiddenFile) == nil)
    }

    @Test func cancellingReachesThePublisher() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("cancel.bin")
        let cancelled = Collector<Bool>()
        let progress = Self.publish(file) { cancelled.append(true) }
        defer { progress.unpublish() }
        let harness = Harness()
        defer { harness.stop() }
        harness.monitor.setVisibleFolders([directory.url])
        try await eventuallyOnMain(timeout: Self.deliveryBound) { harness.latest(for: file) != nil }
        let id = try #require(harness.latest(for: file)?.id)
        harness.monitor.cancel(id)
        try await eventuallyOnMain(timeout: Self.deliveryBound) { cancelled.count == 1 }
    }

    @Test func pausingAndResumingReachThePublisherAndTheSnapshot() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("pause.bin")
        let paused = Collector<Bool>()
        let progress = Self.publish(file)
        progress.isPausable = true
        progress.pausingHandler = { paused.append(true) }
        progress.resumingHandler = { paused.append(false) }
        defer { progress.unpublish() }
        let harness = Harness()
        defer { harness.stop() }
        harness.monitor.setVisibleFolders([directory.url])
        try await eventuallyOnMain(timeout: Self.deliveryBound, "the pausable progress is reported") { harness.latest(for: file)?.isPausable == true }
        let snapshot = try #require(harness.latest(for: file))
        #expect(!snapshot.isPaused)
        #expect(snapshot.isDownloading)
        // One step at a time: the publisher hears of the pause before it is asked to resume.
        harness.monitor.pause(snapshot.id)
        try await eventuallyOnMain(timeout: Self.deliveryBound, "the snapshot shows the pause") { harness.latest(for: file)?.isPaused == true }
        try await eventuallyOnMain(timeout: Self.deliveryBound, "the publisher was asked to pause") { paused.values.contains(true) }
        harness.monitor.resume(snapshot.id)
        try await eventuallyOnMain(timeout: Self.deliveryBound, "the snapshot shows the resume") { harness.latest(for: file)?.isPaused == false }
        try await eventuallyOnMain(timeout: Self.deliveryBound, "the publisher was asked to resume") { paused.values.last == false }
        #expect(paused.values.first == true)
    }

    @Test func aResumeRightAfterAPauseLeavesTheProgressRunning() async throws {
        // Foundation's proxy loses the resume when it follows the pause within milliseconds and
        // stays paused while the publisher runs; the monitor shows the requested state instead.
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("quick.bin")
        let handled = Collector<Bool>()
        let progress = Self.publish(file)
        progress.isPausable = true
        progress.pausingHandler = { handled.append(true) }
        progress.resumingHandler = { handled.append(false) }
        defer { progress.unpublish() }
        let harness = Harness()
        defer { harness.stop() }
        harness.monitor.setVisibleFolders([directory.url])
        try await eventuallyOnMain(timeout: Self.deliveryBound, "the pausable progress is reported") { harness.latest(for: file)?.isPausable == true }
        let id = try #require(harness.latest(for: file)?.id)
        func shown() -> Snapshot? { harness.monitor.activeSnapshots.first { $0.id == id } }
        harness.monitor.pause(id)
        #expect(shown()?.isPaused == true, "the pause shows at once")
        harness.monitor.resume(id)
        #expect(shown()?.isPaused == false, "the resume shows at once")
        try await eventuallyOnMain(timeout: Self.deliveryBound, "the publisher heard the pause and the resume") {
            handled.values.contains(true) && handled.values.last == false
        }
        #expect(!progress.isPaused)
        // The publisher reports this change after its reports of the pause and the resume.
        progress.completedUnitCount = 60
        try await eventuallyOnMain(timeout: Self.deliveryBound, "the later change is reported") { (harness.latest(for: file)?.fraction ?? 0) > 0.55 }
        #expect(harness.latest(for: file)?.isPaused == false, "the publisher runs, so the progress does not show as paused")
        #expect(shown()?.isPaused == false)
    }

    @Test func afterAConfirmedPauseThePublishersOwnResumeShows() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("own.bin")
        let handled = Collector<Bool>()
        let progress = Self.publish(file)
        progress.isPausable = true
        progress.pausingHandler = { handled.append(true) }
        progress.resumingHandler = { handled.append(false) }
        defer { progress.unpublish() }
        let harness = Harness()
        defer { harness.stop() }
        harness.monitor.setVisibleFolders([directory.url])
        try await eventuallyOnMain(timeout: Self.deliveryBound, "the pausable progress is reported") { harness.latest(for: file)?.isPausable == true }
        let id = try #require(harness.latest(for: file)?.id)
        harness.monitor.pause(id)
        try await eventuallyOnMain(timeout: Self.deliveryBound, "the publisher heard the pause") { handled.values == [true] }
        // The proxy reports the pause, which confirms the request, before this later change.
        progress.completedUnitCount = 50
        try await eventuallyOnMain(timeout: Self.deliveryBound, "the later change is reported") { (harness.latest(for: file)?.fraction ?? 0) > 0.45 }
        #expect(harness.latest(for: file)?.isPaused == true)
        // A second pause change within milliseconds of another change can be lost (see above).
        try await Task.sleep(for: .milliseconds(500))
        progress.resume() // the other app resumes in its own UI
        try await eventuallyOnMain(timeout: Self.deliveryBound, "the publisher's own resume shows") { harness.latest(for: file)?.isPaused == false }
    }

    @Test func aRequestedPauseStateHoldsUntilTheProxyReportsIt() {
        // Pause and resume before the proxy reports anything; Foundation then reports only the pause.
        var quick = PauseState()
        quick.request(true, proxyIsPaused: false)
        #expect(quick.shown(proxyIsPaused: false))
        quick.request(false, proxyIsPaused: false)
        #expect(!quick.shown(proxyIsPaused: false))
        quick.proxyChanged(to: true)
        #expect(!quick.shown(proxyIsPaused: true), "a stale report of the pause does not override the resume")
        // The pause is reported, the resume's report is lost.
        var lost = PauseState()
        lost.request(true, proxyIsPaused: false)
        lost.proxyChanged(to: true)
        #expect(lost.requested == nil, "the report of the requested state confirms it")
        #expect(lost.shown(proxyIsPaused: true))
        lost.request(false, proxyIsPaused: true)
        #expect(!lost.shown(proxyIsPaused: true))
        // After a confirmed request the publisher's own changes show.
        var own = PauseState()
        own.request(true, proxyIsPaused: false)
        own.proxyChanged(to: true)
        own.proxyChanged(to: false)
        #expect(!own.shown(proxyIsPaused: false))
        own.proxyChanged(to: true)
        #expect(own.shown(proxyIsPaused: true))
        // Nothing to wait for when the proxy already shows the requested state.
        var idle = PauseState()
        idle.request(false, proxyIsPaused: false)
        #expect(idle.requested == nil)
        #expect(idle.shown(proxyIsPaused: true), "the publisher's own pause shows")
        // A newer request replaces a pending one.
        var newer = PauseState()
        newer.request(false, proxyIsPaused: true)
        newer.request(true, proxyIsPaused: true)
        #expect(newer.requested == true)
        newer.proxyChanged(to: false)
        #expect(newer.shown(proxyIsPaused: false), "a stale report of the earlier resume does not override the pause")
        newer.proxyChanged(to: true)
        #expect(newer.requested == nil)
    }

    @Test func snapshotsCanBeBuiltOutsideTheMonitor() {
        // The Model's fakes build snapshots with the public initializer (MAC-G051).
        let url = URL(filePath: "/Users/alex/Downloads/movie.mov")
        let downloading = Snapshot(fileURL: url, fraction: 1.5, additionalDescription: "12 MB of 80 MB", isPausable: true,
                                   fileOperationKind: Progress.FileOperationKind.downloading.rawValue, isPaused: true)
        #expect(downloading.fraction == 1, "the fraction is clamped to 0…1")
        #expect(downloading.isDownloading)
        #expect(downloading.isPaused)
        #expect(!downloading.isFinished)
        let writing = Snapshot(fileURL: url, fraction: 0.45, fileOperationKind: Progress.FileOperationKind.copying.rawValue)
        #expect(!writing.isDownloading)
        #expect(writing.id != downloading.id)
    }

    @Test func pathsAreNormalizedForMatching() {
        #expect(ForeignProgressMonitor.normalizedPath(URL(filePath: "/private/tmp/x/../y.bin")) == "/tmp/y.bin")
        #expect(ForeignProgressMonitor.normalizedPath(URL(filePath: "/private/var/folders/a/")) == "/var/folders/a")
        #expect(ForeignProgressMonitor.normalizedPath(URL(filePath: "/Users/alex/Downloads/f.zip")) == "/Users/alex/Downloads/f.zip")
    }

    nonisolated static let scriptRunnerExists = TestFiles.toolExists("/usr/bin/osascript")

    /// A browser-like helper process: publishes a download progress for `file` and writes
    /// `marker` when it is cancelled.
    nonisolated static let publisherScript = """
    ObjC.import('Foundation');
    function run(argv) {
      var url = $.NSURL.fileURLWithPath(argv[0]);
      var p = $.NSProgress.progressWithTotalUnitCount(100);
      p.kind = $.NSProgressKindFile;
      p.setUserInfoObjectForKey($.NSProgressFileOperationKindDownloading, $.NSProgressFileOperationKindKey);
      p.setUserInfoObjectForKey(url, $.NSProgressFileURLKey);
      p.cancellable = true;
      p.completedUnitCount = 40;
      p.publish;
      var until = $.NSDate.dateWithTimeIntervalSinceNow(parseFloat(argv[2]));
      while ($.NSDate.date.compare(until) < 0) {
        $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(0.05));
        if (p.cancelled) { $.NSFileManager.defaultManager.createFileAtPathContentsAttributes(argv[1], $(), $()); break; }
      }
      p.unpublish;
    }
    """

    @Test(.enabled(if: ForeignProgressMonitorTests.scriptRunnerExists))
    func aHelperProcessDownloadIsReportedAndCanBeCancelled() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("Downloads/setup.dmg")
        let script = try directory.createFile("publisher.js", contents: Self.publisherScript)
        let marker = directory.url("cancelled")
        let harness = Harness()
        defer { harness.stop() }
        harness.monitor.setVisibleFolders([file.deletingLastPathComponent()])
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", script.path, file.path, marker.path, "20"]
        try process.run()
        defer { if process.isRunning { process.terminate() } }
        try await eventuallyOnMain(timeout: Self.deliveryBound) { harness.latest(for: file) != nil }
        let snapshot = try #require(harness.latest(for: file))
        #expect(abs(snapshot.fraction - 0.4) < 0.001)
        #expect(snapshot.fileOperationKind == Progress.FileOperationKind.downloading.rawValue)
        harness.monitor.cancel(snapshot.id)
        try await eventuallyOnMain(timeout: Self.deliveryBound) { FileManager.default.fileExists(atPath: marker.path) }
        try await eventuallyOnMain(timeout: Self.deliveryBound) { harness.latest(for: file)?.isFinished == true }
    }
}
