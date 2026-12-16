import ExplorerCore
import Foundation

/// The AutoPlay classes (DEV-025).
public enum AutoPlayClass: String, Sendable, Hashable, CaseIterable {
    case removableDrive
    case memoryCard
    /// Cameras and phones (ImageCaptureCore).
    case camera
}

/// The AutoPlay actions (DEV-025).
public enum AutoPlayAction: String, Sendable, Hashable, CaseIterable {
    /// "Open folder to view files": a new window at the volume.
    case openFolder
    /// "Import photos and videos" (DEV-031 or Photos).
    case importPhotos
    /// "Open Image Capture" (cameras and phones).
    case openImageCapture
    /// "Take no action".
    case takeNoAction

    /// The chooser and notification button title.
    public var localizedTitle: String {
        switch self {
        case .openFolder: loc("autoplay.action.openFolder")
        case .importPhotos: loc("autoplay.action.importPhotos")
        case .openImageCapture: loc("autoplay.action.openImageCapture")
        case .takeNoAction: loc("autoplay.action.takeNoAction")
        }
    }

    /// The notification action identifier.
    public var notificationActionID: String { "autoplay.\(rawValue)" }

    /// The action of a notification response.
    public init?(notificationActionID: String) {
        guard notificationActionID.hasPrefix("autoplay."),
              let action = AutoPlayAction(rawValue: String(notificationActionID.dropFirst("autoplay.".count))) else { return nil }
        self = action
    }
}

/// What AutoPlay acts on.
public enum AutoPlayTarget: Sendable, Hashable {
    case volume(VolumeRecord)
    case device(CaptureDevice)

    /// The name shown.
    public var displayName: String {
        switch self {
        case .volume(let volume): VolumeNaming.displayName(for: volume)
        case .device(let device): device.displayName
        }
    }

    /// The identifier carried in the notification (volume ID or device ID).
    public var identifier: String {
        switch self {
        case .volume(let volume): "volume:" + volume.id.rawValue
        case .device(let device): "device:" + device.id.rawValue
        }
    }
}

/// The AutoPlay chooser ("Ask every time").
public struct AutoPlayPrompt: Sendable, Hashable {
    /// The class whose settings apply.
    public var autoPlayClass: AutoPlayClass
    /// The inserted volume or connected device.
    public var target: AutoPlayTarget
    /// "USB Drive “NAME”".
    public var title: String
    /// "Choose what happens with removable drives."
    public var message: String
    /// The actions in chooser order.
    public var actions: [AutoPlayAction]

    /// The notification of the prompt (one category per class).
    public var notification: DeviceNotification {
        DeviceNotification(
            id: "autoplay.\(target.identifier)", title: title, body: message, categoryIdentifier: "de.macexplorer.autoplay.\(autoPlayClass.rawValue)",
            actions: actions.map { DeviceNotification.Action(id: $0.notificationActionID, title: $0.localizedTitle, opensApp: $0 != .takeNoAction) },
            userInfo: ["target": target.identifier, "class": autoPlayClass.rawValue]
        )
    }
}

/// How AutoPlay reacted to an insertion.
public enum AutoPlayDecision: Sendable, Hashable {
    /// Nothing happens (AutoPlay off, not a removable class, "Take no action" remembered).
    case ignored
    /// A remembered action runs without asking.
    case perform(AutoPlayAction, AutoPlayTarget)
    /// The chooser was posted as a notification.
    case notified(AutoPlayPrompt)
    /// Notifications are denied: the chooser appears as an in-app HUD in the frontmost window.
    case showHUD(AutoPlayPrompt)
}

/// AutoPlay for removable drives, memory cards and cameras while MacExplorer runs (DEV-025).
///
/// Only insertions after launch count (``VolumeEvent/mounted(_:)`` and
/// ``DeviceBrowserEvent/connected(_:)``); `integrations.autoPlay.enabled` = false posts nothing.
/// macOS has no AutoPlay handler registry, so this works only while the app runs.
public struct AutoPlayService: Sendable {
    private let notifier: (any DeviceNotificationPosting)?

    public init(notifier: (any DeviceNotificationPosting)?) {
        self.notifier = notifier
    }

    /// The class of a mounted volume: memory cards (Secure Digital, card media names, or a
    /// `DCIM` folder), then removable drives (USB sticks, external disks, optical media).
    /// Disk images, network and internal volumes never trigger AutoPlay.
    public static func autoPlayClass(for volume: VolumeRecord) -> AutoPlayClass? {
        switch volume.kind {
        case .memoryCard: return .memoryCard
        case .usbDrive, .externalDisk, .optical, .other:
            return volume.hasDCIMFolder ? .memoryCard : .removableDrive
        case .startup, .internalDisk, .diskImage, .network:
            return nil
        }
    }

    /// The actions of a class, in chooser order.
    public static func actions(for autoPlayClass: AutoPlayClass) -> [AutoPlayAction] {
        switch autoPlayClass {
        case .removableDrive: [.openFolder, .takeNoAction]
        case .memoryCard: [.importPhotos, .openFolder, .takeNoAction]
        case .camera: [.importPhotos, .openImageCapture, .takeNoAction]
        }
    }

    /// The remembered action of a class, `nil` for "Ask every time".
    public static func rememberedAction(for autoPlayClass: AutoPlayClass, settings: AppSettings) -> AutoPlayAction? {
        switch autoPlayClass {
        case .removableDrive:
            switch settings.integrations.autoPlayRemovableDrive {
            case .ask: nil
            case .openFolder: .openFolder
            case .takeNoAction: .takeNoAction
            }
        case .memoryCard:
            switch settings.integrations.autoPlayMemoryCard {
            case .ask: nil
            case .importPhotos: .importPhotos
            case .openFolder: .openFolder
            case .takeNoAction: .takeNoAction
            }
        case .camera:
            nil
        }
    }

    /// Remembers the chosen action of a class ("Always do this", from the chooser).
    public static func remember(_ action: AutoPlayAction, for autoPlayClass: AutoPlayClass, in settings: inout AppSettings) {
        switch autoPlayClass {
        case .removableDrive:
            switch action {
            case .openFolder: settings.integrations.autoPlayRemovableDrive = .openFolder
            case .takeNoAction: settings.integrations.autoPlayRemovableDrive = .takeNoAction
            case .importPhotos, .openImageCapture: break
            }
        case .memoryCard:
            switch action {
            case .openFolder: settings.integrations.autoPlayMemoryCard = .openFolder
            case .importPhotos: settings.integrations.autoPlayMemoryCard = .importPhotos
            case .takeNoAction: settings.integrations.autoPlayMemoryCard = .takeNoAction
            case .openImageCapture: break
            }
        case .camera:
            break
        }
    }

    /// The chooser for a volume (`drive.openAutoPlay` and "Ask every time").
    public static func prompt(for volume: VolumeRecord) -> AutoPlayPrompt? {
        guard let autoPlayClass = autoPlayClass(for: volume) else { return nil }
        return prompt(autoPlayClass, target: .volume(volume))
    }

    /// The chooser for a camera or phone.
    public static func prompt(for device: CaptureDevice) -> AutoPlayPrompt {
        prompt(.camera, target: .device(device))
    }

    static func prompt(_ autoPlayClass: AutoPlayClass, target: AutoPlayTarget) -> AutoPlayPrompt {
        let name = target.displayName
        let title: String
        let message: String
        switch autoPlayClass {
        case .removableDrive:
            title = loc("autoplay.title.removableDrive \(name)")
            message = loc("autoplay.message.removableDrive")
        case .memoryCard:
            title = loc("autoplay.title.memoryCard \(name)")
            message = loc("autoplay.message.memoryCard")
        case .camera:
            title = name
            message = loc("autoplay.message.camera")
        }
        return AutoPlayPrompt(autoPlayClass: autoPlayClass, target: target, title: title, message: message, actions: actions(for: autoPlayClass))
    }

    /// Withdraws the notification of a prompt (its drive or device is gone).
    public func withdraw(_ prompt: AutoPlayPrompt) async {
        await notifier?.remove(notificationID: prompt.notification.id)
    }

    /// Reacts to a volume mounted while MacExplorer runs.
    public func volumeMounted(_ volume: VolumeRecord, settings: AppSettings) async -> AutoPlayDecision {
        guard settings.integrations.autoPlayEnabled, let prompt = Self.prompt(for: volume) else { return .ignored }
        return await decide(prompt, settings: settings)
    }

    /// Reacts to a camera or phone connected while MacExplorer runs.
    public func deviceConnected(_ device: CaptureDevice, settings: AppSettings) async -> AutoPlayDecision {
        guard settings.integrations.autoPlayEnabled else { return .ignored }
        return await decide(Self.prompt(for: device), settings: settings)
    }

    private func decide(_ prompt: AutoPlayPrompt, settings: AppSettings) async -> AutoPlayDecision {
        if let remembered = Self.rememberedAction(for: prompt.autoPlayClass, settings: settings) {
            return remembered == .takeNoAction ? .ignored : .perform(remembered, prompt.target)
        }
        guard let notifier else { return .showHUD(prompt) }
        if await notifier.authorization() == .denied { return .showHUD(prompt) }
        do {
            try await notifier.post(prompt.notification)
            return .notified(prompt)
        } catch {
            return .showHUD(prompt)
        }
    }

    /// "Always do this for removable drives" (the chooser's check box).
    public static func rememberTitle(for autoPlayClass: AutoPlayClass) -> String {
        switch autoPlayClass {
        case .removableDrive: loc("autoplay.remember.removableDrive")
        case .memoryCard: loc("autoplay.remember.memoryCard")
        case .camera: loc("autoplay.remember.camera")
        }
    }
}
