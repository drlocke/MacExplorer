import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerStores
import ExplorerSystem
import Foundation

// Shared validation helpers of every handler (plan §4.5): the facts a command's enabled state is
// computed from are read the same way everywhere, so menus, the command bar, context menus and
// keys agree (CMD-019).

extension CommandState {
    /// Enabled when `condition` holds, else disabled.
    static func enabledIf(_ condition: Bool) -> CommandState {
        condition ? .enabled : .disabled
    }

    /// A state with a different title.
    func titled(_ title: CommandTitle?) -> CommandState {
        var copy = self
        copy.title = title
        return copy
    }

    /// A disabled state that explains itself when invoked by key (A11Y-G121) and in the command
    /// bar's tooltip.
    static func unavailable(_ message: String) -> CommandState {
        CommandState(isEnabled: false, toolTip: message, unavailableMessage: message)
    }
}

extension CommandState {
    /// The state with the Option alternate a ⌥-click runs on surfaces without their own
    /// alternate items (CMD-192): menus pair base and alternate items themselves, the command
    /// bar, the tab strip and the pane buttons run the alternate through ``alternate``.
    func withOptionAlternate(of command: CommandID, in context: CommandContext) -> CommandState {
        guard isEnabled, let alternate = context.optionAlternate(of: command) else { return self }
        var copy = self
        copy.alternate = alternate
        return copy
    }
}

extension CommandResult {
    /// `.performed` when a job was submitted, `.cancelled` when the user cancelled a question.
    static func submitted(_ id: UUID?) -> CommandResult {
        id == nil ? .cancelled : .performed
    }
}

extension CommandContext {
    // MARK: Items

    /// The items that exist on disk (virtual items such as Home tiles have no file).
    var fileItems: [FileItem] { items.filter { $0.kind != .virtual } }

    /// The one item the command acts on, `nil` for none or several.
    var singleItem: FileItem? { items.count == 1 ? items.first : nil }

    /// Whether every targeted item is a folder (folders, volumes, archives browsed as folders; packages count as files).
    var allItemsAreFolders: Bool {
        !items.isEmpty && items.allSatisfy { $0.isFolderLike && $0.kind != .package }
    }

    /// The folders among the items (packages excluded).
    var folderItems: [FileItem] { items.filter { $0.isFolderLike && $0.kind != .package } }

    /// Whether the items live inside a browsed archive (read-only entries).
    var itemsAreArchiveEntries: Bool { items.contains { $0.archivePath != nil } }

    /// Whether a targeted file lies on a read-only volume (a read-only disk image, a locked
    /// card; OPS-002, DEV-012): it can be copied out but not cut, moved, renamed or deleted.
    /// Folder tabs already know this from their capabilities; search results, libraries and Home
    /// list items of several volumes. Only the read-only volumes' mount points are compared, so
    /// a large selection costs nothing while no such volume is mounted.
    var itemsOnReadOnlyVolume: Bool {
        let readOnlyRoots = app.volumes.volumes.filter(\.isReadOnly).map { $0.mountPoint.commandPath }
        guard !readOnlyRoots.isEmpty else { return false }
        return items.contains { item in
            guard item.kind != .virtual, !VirtualItems.isVirtual(item), item.archivePath == nil else { return false }
            let path = item.url.commandPath
            return readOnlyRoots.contains { root in root == "/" || path == root || path.hasPrefix(root + "/") }
                && app.volumes.volume(containing: item.url)?.isReadOnly == true
        }
    }

    // MARK: Location

    /// Whether the tab shows search results.
    var isSearchResults: Bool {
        if case .search? = tab?.location { return true }
        return false
    }

    /// Whether the tab shows a disk space analysis (DEV-206).
    var isStoragePage: Bool { tab?.storageView != nil }

    /// Whether the tab shows a tag view.
    var isTagView: Bool {
        switch tab?.location {
        case .tag?, .allTags?: true
        default: false
        }
    }

    /// Whether the tab shows a fixed page without view settings (Home, Gallery, servers): the layout
    /// commands are disabled there (PANE-054).
    var isFixedPage: Bool {
        guard let tab else { return true }
        switch tab.location {
        case .home, .gallery, .servers: return true
        default: return tab.resolvedView.isFixedPage && tab.directory != nil
        }
    }

    /// The folder of the location the command acts in (clicked segment or node, else the tab's).
    var locationFolder: URL? { location?.folderURL }

    /// The folder new items go into, when the location accepts new items (VIEWS-G235: the tab's
    /// root folder even with a child row selected; the clicked folder of a folder target).
    var newItemFolder: URL? {
        if let clickedItem, clickedItem.isFolderLike, clickedItem.kind != .package,
           targetKind == .folder || targetKind == .navigationFolder {
            return clickedItem.url
        }
        guard capabilities.canCreateItems else { return nil }
        return capabilities.pasteDestination
    }

    /// The library root the tab shows while it has no default save location (DEV-112): pastes
    /// and new items there explain themselves (``explainMissingSaveLocation()``) instead of
    /// being disabled. `nil` for a clicked folder target and everywhere else.
    var libraryWithoutSaveLocation: Library? {
        guard targetKind != .folder, targetKind != .navigationFolder, case .library(let id)? = tab?.location,
              capabilities.canPaste, capabilities.pasteDestination == nil else { return nil }
        return app.stores.libraries.library(id)
    }

    /// DEV-112: "The library “X” has no default save location. Choose one in the library's
    /// properties." with [Library Properties…] (opens them) and [Cancel]; nothing is written.
    /// `nil` when the tab is no such library.
    func explainMissingSaveLocation() async -> CommandResult? {
        guard let library = libraryWithoutSaveLocation else { return nil }
        let message = LibraryLocationProvider.noSaveLocationMessage(libraryName: library.displayName)
        guard let dialogs = app.dialogs else {
            report(message, error: true)
            return .unavailable
        }
        let request = AlertRequest(message: message, buttons: [
            AlertButton(id: "properties", title: CommandTexts.libraryPropertiesButton, role: .default), .cancel,
        ], style: .warning)
        guard await dialogs.showAlert(request, anchor: dialogAnchor).buttonID == "properties" else { return .cancelled }
        dialogs.showProperties(PropertiesRequest(items: [], location: .library(library.id)))
        return .performed
    }

    /// The folder Open File Location, Up and friends treat as "the current folder".
    var currentFolderItem: FileItem? {
        guard let url = locationFolder else { return nil }
        return FileItem(url: url, displayName: app.displayName(ofFolder: url), kind: .folder)
    }

    // MARK: Surfaces

    /// Whether the surface shows full menu titles with names and counts (the menu bar; context
    /// menus get their counts from the dispatcher, the command bar keeps its short labels).
    var showsItemTitles: Bool { surface == .menuBar || surface == .dockMenu }

    /// The count-aware or name-aware title of a command for the menu bar ("Copy “a.txt”",
    /// "Copy 3 Items"), `nil` for other surfaces and single items without a name form.
    func itemTitle(_ command: CommandID, count: Int? = nil, name: String? = nil) -> CommandTitle? {
        guard showsItemTitles, let descriptor = CommandCatalog.descriptor(for: command) else { return nil }
        let count = count ?? itemCount
        if count > 1, descriptor.supports(.count(count)) { return .selection(.count(count)) }
        if count == 1, let name = name ?? singleItem?.displayName, descriptor.supports(.name(name)) { return .selection(.name(name)) }
        return nil
    }

    // MARK: Option alternates (CMD-192)

    /// The surfaces whose ⌥-clicks run a command's Option alternate.
    static let alternateSurfaces: Set<CommandSurface> = [.commandBar, .tabStrip, .navigationBar, .statusBar, .pane]

    /// The alternates beyond the menus' `[⌥]` pairs: ⌥-click on a tab's close button closes the
    /// other tabs (TAB-004).
    static let buttonAlternates: [CommandID: CommandID] = [.tabClose: .tabCloseOthers]

    /// The enabled Option alternate of `command` for a ⌥-click on this surface, if any.
    func optionAlternate(of command: CommandID) -> CommandID? {
        guard modifiers.contains(.option), Self.alternateSurfaces.contains(surface) else { return nil }
        let preset = app.settings[AppSettings.Keys.keyboardPreset]
        let alternate: CommandID?
        if let pair = ContextMenuLayout.optionAlternates[command], pair.presets.contains(preset), pair.condition == nil {
            alternate = pair.command
        } else {
            alternate = Self.buttonAlternates[command]
        }
        guard let alternate, app.dispatcher.state(of: alternate, in: self).isEnabled else { return nil }
        return alternate
    }

    // MARK: Feedback

    /// Reports a transient message in the status bar and to VoiceOver.
    func report(_ text: String, error: Bool = false) {
        app.feedback.report(text, category: error ? .feedback : .navigation, kind: error ? .error : .information, windowID: window?.id, beep: error)
    }

    /// Reports an error of a service with the alert sound.
    func report(_ error: any Error) {
        report(error.asExplorerError.message, error: true)
    }

    /// The origin of jobs that select their results and may start rename mode.
    func origin(renaming: Bool = false, selects: Bool = true) -> OperationOrigin {
        operationOrigin(selectsResults: selects, renamesResult: renaming)
    }
}

extension AppModel {
    /// Changes a setting (the model mirrors it within one run-loop turn).
    func set<Value>(_ value: Value, for key: SettingKey<Value>) {
        _ = stores.settings.set(value, for: key)
    }

    /// Waits until the model mirrors a setting written with ``set(_:for:)``, at most `timeout`
    /// (views that follow the setting update on the next main-actor turns).
    func settle<Value: Equatable>(_ key: SettingKey<Value>, at value: Value, timeout: Duration = .milliseconds(500)) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while settings[key] != value, clock.now < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }
        await Task.yield()
    }

    /// The window a command without a window acts on: the key window, else the frontmost.
    var targetWindow: WindowModel? { keyWindow ?? windows.first }
}

extension URL {
    /// The standardized POSIX path without a trailing slash (the model's comparison form).
    nonisolated var commandPath: String {
        Location.normalizedPath(standardizedFileURL.path(percentEncoded: false))
    }

    /// The parent folder as a directory URL.
    nonisolated var parentFolder: URL {
        URL(filePath: deletingLastPathComponent().commandPath, directoryHint: .isDirectory)
    }
}

extension Location {
    /// The folder location of a POSIX path (the form the model navigates to).
    nonisolated static func folder(at url: URL) -> Location {
        .folder(URL(filePath: url.commandPath, directoryHint: .isDirectory))
    }
}

/// Launch Services lookups of the handlers, performed off the main actor (they may block).
nonisolated enum InstalledApplications {
    /// The location of an installed app, `nil` when it is not installed.
    static func url(forBundleIdentifier bundleIdentifier: String) async -> URL? {
        await Task.detached { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) }.value
    }
}
