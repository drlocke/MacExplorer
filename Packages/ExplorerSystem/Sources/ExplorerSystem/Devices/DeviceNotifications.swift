import ExplorerCore
import Foundation
import UserNotifications

/// A user notification posted by the device services: "“NAME” can now be safely removed."
/// (DEV-014), AutoPlay (DEV-025), "Couldn't reconnect all network drives." (DEV-045), upload
/// errors (OPS-G025).
public struct DeviceNotification: Sendable, Hashable, Identifiable {
    /// A button of the notification.
    public struct Action: Sendable, Hashable, Identifiable {
        /// The identifier reported back when the user clicks it.
        public var id: String
        /// The button title.
        public var title: String
        /// Brings the app to the front (opening a folder, starting an import).
        public var opensApp: Bool
        /// Shows the button as destructive.
        public var isDestructive: Bool

        public init(id: String, title: String, opensApp: Bool = true, isDestructive: Bool = false) {
            self.id = id
            self.title = title
            self.opensApp = opensApp
            self.isDestructive = isDestructive
        }
    }

    /// The request identifier (a new notification with the same identifier replaces the old one).
    public var id: String
    /// The notification title.
    public var title: String
    /// The notification text.
    public var body: String
    /// The category; notifications of one category share their action buttons.
    public var categoryIdentifier: String
    /// The buttons of the notification's category.
    public var actions: [Action]
    /// Values reported back with the response (mount point, volume UUID …).
    public var userInfo: [String: String]

    public init(id: String, title: String, body: String, categoryIdentifier: String, actions: [Action] = [], userInfo: [String: String] = [:]) {
        self.id = id
        self.title = title
        self.body = body
        self.categoryIdentifier = categoryIdentifier
        self.actions = actions
        self.userInfo = userInfo
    }
}

/// Whether the user allows notifications.
public enum DeviceNotificationAuthorization: String, Sendable, Hashable {
    case authorized
    case denied
    case notDetermined
}

/// Posts user notifications. Production: ``UserNotificationPoster`` (`UNUserNotificationCenter`,
/// which needs an app bundle); tests inject a recording fake.
public protocol DeviceNotificationPosting: Sendable {
    /// The current authorization; `notDetermined` asks the user on the first post.
    func authorization() async -> DeviceNotificationAuthorization
    /// Posts a notification; throws when notifications are not allowed.
    func post(_ notification: DeviceNotification) async throws
    /// Withdraws a posted notification (delivered or pending) by its identifier, for example the
    /// AutoPlay chooser of a drive that is gone.
    func remove(notificationID: String) async
}

extension DeviceNotificationPosting {
    /// Posters without a notification center have nothing to withdraw.
    public func remove(notificationID: String) async {}
}

/// Posts through `UNUserNotificationCenter`. Only usable from the app bundle (the center
/// raises an exception in processes without one), so tests never create it.
public final class UserNotificationPoster: DeviceNotificationPosting {
    public init() {}

    public func authorization() async -> DeviceNotificationAuthorization {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return .authorized
        case .denied: return .denied
        case .notDetermined: return .notDetermined
        @unknown default: return .denied
        }
    }

    public func post(_ notification: DeviceNotification) async throws {
        let center = UNUserNotificationCenter.current()
        if await authorization() == .notDetermined {
            let granted = try await center.requestAuthorization(options: [.alert, .sound])
            guard granted else { throw ExplorerError(.accessDenied, itemName: notification.title, domain: "UNErrorDomain") }
        }
        if !notification.actions.isEmpty {
            let actions = notification.actions.map { action -> UNNotificationAction in
                var options: UNNotificationActionOptions = []
                if action.opensApp { options.insert(.foreground) }
                if action.isDestructive { options.insert(.destructive) }
                return UNNotificationAction(identifier: action.id, title: action.title, options: options)
            }
            let category = UNNotificationCategory(identifier: notification.categoryIdentifier, actions: actions, intentIdentifiers: [])
            let existing = await center.notificationCategories()
            center.setNotificationCategories(existing.filter { $0.identifier != category.identifier }.union([category]))
        }
        let content = UNMutableNotificationContent()
        content.title = notification.title
        content.body = notification.body
        content.categoryIdentifier = notification.categoryIdentifier
        content.userInfo = notification.userInfo
        try await center.add(UNNotificationRequest(identifier: notification.id, content: content, trigger: nil))
    }

    public func remove(notificationID: String) async {
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: [notificationID])
        center.removePendingNotificationRequests(withIdentifiers: [notificationID])
    }
}
