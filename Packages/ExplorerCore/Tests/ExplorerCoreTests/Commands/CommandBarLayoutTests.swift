import Foundation
import Testing
@testable import ExplorerCore

/// The command bar (Appendix A §6, CMD-001, CMD-012, CMD-019, CMD-510, D-14, D-17, D-56).
struct CommandBarLayoutTests {
    private func render(_ elements: [CommandBarLayout.Element]) -> String {
        elements.map { element -> String in
            switch element {
            case .command(let id): id.rawValue
            case .separator: "|"
            case .contextualGroups: "<contextual>"
            case .flexibleSpace: "<space>"
            }
        }.joined(separator: " ")
    }

    /// CMD-510: the default layout equals the §6.1 list.
    @Test func defaultLayout() {
        #expect(CommandBarLayout.defaultItems == [
            .fileNewMenu, .editCut, .editCopy, .editPaste, .fileRename, .shareShare, .fileMoveToTrash,
            .sortMenu, .viewLayoutMenu, .viewFilterMenu, .viewSeeMore, .viewTwoFolders, .viewDetailsPane,
        ])
        #expect(render(CommandBarLayout.arrangement(of: CommandBarLayout.defaultItems, hasContextualGroups: false)) == "file.newMenu | edit.cut edit.copy edit.paste file.rename share.share file.moveToTrash | sort.menu view.layoutMenu view.filterMenu <space> view.seeMore view.twoFolders view.detailsPane")
        #expect(render(CommandBarLayout.arrangement(of: CommandBarLayout.defaultItems, hasContextualGroups: true)) == "file.newMenu | edit.cut edit.copy edit.paste file.rename share.share file.moveToTrash | sort.menu view.layoutMenu view.filterMenu | <contextual> <space> view.seeMore view.twoFolders view.detailsPane")
        for id in CommandBarLayout.defaultItems { #expect(CommandCatalog.contains(id)) }
        #expect(CommandBarLayout.primaryAction(of: .fileNewMenu) == .fileNewFolder)
        #expect(CommandBarLayout.primaryAction(of: .sortMenu) == nil)
    }

    @Test func customLayoutsGetGroupSeparators() {
        let items: [CommandID] = [.fileNewMenu, .editUndo, .editRedo, .editCut, .sortMenu, .fileProperties, .viewDetailsPane, .viewSeeMore]
        #expect(render(CommandBarLayout.arrangement(of: items, hasContextualGroups: false)) == "file.newMenu | edit.undo edit.redo | edit.cut | sort.menu | file.properties <space> view.seeMore view.detailsPane")
    }

    @Test func sanitizingStoredLayouts() {
        let stored: [CommandID] = ["edit.cut", "file.unknown", "edit.cut", "search.copySearchLink", "go.history", "image.eraseObjects", "view.detailsPane"]
        let result = CommandBarLayout.sanitized(stored)
        #expect(result.items == [.editCut, .searchCopyLink, .viewSeeMore, .viewDetailsPane])
        #expect(result.dropped == ["file.unknown", "edit.cut", "go.history", "image.eraseObjects"])
        #expect(CommandBarLayout.sanitized(CommandBarLayout.defaultItems).items == CommandBarLayout.defaultItems)
        #expect(CommandBarLayout.sanitized([]).items == [.viewSeeMore])
    }

    @Test func customizableCommandsAreActionsTogglesAndSubmenus() {
        let commands = CommandBarLayout.customizableCommands
        #expect(commands.allSatisfy { ($0.kind != .dynamicList || CommandBarLayout.defaultItems.contains($0.id)) && $0.isProvided })
        #expect(commands.contains { $0.id == .viewFilterMenu }, "Filter ▾ can be added back after removing it")
        for id: CommandID in [.editUndo, .editRedo, .fileMoveToTrash, .fileProperties, .fileNewFolder, .fileRename, .viewLayoutMenu] {
            #expect(commands.contains { $0.id == id }, "\(id): the Windows 10 QAT commands can be added")
        }
        #expect(commands.count == CommandCatalog.descriptors.filter { $0.kind != .dynamicList && $0.isProvided }.count + 1 - CommandBarLayout.contextualOnlyItems.count)
    }

    /// SRCH-082: Search Options ▾ appears only while a search or tag view is shown; Customize
    /// Command Bar does not offer it and a stored layout that names it drops it.
    @Test func searchOptionsCannotBeAddedToTheBaseBar() {
        #expect(CommandBarLayout.contextualOnlyItems == [.searchOptionsMenu])
        #expect(!CommandBarLayout.customizableCommands.contains { $0.id == .searchOptionsMenu })
        #expect(CommandBarLayout.customizableCommands.contains { $0.id == .searchSave }, "the other search commands stay customizable")
        let result = CommandBarLayout.sanitized([.editCut, .searchOptionsMenu, .viewDetailsPane])
        #expect(result.items == [.editCut, .viewSeeMore, .viewDetailsPane])
        #expect(result.dropped == [.searchOptionsMenu])
        #expect(!CommandBarLayout.defaultItems.contains(.searchOptionsMenu))
        for location in [MenuLayout.LocationKind.folder, .home, .thisMac, .network, .trash, .gallery, .archive, .library] {
            #expect(!contextual(location).contains(.searchOptionsMenu), "\(location)")
        }
        #expect(contextual(.searchResults).first == .searchOptionsMenu)
        #expect(contextual(.tagView).first == .searchOptionsMenu)
    }

    /// SRCH-082: the command bar's Search Options ▾ lists Date Modified ▸, Kind ▸, Size ▸, Other
    /// Properties ▸ and Advanced Options ▸, then Search Syntax…; its items are the Edit ▸ Find
    /// items, so check states agree.
    @Test func searchOptionsMenuOfTheCommandBar() throws {
        let menu = try #require(CommandBarLayout.menu(for: .searchOptionsMenu))
        #expect(MenuText.render(menu) == "search.dateModified search.kind search.size search.otherProperties search.advancedMenu | search.syntaxHelp")
        let find = try #require(MenuLayout.children(of: .searchMenu))
        for command: CommandID in [.searchDateModified, .searchKind, .searchSize, .searchOtherProperties, .searchAdvancedMenu] {
            let barItem = try #require(MenuText.item(command, in: menu), "\(command)")
            let findItem = try #require(MenuText.item(command, in: find), "\(command)")
            #expect(barItem == findItem, "\(command) differs from Edit ▸ Find")
        }
        let advanced = try #require(MenuText.topLevelItem(.searchAdvancedMenu, in: menu))
        #expect(advanced.presentation == .submenu)
        #expect(MenuText.render(advanced.children) == "search.includeFileContents search.includeSystemFiles search.includeZippedFolders | search.changeIndexedLocations")
        // Edit ▸ Find keeps Advanced Options as a sibling of Search Options.
        #expect(MenuText.render(MenuLayout.children(of: .searchOptionsMenu) ?? []) == "search.dateModified search.kind search.size search.otherProperties | search.syntaxHelp")
    }

    /// DEV-072: inside iCloud Drive "…" offers iCloud Settings…, inside another File Provider
    /// domain Open <Provider>; elsewhere neither.
    @Test func seeMoreOffersTheCloudCommandsInCloudFolders() {
        let iCloud = MenuText.render(CommandBarLayout.seeMoreMenu(for: .init(location: .folder, facts: [.inICloudDrive])))
        #expect(iCloud == "edit.undo file.pinToQuickAccess | select.all select.none select.invert | file.properties app.settings | cloud.iCloudSettings | view.customizeCommandBar")
        let provider = MenuText.render(CommandBarLayout.seeMoreMenu(for: .init(location: .folder, facts: [.inCloudProviderDomain, .hasSelection])))
        #expect(provider == "edit.undo file.pinToQuickAccess | select.all select.none select.invert | file.properties app.settings | cloud.openProviderApp | edit.copyAsPath archive.compressToZip tools.openInTerminal | view.customizeCommandBar")
        let plain = MenuText.render(CommandBarLayout.seeMoreMenu(for: .init(location: .folder)))
        #expect(!plain.contains("cloud."))
        #expect(MenuLayout.menuBarContains(.cloudICloudSettings) && MenuLayout.menuBarContains(.cloudOpenProviderApp))
    }

    // MARK: Contextual groups (§6.2)

    private func contextual(_ location: MenuLayout.LocationKind, _ facts: Set<MenuLayout.Fact> = []) -> [CommandID] {
        CommandBarLayout.contextualItems(for: .init(location: location, facts: facts)).map(\.command)
    }

    @Test func locationGroups() {
        #expect(contextual(.folder).isEmpty)
        #expect(contextual(.home).isEmpty)
        #expect(contextual(.thisMac) == [.networkConnectToServer, .networkDisconnectNetworkDrive])
        #expect(contextual(.network) == [.networkConnectToServer])
        #expect(contextual(.network, [.hostSelected, .offersScreenSharing]) == [.networkConnectToServer, .networkConnectAs, .networkShareScreen])
        #expect(contextual(.network, [.hostSelected]) == [.networkConnectToServer, .networkConnectAs])
        #expect(contextual(.network, [.mountedShareSelected]) == [.networkConnectToServer, .networkDisconnect])
        #expect(contextual(.trash) == [.trashEmpty, .trashRestoreAll])
        #expect(contextual(.trash, [.hasSelection]) == [.trashEmpty, .trashRestore])
        #expect(CommandBarLayout.contextualItems(for: .init(location: .trash, facts: [.hasSelection])).last?.title == .variant(.restoreSelected))
        #expect(contextual(.gallery) == [.viewGalleryCollection, .imageAddPhonePhotos])
        #expect(contextual(.searchResults) == [.searchOptionsMenu, .searchSave, .searchClose])
        #expect(contextual(.tagView) == [.searchOptionsMenu, .searchSave, .searchClose])
        #expect(contextual(.archive) == [.archiveExtractAll])
        #expect(contextual(.comparison) == [.compareCopyToLeft, .compareCopyToRight, .comparePreviousDifference, .compareNextDifference, .compareSwapSides, .compareOptionsMenu])
        #expect(contextual(.library) == [.toolsManageLibrary, .toolsSetSaveLocation, .toolsOptimizeLibraryFor])
    }

    @Test func selectionGroupsFollowLocationGroups() {
        #expect(contextual(.folder, [.allImages]) == [.imageSetDesktopPicture, .imageRotateLeft, .imageRotateRight])
        #expect(contextual(.folder, [.archiveSelected]) == [.archiveExtractAll])
        #expect(contextual(.folder, [.diskImagesSelected]) == [.driveMount])
        #expect(contextual(.thisMac, [.ejectableVolumesSelected]) == [.networkConnectToServer, .networkDisconnectNetworkDrive, .driveEject])
        let items = CommandBarLayout.contextualItems(for: .init(location: .gallery, facts: [.allImages]))
        #expect(items.map(\.group) == [.gallery, .gallery, .images, .images, .images])
        #expect(items.first?.group.isLocationGroup == true)
        #expect(items.last?.group.isLocationGroup == false)
    }

    // MARK: Menus

    @Test func sortMenuNestsGroupBy() throws {
        let sort = try #require(CommandBarLayout.menu(for: .sortMenu))
        #expect(MenuText.render(sort).hasSuffix("sort.more | group.menu"))
        let group = try #require(MenuText.topLevelItem(.groupMenu, in: sort))
        #expect(group.children == MenuLayout.children(of: .groupMenu))
    }

    @Test func viewMenuWithShowSubmenu() throws {
        let view = try #require(CommandBarLayout.menu(for: .viewLayoutMenu))
        #expect(MenuText.render(view) == "view.layoutExtraLargeIcons view.layoutLargeIcons view.layoutMediumIcons view.layoutSmallIcons view.layoutList view.layoutDetails view.layoutTiles view.layoutContent | view.compact | view.showMenu")
        let show = try #require(MenuText.topLevelItem(.viewShowMenu, in: view))
        #expect(MenuText.render(show.children) == "view.navigationPane view.detailsPane view.previewPane view.itemCheckBoxes view.fileNameExtensions view.hiddenItems")
    }

    @Test func otherMenus() {
        #expect(MenuText.render(CommandBarLayout.menu(for: .fileNewMenu) ?? []) == MenuText.render(MenuLayout.children(of: .fileNewMenu) ?? []))
        #expect(MenuText.render(CommandBarLayout.menu(for: .viewFilterMenu) ?? []) == "<kindFilters> | view.clearFilters")
        #expect(MenuText.render(CommandBarLayout.menu(for: .viewGalleryCollection) ?? []) == "<galleryCollections> | view.manageCollection")
        #expect(MenuText.render(CommandBarLayout.menu(for: .toolsSetSaveLocation) ?? []) == "<libraryMembers>")
        #expect(MenuText.render(CommandBarLayout.menu(for: .toolsOptimizeLibraryFor) ?? []) == "<libraryTypes>")
        #expect(CommandBarLayout.menu(for: .editCut) == nil)
        #expect(MenuText.render(CommandBarLayout.menu(for: .archiveCompressToMenu) ?? []) == "archive.compressToZip archive.compressTo7z archive.compressToTar | archive.compressWithOptions")
    }

    /// CMD-012: the See more menu.
    @Test func seeMoreMenu() throws {
        #expect(MenuText.render(CommandBarLayout.seeMoreMenu(for: .init(location: .folder))) == "edit.undo file.pinToQuickAccess | select.all select.none select.invert | file.properties app.settings | view.customizeCommandBar")
        #expect(MenuText.render(CommandBarLayout.seeMoreMenu(for: .init(location: .thisMac, facts: [.hasSelection]))) == "edit.undo file.pinToQuickAccess | select.all select.none select.invert | file.properties app.settings | network.mapNetworkDrive network.disconnectNetworkDrive network.addNetworkLocation | edit.copyAsPath archive.compressToZip tools.openInTerminal | view.customizeCommandBar")
        let menu = CommandBarLayout.seeMoreMenu(for: .init(location: .folder, facts: [.hasSelection]), overflowed: [.sortMenu, .fileProperties])
        #expect(MenuText.render(menu).hasSuffix("| sort.menu file.properties | view.customizeCommandBar"))
        let sort = try #require(MenuText.topLevelItem(.sortMenu, in: menu))
        #expect(sort.presentation == .submenu)
        #expect(sort.title == .variant(.commandBar))
        #expect(MenuText.topLevelItem(.appSettings, in: menu)?.title == .variant(.seeMore))
        #expect(MenuText.topLevelItem(.archiveCompressToZip, in: menu)?.title == .variant(.compressToZipFile))
        LocalizationOverride.withLanguage("en") { #expect(CommandCatalog.descriptor(for: .appSettings)?.title(.seeMore) == "Options") }
    }

    // MARK: Labels, collapse, overflow, tooltips

    @Test func labelModes() {
        LocalizationOverride.withLanguage("en") {
            #expect(CommandBarLayout.LabelMode.allCases.map(\.title) == ["Automatic", "Always Show Labels", "Icons Only"])
        }
        LocalizationOverride.withLanguage("de") {
            #expect(CommandBarLayout.LabelMode.allCases.map(\.title) == ["Automatisch", "Beschriftungen immer anzeigen", "Nur Symbole"])
        }
    }

    @Test func presentationRules() {
        typealias P = CommandBarLayout.Presentation
        for id in CommandBarLayout.clipboardGroup + [.viewSeeMore] {
            for mode in CommandBarLayout.LabelMode.allCases {
                #expect(CommandBarLayout.presentation(of: id, isContextual: false, mode: mode) == P.iconOnly, "\(id) is always icon-only")
            }
        }
        #expect(CommandBarLayout.presentation(of: .sortMenu, isContextual: false, mode: .automatic) == .iconAndLabel)
        #expect(CommandBarLayout.presentation(of: .sortMenu, isContextual: false, mode: .iconsOnly) == .iconOnly)
        #expect(CommandBarLayout.presentation(of: .trashEmpty, isContextual: true, mode: .automatic, collapseStage: 0) == .iconAndLabel)
        #expect(CommandBarLayout.presentation(of: .trashEmpty, isContextual: true, mode: .automatic, collapseStage: 1) == .iconOnly)
        #expect(CommandBarLayout.presentation(of: .editCopyToOtherSide, isContextual: true, mode: .automatic, collapseStage: 2) == .iconAndLabel)
        #expect(CommandBarLayout.presentation(of: .editCopyToOtherSide, isContextual: true, mode: .automatic, collapseStage: 3) == .iconOnly)
        #expect(CommandBarLayout.presentation(of: .viewSwapSides, isContextual: true, mode: .automatic, collapseStage: 0) == .iconOnly)
        #expect(CommandBarLayout.presentation(of: .fileNewMenu, isContextual: false, mode: .automatic, collapseStage: 1) == .iconAndLabel)
        #expect(CommandBarLayout.presentation(of: .fileNewMenu, isContextual: false, mode: .automatic, collapseStage: 2) == .iconOnly)
        #expect(CommandBarLayout.presentation(of: .viewDetailsPane, isContextual: false, mode: .automatic, collapseStage: 2) == .iconAndLabel)
        #expect(CommandBarLayout.presentation(of: .viewDetailsPane, isContextual: false, mode: .automatic, collapseStage: 3) == .iconOnly)
        #expect(CommandBarLayout.presentation(of: .viewDetailsPane, isContextual: false, mode: .alwaysShowLabels, collapseStage: 3) == .iconAndLabel)
    }

    @Test func overflowOrder() {
        let order = CommandBarLayout.overflowOrder(items: CommandBarLayout.defaultItems + [.fileProperties], contextual: [.trashEmpty, .trashRestoreAll])
        #expect(order == [.trashRestoreAll, .trashEmpty, .fileProperties, .viewFilterMenu, .viewLayoutMenu, .sortMenu])
        for id in CommandBarLayout.neverOverflow { #expect(!order.contains(id)) }
        #expect(CommandBarLayout.neverOverflow.isSuperset(of: [.fileNewMenu, .viewSeeMore, .viewDetailsPane]))
        #expect(CommandBarLayout.requiredItems == [.viewSeeMore])
    }

    @Test func labelsAndTooltips() {
        LocalizationOverride.withLanguage("en") {
            #expect(CommandBarLayout.label(for: .sortMenu) == "Sort")
            #expect(CommandBarLayout.label(for: .viewDetailsPane) == "Details")
            #expect(CommandBarLayout.label(for: .viewLayoutMenu) == "View")
            #expect(CommandBarLayout.label(for: .fileNewMenu) == "New")
            #expect(CommandBarLayout.label(for: .viewFilterMenu) == "Filter")
            #expect(CommandBarLayout.label(for: .trashRestore, title: .variant(.restoreSelected)) == "Restore Selected Items")
            #expect(CommandBarLayout.label(for: .viewGalleryCollection) == "Collection")
            #expect(CommandBarLayout.tooltip(title: "Cut", shortcut: "⌘X") == "Cut (⌘X)")
            #expect(CommandBarLayout.tooltip(title: "Rename", shortcut: "fn F2") == "Rename (fn F2)")
            #expect(CommandBarLayout.tooltip(title: "Share…", shortcut: nil) == "Share…")
            #expect(CommandBarLayout.tooltip(title: "Share…", shortcut: "") == "Share…")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(CommandBarLayout.label(for: .sortMenu) == "Sortieren")
            #expect(CommandBarLayout.label(for: .viewLayoutMenu) == "Anzeigen")
            #expect(CommandBarLayout.label(for: .viewSeeMore) == "Mehr anzeigen")
            #expect(CommandBarLayout.tooltip(title: "Ausschneiden", shortcut: "⌘X") == "Ausschneiden (⌘X)")
            #expect(CommandBarLayout.tooltip(title: "Zurück", shortcut: "⌘Ö") == "Zurück (⌘Ö)")
        }
    }
}
