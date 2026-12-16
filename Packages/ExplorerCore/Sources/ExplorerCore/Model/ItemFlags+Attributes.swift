import Foundation

public extension ItemFlags {
    /// Transparently compressed (`UF_COMPRESSED`, decmpfs); attribute letter C (DEV-166, DEV-172).
    static let compressed = ItemFlags(rawValue: 1 << 14)
    /// Excluded from Time Machine backups (`isExcludedFromBackup`); attribute letter E (DEV-172).
    static let excludedFromBackup = ItemFlags(rawValue: 1 << 15)
    /// A symbolic link whose target is a directory: sorts and opens like a folder (VIEW-044).
    static let linkTargetIsDirectory = ItemFlags(rawValue: 1 << 16)
    /// Another app is still creating the item (Finder busy markers, OPS-G013): drawn dimmed with
    /// a progress badge and reported by the busy-item pre-flight (OPS-G016).
    static let busy = ItemFlags(rawValue: 1 << 17)
    /// An in-flight download container (Safari `.download`, Chrome/Edge `.crdownload`, Firefox
    /// `.part`, `.partial`, `.download`) as recognised by the file system's partial-download
    /// detector: without a live progress it shows the "Partial download" badge and the Status
    /// "Incomplete download" (MAC-G052).
    static let partialDownload = ItemFlags(rawValue: 1 << 18)
}

public extension FileItem {
    /// Whether the item belongs to the folders block of the sort (Appendix C §C.4.9 rule 1):
    /// folders, volumes and archive folders, and symbolic links to folders. Packages and
    /// aliases count as files.
    var sortsAsFolder: Bool {
        switch kind {
        case .folder, .volume, .archiveFolder: true
        case .symlink: flags.contains(.linkTargetIsDirectory)
        case .package, .file, .alias, .virtual, .archiveEntry: false
        }
    }

    /// Whether the item is hidden: the hidden flag or a name starting with a dot.
    var isHiddenByFlagOrName: Bool { flags.contains(.hidden) || name.hasPrefix(".") }

    /// The attribute letters of the `attributes` column in the fixed order L H C D A S, then
    /// Q X P E (Appendix C §C.1.4, DEV-172). Empty when no attribute is set.
    var attributeLetters: String {
        var letters = ""
        if flags.contains(.locked) { letters += "L" }
        if isHiddenByFlagOrName { letters += "H" }
        if flags.contains(.compressed) { letters += "C" }
        if flags.contains(.dataless) { letters += "D" }
        if kind == .alias { letters += "A" }
        if kind == .symlink { letters += "S" }
        if flags.contains(.quarantined) { letters += "Q" }
        if flags.contains(.hasExtendedAttributes) { letters += "X" }
        if cloudStatus == .pinned { letters += "P" }
        if flags.contains(.excludedFromBackup) { letters += "E" }
        return letters
    }
}
