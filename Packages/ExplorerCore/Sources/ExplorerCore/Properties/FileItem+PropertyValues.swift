import Foundation
import UniformTypeIdentifiers

/// Context for computing property values that depend on more than the item itself.
public struct PropertyValueContext: Sendable {
    /// The user's home folder, for `~` abbreviations (`folder`, `location`).
    public var homeDirectory: URL
    /// Converts a POSIX name component into its display form (`:` shown as `/`, NAV-G001).
    public var displayComponent: @Sendable (String) -> String

    /// A context; the home folder defaults to the process's home folder.
    public init(
        homeDirectory: URL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true),
        displayComponent: @escaping @Sendable (String) -> String = DisplayNameFormatter.defaultDisplayComponent
    ) {
        self.homeDirectory = homeDirectory
        self.displayComponent = displayComponent
    }

    /// `path` with the home folder replaced by `~` ("~/Documents", "~").
    public func abbreviatingHome(_ path: String) -> String {
        let home = homeDirectory.standardizedFileURL.path
        guard !home.isEmpty, home != "/" else { return path }
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path
    }
}

public extension FileItem {
    /// The value of a property for this item (Appendix C §C.1 sources that ExplorerCore can
    /// compute from the item: T0 fields, T1 derivations and `CMP` rules). A value in ``extra``
    /// always wins, so location providers and metadata loaders can override every property.
    /// Returns `.none` when the value is absent or not loaded yet.
    func propertyValue(for key: PropertyKey, context: PropertyValueContext = PropertyValueContext()) -> PropertyValue {
        if let value = extra[key] { return value }
        switch key {
        case .name:
            return .string(displayName)
        case .fileName:
            return .string(context.displayComponent(name))
        case .extension:
            let ext = fileExtension
            return ext.isEmpty || isFolderLike ? .none : .string("." + ext)
        case .type:
            return typeDescription.isEmpty ? .none : .string(typeDescription)
        case .kind:
            return .strings(KindMap.kinds(for: self).map(\.rawValue))
        case .perceivedType:
            return .string(perceivedTypeID)
        case .contentType:
            return contentType?.preferredMIMEType.map(PropertyValue.string) ?? .none
        case .uti:
            return contentType.map { .string($0.identifier) } ?? .none
        case .size:
            return size.map(PropertyValue.size) ?? .none
        case .sizeOnDisk:
            return allocatedSize.map(PropertyValue.size) ?? .none
        case .dateModified:
            return dateModified.map(PropertyValue.date) ?? .none
        case .dateCreated:
            return dateCreated.map(PropertyValue.date) ?? .none
        case .dateAccessed:
            return dateAccessed.map(PropertyValue.date) ?? .none
        case .dateAdded:
            return dateAdded.map(PropertyValue.date) ?? .none
        case .date:
            return itemDate.map(PropertyValue.date) ?? .none
        case .folder:
            return folderDisplay(context: context).map(PropertyValue.string) ?? .none
        case .folderName:
            return parentURL.map { .string(context.displayComponent($0.lastPathComponent)) } ?? .none
        case .folderPath:
            return parentURL.map { .string($0.path) } ?? .none
        case .path:
            return .string(url.standardizedFileURL.path)
        case .location:
            return parentURL.map { .string(context.abbreviatingHome($0.path)) } ?? .none
        case .attributes:
            let letters = attributeLetters
            return letters.isEmpty ? .none : .string(letters)
        case .linkTarget:
            return linkTarget.map { .string($0.path) } ?? .none
        case .tags:
            return tags.isEmpty ? .none : .strings(tags.map(\.name))
        case .tagColor:
            // The tag items of All Tags carry their tag (MAC-G020).
            guard kind == .virtual, let tag = tags.first else { return .none }
            return .string(PropertyEnumeration.tagColorID(tag.color))
        case .cloudStatus, .availabilityStatus:
            return cloudStatus.map { .string(PropertyEnumeration.cloudStatusID($0)) } ?? .none
        case .compressionRatio:
            guard case .size(let compressed) = extra[.compressedSize] ?? .none, let size, size > 0 else { return .none }
            return .number(max(0, 1 - Double(compressed) / Double(size)))
        case .percentFull:
            guard case .size(let total) = extra[.totalSize] ?? .none, case .size(let free) = extra[.freeSpace] ?? .none,
                  total > 0 else { return .none }
            return .number(Double(total - free) / Double(total))
        default:
            return .none
        }
    }

    /// The parent folder URL, `nil` for the root folder.
    private var parentURL: URL? {
        let standardized = url.standardizedFileURL
        guard standardized.path != "/" else { return nil }
        return standardized.deletingLastPathComponent()
    }

    /// The `folder` column: "Invoices (~/Documents)", "Downloads (~)" (C.1.3).
    private func folderDisplay(context: PropertyValueContext) -> String? {
        guard let parent = parentURL else { return nil }
        let parentName = parent.path == "/" ? "/" : context.displayComponent(parent.lastPathComponent)
        guard parent.path != "/" else { return parentName }
        let grandparent = parent.deletingLastPathComponent().path
        return loc("format.folderWithParent \(parentName) \(context.abbreviatingHome(grandparent))")
    }

    /// The `date` property (System.ItemDate): images → date taken, videos → media created,
    /// mail files → date sent, everything else → date modified; missing primary values fall back
    /// to the creation date for images and videos and to the modification date otherwise.
    var itemDate: Date? {
        func date(_ key: PropertyKey) -> Date? {
            if case .date(let value) = extra[key] ?? .none { return value }
            return nil
        }
        let type = contentType
        if let type, type.conforms(to: .image) { return date(.dateTaken) ?? dateCreated ?? dateModified }
        if let type, type.conforms(to: .movie) || type.conforms(to: .video) { return date(.mediaCreated) ?? dateCreated ?? dateModified }
        let ext = fileExtension.lowercased()
        if ext == "eml" || ext == "emlx" { return date(.dateSent) ?? dateModified }
        return dateModified
    }

    /// The `perceivedType` value identifier (C.1.1).
    var perceivedTypeID: String {
        guard !isFolderLike, let type = contentType else { return "unspecified" }
        if type.conforms(to: .image) { return "image" }
        if type.conforms(to: .audio) { return "audio" }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return "video" }
        if type.conforms(to: .archive) || type.conforms(to: .zip) || type.conforms(to: .gzip) { return "compressed" }
        if type.conforms(to: .application) || type.conforms(to: .applicationBundle) || type.conforms(to: .executable) {
            return "application"
        }
        if type.conforms(to: .plainText) || type.conforms(to: .sourceCode) { return "text" }
        if type.conforms(to: .text) || type.conforms(to: .compositeContent) || type.conforms(to: .pdf)
            || type.conforms(to: .presentation) || type.conforms(to: .spreadsheet) {
            return "document"
        }
        return "unspecified"
    }
}
