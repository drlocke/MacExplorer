import AppKit
import ExplorerCore
import Foundation
import Observation

/// The priority of a VoiceOver announcement (A11Y-G020): the `NSAccessibilityPriorityLevel`
/// raw values.
public nonisolated enum AnnouncementPriority: Int, Hashable, Sendable, Comparable {
    /// Low (10): progress, folder changes, background state.
    case low = 10
    /// Medium (50): results the user waits for.
    case medium = 50
    /// High (90): failures; bypasses the throttle and cancels pending low items.
    case high = 90

    public static func < (lhs: AnnouncementPriority, rhs: AnnouncementPriority) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// The category of an announcement; each has its own setting switch (A11Y-G020 rule 5).
public nonisolated enum AnnouncementCategory: String, Hashable, Sendable, CaseIterable {
    /// File operations (`accessibility.announceOperations`, A11Y-G021).
    case operation
    /// Progress milestones (`accessibility.announceProgress`, default off).
    case progress
    /// External folder changes (`accessibility.announceFolderChanges`, A11Y-G022).
    case folderChanges
    /// Search progress and results (`accessibility.announceSearchResults`, A11Y-G023).
    case search
    /// Selection counts (`accessibility.announceSelection`, A11Y-G024).
    case selection
    /// Clipboard state (A11Y-G027, always on).
    case clipboard
    /// Navigation, tabs, views and panes (A11Y-G028, always on).
    case navigation
    /// Feedback messages that accompany a beep (A11Y-G121, always on).
    case feedback

    /// The setting that switches the category off, `nil` for categories without a switch.
    public var settingKey: SettingKey<Bool>? {
        switch self {
        case .operation: AppSettings.Keys.accessibilityAnnounceOperations
        case .progress: AppSettings.Keys.accessibilityAnnounceProgress
        case .folderChanges: AppSettings.Keys.accessibilityAnnounceFolderChanges
        case .search: AppSettings.Keys.accessibilityAnnounceSearchResults
        case .selection: AppSettings.Keys.accessibilityAnnounceSelection
        case .clipboard, .navigation, .feedback: nil
        }
    }
}

/// Which events an announcement belongs to (A11Y-G020 rule 1).
public nonisolated enum AnnouncementScope: Hashable, Sendable {
    /// App-wide events (file operations, clipboard): posted from any window.
    case global
    /// Events of one tab: posted only while it is the active tab of the key window.
    case tab(windowID: UUID, tabID: UUID)
    /// Events of one window: posted only while it is the key window.
    case window(UUID)
}

/// One announcement request.
public nonisolated struct Announcement: Hashable, Sendable {
    /// The category (setting switch and coalescing namespace).
    public var category: AnnouncementCategory
    /// The coalescing key inside the category (a tab ID, a job ID).
    public var key: String
    /// The text: short, starting with the verb or the result.
    public var text: String
    /// The priority.
    public var priority: AnnouncementPriority
    /// The scope.
    public var scope: AnnouncementScope

    /// An announcement.
    public init(category: AnnouncementCategory, key: String, text: String, priority: AnnouncementPriority, scope: AnnouncementScope = .global) {
        self.category = category
        self.key = key
        self.text = text
        self.priority = priority
        self.scope = scope
    }

    /// `category/key`: a pending announcement with the same value is replaced.
    public var coalescingKey: String { category.rawValue + "/" + key }
}

/// Where announcements go (production: `NSAccessibility.post` on `NSApp`).
public protocol AnnouncementSink: AnyObject {
    /// Posts a text with a priority.
    func post(_ text: String, priority: AnnouncementPriority)
}

/// Posts `NSAccessibility.Notification.announcementRequested` on `NSApp` with the required
/// priority key (A11Y-G020).
public final class AccessibilityAnnouncementSink: AnnouncementSink {
    /// Hands one notification to the accessibility system: the element, the notification and
    /// its user info.
    public typealias Poster = (_ element: Any, _ notification: NSAccessibility.Notification,
                               _ userInfo: [NSAccessibility.NotificationUserInfoKey: Any]) -> Void

    /// `NSAccessibility.post(element:notification:userInfo:)` (production).
    public static let systemPoster: Poster = { element, notification, userInfo in
        NSAccessibility.post(element: element, notification: notification, userInfo: userInfo)
    }

    private let poster: Poster

    /// A sink that posts on `NSApp`; tests pass a recording `poster` to check the payload.
    public init(poster: @escaping Poster = AccessibilityAnnouncementSink.systemPoster) {
        self.poster = poster
    }

    /// The user info of an announcement: the text and the priority as the
    /// `NSAccessibilityPriorityLevel` raw value (10 low, 50 medium, 90 high).
    public nonisolated static func userInfo(text: String, priority: AnnouncementPriority) -> [NSAccessibility.NotificationUserInfoKey: Any] {
        [.announcement: text, .priority: priority.rawValue]
    }

    public func post(_ text: String, priority: AnnouncementPriority) {
        guard let application = NSApp else { return }
        poster(application, .announcementRequested, Self.userInfo(text: text, priority: priority))
    }
}

/// The announcement service (A11Y-G020): status messages reach assistive technology without
/// moving focus.
///
/// Rules, in order: **scope** (only the key window's active tab plus global events),
/// **suppression** (callers do not announce changes VoiceOver speaks itself), **coalescing** (a
/// pending announcement with the same `category/key` is replaced; the latest wins),
/// **throttling** (at most one post per 0.5 s; low items older than 3 s are dropped; high
/// priority bypasses the gap and cancels pending low items) and the **gate** (posting while
/// VoiceOver runs or `accessibility.announceForOtherScreenReaders` is on, per-category switches
/// applied before queueing). Every post is logged in the `accessibility` category.
@Observable
public final class AnnouncementCenter {
    /// The minimum time between two posts.
    public static let minimumInterval: TimeInterval = 0.5
    /// Low-priority items older than this are dropped.
    public static let lowPriorityLifetime: TimeInterval = 3

    /// A posted announcement (the log hosted tests and diagnostics read).
    public struct Posted: Hashable, Sendable {
        /// The text.
        public var text: String
        /// The priority.
        public var priority: AnnouncementPriority
        /// The category.
        public var category: AnnouncementCategory
        /// When it was posted (scheduler time).
        public var time: TimeInterval
        /// The identity of the post, also written to the `accessibility` log category, so a
        /// post in this log can be found in the system log (diagnostics, A11Y-G020).
        public var id = UUID()
    }

    private struct Pending {
        var announcement: Announcement
        var enqueuedAt: TimeInterval
    }

    @ObservationIgnored private let scheduler: any ModelScheduling
    @ObservationIgnored private let sink: any AnnouncementSink
    @ObservationIgnored private let screenReader: any ScreenReaderStatusProviding
    @ObservationIgnored private var pending: [Pending] = []
    @ObservationIgnored private var drainWork: ScheduledWork?
    @ObservationIgnored private var lastPostTime: TimeInterval?

    /// The settings (category switches and `accessibility.announceForOtherScreenReaders`).
    public var settings: AppSettings
    /// The key browser window (`nil` while no browser window is key).
    public var keyWindowID: UUID?
    /// The active tab of each window.
    @ObservationIgnored public var activeTabs: [UUID: UUID] = [:]
    /// The posts of this session, newest last (at most 200).
    public private(set) var log: [Posted] = []

    /// - Parameters:
    ///   - scheduler: the clock of the throttle.
    ///   - sink: where posts go.
    ///   - screenReader: the VoiceOver state.
    ///   - settings: the initial settings.
    public init(scheduler: any ModelScheduling, sink: any AnnouncementSink, screenReader: any ScreenReaderStatusProviding, settings: AppSettings = AppSettings()) {
        self.scheduler = scheduler
        self.sink = sink
        self.screenReader = screenReader
        self.settings = settings
    }

    /// Whether posting is active (VoiceOver runs or the setting for other screen readers is on).
    public var isPostingEnabled: Bool {
        screenReader.isVoiceOverRunning || settings[AppSettings.Keys.accessibilityAnnounceForOtherScreenReaders]
    }

    /// Whether a category's switch is on.
    public func isEnabled(_ category: AnnouncementCategory) -> Bool {
        guard let key = category.settingKey else { return true }
        return settings[key]
    }

    /// Whether events of `scope` may be announced now (rule 1).
    public func isInScope(_ scope: AnnouncementScope) -> Bool {
        switch scope {
        case .global:
            return true
        case .window(let window):
            return window == keyWindowID
        case .tab(let window, let tab):
            return window == keyWindowID && activeTabs[window] == tab
        }
    }

    /// Queues an announcement under the rules of A11Y-G020.
    public func announce(_ announcement: Announcement) {
        guard !announcement.text.isEmpty, isPostingEnabled, isEnabled(announcement.category), isInScope(announcement.scope) else { return }
        let now = scheduler.now
        if announcement.priority == .high {
            pending.removeAll { $0.announcement.priority == .low || $0.announcement.coalescingKey == announcement.coalescingKey }
            post(announcement, at: now)
            scheduleDrain()
            return
        }
        if let index = pending.firstIndex(where: { $0.announcement.coalescingKey == announcement.coalescingKey }) {
            pending[index].announcement = announcement
            pending[index].enqueuedAt = now
        } else {
            pending.append(Pending(announcement: announcement, enqueuedAt: now))
        }
        drain()
    }

    /// Convenience: announces `text` in a category.
    public func announce(_ text: String, category: AnnouncementCategory, key: String = "", priority: AnnouncementPriority = .medium,
                         scope: AnnouncementScope = .global) {
        announce(Announcement(category: category, key: key, text: text, priority: priority, scope: scope))
    }

    /// Drops pending announcements of a coalescing key (a tab closed, a job forgotten).
    public func cancelPending(category: AnnouncementCategory, key: String) {
        pending.removeAll { $0.announcement.category == category && $0.announcement.key == key }
    }

    /// The number of queued announcements.
    public var pendingCount: Int { pending.count }

    private func drain() {
        let now = scheduler.now
        pending.removeAll { $0.announcement.priority == .low && now - $0.enqueuedAt > Self.lowPriorityLifetime }
        guard !pending.isEmpty else { return }
        if let last = lastPostTime, now - last < Self.minimumInterval {
            scheduleDrain()
            return
        }
        let next = pending.removeFirst()
        post(next.announcement, at: now)
        scheduleDrain()
    }

    private func scheduleDrain() {
        guard drainWork == nil, !pending.isEmpty else { return }
        let wait = max(0, (lastPostTime ?? scheduler.now) + Self.minimumInterval - scheduler.now)
        drainWork = scheduler.schedule(after: wait, tolerance: 0.05) { [weak self] in
            guard let self else { return }
            self.drainWork = nil
            self.drain()
        }
    }

    private func post(_ announcement: Announcement, at time: TimeInterval) {
        lastPostTime = time
        sink.post(announcement.text, priority: announcement.priority)
        let posted = Posted(text: announcement.text, priority: announcement.priority, category: announcement.category, time: time)
        ModelLog.accessibility.info("Announcement \(posted.id.uuidString, privacy: .public) [\(announcement.category.rawValue, privacy: .public), \(announcement.priority.rawValue, privacy: .public)]: \(announcement.text, privacy: .private)")
        log.append(posted)
        if log.count > 200 { log.removeFirst(log.count - 200) }
    }
}
