import ExplorerCore
import Foundation
import Observation

/// A transient status-bar message ("3 items copied", "Nothing to paste"): shown for 2 s in the
/// window's status bar for everyone, announced for VoiceOver users (A11Y-G027, A11Y-G121).
public nonisolated struct TransientMessage: Hashable, Sendable, Identifiable {
    /// What the message reports.
    public enum Kind: String, Hashable, Sendable {
        /// Information ("3 items copied").
        case information
        /// A refused action that beeped ("Nothing to paste").
        case error
    }

    /// The identity (a new one for every report).
    public var id: UUID
    /// The text.
    public var text: String
    /// The kind.
    public var kind: Kind
    /// The window whose status bar shows it; `nil` = every window.
    public var windowID: UUID?

    /// A message.
    public init(id: UUID = UUID(), text: String, kind: Kind, windowID: UUID?) {
        self.id = id
        self.text = text
        self.kind = kind
        self.windowID = windowID
    }
}

/// A lasting status-bar activity ("Downloading 3 items…" / „3 Objekte werden geladen …",
/// DEV-066): shown until its owner ends it, unlike a ``TransientMessage``.
public nonisolated struct StatusActivity: Hashable, Sendable, Identifiable {
    /// The owner's identifier (begin again with the same one to change the text).
    public var id: String
    /// The text.
    public var text: String
    /// The window whose status bar shows it (`nil` = every window).
    public var windowID: UUID?

    /// An activity.
    public init(id: String, text: String, windowID: UUID?) {
        self.id = id
        self.text = text
        self.windowID = windowID
    }
}

/// The single path for user feedback (A11Y-G121): a beep is only ever played together with a
/// visible message and an announcement.
///
/// ``report(_:category:kind:windowID:beep:priority:)`` sets the window's transient status message
/// for ``displayDuration`` seconds, posts through ``AnnouncementCenter`` and plays the user's
/// alert sound when asked. The status bar observes ``message(for:)``.
@Observable
public final class UserFeedback {
    /// How long a transient message is shown.
    public static let displayDuration: TimeInterval = 2

    @ObservationIgnored private let announcements: AnnouncementCenter
    @ObservationIgnored private let sounds: any UISoundPlaying
    @ObservationIgnored private let scheduler: any ModelScheduling
    @ObservationIgnored private var expirations: [UUID: ScheduledWork] = [:]

    /// The current messages by window (`nil` key = every window).
    public private(set) var messages: [UUID?: TransientMessage] = [:]

    /// A feedback service.
    public init(announcements: AnnouncementCenter, sounds: any UISoundPlaying, scheduler: any ModelScheduling) {
        self.announcements = announcements
        self.sounds = sounds
        self.scheduler = scheduler
    }

    /// The message a window's status bar shows now (its own, else the app-wide one).
    public func message(for windowID: UUID?) -> TransientMessage? {
        if let windowID, let own = messages[windowID] { return own }
        return messages[nil]
    }

    /// Reports feedback.
    ///
    /// - Parameters:
    ///   - text: the message (also the announcement).
    ///   - category: the announcement category.
    ///   - kind: information or error.
    ///   - windowID: the window whose status bar shows it (`nil` = every window).
    ///   - beep: plays the user's alert sound (errors only; never without the message).
    ///   - priority: the announcement priority.
    public func report(_ text: String, category: AnnouncementCategory, kind: TransientMessage.Kind = .information, windowID: UUID?,
                       beep: Bool = false, priority: AnnouncementPriority = .medium) {
        guard !text.isEmpty else { return }
        let message = TransientMessage(text: text, kind: kind, windowID: windowID)
        expirations[message.id] = nil
        if let previous = messages[windowID] { expirations.removeValue(forKey: previous.id)?.cancel() }
        messages[windowID] = message
        expirations[message.id] = scheduler.schedule(after: Self.displayDuration) { [weak self] in
            guard let self else { return }
            self.expirations[message.id] = nil
            if self.messages[windowID]?.id == message.id { self.messages[windowID] = nil }
        }
        announcements.announce(Announcement(category: category, key: windowID?.uuidString ?? "app", text: text, priority: priority))
        if beep { sounds.beep() }
    }

    /// Removes a window's message and activities (the window closed).
    public func clear(windowID: UUID?) {
        if let message = messages.removeValue(forKey: windowID) { expirations.removeValue(forKey: message.id)?.cancel() }
        if windowID != nil { activities.removeAll { $0.windowID == windowID } }
    }

    // MARK: Activities (DEV-066)

    /// The running activities, oldest first.
    public private(set) var activities: [StatusActivity] = []

    /// Starts an activity, or changes the text of a running one with the same identifier (the
    /// count of a download changed). The start is announced at low priority; text updates are not.
    public func beginActivity(id: String, text: String, windowID: UUID?) {
        guard !text.isEmpty else { return }
        let activity = StatusActivity(id: id, text: text, windowID: windowID)
        if let index = activities.firstIndex(where: { $0.id == id }) {
            guard activities[index] != activity else { return }
            activities[index] = activity
            return
        }
        activities.append(activity)
        announcements.announce(Announcement(category: .feedback, key: "activity." + id, text: text, priority: .low))
    }

    /// Ends an activity (nothing happens for an unknown identifier).
    public func endActivity(id: String) {
        activities.removeAll { $0.id == id }
    }

    /// The activity a window's status bar shows now: the newest of the window's own, else the
    /// newest app-wide one.
    public func activity(for windowID: UUID?) -> StatusActivity? {
        if let windowID, let own = activities.last(where: { $0.windowID == windowID }) { return own }
        return activities.last { $0.windowID == nil }
    }
}
