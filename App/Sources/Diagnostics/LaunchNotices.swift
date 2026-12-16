import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerSystem
import Foundation

/// Shows banners in the first window's active tab one after another: a banner already there
/// (the session's "quit unexpectedly" offer, TAB-072) is answered first, because one tab shows
/// one banner.
final class LaunchBannerQueue {
    private var pending: [(banner: NavigationBanner, handler: (String) async -> Void)] = []
    private var tracker: ObservationTracker?
    private weak var tab: TabModel?

    /// The banners shown so far (tests).
    private(set) var shown: [NavigationBanner] = []

    /// The banners still waiting (tests).
    var waiting: [NavigationBanner] { pending.map(\.banner) }

    /// Queues a banner for the first window of `app`; returns whether a window exists.
    @discardableResult
    func enqueue(_ banner: NavigationBanner, in app: AppModel, handler: @escaping (String) async -> Void) -> Bool {
        guard let tab = tab ?? (app.keyWindow ?? app.windows.first)?.activeTab else { return false }
        self.tab = tab
        pending.append((banner, handler))
        showNextWhenFree()
        return true
    }

    private func showNextWhenFree() {
        tracker?.invalidate()
        tracker = ObservationTracker.track { [weak self] in
            guard let self, let tab = self.tab, tab.banner == nil, !self.pending.isEmpty else { return }
            let next = self.pending.removeFirst()
            self.shown.append(next.banner)
            tab.showBanner(next.banner, handler: next.handler)
            if self.pending.isEmpty {
                // Stop following the tab once everything is shown (a later banner of the tab is not ours).
                DispatchQueue.main.async { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self, self.pending.isEmpty else { return }
                        self.tracker?.invalidate()
                        self.tracker = nil
                    }
                }
            }
        }
    }

    /// Stops waiting (tests, teardown).
    func cancel() {
        tracker?.invalidate()
        tracker = nil
        pending.removeAll()
    }
}

// MARK: - Crash report notice (MAC-G071)

/// "MacExplorer quit unexpectedly last time." (MAC-G071): when the session marker says the
/// previous run did not end cleanly and a crash report of MacExplorer
/// (`~/Library/Logs/DiagnosticReports/MacExplorer*.ips`) or a MetricKit crash diagnostic is newer
/// than the previous launch, the first window shows a non-modal info bar with [Create Report…]
/// (Help ▸ Collect Diagnostics…) and [Don't Show Again] (`ui.dismissedTips`). Nothing is sent
/// anywhere.
nonisolated struct CrashReportNotice: Sendable {
    /// The identity in `ui.dismissedTips`.
    static let tipID = "crashReport"
    /// The banner action that opens Collect Diagnostics….
    static let createReportAction = "createReport"
    /// The banner action that never shows the notice again.
    static let dontShowAgainAction = "dontShowAgain"
    /// Without a recorded previous launch, reports of this age count.
    static let fallbackWindow: TimeInterval = 7 * 24 * 60 * 60

    /// `~/Library/Logs/DiagnosticReports`.
    let crashReportsDirectory: URL
    /// The MetricKit reports (``MetricKitRecorder``).
    let metricKitDirectory: URL
    /// The file that keeps the time of the previous launch.
    let launchRecord: URL

    /// A notice over the crash reports, the MetricKit folder and a launch record.
    init(crashReportsDirectory: URL, metricKitDirectory: URL, launchRecord: URL) {
        self.crashReportsDirectory = crashReportsDirectory
        self.metricKitDirectory = metricKitDirectory
        self.launchRecord = launchRecord
    }

    /// The notice of an environment's configuration.
    @MainActor
    init(configuration: AppConfiguration) {
        self.init(crashReportsDirectory: configuration.resolvedCrashReportsDirectory, metricKitDirectory: AppEnvironment.metricKitDirectory(in: configuration),
                  launchRecord: configuration.applicationSupportDirectory.appending(component: "launch-record.json"))
    }

    /// The banner.
    static func banner() -> NavigationBanner {
        NavigationBanner(text: loc("crash.banner.message"), actions: [
            NavigationBanner.Action(id: createReportAction, title: loc("crash.banner.createReport"), isDefault: true),
            NavigationBanner.Action(id: dontShowAgainAction, title: loc("crash.banner.dontShowAgain")),
        ])
    }

    private struct Record: Codable {
        var launchedAt: Date
    }

    /// Reads the previous launch time and records `now` as this launch.
    func recordLaunch(now: Date = Date()) -> Date? {
        let previous = (try? Data(contentsOf: launchRecord)).flatMap { try? JSONDecoder().decode(Record.self, from: $0) }?.launchedAt
        do {
            try FileManager.default.createDirectory(at: launchRecord.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(Record(launchedAt: now)).write(to: launchRecord, options: .atomic)
        } catch {
            Log.app.error("Recording the launch failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
        }
        return previous
    }

    /// Whether a crash of MacExplorer was reported after `date` (a `.ips` report or a MetricKit
    /// diagnostic with crash entries).
    func hasCrashEvidence(since date: Date?, now: Date = Date()) -> Bool {
        let threshold = date ?? now.addingTimeInterval(-Self.fallbackWindow)
        let manager = FileManager.default
        let keys: Set<URLResourceKey> = [.contentModificationDateKey]
        func newer(_ url: URL) -> Bool {
            ((try? url.resourceValues(forKeys: keys))?.contentModificationDate ?? .distantPast) > threshold
        }
        let reports = (try? manager.contentsOfDirectory(at: crashReportsDirectory, includingPropertiesForKeys: Array(keys))) ?? []
        if reports.contains(where: { $0.lastPathComponent.hasPrefix("MacExplorer") && $0.pathExtension == "ips" && newer($0) }) { return true }
        let diagnostics = (try? manager.contentsOfDirectory(at: metricKitDirectory, includingPropertiesForKeys: Array(keys))) ?? []
        return diagnostics.contains { url in
            url.lastPathComponent.hasPrefix(MetricKitRecorder.diagnosticsPrefix) && newer(url)
                && ((try? String(contentsOf: url, encoding: .utf8))?.contains("crashDiagnostics") ?? false)
        }
    }

    /// Records this launch and returns whether a crash was reported since the previous one
    /// (off the main thread: it reads the disk).
    func crashReportedSincePreviousLaunch(now: Date = Date()) async -> Bool {
        let notice = self
        return await Task.detached(priority: .utility) {
            let previous = notice.recordLaunch(now: now)
            return notice.hasCrashEvidence(since: previous, now: now)
        }.value
    }

    /// Whether the notice applies: an unclean previous exit with crash evidence, unless the user
    /// chose Don't Show Again.
    @MainActor
    static func applies(previousExitWasClean: Bool, crashReported: Bool, settings: AppSettings) -> Bool {
        !previousExitWasClean && crashReported && !settings[AppSettings.Keys.uiDismissedTips].contains(tipID)
    }

    /// The handler of the banner's buttons.
    @MainActor
    static func handle(_ action: String, app: AppModel, createReport: () -> Void) {
        switch action {
        case createReportAction:
            createReport()
        case dontShowAgainAction:
            var tips = app.settings[AppSettings.Keys.uiDismissedTips]
            if !tips.contains(tipID) { tips.append(tipID) }
            _ = app.stores.settings.set(tips, for: AppSettings.Keys.uiDismissedTips)
        default:
            break
        }
    }
}

// MARK: - Integration health notices (MAC-G077)

/// The info bars of the launch-time integration health check (MAC-G077; never a modal alert):
/// a copy running from a disk image or a translocated path offers "Move to Applications", and
/// another copy registered as the default file manager asks "… Use this copy?" with [Use This
/// Copy] / [Not Now]. Nothing changes without the click.
enum IntegrationHealthNotice {
    /// The banner action that copies the app to /Applications.
    static let moveAction = "moveToApplications"
    /// The banner action that makes this copy the default file manager.
    static let useThisCopyAction = "useThisCopy"
    /// The banner action that closes the bar.
    static let notNowAction = "notNow"

    /// The banners of a health check result, in the order shown.
    static func banners(for health: IntegrationHealth) -> [NavigationBanner] {
        var banners: [NavigationBanner] = []
        if let issue = health.launchLocationIssue {
            banners.append(NavigationBanner(text: issue.message, actions: [
                NavigationBanner.Action(id: moveAction, title: loc("launch.health.moveToApplications"), isDefault: true),
                NavigationBanner.Action(id: notNowAction, title: loc("launch.health.notNow")),
            ]))
        } else if let message = health.otherCopyMessage {
            // A copy from a disk image may not change defaults, so it never offers this.
            banners.append(NavigationBanner(text: message, actions: [
                NavigationBanner.Action(id: useThisCopyAction, title: loc("launch.health.useThisCopy"), isDefault: true),
                NavigationBanner.Action(id: notNowAction, title: loc("launch.health.notNow")),
            ]))
        }
        return banners
    }

    /// What the buttons do (injected by tests, which never change a system default).
    struct Actions {
        /// Copies the app to /Applications and launches the copy; the app quits afterwards.
        var moveToApplications: () async throws(ExplorerError) -> Void
        /// Makes this copy the default file manager.
        var useThisCopy: () async throws(ExplorerError) -> Void
        /// Quits the app (after the move).
        var quit: () -> Void

        /// The real system actions.
        static var live: Actions {
            let service = DefaultFileViewerService()
            return Actions(moveToApplications: { () async throws(ExplorerError) in _ = try await service.moveToApplications() },
                           useThisCopy: { () async throws(ExplorerError) in try await service.makeDefault() },
                           quit: { NSApp.terminate(nil) })
        }

        /// Actions that refuse to change anything (snapshots and tests that do not inject their
        /// own).
        static var inert: Actions {
            Actions(moveToApplications: { () async throws(ExplorerError) in throw ExplorerError(.unsupported) },
                    useThisCopy: { () async throws(ExplorerError) in throw ExplorerError(.unsupported) },
                    quit: {})
        }
    }

    /// Runs a banner action; failures are reported in the window.
    static func handle(_ action: String, app: AppModel, actions: Actions) async {
        do throws(ExplorerError) {
            switch action {
            case moveAction:
                try await actions.moveToApplications()
                actions.quit()
            case useThisCopyAction:
                try await actions.useThisCopy()
            default:
                break
            }
        } catch {
            app.feedback.report(error.message, category: .feedback, kind: .error, windowID: app.keyWindowID, beep: true)
        }
    }
}

// MARK: - Launch notices

/// The non-modal notices of a launch in the first window, after the session's own offer
/// (TAB-072): the crash notice (MAC-G071), then the integration health bars (MAC-G077).
enum LaunchNotices {
    /// What a launch found out before the windows were restored.
    struct Facts {
        /// The session marker of the previous run said "ended cleanly".
        var previousExitWasClean: Bool
        /// A crash report or MetricKit crash diagnostic is newer than the previous launch.
        var crashReported: Bool
        /// The integration health check (`nil` = not run).
        var health: IntegrationHealth?
    }

    /// Reads the facts before the session restore: the session marker of the previous run, the
    /// MetricKit diagnostics kept from earlier runs, and whether a crash was reported since the
    /// previous launch (this launch is recorded).
    static func gatherFacts(in environment: AppEnvironment, health: IntegrationHealth?, now: Date = Date()) async -> Facts {
        let previousExitWasClean = environment.stores.session.session.cleanExit
        await environment.metricKit?.storePastDiagnostics()
        let crashReported = await CrashReportNotice(configuration: environment.configuration).crashReportedSincePreviousLaunch(now: now)
        return Facts(previousExitWasClean: previousExitWasClean, crashReported: crashReported, health: health)
    }

    /// Queues the banners that apply; returns them in the order they are shown.
    @discardableResult
    static func show(_ facts: Facts, in environment: AppEnvironment) -> [NavigationBanner] {
        let app = environment.app
        let queue = environment.launchBanners
        var queued: [NavigationBanner] = []
        if CrashReportNotice.applies(previousExitWasClean: facts.previousExitWasClean, crashReported: facts.crashReported, settings: app.settings) {
            let banner = CrashReportNotice.banner()
            let queuedBanner = queue.enqueue(banner, in: app) { [weak app, weak panels = environment.panels] action in
                guard let app else { return }
                CrashReportNotice.handle(action, app: app) { panels?.showCollectDiagnostics() }
            }
            if queuedBanner { queued.append(banner) }
            Log.app.notice("The previous run crashed; the crash notice is shown: \(queuedBanner, privacy: .public)")
        }
        if let health = facts.health {
            let actions = environment.integrationHealthActions
            for banner in IntegrationHealthNotice.banners(for: health) {
                let queuedBanner = queue.enqueue(banner, in: app) { [weak app] action in
                    guard let app else { return }
                    await IntegrationHealthNotice.handle(action, app: app, actions: actions)
                }
                if queuedBanner { queued.append(banner) }
            }
        }
        return queued
    }
}
