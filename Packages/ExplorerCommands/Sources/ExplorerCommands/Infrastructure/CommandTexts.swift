import ExplorerSystem
import Foundation

/// The localized texts of the command handlers' alerts, confirmations and feedback (English and
/// German in `ExplorerCommands.xcstrings`, D-12: informal „du“, German ellipsis „ …“).
nonisolated enum CommandTexts {
    // MARK: Updates (MAC-G070)

    /// "Check for updates automatically?"
    static var updateConsentQuestion: String { loc("update.consent.question") }
    /// What the automatic check sends and where to change it.
    static var updateConsentDetail: String { loc("update.consent.detail") }
    /// "Check Automatically"
    static var updateConsentAllow: String { loc("update.consent.allow") }
    /// "Don't Check"
    static var updateConsentDeny: String { loc("update.consent.deny") }
    /// "MacExplorer %@ is available"
    static func updateAvailable(_ version: String) -> String { loc("update.available.question \(version)") }
    /// "You have version %@. MacExplorer downloads the update, quits and opens again."
    static func updateAvailableDiskImage(current: String) -> String { loc("update.available.diskImage \(current)") }
    /// "You have version %@. MacExplorer quits, Homebrew installs the update and MacExplorer opens again."
    static func updateAvailableHomebrew(current: String) -> String { loc("update.available.homebrew \(current)") }
    /// "What's new:"
    static var updateWhatsNew: String { loc("update.available.whatsNew") }
    /// "Install and Relaunch"
    static var updateInstall: String { loc("update.button.install") }
    /// "Remind Me Later"
    static var updateRemindLater: String { loc("update.button.later") }
    /// "Skip This Version"
    static var updateSkip: String { loc("update.button.skip") }
    /// "Open Release Page"
    static var updateOpenReleasePage: String { loc("update.button.releasePage") }
    /// "MacExplorer is up to date"
    static var updateUpToDate: String { loc("update.upToDate.message") }
    /// "Version %@ is the latest version."
    static func updateUpToDateDetail(_ version: String) -> String { loc("update.upToDate.detail \(version)") }
    /// "Downloading MacExplorer %@…"
    static func updateDownloading(_ version: String) -> String { loc("update.downloading \(version)") }
    /// "Couldn't check for updates"
    static var updateCheckFailed: String { loc("update.checkFailed.message") }
    /// "The update couldn't be installed"
    static var updateInstallFailed: String { loc("update.installFailed.message") }

    /// Why checking or installing failed, for the alert's informative text.
    static func updateFailure(_ failure: UpdateFailure) -> String {
        switch failure.reason {
        case .network: loc("update.failure.network")
        case .noRelease: loc("update.failure.noRelease")
        case .unsupportedBuild: loc("update.failure.unsupportedBuild")
        case .checksumMismatch: loc("update.failure.checksum")
        case .signatureMismatch: loc("update.failure.signature")
        case .notWritable(let folder): loc("update.failure.notWritable \(FileManager.default.displayName(atPath: folder.path))")
        case .installerFailed: loc("update.failure.installer")
        }
    }

    // MARK: App

    /// "The service “%@” couldn’t be performed."
    static func serviceFailed(_ name: String) -> String { loc("command.service.failed \(name)") }
    /// "Make MacExplorer the default file browser?"
    static var makeDefaultQuestion: String { loc("defaultBrowser.make.question") }
    /// What changes and what stays with Finder (DEV-192).
    static func makeDefaultDetail(changes: String, stays: String) -> String { loc("defaultBrowser.make.detail \(changes) \(stays)") }
    /// "Make Default".
    static var makeDefaultButton: String { loc("defaultBrowser.make.button") }
    /// macOS refused the folder handler; MacExplorer handles reveal requests only.
    static var makeDefaultRevealOnly: String { loc("defaultBrowser.make.revealOnly") }
    /// "Restore Finder as the default file browser?"
    static var restoreFinderQuestion: String { loc("defaultBrowser.restore.question") }
    /// What restoring Finder changes.
    static var restoreFinderDetail: String { loc("defaultBrowser.restore.detail") }
    /// "Restore Finder".
    static var restoreFinderButton: String { loc("defaultBrowser.restore.button") }

    // MARK: Files

    /// "The App Store can’t search for an app for this item."
    static var appStoreUnavailable: String { loc("open.appStore.unavailable") }
    /// "There is no application set to open the document “%@”." (DEV-189).
    static func noApplicationMessage(_ name: String) -> String { loc("open.noApplication.message \(name)") }
    /// "Choose an application, or search the App Store for one."
    static var noApplicationDetail: String { loc("open.noApplication.detail") }
    /// "Choose Application…".
    static var chooseApplicationButton: String { loc("open.noApplication.choose") }
    /// "App Store…".
    static var appStoreButton: String { loc("open.noApplication.appStore") }

    // MARK: Clipboard

    /// "Nothing to paste" (A11Y-G121).
    static var nothingToPaste: String { loc("clipboard.nothingToPaste") }
    /// "Select the items to copy first." / "Select the items to move first." (TAB-084).
    static func selectItemsForOtherSide(moving: Bool) -> String { moving ? loc("otherSide.selectToMove") : loc("otherSide.selectToCopy") }
    /// "Both sides show the same folder."
    static var sidesShowSameFolder: String { loc("otherSide.sameFolder") }
    /// "The other side cannot take files."
    static var otherSideTakesNoFiles: String { loc("otherSide.noDestination") }

    // MARK: Comparing (CMP-008, CMP-011)

    /// "Compare with “Offer.md”".
    static func compareWith(_ name: String) -> String { loc("compare.with \(name)") }
    /// "“Offer.md” remembered. Choose Compare with “Offer.md” on another item."
    static func compareRemembered(_ name: String) -> String { loc("compare.remembered \(name)") }
    /// "Select two items to compare them."
    static var compareSelectTwo: String { loc("compare.selectTwo") }
    /// "Two folders or two files can be compared, not a folder with a file."
    static var compareSameKind: String { loc("compare.sameKind") }
    /// "Select the items to copy first."
    static var compareSelectPairs: String { loc("otherSide.selectToCopy") }
    /// "Nothing to copy: the items are the same or missing on this side."
    static var compareNothingToCopy: String { loc("compare.nothingToCopy") }

    // MARK: Servers (SRV-001 … SRV-010)

    /// "Open" for a group.
    static var openServerGroup: String { loc("server.group.open") }
    /// "Open in New Tab" for a group.
    static var openServerGroupInNewTab: String { loc("server.group.openInNewTab") }
    /// "“web1” added to the servers".
    static func serverAdded(_ name: String) -> String { loc("server.added \(name)") }
    /// "web1: Reachable".
    static func serverChecked(_ name: String, _ status: String) -> String { loc("servers.feedback.checked \(name) \(status)") }
    /// "Reachable: 2 of 3 servers".
    static func serversChecked(reachable: Int, of count: Int) -> String { loc("servers.feedback.checkedAll \(reachable) \(count)") }
    /// "3 servers added".
    static func serversImported(_ count: Int) -> String { loc("server.imported \(count)") }
    /// The name of a new group until the user types one.
    static var newServerGroupName: String { loc("server.group.newName") }
    /// "Remove “web1” from the list?"
    static func removeServerQuestion(_ name: String) -> String { loc("server.remove.question \(name)") }
    /// "Remove the group “Work” from the list?"
    static func removeServerGroupQuestion(_ name: String) -> String { loc("server.remove.group \(name)") }
    /// "It contains 3 servers. You can keep them in the list without a group or remove them too. …"
    static func removeServerGroupDetail(servers: Int) -> String { loc("server.remove.group.detail \(servers)") }
    /// "Remove Group Only": its servers stay in the list.
    static var removeServerGroupOnlyButton: String { loc("server.remove.group.only") }
    /// "Remove Group and Servers".
    static var removeServerGroupAndServersButton: String { loc("server.remove.group.all") }
    /// Only the entry goes.
    static var removeServerDetail: String { loc("server.remove.detail") }
    /// "Its saved password is deleted from the keychain."
    static var removeServerPasswords: String { loc("server.remove.passwords") }
    /// "“nas” didn't accept the saved password. You can change it with Edit…."
    static func savedPasswordRefused(_ server: String) -> String { loc("server.password.refused \(server)") }
    /// "Remove".
    static var removeServerButton: String { loc("server.remove.button") }
    /// No host to import.
    static var noSSHHosts: String { loc("server.import.empty") }
    /// Where the hosts are looked for.
    static var noSSHHostsDetail: String { loc("server.import.empty.detail") }

    // MARK: Workspaces (TAB-085, TAB-086)

    /// "Update “Taxes” with Current Tabs".
    static func updateWorkspace(_ name: String) -> String { loc("workspace.update \(name)") }
    /// "Workspace “Taxes” updated".
    static func workspaceUpdated(_ name: String) -> String { loc("workspace.updated \(name)") }
    /// "Tabs saved as workspace “Taxes”".
    static func workspaceSaved(_ name: String) -> String { loc("workspace.saved \(name)") }
    /// "Delete the workspace “Taxes”?"
    static func deleteWorkspaceQuestion(_ name: String) -> String { loc("workspace.delete.question \(name)") }
    /// "The folders and files in it are not changed."
    static var deleteWorkspaceDetail: String { loc("workspace.delete.detail") }
    /// "Delete".
    static var deleteWorkspaceButton: String { loc("workspace.delete.button") }
    /// The names of `Workspace.symbolNames`, in the same order.
    static var workspaceSymbolTitles: [String] {
        [
            loc("workspace.symbol.stack"),
            loc("workspace.symbol.folder"),
            loc("workspace.symbol.briefcase"),
            loc("workspace.symbol.house"),
            loc("workspace.symbol.document"),
            loc("workspace.symbol.cube"),
            loc("workspace.symbol.printer"),
            loc("workspace.symbol.hammer"),
            loc("workspace.symbol.brush"),
            loc("workspace.symbol.photo"),
            loc("workspace.symbol.film"),
            loc("workspace.symbol.music"),
            loc("workspace.symbol.globe"),
            loc("workspace.symbol.code"),
            loc("workspace.symbol.percent"),
            loc("workspace.symbol.graduation"),
            loc("workspace.symbol.airplane"),
            loc("workspace.symbol.heart"),
            loc("workspace.symbol.star"),
        ]
    }

    /// "Copied to the clipboard".
    static var textCopied: String { loc("clipboard.textCopied") }
    /// "3 lines copied".
    static func linesCopied(_ count: Int) -> String { loc("clipboard.linesCopied \(count)") }

    // MARK: View

    /// The VIEW-110 warning before protected operating system files are shown.
    static var showProtectedFilesQuestion: String { loc("view.protectedFiles.question") }
    /// Why protected files are hidden.
    static var showProtectedFilesDetail: String { loc("view.protectedFiles.detail") }
    /// "Show".
    static var showButton: String { loc("view.protectedFiles.show") }
    /// "Date Taken (Newest First)" (the Gallery's Sort By, PANE-062).
    static var gallerySortDateTakenNewest: String { loc("view.gallery.sort.dateTakenNewest") }
    /// "Date Taken (Oldest First)".
    static var gallerySortDateTakenOldest: String { loc("view.gallery.sort.dateTakenOldest") }
    /// "Date Modified".
    static var gallerySortDateModified: String { loc("view.gallery.sort.dateModified") }
    /// "Name".
    static var gallerySortName: String { loc("view.gallery.sort.name") }
    /// "Do you want all folders of the type “%@” to match this folder’s view settings?" (VIEW-074).
    static func applyToFoldersQuestion(_ typeTitle: String) -> String { loc("view.applyToFolders.question \(typeTitle)") }
    /// "“.env” stays hidden because its name begins with a period." (Unhide Selected Items, VIEW-086).
    static func staysHiddenByName(_ name: String) -> String { loc("view.hideSelected.dotName \(name)") }
    /// "3 items stay hidden because their names begin with a period." (VIEW-086).
    static func staysHiddenByName(count: Int) -> String { loc("view.hideSelected.dotNames \(count)") }
    /// "Do you want all folders to match this folder’s view settings?" (Use as Defaults for All
    /// Folders, VIEWS-G249).
    static var applyToAllFolderTypesQuestion: String { loc("view.applyToAllFolders.question") }
    /// "Use as Defaults for Documents Folders" (the View Options panel button, VIEWS-G249).
    static func useAsDefaults(forType typeTitle: String) -> String { loc("view.useAsDefaults.type \(typeTitle)") }
    /// "Use as Defaults for All Folders" (the ⌥ variant, VIEWS-G249; also its undo action name).
    static var useAsDefaultsForAllFolders: String { loc("view.useAsDefaults.all") }
    /// "Apply these view settings to all folders inside “%@”?" (VIEWS-G249).
    static func applyToSubfoldersQuestion(_ name: String) -> String { loc("view.applyToSubfolders.question \(name)") }
    /// "Apply".
    static var applyButton: String { loc("view.apply.button") }
    /// "Reset the view settings of all folders?" (VIEW-075).
    static var resetAllFoldersQuestion: String { loc("view.resetAllFolders.question") }
    /// What Reset All Folders does.
    static var resetAllFoldersDetail: String { loc("view.resetAllFolders.detail") }
    /// "Also reset folders set to “Always open in this view”".
    static var resetPinnedFoldersTitle: String { loc("view.resetAllFolders.pinned") }
    /// "Reset".
    static var resetButton: String { loc("view.reset.button") }
    /// "Title column moved to position 3" (A11Y-G043).
    static func columnMoved(_ title: String, position: Int) -> String { loc("accessibility.column.moved \(title) \(position)") }

    // MARK: Address

    /// "Address copied".
    static var addressCopied: String { loc("address.copied") }
    /// The FTP note of NAV-048.
    static var ftpNote: String { loc("address.ftpNote") }
    /// "MacExplorer can’t browse FTP servers. The address was opened in “Transmit”." (NAV-048).
    static func ftpNote(openedIn application: String) -> String { loc("address.ftpNote.app \(application)") }
    /// "MacExplorer can’t find “%@”." (NAV-052, the feedback line without dialogs).
    static func cantFind(_ input: String) -> String { loc("address.notFound \(input)") }

    // MARK: Windows and search

    /// "Close this window with 4 tabs?" (TAB-045).
    static func closeWindowQuestion(_ count: Int) -> String { loc("window.close.question \(count)") }
    /// "Close".
    static var closeButton: String { loc("window.close.button") }
    /// "No Recent Searches" (SRCH-079).
    static var noRecentSearches: String { loc("search.recent.none") }
}
