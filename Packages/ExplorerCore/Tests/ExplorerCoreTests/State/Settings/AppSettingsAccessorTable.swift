// Generated with the settings catalog: every typed accessor and the key it must read.
@testable import ExplorerCore

extension AppSettingsAccessorTests {
    /// (key, read accessor, write a non-default JSON value through the accessor)
    static let accessorKeys: [String] = [
        "general.startLocation",
        "general.startLocationFolder",
        "general.newWindowOpens",
        "general.newTabOpens",
        "general.browseFolders",
        "general.openExternalFoldersInNewTab",
        "general.reuseTabShowingFolder",
        "general.clickItems",
        "general.singleClickUnderline",
        "general.tabs.alwaysShowTabBar",
        "general.tabs.newTabPosition",
        "general.tabs.openInBackground",
        "general.tabs.showParentFolderForSameNames",
        "general.tabs.confirmClosingMultipleTabs",
        "general.keepRunningWithoutWindows",
        "general.reopenWindows",
        "general.restoreTabHistory",
        "general.offerReopenAfterCrash",
        "general.globalShortcut.openWindow",
        "general.globalShortcut.opens",
        "general.globalShortcut.search",
        "general.windows.rememberPositionsPerDisplayArrangement",
        "general.windows.moveBackOnReconnect",
        "general.windows.minimizeOnDisconnect",
        "general.windows.alwaysShowToolbarInFullScreen",
        "general.notifications.operationsFinished",
        "general.notifications.driveCanBeRemoved",
        "general.notifications.networkDrivesNotReconnected",
        "general.sounds.trash",
        "general.sounds.navigationClick",
        "general.sounds.navigationClickSound",
        "view.rememberFolderViews",
        "view.autoDetectFolderType",
        "view.alwaysShowIcons",
        "view.compactView",
        "view.fileIconOnThumbnails",
        "view.folderTipSize",
        "view.fullPathInTitle",
        "view.windowPreloading",
        "view.showHiddenItems",
        "view.hideEmptyDrives",
        "view.showFileNameExtensions",
        "view.hideFolderMergeConflicts",
        "view.hideProtectedSystemFiles",
        "view.showDeviceIdentifiers",
        "view.colorCompressedEncrypted",
        "view.showInfoTips",
        "view.showRichPreviews",
        "view.showStatusBar",
        "view.itemCheckBoxes",
        "view.typingInList",
        "view.keepFoldersOnTop",
        "view.naturalSort",
        "view.sizeUnits",
        "view.sizeColumnFormat",
        "view.dateFormat",
        "view.calculateFolderSizes",
        "view.truncateInMiddle",
        "view.highlightOnHover",
        "view.details.disclosureTriangles",
        "view.details.rememberExpandedFolders",
        "view.details.alternatingRows",
        "view.details.fitColumnsToWindow",
        "view.details.fillEmptySpace",
        "view.details.fillWeights",
        "view.icons.folderContentPreviews",
        "view.icons.tagDots",
        "view.icons.quarantineBadge",
        "view.icons.brokenAliasBadge",
        "view.icons.videoDurationBadge",
        "view.statusBar.freeSpace",
        "view.statusBar.iconSizeSlider",
        "view.statusBar.backgroundActivity",
        "view.preview.blockDownloadedWebFiles",
        "view.preview.multipleSelection",
        "view.preview.folderContents",
        "view.preview.showWithDetailsPane",
        "view.quickLook.scope",
        "view.quickLook.downloadCloudFiles",
        "view.network.thumbnails",
        "view.network.folderPreviews",
        "view.network.customIcons",
        "view.network.countFolderItems",
        "view.network.readContentsForColumns",
        "view.network.previewAutoLoadLimitMB",
        "view.textSizePerLayout",
        "search.bypassIndex",
        "search.includeSystemFiles",
        "search.includeCompressedFiles",
        "search.alwaysSearchContents",
        "search.thisMacIncludesNonIndexedDrives",
        "search.contentFileSizeLimitMB",
        "search.defaultScope",
        "search.thisMacPersonalFoldersOnly",
        "search.tagViewsIncludeServers",
        "search.webSearchURL",
        "search.resultsWhileTyping",
        "search.fileSuggestions",
        "search.colorFilters",
        "search.highlightMatches",
        "search.liveResults",
        "search.nameMatching",
        "search.fuzzyNames",
        "search.distinguishDiacritics",
        "search.verifyExactPhrases",
        "search.contentTypes",
        "search.textInImages",
        "search.naturalLanguage",
        "search.nonIndexedNotice",
        "search.nameIndex.enabled",
        "search.nameIndex.locations",
        "search.nameIndex.addFrequentLocations",
        "privacy.showRecentFiles",
        "privacy.showFrequentFolders",
        "privacy.includeOtherAppsRecents",
        "privacy.includeICloudFiles",
        "privacy.showRecommended",
        "privacy.saveSearchHistory",
        "privacy.saveAddressHistory",
        "navigation.pane.alwaysShowAvailabilityStatus",
        "navigation.pane.expandToOpenFolder",
        "navigation.pane.showAllFolders",
        "navigation.pane.showLibraries",
        "navigation.pane.showNetwork",
        "navigation.pane.showThisMac",
        "navigation.pane.showHome",
        "navigation.pane.showGallery",
        "navigation.pane.showCloudProviders",
        "navigation.pane.showQuickAccess",
        "navigation.pane.removableDrivesAtTopLevel",
        "navigation.pane.showServers",
        "navigation.pane.showWorkspaces",
        "navigation.pane.showTags",
        "navigation.pane.showRecentTags",
        "navigation.pane.showTrash",
        "navigation.pane.showDevices",
        "navigation.pane.showSystemRoot",
        "navigation.pane.layout",
        "navigation.pane.sectionStyle",
        "navigation.pane.sectionOrder",
        "navigation.pane.iconStyle",
        "navigation.pane.disclosureTriangles",
        "navigation.pane.archivesAsFolders",
        "navigation.pane.thisMacLabel",
        "navigation.thisMac.showFolders",
        "navigation.thisMac.showAllVolumes",
        "navigation.network.showHiddenShares",
        "navigation.addressBar.style",
        "navigation.addressBar.suggestions",
        "navigation.addressBar.inlineCompletion",
        "navigation.addressBar.tabCompletion",
        "navigation.addressBar.networkPathStyle",
        "navigation.addressBar.serversUnderNetwork",
        "navigation.abbreviateHome",
        "navigation.home.frequentFolderLimit",
        "navigation.home.recentFileLimit",
        "navigation.home.sections",
        "navigation.home.tagFavoriteFiles",
        "navigation.gallery.collection",
        "navigation.gallery.includePhotosLibrary",
        "navigation.gallery.playVideosOnHover",
        "files.parallelJobsPerVolume",
        "files.copiesGetNewCreationDate",
        "files.avoidAppleDoubleFiles",
        "files.windowsInvalidCharacters",
        "files.confirmOpeningMoreThan",
        "files.warnBeforeDropBox",
        "files.confirmTrash",
        "files.trash.removeImmediately",
        "files.trash.removableDrives",
        "files.trash.ejectWithItems",
        "files.trash.showDisconnectedDriveNote",
        "files.trash.showOtherComputersItems",
        "files.trash.maxSizeGB",
        "files.trash.doubleClick",
        "files.iCloud.warnBeforeRemoving",
        "files.cloud.freeAfterUpload",
        "files.ejectRemovesMacHelperFiles",
        "files.copyNaming",
        "files.aliasKind",
        "files.warnOnExtensionChange",
        "files.avoidDoubleExtension",
        "files.windowsNameRulesEverywhere",
        "files.internetShortcutFormat",
        "files.copyAsPath.format",
        "files.copyAsPath.abbreviateHome",
        "files.archives.open",
        "files.archives.extraExtractCommands",
        "files.archives.hideMacMetadata",
        "files.archives.includeMacMetadata",
        "files.archives.storeSymlinks",
        "files.diskImages.open",
        "files.diskImages.verify",
        "files.drag.showDropDescription",
        "files.drag.springLoadedFolders",
        "files.drag.dropTray",
        "files.undoLevels",
        "files.contextMenu.style",
        "files.contextMenu.groupManageFile",
        "files.contextMenu.clipboardCommands",
        "files.contextMenu.propertiesAtBottom",
        "files.contextMenu.quickActions",
        "files.contextMenu.macAdditions",
        "files.contextMenu.hiddenCommands",
        "keyboard.preset",
        "keyboard.returnKeyRenames",
        "keyboard.deleteKeyAction",
        "keyboard.commandYAction",
        "keyboard.optionDoubleClick",
        "keyboard.commandNineSelectsLastTab",
        "keyboard.avoidVoiceOverKeys",
        "keyboard.alwaysAskOnDrop",
        "keyboard.bindingOverrides",
        "accessibility.textSize",
        "accessibility.increaseTextContrast",
        "accessibility.itemDescriptions",
        "accessibility.speakExtensions",
        "accessibility.announceOperations",
        "accessibility.announceProgress",
        "accessibility.announceFolderChanges",
        "accessibility.announceSearchResults",
        "accessibility.announceSelection",
        "accessibility.announceForOtherScreenReaders",
        "accessibility.infoTipsForKeyboardFocus",
        "accessibility.typeAheadDelay",
        "accessibility.renameByClickingName",
        "accessibility.springLoading",
        "accessibility.dragLabelSize",
        "accessibility.reduceMotion",
        "integrations.terminalApp",
        "integrations.editors",
        "integrations.diffTool",
        "integrations.securityScannerApp",
        "integrations.screenSharingApp",
        "integrations.git.detectRepositories",
        "integrations.git.repositories",
        "integrations.git.showStatus",
        "integrations.ai.enabled",
        "integrations.ai.disabledActions",
        "integrations.autoPlay.enabled",
        "integrations.autoPlay.removableDrive",
        "integrations.autoPlay.memoryCard",
        "integrations.finder.useFinderVisibilitySettings",
        "integrations.finder.addPinsToFinderSidebar",
        "advanced.viewSettingsLimit",
        "advanced.interpretDriveLetters",
        "advanced.driveLetters",
        "advanced.checkForUpdates",
        "ui.updates.asked",
        "ui.updates.lastCheck",
        "ui.updates.remindAfter",
        "ui.updates.skippedVersion",
        "ui.navigationPane.visible",
        "ui.navigationPane.width",
        "ui.navigationPane.expandedSections",
        "ui.rightPane",
        "ui.detailsPane.width",
        "ui.previewPane.width",
        "ui.commandBar.visible",
        "ui.commandBar.items",
        "ui.searchField.width",
        "ui.search.previousScope",
        "ui.home.expandedSections",
        "ui.gallery.thumbnailSize",
        "ui.gallery.sort",
        "ui.viewOptionsPanel.open",
        "ui.fileOperations.showMoreDetails",
        "ui.settingsWindow.selectedTab",
        "ui.createArchive.lastOptions",
        "ui.extractArchive.showWhenComplete",
        "ui.batchRename.lastRules",
        "ui.onboarding.completedSteps",
        "ui.dismissedTips",
        "ui.comparison.ignoresWhitespace",
        "ui.comparison.ignoresCase",
        "ui.comparison.ignoresLineEndings",
        "ui.comparison.includesHiddenItems",
    ]

    /// Reads each accessor and returns its value in JSON form, keyed by setting key.
    static func accessorValues(_ settings: AppSettings) -> [String: SettingValue] {
        var result: [String: SettingValue] = [:]
        result["general.startLocation"] = settings.general.startLocation.settingValue
        result["general.startLocationFolder"] = settings.general.startLocationFolder.settingValue
        result["general.newWindowOpens"] = settings.general.newWindowOpens.settingValue
        result["general.newTabOpens"] = settings.general.newTabOpens.settingValue
        result["general.browseFolders"] = settings.general.browseFolders.settingValue
        result["general.openExternalFoldersInNewTab"] = settings.general.openExternalFoldersInNewTab.settingValue
        result["general.reuseTabShowingFolder"] = settings.general.reuseTabShowingFolder.settingValue
        result["general.clickItems"] = settings.general.clickItems.settingValue
        result["general.singleClickUnderline"] = settings.general.singleClickUnderline.settingValue
        result["general.tabs.alwaysShowTabBar"] = settings.general.tabsAlwaysShowTabBar.settingValue
        result["general.tabs.newTabPosition"] = settings.general.tabsNewTabPosition.settingValue
        result["general.tabs.openInBackground"] = settings.general.tabsOpenInBackground.settingValue
        result["general.tabs.showParentFolderForSameNames"] = settings.general.tabsShowParentFolderForSameNames.settingValue
        result["general.tabs.confirmClosingMultipleTabs"] = settings.general.tabsConfirmClosingMultipleTabs.settingValue
        result["general.keepRunningWithoutWindows"] = settings.general.keepRunningWithoutWindows.settingValue
        result["general.reopenWindows"] = settings.general.reopenWindows.settingValue
        result["general.restoreTabHistory"] = settings.general.restoreTabHistory.settingValue
        result["general.offerReopenAfterCrash"] = settings.general.offerReopenAfterCrash.settingValue
        result["general.globalShortcut.openWindow"] = settings.general.globalShortcutOpenWindow.settingValue
        result["general.globalShortcut.opens"] = settings.general.globalShortcutOpens.settingValue
        result["general.globalShortcut.search"] = settings.general.globalShortcutSearch.settingValue
        result["general.windows.rememberPositionsPerDisplayArrangement"] = settings.general.windowsRememberPositionsPerDisplayArrangement.settingValue
        result["general.windows.moveBackOnReconnect"] = settings.general.windowsMoveBackOnReconnect.settingValue
        result["general.windows.minimizeOnDisconnect"] = settings.general.windowsMinimizeOnDisconnect.settingValue
        result["general.windows.alwaysShowToolbarInFullScreen"] = settings.general.windowsAlwaysShowToolbarInFullScreen.settingValue
        result["general.notifications.operationsFinished"] = settings.general.notificationsOperationsFinished.settingValue
        result["general.notifications.driveCanBeRemoved"] = settings.general.notificationsDriveCanBeRemoved.settingValue
        result["general.notifications.networkDrivesNotReconnected"] = settings.general.notificationsNetworkDrivesNotReconnected.settingValue
        result["general.sounds.trash"] = settings.general.soundsTrash.settingValue
        result["general.sounds.navigationClick"] = settings.general.soundsNavigationClick.settingValue
        result["general.sounds.navigationClickSound"] = settings.general.soundsNavigationClickSound.settingValue
        result["view.rememberFolderViews"] = settings.view.rememberFolderViews.settingValue
        result["view.autoDetectFolderType"] = settings.view.autoDetectFolderType.settingValue
        result["view.alwaysShowIcons"] = settings.view.alwaysShowIcons.settingValue
        result["view.compactView"] = settings.view.compactView.settingValue
        result["view.fileIconOnThumbnails"] = settings.view.fileIconOnThumbnails.settingValue
        result["view.folderTipSize"] = settings.view.folderTipSize.settingValue
        result["view.fullPathInTitle"] = settings.view.fullPathInTitle.settingValue
        result["view.windowPreloading"] = settings.view.windowPreloading.settingValue
        result["view.showHiddenItems"] = settings.view.showHiddenItems.settingValue
        result["view.hideEmptyDrives"] = settings.view.hideEmptyDrives.settingValue
        result["view.showFileNameExtensions"] = settings.view.showFileNameExtensions.settingValue
        result["view.hideFolderMergeConflicts"] = settings.view.hideFolderMergeConflicts.settingValue
        result["view.hideProtectedSystemFiles"] = settings.view.hideProtectedSystemFiles.settingValue
        result["view.showDeviceIdentifiers"] = settings.view.showDeviceIdentifiers.settingValue
        result["view.colorCompressedEncrypted"] = settings.view.colorCompressedEncrypted.settingValue
        result["view.showInfoTips"] = settings.view.showInfoTips.settingValue
        result["view.showRichPreviews"] = settings.view.showRichPreviews.settingValue
        result["view.showStatusBar"] = settings.view.showStatusBar.settingValue
        result["view.itemCheckBoxes"] = settings.view.itemCheckBoxes.settingValue
        result["view.typingInList"] = settings.view.typingInList.settingValue
        result["view.keepFoldersOnTop"] = settings.view.keepFoldersOnTop.settingValue
        result["view.naturalSort"] = settings.view.naturalSort.settingValue
        result["view.sizeUnits"] = settings.view.sizeUnits.settingValue
        result["view.sizeColumnFormat"] = settings.view.sizeColumnFormat.settingValue
        result["view.dateFormat"] = settings.view.dateFormat.settingValue
        result["view.calculateFolderSizes"] = settings.view.calculateFolderSizes.settingValue
        result["view.truncateInMiddle"] = settings.view.truncateInMiddle.settingValue
        result["view.highlightOnHover"] = settings.view.highlightOnHover.settingValue
        result["view.details.disclosureTriangles"] = settings.view.detailsDisclosureTriangles.settingValue
        result["view.details.rememberExpandedFolders"] = settings.view.detailsRememberExpandedFolders.settingValue
        result["view.details.alternatingRows"] = settings.view.detailsAlternatingRows.settingValue
        result["view.details.fitColumnsToWindow"] = settings.view.detailsFitColumnsToWindow.settingValue
        result["view.details.fillEmptySpace"] = settings.view.detailsFillEmptySpace.settingValue
        result["view.details.fillWeights"] = settings.view.detailsFillWeights.settingValue
        result["view.icons.folderContentPreviews"] = settings.view.iconsFolderContentPreviews.settingValue
        result["view.icons.tagDots"] = settings.view.iconsTagDots.settingValue
        result["view.icons.quarantineBadge"] = settings.view.iconsQuarantineBadge.settingValue
        result["view.icons.brokenAliasBadge"] = settings.view.iconsBrokenAliasBadge.settingValue
        result["view.icons.videoDurationBadge"] = settings.view.iconsVideoDurationBadge.settingValue
        result["view.statusBar.freeSpace"] = settings.view.statusBarFreeSpace.settingValue
        result["view.statusBar.iconSizeSlider"] = settings.view.statusBarIconSizeSlider.settingValue
        result["view.statusBar.backgroundActivity"] = settings.view.statusBarBackgroundActivity.settingValue
        result["view.preview.blockDownloadedWebFiles"] = settings.view.previewBlockDownloadedWebFiles.settingValue
        result["view.preview.multipleSelection"] = settings.view.previewMultipleSelection.settingValue
        result["view.preview.folderContents"] = settings.view.previewFolderContents.settingValue
        result["view.preview.showWithDetailsPane"] = settings.view.previewShowWithDetailsPane.settingValue
        result["view.quickLook.scope"] = settings.view.quickLookScope.settingValue
        result["view.quickLook.downloadCloudFiles"] = settings.view.quickLookDownloadCloudFiles.settingValue
        result["view.network.thumbnails"] = settings.view.networkThumbnails.settingValue
        result["view.network.folderPreviews"] = settings.view.networkFolderPreviews.settingValue
        result["view.network.customIcons"] = settings.view.networkCustomIcons.settingValue
        result["view.network.countFolderItems"] = settings.view.networkCountFolderItems.settingValue
        result["view.network.readContentsForColumns"] = settings.view.networkReadContentsForColumns.settingValue
        result["view.network.previewAutoLoadLimitMB"] = settings.view.networkPreviewAutoLoadLimitMB.settingValue
        result["view.textSizePerLayout"] = settings.view.textSizePerLayout.settingValue
        result["search.bypassIndex"] = settings.search.bypassIndex.settingValue
        result["search.includeSystemFiles"] = settings.search.includeSystemFiles.settingValue
        result["search.includeCompressedFiles"] = settings.search.includeCompressedFiles.settingValue
        result["search.alwaysSearchContents"] = settings.search.alwaysSearchContents.settingValue
        result["search.thisMacIncludesNonIndexedDrives"] = settings.search.thisMacIncludesNonIndexedDrives.settingValue
        result["search.contentFileSizeLimitMB"] = settings.search.contentFileSizeLimitMB.settingValue
        result["search.defaultScope"] = settings.search.defaultScope.settingValue
        result["search.thisMacPersonalFoldersOnly"] = settings.search.thisMacPersonalFoldersOnly.settingValue
        result["search.tagViewsIncludeServers"] = settings.search.tagViewsIncludeServers.settingValue
        result["search.webSearchURL"] = settings.search.webSearchURL.settingValue
        result["search.resultsWhileTyping"] = settings.search.resultsWhileTyping.settingValue
        result["search.fileSuggestions"] = settings.search.fileSuggestions.settingValue
        result["search.colorFilters"] = settings.search.colorFilters.settingValue
        result["search.highlightMatches"] = settings.search.highlightMatches.settingValue
        result["search.liveResults"] = settings.search.liveResults.settingValue
        result["search.nameMatching"] = settings.search.nameMatching.settingValue
        result["search.fuzzyNames"] = settings.search.fuzzyNames.settingValue
        result["search.distinguishDiacritics"] = settings.search.distinguishDiacritics.settingValue
        result["search.verifyExactPhrases"] = settings.search.verifyExactPhrases.settingValue
        result["search.contentTypes"] = settings.search.contentTypes.settingValue
        result["search.textInImages"] = settings.search.textInImages.settingValue
        result["search.naturalLanguage"] = settings.search.naturalLanguage.settingValue
        result["search.nonIndexedNotice"] = settings.search.nonIndexedNotice.settingValue
        result["search.nameIndex.enabled"] = settings.search.nameIndexEnabled.settingValue
        result["search.nameIndex.locations"] = settings.search.nameIndexLocations.settingValue
        result["search.nameIndex.addFrequentLocations"] = settings.search.nameIndexAddFrequentLocations.settingValue
        result["privacy.showRecentFiles"] = settings.privacy.showRecentFiles.settingValue
        result["privacy.showFrequentFolders"] = settings.privacy.showFrequentFolders.settingValue
        result["privacy.includeOtherAppsRecents"] = settings.privacy.includeOtherAppsRecents.settingValue
        result["privacy.includeICloudFiles"] = settings.privacy.includeICloudFiles.settingValue
        result["privacy.showRecommended"] = settings.privacy.showRecommended.settingValue
        result["privacy.saveSearchHistory"] = settings.privacy.saveSearchHistory.settingValue
        result["privacy.saveAddressHistory"] = settings.privacy.saveAddressHistory.settingValue
        result["navigation.pane.alwaysShowAvailabilityStatus"] = settings.navigation.paneAlwaysShowAvailabilityStatus.settingValue
        result["navigation.pane.expandToOpenFolder"] = settings.navigation.paneExpandToOpenFolder.settingValue
        result["navigation.pane.showAllFolders"] = settings.navigation.paneShowAllFolders.settingValue
        result["navigation.pane.showLibraries"] = settings.navigation.paneShowLibraries.settingValue
        result["navigation.pane.showNetwork"] = settings.navigation.paneShowNetwork.settingValue
        result["navigation.pane.showThisMac"] = settings.navigation.paneShowThisMac.settingValue
        result["navigation.pane.showHome"] = settings.navigation.paneShowHome.settingValue
        result["navigation.pane.showGallery"] = settings.navigation.paneShowGallery.settingValue
        result["navigation.pane.showCloudProviders"] = settings.navigation.paneShowCloudProviders.settingValue
        result["navigation.pane.showQuickAccess"] = settings.navigation.paneShowQuickAccess.settingValue
        result["navigation.pane.removableDrivesAtTopLevel"] = settings.navigation.paneRemovableDrivesAtTopLevel.settingValue
        result["navigation.pane.showWorkspaces"] = settings.navigation.paneShowWorkspaces.settingValue
        result["navigation.pane.showServers"] = settings.navigation.paneShowServers.settingValue
        result["navigation.pane.showTags"] = settings.navigation.paneShowTags.settingValue
        result["navigation.pane.showRecentTags"] = settings.navigation.paneShowRecentTags.settingValue
        result["navigation.pane.showTrash"] = settings.navigation.paneShowTrash.settingValue
        result["navigation.pane.showDevices"] = settings.navigation.paneShowDevices.settingValue
        result["navigation.pane.showSystemRoot"] = settings.navigation.paneShowSystemRoot.settingValue
        result["navigation.pane.layout"] = settings.navigation.paneLayout.settingValue
        result["navigation.pane.sectionStyle"] = settings.navigation.paneSectionStyle.settingValue
        result["navigation.pane.sectionOrder"] = settings.navigation.paneSectionOrder.settingValue
        result["navigation.pane.iconStyle"] = settings.navigation.paneIconStyle.settingValue
        result["navigation.pane.disclosureTriangles"] = settings.navigation.paneDisclosureTriangles.settingValue
        result["navigation.pane.archivesAsFolders"] = settings.navigation.paneArchivesAsFolders.settingValue
        result["navigation.pane.thisMacLabel"] = settings.navigation.paneThisMacLabel.settingValue
        result["navigation.thisMac.showFolders"] = settings.navigation.thisMacShowFolders.settingValue
        result["navigation.thisMac.showAllVolumes"] = settings.navigation.thisMacShowAllVolumes.settingValue
        result["navigation.network.showHiddenShares"] = settings.navigation.networkShowHiddenShares.settingValue
        result["navigation.addressBar.style"] = settings.navigation.addressBarStyle.settingValue
        result["navigation.addressBar.suggestions"] = settings.navigation.addressBarSuggestions.settingValue
        result["navigation.addressBar.inlineCompletion"] = settings.navigation.addressBarInlineCompletion.settingValue
        result["navigation.addressBar.tabCompletion"] = settings.navigation.addressBarTabCompletion.settingValue
        result["navigation.addressBar.networkPathStyle"] = settings.navigation.addressBarNetworkPathStyle.settingValue
        result["navigation.addressBar.serversUnderNetwork"] = settings.navigation.addressBarServersUnderNetwork.settingValue
        result["navigation.abbreviateHome"] = settings.navigation.abbreviateHome.settingValue
        result["navigation.home.frequentFolderLimit"] = settings.navigation.homeFrequentFolderLimit.settingValue
        result["navigation.home.recentFileLimit"] = settings.navigation.homeRecentFileLimit.settingValue
        result["navigation.home.sections"] = settings.navigation.homeSections.settingValue
        result["navigation.home.tagFavoriteFiles"] = settings.navigation.homeTagFavoriteFiles.settingValue
        result["navigation.gallery.collection"] = settings.navigation.galleryCollection.settingValue
        result["navigation.gallery.includePhotosLibrary"] = settings.navigation.galleryIncludePhotosLibrary.settingValue
        result["navigation.gallery.playVideosOnHover"] = settings.navigation.galleryPlayVideosOnHover.settingValue
        result["files.parallelJobsPerVolume"] = settings.files.parallelJobsPerVolume.settingValue
        result["files.copiesGetNewCreationDate"] = settings.files.copiesGetNewCreationDate.settingValue
        result["files.avoidAppleDoubleFiles"] = settings.files.avoidAppleDoubleFiles.settingValue
        result["files.windowsInvalidCharacters"] = settings.files.windowsInvalidCharacters.settingValue
        result["files.confirmOpeningMoreThan"] = settings.files.confirmOpeningMoreThan.settingValue
        result["files.warnBeforeDropBox"] = settings.files.warnBeforeDropBox.settingValue
        result["files.confirmTrash"] = settings.files.confirmTrash.settingValue
        result["files.trash.removeImmediately"] = settings.files.trashRemoveImmediately.settingValue
        result["files.trash.removableDrives"] = settings.files.trashRemovableDrives.settingValue
        result["files.trash.ejectWithItems"] = settings.files.trashEjectWithItems.settingValue
        result["files.trash.showDisconnectedDriveNote"] = settings.files.trashShowDisconnectedDriveNote.settingValue
        result["files.trash.showOtherComputersItems"] = settings.files.trashShowOtherComputersItems.settingValue
        result["files.trash.maxSizeGB"] = settings.files.trashMaxSizeGB.settingValue
        result["files.trash.doubleClick"] = settings.files.trashDoubleClick.settingValue
        result["files.iCloud.warnBeforeRemoving"] = settings.files.iCloudWarnBeforeRemoving.settingValue
        result["files.cloud.freeAfterUpload"] = settings.files.cloudFreeAfterUpload.settingValue
        result["files.ejectRemovesMacHelperFiles"] = settings.files.ejectRemovesMacHelperFiles.settingValue
        result["files.copyNaming"] = settings.files.copyNaming.settingValue
        result["files.aliasKind"] = settings.files.aliasKind.settingValue
        result["files.warnOnExtensionChange"] = settings.files.warnOnExtensionChange.settingValue
        result["files.avoidDoubleExtension"] = settings.files.avoidDoubleExtension.settingValue
        result["files.windowsNameRulesEverywhere"] = settings.files.windowsNameRulesEverywhere.settingValue
        result["files.internetShortcutFormat"] = settings.files.internetShortcutFormat.settingValue
        result["files.copyAsPath.format"] = settings.files.copyAsPathFormat.settingValue
        result["files.copyAsPath.abbreviateHome"] = settings.files.copyAsPathAbbreviateHome.settingValue
        result["files.archives.open"] = settings.files.archivesOpen.settingValue
        result["files.archives.extraExtractCommands"] = settings.files.archivesExtraExtractCommands.settingValue
        result["files.archives.hideMacMetadata"] = settings.files.archivesHideMacMetadata.settingValue
        result["files.archives.includeMacMetadata"] = settings.files.archivesIncludeMacMetadata.settingValue
        result["files.archives.storeSymlinks"] = settings.files.archivesStoreSymlinks.settingValue
        result["files.diskImages.open"] = settings.files.diskImagesOpen.settingValue
        result["files.diskImages.verify"] = settings.files.diskImagesVerify.settingValue
        result["files.drag.showDropDescription"] = settings.files.dragShowDropDescription.settingValue
        result["files.drag.springLoadedFolders"] = settings.files.dragSpringLoadedFolders.settingValue
        result["files.drag.dropTray"] = settings.files.dragDropTray.settingValue
        result["files.undoLevels"] = settings.files.undoLevels.settingValue
        result["files.contextMenu.style"] = settings.files.contextMenuStyle.settingValue
        result["files.contextMenu.groupManageFile"] = settings.files.contextMenuGroupManageFile.settingValue
        result["files.contextMenu.clipboardCommands"] = settings.files.contextMenuClipboardCommands.settingValue
        result["files.contextMenu.propertiesAtBottom"] = settings.files.contextMenuPropertiesAtBottom.settingValue
        result["files.contextMenu.quickActions"] = settings.files.contextMenuQuickActions.settingValue
        result["files.contextMenu.macAdditions"] = settings.files.contextMenuMacAdditions.settingValue
        result["files.contextMenu.hiddenCommands"] = settings.files.contextMenuHiddenCommands.settingValue
        result["keyboard.preset"] = settings.keyboard.preset.settingValue
        result["keyboard.returnKeyRenames"] = settings.keyboard.returnKeyRenames.settingValue
        result["keyboard.deleteKeyAction"] = settings.keyboard.deleteKeyAction.settingValue
        result["keyboard.commandYAction"] = settings.keyboard.commandYAction.settingValue
        result["keyboard.optionDoubleClick"] = settings.keyboard.optionDoubleClick.settingValue
        result["keyboard.commandNineSelectsLastTab"] = settings.keyboard.commandNineSelectsLastTab.settingValue
        result["keyboard.avoidVoiceOverKeys"] = settings.keyboard.avoidVoiceOverKeys.settingValue
        result["keyboard.alwaysAskOnDrop"] = settings.keyboard.alwaysAskOnDrop.settingValue
        result["keyboard.bindingOverrides"] = settings.keyboard.bindingOverrides.settingValue
        result["accessibility.textSize"] = settings.accessibility.textSize.settingValue
        result["accessibility.increaseTextContrast"] = settings.accessibility.increaseTextContrast.settingValue
        result["accessibility.itemDescriptions"] = settings.accessibility.itemDescriptions.settingValue
        result["accessibility.speakExtensions"] = settings.accessibility.speakExtensions.settingValue
        result["accessibility.announceOperations"] = settings.accessibility.announceOperations.settingValue
        result["accessibility.announceProgress"] = settings.accessibility.announceProgress.settingValue
        result["accessibility.announceFolderChanges"] = settings.accessibility.announceFolderChanges.settingValue
        result["accessibility.announceSearchResults"] = settings.accessibility.announceSearchResults.settingValue
        result["accessibility.announceSelection"] = settings.accessibility.announceSelection.settingValue
        result["accessibility.announceForOtherScreenReaders"] = settings.accessibility.announceForOtherScreenReaders.settingValue
        result["accessibility.infoTipsForKeyboardFocus"] = settings.accessibility.infoTipsForKeyboardFocus.settingValue
        result["accessibility.typeAheadDelay"] = settings.accessibility.typeAheadDelay.settingValue
        result["accessibility.renameByClickingName"] = settings.accessibility.renameByClickingName.settingValue
        result["accessibility.springLoading"] = settings.accessibility.springLoading.settingValue
        result["accessibility.dragLabelSize"] = settings.accessibility.dragLabelSize.settingValue
        result["accessibility.reduceMotion"] = settings.accessibility.reduceMotion.settingValue
        result["integrations.terminalApp"] = settings.integrations.terminalApp.settingValue
        result["integrations.editors"] = settings.integrations.editors.settingValue
        result["integrations.diffTool"] = settings.integrations.diffTool.settingValue
        result["integrations.securityScannerApp"] = settings.integrations.securityScannerApp.settingValue
        result["integrations.screenSharingApp"] = settings.integrations.screenSharingApp.settingValue
        result["integrations.git.detectRepositories"] = settings.integrations.gitDetectRepositories.settingValue
        result["integrations.git.repositories"] = settings.integrations.gitRepositories.settingValue
        result["integrations.git.showStatus"] = settings.integrations.gitShowStatus.settingValue
        result["integrations.ai.enabled"] = settings.integrations.aiEnabled.settingValue
        result["integrations.ai.disabledActions"] = settings.integrations.aiDisabledActions.settingValue
        result["integrations.autoPlay.enabled"] = settings.integrations.autoPlayEnabled.settingValue
        result["integrations.autoPlay.removableDrive"] = settings.integrations.autoPlayRemovableDrive.settingValue
        result["integrations.autoPlay.memoryCard"] = settings.integrations.autoPlayMemoryCard.settingValue
        result["integrations.finder.useFinderVisibilitySettings"] = settings.integrations.finderUseFinderVisibilitySettings.settingValue
        result["integrations.finder.addPinsToFinderSidebar"] = settings.integrations.finderAddPinsToFinderSidebar.settingValue
        result["advanced.viewSettingsLimit"] = settings.advanced.viewSettingsLimit.settingValue
        result["advanced.interpretDriveLetters"] = settings.advanced.interpretDriveLetters.settingValue
        result["advanced.driveLetters"] = settings.advanced.driveLetters.settingValue
        result["advanced.checkForUpdates"] = settings.advanced.checkForUpdates.settingValue
        result["ui.updates.asked"] = settings.ui.updatesAsked.settingValue
        result["ui.updates.lastCheck"] = settings.ui.updatesLastCheck.settingValue
        result["ui.updates.remindAfter"] = settings.ui.updatesRemindAfter.settingValue
        result["ui.updates.skippedVersion"] = settings.ui.updatesSkippedVersion.settingValue
        result["ui.navigationPane.visible"] = settings.ui.navigationPaneVisible.settingValue
        result["ui.navigationPane.width"] = settings.ui.navigationPaneWidth.settingValue
        result["ui.navigationPane.expandedSections"] = settings.ui.navigationPaneExpandedSections.settingValue
        result["ui.rightPane"] = settings.ui.rightPane.settingValue
        result["ui.detailsPane.width"] = settings.ui.detailsPaneWidth.settingValue
        result["ui.previewPane.width"] = settings.ui.previewPaneWidth.settingValue
        result["ui.commandBar.visible"] = settings.ui.commandBarVisible.settingValue
        result["ui.commandBar.items"] = settings.ui.commandBarItems.settingValue
        result["ui.searchField.width"] = settings.ui.searchFieldWidth.settingValue
        result["ui.search.previousScope"] = settings.ui.searchPreviousScope.settingValue
        result["ui.home.expandedSections"] = settings.ui.homeExpandedSections.settingValue
        result["ui.gallery.thumbnailSize"] = settings.ui.galleryThumbnailSize.settingValue
        result["ui.gallery.sort"] = settings.ui.gallerySort.settingValue
        result["ui.viewOptionsPanel.open"] = settings.ui.viewOptionsPanelOpen.settingValue
        result["ui.fileOperations.showMoreDetails"] = settings.ui.fileOperationsShowMoreDetails.settingValue
        result["ui.settingsWindow.selectedTab"] = settings.ui.settingsWindowSelectedTab.settingValue
        result["ui.createArchive.lastOptions"] = settings.ui.createArchiveLastOptions.settingValue
        result["ui.extractArchive.showWhenComplete"] = settings.ui.extractArchiveShowWhenComplete.settingValue
        result["ui.batchRename.lastRules"] = settings.ui.batchRenameLastRules.settingValue
        result["ui.onboarding.completedSteps"] = settings.ui.onboardingCompletedSteps.settingValue
        result["ui.dismissedTips"] = settings.ui.dismissedTips.settingValue
        result["ui.comparison.ignoresWhitespace"] = settings.ui.comparisonIgnoresWhitespace.settingValue
        result["ui.comparison.ignoresCase"] = settings.ui.comparisonIgnoresCase.settingValue
        result["ui.comparison.ignoresLineEndings"] = settings.ui.comparisonIgnoresLineEndings.settingValue
        result["ui.comparison.includesHiddenItems"] = settings.ui.comparisonIncludesHiddenItems.settingValue
        return result
    }
}
