import Foundation

/// The localized texts of the command handlers' alerts, confirmations and feedback (English and
/// German in `ExplorerCommands.xcstrings`, D-12: informal „du“, German ellipsis „ …“).
nonisolated enum CommandTexts {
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
