import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerSystem
import Foundation

/// Opens the system places that dialogs link to. The buttons that use it leave their dialog open
/// and the job waiting ("Open Disk Utility leaves the job paused", OPS-G030).
///
/// The composition root implements it with ExplorerSystem's `SystemLinks`, `PermissionsService`
/// and `ApplicationService`; tests use `RecordingDialogSystemActions` (ExplorerDialogsUITestSupport).
@MainActor
public protocol DialogSystemActions: AnyObject {
    /// Privacy & Security ▸ Full Disk Access (`fullDiskAccess` true) or ▸ Files and Folders
    /// (OPS-072, NAV-151, DEV-199).
    func openPrivacySettings(fullDiskAccess: Bool)
    /// General ▸ Storage (OPS-069).
    func openStorageSettings()
    /// Disk Utility (OPS-G030, OPS-G031, OPS-G033).
    func openDiskUtility()
    /// General ▸ Login Items & Extensions ▸ File Providers ("Enable", OPS-G026).
    func openFileProviderSettings()
    /// The app of a cloud provider ("Open OneDrive", "Manage Storage…", OPS-G026).
    func openProviderApplication(providerName: String?, managesStorage: Bool)
    /// Reveals an item in the provider's app or web view ("Show in OneDrive", OPS-G026).
    func showInProvider(_ item: URL?, providerName: String?)
    /// Privacy & Security ▸ App Management: macOS refused to change another developer's app
    /// bundle (OPS-066).
    func openAppManagementSettings()
}

extension DialogSystemActions {
    /// Privacy & Security, the pane that lists App Management, for an implementation without a
    /// deep link to App Management itself (OPS-066).
    public func openAppManagementSettings() {
        Task { await SystemLinks().open(.privacyAndSecurity) }
    }
}

/// Everything the dialog controllers need from the app: settings, formatting inputs, images,
/// item details, announcements, sounds, the pasteboard and the system links.
///
/// The composition root creates one environment (``init(app:accessibility:imageProvider:systemActions:)``);
/// tests build one over the Model's fakes. Closures that navigate (``openFolder``, ``openItem``,
/// ``showItems``) are `nil` until a later round wires them; controllers hide the links and
/// buttons that need a missing closure.
@MainActor
public final class DialogEnvironment {
    /// The effective settings (the model's mirror of `SettingsStore`).
    public var settings: () -> AppSettings
    /// Writes a Boolean setting (sticky dialog state such as `ui.fileOperations.showMoreDetails`).
    public var setBool: (SettingKey<Bool>, Bool) -> Void
    /// The accessibility state (Reduce Motion, Increase Contrast, Differentiate Without Colour).
    public var accessibility: AccessibilityEnvironment
    /// Icons and thumbnails; `nil` shows type icons only.
    public var imageProvider: (any ItemImageProviding)?
    /// Item details (type, size, date) for the item summaries of error and delete sheets.
    public var itemDetails: (any ItemDetailsLoading)?
    /// Posts a VoiceOver announcement (A11Y-G012: errors in a row are announced at high priority).
    public var announce: (String, AnnouncementPriority) -> Void
    /// Posts a navigation announcement of a dialog (the selected tab, a sheet's result count)
    /// through the app's `AnnouncementCenter`, so the gate, throttle and accessibility log apply
    /// (A11Y-G020); dialogs never post `announcementRequested` themselves.
    public var announceNavigation: (String, AnnouncementPriority) -> Void
    /// Reports a refused action through `UserFeedback` (A11Y-G121): the user's alert sound
    /// together with the message in the status bar and its announcement. Dialogs also show the
    /// message next to the control; they never call `NSSound.beep()` directly.
    public var reportRefusal: (String) -> Void
    /// Plays the user's alert sound (error sheets, OPS-050, A11Y-G121).
    public var playAlertSound: () -> Void
    /// The system places dialogs open.
    public var systemActions: any DialogSystemActions
    /// The pasteboard of Copy List (OPS-G034); tests pass a private pasteboard.
    public var pasteboard: NSPasteboard
    /// The clock of the File Operations window and the Dock tile (the model's scheduler).
    public var scheduler: any ModelScheduling
    /// Whether MacExplorer is the active app (Dock bounce, OPS-045).
    public var isApplicationActive: () -> Bool
    /// Opens a folder in a new tab (folder links of the progress rows and conflict dialogs).
    public var openFolder: ((URL) -> Void)?
    /// Opens an item with its default app (double-click on a conflict thumbnail, OPS-060).
    public var openItem: ((URL) -> Void)?
    /// Shows items in a search-results-style tab ("Show in MacExplorer", OPS-G034).
    public var showItems: (([URL]) -> Void)?
    /// Whether MacExplorer lacks Full Disk Access (the access-denied alert then explains it and
    /// offers the Privacy pane, NAV-151, DEV-199).
    public var lacksFullDiskAccess: () -> Bool = { false }
    /// The folder a job reads from (the source name of its progress row links to it, OPS-041);
    /// `nil` when it is not known.
    public var sourceFolderOfJob: ((OperationJobState) -> URL?)?
    /// Resumes a cancelled or stopped copy from its journal (OPS-G012; installed by the
    /// composition root over `OperationRecovery`); returns whether the copy restarted.
    /// Without it cancelled copies offer no [Resume].
    public var resumeCopy: ((UUID) async -> Bool)?
    /// The transient status-bar messages shown now (A11Y-G065: the File Operations window lists
    /// the last 20 in its activity section).
    public var feedbackMessages: () -> [TransientMessage] = { [] }
    /// Opens a topic of the bundled help at an anchor (the "?" buttons of dialogs, MAC-G084);
    /// `nil` hides the buttons. Over an app model it runs `help.macExplorerHelp`.
    public var showHelp: ((String) -> Void)?
    /// Keeps the dialogs at the app text size (A11Y-G081).
    public let textScaling = DialogTextScaler()
    /// The app's text scale (installed by the composition root; it also follows the system
    /// per-app text size). Without it the dialogs follow `accessibility.textSize`.
    public var textScale: TextScale? {
        didSet { followTextScale() }
    }
    private var textScaleTracker: ObservationTracker?
    private var textSizeToken: ObserverToken?

    /// The effective text scale factor of the dialogs.
    public var textScaleFactor: Double {
        textScale?.factor ?? TextScale.clamped(settings().accessibility.textSize ?? 1)
    }

    /// Re-applies the factor whenever the text scale changes.
    private func followTextScale() {
        textScaleTracker?.invalidate()
        textScaleTracker = ObservationTracker.track { [weak self] in
            guard let self else { return }
            self.textScaling.setFactor(self.textScaleFactor)
        }
    }

    /// An environment from explicit parts.
    public init(
        settings: @escaping () -> AppSettings,
        setBool: @escaping (SettingKey<Bool>, Bool) -> Void,
        accessibility: AccessibilityEnvironment,
        imageProvider: (any ItemImageProviding)?,
        itemDetails: (any ItemDetailsLoading)?,
        announce: @escaping (String, AnnouncementPriority) -> Void,
        playAlertSound: @escaping () -> Void,
        systemActions: any DialogSystemActions,
        pasteboard: NSPasteboard,
        scheduler: any ModelScheduling,
        isApplicationActive: @escaping () -> Bool,
        announceNavigation: ((String, AnnouncementPriority) -> Void)? = nil,
        reportRefusal: ((String) -> Void)? = nil
    ) {
        self.settings = settings
        self.setBool = setBool
        self.accessibility = accessibility
        self.imageProvider = imageProvider
        self.itemDetails = itemDetails
        self.announce = announce
        self.playAlertSound = playAlertSound
        self.systemActions = systemActions
        self.pasteboard = pasteboard
        self.scheduler = scheduler
        self.isApplicationActive = isApplicationActive
        self.announceNavigation = announceNavigation ?? announce
        self.reportRefusal = reportRefusal ?? { message in
            guard !message.isEmpty else { return }
            playAlertSound()
            announce(message, .high)
        }
        textScaling.increasesContrast = { [weak self] in self?.accessibility.increasesTextContrast ?? false }
    }

    /// The environment over the app model: settings, item details, announcements (category
    /// `operation`), the alert sound and the scheduler come from `app`.
    public convenience init(
        app: AppModel,
        accessibility: AccessibilityEnvironment,
        imageProvider: (any ItemImageProviding)?,
        systemActions: any DialogSystemActions,
        pasteboard: NSPasteboard = .general
    ) {
        self.init(
            settings: { [weak app] in app?.settings ?? AppSettings() },
            setBool: { [weak app] key, value in _ = app?.stores.settings.set(value, for: key) },
            accessibility: accessibility,
            imageProvider: imageProvider,
            itemDetails: app.services.details,
            announce: { [weak app] text, priority in
                app?.announcements.announce(Announcement(category: .operation, key: "dialog", text: text, priority: priority))
            },
            playAlertSound: { [weak app] in app?.services.sounds.beep() },
            systemActions: systemActions,
            pasteboard: pasteboard,
            scheduler: app.scheduler,
            isApplicationActive: { [weak app] in app?.isApplicationActive ?? true },
            announceNavigation: { [weak app] text, priority in
                app?.announcements.announce(Announcement(category: .navigation, key: "dialog", text: text, priority: priority))
            },
            reportRefusal: { [weak app] message in
                app?.feedback.report(message, category: .feedback, kind: .error, windowID: nil, beep: true, priority: .high)
            }
        )
        lacksFullDiskAccess = { [weak app] in app.map { $0.fullDiskAccess != .granted } ?? false }
        sourceFolderOfJob = { [weak app] state in app.flatMap { Self.sourceFolder(of: state, app: $0) } }
        feedbackMessages = { [weak app] in app.map { Array($0.feedback.messages.values) } ?? [] }
        showHelp = { [weak app] anchor in
            guard let app else { return }
            ContextHelp.open(anchor, app: app)
        }
        textScaling.setFactor(textScaleFactor)
        textSizeToken = app.observeSettings([AppSettings.Keys.accessibilityTextSize.name]) { [weak self] in
            guard let self, self.textScale == nil else { return }
            self.textScaling.setFactor(self.textScaleFactor)
        }
    }

    /// The folder a job reads from: the folder of the tab it was started in when that folder
    /// carries the job's source name (Copy To, Move To, drags and pastes out of a folder).
    static func sourceFolder(of state: OperationJobState, app: AppModel) -> URL? {
        guard let name = state.progress.sourceName, !name.isEmpty, let tabID = state.origin.tabID else { return nil }
        let tab = app.windows.lazy.flatMap(\.allTabs).first { $0.id == tabID }
        guard let folder = tab?.location.folderURL else { return nil }
        return app.displayName(ofFolder: folder) == name || FileNameCodec.displayName(of: folder) == name ? folder : nil
    }

    /// The formatter for sizes, dates and percentages with the current settings.
    public var formatter: DialogFormatter { DialogFormatter(settings: settings()) }
}
