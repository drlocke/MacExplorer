// Generated from docs/plan/appendix-b-settings.md §B.2 and §B.3.1: one descriptor per row, in
// appendix order (§B.5.2). Types, ranges, units, Restore Defaults (`†`) and feature IDs are
// taken from the table; defaults come from `AppSettings.Keys`.

/// The settings catalog: every row of Appendix B §B.2 and §B.3.1.
enum SettingsCatalog {
    static let descriptors: [SettingDescriptor] = [
        SettingDescriptor(
            key: Keys.generalStartLocation.name,
            valueType: .enumeration(AppSettings.StartLocation.storedValues),
            defaultValue: Keys.generalStartLocation.defaultValue.settingValue,
            featureIDs: ["VIEW-090", "NAV-120", "TAB-035", "PANE-056", "CMD-379"]
        ),
        SettingDescriptor(
            key: Keys.generalStartLocationFolder.name,
            valueType: .optional(.record(.bookmark)),
            defaultValue: Keys.generalStartLocationFolder.defaultValue.settingValue,
            featureIDs: ["NAV-120", "TAB-035"]
        ),
        SettingDescriptor(
            key: Keys.generalNewWindowOpens.name,
            valueType: .enumeration(AppSettings.NewWindowOpens.storedValues),
            defaultValue: Keys.generalNewWindowOpens.defaultValue.settingValue,
            featureIDs: ["NAV-121", "TAB-030"]
        ),
        SettingDescriptor(
            key: Keys.generalNewTabOpens.name,
            valueType: .enumeration(AppSettings.NewTabOpens.storedValues),
            defaultValue: Keys.generalNewTabOpens.defaultValue.settingValue,
            featureIDs: ["NAV-121", "TAB-002"]
        ),
        SettingDescriptor(
            key: Keys.generalBrowseFolders.name,
            valueType: .enumeration(AppSettings.BrowseFolders.storedValues),
            defaultValue: Keys.generalBrowseFolders.defaultValue.settingValue,
            featureIDs: ["VIEW-091", "NAV-102", "TAB-033", "TAB-032"]
        ),
        SettingDescriptor(
            key: Keys.generalOpenExternalFoldersInNewTab.name,
            valueType: .bool,
            defaultValue: Keys.generalOpenExternalFoldersInNewTab.defaultValue.settingValue,
            featureIDs: ["TAB-034", "TABS-G8", "DEV-191", "NAV-123"]
        ),
        SettingDescriptor(
            key: Keys.generalReuseTabShowingFolder.name,
            valueType: .bool,
            defaultValue: Keys.generalReuseTabShowingFolder.defaultValue.settingValue,
            featureIDs: ["TAB-034"]
        ),
        SettingDescriptor(
            key: Keys.generalClickItems.name,
            valueType: .enumeration(AppSettings.ClickItems.storedValues),
            defaultValue: Keys.generalClickItems.defaultValue.settingValue,
            featureIDs: ["VIEW-092", "NAV-102", "VIEW-143"]
        ),
        SettingDescriptor(
            key: Keys.generalSingleClickUnderline.name,
            valueType: .enumeration(AppSettings.SingleClickUnderline.storedValues),
            defaultValue: Keys.generalSingleClickUnderline.defaultValue.settingValue,
            featureIDs: ["VIEW-092"]
        ),
        SettingDescriptor(
            key: Keys.generalTabsAlwaysShowTabBar.name,
            valueType: .bool,
            defaultValue: Keys.generalTabsAlwaysShowTabBar.defaultValue.settingValue,
            featureIDs: ["TAB-001"]
        ),
        SettingDescriptor(
            key: Keys.generalTabsNewTabPosition.name,
            valueType: .enumeration(AppSettings.NewTabPosition.storedValues),
            defaultValue: Keys.generalTabsNewTabPosition.defaultValue.settingValue,
            featureIDs: ["TAB-003"]
        ),
        SettingDescriptor(
            key: Keys.generalTabsOpenInBackground.name,
            valueType: .bool,
            defaultValue: Keys.generalTabsOpenInBackground.defaultValue.settingValue,
            featureIDs: ["TAB-003", "TAB-028", "NAV-016"]
        ),
        SettingDescriptor(
            key: Keys.generalTabsShowParentFolderForSameNames.name,
            valueType: .bool,
            defaultValue: Keys.generalTabsShowParentFolderForSameNames.defaultValue.settingValue,
            featureIDs: ["TABS-G17", "TABS-G18"]
        ),
        SettingDescriptor(
            key: Keys.generalTabsConfirmClosingMultipleTabs.name,
            valueType: .bool,
            defaultValue: Keys.generalTabsConfirmClosingMultipleTabs.defaultValue.settingValue,
            featureIDs: ["CMD-045"]
        ),
        SettingDescriptor(
            key: "general.openAtLogin",
            valueType: .system,
            defaultValue: .bool(false),
            featureIDs: ["DEV-196", "TAB-071"]
        ),
        SettingDescriptor(
            key: Keys.generalKeepRunningWithoutWindows.name,
            valueType: .bool,
            defaultValue: Keys.generalKeepRunningWithoutWindows.defaultValue.settingValue,
            featureIDs: ["DEV-196", "TAB-005", "TAB-059"]
        ),
        SettingDescriptor(
            key: Keys.generalReopenWindows.name,
            valueType: .enumeration(AppSettings.ReopenWindows.storedValues),
            defaultValue: Keys.generalReopenWindows.defaultValue.settingValue,
            featureIDs: ["VIEW-112", "NAV-124", "TAB-070", "TAB-071", "TABS-G14"]
        ),
        SettingDescriptor(
            key: Keys.generalRestoreTabHistory.name,
            valueType: .bool,
            defaultValue: Keys.generalRestoreTabHistory.defaultValue.settingValue,
            featureIDs: ["TAB-070", "NAV-083"]
        ),
        SettingDescriptor(
            key: Keys.generalOfferReopenAfterCrash.name,
            valueType: .bool,
            defaultValue: Keys.generalOfferReopenAfterCrash.defaultValue.settingValue,
            featureIDs: ["TAB-072"]
        ),
        SettingDescriptor(
            key: Keys.generalGlobalShortcutOpenWindow.name,
            valueType: .optional(.record(.globalShortcut)),
            defaultValue: Keys.generalGlobalShortcutOpenWindow.defaultValue.settingValue,
            featureIDs: ["NAV-122", "TAB-031", "DEV-197", "CMD-430", "MENUS-G18"]
        ),
        SettingDescriptor(
            key: Keys.generalGlobalShortcutOpens.name,
            valueType: .enumeration(AppSettings.GlobalShortcutAction.storedValues),
            defaultValue: Keys.generalGlobalShortcutOpens.defaultValue.settingValue,
            featureIDs: ["TAB-031", "NAV-122"]
        ),
        SettingDescriptor(
            key: Keys.generalGlobalShortcutSearch.name,
            valueType: .optional(.record(.globalShortcut)),
            defaultValue: Keys.generalGlobalShortcutSearch.defaultValue.settingValue,
            featureIDs: ["SRCH-093", "MENUS-G18"]
        ),
        SettingDescriptor(
            key: Keys.generalWindowsRememberPositionsPerDisplayArrangement.name,
            valueType: .bool,
            defaultValue: Keys.generalWindowsRememberPositionsPerDisplayArrangement.defaultValue.settingValue,
            featureIDs: ["TABS-G3", "TAB-053"]
        ),
        SettingDescriptor(
            key: Keys.generalWindowsMoveBackOnReconnect.name,
            valueType: .bool,
            defaultValue: Keys.generalWindowsMoveBackOnReconnect.defaultValue.settingValue,
            featureIDs: ["TABS-G5"]
        ),
        SettingDescriptor(
            key: Keys.generalWindowsMinimizeOnDisconnect.name,
            valueType: .bool,
            defaultValue: Keys.generalWindowsMinimizeOnDisconnect.defaultValue.settingValue,
            featureIDs: ["TABS-G6"]
        ),
        SettingDescriptor(
            key: Keys.generalWindowsAlwaysShowToolbarInFullScreen.name,
            valueType: .bool,
            defaultValue: Keys.generalWindowsAlwaysShowToolbarInFullScreen.defaultValue.settingValue,
            featureIDs: ["TAB-055"]
        ),
        SettingDescriptor(
            key: Keys.generalNotificationsOperationsFinished.name,
            valueType: .bool,
            defaultValue: Keys.generalNotificationsOperationsFinished.defaultValue.settingValue,
            featureIDs: ["OPS-050"]
        ),
        SettingDescriptor(
            key: Keys.generalNotificationsDriveCanBeRemoved.name,
            valueType: .bool,
            defaultValue: Keys.generalNotificationsDriveCanBeRemoved.defaultValue.settingValue,
            featureIDs: ["DEV-014"]
        ),
        SettingDescriptor(
            key: Keys.generalNotificationsNetworkDrivesNotReconnected.name,
            valueType: .bool,
            defaultValue: Keys.generalNotificationsNetworkDrivesNotReconnected.defaultValue.settingValue,
            featureIDs: ["DEV-045", "DEV-052"]
        ),
        SettingDescriptor(
            key: Keys.generalSoundsTrash.name,
            valueType: .bool,
            defaultValue: Keys.generalSoundsTrash.defaultValue.settingValue,
            featureIDs: ["OPS-050", "OPS-082"]
        ),
        SettingDescriptor(
            key: Keys.generalSoundsNavigationClick.name,
            valueType: .bool,
            defaultValue: Keys.generalSoundsNavigationClick.defaultValue.settingValue,
            featureIDs: ["NAV-G030"]
        ),
        SettingDescriptor(
            key: Keys.generalSoundsNavigationClickSound.name,
            valueType: .string(.soundIdentifier),
            defaultValue: Keys.generalSoundsNavigationClickSound.defaultValue.settingValue,
            featureIDs: ["NAV-G030"]
        ),
        SettingDescriptor(
            key: Keys.viewRememberFolderViews.name,
            valueType: .bool,
            defaultValue: Keys.viewRememberFolderViews.defaultValue.settingValue,
            featureIDs: ["VIEW-070", "VIEW-076"]
        ),
        SettingDescriptor(
            key: Keys.viewAutoDetectFolderType.name,
            valueType: .bool,
            defaultValue: Keys.viewAutoDetectFolderType.defaultValue.settingValue,
            featureIDs: ["VIEW-072", "VIEWS-G273"]
        ),
        SettingDescriptor(
            key: Keys.viewAlwaysShowIcons.name,
            valueType: .bool,
            defaultValue: Keys.viewAlwaysShowIcons.defaultValue.settingValue,
            featureIDs: ["VIEW-100", "VIEWS-G243"]
        ),
        SettingDescriptor(
            key: Keys.viewCompactView.name,
            valueType: .bool,
            defaultValue: Keys.viewCompactView.defaultValue.settingValue,
            featureIDs: ["VIEW-012", "VIEW-102", "TAB-056", "CMD-133"]
        ),
        SettingDescriptor(
            key: Keys.viewFileIconOnThumbnails.name,
            valueType: .bool,
            defaultValue: Keys.viewFileIconOnThumbnails.defaultValue.settingValue,
            featureIDs: ["VIEW-103"]
        ),
        SettingDescriptor(
            key: Keys.viewFolderTipSize.name,
            valueType: .bool,
            defaultValue: Keys.viewFolderTipSize.defaultValue.settingValue,
            featureIDs: ["VIEW-104", "VIEW-171", "PANE-105"]
        ),
        SettingDescriptor(
            key: Keys.viewFullPathInTitle.name,
            valueType: .bool,
            defaultValue: Keys.viewFullPathInTitle.defaultValue.settingValue,
            featureIDs: ["VIEW-105", "NAV-110", "TAB-019", "TAB-049"]
        ),
        SettingDescriptor(
            key: Keys.viewWindowPreloading.name,
            valueType: .bool,
            defaultValue: Keys.viewWindowPreloading.defaultValue.settingValue,
            featureIDs: ["VIEWS-G220", "VIEWS-G221"]
        ),
        SettingDescriptor(
            key: Keys.viewShowHiddenItems.name,
            valueType: .bool,
            defaultValue: Keys.viewShowHiddenItems.defaultValue.settingValue,
            featureIDs: ["VIEW-085", "VIEW-106", "VIEW-140", "SRCH-031", "CMD-130"]
        ),
        SettingDescriptor(
            key: Keys.viewHideEmptyDrives.name,
            valueType: .bool,
            defaultValue: Keys.viewHideEmptyDrives.defaultValue.settingValue,
            featureIDs: ["VIEW-107", "DEV-005"]
        ),
        SettingDescriptor(
            key: Keys.viewShowFileNameExtensions.name,
            valueType: .bool,
            defaultValue: Keys.viewShowFileNameExtensions.defaultValue.settingValue,
            featureIDs: ["VIEW-084", "VIEW-108", "OPS-092", "CMD-129"]
        ),
        SettingDescriptor(
            key: Keys.viewHideFolderMergeConflicts.name,
            valueType: .bool,
            defaultValue: Keys.viewHideFolderMergeConflicts.defaultValue.settingValue,
            featureIDs: ["VIEW-109", "OPS-062"]
        ),
        SettingDescriptor(
            key: Keys.viewHideProtectedSystemFiles.name,
            valueType: .bool,
            defaultValue: Keys.viewHideProtectedSystemFiles.defaultValue.settingValue,
            featureIDs: ["VIEW-110", "DEV-121"]
        ),
        SettingDescriptor(
            key: Keys.viewShowDeviceIdentifiers.name,
            valueType: .bool,
            defaultValue: Keys.viewShowDeviceIdentifiers.defaultValue.settingValue,
            featureIDs: ["VIEW-113", "PANE-007"]
        ),
        SettingDescriptor(
            key: Keys.viewColorCompressedEncrypted.name,
            valueType: .bool,
            defaultValue: Keys.viewColorCompressedEncrypted.defaultValue.settingValue,
            featureIDs: ["VIEW-114", "DEV-166"]
        ),
        SettingDescriptor(
            key: Keys.viewShowInfoTips.name,
            valueType: .bool,
            defaultValue: Keys.viewShowInfoTips.defaultValue.settingValue,
            featureIDs: ["VIEW-115", "VIEW-170", "PANE-105"]
        ),
        SettingDescriptor(
            key: Keys.viewShowRichPreviews.name,
            valueType: .bool,
            defaultValue: Keys.viewShowRichPreviews.defaultValue.settingValue,
            featureIDs: ["VIEW-116", "PANE-096"]
        ),
        SettingDescriptor(
            key: Keys.viewShowStatusBar.name,
            valueType: .bool,
            defaultValue: Keys.viewShowStatusBar.defaultValue.settingValue,
            featureIDs: ["VIEW-117", "VIEW-087", "PANE-100"]
        ),
        SettingDescriptor(
            key: Keys.viewItemCheckBoxes.name,
            valueType: .bool,
            defaultValue: Keys.viewItemCheckBoxes.defaultValue.settingValue,
            featureIDs: ["VIEW-083", "VIEW-119", "VIEW-191", "OPS-115"]
        ),
        SettingDescriptor(
            key: Keys.viewTypingInList.name,
            valueType: .enumeration(AppSettings.TypingInList.storedValues),
            defaultValue: Keys.viewTypingInList.defaultValue.settingValue,
            featureIDs: ["VIEW-121", "VIEW-187", "SRCH-006", "NAV-093", "CMD-363"]
        ),
        SettingDescriptor(
            key: Keys.viewKeepFoldersOnTop.name,
            valueType: .bool,
            defaultValue: Keys.viewKeepFoldersOnTop.defaultValue.settingValue,
            featureIDs: ["VIEW-044", "VIEW-042"]
        ),
        SettingDescriptor(
            key: Keys.viewNaturalSort.name,
            valueType: .bool,
            defaultValue: Keys.viewNaturalSort.defaultValue.settingValue,
            featureIDs: ["VIEW-043", "VIEW-047"]
        ),
        SettingDescriptor(
            key: Keys.viewSizeUnits.name,
            valueType: .enumeration(AppSettings.SizeUnits.storedValues),
            defaultValue: Keys.viewSizeUnits.defaultValue.settingValue,
            featureIDs: ["VIEW-027", "VIEW-055", "VIEW-017", "PANE-102", "PANE-165"]
        ),
        SettingDescriptor(
            key: Keys.viewSizeColumnFormat.name,
            valueType: .enumeration(AppSettings.SizeColumnFormat.storedValues),
            defaultValue: Keys.viewSizeColumnFormat.defaultValue.settingValue,
            featureIDs: ["VIEW-027"]
        ),
        SettingDescriptor(
            key: Keys.viewDateFormat.name,
            valueType: .enumeration(AppSettings.DateFormat.storedValues),
            defaultValue: Keys.viewDateFormat.defaultValue.settingValue,
            featureIDs: ["VIEW-027", "VIEWS-G247"]
        ),
        SettingDescriptor(
            key: Keys.viewCalculateFolderSizes.name,
            valueType: .bool,
            defaultValue: Keys.viewCalculateFolderSizes.defaultValue.settingValue,
            featureIDs: ["VIEW-029", "VIEWS-G252"]
        ),
        SettingDescriptor(
            key: Keys.viewTruncateInMiddle.name,
            valueType: .bool,
            defaultValue: Keys.viewTruncateInMiddle.defaultValue.settingValue,
            featureIDs: ["VIEW-014"]
        ),
        SettingDescriptor(
            key: Keys.viewHighlightOnHover.name,
            valueType: .bool,
            defaultValue: Keys.viewHighlightOnHover.defaultValue.settingValue,
            featureIDs: ["VIEW-143"]
        ),
        SettingDescriptor(
            key: Keys.viewDetailsDisclosureTriangles.name,
            valueType: .bool,
            defaultValue: Keys.viewDetailsDisclosureTriangles.defaultValue.settingValue,
            featureIDs: ["VIEWS-G230", "VIEWS-G231", "VIEWS-G232"]
        ),
        SettingDescriptor(
            key: Keys.viewDetailsRememberExpandedFolders.name,
            valueType: .bool,
            defaultValue: Keys.viewDetailsRememberExpandedFolders.defaultValue.settingValue,
            featureIDs: ["VIEWS-G237"]
        ),
        SettingDescriptor(
            key: Keys.viewDetailsAlternatingRows.name,
            valueType: .bool,
            defaultValue: Keys.viewDetailsAlternatingRows.defaultValue.settingValue,
            featureIDs: ["VIEW-007"]
        ),
        SettingDescriptor(
            key: Keys.viewDetailsFitColumnsToWindow.name,
            valueType: .bool,
            defaultValue: Keys.viewDetailsFitColumnsToWindow.defaultValue.settingValue,
            featureIDs: ["VIEW-025"]
        ),
        SettingDescriptor(
            key: Keys.viewDetailsFillEmptySpace.name,
            valueType: .bool,
            defaultValue: Keys.viewDetailsFillEmptySpace.defaultValue.settingValue,
            featureIDs: ["VIEW-025"]
        ),
        SettingDescriptor(
            key: Keys.viewDetailsFillWeights.name,
            valueType: .dictionary(keys: .strings(.propertyKey), values: .integer(AppSettings.detailsFillWeightRange)),
            defaultValue: Keys.viewDetailsFillWeights.defaultValue.settingValue,
            featureIDs: ["VIEW-025"]
        ),
        SettingDescriptor(
            key: Keys.viewIconsFolderContentPreviews.name,
            valueType: .bool,
            defaultValue: Keys.viewIconsFolderContentPreviews.defaultValue.settingValue,
            featureIDs: ["VIEW-155", "PANE-041"]
        ),
        SettingDescriptor(
            key: Keys.viewIconsTagDots.name,
            valueType: .bool,
            defaultValue: Keys.viewIconsTagDots.defaultValue.settingValue,
            featureIDs: ["VIEW-210"]
        ),
        SettingDescriptor(
            key: Keys.viewIconsQuarantineBadge.name,
            valueType: .bool,
            defaultValue: Keys.viewIconsQuarantineBadge.defaultValue.settingValue,
            featureIDs: ["VIEW-164"]
        ),
        SettingDescriptor(
            key: Keys.viewIconsBrokenAliasBadge.name,
            valueType: .bool,
            defaultValue: Keys.viewIconsBrokenAliasBadge.defaultValue.settingValue,
            featureIDs: ["VIEW-164", "DEV-178"]
        ),
        SettingDescriptor(
            key: Keys.viewIconsVideoDurationBadge.name,
            valueType: .bool,
            defaultValue: Keys.viewIconsVideoDurationBadge.defaultValue.settingValue,
            featureIDs: ["VIEW-152", "PANE-063"]
        ),
        SettingDescriptor(
            key: Keys.viewStatusBarFreeSpace.name,
            valueType: .bool,
            defaultValue: Keys.viewStatusBarFreeSpace.defaultValue.settingValue,
            featureIDs: ["VIEW-087", "PANE-104"]
        ),
        SettingDescriptor(
            key: Keys.viewStatusBarIconSizeSlider.name,
            valueType: .bool,
            defaultValue: Keys.viewStatusBarIconSizeSlider.defaultValue.settingValue,
            featureIDs: ["VIEW-011", "PANE-104"]
        ),
        SettingDescriptor(
            key: Keys.viewStatusBarBackgroundActivity.name,
            valueType: .bool,
            defaultValue: Keys.viewStatusBarBackgroundActivity.defaultValue.settingValue,
            featureIDs: ["PANE-104"]
        ),
        SettingDescriptor(
            key: Keys.viewPreviewBlockDownloadedWebFiles.name,
            valueType: .bool,
            defaultValue: Keys.viewPreviewBlockDownloadedWebFiles.defaultValue.settingValue,
            featureIDs: ["PANE-095", "MAC-G010"]
        ),
        SettingDescriptor(
            key: Keys.viewPreviewMultipleSelection.name,
            valueType: .enumeration(AppSettings.PreviewMultipleSelection.storedValues),
            defaultValue: Keys.viewPreviewMultipleSelection.defaultValue.settingValue,
            featureIDs: ["PANE-097"]
        ),
        SettingDescriptor(
            key: Keys.viewPreviewFolderContents.name,
            valueType: .bool,
            defaultValue: Keys.viewPreviewFolderContents.defaultValue.settingValue,
            featureIDs: ["PANE-097"]
        ),
        SettingDescriptor(
            key: Keys.viewPreviewShowWithDetailsPane.name,
            valueType: .bool,
            defaultValue: Keys.viewPreviewShowWithDetailsPane.defaultValue.settingValue,
            featureIDs: ["PANE-069", "VIEW-081", "VIEW-082"]
        ),
        SettingDescriptor(
            key: Keys.viewQuickLookScope.name,
            valueType: .enumeration(AppSettings.QuickLookScope.storedValues),
            defaultValue: Keys.viewQuickLookScope.defaultValue.settingValue,
            featureIDs: ["MAC-G002"]
        ),
        SettingDescriptor(
            key: Keys.viewQuickLookDownloadCloudFiles.name,
            valueType: .bool,
            defaultValue: Keys.viewQuickLookDownloadCloudFiles.defaultValue.settingValue,
            featureIDs: ["MAC-G008", "DEV-067"]
        ),
        SettingDescriptor(
            key: Keys.viewNetworkThumbnails.name,
            valueType: .bool,
            defaultValue: Keys.viewNetworkThumbnails.defaultValue.settingValue,
            featureIDs: ["VIEW-158", "VIEWS-G273", "DEV-060"]
        ),
        SettingDescriptor(
            key: Keys.viewNetworkFolderPreviews.name,
            valueType: .bool,
            defaultValue: Keys.viewNetworkFolderPreviews.defaultValue.settingValue,
            featureIDs: ["VIEWS-G273", "VIEW-155"]
        ),
        SettingDescriptor(
            key: Keys.viewNetworkCustomIcons.name,
            valueType: .bool,
            defaultValue: Keys.viewNetworkCustomIcons.defaultValue.settingValue,
            featureIDs: ["VIEWS-G273", "VIEWS-G271"]
        ),
        SettingDescriptor(
            key: Keys.viewNetworkCountFolderItems.name,
            valueType: .bool,
            defaultValue: Keys.viewNetworkCountFolderItems.defaultValue.settingValue,
            featureIDs: ["VIEWS-G273", "VIEWS-G242"]
        ),
        SettingDescriptor(
            key: Keys.viewNetworkReadContentsForColumns.name,
            valueType: .bool,
            defaultValue: Keys.viewNetworkReadContentsForColumns.defaultValue.settingValue,
            featureIDs: ["VIEWS-G273", "VIEWS-G271"]
        ),
        SettingDescriptor(
            key: Keys.viewNetworkPreviewAutoLoadLimitMB.name,
            valueType: .integer(0...1000),
            defaultValue: Keys.viewNetworkPreviewAutoLoadLimitMB.defaultValue.settingValue,
            unit: .megabytes,
            featureIDs: ["VIEWS-G273"]
        ),
        SettingDescriptor(
            key: Keys.viewTextSizePerLayout.name,
            valueType: .dictionary(keys: .enumeration(AppSettings.LayoutFamily.storedValues), values: .integer(10...16)),
            defaultValue: Keys.viewTextSizePerLayout.defaultValue.settingValue,
            mergesWithDefault: true,
            unit: .points,
            featureIDs: ["VIEWS-G240", "VIEWS-G241"]
        ),
        SettingDescriptor(
            key: Keys.searchBypassIndex.name,
            valueType: .bool,
            defaultValue: Keys.searchBypassIndex.defaultValue.settingValue,
            featureIDs: ["VIEW-135", "SRCH-070"]
        ),
        SettingDescriptor(
            key: Keys.searchIncludeSystemFiles.name,
            valueType: .bool,
            defaultValue: Keys.searchIncludeSystemFiles.defaultValue.settingValue,
            featureIDs: ["VIEW-136", "SRCH-067", "SRCH-031"]
        ),
        SettingDescriptor(
            key: Keys.searchIncludeCompressedFiles.name,
            valueType: .bool,
            defaultValue: Keys.searchIncludeCompressedFiles.defaultValue.settingValue,
            featureIDs: ["VIEW-137", "SRCH-068", "SRCH-017"]
        ),
        SettingDescriptor(
            key: Keys.searchAlwaysSearchContents.name,
            valueType: .bool,
            defaultValue: Keys.searchAlwaysSearchContents.defaultValue.settingValue,
            featureIDs: ["VIEW-138", "SRCH-066"]
        ),
        SettingDescriptor(
            key: Keys.searchThisMacIncludesNonIndexedDrives.name,
            valueType: .bool,
            defaultValue: Keys.searchThisMacIncludesNonIndexedDrives.defaultValue.settingValue,
            featureIDs: ["SRCH-012"]
        ),
        SettingDescriptor(
            key: Keys.searchContentFileSizeLimitMB.name,
            valueType: .integer(1...10000),
            defaultValue: Keys.searchContentFileSizeLimitMB.defaultValue.settingValue,
            unit: .megabytes,
            featureIDs: ["SRCH-066", "SRCH-072"]
        ),
        SettingDescriptor(
            key: Keys.searchDefaultScope.name,
            valueType: .enumeration(AppSettings.SearchDefaultScope.storedValues),
            defaultValue: Keys.searchDefaultScope.defaultValue.settingValue,
            featureIDs: ["SEARCH-G001", "SEARCH-G002", "SEARCH-G003", "SEARCH-G006", "SRCH-010"]
        ),
        SettingDescriptor(
            key: Keys.searchThisMacPersonalFoldersOnly.name,
            valueType: .bool,
            defaultValue: Keys.searchThisMacPersonalFoldersOnly.defaultValue.settingValue,
            featureIDs: ["SRCH-101"]
        ),
        SettingDescriptor(
            key: Keys.searchTagViewsIncludeServers.name,
            valueType: .bool,
            defaultValue: Keys.searchTagViewsIncludeServers.defaultValue.settingValue,
            featureIDs: ["SEARCH-G007"]
        ),
        SettingDescriptor(
            key: Keys.searchWebSearchURL.name,
            valueType: .string(.urlTemplate),
            defaultValue: Keys.searchWebSearchURL.defaultValue.settingValue,
            featureIDs: ["SRCH-013"]
        ),
        SettingDescriptor(
            key: Keys.searchResultsWhileTyping.name,
            valueType: .bool,
            defaultValue: Keys.searchResultsWhileTyping.defaultValue.settingValue,
            featureIDs: ["SRCH-003"]
        ),
        SettingDescriptor(
            key: Keys.searchFileSuggestions.name,
            valueType: .bool,
            defaultValue: Keys.searchFileSuggestions.defaultValue.settingValue,
            featureIDs: ["SRCH-088", "SRCH-064"]
        ),
        SettingDescriptor(
            key: Keys.searchColorFilters.name,
            valueType: .bool,
            defaultValue: Keys.searchColorFilters.defaultValue.settingValue,
            featureIDs: ["SRCH-008"]
        ),
        SettingDescriptor(
            key: Keys.searchHighlightMatches.name,
            valueType: .bool,
            defaultValue: Keys.searchHighlightMatches.defaultValue.settingValue,
            featureIDs: ["SRCH-024"]
        ),
        SettingDescriptor(
            key: Keys.searchLiveResults.name,
            valueType: .bool,
            defaultValue: Keys.searchLiveResults.defaultValue.settingValue,
            featureIDs: ["SRCH-028"]
        ),
        SettingDescriptor(
            key: Keys.searchNameMatching.name,
            valueType: .enumeration(AppSettings.NameMatching.storedValues),
            defaultValue: Keys.searchNameMatching.defaultValue.settingValue,
            featureIDs: ["SRCH-034", "SRCH-039"]
        ),
        SettingDescriptor(
            key: Keys.searchFuzzyNames.name,
            valueType: .bool,
            defaultValue: Keys.searchFuzzyNames.defaultValue.settingValue,
            featureIDs: ["SRCH-038"]
        ),
        SettingDescriptor(
            key: Keys.searchDistinguishDiacritics.name,
            valueType: .bool,
            defaultValue: Keys.searchDistinguishDiacritics.defaultValue.settingValue,
            featureIDs: ["SRCH-103"]
        ),
        SettingDescriptor(
            key: Keys.searchVerifyExactPhrases.name,
            valueType: .bool,
            defaultValue: Keys.searchVerifyExactPhrases.defaultValue.settingValue,
            featureIDs: ["SRCH-037"]
        ),
        SettingDescriptor(
            key: Keys.searchContentTypes.name,
            valueType: .list(.enumeration(AppSettings.ContentExtractor.storedValues)),
            defaultValue: Keys.searchContentTypes.defaultValue.settingValue,
            featureIDs: ["SRCH-072", "SRCH-103"]
        ),
        SettingDescriptor(
            key: Keys.searchTextInImages.name,
            valueType: .bool,
            defaultValue: Keys.searchTextInImages.defaultValue.settingValue,
            featureIDs: ["SRCH-072"]
        ),
        SettingDescriptor(
            key: Keys.searchNaturalLanguage.name,
            valueType: .bool,
            defaultValue: Keys.searchNaturalLanguage.defaultValue.settingValue,
            featureIDs: ["SRCH-065", "SRCH-039"]
        ),
        SettingDescriptor(
            key: Keys.searchNonIndexedNotice.name,
            valueType: .bool,
            defaultValue: Keys.searchNonIndexedNotice.defaultValue.settingValue,
            featureIDs: ["SRCH-022"]
        ),
        SettingDescriptor(
            key: Keys.searchNameIndexEnabled.name,
            valueType: .bool,
            defaultValue: Keys.searchNameIndexEnabled.defaultValue.settingValue,
            featureIDs: ["SRCH-106"]
        ),
        SettingDescriptor(
            key: Keys.searchNameIndexLocations.name,
            valueType: .list(.record(.bookmark)),
            defaultValue: Keys.searchNameIndexLocations.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            featureIDs: ["SRCH-106"]
        ),
        SettingDescriptor(
            key: Keys.searchNameIndexAddFrequentLocations.name,
            valueType: .bool,
            defaultValue: Keys.searchNameIndexAddFrequentLocations.defaultValue.settingValue,
            featureIDs: ["SRCH-104"]
        ),
        SettingDescriptor(
            key: Keys.privacyShowRecentFiles.name,
            valueType: .bool,
            defaultValue: Keys.privacyShowRecentFiles.defaultValue.settingValue,
            featureIDs: ["VIEW-093", "PANE-046", "PANE-050"]
        ),
        SettingDescriptor(
            key: Keys.privacyShowFrequentFolders.name,
            valueType: .bool,
            defaultValue: Keys.privacyShowFrequentFolders.defaultValue.settingValue,
            featureIDs: ["VIEW-094", "PANE-042", "NAV-140", "NAV-141", "NAV-142"]
        ),
        SettingDescriptor(
            key: Keys.privacyIncludeOtherAppsRecents.name,
            valueType: .bool,
            defaultValue: Keys.privacyIncludeOtherAppsRecents.defaultValue.settingValue,
            featureIDs: ["VIEW-093", "PANE-046"]
        ),
        SettingDescriptor(
            key: Keys.privacyIncludeICloudFiles.name,
            valueType: .bool,
            defaultValue: Keys.privacyIncludeICloudFiles.defaultValue.settingValue,
            featureIDs: ["VIEW-095", "PANE-049", "PANE-050"]
        ),
        SettingDescriptor(
            key: Keys.privacyShowRecommended.name,
            valueType: .bool,
            defaultValue: Keys.privacyShowRecommended.defaultValue.settingValue,
            featureIDs: ["PANE-048"]
        ),
        SettingDescriptor(
            key: Keys.privacySaveSearchHistory.name,
            valueType: .bool,
            defaultValue: Keys.privacySaveSearchHistory.defaultValue.settingValue,
            featureIDs: ["SRCH-084", "SRCH-087", "PAL-006"]
        ),
        SettingDescriptor(
            key: Keys.privacySaveAddressHistory.name,
            valueType: .bool,
            defaultValue: Keys.privacySaveAddressHistory.defaultValue.settingValue,
            featureIDs: ["NAV-062", "NAV-064"]
        ),
        SettingDescriptor(
            key: Keys.navigationPaneAlwaysShowAvailabilityStatus.name,
            valueType: .bool,
            defaultValue: Keys.navigationPaneAlwaysShowAvailabilityStatus.defaultValue.settingValue,
            featureIDs: ["VIEW-122", "PANE-016", "DEV-063"]
        ),
        SettingDescriptor(
            key: Keys.navigationPaneExpandToOpenFolder.name,
            valueType: .bool,
            defaultValue: Keys.navigationPaneExpandToOpenFolder.defaultValue.settingValue,
            featureIDs: ["VIEW-123", "NAV-130", "PANE-020", "CMD-281"]
        ),
        SettingDescriptor(
            key: Keys.navigationPaneShowAllFolders.name,
            valueType: .bool,
            defaultValue: Keys.navigationPaneShowAllFolders.defaultValue.settingValue,
            featureIDs: ["VIEW-124", "PANE-013", "CMD-281"]
        ),
        SettingDescriptor(
            key: Keys.navigationPaneShowLibraries.name,
            valueType: .bool,
            defaultValue: Keys.navigationPaneShowLibraries.defaultValue.settingValue,
            featureIDs: ["VIEW-125", "PANE-011", "DEV-107"]
        ),
        SettingDescriptor(
            key: Keys.navigationPaneShowNetwork.name,
            valueType: .bool,
            defaultValue: Keys.navigationPaneShowNetwork.defaultValue.settingValue,
            featureIDs: ["VIEW-126", "PANE-009", "PANE-017"]
        ),
        SettingDescriptor(
            key: Keys.navigationPaneShowThisMac.name,
            valueType: .bool,
            defaultValue: Keys.navigationPaneShowThisMac.defaultValue.settingValue,
            featureIDs: ["VIEW-127", "PANE-007", "PANE-017"]
        ),
        SettingDescriptor(
            key: Keys.navigationPaneShowHome.name,
            valueType: .bool,
            defaultValue: Keys.navigationPaneShowHome.defaultValue.settingValue,
            featureIDs: ["PANE-003", "PANE-017"]
        ),
        SettingDescriptor(
            key: Keys.navigationPaneShowGallery.name,
            valueType: .bool,
            defaultValue: Keys.navigationPaneShowGallery.defaultValue.settingValue,
            featureIDs: ["PANE-004", "PANE-017"]
        ),
        SettingDescriptor(
            key: Keys.navigationPaneShowCloudProviders.name,
            valueType: .bool,
            defaultValue: Keys.navigationPaneShowCloudProviders.defaultValue.settingValue,
            featureIDs: ["PANE-005", "DEV-061"]
        ),
        SettingDescriptor(
            key: Keys.navigationPaneShowQuickAccess.name,
            valueType: .bool,
            defaultValue: Keys.navigationPaneShowQuickAccess.defaultValue.settingValue,
            featureIDs: ["PANE-006", "PANE-017"]
        ),
        SettingDescriptor(
            key: Keys.navigationPaneRemovableDrivesAtTopLevel.name,
            valueType: .bool,
            defaultValue: Keys.navigationPaneRemovableDrivesAtTopLevel.defaultValue.settingValue,
            featureIDs: ["PANE-008", "DEV-009"]
        ),
        SettingDescriptor(
            key: Keys.navigationPaneShowServers.name,
            valueType: .bool,
            defaultValue: Keys.navigationPaneShowServers.defaultValue.settingValue,
            featureIDs: ["SRV-001"]
        ),
        SettingDescriptor(
            key: Keys.navigationPaneShowWorkspaces.name,
            valueType: .bool,
            defaultValue: Keys.navigationPaneShowWorkspaces.defaultValue.settingValue,
            featureIDs: ["TAB-085"]
        ),
        SettingDescriptor(
            key: Keys.navigationPaneShowTags.name,
            valueType: .bool,
            defaultValue: Keys.navigationPaneShowTags.defaultValue.settingValue,
            featureIDs: ["MAC-G020"]
        ),
        SettingDescriptor(
            key: Keys.navigationPaneShowRecentTags.name,
            valueType: .bool,
            defaultValue: Keys.navigationPaneShowRecentTags.defaultValue.settingValue,
            featureIDs: ["MAC-G020"]
        ),
        SettingDescriptor(
            key: Keys.navigationPaneShowTrash.name,
            valueType: .bool,
            defaultValue: Keys.navigationPaneShowTrash.defaultValue.settingValue,
            featureIDs: ["PANE-012", "DEV-094"]
        ),
        SettingDescriptor(
            key: Keys.navigationPaneShowDevices.name,
            valueType: .bool,
            defaultValue: Keys.navigationPaneShowDevices.defaultValue.settingValue,
            featureIDs: ["PANE-014", "DEV-028"]
        ),
        SettingDescriptor(
            key: Keys.navigationPaneShowSystemRoot.name,
            valueType: .bool,
            defaultValue: Keys.navigationPaneShowSystemRoot.defaultValue.settingValue,
            featureIDs: ["PANE-010"]
        ),
        SettingDescriptor(
            key: Keys.navigationPaneLayout.name,
            valueType: .enumeration(AppSettings.NavigationPaneLayout.storedValues),
            defaultValue: Keys.navigationPaneLayout.defaultValue.settingValue,
            featureIDs: ["PANE-015", "PANE-002"]
        ),
        SettingDescriptor(
            key: Keys.navigationPaneSectionStyle.name,
            valueType: .enumeration(AppSettings.NavigationPaneSectionStyle.storedValues),
            defaultValue: Keys.navigationPaneSectionStyle.defaultValue.settingValue,
            featureIDs: ["PANE-002"]
        ),
        SettingDescriptor(
            key: Keys.navigationPaneSectionOrder.name,
            valueType: .list(.string(.text)),
            defaultValue: Keys.navigationPaneSectionOrder.defaultValue.settingValue,
            featureIDs: ["PANE-169"]
        ),
        SettingDescriptor(
            key: Keys.navigationPaneIconStyle.name,
            valueType: .enumeration(AppSettings.NavigationPaneIconStyle.storedValues),
            defaultValue: Keys.navigationPaneIconStyle.defaultValue.settingValue,
            featureIDs: ["PANE-016"]
        ),
        SettingDescriptor(
            key: Keys.navigationPaneDisclosureTriangles.name,
            valueType: .enumeration(AppSettings.DisclosureTriangleVisibility.storedValues),
            defaultValue: Keys.navigationPaneDisclosureTriangles.defaultValue.settingValue,
            featureIDs: ["PANE-019", "A11Y-G046"]
        ),
        SettingDescriptor(
            key: Keys.navigationPaneArchivesAsFolders.name,
            valueType: .bool,
            defaultValue: Keys.navigationPaneArchivesAsFolders.defaultValue.settingValue,
            featureIDs: ["PANE-018", "DEV-078"]
        ),
        SettingDescriptor(
            key: Keys.navigationPaneThisMacLabel.name,
            valueType: .enumeration(AppSettings.ThisMacLabel.storedValues),
            defaultValue: Keys.navigationPaneThisMacLabel.defaultValue.settingValue,
            featureIDs: ["PANE-007", "DEV-001"]
        ),
        SettingDescriptor(
            key: Keys.navigationThisMacShowFolders.name,
            valueType: .bool,
            defaultValue: Keys.navigationThisMacShowFolders.defaultValue.settingValue,
            featureIDs: ["DEV-001", "PANE-007"]
        ),
        SettingDescriptor(
            key: Keys.navigationThisMacShowAllVolumes.name,
            valueType: .bool,
            defaultValue: Keys.navigationThisMacShowAllVolumes.defaultValue.settingValue,
            featureIDs: ["DEV-006"]
        ),
        SettingDescriptor(
            key: Keys.navigationNetworkShowHiddenShares.name,
            valueType: .bool,
            defaultValue: Keys.navigationNetworkShowHiddenShares.defaultValue.settingValue,
            featureIDs: ["DEV-043"]
        ),
        SettingDescriptor(
            key: Keys.navigationAddressBarStyle.name,
            valueType: .enumeration(AppSettings.AddressBarStyle.storedValues),
            defaultValue: Keys.navigationAddressBarStyle.defaultValue.settingValue,
            featureIDs: ["NAV-036"]
        ),
        SettingDescriptor(
            key: Keys.navigationAddressBarSuggestions.name,
            valueType: .bool,
            defaultValue: Keys.navigationAddressBarSuggestions.defaultValue.settingValue,
            featureIDs: ["NAV-060", "NAV-065"]
        ),
        SettingDescriptor(
            key: Keys.navigationAddressBarInlineCompletion.name,
            valueType: .bool,
            defaultValue: Keys.navigationAddressBarInlineCompletion.defaultValue.settingValue,
            featureIDs: ["NAV-061"]
        ),
        SettingDescriptor(
            key: Keys.navigationAddressBarTabCompletion.name,
            valueType: .bool,
            defaultValue: Keys.navigationAddressBarTabCompletion.defaultValue.settingValue,
            featureIDs: ["NAV-066"]
        ),
        SettingDescriptor(
            key: Keys.navigationAddressBarNetworkPathStyle.name,
            valueType: .enumeration(AppSettings.NetworkPathStyle.storedValues),
            defaultValue: Keys.navigationAddressBarNetworkPathStyle.defaultValue.settingValue,
            featureIDs: ["DEV-050", "DEV-043", "NAV-049"]
        ),
        SettingDescriptor(
            key: Keys.navigationAddressBarServersUnderNetwork.name,
            valueType: .bool,
            defaultValue: Keys.navigationAddressBarServersUnderNetwork.defaultValue.settingValue,
            featureIDs: ["NAV-002"]
        ),
        SettingDescriptor(
            key: Keys.navigationAbbreviateHome.name,
            valueType: .bool,
            defaultValue: Keys.navigationAbbreviateHome.defaultValue.settingValue,
            featureIDs: ["NAV-031", "NAV-110", "TAB-019"]
        ),
        SettingDescriptor(
            key: Keys.navigationHomeFrequentFolderLimit.name,
            valueType: .integer(0...50),
            defaultValue: Keys.navigationHomeFrequentFolderLimit.defaultValue.settingValue,
            unit: .items,
            featureIDs: ["PANE-042"]
        ),
        SettingDescriptor(
            key: Keys.navigationHomeRecentFileLimit.name,
            valueType: .integer(5...100),
            defaultValue: Keys.navigationHomeRecentFileLimit.defaultValue.settingValue,
            unit: .items,
            featureIDs: ["PANE-046"]
        ),
        SettingDescriptor(
            key: Keys.navigationHomeSections.name,
            valueType: .list(.record(.homeSection)),
            defaultValue: Keys.navigationHomeSections.defaultValue.settingValue,
            featureIDs: ["PANE-040", "MAC-G025", "PANE-049"]
        ),
        SettingDescriptor(
            key: Keys.navigationHomeTagFavoriteFiles.name,
            valueType: .bool,
            defaultValue: Keys.navigationHomeTagFavoriteFiles.defaultValue.settingValue,
            featureIDs: ["PANE-045"]
        ),
        SettingDescriptor(
            key: Keys.navigationGalleryCollection.name,
            valueType: .list(.record(.bookmark)),
            defaultValue: Keys.navigationGalleryCollection.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            featureIDs: ["PANE-058", "PANE-059", "VIEW-016"]
        ),
        SettingDescriptor(
            key: Keys.navigationGalleryIncludePhotosLibrary.name,
            valueType: .bool,
            defaultValue: Keys.navigationGalleryIncludePhotosLibrary.defaultValue.settingValue,
            featureIDs: ["PANE-058"]
        ),
        SettingDescriptor(
            key: Keys.navigationGalleryPlayVideosOnHover.name,
            valueType: .bool,
            defaultValue: Keys.navigationGalleryPlayVideosOnHover.defaultValue.settingValue,
            featureIDs: ["PANE-063", "A11Y-G101"]
        ),
        SettingDescriptor(
            key: Keys.filesParallelJobsPerVolume.name,
            valueType: .integer(1...8),
            defaultValue: Keys.filesParallelJobsPerVolume.defaultValue.settingValue,
            featureIDs: ["OPS-047", "OPS-043"]
        ),
        SettingDescriptor(
            key: Keys.filesCopiesGetNewCreationDate.name,
            valueType: .bool,
            defaultValue: Keys.filesCopiesGetNewCreationDate.defaultValue.settingValue,
            featureIDs: ["OPS-054"]
        ),
        SettingDescriptor(
            key: Keys.filesAvoidAppleDoubleFiles.name,
            valueType: .bool,
            defaultValue: Keys.filesAvoidAppleDoubleFiles.defaultValue.settingValue,
            featureIDs: ["OPS-054", "DEV-091"]
        ),
        SettingDescriptor(
            key: Keys.filesWindowsInvalidCharacters.name,
            valueType: .enumeration(AppSettings.WindowsInvalidCharacters.storedValues),
            defaultValue: Keys.filesWindowsInvalidCharacters.defaultValue.settingValue,
            featureIDs: ["DEV-055", "OPS-073"]
        ),
        SettingDescriptor(
            key: Keys.filesConfirmOpeningMoreThan.name,
            valueType: .integer(2...1000),
            defaultValue: Keys.filesConfirmOpeningMoreThan.defaultValue.settingValue,
            unit: .items,
            featureIDs: ["CMD-196", "TAB-027"]
        ),
        SettingDescriptor(
            key: Keys.filesWarnBeforeDropBox.name,
            valueType: .bool,
            defaultValue: Keys.filesWarnBeforeDropBox.defaultValue.settingValue,
            featureIDs: ["NAV-G022"]
        ),
        SettingDescriptor(
            key: Keys.filesConfirmTrash.name,
            valueType: .bool,
            defaultValue: Keys.filesConfirmTrash.defaultValue.settingValue,
            featureIDs: ["OPS-077", "DEV-096", "CMD-068"]
        ),
        SettingDescriptor(
            key: Keys.filesTrashRemoveImmediately.name,
            valueType: .dictionary(keys: .strings(.volumeUUID), values: .bool),
            defaultValue: Keys.filesTrashRemoveImmediately.defaultValue.settingValue,
            featureIDs: ["OPS-079", "DEV-101", "CMD-025"]
        ),
        SettingDescriptor(
            key: Keys.filesTrashRemovableDrives.name,
            valueType: .enumeration(AppSettings.RemovableDriveDeletion.storedValues),
            defaultValue: Keys.filesTrashRemovableDrives.defaultValue.settingValue,
            featureIDs: ["DEVICES-G6", "OPS-078"]
        ),
        SettingDescriptor(
            key: Keys.filesTrashEjectWithItems.name,
            valueType: .enumeration(AppSettings.EjectWithTrashItems.storedValues),
            defaultValue: Keys.filesTrashEjectWithItems.defaultValue.settingValue,
            featureIDs: ["DEVICES-G7"]
        ),
        SettingDescriptor(
            key: Keys.filesTrashShowDisconnectedDriveNote.name,
            valueType: .bool,
            defaultValue: Keys.filesTrashShowDisconnectedDriveNote.defaultValue.settingValue,
            featureIDs: ["DEVICES-G8"]
        ),
        SettingDescriptor(
            key: Keys.filesTrashShowOtherComputersItems.name,
            valueType: .bool,
            defaultValue: Keys.filesTrashShowOtherComputersItems.defaultValue.settingValue,
            featureIDs: ["DEVICES-G11"]
        ),
        SettingDescriptor(
            key: Keys.filesTrashMaxSizeGB.name,
            valueType: .optional(.integer(1...10000)),
            defaultValue: Keys.filesTrashMaxSizeGB.defaultValue.settingValue,
            unit: .gigabytes,
            featureIDs: ["DEV-101", "OPS-079"]
        ),
        SettingDescriptor(
            key: Keys.filesTrashDoubleClick.name,
            valueType: .enumeration(AppSettings.TrashDoubleClick.storedValues),
            defaultValue: Keys.filesTrashDoubleClick.defaultValue.settingValue,
            featureIDs: ["CMD-284"]
        ),
        SettingDescriptor(
            key: Keys.filesICloudWarnBeforeRemoving.name,
            valueType: .bool,
            defaultValue: Keys.filesICloudWarnBeforeRemoving.defaultValue.settingValue,
            featureIDs: ["MAC-G040", "MAC-G041", "MAC-G042"]
        ),
        SettingDescriptor(
            key: Keys.filesCloudFreeAfterUpload.name,
            valueType: .dictionary(keys: .strings(.text), values: .enumeration(AppSettings.CloudFreePolicy.storedValues)),
            defaultValue: Keys.filesCloudFreeAfterUpload.defaultValue.settingValue,
            featureIDs: ["DEV-210"]
        ),
        SettingDescriptor(
            key: Keys.filesEjectRemovesMacHelperFiles.name,
            valueType: .bool,
            defaultValue: Keys.filesEjectRemovesMacHelperFiles.defaultValue.settingValue,
            featureIDs: ["DEVICES-G12"]
        ),
        SettingDescriptor(
            key: Keys.filesCopyNaming.name,
            valueType: .enumeration(AppSettings.CopyNaming.storedValues),
            defaultValue: Keys.filesCopyNaming.defaultValue.settingValue,
            featureIDs: ["OPS-005", "OPS-006", "OPS-061", "CMD-374", "OPS-101", "OPS-105", "CMD-211", "DEV-183"]
        ),
        SettingDescriptor(
            key: Keys.filesAliasKind.name,
            valueType: .enumeration(AppSettings.AliasKind.storedValues),
            defaultValue: Keys.filesAliasKind.defaultValue.settingValue,
            featureIDs: ["CMD-065", "DEV-173", "DEV-179", "OPS-104"]
        ),
        SettingDescriptor(
            key: Keys.filesWarnOnExtensionChange.name,
            valueType: .bool,
            defaultValue: Keys.filesWarnOnExtensionChange.defaultValue.settingValue,
            featureIDs: ["OPS-088"]
        ),
        SettingDescriptor(
            key: Keys.filesAvoidDoubleExtension.name,
            valueType: .bool,
            defaultValue: Keys.filesAvoidDoubleExtension.defaultValue.settingValue,
            featureIDs: ["OPS-092"]
        ),
        SettingDescriptor(
            key: Keys.filesWindowsNameRulesEverywhere.name,
            valueType: .bool,
            defaultValue: Keys.filesWindowsNameRulesEverywhere.defaultValue.settingValue,
            featureIDs: ["NAV-G005", "OPS-086", "OPS-087"]
        ),
        SettingDescriptor(
            key: Keys.filesInternetShortcutFormat.name,
            valueType: .enumeration(AppSettings.InternetShortcutFormat.storedValues),
            defaultValue: Keys.filesInternetShortcutFormat.defaultValue.settingValue,
            featureIDs: ["DEV-180", "OPS-103"]
        ),
        SettingDescriptor(
            key: Keys.filesCopyAsPathFormat.name,
            valueType: .enumeration(AppSettings.CopyAsPathFormat.storedValues),
            defaultValue: Keys.filesCopyAsPathFormat.defaultValue.settingValue,
            featureIDs: ["OPS-014", "NAV-018", "CMD-212", "CMD-355"]
        ),
        SettingDescriptor(
            key: Keys.filesCopyAsPathAbbreviateHome.name,
            valueType: .bool,
            defaultValue: Keys.filesCopyAsPathAbbreviateHome.defaultValue.settingValue,
            featureIDs: ["CMD-212", "OPS-016"]
        ),
        SettingDescriptor(
            key: Keys.filesArchivesOpen.name,
            valueType: .enumeration(AppSettings.ArchiveOpenMode.storedValues),
            defaultValue: Keys.filesArchivesOpen.defaultValue.settingValue,
            featureIDs: ["DEV-078", "DEV-079"]
        ),
        SettingDescriptor(
            key: Keys.filesArchivesExtraExtractCommands.name,
            valueType: .bool,
            defaultValue: Keys.filesArchivesExtraExtractCommands.defaultValue.settingValue,
            featureIDs: ["DEV-084"]
        ),
        SettingDescriptor(
            key: Keys.filesArchivesHideMacMetadata.name,
            valueType: .bool,
            defaultValue: Keys.filesArchivesHideMacMetadata.defaultValue.settingValue,
            featureIDs: ["DEV-091"]
        ),
        SettingDescriptor(
            key: Keys.filesArchivesIncludeMacMetadata.name,
            valueType: .bool,
            defaultValue: Keys.filesArchivesIncludeMacMetadata.defaultValue.settingValue,
            featureIDs: ["DEV-091", "DEV-086"]
        ),
        SettingDescriptor(
            key: Keys.filesArchivesStoreSymlinks.name,
            valueType: .bool,
            defaultValue: Keys.filesArchivesStoreSymlinks.defaultValue.settingValue,
            featureIDs: ["DEV-086", "DEV-090"]
        ),
        SettingDescriptor(
            key: Keys.filesDiskImagesOpen.name,
            valueType: .enumeration(AppSettings.DiskImageOpenMode.storedValues),
            defaultValue: Keys.filesDiskImagesOpen.defaultValue.settingValue,
            featureIDs: ["DEV-033", "DEV-035"]
        ),
        SettingDescriptor(
            key: Keys.filesDiskImagesVerify.name,
            valueType: .bool,
            defaultValue: Keys.filesDiskImagesVerify.defaultValue.settingValue,
            featureIDs: ["DEV-033"]
        ),
        SettingDescriptor(
            key: Keys.filesDragShowDropDescription.name,
            valueType: .bool,
            defaultValue: Keys.filesDragShowDropDescription.defaultValue.settingValue,
            featureIDs: ["OPS-024"]
        ),
        SettingDescriptor(
            key: Keys.filesDragSpringLoadedFolders.name,
            valueType: .bool,
            defaultValue: Keys.filesDragSpringLoadedFolders.defaultValue.settingValue,
            featureIDs: ["NAV-G014", "OPS-026", "OPS-027", "VIEW-145"]
        ),
        SettingDescriptor(
            key: Keys.filesDragDropTray.name,
            valueType: .bool,
            defaultValue: Keys.filesDragDropTray.defaultValue.settingValue,
            featureIDs: ["CMD-033", "DEV-140", "OPS-040"]
        ),
        SettingDescriptor(
            key: Keys.filesUndoLevels.name,
            valueType: .integer(10...1000),
            defaultValue: Keys.filesUndoLevels.defaultValue.settingValue,
            unit: .items,
            featureIDs: ["OPS-111"]
        ),
        SettingDescriptor(
            key: Keys.filesContextMenuStyle.name,
            valueType: .enumeration(AppSettings.ContextMenuStyle.storedValues),
            defaultValue: Keys.filesContextMenuStyle.defaultValue.settingValue,
            featureIDs: ["CMD-190", "CMD-191", "OPS-123"]
        ),
        SettingDescriptor(
            key: Keys.filesContextMenuGroupManageFile.name,
            valueType: .bool,
            defaultValue: Keys.filesContextMenuGroupManageFile.defaultValue.settingValue,
            featureIDs: ["CMD-205"]
        ),
        SettingDescriptor(
            key: Keys.filesContextMenuClipboardCommands.name,
            valueType: .enumeration(AppSettings.ClipboardCommandsStyle.storedValues),
            defaultValue: Keys.filesContextMenuClipboardCommands.defaultValue.settingValue,
            featureIDs: ["CMD-190", "CMD-194", "OPS-123"]
        ),
        SettingDescriptor(
            key: Keys.filesContextMenuPropertiesAtBottom.name,
            valueType: .bool,
            defaultValue: Keys.filesContextMenuPropertiesAtBottom.defaultValue.settingValue,
            featureIDs: ["CMD-194"]
        ),
        SettingDescriptor(
            key: Keys.filesContextMenuQuickActions.name,
            valueType: .enumeration(AppSettings.QuickActionsPlacement.storedValues),
            defaultValue: Keys.filesContextMenuQuickActions.defaultValue.settingValue,
            featureIDs: ["CMD-194", "CMD-195"]
        ),
        SettingDescriptor(
            key: Keys.filesContextMenuMacAdditions.name,
            valueType: .bool,
            defaultValue: Keys.filesContextMenuMacAdditions.defaultValue.settingValue,
            featureIDs: ["CMD-257"]
        ),
        SettingDescriptor(
            key: Keys.filesContextMenuHiddenCommands.name,
            valueType: .list(.string(.commandID)),
            defaultValue: Keys.filesContextMenuHiddenCommands.defaultValue.settingValue,
            featureIDs: ["CMD-194"]
        ),
        SettingDescriptor(
            key: Keys.keyboardPreset.name,
            valueType: .enumeration(AppSettings.KeyboardPreset.storedValues),
            defaultValue: Keys.keyboardPreset.defaultValue.settingValue,
            storage: .keyBindings,
            featureIDs: ["CMD-000", "VIEW-010", "MAC-G005"]
        ),
        SettingDescriptor(
            key: Keys.keyboardReturnKeyRenames.name,
            valueType: .bool,
            defaultValue: Keys.keyboardReturnKeyRenames.defaultValue.settingValue,
            presetDefaults: ["finder": Keys.keyboardReturnKeyRenames.defaultValue(forPreset: "finder").settingValue],
            storage: .keyBindings,
            featureIDs: ["CMD-351", "OPS-083", "VIEW-195", "NAV-094"]
        ),
        SettingDescriptor(
            key: Keys.keyboardDeleteKeyAction.name,
            valueType: .enumeration(AppSettings.DeleteKeyAction.storedValues),
            defaultValue: Keys.keyboardDeleteKeyAction.defaultValue.settingValue,
            presetDefaults: ["finder": Keys.keyboardDeleteKeyAction.defaultValue(forPreset: "finder").settingValue],
            storage: .keyBindings,
            featureIDs: ["NAV-091"]
        ),
        SettingDescriptor(
            key: Keys.keyboardCommandYAction.name,
            valueType: .enumeration(AppSettings.CommandYAction.storedValues),
            defaultValue: Keys.keyboardCommandYAction.defaultValue.settingValue,
            presetDefaults: ["finder": Keys.keyboardCommandYAction.defaultValue(forPreset: "finder").settingValue],
            storage: .keyBindings,
            featureIDs: ["CMD-346", "MAC-G005", "OPS-107"]
        ),
        SettingDescriptor(
            key: Keys.keyboardOptionDoubleClick.name,
            valueType: .enumeration(AppSettings.OptionDoubleClick.storedValues),
            defaultValue: Keys.keyboardOptionDoubleClick.defaultValue.settingValue,
            presetDefaults: ["finder": Keys.keyboardOptionDoubleClick.defaultValue(forPreset: "finder").settingValue],
            storage: .keyBindings,
            featureIDs: ["CMD-372"]
        ),
        SettingDescriptor(
            key: Keys.keyboardCommandNineSelectsLastTab.name,
            valueType: .bool,
            defaultValue: Keys.keyboardCommandNineSelectsLastTab.defaultValue.settingValue,
            storage: .keyBindings,
            featureIDs: ["TAB-014"]
        ),
        SettingDescriptor(
            key: Keys.keyboardAvoidVoiceOverKeys.name,
            valueType: .bool,
            defaultValue: Keys.keyboardAvoidVoiceOverKeys.defaultValue.settingValue,
            featureIDs: ["MENUS-G17"]
        ),
        SettingDescriptor(
            key: Keys.keyboardAlwaysAskOnDrop.name,
            valueType: .bool,
            defaultValue: Keys.keyboardAlwaysAskOnDrop.defaultValue.settingValue,
            featureIDs: ["CMD-401", "A11Y-G111", "OPS-025"]
        ),
        SettingDescriptor(
            key: Keys.keyboardBindingOverrides.name,
            valueType: .dictionary(keys: .strings(.commandID), values: .list(.string(.text))),
            defaultValue: Keys.keyboardBindingOverrides.defaultValue.settingValue,
            storage: .keyBindings,
            featureIDs: ["CMD-000", "MENUS-G15", "MENUS-G16"]
        ),
        SettingDescriptor(
            key: Keys.accessibilityTextSize.name,
            valueType: .optional(.number(0.85...2.25)),
            defaultValue: Keys.accessibilityTextSize.defaultValue.settingValue,
            unit: .factor,
            featureIDs: ["A11Y-G080", "A11Y-G081", "A11Y-G083", "VIEWS-G241"]
        ),
        SettingDescriptor(
            key: Keys.accessibilityIncreaseTextContrast.name,
            valueType: .enumeration(AppSettings.IncreaseTextContrast.storedValues),
            defaultValue: Keys.accessibilityIncreaseTextContrast.defaultValue.settingValue,
            featureIDs: ["A11Y-G093", "A11Y-G090"]
        ),
        SettingDescriptor(
            key: Keys.accessibilityItemDescriptions.name,
            valueType: .enumeration(AppSettings.ItemDescriptions.storedValues),
            defaultValue: Keys.accessibilityItemDescriptions.defaultValue.settingValue,
            featureIDs: ["A11Y-G003", "A11Y-G002"]
        ),
        SettingDescriptor(
            key: Keys.accessibilitySpeakExtensions.name,
            valueType: .bool,
            defaultValue: Keys.accessibilitySpeakExtensions.defaultValue.settingValue,
            featureIDs: ["A11Y-G002"]
        ),
        SettingDescriptor(
            key: Keys.accessibilityAnnounceOperations.name,
            valueType: .bool,
            defaultValue: Keys.accessibilityAnnounceOperations.defaultValue.settingValue,
            featureIDs: ["A11Y-G021"]
        ),
        SettingDescriptor(
            key: Keys.accessibilityAnnounceProgress.name,
            valueType: .bool,
            defaultValue: Keys.accessibilityAnnounceProgress.defaultValue.settingValue,
            featureIDs: ["A11Y-G021"]
        ),
        SettingDescriptor(
            key: Keys.accessibilityAnnounceFolderChanges.name,
            valueType: .bool,
            defaultValue: Keys.accessibilityAnnounceFolderChanges.defaultValue.settingValue,
            featureIDs: ["A11Y-G022"]
        ),
        SettingDescriptor(
            key: Keys.accessibilityAnnounceSearchResults.name,
            valueType: .bool,
            defaultValue: Keys.accessibilityAnnounceSearchResults.defaultValue.settingValue,
            featureIDs: ["A11Y-G023"]
        ),
        SettingDescriptor(
            key: Keys.accessibilityAnnounceSelection.name,
            valueType: .bool,
            defaultValue: Keys.accessibilityAnnounceSelection.defaultValue.settingValue,
            featureIDs: ["A11Y-G024"]
        ),
        SettingDescriptor(
            key: Keys.accessibilityAnnounceForOtherScreenReaders.name,
            valueType: .bool,
            defaultValue: Keys.accessibilityAnnounceForOtherScreenReaders.defaultValue.settingValue,
            featureIDs: ["A11Y-G020"]
        ),
        SettingDescriptor(
            key: Keys.accessibilityInfoTipsForKeyboardFocus.name,
            valueType: .bool,
            defaultValue: Keys.accessibilityInfoTipsForKeyboardFocus.defaultValue.settingValue,
            featureIDs: ["A11Y-G046", "VIEW-170"]
        ),
        SettingDescriptor(
            key: Keys.accessibilityTypeAheadDelay.name,
            valueType: .number(0.5...5.0),
            defaultValue: Keys.accessibilityTypeAheadDelay.defaultValue.settingValue,
            unit: .seconds,
            featureIDs: ["A11Y-G112", "A11Y-G065", "NAV-093", "VIEW-187"]
        ),
        SettingDescriptor(
            key: Keys.accessibilityRenameByClickingName.name,
            valueType: .bool,
            defaultValue: Keys.accessibilityRenameByClickingName.defaultValue.settingValue,
            featureIDs: ["A11Y-G065", "OPS-083"]
        ),
        SettingDescriptor(
            key: Keys.accessibilitySpringLoading.name,
            valueType: .enumeration(AppSettings.SpringLoading.storedValues),
            defaultValue: Keys.accessibilitySpringLoading.defaultValue.settingValue,
            featureIDs: ["A11Y-G064", "NAV-G014", "PANE-027"]
        ),
        SettingDescriptor(
            key: Keys.accessibilityDragLabelSize.name,
            valueType: .enumeration(AppSettings.DragLabelSize.storedValues),
            defaultValue: Keys.accessibilityDragLabelSize.defaultValue.settingValue,
            featureIDs: ["A11Y-G110", "OPS-024"]
        ),
        SettingDescriptor(
            key: Keys.accessibilityReduceMotion.name,
            valueType: .enumeration(AppSettings.ReduceMotion.storedValues),
            defaultValue: Keys.accessibilityReduceMotion.defaultValue.settingValue,
            featureIDs: ["A11Y-G100"]
        ),
        SettingDescriptor(
            key: Keys.integrationsTerminalApp.name,
            valueType: .string(.bundleIdentifier),
            defaultValue: Keys.integrationsTerminalApp.defaultValue.settingValue,
            featureIDs: ["DEV-128", "NAV-047", "NAV-077", "CMD-028"]
        ),
        SettingDescriptor(
            key: Keys.integrationsEditors.name,
            valueType: .dictionary(keys: .strings(.typeIdentifier), values: .string(.bundleIdentifier)),
            defaultValue: Keys.integrationsEditors.defaultValue.settingValue,
            featureIDs: ["CMD-207", "DEV-150", "DEV-205"]
        ),
        SettingDescriptor(
            key: Keys.integrationsDiffTool.name,
            valueType: .optional(.string(.bundleIdentifier)),
            defaultValue: Keys.integrationsDiffTool.defaultValue.settingValue,
            featureIDs: ["DEV-205"]
        ),
        SettingDescriptor(
            key: Keys.integrationsSecurityScannerApp.name,
            valueType: .optional(.string(.bundleIdentifier)),
            defaultValue: Keys.integrationsSecurityScannerApp.defaultValue.settingValue,
            featureIDs: ["DEV-170"]
        ),
        SettingDescriptor(
            key: Keys.integrationsScreenSharingApp.name,
            valueType: .enumeration(AppSettings.ScreenSharingApp.storedValues),
            defaultValue: Keys.integrationsScreenSharingApp.defaultValue.settingValue,
            featureIDs: ["DEVICES-G2"]
        ),
        SettingDescriptor(
            key: Keys.integrationsGitDetectRepositories.name,
            valueType: .bool,
            defaultValue: Keys.integrationsGitDetectRepositories.defaultValue.settingValue,
            featureIDs: ["DEV-123", "DEV-127"]
        ),
        SettingDescriptor(
            key: Keys.integrationsGitRepositories.name,
            valueType: .list(.record(.bookmark)),
            defaultValue: Keys.integrationsGitRepositories.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            featureIDs: ["DEV-123"]
        ),
        SettingDescriptor(
            key: Keys.integrationsGitShowStatus.name,
            valueType: .bool,
            defaultValue: Keys.integrationsGitShowStatus.defaultValue.settingValue,
            featureIDs: ["DEV-124", "DEV-125", "DEV-126"]
        ),
        SettingDescriptor(
            key: Keys.integrationsAiEnabled.name,
            valueType: .bool,
            defaultValue: Keys.integrationsAiEnabled.defaultValue.settingValue,
            featureIDs: ["DEV-130", "DEV-137", "CMD-030", "PANE-055"]
        ),
        SettingDescriptor(
            key: Keys.integrationsAiDisabledActions.name,
            valueType: .list(.enumeration(AppSettings.AIActionID.storedValues)),
            defaultValue: Keys.integrationsAiDisabledActions.defaultValue.settingValue,
            featureIDs: ["DEV-131", "DEV-132", "DEV-133", "DEV-134", "DEV-135", "DEV-136"]
        ),
        SettingDescriptor(
            key: Keys.integrationsAutoPlayEnabled.name,
            valueType: .bool,
            defaultValue: Keys.integrationsAutoPlayEnabled.defaultValue.settingValue,
            featureIDs: ["DEV-025"]
        ),
        SettingDescriptor(
            key: Keys.integrationsAutoPlayRemovableDrive.name,
            valueType: .enumeration(AppSettings.AutoPlayRemovableDrive.storedValues),
            defaultValue: Keys.integrationsAutoPlayRemovableDrive.defaultValue.settingValue,
            featureIDs: ["DEV-025", "DEV-027"]
        ),
        SettingDescriptor(
            key: Keys.integrationsAutoPlayMemoryCard.name,
            valueType: .enumeration(AppSettings.AutoPlayMemoryCard.storedValues),
            defaultValue: Keys.integrationsAutoPlayMemoryCard.defaultValue.settingValue,
            featureIDs: ["DEV-025", "DEV-031"]
        ),
        SettingDescriptor(
            key: Keys.integrationsFinderUseFinderVisibilitySettings.name,
            valueType: .bool,
            defaultValue: Keys.integrationsFinderUseFinderVisibilitySettings.defaultValue.settingValue,
            featureIDs: ["VIEW-212"]
        ),
        SettingDescriptor(
            key: Keys.integrationsFinderAddPinsToFinderSidebar.name,
            valueType: .bool,
            defaultValue: Keys.integrationsFinderAddPinsToFinderSidebar.defaultValue.settingValue,
            featureIDs: ["MAC-G032"]
        ),
        SettingDescriptor(
            key: "advanced.defaultFileManager",
            valueType: .system,
            defaultValue: .bool(false),
            featureIDs: ["DEV-191", "DEV-192", "DEV-193", "TAB-075", "NAV-123", "NAV-174"]
        ),
        SettingDescriptor(
            key: Keys.advancedViewSettingsLimit.name,
            valueType: .integer(1000...20000),
            defaultValue: Keys.advancedViewSettingsLimit.defaultValue.settingValue,
            unit: .folders,
            featureIDs: ["VIEW-070"]
        ),
        SettingDescriptor(
            key: Keys.advancedInterpretDriveLetters.name,
            valueType: .bool,
            defaultValue: Keys.advancedInterpretDriveLetters.defaultValue.settingValue,
            featureIDs: ["NAV-053"]
        ),
        SettingDescriptor(
            key: Keys.advancedDriveLetters.name,
            valueType: .dictionary(keys: .strings(.driveLetter), values: .string(.volumeUUID)),
            defaultValue: Keys.advancedDriveLetters.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            featureIDs: ["NAV-053", "DEV-050"]
        ),
        SettingDescriptor(
            key: Keys.advancedCheckForUpdates.name,
            valueType: .bool,
            defaultValue: Keys.advancedCheckForUpdates.defaultValue.settingValue,
            featureIDs: ["MAC-G070"]
        ),
        SettingDescriptor(
            key: Keys.uiUpdatesAsked.name,
            valueType: .bool,
            defaultValue: Keys.uiUpdatesAsked.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            featureIDs: ["MAC-G070"]
        ),
        SettingDescriptor(
            key: Keys.uiUpdatesLastCheck.name,
            valueType: .number(0...1e11),
            defaultValue: Keys.uiUpdatesLastCheck.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            featureIDs: ["MAC-G070"]
        ),
        SettingDescriptor(
            key: Keys.uiUpdatesRemindAfter.name,
            valueType: .number(0...1e11),
            defaultValue: Keys.uiUpdatesRemindAfter.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            featureIDs: ["MAC-G070"]
        ),
        SettingDescriptor(
            key: Keys.uiUpdatesSkippedVersion.name,
            valueType: .optional(.string(.text)),
            defaultValue: Keys.uiUpdatesSkippedVersion.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            featureIDs: ["MAC-G070"]
        ),
        SettingDescriptor(
            key: Keys.uiNavigationPaneVisible.name,
            valueType: .bool,
            defaultValue: Keys.uiNavigationPaneVisible.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            featureIDs: ["VIEW-080", "PANE-001"]
        ),
        SettingDescriptor(
            key: Keys.uiNavigationPaneWidth.name,
            valueType: .number(150...480),
            defaultValue: Keys.uiNavigationPaneWidth.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            unit: .points,
            featureIDs: ["PANE-001"]
        ),
        SettingDescriptor(
            key: Keys.uiNavigationPaneExpandedSections.name,
            valueType: .dictionary(keys: .strings(.text), values: .bool),
            defaultValue: Keys.uiNavigationPaneExpandedSections.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            mergesWithDefault: true,
            featureIDs: ["PANE-169"]
        ),
        SettingDescriptor(
            key: Keys.uiRightPane.name,
            valueType: .enumeration(AppSettings.RightPane.storedValues),
            defaultValue: Keys.uiRightPane.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            featureIDs: ["VIEW-081", "VIEW-082", "PANE-069", "PANE-081"]
        ),
        SettingDescriptor(
            key: Keys.uiDetailsPaneWidth.name,
            valueType: .number(220...600),
            defaultValue: Keys.uiDetailsPaneWidth.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            unit: .points,
            featureIDs: ["PANE-069"]
        ),
        SettingDescriptor(
            key: Keys.uiPreviewPaneWidth.name,
            valueType: .number(220...900),
            defaultValue: Keys.uiPreviewPaneWidth.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            unit: .points,
            featureIDs: ["PANE-081"]
        ),
        SettingDescriptor(
            key: Keys.uiCommandBarVisible.name,
            valueType: .bool,
            defaultValue: Keys.uiCommandBarVisible.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            featureIDs: ["§5.2", "OPS-122"]
        ),
        SettingDescriptor(
            key: Keys.uiCommandBarItems.name,
            valueType: .list(.string(.commandID)),
            defaultValue: Keys.uiCommandBarItems.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            storage: .commandBarLayout,
            featureIDs: ["§5.2", "OPS-122"]
        ),
        SettingDescriptor(
            key: Keys.uiSearchFieldWidth.name,
            valueType: .number(140...600),
            defaultValue: Keys.uiSearchFieldWidth.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            unit: .points,
            featureIDs: ["SRCH-001"]
        ),
        SettingDescriptor(
            key: Keys.uiSearchPreviousScope.name,
            valueType: .optional(.enumeration(AppSettings.PreviousSearchScope.storedValues)),
            defaultValue: Keys.uiSearchPreviousScope.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            featureIDs: ["SEARCH-G002", "SEARCH-G001"]
        ),
        SettingDescriptor(
            key: Keys.uiHomeExpandedSections.name,
            valueType: .dictionary(keys: .enumeration(AppSettings.HomeSectionID.storedValues), values: .bool),
            defaultValue: Keys.uiHomeExpandedSections.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            mergesWithDefault: true,
            featureIDs: ["PANE-040"]
        ),
        SettingDescriptor(
            key: Keys.uiGalleryThumbnailSize.name,
            valueType: .number(80...400),
            defaultValue: Keys.uiGalleryThumbnailSize.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            unit: .points,
            featureIDs: ["PANE-061"]
        ),
        SettingDescriptor(
            key: Keys.uiGallerySort.name,
            valueType: .enumeration(AppSettings.GallerySort.storedValues),
            defaultValue: Keys.uiGallerySort.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            featureIDs: ["PANE-062"]
        ),
        SettingDescriptor(
            key: Keys.uiViewOptionsPanelOpen.name,
            valueType: .bool,
            defaultValue: Keys.uiViewOptionsPanelOpen.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            featureIDs: ["VIEWS-G240"]
        ),
        SettingDescriptor(
            key: Keys.uiFileOperationsShowMoreDetails.name,
            valueType: .bool,
            defaultValue: Keys.uiFileOperationsShowMoreDetails.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            featureIDs: ["OPS-042"]
        ),
        SettingDescriptor(
            key: Keys.uiSettingsWindowSelectedTab.name,
            valueType: .enumeration(SettingsTab.storedValues),
            defaultValue: Keys.uiSettingsWindowSelectedTab.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            featureIDs: ["VIEW-097"]
        ),
        SettingDescriptor(
            key: Keys.uiCreateArchiveLastOptions.name,
            valueType: .record(.createArchiveOptions),
            defaultValue: Keys.uiCreateArchiveLastOptions.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            featureIDs: ["DEV-088", "DEV-086"]
        ),
        SettingDescriptor(
            key: Keys.uiExtractArchiveShowWhenComplete.name,
            valueType: .bool,
            defaultValue: Keys.uiExtractArchiveShowWhenComplete.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            featureIDs: ["DEV-083"]
        ),
        SettingDescriptor(
            key: Keys.uiBatchRenameLastRules.name,
            valueType: .list(.record(.renameRule)),
            defaultValue: Keys.uiBatchRenameLastRules.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            featureIDs: ["OPS-094", "OPS-091"]
        ),
        SettingDescriptor(
            key: Keys.uiOnboardingCompletedSteps.name,
            valueType: .list(.string(.text)),
            defaultValue: Keys.uiOnboardingCompletedSteps.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            featureIDs: ["DEV-199", "MAC-G030", "SEARCH-G006"]
        ),
        SettingDescriptor(
            key: Keys.uiDismissedTips.name,
            valueType: .list(.string(.text)),
            defaultValue: Keys.uiDismissedTips.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            featureIDs: ["DEVICES-G6", "MAC-G032"]
        ),
        SettingDescriptor(
            key: Keys.uiComparisonIgnoresWhitespace.name,
            valueType: .bool,
            defaultValue: Keys.uiComparisonIgnoresWhitespace.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            featureIDs: ["CMP-007"]
        ),
        SettingDescriptor(
            key: Keys.uiComparisonIgnoresCase.name,
            valueType: .bool,
            defaultValue: Keys.uiComparisonIgnoresCase.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            featureIDs: ["CMP-007"]
        ),
        SettingDescriptor(
            key: Keys.uiComparisonIgnoresLineEndings.name,
            valueType: .bool,
            defaultValue: Keys.uiComparisonIgnoresLineEndings.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            featureIDs: ["CMP-007"]
        ),
        SettingDescriptor(
            key: Keys.uiComparisonIncludesHiddenItems.name,
            valueType: .bool,
            defaultValue: Keys.uiComparisonIncludesHiddenItems.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            featureIDs: ["CMP-002"]
        ),
    ]

    /// Rows that Appendix B does not list yet but that the app stores in `settings.v1`: they
    /// validate, export and import like catalog rows, but no Settings tab shows them and per-tab
    /// Restore Defaults leaves them alone.
    static let supplementaryDescriptors: [SettingDescriptor] = [
        SettingDescriptor(
            key: Keys.viewCommandBarLabels.name,
            valueType: .enumeration(CommandBarLayout.LabelMode.storedValues),
            defaultValue: Keys.viewCommandBarLabels.defaultValue.settingValue,
            resetByRestoreDefaults: false,
            featureIDs: ["CMD-001", "CMD-048"]
        ),
    ]

    static let byKey: [String: SettingDescriptor] = Dictionary(
        uniqueKeysWithValues: (descriptors + supplementaryDescriptors).map { ($0.key, $0) }
    )
}

private typealias Keys = AppSettings.Keys
