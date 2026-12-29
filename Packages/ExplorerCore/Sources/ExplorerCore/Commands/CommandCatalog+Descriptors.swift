// Generated from docs/plan/appendix-a-commands.md §2 (command catalog) and the decision log
// (PLAN.md §5.9: D-50, D-56, D-57, D-39). Keep in sync with the appendix; the catalog integrity
// tests (CommandCatalogTests) compare this data with Appendix A.

import Foundation

private typealias WS = CommandDescriptor.WindowsShortcut

extension CommandCatalog {
    /// Every command of Appendix A §2 plus the D-56 additions, in catalog order.
    static func makeDescriptors() -> [CommandDescriptor] {
        var list: [CommandDescriptor] = []
        list.reserveCapacity(543)
        appendAppCommands(to: &list)
        appendFileCommands(to: &list)
        appendEditCommands(to: &list)
        appendSelectCommands(to: &list)
        appendViewCommands(to: &list)
        appendSortCommands(to: &list)
        appendGroupCommands(to: &list)
        appendColumnCommands(to: &list)
        appendGoCommands(to: &list)
        appendTabCommands(to: &list)
        appendWindowCommands(to: &list)
        appendWorkspaceCommands(to: &list)
        appendAddressCommands(to: &list)
        appendSearchCommands(to: &list)
        appendNavCommands(to: &list)
        appendTagCommands(to: &list)
        appendShareCommands(to: &list)
        appendArchiveCommands(to: &list)
        appendImageCommands(to: &list)
        appendMediaCommands(to: &list)
        appendDriveCommands(to: &list)
        appendNetworkCommands(to: &list)
        appendServerCommands(to: &list)
        appendTrashCommands(to: &list)
        appendCloudCommands(to: &list)
        appendToolsCommands(to: &list)
        appendCompareCommands(to: &list)
        appendHelpCommands(to: &list)
        appendDebugCommands(to: &list)
        return list
    }

    private static func appendAppCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .appAbout,
            kind: .action,
            symbolName: "info.circle",
            featureIDs: ["CMD-043", "CMD-500"],
            titleKeys: [.standard: locKey("command.app.about.title")]
        ))
        list.append(CommandDescriptor(
            id: .appCheckForUpdates,
            kind: .action,
            symbolName: "arrow.down.app",
            featureIDs: ["MAC-G070"],
            titleKeys: [.standard: locKey("command.app.checkForUpdates.title")]
        ))
        list.append(CommandDescriptor(
            id: .appSettings,
            kind: .action,
            symbolName: "gearshape",
            featureIDs: ["CMD-012", "CMD-017", "CMD-042", "CMD-132", "CMD-500", "CMD-506", "VIEW-097", "A11Y-G140"],
            titleKeys: [.standard: locKey("command.app.settings.title"), .seeMore: locKey("command.app.settings.title.seeMore"), .toolsMenu: locKey("command.app.settings.title.toolsMenu")]
        ))
        list.append(CommandDescriptor(
            id: .appMakeDefaultFileBrowser,
            kind: .toggle,
            symbolName: "folder.badge.gearshape",
            featureIDs: ["CMD-443", "DEV-191", "DEV-192", "DEV-193", "TAB-075", "NAV-123", "NAV-174", "MAC-G061", "MAC-G062"],
            titleKeys: [.standard: locKey("command.app.makeDefaultFileBrowser.title"), .alternate: locKey("command.app.makeDefaultFileBrowser.title.alternate")]
        ))
        list.append(CommandDescriptor(
            id: .appServices,
            kind: .dynamicList,
            symbolName: "gearshape.2",
            featureIDs: ["CMD-257", "CMD-500", "DEV-194", "MAC-G081", "MAC-G091", "MAC-G092"],
            titleKeys: [.standard: locKey("command.app.services.title")]
        ))
        list.append(CommandDescriptor(
            id: .appHide,
            kind: .action,
            symbolName: "eye.slash",
            featureIDs: ["CMD-377", "CMD-500"],
            titleKeys: [.standard: locKey("command.app.hide.title")]
        ))
        list.append(CommandDescriptor(
            id: .appHideOthers,
            kind: .action,
            symbolName: "rectangle.stack",
            featureIDs: ["CMD-377"],
            titleKeys: [.standard: locKey("command.app.hideOthers.title")]
        ))
        list.append(CommandDescriptor(
            id: .appShowAll,
            kind: .action,
            symbolName: "rectangle.stack.fill",
            featureIDs: ["CMD-377"],
            titleKeys: [.standard: locKey("command.app.showAll.title")]
        ))
        list.append(CommandDescriptor(
            id: .appQuit,
            kind: .action,
            symbolName: "power",
            featureIDs: ["CMD-348", "CMD-377", "OPS-049", "TAB-059"],
            titleKeys: [.standard: locKey("command.app.quit.title")],
            windowsShortcuts: [WS([.alt], key: .function(4))]
        ))
        list.append(CommandDescriptor(
            id: .appGlobalNewWindow,
            kind: .action,
            symbolName: "macwindow.badge.plus",
            featureIDs: ["CMD-339", "CMD-430", "MENUS-G18", "NAV-122", "TAB-031", "DEV-197", "PANE-056", "VIEWS-G221"],
            titleKeys: [.standard: locKey("command.app.globalNewWindow.title")],
            windowsShortcuts: [WS([.win], key: .character("E"))]
        ))
        list.append(CommandDescriptor(
            id: .appGlobalSearch,
            kind: .action,
            symbolName: "magnifyingglass.circle",
            featureIDs: ["SRCH-093", "CMD-434", "MENUS-G18"],
            titleKeys: [.standard: locKey("command.app.globalSearch.title")],
            windowsShortcuts: [WS([.win], key: .character("S"))],
            suggestedShortcut: KeyShortcut(KeyChord("f", [.control, .shift, .command]), scope: .global)
        ))
    }

    private static func appendFileCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .fileNewWindow,
            kind: .action,
            symbolName: "macwindow.badge.plus",
            featureIDs: ["CMD-040", "CMD-314", "CMD-379", "CMD-509", "TAB-030", "TAB-035", "NAV-121"],
            titleKeys: [.standard: locKey("command.file.newWindow.title")],
            windowsShortcuts: [WS([.ctrl], key: .character("N"))]
        ))
        list.append(CommandDescriptor(
            id: .fileNewFolder,
            kind: .action,
            symbolName: "folder.badge.plus",
            featureIDs: ["CMD-002", "CMD-070", "CMD-319", "OPS-095", "OPS-097", "OPS-099", "PANE-025", "DEV-082"],
            titleKeys: [.standard: locKey("command.file.newFolder.title")],
            windowsShortcuts: [WS([.ctrl, .shift], key: .character("N"))]
        ))
        list.append(CommandDescriptor(
            id: .fileNewFolderWithSelection,
            kind: .action,
            symbolName: "folder.badge.plus",
            featureIDs: ["CMD-002", "OPS-100"],
            titleKeys: [.standard: locKey("command.file.newFolderWithSelection.title")],
            parameterizedTitles: [.count]
        ))
        list.append(CommandDescriptor(
            id: .fileNewMenu,
            kind: .submenu,
            symbolName: "plus.circle",
            featureIDs: ["CMD-002", "CMD-071", "CMD-243", "OPS-096", "OPS-099"],
            titleKeys: [.standard: locKey("command.file.newMenu.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileNewAlias,
            kind: .action,
            symbolName: "arrowshape.turn.up.right",
            featureIDs: ["CMD-002", "OPS-102", "OPS-105", "DEV-175"],
            titleKeys: [.standard: locKey("command.file.newAlias.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileNewSymbolicLink,
            kind: .action,
            symbolName: "link.badge.plus",
            featureIDs: ["OPS-104", "DEV-179"],
            titleKeys: [.standard: locKey("command.file.newSymbolicLink.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileNewHardLink,
            kind: .action,
            symbolName: "link.circle",
            featureIDs: ["OPS-104"],
            titleKeys: [.standard: locKey("command.file.newHardLink.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileNewTextDocument,
            kind: .action,
            symbolName: "doc.text",
            featureIDs: ["CMD-002", "OPS-096", "OPS-097", "MENUS-G23"],
            titleKeys: [.standard: locKey("command.file.newTextDocument.title")],
            suggestedShortcut: KeyShortcut(KeyChord("n", [.control, .shift, .command]))
        ))
        list.append(CommandDescriptor(
            id: .fileNewRichTextDocument,
            kind: .action,
            symbolName: "doc.richtext",
            featureIDs: ["CMD-002", "OPS-096", "OPS-097"],
            titleKeys: [.standard: locKey("command.file.newRichTextDocument.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileNewBitmapImage,
            kind: .action,
            symbolName: "photo",
            featureIDs: ["CMD-002", "OPS-096", "OPS-097"],
            titleKeys: [.standard: locKey("command.file.newBitmapImage.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileNewCompressedFolder,
            kind: .action,
            symbolName: "doc.zipper",
            featureIDs: ["CMD-002", "OPS-096", "DEV-086"],
            titleKeys: [.standard: locKey("command.file.newCompressedFolder.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileNewFromTemplate,
            kind: .dynamicList,
            symbolName: "doc.badge.plus",
            featureIDs: ["CMD-002", "OPS-096", "OPS-097", "OPS-098"],
            titleKeys: [.standard: locKey("command.file.newFromTemplate.title")],
            parameterizedTitles: [.nameIsTitle]
        ))
        list.append(CommandDescriptor(
            id: .fileOpenTemplatesFolder,
            kind: .action,
            symbolName: "folder",
            featureIDs: ["OPS-098", "CMD-501"],
            titleKeys: [.standard: locKey("command.file.openTemplatesFolder.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileOpen,
            kind: .action,
            symbolName: "arrow.up.right.square",
            featureIDs: ["CMD-074", "CMD-196", "CMD-200", "CMD-351", "CMD-400", "NAV-094", "NAV-102", "VIEW-195", "PANE-067", "DEV-033", "DEV-078", "DEV-080", "DEV-176", "DEV-184"],
            titleKeys: [.standard: locKey("command.file.open.title")],
            parameterizedTitles: [.count],
            windowsShortcuts: [WS([], key: .enter), WS([], gesture: .doubleClick)]
        ))
        list.append(CommandDescriptor(
            id: .fileOpenAndCloseWindow,
            kind: .action,
            symbolName: "arrow.up.right.square.fill",
            featureIDs: ["CMD-192", "CMD-372"],
            titleKeys: [.standard: locKey("command.file.openAndCloseWindow.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileOpenInNewTab,
            kind: .action,
            symbolName: "rectangle.badge.plus",
            featureIDs: ["CMD-204", "CMD-370", "CMD-411", "CMD-416", "TAB-027", "TAB-028", "NAV-016", "NAV-102", "PANE-024"],
            titleKeys: [.standard: locKey("command.file.openInNewTab.title")],
            parameterizedTitles: [.count],
            windowsShortcuts: [WS([], gesture: .middleClick)]
        ))
        list.append(CommandDescriptor(
            id: .fileOpenInNewWindow,
            kind: .action,
            symbolName: "macwindow.on.rectangle",
            featureIDs: ["CMD-204", "CMD-370", "CMD-416", "TAB-032", "NAV-102"],
            titleKeys: [.standard: locKey("command.file.openInNewWindow.title")],
            windowsShortcuts: [WS([.ctrl], key: .enter)]
        ))
        list.append(CommandDescriptor(
            id: .fileOpenWith,
            kind: .dynamicList,
            symbolName: "arrow.up.forward.app",
            featureIDs: ["CMD-074", "CMD-201", "DEV-185"],
            titleKeys: [.standard: locKey("command.file.openWith.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileAlwaysOpenWith,
            kind: .dynamicList,
            symbolName: "arrow.up.forward.app.fill",
            featureIDs: ["CMD-192", "CMD-201", "CMD-203", "DEV-188"],
            titleKeys: [.standard: locKey("command.file.alwaysOpenWith.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileChooseAnotherApp,
            kind: .action,
            symbolName: "app.badge.checkmark",
            featureIDs: ["CMD-202", "CMD-203", "DEV-186", "DEV-187", "DEV-189"],
            titleKeys: [.standard: locKey("command.file.chooseAnotherApp.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileFindAppInAppStore,
            kind: .action,
            symbolName: "bag",
            featureIDs: ["CMD-201", "DEV-189"],
            titleKeys: [.standard: locKey("command.file.findAppInAppStore.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileEdit,
            kind: .action,
            symbolName: "pencil.and.outline",
            featureIDs: ["CMD-075", "CMD-207", "CMD-251", "DEV-150", "DEV-205"],
            titleKeys: [.standard: locKey("command.file.edit.title")],
            parameterizedTitles: [.name]
        ))
        list.append(CommandDescriptor(
            id: .fileQuickLook,
            kind: .toggle,
            symbolName: "eye",
            featureIDs: ["CMD-252", "CMD-364", "MAC-G001", "MAC-G002", "MAC-G003", "MAC-G005", "MAC-G007", "MAC-G008", "MAC-G009", "MAC-G010", "MAC-G011", "MAC-G012", "A11Y-G017"],
            titleKeys: [.standard: locKey("command.file.quickLook.title")],
            parameterizedTitles: [.count, .name]
        ))
        list.append(CommandDescriptor(
            id: .fileQuickLookFullScreen,
            kind: .action,
            symbolName: "eye.circle",
            featureIDs: ["MAC-G005", "MAC-G006"],
            titleKeys: [.standard: locKey("command.file.quickLookFullScreen.title")]
        ))
        list.append(CommandDescriptor(
            id: .filePreviewAnyway,
            kind: .action,
            symbolName: "eye.trianglebadge.exclamationmark",
            featureIDs: ["MAC-G010", "PANE-095"],
            titleKeys: [.standard: locKey("command.file.previewAnyway.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileOpenFileLocation,
            kind: .action,
            symbolName: "folder",
            featureIDs: ["CMD-142", "CMD-170", "CMD-206", "CMD-293", "NAV-125", "SRCH-026", "SRCH-081", "PANE-053", "PANE-155", "DEV-036", "DEV-177", "SEARCH-G009"],
            titleKeys: [.standard: locKey("command.file.openFileLocation.title"), .folderLocation: locKey("command.file.openFileLocation.title.folderLocation"), .showOriginal: locKey("command.file.openFileLocation.title.showOriginal"), .showDiskImage: locKey("command.file.openFileLocation.title.showDiskImage")]
        ))
        list.append(CommandDescriptor(
            id: .fileFixAlias,
            kind: .action,
            symbolName: "wrench",
            featureIDs: ["CMD-170", "CMD-277", "NAV-155", "PANE-159", "DEV-178"],
            titleKeys: [.standard: locKey("command.file.fixAlias.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileShowPackageContents,
            kind: .action,
            symbolName: "shippingbox",
            featureIDs: ["NAV-006", "CMD-257", "CMD-278", "OPS-119"],
            titleKeys: [.standard: locKey("command.file.showPackageContents.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileShowInFinder,
            kind: .action,
            symbolName: "macwindow",
            featureIDs: ["CMD-257", "DEV-071", "DEV-198", "DEV-203", "MAC-G062"],
            titleKeys: [.standard: locKey("command.file.showInFinder.title")]
        ))
        // DEV-162: the buttons of the "You don't currently have permission to access this
        // folder" page (payload: the folder). Page buttons only, like the Windows placeholder.
        list.append(CommandDescriptor(
            id: .fileOpenAsAdministrator,
            kind: .action,
            symbolName: "lock.open",
            featureIDs: ["DEV-162"],
            titleKeys: [.standard: locKey("command.file.openAsAdministrator.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileGetAccessPermanently,
            kind: .action,
            symbolName: "person.badge.key",
            featureIDs: ["DEV-162"],
            titleKeys: [.standard: locKey("command.file.getAccessPermanently.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileProperties,
            kind: .action,
            symbolName: "info.circle",
            featureIDs: ["CMD-016", "CMD-073", "CMD-245", "CMD-301", "CMD-372", "PANE-106", "PANE-107", "PANE-142", "PANE-160", "PANE-161", "PANE-162", "PANE-163", "PANE-164", "DEV-018", "DEV-108", "MAC-G026"],
            titleKeys: [.standard: locKey("command.file.properties.title")],
            windowsShortcuts: [WS([.alt], key: .enter), WS([.alt], gesture: .doubleClick)]
        ))
        list.append(CommandDescriptor(
            id: .fileRename,
            kind: .action,
            symbolName: "pencil",
            featureIDs: ["CMD-006", "CMD-069", "CMD-154", "CMD-325", "CMD-367", "CMD-409", "OPS-083", "OPS-084", "OPS-085", "OPS-091", "OPS-092", "PANE-108", "DEV-016", "A11Y-G026"],
            titleKeys: [.standard: locKey("command.file.rename.title"), .renameVolume: locKey("command.file.rename.title.renameVolume")],
            parameterizedTitles: [.count],
            windowsShortcuts: [WS([], key: .function(2))]
        ))
        list.append(CommandDescriptor(
            id: .fileBatchRename,
            kind: .action,
            symbolName: "pencil.line",
            featureIDs: ["OPS-094", "CMD-006"],
            titleKeys: [.standard: locKey("command.file.batchRename.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileDuplicate,
            kind: .action,
            symbolName: "plus.square.on.square",
            featureIDs: ["CMD-257", "CMD-374", "OPS-005", "OPS-021"],
            titleKeys: [.standard: locKey("command.file.duplicate.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileResumeCopy,
            kind: .action,
            symbolName: "arrow.forward.circle",
            featureIDs: ["OPS-G012", "OPS-044"],
            titleKeys: [.standard: locKey("command.file.resumeCopy.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileResumeInFinder,
            kind: .action,
            symbolName: "macwindow",
            featureIDs: ["OPS-G012"],
            titleKeys: [.standard: locKey("command.file.resumeInFinder.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileCreateAlias,
            kind: .action,
            symbolName: "arrowshape.turn.up.right",
            featureIDs: ["CMD-221", "CMD-303", "CMD-402", "OPS-101", "OPS-105", "DEV-173", "DEV-174", "DEV-183"],
            titleKeys: [.standard: locKey("command.file.createAlias.title")],
            parameterizedTitles: [.count]
        ))
        list.append(CommandDescriptor(
            id: .filePinToQuickAccess,
            kind: .toggle,
            symbolName: "pin",
            featureIDs: ["CMD-014", "CMD-060", "CMD-072", "CMD-225", "PANE-006", "PANE-030", "PANE-043", "MAC-G032"],
            titleKeys: [.standard: locKey("command.file.pinToQuickAccess.title"), .alternate: locKey("command.file.pinToQuickAccess.title.alternate")]
        ))
        list.append(CommandDescriptor(
            id: .fileRemoveFromQuickAccess,
            kind: .action,
            symbolName: "minus.circle",
            featureIDs: ["CMD-225", "PANE-042", "PANE-044"],
            titleKeys: [.standard: locKey("command.file.removeFromQuickAccess.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileAddToFavorites,
            kind: .toggle,
            symbolName: "star",
            featureIDs: ["CMD-219", "PANE-045"],
            titleKeys: [.standard: locKey("command.file.addToFavorites.title"), .alternate: locKey("command.file.addToFavorites.title.alternate")]
        ))
        list.append(CommandDescriptor(
            id: .fileRemoveFromRecent,
            kind: .action,
            symbolName: "clock.badge.xmark",
            featureIDs: ["CMD-226", "PANE-047"],
            titleKeys: [.standard: locKey("command.file.removeFromRecent.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileIncludeInLibrary,
            kind: .dynamicList,
            symbolName: "books.vertical",
            featureIDs: ["CMD-072", "CMD-214", "DEV-109"],
            titleKeys: [.standard: locKey("command.file.includeInLibrary.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileMoveToTrash,
            kind: .action,
            symbolName: "trash",
            featureIDs: ["CMD-008", "CMD-068", "CMD-246", "CMD-309", "CMD-405", "OPS-075", "OPS-078", "OPS-080", "OPS-081", "DEV-054", "DEV-095", "DEV-105", "DEVICES-G6", "MAC-G042", "MAC-G043"],
            titleKeys: [.standard: locKey("command.file.moveToTrash.title")],
            parameterizedTitles: [.count],
            windowsShortcuts: [WS([], key: .delete), WS([.ctrl], key: .character("D"))]
        ))
        list.append(CommandDescriptor(
            id: .fileDeletePermanently,
            kind: .action,
            symbolName: "trash.slash",
            featureIDs: ["CMD-008", "CMD-068", "CMD-284", "CMD-335", "OPS-076", "DEV-097", "DEVICES-G6"],
            titleKeys: [.standard: locKey("command.file.deletePermanently.title")],
            windowsShortcuts: [WS([.shift], key: .delete)]
        ))
        list.append(CommandDescriptor(
            id: .fileRestorePreviousVersions,
            kind: .action,
            symbolName: "clock.arrow.circlepath",
            featureIDs: ["CMD-215", "PANE-130", "PANE-131", "DEV-152", "DEV-153"],
            titleKeys: [.standard: locKey("command.file.restorePreviousVersions.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileBrowseTimeMachine,
            kind: .action,
            symbolName: "clock.arrow.2.circlepath",
            featureIDs: ["CMD-076", "DEV-154", "DEV-155", "DEV-156"],
            titleKeys: [.standard: locKey("command.file.browseTimeMachine.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileRemoveProperties,
            kind: .action,
            symbolName: "eraser",
            featureIDs: ["CMD-073", "PANE-129"],
            titleKeys: [.standard: locKey("command.file.removeProperties.title")]
        ))
        list.append(CommandDescriptor(
            id: .filePrint,
            kind: .action,
            symbolName: "printer",
            featureIDs: ["CMD-104", "CMD-230", "DEV-147"],
            titleKeys: [.standard: locKey("command.file.print.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileCustomizeFolder,
            kind: .action,
            symbolName: "paintbrush",
            featureIDs: ["CMD-240", "PANE-138", "PANE-139", "PANE-140", "VIEW-073", "VIEW-156"],
            titleKeys: [.standard: locKey("command.file.customizeFolder.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileTags,
            kind: .dynamicList,
            symbolName: "tag",
            featureIDs: ["CMD-257", "VIEW-210", "MAC-G022"],
            titleKeys: [.standard: locKey("command.file.tags.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileEditTags,
            kind: .action,
            symbolName: "tag.circle",
            featureIDs: ["CMD-257", "MAC-G023", "MAC-G026"],
            titleKeys: [.standard: locKey("command.file.editTags.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileToggleFavoriteTag1,
            kind: .toggle,
            symbolName: "tag.fill",
            featureIDs: ["MAC-G024"],
            titleKeys: [.standard: locKey("command.file.toggleFavoriteTag1.title")],
            parameterizedTitles: [.nameIsTitle]
        ))
        list.append(CommandDescriptor(
            id: .fileToggleFavoriteTag2,
            kind: .toggle,
            symbolName: "tag.fill",
            featureIDs: ["MAC-G024"],
            titleKeys: [.standard: locKey("command.file.toggleFavoriteTag2.title")],
            parameterizedTitles: [.nameIsTitle]
        ))
        list.append(CommandDescriptor(
            id: .fileToggleFavoriteTag3,
            kind: .toggle,
            symbolName: "tag.fill",
            featureIDs: ["MAC-G024"],
            titleKeys: [.standard: locKey("command.file.toggleFavoriteTag3.title")],
            parameterizedTitles: [.nameIsTitle]
        ))
        list.append(CommandDescriptor(
            id: .fileToggleFavoriteTag4,
            kind: .toggle,
            symbolName: "tag.fill",
            featureIDs: ["MAC-G024"],
            titleKeys: [.standard: locKey("command.file.toggleFavoriteTag4.title")],
            parameterizedTitles: [.nameIsTitle]
        ))
        list.append(CommandDescriptor(
            id: .fileToggleFavoriteTag5,
            kind: .toggle,
            symbolName: "tag.fill",
            featureIDs: ["MAC-G024"],
            titleKeys: [.standard: locKey("command.file.toggleFavoriteTag5.title")],
            parameterizedTitles: [.nameIsTitle]
        ))
        list.append(CommandDescriptor(
            id: .fileToggleFavoriteTag6,
            kind: .toggle,
            symbolName: "tag.fill",
            featureIDs: ["MAC-G024"],
            titleKeys: [.standard: locKey("command.file.toggleFavoriteTag6.title")],
            parameterizedTitles: [.nameIsTitle]
        ))
        list.append(CommandDescriptor(
            id: .fileToggleFavoriteTag7,
            kind: .toggle,
            symbolName: "tag.fill",
            featureIDs: ["MAC-G024"],
            titleKeys: [.standard: locKey("command.file.toggleFavoriteTag7.title")],
            parameterizedTitles: [.nameIsTitle]
        ))
        list.append(CommandDescriptor(
            id: .fileRemoveAllTags,
            kind: .action,
            symbolName: "tag.slash",
            featureIDs: ["MAC-G024"],
            titleKeys: [.standard: locKey("command.file.removeAllTags.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileTakeOwnership,
            kind: .action,
            symbolName: "person.badge.key",
            featureIDs: ["DEV-160", "PANE-122"],
            titleKeys: [.standard: locKey("command.file.takeOwnership.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileManageFileMenu,
            kind: .submenu,
            symbolName: "doc.badge.ellipsis",
            featureIDs: ["CMD-205"],
            titleKeys: [.standard: locKey("command.file.manageFileMenu.title")]
        ))
        list.append(CommandDescriptor(
            id: .fileMoreOptionsMenu,
            kind: .submenu,
            symbolName: "ellipsis",
            featureIDs: ["CMD-190", "CMD-191", "CMD-192", "CMD-256", "CMD-338", "CMD-511"],
            titleKeys: [.standard: locKey("command.file.moreOptionsMenu.title")],
            windowsShortcuts: [WS([.shift], key: .function(10)), WS([.shift], gesture: .rightClick)]
        ))
    }

    private static func appendEditCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .editUndo,
            kind: .action,
            symbolName: "arrow.uturn.backward",
            featureIDs: ["CMD-013", "CMD-242", "CMD-343", "OPS-106", "OPS-108", "OPS-109", "OPS-110", "OPS-111", "DEV-104", "DEVICES-G9"],
            titleKeys: [.standard: locKey("command.edit.undo.title")],
            parameterizedTitles: [.name],
            windowsShortcuts: [WS([.ctrl], key: .character("Z"))]
        ))
        list.append(CommandDescriptor(
            id: .editRedo,
            kind: .action,
            symbolName: "arrow.uturn.forward",
            featureIDs: ["CMD-013", "CMD-242", "CMD-346", "OPS-107", "DEVICES-G9"],
            titleKeys: [.standard: locKey("command.edit.redo.title")],
            parameterizedTitles: [.name],
            windowsShortcuts: [WS([.ctrl], key: .character("Y"))]
        ))
        list.append(CommandDescriptor(
            id: .editCut,
            kind: .action,
            symbolName: "scissors",
            featureIDs: ["CMD-003", "CMD-063", "CMD-246", "CMD-340", "OPS-002", "OPS-003", "OPS-010", "VIEW-141", "MENUS-G10", "A11Y-G027"],
            titleKeys: [.standard: locKey("command.edit.cut.title")],
            parameterizedTitles: [.count, .name],
            windowsShortcuts: [WS([.ctrl], key: .character("X"))]
        ))
        list.append(CommandDescriptor(
            id: .editCopy,
            kind: .action,
            symbolName: "doc.on.doc",
            featureIDs: ["CMD-004", "CMD-061", "CMD-246", "CMD-341", "OPS-001", "OPS-010", "OPS-013", "MENUS-G10"],
            titleKeys: [.standard: locKey("command.edit.copy.title")],
            parameterizedTitles: [.count, .name],
            windowsShortcuts: [WS([.ctrl], key: .character("C")), WS([.ctrl], key: .insert)]
        ))
        list.append(CommandDescriptor(
            id: .editPaste,
            kind: .action,
            symbolName: "doc.on.clipboard",
            featureIDs: ["CMD-005", "CMD-062", "CMD-242", "CMD-246", "CMD-342", "OPS-004", "OPS-005", "OPS-007", "OPS-011", "OPS-012", "MENUS-G10"],
            titleKeys: [.standard: locKey("command.edit.paste.title"), .pasteIntoFolder: locKey("command.edit.paste.title.pasteIntoFolder")],
            parameterizedTitles: [.count],
            windowsShortcuts: [WS([.ctrl], key: .character("V")), WS([.shift], key: .insert)]
        ))
        list.append(CommandDescriptor(
            id: .editMoveItemHere,
            kind: .action,
            symbolName: "arrow.right.doc.on.clipboard",
            featureIDs: ["CMD-005", "OPS-004"],
            titleKeys: [.standard: locKey("command.edit.moveItemHere.title")],
            parameterizedTitles: [.count]
        ))
        list.append(CommandDescriptor(
            id: .editPasteAlias,
            kind: .action,
            symbolName: "arrowshape.turn.up.right.circle",
            featureIDs: ["CMD-065", "CMD-242", "OPS-009"],
            titleKeys: [.standard: locKey("command.edit.pasteAlias.title")]
        ))
        list.append(CommandDescriptor(
            id: .editPasteAsNewFile,
            kind: .action,
            symbolName: "doc.badge.plus",
            featureIDs: ["OPS-008"],
            titleKeys: [.standard: locKey("command.edit.pasteAsNewFile.title")]
        ))
        list.append(CommandDescriptor(
            id: .editPasteAndMatchStyle,
            kind: .action,
            symbolName: "doc.on.clipboard.fill",
            featureIDs: ["OPS-G002"],
            titleKeys: [.standard: locKey("command.edit.pasteAndMatchStyle.title")]
        ))
        list.append(CommandDescriptor(
            id: .editCopyAsPath,
            kind: .action,
            symbolName: "doc.plaintext",
            featureIDs: ["CMD-064", "CMD-212", "CMD-355", "OPS-014", "NAV-018", "NAV-G003", "PANE-029"],
            titleKeys: [.standard: locKey("command.edit.copyAsPath.title")],
            windowsShortcuts: [WS([.ctrl, .shift], key: .character("C"))]
        ))
        list.append(CommandDescriptor(
            id: .editCopyAsPathUnquoted,
            kind: .action,
            symbolName: "doc.plaintext.fill",
            featureIDs: ["CMD-192", "CMD-212"],
            titleKeys: [.standard: locKey("command.edit.copyAsPathUnquoted.title")]
        ))
        list.append(CommandDescriptor(
            id: .editCopyPathAsMenu,
            kind: .submenu,
            symbolName: "doc.on.doc",
            featureIDs: ["OPS-016", "CMD-212"],
            titleKeys: [.standard: locKey("command.edit.copyPathAsMenu.title")]
        ))
        list.append(CommandDescriptor(
            id: .editCopyName,
            kind: .action,
            symbolName: "textformat",
            featureIDs: ["OPS-016"],
            titleKeys: [.standard: locKey("command.edit.copyName.title")]
        ))
        list.append(CommandDescriptor(
            id: .editCopyNameWithoutExtension,
            kind: .action,
            symbolName: "textformat.alt",
            featureIDs: ["OPS-016"],
            titleKeys: [.standard: locKey("command.edit.copyNameWithoutExtension.title")]
        ))
        list.append(CommandDescriptor(
            id: .editCopyParentPath,
            kind: .action,
            symbolName: "folder",
            featureIDs: ["OPS-016"],
            titleKeys: [.standard: locKey("command.edit.copyParentPath.title")]
        ))
        list.append(CommandDescriptor(
            id: .editCopyHomeRelativePath,
            kind: .action,
            symbolName: "house",
            featureIDs: ["OPS-016"],
            titleKeys: [.standard: locKey("command.edit.copyHomeRelativePath.title")]
        ))
        list.append(CommandDescriptor(
            id: .editCopyAsUNCPath,
            kind: .action,
            symbolName: "network",
            featureIDs: ["CMD-212", "CMD-276"],
            titleKeys: [.standard: locKey("command.edit.copyAsUNCPath.title")]
        ))
        list.append(CommandDescriptor(
            id: .editCopyTo,
            kind: .dynamicList,
            symbolName: "doc.on.doc.fill",
            featureIDs: ["CMD-067", "OPS-018", "OPS-019", "OPS-124", "A11Y-G042"],
            titleKeys: [.standard: locKey("command.edit.copyTo.title")],
            suggestedShortcut: KeyShortcut(KeyChord("c", [.control, .shift, .command]))
        ))
        list.append(CommandDescriptor(
            id: .editMoveTo,
            kind: .dynamicList,
            symbolName: "arrow.right.square",
            featureIDs: ["CMD-066", "OPS-017", "OPS-019", "OPS-124", "A11Y-G042"],
            titleKeys: [.standard: locKey("command.edit.moveTo.title")],
            suggestedShortcut: KeyShortcut(KeyChord("m", [.control, .shift, .command]))
        ))
        list.append(CommandDescriptor(
            id: .editCopyToFolder,
            kind: .action,
            symbolName: "folder.badge.plus",
            featureIDs: ["CMD-067", "OPS-018"],
            titleKeys: [.standard: locKey("command.edit.copyToFolder.title")]
        ))
        list.append(CommandDescriptor(
            id: .editMoveToFolder,
            kind: .action,
            symbolName: "folder.fill.badge.plus",
            featureIDs: ["CMD-066", "OPS-017"],
            titleKeys: [.standard: locKey("command.edit.moveToFolder.title")]
        ))
        list.append(CommandDescriptor(
            id: .editCopyToOtherSide,
            kind: .action,
            symbolName: "arrow.right.doc.on.clipboard",
            featureIDs: ["TAB-084"],
            titleKeys: [.standard: locKey("command.edit.copyToOtherSide.title"), .commandBar: locKey("command.edit.copyToOtherSide.title.commandBar"), .commandBarLeading: locKey("command.edit.copyToOtherSide.title.commandBarLeading")]
        ))
        list.append(CommandDescriptor(
            id: .editMoveToOtherSide,
            kind: .action,
            symbolName: "arrowshape.right",
            featureIDs: ["TAB-084"],
            titleKeys: [.standard: locKey("command.edit.moveToOtherSide.title"), .commandBar: locKey("command.edit.moveToOtherSide.title.commandBar"), .commandBarLeading: locKey("command.edit.moveToOtherSide.title.commandBarLeading")]
        ))
        list.append(CommandDescriptor(
            id: .editShowClipboard,
            kind: .action,
            symbolName: "clipboard",
            featureIDs: ["CMD-502"],
            titleKeys: [.standard: locKey("command.edit.showClipboard.title")]
        ))
    }

    private static func appendSelectCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .selectAll,
            kind: .action,
            symbolName: "checkmark.circle",
            featureIDs: ["CMD-015", "CMD-077", "CMD-344", "OPS-112", "VIEW-188", "PANE-057", "A11Y-G024"],
            titleKeys: [.standard: locKey("command.select.all.title")],
            windowsShortcuts: [WS([.ctrl], key: .character("A"))]
        ))
        list.append(CommandDescriptor(
            id: .selectNone,
            kind: .action,
            symbolName: "circle.slash",
            featureIDs: ["CMD-015", "CMD-077", "OPS-113", "VIEW-189"],
            titleKeys: [.standard: locKey("command.select.none.title")]
        ))
        list.append(CommandDescriptor(
            id: .selectInvert,
            kind: .action,
            symbolName: "circle.lefthalf.filled",
            featureIDs: ["CMD-015", "CMD-077", "OPS-114", "VIEW-190", "A11Y-G041"],
            titleKeys: [.standard: locKey("command.select.invert.title")]
        ))
        list.append(CommandDescriptor(
            id: .selectToggleFocused,
            kind: .action,
            symbolName: "checkmark.square",
            featureIDs: ["CMD-308", "CMD-364", "OPS-116", "VIEW-186", "A11Y-G041"],
            titleKeys: [.standard: locKey("command.select.toggleFocused.title")],
            windowsShortcuts: [WS([.ctrl], key: .space)]
        ))
    }

    private static func appendViewCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .viewLayoutMenu,
            kind: .submenu,
            symbolName: "square.grid.2x2",
            featureIDs: ["CMD-010", "CMD-244", "CMD-510"],
            titleKeys: [.standard: locKey("command.view.layoutMenu.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewLayoutExtraLargeIcons,
            kind: .toggle,
            symbolName: "square.grid.2x2",
            featureIDs: ["CMD-010", "CMD-123", "CMD-315", "VIEW-001", "VIEW-002", "VIEW-010", "MENUS-G19", "MENUS-G21"],
            radioGroup: .layout,
            titleKeys: [.standard: locKey("command.view.layoutExtraLargeIcons.title")],
            windowsShortcuts: [WS([.ctrl, .shift], key: .character("1"))]
        ))
        list.append(CommandDescriptor(
            id: .viewLayoutLargeIcons,
            kind: .toggle,
            symbolName: "square.grid.3x2",
            featureIDs: ["CMD-010", "CMD-315", "VIEW-003", "VIEW-013", "PANE-103"],
            radioGroup: .layout,
            titleKeys: [.standard: locKey("command.view.layoutLargeIcons.title")],
            windowsShortcuts: [WS([.ctrl, .shift], key: .character("2"))]
        ))
        list.append(CommandDescriptor(
            id: .viewLayoutMediumIcons,
            kind: .toggle,
            symbolName: "square.grid.3x3",
            featureIDs: ["CMD-010", "CMD-315", "VIEW-004"],
            radioGroup: .layout,
            titleKeys: [.standard: locKey("command.view.layoutMediumIcons.title")],
            windowsShortcuts: [WS([.ctrl, .shift], key: .character("3"))]
        ))
        list.append(CommandDescriptor(
            id: .viewLayoutSmallIcons,
            kind: .toggle,
            symbolName: "square.grid.4x3.fill",
            featureIDs: ["CMD-010", "CMD-315", "VIEW-005"],
            radioGroup: .layout,
            titleKeys: [.standard: locKey("command.view.layoutSmallIcons.title")],
            windowsShortcuts: [WS([.ctrl, .shift], key: .character("4"))]
        ))
        list.append(CommandDescriptor(
            id: .viewLayoutList,
            kind: .toggle,
            symbolName: "list.bullet",
            featureIDs: ["CMD-010", "CMD-315", "VIEW-006"],
            radioGroup: .layout,
            titleKeys: [.standard: locKey("command.view.layoutList.title")],
            windowsShortcuts: [WS([.ctrl, .shift], key: .character("5"))]
        ))
        list.append(CommandDescriptor(
            id: .viewLayoutDetails,
            kind: .toggle,
            symbolName: "list.bullet.rectangle",
            featureIDs: ["CMD-010", "CMD-315", "VIEW-007", "VIEW-013", "PANE-103", "DEV-004"],
            radioGroup: .layout,
            titleKeys: [.standard: locKey("command.view.layoutDetails.title")],
            windowsShortcuts: [WS([.ctrl, .shift], key: .character("6"))]
        ))
        list.append(CommandDescriptor(
            id: .viewLayoutTiles,
            kind: .toggle,
            symbolName: "rectangle.grid.2x2",
            featureIDs: ["CMD-010", "CMD-315", "VIEW-008"],
            radioGroup: .layout,
            titleKeys: [.standard: locKey("command.view.layoutTiles.title")],
            windowsShortcuts: [WS([.ctrl, .shift], key: .character("7"))]
        ))
        list.append(CommandDescriptor(
            id: .viewLayoutContent,
            kind: .toggle,
            symbolName: "list.bullet.below.rectangle",
            featureIDs: ["CMD-010", "CMD-315", "VIEW-009", "VIEW-014"],
            radioGroup: .layout,
            titleKeys: [.standard: locKey("command.view.layoutContent.title")],
            windowsShortcuts: [WS([.ctrl, .shift], key: .character("8"))]
        ))
        list.append(CommandDescriptor(
            id: .viewCompact,
            kind: .toggle,
            symbolName: "rectangle.compress.vertical",
            featureIDs: ["CMD-133", "VIEW-012", "VIEW-102", "TAB-056"],
            titleKeys: [.standard: locKey("command.view.compact.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewZoomIn,
            kind: .action,
            symbolName: "plus.magnifyingglass",
            featureIDs: ["CMD-313", "VIEW-011", "PANE-061", "MENUS-G4"],
            titleKeys: [.standard: locKey("command.view.zoomIn.title")],
            windowsShortcuts: [WS([.ctrl], gesture: .mouseWheel)]
        ))
        list.append(CommandDescriptor(
            id: .viewZoomOut,
            kind: .action,
            symbolName: "minus.magnifyingglass",
            featureIDs: ["CMD-313", "VIEW-011", "PANE-061", "MENUS-G4"],
            titleKeys: [.standard: locKey("command.view.zoomOut.title")],
            windowsShortcuts: [WS([.ctrl], gesture: .mouseWheel)]
        ))
        list.append(CommandDescriptor(
            id: .viewZoomActualSize,
            kind: .action,
            symbolName: "1.magnifyingglass",
            featureIDs: ["CMD-313", "VIEW-011"],
            titleKeys: [.standard: locKey("command.view.zoomActualSize.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewTextSizeMenu,
            kind: .submenu,
            symbolName: "textformat.size",
            featureIDs: ["VIEWS-G241", "A11Y-G081"],
            titleKeys: [.standard: locKey("command.view.textSizeMenu.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewTextBigger,
            kind: .action,
            symbolName: "textformat.size.larger",
            featureIDs: ["VIEWS-G241", "A11Y-G080", "A11Y-G081", "A11Y-G083"],
            titleKeys: [.standard: locKey("command.view.textBigger.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewTextSmaller,
            kind: .action,
            symbolName: "textformat.size.smaller",
            featureIDs: ["VIEWS-G241", "A11Y-G081"],
            titleKeys: [.standard: locKey("command.view.textSmaller.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewTextDefault,
            kind: .action,
            symbolName: "textformat.size",
            featureIDs: ["VIEWS-G241", "A11Y-G081"],
            titleKeys: [.standard: locKey("command.view.textDefault.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewShowMenu,
            kind: .submenu,
            symbolName: "eye",
            featureIDs: ["CMD-010", "CMD-133"],
            titleKeys: [.standard: locKey("command.view.showMenu.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewNavigationPane,
            kind: .toggle,
            symbolName: "sidebar.left",
            featureIDs: ["CMD-010", "CMD-120", "VIEW-080", "PANE-001"],
            titleKeys: [.standard: locKey("command.view.navigationPane.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewDetailsPane,
            kind: .toggle,
            symbolName: "sidebar.right",
            featureIDs: ["CMD-018", "CMD-122", "CMD-306", "VIEW-081", "PANE-069", "A11Y-G016"],
            titleKeys: [.standard: locKey("command.view.detailsPane.title"), .commandBar: locKey("command.view.detailsPane.title.commandBar")],
            windowsShortcuts: [WS([.alt, .shift], key: .character("P"))]
        ))
        list.append(CommandDescriptor(
            id: .viewPreviewPane,
            kind: .toggle,
            symbolName: "rectangle.righthalf.inset.filled",
            featureIDs: ["CMD-121", "CMD-304", "VIEW-082", "PANE-081", "MAC-G011", "A11Y-G016"],
            titleKeys: [.standard: locKey("command.view.previewPane.title")],
            windowsShortcuts: [WS([.alt], key: .character("P"))]
        ))
        list.append(CommandDescriptor(
            id: .viewTwoFolders,
            kind: .toggle,
            symbolName: "rectangle.split.2x1",
            featureIDs: ["TAB-083"],
            titleKeys: [.standard: locKey("command.view.twoFolders.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewSwapSides,
            kind: .action,
            symbolName: "arrow.left.arrow.right",
            featureIDs: ["TAB-083"],
            titleKeys: [.standard: locKey("command.view.swapSides.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewOtherSide,
            kind: .action,
            symbolName: "arrow.left.arrow.right.square",
            featureIDs: ["TAB-083"],
            titleKeys: [.standard: locKey("command.view.otherSide.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewNavigationPaneWider,
            kind: .action,
            symbolName: "arrow.left.and.line.vertical.and.arrow.right",
            featureIDs: ["A11Y-G040", "PANE-001"],
            titleKeys: [.standard: locKey("command.view.navigationPaneWider.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewNavigationPaneNarrower,
            kind: .action,
            symbolName: "arrow.right.and.line.vertical.and.arrow.left",
            featureIDs: ["A11Y-G040", "PANE-001"],
            titleKeys: [.standard: locKey("command.view.navigationPaneNarrower.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewSidePaneWider,
            kind: .action,
            symbolName: "arrow.left.and.line.vertical.and.arrow.right",
            featureIDs: ["A11Y-G040", "PANE-069", "PANE-081"],
            titleKeys: [.standard: locKey("command.view.sidePaneWider.title"), .previewPane: locKey("command.view.sidePaneWider.title.previewPane")]
        ))
        list.append(CommandDescriptor(
            id: .viewSidePaneNarrower,
            kind: .action,
            symbolName: "arrow.right.and.line.vertical.and.arrow.left",
            featureIDs: ["A11Y-G040", "PANE-069", "PANE-081"],
            titleKeys: [.standard: locKey("command.view.sidePaneNarrower.title"), .previewPane: locKey("command.view.sidePaneNarrower.title.previewPane")]
        ))
        list.append(CommandDescriptor(
            id: .viewStatusBar,
            kind: .toggle,
            symbolName: "rectangle.bottomthird.inset.filled",
            featureIDs: ["VIEW-087", "VIEW-117", "PANE-100"],
            titleKeys: [.standard: locKey("command.view.statusBar.title"), .alternate: locKey("command.view.statusBar.title.alternate")]
        ))
        list.append(CommandDescriptor(
            id: .viewCommandBar,
            kind: .toggle,
            symbolName: "rectangle.topthird.inset.filled",
            featureIDs: ["CMD-001", "CMD-510"],
            titleKeys: [.standard: locKey("command.view.commandBar.title"), .alternate: locKey("command.view.commandBar.title.alternate")]
        ))
        list.append(CommandDescriptor(
            id: .viewAlwaysShowTabBar,
            kind: .toggle,
            symbolName: "square.on.square",
            featureIDs: ["TAB-001"],
            titleKeys: [.standard: locKey("command.view.alwaysShowTabBar.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewItemCheckBoxes,
            kind: .toggle,
            symbolName: "checkmark.square",
            featureIDs: ["CMD-128", "VIEW-083", "VIEW-119", "VIEW-191", "OPS-115"],
            titleKeys: [.standard: locKey("command.view.itemCheckBoxes.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewFileNameExtensions,
            kind: .toggle,
            symbolName: "textformat",
            featureIDs: ["CMD-129", "VIEW-084", "VIEW-108", "VIEW-212"],
            titleKeys: [.standard: locKey("command.view.fileNameExtensions.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewHiddenItems,
            kind: .toggle,
            symbolName: "eye.slash",
            featureIDs: ["CMD-130", "VIEW-085", "VIEW-106", "VIEW-140", "VIEW-212", "DEV-121", "DEV-164", "SRCH-031"],
            titleKeys: [.standard: locKey("command.view.hiddenItems.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewProtectedSystemFiles,
            kind: .toggle,
            symbolName: "lock.shield",
            featureIDs: ["CMD-130", "VIEW-110"],
            titleKeys: [.standard: locKey("command.view.protectedSystemFiles.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewHideSelected,
            kind: .toggle,
            symbolName: "eye.slash.circle",
            featureIDs: ["CMD-131", "VIEW-086", "DEV-164"],
            titleKeys: [.standard: locKey("command.view.hideSelected.title"), .alternate: locKey("command.view.hideSelected.title.alternate")]
        ))
        list.append(CommandDescriptor(
            id: .viewRefresh,
            kind: .action,
            symbolName: "arrow.clockwise",
            featureIDs: ["CMD-241", "CMD-328", "CMD-345", "NAV-073", "VIEW-203", "PANE-037", "PANE-066", "SRCH-028", "VIEWS-G261", "TABS-G13", "NAV-G023"],
            titleKeys: [.standard: locKey("command.view.refresh.title")],
            windowsShortcuts: [WS([], key: .function(5)), WS([.ctrl], key: .character("R"))]
        ))
        list.append(CommandDescriptor(
            id: .viewStop,
            kind: .action,
            symbolName: "xmark",
            featureIDs: ["NAV-022", "NAV-154", "SRCH-020", "VIEWS-G263"],
            titleKeys: [.standard: locKey("command.view.stop.title")],
            windowsShortcuts: [WS([], key: .escape)]
        ))
        list.append(CommandDescriptor(
            id: .viewViewOptions,
            kind: .toggle,
            symbolName: "slider.horizontal.3",
            featureIDs: ["CMD-504", "VIEWS-G240", "VIEWS-G242", "VIEWS-G243", "VIEWS-G244", "VIEWS-G245", "VIEWS-G246", "VIEWS-G247", "VIEWS-G251", "VIEWS-G252", "VIEWS-G253"],
            titleKeys: [.standard: locKey("command.view.viewOptions.title"), .alternate: locKey("command.view.viewOptions.title.alternate")]
        ))
        list.append(CommandDescriptor(
            id: .viewCustomizeCommandBar,
            kind: .action,
            symbolName: "slider.horizontal.below.rectangle",
            featureIDs: ["CMD-001", "CMD-048", "OPS-122"],
            titleKeys: [.standard: locKey("command.view.customizeCommandBar.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewCommandBarLabels,
            kind: .dynamicList,
            symbolName: "textformat.abc",
            featureIDs: ["CMD-001", "CMD-048"],
            titleKeys: [.standard: locKey("command.view.commandBarLabels.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewFilterMenu,
            kind: .dynamicList,
            symbolName: "line.3.horizontal.decrease.circle",
            featureIDs: ["CMD-011", "VIEW-060", "VIEW-064", "VIEW-065"],
            titleKeys: [.standard: locKey("command.view.filterMenu.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewClearFilters,
            kind: .action,
            symbolName: "xmark.circle",
            featureIDs: ["VIEW-065", "SRCH-097"],
            titleKeys: [.standard: locKey("command.view.clearFilters.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewFolderViewMenu,
            kind: .submenu,
            symbolName: "folder.badge.gearshape",
            featureIDs: ["VIEW-070", "VIEW-076", "VIEW-077"],
            titleKeys: [.standard: locKey("command.view.folderViewMenu.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewAlwaysOpenInThisView,
            kind: .toggle,
            symbolName: "pin.square",
            featureIDs: ["VIEWS-G248"],
            titleKeys: [.standard: locKey("command.view.alwaysOpenInThisView.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewOptimizeFolderFor,
            kind: .dynamicList,
            symbolName: "wand.and.stars",
            featureIDs: ["CMD-240", "VIEW-071", "VIEW-072", "VIEW-073", "PANE-138"],
            titleKeys: [.standard: locKey("command.view.optimizeFolderFor.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewApplyToFolders,
            kind: .action,
            symbolName: "square.stack.3d.down.right",
            featureIDs: ["VIEW-074", "VIEWS-G249"],
            titleKeys: [.standard: locKey("command.view.applyToFolders.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewApplyToSubfolders,
            kind: .action,
            symbolName: "arrow.down.right.circle",
            featureIDs: ["VIEW-073", "VIEWS-G249"],
            titleKeys: [.standard: locKey("command.view.applyToSubfolders.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewResetFolder,
            kind: .action,
            symbolName: "arrow.counterclockwise",
            featureIDs: ["VIEW-075", "VIEWS-G249"],
            titleKeys: [.standard: locKey("command.view.resetFolder.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewResetAllFolders,
            kind: .action,
            symbolName: "arrow.counterclockwise.circle",
            featureIDs: ["VIEW-075"],
            titleKeys: [.standard: locKey("command.view.resetAllFolders.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewExpandFolder,
            kind: .action,
            symbolName: "chevron.down",
            featureIDs: ["VIEWS-G230", "VIEWS-G231", "VIEWS-G233", "VIEWS-G236"],
            titleKeys: [.standard: locKey("command.view.expandFolder.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewCollapseFolder,
            kind: .action,
            symbolName: "chevron.right",
            featureIDs: ["VIEWS-G230", "VIEWS-G231", "VIEWS-G237"],
            titleKeys: [.standard: locKey("command.view.collapseFolder.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewExpandAllSubfolders,
            kind: .action,
            symbolName: "rectangle.expand.vertical",
            featureIDs: ["VIEWS-G231", "VIEWS-G232"],
            titleKeys: [.standard: locKey("command.view.expandAllSubfolders.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewCollapseAllFolders,
            kind: .action,
            symbolName: "rectangle.compress.vertical",
            featureIDs: ["VIEWS-G231", "VIEWS-G232", "VIEWS-G237"],
            titleKeys: [.standard: locKey("command.view.collapseAllFolders.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewCustomizeHome,
            kind: .action,
            symbolName: "house.circle",
            featureIDs: ["PANE-040", "PANE-048", "PANE-050", "PANE-054"],
            titleKeys: [.standard: locKey("command.view.customizeHome.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewGalleryCollection,
            kind: .dynamicList,
            symbolName: "photo.stack",
            featureIDs: ["CMD-032", "PANE-058"],
            titleKeys: [.standard: locKey("command.view.galleryCollection.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewManageCollection,
            kind: .action,
            symbolName: "photo.stack.fill",
            featureIDs: ["PANE-058", "PANE-059"],
            titleKeys: [.standard: locKey("command.view.manageCollection.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewArrangeBy,
            kind: .dynamicList,
            symbolName: "square.stack",
            featureIDs: ["VIEW-059", "DEV-110", "SRCH-098"],
            titleKeys: [.standard: locKey("command.view.arrangeBy.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewStatusBarFreeSpace,
            kind: .toggle,
            symbolName: "internaldrive",
            featureIDs: ["PANE-104"],
            titleKeys: [.standard: locKey("command.view.statusBarFreeSpace.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewStatusBarZoomSlider,
            kind: .toggle,
            symbolName: "slider.horizontal.below.square.filled.and.square",
            featureIDs: ["PANE-061", "PANE-104"],
            titleKeys: [.standard: locKey("command.view.statusBarZoomSlider.title")]
        ))
        list.append(CommandDescriptor(
            id: .viewSeeMore,
            kind: .submenu,
            symbolName: "ellipsis.circle",
            featureIDs: ["CMD-012", "SRCH-083", "OPS-122"],
            titleKeys: [.standard: locKey("command.view.seeMore.title")]
        ))
    }

    private static func appendSortCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .sortMenu,
            kind: .submenu,
            symbolName: "arrow.up.arrow.down",
            featureIDs: ["CMD-009", "CMD-124", "CMD-244", "VIEW-041"],
            titleKeys: [.standard: locKey("command.sort.menu.title"), .commandBar: locKey("command.sort.menu.title.commandBar")]
        ))
        list.append(CommandDescriptor(
            id: .sortByName,
            kind: .toggle,
            symbolName: "textformat.abc",
            featureIDs: ["CMD-009", "VIEW-040", "VIEW-041", "VIEW-043", "VIEW-044", "VIEW-045", "VIEW-046", "VIEW-047"],
            radioGroup: .sortKey,
            titleKeys: [.standard: locKey("command.sort.byName.title")]
        ))
        list.append(CommandDescriptor(
            id: .sortByDateModified,
            kind: .toggle,
            symbolName: "calendar",
            featureIDs: ["CMD-009", "VIEW-040", "VIEW-041"],
            radioGroup: .sortKey,
            titleKeys: [.standard: locKey("command.sort.byDateModified.title")]
        ))
        list.append(CommandDescriptor(
            id: .sortByType,
            kind: .toggle,
            symbolName: "doc",
            featureIDs: ["CMD-009", "VIEW-040", "VIEW-041"],
            radioGroup: .sortKey,
            titleKeys: [.standard: locKey("command.sort.byType.title")]
        ))
        list.append(CommandDescriptor(
            id: .sortBySize,
            kind: .toggle,
            symbolName: "ruler",
            featureIDs: ["CMD-009", "VIEW-029", "VIEW-040", "VIEW-041"],
            radioGroup: .sortKey,
            titleKeys: [.standard: locKey("command.sort.bySize.title")]
        ))
        list.append(CommandDescriptor(
            id: .sortByDateCreated,
            kind: .toggle,
            symbolName: "calendar.badge.plus",
            featureIDs: ["CMD-009", "VIEW-041"],
            radioGroup: .sortKey,
            titleKeys: [.standard: locKey("command.sort.byDateCreated.title")]
        ))
        list.append(CommandDescriptor(
            id: .sortByTags,
            kind: .toggle,
            symbolName: "tag",
            featureIDs: ["CMD-009", "VIEW-041", "VIEW-210"],
            radioGroup: .sortKey,
            titleKeys: [.standard: locKey("command.sort.byTags.title")]
        ))
        list.append(CommandDescriptor(
            id: .sortByDateAdded,
            kind: .toggle,
            symbolName: "calendar.badge.clock",
            featureIDs: ["VIEW-023", "VIEW-041", "VIEW-211"],
            radioGroup: .sortKey,
            titleKeys: [.standard: locKey("command.sort.byDateAdded.title")]
        ))
        list.append(CommandDescriptor(
            id: .sortByDateAccessed,
            kind: .toggle,
            symbolName: "clock",
            featureIDs: ["VIEW-023", "VIEW-041"],
            radioGroup: .sortKey,
            titleKeys: [.standard: locKey("command.sort.byDateAccessed.title")]
        ))
        list.append(CommandDescriptor(
            id: .sortByDateLastOpened,
            kind: .toggle,
            symbolName: "clock.arrow.circlepath",
            featureIDs: ["VIEW-023", "VIEW-041"],
            radioGroup: .sortKey,
            titleKeys: [.standard: locKey("command.sort.byDateLastOpened.title")]
        ))
        list.append(CommandDescriptor(
            id: .sortByColumn,
            kind: .dynamicList,
            symbolName: "list.bullet",
            featureIDs: ["CMD-009", "VIEW-020", "VIEW-041"],
            radioGroup: .sortKey,
            titleKeys: [.standard: locKey("command.sort.byColumn.title")],
            parameterizedTitles: [.nameIsTitle]
        ))
        list.append(CommandDescriptor(
            id: .sortMore,
            kind: .action,
            symbolName: "ellipsis",
            featureIDs: ["CMD-124", "CMD-244", "CMD-286"],
            titleKeys: [.standard: locKey("command.sort.more.title")]
        ))
        list.append(CommandDescriptor(
            id: .sortAscending,
            kind: .toggle,
            symbolName: "arrow.up",
            featureIDs: ["CMD-009", "VIEW-040"],
            radioGroup: .sortDirection,
            titleKeys: [.standard: locKey("command.sort.ascending.title")]
        ))
        list.append(CommandDescriptor(
            id: .sortDescending,
            kind: .toggle,
            symbolName: "arrow.down",
            featureIDs: ["CMD-009", "VIEW-040"],
            radioGroup: .sortDirection,
            titleKeys: [.standard: locKey("command.sort.descending.title")]
        ))
    }

    private static func appendGroupCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .groupMenu,
            kind: .submenu,
            symbolName: "rectangle.3.group",
            featureIDs: ["CMD-125", "CMD-244", "VIEW-050", "VIEW-057"],
            titleKeys: [.standard: locKey("command.group.menu.title")]
        ))
        list.append(CommandDescriptor(
            id: .groupNone,
            kind: .toggle,
            symbolName: "rectangle",
            featureIDs: ["CMD-125", "VIEW-050"],
            radioGroup: .groupKey,
            titleKeys: [.standard: locKey("command.group.none.title")]
        ))
        list.append(CommandDescriptor(
            id: .groupByName,
            kind: .toggle,
            symbolName: "textformat.abc",
            featureIDs: ["CMD-125", "VIEW-050", "VIEW-053"],
            radioGroup: .groupKey,
            titleKeys: [.standard: locKey("command.group.byName.title")]
        ))
        list.append(CommandDescriptor(
            id: .groupByDateModified,
            kind: .toggle,
            symbolName: "calendar",
            featureIDs: ["CMD-125", "VIEW-050", "VIEW-054", "VIEW-058"],
            radioGroup: .groupKey,
            titleKeys: [.standard: locKey("command.group.byDateModified.title")]
        ))
        list.append(CommandDescriptor(
            id: .groupByType,
            kind: .toggle,
            symbolName: "doc",
            featureIDs: ["CMD-125", "VIEW-050", "VIEW-056"],
            radioGroup: .groupKey,
            titleKeys: [.standard: locKey("command.group.byType.title")]
        ))
        list.append(CommandDescriptor(
            id: .groupBySize,
            kind: .toggle,
            symbolName: "ruler",
            featureIDs: ["CMD-125", "VIEW-050", "VIEW-055"],
            radioGroup: .groupKey,
            titleKeys: [.standard: locKey("command.group.bySize.title")]
        ))
        list.append(CommandDescriptor(
            id: .groupByDateCreated,
            kind: .toggle,
            symbolName: "calendar.badge.plus",
            featureIDs: ["CMD-125", "VIEW-050", "VIEW-054"],
            radioGroup: .groupKey,
            titleKeys: [.standard: locKey("command.group.byDateCreated.title")]
        ))
        list.append(CommandDescriptor(
            id: .groupByTags,
            kind: .toggle,
            symbolName: "tag",
            featureIDs: ["CMD-125", "VIEW-050", "VIEW-056"],
            radioGroup: .groupKey,
            titleKeys: [.standard: locKey("command.group.byTags.title")]
        ))
        list.append(CommandDescriptor(
            id: .groupByDateAdded,
            kind: .toggle,
            symbolName: "calendar.badge.clock",
            featureIDs: ["VIEW-050", "VIEW-054"],
            radioGroup: .groupKey,
            titleKeys: [.standard: locKey("command.group.byDateAdded.title")]
        ))
        list.append(CommandDescriptor(
            id: .groupByDateAccessed,
            kind: .toggle,
            symbolName: "clock",
            featureIDs: ["VIEW-050", "VIEW-054"],
            radioGroup: .groupKey,
            titleKeys: [.standard: locKey("command.group.byDateAccessed.title")]
        ))
        list.append(CommandDescriptor(
            id: .groupByDateLastOpened,
            kind: .toggle,
            symbolName: "clock.arrow.circlepath",
            featureIDs: ["VIEW-050", "VIEW-054"],
            radioGroup: .groupKey,
            titleKeys: [.standard: locKey("command.group.byDateLastOpened.title")]
        ))
        list.append(CommandDescriptor(
            id: .groupByColumn,
            kind: .dynamicList,
            symbolName: "list.bullet",
            featureIDs: ["CMD-125", "VIEW-050", "VIEW-056"],
            radioGroup: .groupKey,
            titleKeys: [.standard: locKey("command.group.byColumn.title")],
            parameterizedTitles: [.nameIsTitle]
        ))
        list.append(CommandDescriptor(
            id: .groupMore,
            kind: .action,
            symbolName: "ellipsis",
            featureIDs: ["CMD-125", "CMD-244", "CMD-286"],
            titleKeys: [.standard: locKey("command.group.more.title")]
        ))
        list.append(CommandDescriptor(
            id: .groupAscending,
            kind: .toggle,
            symbolName: "arrow.up",
            featureIDs: ["CMD-125"],
            radioGroup: .groupDirection,
            titleKeys: [.standard: locKey("command.group.ascending.title")]
        ))
        list.append(CommandDescriptor(
            id: .groupDescending,
            kind: .toggle,
            symbolName: "arrow.down",
            featureIDs: ["CMD-125"],
            radioGroup: .groupDirection,
            titleKeys: [.standard: locKey("command.group.descending.title")]
        ))
        list.append(CommandDescriptor(
            id: .groupCollapse,
            kind: .toggle,
            symbolName: "chevron.down",
            featureIDs: ["CMD-290", "VIEW-051", "VIEW-052", "A11Y-G006"],
            titleKeys: [.standard: locKey("command.group.collapse.title"), .alternate: locKey("command.group.collapse.title.alternate")],
            windowsShortcuts: [WS([], key: .left), WS([], key: .right)]
        ))
        list.append(CommandDescriptor(
            id: .groupCollapseAll,
            kind: .action,
            symbolName: "rectangle.compress.vertical",
            featureIDs: ["CMD-290", "CMD-361", "VIEW-052", "A11Y-G006"],
            titleKeys: [.standard: locKey("command.group.collapseAll.title")],
            windowsShortcuts: [WS([.ctrl], key: .keypadMinus)]
        ))
        list.append(CommandDescriptor(
            id: .groupExpandAll,
            kind: .action,
            symbolName: "rectangle.expand.vertical",
            featureIDs: ["CMD-290", "CMD-361", "VIEW-052"],
            titleKeys: [.standard: locKey("command.group.expandAll.title")],
            windowsShortcuts: [WS([.ctrl], key: .keypadPlus)]
        ))
        list.append(CommandDescriptor(
            id: .groupSelectAll,
            kind: .action,
            symbolName: "checkmark.circle",
            featureIDs: ["CMD-290", "VIEW-051"],
            titleKeys: [.standard: locKey("command.group.selectAll.title")],
            windowsShortcuts: [WS([], gesture: .clickGroupHeader)]
        ))
    }

    private static func appendColumnCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .columnMenu,
            kind: .submenu,
            symbolName: "tablecells",
            featureIDs: ["CMD-126", "CMD-504"],
            titleKeys: [.standard: locKey("command.column.menu.title")]
        ))
        list.append(CommandDescriptor(
            id: .columnToggle,
            kind: .dynamicList,
            symbolName: "checkmark",
            featureIDs: ["CMD-126", "CMD-285", "VIEW-020", "VIEW-021", "VIEW-023", "DEV-125"],
            titleKeys: [.standard: locKey("command.column.toggle.title")],
            parameterizedTitles: [.nameIsTitle]
        ))
        list.append(CommandDescriptor(
            id: .columnSizeToFit,
            kind: .action,
            symbolName: "arrow.left.and.right",
            featureIDs: ["CMD-285", "VIEW-025", "VIEW-026"],
            titleKeys: [.standard: locKey("command.column.sizeToFit.title")],
            windowsShortcuts: [WS([], gesture: .doubleClickColumnDivider)]
        ))
        list.append(CommandDescriptor(
            id: .columnSizeAllToFit,
            kind: .action,
            symbolName: "arrow.left.and.right.square",
            featureIDs: ["CMD-127", "CMD-285", "CMD-318", "VIEW-026", "MENUS-G4", "MENUS-G13", "A11Y-G044"],
            titleKeys: [.standard: locKey("command.column.sizeAllToFit.title")],
            windowsShortcuts: [WS([.ctrl], key: .plus)]
        ))
        list.append(CommandDescriptor(
            id: .columnChooseDetails,
            kind: .action,
            symbolName: "checklist",
            featureIDs: ["CMD-126", "CMD-286", "VIEW-022", "VIEWS-G240"],
            titleKeys: [.standard: locKey("command.column.chooseDetails.title"), .headerMenu: locKey("command.column.chooseDetails.title.headerMenu")]
        ))
        list.append(CommandDescriptor(
            id: .columnResetToDefault,
            kind: .action,
            symbolName: "arrow.counterclockwise",
            featureIDs: ["CMD-285", "VIEW-020"],
            titleKeys: [.standard: locKey("command.column.resetToDefault.title")]
        ))
        list.append(CommandDescriptor(
            id: .columnMoveLeft,
            kind: .action,
            symbolName: "arrow.left.square",
            featureIDs: ["VIEW-024", "A11Y-G043"],
            titleKeys: [.standard: locKey("command.column.moveLeft.title")],
            windowsShortcuts: [WS([], gesture: .dragColumnHeader)]
        ))
        list.append(CommandDescriptor(
            id: .columnMoveRight,
            kind: .action,
            symbolName: "arrow.right.square",
            featureIDs: ["VIEW-024", "A11Y-G043"],
            titleKeys: [.standard: locKey("command.column.moveRight.title")],
            windowsShortcuts: [WS([], gesture: .dragColumnHeader)]
        ))
        list.append(CommandDescriptor(
            id: .columnFilter,
            kind: .dynamicList,
            symbolName: "line.3.horizontal.decrease",
            featureIDs: ["CMD-292", "VIEW-060", "VIEW-061", "VIEW-062", "VIEW-063", "VIEW-064", "SRCH-095", "SRCH-096"],
            titleKeys: [.standard: locKey("command.column.filter.title")],
            parameterizedTitles: [.name],
            windowsShortcuts: [WS([], gesture: .columnHeaderMenu)]
        ))
    }

    private static func appendGoCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .goBack,
            kind: .action,
            symbolName: "chevron.backward",
            featureIDs: ["CMD-302", "CMD-371", "NAV-070", "NAV-080", "NAV-081", "NAV-091", "NAV-100", "NAV-101", "SRCH-007", "MENUS-G5", "SEARCH-G011"],
            titleKeys: [.standard: locKey("command.go.back.title")],
            windowsShortcuts: [WS([.alt], key: .left), WS([], key: .backspace), WS([], gesture: .mouseButton4)]
        ))
        list.append(CommandDescriptor(
            id: .goForward,
            kind: .action,
            symbolName: "chevron.forward",
            featureIDs: ["CMD-305", "CMD-371", "NAV-071", "NAV-100", "NAV-101", "MENUS-G5"],
            titleKeys: [.standard: locKey("command.go.forward.title")],
            windowsShortcuts: [WS([.alt], key: .right), WS([], gesture: .mouseButton5)]
        ))
        list.append(CommandDescriptor(
            id: .goUp,
            kind: .action,
            symbolName: "arrow.up",
            featureIDs: ["CMD-307", "NAV-002", "NAV-072"],
            titleKeys: [.standard: locKey("command.go.up.title")],
            windowsShortcuts: [WS([.alt], key: .up)]
        ))
        list.append(CommandDescriptor(
            id: .goEnclosingInNewTab,
            kind: .action,
            symbolName: "arrow.up.square",
            featureIDs: ["NAV-072", "CMD-505"],
            titleKeys: [.standard: locKey("command.go.enclosingInNewTab.title")]
        ))
        list.append(CommandDescriptor(
            id: .goHistory,
            kind: .dynamicList,
            symbolName: "clock",
            featureIDs: ["NAV-074", "NAV-082", "NAV-083", "NAV-084", "CMD-505"],
            titleKeys: [.standard: locKey("command.go.history.title")],
            windowsShortcuts: [WS([], gesture: .recentLocationsMenu)]
        ))
        list.append(CommandDescriptor(
            id: .goRecentFolders,
            kind: .dynamicList,
            symbolName: "clock.arrow.circlepath",
            featureIDs: ["CMD-044", "CMD-505", "NAV-141"],
            titleKeys: [.standard: locKey("command.go.recentFolders.title")]
        ))
        list.append(CommandDescriptor(
            id: .goClearRecentFolders,
            kind: .action,
            symbolName: "clear",
            featureIDs: ["CMD-044", "NAV-064"],
            titleKeys: [.standard: locKey("command.go.clearRecentFolders.title")]
        ))
        list.append(CommandDescriptor(
            id: .goFrequentFolders,
            kind: .dynamicList,
            symbolName: "chart.bar",
            featureIDs: ["CMD-046", "CMD-431", "NAV-142", "PANE-042"],
            titleKeys: [.standard: locKey("command.go.frequentFolders.title")]
        ))
        list.append(CommandDescriptor(
            id: .goPinnedFolders,
            kind: .dynamicList,
            symbolName: "pin",
            featureIDs: ["CMD-431", "CMD-509", "NAV-140", "TAB-051"],
            titleKeys: [.standard: locKey("command.go.pinnedFolders.title")]
        ))
        list.append(CommandDescriptor(
            id: .goHome,
            kind: .action,
            symbolName: "house",
            featureIDs: ["PANE-003", "PANE-040", "NAV-076", "NAV-120", "CMD-378"],
            titleKeys: [.standard: locKey("command.go.home.title")]
        ))
        list.append(CommandDescriptor(
            id: .goGallery,
            kind: .action,
            symbolName: "photo.on.rectangle",
            featureIDs: ["PANE-004", "PANE-057", "VIEW-016", "DEV-117"],
            titleKeys: [.standard: locKey("command.go.gallery.title")]
        ))
        list.append(CommandDescriptor(
            id: .goThisMac,
            kind: .action,
            symbolName: "desktopcomputer",
            featureIDs: ["PANE-007", "DEV-001", "NAV-076", "CMD-378"],
            titleKeys: [.standard: locKey("command.go.thisMac.title")]
        ))
        list.append(CommandDescriptor(
            id: .goLibraries,
            kind: .action,
            symbolName: "books.vertical",
            featureIDs: ["PANE-011", "DEV-107"],
            titleKeys: [.standard: locKey("command.go.libraries.title")]
        ))
        list.append(CommandDescriptor(
            id: .goNetwork,
            kind: .action,
            symbolName: "network",
            featureIDs: ["PANE-009", "DEV-041", "CMD-378"],
            titleKeys: [.standard: locKey("command.go.network.title")]
        ))
        list.append(CommandDescriptor(
            id: .goTags,
            kind: .dynamicList,
            symbolName: "tag",
            featureIDs: ["MAC-G020", "SEARCH-G007"],
            titleKeys: [.standard: locKey("command.go.tags.title")]
        ))
        list.append(CommandDescriptor(
            id: .goTrash,
            kind: .action,
            symbolName: "trash",
            featureIDs: ["PANE-012", "DEV-094", "CMD-505"],
            titleKeys: [.standard: locKey("command.go.trash.title")]
        ))
        list.append(CommandDescriptor(
            id: .goHomeFolder,
            kind: .action,
            symbolName: "house.fill",
            featureIDs: ["CMD-378", "DEV-113", "PANE-003"],
            titleKeys: [.standard: locKey("command.go.homeFolder.title")]
        ))
        list.append(CommandDescriptor(
            id: .goDesktop,
            kind: .action,
            symbolName: "menubar.dock.rectangle",
            featureIDs: ["CMD-378", "DEV-113"],
            titleKeys: [.standard: locKey("command.go.desktop.title")]
        ))
        list.append(CommandDescriptor(
            id: .goDocuments,
            kind: .action,
            symbolName: "doc",
            featureIDs: ["CMD-378", "DEV-113"],
            titleKeys: [.standard: locKey("command.go.documents.title")]
        ))
        list.append(CommandDescriptor(
            id: .goDownloads,
            kind: .action,
            symbolName: "arrow.down.circle",
            featureIDs: ["CMD-378", "DEV-113"],
            titleKeys: [.standard: locKey("command.go.downloads.title")]
        ))
        list.append(CommandDescriptor(
            id: .goPictures,
            kind: .action,
            symbolName: "photo",
            featureIDs: ["DEV-113"],
            titleKeys: [.standard: locKey("command.go.pictures.title")]
        ))
        list.append(CommandDescriptor(
            id: .goMusic,
            kind: .action,
            symbolName: "music.note",
            featureIDs: ["DEV-113"],
            titleKeys: [.standard: locKey("command.go.music.title")]
        ))
        list.append(CommandDescriptor(
            id: .goMovies,
            kind: .action,
            symbolName: "film",
            featureIDs: ["DEV-113"],
            titleKeys: [.standard: locKey("command.go.movies.title")]
        ))
        list.append(CommandDescriptor(
            id: .goApplications,
            kind: .action,
            symbolName: "app",
            featureIDs: ["CMD-378", "DEV-114"],
            titleKeys: [.standard: locKey("command.go.applications.title")]
        ))
        list.append(CommandDescriptor(
            id: .goUtilities,
            kind: .action,
            symbolName: "wrench.and.screwdriver",
            featureIDs: ["CMD-378", "DEV-114"],
            titleKeys: [.standard: locKey("command.go.utilities.title")]
        ))
        list.append(CommandDescriptor(
            id: .goLibrary,
            kind: .action,
            symbolName: "building.columns",
            featureIDs: ["CMD-378", "DEV-114", "VIEWS-G250"],
            titleKeys: [.standard: locKey("command.go.library.title")]
        ))
        list.append(CommandDescriptor(
            id: .goICloudDrive,
            kind: .action,
            symbolName: "icloud",
            featureIDs: ["CMD-378", "NAV-009", "DEV-061", "DEV-114"],
            titleKeys: [.standard: locKey("command.go.iCloudDrive.title")]
        ))
        list.append(CommandDescriptor(
            id: .goCloudStorage,
            kind: .dynamicList,
            symbolName: "externaldrive.badge.icloud",
            featureIDs: ["PANE-005", "DEV-061"],
            titleKeys: [.standard: locKey("command.go.cloudStorage.title")]
        ))
        list.append(CommandDescriptor(
            id: .goRecents,
            kind: .action,
            symbolName: "clock",
            featureIDs: ["CMD-378", "PANE-046", "DEV-114"],
            titleKeys: [.standard: locKey("command.go.recents.title")]
        ))
        list.append(CommandDescriptor(
            id: .goAirDrop,
            kind: .action,
            symbolName: "dot.radiowaves.left.and.right",
            featureIDs: ["CMD-378", "DEV-114", "DEV-139"],
            titleKeys: [.standard: locKey("command.go.airDrop.title")]
        ))
        list.append(CommandDescriptor(
            id: .goGoToFolder,
            kind: .action,
            symbolName: "arrow.right.circle",
            featureIDs: ["CMD-300", "CMD-378", "CMD-432", "NAV-030", "NAV-040", "NAV-041", "NAV-042", "NAV-043", "NAV-051", "DEV-050", "DEV-118"],
            titleKeys: [.standard: locKey("command.go.goToFolder.title")],
            windowsShortcuts: [WS([.alt], key: .character("D")), WS([.win], key: .character("R"))]
        ))
        list.append(CommandDescriptor(
            id: .goFindCommandOrFolder,
            kind: .action,
            symbolName: "text.magnifyingglass",
            featureIDs: ["PAL-001", "PAL-002", "PAL-003", "PAL-004", "PAL-005", "PAL-006", "PAL-007"],
            titleKeys: [.standard: locKey("command.go.findCommandOrFolder.title")]
        ))
    }

    private static func appendTabCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .tabNew,
            kind: .action,
            symbolName: "plus.rectangle.on.rectangle",
            featureIDs: ["CMD-321", "CMD-379", "TAB-002", "TAB-003", "TAB-035", "NAV-121"],
            titleKeys: [.standard: locKey("command.tab.new.title")],
            windowsShortcuts: [WS([.ctrl], key: .character("T"))]
        ))
        list.append(CommandDescriptor(
            id: .tabClose,
            kind: .action,
            symbolName: "xmark",
            featureIDs: ["CMD-045", "CMD-322", "CMD-347", "TAB-004", "TAB-005", "TAB-006", "TAB-007"],
            titleKeys: [.standard: locKey("command.tab.close.title")],
            windowsShortcuts: [WS([.ctrl], key: .character("W")), WS([.ctrl], key: .function(4)), WS([], gesture: .middleClick)]
        ))
        list.append(CommandDescriptor(
            id: .tabCloseOthers,
            kind: .action,
            symbolName: "xmark.square",
            featureIDs: ["CMD-289", "TAB-010"],
            titleKeys: [.standard: locKey("command.tab.closeOthers.title")]
        ))
        list.append(CommandDescriptor(
            id: .tabCloseToRight,
            kind: .action,
            symbolName: "arrow.right.to.line",
            featureIDs: ["CMD-289", "TAB-011"],
            titleKeys: [.standard: locKey("command.tab.closeToRight.title"), .rightToLeft: locKey("command.tab.closeToRight.title.rightToLeft")]
        ))
        list.append(CommandDescriptor(
            id: .tabDuplicate,
            kind: .action,
            symbolName: "square.on.square",
            featureIDs: ["CMD-289", "CMD-376", "TAB-009", "NAV-083"],
            titleKeys: [.standard: locKey("command.tab.duplicate.title")]
        ))
        list.append(CommandDescriptor(
            id: .tabReopenClosed,
            kind: .action,
            symbolName: "arrow.uturn.backward.square",
            featureIDs: ["CMD-289", "CMD-375", "TAB-080"],
            titleKeys: [.standard: locKey("command.tab.reopenClosed.title"), .alternate: locKey("command.tab.reopenClosed.title.alternate")]
        ))
        list.append(CommandDescriptor(
            id: .tabNext,
            kind: .action,
            symbolName: "chevron.right.square",
            featureIDs: ["CMD-323", "TAB-012", "TAB-013", "MENUS-G5", "MENUS-G20"],
            titleKeys: [.standard: locKey("command.tab.next.title")],
            windowsShortcuts: [WS([.ctrl], key: .tab)]
        ))
        list.append(CommandDescriptor(
            id: .tabPrevious,
            kind: .action,
            symbolName: "chevron.left.square",
            featureIDs: ["CMD-320", "TAB-013", "MENUS-G5", "MENUS-G23"],
            titleKeys: [.standard: locKey("command.tab.previous.title")],
            windowsShortcuts: [WS([.ctrl, .shift], key: .tab)]
        ))
        list.append(CommandDescriptor(
            id: .tabSelectMenu,
            kind: .submenu,
            symbolName: "number.square",
            featureIDs: ["TAB-014"],
            titleKeys: [.standard: locKey("command.tab.selectMenu.title")]
        ))
        list.append(CommandDescriptor(
            id: .tabSelect1,
            kind: .action,
            symbolName: "1.square",
            featureIDs: ["CMD-317", "TAB-014", "MENUS-G7"],
            titleKeys: [.standard: locKey("command.tab.select1.title")],
            windowsShortcuts: [WS([.ctrl], key: .character("1"))]
        ))
        list.append(CommandDescriptor(
            id: .tabSelect2,
            kind: .action,
            symbolName: "2.square",
            featureIDs: ["CMD-317", "TAB-014"],
            titleKeys: [.standard: locKey("command.tab.select2.title")],
            windowsShortcuts: [WS([.ctrl], key: .character("2"))]
        ))
        list.append(CommandDescriptor(
            id: .tabSelect3,
            kind: .action,
            symbolName: "3.square",
            featureIDs: ["CMD-317", "TAB-014"],
            titleKeys: [.standard: locKey("command.tab.select3.title")],
            windowsShortcuts: [WS([.ctrl], key: .character("3"))]
        ))
        list.append(CommandDescriptor(
            id: .tabSelect4,
            kind: .action,
            symbolName: "4.square",
            featureIDs: ["CMD-317", "TAB-014"],
            titleKeys: [.standard: locKey("command.tab.select4.title")],
            windowsShortcuts: [WS([.ctrl], key: .character("4"))]
        ))
        list.append(CommandDescriptor(
            id: .tabSelect5,
            kind: .action,
            symbolName: "5.square",
            featureIDs: ["CMD-317", "TAB-014"],
            titleKeys: [.standard: locKey("command.tab.select5.title")],
            windowsShortcuts: [WS([.ctrl], key: .character("5"))]
        ))
        list.append(CommandDescriptor(
            id: .tabSelect6,
            kind: .action,
            symbolName: "6.square",
            featureIDs: ["CMD-317", "TAB-014"],
            titleKeys: [.standard: locKey("command.tab.select6.title")],
            windowsShortcuts: [WS([.ctrl], key: .character("6"))]
        ))
        list.append(CommandDescriptor(
            id: .tabSelect7,
            kind: .action,
            symbolName: "7.square",
            featureIDs: ["CMD-317", "TAB-014"],
            titleKeys: [.standard: locKey("command.tab.select7.title")],
            windowsShortcuts: [WS([.ctrl], key: .character("7"))]
        ))
        list.append(CommandDescriptor(
            id: .tabSelect8,
            kind: .action,
            symbolName: "8.square",
            featureIDs: ["CMD-317", "TAB-014"],
            titleKeys: [.standard: locKey("command.tab.select8.title")],
            windowsShortcuts: [WS([.ctrl], key: .character("8"))]
        ))
        list.append(CommandDescriptor(
            id: .tabSelect9,
            kind: .action,
            symbolName: "9.square",
            featureIDs: ["CMD-317", "TAB-014"],
            titleKeys: [.standard: locKey("command.tab.select9.title"), .alternate: locKey("command.tab.select9.title.alternate")],
            windowsShortcuts: [WS([.ctrl], key: .character("9"))]
        ))
        list.append(CommandDescriptor(
            id: .tabMoveToNewWindow,
            kind: .action,
            symbolName: "macwindow.on.rectangle",
            featureIDs: ["CMD-289", "TAB-017", "TAB-081"],
            titleKeys: [.standard: locKey("command.tab.moveToNewWindow.title")],
            windowsShortcuts: [WS([], gesture: .dragTabOut)]
        ))
        list.append(CommandDescriptor(
            id: .tabMergeAllWindows,
            kind: .action,
            symbolName: "rectangle.stack",
            featureIDs: ["TAB-018", "TAB-081"],
            titleKeys: [.standard: locKey("command.tab.mergeAllWindows.title")]
        ))
        list.append(CommandDescriptor(
            id: .tabMoveLeft,
            kind: .action,
            symbolName: "arrow.left.square",
            featureIDs: ["TAB-016", "A11Y-G043"],
            titleKeys: [.standard: locKey("command.tab.moveLeft.title")]
        ))
        list.append(CommandDescriptor(
            id: .tabMoveRight,
            kind: .action,
            symbolName: "arrow.right.square",
            featureIDs: ["TAB-016", "A11Y-G043"],
            titleKeys: [.standard: locKey("command.tab.moveRight.title")]
        ))
    }

    private static func appendWindowCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .windowMinimize,
            kind: .action,
            symbolName: "dock.arrow.down.rectangle",
            featureIDs: ["TAB-054", "CMD-507"],
            titleKeys: [.standard: locKey("command.window.minimize.title")],
            windowsShortcuts: [WS([.win], key: .down)]
        ))
        list.append(CommandDescriptor(
            id: .windowMinimizeAll,
            kind: .action,
            symbolName: "dock.arrow.down.rectangle",
            featureIDs: ["TAB-054", "CMD-435"],
            titleKeys: [.standard: locKey("command.window.minimizeAll.title")],
            windowsShortcuts: [WS([.win], key: .character("M"))]
        ))
        list.append(CommandDescriptor(
            id: .windowZoom,
            kind: .action,
            symbolName: "macwindow",
            featureIDs: ["TAB-026", "TAB-054", "CMD-438"],
            titleKeys: [.standard: locKey("command.window.zoom.title")],
            windowsShortcuts: [WS([.win], key: .up)]
        ))
        list.append(CommandDescriptor(
            id: .windowFullScreen,
            kind: .toggle,
            symbolName: "arrow.up.left.and.arrow.down.right",
            featureIDs: ["CMD-330", "TAB-055", "TABS-G7"],
            titleKeys: [.standard: locKey("command.window.fullScreen.title"), .alternate: locKey("command.window.fullScreen.title.alternate")],
            windowsShortcuts: [WS([], key: .function(11))]
        ))
        list.append(CommandDescriptor(
            id: .windowMoveToMainDisplay,
            kind: .action,
            symbolName: "display",
            featureIDs: ["TABS-G2", "TABS-G5", "TABS-G9"],
            titleKeys: [.standard: locKey("command.window.moveToMainDisplay.title")],
            windowsShortcuts: [WS([.win, .shift], key: .left), WS([.win, .shift], key: .right)]
        ))
        list.append(CommandDescriptor(
            id: .windowGatherWindows,
            kind: .action,
            symbolName: "square.stack",
            featureIDs: ["TABS-G9", "TABS-G2"],
            titleKeys: [.standard: locKey("command.window.gatherWindows.title")]
        ))
        list.append(CommandDescriptor(
            id: .windowBringAllToFront,
            kind: .action,
            symbolName: "square.stack.3d.up",
            featureIDs: ["CMD-507", "TAB-047"],
            titleKeys: [.standard: locKey("command.window.bringAllToFront.title")]
        ))
        list.append(CommandDescriptor(
            id: .windowWindowList,
            kind: .dynamicList,
            symbolName: "macwindow",
            featureIDs: ["TAB-047", "TAB-048", "TAB-050", "TABS-G18"],
            titleKeys: [.standard: locKey("command.window.windowList.title")],
            parameterizedTitles: [.nameIsTitle],
            windowsShortcuts: [WS([.alt], key: .tab)]
        ))
        list.append(CommandDescriptor(
            id: .windowFileOperations,
            kind: .toggle,
            symbolName: "arrow.triangle.2.circlepath",
            featureIDs: ["OPS-041", "OPS-042", "OPS-043", "OPS-044", "OPS-045", "A11Y-G012"],
            titleKeys: [.standard: locKey("command.window.fileOperations.title")]
        ))
        list.append(CommandDescriptor(
            id: .windowFocusNextArea,
            kind: .action,
            symbolName: "arrow.right.to.line.compact",
            featureIDs: ["CMD-329", "NAV-092", "PANE-038", "A11Y-G011", "A11Y-G047", "A11Y-G049", "MENUS-G20"],
            titleKeys: [.standard: locKey("command.window.focusNextArea.title")],
            windowsShortcuts: [WS([], key: .function(6)), WS([], key: .tab)]
        ))
        list.append(CommandDescriptor(
            id: .windowFocusPreviousArea,
            kind: .action,
            symbolName: "arrow.left.to.line.compact",
            featureIDs: ["CMD-329", "NAV-092", "A11Y-G047"],
            titleKeys: [.standard: locKey("command.window.focusPreviousArea.title")],
            windowsShortcuts: [WS([.shift], key: .function(6)), WS([.shift], key: .tab)]
        ))
        list.append(CommandDescriptor(
            id: .windowShowContextMenu,
            kind: .action,
            symbolName: "contextualmenu.and.cursorarrow",
            featureIDs: ["CMD-190", "CMD-336", "CMD-366", "VIEW-192", "TAB-008", "NAV-017", "A11Y-G045", "MENUS-G16"],
            titleKeys: [.standard: locKey("command.window.showContextMenu.title")],
            windowsShortcuts: [WS([.shift], key: .function(10)), WS([], key: .menu)]
        ))
        list.append(CommandDescriptor(
            id: .windowCloseWindow,
            kind: .action,
            symbolName: "xmark.rectangle",
            featureIDs: ["CMD-045", "CMD-348", "TAB-045"],
            titleKeys: [.standard: locKey("command.window.closeWindow.title")],
            windowsShortcuts: [WS([.alt], key: .function(4))]
        ))
        list.append(CommandDescriptor(
            id: .windowCloseAll,
            kind: .action,
            symbolName: "xmark.rectangle.fill",
            featureIDs: ["CMD-045", "TAB-046"],
            titleKeys: [.standard: locKey("command.window.closeAll.title")]
        ))
    }

    private static func appendWorkspaceCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .workspaceMenu,
            kind: .submenu,
            symbolName: "rectangle.stack",
            featureIDs: ["TAB-085"],
            titleKeys: [.standard: locKey("command.workspace.menu.title")]
        ))
        list.append(CommandDescriptor(
            id: .workspaceSaveTabs,
            kind: .action,
            symbolName: "plus.rectangle.on.rectangle",
            featureIDs: ["TAB-085"],
            titleKeys: [.standard: locKey("command.workspace.saveTabs.title")]
        ))
        list.append(CommandDescriptor(
            id: .workspaceUpdate,
            kind: .action,
            symbolName: "arrow.triangle.2.circlepath",
            featureIDs: ["TAB-086"],
            titleKeys: [.standard: locKey("command.workspace.update.title")]
        ))
        list.append(CommandDescriptor(
            id: .workspaceSelect1,
            kind: .action,
            symbolName: "1.square",
            featureIDs: ["TAB-085"],
            titleKeys: [.standard: locKey("command.workspace.select1.title")]
        ))
        list.append(CommandDescriptor(
            id: .workspaceSelect2,
            kind: .action,
            symbolName: "2.square",
            featureIDs: ["TAB-085"],
            titleKeys: [.standard: locKey("command.workspace.select2.title")]
        ))
        list.append(CommandDescriptor(
            id: .workspaceSelect3,
            kind: .action,
            symbolName: "3.square",
            featureIDs: ["TAB-085"],
            titleKeys: [.standard: locKey("command.workspace.select3.title")]
        ))
        list.append(CommandDescriptor(
            id: .workspaceSelect4,
            kind: .action,
            symbolName: "4.square",
            featureIDs: ["TAB-085"],
            titleKeys: [.standard: locKey("command.workspace.select4.title")]
        ))
        list.append(CommandDescriptor(
            id: .workspaceSelect5,
            kind: .action,
            symbolName: "5.square",
            featureIDs: ["TAB-085"],
            titleKeys: [.standard: locKey("command.workspace.select5.title")]
        ))
        list.append(CommandDescriptor(
            id: .workspaceSelect6,
            kind: .action,
            symbolName: "6.square",
            featureIDs: ["TAB-085"],
            titleKeys: [.standard: locKey("command.workspace.select6.title")]
        ))
        list.append(CommandDescriptor(
            id: .workspaceSelect7,
            kind: .action,
            symbolName: "7.square",
            featureIDs: ["TAB-085"],
            titleKeys: [.standard: locKey("command.workspace.select7.title")]
        ))
        list.append(CommandDescriptor(
            id: .workspaceSelect8,
            kind: .action,
            symbolName: "8.square",
            featureIDs: ["TAB-085"],
            titleKeys: [.standard: locKey("command.workspace.select8.title")]
        ))
        list.append(CommandDescriptor(
            id: .workspaceSelect9,
            kind: .action,
            symbolName: "9.square",
            featureIDs: ["TAB-085"],
            titleKeys: [.standard: locKey("command.workspace.select9.title")]
        ))
        list.append(CommandDescriptor(
            id: .workspaceOpen,
            kind: .action,
            symbolName: "rectangle.stack",
            featureIDs: ["TAB-085"],
            titleKeys: [.standard: locKey("command.workspace.open.title")]
        ))
        list.append(CommandDescriptor(
            id: .workspaceOpenInNewWindow,
            kind: .action,
            symbolName: "macwindow.on.rectangle",
            featureIDs: ["TAB-085"],
            titleKeys: [.standard: locKey("command.workspace.openInNewWindow.title")]
        ))
        list.append(CommandDescriptor(
            id: .workspaceRename,
            kind: .action,
            symbolName: "pencil",
            featureIDs: ["TAB-086"],
            titleKeys: [.standard: locKey("command.workspace.rename.title")]
        ))
        list.append(CommandDescriptor(
            id: .workspaceSymbol,
            kind: .dynamicList,
            symbolName: "star.square",
            featureIDs: ["TAB-086"],
            titleKeys: [.standard: locKey("command.workspace.symbol.title")]
        ))
        list.append(CommandDescriptor(
            id: .workspaceMoveUp,
            kind: .action,
            symbolName: "arrow.up",
            featureIDs: ["TAB-086"],
            titleKeys: [.standard: locKey("command.workspace.moveUp.title")]
        ))
        list.append(CommandDescriptor(
            id: .workspaceMoveDown,
            kind: .action,
            symbolName: "arrow.down",
            featureIDs: ["TAB-086"],
            titleKeys: [.standard: locKey("command.workspace.moveDown.title")]
        ))
        list.append(CommandDescriptor(
            id: .workspaceDelete,
            kind: .action,
            symbolName: "trash",
            featureIDs: ["TAB-086"],
            titleKeys: [.standard: locKey("command.workspace.delete.title")]
        ))
    }

    private static func appendAddressCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .addressEdit,
            kind: .action,
            symbolName: "character.cursor.ibeam",
            featureIDs: ["CMD-288", "CMD-300", "CMD-311", "NAV-015", "NAV-030", "NAV-031", "NAV-032", "NAV-033", "NAV-034", "NAV-036", "NAV-046", "NAV-048", "NAV-049", "NAV-052"],
            titleKeys: [.standard: locKey("command.address.edit.title")],
            windowsShortcuts: [WS([.ctrl], key: .character("L")), WS([.alt], key: .character("D"))]
        ))
        list.append(CommandDescriptor(
            id: .addressShowHistory,
            kind: .action,
            symbolName: "chevron.down.circle",
            featureIDs: ["CMD-327", "NAV-060", "NAV-062", "NAV-063"],
            titleKeys: [.standard: locKey("command.address.showHistory.title")],
            windowsShortcuts: [WS([], key: .function(4)), WS([.alt], key: .down)]
        ))
        list.append(CommandDescriptor(
            id: .addressMenu,
            kind: .submenu,
            symbolName: "menubar.rectangle",
            featureIDs: ["CMD-288", "NAV-017"],
            titleKeys: [.standard: locKey("command.address.menu.title")]
        ))
        list.append(CommandDescriptor(
            id: .addressCopyAddress,
            kind: .action,
            symbolName: "doc.on.doc",
            featureIDs: ["CMD-288", "NAV-017", "NAV-018", "OPS-015"],
            titleKeys: [.standard: locKey("command.address.copyAddress.title")]
        ))
        list.append(CommandDescriptor(
            id: .addressCopyAddressAsText,
            kind: .action,
            symbolName: "doc.plaintext",
            featureIDs: ["CMD-288", "NAV-018"],
            titleKeys: [.standard: locKey("command.address.copyAddressAsText.title")]
        ))
        list.append(CommandDescriptor(
            id: .addressPasteAndGo,
            kind: .action,
            symbolName: "arrow.right.doc.on.clipboard",
            featureIDs: ["NAV-035"],
            titleKeys: [.standard: locKey("command.address.pasteAndGo.title")]
        ))
        list.append(CommandDescriptor(
            id: .addressClearHistory,
            kind: .action,
            symbolName: "clear",
            featureIDs: ["CMD-044", "NAV-064", "NAV-065"],
            titleKeys: [.standard: locKey("command.address.clearHistory.title")]
        ))
    }

    private static func appendSearchCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .searchMenu,
            kind: .submenu,
            symbolName: "magnifyingglass",
            featureIDs: ["CMD-503"],
            titleKeys: [.standard: locKey("command.search.menu.title")]
        ))
        list.append(CommandDescriptor(
            id: .searchFind,
            kind: .action,
            symbolName: "magnifyingglass",
            featureIDs: ["CMD-310", "CMD-326", "SRCH-001", "SRCH-002", "SRCH-003", "SRCH-005", "SRCH-008", "SRCH-009", "SRCH-014", "SRCH-107", "SEARCH-G001", "SEARCH-G003", "SEARCH-G004", "PANE-052", "A11Y-G023"],
            titleKeys: [.standard: locKey("command.search.find.title")],
            windowsShortcuts: [WS([.ctrl], key: .character("F")), WS([.ctrl], key: .character("E")), WS([], key: .function(3))]
        ))
        list.append(CommandDescriptor(
            id: .searchFindInThisMac,
            kind: .action,
            symbolName: "desktopcomputer",
            featureIDs: ["SRCH-012", "SEARCH-G004"],
            titleKeys: [.standard: locKey("command.search.findInThisMac.title")]
        ))
        list.append(CommandDescriptor(
            id: .searchFindInCurrentFolder,
            kind: .action,
            symbolName: "folder",
            featureIDs: ["SRCH-010", "SEARCH-G002", "SEARCH-G004"],
            titleKeys: [.standard: locKey("command.search.findInCurrentFolder.title")],
            parameterizedTitles: [.name]
        ))
        list.append(CommandDescriptor(
            id: .searchScopeMenu,
            kind: .submenu,
            symbolName: "scope",
            featureIDs: ["CMD-140", "SRCH-074"],
            titleKeys: [.standard: locKey("command.search.scopeMenu.title")]
        ))
        list.append(CommandDescriptor(
            id: .searchScopeThisMac,
            kind: .toggle,
            symbolName: "desktopcomputer",
            featureIDs: ["CMD-140", "SRCH-012", "SRCH-074"],
            radioGroup: .searchScope,
            titleKeys: [.standard: locKey("command.search.scopeThisMac.title")]
        ))
        list.append(CommandDescriptor(
            id: .searchScopeCurrentFolder,
            kind: .toggle,
            symbolName: "folder",
            featureIDs: ["CMD-140", "SRCH-011", "SRCH-074"],
            radioGroup: .searchScope,
            titleKeys: [.standard: locKey("command.search.scopeCurrentFolder.title")]
        ))
        list.append(CommandDescriptor(
            id: .searchScopeAllSubfolders,
            kind: .toggle,
            symbolName: "folder.fill",
            featureIDs: ["CMD-140", "SRCH-010", "SRCH-074"],
            radioGroup: .searchScope,
            titleKeys: [.standard: locKey("command.search.scopeAllSubfolders.title")]
        ))
        list.append(CommandDescriptor(
            id: .searchScopeShared,
            kind: .toggle,
            symbolName: "server.rack",
            featureIDs: ["SEARCH-G005", "SRCH-016"],
            radioGroup: .searchScope,
            titleKeys: [.standard: locKey("command.search.scopeShared.title")]
        ))
        list.append(CommandDescriptor(
            id: .searchScopeCustom,
            kind: .toggle,
            symbolName: "folder.badge.questionmark",
            featureIDs: ["CMD-140", "SRCH-013"],
            radioGroup: .searchScope,
            titleKeys: [.standard: locKey("command.search.scopeCustom.title")]
        ))
        list.append(CommandDescriptor(
            id: .searchSearchAgainIn,
            kind: .dynamicList,
            symbolName: "arrow.clockwise.circle",
            featureIDs: ["CMD-140", "SRCH-013", "SRCH-015", "SRCH-074"],
            titleKeys: [.standard: locKey("command.search.searchAgainIn.title")]
        ))
        list.append(CommandDescriptor(
            id: .searchOptionsMenu,
            kind: .submenu,
            symbolName: "slider.horizontal.3",
            featureIDs: ["CMD-029", "CMD-141", "SRCH-073", "SRCH-082"],
            titleKeys: [.standard: locKey("command.search.optionsMenu.title")]
        ))
        list.append(CommandDescriptor(
            id: .searchDateModified,
            kind: .dynamicList,
            symbolName: "calendar",
            featureIDs: ["CMD-029", "CMD-141", "SRCH-053", "SRCH-054", "SRCH-075"],
            titleKeys: [.standard: locKey("command.search.dateModified.title")]
        ))
        list.append(CommandDescriptor(
            id: .searchKind,
            kind: .dynamicList,
            symbolName: "square.stack.3d.up",
            featureIDs: ["CMD-029", "SRCH-051", "SRCH-076"],
            titleKeys: [.standard: locKey("command.search.kind.title")]
        ))
        list.append(CommandDescriptor(
            id: .searchSize,
            kind: .dynamicList,
            symbolName: "ruler",
            featureIDs: ["CMD-029", "SRCH-052", "SRCH-077"],
            titleKeys: [.standard: locKey("command.search.size.title")]
        ))
        list.append(CommandDescriptor(
            id: .searchOtherProperties,
            kind: .dynamicList,
            symbolName: "list.bullet",
            featureIDs: ["CMD-029", "SRCH-041", "SRCH-078"],
            titleKeys: [.standard: locKey("command.search.otherProperties.title")]
        ))
        list.append(CommandDescriptor(
            id: .searchAdvancedMenu,
            kind: .submenu,
            symbolName: "gearshape",
            featureIDs: ["CMD-142", "SRCH-080"],
            titleKeys: [.standard: locKey("command.search.advancedMenu.title")]
        ))
        list.append(CommandDescriptor(
            id: .searchIncludeFileContents,
            kind: .toggle,
            symbolName: "doc.text.magnifyingglass",
            featureIDs: ["CMD-142", "SRCH-059", "SRCH-066", "SRCH-072", "VIEW-138"],
            titleKeys: [.standard: locKey("command.search.includeFileContents.title")]
        ))
        list.append(CommandDescriptor(
            id: .searchIncludeSystemFiles,
            kind: .toggle,
            symbolName: "gearshape.2",
            featureIDs: ["CMD-142", "SRCH-067", "SRCH-070", "VIEW-135", "VIEW-136"],
            titleKeys: [.standard: locKey("command.search.includeSystemFiles.title")]
        ))
        list.append(CommandDescriptor(
            id: .searchIncludeZippedFolders,
            kind: .toggle,
            symbolName: "doc.zipper",
            featureIDs: ["CMD-142", "SRCH-017", "SRCH-068", "VIEW-137"],
            titleKeys: [.standard: locKey("command.search.includeZippedFolders.title")]
        ))
        list.append(CommandDescriptor(
            id: .searchChangeIndexedLocations,
            kind: .action,
            symbolName: "externaldrive.badge.checkmark",
            featureIDs: ["CMD-142", "SRCH-069", "SRCH-100", "SRCH-102", "SRCH-103"],
            titleKeys: [.standard: locKey("command.search.changeIndexedLocations.title")]
        ))
        list.append(CommandDescriptor(
            id: .searchRecentSearches,
            kind: .dynamicList,
            symbolName: "clock.arrow.circlepath",
            featureIDs: ["CMD-142", "SRCH-079", "SRCH-084", "SRCH-085", "SRCH-087"],
            titleKeys: [.standard: locKey("command.search.recentSearches.title")]
        ))
        list.append(CommandDescriptor(
            id: .searchClearHistory,
            kind: .action,
            symbolName: "clear",
            featureIDs: ["CMD-142", "SRCH-086"],
            titleKeys: [.standard: locKey("command.search.clearHistory.title")]
        ))
        list.append(CommandDescriptor(
            id: .searchSave,
            kind: .action,
            symbolName: "square.and.arrow.down",
            featureIDs: ["CMD-029", "CMD-142", "SRCH-081", "SRCH-089", "SRCH-090", "SRCH-091", "SEARCH-G016"],
            titleKeys: [.standard: locKey("command.search.save.title")]
        ))
        list.append(CommandDescriptor(
            id: .searchCopyLink,
            kind: .action,
            symbolName: "link",
            featureIDs: ["SRCH-092", "SEARCH-G016"],
            titleKeys: [.standard: locKey("command.search.copyLink.title")]
        ))
        list.append(CommandDescriptor(
            id: .searchShowAllWithColor,
            kind: .action,
            symbolName: "swatchpalette",
            featureIDs: ["SEARCH-G013"],
            titleKeys: [.standard: locKey("command.search.showAllWithColor.title")]
        ))
        list.append(CommandDescriptor(
            id: .searchSyntaxHelp,
            kind: .action,
            symbolName: "text.magnifyingglass",
            featureIDs: ["SRCH-040", "SRCH-082"],
            titleKeys: [.standard: locKey("command.search.syntaxHelp.title")]
        ))
        list.append(CommandDescriptor(
            id: .searchClose,
            kind: .action,
            symbolName: "xmark.circle",
            featureIDs: ["CMD-143", "SRCH-004", "SRCH-030", "SRCH-083"],
            titleKeys: [.standard: locKey("command.search.close.title")],
            windowsShortcuts: [WS([], key: .escape)]
        ))
        list.append(CommandDescriptor(
            id: .searchInNewTab,
            kind: .action,
            symbolName: "rectangle.badge.plus",
            featureIDs: ["SRCH-109", "SEARCH-G017"],
            titleKeys: [.standard: locKey("command.search.inNewTab.title")]
        ))
    }

    private static func appendNavCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .navMenu,
            kind: .submenu,
            symbolName: "sidebar.left",
            featureIDs: ["CMD-120", "CMD-504"],
            titleKeys: [.standard: locKey("command.nav.menu.title")]
        ))
        list.append(CommandDescriptor(
            id: .navExpandToCurrentFolder,
            kind: .action,
            symbolName: "arrow.down.to.line",
            featureIDs: ["CMD-316", "NAV-130", "PANE-021", "VIEW-123", "A11Y-G007"],
            titleKeys: [.standard: locKey("command.nav.expandToCurrentFolder.title")],
            windowsShortcuts: [WS([.ctrl, .shift], key: .character("E"))]
        ))
        list.append(CommandDescriptor(
            id: .navExpandToOpenFolder,
            kind: .toggle,
            symbolName: "arrow.triangle.branch",
            featureIDs: ["CMD-120", "NAV-131", "PANE-020", "VIEW-123"],
            titleKeys: [.standard: locKey("command.nav.expandToOpenFolder.title")]
        ))
        list.append(CommandDescriptor(
            id: .navShowAllFolders,
            kind: .toggle,
            symbolName: "list.bullet.indent",
            featureIDs: ["CMD-120", "PANE-013", "VIEW-124"],
            titleKeys: [.standard: locKey("command.nav.showAllFolders.title")]
        ))
        list.append(CommandDescriptor(
            id: .navShowLibraries,
            kind: .toggle,
            symbolName: "books.vertical",
            featureIDs: ["CMD-120", "PANE-011", "VIEW-125"],
            titleKeys: [.standard: locKey("command.nav.showLibraries.title")]
        ))
        list.append(CommandDescriptor(
            id: .navShowHome,
            kind: .toggle,
            symbolName: "house",
            featureIDs: ["CMD-281", "PANE-017"],
            titleKeys: [.standard: locKey("command.nav.showHome.title")]
        ))
        list.append(CommandDescriptor(
            id: .navShowGallery,
            kind: .toggle,
            symbolName: "photo.on.rectangle",
            featureIDs: ["CMD-281", "PANE-017"],
            titleKeys: [.standard: locKey("command.nav.showGallery.title")]
        ))
        list.append(CommandDescriptor(
            id: .navShowThisMac,
            kind: .toggle,
            symbolName: "desktopcomputer",
            featureIDs: ["PANE-017", "VIEW-127"],
            titleKeys: [.standard: locKey("command.nav.showThisMac.title")]
        ))
        list.append(CommandDescriptor(
            id: .navShowNetwork,
            kind: .toggle,
            symbolName: "network",
            featureIDs: ["CMD-281", "PANE-017", "VIEW-126"],
            titleKeys: [.standard: locKey("command.nav.showNetwork.title")]
        ))
        list.append(CommandDescriptor(
            id: .navShowTags,
            kind: .toggle,
            symbolName: "tag",
            featureIDs: ["MAC-G020"],
            titleKeys: [.standard: locKey("command.nav.showTags.title")]
        ))
        list.append(CommandDescriptor(
            id: .navShowWorkspaces,
            kind: .toggle,
            symbolName: "rectangle.stack",
            featureIDs: ["TAB-085"],
            titleKeys: [.standard: locKey("command.nav.showWorkspaces.title")]
        ))
        list.append(CommandDescriptor(
            id: .navShowServers,
            kind: .toggle,
            symbolName: "server.rack",
            featureIDs: ["SRV-001"],
            titleKeys: [.standard: locKey("command.nav.showServers.title")]
        ))
        list.append(CommandDescriptor(
            id: .navShowTrash,
            kind: .toggle,
            symbolName: "trash",
            featureIDs: ["CMD-281", "PANE-017"],
            titleKeys: [.standard: locKey("command.nav.showTrash.title")]
        ))
        list.append(CommandDescriptor(
            id: .navSettings,
            kind: .action,
            symbolName: "gearshape",
            featureIDs: ["CMD-281", "PANE-017", "PANE-036"],
            titleKeys: [.standard: locKey("command.nav.settings.title")]
        ))
        list.append(CommandDescriptor(
            id: .navExpand,
            kind: .action,
            symbolName: "chevron.down",
            featureIDs: ["CMD-333", "CMD-360", "PANE-018", "PANE-022", "PANE-023", "A11Y-G007"],
            titleKeys: [.standard: locKey("command.nav.expand.title")],
            windowsShortcuts: [WS([], key: .right), WS([], key: .keypadPlus)]
        ))
        list.append(CommandDescriptor(
            id: .navCollapse,
            kind: .action,
            symbolName: "chevron.right",
            featureIDs: ["CMD-332", "CMD-360", "PANE-022", "PANE-023"],
            titleKeys: [.standard: locKey("command.nav.collapse.title")],
            windowsShortcuts: [WS([], key: .left), WS([], key: .keypadMinus)]
        ))
        list.append(CommandDescriptor(
            id: .navExpandAll,
            kind: .action,
            symbolName: "rectangle.expand.vertical",
            featureIDs: ["CMD-359", "PANE-023"],
            titleKeys: [.standard: locKey("command.nav.expandAll.title")],
            windowsShortcuts: [WS([], key: .keypadMultiply)]
        ))
        list.append(CommandDescriptor(
            id: .navCollapseAll,
            kind: .action,
            symbolName: "rectangle.compress.vertical",
            featureIDs: ["PANE-023"],
            titleKeys: [.standard: locKey("command.nav.collapseAll.title")]
        ))
        list.append(CommandDescriptor(
            id: .navMovePinUp,
            kind: .action,
            symbolName: "arrow.up.circle",
            featureIDs: ["PANE-028", "PANE-030", "A11Y-G043"],
            titleKeys: [.standard: locKey("command.nav.movePinUp.title")],
            windowsShortcuts: [WS([], gesture: .dragPin)]
        ))
        list.append(CommandDescriptor(
            id: .navMovePinDown,
            kind: .action,
            symbolName: "arrow.down.circle",
            featureIDs: ["PANE-028", "PANE-030", "A11Y-G043"],
            titleKeys: [.standard: locKey("command.nav.movePinDown.title")],
            windowsShortcuts: [WS([], gesture: .dragPin)]
        ))
        list.append(CommandDescriptor(
            id: .navResetDefaultPins,
            kind: .action,
            symbolName: "pin.circle",
            featureIDs: ["PANE-006", "PANE-030"],
            titleKeys: [.standard: locKey("command.nav.resetDefaultPins.title")]
        ))
        list.append(CommandDescriptor(
            id: .navMoveSectionUp,
            kind: .action,
            symbolName: "arrow.up",
            featureIDs: ["PANE-169", "A11Y-G043"],
            titleKeys: [.standard: locKey("command.nav.moveSectionUp.title")]
        ))
        list.append(CommandDescriptor(
            id: .navMoveSectionDown,
            kind: .action,
            symbolName: "arrow.down",
            featureIDs: ["PANE-169", "A11Y-G043"],
            titleKeys: [.standard: locKey("command.nav.moveSectionDown.title")]
        ))
        list.append(CommandDescriptor(
            id: .navResetSectionOrder,
            kind: .action,
            symbolName: "arrow.up.arrow.down.circle",
            featureIDs: ["PANE-169"],
            titleKeys: [.standard: locKey("command.nav.resetSectionOrder.title")]
        ))
        list.append(CommandDescriptor(
            id: .navImportFinderFavorites,
            kind: .action,
            symbolName: "square.and.arrow.down.on.square",
            featureIDs: ["MAC-G030", "MAC-G031"],
            titleKeys: [.standard: locKey("command.nav.importFinderFavorites.title")]
        ))
        list.append(CommandDescriptor(
            id: .navRenameTag,
            kind: .action,
            symbolName: "tag",
            featureIDs: ["MAC-G022", "MAC-G023", "SEARCH-G014"],
            titleKeys: [.standard: locKey("command.nav.renameTag.title")]
        ))
        list.append(CommandDescriptor(
            id: .navDeleteTag,
            kind: .action,
            symbolName: "tag.slash",
            featureIDs: ["MAC-G023", "SEARCH-G014"],
            titleKeys: [.standard: locKey("command.nav.deleteTag.title")]
        ))
        list.append(CommandDescriptor(
            id: .navTagColor,
            kind: .dynamicList,
            symbolName: "paintpalette",
            featureIDs: ["MAC-G022", "SEARCH-G013"],
            titleKeys: [.standard: locKey("command.nav.tagColor.title")]
        ))
        list.append(CommandDescriptor(
            id: .navRemoveFromNavigationPane,
            kind: .action,
            symbolName: "minus.circle",
            featureIDs: ["MAC-G020", "CMD-287"],
            titleKeys: [.standard: locKey("command.nav.removeFromNavigationPane.title")]
        ))
    }

    private static func appendTagCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .tagAddToFavorites,
            kind: .action,
            symbolName: "star",
            featureIDs: ["MAC-G020", "MAC-G022", "MAC-G024"],
            titleKeys: [.standard: locKey("command.tag.addToFavorites.title")]
        ))
        list.append(CommandDescriptor(
            id: .tagRemoveFromFavorites,
            kind: .action,
            symbolName: "star.slash",
            featureIDs: ["MAC-G020", "MAC-G022", "MAC-G024"],
            titleKeys: [.standard: locKey("command.tag.removeFromFavorites.title")]
        ))
    }

    private static func appendShareCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .shareShare,
            kind: .action,
            symbolName: "square.and.arrow.up",
            featureIDs: ["CMD-007", "CMD-019", "CMD-100", "CMD-228", "CMD-246", "DEV-138", "PANE-074"],
            titleKeys: [.standard: locKey("command.share.share.title")]
        ))
        list.append(CommandDescriptor(
            id: .shareShareMenu,
            kind: .dynamicList,
            symbolName: "square.and.arrow.up",
            featureIDs: ["CMD-007", "CMD-257", "DEV-138", "CMD-100"],
            titleKeys: [.standard: locKey("command.share.shareMenu.title")]
        ))
        list.append(CommandDescriptor(
            id: .shareAirDrop,
            kind: .action,
            symbolName: "dot.radiowaves.left.and.right",
            featureIDs: ["CMD-218", "CMD-228", "CMD-229", "DEV-139", "DEV-143"],
            titleKeys: [.standard: locKey("command.share.airDrop.title")]
        ))
        list.append(CommandDescriptor(
            id: .shareEmail,
            kind: .action,
            symbolName: "envelope",
            featureIDs: ["CMD-101", "CMD-216", "DEV-141"],
            titleKeys: [.standard: locKey("command.share.email.title")]
        ))
        list.append(CommandDescriptor(
            id: .shareSendToMenu,
            kind: .submenu,
            symbolName: "paperplane",
            featureIDs: ["CMD-209", "OPS-020", "DEV-120", "DEV-142"],
            titleKeys: [.standard: locKey("command.share.sendToMenu.title")]
        ))
        list.append(CommandDescriptor(
            id: .shareSendToCompressedFolder,
            kind: .action,
            symbolName: "doc.zipper",
            featureIDs: ["CMD-102", "CMD-210", "DEV-086"],
            titleKeys: [.standard: locKey("command.share.sendToCompressedFolder.title")]
        ))
        list.append(CommandDescriptor(
            id: .shareSendToDesktop,
            kind: .action,
            symbolName: "menubar.dock.rectangle",
            featureIDs: ["CMD-211", "CMD-274"],
            titleKeys: [.standard: locKey("command.share.sendToDesktop.title"), .createAliasOnDesktop: locKey("command.share.sendToDesktop.title.createAliasOnDesktop")]
        ))
        list.append(CommandDescriptor(
            id: .shareSendToDocuments,
            kind: .action,
            symbolName: "doc",
            featureIDs: ["CMD-213"],
            titleKeys: [.standard: locKey("command.share.sendToDocuments.title")]
        ))
        list.append(CommandDescriptor(
            id: .shareSendToBluetooth,
            kind: .action,
            symbolName: "wave.3.right",
            featureIDs: ["CMD-218"],
            titleKeys: [.standard: locKey("command.share.sendToBluetooth.title")]
        ))
        list.append(CommandDescriptor(
            id: .shareSendToVolume,
            kind: .dynamicList,
            symbolName: "externaldrive",
            featureIDs: ["CMD-220"],
            titleKeys: [.standard: locKey("command.share.sendToVolume.title")],
            parameterizedTitles: [.nameIsTitle]
        ))
        list.append(CommandDescriptor(
            id: .shareSendToCustom,
            kind: .dynamicList,
            symbolName: "folder",
            featureIDs: ["CMD-209", "DEV-120"],
            titleKeys: [.standard: locKey("command.share.sendToCustom.title")],
            parameterizedTitles: [.nameIsTitle]
        ))
        list.append(CommandDescriptor(
            id: .shareCustomizeSendTo,
            kind: .action,
            symbolName: "slider.horizontal.3",
            featureIDs: ["CMD-209", "DEV-120"],
            titleKeys: [.standard: locKey("command.share.customizeSendTo.title")]
        ))
        list.append(CommandDescriptor(
            id: .shareGiveAccessMenu,
            kind: .submenu,
            symbolName: "person.2",
            featureIDs: ["CMD-106", "CMD-222", "DEV-056"],
            titleKeys: [.standard: locKey("command.share.giveAccessMenu.title")]
        ))
        list.append(CommandDescriptor(
            id: .shareRemoveAccess,
            kind: .action,
            symbolName: "person.2.slash",
            featureIDs: ["CMD-106", "CMD-222"],
            titleKeys: [.standard: locKey("command.share.removeAccess.title")]
        ))
        list.append(CommandDescriptor(
            id: .shareSpecificPeople,
            kind: .action,
            symbolName: "person.badge.plus",
            featureIDs: ["CMD-106", "DEV-056", "PANE-137"],
            titleKeys: [.standard: locKey("command.share.specificPeople.title")]
        ))
        list.append(CommandDescriptor(
            id: .shareAdvancedSharing,
            kind: .action,
            symbolName: "person.2.badge.gearshape",
            featureIDs: ["CMD-107", "CMD-222", "DEV-056", "PANE-137", "PANE-152"],
            titleKeys: [.standard: locKey("command.share.advancedSharing.title")]
        ))
    }

    private static func appendArchiveCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .archiveCompressToMenu,
            kind: .submenu,
            symbolName: "doc.zipper",
            featureIDs: ["CMD-102", "CMD-208"],
            titleKeys: [.standard: locKey("command.archive.compressToMenu.title")],
            parameterizedTitles: [.count]
        ))
        list.append(CommandDescriptor(
            id: .archiveCompressToZip,
            kind: .action,
            symbolName: "doc.zipper",
            featureIDs: ["CMD-102", "CMD-208", "CMD-210", "DEV-086", "DEV-089", "DEV-091"],
            titleKeys: [.standard: locKey("command.archive.compressToZip.title"), .compressToZipFile: locKey("command.archive.compressToZip.title.compressToZipFile")]
        ))
        list.append(CommandDescriptor(
            id: .archiveCompressTo7z,
            kind: .action,
            symbolName: "doc.zipper",
            featureIDs: ["CMD-208", "DEV-087"],
            titleKeys: [.standard: locKey("command.archive.compressTo7z.title")]
        ))
        list.append(CommandDescriptor(
            id: .archiveCompressToTar,
            kind: .action,
            symbolName: "doc.zipper",
            featureIDs: ["CMD-208", "DEV-087"],
            titleKeys: [.standard: locKey("command.archive.compressToTar.title")]
        ))
        list.append(CommandDescriptor(
            id: .archiveCompressWithOptions,
            kind: .action,
            symbolName: "slider.horizontal.3",
            featureIDs: ["CMD-208", "DEV-088", "DEV-092"],
            titleKeys: [.standard: locKey("command.archive.compressWithOptions.title")]
        ))
        list.append(CommandDescriptor(
            id: .archiveExtractAll,
            kind: .action,
            symbolName: "archivebox",
            featureIDs: ["CMD-022", "CMD-164", "CMD-233", "DEV-083", "DEV-085", "DEV-090", "DEV-093"],
            titleKeys: [.standard: locKey("command.archive.extractAll.title")]
        ))
        list.append(CommandDescriptor(
            id: .archiveExtractHere,
            kind: .action,
            symbolName: "archivebox.fill",
            featureIDs: ["DEV-084"],
            titleKeys: [.standard: locKey("command.archive.extractHere.title")]
        ))
        list.append(CommandDescriptor(
            id: .archiveExtractToFolderNamed,
            kind: .action,
            symbolName: "archivebox.circle",
            featureIDs: ["DEV-084"],
            titleKeys: [.standard: locKey("command.archive.extractToFolderNamed.title")],
            parameterizedTitles: [.name]
        ))
        list.append(CommandDescriptor(
            id: .archiveExtractToMenu,
            kind: .dynamicList,
            symbolName: "archivebox",
            featureIDs: ["CMD-164", "DEV-081"],
            titleKeys: [.standard: locKey("command.archive.extractToMenu.title")]
        ))
        list.append(CommandDescriptor(
            id: .archiveDeleteFromArchive,
            kind: .action,
            symbolName: "trash",
            featureIDs: ["CMD-294", "DEV-082"],
            titleKeys: [.standard: locKey("command.archive.deleteFromArchive.title")],
            windowsShortcuts: [WS([], key: .delete)]
        ))
        list.append(CommandDescriptor(
            id: .archiveFilenameEncoding,
            kind: .dynamicList,
            symbolName: "textformat.abc.dottedunderline",
            featureIDs: ["DEV-089"],
            titleKeys: [.standard: locKey("command.archive.filenameEncoding.title")]
        ))
    }

    private static func appendImageCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .imageMenu,
            kind: .submenu,
            symbolName: "photo",
            featureIDs: ["CMD-501"],
            titleKeys: [.standard: locKey("command.image.menu.title")]
        ))
        list.append(CommandDescriptor(
            id: .imageRotateLeft,
            kind: .action,
            symbolName: "rotate.left",
            featureIDs: ["CMD-021", "CMD-144", "CMD-232", "DEV-145", "PANE-065"],
            titleKeys: [.standard: locKey("command.image.rotateLeft.title")]
        ))
        list.append(CommandDescriptor(
            id: .imageRotateRight,
            kind: .action,
            symbolName: "rotate.right",
            featureIDs: ["CMD-021", "CMD-144", "CMD-232", "DEV-145", "PANE-065"],
            titleKeys: [.standard: locKey("command.image.rotateRight.title")]
        ))
        list.append(CommandDescriptor(
            id: .imageSetDesktopPicture,
            kind: .action,
            symbolName: "photo.on.rectangle.angled",
            featureIDs: ["CMD-020", "CMD-146", "CMD-231", "DEV-144"],
            titleKeys: [.standard: locKey("command.image.setDesktopPicture.title")]
        ))
        list.append(CommandDescriptor(
            id: .imageConvert,
            kind: .action,
            symbolName: "arrow.triangle.2.circlepath.circle",
            featureIDs: ["CMD-257"],
            titleKeys: [.standard: locKey("command.image.convert.title")]
        ))
        list.append(CommandDescriptor(
            id: .imageCreatePDF,
            kind: .action,
            symbolName: "doc.richtext.fill",
            featureIDs: ["CMD-257"],
            titleKeys: [.standard: locKey("command.image.createPDF.title")]
        ))
        list.append(CommandDescriptor(
            id: .imageRemoveBackground,
            kind: .action,
            symbolName: "person.crop.rectangle",
            featureIDs: ["CMD-030", "DEV-134"],
            titleKeys: [.standard: locKey("command.image.removeBackground.title")]
        ))
        list.append(CommandDescriptor(
            id: .imageBlurBackground,
            kind: .action,
            symbolName: "drop",
            featureIDs: ["CMD-030", "DEV-132"],
            titleKeys: [.standard: locKey("command.image.blurBackground.title")]
        ))
        list.append(CommandDescriptor(
            id: .imageEraseObjects,
            kind: .action,
            symbolName: "eraser.line.dashed",
            featureIDs: ["CMD-030", "DEV-133"],
            titleKeys: [.standard: locKey("command.image.eraseObjects.title")],
            isProvided: false
        ))
        list.append(CommandDescriptor(
            id: .imageVisualLookUp,
            kind: .action,
            symbolName: "viewfinder",
            featureIDs: ["CMD-030", "DEV-131"],
            titleKeys: [.standard: locKey("command.image.visualLookUp.title")]
        ))
        list.append(CommandDescriptor(
            id: .imageAddPhonePhotos,
            kind: .action,
            symbolName: "iphone",
            featureIDs: ["CMD-032", "PANE-064"],
            titleKeys: [.standard: locKey("command.image.addPhonePhotos.title")]
        ))
        list.append(CommandDescriptor(
            id: .imageImportFromDevice,
            kind: .dynamicList,
            symbolName: "iphone.and.arrow.forward",
            featureIDs: ["CMD-032", "CMD-257", "PANE-064"],
            titleKeys: [.standard: locKey("command.image.importFromDevice.title")]
        ))
    }

    private static func appendMediaCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .mediaMenu,
            kind: .submenu,
            symbolName: "play.circle",
            featureIDs: ["CMD-148", "CMD-149"],
            titleKeys: [.standard: locKey("command.media.menu.title")]
        ))
        list.append(CommandDescriptor(
            id: .mediaPlay,
            kind: .action,
            symbolName: "play.fill",
            featureIDs: ["CMD-148", "CMD-149", "CMD-255", "DEV-149"],
            titleKeys: [.standard: locKey("command.media.play.title")]
        ))
        list.append(CommandDescriptor(
            id: .mediaPlayAll,
            kind: .action,
            symbolName: "play.circle",
            featureIDs: ["CMD-148", "CMD-149"],
            titleKeys: [.standard: locKey("command.media.playAll.title")]
        ))
        list.append(CommandDescriptor(
            id: .mediaPlayOnAirPlay,
            kind: .action,
            symbolName: "airplayvideo",
            featureIDs: ["CMD-147", "DEV-148"],
            titleKeys: [.standard: locKey("command.media.playOnAirPlay.title")]
        ))
        list.append(CommandDescriptor(
            id: .mediaAddToMusicPlaylist,
            kind: .action,
            symbolName: "music.note.list",
            featureIDs: ["CMD-148"],
            titleKeys: [.standard: locKey("command.media.addToMusicPlaylist.title")]
        ))
        list.append(CommandDescriptor(
            id: .mediaSlideShow,
            kind: .action,
            symbolName: "play.rectangle",
            featureIDs: ["CMD-145", "DEV-146", "MAC-G006"],
            titleKeys: [.standard: locKey("command.media.slideShow.title")]
        ))
    }

    private static func appendDriveCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .driveMenu,
            kind: .submenu,
            symbolName: "externaldrive",
            featureIDs: ["CMD-506"],
            titleKeys: [.standard: locKey("command.drive.menu.title")]
        ))
        list.append(CommandDescriptor(
            id: .driveEject,
            kind: .action,
            symbolName: "eject",
            featureIDs: ["CMD-027", "CMD-162", "CMD-239", "PANE-008", "PANE-031", "DEV-009", "DEV-014", "DEV-036", "DEV-040", "DEV-048", "DEVICES-G7", "DEVICES-G10"],
            titleKeys: [.standard: locKey("command.drive.eject.title")],
            parameterizedTitles: [.name]
        ))
        list.append(CommandDescriptor(
            id: .driveEjectAll,
            kind: .action,
            symbolName: "eject.circle",
            featureIDs: ["DEV-015", "DEVICES-G7"],
            titleKeys: [.standard: locKey("command.drive.ejectAll.title")]
        ))
        list.append(CommandDescriptor(
            id: .driveEjectForWindows,
            kind: .action,
            symbolName: "eject.circle.fill",
            featureIDs: ["DEVICES-G12"],
            titleKeys: [.standard: locKey("command.drive.ejectForWindows.title")]
        ))
        list.append(CommandDescriptor(
            id: .driveMount,
            kind: .action,
            symbolName: "externaldrive.badge.plus",
            featureIDs: ["CMD-026", "CMD-173", "CMD-234", "CMD-282", "DEV-033", "DEV-034", "DEV-035"],
            titleKeys: [.standard: locKey("command.drive.mount.title")],
            windowsShortcuts: [WS([], key: .enter)]
        ))
        list.append(CommandDescriptor(
            id: .driveDiskImageMenu,
            kind: .submenu,
            symbolName: "opticaldiscdrive",
            featureIDs: ["CMD-506"],
            titleKeys: [.standard: locKey("command.drive.diskImageMenu.title")]
        ))
        list.append(CommandDescriptor(
            id: .driveVerifyImage,
            kind: .action,
            symbolName: "checkmark.shield",
            featureIDs: ["CMD-173", "CMD-282"],
            titleKeys: [.standard: locKey("command.drive.verifyImage.title")]
        ))
        list.append(CommandDescriptor(
            id: .driveBurnImage,
            kind: .action,
            symbolName: "flame",
            featureIDs: ["CMD-173", "CMD-234", "DEV-037"],
            titleKeys: [.standard: locKey("command.drive.burnImage.title")]
        ))
        list.append(CommandDescriptor(
            id: .driveNewDiskImageFromFolder,
            kind: .action,
            symbolName: "internaldrive",
            featureIDs: ["DEV-039"],
            titleKeys: [.standard: locKey("command.drive.newDiskImageFromFolder.title")],
            parameterizedTitles: [.name]
        ))
        list.append(CommandDescriptor(
            id: .driveBurnToDisc,
            kind: .action,
            symbolName: "opticaldisc",
            featureIDs: ["CMD-103", "DEV-038"],
            titleKeys: [.standard: locKey("command.drive.burnToDisc.title")]
        ))
        list.append(CommandDescriptor(
            id: .driveFinishBurning,
            kind: .action,
            symbolName: "opticaldisc.fill",
            featureIDs: ["CMD-163", "DEV-038"],
            titleKeys: [.standard: locKey("command.drive.finishBurning.title")]
        ))
        list.append(CommandDescriptor(
            id: .driveEraseDisc,
            kind: .action,
            symbolName: "opticaldisc",
            featureIDs: ["CMD-163", "DEV-038", "DEV-040"],
            titleKeys: [.standard: locKey("command.drive.eraseDisc.title")]
        ))
        list.append(CommandDescriptor(
            id: .driveFormat,
            kind: .action,
            symbolName: "externaldrive.badge.xmark",
            featureIDs: ["CMD-160", "CMD-239", "PANE-031", "DEV-011", "DEV-017"],
            titleKeys: [.standard: locKey("command.drive.format.title")]
        ))
        list.append(CommandDescriptor(
            id: .driveEncrypt,
            kind: .action,
            symbolName: "lock",
            featureIDs: ["CMD-157", "CMD-239", "DEV-024"],
            titleKeys: [.standard: locKey("command.drive.encrypt.title")],
            parameterizedTitles: [.name]
        ))
        list.append(CommandDescriptor(
            id: .driveDecrypt,
            kind: .action,
            symbolName: "lock.open",
            featureIDs: ["CMD-157", "DEV-024"],
            titleKeys: [.standard: locKey("command.drive.decrypt.title")],
            parameterizedTitles: [.name]
        ))
        list.append(CommandDescriptor(
            id: .driveUnlock,
            kind: .action,
            symbolName: "lock.open.fill",
            featureIDs: ["DEV-024"],
            titleKeys: [.standard: locKey("command.drive.unlock.title")],
            parameterizedTitles: [.name]
        ))
        list.append(CommandDescriptor(
            id: .driveChangePassword,
            kind: .action,
            symbolName: "key",
            featureIDs: ["DEV-024"],
            titleKeys: [.standard: locKey("command.drive.changePassword.title")]
        ))
        list.append(CommandDescriptor(
            id: .driveFirstAid,
            kind: .action,
            symbolName: "stethoscope",
            featureIDs: ["CMD-274", "DEV-019", "PANE-147"],
            titleKeys: [.standard: locKey("command.drive.firstAid.title")]
        ))
        list.append(CommandDescriptor(
            id: .driveCleanUp,
            kind: .action,
            symbolName: "sparkles",
            featureIDs: ["CMD-159", "DEV-021", "PANE-145"],
            titleKeys: [.standard: locKey("command.drive.cleanUp.title")]
        ))
        list.append(CommandDescriptor(
            id: .driveOpenAutoPlay,
            kind: .action,
            symbolName: "play.square",
            featureIDs: ["CMD-161", "CMD-239", "DEV-025", "DEV-027"],
            titleKeys: [.standard: locKey("command.drive.openAutoPlay.title")]
        ))
        list.append(CommandDescriptor(
            id: .driveImportPictures,
            kind: .action,
            symbolName: "photo.on.rectangle.angled",
            featureIDs: ["DEV-028", "DEV-029", "DEV-030", "DEV-031"],
            titleKeys: [.standard: locKey("command.drive.importPictures.title")]
        ))
    }

    private static func appendNetworkCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .networkMenu,
            kind: .submenu,
            symbolName: "network",
            featureIDs: ["CMD-156", "CMD-506"],
            titleKeys: [.standard: locKey("command.network.menu.title")]
        ))
        list.append(CommandDescriptor(
            id: .networkConnectToServer,
            kind: .action,
            symbolName: "server.rack",
            featureIDs: ["CMD-031", "CMD-150", "NAV-049", "PANE-032", "DEV-043", "DEV-044", "DEV-050", "DEV-051", "DEVICES-G5"],
            titleKeys: [.standard: locKey("command.network.connectToServer.title")]
        ))
        list.append(CommandDescriptor(
            id: .networkMapNetworkDrive,
            kind: .action,
            symbolName: "externaldrive.connected.to.line.below",
            featureIDs: ["CMD-072", "CMD-150", "CMD-238", "PANE-032", "PANE-033", "DEV-044", "DEV-045", "DEV-046", "DEV-047"],
            titleKeys: [.standard: locKey("command.network.mapNetworkDrive.title")]
        ))
        list.append(CommandDescriptor(
            id: .networkDisconnectNetworkDrive,
            kind: .action,
            symbolName: "externaldrive.badge.minus",
            featureIDs: ["CMD-151", "CMD-238", "DEV-048", "DEV-052"],
            titleKeys: [.standard: locKey("command.network.disconnectNetworkDrive.title")]
        ))
        list.append(CommandDescriptor(
            id: .networkAddNetworkLocation,
            kind: .action,
            symbolName: "plus.rectangle.on.folder",
            featureIDs: ["CMD-152", "DEV-049"],
            titleKeys: [.standard: locKey("command.network.addNetworkLocation.title")]
        ))
        list.append(CommandDescriptor(
            id: .networkRemoveNetworkLocation,
            kind: .action,
            symbolName: "minus.rectangle",
            featureIDs: ["CMD-152", "DEV-049"],
            titleKeys: [.standard: locKey("command.network.removeNetworkLocation.title")]
        ))
        list.append(CommandDescriptor(
            id: .networkDisconnect,
            kind: .action,
            symbolName: "eject",
            featureIDs: ["CMD-238", "CMD-276", "DEV-048", "DEVICES-G1"],
            titleKeys: [.standard: locKey("command.network.disconnect.title")]
        ))
        list.append(CommandDescriptor(
            id: .networkConnectAs,
            kind: .action,
            symbolName: "person.crop.circle",
            featureIDs: ["CMD-276", "DEV-046", "DEVICES-G1"],
            titleKeys: [.standard: locKey("command.network.connectAs.title")]
        ))
        list.append(CommandDescriptor(
            id: .networkForgetPassword,
            kind: .action,
            symbolName: "lock.slash",
            featureIDs: ["DEV-046"],
            titleKeys: [.standard: locKey("command.network.forgetPassword.title")]
        ))
        list.append(CommandDescriptor(
            id: .networkShareScreen,
            kind: .action,
            symbolName: "rectangle.on.rectangle",
            featureIDs: ["CMD-276", "DEVICES-G1", "DEVICES-G2", "DEVICES-G4"],
            titleKeys: [.standard: locKey("command.network.shareScreen.title")]
        ))
        list.append(CommandDescriptor(
            id: .networkRemoteDesktop,
            kind: .action,
            symbolName: "display",
            featureIDs: ["CMD-156", "DEVICES-G3", "DEVICES-G4", "DEVICES-G5"],
            titleKeys: [.standard: locKey("command.network.remoteDesktop.title")]
        ))
        list.append(CommandDescriptor(
            id: .networkConnectSSH,
            kind: .action,
            symbolName: "terminal",
            featureIDs: ["DEVICES-G4"],
            titleKeys: [.standard: locKey("command.network.connectSSH.title")]
        ))
        list.append(CommandDescriptor(
            id: .networkOpenDeviceWebpage,
            kind: .action,
            symbolName: "safari",
            featureIDs: ["CMD-156", "CMD-276", "DEV-057"],
            titleKeys: [.standard: locKey("command.network.openDeviceWebpage.title")]
        ))
        list.append(CommandDescriptor(
            id: .networkCopyServerAddress,
            kind: .action,
            symbolName: "doc.on.doc",
            featureIDs: ["CMD-276"],
            titleKeys: [.standard: locKey("command.network.copyServerAddress.title")]
        ))
        list.append(CommandDescriptor(
            id: .networkReconnectAtLogin,
            kind: .toggle,
            symbolName: "arrow.clockwise.circle",
            featureIDs: ["CMD-150", "CMD-276", "DEV-045"],
            titleKeys: [.standard: locKey("command.network.reconnectAtLogin.title")]
        ))
        list.append(CommandDescriptor(
            id: .networkSettings,
            kind: .action,
            symbolName: "network",
            featureIDs: ["CMD-156", "CMD-276", "PANE-163", "DEV-042", "DEV-201"],
            titleKeys: [.standard: locKey("command.network.settings.title")]
        ))
    }

    private static func appendServerCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .serverMenu,
            kind: .submenu,
            symbolName: "server.rack",
            featureIDs: ["SRV-001"],
            titleKeys: [.standard: locKey("command.server.menu.title")]
        ))
        list.append(CommandDescriptor(
            id: .serverShowAll,
            kind: .action,
            symbolName: "list.bullet.rectangle",
            featureIDs: ["SRV-004"],
            titleKeys: [.standard: locKey("command.server.showAll.title")]
        ))
        list.append(CommandDescriptor(
            id: .serverNew,
            kind: .action,
            symbolName: "plus",
            featureIDs: ["SRV-006"],
            titleKeys: [.standard: locKey("command.server.new.title")]
        ))
        list.append(CommandDescriptor(
            id: .serverNewGroup,
            kind: .action,
            symbolName: "folder.badge.plus",
            featureIDs: ["SRV-002"],
            titleKeys: [.standard: locKey("command.server.newGroup.title")]
        ))
        list.append(CommandDescriptor(
            id: .serverAdd,
            kind: .action,
            symbolName: "plus.square.on.square",
            featureIDs: ["SRV-009"],
            titleKeys: [.standard: locKey("command.server.add.title")]
        ))
        list.append(CommandDescriptor(
            id: .serverImportSSH,
            kind: .action,
            symbolName: "square.and.arrow.down",
            featureIDs: ["SRV-009"],
            titleKeys: [.standard: locKey("command.server.importSSH.title")]
        ))
        list.append(CommandDescriptor(
            id: .serverOpen,
            kind: .action,
            symbolName: "arrow.up.forward.app",
            featureIDs: ["SRV-003"],
            titleKeys: [.standard: locKey("command.server.open.title"), .alternate: locKey("command.server.open.title.alternate")]
        ))
        list.append(CommandDescriptor(
            id: .serverConnect,
            kind: .submenu,
            symbolName: "point.3.connected.trianglepath.dotted",
            featureIDs: ["SRV-003", "SRV-005"],
            titleKeys: [.standard: locKey("command.server.connect.title")]
        ))
        list.append(CommandDescriptor(
            id: .serverOpenInNewTab,
            kind: .action,
            symbolName: "plus.rectangle.on.rectangle",
            featureIDs: ["SRV-003"],
            titleKeys: [.standard: locKey("command.server.openInNewTab.title"), .alternate: locKey("command.server.openInNewTab.title.alternate")]
        ))
        list.append(CommandDescriptor(
            id: .serverCheckAgain,
            kind: .action,
            symbolName: "arrow.clockwise",
            featureIDs: ["SRV-008"],
            titleKeys: [.standard: locKey("command.server.checkAgain.title")]
        ))
        list.append(CommandDescriptor(
            id: .serverDisconnect,
            kind: .action,
            symbolName: "eject",
            featureIDs: ["SRV-003"],
            titleKeys: [.standard: locKey("command.server.disconnect.title")]
        ))
        list.append(CommandDescriptor(
            id: .serverCopyAddress,
            kind: .action,
            symbolName: "doc.on.doc",
            featureIDs: ["SRV-003"],
            titleKeys: [.standard: locKey("command.server.copyAddress.title")]
        ))
        list.append(CommandDescriptor(
            id: .serverEdit,
            kind: .action,
            symbolName: "pencil",
            featureIDs: ["SRV-006"],
            titleKeys: [.standard: locKey("command.server.edit.title")]
        ))
        list.append(CommandDescriptor(
            id: .serverDuplicate,
            kind: .action,
            symbolName: "plus.square.on.square",
            featureIDs: ["SRV-006"],
            titleKeys: [.standard: locKey("command.server.duplicate.title")]
        ))
        list.append(CommandDescriptor(
            id: .serverRename,
            kind: .action,
            symbolName: "character.cursor.ibeam",
            featureIDs: ["SRV-002"],
            titleKeys: [.standard: locKey("command.server.rename.title")]
        ))
        list.append(CommandDescriptor(
            id: .serverMakeDefault,
            kind: .action,
            symbolName: "star",
            featureIDs: ["SRV-005"],
            titleKeys: [.standard: locKey("command.server.makeDefault.title")]
        ))
        list.append(CommandDescriptor(
            id: .serverMoveUp,
            kind: .action,
            symbolName: "arrow.up",
            featureIDs: ["SRV-002"],
            titleKeys: [.standard: locKey("command.server.moveUp.title")]
        ))
        list.append(CommandDescriptor(
            id: .serverMoveDown,
            kind: .action,
            symbolName: "arrow.down",
            featureIDs: ["SRV-002"],
            titleKeys: [.standard: locKey("command.server.moveDown.title")]
        ))
        list.append(CommandDescriptor(
            id: .serverRemove,
            kind: .action,
            symbolName: "trash",
            featureIDs: ["SRV-002"],
            titleKeys: [.standard: locKey("command.server.remove.title")]
        ))
    }

    private static func appendTrashCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .trashEmpty,
            kind: .action,
            symbolName: "xmark.bin",
            featureIDs: ["CMD-023", "CMD-165", "CMD-247", "PANE-012", "PANE-034", "DEV-100", "DEV-106"],
            titleKeys: [.standard: locKey("command.trash.empty.title")]
        ))
        list.append(CommandDescriptor(
            id: .trashEmptyVolume,
            kind: .action,
            symbolName: "xmark.bin.circle",
            featureIDs: ["DEV-100", "DEVICES-G7"],
            titleKeys: [.standard: locKey("command.trash.emptyVolume.title")],
            parameterizedTitles: [.name]
        ))
        list.append(CommandDescriptor(
            id: .trashRestore,
            kind: .action,
            symbolName: "arrow.uturn.left.circle",
            featureIDs: ["CMD-024", "CMD-165", "CMD-248", "CMD-284", "DEV-099", "DEVICES-G8", "DEVICES-G11"],
            titleKeys: [.standard: locKey("command.trash.restore.title"), .restoreSelected: locKey("command.trash.restore.title.restoreSelected")],
            parameterizedTitles: [.count]
        ))
        list.append(CommandDescriptor(
            id: .trashRestoreAll,
            kind: .action,
            symbolName: "arrow.uturn.left.circle.fill",
            featureIDs: ["CMD-024", "CMD-165", "DEV-099"],
            titleKeys: [.standard: locKey("command.trash.restoreAll.title")]
        ))
        list.append(CommandDescriptor(
            id: .trashRestoreTo,
            kind: .action,
            symbolName: "arrow.uturn.left.square",
            featureIDs: ["CMD-284"],
            titleKeys: [.standard: locKey("command.trash.restoreTo.title")]
        ))
        list.append(CommandDescriptor(
            id: .trashSettings,
            kind: .action,
            symbolName: "gearshape",
            featureIDs: ["CMD-025", "OPS-079", "PANE-160", "DEV-101", "DEV-102", "DEV-103"],
            titleKeys: [.standard: locKey("command.trash.settings.title")]
        ))
        list.append(CommandDescriptor(
            id: .trashShowDeleteConfirmation,
            kind: .toggle,
            symbolName: "exclamationmark.bubble",
            featureIDs: ["CMD-068", "OPS-077", "DEV-096"],
            titleKeys: [.standard: locKey("command.trash.showDeleteConfirmation.title")]
        ))
    }

    private static func appendCloudCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .cloudMenu,
            kind: .submenu,
            symbolName: "icloud",
            featureIDs: ["CMD-236"],
            titleKeys: [.standard: locKey("command.cloud.menu.title")]
        ))
        list.append(CommandDescriptor(
            id: .cloudProviderMenu,
            kind: .dynamicList,
            symbolName: "icloud",
            featureIDs: ["CMD-236", "PANE-035", "DEV-071"],
            titleKeys: [.standard: locKey("command.cloud.providerMenu.title")],
            parameterizedTitles: [.nameIsTitle]
        ))
        list.append(CommandDescriptor(
            id: .cloudDownloadNow,
            kind: .action,
            symbolName: "icloud.and.arrow.down",
            featureIDs: ["CMD-236", "DEV-062", "DEV-066", "DEV-067", "DEV-074"],
            titleKeys: [.standard: locKey("command.cloud.downloadNow.title")]
        ))
        list.append(CommandDescriptor(
            id: .cloudKeepOnDevice,
            kind: .toggle,
            symbolName: "checkmark.icloud",
            featureIDs: ["CMD-236", "DEV-064"],
            titleKeys: [.standard: locKey("command.cloud.keepOnDevice.title")]
        ))
        list.append(CommandDescriptor(
            id: .cloudFreeUpSpace,
            kind: .action,
            symbolName: "icloud.slash",
            featureIDs: ["CMD-236", "DEV-065"],
            titleKeys: [.standard: locKey("command.cloud.freeUpSpace.title")]
        ))
        list.append(CommandDescriptor(
            id: .cloudFreeUpSpaceInCloud,
            kind: .action,
            symbolName: "icloud.slash",
            featureIDs: ["DEV-212"],
            titleKeys: [.standard: locKey("command.cloud.freeUpSpaceInCloud.title")],
            parameterizedTitles: [.name]
        ))
        list.append(CommandDescriptor(
            id: .cloudPauseSync,
            kind: .toggle,
            symbolName: "pause.circle",
            featureIDs: ["DEV-069"],
            titleKeys: [.standard: locKey("command.cloud.pauseSync.title"), .alternate: locKey("command.cloud.pauseSync.title.alternate")]
        ))
        list.append(CommandDescriptor(
            id: .cloudExcludeFromSync,
            kind: .toggle,
            symbolName: "nosign",
            featureIDs: ["DEV-073"],
            titleKeys: [.standard: locKey("command.cloud.excludeFromSync.title")]
        ))
        list.append(CommandDescriptor(
            id: .cloudResolveConflicts,
            kind: .action,
            symbolName: "exclamationmark.icloud",
            featureIDs: ["DEV-068"],
            titleKeys: [.standard: locKey("command.cloud.resolveConflicts.title")]
        ))
        list.append(CommandDescriptor(
            id: .cloudOpenProviderApp,
            kind: .action,
            symbolName: "arrow.up.forward.app",
            featureIDs: ["PANE-035", "DEV-071"],
            titleKeys: [.standard: locKey("command.cloud.openProviderApp.title")],
            parameterizedTitles: [.name]
        ))
        list.append(CommandDescriptor(
            id: .cloudICloudSettings,
            kind: .action,
            symbolName: "gearshape",
            featureIDs: ["PANE-035", "DEV-072", "DEV-075"],
            titleKeys: [.standard: locKey("command.cloud.iCloudSettings.title")]
        ))
    }

    private static func appendCompareCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .compareMenu,
            kind: .submenu,
            symbolName: "square.split.2x1",
            featureIDs: ["CMP-011"],
            titleKeys: [.standard: locKey("command.compare.menu.title")]
        ))
        list.append(CommandDescriptor(
            id: .compareSelection,
            kind: .action,
            symbolName: "square.split.2x1",
            featureIDs: ["CMP-011"],
            titleKeys: [.standard: locKey("command.compare.selection.title"), .alternate: locKey("command.compare.selection.title.alternate")]
        ))
        list.append(CommandDescriptor(
            id: .compareWithRemembered,
            kind: .action,
            symbolName: "square.split.2x1",
            featureIDs: ["CMP-011"],
            titleKeys: [.standard: locKey("command.compare.withRemembered.title")]
        ))
        list.append(CommandDescriptor(
            id: .compareRemember,
            kind: .action,
            symbolName: "pin.square",
            featureIDs: ["CMP-011"],
            titleKeys: [.standard: locKey("command.compare.remember.title")]
        ))
        list.append(CommandDescriptor(
            id: .compareWithTab,
            kind: .dynamicList,
            symbolName: "rectangle.split.2x1.fill",
            featureIDs: ["CMP-011"],
            titleKeys: [.standard: locKey("command.compare.withTab.title")]
        ))
        list.append(CommandDescriptor(
            id: .compareCopyToLeft,
            kind: .action,
            symbolName: "arrow.left.square",
            featureIDs: ["CMP-008"],
            titleKeys: [.standard: locKey("command.compare.copyToLeft.title"), .commandBar: locKey("command.compare.copyToLeft.title.commandBar")]
        ))
        list.append(CommandDescriptor(
            id: .compareCopyToRight,
            kind: .action,
            symbolName: "arrow.right.square",
            featureIDs: ["CMP-008"],
            titleKeys: [.standard: locKey("command.compare.copyToRight.title"), .commandBar: locKey("command.compare.copyToRight.title.commandBar")]
        ))
        list.append(CommandDescriptor(
            id: .comparePreviousDifference,
            kind: .action,
            symbolName: "arrow.up",
            featureIDs: ["CMP-012"],
            titleKeys: [.standard: locKey("command.compare.previousDifference.title")]
        ))
        list.append(CommandDescriptor(
            id: .compareNextDifference,
            kind: .action,
            symbolName: "arrow.down",
            featureIDs: ["CMP-012"],
            titleKeys: [.standard: locKey("command.compare.nextDifference.title"), .commandBar: locKey("command.compare.nextDifference.title.commandBar")]
        ))
        list.append(CommandDescriptor(
            id: .compareSwapSides,
            kind: .action,
            symbolName: "arrow.left.arrow.right",
            featureIDs: ["CMP-001"],
            titleKeys: [.standard: locKey("command.compare.swapSides.title")]
        ))
        list.append(CommandDescriptor(
            id: .compareOptionsMenu,
            kind: .submenu,
            symbolName: "slider.horizontal.3",
            featureIDs: ["CMP-007"],
            titleKeys: [.standard: locKey("command.compare.optionsMenu.title"), .commandBar: locKey("command.compare.optionsMenu.title.commandBar")]
        ))
        list.append(CommandDescriptor(
            id: .compareIgnoreWhitespace,
            kind: .toggle,
            symbolName: "space",
            featureIDs: ["CMP-007"],
            titleKeys: [.standard: locKey("command.compare.ignoreWhitespace.title")]
        ))
        list.append(CommandDescriptor(
            id: .compareIgnoreCase,
            kind: .toggle,
            symbolName: "textformat",
            featureIDs: ["CMP-007"],
            titleKeys: [.standard: locKey("command.compare.ignoreCase.title")]
        ))
        list.append(CommandDescriptor(
            id: .compareIgnoreLineEndings,
            kind: .toggle,
            symbolName: "return",
            featureIDs: ["CMP-007"],
            titleKeys: [.standard: locKey("command.compare.ignoreLineEndings.title")]
        ))
        list.append(CommandDescriptor(
            id: .compareIncludeHiddenItems,
            kind: .toggle,
            symbolName: "eye",
            featureIDs: ["CMP-007"],
            titleKeys: [.standard: locKey("command.compare.includeHiddenItems.title")]
        ))
    }

    private static func appendToolsCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .toolsAnalyzeDiskSpace,
            kind: .action,
            symbolName: "chart.pie",
            featureIDs: ["DEV-206", "DEV-207", "DEV-208"],
            titleKeys: [.standard: locKey("command.tools.analyzeDiskSpace.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsOpenInTerminal,
            kind: .action,
            symbolName: "terminal",
            featureIDs: ["CMD-028", "CMD-041", "CMD-250", "NAV-047", "NAV-077", "DEV-128", "MENUS-G23"],
            titleKeys: [.standard: locKey("command.tools.openInTerminal.title")],
            suggestedShortcut: KeyShortcut(KeyChord("t", [.control, .shift, .command]))
        ))
        list.append(CommandDescriptor(
            id: .toolsOpenInTerminalTab,
            kind: .action,
            symbolName: "terminal.fill",
            featureIDs: ["CMD-028", "CMD-192", "MAC-G091"],
            titleKeys: [.standard: locKey("command.tools.openInTerminalTab.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsRunInTerminal,
            kind: .action,
            symbolName: "chevron.left.forwardslash.chevron.right",
            featureIDs: ["CMD-172", "CMD-254", "DEV-190"],
            titleKeys: [.standard: locKey("command.tools.runInTerminal.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsRunInTerminalAsAdmin,
            kind: .action,
            symbolName: "person.badge.key",
            featureIDs: ["CMD-172", "CMD-235"],
            titleKeys: [.standard: locKey("command.tools.runInTerminalAsAdmin.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsInstallFont,
            kind: .action,
            symbolName: "textformat",
            featureIDs: ["CMD-253"],
            titleKeys: [.standard: locKey("command.tools.installFont.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsInstallFontForAllUsers,
            kind: .action,
            symbolName: "textformat.alt",
            featureIDs: ["CMD-253"],
            titleKeys: [.standard: locKey("command.tools.installFontForAllUsers.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsCheckSecurity,
            kind: .action,
            symbolName: "checkmark.shield",
            featureIDs: ["CMD-227", "DEV-169", "DEV-170", "MAC-G010", "PANE-118"],
            titleKeys: [.standard: locKey("command.tools.checkSecurity.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsOpenUsingRosetta,
            kind: .action,
            symbolName: "cpu",
            featureIDs: ["CMD-172", "CMD-278"],
            titleKeys: [.standard: locKey("command.tools.openUsingRosetta.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsAddToDock,
            kind: .action,
            symbolName: "dock.rectangle",
            featureIDs: ["CMD-171", "CMD-223", "CMD-224", "DEV-151"],
            titleKeys: [.standard: locKey("command.tools.addToDock.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsUninstallApp,
            kind: .action,
            symbolName: "trash.square",
            featureIDs: ["CMD-155", "DEV-190"],
            titleKeys: [.standard: locKey("command.tools.uninstallApp.title")],
            parameterizedTitles: [.name]
        ))
        list.append(CommandDescriptor(
            id: .toolsIntelligenceMenu,
            kind: .submenu,
            symbolName: "sparkles",
            featureIDs: ["CMD-030", "CMD-249", "DEV-130", "DEV-137"],
            titleKeys: [.standard: locKey("command.tools.intelligenceMenu.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsSummarize,
            kind: .action,
            symbolName: "text.alignleft",
            featureIDs: ["CMD-030", "DEV-135", "PANE-055"],
            titleKeys: [.standard: locKey("command.tools.summarize.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsCreateFAQ,
            kind: .action,
            symbolName: "questionmark.bubble",
            featureIDs: ["CMD-030"],
            titleKeys: [.standard: locKey("command.tools.createFAQ.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsAskAboutFile,
            kind: .action,
            symbolName: "bubble.left.and.text.bubble.right",
            featureIDs: ["DEV-136"],
            titleKeys: [.standard: locKey("command.tools.askAboutFile.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsQuickActions,
            kind: .dynamicList,
            symbolName: "bolt",
            featureIDs: ["CMD-195", "PANE-065", "DEV-194"],
            titleKeys: [.standard: locKey("command.tools.quickActions.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsCustomActions,
            kind: .dynamicList,
            symbolName: "hammer",
            featureIDs: ["CMD-195"],
            titleKeys: [.standard: locKey("command.tools.customActions.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsEditCustomActions,
            kind: .action,
            symbolName: "hammer.circle",
            featureIDs: ["CMD-195", "CMD-194"],
            titleKeys: [.standard: locKey("command.tools.editCustomActions.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsFolderActionsSetup,
            kind: .action,
            symbolName: "folder.badge.gearshape",
            featureIDs: ["MAC-G090"],
            titleKeys: [.standard: locKey("command.tools.folderActionsSetup.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsAutomaticRules,
            kind: .action,
            symbolName: "wand.and.sparkles",
            featureIDs: ["RULE-001"],
            titleKeys: [.standard: locKey("command.tools.automaticRules.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsCreateRuleForFolder,
            kind: .action,
            symbolName: "wand.and.sparkles",
            featureIDs: ["RULE-003"],
            titleKeys: [.standard: locKey("command.tools.createRuleForFolder.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsLibrariesMenu,
            kind: .submenu,
            symbolName: "books.vertical",
            featureIDs: ["CMD-506"],
            titleKeys: [.standard: locKey("command.tools.librariesMenu.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsNewLibrary,
            kind: .action,
            symbolName: "books.vertical.fill",
            featureIDs: ["CMD-002", "CMD-214", "DEV-111"],
            titleKeys: [.standard: locKey("command.tools.newLibrary.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsManageLibrary,
            kind: .action,
            symbolName: "slider.horizontal.3",
            featureIDs: ["CMD-166", "PANE-164", "DEV-108"],
            titleKeys: [.standard: locKey("command.tools.manageLibrary.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsSetSaveLocation,
            kind: .dynamicList,
            symbolName: "tray.and.arrow.down",
            featureIDs: ["CMD-167", "DEV-112"],
            titleKeys: [.standard: locKey("command.tools.setSaveLocation.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsOptimizeLibraryFor,
            kind: .dynamicList,
            symbolName: "wand.and.stars",
            featureIDs: ["CMD-168"],
            titleKeys: [.standard: locKey("command.tools.optimizeLibraryFor.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsLibraryShowInNavigationPane,
            kind: .toggle,
            symbolName: "sidebar.left",
            featureIDs: ["CMD-169", "CMD-287"],
            titleKeys: [.standard: locKey("command.tools.libraryShowInNavigationPane.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsChangeLibraryIcon,
            kind: .action,
            symbolName: "photo",
            featureIDs: ["CMD-169"],
            titleKeys: [.standard: locKey("command.tools.changeLibraryIcon.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsRestoreLibrarySettings,
            kind: .action,
            symbolName: "arrow.counterclockwise",
            featureIDs: ["CMD-169"],
            titleKeys: [.standard: locKey("command.tools.restoreLibrarySettings.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsDeleteLibrary,
            kind: .action,
            symbolName: "books.vertical.circle",
            featureIDs: ["DEV-111"],
            titleKeys: [.standard: locKey("command.tools.deleteLibrary.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsRestoreDefaultLibraries,
            kind: .action,
            symbolName: "arrow.counterclockwise.circle",
            featureIDs: ["DEV-107", "DEV-111"],
            titleKeys: [.standard: locKey("command.tools.restoreDefaultLibraries.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsSystemMenu,
            kind: .submenu,
            symbolName: "gearshape.2",
            featureIDs: ["CMD-155"],
            titleKeys: [.standard: locKey("command.tools.systemMenu.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsSystemSettings,
            kind: .action,
            symbolName: "gearshape",
            featureIDs: ["CMD-155", "DEV-008"],
            titleKeys: [.standard: locKey("command.tools.systemSettings.title")],
            windowsShortcuts: [WS([.win], key: .character("I"))]
        ))
        list.append(CommandDescriptor(
            id: .toolsAboutThisMac,
            kind: .action,
            symbolName: "info.circle",
            featureIDs: ["CMD-155", "CMD-441", "PANE-162", "DEV-008"],
            titleKeys: [.standard: locKey("command.tools.aboutThisMac.title")],
            windowsShortcuts: [WS([.win], key: .pause)]
        ))
        list.append(CommandDescriptor(
            id: .toolsDiskUtility,
            kind: .action,
            symbolName: "stethoscope",
            featureIDs: ["CMD-155", "DEV-008", "DEV-011"],
            titleKeys: [.standard: locKey("command.tools.diskUtility.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsActivityMonitor,
            kind: .action,
            symbolName: "waveform.path.ecg",
            featureIDs: ["CMD-155"],
            titleKeys: [.standard: locKey("command.tools.activityMonitor.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsPrintersAndScanners,
            kind: .action,
            symbolName: "printer",
            featureIDs: ["CMD-156"],
            titleKeys: [.standard: locKey("command.tools.printersAndScanners.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsSharingSettings,
            kind: .action,
            symbolName: "person.2.circle",
            featureIDs: ["CMD-106", "DEV-056"],
            titleKeys: [.standard: locKey("command.tools.sharingSettings.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsStorageSettings,
            kind: .action,
            symbolName: "internaldrive",
            featureIDs: ["CMD-159", "DEV-021", "DEV-077"],
            titleKeys: [.standard: locKey("command.tools.storageSettings.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsDefaultApps,
            kind: .action,
            symbolName: "app.badge",
            featureIDs: ["DEV-188"],
            titleKeys: [.standard: locKey("command.tools.defaultApps.title")]
        ))
        list.append(CommandDescriptor(
            id: .toolsClearHistory,
            kind: .action,
            symbolName: "clock.badge.xmark",
            featureIDs: ["CMD-044", "VIEW-093", "VIEW-094", "VIEW-096", "PANE-050", "PANE-051"],
            titleKeys: [.standard: locKey("command.tools.clearHistory.title")]
        ))
    }

    private static func appendHelpCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .helpMacExplorerHelp,
            kind: .action,
            symbolName: "questionmark.circle",
            featureIDs: ["CMD-043", "CMD-356", "CMD-508", "MAC-G084", "MENUS-G6", "A11Y-G141"],
            titleKeys: [.standard: locKey("command.help.macExplorerHelp.title")],
            windowsShortcuts: [WS([], key: .function(1))]
        ))
        list.append(CommandDescriptor(
            id: .helpKeyboardShortcuts,
            kind: .action,
            symbolName: "keyboard",
            featureIDs: ["CMD-508", "NAV-090", "MENUS-G2", "MENUS-G12"],
            titleKeys: [.standard: locKey("command.help.keyboardShortcuts.title")]
        ))
        list.append(CommandDescriptor(
            id: .helpShortcutDiagnostics,
            kind: .action,
            symbolName: "keyboard.badge.ellipsis",
            featureIDs: ["MENUS-G3", "MENUS-G14", "MENUS-G15"],
            titleKeys: [.standard: locKey("command.help.shortcutDiagnostics.title")]
        ))
        list.append(CommandDescriptor(
            id: .helpComingFromWindows,
            kind: .action,
            symbolName: "arrow.left.arrow.right",
            featureIDs: ["CMD-049", "CMD-358", "CMD-508", "MENUS-G5", "MENUS-G21"],
            titleKeys: [.standard: locKey("command.help.comingFromWindows.title")]
        ))
        list.append(CommandDescriptor(
            id: .helpWhatsNew,
            kind: .action,
            symbolName: "sparkles",
            featureIDs: ["CMD-508"],
            titleKeys: [.standard: locKey("command.help.whatsNew.title")]
        ))
        list.append(CommandDescriptor(
            id: .helpSetUp,
            kind: .action,
            symbolName: "checklist",
            featureIDs: ["NAV-151", "DEV-192", "DEV-199", "DEV-200", "DEV-201"],
            titleKeys: [.standard: locKey("command.help.setUp.title")]
        ))
        list.append(CommandDescriptor(
            id: .helpCollectDiagnostics,
            kind: .action,
            symbolName: "stethoscope",
            featureIDs: ["MAC-G071", "MAC-G072"],
            titleKeys: [.standard: locKey("command.help.collectDiagnostics.title")]
        ))
        list.append(CommandDescriptor(
            id: .helpUninstall,
            kind: .action,
            symbolName: "trash.circle",
            featureIDs: ["MAC-G076", "DEV-192"],
            titleKeys: [.standard: locKey("command.help.uninstall.title")]
        ))
    }

    private static func appendDebugCommands(to list: inout [CommandDescriptor]) {
        list.append(CommandDescriptor(
            id: .debugRenderSnapshot,
            kind: .action,
            symbolName: "camera.viewfinder",
            featureIDs: ["plan §4.7"],
            titleKeys: [.standard: locKey("command.debug.renderSnapshot.title")]
        ))
        list.append(CommandDescriptor(
            id: .debugDumpModelState,
            kind: .action,
            symbolName: "doc.text.magnifyingglass",
            featureIDs: ["plan §4.7"],
            titleKeys: [.standard: locKey("command.debug.dumpModelState.title")]
        ))
        list.append(CommandDescriptor(
            id: .debugPerformanceHUD,
            kind: .toggle,
            symbolName: "gauge",
            featureIDs: ["VIEWS-G285"],
            titleKeys: [.standard: locKey("command.debug.performanceHUD.title")]
        ))
        list.append(CommandDescriptor(
            id: .debugResetAllSettings,
            kind: .action,
            symbolName: "arrow.counterclockwise",
            featureIDs: ["MAC-G073", "MAC-G074"],
            titleKeys: [.standard: locKey("command.debug.resetAllSettings.title")]
        ))
    }
}

extension CommandCatalog {
    /// The count-aware title of `id` for `count` targets (String Catalog plural variations).
    static func countTitle(for id: CommandID, count: Int) -> String? {
        switch id {
        case .fileNewFolderWithSelection: loc("command.file.newFolderWithSelection.title.count \(count)")
        case .fileOpen: loc("command.file.open.title.count \(count)")
        case .fileOpenInNewTab: loc("command.file.openInNewTab.title.count \(count)")
        case .fileQuickLook: loc("command.file.quickLook.title.count \(count)")
        case .fileRename: loc("command.file.rename.title.count \(count)")
        case .fileCreateAlias: loc("command.file.createAlias.title.count \(count)")
        case .fileMoveToTrash: loc("command.file.moveToTrash.title.count \(count)")
        case .editCut: loc("command.edit.cut.title.count \(count)")
        case .editCopy: loc("command.edit.copy.title.count \(count)")
        case .editPaste: loc("command.edit.paste.title.count \(count)")
        case .editMoveItemHere: loc("command.edit.moveItemHere.title.count \(count)")
        case .archiveCompressToMenu: loc("command.archive.compressToMenu.title.count \(count)")
        case .trashRestore: loc("command.trash.restore.title.count \(count)")
        default: nil
        }
    }

    /// The title of `id` containing a name ("Quick Look “%@”", "Edit with %@").
    static func namedTitle(for id: CommandID, name: String) -> String? {
        switch id {
        case .fileEdit: loc("command.file.edit.title.named \(name)")
        case .fileQuickLook: loc("command.file.quickLook.title.named \(name)")
        case .editUndo: loc("command.edit.undo.title.named \(name)")
        case .editRedo: loc("command.edit.redo.title.named \(name)")
        case .editCut: loc("command.edit.cut.title.named \(name)")
        case .editCopy: loc("command.edit.copy.title.named \(name)")
        case .columnFilter: loc("command.column.filter.title.named \(name)")
        case .searchFindInCurrentFolder: loc("command.search.findInCurrentFolder.title.named \(name)")
        case .archiveExtractToFolderNamed: loc("command.archive.extractToFolderNamed.title.named \(name)")
        case .driveEject: loc("command.drive.eject.title.named \(name)")
        case .driveNewDiskImageFromFolder: loc("command.drive.newDiskImageFromFolder.title.named \(name)")
        case .driveEncrypt: loc("command.drive.encrypt.title.named \(name)")
        case .driveDecrypt: loc("command.drive.decrypt.title.named \(name)")
        case .driveUnlock: loc("command.drive.unlock.title.named \(name)")
        case .trashEmptyVolume: loc("command.trash.emptyVolume.title.named \(name)")
        case .cloudFreeUpSpaceInCloud: loc("command.cloud.freeUpSpaceInCloud.title.named \(name)")
        case .cloudOpenProviderApp: loc("command.cloud.openProviderApp.title.named \(name)")
        case .toolsUninstallApp: loc("command.tools.uninstallApp.title.named \(name)")
        default: nil
        }
    }
}
