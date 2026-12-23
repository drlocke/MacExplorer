import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// One bar of a location: a notice strip or a page header, above or below the items.
enum PageBar {
    /// A notice or footer strip.
    case info(InfoBarContent)
    /// A page header with an identity (computer, library, device).
    case header(PageHeaderContent)

    /// The identity.
    var id: String {
        switch self {
        case .info(let content): content.id
        case .header(let content): content.id
        }
    }
}

/// The bars a location shows around its items (DEV-042, DEVICES-G1, DEVICES-G8, SRCH-022,
/// SRCH-032, DEV-110, DEV-028), computed from the tab and the app models:
///
/// - Network: the Local Network banner while access is denied (dismissible, a click opens
///   Privacy & Security ▸ Local Network) and the Connect to Server… bar (§5.5);
/// - a computer: the DEVICES-G1 header with the connection status and Share Screen…, Remote
///   Desktop…, Connect As… or Disconnect;
/// - a library: its header with "Includes: N locations" (opens Library Properties);
/// - a camera or phone: its header with the read-only note and Import…;
/// - search results: the non-indexed notice (Spotlight Settings…, Don't Show Again) and the
///   skipped-folders footnote with Grant Full Disk Access…;
/// - the Trash: a footer per disconnected drive ([Show] lists its items read-only) and a row
///   per trash that cannot be read ([Properties]);
/// - a folder shown with Open as Administrator (Read-Only): "Shown with administrator rights.
///   Read-only." until it is listed as the user again (DEV-162).
@MainActor
final class PageBarsController {
    unowned let context: BrowserContext
    /// The bars above the items, in order.
    private(set) var topBars: [PageBar] = []
    /// The bars below the items, in order.
    private(set) var bottomBars: [PageBar] = []
    /// The views of the bars, by identity (reused while the identity stays).
    private(set) var views: [String: NSView] = [:]
    /// Bars the user dismissed in this tab (the Local Network banner).
    private(set) var dismissed: Set<String> = []
    /// Bars whose disclosure is open (the skipped folders of a search).
    private(set) var expanded: Set<String> = []
    /// The popover of a disconnected drive's items.
    private(set) var recordsPopover: TrashRecordsPopover?
    /// Called when the set or the sizes of the bars changed (the host lays out again).
    var onChange: (@MainActor () -> Void)?

    init(context: BrowserContext) {
        self.context = context
    }

    var tab: TabModel { context.tab }
    var app: AppModel { context.app }

    // MARK: Computing

    /// Recomputes the bars from the current state.
    func update() {
        topBars = computeTopBars().filter { !dismissed.contains($0.id) }
        bottomBars = computeBottomBars()
        syncViews()
        // Texts and buttons may change the heights even when the set of bars stays.
        onChange?()
    }

    /// Dismisses a bar for the rest of the tab's life.
    func dismiss(_ id: String) {
        dismissed.insert(id)
        update()
    }

    /// Opens or closes a bar's disclosure.
    func toggleDisclosure(_ id: String) {
        if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
        update()
    }

    /// The bars above the items.
    func computeTopBars() -> [PageBar] {
        switch tab.location {
        case .network:
            var bars: [PageBar] = []
            if let banner = localNetworkBanner() { bars.append(.info(banner)) }
            bars.append(.info(connectToServerBar()))
            return bars
        case .networkHost(let host):
            return [.header(hostHeader(host))]
        case .library(let id):
            return libraryHeader(id).map { [.header($0)] } ?? []
        case .device(let id, _):
            return deviceHeader(id).map { [.header($0)] } ?? []
        case .search:
            return searchNotice().map { [.info($0)] } ?? []
        case .tag:
            return tagCoverageNotice().map { [.info($0)] } ?? []
        case .folder:
            return administratorListingNotice().map { [.info($0)] } ?? []
        case .storage(let view):
            return [.header(storageHeader(view))]
        default:
            return []
        }
    }

    /// The bars below the items.
    func computeBottomBars() -> [PageBar] {
        switch tab.location {
        case .trash:
            guard !app.trash.needsFullDiskAccess else { return [] }
            return trashFooters().map(PageBar.info)
        case .search:
            return skippedFoldersFootnote().map { [.info($0)] } ?? []
        case .storage(let view):
            return storageFooters(view).map(PageBar.info)
        default:
            return []
        }
    }

    // MARK: Administrator listing (DEV-162)

    /// "Shown with administrator rights. Read-only." while the tab shows a folder listed with
    /// administrator rights; `nil` otherwise.
    func administratorListingNotice() -> InfoBarContent? {
        guard tab.isShowingAdministratorListing else { return nil }
        return InfoBarContent(id: "folder.administratorListing", style: .notice, symbolName: "lock.shield", text: NavigationTexts.administratorListingNotice)
    }

    // MARK: Network (DEV-042, §5.5)

    /// The Local Network banner (DEV-042), `nil` unless access is denied.
    func localNetworkBanner() -> InfoBarContent? {
        let access = app.network.access
        guard access == .denied else { return nil }
        let text = type(of: access).bannerText
        let services = app.services
        let open: @MainActor () -> Void = { Task { _ = await services.privacy.openPrivacySettings(for: .localNetwork) } }
        return InfoBarContent(id: "network.localNetwork", style: .warning, symbolName: "wifi.exclamationmark", text: text, textAction: open,
                              isDismissible: true, onDismiss: { [weak self] in self?.dismiss("network.localNetwork") })
    }

    /// The Connect to Server… bar of the Network page (§5.5).
    func connectToServerBar() -> InfoBarContent {
        let context = self.context
        let action = InfoBarAction(title: CommandCatalog.title(of: .networkConnectToServer), isEnabled: true) {
            context.sendPaneCommand(.networkConnectToServer)
        }
        return InfoBarContent(id: "network.connectToServer", style: .plain, symbolName: "server.rack", text: loc("network.bar.connectToServer"),
                              actions: [action])
    }

    /// The computer header (DEVICES-G1).
    func hostHeader(_ host: NetworkHost) -> PageHeaderContent {
        let network = app.network
        let discovered = network.host(for: host)
        let status = network.connectionStatus(of: host)
        let location = Location.networkHost(host)
        let context = self.context
        let name = discovered?.name ?? host.name
        var actions: [InfoBarAction] = []
        if discovered?.capabilities.screenSharing ?? host.serviceTypes.contains("_rfb._tcp") {
            actions.append(InfoBarAction(title: CommandCatalog.title(of: .networkShareScreen), accessibilityLabel: loc("network.header.shareScreen \(name)"),
                                         isEnabled: context.isPaneCommandEnabled(.networkShareScreen, clickedLocation: location)) {
                context.sendPaneCommand(.networkShareScreen, clickedLocation: location)
            })
        }
        if discovered.map({ $0.capabilities.rdp == .capable || $0.isWindows }) ?? false {
            actions.append(InfoBarAction(title: CommandCatalog.title(of: .networkRemoteDesktop), accessibilityLabel: loc("network.header.remoteDesktop \(name)"),
                                         isEnabled: context.isPaneCommandEnabled(.networkRemoteDesktop, clickedLocation: location)) {
                context.sendPaneCommand(.networkRemoteDesktop, clickedLocation: location)
            })
        }
        let statusType = type(of: status)
        if status.offersConnectAs {
            actions.append(InfoBarAction(title: statusType.connectAsTitle, accessibilityLabel: statusType.connectAsAccessibilityLabel(host: name),
                                         isEnabled: context.isPaneCommandEnabled(.networkConnectAs, clickedLocation: location)) {
                context.sendPaneCommand(.networkConnectAs, clickedLocation: location)
            })
        } else {
            actions.append(InfoBarAction(title: statusType.disconnectTitle, accessibilityLabel: statusType.disconnectAccessibilityLabel(host: name),
                                         isEnabled: context.isPaneCommandEnabled(.networkDisconnect, clickedLocation: location)) {
                context.sendPaneCommand(.networkDisconnect, clickedLocation: location)
            })
        }
        return PageHeaderContent(id: "network.host." + host.name.lowercased(), symbolName: discovered?.symbolName ?? "desktopcomputer", title: name,
                                 subtitle: status.localizedDescription, actions: actions)
    }

    // MARK: Libraries (DEV-110) and devices (DEV-028)

    /// The header of a library: its name and "Includes: N locations" (Library Properties).
    func libraryHeader(_ id: LibraryID) -> PageHeaderContent? {
        guard let library = app.stores.libraries.library(id) else { return nil }
        let count = library.locations.count
        let context = self.context
        let location = Location.library(id)
        let link = InfoBarAction(title: loc("library.header.includes \(count)"), isLink: true,
                                 isEnabled: context.isPaneCommandEnabled(.toolsManageLibrary, clickedLocation: location)) {
            context.sendPaneCommand(.toolsManageLibrary, clickedLocation: location)
        }
        return PageHeaderContent(id: "library." + id.rawValue, symbolName: library.symbolName, title: library.displayName, subtitle: nil, link: link,
                                 accessibilityLabel: library.displayName + ", " + loc("library.header.includes \(count)")) // lint:allow VoiceOver label: the name, then the complete count phrase
    }

    /// The header of a camera or phone: the read-only note (or the trust prompt) and Import….
    func deviceHeader(_ id: DeviceID) -> PageHeaderContent? {
        guard let device = app.devices.devices.first(where: { $0.id == id }) else { return nil }
        let context = self.context
        let location = tab.location
        let subtitle = device.needsTrust ? loc("device.header.needsTrust") : loc("device.header.readOnly")
        let importAction = InfoBarAction(title: CommandCatalog.title(of: .driveImportPictures), accessibilityLabel: loc("device.header.import \(device.displayName)"),
                                         isEnabled: !device.needsTrust && context.isPaneCommandEnabled(.driveImportPictures, clickedLocation: location)) {
            context.sendPaneCommand(.driveImportPictures, clickedLocation: location)
        }
        return PageHeaderContent(id: "device." + id.rawValue, symbolName: device.symbolName, title: device.displayName, subtitle: subtitle,
                                 actions: [importAction])
    }

    // MARK: Search (SRCH-022, SRCH-032)

    /// The non-indexed notice of a settled search (SRCH-022).
    func searchNotice() -> InfoBarContent? {
        let settings = app.settings
        guard settings[AppSettings.Keys.searchNonIndexedNotice], !settings[AppSettings.Keys.searchBypassIndex],
              let roots = tab.search.run?.summary?.nonIndexedRoots, !roots.isEmpty else { return nil }
        let home = app.homeDirectory.path(percentEncoded: false)
        let paths = roots.map { PathText.abbreviated($0.path(percentEncoded: false), home: home) }.joined(separator: ", ")
        let stores = app.stores
        let applications = app.services.applications
        let spotlight = InfoBarAction(title: loc("search.notice.spotlightSettings")) {
            guard let url = URL(string: Self.spotlightSettingsURL) else { return }
            Task { _ = await applications.openWithDefaultHandler(url) }
        }
        let never = InfoBarAction(title: loc("search.notice.dontShowAgain")) {
            _ = stores.settings.set(false, for: AppSettings.Keys.searchNonIndexedNotice)
        }
        let actions = [spotlight] + (turnOnIndexingAction(roots: roots).map { [$0] } ?? []) + [never]
        return InfoBarContent(id: "search.nonIndexed", style: .notice, symbolName: "tortoise", text: loc("search.notice.nonIndexed \(paths)"),
                              actions: actions)
    }

    /// "Turn On Indexing for This Volume…" of the non-indexed notice (SRCH-022, SRCH-102): the
    /// `search.changeIndexedLocations` command with the first searched folder whose volume can
    /// be indexed (a local volume with indexing off; the command hides itself for network
    /// shares, read-only media and indexed volumes). The command asks before it runs `mdutil`
    /// with administrator rights.
    func turnOnIndexingAction(roots: [URL]) -> InfoBarAction? {
        let dispatcher = app.dispatcher
        for root in roots {
            let payload = CommandPayload.url(root)
            let state = dispatcher.state(of: .searchChangeIndexedLocations, in: context.paneContext(.searchChangeIndexedLocations, payload: payload))
            guard !state.isHidden else { continue }
            let context = self.context
            return InfoBarAction(title: loc("search.notice.turnOnIndexing"), toolTip: state.toolTip, isEnabled: state.isEnabled) {
                context.sendPaneCommand(.searchChangeIndexedLocations, payload: payload)
            }
        }
        return nil
    }

    /// System Settings ▸ Spotlight.
    static let spotlightSettingsURL = "x-apple.systempreferences:com.apple.Spotlight-Settings.extension"

    /// The tag view's banner while mounted local drives are not indexed (SEARCH-G015): "Tagged
    /// items on drives Spotlight doesn't index aren't shown: USB." with Scan These Drives (slower)
    /// and Don't Show Again (`search.nonIndexedNotice`); gone once the drives are scanned.
    func tagCoverageNotice() -> InfoBarContent? {
        guard app.settings[AppSettings.Keys.searchNonIndexedNotice], let text = context.tagCoverage?.bannerText else { return nil }
        let tab = self.tab
        let host = context.host
        let stores = app.stores
        let scan = InfoBarAction(title: TagViewCoverage.scanDrivesTitle) {
            Task {
                await tab.scanUnindexedDrivesForTag()
                host?.refreshTagCoverage()
            }
        }
        let never = InfoBarAction(title: loc("search.notice.dontShowAgain")) {
            _ = stores.settings.set(false, for: AppSettings.Keys.searchNonIndexedNotice)
        }
        return InfoBarContent(id: "tag.unindexedDrives", style: .notice, symbolName: "exclamationmark.magnifyingglass", text: text, actions: [scan, never])
    }

    /// "Some folders couldn't be searched." with Grant Full Disk Access… (SRCH-032); its
    /// disclosure lists the skipped folders and archives with the reasons.
    func skippedFoldersFootnote() -> InfoBarContent? {
        guard let summary = tab.search.run?.summary, let message = summary.skippedFoldersMessage ?? summary.skippedArchivesMessage else { return nil }
        let id = "search.skipped"
        let isOpen = expanded.contains(id)
        var actions = [InfoBarAction(title: isOpen ? loc("search.skipped.hideList") : loc("search.skipped.showList"), isLink: true) { [weak self] in
            self?.toggleDisclosure(id)
        }]
        if let title = summary.grantFullDiskAccessTitle {
            let services = app.services
            actions.append(InfoBarAction(title: title) {
                Task { _ = await services.privacy.openPrivacySettings(for: .fullDiskAccess) }
            })
        }
        let home = app.homeDirectory.path(percentEncoded: false)
        var lines = summary.skippedFolders.map { folder in
            loc("search.skipped.line \(PathText.abbreviated(folder.url.path(percentEncoded: false), home: home)) \(folder.reason.localizedDescription)")
        }
        lines += summary.skippedArchives.map { archive in
            loc("search.skipped.line \(PathText.abbreviated(archive.url.path(percentEncoded: false), home: home)) \(archive.reason.localizedDescription)")
        }
        return InfoBarContent(id: id, style: .plain, symbolName: SymbolCatalog.Glyph.warning.name, text: message,
                              detail: isOpen && !lines.isEmpty ? lines.joined(separator: "\n") : nil, actions: actions)
    }

    // MARK: Trash (DEVICES-G8)

    /// A footer per disconnected drive and a row per unreadable trash.
    func trashFooters() -> [InfoBarContent] {
        let trash = app.trash
        var bars: [InfoBarContent] = []
        for volume in trash.disconnectedVolumes {
            let show = InfoBarAction(title: loc("trash.footer.show"), accessibilityLabel: loc("trash.footer.show.a11y \(volume.volumeName)")) { [weak self] in
                self?.showRecords(of: volume)
            }
            bars.append(InfoBarContent(id: "trash.disconnected." + volume.volumeUUID, style: .plain, symbolName: "externaldrive.badge.xmark",
                                       text: volume.note, actions: [show]))
        }
        for name in trash.unreadableVolumeNames {
            let volume = app.volumes.volumes.first { $0.name == name }
            let dialogs = app.dialogs
            let properties = InfoBarAction(title: CommandCatalog.title(of: .fileProperties), isEnabled: volume != nil && dialogs != nil) {
                guard let volume else { return }
                dialogs?.showProperties(PropertiesRequest(items: [volume.mountPoint]))
            }
            bars.append(InfoBarContent(id: "trash.unreadable." + name, style: .plain, symbolName: SymbolCatalog.Glyph.warning.name,
                                       text: loc("trash.footer.unreadable \(name)"), actions: [properties]))
        }
        return bars
    }

    /// Shows the dimmed read-only list of a disconnected drive's items.
    func showRecords(of volume: DisconnectedTrashVolume) {
        guard let view = views["trash.disconnected." + volume.volumeUUID] else { return }
        recordsPopover?.close()
        let popover = TrashRecordsPopover(volume: volume, context: context)
        recordsPopover = popover
        popover.show(relativeTo: view.bounds, of: view)
    }

    // MARK: Views

    private func syncViews() {
        let palette = Theme.Palette(increasesTextContrast: context.environment.accessibility.increasesTextContrast,
                                    increasesContrast: context.environment.accessibility.increasesContrast)
        let typography = context.environment.typography
        var kept: [String: NSView] = [:]
        for bar in topBars + bottomBars {
            switch bar {
            case .info(let content):
                let view = views[content.id] as? InfoBarView ?? InfoBarView(content: content)
                view.typography = typography
                view.apply(content)
                view.apply(palette: palette)
                view.setAccessibilityIdentifier("page.bar." + content.id)
                kept[content.id] = view
            case .header(let content):
                let view = views[content.id] as? PageHeaderView ?? PageHeaderView(content: content)
                view.typography = typography
                view.apply(content)
                view.apply(palette: palette)
                view.setAccessibilityIdentifier("page.header")
                kept[content.id] = view
            }
        }
        for (id, view) in views where kept[id] == nil { view.removeFromSuperview() }
        views = kept
    }

    /// The views above the items, in order.
    var topViews: [NSView] { topBars.compactMap { views[$0.id] } }
    /// The views below the items, in order.
    var bottomViews: [NSView] { bottomBars.compactMap { views[$0.id] } }

    /// The height a bar view needs at a width.
    static func height(of view: NSView, width: CGFloat) -> CGFloat {
        switch view {
        case let bar as InfoBarView: bar.preferredHeight(forWidth: width)
        case let header as PageHeaderView: header.preferredHeight(forWidth: width)
        default: view.fittingSize.height
        }
    }
}
