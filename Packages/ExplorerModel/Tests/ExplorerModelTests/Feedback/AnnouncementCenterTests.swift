import AppKit
import ExplorerCore
import ExplorerModelTestSupport
import Foundation
import OSLog
import Testing
@testable import ExplorerModel

@MainActor
@Suite struct AnnouncementCenterTests {
    private struct Harness {
        let scheduler = ManualScheduler()
        let sink = RecordingAnnouncementSink()
        let screenReader: FakeScreenReader
        let center: AnnouncementCenter

        init(voiceOver: Bool = true, settings: AppSettings = AppSettings()) {
            screenReader = FakeScreenReader(isVoiceOverRunning: voiceOver)
            center = AnnouncementCenter(scheduler: scheduler, sink: sink, screenReader: screenReader, settings: settings)
        }
    }

    // MARK: A11Y-G020 rule 5 (gate)

    @Test func postsOnlyWhileVoiceOverRunsOrTheOtherReadersSettingIsOn() {
        let off = Harness(voiceOver: false)
        off.center.announce("Copied 3 items", category: .operation)
        #expect(off.sink.posts.isEmpty)
        #expect(!off.center.isPostingEnabled)

        var settings = AppSettings()
        settings[AppSettings.Keys.accessibilityAnnounceForOtherScreenReaders] = true
        let other = Harness(voiceOver: false, settings: settings)
        other.center.announce("Copied 3 items", category: .operation)
        #expect(other.sink.texts == ["Copied 3 items"])

        let on = Harness()
        on.center.announce("", category: .operation)
        #expect(on.sink.posts.isEmpty)
    }

    @Test func categorySwitchesApplyBeforeQueueing() {
        var settings = AppSettings()
        settings[AppSettings.Keys.accessibilityAnnounceOperations] = false
        let harness = Harness(settings: settings)
        #expect(!harness.center.isEnabled(.operation))
        #expect(harness.center.isEnabled(.navigation))
        #expect(!harness.center.isEnabled(.progress), "progress milestones are off by default")
        harness.center.announce("Copied", category: .operation)
        harness.center.announce("Nothing to paste", category: .feedback)
        #expect(harness.sink.texts == ["Nothing to paste"])
        #expect(harness.center.pendingCount == 0)
        for category in AnnouncementCategory.allCases where category.settingKey == nil {
            #expect([.clipboard, .navigation, .feedback].contains(category))
        }
    }

    // MARK: A11Y-G020 rule 1 (scope)

    @Test func tabEventsAreAnnouncedOnlyForTheActiveTabOfTheKeyWindow() {
        let harness = Harness()
        let window = UUID()
        let tab = UUID()
        let other = UUID()
        harness.center.keyWindowID = window
        harness.center.activeTabs[window] = tab
        harness.center.announce("Background tab", category: .navigation, scope: .tab(windowID: window, tabID: other))
        harness.center.announce("Other window", category: .navigation, scope: .window(UUID()))
        #expect(harness.sink.posts.isEmpty)
        harness.center.announce("Active tab", category: .navigation, scope: .tab(windowID: window, tabID: tab))
        #expect(harness.sink.texts == ["Active tab"])
        harness.center.keyWindowID = nil
        #expect(!harness.center.isInScope(.window(window)))
        #expect(harness.center.isInScope(.global))
    }

    // MARK: A11Y-G020 rules 3 and 4 (coalescing, throttling)

    @Test func postsAreAtLeastHalfASecondApartAndTheLatestPendingWins() {
        let harness = Harness()
        harness.center.announce("First", category: .search, key: "tab")
        harness.center.announce("12 results", category: .search, key: "tab")
        harness.center.announce("40 results", category: .search, key: "tab")
        #expect(harness.sink.texts == ["First"])
        #expect(harness.center.pendingCount == 1)
        harness.scheduler.advance(by: 0.3)
        #expect(harness.sink.texts == ["First"])
        harness.scheduler.advance(by: 0.3)
        #expect(harness.sink.texts == ["First", "40 results"])
        let times = harness.center.log.map(\.time)
        #expect(times[1] - times[0] >= AnnouncementCenter.minimumInterval)
    }

    @Test func differentKeysQueueInOrder() {
        let harness = Harness()
        harness.center.announce("A", category: .operation, key: "1")
        harness.center.announce("B", category: .operation, key: "2")
        harness.center.announce("C", category: .clipboard, key: "1")
        harness.scheduler.advance(by: 0.5)
        harness.scheduler.advance(by: 0.5)
        #expect(harness.sink.texts == ["A", "B", "C"])
    }

    @Test func staleLowPriorityItemsAreDropped() {
        let harness = Harness()
        harness.center.announce("Now", category: .navigation, priority: .medium)
        harness.center.announce("Loading…", category: .navigation, key: "low", priority: .low)
        #expect(harness.center.pendingCount == 1)
        harness.center.cancelPending(category: .navigation, key: "low")
        #expect(harness.center.pendingCount == 0)

        // Seven items ahead of it take 3.5 s at one post per 0.5 s: the low item is dropped.
        for index in 1...7 { harness.center.announce("\(index)", category: .operation, key: "\(index)") }
        harness.center.announce("Stale", category: .folderChanges, key: "x", priority: .low)
        for _ in 0..<10 { harness.scheduler.advance(by: 0.5) }
        #expect(harness.sink.texts == ["Now", "1", "2", "3", "4", "5", "6", "7"])
        #expect(harness.center.pendingCount == 0)
    }

    @Test func highPriorityBypassesTheGapAndCancelsPendingLowItems() {
        let harness = Harness()
        harness.center.announce("Copying", category: .operation, key: "job", priority: .low)
        harness.center.announce("Folder has 3 new items", category: .folderChanges, key: "other", priority: .low)
        harness.center.announce("Folder changed", category: .folderChanges, key: "tab", priority: .low)
        #expect(harness.sink.texts == ["Copying"])
        harness.center.announce("Couldn't copy", category: .operation, key: "job", priority: .high)
        #expect(harness.sink.texts == ["Copying", "Couldn't copy"])
        #expect(harness.center.pendingCount == 0)
        #expect(harness.sink.posts.last?.priority == .high)
        #expect(AnnouncementPriority.high > .medium)
        #expect(AnnouncementPriority.low.rawValue == 10)
    }

    @Test func theLogKeepsTheNewest200Posts() {
        let harness = Harness()
        for index in 0..<205 {
            harness.center.announce("\(index)", category: .navigation, key: "\(index)", priority: .high)
        }
        #expect(harness.center.log.count == 200)
        #expect(harness.center.log.first?.text == "5")
        #expect(harness.center.log.last?.category == .navigation)
    }
}

@MainActor
@Suite struct UserFeedbackTests {
    private func make() -> (UserFeedback, ManualScheduler, RecordingAnnouncementSink, FakeSounds) {
        let scheduler = ManualScheduler()
        let sink = RecordingAnnouncementSink()
        let sounds = FakeSounds()
        let center = AnnouncementCenter(scheduler: scheduler, sink: sink, screenReader: FakeScreenReader())
        return (UserFeedback(announcements: center, sounds: sounds, scheduler: scheduler), scheduler, sink, sounds)
    }

    // MARK: A11Y-G121

    @Test func aBeepAlwaysComesWithAMessageAndAnAnnouncement() {
        let (feedback, scheduler, sink, sounds) = make()
        let window = UUID()
        feedback.report("Nothing to paste", category: .feedback, kind: .error, windowID: window, beep: true)
        #expect(sounds.sounds == ["beep"])
        #expect(feedback.message(for: window)?.text == "Nothing to paste")
        #expect(feedback.message(for: window)?.kind == .error)
        #expect(sink.texts == ["Nothing to paste"])
        scheduler.advance(by: UserFeedback.displayDuration)
        #expect(feedback.message(for: window) == nil)

        feedback.report("", category: .feedback, windowID: window, beep: true)
        #expect(sounds.sounds == ["beep"], "an empty message never beeps")
    }

    // MARK: DEV-066

    /// "Downloading 3 items…" stays in the status bar until its owner ends it; transient
    /// messages come and go over it.
    @Test func activitiesLastUntilTheyEnd() {
        let (feedback, scheduler, sink, _) = make()
        let window = UUID()
        let other = UUID()
        feedback.beginActivity(id: "download", text: "Downloading 3 items…", windowID: nil)
        #expect(feedback.activity(for: window)?.text == "Downloading 3 items…")
        #expect(feedback.activity(for: other)?.text == "Downloading 3 items…", "app-wide")
        scheduler.advance(by: 60)
        #expect(feedback.activity(for: window) != nil, "no time limit")
        feedback.beginActivity(id: "download", text: "Downloading 2 items…", windowID: nil)
        #expect(feedback.activities.count == 1)
        #expect(feedback.activity(for: window)?.text == "Downloading 2 items…")
        feedback.beginActivity(id: "own", text: "Burning…", windowID: window)
        #expect(feedback.activity(for: window)?.text == "Burning…", "a window's own activity wins")
        #expect(feedback.activity(for: other)?.text == "Downloading 2 items…")
        feedback.report("Copied", category: .operation, windowID: window)
        #expect(feedback.message(for: window)?.text == "Copied")
        scheduler.advance(by: UserFeedback.displayDuration)
        #expect(feedback.message(for: window) == nil && feedback.activity(for: window)?.text == "Burning…")
        feedback.endActivity(id: "own")
        feedback.endActivity(id: "download")
        #expect(feedback.activity(for: window) == nil && feedback.activities.isEmpty)
        scheduler.advance(by: 1)
        #expect(sink.texts.contains("Downloading 3 items…"), "the start is announced")
        #expect(!sink.texts.contains("Downloading 2 items…"), "count updates are not announced")
        feedback.beginActivity(id: "own", text: "Burning…", windowID: window)
        feedback.clear(windowID: window)
        #expect(feedback.activities.isEmpty, "a closed window's activities go")
    }

    // MARK: A11Y-G027

    @Test func appWideMessagesShowInEveryWindowAndOwnMessagesWin() {
        let (feedback, scheduler, _, sounds) = make()
        let first = UUID()
        let second = UUID()
        feedback.report("3 items copied", category: .clipboard, windowID: nil)
        #expect(feedback.message(for: first)?.text == "3 items copied")
        #expect(feedback.message(for: second)?.text == "3 items copied")
        feedback.report("Renamed", category: .operation, windowID: first)
        #expect(feedback.message(for: first)?.text == "Renamed")
        #expect(feedback.message(for: second)?.text == "3 items copied")
        #expect(sounds.sounds.isEmpty)

        scheduler.advance(by: 1.5)
        feedback.report("Renamed again", category: .operation, windowID: first)
        scheduler.advance(by: 0.6)
        #expect(feedback.message(for: first)?.text == "Renamed again", "a newer message restarts the display time")
        feedback.clear(windowID: first)
        #expect(feedback.message(for: first)?.text == nil)
    }
}

/// A11Y-G020 criterion 5: the production sink posts `announcementRequested` on the application
/// element with the text and the priority (10/50/90), and every post is written to the
/// `accessibility` log category.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct AccessibilityAnnouncementSinkTests {
    /// One notification handed to the accessibility system.
    private struct Post {
        var element: AnyObject?
        var notification: NSAccessibility.Notification
        var text: String?
        var priority: Int?
    }

    /// A production sink whose poster records instead of posting.
    private final class Recorder {
        var posts: [Post] = []
        lazy var sink = AccessibilityAnnouncementSink { [unowned self] element, notification, userInfo in
            self.posts.append(Post(element: element as AnyObject, notification: notification,
                                   text: userInfo[.announcement] as? String, priority: userInfo[.priority] as? Int))
        }
    }

    @Test func thePayloadIsAnAnnouncementRequestOnTheApplicationWithItsPriority() throws {
        let application = NSApplication.shared
        let recorder = Recorder()
        recorder.sink.post("Copied 3 items", priority: .medium)
        recorder.sink.post("Couldn't copy “a.txt”", priority: .high)
        recorder.sink.post("Folder updated", priority: .low)
        #expect(recorder.posts.count == 3)
        let first = try #require(recorder.posts.first)
        #expect(first.element === application, "the element is NSApp")
        #expect(first.notification == .announcementRequested)
        #expect(first.text == "Copied 3 items")
        #expect(recorder.posts.map(\.priority) == [50, 90, 10])
        #expect(recorder.posts.allSatisfy { $0.element === application && $0.notification == .announcementRequested })
    }

    @Test func thePrioritiesAreTheSystemsPriorityLevels() {
        #expect(AnnouncementPriority.low.rawValue == NSAccessibilityPriorityLevel.low.rawValue)
        #expect(AnnouncementPriority.medium.rawValue == NSAccessibilityPriorityLevel.medium.rawValue)
        #expect(AnnouncementPriority.high.rawValue == NSAccessibilityPriorityLevel.high.rawValue)
        let info = AccessibilityAnnouncementSink.userInfo(text: "Renamed", priority: .high)
        #expect(info[.announcement] as? String == "Renamed")
        #expect(info[.priority] as? Int == 90)
    }

    @Test func theCenterPostsThroughTheProductionSinkAndLogsEveryPost() async throws {
        _ = NSApplication.shared
        let start = Date().addingTimeInterval(-1)
        let recorder = Recorder()
        let center = AnnouncementCenter(scheduler: ManualScheduler(), sink: recorder.sink, screenReader: FakeScreenReader(isVoiceOverRunning: true))
        center.announce("Moved 2 items to the Trash", category: .operation, priority: .high)
        #expect(recorder.posts.map(\.text) == ["Moved 2 items to the Trash"])
        #expect(recorder.posts.first?.priority == 90)
        let posted = try #require(center.log.last)
        #expect(posted.text == "Moved 2 items to the Trash" && posted.priority == .high)

        // The post is in the system log: subsystem de.macexplorer, category accessibility.
        let marker = posted.id.uuidString
        let deadline = ContinuousClock.now.advanced(by: .seconds(15))
        var lines: [String] = []
        while lines.isEmpty, ContinuousClock.now < deadline {
            lines = await Self.accessibilityLogLines(containing: marker, since: start)
            if lines.isEmpty { try await Task.sleep(for: .milliseconds(200)) }
        }
        let line = try #require(lines.first, "the post \(marker) is logged in the accessibility category")
        #expect(line.contains("[\(AnnouncementCategory.operation.rawValue), 90]"), "category and priority are public: \(line)")
    }

    /// The messages of this process in `de.macexplorer` ▸ `accessibility` that contain
    /// `marker` (read off the main actor; the store blocks).
    private nonisolated static func accessibilityLogLines(containing marker: String, since date: Date) async -> [String] {
        await Task.detached(priority: .utility) {
            guard let store = try? OSLogStore(scope: .currentProcessIdentifier) else { return [] }
            let predicate = NSPredicate(format: "subsystem == %@ AND category == %@ AND composedMessage CONTAINS %@",
                                        Log.subsystem, "accessibility", marker)
            guard let entries = try? store.getEntries(at: store.position(date: date), matching: predicate) else { return [] }
            return entries.compactMap { ($0 as? OSLogEntryLog)?.composedMessage }
        }.value
    }
}
