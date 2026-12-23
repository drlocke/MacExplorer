import ExplorerCore
import ExplorerFileSystem
import ExplorerOperations
import ExplorerSearch
import ExplorerSystem
import Foundation

/// How the user opened something (TAB-028, TAB-032, TAB-033).
public nonisolated enum OpenGesture: Hashable, Sendable {
    /// Double-click, a single click in single-click mode, ↩ (Finder preset), ⌘↓ or File ▸ Open.
    case primary
    /// A middle-click (`otherMouseUp`, button 2).
    case middleClick
    /// ⌘-click on a navigation-pane node, a breadcrumb segment, a Home tile or a tag, and
    /// ⌘-double-click in the item list (the middle-click substitute of Mac trackpads).
    case commandClick
    /// ⌥⌘-double-click: inverts the browse-folders choice (TAB-032).
    case optionCommandDoubleClick
    /// File ▸ Open in New Tab (`file.openInNewTab`, ⌘↩).
    case openInNewTab
    /// File ▸ Open in New Window (`file.openInNewWindow`, ⌥⌘↩).
    case openInNewWindow
}

/// Where the open gesture happened.
public nonisolated enum OpenSurface: Hashable, Sendable {
    /// The item list in every layout, Home, This Mac, search results (browse-folders applies).
    case itemList
    /// A navigation-pane node (always navigates the current tab, TAB-033).
    case navigationPane
    /// A breadcrumb segment.
    case breadcrumb
    /// A Home tile.
    case homeTile
    /// The address bar or Go to Folder.
    case addressBar
    /// A Go-menu command, Back/Forward/Up or a history menu.
    case goMenu
    /// A tag token or a tag node.
    case tag
}

/// What opening does (plan: `OpenIntent`).
public nonisolated enum OpenIntent: Hashable, Sendable {
    /// The current tab navigates (selecting items after loading).
    case navigate(Location, selecting: [ItemID])
    /// A new tab opens per `general.tabs.newTabPosition` (TAB-003); `activate` per D-32 and
    /// `general.tabs.openInBackground` (⇧ inverts).
    case newTab(Location, activate: Bool, selecting: [ItemID])
    /// A new window opens at the location.
    case newWindow(Location, selecting: [ItemID])
    /// Files open with their default apps (one request per app, DEV-184).
    case openFiles([URL])
    /// An application launches.
    case launch(URL)
    /// A disk image is mounted and opened (DEV-033).
    case mountDiskImage(URL)
    /// An entry of a browsed archive opens as a read-only, quarantined copy (DEV-080); apps and
    /// executables ask "Extract all files first?" before.
    case openArchiveEntry(archive: URL, entry: String)
    /// A Windows program (`.exe`, `.msi`, `.bat`) cannot run: "Windows apps can't run on
    /// macOS." with Open With… and OK (DEV-190).
    case windowsProgram(URL)
    /// An OpenSearch description (`.osdx`) adds a search connector (SRCH-094).
    case addSearchConnector(URL)
    /// An alias, symbolic link or internet shortcut resolves first (DEV-176 … DEV-181).
    case resolveLink(FileItem)
    /// Nothing happens (middle-click on a file, TAB-028).
    case ignore
}

/// Decides what opening an item or a location does (TAB-028, TAB-032, TAB-033, TAB-003,
/// NAV-006) and performs the intent.
///
/// - Folders from the item list follow `general.browseFolders` (same window, own window, own
///   tab); ⌥⌘-double-click inverts it. Navigation pane, breadcrumb, address bar and Go menu
///   always navigate the current tab.
/// - Middle-click and ⌘-click open folders in a new tab that becomes active unless
///   `general.tabs.openInBackground` is on; ⇧ at click time inverts. Tabs opened from the keyboard
///   or a menu always become active.
/// - Packages are items: apps launch, other packages open with their app (NAV-006); archives
///   browse like folders or open with Archive Utility (`files.archives.open`); disk images mount
///   (`files.diskImages.open`); aliases, links and shortcuts resolve through ``LinkOpening``.
public final class OpenIntentResolver {
    /// Mounts and opens a disk image (DEV-033: password and license sheets). The Commands
    /// package installs the implementation; the default opens the image with its default app.
    public var diskImageOpener: ((URL, CommandContext?) async -> Void)?

    private unowned let app: AppModel

    init(app: AppModel) {
        self.app = app
    }

    // MARK: Resolving

    /// The intent of opening an item.
    public func intent(for item: FileItem, gesture: OpenGesture, surface: OpenSurface = .itemList, modifiers: CommandModifiers = []) -> OpenIntent {
        if VirtualItems.isVirtual(item) {
            // Hosts, libraries, tags, devices and virtual pins navigate; mounting, URLs and device
            // files are performed by ``open(_:gesture:surface:modifiers:in:)``.
            if case .location(let location)? = VirtualItems.target(of: item) {
                return intent(for: location, gesture: gesture, surface: surface, modifiers: modifiers)
            }
            return .ignore
        }
        switch item.kind {
        case .folder, .volume:
            return intent(for: .folderLocation(item.url), gesture: gesture, surface: surface, modifiers: modifiers)
        case .alias, .symlink:
            return .resolveLink(item)
        case .package:
            guard gesture != .middleClick else { return .ignore }
            return item.url.pathExtension.lowercased() == "app" ? .launch(item.url) : .openFiles([item.url])
        case .archiveFolder:
            // An app bundle inside an archive is opened like an app, not browsed (DEV-080).
            if let entry = item.archivePath, Self.isProgramEntry(entry, item: item) {
                guard gesture != .middleClick, gesture != .commandClick else { return .ignore }
                return .openArchiveEntry(archive: item.url, entry: entry)
            }
            return intent(for: .archive(archiveURL: item.url, innerPath: item.archivePath ?? ""), gesture: gesture, surface: surface, modifiers: modifiers)
        case .archiveEntry:
            guard gesture != .middleClick, gesture != .commandClick, let entry = item.archivePath else { return .ignore }
            return .openArchiveEntry(archive: item.url, entry: entry)
        case .virtual:
            return .ignore
        case .file:
            break
        }
        let fileExtension = item.url.pathExtension.lowercased()
        if Self.linkExtensions.contains(fileExtension) { return .resolveLink(item) }
        if Self.diskImageExtensions.contains(fileExtension) {
            guard gesture != .middleClick else { return .ignore }
            return app.settings[AppSettings.Keys.filesDiskImagesOpen] == .mountAndOpen ? .mountDiskImage(item.url) : .openFiles([item.url])
        }
        if ArchiveFormat(fileName: item.name) != nil, app.settings[AppSettings.Keys.filesArchivesOpen] == .asFolder {
            return intent(for: .archive(archiveURL: item.url, innerPath: ""), gesture: gesture, surface: surface, modifiers: modifiers)
        }
        if gesture == .middleClick || gesture == .commandClick { return .ignore }
        if Self.windowsProgramExtensions.contains(fileExtension) { return .windowsProgram(item.url) }
        if fileExtension == Self.searchConnectorExtension { return .addSearchConnector(item.url) }
        return .openFiles([item.url])
    }

    /// The intent of opening a location (a folder, a node, a segment, a virtual tile).
    public func intent(for location: Location, gesture: OpenGesture, surface: OpenSurface = .itemList, modifiers: CommandModifiers = [],
                       selecting: [ItemID] = []) -> OpenIntent {
        switch gesture {
        case .middleClick, .commandClick:
            return .newTab(location, activate: activatesBackgroundGesture(modifiers), selecting: selecting)
        case .openInNewTab:
            return .newTab(location, activate: true, selecting: selecting)
        case .openInNewWindow:
            return .newWindow(location, selecting: selecting)
        case .primary, .optionCommandDoubleClick:
            guard surface == .itemList || surface == .homeTile else { return .navigate(location, selecting: selecting) }
            let choice = app.settings[AppSettings.Keys.generalBrowseFolders]
            if gesture == .optionCommandDoubleClick {
                return choice == .sameWindow ? .newWindow(location, selecting: selecting) : .navigate(location, selecting: selecting)
            }
            switch choice {
            case .sameWindow: return .navigate(location, selecting: selecting)
            case .newWindow: return .newWindow(location, selecting: selecting)
            case .newTab: return .newTab(location, activate: true, selecting: selecting)
            }
        }
    }

    /// Whether a middle-click or ⌘-click tab becomes active (D-32, TAB-003): yes unless
    /// `general.tabs.openInBackground` is on; ⇧ inverts.
    public func activatesBackgroundGesture(_ modifiers: CommandModifiers) -> Bool {
        let background = app.settings[AppSettings.Keys.generalTabsOpenInBackground]
        return modifiers.contains(.shift) ? background : !background
    }

    // MARK: Performing

    /// Opens items (the item list's double-click, ↩, File ▸ Open): folders per the intent,
    /// files grouped per app after the `files.confirmOpeningMoreThan` confirmation (D-68).
    public func open(_ items: [FileItem], gesture: OpenGesture = .primary, surface: OpenSurface = .itemList, modifiers: CommandModifiers = [],
                     in tab: TabModel?) async {
        guard !items.isEmpty else { return }
        // Virtual actions (mount a share, open a URL, a device file) and saved searches first.
        var remaining: [FileItem] = []
        for item in items where !(await performSpecialOpening(of: item, gesture: gesture, surface: surface, modifiers: modifiers, in: tab)) {
            remaining.append(item)
        }
        let items = remaining
        guard !items.isEmpty else { return }
        let intents = items.map { item in
            searchResultIntent(for: item, gesture: gesture, modifiers: modifiers, in: tab)
                ?? intent(for: item, gesture: gesture, surface: surface, modifiers: modifiers)
        }
        let files = intents.flatMap { intent -> [URL] in
            if case .openFiles(let urls) = intent { return urls }
            return []
        }
        let threshold = app.settings[AppSettings.Keys.filesConfirmOpeningMoreThan]
        let openCount = intents.filter { $0 != .ignore }.count
        if openCount > threshold, let dialogs = app.dialogs {
            guard await dialogs.confirmOpeningMany(count: openCount, verb: .open, anchor: .window(tab?.window?.id)) else { return }
        }
        // Cloud-only items (legacy `.icloud` stubs, DEV-074) download first.
        let downloads = Set(zip(items, intents).compactMap { item, intent -> URL? in
            guard case .openFiles = intent, item.kind == .file, item.cloudStatus == .cloudOnly, item.flags.contains(.dataless) else { return nil }
            return item.url
        })
        let local = files.filter { !downloads.contains($0) }
        if !local.isEmpty { await openFiles(local, window: tab?.window) }
        if !downloads.isEmpty { await downloadAndOpen(files.filter(downloads.contains), window: tab?.window) }
        var navigated = false
        for (item, intent) in zip(items, intents) {
            switch intent {
            case .openFiles, .ignore:
                continue
            case .navigate:
                // Several folders cannot all navigate one tab: the first navigates, the others open tabs (Windows).
                if navigated {
                    guard case .navigate(let location, let selecting) = intent else { continue }
                    await perform(.newTab(location, activate: false, selecting: selecting), in: tab, item: item)
                } else {
                    navigated = true
                    await perform(intent, in: tab, item: item)
                }
            default:
                await perform(intent, in: tab, item: item)
            }
        }
    }

    /// The intent of opening a search result found inside an archive (SRCH-017): the archive's
    /// folder view opens with the entry selected (in the tab, or a new tab with a middle-click).
    func searchResultIntent(for item: FileItem, gesture: OpenGesture, modifiers: CommandModifiers, in tab: TabModel?) -> OpenIntent? {
        // A folder found under the Data volume's path opens in its firmlinked form (NAV-008).
        if case .search? = tab?.location, item.kind == .folder || item.kind == .volume, !VirtualItems.isVirtual(item) {
            let facing = app.userFacingURL(item.url)
            guard facing.modelPath != item.url.modelPath else { return nil }
            return intent(for: .folderLocation(facing), gesture: gesture, surface: .itemList, modifiers: modifiers)
        }
        // Folders of a disk space analysis open inside it (DEV-206); Open in New Tab or Window and
        // Open Folder Location lead to the folder itself.
        if let view = tab?.storageView, view.mode == .folders, item.kind == .folder, !VirtualItems.isVirtual(item),
           gesture != .openInNewTab, gesture != .openInNewWindow {
            return intent(for: .storage(view.showing(item.url)), gesture: gesture, surface: .itemList, modifiers: modifiers)
        }
        guard case .search? = tab?.location, item.kind == .archiveEntry || item.kind == .archiveFolder, let entry = item.archivePath,
              !Self.isProgramEntry(entry, item: item) else { return nil }
        let parent = (entry as NSString).deletingLastPathComponent
        return intent(for: .archive(archiveURL: item.url, innerPath: parent), gesture: gesture, surface: .itemList, modifiers: modifiers,
                      selecting: [item.id])
    }

    /// Performs an intent.
    public func perform(_ intent: OpenIntent, in tab: TabModel?, item: FileItem? = nil) async {
        let window = tab?.window ?? app.keyWindow
        switch intent {
        case .navigate(let location, let selecting):
            let origin = tab?.location
            // The user may have gone somewhere else while a cloud-only archive was downloaded.
            guard await archiveIsReady(at: location, window: window), tab?.location == origin else { return }
            if let tab {
                await tab.navigate(to: location, selecting: selecting)
            } else {
                await app.openWindow(at: location, selecting: selecting)
            }
        case .newTab(let location, let activate, let selecting):
            guard await archiveIsReady(at: location, window: window) else { return }
            if let window {
                window.openTab(at: location, activate: activate, selecting: selecting)
            } else {
                await app.openWindow(at: location, selecting: selecting)
            }
        case .newWindow(let location, let selecting):
            guard await archiveIsReady(at: location, window: window) else { return }
            await app.openWindow(at: location, selecting: selecting)
        case .openFiles(let urls):
            await openFiles(urls, window: window)
        case .launch(let url):
            await openFiles([url], window: window)
        case .openArchiveEntry(let archive, let entry):
            if Self.isProgramEntry(entry, item: item), let dialogs = app.dialogs {
                // DEV-080: an app may need the other files of the archive.
                let response = await dialogs.showAlert(Self.extractAllFirstAlert, anchor: .window(window?.id))
                switch response.buttonID {
                case Self.extractAllButtonID:
                    let archiveItem = FileItem(url: archive, kind: .file)
                    let context = CommandContext(app: app, window: window, tab: tab, surface: .programmatic, items: [archiveItem])
                    _ = await app.dispatcher.perform(.archiveExtractAll, in: context)
                    return
                case Self.runAnywayButtonID:
                    break
                default:
                    return
                }
            }
            do {
                guard let copy = try await extractArchiveEntry(entry, of: archive, window: window) else { return }
                await openFiles([copy], window: window)
            } catch {
                app.feedback.report(error.asExplorerError.message, category: .feedback, kind: .error, windowID: window?.id, beep: true)
            }
        case .windowsProgram(let url):
            await explainWindowsProgram(url, window: window)
        case .addSearchConnector(let url):
            await addSearchConnector(from: url, window: window)
        case .mountDiskImage(let url):
            if let diskImageOpener {
                await diskImageOpener(url, tab.map { app.dispatcher.context(for: $0.window, surface: .programmatic) })
            } else {
                await openFiles([url], window: window)
            }
        case .resolveLink(let link):
            await app.links.open(link, in: tab)
        case .ignore:
            _ = item
        }
    }

    /// Extracts an archive entry to open it; an encrypted entry asks "Password needed" (DEV-085)
    /// until the password works or the user cancels (`nil`). A remembered password of the session
    /// is tried first; "Remember for this session" keeps the entered one in the jobs' password
    /// store, so extracting the archive later does not ask again.
    func extractArchiveEntry(_ entry: String, of archive: URL, window: WindowModel?) async throws -> URL? {
        let passwords = (app.services.jobs as? LiveJobFactory)?.passwords
        var password = passwords?.password(for: archive)
        while true {
            do {
                return try await app.services.quickLook.extractArchiveEntry(entry, of: archive, password: password)
            } catch {
                guard error.asExplorerError.kind == .archiveError(.wrongPassword), let dialogs = app.dialogs else { throw error }
                if password != nil { passwords?.forget(archive) }
                let name = FileNameCodec.display(fromPOSIX: (entry as NSString).lastPathComponent)
                let request = ArchivePasswordRequest(archive: archive, fileName: name, isRetry: password != nil)
                guard let answer = await dialogs.askArchivePassword(request, anchor: .window(window?.id)) else { return nil }
                passwords?.offer(answer.password, for: archive, rememberForSession: answer.remembersForSession)
                password = passwords?.password(for: archive) ?? answer.password
            }
        }
    }

    // MARK: Virtual items and saved searches

    /// Opens an item whose opening is not a plain intent: a share or mapped drive mounts first
    /// (DEV-043, DEV-052), a URL opens with its handler (System Settings, Printers & Scanners), a
    /// device file downloads and opens (DEV-028), a `.savedSearch` re-runs its search (SRCH-090).
    /// Returns whether the item was handled.
    public func performSpecialOpening(of item: FileItem, gesture: OpenGesture, surface: OpenSurface = .itemList, modifiers: CommandModifiers = [],
                                      in tab: TabModel?) async -> Bool {
        let window = tab?.window ?? app.keyWindow
        if VirtualItems.isVirtual(item) {
            switch VirtualItems.target(of: item) {
            case .mount(let url)?:
                guard let location = await mountAndLocate(url, window: window) else { return true }
                await perform(intent(for: location, gesture: gesture, surface: surface, modifiers: modifiers), in: tab)
                return true
            case .openURL(let url)?:
                guard gesture != .middleClick, gesture != .commandClick else { return true }
                _ = await app.services.applications.openWithDefaultHandler(url)
                return true
            case .deviceFile(let device, let path)?:
                guard gesture != .middleClick, gesture != .commandClick else { return true }
                do {
                    let folder = URL.temporaryDirectory.appending(components: "MacExplorer", "Devices", UUID().uuidString, directoryHint: .isDirectory) // posix-name: a generated UUID folder
                    let copy = try await app.devices.download(path, from: device, to: folder)
                    await openFiles([copy], window: window)
                } catch {
                    app.feedback.report(error.asExplorerError.message, category: .feedback, kind: .error, windowID: window?.id, beep: true)
                }
                return true
            case .disk(let bsdName)?:
                guard gesture != .middleClick, gesture != .commandClick else { return true }
                await openDisk(bsdName, item: item, in: tab)
                return true
            case .opticalDrive(let id)?:
                guard gesture != .middleClick, gesture != .commandClick else { return true }
                // Blank media opens the drive's burn folder (DEV-038); an empty drive has nothing
                // to show (DEV-040).
                if await app.burnFolders.open(driveID: id, in: tab, window: window) { return true }
                app.feedback.report(Self.emptyOpticalDriveText(name: item.displayName), category: .feedback, kind: .error, windowID: window?.id,
                                    beep: true)
                return true
            case .server?:
                let context = CommandContext(app: app, window: window, tab: tab, surface: .programmatic, clickedItem: item, items: [item])
                let inNewTab = gesture == .middleClick || gesture == .commandClick
                _ = await app.dispatcher.perform(inNewTab ? .serverOpenInNewTab : .serverOpen, in: context)
                return true
            case .location?, nil:
                return false
            }
        }
        if item.kind == .file, SavedSearchProvider.isSavedSearch(item.url) {
            do {
                let opening = try await app.savedSearches.opening(ofSavedSearchAt: item.url)
                await perform(intent(for: opening.location, gesture: gesture, surface: surface, modifiers: modifiers), in: tab)
            } catch {
                app.feedback.report(error.asExplorerError.message, category: .feedback, kind: .error, windowID: window?.id, beep: true)
            }
            return true
        }
        return false
    }

    // MARK: Disks without a mounted file system (DEV-005, DEV-011)

    /// How long opening a readable disk waits for its volume to mount before it gives up
    /// navigating (the mount itself continues).
    public static let diskMountTimeout: Duration = .seconds(15)

    /// Opens a disk that is present but not mounted: a readable disk mounts (`drive.mount`) and
    /// its volume opens; a locked encrypted volume asks to unlock (`drive.unlock`); a disk macOS
    /// cannot read shows "This disk isn't readable by macOS" with the detected format and
    /// Format… (`drive.format`), Eject (`drive.eject`) and Open Disk Utility
    /// (`tools.diskUtility`), like the content-unavailable view of DEV-011. macOS's own alert
    /// when such a disk is attached is not duplicated.
    public func openDisk(_ bsdName: String, item: FileItem, in tab: TabModel?) async {
        guard let disk = app.volumes.unmountedDisks.first(where: { $0.bsdName == bsdName }) else { return }
        let window = tab?.window ?? app.keyWindow
        let context = CommandContext(app: app, window: window, tab: tab, surface: .programmatic, clickedItem: item, items: [item])
        if disk.isLockedEncryptedVolume {
            _ = await app.dispatcher.perform(.driveUnlock, in: context)
            return
        }
        if disk.isUnreadable {
            guard let dialogs = app.dialogs else {
                app.feedback.report(UnreadableDiskTexts.title, category: .feedback, kind: .error, windowID: window?.id, beep: true)
                return
            }
            let response = await dialogs.showAlert(UnreadableDiskTexts.alert(for: disk), anchor: .window(window?.id))
            let command: CommandID? = switch response.buttonID {
            case UnreadableDiskTexts.formatButtonID: .driveFormat
            case UnreadableDiskTexts.ejectButtonID: .driveEject
            case UnreadableDiskTexts.diskUtilityButtonID: .toolsDiskUtility
            default: nil
            }
            if let command { _ = await app.dispatcher.perform(command, in: context) }
            return
        }
        guard disk.isMountable else { return }
        guard await app.dispatcher.perform(.driveMount, in: context) == .performed else { return }
        guard let volume = await waitForMountedVolume(of: disk) else { return }
        let location = Location.folderLocation(volume.mountPoint)
        if let tab { await tab.navigate(to: location) } else { await app.openWindow(at: location) }
    }

    /// The volume of `disk` once it is mounted, `nil` after ``diskMountTimeout``.
    private func waitForMountedVolume(of disk: UnmountedDisk) async -> VolumeRecord? {
        func mounted() -> VolumeRecord? {
            app.volumes.volumes.first { $0.bsdName == disk.bsdName || (disk.volumeName != nil && $0.name == disk.volumeName && $0.bsdName == nil) }
        }
        if let volume = mounted() { return volume }
        let deadline = ContinuousClock.now + Self.diskMountTimeout
        while ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(100))
            if Task.isCancelled { return nil }
            if let volume = mounted() { return volume }
        }
        return nil
    }

    /// Mounts a share URL with the system authentication UI and returns the folder it leads to
    /// (the mount point plus the path below the share); reports failures, `nil` when cancelled.
    public func mountAndLocate(_ url: URL, window: WindowModel?) async -> Location? {
        guard let mounter = app.services.networkMounter else { return nil }
        do {
            return .folderLocation(try await mounter.connect(to: url, usingDifferentCredentials: false).folder)
        } catch {
            let explorerError = error.asExplorerError
            if case .network(.userCancelled) = explorerError.kind { return nil }
            app.feedback.report(explorerError.message, category: .navigation, kind: .error, windowID: window?.id, beep: true)
            return nil
        }
    }

    /// Opens files with their default apps (one request per app, DEV-184); files without an app
    /// report the failure; opened files are recorded as recent (PANE-046).
    public func openFiles(_ urls: [URL], window: WindowModel?) async {
        guard !urls.isEmpty else { return }
        let applications = app.services.applications
        let plan = await applications.openPlan(for: urls)
        let failures = await applications.open(plan)
        let recent = app.stores.recentItems
        for url in urls where !plan.unassociated.contains(url) {
            await recent.recordFileOpened(url)
        }
        if let url = plan.unassociated.first {
            app.feedback.report(loc("open.noApplication \(FileNameCodec.displayName(of: url))"), category: .feedback, kind: .error,
                                windowID: window?.id, beep: true)
        }
        for failure in failures {
            app.feedback.report(failure.error.message, category: .feedback, kind: .error, windowID: window?.id, beep: true)
        }
    }

    /// Open With a specific app (Open With ▸, Choose Application…): *Always* makes the app the
    /// type-wide default first (D-68).
    public func open(_ urls: [URL], withApplication applicationURL: URL, always: Bool = false, window: WindowModel?) async {
        guard !urls.isEmpty else { return }
        do {
            if always {
                try await app.services.applications.openAlways(urls, with: applicationURL)
            } else {
                try await app.services.applications.open(urls, with: applicationURL)
            }
            for url in urls { await app.stores.recentItems.recordFileOpened(url) }
        } catch {
            app.feedback.report(error.asExplorerError.message, category: .feedback, kind: .error, windowID: window?.id, beep: true)
        }
    }

    /// Show Package Contents (NAV-006): the package is browsed like a folder.
    public func showPackageContents(_ item: FileItem, in tab: TabModel) async {
        guard item.kind == .package || item.isFolderLike else { return }
        await tab.navigate(to: .folderLocation(item.url))
    }

    /// The extensions of disk images: Mac images, raw images and Windows virtual disks (VHD,
    /// VHDX: the disk-image menu with Mount, disabled with a tooltip where macOS cannot mount
    /// them; CMD-282, DEV-034).
    public nonisolated static let diskImageExtensions: Set<String> = ["dmg", "iso", "sparseimage", "sparsebundle", "img", "cdr", "toast", "vhd", "vhdx"]
    /// The extensions of link files resolved before opening (internet shortcuts, Windows links).
    public nonisolated static let linkExtensions: Set<String> = ["webloc", "inetloc", "url", "lnk"]
    /// The extensions of Windows programs (DEV-190).
    public nonisolated static let windowsProgramExtensions: Set<String> = ["exe", "msi", "bat"]
    /// The extensions of archive entries that run (DEV-080): app bundles, scripts and tools.
    public nonisolated static let programExtensions: Set<String> = ["app", "command", "tool", "sh"]

    // MARK: Programs (DEV-080, DEV-190)

    /// Whether an archive entry is an app or an executable: an `.app` bundle, a script or tool, or
    /// a file with the executable bit.
    public nonisolated static func isProgramEntry(_ entry: String, item: FileItem?) -> Bool {
        let fileExtension = ((entry as NSString).lastPathComponent as NSString).pathExtension.lowercased()
        if programExtensions.contains(fileExtension) { return true }
        guard let item, item.kind == .archiveEntry || item.kind == .file else { return false }
        return item.flags.contains(.executable)
    }

    nonisolated static let extractAllButtonID = "extractAll"
    nonisolated static let runAnywayButtonID = "runAnyway"

    /// "This app might need other files in the archive. Extract all files first?" [Extract All]
    /// [Run Anyway] [Cancel] (DEV-080).
    nonisolated static var extractAllFirstAlert: AlertRequest {
        AlertRequest(message: ArchiveMessages.extractAllPrompt,
                     buttons: [AlertButton(id: extractAllButtonID, title: ArchiveMessages.extractAllButton, role: .default),
                               AlertButton(id: runAnywayButtonID, title: ArchiveMessages.runAnywayButton),
                               AlertButton(id: "cancel", title: ArchiveMessages.cancelButton, role: .cancel)],
                     style: .warning)
    }

    nonisolated static let openWithButtonID = "openWith"

    /// "Windows apps can't run on macOS." / „Windows-Apps können unter macOS nicht ausgeführt
    /// werden.“
    public nonisolated static var windowsProgramMessage: String { loc("open.windowsProgram") }

    /// The alert of a Windows program: [Open With…] [OK] (DEV-190).
    nonisolated static var windowsProgramAlert: AlertRequest {
        AlertRequest(message: windowsProgramMessage,
                     buttons: [.ok, AlertButton(id: openWithButtonID, title: loc("open.windowsProgram.openWith"))], style: .informational)
    }

    /// Explains that a Windows program cannot run; Open With… lets the user pick an app (an
    /// emulator or a text editor).
    private func explainWindowsProgram(_ url: URL, window: WindowModel?) async {
        guard let dialogs = app.dialogs else {
            app.feedback.report(Self.windowsProgramMessage, category: .feedback, kind: .error, windowID: window?.id, beep: true)
            return
        }
        let response = await dialogs.showAlert(Self.windowsProgramAlert, anchor: .window(window?.id))
        guard response.buttonID == Self.openWithButtonID else { return }
        let list = await app.services.applications.openWithList(for: [url])
        guard let choice = await dialogs.chooseApplication(ChooseApplicationRequest(items: [url], list: list), anchor: .window(window?.id)) else { return }
        await open([url], withApplication: choice.applicationURL, always: choice.always, window: window)
    }

    /// "There's no disc in “HL-DT-ST DVDRW”." (opening an empty optical drive, DEV-040).
    public nonisolated static func emptyOpticalDriveText(name: String) -> String { loc("open.opticalDrive.empty \(name)") }

    // MARK: Search connectors (SRCH-094)

    /// The extension of OpenSearch descriptions.
    public nonisolated static let searchConnectorExtension = "osdx"
    /// Descriptions larger than this are not OpenSearch descriptions.
    static let maximumDescriptionSize: Int64 = 1 << 20

    /// "Added the search connector “Example”. It's under Search Again In."
    public nonisolated static func searchConnectorAddedText(name: String) -> String { loc("open.searchConnector.added \(name)") }
    /// "“X” isn't a search connector MacExplorer can use."
    public nonisolated static func searchConnectorInvalidText(fileName: String) -> String { loc("open.searchConnector.invalid \(fileName)") }

    /// Adds the connector of an OpenSearch description: it appears under Search Again In with
    /// its short name; the network is used only when the user runs it.
    @discardableResult
    func addSearchConnector(from url: URL, window: WindowModel?) async -> SearchConnector? {
        let fileName = FileNameCodec.displayName(of: url)
        do {
            let data = try await app.services.fileSystem.readBytes(of: url, in: 0..<Self.maximumDescriptionSize)
            let connector = try OpenSearchProvider.connector(fromDescription: data)
            app.stores.searchConnectors.add(connector)
            app.feedback.report(Self.searchConnectorAddedText(name: connector.shortName), category: .feedback, windowID: window?.id)
            return connector
        } catch {
            let message = (error as? ExplorerError)?.message ?? Self.searchConnectorInvalidText(fileName: fileName)
            app.feedback.report(message, category: .feedback, kind: .error, windowID: window?.id, beep: true)
            return nil
        }
    }

    // MARK: Cloud-only files (DEV-074)

    /// How long opening a cloud-only file waits for its download before it gives up (the
    /// download itself continues).
    public static let downloadTimeout: Duration = .seconds(120)

    /// Requests the download of cloud-only files and opens each when its content arrived: a
    /// legacy `.icloud` stub has no file yet, so it opens once the real file exists (DEV-074).
    func downloadAndOpen(_ urls: [URL], window: WindowModel?) async {
        guard let cloud = app.services.cloud else {
            await openFiles(urls, window: window)
            return
        }
        var arrived: [URL] = []
        for url in urls {
            do {
                try await cloud.requestDownload(of: url)
            } catch {
                app.feedback.report(error.message, category: .feedback, kind: .error, windowID: window?.id, beep: true)
                continue
            }
            if await waitForContent(of: url) { arrived.append(url) }
        }
        await openFiles(arrived, window: window)
    }

    /// Downloads an archive that is only in the cloud before it opens as a folder: its entries
    /// are listed from its content, and listings never download (DEV-067). `false` when it did not
    /// arrive (the user was told); other locations are always ready.
    private func archiveIsReady(at location: Location, window: WindowModel?) async -> Bool {
        guard case .archive(let archive, _) = location, let cloud = app.services.cloud,
              let item = try? await app.services.fileSystem.item(at: archive), item.flags.contains(.dataless) else { return true }
        do {
            try await cloud.requestDownload(of: archive)
        } catch {
            app.feedback.report(error.message, category: .feedback, kind: .error, windowID: window?.id, beep: true)
            return false
        }
        if await waitForContent(of: archive, isDownloaded: true) { return true }
        let error = ExplorerError(.notDownloaded, url: archive, itemName: item.displayName)
        app.feedback.report(error.message, category: .feedback, kind: .error, windowID: window?.id, beep: true)
        return false
    }

    /// Waits until a file exists, with `isDownloaded` until its content is on this Mac too
    /// (bounded by ``downloadTimeout``).
    private func waitForContent(of url: URL, isDownloaded: Bool = false) async -> Bool {
        let fileSystem = app.services.fileSystem
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: Self.downloadTimeout)
        while clock.now < deadline {
            if let item = try? await fileSystem.item(at: url), !isDownloaded || !item.flags.contains(.dataless) { return true }
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return false }
        }
        return false
    }
}

/// The texts of a disk macOS cannot read (DEV-011).
public nonisolated enum UnreadableDiskTexts {
    /// The button identities of the alert.
    public static let formatButtonID = "format"
    public static let ejectButtonID = "eject"
    public static let diskUtilityButtonID = "diskUtility"

    /// "This disk isn't readable by macOS" / „Dieses Volume kann von macOS nicht gelesen werden“.
    public static var title: String { VolumeNaming.unreadableTitle }

    /// The detected format ("Windows partition (NTFS, ReFS or BitLocker)", "Linux file system"),
    /// `nil` when unknown.
    public static func detail(for disk: UnmountedDisk) -> String? {
        disk.unreadableFormat.flatMap(VolumeNaming.unreadableDetail)
    }

    /// The alert: the title, the disk's name and detected format, and Format… (↩), Eject,
    /// Open Disk Utility and Cancel.
    public static func alert(for disk: UnmountedDisk) -> AlertRequest {
        let name = VolumeNaming.displayName(for: disk)
        let informative = [loc("location.disk.unreadableName \(name)"), detail(for: disk)].compactMap { $0 }.joined(separator: "\n")
        return AlertRequest(message: title, informativeText: informative, buttons: [
            AlertButton(id: formatButtonID, title: CommandCatalog.title(of: .driveFormat), role: .default),
            AlertButton(id: ejectButtonID, title: CommandCatalog.title(of: .driveEject)),
            AlertButton(id: diskUtilityButtonID, title: CommandCatalog.title(of: .toolsDiskUtility)),
            .cancel,
        ], style: .warning)
    }
}
