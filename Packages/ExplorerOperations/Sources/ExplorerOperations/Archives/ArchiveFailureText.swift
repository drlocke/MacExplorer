import ExplorerCore
import Foundation

/// The messages of failed archive jobs (DEV-083, DEV-085, DEV-090, DEV-093): every message names
/// the archive and, where one is involved, the entry.
///
/// Archive jobs report failures whose ``OperationFailure/item`` is the archive and whose error
/// names the entry in ``ExplorerError/itemName`` (see ``ArchiveFailureText/error(_:archive:entry:)``).
/// The error dialog shows ``message(for:)`` for failures of compress, extract and update jobs.
public enum ArchiveFailureText {
    /// The dialog message of an archive job failure.
    public static func message(for failure: OperationFailure) -> String {
        let archiveName = failure.item.map(FileNameCodec.displayName(of:)) ?? failure.error.displayItemName ?? ""
        let entryName = failure.error.itemName.flatMap { $0 == archiveName ? nil : $0 }
        return message(for: failure.error, archiveName: archiveName, entryName: entryName)
    }

    /// The message of an error that happened while working on `archiveName` (and `entryName`).
    public static func message(for error: ExplorerError, archiveName: String, entryName: String?) -> String {
        let base: String
        switch error.kind {
        case .archiveError(.corrupt), .corrupt:
            // The archive as a whole cannot be read: "invalid" (DEV-083); a damaged entry:
            // "invalid or damaged" naming the entry (DEV-093).
            guard entryName != nil else { return loc("archive.error.invalid \(archiveName)") }
            base = loc("archive.error.corrupt \(archiveName)")
        case .archiveError(.unsupportedFormat):
            base = loc("archive.error.unsupportedMethod \(entryName ?? archiveName)")
            return entryName == nil ? base : base + " " + loc("archive.error.inArchive \(archiveName)") // lint:allow a complete sentence, then the "Archive: name" detail
        case .archiveError(.encryptionUnsupported):
            base = loc("archive.error.encryptionUnsupported \(archiveName)")
        case .archiveError(.wrongPassword):
            base = loc("archive.password.incorrect")
        case .archiveError(.unsafePath):
            return ArchivePathSanitizer.skippedMessage(for: entryName ?? archiveName)
        case .archiveError(.tooLarge):
            base = loc("archive.error.tooLarge \(entryName ?? archiveName)")
            return entryName == nil ? base : base + " " + loc("archive.error.inArchive \(archiveName)") // lint:allow a complete sentence, then the "Archive: name" detail
        case .diskFull:
            let volume = error.url.flatMap(volumeName(of:)) ?? archiveName
            base = loc("archive.error.diskFull \(volume)")
        case .writeFailed:
            base = loc("archive.error.destinationNotCreated")
        default:
            base = error.message
        }
        guard let entryName else { return base }
        return base + " " + loc("archive.error.entry \(entryName)") // lint:allow a complete sentence, then the "Item: name" detail
    }

    /// The prompt of an encrypted entry: "The file “X” is password protected. Enter the password
    /// below." (DEV-085).
    public static func passwordPrompt(entryName: String) -> String {
        loc("archive.password.prompt \(entryName)")
    }

    /// "The password is incorrect." (DEV-085).
    public static var incorrectPassword: String { loc("archive.password.incorrect") }

    /// The error of a job, naming the archive (url) and the entry (item name).
    static func error(_ error: any Error, archive: URL, entry: String?) -> ExplorerError {
        var mapped = ExplorerError(error, url: archive)
        if mapped.kind == .cancelled { return mapped }
        if let formatError = error as? ZipFormat.FormatError {
            mapped = ExplorerError(.archiveError(.corrupt), url: archive, domain: "de.macexplorer.ZipFormat",
                                   underlyingDescription: String(describing: formatError))
        }
        if mapped.url == nil { mapped.url = archive }
        if let entry { mapped.itemName = entry }
        return mapped
    }

    /// The name of the volume of an item.
    static func volumeName(of url: URL) -> String? {
        var probe = url
        for _ in 0..<64 {
            if let name = try? probe.resourceValues(forKeys: [.volumeNameKey]).volumeName { return name }
            let parent = probe.deletingLastPathComponent()
            if parent.path == probe.path { break }
            probe = parent
        }
        return nil
    }
}
