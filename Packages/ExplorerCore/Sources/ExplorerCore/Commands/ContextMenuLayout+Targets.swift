import Foundation

// The per-target item lists of Appendix A §5.2–§5.29 (compact style, defaults), with the shared
// blocks of §5.1 expanded in place and the decision-log changes: D-56 (file.previewAnyway in
// [OPEN-FILE], tag.addToFavorites/removeFromFavorites and search.showAllWithColor in the tag
// menus, image.eraseObjects not provided).

extension ContextMenuLayout {
    typealias Element = MenuLayout.Element

    /// The default item list of a target kind (before the construction rules of ``resolve(_:options:)``).
    public static func elements(for kind: TargetKind) -> [MenuLayout.Element] {
        switch kind {
        case .file: fileMenu
        case .folder: folderMenu
        case .multipleItems: multipleItemsMenu
        case .folderBackground: folderBackgroundMenu
        case .application: applicationMenu
        case .alias: aliasMenu
        case .image: imageMenu
        case .archive: archiveMenu
        case .archiveEntry: archiveEntryMenu
        case .diskImage: diskImageMenu
        case .internalVolume: internalVolumeMenu
        case .removableVolume: removableVolumeMenu
        case .networkVolume: networkVolumeMenu
        case .networkHost: networkHostMenu
        case .savedNetworkLocation: savedNetworkLocationMenu
        case .networkBackground: networkBackgroundMenu
        case .device: deviceMenu
        case .trashBackground: trashBackgroundMenu
        case .trashItem: trashItemMenu
        case .homePinnedFolder: homePinnedFolderMenu
        case .homeFrequentFolder: homeFrequentFolderMenu
        case .homeFavorite: homeFavoriteMenu
        case .homeRecentItem: homeRecentItemMenu
        case .homeRecommended: [.command(.fileOpen, isDefault: true), .command(.fileOpenFileLocation), .separator, .command(.fileRemoveFromRecent)]
        case .homeQuickAccessHeader: [.command(.navResetDefaultPins), .command(.navImportFinderFavorites), .separator, .command(.viewCustomizeHome)]
        case .homeRecentHeader: [.command(.toolsClearHistory), .separator, .command(.viewCustomizeHome)]
        case .homeSectionHeader: [.command(.viewCustomizeHome)]
        case .homeBackground: [MenuLayout.filterItem, .command(.viewRefresh), .separator, .command(.viewCustomizeHome), .separator, .command(.toolsClearHistory)]
        case .thisMacStandardFolder: thisMacStandardFolderMenu
        case .thisMacBackground: thisMacBackgroundMenu
        case .navigationHome: [.command(.fileOpenInNewTab), .command(.fileOpenInNewWindow), .separator, .command(.viewCustomizeHome), .separator, .command(.navShowHome)]
        case .navigationGallery: [.command(.fileOpenInNewTab), .command(.fileOpenInNewWindow), .separator, .command(.viewManageCollection), .separator, .command(.navShowGallery)]
        case .navigationCloudRoot: navigationCloudRootMenu
        case .navigationPin: navigationPinMenu
        case .navigationMissingPin: [.command(.filePinToQuickAccess, title: .variant(.alternate)), .separator, .command(.fileProperties)]
        case .navigationFolder: navigationFolderMenu
        case .navigationThisMac: navigationThisMacMenu
        case .navigationInternalVolume: expandCollapse + [.separator] + internalVolumeMenu
        case .navigationRemovableVolume: expandCollapse + [.separator] + removableVolumeMenu
        case .navigationNetworkVolume: expandCollapse + [.separator] + networkVolumeMenu
        case .navigationNetwork: navigationNetworkMenu
        case .navigationNetworkHost: networkHostMenu
        case .navigationLibrariesRoot: openFolder + [.separator, .command(.toolsNewLibrary), .command(.toolsRestoreDefaultLibraries), .separator, .command(.navShowLibraries)]
        case .navigationLibrary, .library: libraryMenu
        case .navigationTagsHeader: [.command(.navShowTags), .separator] + sectionOrder + [.separator, .command(.navSettings)]
        case .navigationTag: navigationTagMenu
        case .navigationWorkspace: navigationWorkspaceMenu
        case .navigationWorkspacesHeader: [.command(.workspaceSaveTabs), .separator, .command(.navShowWorkspaces), .separator] + sectionOrder + [.separator, .command(.navSettings)]
        case .server: serverMenu
        case .serverGroup: serverGroupMenu
        case .serverWay: serverWayMenu
        case .serversHeader: serversHeaderMenu
        case .navigationTrash: openFolder + [.separator, .command(.filePinToQuickAccess), .separator, .command(.trashEmpty), .separator, .command(.trashSettings), .separator, .command(.navShowTrash)]
        case .navigationBackground: navigationBackgroundMenu
        case .breadcrumbSegment: breadcrumbSegmentMenu
        case .addressField: [.system(.textEditing), .separator, .command(.addressPasteAndGo)]
        case .tab: tabMenu
        case .tabStripBackground: [.command(.tabNew), .command(.tabReopenClosed), .separator, .command(.tabMergeAllWindows), .separator, .command(.viewAlwaysShowTabBar)]
        case .columnHeader: columnHeaderMenu
        case .groupHeader: groupHeaderMenu
        case .searchResultsBackground: viewGroup(withGroupBy: true) + [.separator, .submenu(.searchOptionsMenu, MenuLayout.searchOptionsChildren), .command(.searchSave), .command(.searchCopyLink), .command(.searchClose)]
        case .tagViewBackground: tagViewBackgroundMenu
        case .tagToken: tagTokenMenu
        case .galleryItem: galleryItemMenu
        case .statusBar: statusBarMenu
        case .commandBar: [.dynamicSubmenu(.viewCommandBarLabels, .commandBarLabelModes), .command(.viewCustomizeCommandBar), .separator, .command(.viewCommandBar, title: .variant(.alternate))]
        }
    }

    // MARK: Shared blocks (§5.1)

    /// [OPEN-FILE] (plus D-56 Preview Anyway for blocked previews).
    static var openFile: [Element] {
        [
            .command(.fileOpen, isDefault: true),
            MenuLayout.openWithItem,
            .command(.fileEdit, when: .has(.editorConfigured)),
            .command(.fileQuickLook),
            .command(.filePreviewAnyway, when: .has(.previewBlocked)),
        ]
    }

    /// [OPEN-FOLDER].
    static var openFolder: [Element] {
        [.command(.fileOpen, isDefault: true), .command(.fileOpenInNewTab), .command(.fileOpenInNewWindow)]
    }

    /// [CLIP].
    static var clip: [Element] {
        [.command(.editCut), .command(.editCopy), .command(.fileRename), .command(.fileDuplicate)]
    }

    static var shareMenu: Element { .dynamicSubmenu(.shareShareMenu, .shareServices) }
    static var compressTo: Element { .submenu(.archiveCompressToMenu, MenuLayout.compressToChildren) }

    /// [ORGANIZE-FILE].
    static var organizeFile: [Element] {
        [shareMenu, compressTo, .command(.editCopyAsPath), .command(.fileAddToFavorites), .separator] + compare
    }

    /// The first and the second step of comparing two items that are not next to each other
    /// (CMP-011).
    static var compare: [Element] { [.command(.compareWithRemembered), .command(.compareRemember)] }

    /// [TAGS].
    static var tags: [Element] { [MenuLayout.tagRow, .command(.fileEditTags)] }

    /// [EXTENSIONS]. Services move to the end of item menus during resolution (D-68).
    static var extensions: [Element] { [MenuLayout.quickActionsItem, .dynamicSubmenu(.appServices, .systemServices)] }

    static var sendTo: Element { .submenu(.shareSendToMenu, MenuLayout.sendToChildren) }
    static var copyPathAs: Element { .submenu(.editCopyPathAsMenu, MenuLayout.copyPathAsChildren) }
    static var giveAccess: Element { .submenu(.shareGiveAccessMenu, MenuLayout.giveAccessChildren) }
    static var includeInLibrary: Element { .dynamicSubmenu(.fileIncludeInLibrary, .libraries, trailing: [.separator, .command(.toolsNewLibrary)]) }

    /// [MORE-FILE].
    static var moreFile: Element {
        .submenu(.fileMoreOptionsMenu, [
            .command(.filePrint), sendTo, .command(.fileCreateAlias), copyPathAs,
            .separator,
            giveAccess, .command(.fileRestorePreviousVersions), .command(.toolsCheckSecurity),
            .separator,
            .command(.fileShowInFinder),
        ])
    }

    /// More Options ▸ of folders (§5.3).
    static var moreFolder: Element {
        .submenu(.fileMoreOptionsMenu, [
            sendTo, .command(.fileCreateAlias), includeInLibrary, copyPathAs,
            .separator,
            giveAccess, .command(.fileRestorePreviousVersions), .command(.fileCustomizeFolder),
            .command(.driveNewDiskImageFromFolder), .command(.toolsFolderActionsSetup), .command(.toolsCreateRuleForFolder),
            .separator,
            .command(.fileShowInFinder),
        ])
    }

    /// The short More Options ▸ of multiple items, applications and aliases.
    static var moreShort: Element {
        .submenu(.fileMoreOptionsMenu, [sendTo, .command(.fileCreateAlias), copyPathAs, .separator, .command(.fileShowInFinder)])
    }

    /// More Options ▸ of volumes (§5.11, §5.12).
    static var moreVolume: Element {
        .submenu(.fileMoreOptionsMenu, [
            .command(.shareAdvancedSharing), .command(.fileRestorePreviousVersions), includeInLibrary, .command(.driveCleanUp),
            .separator,
            .command(.fileShowInFinder),
        ])
    }

    /// [TAIL].
    static var tail: [Element] { [.command(.fileMoveToTrash), .separator, .command(.fileProperties)] }

    /// Cloud provider ▸ (§5.2).
    static var cloudProvider: Element {
        .submenu(.cloudProviderMenu, when: .has(.cloudItem), [
            .command(.cloudDownloadNow), .command(.cloudKeepOnDevice), .command(.cloudFreeUpSpace),
            .separator,
            .command(.cloudPauseSync), .command(.cloudExcludeFromSync), .command(.cloudResolveConflicts),
            .separator,
            shareMenu, .command(.cloudOpenProviderApp), .command(.fileShowInFinder),
        ])
    }

    /// The document actions need Apple Intelligence (FoundationModels); they are hidden while it
    /// is unavailable (DEV-130, DEV-137).
    static var aiAvailable: MenuLayout.Condition { .all([.has(.appleIntelligenceAvailable), .has(.aiEligibleType)]) }

    /// AI Actions ▸ of documents (Summarize, Create FAQ, Ask About This File…).
    static var documentIntelligence: Element {
        .submenu(.toolsIntelligenceMenu, when: aiAvailable, [.command(.toolsSummarize), .command(.toolsCreateFAQ), .command(.toolsAskAboutFile)])
    }

    /// AI Actions ▸ of images (`image.eraseObjects` is not provided, D-56). Remove Background,
    /// Blur Background and Visual Look Up run on Vision and VisionKit, not on Apple
    /// Intelligence, so only `integrations.ai.enabled` and the per-action switches (folded into
    /// `aiEligibleType`) decide (DEV-130).
    static var imageIntelligence: Element {
        .submenu(.toolsIntelligenceMenu, when: .has(.aiEligibleType),
                 [.command(.imageRemoveBackground), .command(.imageBlurBackground), .command(.imageVisualLookUp)])
    }

    /// View ▸ of backgrounds: the eight layouts, --- Compact View.
    static var layoutSubmenu: Element {
        .submenu(.viewLayoutMenu, MenuLayout.layoutItems + [.separator, .command(.viewCompact)])
    }

    static var sortSubmenu: Element { .submenu(.sortMenu, MenuLayout.sortChildren) }
    static var groupSubmenu: Element { .submenu(.groupMenu, MenuLayout.groupChildren) }

    /// View ▸ · Sort By ▸ · (Group By ▸) · Refresh.
    static func viewGroup(withGroupBy: Bool) -> [Element] {
        withGroupBy ? [layoutSubmenu, sortSubmenu, groupSubmenu, .command(.viewRefresh)] : [layoutSubmenu, sortSubmenu, .command(.viewRefresh)]
    }

    /// Expand / Collapse of tree nodes (one of them, by the node's state).
    static var expandCollapse: [Element] {
        [.command(.navExpand, when: .lacks(.nodeExpanded)), .command(.navCollapse, when: .has(.nodeExpanded))]
    }

    // MARK: §5.2–§5.10 items

    static var fileMenu: [Element] {
        openFile + [.separator] + clip + [.separator] + organizeFile + [
            .separator,
            .command(.toolsInstallFont, when: .has(.font)),
            .command(.toolsInstallFontForAllUsers, when: .has(.font)),
            .command(.toolsRunInTerminal, when: .has(.script)),
            .command(.toolsRunInTerminalAsAdmin, when: .has(.script)),
            .command(.mediaPlay, when: .has(.audioOrVideo)),
            .command(.mediaPlayAll, when: .has(.audioOrVideo)),
            .command(.mediaPlayOnAirPlay, when: .has(.audioOrVideo)),
            .command(.mediaAddToMusicPlaylist, when: .has(.audioOrVideo)),
            .command(.fileShowPackageContents, when: .has(.package)),
            cloudProvider,
            documentIntelligence,
            .separator,
        ] + tags + [.separator] + extensions + [.separator, moreFile, .separator] + tail
    }

    static var folderMenu: [Element] {
        openFolder + [
            .command(.fileResumeCopy, when: .has(.partialCopy)),
            .command(.fileResumeInFinder, when: .has(.finderPartialCopy)),
            .separator,
            .command(.editCut), .command(.editCopy),
            .command(.editPaste, title: .variant(.pasteIntoFolder), when: .has(.pasteboardHasFiles)),
            .command(.fileRename), .command(.fileDuplicate),
            .separator,
            .command(.filePinToQuickAccess), shareMenu, compressTo, .command(.editCopyAsPath),
            .separator,
        ] + compare + [
            .separator,
            .command(.toolsOpenInTerminal),
            .command(.toolsAnalyzeDiskSpace),
            cloudProvider,
            .separator,
        ] + tags + [.separator] + extensions + [.separator, moreFolder, .separator] + tail
    }

    static var multipleItemsMenu: [Element] {
        [
            .command(.fileOpen, isDefault: true),
            .item(MenuLayout.Item(.fileOpenWith, condition: .has(.allFilesShareAnApp), presentation: .submenu,
                                  children: [.dynamic(.openWithApps), .separator, .command(.fileFindAppInAppStore), .command(.fileChooseAnotherApp)])),
            .command(.fileOpenInNewTab, when: .has(.allFolders)),
            .command(.fileQuickLook),
            .separator,
            .command(.editCut), .command(.editCopy), .command(.fileRename), .command(.fileBatchRename), .command(.fileDuplicate),
            .separator,
            shareMenu, compressTo, .command(.editCopyAsPath), .command(.fileNewFolderWithSelection),
            .separator,
            .command(.compareSelection, title: .variant(.alternate)),
            .separator,
            .command(.filePinToQuickAccess, when: .has(.allFolders)),
            .command(.fileAddToFavorites, when: .has(.allFiles)),
            .separator,
            .command(.imageRotateLeft, when: .has(.allImages)),
            .command(.imageRotateRight, when: .has(.allImages)),
            .command(.imageSetDesktopPicture, when: .has(.allImages)),
            .separator,
        ] + tags + [.separator] + extensions + [.separator, moreShort, .separator] + tail
    }

    static var folderBackgroundMenu: [Element] {
        viewGroup(withGroupBy: true) + [
            .separator,
            .command(.editPaste), .command(.editPasteAlias), .command(.editPasteAsNewFile, when: .has(.pasteboardHasTextOrImage)),
            .separator,
            .command(.editUndo, when: .has(.canUndo)), .command(.editRedo, when: .has(.canRedo)),
            .separator,
            .submenu(.fileNewMenu, MenuLayout.newMenuChildren), .command(.fileNewFolder),
            .separator,
            .command(.toolsOpenInTerminal),
            .command(.toolsAnalyzeDiskSpace),
            .dynamicSubmenu(.compareWithTab, .comparisonTabs),
            .separator,
            .dynamicSubmenu(.imageImportFromDevice, .continuityCamera, when: .has(.continuityCameraAvailable)),
            .separator,
            .submenu(.fileMoreOptionsMenu, [
                .command(.filePinToQuickAccess), giveAccess, .command(.addressCopyAddress), .command(.toolsFolderActionsSetup),
                .command(.toolsCreateRuleForFolder),
                .separator,
                .command(.fileShowInFinder),
            ]),
            .separator,
            .command(.fileCustomizeFolder), .command(.viewViewOptions),
            .separator,
            .command(.fileProperties),
        ]
    }

    static var applicationMenu: [Element] {
        [
            .command(.fileOpen, isDefault: true),
            .command(.fileShowPackageContents),
            .command(.toolsOpenUsingRosetta, when: .has(.universalAppOnAppleSilicon)),
            .command(.toolsAddToDock),
            .separator,
        ] + clip + [
            .separator,
            shareMenu, compressTo, .command(.editCopyAsPath),
            .separator,
            .command(.toolsCheckSecurity),
            .separator,
        ] + tags + [.separator] + extensions + [
            .separator, moreShort, .separator,
            .command(.toolsUninstallApp, when: .has(.inApplicationsFolder)),
            .command(.fileMoveToTrash, when: .lacks(.inApplicationsFolder)),
            .separator,
            .command(.fileProperties),
        ]
    }

    static var aliasMenu: [Element] {
        [
            .command(.fileOpen, isDefault: true),
            .command(.fileOpenFileLocation, title: .variant(.showOriginal)),
            .command(.fileFixAlias, when: .has(.brokenAlias)),
            .command(.fileQuickLook),
            .separator,
        ] + clip + [
            .separator,
            .dynamicSubmenu(.shareShareMenu, .shareServices, when: .has(.aliasTargetIsFile)),
            .command(.editCopyAsPath),
            .command(.filePinToQuickAccess, when: .has(.aliasTargetIsFolder)),
            .command(.fileAddToFavorites, when: .has(.aliasTargetIsFile)),
            .separator,
        ] + tags + [.separator] + extensions + [.separator, moreShort, .separator] + tail
    }

    static var imageMenu: [Element] {
        [
            .command(.fileOpen, isDefault: true), MenuLayout.openWithItem, .command(.fileEdit), .command(.fileQuickLook),
            .command(.filePreviewAnyway, when: .has(.previewBlocked)),
            .separator,
            .command(.imageRotateLeft), .command(.imageRotateRight), .command(.imageSetDesktopPicture),
            .separator,
        ] + clip + [.separator] + organizeFile + [
            .separator,
            imageIntelligence,
            .command(.imageConvert), .command(.imageCreatePDF),
            .separator,
        ] + tags + [.separator] + extensions + [.separator, moreFile, .separator] + tail
    }

    static var archiveMenu: [Element] {
        [
            .command(.fileOpen, isDefault: true), .command(.fileOpenInNewTab),
            .command(.archiveExtractAll),
            .command(.archiveExtractHere, when: .has(.extraExtractCommands)),
            .command(.archiveExtractToFolderNamed, when: .has(.extraExtractCommands)),
            .dynamicSubmenu(.archiveExtractToMenu, .extractDestinations),
            .separator,
            MenuLayout.openWithItem, .command(.fileQuickLook),
            .separator,
        ] + clip + [.separator] + organizeFile + [.separator] + tags + [.separator] + extensions + [.separator, moreFile, .separator] + tail
    }

    static var archiveEntryMenu: [Element] {
        [
            .command(.fileOpen, isDefault: true), .command(.fileQuickLook), .dynamicSubmenu(.archiveExtractToMenu, .extractDestinations),
            .separator,
            .command(.editCopy),
            .separator,
            .command(.archiveDeleteFromArchive),
            .separator,
            .command(.fileProperties),
        ]
    }

    static var diskImageMenu: [Element] {
        [
            .command(.driveMount, isDefault: true),
            MenuLayout.openWithItem,
            .command(.driveVerifyImage),
            .command(.driveBurnImage, when: .has(.burnerPresent)),
            .command(.fileQuickLook),
            .separator,
        ] + clip + [
            .separator,
            shareMenu, compressTo, .command(.editCopyAsPath),
            .separator,
        ] + tags + [.separator] + extensions + [.separator, moreFile, .separator] + tail
    }

    // MARK: §5.11–§5.14 volumes and network

    /// Format · Encrypt/Decrypt · Unlock · Change Password · Check for Errors (never on the boot volume).
    static var driveMaintenance: [Element] {
        [
            .command(.driveFormat, when: .lacks(.bootVolume)),
            .command(.driveEncrypt, when: .all([.lacks(.bootVolume), .has(.supportsEncryption), .lacks(.encrypted)])),
            .command(.driveDecrypt, when: .all([.lacks(.bootVolume), .has(.encrypted)])),
            .command(.driveUnlock, when: .has(.locked)),
            .command(.driveChangePassword, when: .all([.has(.encrypted), .lacks(.locked)])),
            .command(.driveFirstAid),
        ]
    }

    static var internalVolumeMenu: [Element] {
        openFolder + [
            .separator,
            .command(.filePinToQuickAccess),
            .command(.fileRename, title: .variant(.renameVolume), when: .has(.volumeRenamable)),
            .separator,
        ] + driveMaintenance + [
            .separator,
            .command(.toolsOpenInTerminal),
            .command(.toolsAnalyzeDiskSpace),
            .command(.editCopyAsPath), .command(.shareSendToDesktop, title: .variant(.createAliasOnDesktop)),
            .separator, moreVolume, .separator,
            .command(.fileProperties),
        ]
    }

    static var removableVolumeMenu: [Element] {
        openFolder + [
            .command(.driveEject),
            .separator,
            .command(.filePinToQuickAccess),
            .command(.fileRename, title: .variant(.renameVolume)),
            .separator,
            .command(.driveOpenAutoPlay),
            .command(.driveImportPictures, when: .has(.hasDCIM)),
            .command(.driveBurnToDisc, when: .has(.optical)),
            .command(.driveFinishBurning, when: .has(.optical)),
            .command(.driveEraseDisc, when: .has(.optical)),
            .command(.fileOpenFileLocation, title: .variant(.showDiskImage), when: .has(.mountedDiskImage)),
            .separator,
        ] + driveMaintenance + [
            .separator,
            .command(.toolsOpenInTerminal),
            .command(.toolsAnalyzeDiskSpace),
            .command(.editCopyAsPath), .command(.shareSendToDesktop, title: .variant(.createAliasOnDesktop)),
            .separator, moreVolume, .separator,
            .command(.fileProperties),
        ]
    }

    /// A camera, iPhone or iPad (DEV-028, DEV-029): Open, Import Pictures and Videos…, Show in
    /// Finder for the app documents of an iPhone or iPad (DEV-203), Properties.
    static var deviceMenu: [Element] {
        [
            .command(.fileOpen, isDefault: true),
            .separator,
            .command(.driveImportPictures),
            .command(.fileShowInFinder, when: .has(.mobileDevice)),
            .separator,
            .command(.fileProperties),
        ]
    }

    static var networkVolumeMenu: [Element] {
        openFolder + [
            .separator,
            .command(.filePinToQuickAccess),
            .command(.serverAdd),
            .command(.networkReconnectAtLogin),
            .command(.networkForgetPassword, when: .has(.passwordSaved)),
            .separator,
            .command(.networkCopyServerAddress), .command(.editCopyAsUNCPath, when: .has(.smb)), .command(.editCopyAsPath),
            .separator,
            .command(.toolsOpenInTerminal),
            .command(.toolsAnalyzeDiskSpace),
            .separator,
            .command(.networkDisconnect),
            .separator,
            .command(.fileProperties),
        ]
    }

    static var networkHostMenu: [Element] {
        openFolder + [
            .separator,
            .command(.networkConnectAs), .command(.networkMapNetworkDrive),
            .command(.networkShareScreen, when: .has(.offersScreenSharing)),
            .command(.networkRemoteDesktop, when: .has(.offersRemoteDesktop)),
            .command(.networkConnectSSH, when: .has(.offersSSH)),
            .command(.networkOpenDeviceWebpage, when: .has(.offersWebpage)),
            .separator,
            .command(.serverAdd),
            .command(.filePinToQuickAccess),
            .command(.networkCopyServerAddress),
            .separator,
            .command(.networkDisconnect, when: .has(.connected)),
            .separator,
            .command(.fileProperties),
        ]
    }

    static var savedNetworkLocationMenu: [Element] {
        openFolder + [
            .separator,
            .command(.fileRename), .command(.networkRemoveNetworkLocation),
            .separator,
            .command(.networkCopyServerAddress),
            .separator,
            .command(.fileProperties),
        ]
    }

    static var networkBackgroundMenu: [Element] {
        viewGroup(withGroupBy: false) + [
            .separator,
            .command(.networkConnectToServer), .command(.networkMapNetworkDrive), .command(.networkDisconnectNetworkDrive),
            .separator,
            .command(.networkSettings),
        ]
    }

    // MARK: §5.15–§5.16 Trash

    static var trashBackgroundMenu: [Element] {
        viewGroup(withGroupBy: true) + [
            .separator,
            .command(.editUndo), .command(.editRedo),
            .separator,
            .command(.trashRestoreAll),
            .command(.trashEmpty),
            .separator,
            .command(.trashSettings),
        ]
    }

    static var trashItemMenu: [Element] {
        [
            .command(.trashRestore, isDefault: true),
            .command(.trashRestoreTo),
            .separator,
            .command(.fileQuickLook),
            .command(.editCut),
            .separator,
            .command(.fileDeletePermanently),
            .separator,
            .command(.fileProperties),
        ]
    }

    // MARK: §5.17 Home

    static var homePinnedFolderMenu: [Element] {
        openFolder + [
            .separator,
            .command(.filePinToQuickAccess, title: .variant(.alternate)), .command(.navMovePinUp), .command(.navMovePinDown),
            .separator,
            .command(.editCopy), .command(.editPaste, title: .variant(.pasteIntoFolder)),
            .separator,
            .command(.editCopyAsPath), shareMenu, .command(.toolsOpenInTerminal),
            .separator,
        ] + tags + [.separator, .command(.fileProperties)]
    }

    static var homeFrequentFolderMenu: [Element] {
        openFolder + [
            .separator,
            .command(.filePinToQuickAccess), .command(.fileRemoveFromQuickAccess),
            .separator,
            .command(.editCopyAsPath), .command(.toolsOpenInTerminal),
            .separator,
            .command(.fileProperties),
        ]
    }

    static var homeFavoriteMenu: [Element] {
        [
            .command(.fileOpen, isDefault: true), MenuLayout.openWithItem, .command(.fileOpenFileLocation), .command(.fileQuickLook),
            .separator,
            .command(.fileAddToFavorites, title: .variant(.alternate)),
            .separator,
            shareMenu, .command(.editCopyAsPath),
            .separator,
        ] + tags + [.separator, .command(.fileProperties)]
    }

    static var homeRecentItemMenu: [Element] {
        [
            .command(.fileOpen, isDefault: true), MenuLayout.openWithItem, .command(.fileOpenFileLocation), .command(.fileQuickLook),
            .separator,
            .command(.fileRemoveFromRecent), .command(.fileAddToFavorites),
            .separator,
            shareMenu, .command(.editCopyAsPath),
            .separator,
        ] + tags + [.separator, .command(.fileProperties)]
    }

    // MARK: §5.18 This Mac

    static var thisMacStandardFolderMenu: [Element] {
        openFolder + [
            .separator,
            .command(.editCopy), .command(.editPaste, title: .variant(.pasteIntoFolder)),
            .separator,
            .command(.filePinToQuickAccess), shareMenu, compressTo, .command(.editCopyAsPath),
            .separator,
            .command(.toolsOpenInTerminal),
            .command(.toolsAnalyzeDiskSpace),
            .separator,
            .submenu(.fileMoreOptionsMenu, [sendTo, .command(.fileCreateAlias), includeInLibrary, .command(.fileShowInFinder)]),
            .separator,
            .command(.fileProperties),
        ]
    }

    /// Connect to Server… · Map Network Drive… · Disconnect Network Drive… (· Add a Network Location…).
    static func networkConnectionGroup(withAddLocation: Bool) -> [Element] {
        var list: [Element] = [.command(.networkConnectToServer), .command(.networkMapNetworkDrive), .command(.networkDisconnectNetworkDrive)]
        if withAddLocation { list.append(.command(.networkAddNetworkLocation)) }
        return list
    }

    static var thisMacBackgroundMenu: [Element] {
        viewGroup(withGroupBy: true) + [.separator] + networkConnectionGroup(withAddLocation: true) + [
            .separator,
            .command(.driveEjectAll),
            .separator,
            .command(.toolsDiskUtility), .command(.toolsAboutThisMac),
        ]
    }

    // MARK: §5.19 navigation pane

    static var navigationCloudRootMenu: [Element] {
        openFolder + [
            .separator,
            .command(.filePinToQuickAccess),
            .separator,
            .command(.cloudDownloadNow), .command(.cloudKeepOnDevice), .command(.cloudFreeUpSpaceInCloud),
            .separator,
            .command(.cloudOpenProviderApp), .command(.cloudICloudSettings, when: .has(.iCloud)),
            .separator,
            .command(.editCopyAsPath), .command(.toolsOpenInTerminal),
            .separator,
            .command(.fileProperties),
        ]
    }

    static var navigationPinMenu: [Element] {
        openFolder + [
            .separator,
            .command(.filePinToQuickAccess, title: .variant(.alternate)), .command(.navMovePinUp), .command(.navMovePinDown),
            .separator,
            .command(.editCopy), .command(.editPaste, title: .variant(.pasteIntoFolder)), .command(.fileRename),
            .separator,
            shareMenu, compressTo, .command(.editCopyAsPath), .command(.toolsOpenInTerminal), .command(.toolsAnalyzeDiskSpace),
            .separator,
        ] + tags + [.separator, moreFolder, .separator, .command(.fileMoveToTrash), .separator, .command(.fileProperties)]
    }

    static var navigationFolderMenu: [Element] {
        expandCollapse + [.separator] + openFolder + [
            .separator,
            .command(.editCut), .command(.editCopy), .command(.editPaste, title: .variant(.pasteIntoFolder)), .command(.fileRename),
            .separator,
            .command(.filePinToQuickAccess), shareMenu, compressTo, .command(.editCopyAsPath),
            .separator,
            .command(.toolsOpenInTerminal),
            .command(.toolsAnalyzeDiskSpace),
            .separator,
            .command(.fileNewFolder),
            .separator,
        ] + tags + [.separator, moreFolder, .separator, .command(.fileMoveToTrash), .separator, .command(.fileProperties)]
    }

    static var navigationThisMacMenu: [Element] {
        expandCollapse + [
            .separator,
            .command(.fileOpenInNewTab), .command(.fileOpenInNewWindow),
            .separator,
            .command(.filePinToQuickAccess),
            .separator,
        ] + networkConnectionGroup(withAddLocation: true) + [
            .separator,
            .command(.driveEjectAll),
            .separator,
            .command(.toolsDiskUtility), .command(.toolsAboutThisMac),
            .separator,
            .command(.navShowThisMac),
        ]
    }

    static var navigationNetworkMenu: [Element] {
        expandCollapse + [
            .separator,
            .command(.fileOpenInNewTab), .command(.fileOpenInNewWindow),
            .separator,
            .command(.filePinToQuickAccess),
            .separator,
        ] + networkConnectionGroup(withAddLocation: false) + [
            .separator,
            .command(.networkSettings),
            .separator,
            .command(.navShowNetwork),
        ]
    }

    static var libraryMenu: [Element] {
        openFolder + [
            .separator,
            .command(.toolsManageLibrary),
            .dynamicSubmenu(.toolsSetSaveLocation, .libraryMembers),
            .dynamicSubmenu(.toolsOptimizeLibraryFor, .libraryTypes),
            .separator,
            .command(.editPaste),
            .separator,
            .command(.toolsLibraryShowInNavigationPane), .command(.toolsChangeLibraryIcon), .command(.toolsRestoreLibrarySettings),
            .separator,
            .command(.fileRename), .command(.toolsDeleteLibrary),
            .separator,
            .command(.fileProperties),
        ]
    }

    /// Add to / Remove from Favorite Tags (D-56): the one that applies to the tag.
    static var favoriteTagToggle: [Element] {
        [.command(.tagAddToFavorites, when: .lacks(.favoriteTag)), .command(.tagRemoveFromFavorites, when: .has(.favoriteTag))]
    }

    static var navigationTagMenu: [Element] {
        openFolder + [
            .separator,
            .command(.navRenameTag), .dynamicSubmenu(.navTagColor, .tagColors), .command(.navDeleteTag),
            .separator,
        ] + favoriteTagToggle + [
            .command(.navRemoveFromNavigationPane),
            .separator,
            .command(.searchSave), .command(.searchShowAllWithColor),
        ]
    }

    static var navigationWorkspaceMenu: [Element] {
        [
            .command(.workspaceOpen, isDefault: true), .command(.workspaceOpenInNewWindow),
            .separator,
            .command(.workspaceUpdate),
            .separator,
            .command(.workspaceRename), .dynamicSubmenu(.workspaceSymbol, .workspaceSymbols),
            .separator,
            .command(.workspaceMoveUp), .command(.workspaceMoveDown),
            .separator,
            .command(.workspaceDelete),
        ]
    }

    // MARK: §5.30 Servers

    static var serverMenu: [Element] {
        [
            .command(.serverOpen, isDefault: true), .dynamicSubmenu(.serverConnect, .serverWays), .command(.serverOpenInNewTab),
            .separator,
            .command(.serverCheckAgain), .command(.serverDisconnect),
            .separator,
            .command(.serverEdit), .command(.serverRename), .command(.serverDuplicate), .command(.serverCopyAddress),
            .separator,
            .command(.serverMoveUp), .command(.serverMoveDown),
            .separator,
            .command(.serverRemove),
        ]
    }

    static var serverGroupMenu: [Element] {
        [
            .command(.serverOpen, title: .variant(.alternate), isDefault: true), .command(.serverOpenInNewTab, title: .variant(.alternate)),
            .separator,
            .command(.serverNew), .command(.serverCheckAgain),
            .separator,
            .command(.serverRename), .command(.serverMoveUp), .command(.serverMoveDown),
            .separator,
            .command(.serverRemove),
        ]
    }

    static var serverWayMenu: [Element] {
        [
            .command(.serverOpen, isDefault: true), .command(.serverOpenInNewTab),
            .separator,
            .command(.serverMakeDefault), .command(.serverCheckAgain), .command(.serverDisconnect),
            .separator,
            .command(.serverEdit), .command(.serverCopyAddress),
        ]
    }

    static var serversHeaderMenu: [Element] {
        [
            .command(.serverShowAll), .command(.serverCheckAgain),
            .separator,
            .command(.serverNew), .command(.serverNewGroup), .command(.serverImportSSH),
            .separator,
            .command(.navShowServers),
            .separator,
        ] + sectionOrder + [
            .separator,
            .command(.navSettings),
        ]
    }

    /// The order commands in the menu of a section's heading (PANE-169). Other rows and pages that
    /// share the menu don't have them.
    static var sectionOrder: [Element] {
        [
            .command(.navMoveSectionUp, when: .has(.sectionHeading)), .command(.navMoveSectionDown, when: .has(.sectionHeading)),
            .command(.navResetSectionOrder, when: .has(.sectionHeading)),
        ]
    }

    static var navigationBackgroundMenu: [Element] {
        [
            .command(.navShowLibraries), .command(.navShowAllFolders), .command(.navExpandToOpenFolder),
            .separator,
            .command(.navShowHome), .command(.navShowGallery), .command(.navShowThisMac), .command(.navShowNetwork),
            .command(.navShowServers), .command(.navShowWorkspaces), .command(.navShowTags), .command(.navShowTrash),
            .separator,
            .command(.navMoveSectionUp, when: .has(.sectionHeading)), .command(.navMoveSectionDown, when: .has(.sectionHeading)),
            .command(.navResetSectionOrder),
            .separator,
            .command(.navResetDefaultPins), .command(.navImportFinderFavorites),
            .separator,
            .command(.navSettings),
        ]
    }

    // MARK: §5.20–§5.23 chrome

    static var breadcrumbSegmentMenu: [Element] {
        [
            .command(.fileOpenInNewTab), .command(.fileOpenInNewWindow),
            .separator,
            .command(.addressCopyAddress), .command(.addressCopyAddressAsText), .command(.addressEdit),
            .separator,
            .command(.fileOpenFileLocation, title: .variant(.folderLocation), when: .lacks(.currentSegment)),
            .command(.toolsOpenInTerminal), .command(.fileShowInFinder), .command(.filePinToQuickAccess),
            .separator,
            .command(.fileProperties),
            .separator,
            .command(.addressClearHistory),
        ]
    }

    static var tabMenu: [Element] {
        [
            .command(.tabDuplicate),
            .separator,
            .command(.tabClose), .command(.tabCloseOthers), .command(.tabCloseToRight),
            .separator,
            .command(.tabMoveToNewWindow), .command(.tabMoveLeft), .command(.tabMoveRight),
            .separator,
            .command(.addressCopyAddress), .command(.filePinToQuickAccess), .dynamicSubmenu(.compareWithTab, .comparisonTabs),
            .separator,
            .command(.tabNew), .command(.tabReopenClosed),
        ]
    }

    static var columnHeaderMenu: [Element] {
        [
            .command(.columnSizeToFit), .command(.columnSizeAllToFit),
            .separator,
            .inline(.columnToggle, .columns),
            .separator,
            .command(.columnChooseDetails, title: .variant(.headerMenu)), .command(.columnResetToDefault),
            .separator,
            .command(.columnMoveLeft), .command(.columnMoveRight),
            .dynamicSubmenu(.columnFilter, .columnFilterBuckets),
        ]
    }

    static var groupHeaderMenu: [Element] {
        [
            .command(.groupCollapse), .command(.groupCollapseAll), .command(.groupExpandAll),
            .separator,
            .command(.groupSelectAll),
            .separator,
            .command(.trashEmptyVolume, when: .has(.trashGroupedByVolume)),
            .separator,
            groupSubmenu,
        ]
    }

    // MARK: §5.26–§5.29

    static var tagViewBackgroundMenu: [Element] {
        viewGroup(withGroupBy: true) + [
            .separator,
            .command(.navRenameTag), .dynamicSubmenu(.navTagColor, .tagColors),
            .separator,
            .command(.searchSave), .command(.searchCopyLink), .command(.searchShowAllWithColor),
        ]
    }

    static var tagTokenMenu: [Element] {
        [.command(.navRenameTag), .dynamicSubmenu(.navTagColor, .tagColors), .separator] + favoriteTagToggle + [
            .separator,
            .dynamicSubmenu(.goTags, .tags), .command(.searchShowAllWithColor),
            .separator,
            .command(.navDeleteTag),
        ]
    }

    static var galleryItemMenu: [Element] {
        openFile + [
            .separator,
            .command(.imageRotateLeft), .command(.imageRotateRight), .command(.imageSetDesktopPicture),
            .separator,
        ] + clip + [
            .separator,
            shareMenu, .command(.editCopyAsPath), .command(.fileAddToFavorites),
            .separator,
            .command(.fileOpenFileLocation),
            .separator,
            imageIntelligence,
            .separator,
        ] + tags + [.separator] + extensions + [.separator, moreFile, .separator] + tail
    }

    static var statusBarMenu: [Element] {
        [
            .command(.viewLayoutDetails), .command(.viewLayoutLargeIcons),
            .separator,
            .command(.viewStatusBarFreeSpace), .command(.viewStatusBarZoomSlider),
            .separator,
            .command(.windowFileOperations),
            .separator,
            .command(.viewStatusBar, title: .variant(.alternate)),
        ]
    }
}
