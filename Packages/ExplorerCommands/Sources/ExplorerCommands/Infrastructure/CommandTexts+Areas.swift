import Foundation

// The texts of the round-2 command areas (English and German in `ExplorerCommands.xcstrings`,
// D-12: informal „du“, German ellipsis „ …“, Objekt/Objekte).

extension CommandTexts {
    // MARK: Common buttons

    /// "Delete".
    static var deleteButton: String { loc("common.delete") }
    /// "Continue".
    static var continueButton: String { loc("common.continue") }
    /// "Import".
    static var importButton: String { loc("common.import") }
    /// "Open Privacy Settings…" (Automation denied).
    static var openPrivacySettingsButton: String { loc("common.openPrivacySettings") }

    // MARK: Navigation pane

    /// "Continue expanding?" (PANE-023).
    static var continueExpandingQuestion: String { loc("nav.expand.continue.question") }
    /// "Continue Expanding".
    static var continueExpandingButton: String { loc("nav.expand.continue.button") }
    /// "Documents moved to position 2 of 6" (A11Y-G043).
    static func itemMoved(_ name: String, position: Int, of count: Int) -> String { loc("accessibility.item.moved \(name) \(position) \(count)") }
    /// "MacExplorer can’t read the favorites of Finder’s sidebar." (MAC-G030).
    static var finderFavoritesUnavailable: String { loc("nav.finderFavorites.unavailable") }
    /// "Every Finder favorite is already pinned."
    static var finderFavoritesNothingNew: String { loc("nav.finderFavorites.nothingNew") }
    /// "Pin 3 Finder favorites to Quick access?"
    static func importFinderFavoritesQuestion(_ count: Int) -> String { loc("nav.finderFavorites.question \(count)") }
    /// "3 favorites pinned".
    static func finderFavoritesImported(_ count: Int) -> String { loc("nav.finderFavorites.imported \(count)") }
    /// "Bring your Finder favorites?" (the import checklist, MAC-G030).
    static var finderImportTitle: String { loc("nav.finderImport.title") }
    /// What the checklist does.
    static var finderImportMessage: String { loc("nav.finderImport.message") }
    /// "Favorites".
    static var finderImportFavoritesGroup: String { loc("nav.finderImport.favorites") }
    /// "Locations".
    static var finderImportLocationsGroup: String { loc("nav.finderImport.locations") }
    /// "Connect to Server".
    static var finderImportServersGroup: String { loc("nav.finderImport.servers") }
    /// "not connected" (a favourite on an unmounted volume).
    static var finderImportUnavailable: String { loc("nav.finderImport.unavailable") }
    /// "Imported from Finder's sidebar."
    static var finderSidebarImported: String { loc("nav.finderImport.done") }
    /// "Skip".
    static var skipButton: String { loc("common.skip") }

    // MARK: Tags

    /// "The Favorite Tags are full. Remove a favorite tag first." (MAC-G023).
    static var favoriteTagsFull: String { loc("tag.favorites.full") }
    /// "Items on volumes that Spotlight doesn't index aren't included: “Data”." (MAC-G023).
    static func tagCoverageMessage(_ volumes: String) -> String { loc("tag.coverage.message \(volumes)") }
    /// How to include them.
    static var tagCoverageDetail: String { loc("tag.coverage.detail") }
    /// "Also Scan a Folder…".
    static var alsoScanFolderButton: String { loc("tag.coverage.scanFolder") }
    /// "A tag named “Red” already exists."
    static func tagNameTaken(_ name: String) -> String { loc("tag.rename.taken \(name)") }
    /// "Delete the tag “Red”?"
    static func deleteTagQuestion(_ name: String) -> String { loc("tag.delete.question \(name)") }
    /// "The tag will be removed from 12 items."
    static func deleteTagDetail(_ count: Int) -> String { loc("tag.delete.detail \(count)") }
    /// "Delete Tag".
    static var deleteTagButton: String { loc("tag.delete.button") }

    // MARK: Share

    /// "“Projects” isn’t shared on the network."
    static func folderNotShared(_ name: String) -> String { loc("share.notShared \(name)") }

    // MARK: Trash

    /// "The Trash on “KINGSTON” is empty."
    static func volumeTrashEmpty(_ name: String) -> String { loc("trash.volume.empty \(name)") }
    /// "The Trash on “KINGSTON” wasn’t emptied completely."
    static func trashNotEmptied(_ name: String) -> String { loc("trash.volume.notEmptied \(name)") }

    // MARK: Drives

    /// "“KINGSTON” is being used by MacExplorer (Copying 3 items …)." (DEVICES-G10).
    static func volumeInUseByJobs(_ name: String, status: String) -> String { loc("drive.inUse.message \(name) \(status)") }
    /// "Stop and Eject".
    static var stopAndEjectButton: String { loc("drive.inUse.stopAndEject") }
    /// "2 drives couldn’t be ejected." (DEV-015).
    static func ejectAllFailed(_ count: Int) -> String { loc("drive.ejectAll.failed \(count)") }
    /// "“Image.dmg” was verified successfully."
    static func diskImageVerified(_ name: String) -> String { loc("drive.verify.succeeded \(name)") }
    /// "“Image.dmg” couldn’t be verified."
    static func diskImageVerifyFailed(_ name: String) -> String { loc("drive.verify.failed \(name)") }
    /// "Burn “Image.iso” to a disc?"
    static func burnImageQuestion(_ name: String) -> String { loc("drive.burn.image.question \(name)") }
    /// "Burn 3 items to a disc?"
    static func burnFilesQuestion(_ count: Int) -> String { loc("drive.burn.files.question \(count)") }
    /// "The disc is verified after burning and ejected when done."
    static var burnOptionsDetail: String { loc("drive.burn.options") }
    /// "Burn".
    static var burnButton: String { loc("drive.burn.button") }
    /// "Disc" (the destination of the progress row).
    static var discName: String { loc("drive.burn.disc") }
    /// "Erase the disc “Untitled CD”?"
    static func eraseDiscQuestion(_ name: String) -> String { loc("drive.erase.question \(name)") }
    /// What erasing does.
    static var eraseDiscDetail: String { loc("drive.erase.detail") }
    /// "Continue in Disk Utility, which asks for the password."
    static var continueInDiskUtility: String { loc("drive.diskUtility.continue") }
    /// "Open Disk Utility".
    static var openDiskUtilityButton: String { loc("drive.diskUtility.open") }

    // MARK: Network

    /// "No password is saved for “server”."
    static func noSavedPassword(_ server: String) -> String { loc("network.forgetPassword.none \(server)") }

    // MARK: Cloud

    /// "3 items couldn’t be processed."
    static func cloudActionFailed(_ count: Int) -> String { loc("cloud.action.failed \(count)") }
    /// "“Report.docx” was changed in the cloud while syncing was paused."
    static func cloudResumeConflict(_ name: String) -> String { loc("cloud.resume.conflict \(name)") }
    /// "“Report.docx” has no conflicting versions."
    static func cloudNoConflicts(_ name: String) -> String { loc("cloud.conflicts.none \(name)") }
    /// "“Report.docx” has 3 conflicting versions."
    static func cloudConflictQuestion(_ name: String, count: Int) -> String { loc("cloud.conflicts.question \(name) \(count)") }

    // MARK: Images and media

    /// "Use 3 images as desktop pictures?" (DEV-144).
    static func desktopPictureQuestion(_ count: Int) -> String { loc("image.desktopPicture.question \(count)") }
    /// "Change Every 30 Minutes".
    static var desktopPictureRotateButton: String { loc("image.desktopPicture.rotate") }
    /// "Use First Image".
    static var desktopPictureFirstButton: String { loc("image.desktopPicture.first") }
    /// "Set the desktop picture on all displays or only on this display?" (DEV-144).
    static var desktopPictureDisplaysQuestion: String { loc("image.desktopPicture.displays") }
    /// "All Displays".
    static var desktopPictureAllDisplaysButton: String { loc("image.desktopPicture.allDisplays") }
    /// "This Display".
    static var desktopPictureThisDisplayButton: String { loc("image.desktopPicture.thisDisplay") }
    /// "Convert 3 images to:".
    static func convertImageQuestion(_ count: Int) -> String { loc("image.convert.question \(count)") }
    /// "Blur the background of “Photo.jpg”?"
    static func blurBackgroundQuestion(_ name: String) -> String { loc("image.blur.question \(name)") }
    /// "Save as Copy".
    static var saveAsCopyButton: String { loc("image.blur.saveAsCopy") }
    /// "Replace Original".
    static var replaceOriginalButton: String { loc("image.blur.replaceOriginal") }
    /// "Replace “Photo.jpg” with the blurred image?"
    static func replaceOriginalQuestion(_ name: String) -> String { loc("image.blur.replaceQuestion \(name)") }
    /// "The original is moved to the Trash."
    static var replaceOriginalDetail: String { loc("image.blur.replaceDetail") }
    /// "3 items added to Music".
    static func addedToMusic(_ count: Int) -> String { loc("media.music.added \(count)") }
    /// "Allow MacExplorer to control Music in System Settings ▸ Privacy & Security ▸ Automation."
    static func automationGuidance(_ appName: String) -> String { loc("media.automation.guidance \(appName)") }

    // MARK: Tools

    /// "“Font.ttf” is not a valid font file." (CMD-253).
    static func invalidFont(_ name: String) -> String { loc("tools.font.invalid \(name)") }
    /// "Security of “App”" (DEV-170).
    static func securityTitle(_ name: String) -> String { loc("tools.security.title \(name)") }
    /// "Add “App” to the Dock?" (D-54).
    static func addToDockQuestion(_ name: String) -> String { loc("tools.dock.question \(name)") }
    /// "“App” is already in the Dock."
    static func alreadyInDock(_ name: String) -> String { loc("tools.dock.already \(name)") }
    /// "Uninstall “App”?" (DEV-190).
    static func uninstallAppQuestion(_ name: String) -> String { loc("tools.uninstall.question \(name)") }
    /// What uninstalling an app does.
    static var uninstallAppDetail: String { loc("tools.uninstall.detail") }
    /// "Uninstall".
    static var uninstallButton: String { loc("tools.uninstall.button") }
    /// "Reading “Report.pdf”…" (AI actions).
    static func summarizing(_ name: String) -> String { loc("tools.ai.reading \(name)") }
    /// "Summary of “Report.pdf”".
    static func summaryTitle(_ name: String) -> String { loc("tools.ai.summaryTitle \(name)") }
    /// "FAQ for “Report.pdf”".
    static func faqTitle(_ name: String) -> String { loc("tools.ai.faqTitle \(name)") }
    /// "Copy".
    static var copyButton: String { loc("common.copy") }
    /// "Which alias to “nas” do you want to create on the desktop?" (Create Alias on a computer,
    /// DEVICES-G5).
    static func hostAliasQuestion(_ host: String) -> String { loc("network.alias.question \(host)") }
    /// "The disk image of “Installer” can’t be found." (Show Disk Image, DEV-036).
    static func diskImageSourceMissing(_ volume: String) -> String { loc("drive.diskImage.sourceMissing \(volume)") }
    /// "Don't show again" (the suppression check box of tips, MAC-G032).
    static var dontShowAgain: String { loc("file.tip.dontShowAgain") }
    /// "In Finder, choose “Alex’s iPhone” in the sidebar to see its files." (DEV-029).
    static func chooseDeviceInFinder(_ device: String) -> String { loc("open.showInFinder.device \(device)") }
    /// "Library only (no playlist)" (Add to Music Playlist…, DEV-149).
    static var musicLibraryOnly: String { loc("media.playlist.libraryOnly") }
    /// "Playlist:".
    static var musicPlaylistLabel: String { loc("media.playlist.label") }
    /// "Add".
    static var musicAddButton: String { loc("media.playlist.add") }
    /// "Added to “Road Trip”."
    static func addedToPlaylist(_ playlist: String) -> String { loc("media.playlist.added \(playlist)") }
    /// "Choose a password for “KINGSTON”. …" (Encrypt, DEV-024).
    static func encryptPasswordPrompt(_ volume: String) -> String { loc("drive.password.encryptPrompt \(volume)") }
    /// "Enter the password of “KINGSTON” to decrypt it." (Decrypt, DEV-024).
    static func decryptPasswordPrompt(_ volume: String) -> String { loc("drive.password.decryptPrompt \(volume)") }
    /// "Enter the current password of “KINGSTON” and a new password." (Change Password, DEV-024).
    static func changePasswordPrompt(_ volume: String) -> String { loc("drive.password.changePrompt \(volume)") }
    /// "Encrypt".
    static var encryptButton: String { loc("drive.password.encryptButton") }
    /// "Decrypt".
    static var decryptButton: String { loc("drive.password.decryptButton") }
    /// "Unlock".
    static var unlockButton: String { loc("drive.password.unlockButton") }
    /// "Change Password".
    static var changePasswordButton: String { loc("drive.password.changeButton") }
    /// "The password is incorrect."
    static var wrongVolumePassword: String { loc("drive.password.wrong") }
    /// "“KINGSTON” is being encrypted in the background."
    static func encryptionStarted(_ volume: String) -> String { loc("drive.encrypt.started \(volume)") }
    /// "“KINGSTON” is being decrypted in the background."
    static func decryptionStarted(_ volume: String) -> String { loc("drive.decrypt.started \(volume)") }
    /// "“Vault” is unlocked."
    static func volumeUnlocked(_ volume: String) -> String { loc("drive.unlock.done \(volume)") }
    /// "The password of “Vault” was changed."
    static func volumePasswordChanged(_ volume: String) -> String { loc("drive.changePassword.done \(volume)") }
    /// "Turn On Indexing for This Volume…" (SRCH-102).
    static var turnOnIndexingTitle: String { loc("search.turnOnIndexing.title") }
    /// "Turn on Spotlight indexing for “Data”?"
    static func turnOnIndexingQuestion(_ volume: String) -> String { loc("search.turnOnIndexing.question \(volume)") }
    /// What turning on indexing does and that it needs an administrator.
    static var turnOnIndexingDetail: String { loc("search.turnOnIndexing.detail") }
    /// "Turn On".
    static var turnOnIndexingButton: String { loc("search.turnOnIndexing.button") }
    /// "Spotlight is now indexing “Data”."
    static func indexingTurnedOn(_ volume: String) -> String { loc("search.turnOnIndexing.done \(volume)") }
    /// "Spotlight already indexes “Data”."
    static func indexingAlreadyOn(_ volume: String) -> String { loc("search.turnOnIndexing.alreadyOn \(volume)") }
    /// "Clear the history of MacExplorer?" (D-10).
    static var clearHistoryQuestion: String { loc("tools.clearHistory.question") }
    /// What Clear History removes (Appendix B §B.1.4).
    static var clearHistoryDetail: String { loc("tools.clearHistory.detail") }
    /// What Clear History keeps.
    static var clearHistoryKept: String { loc("tools.clearHistory.kept") }
    /// "History is cleared in MacExplorer. Other apps keep their own recent items."
    static var clearHistoryFootnote: String { loc("tools.clearHistory.footnote") }
    /// "Clear".
    static var clearButton: String { loc("common.clear") }

    // MARK: Libraries

    /// "“Projects” couldn’t be included in the library."
    static func libraryIncludeFailed(_ name: String) -> String { loc("library.include.failed \(name)") }
    /// "Delete the library “Documents”?"
    static func deleteLibraryQuestion(_ name: String) -> String { loc("library.delete.question \(name)") }
    /// "The folders and files in the library are not deleted."
    static var deleteLibraryDetail: String { loc("library.delete.detail") }

    // MARK: Help and debug

    /// "Uninstall MacExplorer?" (MAC-G076).
    static var uninstallQuestion: String { loc("help.uninstall.question") }
    /// "Also remove my data".
    static var alsoRemoveDataTitle: String { loc("help.uninstall.removeData") }
    /// "With “Also remove my data”:" (above the steps the check box adds, D-70).
    static var alsoRemoveDataSteps: String { loc("help.uninstall.removeData.steps") }
    /// "MacExplorer was uninstalled."
    static var uninstallDone: String { loc("help.uninstall.done") }
    /// "Some steps of the uninstall failed."
    static var uninstallPartial: String { loc("help.uninstall.partial") }
    /// "Reset all settings?" (MAC-G074).
    static var resetAllSettingsQuestion: String { loc("debug.resetSettings.question") }
    /// What Reset All Settings resets and keeps.
    static var resetAllSettingsDetail: String { loc("debug.resetSettings.detail") }
    /// "Window Snapshot" (file name).
    static var snapshotFileName: String { loc("debug.snapshot.fileName") }
    /// "Model State" (file name).
    static var modelStateFileName: String { loc("debug.modelState.fileName") }

    // MARK: Items

    /// "“Photos” isn’t a partial copy that can be resumed." (OPS-G012).
    static func notPartialCopy(_ name: String) -> String { loc("file.resumeCopy.notPartial \(name)") }
    /// "Take ownership of “Folder”?" / "Take ownership of 3 items?" (DEV-160).
    static func takeOwnershipQuestion(_ name: String?, count: Int) -> String {
        if let name { return loc("file.takeOwnership.question \(name)") }
        return loc("file.takeOwnership.questionMany \(count)")
    }
    /// What Take Ownership changes.
    static var takeOwnershipDetail: String { loc("file.takeOwnership.detail") }
    /// "Take Ownership".
    static var takeOwnershipButton: String { loc("file.takeOwnership.button") }

    // MARK: Menus

    /// "Folder" (Arrange By ▸ Folder, DEV-110).
    static var arrangeByFolder: String { loc("library.arrangeBy.folder") }
    /// "Month" (Arrange By ▸ Month of a Pictures library, DEV-110).
    static var arrangeByMonth: String { loc("library.arrangeBy.month") }
    /// "Day" (Arrange By ▸ Day of a Pictures library, DEV-110).
    static var arrangeByDay: String { loc("library.arrangeBy.day") }
    /// "File Contents" (Search Again In, D-58).
    static var searchAgainFileContents: String { loc("search.again.fileContents") }
    /// "Internet" (Search Again In, D-58).
    static var searchAgainInternet: String { loc("search.again.internet") }
    /// "Custom Range…" (Date Modified ▸).
    static var customDateRange: String { loc("search.date.customRange") }
    /// "Large (128 MB - 1 GB) (12)": a filter bucket with its item count.
    static func filterBucket(_ title: String, count: Int) -> String { loc("column.filter.bucket \(title) \(count)") }
    /// "None" (Tag Color ▸).
    static var noTagColor: String { loc("tag.color.none") }
    /// "Markup" (Quick Actions ▸).
    static var markupTitle: String { loc("tools.quickActions.markup") }
    /// "Open with Preview" (Quick Actions ▸ without Markup).
    static var openWithPreview: String { loc("tools.quickActions.openWithPreview") }
}
