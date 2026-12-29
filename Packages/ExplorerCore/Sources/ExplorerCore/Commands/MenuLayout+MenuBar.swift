import Foundation

// The menu bar and the Dock menu of Appendix A §4, with the decision-log additions:
// D-56 (file.previewAnyway, tag.addToFavorites/removeFromFavorites, search.showAllWithColor,
// help.uninstall, window.closeAll in the Dock menu; image.eraseObjects not provided).

extension MenuLayout {
    static func makeMenuBar() -> [Menu] {
        [
            Menu(id: .app, elements: appMenu, isHiddenByDefault: false),
            Menu(id: .file, elements: fileMenu, isHiddenByDefault: false),
            Menu(id: .edit, elements: editMenu, isHiddenByDefault: false),
            Menu(id: .view, elements: viewMenu, isHiddenByDefault: false),
            Menu(id: .go, elements: goMenu, isHiddenByDefault: false),
            Menu(id: .tools, elements: toolsMenu, isHiddenByDefault: false),
            Menu(id: .window, elements: windowMenu, isHiddenByDefault: false),
            Menu(id: .help, elements: helpMenu, isHiddenByDefault: false),
            Menu(id: .debug, elements: debugMenu, isHiddenByDefault: true),
        ]
    }

    static func makeDockMenu() -> [Element] {
        [
            .dynamicSubmenu(.goPinnedFolders, .pinnedFolders),
            .dynamicSubmenu(.goFrequentFolders, .frequentFolders),
            .separator,
            .command(.fileNewWindow),
            .command(.tabNew),
            .separator,
            .command(.windowGatherWindows),
            .command(.windowCloseAll),
            .system(.dockAdditions),
        ]
    }

    // MARK: MacExplorer

    private static var appMenu: [Element] {
        [
            .command(.appAbout),
            .command(.appCheckForUpdates),
            .separator,
            .command(.appSettings),
            .command(.appMakeDefaultFileBrowser),
            .separator,
            .command(.trashEmpty),
            .command(.trashEmptyVolume),
            .command(.trashSettings),
            .separator,
            .dynamicSubmenu(.appServices, .systemServices),
            .separator,
            .command(.appHide),
            .command(.appHideOthers),
            .command(.appShowAll),
            .separator,
            .command(.appQuit),
        ]
    }

    // MARK: File

    /// File ▸ New ▸ (also the New ▾ split button and the background menu).
    static var newMenuChildren: [Element] {
        [
            .command(.fileNewFolder),
            .command(.fileNewAlias),
            .command(.fileNewSymbolicLink),
            .command(.fileNewHardLink),
            .separator,
            .command(.fileNewBitmapImage),
            .command(.fileNewCompressedFolder),
            .command(.fileNewRichTextDocument),
            .command(.fileNewTextDocument),
            .inline(.fileNewFromTemplate, .templates),
            .separator,
            .command(.toolsNewLibrary, when: .any([.location(.libraries), .location(.library)])),
            .command(.fileOpenTemplatesFolder),
        ]
    }

    /// Open With ▸ and its ⌥ alternate Always Open With ▸.
    static var openWithItem: Element {
        .item(Item(
            .fileOpenWith,
            alternate: Alternate(.fileAlwaysOpenWith),
            presentation: .submenu,
            children: [.dynamic(.openWithApps), .separator, .command(.fileFindAppInAppStore), .command(.fileChooseAnotherApp)]
        ))
    }

    /// Compress To ▸.
    static var compressToChildren: [Element] {
        [
            .command(.archiveCompressToZip),
            .command(.archiveCompressTo7z),
            .command(.archiveCompressToTar),
            .separator,
            .command(.archiveCompressWithOptions),
        ]
    }

    /// Send To ▸ (CMD-209 order).
    static var sendToChildren: [Element] {
        [
            .command(.shareSendToCompressedFolder),
            .command(.shareSendToDesktop),
            .command(.shareSendToDocuments),
            .command(.shareEmail),
            .command(.shareAirDrop, alternate: Alternate(.shareSendToBluetooth, condition: .has(.bluetoothFileExchangeInstalled))),
            .inline(.shareSendToVolume, .sendToVolumes),
            .inline(.shareSendToCustom, .sendToEntries),
            .separator,
            .command(.shareCustomizeSendTo),
        ]
    }

    /// Give Access To ▸.
    static var giveAccessChildren: [Element] {
        [.command(.shareRemoveAccess), .command(.shareSpecificPeople), .separator, .command(.shareAdvancedSharing)]
    }

    /// The Tags colour row: the favourite tag toggles are its buttons.
    static var tagRow: Element {
        .palette(.fileTags, [
            .command(.fileToggleFavoriteTag1), .command(.fileToggleFavoriteTag2), .command(.fileToggleFavoriteTag3),
            .command(.fileToggleFavoriteTag4), .command(.fileToggleFavoriteTag5), .command(.fileToggleFavoriteTag6),
            .command(.fileToggleFavoriteTag7),
        ])
    }

    /// Image ▸.
    static var imageChildren: [Element] {
        [
            .command(.imageRotateLeft),
            .command(.imageRotateRight),
            .command(.imageSetDesktopPicture),
            .separator,
            .command(.imageConvert),
            .command(.imageCreatePDF),
        ]
    }

    /// Media ▸.
    static var mediaChildren: [Element] {
        [
            .command(.mediaPlay),
            .command(.mediaPlayAll),
            .command(.mediaPlayOnAirPlay),
            .command(.mediaAddToMusicPlaylist),
            .separator,
            .command(.mediaSlideShow),
        ]
    }

    /// AI Actions ▸ in the File menu (`image.eraseObjects` is not provided, D-56): the document
    /// actions need Apple Intelligence and are hidden without it; the Vision image actions do not
    /// need it and appear for images (DEV-130).
    /// AI Actions ▸ appears when an action applies to the selection and is turned on
    /// (`aiEligibleType`), and either Apple Intelligence is available or the selection holds an
    /// image (whose Vision actions work without it, DEV-130).
    static var intelligenceMenuCondition: Condition {
        .all([.has(.aiEligibleType), .any([.has(.appleIntelligenceAvailable), .has(.image)])])
    }

    static var intelligenceChildren: [Element] {
        [
            .command(.toolsSummarize, when: .has(.appleIntelligenceAvailable)),
            .command(.toolsCreateFAQ, when: .has(.appleIntelligenceAvailable)),
            .command(.toolsAskAboutFile, when: .has(.appleIntelligenceAvailable)),
            .separator,
            .command(.imageRemoveBackground, when: .has(.image)),
            .command(.imageBlurBackground, when: .has(.image)),
            .command(.imageVisualLookUp, when: .has(.image)),
        ]
    }

    /// Quick Actions ▸.
    static var quickActionsItem: Element {
        .item(Item(
            .toolsQuickActions,
            presentation: .submenu,
            children: [.dynamic(.quickActions), .separator, .command(.toolsEditCustomActions)]
        ))
    }

    private static var fileMenu: [Element] {
        [
            .command(.fileNewWindow),
            .command(.tabNew),
            .command(.fileNewFolder),
            .command(.fileNewFolderWithSelection),
            .submenu(.fileNewMenu, newMenuChildren),
            .dynamicSubmenu(.imageImportFromDevice, .continuityCamera),
            .separator,
            .command(.fileOpen, alternate: Alternate(.fileOpenAndCloseWindow)),
            .command(.fileOpenInNewTab),
            .command(.fileOpenInNewWindow),
            openWithItem,
            .command(.fileEdit),
            .command(.fileQuickLook, alternate: Alternate(.fileQuickLookFullScreen, presets: [.finder])),
            .command(.filePreviewAnyway, when: .has(.previewBlocked)),
            .command(.fileOpenFileLocation),
            .command(.fileFixAlias),
            .command(.fileShowPackageContents),
            .command(.fileShowInFinder),
            .command(.toolsOpenInTerminal, alternate: Alternate(.toolsOpenInTerminalTab)),
            .command(.toolsAnalyzeDiskSpace),
            .separator,
            .command(.tabClose, alternate: Alternate(.windowCloseAll)),
            .command(.windowCloseWindow),
            .separator,
            .command(.fileProperties),
            .command(.fileRename),
            .command(.fileBatchRename),
            .command(.fileDuplicate),
            .command(.fileResumeCopy, when: .has(.partialCopy)),
            .command(.fileResumeInFinder, when: .has(.finderPartialCopy)),
            .command(.fileCreateAlias),
            .command(.filePinToQuickAccess),
            .command(.fileRemoveFromQuickAccess),
            .command(.fileAddToFavorites),
            .command(.fileRemoveFromRecent),
            .dynamicSubmenu(.fileIncludeInLibrary, .libraries, trailing: [.separator, .command(.toolsNewLibrary)]),
            tagRow,
            .command(.fileEditTags),
            .command(.fileRemoveAllTags),
            .separator,
            .submenu(.archiveCompressToMenu, compressToChildren),
            .command(.archiveExtractAll),
            .command(.archiveExtractHere),
            .command(.archiveExtractToFolderNamed),
            .dynamicSubmenu(.archiveExtractToMenu, .extractDestinations),
            .dynamicSubmenu(.archiveFilenameEncoding, .filenameEncodings, when: .has(.nonUTF8ZipArchive)),
            .command(.driveMount),
            .command(.driveEject),
            // A normal item, not the [⌥] alternate of Eject: its ⌥⇧⌘E is not ⌘E plus ⌥, because
            // ⌥⌘E is the default global shortcut (D-05), which the system takes before the app.
            .command(.driveEjectAll),
            .separator,
            .dynamicSubmenu(.shareShareMenu, .shareServices),
            .submenu(.shareSendToMenu, sendToChildren),
            .submenu(.shareGiveAccessMenu, giveAccessChildren),
            .command(.filePrint),
            .separator,
            .command(.fileMoveToTrash, alternate: Alternate(.fileDeletePermanently)),
            .command(.trashShowDeleteConfirmation),
            .command(.archiveDeleteFromArchive),
            .command(.trashRestore),
            .command(.trashRestoreAll),
            .command(.trashRestoreTo),
            .command(.fileRestorePreviousVersions),
            .command(.fileBrowseTimeMachine),
            .command(.fileRemoveProperties),
            .command(.fileCustomizeFolder),
            .separator,
            .submenu(.imageMenu, when: .has(.image), imageChildren),
            .submenu(.mediaMenu, when: .has(.audioOrVideo), mediaChildren),
            .submenu(.toolsIntelligenceMenu, when: intelligenceMenuCondition, intelligenceChildren),
            quickActionsItem,
            .command(.toolsInstallFont, when: .has(.font)),
            .command(.toolsInstallFontForAllUsers, when: .has(.font)),
        ]
    }

    // MARK: Edit

    /// Copy Path As ▸.
    static var copyPathAsChildren: [Element] {
        [
            .command(.editCopyName),
            .command(.editCopyNameWithoutExtension),
            .command(.editCopyParentPath),
            .command(.editCopyHomeRelativePath),
            .separator,
            .command(.editCopyAsUNCPath),
        ]
    }

    /// The property filters of Search Options: Date Modified ▸, Kind ▸, Size ▸, Other Properties ▸.
    private static var searchOptionFilters: [Element] {
        [
            .dynamicSubmenu(.searchDateModified, .datePeriods),
            .dynamicSubmenu(.searchKind, .kinds),
            .dynamicSubmenu(.searchSize, .sizeBuckets),
            .dynamicSubmenu(.searchOtherProperties, .otherProperties),
        ]
    }

    /// Edit ▸ Find ▸ Search Options ▸: the property filters, --- Search Syntax…. The menu bar
    /// lists Advanced Options as a sibling (Appendix A §4, SRCH-082).
    static var searchOptionsChildren: [Element] {
        searchOptionFilters + [.separator, .command(.searchSyntaxHelp)]
    }

    /// Advanced Options ▸ (`search.advancedMenu`, SRCH-080).
    static var searchAdvancedChildren: [Element] {
        [
            .command(.searchIncludeFileContents),
            .command(.searchIncludeSystemFiles),
            .command(.searchIncludeZippedFolders),
            .separator,
            .command(.searchChangeIndexedLocations),
        ]
    }

    /// The command bar's and the scope bar's Search Options ▾ (SRCH-082): Date Modified ▸,
    /// Kind ▸, Size ▸, Other Properties ▸, Advanced Options ▸, --- Search Syntax…. The items
    /// are the menu bar's commands, so check marks and enablement agree with Edit ▸ Find.
    static var searchOptionsBarChildren: [Element] {
        searchOptionFilters + [.submenu(.searchAdvancedMenu, searchAdvancedChildren), .separator, .command(.searchSyntaxHelp)]
    }

    private static var findChildren: [Element] {
        [
            .command(.searchFind),
            .command(.searchFindInThisMac),
            .command(.searchFindInCurrentFolder),
            .separator,
            .submenu(.searchScopeMenu, [
                .command(.searchScopeThisMac),
                .command(.searchScopeCurrentFolder),
                .command(.searchScopeAllSubfolders),
                .command(.searchScopeShared),
                .separator,
                .command(.searchScopeCustom),
            ]),
            .dynamicSubmenu(.searchSearchAgainIn, .searchAgainInScopes),
            .submenu(.searchOptionsMenu, searchOptionsChildren),
            .submenu(.searchAdvancedMenu, searchAdvancedChildren),
            .dynamicSubmenu(.searchRecentSearches, .recentSearches, trailing: [.separator, .command(.searchClearHistory)]),
            .separator,
            .command(.searchSave),
            .command(.searchCopyLink),
            .command(.searchShowAllWithColor),
            .command(.searchInNewTab),
            .command(.searchClose),
        ]
    }

    private static var editMenu: [Element] {
        [
            .command(.editUndo),
            .command(.editRedo),
            .separator,
            .command(.editCut),
            .command(.editCopy),
            .command(.editPaste, alternate: Alternate(.editMoveItemHere)),
            .command(.editPasteAlias),
            .command(.editPasteAsNewFile),
            .command(.editPasteAndMatchStyle),
            .separator,
            .command(.editCopyAsPath, alternate: Alternate(.editCopyAsPathUnquoted, presets: [.windows])),
            .submenu(.editCopyPathAsMenu, copyPathAsChildren),
            .dynamicSubmenu(.editCopyTo, .destinations, trailing: [.separator, .command(.editCopyToFolder)]),
            .dynamicSubmenu(.editMoveTo, .destinations, trailing: [.separator, .command(.editMoveToFolder)]),
            .command(.editCopyToOtherSide),
            .command(.editMoveToOtherSide),
            .separator,
            .command(.selectAll),
            .command(.selectNone),
            .command(.selectInvert),
            .command(.selectToggleFocused),
            .separator,
            .submenu(.searchMenu, findChildren),
            .separator,
            .command(.editShowClipboard),
            .system(.editMenuAdditions),
        ]
    }

    // MARK: View

    /// The eight layouts (View menu, View ▾, background View ▸).
    static var layoutItems: [Element] {
        [
            .command(.viewLayoutExtraLargeIcons),
            .command(.viewLayoutLargeIcons),
            .command(.viewLayoutMediumIcons),
            .command(.viewLayoutSmallIcons),
            .command(.viewLayoutList),
            .command(.viewLayoutDetails),
            .command(.viewLayoutTiles),
            .command(.viewLayoutContent),
        ]
    }

    /// Sort By ▸.
    static var sortChildren: [Element] {
        [
            .command(.sortByName),
            .command(.sortByDateModified),
            .command(.sortByType),
            .command(.sortBySize),
            .command(.sortByDateCreated),
            .command(.sortByTags),
            .command(.sortByDateAdded),
            .command(.sortByDateAccessed),
            .command(.sortByDateLastOpened, when: .preset(.finder)),
            .inline(.sortByColumn, .sortColumns),
            .separator,
            .command(.sortAscending),
            .command(.sortDescending),
            .separator,
            .command(.sortMore),
        ]
    }

    /// Group By ▸.
    static var groupChildren: [Element] {
        [
            .command(.groupNone),
            .command(.groupByName),
            .command(.groupByDateModified),
            .command(.groupByType),
            .command(.groupBySize),
            .command(.groupByDateCreated),
            .command(.groupByTags),
            .command(.groupByDateAdded),
            .command(.groupByDateAccessed),
            .command(.groupByDateLastOpened, when: .preset(.finder)),
            .inline(.groupByColumn, .groupColumns),
            .separator,
            .command(.groupAscending),
            .command(.groupDescending),
            .separator,
            .command(.groupMore),
            .separator,
            .command(.groupCollapse),
            .command(.groupCollapseAll),
            .command(.groupExpandAll),
            .command(.groupSelectAll),
        ]
    }

    /// Filter ▸ / Filter ▾.
    static var filterItem: Element {
        .dynamicSubmenu(.viewFilterMenu, .kindFilters, trailing: [.separator, .command(.viewClearFilters)])
    }

    /// Navigation Pane ▸ (View menu).
    private static var navigationPaneChildren: [Element] {
        [
            .command(.viewNavigationPane),
            .command(.viewNavigationPaneWider),
            .command(.viewNavigationPaneNarrower),
            .separator,
            .command(.navExpandToOpenFolder),
            .command(.navShowAllFolders),
            .command(.navShowLibraries),
            .separator,
            .command(.navExpandToCurrentFolder),
            .command(.navExpand),
            .command(.navCollapse),
            .command(.navExpandAll),
            .command(.navCollapseAll),
            .separator,
            .command(.navShowHome),
            .command(.navShowGallery),
            .command(.navShowThisMac),
            .command(.navShowNetwork),
            .command(.navShowServers),
            .command(.navShowWorkspaces),
            .command(.navShowTags),
            .command(.navShowTrash),
            .separator,
            .command(.navMovePinUp),
            .command(.navMovePinDown),
            .command(.navResetDefaultPins),
            .command(.navResetSectionOrder),
            .separator,
            .command(.navRenameTag),
            .dynamicSubmenu(.navTagColor, .tagColors),
            .command(.tagAddToFavorites),
            .command(.tagRemoveFromFavorites),
            .command(.navDeleteTag),
            .command(.navRemoveFromNavigationPane),
            .separator,
            .command(.navSettings),
        ]
    }

    private static var viewMenu: [Element] {
        layoutItems + [
            .separator,
            .command(.viewCompact),
            .command(.viewZoomIn),
            .command(.viewZoomOut),
            .command(.viewZoomActualSize),
            .submenu(.viewTextSizeMenu, [.command(.viewTextBigger), .command(.viewTextSmaller), .command(.viewTextDefault)]),
            .separator,
            .submenu(.sortMenu, sortChildren),
            .submenu(.groupMenu, groupChildren),
            filterItem,
            .submenu(.columnMenu, [
                .inline(.columnToggle, .columns),
                .separator,
                .command(.columnSizeToFit),
                .command(.columnMoveLeft),
                .command(.columnMoveRight),
                .dynamicSubmenu(.columnFilter, .columnFilterBuckets),
                .separator,
                .command(.columnResetToDefault),
                .command(.columnChooseDetails),
            ]),
            .command(.columnSizeAllToFit),
            .command(.viewExpandFolder),
            .command(.viewCollapseFolder),
            .command(.viewExpandAllSubfolders),
            .command(.viewCollapseAllFolders),
            .separator,
            .submenu(.navMenu, navigationPaneChildren),
            .command(.viewDetailsPane),
            .command(.viewPreviewPane),
            .command(.viewSidePaneWider),
            .command(.viewSidePaneNarrower),
            .separator,
            .command(.viewTwoFolders),
            .command(.viewOtherSide),
            .command(.viewSwapSides),
            .separator,
            .submenu(.viewShowMenu, [
                .command(.viewItemCheckBoxes),
                .command(.viewFileNameExtensions),
                .command(.viewHiddenItems),
                .command(.viewProtectedSystemFiles),
            ]),
            .command(.viewHideSelected),
            .separator,
            .command(.viewRefresh),
            .command(.viewStop),
            .command(.mediaSlideShow),
            .separator,
            .command(.viewCommandBar),
            .command(.viewCustomizeCommandBar),
            .dynamicSubmenu(.viewCommandBarLabels, .commandBarLabelModes),
            .command(.viewStatusBar),
            .command(.viewStatusBarFreeSpace),
            .command(.viewStatusBarZoomSlider),
            .command(.viewAlwaysShowTabBar),
            .command(.viewViewOptions),
            .submenu(.viewFolderViewMenu, [
                .command(.viewAlwaysOpenInThisView),
                .dynamicSubmenu(.viewOptimizeFolderFor, .folderTypes),
                .separator,
                .command(.viewApplyToFolders),
                .command(.viewApplyToSubfolders),
                .separator,
                .command(.viewResetFolder),
                .command(.viewResetAllFolders),
            ]),
            .command(.viewCustomizeHome),
            .dynamicSubmenu(.viewGalleryCollection, .galleryCollections, trailing: [.separator, .command(.viewManageCollection)]),
            .command(.imageAddPhonePhotos),
            .dynamicSubmenu(.viewArrangeBy, .libraryArrangements),
            .separator,
            .item(Item(.windowFullScreen, isSystemProvided: true)),
        ]
    }

    // MARK: Go

    private static var goMenu: [Element] {
        [
            .command(.goBack),
            .command(.goForward),
            .command(.goUp),
            .command(.goEnclosingInNewTab),
            .separator,
            .command(.goHome),
            .command(.goGallery),
            .command(.goThisMac),
            .command(.goNetwork),
            .command(.goLibraries),
            .dynamicSubmenu(.goTags, .tags),
            .command(.goTrash),
            .separator,
            .command(.goHomeFolder),
            .command(.goDesktop),
            .command(.goDocuments),
            .command(.goDownloads),
            .command(.goPictures),
            .command(.goMusic),
            .command(.goMovies),
            .command(.goApplications),
            .command(.goUtilities),
            .command(.goLibrary),
            .command(.goICloudDrive),
            .dynamicSubmenu(.goCloudStorage, .cloudProviders),
            .command(.goRecents),
            .command(.goAirDrop),
            .separator,
            .dynamicSubmenu(.goPinnedFolders, .pinnedFolders),
            .dynamicSubmenu(.goFrequentFolders, .frequentFolders),
            .dynamicSubmenu(.goRecentFolders, .recentFolders, trailing: [.separator, .command(.goClearRecentFolders)]),
            .dynamicSubmenu(.goHistory, .history),
            .separator,
            .command(.goFindCommandOrFolder),
            .command(.goGoToFolder),
            .command(.addressEdit),
            .command(.addressShowHistory),
            .submenu(.addressMenu, [
                .command(.addressCopyAddress),
                .command(.addressCopyAddressAsText),
                .separator,
                .command(.addressPasteAndGo),
                .separator,
                .command(.addressClearHistory),
            ]),
            .separator,
            .command(.networkConnectToServer),
            .submenu(.serverMenu, [
                .command(.serverShowAll),
                .separator,
                .command(.serverNew),
                .command(.serverNewGroup),
                .command(.serverAdd),
                .command(.serverImportSSH),
                .separator,
                .command(.serverOpen),
                .dynamicSubmenu(.serverConnect, .serverWays),
                .command(.serverOpenInNewTab),
                .command(.serverCheckAgain),
                .command(.serverDisconnect),
                .separator,
                .command(.serverEdit),
                .command(.serverDuplicate),
                .command(.serverRename),
                .command(.serverMakeDefault),
                .command(.serverMoveUp),
                .command(.serverMoveDown),
                .command(.serverCopyAddress),
                .separator,
                .command(.serverRemove),
            ]),
        ]
    }

    // MARK: Tools

    /// Libraries ▸ (Tools menu).
    static var librariesChildren: [Element] {
        [
            .command(.toolsNewLibrary),
            .command(.toolsManageLibrary),
            .dynamicSubmenu(.toolsSetSaveLocation, .libraryMembers),
            .dynamicSubmenu(.toolsOptimizeLibraryFor, .libraryTypes),
            .command(.toolsLibraryShowInNavigationPane),
            .command(.toolsChangeLibraryIcon),
            .command(.toolsRestoreLibrarySettings),
            .command(.toolsDeleteLibrary),
            .separator,
            .command(.toolsRestoreDefaultLibraries),
        ]
    }

    /// Options ▾ of a comparison (CMP-007).
    static let comparisonOptions: [Element] = [
        .command(.compareIgnoreWhitespace), .command(.compareIgnoreCase), .command(.compareIgnoreLineEndings),
        .separator,
        .command(.compareIncludeHiddenItems),
    ]

    private static var toolsMenu: [Element] {
        [
            .submenu(.compareMenu, [
                .command(.compareSelection),
                .command(.compareRemember),
                .command(.compareWithRemembered),
                .dynamicSubmenu(.compareWithTab, .comparisonTabs),
                .separator,
                .command(.compareCopyToLeft),
                .command(.compareCopyToRight),
                .separator,
                .command(.comparePreviousDifference),
                .command(.compareNextDifference),
                .separator,
                .command(.compareSwapSides),
                .submenu(.compareOptionsMenu, comparisonOptions),
            ]),
            .separator,
            .command(.networkMapNetworkDrive),
            .command(.networkDisconnectNetworkDrive),
            .command(.networkAddNetworkLocation),
            .command(.networkRemoveNetworkLocation),
            .submenu(.networkMenu, [
                .command(.networkConnectAs),
                .command(.networkForgetPassword),
                .command(.networkShareScreen),
                .command(.networkRemoteDesktop),
                .command(.networkConnectSSH),
                .command(.networkOpenDeviceWebpage),
                .separator,
                .command(.networkCopyServerAddress),
                .command(.networkReconnectAtLogin),
                .command(.networkDisconnect),
                .separator,
                .command(.networkSettings),
            ]),
            .separator,
            .submenu(.driveMenu, [
                .command(.fileRename),
                .command(.driveFormat),
                .command(.driveEncrypt),
                .command(.driveDecrypt),
                .command(.driveUnlock),
                .command(.driveChangePassword),
                .command(.driveFirstAid),
                .command(.driveCleanUp),
                .separator,
                .command(.driveEject),
                .command(.driveEjectAll),
                .command(.driveEjectForWindows),
                .separator,
                .command(.driveOpenAutoPlay),
                .command(.driveImportPictures),
            ]),
            .submenu(.driveDiskImageMenu, [
                .command(.driveMount),
                .command(.driveVerifyImage),
                .command(.driveBurnImage),
                .separator,
                .command(.driveNewDiskImageFromFolder),
                .separator,
                .command(.driveBurnToDisc),
                .command(.driveFinishBurning),
                .command(.driveEraseDisc),
            ]),
            .submenu(.cloudMenu, [
                .command(.cloudDownloadNow),
                .command(.cloudKeepOnDevice),
                .command(.cloudFreeUpSpace),
                .command(.cloudFreeUpSpaceInCloud),
                .separator,
                .command(.cloudPauseSync),
                .command(.cloudExcludeFromSync),
                .command(.cloudResolveConflicts),
                .separator,
                .command(.cloudOpenProviderApp),
                .command(.cloudICloudSettings),
            ]),
            .submenu(.toolsLibrariesMenu, librariesChildren),
            .separator,
            .command(.toolsCheckSecurity),
            .command(.fileTakeOwnership),
            .command(.toolsRunInTerminal),
            .command(.toolsRunInTerminalAsAdmin),
            .command(.toolsOpenUsingRosetta),
            .command(.toolsAddToDock),
            .command(.toolsUninstallApp),
            .separator,
            .dynamicSubmenu(.toolsCustomActions, .customActions, trailing: [.separator, .command(.toolsEditCustomActions)]),
            .command(.toolsFolderActionsSetup),
            .command(.toolsAutomaticRules),
            .command(.toolsCreateRuleForFolder),
            .separator,
            .submenu(.toolsSystemMenu, [
                .command(.toolsSystemSettings),
                .command(.toolsAboutThisMac),
                .separator,
                .command(.toolsDiskUtility),
                .command(.toolsActivityMonitor),
                .separator,
                .command(.networkSettings),
                .command(.toolsPrintersAndScanners),
                .command(.toolsSharingSettings),
                .command(.toolsStorageSettings),
                .command(.toolsDefaultApps),
            ]),
            .separator,
            .command(.navImportFinderFavorites),
            .command(.toolsClearHistory),
            .command(.appSettings, title: .variant(.toolsMenu)),
        ]
    }

    // MARK: Window

    private static var windowMenu: [Element] {
        [
            .command(.windowMinimize, alternate: Alternate(.windowMinimizeAll)),
            .command(.windowZoom),
            .system(.windowTiling),
            .command(.windowMoveToMainDisplay),
            .command(.windowGatherWindows),
            .separator,
            .command(.tabPrevious),
            .command(.tabNext),
            .submenu(.tabSelectMenu, [
                .command(.tabSelect1), .command(.tabSelect2), .command(.tabSelect3), .command(.tabSelect4),
                .command(.tabSelect5), .command(.tabSelect6), .command(.tabSelect7), .command(.tabSelect8),
                .command(.tabSelect9),
            ]),
            .command(.tabMoveLeft),
            .command(.tabMoveRight),
            .separator,
            .command(.tabDuplicate),
            .command(.tabReopenClosed),
            .command(.tabCloseOthers),
            .command(.tabCloseToRight),
            .command(.tabMoveToNewWindow),
            .command(.tabMergeAllWindows),
            .separator,
            .submenu(.workspaceMenu, [
                .command(.workspaceSelect1), .command(.workspaceSelect2), .command(.workspaceSelect3), .command(.workspaceSelect4), .command(.workspaceSelect5),
                .command(.workspaceSelect6), .command(.workspaceSelect7), .command(.workspaceSelect8), .command(.workspaceSelect9),
                .separator,
                .command(.workspaceSaveTabs),
                .command(.workspaceUpdate),
                .command(.workspaceOpenInNewWindow),
                .separator,
                .command(.workspaceRename),
                .dynamicSubmenu(.workspaceSymbol, .workspaceSymbols),
                .command(.workspaceMoveUp),
                .command(.workspaceMoveDown),
                .command(.workspaceDelete),
            ]),
            .separator,
            .command(.windowFocusNextArea),
            .command(.windowFocusPreviousArea),
            .command(.windowShowContextMenu),
            .separator,
            .command(.windowFileOperations),
            .separator,
            .command(.windowBringAllToFront),
            .separator,
            .inline(.windowWindowList, .windowList),
        ]
    }

    // MARK: Help and Debug

    private static var helpMenu: [Element] {
        [
            .system(.helpSearchField),
            .command(.helpMacExplorerHelp),
            .command(.helpKeyboardShortcuts),
            .command(.helpShortcutDiagnostics),
            .command(.helpComingFromWindows),
            .separator,
            .command(.helpWhatsNew),
            .command(.helpSetUp),
            .command(.helpCollectDiagnostics),
            .command(.helpUninstall),
        ]
    }

    private static var debugMenu: [Element] {
        [
            .command(.debugRenderSnapshot),
            .command(.debugDumpModelState),
            .command(.debugPerformanceHUD),
            .separator,
            .command(.debugResetAllSettings),
        ]
    }
}
