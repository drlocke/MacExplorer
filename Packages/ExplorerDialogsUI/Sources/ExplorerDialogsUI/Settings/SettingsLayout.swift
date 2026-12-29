import ExplorerCore
import Foundation

/// How a row of the Settings window edits its key.
public nonisolated enum SettingsControl: Hashable, Sendable {
    /// A switch for a Boolean key.
    case toggle
    /// A switch for a Boolean key shown inverted ("Hide extensions for known file types" edits
    /// `view.showFileNameExtensions`, VIEW-108).
    case invertedToggle
    /// A pop-up button for an enum key.
    case popUp
    /// A radio group for an enum key or a Boolean shown as two choices ("Hidden files and
    /// folders", VIEW-106).
    case radio
    /// A number field with a stepper and the key's unit (`step` per click).
    case number(step: Double)
    /// A dedicated control (system-backed rows, lists, tables, buttons).
    case custom(SettingsCustomControl)
}

/// The dedicated controls of the Settings window, by the row they render.
public nonisolated enum SettingsCustomControl: String, Hashable, Sendable, CaseIterable {
    // General
    /// "Open MacExplorer to:" with Other… and the chosen folder (`general.startLocation`, `.startLocationFolder`).
    case startLocation
    /// "Open MacExplorer at login" (`general.openAtLogin`, `SMAppService`, D-09).
    case openAtLogin
    /// A global shortcut recorder (`general.globalShortcut.openWindow`, `.search`; MENUS-G18).
    case globalShortcut
    /// The navigation click sound (`general.sounds.navigationClickSound`, NAV-G030).
    case navigationClickSound
    /// The read-only language row with "Change in System Settings…" (MAC-G086).
    case language
    // View
    /// Folder views: the explanation, [Apply to Folders] [Reset Folders] and the target line (B.4.5).
    case folderViews
    /// The columns that fill the empty space, with their weights (`view.details.fillWeights`, VIEW-025).
    case columnFillWeights
    // Search
    /// The default scope pop-up with [Use Finder's Setting] (`search.defaultScope`, SEARCH-G006).
    case defaultSearchScope
    /// The Internet search URL template (`search.webSearchURL`, SRCH-013).
    case webSearchURL
    /// The content extractors check list (`search.contentTypes`, SRCH-072).
    case contentTypes
    /// The volumes with their Spotlight status and the index buttons (SRCH-100, SRCH-103).
    case indexTable
    /// The name index locations (`search.nameIndex.locations`, SRCH-106).
    case nameIndexLocations
    // Privacy
    /// [Clear MacExplorer History…] (B.1.4, D-10).
    case clearHistory
    // Navigation
    /// The tag registry editor and the Favorite Tags strip (MAC-G022, MAC-G023).
    case tags
    /// The order of the navigation pane's sections (`navigation.pane.sectionOrder`, PANE-169).
    case navigationSections
    /// The Home sections (`navigation.home.sections`, PANE-040).
    case homeSections
    /// The Gallery collection with [Manage Collection…] (`navigation.gallery.collection`, PANE-059).
    case galleryCollection
    /// [Import Finder Sidebar…] (`nav.importFinderFavorites`, MAC-G030).
    case importFinderSidebar
    // Files
    /// The volumes with their Trash policy (`files.trash.removeImmediately`, DEV-101).
    case trashVolumes
    /// When uploaded files are freed, per cloud (`files.cloud.freeAfterUpload`, DEV-210).
    case cloudSpace
    /// "Limit the Trash size to:" (`files.trash.maxSizeGB`, DEV-101).
    case trashMaxSize
    /// The read-only 30-day row with [Open Finder Settings] (DEV-102).
    case trashAutomaticRemoval
    /// [Customize Templates…] and [Customize Send To…] (OPS-098, DEV-120).
    case newItemsButtons
    /// The commands hidden from context menus (`files.contextMenu.hiddenCommands`, CMD-194).
    case hiddenContextMenuCommands
    /// The preview of the item context menu with the current options (CMD-194).
    case contextMenuPreview
    // Keyboard
    /// The preset pop-up with the confirmation that lists the changes (CMD-000).
    case keyboardPreset
    /// The VoiceOver suggestion shown while VoiceOver runs (D-60, MENUS-G17).
    case voiceOverSuggestion
    /// The searchable shortcut editor with the recorder (CMD-000, MENUS-G15, MENUS-G16).
    case shortcutEditor
    // Accessibility
    /// "Text size:" Follow system or Custom 85 %–225 % (`accessibility.textSize`, A11Y-G080).
    case textSize
    /// [Open System Accessibility Settings…] (A11Y-G140).
    case accessibilitySettingsButton
    // Integrations
    /// An application chooser for a bundle identifier (`integrations.terminalApp`, `.diffTool`, `.securityScannerApp`).
    case application
    /// "Edit with:" per type (`integrations.editors`, DEV-150).
    case editors
    /// [Default Apps…] (`tools.defaultApps`, D-56, DEV-188).
    case defaultAppsButton
    /// The Git repositories (`integrations.git.repositories`, DEV-123).
    case gitRepositories
    /// The explanation shown when Apple Intelligence is unavailable (DEV-137).
    case aiAvailability
    /// The AI actions check list (`integrations.ai.disabledActions`, DEV-131 … DEV-136).
    case aiActions
    /// The custom actions and Shortcuts (CMD-195).
    case quickActions
    // Advanced
    /// The default file manager state with [Make Default] / [Restore Finder] (§7, DEV-192).
    case defaultFileManager
    /// The drive letter table (`advanced.driveLetters`, NAV-053).
    case driveLetters
    /// Maintenance buttons (thumbnail cache, folders, export and import, reset, diagnostics, uninstall).
    case maintenance
}

/// When a row is enabled or shown (Appendix B "enabled with …" notes).
public nonisolated enum SettingsDependency: Hashable, Sendable {
    /// Enabled while `key` has `value` ("enabled with single-click only").
    case enabledWhen(key: String, value: SettingValue)
    /// Shown only while Apple Intelligence is available (`search.naturalLanguage`).
    case requiresAppleIntelligence
    /// Shown only while Apple Intelligence is unavailable (the DEV-137 explanation).
    case requiresNoAppleIntelligence
}

/// One row of the Settings window.
public nonisolated struct SettingsRow: Hashable, Sendable, Identifiable {
    /// The setting key the row edits (`nil` for buttons and informational rows).
    public let key: String?
    /// The control.
    public let control: SettingsControl
    /// When the row is enabled or shown.
    public let dependency: SettingsDependency?
    /// The identifier: the key, else the custom control.
    public var id: String {
        if let key { return key }
        if case .custom(let custom) = control { return custom.rawValue }
        return "row"
    }

    /// A row.
    public init(_ key: String?, _ control: SettingsControl, dependency: SettingsDependency? = nil) {
        self.key = key
        self.control = control
        self.dependency = dependency
    }

    /// The keys the row edits (its key and the keys its dedicated control writes).
    public var keys: [String] {
        switch control {
        case .custom(.startLocation): ["general.startLocation", "general.startLocationFolder"]
        default: key.map { [$0] } ?? []
        }
    }
}

/// A section of a Settings tab: a heading (`settings.section.<tab>.<id>`), rows and an optional
/// footnote.
public nonisolated struct SettingsSection: Hashable, Sendable, Identifiable {
    /// The section identifier within its tab (Appendix B §B.1.3).
    public let sectionID: String
    /// The tab.
    public let tab: SettingsTab
    /// The rows in order.
    public let rows: [SettingsRow]
    /// The key of the footnote shown below the section, if any.
    public let footnoteKey: String?
    /// The key of the subheading shown above the rows ("Files and folders" of the View tab's
    /// Advanced settings).
    public let subheadingKey: String?

    /// A section.
    public init(_ tab: SettingsTab, _ sectionID: String, rows: [SettingsRow], footnoteKey: String? = nil, subheadingKey: String? = nil) {
        self.tab = tab
        self.sectionID = sectionID
        self.rows = rows
        self.footnoteKey = footnoteKey
        self.subheadingKey = subheadingKey
    }

    public var id: String { "\(tab.rawValue).\(sectionID)" }

    /// The heading ("New windows and tabs"); `nil` for button-only
    /// sections without a heading.
    public var title: String? {
        SettingsStrings.sections[id].map(locDynamic)
    }

    /// Every key the section edits.
    public var keys: [String] { rows.flatMap(\.keys) }
}

/// The structure of the Settings window (Appendix B §B.1.3, D-06): tabs, sections in order and
/// the rows in Appendix B order. The forms are built from this table and the catalog
/// descriptors, so the appendix, the store and the window cannot drift (B.5.2).
public nonisolated enum SettingsLayout {
    /// Keys that are in a tab's catalog but edited outside the Settings window.
    public static let keysOutsideTheWindow: Set<String> = ["view.textSizePerLayout"]

    /// The sections of a tab.
    public static func sections(for tab: SettingsTab) -> [SettingsSection] {
        switch tab {
        case .general: general
        case .view: view
        case .search: search
        case .privacy: privacy
        case .navigation: navigation
        case .files: files
        case .keyboard: keyboard
        case .accessibility: accessibility
        case .integrations: integrations
        case .advanced: advanced
        }
    }

    /// Every section of every tab in window order.
    public static var allSections: [SettingsSection] { SettingsTab.allCases.flatMap(sections(for:)) }

    /// The section of a key, if the window shows it.
    public static func section(containing key: String) -> SettingsSection? {
        allSections.first { $0.keys.contains(key) }
    }

    private static func toggles(_ keys: [String]) -> [SettingsRow] { keys.map { SettingsRow($0, .toggle) } }

    // MARK: Tabs

    static let general: [SettingsSection] = [
        SettingsSection(.general, "newWindowsAndTabs", rows: [
            SettingsRow("general.startLocation", .custom(.startLocation)),
            SettingsRow("general.newWindowOpens", .popUp),
            SettingsRow("general.newTabOpens", .popUp),
        ]),
        SettingsSection(.general, "browseFolders", rows: [
            SettingsRow("general.browseFolders", .radio),
            SettingsRow("general.openExternalFoldersInNewTab", .toggle),
            SettingsRow("general.reuseTabShowingFolder", .toggle),
        ]),
        SettingsSection(.general, "clickItems", rows: [
            SettingsRow("general.clickItems", .radio),
            SettingsRow("general.singleClickUnderline", .radio, dependency: .enabledWhen(key: "general.clickItems", value: .string("singleClick"))),
        ]),
        SettingsSection(.general, "tabs", rows: [
            SettingsRow("general.tabs.alwaysShowTabBar", .toggle),
            SettingsRow("general.tabs.newTabPosition", .popUp),
            SettingsRow("general.tabs.openInBackground", .toggle),
            SettingsRow("general.tabs.showParentFolderForSameNames", .toggle),
            SettingsRow("general.tabs.confirmClosingMultipleTabs", .toggle),
        ]),
        SettingsSection(.general, "startup", rows: [
            SettingsRow("general.openAtLogin", .custom(.openAtLogin)),
            SettingsRow("general.keepRunningWithoutWindows", .toggle),
            SettingsRow("general.reopenWindows", .popUp),
            SettingsRow("general.restoreTabHistory", .toggle),
            SettingsRow("general.offerReopenAfterCrash", .toggle),
        ]),
        SettingsSection(.general, "globalShortcuts", rows: [
            SettingsRow("general.globalShortcut.openWindow", .custom(.globalShortcut)),
            SettingsRow("general.globalShortcut.opens", .popUp),
            SettingsRow("general.globalShortcut.search", .custom(.globalShortcut)),
        ]),
        SettingsSection(.general, "windows", rows: toggles([
            "general.windows.rememberPositionsPerDisplayArrangement", "general.windows.moveBackOnReconnect",
            "general.windows.minimizeOnDisconnect", "general.windows.alwaysShowToolbarInFullScreen",
        ])),
        SettingsSection(.general, "notifications", rows: toggles([
            "general.notifications.operationsFinished", "general.notifications.driveCanBeRemoved",
            "general.notifications.networkDrivesNotReconnected", "general.sounds.trash", "general.sounds.navigationClick",
        ]) + [
            SettingsRow("general.sounds.navigationClickSound", .custom(.navigationClickSound),
                        dependency: .enabledWhen(key: "general.sounds.navigationClick", value: .bool(true))),
        ]),
        SettingsSection(.general, "language", rows: [SettingsRow(nil, .custom(.language))]),
    ]

    /// The "Advanced settings" rows of the View tab, in the Windows order (VIEW-128).
    public static let viewAdvancedKeys = [
        "view.alwaysShowIcons", "view.compactView", "view.fileIconOnThumbnails", "view.folderTipSize", "view.fullPathInTitle",
        "view.windowPreloading", "view.showHiddenItems", "view.hideEmptyDrives", "view.showFileNameExtensions",
        "view.hideFolderMergeConflicts", "view.hideProtectedSystemFiles", "view.showDeviceIdentifiers", "view.colorCompressedEncrypted",
        "view.showInfoTips", "view.showRichPreviews", "view.showStatusBar", "view.itemCheckBoxes", "view.typingInList",
    ]

    static let view: [SettingsSection] = [
        SettingsSection(.view, "folderViews", rows: [
            SettingsRow(nil, .custom(.folderViews)),
            SettingsRow("view.rememberFolderViews", .toggle),
            SettingsRow("view.autoDetectFolderType", .toggle),
        ]),
        SettingsSection(.view, "advanced", rows: viewAdvancedKeys.map { key in
            switch key {
            case "view.showHiddenItems", "view.typingInList": SettingsRow(key, .radio)
            case "view.showFileNameExtensions": SettingsRow(key, .invertedToggle)
            case "view.windowPreloading":
                SettingsRow(key, .toggle, dependency: .enabledWhen(key: "general.keepRunningWithoutWindows", value: .bool(true)))
            default: SettingsRow(key, .toggle)
            }
        }, subheadingKey: locKey("settings.section.view.advanced.filesAndFolders")),
        SettingsSection(.view, "sorting", rows: [
            SettingsRow("view.keepFoldersOnTop", .toggle),
            SettingsRow("view.naturalSort", .toggle),
            SettingsRow("view.sizeUnits", .popUp),
            SettingsRow("view.sizeColumnFormat", .popUp),
            SettingsRow("view.dateFormat", .popUp),
            SettingsRow("view.calculateFolderSizes", .toggle),
            SettingsRow("view.truncateInMiddle", .toggle),
            SettingsRow("view.highlightOnHover", .toggle),
        ]),
        SettingsSection(.view, "details", rows: toggles([
            "view.details.disclosureTriangles", "view.details.rememberExpandedFolders", "view.details.alternatingRows",
            "view.details.fitColumnsToWindow",
        ]) + [
            SettingsRow("view.details.fillEmptySpace", .toggle, dependency: .enabledWhen(key: "view.details.fitColumnsToWindow", value: .bool(false))),
            SettingsRow("view.details.fillWeights", .custom(.columnFillWeights),
                        dependency: .enabledWhen(key: "view.details.fillEmptySpace", value: .bool(true))),
        ]),
        SettingsSection(.view, "icons", rows: toggles([
            "view.icons.folderContentPreviews", "view.icons.tagDots", "view.icons.quarantineBadge", "view.icons.brokenAliasBadge",
            "view.icons.videoDurationBadge",
        ])),
        SettingsSection(.view, "statusBar", rows: toggles(["view.statusBar.freeSpace", "view.statusBar.iconSizeSlider", "view.statusBar.backgroundActivity"])),
        SettingsSection(.view, "preview", rows: [
            SettingsRow("view.preview.blockDownloadedWebFiles", .toggle),
            SettingsRow("view.preview.multipleSelection", .popUp),
            SettingsRow("view.preview.folderContents", .toggle),
            SettingsRow("view.preview.showWithDetailsPane", .toggle),
            SettingsRow("view.quickLook.scope", .popUp),
            SettingsRow("view.quickLook.downloadCloudFiles", .toggle),
        ]),
        SettingsSection(.view, "network", rows: toggles([
            "view.network.thumbnails", "view.network.folderPreviews", "view.network.customIcons", "view.network.countFolderItems",
            "view.network.readContentsForColumns",
        ]) + [SettingsRow("view.network.previewAutoLoadLimitMB", .number(step: 10))],
        footnoteKey: locKey("settings.footnote.view.network")),
    ]

    static let search: [SettingsSection] = [
        SettingsSection(.search, "howToSearch", rows: toggles(["search.bypassIndex"])),
        SettingsSection(.search, "nonIndexed", rows: toggles([
            "search.includeSystemFiles", "search.includeCompressedFiles", "search.alwaysSearchContents", "search.thisMacIncludesNonIndexedDrives",
        ]) + [SettingsRow("search.contentFileSizeLimitMB", .number(step: 10))]),
        SettingsSection(.search, "scope", rows: [
            SettingsRow("search.defaultScope", .custom(.defaultSearchScope)),
            SettingsRow("search.thisMacPersonalFoldersOnly", .toggle),
            SettingsRow("search.tagViewsIncludeServers", .toggle),
            SettingsRow("search.webSearchURL", .custom(.webSearchURL)),
        ]),
        SettingsSection(.search, "typing", rows: toggles([
            "search.resultsWhileTyping", "search.fileSuggestions", "search.colorFilters", "search.highlightMatches", "search.liveResults",
        ])),
        SettingsSection(.search, "matching", rows: [
            SettingsRow("search.nameMatching", .popUp),
            SettingsRow("search.fuzzyNames", .toggle),
            SettingsRow("search.distinguishDiacritics", .toggle),
            SettingsRow("search.verifyExactPhrases", .toggle),
            SettingsRow("search.contentTypes", .custom(.contentTypes)),
            SettingsRow("search.textInImages", .toggle),
            SettingsRow("search.naturalLanguage", .toggle, dependency: .requiresAppleIntelligence),
        ]),
        SettingsSection(.search, "index", rows: [
            SettingsRow(nil, .custom(.indexTable)),
            SettingsRow("search.nonIndexedNotice", .toggle),
            SettingsRow("search.nameIndex.enabled", .toggle),
            SettingsRow("search.nameIndex.locations", .custom(.nameIndexLocations),
                        dependency: .enabledWhen(key: "search.nameIndex.enabled", value: .bool(true))),
            SettingsRow("search.nameIndex.addFrequentLocations", .toggle,
                        dependency: .enabledWhen(key: "search.nameIndex.enabled", value: .bool(true))),
        ]),
    ]

    static let privacy: [SettingsSection] = [
        SettingsSection(.privacy, "home", rows: toggles([
            "privacy.showRecentFiles", "privacy.showFrequentFolders", "privacy.includeOtherAppsRecents", "privacy.includeICloudFiles",
            "privacy.showRecommended",
        ])),
        SettingsSection(.privacy, "history", rows: toggles(["privacy.saveSearchHistory", "privacy.saveAddressHistory"])),
        SettingsSection(.privacy, "clearHistory", rows: [SettingsRow(nil, .custom(.clearHistory))], footnoteKey: locKey("settings.footnote.privacy.clearHistory")),
    ]

    static let navigation: [SettingsSection] = [
        SettingsSection(.navigation, "pane", rows: toggles([
            "navigation.pane.alwaysShowAvailabilityStatus", "navigation.pane.expandToOpenFolder", "navigation.pane.showAllFolders",
            "navigation.pane.showLibraries", "navigation.pane.showNetwork", "navigation.pane.showThisMac", "navigation.pane.showHome",
            "navigation.pane.showGallery", "navigation.pane.showCloudProviders", "navigation.pane.showQuickAccess",
            "navigation.pane.removableDrivesAtTopLevel", "navigation.pane.showTags", "navigation.pane.showRecentTags",
            "navigation.pane.showTrash", "navigation.pane.showWorkspaces", "navigation.pane.showServers",
            "navigation.pane.showDevices", "navigation.pane.showSystemRoot",
        ]) + [
            SettingsRow("navigation.pane.layout", .radio),
            SettingsRow("navigation.pane.sectionStyle", .popUp),
            SettingsRow("navigation.pane.sectionOrder", .custom(.navigationSections)),
            SettingsRow("navigation.pane.iconStyle", .popUp),
            SettingsRow("navigation.pane.disclosureTriangles", .popUp),
            SettingsRow("navigation.pane.archivesAsFolders", .toggle),
            SettingsRow("navigation.pane.thisMacLabel", .popUp),
        ]),
        SettingsSection(.navigation, "tags", rows: [SettingsRow(nil, .custom(.tags))]),
        SettingsSection(.navigation, "thisMacNetwork", rows: toggles([
            "navigation.thisMac.showFolders", "navigation.thisMac.showAllVolumes", "navigation.network.showHiddenShares",
        ])),
        SettingsSection(.navigation, "addressBar", rows: [
            SettingsRow("navigation.addressBar.style", .popUp),
            SettingsRow("navigation.addressBar.suggestions", .toggle),
            SettingsRow("navigation.addressBar.inlineCompletion", .toggle),
            SettingsRow("navigation.addressBar.tabCompletion", .toggle),
            SettingsRow("navigation.addressBar.networkPathStyle", .popUp),
            SettingsRow("navigation.addressBar.serversUnderNetwork", .toggle),
            SettingsRow("navigation.abbreviateHome", .toggle),
        ]),
        SettingsSection(.navigation, "home", rows: [
            SettingsRow("navigation.home.frequentFolderLimit", .number(step: 1)),
            SettingsRow("navigation.home.recentFileLimit", .number(step: 5)),
            SettingsRow("navigation.home.sections", .custom(.homeSections)),
            SettingsRow("navigation.home.tagFavoriteFiles", .toggle),
        ]),
        SettingsSection(.navigation, "gallery", rows: [
            SettingsRow("navigation.gallery.collection", .custom(.galleryCollection)),
            SettingsRow("navigation.gallery.includePhotosLibrary", .toggle),
            SettingsRow("navigation.gallery.playVideosOnHover", .toggle),
        ]),
        SettingsSection(.navigation, "importFinderSidebar", rows: [SettingsRow(nil, .custom(.importFinderSidebar))]),
    ]

    static let files: [SettingsSection] = [
        SettingsSection(.files, "copyMove", rows: [
            SettingsRow("files.parallelJobsPerVolume", .number(step: 1)),
            SettingsRow("files.copiesGetNewCreationDate", .toggle),
            SettingsRow("files.avoidAppleDoubleFiles", .toggle),
            SettingsRow("files.windowsInvalidCharacters", .popUp),
            SettingsRow("files.confirmOpeningMoreThan", .number(step: 1)),
            SettingsRow("files.warnBeforeDropBox", .toggle),
        ]),
        SettingsSection(.files, "deleteTrash", rows: [
            SettingsRow("files.confirmTrash", .toggle),
            SettingsRow("files.trash.removeImmediately", .custom(.trashVolumes)),
            SettingsRow("files.trash.removableDrives", .popUp),
            SettingsRow("files.trash.ejectWithItems", .popUp),
            SettingsRow("files.trash.showDisconnectedDriveNote", .toggle),
            SettingsRow("files.trash.showOtherComputersItems", .toggle),
            SettingsRow("files.trash.maxSizeGB", .custom(.trashMaxSize)),
            SettingsRow("files.trash.doubleClick", .popUp),
            SettingsRow("files.iCloud.warnBeforeRemoving", .toggle),
            SettingsRow("files.ejectRemovesMacHelperFiles", .toggle),
            SettingsRow(nil, .custom(.trashAutomaticRemoval)),
        ]),
        SettingsSection(.files, "cloud", rows: [SettingsRow("files.cloud.freeAfterUpload", .custom(.cloudSpace))]),
        SettingsSection(.files, "names", rows: [
            SettingsRow("files.copyNaming", .popUp),
            SettingsRow("files.aliasKind", .popUp),
            SettingsRow("files.warnOnExtensionChange", .toggle),
            SettingsRow("files.avoidDoubleExtension", .toggle),
            SettingsRow("files.windowsNameRulesEverywhere", .toggle),
            SettingsRow("files.internetShortcutFormat", .popUp),
        ]),
        SettingsSection(.files, "copyAsPath", rows: [
            SettingsRow("files.copyAsPath.format", .popUp),
            SettingsRow("files.copyAsPath.abbreviateHome", .toggle),
        ]),
        SettingsSection(.files, "newItems", rows: [SettingsRow(nil, .custom(.newItemsButtons))], footnoteKey: locKey("settings.footnote.files.newItems")),
        SettingsSection(.files, "archives", rows: [
            SettingsRow("files.archives.open", .popUp),
            SettingsRow("files.archives.extraExtractCommands", .toggle),
            SettingsRow("files.archives.hideMacMetadata", .toggle),
            SettingsRow("files.archives.includeMacMetadata", .toggle),
            SettingsRow("files.archives.storeSymlinks", .toggle),
            SettingsRow("files.diskImages.open", .popUp),
            SettingsRow("files.diskImages.verify", .toggle),
        ]),
        SettingsSection(.files, "dragDrop", rows: toggles(["files.drag.showDropDescription", "files.drag.springLoadedFolders", "files.drag.dropTray"])),
        SettingsSection(.files, "undo", rows: [SettingsRow("files.undoLevels", .number(step: 10))]),
        SettingsSection(.files, "contextMenus", rows: [
            SettingsRow("files.contextMenu.style", .radio),
            SettingsRow("files.contextMenu.groupManageFile", .toggle),
            SettingsRow("files.contextMenu.clipboardCommands", .radio),
            SettingsRow("files.contextMenu.propertiesAtBottom", .toggle),
            SettingsRow("files.contextMenu.quickActions", .radio),
            SettingsRow("files.contextMenu.macAdditions", .toggle),
            SettingsRow("files.contextMenu.hiddenCommands", .custom(.hiddenContextMenuCommands)),
            SettingsRow(nil, .custom(.contextMenuPreview)),
        ]),
    ]

    static let keyboard: [SettingsSection] = [
        SettingsSection(.keyboard, "shortcuts", rows: [
            SettingsRow("keyboard.preset", .custom(.keyboardPreset)),
            SettingsRow("keyboard.returnKeyRenames", .toggle),
            SettingsRow("keyboard.deleteKeyAction", .popUp),
            SettingsRow("keyboard.commandYAction", .popUp),
            SettingsRow("keyboard.commandNineSelectsLastTab", .toggle),
            SettingsRow("keyboard.avoidVoiceOverKeys", .toggle),
            SettingsRow(nil, .custom(.voiceOverSuggestion)),
        ]),
        SettingsSection(.keyboard, "mouse", rows: [
            SettingsRow("keyboard.optionDoubleClick", .popUp),
            SettingsRow("keyboard.alwaysAskOnDrop", .toggle),
        ]),
        SettingsSection(.keyboard, "customize", rows: [SettingsRow("keyboard.bindingOverrides", .custom(.shortcutEditor))]),
    ]

    static let accessibility: [SettingsSection] = [
        SettingsSection(.accessibility, "text", rows: [
            SettingsRow("accessibility.textSize", .custom(.textSize)),
            SettingsRow("accessibility.increaseTextContrast", .popUp),
        ]),
        SettingsSection(.accessibility, "voiceOver", rows: [
            SettingsRow("accessibility.itemDescriptions", .popUp),
        ] + toggles([
            "accessibility.speakExtensions", "accessibility.announceOperations", "accessibility.announceProgress",
            "accessibility.announceFolderChanges", "accessibility.announceSearchResults", "accessibility.announceSelection",
            "accessibility.announceForOtherScreenReaders",
        ])),
        SettingsSection(.accessibility, "keyboardPointer", rows: [
            SettingsRow("accessibility.infoTipsForKeyboardFocus", .toggle),
            SettingsRow("accessibility.typeAheadDelay", .number(step: 0.5)),
            SettingsRow("accessibility.renameByClickingName", .toggle),
            SettingsRow("accessibility.springLoading", .popUp),
            SettingsRow("accessibility.dragLabelSize", .popUp),
        ]),
        SettingsSection(.accessibility, "motion", rows: [SettingsRow("accessibility.reduceMotion", .popUp)]),
        SettingsSection(.accessibility, "systemSettings", rows: [SettingsRow(nil, .custom(.accessibilitySettingsButton))]),
    ]

    static let integrations: [SettingsSection] = [
        SettingsSection(.integrations, "apps", rows: [
            SettingsRow("integrations.terminalApp", .custom(.application)),
            SettingsRow("integrations.editors", .custom(.editors)),
            SettingsRow("integrations.diffTool", .custom(.application)),
            SettingsRow("integrations.securityScannerApp", .custom(.application)),
            SettingsRow("integrations.screenSharingApp", .popUp),
            SettingsRow(nil, .custom(.defaultAppsButton)),
        ]),
        SettingsSection(.integrations, "sourceControl", rows: [
            SettingsRow("integrations.git.detectRepositories", .toggle),
            SettingsRow("integrations.git.repositories", .custom(.gitRepositories)),
            SettingsRow("integrations.git.showStatus", .toggle),
        ]),
        SettingsSection(.integrations, "ai", rows: [
            // DEV-130: the Vision actions (Remove Background, Blur Background, Visual Look Up)
            // never need Apple Intelligence, so the switch and the list are always shown; the
            // actions that do are disabled with the DEV-137 explanation while it is unavailable.
            SettingsRow(nil, .custom(.aiAvailability), dependency: .requiresNoAppleIntelligence),
            SettingsRow("integrations.ai.enabled", .toggle),
            SettingsRow("integrations.ai.disabledActions", .custom(.aiActions)),
        ]),
        SettingsSection(.integrations, "autoPlay", rows: [
            SettingsRow("integrations.autoPlay.enabled", .toggle),
            SettingsRow("integrations.autoPlay.removableDrive", .popUp,
                        dependency: .enabledWhen(key: "integrations.autoPlay.enabled", value: .bool(true))),
            SettingsRow("integrations.autoPlay.memoryCard", .popUp,
                        dependency: .enabledWhen(key: "integrations.autoPlay.enabled", value: .bool(true))),
        ]),
        SettingsSection(.integrations, "finder", rows: toggles(["integrations.finder.useFinderVisibilitySettings", "integrations.finder.addPinsToFinderSidebar"])),
        SettingsSection(.integrations, "quickActions", rows: [SettingsRow(nil, .custom(.quickActions))]),
    ]

    static let advanced: [SettingsSection] = [
        SettingsSection(.advanced, "defaultFileManager", rows: [SettingsRow("advanced.defaultFileManager", .custom(.defaultFileManager))],
                        footnoteKey: locKey("settings.footnote.advanced.defaultFileManager")),
        SettingsSection(.advanced, "performance", rows: [SettingsRow("advanced.viewSettingsLimit", .number(step: 1_000))]),
        SettingsSection(.advanced, "compatibility", rows: [
            SettingsRow("advanced.interpretDriveLetters", .toggle),
            SettingsRow("advanced.driveLetters", .custom(.driveLetters),
                        dependency: .enabledWhen(key: "advanced.interpretDriveLetters", value: .bool(true))),
        ]),
        SettingsSection(.advanced, "updates", rows: [SettingsRow("advanced.checkForUpdates", .toggle)],
                        footnoteKey: locKey("settings.footnote.advanced.updates")),
        SettingsSection(.advanced, "maintenance", rows: [SettingsRow(nil, .custom(.maintenance))]),
    ]
}
