import AppKit
import ExplorerCommands
import ExplorerCore
import ExplorerDesign
import ExplorerDialogsUI
import ExplorerModel
import ExplorerOperations
import ExplorerPreview
import ExplorerSystem
import Foundation

/// Creates the app's ``ExplorerModel/DialogPresenting`` implementation, which the composition
/// root assigns to `AppModel.dialogs`: ExplorerDialogsUI's `DialogCoordinator`.
///
/// The one caller is `AppEnvironment.wire()` (unless the configuration supplies its own
/// presenter, as the hosted tests do). The coordinator shares the environment's pieces: the
/// dialog environment (the model's pasteboard, which is private in snapshots, the navigation
/// closures and the system links), the image provider, the accessibility state and the
/// thumbnail cache that Settings ▸ Advanced clears. Its own services are the AppKit dialog host,
/// the browser windows of the window factory, the live Properties data source (the details
/// pane's folder size calculator and the vetted administrator path for sharing, D-55), the
/// Settings window's system services and the app's relauncher. The onboarding asks the command
/// services' Finder sidebar reader (the one Import Finder Sidebar Favorites… uses, with its
/// Full Disk Access check and 2-second timeout) whether the import page can be offered (MAC-G030).
/// Only the running app autosaves the frames of the dialog windows.
enum DialogPresenterFactory {
    /// The dialog coordinator of an environment. Hosted tests pass a recording `host` and
    /// `windowPresenter`, so the real dialogs are built and answered without appearing on screen
    /// or running an app-modal session, and may pass recording `settingsSystem` services, so no
    /// login item or default-app state of the Mac is read or changed.
    static func make(for environment: AppEnvironment, host: any DialogPresentationHost = AppKitDialogHost(),
                     windowPresenter: any WindowPresenting = AppKitWindowPresenter(),
                     settingsSystem: (any SettingsSystemServicing)? = nil) -> DialogCoordinator {
        let app = environment.app
        let administrator = VettedAdministratorCommands()
        let windows = environment.windowFactory
        let commands = environment.commandEnvironment
        let services = DialogCoordinator.Services(
            host: host,
            browserWindow: { [weak windows] id in windows?.nsWindow(for: id) },
            windowPresenter: windowPresenter,
            propertiesDataSource: LivePropertiesDataSource(fileSystem: app.services.fileSystem, sizes: environment.folderSizes.calculator,
                                                           versions: environment.fileVersions, administrator: administrator),
            settingsSystem: settingsSystem ?? liveSettingsSystem(for: environment),
            archiveTemporaryRoot: environment.configuration.resolvedArchiveTemporaryRoot,
            finderFavoritesAvailable: { [weak commands] in await finderFavoritesAvailable(tools: commands?.tools) }
        )
        let coordinator = DialogCoordinator(app: app, environment: environment.dialogEnvironment, services: services)
        coordinator.fileOperations.diskUtilityName = diskUtilityName()
        if environment.configuration.purpose == .production {
            coordinator.autosavesWindowFrames = true
            coordinator.fileOperations.operationsWindow.enableFrameAutosave()
        }
        return coordinator
    }

    /// The Settings window's and the onboarding's live system services: login item, default file
    /// manager, the thumbnail cache and the relauncher.
    private static func liveSettingsSystem(for environment: AppEnvironment) -> LiveSettingsSystemServices {
        let system = LiveSettingsSystemServices(privileged: AppleScriptPrivilegedExecutor(confirmation: EnginePrivilegedExecutor.ChosenByUser()))
        system.thumbnailCache = ThumbnailCacheAdapter(service: environment.thumbnailService)
        system.relauncher = { Relauncher.relaunch() }
        return system
    }

    /// Whether the onboarding offers "Bring your Finder favorites?" (MAC-G030): only when the
    /// import's reader returns something to import. It answers `nil` without Full Disk Access,
    /// for an unreadable or empty list and after its 2-second timeout; the page is then skipped
    /// and the Searching page stays.
    static func finderFavoritesAvailable(tools: (any ToolServicing)?) async -> Bool {
        guard let tools else { return false }
        return await tools.finderSidebarImport() != nil
    }

    /// Disk Utility's localized name ("Festplattendienstprogramm"), for the First Aid hints.
    private static func diskUtilityName() -> String? {
        let path = "/System/Applications/Utilities/Disk Utility.app"
        guard FileManager.default.fileExists(atPath: path) else { return nil } // lint:allow checks for a system app, not user data
        let name = FileManager.default.displayName(atPath: path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
}

/// The thumbnail cache of Settings ▸ Advanced ▸ Maintenance over ExplorerPreview's
/// `ThumbnailService`.
private final class ThumbnailCacheAdapter: ThumbnailCacheControlling {
    private let service: ThumbnailService

    init(service: ThumbnailService) {
        self.service = service
    }

    nonisolated var cacheByteCount: Int64 { Int64(service.cacheUsage.bytes) }

    func clearCache() async {
        await service.clearCache()
    }
}
