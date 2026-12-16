import Darwin
import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// Routes property changes to the writer of a file's format and knows which fields are editable
/// (D-26, PANE-075, Appendix C "Edit" column).
///
/// Finder-level metadata (tags, Finder comment, flags, dates, quarantine) is written in place;
/// embedded metadata (images, PDF, M4A, MP3, Office documents) is written into a temporary file
/// in the same folder that atomically replaces the original, keeping its extended attributes,
/// tags, permissions and creation date.
public enum PropertyWriter {
    /// The content format of a file, which decides the embedded-metadata writer.
    enum ContentFormat: Sendable {
        case image, pdf, mpeg4Audio, mp3, officeOpenXML

        init?(_ url: URL) {
            let type = UTType(filenameExtension: url.pathExtension)
            if OOXMLCorePropertiesWriter.supports(url) {
                self = .officeOpenXML
            } else if ImageMetadataWriter.supports(type) {
                self = .image
            } else if PDFMetadataWriter.supports(type) {
                self = .pdf
            } else if AudioMetadataWriter.supports(type) {
                self = .mpeg4Audio
            } else if ID3TagWriter.supports(type) {
                self = .mp3
            } else {
                return nil
            }
        }

        var fields: Set<PropertyField> {
            switch self {
            case .image: ImageMetadataWriter.fields
            case .pdf: PDFMetadataWriter.fields
            case .mpeg4Audio: AudioMetadataWriter.fields
            case .mp3: ID3TagWriter.fields
            case .officeOpenXML: OOXMLCorePropertiesWriter.fields
            }
        }
    }

    /// Whether a change is written into the file's contents (as opposed to Finder metadata).
    static func isContentChange(_ change: PropertyChange, format: ContentFormat?) -> Bool {
        guard let format else { return false }
        return format.fields.contains(change.field)
    }

    /// The fields of the item that can be edited now (PANE-075): nothing on read-only volumes,
    /// only Unlock on locked items, no Hidden box for names that begin with a period, embedded
    /// fields only for formats with a writer and for files the user may write.
    public static func writableFields(for url: URL) -> Set<PropertyField> {
        guard let info = try? WriterPOSIX.linkStatus(url) else { return [] }
        if (try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == true { return [] }
        if info.st_flags & UInt32(UF_IMMUTABLE | SF_IMMUTABLE) != 0 { return info.st_flags & UInt32(SF_IMMUTABLE) != 0 ? [] : [.locked] }
        let isDirectory = WriterPOSIX.isDirectory(info)
        let isPackage = isDirectory && (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) == true
        let ownsItem = info.st_uid == geteuid()
        let writable = access(url.path, W_OK) == 0
        var fields: Set<PropertyField> = []
        if ownsItem || geteuid() == 0 {
            fields.formUnion([.locked, .excludedFromBackup])
            if !url.lastPathComponent.hasPrefix(".") { fields.insert(.hidden) }
        }
        guard writable else { return fields }
        fields.formUnion([.tags, .finderComment, .dateCreated, .dateModified, .pinned])
        if isDirectory, !isPackage, !isOnStartupVolume(url) { fields.insert(.spotlightIndexing) }
        if !isDirectory || isPackage {
            fields.formUnion([.extensionHidden, .rating])
            if !isDirectory { fields.insert(.stationery) }
        }
        for (field, attribute) in [(PropertyField.quarantine, FinderMetadataWriter.quarantineAttribute),
                                   (.whereFrom, FinderMetadataWriter.whereFromAttribute),
                                   (.dateDownloaded, FinderMetadataWriter.downloadedDateAttribute)]
            where (try? WriterXattr.get(attribute, of: url, followLinks: false)) != nil {
            fields.insert(field)
        }
        if !isDirectory, let format = ContentFormat(url) {
            fields.formUnion(format.fields)
        }
        return fields
    }

    /// Whether an item lies on the startup volume (the system volume or its data volume). There
    /// the Advanced Attributes show a link to the Spotlight settings instead of "Allow Spotlight
    /// to index this folder" (PANE-115).
    public static func isOnStartupVolume(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.volumeURLKey, .volumeIsRootFileSystemKey])
        if values?.volumeIsRootFileSystem == true { return true }
        guard let volume = values?.volume?.standardizedFileURL.path else { return false }
        return volume == "/" || volume == "/System/Volumes/Data"
    }

    /// The placeholder of an empty editable field ("Add a tag" / „Tag hinzufügen“, PANE-075).
    public static func placeholder(for field: PropertyField) -> String? {
        switch field {
        case .tags: loc("metadata.placeholder.tags")
        case .authors: loc("metadata.placeholder.authors")
        case .finderComment: loc("metadata.placeholder.comments")
        case .title: loc("metadata.placeholder.title")
        case .subject: loc("metadata.placeholder.subject")
        case .categories: loc("metadata.placeholder.categories")
        default: nil
        }
    }

    /// The message of a failed save, naming the file (PANE-075): "The property couldn't be saved
    /// because the file is read-only." for locked, read-only and access-denied files.
    public static func failureMessage(for failure: OperationFailure) -> String {
        let name = failure.item.map(FileNameCodec.displayName(of:)) ?? failure.error.displayItemName ?? ""
        switch failure.error.kind {
        case .itemLocked, .readOnlyVolume, .accessDenied:
            return loc("metadata.error.readOnly \(name)")
        case .unsupported:
            return loc("metadata.error.unsupported \(name)")
        default:
            return loc("metadata.error.saveFailed \(name)") + " " + failure.error.message // lint:allow a complete sentence, then the error's own message
        }
    }

    // MARK: Reading

    /// The current values of `fields` as the changes that restore them (undo capture).
    static func current(_ fields: Set<PropertyField>, of url: URL, io: WriterIOQueue) async throws -> [PropertyChange] {
        let format = ContentFormat(url)
        var finderFields = Set<PropertyField>()
        var contentFields = Set<PropertyField>()
        for field in fields {
            if let format, format.fields.contains(field) { contentFields.insert(field) } else { finderFields.insert(field) }
        }
        let finderSnapshot = finderFields
        var changes = try await io.run {
            try finderSnapshot.sorted { $0.rawValue < $1.rawValue }.map { try FinderMetadataWriter.current($0, of: url) }
        }
        guard !contentFields.isEmpty, let format else { return changes }
        let contentSnapshot = contentFields
        switch format {
        case .image: changes += try await io.run { try ImageMetadataWriter.current(contentSnapshot, of: url) }
        case .pdf: changes += try await io.run { try PDFMetadataWriter.current(contentSnapshot, of: url) }
        case .mp3: changes += try await io.run { try ID3TagWriter.current(contentSnapshot, of: url) }
        case .officeOpenXML: changes += try await io.run { try OOXMLCorePropertiesWriter.current(contentSnapshot, of: url) }
        case .mpeg4Audio: changes += try await AudioMetadataWriter.current(contentSnapshot, of: url)
        }
        return changes
    }

    // MARK: Writing

    /// Applies the changes to one item: unlocking first, locking last, embedded metadata through
    /// a temporary file and an atomic replace.
    static func apply(_ changes: [PropertyChange], to url: URL, io: WriterIOQueue, names: WriterTemporaryNames) async throws {
        for change in changes { try change.validate() }
        let format = ContentFormat(url)
        let unlocks = changes.contains(.locked(false))
        let locks = changes.contains(.locked(true))
        let finder = changes.filter { !isContentChange($0, format: format) && $0.field != .locked }
        let content = changes.filter { isContentChange($0, format: format) }
        if unlocks { try await io.run { try FinderMetadataWriter.apply(.locked(false), to: url) } }
        if !content.isEmpty, let format {
            let info = try await io.run { try WriterPOSIX.linkStatus(url) }
            guard info.st_flags & UInt32(UF_IMMUTABLE | SF_IMMUTABLE) == 0 else { throw ExplorerError(.itemLocked, url: url) }
            let temporary = names.url(in: url.deletingLastPathComponent(), backup: false).appendingPathExtension(url.pathExtension)
            do {
                switch format {
                case .image: try await io.run { try ImageMetadataWriter.write(content, of: url, to: temporary) }
                case .pdf: try await io.run { try PDFMetadataWriter.write(content, of: url, to: temporary) }
                case .mp3: try await io.run { try ID3TagWriter.write(content, of: url, to: temporary) }
                case .officeOpenXML: try await io.run { try OOXMLCorePropertiesWriter.write(content, of: url, to: temporary) }
                case .mpeg4Audio: try await AudioMetadataWriter.write(content, of: url, to: temporary)
                }
                try await io.run { try WriterPublishing.replace(url, with: temporary) }
            } catch {
                WriterPOSIX.removeTree(temporary)
                throw error
            }
        }
        if !finder.isEmpty {
            try await io.run { for change in finder { try FinderMetadataWriter.apply(change, to: url) } }
        }
        if locks { try await io.run { try FinderMetadataWriter.apply(.locked(true), to: url) } }
    }

    /// Writes a copy of `url` into `temporary` with all embedded metadata removed (PANE-129);
    /// `false` when the format has no writer (the copy then keeps its contents).
    static func writeStrippedCopy(of url: URL, to temporary: URL, io: WriterIOQueue) async throws -> Bool {
        switch ContentFormat(url) {
        case .image?: try await io.run { try ImageMetadataWriter.writeStripped(url, to: temporary) }
        case .pdf?: try await io.run { try PDFMetadataWriter.writeStripped(url, to: temporary) }
        case .mp3?: try await io.run { try ID3TagWriter.writeStripped(url, to: temporary) }
        case .officeOpenXML?: try await io.run { try OOXMLCorePropertiesWriter.writeStripped(url, to: temporary) }
        case .mpeg4Audio?: try await AudioMetadataWriter.writeStripped(url, to: temporary)
        case nil: return false
        }
        return true
    }
}
