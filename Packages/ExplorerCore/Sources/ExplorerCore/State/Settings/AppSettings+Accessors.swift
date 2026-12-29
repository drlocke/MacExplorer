// Generated from docs/plan/appendix-b-settings.md §B.2 and §B.3.1: one typed property per row.
// The property name is the key without its tab prefix, camel-cased
// (`general.tabs.alwaysShowTabBar` → `settings.general.tabsAlwaysShowTabBar`).

extension AppSettings {
    /// Typed access to the `general.*` settings of the General tab.
    public var general: General {
        get { General(settings: self) }
        set { self = newValue.settings }
    }

    /// Typed access to the `view.*` settings of the View tab.
    public var view: View {
        get { View(settings: self) }
        set { self = newValue.settings }
    }

    /// Typed access to the `search.*` settings of the Search tab.
    public var search: Search {
        get { Search(settings: self) }
        set { self = newValue.settings }
    }

    /// Typed access to the `privacy.*` settings of the Privacy tab.
    public var privacy: Privacy {
        get { Privacy(settings: self) }
        set { self = newValue.settings }
    }

    /// Typed access to the `navigation.*` settings of the Navigation tab.
    public var navigation: Navigation {
        get { Navigation(settings: self) }
        set { self = newValue.settings }
    }

    /// Typed access to the `files.*` settings of the Files tab.
    public var files: Files {
        get { Files(settings: self) }
        set { self = newValue.settings }
    }

    /// Typed access to the `keyboard.*` settings of the Keyboard tab.
    public var keyboard: Keyboard {
        get { Keyboard(settings: self) }
        set { self = newValue.settings }
    }

    /// Typed access to the `accessibility.*` settings of the Accessibility tab.
    public var accessibility: Accessibility {
        get { Accessibility(settings: self) }
        set { self = newValue.settings }
    }

    /// Typed access to the `integrations.*` settings of the Integrations tab.
    public var integrations: Integrations {
        get { Integrations(settings: self) }
        set { self = newValue.settings }
    }

    /// Typed access to the `advanced.*` settings of the Advanced tab.
    public var advanced: Advanced {
        get { Advanced(settings: self) }
        set { self = newValue.settings }
    }

    /// Typed access to the global UI state (`ui.*`, §B.3.1).
    public var ui: UIState {
        get { UIState(settings: self) }
        set { self = newValue.settings }
    }

    /// The `general.*` settings as typed properties.
    public struct General: Sendable {
        /// The settings this view reads and writes.
        public var settings: AppSettings

        /// `general.startLocation`
        public var startLocation: StartLocation {
            get { settings[Keys.generalStartLocation] }
            set { settings[Keys.generalStartLocation] = newValue }
        }

        /// `general.startLocationFolder`
        public var startLocationFolder: StoredBookmark? {
            get { settings[Keys.generalStartLocationFolder] }
            set { settings[Keys.generalStartLocationFolder] = newValue }
        }

        /// `general.newWindowOpens`
        public var newWindowOpens: NewWindowOpens {
            get { settings[Keys.generalNewWindowOpens] }
            set { settings[Keys.generalNewWindowOpens] = newValue }
        }

        /// `general.newTabOpens`
        public var newTabOpens: NewTabOpens {
            get { settings[Keys.generalNewTabOpens] }
            set { settings[Keys.generalNewTabOpens] = newValue }
        }

        /// `general.browseFolders`
        public var browseFolders: BrowseFolders {
            get { settings[Keys.generalBrowseFolders] }
            set { settings[Keys.generalBrowseFolders] = newValue }
        }

        /// `general.openExternalFoldersInNewTab`
        public var openExternalFoldersInNewTab: Bool {
            get { settings[Keys.generalOpenExternalFoldersInNewTab] }
            set { settings[Keys.generalOpenExternalFoldersInNewTab] = newValue }
        }

        /// `general.reuseTabShowingFolder`
        public var reuseTabShowingFolder: Bool {
            get { settings[Keys.generalReuseTabShowingFolder] }
            set { settings[Keys.generalReuseTabShowingFolder] = newValue }
        }

        /// `general.clickItems`
        public var clickItems: ClickItems {
            get { settings[Keys.generalClickItems] }
            set { settings[Keys.generalClickItems] = newValue }
        }

        /// `general.singleClickUnderline`
        public var singleClickUnderline: SingleClickUnderline {
            get { settings[Keys.generalSingleClickUnderline] }
            set { settings[Keys.generalSingleClickUnderline] = newValue }
        }

        /// `general.tabs.alwaysShowTabBar`
        public var tabsAlwaysShowTabBar: Bool {
            get { settings[Keys.generalTabsAlwaysShowTabBar] }
            set { settings[Keys.generalTabsAlwaysShowTabBar] = newValue }
        }

        /// `general.tabs.newTabPosition`
        public var tabsNewTabPosition: NewTabPosition {
            get { settings[Keys.generalTabsNewTabPosition] }
            set { settings[Keys.generalTabsNewTabPosition] = newValue }
        }

        /// `general.tabs.openInBackground`
        public var tabsOpenInBackground: Bool {
            get { settings[Keys.generalTabsOpenInBackground] }
            set { settings[Keys.generalTabsOpenInBackground] = newValue }
        }

        /// `general.tabs.showParentFolderForSameNames`
        public var tabsShowParentFolderForSameNames: Bool {
            get { settings[Keys.generalTabsShowParentFolderForSameNames] }
            set { settings[Keys.generalTabsShowParentFolderForSameNames] = newValue }
        }

        /// `general.tabs.confirmClosingMultipleTabs`
        public var tabsConfirmClosingMultipleTabs: Bool {
            get { settings[Keys.generalTabsConfirmClosingMultipleTabs] }
            set { settings[Keys.generalTabsConfirmClosingMultipleTabs] = newValue }
        }

        /// `general.keepRunningWithoutWindows`
        public var keepRunningWithoutWindows: Bool {
            get { settings[Keys.generalKeepRunningWithoutWindows] }
            set { settings[Keys.generalKeepRunningWithoutWindows] = newValue }
        }

        /// `general.reopenWindows`
        public var reopenWindows: ReopenWindows {
            get { settings[Keys.generalReopenWindows] }
            set { settings[Keys.generalReopenWindows] = newValue }
        }

        /// `general.restoreTabHistory`
        public var restoreTabHistory: Bool {
            get { settings[Keys.generalRestoreTabHistory] }
            set { settings[Keys.generalRestoreTabHistory] = newValue }
        }

        /// `general.offerReopenAfterCrash`
        public var offerReopenAfterCrash: Bool {
            get { settings[Keys.generalOfferReopenAfterCrash] }
            set { settings[Keys.generalOfferReopenAfterCrash] = newValue }
        }

        /// `general.globalShortcut.openWindow`
        public var globalShortcutOpenWindow: GlobalShortcut? {
            get { settings[Keys.generalGlobalShortcutOpenWindow] }
            set { settings[Keys.generalGlobalShortcutOpenWindow] = newValue }
        }

        /// `general.globalShortcut.opens`
        public var globalShortcutOpens: GlobalShortcutAction {
            get { settings[Keys.generalGlobalShortcutOpens] }
            set { settings[Keys.generalGlobalShortcutOpens] = newValue }
        }

        /// `general.globalShortcut.search`
        public var globalShortcutSearch: GlobalShortcut? {
            get { settings[Keys.generalGlobalShortcutSearch] }
            set { settings[Keys.generalGlobalShortcutSearch] = newValue }
        }

        /// `general.windows.rememberPositionsPerDisplayArrangement`
        public var windowsRememberPositionsPerDisplayArrangement: Bool {
            get { settings[Keys.generalWindowsRememberPositionsPerDisplayArrangement] }
            set { settings[Keys.generalWindowsRememberPositionsPerDisplayArrangement] = newValue }
        }

        /// `general.windows.moveBackOnReconnect`
        public var windowsMoveBackOnReconnect: Bool {
            get { settings[Keys.generalWindowsMoveBackOnReconnect] }
            set { settings[Keys.generalWindowsMoveBackOnReconnect] = newValue }
        }

        /// `general.windows.minimizeOnDisconnect`
        public var windowsMinimizeOnDisconnect: Bool {
            get { settings[Keys.generalWindowsMinimizeOnDisconnect] }
            set { settings[Keys.generalWindowsMinimizeOnDisconnect] = newValue }
        }

        /// `general.windows.alwaysShowToolbarInFullScreen`
        public var windowsAlwaysShowToolbarInFullScreen: Bool {
            get { settings[Keys.generalWindowsAlwaysShowToolbarInFullScreen] }
            set { settings[Keys.generalWindowsAlwaysShowToolbarInFullScreen] = newValue }
        }

        /// `general.notifications.operationsFinished`
        public var notificationsOperationsFinished: Bool {
            get { settings[Keys.generalNotificationsOperationsFinished] }
            set { settings[Keys.generalNotificationsOperationsFinished] = newValue }
        }

        /// `general.notifications.driveCanBeRemoved`
        public var notificationsDriveCanBeRemoved: Bool {
            get { settings[Keys.generalNotificationsDriveCanBeRemoved] }
            set { settings[Keys.generalNotificationsDriveCanBeRemoved] = newValue }
        }

        /// `general.notifications.networkDrivesNotReconnected`
        public var notificationsNetworkDrivesNotReconnected: Bool {
            get { settings[Keys.generalNotificationsNetworkDrivesNotReconnected] }
            set { settings[Keys.generalNotificationsNetworkDrivesNotReconnected] = newValue }
        }

        /// `general.sounds.trash`
        public var soundsTrash: Bool {
            get { settings[Keys.generalSoundsTrash] }
            set { settings[Keys.generalSoundsTrash] = newValue }
        }

        /// `general.sounds.navigationClick`
        public var soundsNavigationClick: Bool {
            get { settings[Keys.generalSoundsNavigationClick] }
            set { settings[Keys.generalSoundsNavigationClick] = newValue }
        }

        /// `general.sounds.navigationClickSound`
        public var soundsNavigationClickSound: String {
            get { settings[Keys.generalSoundsNavigationClickSound] }
            set { settings[Keys.generalSoundsNavigationClickSound] = newValue }
        }
    }

    /// The `view.*` settings as typed properties.
    public struct View: Sendable {
        /// The settings this view reads and writes.
        public var settings: AppSettings

        /// `view.rememberFolderViews`
        public var rememberFolderViews: Bool {
            get { settings[Keys.viewRememberFolderViews] }
            set { settings[Keys.viewRememberFolderViews] = newValue }
        }

        /// `view.autoDetectFolderType`
        public var autoDetectFolderType: Bool {
            get { settings[Keys.viewAutoDetectFolderType] }
            set { settings[Keys.viewAutoDetectFolderType] = newValue }
        }

        /// `view.alwaysShowIcons`
        public var alwaysShowIcons: Bool {
            get { settings[Keys.viewAlwaysShowIcons] }
            set { settings[Keys.viewAlwaysShowIcons] = newValue }
        }

        /// `view.compactView`
        public var compactView: Bool {
            get { settings[Keys.viewCompactView] }
            set { settings[Keys.viewCompactView] = newValue }
        }

        /// `view.fileIconOnThumbnails`
        public var fileIconOnThumbnails: Bool {
            get { settings[Keys.viewFileIconOnThumbnails] }
            set { settings[Keys.viewFileIconOnThumbnails] = newValue }
        }

        /// `view.folderTipSize`
        public var folderTipSize: Bool {
            get { settings[Keys.viewFolderTipSize] }
            set { settings[Keys.viewFolderTipSize] = newValue }
        }

        /// `view.fullPathInTitle`
        public var fullPathInTitle: Bool {
            get { settings[Keys.viewFullPathInTitle] }
            set { settings[Keys.viewFullPathInTitle] = newValue }
        }

        /// `view.windowPreloading`
        public var windowPreloading: Bool {
            get { settings[Keys.viewWindowPreloading] }
            set { settings[Keys.viewWindowPreloading] = newValue }
        }

        /// `view.showHiddenItems`
        public var showHiddenItems: Bool {
            get { settings[Keys.viewShowHiddenItems] }
            set { settings[Keys.viewShowHiddenItems] = newValue }
        }

        /// `view.hideEmptyDrives`
        public var hideEmptyDrives: Bool {
            get { settings[Keys.viewHideEmptyDrives] }
            set { settings[Keys.viewHideEmptyDrives] = newValue }
        }

        /// `view.showFileNameExtensions`
        public var showFileNameExtensions: Bool {
            get { settings[Keys.viewShowFileNameExtensions] }
            set { settings[Keys.viewShowFileNameExtensions] = newValue }
        }

        /// `view.hideFolderMergeConflicts`
        public var hideFolderMergeConflicts: Bool {
            get { settings[Keys.viewHideFolderMergeConflicts] }
            set { settings[Keys.viewHideFolderMergeConflicts] = newValue }
        }

        /// `view.hideProtectedSystemFiles`
        public var hideProtectedSystemFiles: Bool {
            get { settings[Keys.viewHideProtectedSystemFiles] }
            set { settings[Keys.viewHideProtectedSystemFiles] = newValue }
        }

        /// `view.showDeviceIdentifiers`
        public var showDeviceIdentifiers: Bool {
            get { settings[Keys.viewShowDeviceIdentifiers] }
            set { settings[Keys.viewShowDeviceIdentifiers] = newValue }
        }

        /// `view.colorCompressedEncrypted`
        public var colorCompressedEncrypted: Bool {
            get { settings[Keys.viewColorCompressedEncrypted] }
            set { settings[Keys.viewColorCompressedEncrypted] = newValue }
        }

        /// `view.showInfoTips`
        public var showInfoTips: Bool {
            get { settings[Keys.viewShowInfoTips] }
            set { settings[Keys.viewShowInfoTips] = newValue }
        }

        /// `view.showRichPreviews`
        public var showRichPreviews: Bool {
            get { settings[Keys.viewShowRichPreviews] }
            set { settings[Keys.viewShowRichPreviews] = newValue }
        }

        /// `view.showStatusBar`
        public var showStatusBar: Bool {
            get { settings[Keys.viewShowStatusBar] }
            set { settings[Keys.viewShowStatusBar] = newValue }
        }

        /// `view.itemCheckBoxes`
        public var itemCheckBoxes: Bool {
            get { settings[Keys.viewItemCheckBoxes] }
            set { settings[Keys.viewItemCheckBoxes] = newValue }
        }

        /// `view.typingInList`
        public var typingInList: TypingInList {
            get { settings[Keys.viewTypingInList] }
            set { settings[Keys.viewTypingInList] = newValue }
        }

        /// `view.keepFoldersOnTop`
        public var keepFoldersOnTop: Bool {
            get { settings[Keys.viewKeepFoldersOnTop] }
            set { settings[Keys.viewKeepFoldersOnTop] = newValue }
        }

        /// `view.naturalSort`
        public var naturalSort: Bool {
            get { settings[Keys.viewNaturalSort] }
            set { settings[Keys.viewNaturalSort] = newValue }
        }

        /// `view.sizeUnits`
        public var sizeUnits: SizeUnits {
            get { settings[Keys.viewSizeUnits] }
            set { settings[Keys.viewSizeUnits] = newValue }
        }

        /// `view.sizeColumnFormat`
        public var sizeColumnFormat: SizeColumnFormat {
            get { settings[Keys.viewSizeColumnFormat] }
            set { settings[Keys.viewSizeColumnFormat] = newValue }
        }

        /// `view.dateFormat`
        public var dateFormat: DateFormat {
            get { settings[Keys.viewDateFormat] }
            set { settings[Keys.viewDateFormat] = newValue }
        }

        /// `view.calculateFolderSizes`
        public var calculateFolderSizes: Bool {
            get { settings[Keys.viewCalculateFolderSizes] }
            set { settings[Keys.viewCalculateFolderSizes] = newValue }
        }

        /// `view.truncateInMiddle`
        public var truncateInMiddle: Bool {
            get { settings[Keys.viewTruncateInMiddle] }
            set { settings[Keys.viewTruncateInMiddle] = newValue }
        }

        /// `view.highlightOnHover`
        public var highlightOnHover: Bool {
            get { settings[Keys.viewHighlightOnHover] }
            set { settings[Keys.viewHighlightOnHover] = newValue }
        }

        /// `view.details.disclosureTriangles`
        public var detailsDisclosureTriangles: Bool {
            get { settings[Keys.viewDetailsDisclosureTriangles] }
            set { settings[Keys.viewDetailsDisclosureTriangles] = newValue }
        }

        /// `view.details.rememberExpandedFolders`
        public var detailsRememberExpandedFolders: Bool {
            get { settings[Keys.viewDetailsRememberExpandedFolders] }
            set { settings[Keys.viewDetailsRememberExpandedFolders] = newValue }
        }

        /// `view.details.alternatingRows`
        public var detailsAlternatingRows: Bool {
            get { settings[Keys.viewDetailsAlternatingRows] }
            set { settings[Keys.viewDetailsAlternatingRows] = newValue }
        }

        /// `view.details.fitColumnsToWindow`
        public var detailsFitColumnsToWindow: Bool {
            get { settings[Keys.viewDetailsFitColumnsToWindow] }
            set { settings[Keys.viewDetailsFitColumnsToWindow] = newValue }
        }

        /// `view.details.fillEmptySpace`
        public var detailsFillEmptySpace: Bool {
            get { settings[Keys.viewDetailsFillEmptySpace] }
            set { settings[Keys.viewDetailsFillEmptySpace] = newValue }
        }

        /// `view.details.fillWeights`
        public var detailsFillWeights: [String: Int] {
            get { settings[Keys.viewDetailsFillWeights] }
            set { settings[Keys.viewDetailsFillWeights] = newValue }
        }

        /// `view.icons.folderContentPreviews`
        public var iconsFolderContentPreviews: Bool {
            get { settings[Keys.viewIconsFolderContentPreviews] }
            set { settings[Keys.viewIconsFolderContentPreviews] = newValue }
        }

        /// `view.icons.tagDots`
        public var iconsTagDots: Bool {
            get { settings[Keys.viewIconsTagDots] }
            set { settings[Keys.viewIconsTagDots] = newValue }
        }

        /// `view.icons.quarantineBadge`
        public var iconsQuarantineBadge: Bool {
            get { settings[Keys.viewIconsQuarantineBadge] }
            set { settings[Keys.viewIconsQuarantineBadge] = newValue }
        }

        /// `view.icons.brokenAliasBadge`
        public var iconsBrokenAliasBadge: Bool {
            get { settings[Keys.viewIconsBrokenAliasBadge] }
            set { settings[Keys.viewIconsBrokenAliasBadge] = newValue }
        }

        /// `view.icons.videoDurationBadge`
        public var iconsVideoDurationBadge: Bool {
            get { settings[Keys.viewIconsVideoDurationBadge] }
            set { settings[Keys.viewIconsVideoDurationBadge] = newValue }
        }

        /// `view.statusBar.freeSpace`
        public var statusBarFreeSpace: Bool {
            get { settings[Keys.viewStatusBarFreeSpace] }
            set { settings[Keys.viewStatusBarFreeSpace] = newValue }
        }

        /// `view.statusBar.iconSizeSlider`
        public var statusBarIconSizeSlider: Bool {
            get { settings[Keys.viewStatusBarIconSizeSlider] }
            set { settings[Keys.viewStatusBarIconSizeSlider] = newValue }
        }

        /// `view.statusBar.backgroundActivity`
        public var statusBarBackgroundActivity: Bool {
            get { settings[Keys.viewStatusBarBackgroundActivity] }
            set { settings[Keys.viewStatusBarBackgroundActivity] = newValue }
        }

        /// `view.preview.blockDownloadedWebFiles`
        public var previewBlockDownloadedWebFiles: Bool {
            get { settings[Keys.viewPreviewBlockDownloadedWebFiles] }
            set { settings[Keys.viewPreviewBlockDownloadedWebFiles] = newValue }
        }

        /// `view.preview.multipleSelection`
        public var previewMultipleSelection: PreviewMultipleSelection {
            get { settings[Keys.viewPreviewMultipleSelection] }
            set { settings[Keys.viewPreviewMultipleSelection] = newValue }
        }

        /// `view.preview.folderContents`
        public var previewFolderContents: Bool {
            get { settings[Keys.viewPreviewFolderContents] }
            set { settings[Keys.viewPreviewFolderContents] = newValue }
        }

        /// `view.preview.showWithDetailsPane`
        public var previewShowWithDetailsPane: Bool {
            get { settings[Keys.viewPreviewShowWithDetailsPane] }
            set { settings[Keys.viewPreviewShowWithDetailsPane] = newValue }
        }

        /// `view.quickLook.scope`
        public var quickLookScope: QuickLookScope {
            get { settings[Keys.viewQuickLookScope] }
            set { settings[Keys.viewQuickLookScope] = newValue }
        }

        /// `view.quickLook.downloadCloudFiles`
        public var quickLookDownloadCloudFiles: Bool {
            get { settings[Keys.viewQuickLookDownloadCloudFiles] }
            set { settings[Keys.viewQuickLookDownloadCloudFiles] = newValue }
        }

        /// `view.network.thumbnails`
        public var networkThumbnails: Bool {
            get { settings[Keys.viewNetworkThumbnails] }
            set { settings[Keys.viewNetworkThumbnails] = newValue }
        }

        /// `view.network.folderPreviews`
        public var networkFolderPreviews: Bool {
            get { settings[Keys.viewNetworkFolderPreviews] }
            set { settings[Keys.viewNetworkFolderPreviews] = newValue }
        }

        /// `view.network.customIcons`
        public var networkCustomIcons: Bool {
            get { settings[Keys.viewNetworkCustomIcons] }
            set { settings[Keys.viewNetworkCustomIcons] = newValue }
        }

        /// `view.network.countFolderItems`
        public var networkCountFolderItems: Bool {
            get { settings[Keys.viewNetworkCountFolderItems] }
            set { settings[Keys.viewNetworkCountFolderItems] = newValue }
        }

        /// `view.network.readContentsForColumns`
        public var networkReadContentsForColumns: Bool {
            get { settings[Keys.viewNetworkReadContentsForColumns] }
            set { settings[Keys.viewNetworkReadContentsForColumns] = newValue }
        }

        /// `view.network.previewAutoLoadLimitMB`
        public var networkPreviewAutoLoadLimitMB: Int {
            get { settings[Keys.viewNetworkPreviewAutoLoadLimitMB] }
            set { settings[Keys.viewNetworkPreviewAutoLoadLimitMB] = newValue }
        }

        /// `view.textSizePerLayout`
        public var textSizePerLayout: [String: Int] {
            get { settings[Keys.viewTextSizePerLayout] }
            set { settings[Keys.viewTextSizePerLayout] = newValue }
        }
    }

    /// The `search.*` settings as typed properties.
    public struct Search: Sendable {
        /// The settings this view reads and writes.
        public var settings: AppSettings

        /// `search.bypassIndex`
        public var bypassIndex: Bool {
            get { settings[Keys.searchBypassIndex] }
            set { settings[Keys.searchBypassIndex] = newValue }
        }

        /// `search.includeSystemFiles`
        public var includeSystemFiles: Bool {
            get { settings[Keys.searchIncludeSystemFiles] }
            set { settings[Keys.searchIncludeSystemFiles] = newValue }
        }

        /// `search.includeCompressedFiles`
        public var includeCompressedFiles: Bool {
            get { settings[Keys.searchIncludeCompressedFiles] }
            set { settings[Keys.searchIncludeCompressedFiles] = newValue }
        }

        /// `search.alwaysSearchContents`
        public var alwaysSearchContents: Bool {
            get { settings[Keys.searchAlwaysSearchContents] }
            set { settings[Keys.searchAlwaysSearchContents] = newValue }
        }

        /// `search.thisMacIncludesNonIndexedDrives`
        public var thisMacIncludesNonIndexedDrives: Bool {
            get { settings[Keys.searchThisMacIncludesNonIndexedDrives] }
            set { settings[Keys.searchThisMacIncludesNonIndexedDrives] = newValue }
        }

        /// `search.contentFileSizeLimitMB`
        public var contentFileSizeLimitMB: Int {
            get { settings[Keys.searchContentFileSizeLimitMB] }
            set { settings[Keys.searchContentFileSizeLimitMB] = newValue }
        }

        /// `search.defaultScope`
        public var defaultScope: SearchDefaultScope {
            get { settings[Keys.searchDefaultScope] }
            set { settings[Keys.searchDefaultScope] = newValue }
        }

        /// `search.thisMacPersonalFoldersOnly`
        public var thisMacPersonalFoldersOnly: Bool {
            get { settings[Keys.searchThisMacPersonalFoldersOnly] }
            set { settings[Keys.searchThisMacPersonalFoldersOnly] = newValue }
        }

        /// `search.tagViewsIncludeServers`
        public var tagViewsIncludeServers: Bool {
            get { settings[Keys.searchTagViewsIncludeServers] }
            set { settings[Keys.searchTagViewsIncludeServers] = newValue }
        }

        /// `search.webSearchURL`
        public var webSearchURL: String {
            get { settings[Keys.searchWebSearchURL] }
            set { settings[Keys.searchWebSearchURL] = newValue }
        }

        /// `search.resultsWhileTyping`
        public var resultsWhileTyping: Bool {
            get { settings[Keys.searchResultsWhileTyping] }
            set { settings[Keys.searchResultsWhileTyping] = newValue }
        }

        /// `search.fileSuggestions`
        public var fileSuggestions: Bool {
            get { settings[Keys.searchFileSuggestions] }
            set { settings[Keys.searchFileSuggestions] = newValue }
        }

        /// `search.colorFilters`
        public var colorFilters: Bool {
            get { settings[Keys.searchColorFilters] }
            set { settings[Keys.searchColorFilters] = newValue }
        }

        /// `search.highlightMatches`
        public var highlightMatches: Bool {
            get { settings[Keys.searchHighlightMatches] }
            set { settings[Keys.searchHighlightMatches] = newValue }
        }

        /// `search.liveResults`
        public var liveResults: Bool {
            get { settings[Keys.searchLiveResults] }
            set { settings[Keys.searchLiveResults] = newValue }
        }

        /// `search.nameMatching`
        public var nameMatching: NameMatching {
            get { settings[Keys.searchNameMatching] }
            set { settings[Keys.searchNameMatching] = newValue }
        }

        /// `search.fuzzyNames`
        public var fuzzyNames: Bool {
            get { settings[Keys.searchFuzzyNames] }
            set { settings[Keys.searchFuzzyNames] = newValue }
        }

        /// `search.distinguishDiacritics`
        public var distinguishDiacritics: Bool {
            get { settings[Keys.searchDistinguishDiacritics] }
            set { settings[Keys.searchDistinguishDiacritics] = newValue }
        }

        /// `search.verifyExactPhrases`
        public var verifyExactPhrases: Bool {
            get { settings[Keys.searchVerifyExactPhrases] }
            set { settings[Keys.searchVerifyExactPhrases] = newValue }
        }

        /// `search.contentTypes`
        public var contentTypes: [ContentExtractor] {
            get { settings[Keys.searchContentTypes] }
            set { settings[Keys.searchContentTypes] = newValue }
        }

        /// `search.textInImages`
        public var textInImages: Bool {
            get { settings[Keys.searchTextInImages] }
            set { settings[Keys.searchTextInImages] = newValue }
        }

        /// `search.naturalLanguage`
        public var naturalLanguage: Bool {
            get { settings[Keys.searchNaturalLanguage] }
            set { settings[Keys.searchNaturalLanguage] = newValue }
        }

        /// `search.nonIndexedNotice`
        public var nonIndexedNotice: Bool {
            get { settings[Keys.searchNonIndexedNotice] }
            set { settings[Keys.searchNonIndexedNotice] = newValue }
        }

        /// `search.nameIndex.enabled`
        public var nameIndexEnabled: Bool {
            get { settings[Keys.searchNameIndexEnabled] }
            set { settings[Keys.searchNameIndexEnabled] = newValue }
        }

        /// `search.nameIndex.locations`
        public var nameIndexLocations: [StoredBookmark] {
            get { settings[Keys.searchNameIndexLocations] }
            set { settings[Keys.searchNameIndexLocations] = newValue }
        }

        /// `search.nameIndex.addFrequentLocations`
        public var nameIndexAddFrequentLocations: Bool {
            get { settings[Keys.searchNameIndexAddFrequentLocations] }
            set { settings[Keys.searchNameIndexAddFrequentLocations] = newValue }
        }
    }

    /// The `privacy.*` settings as typed properties.
    public struct Privacy: Sendable {
        /// The settings this view reads and writes.
        public var settings: AppSettings

        /// `privacy.showRecentFiles`
        public var showRecentFiles: Bool {
            get { settings[Keys.privacyShowRecentFiles] }
            set { settings[Keys.privacyShowRecentFiles] = newValue }
        }

        /// `privacy.showFrequentFolders`
        public var showFrequentFolders: Bool {
            get { settings[Keys.privacyShowFrequentFolders] }
            set { settings[Keys.privacyShowFrequentFolders] = newValue }
        }

        /// `privacy.includeOtherAppsRecents`
        public var includeOtherAppsRecents: Bool {
            get { settings[Keys.privacyIncludeOtherAppsRecents] }
            set { settings[Keys.privacyIncludeOtherAppsRecents] = newValue }
        }

        /// `privacy.includeICloudFiles`
        public var includeICloudFiles: Bool {
            get { settings[Keys.privacyIncludeICloudFiles] }
            set { settings[Keys.privacyIncludeICloudFiles] = newValue }
        }

        /// `privacy.showRecommended`
        public var showRecommended: Bool {
            get { settings[Keys.privacyShowRecommended] }
            set { settings[Keys.privacyShowRecommended] = newValue }
        }

        /// `privacy.saveSearchHistory`
        public var saveSearchHistory: Bool {
            get { settings[Keys.privacySaveSearchHistory] }
            set { settings[Keys.privacySaveSearchHistory] = newValue }
        }

        /// `privacy.saveAddressHistory`
        public var saveAddressHistory: Bool {
            get { settings[Keys.privacySaveAddressHistory] }
            set { settings[Keys.privacySaveAddressHistory] = newValue }
        }
    }

    /// The `navigation.*` settings as typed properties.
    public struct Navigation: Sendable {
        /// The settings this view reads and writes.
        public var settings: AppSettings

        /// `navigation.pane.alwaysShowAvailabilityStatus`
        public var paneAlwaysShowAvailabilityStatus: Bool {
            get { settings[Keys.navigationPaneAlwaysShowAvailabilityStatus] }
            set { settings[Keys.navigationPaneAlwaysShowAvailabilityStatus] = newValue }
        }

        /// `navigation.pane.expandToOpenFolder`
        public var paneExpandToOpenFolder: Bool {
            get { settings[Keys.navigationPaneExpandToOpenFolder] }
            set { settings[Keys.navigationPaneExpandToOpenFolder] = newValue }
        }

        /// `navigation.pane.showAllFolders`
        public var paneShowAllFolders: Bool {
            get { settings[Keys.navigationPaneShowAllFolders] }
            set { settings[Keys.navigationPaneShowAllFolders] = newValue }
        }

        /// `navigation.pane.showLibraries`
        public var paneShowLibraries: Bool {
            get { settings[Keys.navigationPaneShowLibraries] }
            set { settings[Keys.navigationPaneShowLibraries] = newValue }
        }

        /// `navigation.pane.showNetwork`
        public var paneShowNetwork: Bool {
            get { settings[Keys.navigationPaneShowNetwork] }
            set { settings[Keys.navigationPaneShowNetwork] = newValue }
        }

        /// `navigation.pane.showThisMac`
        public var paneShowThisMac: Bool {
            get { settings[Keys.navigationPaneShowThisMac] }
            set { settings[Keys.navigationPaneShowThisMac] = newValue }
        }

        /// `navigation.pane.showHome`
        public var paneShowHome: Bool {
            get { settings[Keys.navigationPaneShowHome] }
            set { settings[Keys.navigationPaneShowHome] = newValue }
        }

        /// `navigation.pane.showGallery`
        public var paneShowGallery: Bool {
            get { settings[Keys.navigationPaneShowGallery] }
            set { settings[Keys.navigationPaneShowGallery] = newValue }
        }

        /// `navigation.pane.showCloudProviders`
        public var paneShowCloudProviders: Bool {
            get { settings[Keys.navigationPaneShowCloudProviders] }
            set { settings[Keys.navigationPaneShowCloudProviders] = newValue }
        }

        /// `navigation.pane.showQuickAccess`
        public var paneShowQuickAccess: Bool {
            get { settings[Keys.navigationPaneShowQuickAccess] }
            set { settings[Keys.navigationPaneShowQuickAccess] = newValue }
        }

        /// `navigation.pane.removableDrivesAtTopLevel`
        public var paneRemovableDrivesAtTopLevel: Bool {
            get { settings[Keys.navigationPaneRemovableDrivesAtTopLevel] }
            set { settings[Keys.navigationPaneRemovableDrivesAtTopLevel] = newValue }
        }

        /// `navigation.pane.showServers`
        public var paneShowServers: Bool {
            get { settings[Keys.navigationPaneShowServers] }
            set { settings[Keys.navigationPaneShowServers] = newValue }
        }

        /// `navigation.pane.showWorkspaces`
        public var paneShowWorkspaces: Bool {
            get { settings[Keys.navigationPaneShowWorkspaces] }
            set { settings[Keys.navigationPaneShowWorkspaces] = newValue }
        }

        /// `navigation.pane.showTags`
        public var paneShowTags: Bool {
            get { settings[Keys.navigationPaneShowTags] }
            set { settings[Keys.navigationPaneShowTags] = newValue }
        }

        /// `navigation.pane.showRecentTags`
        public var paneShowRecentTags: Bool {
            get { settings[Keys.navigationPaneShowRecentTags] }
            set { settings[Keys.navigationPaneShowRecentTags] = newValue }
        }

        /// `navigation.pane.showTrash`
        public var paneShowTrash: Bool {
            get { settings[Keys.navigationPaneShowTrash] }
            set { settings[Keys.navigationPaneShowTrash] = newValue }
        }

        /// `navigation.pane.showDevices`
        public var paneShowDevices: Bool {
            get { settings[Keys.navigationPaneShowDevices] }
            set { settings[Keys.navigationPaneShowDevices] = newValue }
        }

        /// `navigation.pane.showSystemRoot`
        public var paneShowSystemRoot: Bool {
            get { settings[Keys.navigationPaneShowSystemRoot] }
            set { settings[Keys.navigationPaneShowSystemRoot] = newValue }
        }

        /// `navigation.pane.layout`
        public var paneLayout: NavigationPaneLayout {
            get { settings[Keys.navigationPaneLayout] }
            set { settings[Keys.navigationPaneLayout] = newValue }
        }

        /// `navigation.pane.sectionStyle`
        public var paneSectionStyle: NavigationPaneSectionStyle {
            get { settings[Keys.navigationPaneSectionStyle] }
            set { settings[Keys.navigationPaneSectionStyle] = newValue }
        }

        /// `navigation.pane.sectionOrder`
        public var paneSectionOrder: [String] {
            get { settings[Keys.navigationPaneSectionOrder] }
            set { settings[Keys.navigationPaneSectionOrder] = newValue }
        }

        /// `navigation.pane.iconStyle`
        public var paneIconStyle: NavigationPaneIconStyle {
            get { settings[Keys.navigationPaneIconStyle] }
            set { settings[Keys.navigationPaneIconStyle] = newValue }
        }

        /// `navigation.pane.disclosureTriangles`
        public var paneDisclosureTriangles: DisclosureTriangleVisibility {
            get { settings[Keys.navigationPaneDisclosureTriangles] }
            set { settings[Keys.navigationPaneDisclosureTriangles] = newValue }
        }

        /// `navigation.pane.archivesAsFolders`
        public var paneArchivesAsFolders: Bool {
            get { settings[Keys.navigationPaneArchivesAsFolders] }
            set { settings[Keys.navigationPaneArchivesAsFolders] = newValue }
        }

        /// `navigation.pane.thisMacLabel`
        public var paneThisMacLabel: ThisMacLabel {
            get { settings[Keys.navigationPaneThisMacLabel] }
            set { settings[Keys.navigationPaneThisMacLabel] = newValue }
        }

        /// `navigation.thisMac.showFolders`
        public var thisMacShowFolders: Bool {
            get { settings[Keys.navigationThisMacShowFolders] }
            set { settings[Keys.navigationThisMacShowFolders] = newValue }
        }

        /// `navigation.thisMac.showAllVolumes`
        public var thisMacShowAllVolumes: Bool {
            get { settings[Keys.navigationThisMacShowAllVolumes] }
            set { settings[Keys.navigationThisMacShowAllVolumes] = newValue }
        }

        /// `navigation.network.showHiddenShares`
        public var networkShowHiddenShares: Bool {
            get { settings[Keys.navigationNetworkShowHiddenShares] }
            set { settings[Keys.navigationNetworkShowHiddenShares] = newValue }
        }

        /// `navigation.addressBar.style`
        public var addressBarStyle: AddressBarStyle {
            get { settings[Keys.navigationAddressBarStyle] }
            set { settings[Keys.navigationAddressBarStyle] = newValue }
        }

        /// `navigation.addressBar.suggestions`
        public var addressBarSuggestions: Bool {
            get { settings[Keys.navigationAddressBarSuggestions] }
            set { settings[Keys.navigationAddressBarSuggestions] = newValue }
        }

        /// `navigation.addressBar.inlineCompletion`
        public var addressBarInlineCompletion: Bool {
            get { settings[Keys.navigationAddressBarInlineCompletion] }
            set { settings[Keys.navigationAddressBarInlineCompletion] = newValue }
        }

        /// `navigation.addressBar.tabCompletion`
        public var addressBarTabCompletion: Bool {
            get { settings[Keys.navigationAddressBarTabCompletion] }
            set { settings[Keys.navigationAddressBarTabCompletion] = newValue }
        }

        /// `navigation.addressBar.networkPathStyle`
        public var addressBarNetworkPathStyle: NetworkPathStyle {
            get { settings[Keys.navigationAddressBarNetworkPathStyle] }
            set { settings[Keys.navigationAddressBarNetworkPathStyle] = newValue }
        }

        /// `navigation.addressBar.serversUnderNetwork`
        public var addressBarServersUnderNetwork: Bool {
            get { settings[Keys.navigationAddressBarServersUnderNetwork] }
            set { settings[Keys.navigationAddressBarServersUnderNetwork] = newValue }
        }

        /// `navigation.abbreviateHome`
        public var abbreviateHome: Bool {
            get { settings[Keys.navigationAbbreviateHome] }
            set { settings[Keys.navigationAbbreviateHome] = newValue }
        }

        /// `navigation.home.frequentFolderLimit`
        public var homeFrequentFolderLimit: Int {
            get { settings[Keys.navigationHomeFrequentFolderLimit] }
            set { settings[Keys.navigationHomeFrequentFolderLimit] = newValue }
        }

        /// `navigation.home.recentFileLimit`
        public var homeRecentFileLimit: Int {
            get { settings[Keys.navigationHomeRecentFileLimit] }
            set { settings[Keys.navigationHomeRecentFileLimit] = newValue }
        }

        /// `navigation.home.sections`
        public var homeSections: [HomeSection] {
            get { settings[Keys.navigationHomeSections] }
            set { settings[Keys.navigationHomeSections] = newValue }
        }

        /// `navigation.home.tagFavoriteFiles`
        public var homeTagFavoriteFiles: Bool {
            get { settings[Keys.navigationHomeTagFavoriteFiles] }
            set { settings[Keys.navigationHomeTagFavoriteFiles] = newValue }
        }

        /// `navigation.gallery.collection`
        public var galleryCollection: [StoredBookmark] {
            get { settings[Keys.navigationGalleryCollection] }
            set { settings[Keys.navigationGalleryCollection] = newValue }
        }

        /// `navigation.gallery.includePhotosLibrary`
        public var galleryIncludePhotosLibrary: Bool {
            get { settings[Keys.navigationGalleryIncludePhotosLibrary] }
            set { settings[Keys.navigationGalleryIncludePhotosLibrary] = newValue }
        }

        /// `navigation.gallery.playVideosOnHover`
        public var galleryPlayVideosOnHover: Bool {
            get { settings[Keys.navigationGalleryPlayVideosOnHover] }
            set { settings[Keys.navigationGalleryPlayVideosOnHover] = newValue }
        }
    }

    /// The `files.*` settings as typed properties.
    public struct Files: Sendable {
        /// The settings this view reads and writes.
        public var settings: AppSettings

        /// `files.parallelJobsPerVolume`
        public var parallelJobsPerVolume: Int {
            get { settings[Keys.filesParallelJobsPerVolume] }
            set { settings[Keys.filesParallelJobsPerVolume] = newValue }
        }

        /// `files.copiesGetNewCreationDate`
        public var copiesGetNewCreationDate: Bool {
            get { settings[Keys.filesCopiesGetNewCreationDate] }
            set { settings[Keys.filesCopiesGetNewCreationDate] = newValue }
        }

        /// `files.avoidAppleDoubleFiles`
        public var avoidAppleDoubleFiles: Bool {
            get { settings[Keys.filesAvoidAppleDoubleFiles] }
            set { settings[Keys.filesAvoidAppleDoubleFiles] = newValue }
        }

        /// `files.windowsInvalidCharacters`
        public var windowsInvalidCharacters: WindowsInvalidCharacters {
            get { settings[Keys.filesWindowsInvalidCharacters] }
            set { settings[Keys.filesWindowsInvalidCharacters] = newValue }
        }

        /// `files.confirmOpeningMoreThan`
        public var confirmOpeningMoreThan: Int {
            get { settings[Keys.filesConfirmOpeningMoreThan] }
            set { settings[Keys.filesConfirmOpeningMoreThan] = newValue }
        }

        /// `files.warnBeforeDropBox`
        public var warnBeforeDropBox: Bool {
            get { settings[Keys.filesWarnBeforeDropBox] }
            set { settings[Keys.filesWarnBeforeDropBox] = newValue }
        }

        /// `files.confirmTrash`
        public var confirmTrash: Bool {
            get { settings[Keys.filesConfirmTrash] }
            set { settings[Keys.filesConfirmTrash] = newValue }
        }

        /// `files.trash.removeImmediately`
        public var trashRemoveImmediately: [String: Bool] {
            get { settings[Keys.filesTrashRemoveImmediately] }
            set { settings[Keys.filesTrashRemoveImmediately] = newValue }
        }

        /// `files.trash.removableDrives`
        public var trashRemovableDrives: RemovableDriveDeletion {
            get { settings[Keys.filesTrashRemovableDrives] }
            set { settings[Keys.filesTrashRemovableDrives] = newValue }
        }

        /// `files.trash.ejectWithItems`
        public var trashEjectWithItems: EjectWithTrashItems {
            get { settings[Keys.filesTrashEjectWithItems] }
            set { settings[Keys.filesTrashEjectWithItems] = newValue }
        }

        /// `files.trash.showDisconnectedDriveNote`
        public var trashShowDisconnectedDriveNote: Bool {
            get { settings[Keys.filesTrashShowDisconnectedDriveNote] }
            set { settings[Keys.filesTrashShowDisconnectedDriveNote] = newValue }
        }

        /// `files.trash.showOtherComputersItems`
        public var trashShowOtherComputersItems: Bool {
            get { settings[Keys.filesTrashShowOtherComputersItems] }
            set { settings[Keys.filesTrashShowOtherComputersItems] = newValue }
        }

        /// `files.trash.maxSizeGB`
        public var trashMaxSizeGB: Int? {
            get { settings[Keys.filesTrashMaxSizeGB] }
            set { settings[Keys.filesTrashMaxSizeGB] = newValue }
        }

        /// `files.trash.doubleClick`
        public var trashDoubleClick: TrashDoubleClick {
            get { settings[Keys.filesTrashDoubleClick] }
            set { settings[Keys.filesTrashDoubleClick] = newValue }
        }

        /// `files.iCloud.warnBeforeRemoving`
        public var iCloudWarnBeforeRemoving: Bool {
            get { settings[Keys.filesICloudWarnBeforeRemoving] }
            set { settings[Keys.filesICloudWarnBeforeRemoving] = newValue }
        }

        /// `files.cloud.freeAfterUpload`
        public var cloudFreeAfterUpload: [String: CloudFreePolicy] {
            get { settings[Keys.filesCloudFreeAfterUpload] }
            set { settings[Keys.filesCloudFreeAfterUpload] = newValue }
        }

        /// `files.ejectRemovesMacHelperFiles`
        public var ejectRemovesMacHelperFiles: Bool {
            get { settings[Keys.filesEjectRemovesMacHelperFiles] }
            set { settings[Keys.filesEjectRemovesMacHelperFiles] = newValue }
        }

        /// `files.copyNaming`
        public var copyNaming: CopyNaming {
            get { settings[Keys.filesCopyNaming] }
            set { settings[Keys.filesCopyNaming] = newValue }
        }

        /// `files.aliasKind`
        public var aliasKind: AliasKind {
            get { settings[Keys.filesAliasKind] }
            set { settings[Keys.filesAliasKind] = newValue }
        }

        /// `files.warnOnExtensionChange`
        public var warnOnExtensionChange: Bool {
            get { settings[Keys.filesWarnOnExtensionChange] }
            set { settings[Keys.filesWarnOnExtensionChange] = newValue }
        }

        /// `files.avoidDoubleExtension`
        public var avoidDoubleExtension: Bool {
            get { settings[Keys.filesAvoidDoubleExtension] }
            set { settings[Keys.filesAvoidDoubleExtension] = newValue }
        }

        /// `files.windowsNameRulesEverywhere`
        public var windowsNameRulesEverywhere: Bool {
            get { settings[Keys.filesWindowsNameRulesEverywhere] }
            set { settings[Keys.filesWindowsNameRulesEverywhere] = newValue }
        }

        /// `files.internetShortcutFormat`
        public var internetShortcutFormat: InternetShortcutFormat {
            get { settings[Keys.filesInternetShortcutFormat] }
            set { settings[Keys.filesInternetShortcutFormat] = newValue }
        }

        /// `files.copyAsPath.format`
        public var copyAsPathFormat: CopyAsPathFormat {
            get { settings[Keys.filesCopyAsPathFormat] }
            set { settings[Keys.filesCopyAsPathFormat] = newValue }
        }

        /// `files.copyAsPath.abbreviateHome`
        public var copyAsPathAbbreviateHome: Bool {
            get { settings[Keys.filesCopyAsPathAbbreviateHome] }
            set { settings[Keys.filesCopyAsPathAbbreviateHome] = newValue }
        }

        /// `files.archives.open`
        public var archivesOpen: ArchiveOpenMode {
            get { settings[Keys.filesArchivesOpen] }
            set { settings[Keys.filesArchivesOpen] = newValue }
        }

        /// `files.archives.extraExtractCommands`
        public var archivesExtraExtractCommands: Bool {
            get { settings[Keys.filesArchivesExtraExtractCommands] }
            set { settings[Keys.filesArchivesExtraExtractCommands] = newValue }
        }

        /// `files.archives.hideMacMetadata`
        public var archivesHideMacMetadata: Bool {
            get { settings[Keys.filesArchivesHideMacMetadata] }
            set { settings[Keys.filesArchivesHideMacMetadata] = newValue }
        }

        /// `files.archives.includeMacMetadata`
        public var archivesIncludeMacMetadata: Bool {
            get { settings[Keys.filesArchivesIncludeMacMetadata] }
            set { settings[Keys.filesArchivesIncludeMacMetadata] = newValue }
        }

        /// `files.archives.storeSymlinks`
        public var archivesStoreSymlinks: Bool {
            get { settings[Keys.filesArchivesStoreSymlinks] }
            set { settings[Keys.filesArchivesStoreSymlinks] = newValue }
        }

        /// `files.diskImages.open`
        public var diskImagesOpen: DiskImageOpenMode {
            get { settings[Keys.filesDiskImagesOpen] }
            set { settings[Keys.filesDiskImagesOpen] = newValue }
        }

        /// `files.diskImages.verify`
        public var diskImagesVerify: Bool {
            get { settings[Keys.filesDiskImagesVerify] }
            set { settings[Keys.filesDiskImagesVerify] = newValue }
        }

        /// `files.drag.showDropDescription`
        public var dragShowDropDescription: Bool {
            get { settings[Keys.filesDragShowDropDescription] }
            set { settings[Keys.filesDragShowDropDescription] = newValue }
        }

        /// `files.drag.springLoadedFolders`
        public var dragSpringLoadedFolders: Bool {
            get { settings[Keys.filesDragSpringLoadedFolders] }
            set { settings[Keys.filesDragSpringLoadedFolders] = newValue }
        }

        /// `files.drag.dropTray`
        public var dragDropTray: Bool {
            get { settings[Keys.filesDragDropTray] }
            set { settings[Keys.filesDragDropTray] = newValue }
        }

        /// `files.undoLevels`
        public var undoLevels: Int {
            get { settings[Keys.filesUndoLevels] }
            set { settings[Keys.filesUndoLevels] = newValue }
        }

        /// `files.contextMenu.style`
        public var contextMenuStyle: ContextMenuStyle {
            get { settings[Keys.filesContextMenuStyle] }
            set { settings[Keys.filesContextMenuStyle] = newValue }
        }

        /// `files.contextMenu.groupManageFile`
        public var contextMenuGroupManageFile: Bool {
            get { settings[Keys.filesContextMenuGroupManageFile] }
            set { settings[Keys.filesContextMenuGroupManageFile] = newValue }
        }

        /// `files.contextMenu.clipboardCommands`
        public var contextMenuClipboardCommands: ClipboardCommandsStyle {
            get { settings[Keys.filesContextMenuClipboardCommands] }
            set { settings[Keys.filesContextMenuClipboardCommands] = newValue }
        }

        /// `files.contextMenu.propertiesAtBottom`
        public var contextMenuPropertiesAtBottom: Bool {
            get { settings[Keys.filesContextMenuPropertiesAtBottom] }
            set { settings[Keys.filesContextMenuPropertiesAtBottom] = newValue }
        }

        /// `files.contextMenu.quickActions`
        public var contextMenuQuickActions: QuickActionsPlacement {
            get { settings[Keys.filesContextMenuQuickActions] }
            set { settings[Keys.filesContextMenuQuickActions] = newValue }
        }

        /// `files.contextMenu.macAdditions`
        public var contextMenuMacAdditions: Bool {
            get { settings[Keys.filesContextMenuMacAdditions] }
            set { settings[Keys.filesContextMenuMacAdditions] = newValue }
        }

        /// `files.contextMenu.hiddenCommands`
        public var contextMenuHiddenCommands: [CommandID] {
            get { settings[Keys.filesContextMenuHiddenCommands] }
            set { settings[Keys.filesContextMenuHiddenCommands] = newValue }
        }
    }

    /// The `keyboard.*` settings as typed properties.
    public struct Keyboard: Sendable {
        /// The settings this view reads and writes.
        public var settings: AppSettings

        /// `keyboard.preset`
        public var preset: KeyboardPreset {
            get { settings[Keys.keyboardPreset] }
            set { settings[Keys.keyboardPreset] = newValue }
        }

        /// `keyboard.returnKeyRenames`
        public var returnKeyRenames: Bool {
            get { settings[Keys.keyboardReturnKeyRenames] }
            set { settings[Keys.keyboardReturnKeyRenames] = newValue }
        }

        /// `keyboard.deleteKeyAction`
        public var deleteKeyAction: DeleteKeyAction {
            get { settings[Keys.keyboardDeleteKeyAction] }
            set { settings[Keys.keyboardDeleteKeyAction] = newValue }
        }

        /// `keyboard.commandYAction`
        public var commandYAction: CommandYAction {
            get { settings[Keys.keyboardCommandYAction] }
            set { settings[Keys.keyboardCommandYAction] = newValue }
        }

        /// `keyboard.optionDoubleClick`
        public var optionDoubleClick: OptionDoubleClick {
            get { settings[Keys.keyboardOptionDoubleClick] }
            set { settings[Keys.keyboardOptionDoubleClick] = newValue }
        }

        /// `keyboard.commandNineSelectsLastTab`
        public var commandNineSelectsLastTab: Bool {
            get { settings[Keys.keyboardCommandNineSelectsLastTab] }
            set { settings[Keys.keyboardCommandNineSelectsLastTab] = newValue }
        }

        /// `keyboard.avoidVoiceOverKeys`
        public var avoidVoiceOverKeys: Bool {
            get { settings[Keys.keyboardAvoidVoiceOverKeys] }
            set { settings[Keys.keyboardAvoidVoiceOverKeys] = newValue }
        }

        /// `keyboard.alwaysAskOnDrop`
        public var alwaysAskOnDrop: Bool {
            get { settings[Keys.keyboardAlwaysAskOnDrop] }
            set { settings[Keys.keyboardAlwaysAskOnDrop] = newValue }
        }

        /// `keyboard.bindingOverrides`
        public var bindingOverrides: [String: [String]] {
            get { settings[Keys.keyboardBindingOverrides] }
            set { settings[Keys.keyboardBindingOverrides] = newValue }
        }
    }

    /// The `accessibility.*` settings as typed properties.
    public struct Accessibility: Sendable {
        /// The settings this view reads and writes.
        public var settings: AppSettings

        /// `accessibility.textSize`
        public var textSize: Double? {
            get { settings[Keys.accessibilityTextSize] }
            set { settings[Keys.accessibilityTextSize] = newValue }
        }

        /// `accessibility.increaseTextContrast`
        public var increaseTextContrast: IncreaseTextContrast {
            get { settings[Keys.accessibilityIncreaseTextContrast] }
            set { settings[Keys.accessibilityIncreaseTextContrast] = newValue }
        }

        /// `accessibility.itemDescriptions`
        public var itemDescriptions: ItemDescriptions {
            get { settings[Keys.accessibilityItemDescriptions] }
            set { settings[Keys.accessibilityItemDescriptions] = newValue }
        }

        /// `accessibility.speakExtensions`
        public var speakExtensions: Bool {
            get { settings[Keys.accessibilitySpeakExtensions] }
            set { settings[Keys.accessibilitySpeakExtensions] = newValue }
        }

        /// `accessibility.announceOperations`
        public var announceOperations: Bool {
            get { settings[Keys.accessibilityAnnounceOperations] }
            set { settings[Keys.accessibilityAnnounceOperations] = newValue }
        }

        /// `accessibility.announceProgress`
        public var announceProgress: Bool {
            get { settings[Keys.accessibilityAnnounceProgress] }
            set { settings[Keys.accessibilityAnnounceProgress] = newValue }
        }

        /// `accessibility.announceFolderChanges`
        public var announceFolderChanges: Bool {
            get { settings[Keys.accessibilityAnnounceFolderChanges] }
            set { settings[Keys.accessibilityAnnounceFolderChanges] = newValue }
        }

        /// `accessibility.announceSearchResults`
        public var announceSearchResults: Bool {
            get { settings[Keys.accessibilityAnnounceSearchResults] }
            set { settings[Keys.accessibilityAnnounceSearchResults] = newValue }
        }

        /// `accessibility.announceSelection`
        public var announceSelection: Bool {
            get { settings[Keys.accessibilityAnnounceSelection] }
            set { settings[Keys.accessibilityAnnounceSelection] = newValue }
        }

        /// `accessibility.announceForOtherScreenReaders`
        public var announceForOtherScreenReaders: Bool {
            get { settings[Keys.accessibilityAnnounceForOtherScreenReaders] }
            set { settings[Keys.accessibilityAnnounceForOtherScreenReaders] = newValue }
        }

        /// `accessibility.infoTipsForKeyboardFocus`
        public var infoTipsForKeyboardFocus: Bool {
            get { settings[Keys.accessibilityInfoTipsForKeyboardFocus] }
            set { settings[Keys.accessibilityInfoTipsForKeyboardFocus] = newValue }
        }

        /// `accessibility.typeAheadDelay`
        public var typeAheadDelay: Double {
            get { settings[Keys.accessibilityTypeAheadDelay] }
            set { settings[Keys.accessibilityTypeAheadDelay] = newValue }
        }

        /// `accessibility.renameByClickingName`
        public var renameByClickingName: Bool {
            get { settings[Keys.accessibilityRenameByClickingName] }
            set { settings[Keys.accessibilityRenameByClickingName] = newValue }
        }

        /// `accessibility.springLoading`
        public var springLoading: SpringLoading {
            get { settings[Keys.accessibilitySpringLoading] }
            set { settings[Keys.accessibilitySpringLoading] = newValue }
        }

        /// `accessibility.dragLabelSize`
        public var dragLabelSize: DragLabelSize {
            get { settings[Keys.accessibilityDragLabelSize] }
            set { settings[Keys.accessibilityDragLabelSize] = newValue }
        }

        /// `accessibility.reduceMotion`
        public var reduceMotion: ReduceMotion {
            get { settings[Keys.accessibilityReduceMotion] }
            set { settings[Keys.accessibilityReduceMotion] = newValue }
        }
    }

    /// The `integrations.*` settings as typed properties.
    public struct Integrations: Sendable {
        /// The settings this view reads and writes.
        public var settings: AppSettings

        /// `integrations.terminalApp`
        public var terminalApp: String {
            get { settings[Keys.integrationsTerminalApp] }
            set { settings[Keys.integrationsTerminalApp] = newValue }
        }

        /// `integrations.editors`
        public var editors: [String: String] {
            get { settings[Keys.integrationsEditors] }
            set { settings[Keys.integrationsEditors] = newValue }
        }

        /// `integrations.diffTool`
        public var diffTool: String? {
            get { settings[Keys.integrationsDiffTool] }
            set { settings[Keys.integrationsDiffTool] = newValue }
        }

        /// `integrations.securityScannerApp`
        public var securityScannerApp: String? {
            get { settings[Keys.integrationsSecurityScannerApp] }
            set { settings[Keys.integrationsSecurityScannerApp] = newValue }
        }

        /// `integrations.screenSharingApp`
        public var screenSharingApp: ScreenSharingApp {
            get { settings[Keys.integrationsScreenSharingApp] }
            set { settings[Keys.integrationsScreenSharingApp] = newValue }
        }

        /// `integrations.git.detectRepositories`
        public var gitDetectRepositories: Bool {
            get { settings[Keys.integrationsGitDetectRepositories] }
            set { settings[Keys.integrationsGitDetectRepositories] = newValue }
        }

        /// `integrations.git.repositories`
        public var gitRepositories: [StoredBookmark] {
            get { settings[Keys.integrationsGitRepositories] }
            set { settings[Keys.integrationsGitRepositories] = newValue }
        }

        /// `integrations.git.showStatus`
        public var gitShowStatus: Bool {
            get { settings[Keys.integrationsGitShowStatus] }
            set { settings[Keys.integrationsGitShowStatus] = newValue }
        }

        /// `integrations.ai.enabled`
        public var aiEnabled: Bool {
            get { settings[Keys.integrationsAiEnabled] }
            set { settings[Keys.integrationsAiEnabled] = newValue }
        }

        /// `integrations.ai.disabledActions`
        public var aiDisabledActions: [AIActionID] {
            get { settings[Keys.integrationsAiDisabledActions] }
            set { settings[Keys.integrationsAiDisabledActions] = newValue }
        }

        /// `integrations.autoPlay.enabled`
        public var autoPlayEnabled: Bool {
            get { settings[Keys.integrationsAutoPlayEnabled] }
            set { settings[Keys.integrationsAutoPlayEnabled] = newValue }
        }

        /// `integrations.autoPlay.removableDrive`
        public var autoPlayRemovableDrive: AutoPlayRemovableDrive {
            get { settings[Keys.integrationsAutoPlayRemovableDrive] }
            set { settings[Keys.integrationsAutoPlayRemovableDrive] = newValue }
        }

        /// `integrations.autoPlay.memoryCard`
        public var autoPlayMemoryCard: AutoPlayMemoryCard {
            get { settings[Keys.integrationsAutoPlayMemoryCard] }
            set { settings[Keys.integrationsAutoPlayMemoryCard] = newValue }
        }

        /// `integrations.finder.useFinderVisibilitySettings`
        public var finderUseFinderVisibilitySettings: Bool {
            get { settings[Keys.integrationsFinderUseFinderVisibilitySettings] }
            set { settings[Keys.integrationsFinderUseFinderVisibilitySettings] = newValue }
        }

        /// `integrations.finder.addPinsToFinderSidebar`
        public var finderAddPinsToFinderSidebar: Bool {
            get { settings[Keys.integrationsFinderAddPinsToFinderSidebar] }
            set { settings[Keys.integrationsFinderAddPinsToFinderSidebar] = newValue }
        }
    }

    /// The `advanced.*` settings as typed properties.
    public struct Advanced: Sendable {
        /// The settings this view reads and writes.
        public var settings: AppSettings

        /// `advanced.viewSettingsLimit`
        public var viewSettingsLimit: Int {
            get { settings[Keys.advancedViewSettingsLimit] }
            set { settings[Keys.advancedViewSettingsLimit] = newValue }
        }

        /// `advanced.interpretDriveLetters`
        public var interpretDriveLetters: Bool {
            get { settings[Keys.advancedInterpretDriveLetters] }
            set { settings[Keys.advancedInterpretDriveLetters] = newValue }
        }

        /// `advanced.driveLetters`
        public var driveLetters: [String: String] {
            get { settings[Keys.advancedDriveLetters] }
            set { settings[Keys.advancedDriveLetters] = newValue }
        }

        /// `advanced.checkForUpdates`
        public var checkForUpdates: Bool {
            get { settings[Keys.advancedCheckForUpdates] }
            set { settings[Keys.advancedCheckForUpdates] = newValue }
        }
    }

    /// The global UI state as typed properties.
    public struct UIState: Sendable {
        /// The settings this view reads and writes.
        public var settings: AppSettings

        /// `ui.updates.asked`
        public var updatesAsked: Bool {
            get { settings[Keys.uiUpdatesAsked] }
            set { settings[Keys.uiUpdatesAsked] = newValue }
        }

        /// `ui.updates.lastCheck`
        public var updatesLastCheck: Double {
            get { settings[Keys.uiUpdatesLastCheck] }
            set { settings[Keys.uiUpdatesLastCheck] = newValue }
        }

        /// `ui.updates.remindAfter`
        public var updatesRemindAfter: Double {
            get { settings[Keys.uiUpdatesRemindAfter] }
            set { settings[Keys.uiUpdatesRemindAfter] = newValue }
        }

        /// `ui.updates.skippedVersion`
        public var updatesSkippedVersion: String? {
            get { settings[Keys.uiUpdatesSkippedVersion] }
            set { settings[Keys.uiUpdatesSkippedVersion] = newValue }
        }

        /// `ui.navigationPane.visible`
        public var navigationPaneVisible: Bool {
            get { settings[Keys.uiNavigationPaneVisible] }
            set { settings[Keys.uiNavigationPaneVisible] = newValue }
        }

        /// `ui.navigationPane.width`
        public var navigationPaneWidth: Double {
            get { settings[Keys.uiNavigationPaneWidth] }
            set { settings[Keys.uiNavigationPaneWidth] = newValue }
        }

        /// `ui.navigationPane.expandedSections`
        public var navigationPaneExpandedSections: [String: Bool] {
            get { settings[Keys.uiNavigationPaneExpandedSections] }
            set { settings[Keys.uiNavigationPaneExpandedSections] = newValue }
        }

        /// `ui.rightPane`
        public var rightPane: RightPane {
            get { settings[Keys.uiRightPane] }
            set { settings[Keys.uiRightPane] = newValue }
        }

        /// `ui.detailsPane.width`
        public var detailsPaneWidth: Double {
            get { settings[Keys.uiDetailsPaneWidth] }
            set { settings[Keys.uiDetailsPaneWidth] = newValue }
        }

        /// `ui.previewPane.width`
        public var previewPaneWidth: Double {
            get { settings[Keys.uiPreviewPaneWidth] }
            set { settings[Keys.uiPreviewPaneWidth] = newValue }
        }

        /// `ui.commandBar.visible`
        public var commandBarVisible: Bool {
            get { settings[Keys.uiCommandBarVisible] }
            set { settings[Keys.uiCommandBarVisible] = newValue }
        }

        /// `ui.commandBar.items`
        public var commandBarItems: [CommandID] {
            get { settings[Keys.uiCommandBarItems] }
            set { settings[Keys.uiCommandBarItems] = newValue }
        }

        /// `ui.searchField.width`
        public var searchFieldWidth: Double {
            get { settings[Keys.uiSearchFieldWidth] }
            set { settings[Keys.uiSearchFieldWidth] = newValue }
        }

        /// `ui.search.previousScope`
        public var searchPreviousScope: PreviousSearchScope? {
            get { settings[Keys.uiSearchPreviousScope] }
            set { settings[Keys.uiSearchPreviousScope] = newValue }
        }

        /// `ui.comparison.ignoresWhitespace`
        public var comparisonIgnoresWhitespace: Bool {
            get { settings[Keys.uiComparisonIgnoresWhitespace] }
            set { settings[Keys.uiComparisonIgnoresWhitespace] = newValue }
        }

        /// `ui.comparison.ignoresCase`
        public var comparisonIgnoresCase: Bool {
            get { settings[Keys.uiComparisonIgnoresCase] }
            set { settings[Keys.uiComparisonIgnoresCase] = newValue }
        }

        /// `ui.comparison.ignoresLineEndings`
        public var comparisonIgnoresLineEndings: Bool {
            get { settings[Keys.uiComparisonIgnoresLineEndings] }
            set { settings[Keys.uiComparisonIgnoresLineEndings] = newValue }
        }

        /// `ui.comparison.includesHiddenItems`
        public var comparisonIncludesHiddenItems: Bool {
            get { settings[Keys.uiComparisonIncludesHiddenItems] }
            set { settings[Keys.uiComparisonIncludesHiddenItems] = newValue }
        }

        /// `ui.home.expandedSections`
        public var homeExpandedSections: [String: Bool] {
            get { settings[Keys.uiHomeExpandedSections] }
            set { settings[Keys.uiHomeExpandedSections] = newValue }
        }

        /// `ui.gallery.thumbnailSize`
        public var galleryThumbnailSize: Double {
            get { settings[Keys.uiGalleryThumbnailSize] }
            set { settings[Keys.uiGalleryThumbnailSize] = newValue }
        }

        /// `ui.gallery.sort`
        public var gallerySort: GallerySort {
            get { settings[Keys.uiGallerySort] }
            set { settings[Keys.uiGallerySort] = newValue }
        }

        /// `ui.viewOptionsPanel.open`
        public var viewOptionsPanelOpen: Bool {
            get { settings[Keys.uiViewOptionsPanelOpen] }
            set { settings[Keys.uiViewOptionsPanelOpen] = newValue }
        }

        /// `ui.fileOperations.showMoreDetails`
        public var fileOperationsShowMoreDetails: Bool {
            get { settings[Keys.uiFileOperationsShowMoreDetails] }
            set { settings[Keys.uiFileOperationsShowMoreDetails] = newValue }
        }

        /// `ui.settingsWindow.selectedTab`
        public var settingsWindowSelectedTab: SettingsTab {
            get { settings[Keys.uiSettingsWindowSelectedTab] }
            set { settings[Keys.uiSettingsWindowSelectedTab] = newValue }
        }

        /// `ui.createArchive.lastOptions`
        public var createArchiveLastOptions: CreateArchiveOptions {
            get { settings[Keys.uiCreateArchiveLastOptions] }
            set { settings[Keys.uiCreateArchiveLastOptions] = newValue }
        }

        /// `ui.extractArchive.showWhenComplete`
        public var extractArchiveShowWhenComplete: Bool {
            get { settings[Keys.uiExtractArchiveShowWhenComplete] }
            set { settings[Keys.uiExtractArchiveShowWhenComplete] = newValue }
        }

        /// `ui.batchRename.lastRules`
        public var batchRenameLastRules: [SettingValue] {
            get { settings[Keys.uiBatchRenameLastRules] }
            set { settings[Keys.uiBatchRenameLastRules] = newValue }
        }

        /// `ui.onboarding.completedSteps`
        public var onboardingCompletedSteps: [String] {
            get { settings[Keys.uiOnboardingCompletedSteps] }
            set { settings[Keys.uiOnboardingCompletedSteps] = newValue }
        }

        /// `ui.dismissedTips`
        public var dismissedTips: [String] {
            get { settings[Keys.uiDismissedTips] }
            set { settings[Keys.uiDismissedTips] = newValue }
        }
    }

}
