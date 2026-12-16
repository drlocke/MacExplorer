import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerSystem
import Foundation

/// AutoPlay while MacExplorer runs (DEV-025): a removable drive, memory card or camera inserted
/// after launch goes through ExplorerSystem's `AutoPlayService`, which runs the remembered action
/// of its class, posts the chooser as a notification ("USB Drive “NAME”" with Open folder to view
/// files / Import photos and videos / Take no action) or, while notifications are denied, asks
/// for the chooser in the frontmost window. The responses of the notification come back through
/// ``handleResponse(actionIdentifier:userInfo:)``.
///
/// Nothing happens with `integrations.autoPlay.enabled` off (the default, D-133), for volumes that
/// were already mounted at launch, for disk images, network and internal volumes.
///
/// At most one in-app chooser is on screen: the prompts of further drives wait in a queue (one
/// per drive) and appear one after the other. When a drive is unmounted or a device disconnected,
/// its chooser closes without an action, its queued prompt is dropped and its notification is
/// withdrawn; a late answer to it does nothing.
final class AutoPlayCoordinator {
    private weak var app: AppModel?
    private let service: AutoPlayService
    private var tokens: [ObserverToken] = []
    /// The prompts posted as notifications, by their target identifier (`volume:<id>`).
    private(set) var postedPrompts: [String: AutoPlayPrompt] = [:]
    /// Every decision taken, newest last (tests, diagnostics).
    private(set) var decisions: [AutoPlayDecision] = []
    /// The prompts waiting for the in-app chooser, oldest first (one per target).
    private(set) var queuedPrompts: [AutoPlayPrompt] = []
    /// The prompt whose in-app chooser is on screen.
    private(set) var shownPrompt: AutoPlayPrompt?
    /// The task showing ``shownPrompt`` (cancelling it closes the chooser).
    private var chooserTask: Task<AutoPlayAction?, Never>?
    /// The targets unmounted or disconnected since their last insertion: a decision that arrives
    /// after the removal (the service was still asking for the notification authorization) is
    /// dropped.
    private var removedTargets: Set<String> = []
    /// The in-app chooser shown while notifications are denied (the drive's AutoPlay choices as
    /// an alert in the frontmost window; tests answer it).
    var chooseInApp: (AutoPlayPrompt, AppModel) async -> AutoPlayAction? = { prompt, app in await AutoPlayCoordinator.alertChooser(prompt, app: app) }
    /// Opens Image Capture (tests record it).
    var openImageCapture: () -> Void = {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: AutoPlayCoordinator.imageCaptureBundleIdentifier) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    /// Image Capture, the app of "Open Image Capture".
    nonisolated static let imageCaptureBundleIdentifier = "com.apple.Image_Capture"

    /// A coordinator for `app` posting through `notifier`.
    init(app: AppModel, notifier: (any DeviceNotificationPosting)?) {
        self.app = app
        service = AutoPlayService(notifier: notifier)
    }

    /// Starts reacting to mounted volumes and connected devices.
    func start() {
        guard tokens.isEmpty, let app else { return }
        tokens.append(app.addObserver { [weak self] event in
            guard let self, case .volume(let volumeEvent) = event else { return }
            switch volumeEvent {
            case .mounted(let volume):
                removedTargets.remove(AutoPlayTarget.volume(volume).identifier)
                Task { await self.volumeMounted(volume) }
            case .willUnmount(let volume), .unmounted(let volume):
                noteRemoval(of: AutoPlayTarget.volume(volume).identifier)
            default:
                break
            }
        })
        tokens.append(app.devices.addObserver { [weak self] event in
            guard let self else { return }
            switch event {
            case .connected(let device):
                removedTargets.remove(AutoPlayTarget.device(device).identifier)
                Task { await self.deviceConnected(device) }
            case .disconnected(let id):
                noteRemoval(of: "device:" + id.rawValue)
            default:
                break
            }
        })
    }

    /// Stops reacting.
    func stop() {
        for token in tokens { token.cancel() }
        tokens.removeAll()
    }

    // MARK: Insertions

    /// A volume was mounted while MacExplorer runs.
    func volumeMounted(_ volume: VolumeRecord) async {
        guard let app else { return }
        await handle(await service.volumeMounted(volume, settings: app.settings))
    }

    /// A camera or phone was connected while MacExplorer runs.
    func deviceConnected(_ device: CaptureDevice) async {
        guard let app else { return }
        await handle(await service.deviceConnected(device, settings: app.settings))
    }

    /// Carries out a decision of the service.
    func handle(_ decision: AutoPlayDecision) async {
        decisions.append(decision)
        switch decision {
        case .ignored:
            break
        case .perform(let action, let target):
            await perform(action, on: target)
        case .notified(let prompt):
            if removedTargets.contains(prompt.target.identifier) {
                await service.withdraw(prompt)
                return
            }
            postedPrompts[prompt.target.identifier] = prompt
            Log.app.notice("AutoPlay asked through a notification (\(prompt.autoPlayClass.rawValue, privacy: .public))")
        case .showHUD(let prompt):
            await ask(prompt)
        }
    }

    // MARK: In-app chooser

    /// Asks with the in-app chooser: at once when none is on screen, else after the ones before
    /// it. Returns when this call showed every prompt it found in the queue (a call that only
    /// enqueued returns at once).
    func ask(_ prompt: AutoPlayPrompt) async {
        let identifier = prompt.target.identifier
        guard !removedTargets.contains(identifier), shownPrompt?.target.identifier != identifier,
              !queuedPrompts.contains(where: { $0.target.identifier == identifier }) else { return }
        queuedPrompts.append(prompt)
        guard shownPrompt == nil else { return }
        while let app, !queuedPrompts.isEmpty {
            let next = queuedPrompts.removeFirst()
            let chooser = chooseInApp
            let task = Task { await chooser(next, app) }
            shownPrompt = next
            chooserTask = task
            let action = await task.value
            shownPrompt = nil
            chooserTask = nil
            // A chooser closed because its drive went away runs nothing.
            guard !task.isCancelled, !removedTargets.contains(next.target.identifier), let action else { continue }
            await perform(action, on: next.target)
        }
    }

    // MARK: Removals

    /// A volume was unmounted or a device disconnected: its chooser closes, its queued prompt
    /// and its notification go away.
    func targetRemoved(_ identifier: String) async {
        guard let posted = forget(identifier) else { return }
        await service.withdraw(posted)
    }

    /// ``targetRemoved(_:)`` from an event observer: the state changes at once (a mount event
    /// that follows is not undone by it), the notification is withdrawn in the background.
    private func noteRemoval(of identifier: String) {
        guard let posted = forget(identifier) else { return }
        let service = service
        Task { await service.withdraw(posted) }
    }

    /// Closes the chooser of a removed target and drops its queued prompt; returns its posted
    /// prompt, whose notification is still to be withdrawn.
    private func forget(_ identifier: String) -> AutoPlayPrompt? {
        removedTargets.insert(identifier)
        queuedPrompts.removeAll { $0.target.identifier == identifier }
        if shownPrompt?.target.identifier == identifier { chooserTask?.cancel() }
        return postedPrompts.removeValue(forKey: identifier)
    }

    // MARK: Responses

    /// A response to an AutoPlay notification: the chosen action runs on its volume or device; a
    /// click on the notification itself shows the chooser. Returns whether the response was an
    /// AutoPlay response.
    @discardableResult
    func handleResponse(actionIdentifier: String, userInfo: [String: String]) async -> Bool {
        guard let identifier = userInfo["target"], identifier.hasPrefix("volume:") || identifier.hasPrefix("device:") else { return false }
        // The drive or device of the notification is gone: the answer does nothing.
        guard !removedTargets.contains(identifier), let target = postedPrompts[identifier]?.target ?? currentTarget(identifier) else {
            postedPrompts[identifier] = nil
            return true
        }
        if let action = AutoPlayAction(notificationActionID: actionIdentifier) {
            postedPrompts[identifier] = nil
            await perform(action, on: target)
        } else if actionIdentifier == Self.defaultActionIdentifier {
            let prompt: AutoPlayPrompt? = switch target {
            case .volume(let volume): AutoPlayService.prompt(for: volume)
            case .device(let device): AutoPlayService.prompt(for: device)
            }
            postedPrompts[identifier] = nil
            if let prompt { await ask(prompt) }
        }
        return true
    }

    /// The identifier of a click on the notification itself (`UNNotificationDefaultActionIdentifier`).
    nonisolated static let defaultActionIdentifier = "com.apple.UNNotificationDefaultActionIdentifier"

    /// The volume or device of a target identifier that is still present.
    private func currentTarget(_ identifier: String) -> AutoPlayTarget? {
        guard let app else { return nil }
        if identifier.hasPrefix("volume:") {
            let id = String(identifier.dropFirst("volume:".count))
            return app.volumes.volumes.first { $0.id.rawValue == id }.map(AutoPlayTarget.volume)
        }
        let id = String(identifier.dropFirst("device:".count))
        return app.devices.devices.first { $0.id.rawValue == id }.map(AutoPlayTarget.device)
    }

    // MARK: Actions

    /// Runs an AutoPlay action: Open folder opens a new window at the volume (or the device),
    /// Import runs Import Pictures and Videos… in that window, Open Image Capture launches it.
    func perform(_ action: AutoPlayAction, on target: AutoPlayTarget) async {
        guard let app else { return }
        switch action {
        case .takeNoAction:
            return
        case .openImageCapture:
            openImageCapture()
        case .openFolder, .importPhotos:
            let location: Location = switch target {
            case .volume(let volume): .appFolder(volume.mountPoint)
            case .device(let device): .device(device.id, innerPath: "")
            }
            let window = await app.openWindow(at: location, origin: .external)
            app.onWindowActivationRequested?(window)
            guard action == .importPhotos else { return }
            let context = app.dispatcher.context(for: window, surface: .menuBar, modifiers: [], payload: nil, focus: .window)
            _ = await app.dispatcher.perform(.driveImportPictures, in: context)
        }
    }

    /// The chooser as an alert in the frontmost window: the actions of the class, Take no action
    /// as Cancel.
    static func alertChooser(_ prompt: AutoPlayPrompt, app: AppModel) async -> AutoPlayAction? {
        guard let dialogs = app.dialogs else { return nil }
        var buttons = prompt.actions.filter { $0 != .takeNoAction }.map { AlertButton(id: $0.rawValue, title: $0.localizedTitle) }
        if !buttons.isEmpty { buttons[0].role = .default }
        buttons.append(AlertButton(id: AutoPlayAction.takeNoAction.rawValue, title: AutoPlayAction.takeNoAction.localizedTitle, role: .cancel))
        let window = app.openRouter.frontmostWindowOnActiveSpace() ?? app.keyWindow ?? app.windows.first
        let answer = await dialogs.showAlert(AlertRequest(message: prompt.title, informativeText: prompt.message, buttons: buttons), anchor: .window(window?.id))
        return AutoPlayAction(rawValue: answer.buttonID)
    }
}
