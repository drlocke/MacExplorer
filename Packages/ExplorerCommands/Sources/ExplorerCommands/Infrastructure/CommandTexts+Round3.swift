import ExplorerCore
import Foundation

// The texts of the round-3 command work (English and German in `ExplorerCommands.xcstrings`,
// D-12: informal „du“, German ellipsis „ …“, Objekt/Objekte).

extension CommandTexts {
    // MARK: Undo (VIEWS-G249, PANE-043)

    /// The Edit ▸ Undo action name of a command: its menu title without the ellipsis ("Undo
    /// Apply to Folders", „Widerrufen: Auf Ordner anwenden“).
    static func actionName(of command: CommandID, variant: CommandDescriptor.TitleVariant = .standard) -> String {
        var title = CommandCatalog.descriptor(for: command)?.title(variant) ?? CommandCatalog.title(of: command)
        for suffix in ["\u{00A0}…", " …", "…", "..."] where title.hasSuffix(suffix) {
            title.removeLast(suffix.count)
            break
        }
        return title
    }

    // MARK: Libraries (DEV-112)

    /// "Library Properties…" (the library without a save location).
    static var libraryPropertiesButton: String { loc("library.noSaveLocation.properties") }

    // MARK: Devices (DEV-028)

    /// "3 items couldn't be deleted from the device."
    static func deviceDeleteFailed(_ count: Int) -> String { loc("drive.device.deleteFailed \(count)") }

    // MARK: Disk images (DEV-039, PANE-117)

    /// "An encrypted disk image needs a password."
    static var encryptedImageNeedsPassword: String { loc("drive.newImage.encrypted.message") }
    /// "Create it in Disk Utility with File ▸ New Image ▸ Image from Folder."
    static var encryptedImageInDiskUtility: String { loc("drive.newImage.encrypted.informative") }

    // MARK: Encryption (DEV-024)

    /// "Formatting erases everything on “Archive”. Choose APFS (Encrypted) as the file system."
    /// (the explanation of Encrypt on an HFS+ volume, above [Format…]).
    static func eraseFirstDetail(_ name: String) -> String { loc("drive.encrypt.eraseFirst.detail \(name)") }

    // MARK: Folders without access (DEV-162)

    /// What Get Access Permanently… does, below "This changes the permissions of “X”.".
    static var grantAccessDetail: String { loc("file.access.grant.detail") }

    // MARK: First Aid (DEV-019, PANE-147)

    /// "Checking “Backup” for errors…"
    static func firstAidChecking(_ name: String) -> String { loc("drive.firstAid.checking \(name)") }
    /// "Repairing “Backup”…"
    static func firstAidRepairing(_ name: String) -> String { loc("drive.firstAid.repairing \(name)") }
    /// "No errors were found."
    static var firstAidNoErrors: String { loc("drive.firstAid.noErrors") }
    /// "“Backup” was checked and appears to be OK."
    static func firstAidVolumeOK(_ name: String) -> String { loc("drive.firstAid.volumeOK \(name)") }
    /// "“Backup” was repaired."
    static func firstAidRepaired(_ name: String) -> String { loc("drive.firstAid.repaired \(name)") }
    /// "Errors were found on “Backup”."
    static func firstAidErrorsFound(_ name: String) -> String { loc("drive.firstAid.errorsFound \(name)") }
    /// "Repair the drive to fix them. Back up important files first."
    static var firstAidRepairHint: String { loc("drive.firstAid.repairHint") }
    /// "Repair the startup disk from macOS Recovery."
    static var firstAidStartupHint: String { loc("drive.firstAid.startupHint") }
    /// "“Backup” couldn't be repaired."
    static func firstAidRepairFailed(_ name: String) -> String { loc("drive.firstAid.repairFailed \(name)") }
    /// "Open Disk Utility to repair it, or copy its files to another drive."
    static var firstAidRepairFailedHint: String { loc("drive.firstAid.repairFailedHint") }
    /// "Repair"
    static var firstAidRepairButton: String { loc("drive.firstAid.repair") }
    /// "Show Details"
    static var firstAidShowDetails: String { loc("drive.firstAid.showDetails") }
    /// "First Aid – Backup" (the log file's name).
    static func firstAidLogName(_ name: String) -> String { loc("drive.firstAid.logName \(name)") }
    /// "The details couldn't be saved."
    static var firstAidLogUnavailable: String { loc("drive.firstAid.logUnavailable") }
}
