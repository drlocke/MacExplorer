import ExplorerCore
import ExplorerModel
import Foundation

/// The command handlers of ExplorerCommands (plan §4.5), registered in the model's
/// ``CommandRegistry`` by ``install(in:environment:)``.
///
/// Each handler implements one command area and validates through ``CommandContext`` only;
/// every side effect goes through the model (``FileOperationCenter``, ``FileClipboard``, the
/// tab and window models, the stores) and the UI contracts (``DialogPresenting``,
/// ``ChromeControlling``, ``BrowserViewControlling``, ``PreviewControlling``), plus the
/// injectable ``CommandEnvironment`` for app-level AppKit actions and system integrations.
///
/// Extension point for later rounds: add a handler type to ``makeHandlers(environment:)``;
/// a later registration of a command replaces an earlier one, so a new area may also take over
/// single commands.
public final class CommandHandlerSet {
    /// The registered handlers in registration order.
    public let handlers: [any CommandHandler]
    /// The environment the handlers use.
    public let environment: CommandEnvironment
    /// The entries of the dynamic lists of these commands.
    public let menus: DynamicCommandMenus
    /// The self-test of the Finder sidebar setting (MAC-G032).
    let finderSidebarSetting: FinderSidebarSetting

    init(handlers: [any CommandHandler], environment: CommandEnvironment) {
        self.handlers = handlers
        self.environment = environment
        menus = DynamicCommandMenus(environment: environment)
        finderSidebarSetting = FinderSidebarSetting(environment: environment)
    }

    /// Starts the automatic update checks (MAC-G070): the one-time question, then a check each
    /// day while allowed. The app calls it once for a normal launch, after the first-run
    /// assistant; tests never do.
    public func startUpdateChecks(in app: AppModel) {
        (handlers.first { $0 is UpdateCommands } as? UpdateCommands)?.startAutomaticChecks(in: app)
    }

    /// Every command a handler of the set implements.
    public var commandIDs: Set<CommandID> { Set(handlers.flatMap(\.commandIDs)) }

    /// The menu facts only the command services can tell (CMD-282): `burnerPresent` while a
    /// drive that writes discs is connected, which shows Burn Disc Image… on disk images and
    /// Burn to Disc… on items. The app merges them into `CommandDispatcher.environmentFacts`
    /// whenever it refreshes its own facts (at launch, on wake and on device changes).
    public func environmentFacts() async -> Set<MenuLayout.Fact> {
        var facts: Set<MenuLayout.Fact> = []
        if let drives = environment.drives, await drives.hasDiscBurner() { facts.insert(.burnerPresent) }
        return facts
    }
}

/// The registration entry point of ExplorerCommands.
public enum ExplorerCommandHandlers {
    /// Creates every handler, registers it in `app.commands` and installs the model hooks the
    /// command layer owns. Call it once after creating the ``AppModel``; keep the returned set
    /// for its ``CommandHandlerSet/menus``.
    @discardableResult
    public static func install(in app: AppModel, environment: CommandEnvironment) -> CommandHandlerSet {
        // DEVICES-G10: ejects release MacExplorer's own handles (watchers, Git, snapshots) first.
        if let drives = environment.drives as? LiveDriveServices, !drives.releasesVolumesBeforeEject, let releaser = app.volumeReleaser {
            environment.drives = drives.releasing(with: releaser)
        }
        let set = CommandHandlerSet(handlers: makeHandlers(environment: environment), environment: environment)
        for handler in set.handlers { app.commands.register(handler) }
        set.finderSidebarSetting.start(in: app)
        // DEV-033: double-clicked disk images mount with the license and password handling.
        if let drives = set.handlers.first(where: { $0 is DriveCommands }) as? DriveCommands {
            app.openIntents.diskImageOpener = { [weak app, weak drives] image, context in
                guard let app, let drives else { return }
                let context = context ?? app.dispatcher.context(for: nil, surface: .programmatic)
                _ = await drives.mountDiskImage(image, navigate: true, context: context)
            }
        }
        if let browser = environment.defaultFileBrowser {
            Task { await browser.refresh() }
        }
        return set
    }

    /// The executor of address-bar input the model cannot perform itself (NAV-046 … NAV-052):
    /// terminals, apps with arguments, URLs, shares to mount, System Settings and AirDrop.
    /// The chrome passes it as `ChromeDependencies.addressResolutionHandler`; it returns whether
    /// the resolution was handled (a cancelled question counts as handled).
    public static func addressResolutionHandler(for set: CommandHandlerSet)
        -> @MainActor (AddressResolution, TabModel, CommandModifiers) async -> Bool {
        let environment = set.environment
        return { resolution, tab, modifiers in
            let app = tab.app
            let context = app.dispatcher.context(for: tab.window, surface: .navigationBar, modifiers: modifiers)
            let result = await AddressCommands.perform(resolution, text: "", tab: tab, context: context, environment: environment)
            return result != .unhandled && result != .unavailable
        }
    }

    /// Every handler: the app, file (with the access-denied page's buttons), edit, select, view,
    /// sort, group, column, go, tab, window,
    /// address and search areas, the archives, the navigation pane, tags, sharing, the Trash,
    /// drives, the network, cloud files, images, media, the Tools, libraries, Help and the debug
    /// menu. Together they implement every provided command of `CommandCatalog` exactly once.
    public static func makeHandlers(environment: CommandEnvironment) -> [any CommandHandler] {
        [
            AppCommands(environment: environment),
            UpdateCommands(environment: environment),
            FileCommands(environment: environment),
            FolderAccessCommands(environment: environment),
            OpenCommands(environment: environment),
            EditCommands(environment: environment),
            SelectionCommands(),
            ViewCommands(environment: environment),
            ArrangementCommands(),
            GoCommands(environment: environment),
            CommandFinderCommands(environment: environment),
            TabCommands(environment: environment),
            TwoFoldersCommands(environment: environment),
            WorkspaceCommands(environment: environment),
            ServerCommands(environment: environment),
            CompareCommands(environment: environment),
            WindowCommands(environment: environment),
            AddressCommands(environment: environment),
            SearchCommands(environment: environment),
            ArchiveCommands(environment: environment),
            NavigationPaneCommands(environment: environment),
            TagCommands(environment: environment),
            ShareCommands(environment: environment),
            TrashCommands(environment: environment),
            DriveCommands(environment: environment),
            StorageCommands(),
            RuleCommands(),
            NetworkCommands(environment: environment),
            CloudCommands(environment: environment),
            ImageCommands(environment: environment),
            MediaCommands(environment: environment),
            ToolsCommands(environment: environment),
            LibraryCommands(environment: environment),
            HelpCommands(environment: environment),
            DebugCommands(environment: environment),
            ItemExtrasCommands(environment: environment),
            ViewExtrasCommands(environment: environment),
            SearchRefineCommands(environment: environment),
        ]
    }
}
