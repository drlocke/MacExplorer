import ExplorerCore
import ExplorerModel
import ExplorerSystem
import Foundation

/// Opening items (VIEW-195, NAV-102, TAB-027, TAB-032, DEV-184 … DEV-189, NAV-125, SRCH-026,
/// NAV-006, MAC-G005): Open, Open and Close Window, Open in New Tab / Window, Open With ▸,
/// Choose Another App…, App Store…, Quick Look, Preview Anyway, Open File Location / Show
/// Original, Show Package Contents and Show in Finder.
final class OpenCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    let commandIDs: [CommandID] = [
        .fileOpen, .fileOpenAndCloseWindow, .fileOpenInNewTab, .fileOpenInNewWindow, .fileOpenWith, .fileAlwaysOpenWith,
        .fileChooseAnotherApp, .fileFindAppInAppStore, .fileQuickLook, .fileQuickLookFullScreen, .filePreviewAnyway,
        .fileOpenFileLocation, .fileShowPackageContents, .fileShowInFinder,
    ]

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        baseState(for: command, in: context).withOptionAlternate(of: command, in: context)
    }

    /// The commands that read an item's contents, disabled for the names of a list-only folder
    /// (NAV-G026: the folder can be listed but its items cannot be opened or previewed).
    static let contentCommands: Set<CommandID> = [
        .fileOpen, .fileOpenAndCloseWindow, .fileOpenInNewTab, .fileOpenInNewWindow, .fileOpenWith, .fileAlwaysOpenWith, .fileChooseAnotherApp,
        .fileQuickLookFullScreen, .filePreviewAnyway,
    ]

    /// The items a context acts on that are not the tab's selection: the clicked item of a
    /// context menu or of an accessibility action when it is not selected (`CommandContext`
    /// targets it alone), if it is an item of the tab. Empty otherwise.
    static func unselectedQuickLookTargets(in context: CommandContext) -> [FileItem] {
        guard let tab = context.tab, let clicked = context.clickedItem, !tab.selection.isSelected(clicked.id),
              tab.contents.item(withID: clicked.id) != nil else { return [] }
        return [clicked]
    }

    /// Whether the targeted items are names listed in a list-only folder (NAV-G026).
    static func targetsListOnlyItems(_ context: CommandContext) -> Bool {
        guard let tab = context.tab, tab.directory?.isLimitedAccess == true, let folder = tab.folderURL?.commandPath else { return false }
        let items = context.items.isEmpty ? (tab.selection.selectedItems) : context.items
        return !items.isEmpty && items.allSatisfy { $0.url.parentFolder.commandPath == folder }
    }

    private func baseState(for command: CommandID, in context: CommandContext) -> CommandState {
        if Self.contentCommands.contains(command), Self.targetsListOnlyItems(context) { return .disabled }
        switch command {
        case .fileOpen:
            let enabled = !context.items.isEmpty || context.clickedLocation != nil
            return CommandState.enabledIf(enabled).titled(context.itemTitle(command))
        case .fileOpenAndCloseWindow:
            return .enabledIf(!context.items.isEmpty && context.window != nil)
        case .fileOpenInNewTab, .fileOpenInNewWindow:
            let gesture: OpenGesture = command == .fileOpenInNewTab ? .openInNewTab : .openInNewWindow
            let locations = targetLocations(gesture: gesture, in: context)
            // A multiple selection with files drops the item from the menu (TAB-027).
            if locations.isEmpty { return context.items.count > 1 && context.surface == .contextMenu ? .hidden : .disabled }
            if context.items.count > locations.count { return context.surface == .contextMenu ? .hidden : .disabled }
            let title = command == .fileOpenInNewTab ? context.itemTitle(command, count: locations.count) : nil
            return CommandState.enabledIf(true).titled(title)
        case .fileOpenWith, .fileAlwaysOpenWith, .fileChooseAnotherApp, .fileFindAppInAppStore:
            let files = openableFiles(in: context)
            // Folders have no Open With (CMD-201).
            if files.isEmpty { return context.items.isEmpty ? .disabled : .hidden }
            return .enabledIf(command != .fileChooseAnotherApp || context.app.dialogs != nil)
        case .fileQuickLook:
            guard let tab = context.tab, let preview = tab.window?.preview else { return .disabled }
            let visible = preview.isQuickLookVisible
            // NAV-G026: names of a list-only folder have no contents to show (closing still works).
            if !visible, Self.targetsListOnlyItems(context) { return .disabled }
            // An item acted on without being selected (a VoiceOver custom action, A11Y-G008; a
            // right-click that kept the selection) is previewed itself.
            let unselected = Self.unselectedQuickLookTargets(in: context)
            let count = unselected.isEmpty ? tab.selection.count : unselected.count
            var state = CommandState(isEnabled: visible || count > 0, checkState: visible ? .on : .off)
            if context.showsItemTitles, count > 0 {
                let first = unselected.first ?? tab.selection.selectedItems.first
                state.title = count > 1 ? .selection(.count(count)) : first.map { .selection(.name($0.displayName)) }
            }
            return state
        case .fileQuickLookFullScreen:
            guard let tab = context.tab, tab.window?.preview != nil else { return .disabled }
            return .enabledIf(!tab.selection.isEmpty || !Self.unselectedQuickLookTargets(in: context).isEmpty)
        case .filePreviewAnyway:
            guard let item = context.singleItem, !item.isFolderLike, context.window?.preview != nil else { return .disabled }
            return .enabledIf(QuickLookItemResolver.isWebFileType(item.url))
        case .fileOpenFileLocation:
            return fileLocationState(in: context)
        case .fileShowPackageContents:
            guard let item = context.singleItem else { return .disabled }
            return item.kind == .package ? .enabled : (context.surface == .contextMenu ? .hidden : .disabled)
        case .fileShowInFinder:
            if Self.mobileDevice(in: context) != nil { return .enabledIf(environment.finder != nil) }
            return .enabledIf(environment.finder != nil && (!context.fileItems.isEmpty || context.locationFolder != nil))
        default:
            return .disabled
        }
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        switch command {
        case .fileOpen:
            await open(in: context)
        case .fileOpenAndCloseWindow:
            let window = context.window
            await open(in: context)
            if let window, app.window(withID: window.id) != nil { app.closeWindow(window) }
        case .fileOpenInNewTab, .fileOpenInNewWindow:
            let gesture: OpenGesture = command == .fileOpenInNewTab ? .openInNewTab : .openInNewWindow
            let locations = targetLocations(gesture: gesture, in: context)
            guard !locations.isEmpty else { return .unavailable }
            let threshold = app.settings[AppSettings.Keys.filesConfirmOpeningMoreThan]
            if locations.count > threshold, let dialogs = app.dialogs {
                guard await dialogs.confirmOpeningMany(count: locations.count, verb: .open, anchor: context.dialogAnchor) else { return .cancelled }
            }
            for location in locations {
                let intent = app.openIntents.intent(for: location, gesture: gesture, surface: .itemList, modifiers: context.modifiers)
                await app.openIntents.perform(intent, in: context.tab)
            }
        case .fileOpenWith, .fileAlwaysOpenWith:
            guard case .url(let application)? = context.payload else { return .performed }
            await app.openIntents.open(openableFiles(in: context), withApplication: application, always: command == .fileAlwaysOpenWith,
                                       window: context.window)
        case .fileChooseAnotherApp:
            return await chooseApplication(for: openableFiles(in: context), in: context)
        case .fileFindAppInAppStore:
            let list = await app.services.applications.openWithList(for: openableFiles(in: context))
            guard let url = list.appStoreSearchURL else {
                context.report(CommandTexts.appStoreUnavailable, error: true)
                return .performed
            }
            _ = await app.services.applications.openWithDefaultHandler(url)
        case .fileQuickLook, .fileQuickLookFullScreen:
            guard let tab = context.tab else { return .unavailable }
            let unselected = Self.unselectedQuickLookTargets(in: context)
            if !unselected.isEmpty, !(tab.window?.preview?.isQuickLookVisible ?? false) || command == .fileQuickLookFullScreen {
                // Quick Look shows the tab's selection: the item acted on becomes it, as a
                // right-click selects it (A11Y-G008).
                tab.selection.setSelection(unselected.map(\.id), focus: unselected.first?.id)
            }
            return await app.quickLook.toggle(in: tab, fullScreen: command == .fileQuickLookFullScreen) ? .performed : .unavailable
        case .filePreviewAnyway:
            guard let item = context.singleItem else { return .unavailable }
            app.quickLook.allowPreview(of: item.url, in: context.window)
        case .fileOpenFileLocation:
            await openFileLocation(in: context)
        case .fileShowPackageContents:
            guard let item = context.singleItem, let tab = context.tab else { return .unavailable }
            await app.openIntents.showPackageContents(item, in: tab)
        case .fileShowInFinder:
            guard let finder = environment.finder else { return .unavailable }
            if let device = Self.mobileDevice(in: context) {
                // DEV-029: an iPhone's or iPad's app documents are reached through Finder.
                do throws(ExplorerError) {
                    try await finder.openFinder()
                    context.report(CommandTexts.chooseDeviceInFinder(device.name))
                } catch {
                    context.report(error)
                }
                return .performed
            }
            let urls = context.fileItems.isEmpty ? context.locationFolder.map { [$0] } ?? [] : context.fileItems.map(\.url)
            do throws(ExplorerError) {
                try await finder.showInFinder(urls)
            } catch {
                context.report(error)
            }
        default:
            return .unhandled
        }
        return .performed
    }

    // MARK: Open (VIEW-195, DEV-184, DEV-189)

    private func open(in context: CommandContext) async {
        let app = context.app
        if context.items.isEmpty, let location = context.clickedLocation {
            let intent = app.openIntents.intent(for: location, gesture: .primary, surface: .navigationPane, modifiers: context.modifiers)
            await app.openIntents.perform(intent, in: context.tab)
            return
        }
        // Items in the Trash open their Properties or Quick Look (`files.trash.doubleClick`).
        if context.isInTrash {
            if app.settings[AppSettings.Keys.filesTrashDoubleClick] == .quickLook, let tab = context.tab {
                _ = await app.quickLook.toggle(in: tab)
            } else {
                app.dialogs?.showProperties(PropertiesRequest(items: context.fileItems.map(\.url)))
            }
            return
        }
        var items = context.items
        let unassociated = await unassociatedFiles(in: items, context: context)
        items.removeAll { unassociated.contains($0.url) }
        if !items.isEmpty {
            await app.openIntents.open(items, gesture: .primary, surface: .itemList, modifiers: context.modifiers, in: context.tab)
        }
        for url in unassociated {
            await askForApplication(url, in: context)
        }
    }

    /// The plain files among `items` that have no default app (DEV-189); folders, packages,
    /// links, archives and disk images open inside MacExplorer.
    private func unassociatedFiles(in items: [FileItem], context: CommandContext) async -> Set<URL> {
        let files = items.compactMap { item -> URL? in
            guard case .openFiles(let urls) = context.app.openIntents.intent(for: item, gesture: .primary) else { return nil }
            return urls.first
        }
        guard !files.isEmpty, context.app.dialogs != nil else { return [] }
        return Set(await context.app.services.applications.openPlan(for: files).unassociated)
    }

    /// DEV-189: "There is no application set to open the document “X”." with Choose
    /// Application…, App Store… and Cancel.
    private func askForApplication(_ url: URL, in context: CommandContext) async {
        guard let dialogs = context.app.dialogs else { return }
        let name = FileNameCodec.displayName(of: url)
        let request = AlertRequest(
            message: CommandTexts.noApplicationMessage(name), informativeText: CommandTexts.noApplicationDetail,
            buttons: [AlertButton(id: "choose", title: CommandTexts.chooseApplicationButton, role: .default),
                      AlertButton(id: "appStore", title: CommandTexts.appStoreButton), .cancel],
            style: .warning
        )
        switch await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID {
        case "choose":
            _ = await chooseApplication(for: [url], in: context)
        case "appStore":
            let list = await context.app.services.applications.openWithList(for: [url])
            if let search = list.appStoreSearchURL { _ = await context.app.services.applications.openWithDefaultHandler(search) }
        default:
            break
        }
    }

    /// Choose Another App… (DEV-186, D-68): *Just Once* or *Always* (type-wide).
    private func chooseApplication(for urls: [URL], in context: CommandContext) async -> CommandResult {
        guard !urls.isEmpty, let dialogs = context.app.dialogs else { return .unavailable }
        let list = await context.app.services.applications.openWithList(for: urls)
        guard let result = await dialogs.chooseApplication(ChooseApplicationRequest(items: urls, list: list), anchor: context.dialogAnchor) else {
            return .cancelled
        }
        await context.app.openIntents.open(urls, withApplication: result.applicationURL, always: result.always, window: context.window)
        return .performed
    }

    // MARK: Targets

    /// The locations Open in New Tab / Window opens: the targeted folders (archives browsed as
    /// folders included), else the clicked node, segment or tile.
    private func targetLocations(gesture: OpenGesture, in context: CommandContext) -> [Location] {
        if context.items.isEmpty {
            if let location = context.clickedLocation { return [location] }
            if let tab = context.clickedTabID.flatMap(context.app.tab(withID:)) { return [tab.location] }
            return []
        }
        return context.items.compactMap { item in
            switch context.app.openIntents.intent(for: item, gesture: gesture) {
            case .newTab(let location, _, _), .newWindow(let location, _): location
            default: nil
            }
        }
    }

    /// The files Open With acts on (no folders).
    private func openableFiles(in context: CommandContext) -> [URL] {
        let files = context.fileItems.filter { !$0.isFolderLike && $0.archivePath == nil }
        return files.count == context.items.count ? files.map(\.url) : []
    }

    // MARK: Open File Location (NAV-125, SRCH-026)

    private func fileLocationState(in context: CommandContext) -> CommandState {
        if context.items.isEmpty {
            // A breadcrumb segment other than the current one: "Open Folder Location".
            guard let clicked = context.clickedLocation?.folderURL, let current = context.tab?.location,
                  !Location.folder(at: clicked).isSameLocation(as: current) else { return .disabled }
            return CommandState(title: .selection(.variant(.folderLocation)))
        }
        let files = context.fileItems.filter { $0.archivePath == nil }
        guard !files.isEmpty else { return .disabled }
        if diskImageVolume(in: context) != nil {
            // DEV-036: Show Disk Image on a mounted image reveals its image file.
            return CommandState(isEnabled: environment.drives != nil, title: .selection(.variant(.showDiskImage)))
        }
        if files.count == 1, let item = files.first, item.kind == .alias || item.kind == .symlink {
            return CommandState(isEnabled: item.linkTarget != nil, title: .selection(.variant(.showOriginal)))
        }
        let folder = context.tab?.folderURL?.commandPath
        let elsewhere = files.contains { $0.url.parentFolder.commandPath != folder }
        let title: CommandTitle? = files.allSatisfy(\.isFolderLike) ? .selection(.variant(.folderLocation)) : nil
        return CommandState(isEnabled: elsewhere, title: title)
    }

    /// The iPhone or iPad a device item or device node names (DEV-029): its app documents are
    /// only reachable in Finder, so Show in Finder opens Finder for it.
    static func mobileDevice(in context: CommandContext) -> CaptureDevice? {
        var id: DeviceID?
        if let item = context.clickedItem ?? context.singleItem, case .location(.device(let device, let innerPath))? = VirtualItems.target(of: item),
           innerPath.isEmpty {
            id = device
        } else if context.items.isEmpty, case .device(let device, let innerPath)? = context.clickedLocation, innerPath.isEmpty {
            id = device
        }
        guard let id, let device = context.app.devices.devices.first(where: { $0.id == id }) else { return nil }
        return device.kind == .iPhone || device.kind == .iPad ? device : nil
    }

    /// The mounted disk-image volume Show Disk Image acts on (DEV-036): the one targeted volume
    /// item when its volume is a disk image.
    private func diskImageVolume(in context: CommandContext) -> VolumeRecord? {
        guard let item = context.singleItem, item.kind == .volume, let volume = DriveCommands.singleVolume(in: context),
              volume.isDiskImage else { return nil }
        return volume
    }

    /// The items' folders: the first opens in the current tab with its items selected, the
    /// others in new tabs; ⌘ opens every folder in a new tab. An alias reveals its original; an
    /// original on an unmounted server is remounted first (PANE-155).
    private func openFileLocation(in context: CommandContext) async {
        if context.items.isEmpty, let clicked = context.clickedLocation?.folderURL {
            let parent = Location.folder(at: clicked.parentFolder)
            await navigate(to: parent, selecting: [ItemID(url: clicked)], newTab: context.modifiers.contains(.command), in: context)
            return
        }
        if let volume = diskImageVolume(in: context) {
            // DEV-036: the .dmg behind the volume, selected in its folder.
            guard let drives = environment.drives, let image = await drives.sourceImage(of: volume) else {
                context.report(CommandTexts.diskImageSourceMissing(VolumeNaming.displayName(for: volume)), error: true)
                return
            }
            await navigate(to: .folder(at: image.parentFolder), selecting: [ItemID(url: image)], newTab: context.modifiers.contains(.command), in: context)
            return
        }
        if context.fileItems.count == 1, let alias = context.fileItems.first, alias.kind == .alias, alias.archivePath == nil,
           case .connect = await context.app.services.links.openAction(for: alias) {
            await showOriginalAfterMounting(alias, in: context)
            return
        }
        var groups: [(folder: URL, items: [ItemID])] = []
        for item in context.fileItems where item.archivePath == nil {
            var target = item.url
            if item.kind == .alias || item.kind == .symlink, context.fileItems.count == 1, let original = item.linkTarget { target = original }
            let folder = target.parentFolder
            if let index = groups.firstIndex(where: { $0.folder.commandPath == folder.commandPath }) {
                groups[index].items.append(ItemID(url: target))
            } else {
                groups.append((folder, [ItemID(url: target)]))
            }
        }
        for (index, group) in groups.enumerated() {
            let newTab = index > 0 || context.modifiers.contains(.command)
            await navigate(to: .folder(at: group.folder), selecting: group.items, newTab: newTab, in: context)
        }
    }

    /// PANE-155: Show Original on an alias whose original lies on an unmounted server mounts the
    /// share (the system's authentication UI), then shows the original's folder with the original
    /// selected. A cancelled or failed mount leaves the tab where it is.
    private func showOriginalAfterMounting(_ alias: FileItem, in context: CommandContext) async {
        let target: URL
        do {
            target = try await context.app.services.links.resolveAliasForOpening(at: alias.url, allowsMounting: true)
        } catch {
            let explorerError = error.asExplorerError
            if explorerError.kind != .cancelled, explorerError.kind != .network(.userCancelled) { context.report(explorerError) }
            return
        }
        await navigate(to: .folder(at: target.parentFolder), selecting: [ItemID(url: target)], newTab: context.modifiers.contains(.command), in: context)
    }

    private func navigate(to location: Location, selecting ids: [ItemID], newTab: Bool, in context: CommandContext) async {
        let app = context.app
        if newTab, let window = context.window {
            window.openTab(at: location, activate: true, selecting: ids)
        } else if let tab = context.tab {
            await tab.navigate(to: location, selecting: ids, centering: true)
        } else {
            await app.openWindow(at: location, selecting: ids)
        }
    }
}
