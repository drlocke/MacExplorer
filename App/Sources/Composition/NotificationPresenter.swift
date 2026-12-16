import AppKit
import ExplorerCore
import ExplorerModel
import Foundation
import UserNotifications

/// The part of `UNUserNotificationCenter` the presenter uses; tests inject a recording fake, so
/// no test ever asks for notification permission.
protocol UserNotificationCentering: AnyObject {
    /// The current authorization status.
    func authorizationStatus() async -> UNAuthorizationStatus
    /// Asks the user for permission (shows the system prompt once).
    func requestAuthorization() async throws -> Bool
    /// Registers the notification categories (the Show action).
    func setCategories(_ categories: Set<UNNotificationCategory>)
    /// The registered categories (the device notifications register their own, DEV-025).
    func categories() async -> Set<UNNotificationCategory>
    /// Schedules a notification for immediate delivery.
    func add(_ request: UNNotificationRequest) async throws
    /// The delegate that receives the user's responses.
    var delegate: (any UNUserNotificationCenterDelegate)? { get set }
}

/// `UNUserNotificationCenter.current()` (only usable inside the app bundle).
final class SystemUserNotificationCenter: UserNotificationCentering {
    private var center: UNUserNotificationCenter { UNUserNotificationCenter.current() }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    func requestAuthorization() async throws -> Bool {
        try await center.requestAuthorization(options: [.alert, .sound])
    }

    func setCategories(_ categories: Set<UNNotificationCategory>) {
        center.setNotificationCategories(categories)
    }

    func categories() async -> Set<UNNotificationCategory> {
        await center.notificationCategories()
    }

    func add(_ request: UNNotificationRequest) async throws {
        try await center.add(request)
    }

    var delegate: (any UNUserNotificationCenterDelegate)? {
        get { center.delegate }
        set { center.delegate = newValue }
    }
}

/// Posts the completion notifications of file operations (OPS-050) through
/// `UNUserNotificationCenter`: permission is requested only the first time a notification is
/// actually posted, never at launch. The notification's Show action (and a click on it) opens
/// the destination folder through the external-open routing or shows the File Operations window
/// with the job's summary (OPS-G034).
///
/// A request's further buttons become actions of its category: link buttons open their URL
/// ("Manage Storage…", OPS-G025), model buttons are reported to the model with
/// ``buttonChosen`` ("Delete Oldest Items" of the Trash size limit, DEV-101).
final class UserNotificationPresenter: NSObject, NotificationPresenting, UNUserNotificationCenterDelegate {
    /// The category of operation notifications.
    static let operationCategory = "de.macexplorer.operation"
    /// The identifier of the Show action.
    static let showAction = "de.macexplorer.show"
    /// The prefix of the categories of requests with further buttons.
    static let customCategoryPrefix = "de.macexplorer.notification."
    /// The prefix of a link button's action identifier.
    static let linkActionPrefix = "de.macexplorer.link."
    /// The prefix of a model button's action identifier.
    static let buttonActionPrefix = "de.macexplorer.button."

    private let center: any UserNotificationCentering
    private let perform: (UserNotificationRequest.Action) -> Void
    private var registeredCategories = false
    /// The categories of requests with further buttons registered so far, by identifier.
    private var customCategories: [String: UNNotificationCategory] = [:]
    /// Reports a model button the user clicked: button identifier and request identifier
    /// (`AppModel.notificationButtonChosen`).
    var buttonChosen: ((String, UUID) -> Void)?
    /// Opens the URL of a link button (tests record).
    var openURL: (URL) -> Void = { url in NSWorkspace.shared.open(url) }
    /// Handles the responses to notifications that are not operation notifications (AutoPlay,
    /// DEV-025): action identifier and user info.
    var otherResponse: ((String, [String: String]) -> Void)?

    /// Whether notifications are authorized (`nil` = never asked).
    private(set) var isAuthorized: Bool?

    /// - Parameters:
    ///   - center: the notification center (the system one in the app).
    ///   - perform: runs the Show action of a notification the user clicked.
    init(center: any UserNotificationCentering, perform: @escaping (UserNotificationRequest.Action) -> Void) {
        self.center = center
        self.perform = perform
        super.init()
        center.delegate = self
    }

    /// Reads the current authorization without asking (launch and activation).
    func refreshAuthorization() async {
        isAuthorized = Self.isAuthorized(await center.authorizationStatus())
    }

    func post(_ notification: UserNotificationRequest) async {
        var status = await center.authorizationStatus()
        if status == .notDetermined {
            do {
                status = try await center.requestAuthorization() ? .authorized : .denied
            } catch {
                Log.app.error("Notification authorization failed: \(String(describing: error), privacy: .public)")
                status = .denied
            }
        }
        isAuthorized = Self.isAuthorized(status)
        guard isAuthorized == true else { return }
        await registerCategoriesIfNeeded()
        let content = UNMutableNotificationContent()
        content.title = notification.title
        content.body = notification.body
        content.sound = .default
        content.userInfo = Self.userInfo(for: notification)
        if let category = Self.category(for: notification) {
            await register(category)
            content.categoryIdentifier = category.identifier
        } else if notification.action != .none {
            content.categoryIdentifier = Self.operationCategory
        }
        do {
            try await center.add(UNNotificationRequest(identifier: notification.id.uuidString, content: content, trigger: nil))
        } catch {
            Log.app.error("Posting a notification failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Adds the operation category to the registered ones (the device notifications keep theirs).
    private func registerCategoriesIfNeeded() async {
        guard !registeredCategories else { return }
        registeredCategories = true
        let show = UNNotificationAction(identifier: Self.showAction, title: loc("notification.action.show"), options: [.foreground])
        let operation = UNNotificationCategory(identifier: Self.operationCategory, actions: [show], intentIdentifiers: [])
        let existing = await center.categories()
        center.setCategories(existing.filter { $0.identifier != Self.operationCategory }.union([operation]))
    }

    /// Registers the category of a request with further buttons (kept with the other categories;
    /// a category whose titles changed, after a language change, is replaced).
    private func register(_ category: UNNotificationCategory) async {
        guard customCategories[category.identifier] != category else { return }
        customCategories[category.identifier] = category
        let existing = await center.categories()
        center.setCategories(existing.filter { $0.identifier != category.identifier }.union([category]))
    }

    /// The category of a request with link or model buttons: Show (when the request has an
    /// action), then the link buttons, then the model buttons; `nil` without further buttons.
    /// The identifier is built from the button identifiers, so requests with the same buttons
    /// share one category.
    static func category(for notification: UserNotificationRequest) -> UNNotificationCategory? {
        guard !notification.linkActions.isEmpty || !notification.buttons.isEmpty else { return nil }
        var actions: [UNNotificationAction] = []
        var parts: [String] = []
        if notification.action != .none {
            actions.append(UNNotificationAction(identifier: showAction, title: loc("notification.action.show"), options: [.foreground]))
            parts.append("show")
        }
        for link in notification.linkActions {
            actions.append(UNNotificationAction(identifier: linkActionPrefix + link.id, title: link.title, options: [.foreground]))
            parts.append("link-" + link.id)
        }
        for button in notification.buttons {
            actions.append(UNNotificationAction(identifier: buttonActionPrefix + button.id, title: button.title,
                                                options: button.isDestructive ? [.destructive] : []))
            parts.append("button-" + button.id)
        }
        return UNNotificationCategory(identifier: customCategoryPrefix + parts.joined(separator: "."), actions: actions, intentIdentifiers: [])
    }

    /// Handles a response (called by the delegate method and by tests).
    func handleResponse(actionIdentifier: String, userInfo: [String: String]) {
        if userInfo["action"] == nil, let otherResponse {
            otherResponse(actionIdentifier, userInfo)
            return
        }
        if actionIdentifier.hasPrefix(Self.linkActionPrefix) {
            let id = String(actionIdentifier.dropFirst(Self.linkActionPrefix.count))
            guard let url = userInfo[Self.linkKey(id)].flatMap(URL.init(string:)) else { return }
            openURL(url)
            return
        }
        if actionIdentifier.hasPrefix(Self.buttonActionPrefix) {
            let id = String(actionIdentifier.dropFirst(Self.buttonActionPrefix.count))
            guard let request = userInfo[Self.requestKey].flatMap(UUID.init(uuidString:)) else { return }
            buttonChosen?(id, request)
            return
        }
        guard actionIdentifier == Self.showAction || actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        let action = Self.action(from: userInfo)
        guard action != .none else { return }
        perform(action)
    }

    // MARK: UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let identifier = response.actionIdentifier
        var info: [String: String] = [:]
        for (key, value) in response.notification.request.content.userInfo {
            if let key = key as? String, let value = value as? String { info[key] = value }
        }
        await MainActor.run { self.handleResponse(actionIdentifier: identifier, userInfo: info) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    // MARK: Coding

    /// The `userInfo` key of the request identifier.
    static let requestKey = "request"

    /// The `userInfo` key of a link button's URL.
    static func linkKey(_ id: String) -> String { "link." + id }

    /// The `userInfo` of a request: its action, its identifier and the URLs of its link buttons.
    static func userInfo(for notification: UserNotificationRequest) -> [String: String] {
        var info = userInfo(for: notification.action)
        info[requestKey] = notification.id.uuidString
        for link in notification.linkActions { info[linkKey(link.id)] = link.url.absoluteString }
        return info
    }

    /// The `userInfo` of an action.
    static func userInfo(for action: UserNotificationRequest.Action) -> [String: String] {
        switch action {
        case .showFolder(let url): ["action": "showFolder", "path": url.path(percentEncoded: false)]
        case .showSummary(let jobID): ["action": "showSummary", "job": jobID.uuidString]
        case .none: ["action": "none"]
        }
    }

    /// The action of a `userInfo`.
    static func action(from userInfo: [String: String]) -> UserNotificationRequest.Action {
        switch userInfo["action"] {
        case "showFolder":
            guard let path = userInfo["path"], path.hasPrefix("/") else { return .none }
            return .showFolder(URL(fileURLWithPath: path, isDirectory: true))
        case "showSummary":
            guard let job = userInfo["job"].flatMap(UUID.init(uuidString:)) else { return .none }
            return .showSummary(jobID: job)
        default:
            return .none
        }
    }

    private static func isAuthorized(_ status: UNAuthorizationStatus) -> Bool? {
        switch status {
        case .authorized, .provisional, .ephemeral: true
        case .denied: false
        case .notDetermined: nil
        @unknown default: false
        }
    }
}
