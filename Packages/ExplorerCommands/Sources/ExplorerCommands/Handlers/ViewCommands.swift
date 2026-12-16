import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerStores
import Foundation

/// The `view.*` commands (VIEW-001 … VIEW-203, PANE-001, PANE-069, PANE-081, PANE-100,
/// A11Y-G081, VIEWS-G231, VIEWS-G248, VIEWS-G249): the eight layouts, Compact View, zoom, text
/// size, the panes and their widths, the Show ▸ toggles, Hide Selected Items, Refresh and Stop,
/// the command bar, status bar and tab bar, the Filter menu, the folder view records and the
/// Details expansion.
///
/// Layouts, zoom and folder views change the per-folder view settings (VIEW-076, every tab on
/// the folder follows); the Show toggles and panes are global settings (every window updates).
final class ViewCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    /// The layout of each layout command (⌃⇧1 … ⌃⇧8).
    static let layouts: [CommandID: ViewLayout] = Dictionary(uniqueKeysWithValues: ViewLayout.allCases.map { (NavigationAnnouncements.layoutCommand($0), $0) })

    /// The global Bool setting behind each toggle.
    static let settingToggles: [CommandID: SettingKey<Bool>] = [
        .viewCompact: AppSettings.Keys.viewCompactView,
        .viewNavigationPane: AppSettings.Keys.uiNavigationPaneVisible,
        .viewStatusBar: AppSettings.Keys.viewShowStatusBar,
        .viewCommandBar: AppSettings.Keys.uiCommandBarVisible,
        .viewAlwaysShowTabBar: AppSettings.Keys.generalTabsAlwaysShowTabBar,
        .viewItemCheckBoxes: AppSettings.Keys.viewItemCheckBoxes,
        .viewFileNameExtensions: AppSettings.Keys.viewShowFileNameExtensions,
        .viewHiddenItems: AppSettings.Keys.viewShowHiddenItems,
        .viewStatusBarFreeSpace: AppSettings.Keys.viewStatusBarFreeSpace,
        .viewStatusBarZoomSlider: AppSettings.Keys.viewStatusBarIconSizeSlider,
        .viewViewOptions: AppSettings.Keys.uiViewOptionsPanelOpen,
    ]

    /// The toggles that follow Finder's preferences while
    /// `integrations.finder.useFinderVisibilitySettings` is on (VIEW-212).
    static let finderMirroredToggles: Set<CommandID> = [.viewHiddenItems, .viewFileNameExtensions]

    /// The width step of the pane width commands (PANE-001, A11Y-G040 K20).
    static let paneWidthStep = 20.0
    /// The navigation pane width range (B.3.2; the default 220 pt is `ui.navigationPane.width`).
    static let navigationPaneWidths: ClosedRange<Double> = 150...480
    /// The details pane width range (default 300 pt, `ui.detailsPane.width`).
    static let detailsPaneWidths: ClosedRange<Double> = 220...600
    /// The preview pane width range (default 360 pt, `ui.previewPane.width`).
    static let previewPaneWidths: ClosedRange<Double> = 220...900

    var commandIDs: [CommandID] {
        [.viewLayoutMenu] + ViewLayout.allCases.map(NavigationAnnouncements.layoutCommand) + Array(Self.settingToggles.keys).sorted() + [
            .viewZoomIn, .viewZoomOut, .viewZoomActualSize, .viewTextSizeMenu, .viewTextBigger, .viewTextSmaller, .viewTextDefault,
            .viewShowMenu, .viewDetailsPane, .viewPreviewPane, .viewNavigationPaneWider, .viewNavigationPaneNarrower, .viewSidePaneWider,
            .viewSidePaneNarrower, .viewProtectedSystemFiles, .viewHideSelected, .viewRefresh, .viewStop, .viewCustomizeCommandBar,
            .viewFilterMenu, .viewClearFilters, .viewFolderViewMenu, .viewAlwaysOpenInThisView, .viewOptimizeFolderFor, .viewApplyToFolders,
            .viewApplyToSubfolders, .viewResetFolder, .viewResetAllFolders, .viewExpandFolder, .viewCollapseFolder, .viewCollapseAllFolders,
            .viewSeeMore,
        ]
    }

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        let app = context.app
        if let layout = Self.layouts[command] {
            guard let tab = context.tab, !context.isFixedPage else { return .disabled }
            return .toggle(tab.viewSettings.checkedLayout == layout)
        }
        if let key = Self.settingToggles[command] {
            let isOn = app.settings[key]
            if command == .viewViewOptions { return CommandState(title: isOn ? .selection(.variant(.alternate)) : nil) }
            if Self.finderMirroredToggles.contains(command), app.stores.settings.finderMirroredKeys.contains(key.name) {
                // VIEW-212: Finder's preference decides; a write would be overridden by the
                // mirror, so the toggle is disabled with the Settings footnote.
                let footnote = SettingsStore.finderMirrorFootnote
                return CommandState(isEnabled: false, checkState: isOn ? .on : .off, toolTip: footnote, unavailableMessage: footnote)
            }
            return .toggle(isOn)
        }
        switch command {
        case .viewLayoutMenu:
            return .enabledIf(context.tab != nil && !context.isFixedPage)
        case .viewShowMenu, .viewSeeMore:
            return .enabled
        case .viewZoomIn, .viewZoomOut:
            guard let tab = context.tab, !context.isFixedPage else { return .disabled }
            let settings = tab.viewSettings
            return .enabledIf(ViewSettings.zoom(from: settings.layout, iconSize: settings.iconSize, zoomIn: command == .viewZoomIn) != nil)
        case .viewZoomActualSize:
            guard let tab = context.tab, !context.isFixedPage else { return .disabled }
            let settings = tab.viewSettings
            guard let size = ViewSettings.actualSize(for: settings.layout, iconSize: settings.iconSize) else { return .disabled }
            return .enabledIf(size != settings.iconSize)
        case .viewTextSizeMenu:
            return .enabledIf(environment.textScale != nil)
        case .viewTextBigger:
            return .enabledIf(environment.textScale?.canIncrease ?? false)
        case .viewTextSmaller:
            return .enabledIf(environment.textScale?.canDecrease ?? false)
        case .viewTextDefault:
            return .enabledIf(!(environment.textScale?.followsSystem ?? true))
        case .viewDetailsPane:
            return .toggle(app.settings[AppSettings.Keys.uiRightPane] == .details)
        case .viewPreviewPane:
            return .toggle(app.settings[AppSettings.Keys.uiRightPane] == .preview)
        case .viewNavigationPaneWider, .viewNavigationPaneNarrower:
            guard let window = context.window, app.settings[AppSettings.Keys.uiNavigationPaneVisible] else { return .disabled }
            let width = window.navigationPaneWidth ?? app.settings[AppSettings.Keys.uiNavigationPaneWidth]
            let range = Self.navigationPaneWidths
            return .enabledIf(command == .viewNavigationPaneWider ? width < range.upperBound : width > range.lowerBound)
        case .viewSidePaneWider, .viewSidePaneNarrower:
            return sidePaneState(command, in: context)
        case .viewProtectedSystemFiles:
            return .toggle(!app.settings[AppSettings.Keys.viewHideProtectedSystemFiles])
        case .viewHideSelected:
            let items = context.fileItems.filter { $0.archivePath == nil }
            guard !items.isEmpty, items.count == context.items.count, !context.isInTrash else { return .disabled }
            let allHidden = items.allSatisfy(\.isHidden)
            return CommandState(checkState: allHidden ? .on : .off, title: allHidden ? .selection(.variant(.alternate)) : nil)
        case .viewRefresh:
            return .enabledIf(context.tab != nil)
        case .viewStop:
            guard let tab = context.tab else { return .disabled }
            let loading = tab.isNavigating || (tab.directory?.loadState.isLoading ?? false) || tab.search.isRunning
            return .enabledIf(loading)
        case .viewCustomizeCommandBar:
            return .enabledIf(app.dialogs != nil)
        case .viewFilterMenu:
            return .enabledIf(context.capabilities.supportsFilters)
        case .viewClearFilters:
            return .enabledIf(context.tab?.contents.settings.isFiltered ?? false)
        case .viewApplyToFolders:
            return applyToFoldersState(in: context)
        case .viewFolderViewMenu, .viewOptimizeFolderFor, .viewResetFolder:
            return .enabledIf(folderViewContext(in: context) != nil)
        case .viewAlwaysOpenInThisView:
            guard folderViewContext(in: context) != nil, let tab = context.tab else { return .disabled }
            return .toggle(tab.resolvedView.settings.pinned)
        case .viewApplyToSubfolders:
            return .enabledIf(folderViewContext(in: context)?.key != nil && app.dialogs != nil)
        case .viewResetAllFolders:
            return .enabledIf(app.dialogs != nil)
        case .viewExpandFolder, .viewCollapseFolder, .viewCollapseAllFolders:
            return expansionState(command, in: context)
        default:
            return .disabled
        }
    }

    private func sidePaneState(_ command: CommandID, in context: CommandContext) -> CommandState {
        let app = context.app
        let pane = app.settings[AppSettings.Keys.uiRightPane]
        guard let window = context.window, pane != .none else { return .disabled }
        let range = pane == .preview ? Self.previewPaneWidths : Self.detailsPaneWidths
        let width = window.rightPaneWidth ?? app.settings[pane == .preview ? AppSettings.Keys.uiPreviewPaneWidth : AppSettings.Keys.uiDetailsPaneWidth]
        let isEnabled = command == .viewSidePaneWider ? width < range.upperBound : width > range.lowerBound
        return CommandState(isEnabled: isEnabled, title: pane == .preview ? .selection(.variant(.previewPane)) : nil)
    }

    /// The view-settings context of a location with its own records (folders and virtual
    /// locations with a template; Home and Gallery have none).
    private func folderViewContext(in context: CommandContext) -> ViewSettingsResolver.Context? {
        guard let tab = context.tab, !context.isFixedPage, tab.resolvedView.resolution != nil else { return nil }
        return tab.resolvedView.context
    }

    /// Expand Folder, Collapse Folder and Collapse All Folders (VIEWS-G231) act on the folder
    /// rows of Details through the tab's inline expansion (real folders of folders, the Trash
    /// and archives, with the disclosure triangles on).
    private func expansionState(_ command: CommandID, in context: CommandContext) -> CommandState {
        guard let tab = context.tab, tab.viewSettings.layout == .details, tab.inlineExpansion.isAvailable else { return .disabled }
        let expansion = tab.inlineExpansion
        let folders = context.folderItems.filter(expansion.isExpandable).map(\.id)
        switch command {
        case .viewExpandFolder: return .enabledIf(folders.contains { !expansion.isExpanded($0) })
        case .viewCollapseFolder: return .enabledIf(folders.contains(where: expansion.isExpanded))
        default: return .enabledIf(expansion.hasExpandedRows)
        }
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        if let layout = Self.layouts[command] {
            guard let tab = context.tab else { return .unavailable }
            tab.updateView { $0.setLayout(layout) }
            return .performed
        }
        if let key = Self.settingToggles[command] {
            let newValue = !app.settings[key]
            app.set(newValue, for: key)
            if command == .viewNavigationPane, let window = context.window {
                announcePane(.navigation, shown: newValue, in: window, app: app)
            }
            return .performed
        }
        switch command {
        case .viewLayoutMenu, .viewShowMenu, .viewSeeMore, .viewTextSizeMenu, .viewFolderViewMenu:
            return .performed
        case .viewZoomIn, .viewZoomOut, .viewZoomActualSize:
            zoom(command, in: context)
        case .viewTextBigger, .viewTextSmaller, .viewTextDefault:
            guard let scale = environment.textScale else { return .unavailable }
            switch command {
            case .viewTextBigger:
                guard let value = scale.increase() else { return .unavailable }
                app.set(Optional(value), for: AppSettings.Keys.accessibilityTextSize)
            case .viewTextSmaller:
                guard let value = scale.decrease() else { return .unavailable }
                app.set(Optional(value), for: AppSettings.Keys.accessibilityTextSize)
            default:
                scale.resetToDefault()
                app.set(Double?.none, for: AppSettings.Keys.accessibilityTextSize)
            }
        case .viewDetailsPane, .viewPreviewPane:
            let pane: AppSettings.RightPane = command == .viewDetailsPane ? .details : .preview
            let shown = app.settings[AppSettings.Keys.uiRightPane] != pane
            app.set(shown ? pane : AppSettings.RightPane.none, for: AppSettings.Keys.uiRightPane)
            if let window = context.window { announcePane(pane == .details ? .details : .preview, shown: shown, in: window, app: app) }
        case .viewNavigationPaneWider, .viewNavigationPaneNarrower:
            guard let window = context.window else { return .unavailable }
            let current = window.navigationPaneWidth ?? app.settings[AppSettings.Keys.uiNavigationPaneWidth]
            let width = Self.steppedWidth(current, wider: command == .viewNavigationPaneWider, range: Self.navigationPaneWidths)
            window.navigationPaneWidth = width
            app.set(width, for: AppSettings.Keys.uiNavigationPaneWidth)
        case .viewSidePaneWider, .viewSidePaneNarrower:
            guard let window = context.window else { return .unavailable }
            let pane = app.settings[AppSettings.Keys.uiRightPane]
            guard pane != .none else { return .unavailable }
            let key = pane == .preview ? AppSettings.Keys.uiPreviewPaneWidth : AppSettings.Keys.uiDetailsPaneWidth
            let range = pane == .preview ? Self.previewPaneWidths : Self.detailsPaneWidths
            let width = Self.steppedWidth(window.rightPaneWidth ?? app.settings[key], wider: command == .viewSidePaneWider, range: range)
            window.rightPaneWidth = width
            app.set(width, for: key)
        case .viewProtectedSystemFiles:
            return await toggleProtectedSystemFiles(in: context)
        case .viewHideSelected:
            return await hideSelected(in: context)
        case .viewRefresh:
            context.tab?.refresh()
            // ⌘R also re-lists the expanded nodes of the navigation pane (PANE-037).
            if app.settings[AppSettings.Keys.uiNavigationPaneVisible], let window = context.window {
                window.navigationTree.refresh()
            }
        case .viewStop:
            context.tab?.stop()
        case .viewCustomizeCommandBar:
            app.dialogs?.customizeCommandBar(anchor: context.dialogAnchor)
        case .viewFilterMenu:
            guard case .string(let raw)? = context.payload, let kind = KindMap.Kind(rawValue: raw), let tab = context.tab else { return .performed }
            if tab.contents.settings.kindFilter.contains(kind) {
                tab.contents.settings.kindFilter.remove(kind)
            } else {
                tab.contents.settings.kindFilter.insert(kind)
            }
        case .viewClearFilters:
            context.tab?.clearFilters()
        case .viewAlwaysOpenInThisView:
            guard let tab = context.tab, let viewContext = folderViewContext(in: context), let resolution = tab.resolvedView.resolution else {
                return .unavailable
            }
            let settings = tab.resolvedView.settings
            let snapshot = app.stores.viewSettings.setPinned(!settings.pinned, for: viewContext, effective: settings, basePreset: resolution.basePreset)
            registerUndo(of: command, snapshot, in: context)
            tab.reloadView()
        case .viewOptimizeFolderFor:
            guard case .string(let raw)? = context.payload, let type = FolderType(rawValue: raw), let tab = context.tab,
                  let viewContext = folderViewContext(in: context) else { return .performed }
            let snapshot = app.stores.viewSettings.optimizeFolder(viewContext, for: .folderType(type), alsoSubfolders: false)
            registerUndo(of: command, snapshot, in: context)
            tab.reloadView()
        case .viewApplyToFolders:
            return await applyToFolders(in: context)
        case .viewApplyToSubfolders:
            return await applyToSubfolders(in: context)
        case .viewResetFolder:
            guard let tab = context.tab, let viewContext = folderViewContext(in: context) else { return .unavailable }
            let snapshot = app.stores.viewSettings.resetThisFolder(viewContext)
            registerUndo(of: command, snapshot, in: context)
            tab.reloadView()
        case .viewResetAllFolders:
            return await resetAllFolders(in: context)
        case .viewExpandFolder, .viewCollapseFolder, .viewCollapseAllFolders:
            guard let tab = context.tab else { return .unavailable }
            let expansion = tab.inlineExpansion
            let folders = context.folderItems.map(\.id)
            switch command {
            case .viewExpandFolder: expansion.expand(folders)
            case .viewCollapseFolder: expansion.collapse(folders)
            default:
                // Collapse All Folders: the selected folders and everything below them, or
                // every folder when no folder is selected.
                if folders.isEmpty { tab.expandedFolders = [] } else { expansion.collapseRecursively(folders) }
            }
        default:
            return .unhandled
        }
        return .performed
    }

    /// A width one step wider or narrower, clamped.
    static func steppedWidth(_ width: Double, wider: Bool, range: ClosedRange<Double>) -> Double {
        min(max(width + (wider ? paneWidthStep : -paneWidthStep), range.lowerBound), range.upperBound)
    }



    private func announcePane(_ pane: NavigationAnnouncements.Pane, shown: Bool, in window: WindowModel, app: AppModel) {
        app.announcements.announce(Announcement(category: .navigation, key: window.id.uuidString, text: NavigationAnnouncements.paneText(pane, shown: shown),
                                                priority: .medium, scope: .window(window.id)))
    }

    /// ⌘+ / ⌘− / ⌘0 (VIEW-011, D-65): the view zooms itself when it exists (it keeps the
    /// scroll position); a released tab changes its view settings directly.
    private func zoom(_ command: CommandID, in context: CommandContext) {
        guard let tab = context.tab else { return }
        let direction: ZoomDirection = switch command {
        case .viewZoomIn: .zoomIn
        case .viewZoomOut: .zoomOut
        default: .actualSize
        }
        if let view = tab.browserView {
            view.zoom(direction)
            return
        }
        tab.updateView { settings in
            switch direction {
            case .zoomIn, .zoomOut:
                guard let step = ViewSettings.zoom(from: settings.layout, iconSize: settings.iconSize, zoomIn: direction == .zoomIn) else { return }
                settings.layout = step.layout
                settings.iconSize = step.iconSize
            case .actualSize:
                guard let size = ViewSettings.actualSize(for: settings.layout, iconSize: settings.iconSize) else { return }
                settings.iconSize = size
            }
        }
    }

    /// VIEW-110: showing protected operating system files asks first (Windows).
    private func toggleProtectedSystemFiles(in context: CommandContext) async -> CommandResult {
        let app = context.app
        let key = AppSettings.Keys.viewHideProtectedSystemFiles
        if app.settings[key], let dialogs = app.dialogs {
            let request = AlertRequest(message: CommandTexts.showProtectedFilesQuestion, informativeText: CommandTexts.showProtectedFilesDetail,
                                       buttons: [AlertButton(id: "show", title: CommandTexts.showButton, role: .default), .cancel], style: .warning)
            guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "show" else { return .cancelled }
        }
        app.set(!app.settings[key], for: key)
        return .performed
    }

    /// VIEW-086: sets or clears `UF_HIDDEN`; folders offer this folder only or everything inside.
    private func hideSelected(in context: CommandContext) async -> CommandResult {
        let app = context.app
        let items = context.fileItems.filter { $0.archivePath == nil }
        guard !items.isEmpty else { return .unavailable }
        let hide = !items.allSatisfy(\.isHidden)
        let changes: [PropertyChange] = [.hidden(hide)]
        var scope = AttributeJob.Scope.itemsOnly
        if items.contains(where: \.isFolderLike), let dialogs = app.dialogs {
            let request = AlertRequest(message: AttributeJob.confirmationTitle, informativeText: AttributeJob.confirmationMessage(for: changes),
                                       buttons: [AlertButton(id: "folderOnly", title: AttributeJob.thisFolderOnlyTitle, role: .default),
                                                 AlertButton(id: "enclosed", title: AttributeJob.enclosedItemsTitle), .cancel])
            switch await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID {
            case "folderOnly": scope = .itemsOnly
            case "enclosed": scope = .includingEnclosedItems
            default: return .cancelled
            }
        }
        let id = await app.operations.submit(.setAttributes(targets: items.map(\.url), changes: changes, scope: scope), origin: context.origin(selects: false))
        // VIEW-086: names that begin with a period stay hidden whatever the flag; say so.
        if !hide, id != nil, let message = Self.dotNameReport(for: items) { context.report(message) }
        return .submitted(id)
    }

    /// The report of Unhide Selected Items for items that stay hidden by their name (VIEW-086),
    /// `nil` when no such item is selected.
    static func dotNameReport(for items: [FileItem]) -> String? {
        let dotNamed = items.filter { $0.name.hasPrefix(".") }
        switch dotNamed.count {
        case 0: return nil
        case 1: return CommandTexts.staysHiddenByName(dotNamed[0].displayName)
        default: return CommandTexts.staysHiddenByName(count: dotNamed.count)
        }
    }

    // MARK: Folder views (VIEW-074, VIEW-075, VIEWS-G249)

    /// Whether Apply to Folders acts on every folder type: the View Options panel's "Use as
    /// Defaults" button with ⌥ held (VIEWS-G249), or its alternate menu item.
    static func appliesToAllFolderTypes(in context: CommandContext) -> Bool {
        context.isAlternate || (context.surface == .pane && context.modifiers.contains(.option))
    }

    /// Apply to Folders (VIEW-074). On the View Options panel (`.pane`) the button reads "Use as
    /// Defaults for Documents Folders", and "Use as Defaults for All Folders" while ⌥ is held
    /// (VIEWS-G249).
    private func applyToFoldersState(in context: CommandContext) -> CommandState {
        guard let tab = context.tab, folderViewContext(in: context) != nil, context.app.dialogs != nil else { return .disabled }
        guard context.surface == .pane else { return .enabled }
        let title = Self.appliesToAllFolderTypes(in: context)
            ? CommandTexts.useAsDefaultsForAllFolders
            : CommandTexts.useAsDefaults(forType: tab.resolvedView.settings.folderType.title)
        return CommandState(title: .text(title))
    }

    private func applyToFolders(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let tab = context.tab, let dialogs = app.dialogs, folderViewContext(in: context) != nil else { return .unavailable }
        let settings = tab.resolvedView.settings
        let allTypes = Self.appliesToAllFolderTypes(in: context)
        let message = allTypes ? CommandTexts.applyToAllFolderTypesQuestion : CommandTexts.applyToFoldersQuestion(settings.folderType.title)
        let request = AlertRequest(message: message, buttons: [AlertButton(id: "apply", title: CommandTexts.applyButton, role: .default), .cancel])
        guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "apply" else { return .cancelled }
        if allTypes {
            // VIEWS-G249: the preset becomes the default of every folder type; one undo step.
            let snapshot = app.stores.viewSettings.applyToAllFolderTypes(preset: settings.preset)
            app.undo.registerViewRecordsChange(snapshot, actionName: CommandTexts.useAsDefaultsForAllFolders, windowID: context.window?.id,
                                               tabID: context.tab?.id)
        } else {
            registerUndo(of: .viewApplyToFolders, app.stores.viewSettings.applyToFolders(of: settings.template, preset: settings.preset), in: context)
        }
        return .performed
    }

    private func applyToSubfolders(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let tab = context.tab, let dialogs = app.dialogs, let key = folderViewContext(in: context)?.key else { return .unavailable }
        let request = AlertRequest(message: CommandTexts.applyToSubfoldersQuestion(tab.titleInfo.baseTitle),
                                   buttons: [AlertButton(id: "apply", title: CommandTexts.applyButton, role: .default), .cancel])
        guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "apply" else { return .cancelled }
        registerUndo(of: .viewApplyToSubfolders, app.stores.viewSettings.applyToSubfolders(of: key, preset: tab.resolvedView.settings.preset), in: context)
        return .performed
    }

    /// One Edit ▸ Undo per view-record change (VIEW-074, VIEWS-G248, VIEWS-G249): the undo
    /// restores the records the change replaced and the open tabs follow.
    private func registerUndo(of command: CommandID, _ snapshot: ViewSettingsResolver.Records.Snapshot, in context: CommandContext) {
        context.app.undo.registerViewRecordsChange(snapshot, actionName: CommandTexts.actionName(of: command), windowID: context.window?.id,
                                                   tabID: context.tab?.id)
    }

    /// VIEW-075: a destructive alert whose default is Cancel; the check box also resets folders
    /// set to "Always open in this view".
    private func resetAllFolders(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let dialogs = app.dialogs else { return .unavailable }
        let request = AlertRequest(message: CommandTexts.resetAllFoldersQuestion, informativeText: CommandTexts.resetAllFoldersDetail,
                                   buttons: [AlertButton(id: "cancel", title: AlertButton.cancel.title, role: .default),
                                             AlertButton(id: "reset", title: CommandTexts.resetButton, role: .destructive)],
                                   style: .warning, suppressionTitle: CommandTexts.resetPinnedFoldersTitle)
        let answer = await dialogs.showAlert(request, anchor: context.dialogAnchor)
        guard answer.buttonID == "reset" else { return .cancelled }
        app.stores.viewSettings.resetAllFolders(includingPinned: answer.suppressesFutureAlerts)
        return .performed
    }
}
