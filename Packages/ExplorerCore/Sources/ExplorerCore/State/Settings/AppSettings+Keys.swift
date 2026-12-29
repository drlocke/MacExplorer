// Generated from docs/plan/appendix-b-settings.md §B.2 and §B.3.1 (one constant per row).
// Keys are storage identifiers: renaming one needs a migration (§B.5.3).

extension AppSettings {
    /// The typed keys of every stored setting and UI state row, with their built-in defaults.
    public enum Keys {

        // MARK: General
        /// `general.startLocation`
        public static let generalStartLocation = SettingKey<StartLocation>("general.startLocation", default: .home)
        /// `general.startLocationFolder`
        public static let generalStartLocationFolder = SettingKey<StoredBookmark?>("general.startLocationFolder", default: nil)
        /// `general.newWindowOpens`
        public static let generalNewWindowOpens = SettingKey<NewWindowOpens>("general.newWindowOpens", default: .currentFolder)
        /// `general.newTabOpens`
        public static let generalNewTabOpens = SettingKey<NewTabOpens>("general.newTabOpens", default: .startLocation)
        /// `general.browseFolders`
        public static let generalBrowseFolders = SettingKey<BrowseFolders>("general.browseFolders", default: .sameWindow)
        /// `general.openExternalFoldersInNewTab`
        public static let generalOpenExternalFoldersInNewTab = SettingKey<Bool>("general.openExternalFoldersInNewTab", default: true)
        /// `general.reuseTabShowingFolder`
        public static let generalReuseTabShowingFolder = SettingKey<Bool>("general.reuseTabShowingFolder", default: true)
        /// `general.clickItems`
        public static let generalClickItems = SettingKey<ClickItems>("general.clickItems", default: .doubleClick)
        /// `general.singleClickUnderline`
        public static let generalSingleClickUnderline = SettingKey<SingleClickUnderline>("general.singleClickUnderline", default: .onHover)
        /// `general.tabs.alwaysShowTabBar`
        public static let generalTabsAlwaysShowTabBar = SettingKey<Bool>("general.tabs.alwaysShowTabBar", default: true)
        /// `general.tabs.newTabPosition`
        public static let generalTabsNewTabPosition = SettingKey<NewTabPosition>("general.tabs.newTabPosition", default: .end)
        /// `general.tabs.openInBackground`
        public static let generalTabsOpenInBackground = SettingKey<Bool>("general.tabs.openInBackground", default: false)
        /// `general.tabs.showParentFolderForSameNames`
        public static let generalTabsShowParentFolderForSameNames = SettingKey<Bool>("general.tabs.showParentFolderForSameNames", default: true)
        /// `general.tabs.confirmClosingMultipleTabs`
        public static let generalTabsConfirmClosingMultipleTabs = SettingKey<Bool>("general.tabs.confirmClosingMultipleTabs", default: false)
        /// `general.keepRunningWithoutWindows`
        public static let generalKeepRunningWithoutWindows = SettingKey<Bool>("general.keepRunningWithoutWindows", default: true)
        /// `general.reopenWindows`
        public static let generalReopenWindows = SettingKey<ReopenWindows>("general.reopenWindows", default: .always)
        /// `general.restoreTabHistory`
        public static let generalRestoreTabHistory = SettingKey<Bool>("general.restoreTabHistory", default: true)
        /// `general.offerReopenAfterCrash`
        public static let generalOfferReopenAfterCrash = SettingKey<Bool>("general.offerReopenAfterCrash", default: true)
        /// `general.globalShortcut.openWindow`
        public static let generalGlobalShortcutOpenWindow = SettingKey<GlobalShortcut?>("general.globalShortcut.openWindow", default: .defaultOpenWindow)
        /// `general.globalShortcut.opens`
        public static let generalGlobalShortcutOpens = SettingKey<GlobalShortcutAction>("general.globalShortcut.opens", default: .newWindow)
        /// `general.globalShortcut.search`
        public static let generalGlobalShortcutSearch = SettingKey<GlobalShortcut?>("general.globalShortcut.search", default: nil)
        /// `general.windows.rememberPositionsPerDisplayArrangement`
        public static let generalWindowsRememberPositionsPerDisplayArrangement = SettingKey<Bool>("general.windows.rememberPositionsPerDisplayArrangement", default: true)
        /// `general.windows.moveBackOnReconnect`
        public static let generalWindowsMoveBackOnReconnect = SettingKey<Bool>("general.windows.moveBackOnReconnect", default: true)
        /// `general.windows.minimizeOnDisconnect`
        public static let generalWindowsMinimizeOnDisconnect = SettingKey<Bool>("general.windows.minimizeOnDisconnect", default: false)
        /// `general.windows.alwaysShowToolbarInFullScreen`
        public static let generalWindowsAlwaysShowToolbarInFullScreen = SettingKey<Bool>("general.windows.alwaysShowToolbarInFullScreen", default: true)
        /// `general.notifications.operationsFinished`
        public static let generalNotificationsOperationsFinished = SettingKey<Bool>("general.notifications.operationsFinished", default: true)
        /// `general.notifications.driveCanBeRemoved`
        public static let generalNotificationsDriveCanBeRemoved = SettingKey<Bool>("general.notifications.driveCanBeRemoved", default: true)
        /// `general.notifications.networkDrivesNotReconnected`
        public static let generalNotificationsNetworkDrivesNotReconnected = SettingKey<Bool>("general.notifications.networkDrivesNotReconnected", default: true)
        /// `general.sounds.trash`
        public static let generalSoundsTrash = SettingKey<Bool>("general.sounds.trash", default: true)
        /// `general.sounds.navigationClick`
        public static let generalSoundsNavigationClick = SettingKey<Bool>("general.sounds.navigationClick", default: false)
        /// `general.sounds.navigationClickSound`
        public static let generalSoundsNavigationClickSound = SettingKey<String>("general.sounds.navigationClickSound", default: "click")

        // MARK: View
        /// `view.commandBarLabels` — the command bar label mode (CMD-001, Appendix A §6.4: Automatic,
        /// Always Show Labels, Icons Only). A supplementary row (``AppSettings/supplementaryCatalog``):
        /// Appendix B does not list it yet, so the Settings window does not show it.
        public static let viewCommandBarLabels = SettingKey<CommandBarLayout.LabelMode>("view.commandBarLabels", default: .automatic)
        /// `view.rememberFolderViews`
        public static let viewRememberFolderViews = SettingKey<Bool>("view.rememberFolderViews", default: true)
        /// `view.autoDetectFolderType`
        public static let viewAutoDetectFolderType = SettingKey<Bool>("view.autoDetectFolderType", default: true)
        /// `view.alwaysShowIcons`
        public static let viewAlwaysShowIcons = SettingKey<Bool>("view.alwaysShowIcons", default: false)
        /// `view.compactView`
        public static let viewCompactView = SettingKey<Bool>("view.compactView", default: false)
        /// `view.fileIconOnThumbnails`
        public static let viewFileIconOnThumbnails = SettingKey<Bool>("view.fileIconOnThumbnails", default: true)
        /// `view.folderTipSize`
        public static let viewFolderTipSize = SettingKey<Bool>("view.folderTipSize", default: true)
        /// `view.fullPathInTitle`
        public static let viewFullPathInTitle = SettingKey<Bool>("view.fullPathInTitle", default: false)
        /// `view.windowPreloading`
        public static let viewWindowPreloading = SettingKey<Bool>("view.windowPreloading", default: true)
        /// `view.showHiddenItems`
        public static let viewShowHiddenItems = SettingKey<Bool>("view.showHiddenItems", default: false)
        /// `view.hideEmptyDrives`
        public static let viewHideEmptyDrives = SettingKey<Bool>("view.hideEmptyDrives", default: true)
        /// `view.showFileNameExtensions`
        public static let viewShowFileNameExtensions = SettingKey<Bool>("view.showFileNameExtensions", default: true)
        /// `view.hideFolderMergeConflicts`
        public static let viewHideFolderMergeConflicts = SettingKey<Bool>("view.hideFolderMergeConflicts", default: true)
        /// `view.hideProtectedSystemFiles`
        public static let viewHideProtectedSystemFiles = SettingKey<Bool>("view.hideProtectedSystemFiles", default: true)
        /// `view.showDeviceIdentifiers`
        public static let viewShowDeviceIdentifiers = SettingKey<Bool>("view.showDeviceIdentifiers", default: false)
        /// `view.colorCompressedEncrypted`
        public static let viewColorCompressedEncrypted = SettingKey<Bool>("view.colorCompressedEncrypted", default: false)
        /// `view.showInfoTips`
        public static let viewShowInfoTips = SettingKey<Bool>("view.showInfoTips", default: true)
        /// `view.showRichPreviews`
        public static let viewShowRichPreviews = SettingKey<Bool>("view.showRichPreviews", default: true)
        /// `view.showStatusBar`
        public static let viewShowStatusBar = SettingKey<Bool>("view.showStatusBar", default: true)
        /// `view.itemCheckBoxes`
        public static let viewItemCheckBoxes = SettingKey<Bool>("view.itemCheckBoxes", default: false)
        /// `view.typingInList`
        public static let viewTypingInList = SettingKey<TypingInList>("view.typingInList", default: .selectTypedItem)
        /// `view.keepFoldersOnTop`
        public static let viewKeepFoldersOnTop = SettingKey<Bool>("view.keepFoldersOnTop", default: true)
        /// `view.naturalSort`
        public static let viewNaturalSort = SettingKey<Bool>("view.naturalSort", default: true)
        /// `view.sizeUnits`
        public static let viewSizeUnits = SettingKey<SizeUnits>("view.sizeUnits", default: .binary)
        /// `view.sizeColumnFormat`
        public static let viewSizeColumnFormat = SettingKey<SizeColumnFormat>("view.sizeColumnFormat", default: .adaptive)
        /// `view.dateFormat`
        public static let viewDateFormat = SettingKey<DateFormat>("view.dateFormat", default: .short)
        /// `view.calculateFolderSizes`
        public static let viewCalculateFolderSizes = SettingKey<Bool>("view.calculateFolderSizes", default: false)
        /// `view.truncateInMiddle`
        public static let viewTruncateInMiddle = SettingKey<Bool>("view.truncateInMiddle", default: true)
        /// `view.highlightOnHover`
        public static let viewHighlightOnHover = SettingKey<Bool>("view.highlightOnHover", default: true)
        /// `view.details.disclosureTriangles`
        public static let viewDetailsDisclosureTriangles = SettingKey<Bool>("view.details.disclosureTriangles", default: true)
        /// `view.details.rememberExpandedFolders`
        public static let viewDetailsRememberExpandedFolders = SettingKey<Bool>("view.details.rememberExpandedFolders", default: true)
        /// `view.details.alternatingRows`
        public static let viewDetailsAlternatingRows = SettingKey<Bool>("view.details.alternatingRows", default: false)
        /// `view.details.fitColumnsToWindow`
        public static let viewDetailsFitColumnsToWindow = SettingKey<Bool>("view.details.fitColumnsToWindow", default: false)
        /// `view.details.fillEmptySpace`
        public static let viewDetailsFillEmptySpace = SettingKey<Bool>("view.details.fillEmptySpace", default: true)
        /// `view.details.fillWeights`
        public static let viewDetailsFillWeights = SettingKey<[String: Int]>("view.details.fillWeights", default: AppSettings.defaultDetailsFillWeights)
        /// `view.icons.folderContentPreviews`
        public static let viewIconsFolderContentPreviews = SettingKey<Bool>("view.icons.folderContentPreviews", default: true)
        /// `view.icons.tagDots`
        public static let viewIconsTagDots = SettingKey<Bool>("view.icons.tagDots", default: true)
        /// `view.icons.quarantineBadge`
        public static let viewIconsQuarantineBadge = SettingKey<Bool>("view.icons.quarantineBadge", default: false)
        /// `view.icons.brokenAliasBadge`
        public static let viewIconsBrokenAliasBadge = SettingKey<Bool>("view.icons.brokenAliasBadge", default: true)
        /// `view.icons.videoDurationBadge`
        public static let viewIconsVideoDurationBadge = SettingKey<Bool>("view.icons.videoDurationBadge", default: false)
        /// `view.statusBar.freeSpace`
        public static let viewStatusBarFreeSpace = SettingKey<Bool>("view.statusBar.freeSpace", default: true)
        /// `view.statusBar.iconSizeSlider`
        public static let viewStatusBarIconSizeSlider = SettingKey<Bool>("view.statusBar.iconSizeSlider", default: false)
        /// `view.statusBar.backgroundActivity`
        public static let viewStatusBarBackgroundActivity = SettingKey<Bool>("view.statusBar.backgroundActivity", default: true)
        /// `view.preview.blockDownloadedWebFiles`
        public static let viewPreviewBlockDownloadedWebFiles = SettingKey<Bool>("view.preview.blockDownloadedWebFiles", default: true)
        /// `view.preview.multipleSelection`
        public static let viewPreviewMultipleSelection = SettingKey<PreviewMultipleSelection>("view.preview.multipleSelection", default: .summary)
        /// `view.preview.folderContents`
        public static let viewPreviewFolderContents = SettingKey<Bool>("view.preview.folderContents", default: false)
        /// `view.preview.showWithDetailsPane`
        public static let viewPreviewShowWithDetailsPane = SettingKey<Bool>("view.preview.showWithDetailsPane", default: false)
        /// `view.quickLook.scope`
        public static let viewQuickLookScope = SettingKey<QuickLookScope>("view.quickLook.scope", default: .selection)
        /// `view.quickLook.downloadCloudFiles`
        public static let viewQuickLookDownloadCloudFiles = SettingKey<Bool>("view.quickLook.downloadCloudFiles", default: true)
        /// `view.network.thumbnails`
        public static let viewNetworkThumbnails = SettingKey<Bool>("view.network.thumbnails", default: true)
        /// `view.network.folderPreviews`
        public static let viewNetworkFolderPreviews = SettingKey<Bool>("view.network.folderPreviews", default: false)
        /// `view.network.customIcons`
        public static let viewNetworkCustomIcons = SettingKey<Bool>("view.network.customIcons", default: false)
        /// `view.network.countFolderItems`
        public static let viewNetworkCountFolderItems = SettingKey<Bool>("view.network.countFolderItems", default: false)
        /// `view.network.readContentsForColumns`
        public static let viewNetworkReadContentsForColumns = SettingKey<Bool>("view.network.readContentsForColumns", default: true)
        /// `view.network.previewAutoLoadLimitMB`
        public static let viewNetworkPreviewAutoLoadLimitMB = SettingKey<Int>("view.network.previewAutoLoadLimitMB", default: 50)
        /// `view.textSizePerLayout`
        public static let viewTextSizePerLayout = SettingKey<[String: Int]>("view.textSizePerLayout", default: AppSettings.defaultTextSizePerLayout)

        // MARK: Search
        /// `search.bypassIndex`
        public static let searchBypassIndex = SettingKey<Bool>("search.bypassIndex", default: false)
        /// `search.includeSystemFiles`
        public static let searchIncludeSystemFiles = SettingKey<Bool>("search.includeSystemFiles", default: true)
        /// `search.includeCompressedFiles`
        public static let searchIncludeCompressedFiles = SettingKey<Bool>("search.includeCompressedFiles", default: false)
        /// `search.alwaysSearchContents`
        public static let searchAlwaysSearchContents = SettingKey<Bool>("search.alwaysSearchContents", default: false)
        /// `search.thisMacIncludesNonIndexedDrives`
        public static let searchThisMacIncludesNonIndexedDrives = SettingKey<Bool>("search.thisMacIncludesNonIndexedDrives", default: true)
        /// `search.contentFileSizeLimitMB`
        public static let searchContentFileSizeLimitMB = SettingKey<Int>("search.contentFileSizeLimitMB", default: 100)
        /// `search.defaultScope`
        public static let searchDefaultScope = SettingKey<SearchDefaultScope>("search.defaultScope", default: .currentFolder)
        /// `search.thisMacPersonalFoldersOnly`
        public static let searchThisMacPersonalFoldersOnly = SettingKey<Bool>("search.thisMacPersonalFoldersOnly", default: false)
        /// `search.tagViewsIncludeServers`
        public static let searchTagViewsIncludeServers = SettingKey<Bool>("search.tagViewsIncludeServers", default: false)
        /// `search.webSearchURL`
        public static let searchWebSearchURL = SettingKey<String>("search.webSearchURL", default: "https://www.google.com/search?q=%@")
        /// `search.resultsWhileTyping`
        public static let searchResultsWhileTyping = SettingKey<Bool>("search.resultsWhileTyping", default: true)
        /// `search.fileSuggestions`
        public static let searchFileSuggestions = SettingKey<Bool>("search.fileSuggestions", default: true)
        /// `search.colorFilters`
        public static let searchColorFilters = SettingKey<Bool>("search.colorFilters", default: true)
        /// `search.highlightMatches`
        public static let searchHighlightMatches = SettingKey<Bool>("search.highlightMatches", default: true)
        /// `search.liveResults`
        public static let searchLiveResults = SettingKey<Bool>("search.liveResults", default: true)
        /// `search.nameMatching`
        public static let searchNameMatching = SettingKey<NameMatching>("search.nameMatching", default: .anywhere)
        /// `search.fuzzyNames`
        public static let searchFuzzyNames = SettingKey<Bool>("search.fuzzyNames", default: false)
        /// `search.distinguishDiacritics`
        public static let searchDistinguishDiacritics = SettingKey<Bool>("search.distinguishDiacritics", default: false)
        /// `search.verifyExactPhrases`
        public static let searchVerifyExactPhrases = SettingKey<Bool>("search.verifyExactPhrases", default: true)
        /// `search.contentTypes`
        public static let searchContentTypes = SettingKey<[ContentExtractor]>("search.contentTypes", default: AppSettings.ContentExtractor.defaultSelection)
        /// `search.textInImages`
        public static let searchTextInImages = SettingKey<Bool>("search.textInImages", default: false)
        /// `search.naturalLanguage`
        public static let searchNaturalLanguage = SettingKey<Bool>("search.naturalLanguage", default: false)
        /// `search.nonIndexedNotice`
        public static let searchNonIndexedNotice = SettingKey<Bool>("search.nonIndexedNotice", default: true)
        /// `search.nameIndex.enabled`
        public static let searchNameIndexEnabled = SettingKey<Bool>("search.nameIndex.enabled", default: false)
        /// `search.nameIndex.locations`
        public static let searchNameIndexLocations = SettingKey<[StoredBookmark]>("search.nameIndex.locations", default: [])
        /// `search.nameIndex.addFrequentLocations`
        public static let searchNameIndexAddFrequentLocations = SettingKey<Bool>("search.nameIndex.addFrequentLocations", default: false)

        // MARK: Privacy
        /// `privacy.showRecentFiles`
        public static let privacyShowRecentFiles = SettingKey<Bool>("privacy.showRecentFiles", default: true)
        /// `privacy.showFrequentFolders`
        public static let privacyShowFrequentFolders = SettingKey<Bool>("privacy.showFrequentFolders", default: true)
        /// `privacy.includeOtherAppsRecents`
        public static let privacyIncludeOtherAppsRecents = SettingKey<Bool>("privacy.includeOtherAppsRecents", default: true)
        /// `privacy.includeICloudFiles`
        public static let privacyIncludeICloudFiles = SettingKey<Bool>("privacy.includeICloudFiles", default: true)
        /// `privacy.showRecommended`
        public static let privacyShowRecommended = SettingKey<Bool>("privacy.showRecommended", default: false)
        /// `privacy.saveSearchHistory`
        public static let privacySaveSearchHistory = SettingKey<Bool>("privacy.saveSearchHistory", default: true)
        /// `privacy.saveAddressHistory`
        public static let privacySaveAddressHistory = SettingKey<Bool>("privacy.saveAddressHistory", default: true)

        // MARK: Navigation
        /// `navigation.pane.alwaysShowAvailabilityStatus`
        public static let navigationPaneAlwaysShowAvailabilityStatus = SettingKey<Bool>("navigation.pane.alwaysShowAvailabilityStatus", default: true)
        /// `navigation.pane.expandToOpenFolder`
        public static let navigationPaneExpandToOpenFolder = SettingKey<Bool>("navigation.pane.expandToOpenFolder", default: false)
        /// `navigation.pane.showAllFolders`
        public static let navigationPaneShowAllFolders = SettingKey<Bool>("navigation.pane.showAllFolders", default: false)
        /// `navigation.pane.showLibraries`
        public static let navigationPaneShowLibraries = SettingKey<Bool>("navigation.pane.showLibraries", default: false)
        /// `navigation.pane.showNetwork`
        public static let navigationPaneShowNetwork = SettingKey<Bool>("navigation.pane.showNetwork", default: true)
        /// `navigation.pane.showThisMac`
        public static let navigationPaneShowThisMac = SettingKey<Bool>("navigation.pane.showThisMac", default: true)
        /// `navigation.pane.showHome`
        public static let navigationPaneShowHome = SettingKey<Bool>("navigation.pane.showHome", default: true)
        /// `navigation.pane.showGallery`
        public static let navigationPaneShowGallery = SettingKey<Bool>("navigation.pane.showGallery", default: true)
        /// `navigation.pane.showCloudProviders`
        public static let navigationPaneShowCloudProviders = SettingKey<Bool>("navigation.pane.showCloudProviders", default: true)
        /// `navigation.pane.showQuickAccess`
        public static let navigationPaneShowQuickAccess = SettingKey<Bool>("navigation.pane.showQuickAccess", default: true)
        /// `navigation.pane.removableDrivesAtTopLevel`
        public static let navigationPaneRemovableDrivesAtTopLevel = SettingKey<Bool>("navigation.pane.removableDrivesAtTopLevel", default: true)
        /// `navigation.pane.showServers`
        public static let navigationPaneShowServers = SettingKey<Bool>("navigation.pane.showServers", default: true)
        /// `navigation.pane.showWorkspaces`
        public static let navigationPaneShowWorkspaces = SettingKey<Bool>("navigation.pane.showWorkspaces", default: true)
        /// `navigation.pane.showTags`
        public static let navigationPaneShowTags = SettingKey<Bool>("navigation.pane.showTags", default: true)
        /// `navigation.pane.showRecentTags`
        public static let navigationPaneShowRecentTags = SettingKey<Bool>("navigation.pane.showRecentTags", default: true)
        /// `navigation.pane.showTrash`
        public static let navigationPaneShowTrash = SettingKey<Bool>("navigation.pane.showTrash", default: true)
        /// `navigation.pane.showDevices`
        public static let navigationPaneShowDevices = SettingKey<Bool>("navigation.pane.showDevices", default: true)
        /// `navigation.pane.showSystemRoot`
        public static let navigationPaneShowSystemRoot = SettingKey<Bool>("navigation.pane.showSystemRoot", default: false)
        /// `navigation.pane.layout`
        public static let navigationPaneLayout = SettingKey<NavigationPaneLayout>("navigation.pane.layout", default: .windows11)
        /// `navigation.pane.sectionStyle`
        public static let navigationPaneSectionStyle = SettingKey<NavigationPaneSectionStyle>("navigation.pane.sectionStyle", default: .separators)
        /// `navigation.pane.sectionOrder`: the sections from top to bottom; names of a newer version are kept.
        public static let navigationPaneSectionOrder = SettingKey<[String]>("navigation.pane.sectionOrder", default: NavigationPaneSection.storedValues)
        /// `navigation.pane.iconStyle`
        public static let navigationPaneIconStyle = SettingKey<NavigationPaneIconStyle>("navigation.pane.iconStyle", default: .symbols)
        /// `navigation.pane.disclosureTriangles`
        public static let navigationPaneDisclosureTriangles = SettingKey<DisclosureTriangleVisibility>("navigation.pane.disclosureTriangles", default: .always)
        /// `navigation.pane.archivesAsFolders`
        public static let navigationPaneArchivesAsFolders = SettingKey<Bool>("navigation.pane.archivesAsFolders", default: true)
        /// `navigation.pane.thisMacLabel`
        public static let navigationPaneThisMacLabel = SettingKey<ThisMacLabel>("navigation.pane.thisMacLabel", default: .thisMac)
        /// `navigation.thisMac.showFolders`
        public static let navigationThisMacShowFolders = SettingKey<Bool>("navigation.thisMac.showFolders", default: true)
        /// `navigation.thisMac.showAllVolumes`
        public static let navigationThisMacShowAllVolumes = SettingKey<Bool>("navigation.thisMac.showAllVolumes", default: false)
        /// `navigation.network.showHiddenShares`
        public static let navigationNetworkShowHiddenShares = SettingKey<Bool>("navigation.network.showHiddenShares", default: false)
        /// `navigation.addressBar.style`
        public static let navigationAddressBarStyle = SettingKey<AddressBarStyle>("navigation.addressBar.style", default: .breadcrumbs)
        /// `navigation.addressBar.suggestions`
        public static let navigationAddressBarSuggestions = SettingKey<Bool>("navigation.addressBar.suggestions", default: true)
        /// `navigation.addressBar.inlineCompletion`
        public static let navigationAddressBarInlineCompletion = SettingKey<Bool>("navigation.addressBar.inlineCompletion", default: false)
        /// `navigation.addressBar.tabCompletion`
        public static let navigationAddressBarTabCompletion = SettingKey<Bool>("navigation.addressBar.tabCompletion", default: false)
        /// `navigation.addressBar.networkPathStyle`
        public static let navigationAddressBarNetworkPathStyle = SettingKey<NetworkPathStyle>("navigation.addressBar.networkPathStyle", default: .url)
        /// `navigation.addressBar.serversUnderNetwork`
        public static let navigationAddressBarServersUnderNetwork = SettingKey<Bool>("navigation.addressBar.serversUnderNetwork", default: true)
        /// `navigation.abbreviateHome`
        public static let navigationAbbreviateHome = SettingKey<Bool>("navigation.abbreviateHome", default: false)
        /// `navigation.home.frequentFolderLimit`
        public static let navigationHomeFrequentFolderLimit = SettingKey<Int>("navigation.home.frequentFolderLimit", default: 10)
        /// `navigation.home.recentFileLimit`
        public static let navigationHomeRecentFileLimit = SettingKey<Int>("navigation.home.recentFileLimit", default: 20)
        /// `navigation.home.sections`
        public static let navigationHomeSections = SettingKey<[HomeSection]>("navigation.home.sections", default: AppSettings.HomeSection.defaultOrder)
        /// `navigation.home.tagFavoriteFiles`
        public static let navigationHomeTagFavoriteFiles = SettingKey<Bool>("navigation.home.tagFavoriteFiles", default: false)
        /// `navigation.gallery.collection`
        public static let navigationGalleryCollection = SettingKey<[StoredBookmark]>("navigation.gallery.collection", default: AppSettings.defaultGalleryCollection)
        /// `navigation.gallery.includePhotosLibrary`
        public static let navigationGalleryIncludePhotosLibrary = SettingKey<Bool>("navigation.gallery.includePhotosLibrary", default: false)
        /// `navigation.gallery.playVideosOnHover`
        public static let navigationGalleryPlayVideosOnHover = SettingKey<Bool>("navigation.gallery.playVideosOnHover", default: false)

        // MARK: Files
        /// `files.parallelJobsPerVolume`
        public static let filesParallelJobsPerVolume = SettingKey<Int>("files.parallelJobsPerVolume", default: 2)
        /// `files.copiesGetNewCreationDate`
        public static let filesCopiesGetNewCreationDate = SettingKey<Bool>("files.copiesGetNewCreationDate", default: false)
        /// `files.avoidAppleDoubleFiles`
        public static let filesAvoidAppleDoubleFiles = SettingKey<Bool>("files.avoidAppleDoubleFiles", default: false)
        /// `files.windowsInvalidCharacters`
        public static let filesWindowsInvalidCharacters = SettingKey<WindowsInvalidCharacters>("files.windowsInvalidCharacters", default: .ask)
        /// `files.confirmOpeningMoreThan`
        public static let filesConfirmOpeningMoreThan = SettingKey<Int>("files.confirmOpeningMoreThan", default: 15)
        /// `files.warnBeforeDropBox`
        public static let filesWarnBeforeDropBox = SettingKey<Bool>("files.warnBeforeDropBox", default: true)
        /// `files.confirmTrash`
        public static let filesConfirmTrash = SettingKey<Bool>("files.confirmTrash", default: false)
        /// `files.trash.removeImmediately`
        public static let filesTrashRemoveImmediately = SettingKey<[String: Bool]>("files.trash.removeImmediately", default: [:])
        /// `files.trash.removableDrives`
        public static let filesTrashRemovableDrives = SettingKey<RemovableDriveDeletion>("files.trash.removableDrives", default: .moveToTrash)
        /// `files.trash.ejectWithItems`
        public static let filesTrashEjectWithItems = SettingKey<EjectWithTrashItems>("files.trash.ejectWithItems", default: .ask)
        /// `files.trash.showDisconnectedDriveNote`
        public static let filesTrashShowDisconnectedDriveNote = SettingKey<Bool>("files.trash.showDisconnectedDriveNote", default: true)
        /// `files.trash.showOtherComputersItems`
        public static let filesTrashShowOtherComputersItems = SettingKey<Bool>("files.trash.showOtherComputersItems", default: false)
        /// `files.trash.maxSizeGB`
        public static let filesTrashMaxSizeGB = SettingKey<Int?>("files.trash.maxSizeGB", default: nil)
        /// `files.trash.doubleClick`
        public static let filesTrashDoubleClick = SettingKey<TrashDoubleClick>("files.trash.doubleClick", default: .properties)
        /// `files.iCloud.warnBeforeRemoving`
        public static let filesICloudWarnBeforeRemoving = SettingKey<Bool>("files.iCloud.warnBeforeRemoving", default: true)
        /// `files.cloud.freeAfterUpload`
        public static let filesCloudFreeAfterUpload = SettingKey<[String: CloudFreePolicy]>("files.cloud.freeAfterUpload", default: [:])
        /// `files.ejectRemovesMacHelperFiles`
        public static let filesEjectRemovesMacHelperFiles = SettingKey<Bool>("files.ejectRemovesMacHelperFiles", default: false)
        /// `files.copyNaming`
        public static let filesCopyNaming = SettingKey<CopyNaming>("files.copyNaming", default: .windows)
        /// `files.aliasKind`
        public static let filesAliasKind = SettingKey<AliasKind>("files.aliasKind", default: .alias)
        /// `files.warnOnExtensionChange`
        public static let filesWarnOnExtensionChange = SettingKey<Bool>("files.warnOnExtensionChange", default: true)
        /// `files.avoidDoubleExtension`
        public static let filesAvoidDoubleExtension = SettingKey<Bool>("files.avoidDoubleExtension", default: true)
        /// `files.windowsNameRulesEverywhere`
        public static let filesWindowsNameRulesEverywhere = SettingKey<Bool>("files.windowsNameRulesEverywhere", default: false)
        /// `files.internetShortcutFormat`
        public static let filesInternetShortcutFormat = SettingKey<InternetShortcutFormat>("files.internetShortcutFormat", default: .automatic)
        /// `files.copyAsPath.format`
        public static let filesCopyAsPathFormat = SettingKey<CopyAsPathFormat>("files.copyAsPath.format", default: .quoted)
        /// `files.copyAsPath.abbreviateHome`
        public static let filesCopyAsPathAbbreviateHome = SettingKey<Bool>("files.copyAsPath.abbreviateHome", default: false)
        /// `files.archives.open`
        public static let filesArchivesOpen = SettingKey<ArchiveOpenMode>("files.archives.open", default: .asFolder)
        /// `files.archives.extraExtractCommands`
        public static let filesArchivesExtraExtractCommands = SettingKey<Bool>("files.archives.extraExtractCommands", default: false)
        /// `files.archives.hideMacMetadata`
        public static let filesArchivesHideMacMetadata = SettingKey<Bool>("files.archives.hideMacMetadata", default: true)
        /// `files.archives.includeMacMetadata`
        public static let filesArchivesIncludeMacMetadata = SettingKey<Bool>("files.archives.includeMacMetadata", default: false)
        /// `files.archives.storeSymlinks`
        public static let filesArchivesStoreSymlinks = SettingKey<Bool>("files.archives.storeSymlinks", default: true)
        /// `files.diskImages.open`
        public static let filesDiskImagesOpen = SettingKey<DiskImageOpenMode>("files.diskImages.open", default: .mountAndOpen)
        /// `files.diskImages.verify`
        public static let filesDiskImagesVerify = SettingKey<Bool>("files.diskImages.verify", default: true)
        /// `files.drag.showDropDescription`
        public static let filesDragShowDropDescription = SettingKey<Bool>("files.drag.showDropDescription", default: true)
        /// `files.drag.springLoadedFolders`
        public static let filesDragSpringLoadedFolders = SettingKey<Bool>("files.drag.springLoadedFolders", default: false)
        /// `files.drag.dropTray`
        public static let filesDragDropTray = SettingKey<Bool>("files.drag.dropTray", default: false)
        /// `files.undoLevels`
        public static let filesUndoLevels = SettingKey<Int>("files.undoLevels", default: 100)
        /// `files.contextMenu.style`
        public static let filesContextMenuStyle = SettingKey<ContextMenuStyle>("files.contextMenu.style", default: .compact)
        /// `files.contextMenu.groupManageFile`
        public static let filesContextMenuGroupManageFile = SettingKey<Bool>("files.contextMenu.groupManageFile", default: false)
        /// `files.contextMenu.clipboardCommands`
        public static let filesContextMenuClipboardCommands = SettingKey<ClipboardCommandsStyle>("files.contextMenu.clipboardCommands", default: .menuItems)
        /// `files.contextMenu.propertiesAtBottom`
        public static let filesContextMenuPropertiesAtBottom = SettingKey<Bool>("files.contextMenu.propertiesAtBottom", default: true)
        /// `files.contextMenu.quickActions`
        public static let filesContextMenuQuickActions = SettingKey<QuickActionsPlacement>("files.contextMenu.quickActions", default: .submenu)
        /// `files.contextMenu.macAdditions`
        public static let filesContextMenuMacAdditions = SettingKey<Bool>("files.contextMenu.macAdditions", default: true)
        /// `files.contextMenu.hiddenCommands`
        public static let filesContextMenuHiddenCommands = SettingKey<[CommandID]>("files.contextMenu.hiddenCommands", default: [])

        // MARK: Keyboard
        /// `keyboard.preset`
        public static let keyboardPreset = SettingKey<KeyboardPreset>("keyboard.preset", default: .windows)
        /// `keyboard.returnKeyRenames`
        public static let keyboardReturnKeyRenames = SettingKey<Bool>("keyboard.returnKeyRenames", default: false, presetDefaults: ["finder": true])
        /// `keyboard.deleteKeyAction`
        public static let keyboardDeleteKeyAction = SettingKey<DeleteKeyAction>("keyboard.deleteKeyAction", default: .goBack, presetDefaults: ["finder": .nothing])
        /// `keyboard.commandYAction`
        public static let keyboardCommandYAction = SettingKey<CommandYAction>("keyboard.commandYAction", default: .redo, presetDefaults: ["finder": .quickLook])
        /// `keyboard.optionDoubleClick`
        public static let keyboardOptionDoubleClick = SettingKey<OptionDoubleClick>("keyboard.optionDoubleClick", default: .properties, presetDefaults: ["finder": .openAndCloseWindow])
        /// `keyboard.commandNineSelectsLastTab`
        public static let keyboardCommandNineSelectsLastTab = SettingKey<Bool>("keyboard.commandNineSelectsLastTab", default: false)
        /// `keyboard.avoidVoiceOverKeys`
        public static let keyboardAvoidVoiceOverKeys = SettingKey<Bool>("keyboard.avoidVoiceOverKeys", default: false)
        /// `keyboard.alwaysAskOnDrop`
        public static let keyboardAlwaysAskOnDrop = SettingKey<Bool>("keyboard.alwaysAskOnDrop", default: false)
        /// `keyboard.bindingOverrides`
        public static let keyboardBindingOverrides = SettingKey<[String: [String]]>("keyboard.bindingOverrides", default: [:])

        // MARK: Accessibility
        /// `accessibility.textSize`
        public static let accessibilityTextSize = SettingKey<Double?>("accessibility.textSize", default: nil)
        /// `accessibility.increaseTextContrast`
        public static let accessibilityIncreaseTextContrast = SettingKey<IncreaseTextContrast>("accessibility.increaseTextContrast", default: .automatic)
        /// `accessibility.itemDescriptions`
        public static let accessibilityItemDescriptions = SettingKey<ItemDescriptions>("accessibility.itemDescriptions", default: .standard)
        /// `accessibility.speakExtensions`
        public static let accessibilitySpeakExtensions = SettingKey<Bool>("accessibility.speakExtensions", default: true)
        /// `accessibility.announceOperations`
        public static let accessibilityAnnounceOperations = SettingKey<Bool>("accessibility.announceOperations", default: true)
        /// `accessibility.announceProgress`
        public static let accessibilityAnnounceProgress = SettingKey<Bool>("accessibility.announceProgress", default: false)
        /// `accessibility.announceFolderChanges`
        public static let accessibilityAnnounceFolderChanges = SettingKey<Bool>("accessibility.announceFolderChanges", default: true)
        /// `accessibility.announceSearchResults`
        public static let accessibilityAnnounceSearchResults = SettingKey<Bool>("accessibility.announceSearchResults", default: true)
        /// `accessibility.announceSelection`
        public static let accessibilityAnnounceSelection = SettingKey<Bool>("accessibility.announceSelection", default: true)
        /// `accessibility.announceForOtherScreenReaders`
        public static let accessibilityAnnounceForOtherScreenReaders = SettingKey<Bool>("accessibility.announceForOtherScreenReaders", default: false)
        /// `accessibility.infoTipsForKeyboardFocus`
        public static let accessibilityInfoTipsForKeyboardFocus = SettingKey<Bool>("accessibility.infoTipsForKeyboardFocus", default: true)
        /// `accessibility.typeAheadDelay`
        public static let accessibilityTypeAheadDelay = SettingKey<Double>("accessibility.typeAheadDelay", default: 1.0)
        /// `accessibility.renameByClickingName`
        public static let accessibilityRenameByClickingName = SettingKey<Bool>("accessibility.renameByClickingName", default: true)
        /// `accessibility.springLoading`
        public static let accessibilitySpringLoading = SettingKey<SpringLoading>("accessibility.springLoading", default: .followSystem)
        /// `accessibility.dragLabelSize`
        public static let accessibilityDragLabelSize = SettingKey<DragLabelSize>("accessibility.dragLabelSize", default: .followPointerSize)
        /// `accessibility.reduceMotion`
        public static let accessibilityReduceMotion = SettingKey<ReduceMotion>("accessibility.reduceMotion", default: .followSystem)

        // MARK: Integrations
        /// `integrations.terminalApp`
        public static let integrationsTerminalApp = SettingKey<String>("integrations.terminalApp", default: "com.apple.Terminal")
        /// `integrations.editors`
        public static let integrationsEditors = SettingKey<[String: String]>("integrations.editors", default: AppSettings.defaultEditors)
        /// `integrations.diffTool`
        public static let integrationsDiffTool = SettingKey<String?>("integrations.diffTool", default: nil)
        /// `integrations.securityScannerApp`
        public static let integrationsSecurityScannerApp = SettingKey<String?>("integrations.securityScannerApp", default: nil)
        /// `integrations.screenSharingApp`
        public static let integrationsScreenSharingApp = SettingKey<ScreenSharingApp>("integrations.screenSharingApp", default: .systemDefault)
        /// `integrations.git.detectRepositories`
        public static let integrationsGitDetectRepositories = SettingKey<Bool>("integrations.git.detectRepositories", default: false)
        /// `integrations.git.repositories`
        public static let integrationsGitRepositories = SettingKey<[StoredBookmark]>("integrations.git.repositories", default: [])
        /// `integrations.git.showStatus`
        public static let integrationsGitShowStatus = SettingKey<Bool>("integrations.git.showStatus", default: true)
        /// `integrations.ai.enabled`
        public static let integrationsAiEnabled = SettingKey<Bool>("integrations.ai.enabled", default: true)
        /// `integrations.ai.disabledActions`
        public static let integrationsAiDisabledActions = SettingKey<[AIActionID]>("integrations.ai.disabledActions", default: [])
        /// `integrations.autoPlay.enabled` (off by default, D-133: connecting a drive asks nothing
        /// until the user turns AutoPlay on in Settings ▸ Integrations).
        public static let integrationsAutoPlayEnabled = SettingKey<Bool>("integrations.autoPlay.enabled", default: false)
        /// `integrations.autoPlay.removableDrive`
        public static let integrationsAutoPlayRemovableDrive = SettingKey<AutoPlayRemovableDrive>("integrations.autoPlay.removableDrive", default: .ask)
        /// `integrations.autoPlay.memoryCard`
        public static let integrationsAutoPlayMemoryCard = SettingKey<AutoPlayMemoryCard>("integrations.autoPlay.memoryCard", default: .ask)
        /// `integrations.finder.useFinderVisibilitySettings`
        public static let integrationsFinderUseFinderVisibilitySettings = SettingKey<Bool>("integrations.finder.useFinderVisibilitySettings", default: false)
        /// `integrations.finder.addPinsToFinderSidebar`
        public static let integrationsFinderAddPinsToFinderSidebar = SettingKey<Bool>("integrations.finder.addPinsToFinderSidebar", default: false)

        // MARK: Advanced
        /// `advanced.viewSettingsLimit`
        public static let advancedViewSettingsLimit = SettingKey<Int>("advanced.viewSettingsLimit", default: 10_000)
        /// `advanced.interpretDriveLetters`
        public static let advancedInterpretDriveLetters = SettingKey<Bool>("advanced.interpretDriveLetters", default: false)
        /// `advanced.driveLetters`
        public static let advancedDriveLetters = SettingKey<[String: String]>("advanced.driveLetters", default: AppSettings.defaultDriveLetters)
        /// `advanced.checkForUpdates` (MAC-G070): off until the user allows it in the launch
        /// question or in Settings; no network request for updates before.
        public static let advancedCheckForUpdates = SettingKey<Bool>("advanced.checkForUpdates", default: false)

        // MARK: Updates (MAC-G070, internal state)
        /// `ui.updates.asked`: the launch question about automatic update checks was answered.
        public static let uiUpdatesAsked = SettingKey<Bool>("ui.updates.asked", default: false)
        /// `ui.updates.lastCheck`: the last automatic check (seconds since 1970, 0 = never).
        public static let uiUpdatesLastCheck = SettingKey<Double>("ui.updates.lastCheck", default: 0)
        /// `ui.updates.remindAfter`: Remind Me Later postpones automatic offers until then (seconds since 1970).
        public static let uiUpdatesRemindAfter = SettingKey<Double>("ui.updates.remindAfter", default: 0)
        /// `ui.updates.skippedVersion`: Skip This Version; automatic checks don't offer it again.
        public static let uiUpdatesSkippedVersion = SettingKey<String?>("ui.updates.skippedVersion", default: nil)

        // MARK: UI
        /// `ui.navigationPane.visible`
        public static let uiNavigationPaneVisible = SettingKey<Bool>("ui.navigationPane.visible", default: true)
        /// `ui.navigationPane.width`
        public static let uiNavigationPaneWidth = SettingKey<Double>("ui.navigationPane.width", default: 220)
        /// `ui.navigationPane.expandedSections`
        public static let uiNavigationPaneExpandedSections = SettingKey<[String: Bool]>("ui.navigationPane.expandedSections", default: AppSettings.defaultExpandedNavigationSections)
        /// `ui.rightPane`
        public static let uiRightPane = SettingKey<RightPane>("ui.rightPane", default: .none)
        /// `ui.detailsPane.width`
        public static let uiDetailsPaneWidth = SettingKey<Double>("ui.detailsPane.width", default: 300)
        /// `ui.previewPane.width`
        public static let uiPreviewPaneWidth = SettingKey<Double>("ui.previewPane.width", default: 360)
        /// `ui.commandBar.visible`
        public static let uiCommandBarVisible = SettingKey<Bool>("ui.commandBar.visible", default: true)
        /// `ui.commandBar.items`
        public static let uiCommandBarItems = SettingKey<[CommandID]>("ui.commandBar.items", default: AppSettings.defaultCommandBarItems)
        /// `ui.searchField.width`
        public static let uiSearchFieldWidth = SettingKey<Double>("ui.searchField.width", default: 240)
        /// `ui.search.previousScope`
        public static let uiSearchPreviousScope = SettingKey<PreviousSearchScope?>("ui.search.previousScope", default: nil)
        /// `ui.home.expandedSections`
        public static let uiHomeExpandedSections = SettingKey<[String: Bool]>("ui.home.expandedSections", default: AppSettings.defaultExpandedHomeSections)
        /// `ui.gallery.thumbnailSize`
        public static let uiGalleryThumbnailSize = SettingKey<Double>("ui.gallery.thumbnailSize", default: 180)
        /// `ui.gallery.sort`
        public static let uiGallerySort = SettingKey<GallerySort>("ui.gallery.sort", default: .dateTakenNewest)
        /// `ui.viewOptionsPanel.open`
        public static let uiViewOptionsPanelOpen = SettingKey<Bool>("ui.viewOptionsPanel.open", default: false)
        /// `ui.fileOperations.showMoreDetails`
        public static let uiFileOperationsShowMoreDetails = SettingKey<Bool>("ui.fileOperations.showMoreDetails", default: false)
        /// `ui.settingsWindow.selectedTab`
        public static let uiSettingsWindowSelectedTab = SettingKey<SettingsTab>("ui.settingsWindow.selectedTab", default: .general)
        /// `ui.createArchive.lastOptions`
        public static let uiCreateArchiveLastOptions = SettingKey<CreateArchiveOptions>("ui.createArchive.lastOptions", default: .default)
        /// `ui.extractArchive.showWhenComplete`
        public static let uiExtractArchiveShowWhenComplete = SettingKey<Bool>("ui.extractArchive.showWhenComplete", default: true)
        /// `ui.batchRename.lastRules`
        public static let uiBatchRenameLastRules = SettingKey<[SettingValue]>("ui.batchRename.lastRules", default: [])
        /// `ui.onboarding.completedSteps`
        public static let uiOnboardingCompletedSteps = SettingKey<[String]>("ui.onboarding.completedSteps", default: [])
        /// `ui.dismissedTips`
        public static let uiDismissedTips = SettingKey<[String]>("ui.dismissedTips", default: [])
        /// `ui.comparison.ignoresWhitespace`
        public static let uiComparisonIgnoresWhitespace = SettingKey<Bool>("ui.comparison.ignoresWhitespace", default: false)
        /// `ui.comparison.ignoresCase`
        public static let uiComparisonIgnoresCase = SettingKey<Bool>("ui.comparison.ignoresCase", default: false)
        /// `ui.comparison.ignoresLineEndings`
        public static let uiComparisonIgnoresLineEndings = SettingKey<Bool>("ui.comparison.ignoresLineEndings", default: true)
        /// `ui.comparison.includesHiddenItems`
        public static let uiComparisonIncludesHiddenItems = SettingKey<Bool>("ui.comparison.includesHiddenItems", default: true)
    }
}
