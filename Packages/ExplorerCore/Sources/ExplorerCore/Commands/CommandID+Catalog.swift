// Generated from docs/plan/appendix-a-commands.md §2 (command catalog). The descriptions
// (titles, symbols, shortcuts) live in CommandCatalog. Keep in sync with the appendix.

public extension CommandID {
    /// About MacExplorer
    static let appAbout = CommandID("app.about")
    /// Check for Updates…
    static let appCheckForUpdates = CommandID("app.checkForUpdates")
    /// Settings… / Folder Options… (Tools menu) / Options (See more)
    static let appSettings = CommandID("app.settings")
    /// Make MacExplorer the Default File Browser… / Restore Finder as Default…
    static let appMakeDefaultFileBrowser = CommandID("app.makeDefaultFileBrowser")
    /// Services
    static let appServices = CommandID("app.services")
    /// Hide MacExplorer
    static let appHide = CommandID("app.hide")
    /// Hide Others
    static let appHideOthers = CommandID("app.hideOthers")
    /// Show All
    static let appShowAll = CommandID("app.showAll")
    /// Quit MacExplorer
    static let appQuit = CommandID("app.quit")
    /// New MacExplorer Window (Global Shortcut)
    static let appGlobalNewWindow = CommandID("app.globalNewWindow")
    /// Search in MacExplorer (Global Shortcut)
    static let appGlobalSearch = CommandID("app.globalSearch")
    /// New Window
    static let fileNewWindow = CommandID("file.newWindow")
    /// New Folder
    static let fileNewFolder = CommandID("file.newFolder")
    /// New Folder with Selection / New Folder with Selection (%lld Items)
    static let fileNewFolderWithSelection = CommandID("file.newFolderWithSelection")
    /// New
    static let fileNewMenu = CommandID("file.newMenu")
    /// Alias…
    static let fileNewAlias = CommandID("file.newAlias")
    /// Symbolic Link…
    static let fileNewSymbolicLink = CommandID("file.newSymbolicLink")
    /// Hard Link…
    static let fileNewHardLink = CommandID("file.newHardLink")
    /// Text Document
    static let fileNewTextDocument = CommandID("file.newTextDocument")
    /// Rich Text Document
    static let fileNewRichTextDocument = CommandID("file.newRichTextDocument")
    /// Bitmap Image
    static let fileNewBitmapImage = CommandID("file.newBitmapImage")
    /// Compressed (zipped) Folder
    static let fileNewCompressedFolder = CommandID("file.newCompressedFolder")
    /// %@ (template name)
    static let fileNewFromTemplate = CommandID("file.newFromTemplate")
    /// Open Templates Folder
    static let fileOpenTemplatesFolder = CommandID("file.openTemplatesFolder")
    /// Open / Open %lld Items
    static let fileOpen = CommandID("file.open")
    /// Open and Close Window
    static let fileOpenAndCloseWindow = CommandID("file.openAndCloseWindow")
    /// Open in New Tab / Open %lld Folders in New Tabs
    static let fileOpenInNewTab = CommandID("file.openInNewTab")
    /// Open in New Window
    static let fileOpenInNewWindow = CommandID("file.openInNewWindow")
    /// Open With
    static let fileOpenWith = CommandID("file.openWith")
    /// Always Open With
    static let fileAlwaysOpenWith = CommandID("file.alwaysOpenWith")
    /// Choose Another App…
    static let fileChooseAnotherApp = CommandID("file.chooseAnotherApp")
    /// App Store…
    static let fileFindAppInAppStore = CommandID("file.findAppInAppStore")
    /// Edit / Edit with %@
    static let fileEdit = CommandID("file.edit")
    /// Quick Look / Quick Look “%@” / Quick Look %lld Items
    static let fileQuickLook = CommandID("file.quickLook")
    /// Quick Look in Full Screen
    static let fileQuickLookFullScreen = CommandID("file.quickLookFullScreen")
    /// Open File Location / Open Folder Location / Show Original / Show Disk Image
    static let fileOpenFileLocation = CommandID("file.openFileLocation")
    /// Fix Alias…
    static let fileFixAlias = CommandID("file.fixAlias")
    /// Show Package Contents
    static let fileShowPackageContents = CommandID("file.showPackageContents")
    /// Show in Finder
    static let fileShowInFinder = CommandID("file.showInFinder")
    /// DEV-162: lists a folder the user cannot read through the privileged helper, read-only.
    static let fileOpenAsAdministrator = CommandID("file.openAsAdministrator")
    /// DEV-162: adds an ACL entry so that the user can read the folder from now on.
    static let fileGetAccessPermanently = CommandID("file.getAccessPermanently")
    /// Properties…
    static let fileProperties = CommandID("file.properties")
    /// Rename / Rename %lld Items / Rename Volume…
    static let fileRename = CommandID("file.rename")
    /// Batch Rename…
    static let fileBatchRename = CommandID("file.batchRename")
    /// Duplicate
    static let fileDuplicate = CommandID("file.duplicate")
    /// Resume Copy
    static let fileResumeCopy = CommandID("file.resumeCopy")
    /// Resume in Finder
    static let fileResumeInFinder = CommandID("file.resumeInFinder")
    /// Create Alias / Create %lld Aliases
    static let fileCreateAlias = CommandID("file.createAlias")
    /// Pin to Quick Access / Unpin from Quick Access
    static let filePinToQuickAccess = CommandID("file.pinToQuickAccess")
    /// Remove from Quick Access
    static let fileRemoveFromQuickAccess = CommandID("file.removeFromQuickAccess")
    /// Add to Favorites / Remove from Favorites
    static let fileAddToFavorites = CommandID("file.addToFavorites")
    /// Remove from Recent
    static let fileRemoveFromRecent = CommandID("file.removeFromRecent")
    /// Include in Library
    static let fileIncludeInLibrary = CommandID("file.includeInLibrary")
    /// Move to Trash / Move %lld Items to Trash
    static let fileMoveToTrash = CommandID("file.moveToTrash")
    /// Delete Permanently…
    static let fileDeletePermanently = CommandID("file.deletePermanently")
    /// Restore Previous Versions…
    static let fileRestorePreviousVersions = CommandID("file.restorePreviousVersions")
    /// Browse Time Machine Backups…
    static let fileBrowseTimeMachine = CommandID("file.browseTimeMachine")
    /// Remove Properties…
    static let fileRemoveProperties = CommandID("file.removeProperties")
    /// Print…
    static let filePrint = CommandID("file.print")
    /// Customize This Folder…
    static let fileCustomizeFolder = CommandID("file.customizeFolder")
    /// Tags
    static let fileTags = CommandID("file.tags")
    /// Tags…
    static let fileEditTags = CommandID("file.editTags")
    /// Favorite Tag 1 (title = tag name)
    static let fileToggleFavoriteTag1 = CommandID("file.toggleFavoriteTag1")
    /// Favorite Tag 2
    static let fileToggleFavoriteTag2 = CommandID("file.toggleFavoriteTag2")
    /// Favorite Tag 3
    static let fileToggleFavoriteTag3 = CommandID("file.toggleFavoriteTag3")
    /// Favorite Tag 4
    static let fileToggleFavoriteTag4 = CommandID("file.toggleFavoriteTag4")
    /// Favorite Tag 5
    static let fileToggleFavoriteTag5 = CommandID("file.toggleFavoriteTag5")
    /// Favorite Tag 6
    static let fileToggleFavoriteTag6 = CommandID("file.toggleFavoriteTag6")
    /// Favorite Tag 7
    static let fileToggleFavoriteTag7 = CommandID("file.toggleFavoriteTag7")
    /// Remove All Tags
    static let fileRemoveAllTags = CommandID("file.removeAllTags")
    /// Take Ownership…
    static let fileTakeOwnership = CommandID("file.takeOwnership")
    /// Manage File
    static let fileManageFileMenu = CommandID("file.manageFileMenu")
    /// More Options
    static let fileMoreOptionsMenu = CommandID("file.moreOptionsMenu")
    /// Undo / Undo %@
    static let editUndo = CommandID("edit.undo")
    /// Redo / Redo %@
    static let editRedo = CommandID("edit.redo")
    /// Cut / Cut “%@” / Cut %lld Items
    static let editCut = CommandID("edit.cut")
    /// Copy / Copy “%@” / Copy %lld Items
    static let editCopy = CommandID("edit.copy")
    /// Paste / Paste %lld Items / Paste Into Folder
    static let editPaste = CommandID("edit.paste")
    /// Move Item Here / Move %lld Items Here
    static let editMoveItemHere = CommandID("edit.moveItemHere")
    /// Paste Alias
    static let editPasteAlias = CommandID("edit.pasteAlias")
    /// Paste as New File
    static let editPasteAsNewFile = CommandID("edit.pasteAsNewFile")
    /// Paste and Match Style
    static let editPasteAndMatchStyle = CommandID("edit.pasteAndMatchStyle")
    /// Copy as Path
    static let editCopyAsPath = CommandID("edit.copyAsPath")
    /// Copy as Pathname (Unquoted)
    static let editCopyAsPathUnquoted = CommandID("edit.copyAsPathUnquoted")
    /// Copy Path As
    static let editCopyPathAsMenu = CommandID("edit.copyPathAsMenu")
    /// Copy Name
    static let editCopyName = CommandID("edit.copyName")
    /// Copy Name without Extension
    static let editCopyNameWithoutExtension = CommandID("edit.copyNameWithoutExtension")
    /// Copy Parent Folder Path
    static let editCopyParentPath = CommandID("edit.copyParentPath")
    /// Copy Path Relative to Home
    static let editCopyHomeRelativePath = CommandID("edit.copyHomeRelativePath")
    /// Copy as UNC Path
    static let editCopyAsUNCPath = CommandID("edit.copyAsUNCPath")
    /// Copy To
    static let editCopyTo = CommandID("edit.copyTo")
    /// Move To
    static let editMoveTo = CommandID("edit.moveTo")
    /// Copy to Folder…
    static let editCopyToFolder = CommandID("edit.copyToFolder")
    /// Move to Folder…
    static let editMoveToFolder = CommandID("edit.moveToFolder")
    /// Copy to Other Side / Copy → (command bar)
    static let editCopyToOtherSide = CommandID("edit.copyToOtherSide")
    /// Move to Other Side / Move → (command bar)
    static let editMoveToOtherSide = CommandID("edit.moveToOtherSide")
    /// Show Clipboard
    static let editShowClipboard = CommandID("edit.showClipboard")
    /// Select All
    static let selectAll = CommandID("select.all")
    /// Select None
    static let selectNone = CommandID("select.none")
    /// Invert Selection
    static let selectInvert = CommandID("select.invert")
    /// Toggle Selection of Focused Item
    static let selectToggleFocused = CommandID("select.toggleFocused")
    /// View
    static let viewLayoutMenu = CommandID("view.layoutMenu")
    /// Extra Large Icons
    static let viewLayoutExtraLargeIcons = CommandID("view.layoutExtraLargeIcons")
    /// Large Icons
    static let viewLayoutLargeIcons = CommandID("view.layoutLargeIcons")
    /// Medium Icons
    static let viewLayoutMediumIcons = CommandID("view.layoutMediumIcons")
    /// Small Icons
    static let viewLayoutSmallIcons = CommandID("view.layoutSmallIcons")
    /// List
    static let viewLayoutList = CommandID("view.layoutList")
    /// Details
    static let viewLayoutDetails = CommandID("view.layoutDetails")
    /// Tiles
    static let viewLayoutTiles = CommandID("view.layoutTiles")
    /// Content
    static let viewLayoutContent = CommandID("view.layoutContent")
    /// Compact View
    static let viewCompact = CommandID("view.compact")
    /// Zoom In
    static let viewZoomIn = CommandID("view.zoomIn")
    /// Zoom Out
    static let viewZoomOut = CommandID("view.zoomOut")
    /// Actual Size
    static let viewZoomActualSize = CommandID("view.zoomActualSize")
    /// Text Size
    static let viewTextSizeMenu = CommandID("view.textSizeMenu")
    /// Bigger
    static let viewTextBigger = CommandID("view.textBigger")
    /// Smaller
    static let viewTextSmaller = CommandID("view.textSmaller")
    /// Default Size
    static let viewTextDefault = CommandID("view.textDefault")
    /// Show
    static let viewShowMenu = CommandID("view.showMenu")
    /// Navigation Pane
    static let viewNavigationPane = CommandID("view.navigationPane")
    /// Details Pane / Details (command bar)
    static let viewDetailsPane = CommandID("view.detailsPane")
    /// Preview Pane
    static let viewPreviewPane = CommandID("view.previewPane")
    /// Two Folders
    static let viewTwoFolders = CommandID("view.twoFolders")
    /// Swap Sides
    static let viewSwapSides = CommandID("view.swapSides")
    /// Go to Other Side
    static let viewOtherSide = CommandID("view.otherSide")
    /// Make Navigation Pane Wider
    static let viewNavigationPaneWider = CommandID("view.navigationPaneWider")
    /// Make Navigation Pane Narrower
    static let viewNavigationPaneNarrower = CommandID("view.navigationPaneNarrower")
    /// Make Details Pane Wider / Make Preview Pane Wider
    static let viewSidePaneWider = CommandID("view.sidePaneWider")
    /// Make Details Pane Narrower / Make Preview Pane Narrower
    static let viewSidePaneNarrower = CommandID("view.sidePaneNarrower")
    /// Status Bar / Hide Status Bar
    static let viewStatusBar = CommandID("view.statusBar")
    /// Command Bar / Hide Command Bar
    static let viewCommandBar = CommandID("view.commandBar")
    /// Always Show Tab Bar
    static let viewAlwaysShowTabBar = CommandID("view.alwaysShowTabBar")
    /// Item Check Boxes
    static let viewItemCheckBoxes = CommandID("view.itemCheckBoxes")
    /// File Name Extensions
    static let viewFileNameExtensions = CommandID("view.fileNameExtensions")
    /// Hidden Items
    static let viewHiddenItems = CommandID("view.hiddenItems")
    /// Protected Operating System Files
    static let viewProtectedSystemFiles = CommandID("view.protectedSystemFiles")
    /// Hide Selected Items / Unhide Selected Items
    static let viewHideSelected = CommandID("view.hideSelected")
    /// Refresh
    static let viewRefresh = CommandID("view.refresh")
    /// Stop
    static let viewStop = CommandID("view.stop")
    /// Show View Options / Hide View Options
    static let viewViewOptions = CommandID("view.viewOptions")
    /// Customize Command Bar…
    static let viewCustomizeCommandBar = CommandID("view.customizeCommandBar")
    /// Command Bar Labels
    static let viewCommandBarLabels = CommandID("view.commandBarLabels")
    /// Filter
    static let viewFilterMenu = CommandID("view.filterMenu")
    /// Clear All Filters
    static let viewClearFilters = CommandID("view.clearFilters")
    /// Folder View
    static let viewFolderViewMenu = CommandID("view.folderViewMenu")
    /// Always Open in This View
    static let viewAlwaysOpenInThisView = CommandID("view.alwaysOpenInThisView")
    /// Optimize Folder For
    static let viewOptimizeFolderFor = CommandID("view.optimizeFolderFor")
    /// Apply to All Folders of This Type
    static let viewApplyToFolders = CommandID("view.applyToFolders")
    /// Apply to Subfolders
    static let viewApplyToSubfolders = CommandID("view.applyToSubfolders")
    /// Reset This Folder
    static let viewResetFolder = CommandID("view.resetFolder")
    /// Reset All Folders…
    static let viewResetAllFolders = CommandID("view.resetAllFolders")
    /// Expand Folder
    static let viewExpandFolder = CommandID("view.expandFolder")
    /// Collapse Folder
    static let viewCollapseFolder = CommandID("view.collapseFolder")
    /// Expand All Subfolders
    static let viewExpandAllSubfolders = CommandID("view.expandAllSubfolders")
    /// Collapse All Folders
    static let viewCollapseAllFolders = CommandID("view.collapseAllFolders")
    /// Customize Home…
    static let viewCustomizeHome = CommandID("view.customizeHome")
    /// Collection
    static let viewGalleryCollection = CommandID("view.galleryCollection")
    /// Manage Collection…
    static let viewManageCollection = CommandID("view.manageCollection")
    /// Arrange By
    static let viewArrangeBy = CommandID("view.arrangeBy")
    /// Show Free Space in Status Bar
    static let viewStatusBarFreeSpace = CommandID("view.statusBarFreeSpace")
    /// Show Zoom Slider in Status Bar
    static let viewStatusBarZoomSlider = CommandID("view.statusBarZoomSlider")
    /// See More
    static let viewSeeMore = CommandID("view.seeMore")
    /// Sort By / Sort (command bar)
    static let sortMenu = CommandID("sort.menu")
    /// Name
    static let sortByName = CommandID("sort.byName")
    /// Date Modified
    static let sortByDateModified = CommandID("sort.byDateModified")
    /// Type
    static let sortByType = CommandID("sort.byType")
    /// Size
    static let sortBySize = CommandID("sort.bySize")
    /// Date Created
    static let sortByDateCreated = CommandID("sort.byDateCreated")
    /// Tags
    static let sortByTags = CommandID("sort.byTags")
    /// Date Added
    static let sortByDateAdded = CommandID("sort.byDateAdded")
    /// Date Accessed
    static let sortByDateAccessed = CommandID("sort.byDateAccessed")
    /// Date Last Opened
    static let sortByDateLastOpened = CommandID("sort.byDateLastOpened")
    /// %@ (column name)
    static let sortByColumn = CommandID("sort.byColumn")
    /// More…
    static let sortMore = CommandID("sort.more")
    /// Ascending
    static let sortAscending = CommandID("sort.ascending")
    /// Descending
    static let sortDescending = CommandID("sort.descending")
    /// Group By
    static let groupMenu = CommandID("group.menu")
    /// (None)
    static let groupNone = CommandID("group.none")
    /// Name
    static let groupByName = CommandID("group.byName")
    /// Date Modified
    static let groupByDateModified = CommandID("group.byDateModified")
    /// Type
    static let groupByType = CommandID("group.byType")
    /// Size
    static let groupBySize = CommandID("group.bySize")
    /// Date Created
    static let groupByDateCreated = CommandID("group.byDateCreated")
    /// Tags
    static let groupByTags = CommandID("group.byTags")
    /// Date Added
    static let groupByDateAdded = CommandID("group.byDateAdded")
    /// Date Accessed
    static let groupByDateAccessed = CommandID("group.byDateAccessed")
    /// Date Last Opened
    static let groupByDateLastOpened = CommandID("group.byDateLastOpened")
    /// %@ (column name)
    static let groupByColumn = CommandID("group.byColumn")
    /// More…
    static let groupMore = CommandID("group.more")
    /// Ascending
    static let groupAscending = CommandID("group.ascending")
    /// Descending
    static let groupDescending = CommandID("group.descending")
    /// Collapse Group / Expand Group
    static let groupCollapse = CommandID("group.collapse")
    /// Collapse All Groups
    static let groupCollapseAll = CommandID("group.collapseAll")
    /// Expand All Groups
    static let groupExpandAll = CommandID("group.expandAll")
    /// Select All in Group
    static let groupSelectAll = CommandID("group.selectAll")
    /// Columns
    static let columnMenu = CommandID("column.menu")
    /// %@ (column name)
    static let columnToggle = CommandID("column.toggle")
    /// Size Column to Fit
    static let columnSizeToFit = CommandID("column.sizeToFit")
    /// Size All Columns to Fit
    static let columnSizeAllToFit = CommandID("column.sizeAllToFit")
    /// Choose Details… / More…
    static let columnChooseDetails = CommandID("column.chooseDetails")
    /// Reset Columns to Default
    static let columnResetToDefault = CommandID("column.resetToDefault")
    /// Move Column Left
    static let columnMoveLeft = CommandID("column.moveLeft")
    /// Move Column Right
    static let columnMoveRight = CommandID("column.moveRight")
    /// Filter “%@”
    static let columnFilter = CommandID("column.filter")
    /// Back
    static let goBack = CommandID("go.back")
    /// Forward
    static let goForward = CommandID("go.forward")
    /// Up
    static let goUp = CommandID("go.up")
    /// Enclosing Folder in New Tab
    static let goEnclosingInNewTab = CommandID("go.enclosingInNewTab")
    /// History
    static let goHistory = CommandID("go.history")
    /// Recent Folders
    static let goRecentFolders = CommandID("go.recentFolders")
    /// Clear Menu
    static let goClearRecentFolders = CommandID("go.clearRecentFolders")
    /// Frequent Folders
    static let goFrequentFolders = CommandID("go.frequentFolders")
    /// Pinned Folders
    static let goPinnedFolders = CommandID("go.pinnedFolders")
    /// Home
    static let goHome = CommandID("go.home")
    /// Gallery
    static let goGallery = CommandID("go.gallery")
    /// This Mac
    static let goThisMac = CommandID("go.thisMac")
    /// Libraries
    static let goLibraries = CommandID("go.libraries")
    /// Network
    static let goNetwork = CommandID("go.network")
    /// Tags
    static let goTags = CommandID("go.tags")
    /// Trash
    static let goTrash = CommandID("go.trash")
    /// Home Folder
    static let goHomeFolder = CommandID("go.homeFolder")
    /// Desktop
    static let goDesktop = CommandID("go.desktop")
    /// Documents
    static let goDocuments = CommandID("go.documents")
    /// Downloads
    static let goDownloads = CommandID("go.downloads")
    /// Pictures
    static let goPictures = CommandID("go.pictures")
    /// Music
    static let goMusic = CommandID("go.music")
    /// Movies
    static let goMovies = CommandID("go.movies")
    /// Applications
    static let goApplications = CommandID("go.applications")
    /// Utilities
    static let goUtilities = CommandID("go.utilities")
    /// Library
    static let goLibrary = CommandID("go.library")
    /// iCloud Drive
    static let goICloudDrive = CommandID("go.iCloudDrive")
    /// Cloud Storage
    static let goCloudStorage = CommandID("go.cloudStorage")
    /// Recents
    static let goRecents = CommandID("go.recents")
    /// AirDrop
    static let goAirDrop = CommandID("go.airDrop")
    /// Go to Folder…
    static let goGoToFolder = CommandID("go.goToFolder")
    /// Find Command or Folder…
    static let goFindCommandOrFolder = CommandID("go.findCommandOrFolder")
    /// New Tab
    static let tabNew = CommandID("tab.new")
    /// Close Tab
    static let tabClose = CommandID("tab.close")
    /// Close Other Tabs
    static let tabCloseOthers = CommandID("tab.closeOthers")
    /// Close Tabs to the Right
    static let tabCloseToRight = CommandID("tab.closeToRight")
    /// Duplicate Tab
    static let tabDuplicate = CommandID("tab.duplicate")
    /// Reopen Closed Tab / Reopen Closed Window (top entry of the closed-items stack is a window)
    static let tabReopenClosed = CommandID("tab.reopenClosed")
    /// Show Next Tab
    static let tabNext = CommandID("tab.next")
    /// Show Previous Tab
    static let tabPrevious = CommandID("tab.previous")
    /// Go to Tab
    static let tabSelectMenu = CommandID("tab.selectMenu")
    /// Tab 1
    static let tabSelect1 = CommandID("tab.select1")
    /// Tab 2
    static let tabSelect2 = CommandID("tab.select2")
    /// Tab 3
    static let tabSelect3 = CommandID("tab.select3")
    /// Tab 4
    static let tabSelect4 = CommandID("tab.select4")
    /// Tab 5
    static let tabSelect5 = CommandID("tab.select5")
    /// Tab 6
    static let tabSelect6 = CommandID("tab.select6")
    /// Tab 7
    static let tabSelect7 = CommandID("tab.select7")
    /// Tab 8
    static let tabSelect8 = CommandID("tab.select8")
    /// Tab 9 / Last Tab
    static let tabSelect9 = CommandID("tab.select9")
    /// Move Tab to New Window
    static let tabMoveToNewWindow = CommandID("tab.moveToNewWindow")
    /// Merge All Windows
    static let tabMergeAllWindows = CommandID("tab.mergeAllWindows")
    /// Move Tab Left
    static let tabMoveLeft = CommandID("tab.moveLeft")
    /// Move Tab Right
    static let tabMoveRight = CommandID("tab.moveRight")
    /// Minimize
    static let windowMinimize = CommandID("window.minimize")
    /// Minimize All
    static let windowMinimizeAll = CommandID("window.minimizeAll")
    /// Zoom
    static let windowZoom = CommandID("window.zoom")
    /// Enter Full Screen / Exit Full Screen
    static let windowFullScreen = CommandID("window.fullScreen")
    /// Move Window to Main Display
    static let windowMoveToMainDisplay = CommandID("window.moveToMainDisplay")
    /// Gather Windows
    static let windowGatherWindows = CommandID("window.gatherWindows")
    /// Bring All to Front
    static let windowBringAllToFront = CommandID("window.bringAllToFront")
    /// %@ (window title)
    static let windowWindowList = CommandID("window.windowList")
    /// File Operations
    static let windowFileOperations = CommandID("window.fileOperations")
    /// Move Focus to Next Pane
    static let windowFocusNextArea = CommandID("window.focusNextArea")
    /// Move Focus to Previous Pane
    static let windowFocusPreviousArea = CommandID("window.focusPreviousArea")
    /// Show Context Menu
    static let windowShowContextMenu = CommandID("window.showContextMenu")
    /// Close Window
    static let windowCloseWindow = CommandID("window.closeWindow")
    /// Close All Windows
    static let windowCloseAll = CommandID("window.closeAll")
    /// Workspaces
    static let workspaceMenu = CommandID("workspace.menu")
    /// Save Current Tabs
    static let workspaceSaveTabs = CommandID("workspace.saveTabs")
    /// Update with Current Tabs
    static let workspaceUpdate = CommandID("workspace.update")
    /// Workspace 1
    static let workspaceSelect1 = CommandID("workspace.select1")
    /// Workspace 2
    static let workspaceSelect2 = CommandID("workspace.select2")
    /// Workspace 3
    static let workspaceSelect3 = CommandID("workspace.select3")
    /// Workspace 4
    static let workspaceSelect4 = CommandID("workspace.select4")
    /// Workspace 5
    static let workspaceSelect5 = CommandID("workspace.select5")
    /// Workspace 6
    static let workspaceSelect6 = CommandID("workspace.select6")
    /// Workspace 7
    static let workspaceSelect7 = CommandID("workspace.select7")
    /// Workspace 8
    static let workspaceSelect8 = CommandID("workspace.select8")
    /// Workspace 9
    static let workspaceSelect9 = CommandID("workspace.select9")
    /// Open
    static let workspaceOpen = CommandID("workspace.open")
    /// Open in New Window
    static let workspaceOpenInNewWindow = CommandID("workspace.openInNewWindow")
    /// Rename Workspace
    static let workspaceRename = CommandID("workspace.rename")
    /// Symbol
    static let workspaceSymbol = CommandID("workspace.symbol")
    /// Move Workspace Up
    static let workspaceMoveUp = CommandID("workspace.moveUp")
    /// Move Workspace Down
    static let workspaceMoveDown = CommandID("workspace.moveDown")
    /// Delete Workspace…
    static let workspaceDelete = CommandID("workspace.delete")
    /// Edit Address
    static let addressEdit = CommandID("address.edit")
    /// Show Address History
    static let addressShowHistory = CommandID("address.showHistory")
    /// Address Bar
    static let addressMenu = CommandID("address.menu")
    /// Copy Address
    static let addressCopyAddress = CommandID("address.copyAddress")
    /// Copy Address as Text
    static let addressCopyAddressAsText = CommandID("address.copyAddressAsText")
    /// Paste and Go
    static let addressPasteAndGo = CommandID("address.pasteAndGo")
    /// Delete Address Bar History
    static let addressClearHistory = CommandID("address.clearHistory")
    /// Find
    static let searchMenu = CommandID("search.menu")
    /// Find…
    static let searchFind = CommandID("search.find")
    /// Find in This Mac
    static let searchFindInThisMac = CommandID("search.findInThisMac")
    /// Find in “%@”
    static let searchFindInCurrentFolder = CommandID("search.findInCurrentFolder")
    /// Search In
    static let searchScopeMenu = CommandID("search.scopeMenu")
    /// This Mac
    static let searchScopeThisMac = CommandID("search.scopeThisMac")
    /// Current Folder
    static let searchScopeCurrentFolder = CommandID("search.scopeCurrentFolder")
    /// All Subfolders
    static let searchScopeAllSubfolders = CommandID("search.scopeAllSubfolders")
    /// Shared
    static let searchScopeShared = CommandID("search.scopeShared")
    /// Custom…
    static let searchScopeCustom = CommandID("search.scopeCustom")
    /// Search Again In
    static let searchSearchAgainIn = CommandID("search.searchAgainIn")
    /// Search Options
    static let searchOptionsMenu = CommandID("search.optionsMenu")
    /// Date Modified
    static let searchDateModified = CommandID("search.dateModified")
    /// Kind
    static let searchKind = CommandID("search.kind")
    /// Size
    static let searchSize = CommandID("search.size")
    /// Other Properties
    static let searchOtherProperties = CommandID("search.otherProperties")
    /// Advanced Options
    static let searchAdvancedMenu = CommandID("search.advancedMenu")
    /// File Contents
    static let searchIncludeFileContents = CommandID("search.includeFileContents")
    /// System Files
    static let searchIncludeSystemFiles = CommandID("search.includeSystemFiles")
    /// Zipped (Compressed) Folders
    static let searchIncludeZippedFolders = CommandID("search.includeZippedFolders")
    /// Change Indexed Locations…
    static let searchChangeIndexedLocations = CommandID("search.changeIndexedLocations")
    /// Recent Searches
    static let searchRecentSearches = CommandID("search.recentSearches")
    /// Clear Search History
    static let searchClearHistory = CommandID("search.clearHistory")
    /// Save Search…
    static let searchSave = CommandID("search.save")
    /// Copy Search Link
    static let searchCopyLink = CommandID("search.copyLink")
    /// Search Syntax…
    static let searchSyntaxHelp = CommandID("search.syntaxHelp")
    /// Close Search
    static let searchClose = CommandID("search.close")
    /// Search in New Tab
    static let searchInNewTab = CommandID("search.inNewTab")
    /// Navigation Pane
    static let navMenu = CommandID("nav.menu")
    /// Expand to Current Folder
    static let navExpandToCurrentFolder = CommandID("nav.expandToCurrentFolder")
    /// Expand to Open Folder
    static let navExpandToOpenFolder = CommandID("nav.expandToOpenFolder")
    /// Show All Folders
    static let navShowAllFolders = CommandID("nav.showAllFolders")
    /// Show Libraries
    static let navShowLibraries = CommandID("nav.showLibraries")
    /// Show Home
    static let navShowHome = CommandID("nav.showHome")
    /// Show Gallery
    static let navShowGallery = CommandID("nav.showGallery")
    /// Show This Mac
    static let navShowThisMac = CommandID("nav.showThisMac")
    /// Show Network
    static let navShowNetwork = CommandID("nav.showNetwork")
    /// Show Tags
    static let navShowTags = CommandID("nav.showTags")
    /// Show Servers
    static let navShowServers = CommandID("nav.showServers")
    /// Show Workspaces
    static let navShowWorkspaces = CommandID("nav.showWorkspaces")
    /// Show Trash
    static let navShowTrash = CommandID("nav.showTrash")
    /// Navigation Pane Settings…
    static let navSettings = CommandID("nav.settings")
    /// Expand
    static let navExpand = CommandID("nav.expand")
    /// Collapse
    static let navCollapse = CommandID("nav.collapse")
    /// Expand All Below
    static let navExpandAll = CommandID("nav.expandAll")
    /// Collapse All Below
    static let navCollapseAll = CommandID("nav.collapseAll")
    /// Move Up
    static let navMovePinUp = CommandID("nav.movePinUp")
    /// Move Down
    static let navMovePinDown = CommandID("nav.movePinDown")
    /// Restore Default Pinned Folders
    static let navResetDefaultPins = CommandID("nav.resetDefaultPins")
    /// Move Up (a section of the navigation pane)
    static let navMoveSectionUp = CommandID("nav.moveSectionUp")
    /// Move Down (a section of the navigation pane)
    static let navMoveSectionDown = CommandID("nav.moveSectionDown")
    /// Restore Default Section Order
    static let navResetSectionOrder = CommandID("nav.resetSectionOrder")
    /// Import Finder Sidebar Favorites…
    static let navImportFinderFavorites = CommandID("nav.importFinderFavorites")
    /// Rename Tag…
    static let navRenameTag = CommandID("nav.renameTag")
    /// Delete Tag…
    static let navDeleteTag = CommandID("nav.deleteTag")
    /// Tag Color
    static let navTagColor = CommandID("nav.tagColor")
    /// Remove from Navigation Pane
    static let navRemoveFromNavigationPane = CommandID("nav.removeFromNavigationPane")
    /// Share…
    static let shareShare = CommandID("share.share")
    /// Share
    static let shareShareMenu = CommandID("share.shareMenu")
    /// AirDrop
    static let shareAirDrop = CommandID("share.airDrop")
    /// Mail Recipient
    static let shareEmail = CommandID("share.email")
    /// Send To
    static let shareSendToMenu = CommandID("share.sendToMenu")
    /// Compressed (zipped) Folder
    static let shareSendToCompressedFolder = CommandID("share.sendToCompressedFolder")
    /// Desktop (Create Alias) / Create Alias on Desktop
    static let shareSendToDesktop = CommandID("share.sendToDesktop")
    /// Documents
    static let shareSendToDocuments = CommandID("share.sendToDocuments")
    /// Bluetooth Device
    static let shareSendToBluetooth = CommandID("share.sendToBluetooth")
    /// %@ (volume name)
    static let shareSendToVolume = CommandID("share.sendToVolume")
    /// %@ (Send To entry)
    static let shareSendToCustom = CommandID("share.sendToCustom")
    /// Customize Send To…
    static let shareCustomizeSendTo = CommandID("share.customizeSendTo")
    /// Give Access To
    static let shareGiveAccessMenu = CommandID("share.giveAccessMenu")
    /// Remove Access
    static let shareRemoveAccess = CommandID("share.removeAccess")
    /// Specific People…
    static let shareSpecificPeople = CommandID("share.specificPeople")
    /// Advanced Sharing…
    static let shareAdvancedSharing = CommandID("share.advancedSharing")
    /// Compress To / Compress %lld Items To
    static let archiveCompressToMenu = CommandID("archive.compressToMenu")
    /// ZIP File / Compress to ZIP File
    static let archiveCompressToZip = CommandID("archive.compressToZip")
    /// 7z File
    static let archiveCompressTo7z = CommandID("archive.compressTo7z")
    /// TAR File
    static let archiveCompressToTar = CommandID("archive.compressToTar")
    /// Additional Options…
    static let archiveCompressWithOptions = CommandID("archive.compressWithOptions")
    /// Extract All…
    static let archiveExtractAll = CommandID("archive.extractAll")
    /// Extract Here
    static let archiveExtractHere = CommandID("archive.extractHere")
    /// Extract to “%@”
    static let archiveExtractToFolderNamed = CommandID("archive.extractToFolderNamed")
    /// Extract To
    static let archiveExtractToMenu = CommandID("archive.extractToMenu")
    /// Delete from Archive…
    static let archiveDeleteFromArchive = CommandID("archive.deleteFromArchive")
    /// Filename Encoding
    static let archiveFilenameEncoding = CommandID("archive.filenameEncoding")
    /// Image
    static let imageMenu = CommandID("image.menu")
    /// Rotate Left
    static let imageRotateLeft = CommandID("image.rotateLeft")
    /// Rotate Right
    static let imageRotateRight = CommandID("image.rotateRight")
    /// Set as Desktop Picture
    static let imageSetDesktopPicture = CommandID("image.setDesktopPicture")
    /// Convert Image…
    static let imageConvert = CommandID("image.convert")
    /// Create PDF
    static let imageCreatePDF = CommandID("image.createPDF")
    /// Remove Background
    static let imageRemoveBackground = CommandID("image.removeBackground")
    /// Blur Background
    static let imageBlurBackground = CommandID("image.blurBackground")
    /// Erase Objects in Photos…
    static let imageEraseObjects = CommandID("image.eraseObjects")
    /// Visual Look Up
    static let imageVisualLookUp = CommandID("image.visualLookUp")
    /// Add Phone Photos…
    static let imageAddPhonePhotos = CommandID("image.addPhonePhotos")
    /// Import from iPhone or iPad
    static let imageImportFromDevice = CommandID("image.importFromDevice")
    /// Media
    static let mediaMenu = CommandID("media.menu")
    /// Play
    static let mediaPlay = CommandID("media.play")
    /// Play All
    static let mediaPlayAll = CommandID("media.playAll")
    /// Play on AirPlay Device…
    static let mediaPlayOnAirPlay = CommandID("media.playOnAirPlay")
    /// Add to Music Playlist…
    static let mediaAddToMusicPlaylist = CommandID("media.addToMusicPlaylist")
    /// Slide Show
    static let mediaSlideShow = CommandID("media.slideShow")
    /// Drive
    static let driveMenu = CommandID("drive.menu")
    /// Eject / Eject “%@”
    static let driveEject = CommandID("drive.eject")
    /// Eject All
    static let driveEjectAll = CommandID("drive.ejectAll")
    /// Eject for Windows
    static let driveEjectForWindows = CommandID("drive.ejectForWindows")
    /// Mount
    static let driveMount = CommandID("drive.mount")
    /// Disk Image
    static let driveDiskImageMenu = CommandID("drive.diskImageMenu")
    /// Verify
    static let driveVerifyImage = CommandID("drive.verifyImage")
    /// Burn Disc Image…
    static let driveBurnImage = CommandID("drive.burnImage")
    /// New Disk Image from “%@”…
    static let driveNewDiskImageFromFolder = CommandID("drive.newDiskImageFromFolder")
    /// Burn to Disc…
    static let driveBurnToDisc = CommandID("drive.burnToDisc")
    /// Finish Burning
    static let driveFinishBurning = CommandID("drive.finishBurning")
    /// Erase Disc…
    static let driveEraseDisc = CommandID("drive.eraseDisc")
    /// Format…
    static let driveFormat = CommandID("drive.format")
    /// Encrypt “%@”…
    static let driveEncrypt = CommandID("drive.encrypt")
    /// Decrypt “%@”…
    static let driveDecrypt = CommandID("drive.decrypt")
    /// Unlock “%@”…
    static let driveUnlock = CommandID("drive.unlock")
    /// Change Password…
    static let driveChangePassword = CommandID("drive.changePassword")
    /// Check for Errors…
    static let driveFirstAid = CommandID("drive.firstAid")
    /// Clean Up…
    static let driveCleanUp = CommandID("drive.cleanUp")
    /// Open AutoPlay…
    static let driveOpenAutoPlay = CommandID("drive.openAutoPlay")
    /// Import Pictures and Videos…
    static let driveImportPictures = CommandID("drive.importPictures")
    /// Network
    static let networkMenu = CommandID("network.menu")
    /// Connect to Server…
    static let networkConnectToServer = CommandID("network.connectToServer")
    /// Map Network Drive…
    static let networkMapNetworkDrive = CommandID("network.mapNetworkDrive")
    /// Disconnect Network Drive…
    static let networkDisconnectNetworkDrive = CommandID("network.disconnectNetworkDrive")
    /// Add a Network Location…
    static let networkAddNetworkLocation = CommandID("network.addNetworkLocation")
    /// Remove Network Location
    static let networkRemoveNetworkLocation = CommandID("network.removeNetworkLocation")
    /// Disconnect
    static let networkDisconnect = CommandID("network.disconnect")
    /// Connect As…
    static let networkConnectAs = CommandID("network.connectAs")
    /// Forget Password…
    static let networkForgetPassword = CommandID("network.forgetPassword")
    /// Share Screen…
    static let networkShareScreen = CommandID("network.shareScreen")
    /// Remote Desktop…
    static let networkRemoteDesktop = CommandID("network.remoteDesktop")
    /// Connect with SSH…
    static let networkConnectSSH = CommandID("network.connectSSH")
    /// Open Device Webpage
    static let networkOpenDeviceWebpage = CommandID("network.openDeviceWebpage")
    /// Copy Server Address
    static let networkCopyServerAddress = CommandID("network.copyServerAddress")
    /// Reconnect at Login
    static let networkReconnectAtLogin = CommandID("network.reconnectAtLogin")
    /// Network Settings…
    static let networkSettings = CommandID("network.settings")
    /// Servers
    static let serverMenu = CommandID("server.menu")
    /// Show All Servers
    static let serverShowAll = CommandID("server.showAll")
    /// New Server…
    static let serverNew = CommandID("server.new")
    /// New Server Group…
    static let serverNewGroup = CommandID("server.newGroup")
    /// Add to Servers…
    static let serverAdd = CommandID("server.add")
    /// Import from SSH Configuration…
    static let serverImportSSH = CommandID("server.importSSH")
    /// Connect
    static let serverOpen = CommandID("server.open")
    /// Connect Using
    static let serverConnect = CommandID("server.connect")
    /// Connect in New Tab
    static let serverOpenInNewTab = CommandID("server.openInNewTab")
    /// Check Again
    static let serverCheckAgain = CommandID("server.checkAgain")
    /// Disconnect
    static let serverDisconnect = CommandID("server.disconnect")
    /// Copy Address
    static let serverCopyAddress = CommandID("server.copyAddress")
    /// Edit Server…
    static let serverEdit = CommandID("server.edit")
    /// Duplicate Server
    static let serverDuplicate = CommandID("server.duplicate")
    /// Rename
    static let serverRename = CommandID("server.rename")
    /// Use as Default
    static let serverMakeDefault = CommandID("server.makeDefault")
    /// Move Up
    static let serverMoveUp = CommandID("server.moveUp")
    /// Move Down
    static let serverMoveDown = CommandID("server.moveDown")
    /// Remove…
    static let serverRemove = CommandID("server.remove")
    /// Empty Trash…
    static let trashEmpty = CommandID("trash.empty")
    /// Empty Trash on This Volume… / Empty Trash on “%@”…
    static let trashEmptyVolume = CommandID("trash.emptyVolume")
    /// Restore / Restore Selected Items / Restore %lld Items
    static let trashRestore = CommandID("trash.restore")
    /// Restore All Items
    static let trashRestoreAll = CommandID("trash.restoreAll")
    /// Restore To…
    static let trashRestoreTo = CommandID("trash.restoreTo")
    /// Trash Settings…
    static let trashSettings = CommandID("trash.settings")
    /// Show Delete Confirmation
    static let trashShowDeleteConfirmation = CommandID("trash.showDeleteConfirmation")
    /// Cloud Files
    static let cloudMenu = CommandID("cloud.menu")
    /// %@ (provider name)
    static let cloudProviderMenu = CommandID("cloud.providerMenu")
    /// Download Now
    static let cloudDownloadNow = CommandID("cloud.downloadNow")
    /// Always Keep on This Device
    static let cloudKeepOnDevice = CommandID("cloud.keepOnDevice")
    /// Free Up Space
    static let cloudFreeUpSpace = CommandID("cloud.freeUpSpace")
    /// Free Up Space in %@…
    static let cloudFreeUpSpaceInCloud = CommandID("cloud.freeUpSpaceInCloud")
    /// Pause Syncing / Resume Syncing
    static let cloudPauseSync = CommandID("cloud.pauseSync")
    /// Don't Sync This Item
    static let cloudExcludeFromSync = CommandID("cloud.excludeFromSync")
    /// Resolve Conflicts…
    static let cloudResolveConflicts = CommandID("cloud.resolveConflicts")
    /// Open %@
    static let cloudOpenProviderApp = CommandID("cloud.openProviderApp")
    /// iCloud Settings…
    static let cloudICloudSettings = CommandID("cloud.iCloudSettings")
    /// Analyze Disk Space
    static let toolsAnalyzeDiskSpace = CommandID("tools.analyzeDiskSpace")
    /// Open in Terminal
    static let toolsOpenInTerminal = CommandID("tools.openInTerminal")
    /// Open in Terminal (New Tab)
    static let toolsOpenInTerminalTab = CommandID("tools.openInTerminalTab")
    /// Run in Terminal
    static let toolsRunInTerminal = CommandID("tools.runInTerminal")
    /// Run in Terminal as Administrator
    static let toolsRunInTerminalAsAdmin = CommandID("tools.runInTerminalAsAdmin")
    /// Install Font
    static let toolsInstallFont = CommandID("tools.installFont")
    /// Install Font for All Users…
    static let toolsInstallFontForAllUsers = CommandID("tools.installFontForAllUsers")
    /// Check Security…
    static let toolsCheckSecurity = CommandID("tools.checkSecurity")
    /// Open Using Rosetta
    static let toolsOpenUsingRosetta = CommandID("tools.openUsingRosetta")
    /// Add to Dock
    static let toolsAddToDock = CommandID("tools.addToDock")
    /// Uninstall “%@”…
    static let toolsUninstallApp = CommandID("tools.uninstallApp")
    /// AI Actions
    static let toolsIntelligenceMenu = CommandID("tools.intelligenceMenu")
    /// Summarize
    static let toolsSummarize = CommandID("tools.summarize")
    /// Create FAQ
    static let toolsCreateFAQ = CommandID("tools.createFAQ")
    /// Ask About This File…
    static let toolsAskAboutFile = CommandID("tools.askAboutFile")
    /// Quick Actions
    static let toolsQuickActions = CommandID("tools.quickActions")
    /// Custom Actions
    static let toolsCustomActions = CommandID("tools.customActions")
    /// Edit Custom Actions…
    static let toolsEditCustomActions = CommandID("tools.editCustomActions")
    /// Folder Actions Setup…
    static let toolsFolderActionsSetup = CommandID("tools.folderActionsSetup")
    /// `tools.automaticRules`
    static let toolsAutomaticRules = CommandID("tools.automaticRules")
    /// `tools.createRuleForFolder`
    static let toolsCreateRuleForFolder = CommandID("tools.createRuleForFolder")
    /// Libraries
    static let toolsLibrariesMenu = CommandID("tools.librariesMenu")
    /// New Library…
    static let toolsNewLibrary = CommandID("tools.newLibrary")
    /// Manage Library…
    static let toolsManageLibrary = CommandID("tools.manageLibrary")
    /// Set Save Location
    static let toolsSetSaveLocation = CommandID("tools.setSaveLocation")
    /// Optimize Library For
    static let toolsOptimizeLibraryFor = CommandID("tools.optimizeLibraryFor")
    /// Show in Navigation Pane
    static let toolsLibraryShowInNavigationPane = CommandID("tools.libraryShowInNavigationPane")
    /// Change Icon…
    static let toolsChangeLibraryIcon = CommandID("tools.changeLibraryIcon")
    /// Restore Library Settings
    static let toolsRestoreLibrarySettings = CommandID("tools.restoreLibrarySettings")
    /// Delete Library…
    static let toolsDeleteLibrary = CommandID("tools.deleteLibrary")
    /// Restore Default Libraries
    static let toolsRestoreDefaultLibraries = CommandID("tools.restoreDefaultLibraries")
    /// System
    static let toolsSystemMenu = CommandID("tools.systemMenu")
    /// System Settings…
    static let toolsSystemSettings = CommandID("tools.systemSettings")
    /// About This Mac
    static let toolsAboutThisMac = CommandID("tools.aboutThisMac")
    /// Disk Utility
    static let toolsDiskUtility = CommandID("tools.diskUtility")
    /// Activity Monitor
    static let toolsActivityMonitor = CommandID("tools.activityMonitor")
    /// Printers & Scanners…
    static let toolsPrintersAndScanners = CommandID("tools.printersAndScanners")
    /// Sharing Settings…
    static let toolsSharingSettings = CommandID("tools.sharingSettings")
    /// Storage Settings…
    static let toolsStorageSettings = CommandID("tools.storageSettings")
    /// Default Apps…
    static let toolsDefaultApps = CommandID("tools.defaultApps")
    /// Clear History…
    static let toolsClearHistory = CommandID("tools.clearHistory")
    /// Compare
    static let compareMenu = CommandID("compare.menu")
    /// Compare Selected Items / Compare (context menu)
    static let compareSelection = CommandID("compare.selection")
    /// Compare with Remembered Item (the title names it)
    static let compareWithRemembered = CommandID("compare.withRemembered")
    /// Remember for Comparison
    static let compareRemember = CommandID("compare.remember")
    /// Compare with Tab
    static let compareWithTab = CommandID("compare.withTab")
    /// Copy to Left
    static let compareCopyToLeft = CommandID("compare.copyToLeft")
    /// Copy to Right
    static let compareCopyToRight = CommandID("compare.copyToRight")
    /// Previous Difference
    static let comparePreviousDifference = CommandID("compare.previousDifference")
    /// Next Difference
    static let compareNextDifference = CommandID("compare.nextDifference")
    /// Swap Compared Sides
    static let compareSwapSides = CommandID("compare.swapSides")
    /// Comparison Options
    static let compareOptionsMenu = CommandID("compare.optionsMenu")
    /// Ignore White Space
    static let compareIgnoreWhitespace = CommandID("compare.ignoreWhitespace")
    /// Ignore Case
    static let compareIgnoreCase = CommandID("compare.ignoreCase")
    /// Ignore Line Endings
    static let compareIgnoreLineEndings = CommandID("compare.ignoreLineEndings")
    /// Compare Hidden Items
    static let compareIncludeHiddenItems = CommandID("compare.includeHiddenItems")
    /// MacExplorer Help
    static let helpMacExplorerHelp = CommandID("help.macExplorerHelp")
    /// Keyboard Shortcuts
    static let helpKeyboardShortcuts = CommandID("help.keyboardShortcuts")
    /// Shortcut Diagnostics…
    static let helpShortcutDiagnostics = CommandID("help.shortcutDiagnostics")
    /// Coming from Windows
    static let helpComingFromWindows = CommandID("help.comingFromWindows")
    /// What's New in MacExplorer
    static let helpWhatsNew = CommandID("help.whatsNew")
    /// Set Up MacExplorer…
    static let helpSetUp = CommandID("help.setUp")
    /// Collect Diagnostics…
    static let helpCollectDiagnostics = CommandID("help.collectDiagnostics")
    /// Render Window Snapshot
    static let debugRenderSnapshot = CommandID("debug.renderSnapshot")
    /// Dump Model State
    static let debugDumpModelState = CommandID("debug.dumpModelState")
    /// Performance HUD
    static let debugPerformanceHUD = CommandID("debug.performanceHUD")
    /// Reset All Settings…
    static let debugResetAllSettings = CommandID("debug.resetAllSettings")

    // MARK: Decision D-56 additions

    /// Add to Favorite Tags
    static let tagAddToFavorites = CommandID("tag.addToFavorites")
    /// Remove from Favorite Tags
    static let tagRemoveFromFavorites = CommandID("tag.removeFromFavorites")
    /// Preview Anyway
    static let filePreviewAnyway = CommandID("file.previewAnyway")
    /// Uninstall MacExplorer…
    static let helpUninstall = CommandID("help.uninstall")
    /// Show All Items with This Color
    static let searchShowAllWithColor = CommandID("search.showAllWithColor")
    /// Alias of `search.copyLink` (D-56 name; resolved by `CommandCatalog.canonicalID(for:)`)
    static let searchCopySearchLink = CommandID("search.copySearchLink")
}
