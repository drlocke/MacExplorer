import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// Builds ``FileItem``s from Spotlight results.
///
/// Names always come from the result URL through the display codec, never from the raw
/// `kMDItemDisplayName` (NAV-G006). Firmlinked paths are canonicalized (`/System/Volumes/Data/Users`
/// → `/Users`, SRCH-012). The Date accessed of Spotlight results is the last-opened date (D-23).
public enum SpotlightItemFactory {
    /// The attributes every search result reads.
    public static let baseAttributes: [String] = [
        NSMetadataItemPathKey, "kMDItemFSName", "kMDItemContentType", "kMDItemContentTypeTree", "kMDItemKind", "kMDItemFSSize",
        "kMDItemFSCreationDate", "kMDItemFSContentChangeDate", "kMDItemLastUsedDate", "kMDItemDateAdded", "kMDItemFSInvisible",
        "kMDItemFSIsExtensionHidden", "kMDItemUserTags", "kMDItemTitle", "kMDItemAuthors", "kMDItemKeywords",
        "kMDItemContentCreationDate", "kMDItemPixelWidth", "kMDItemPixelHeight", "kMDItemFSOwnerUserID", "_kMDItemFinderLabel",
    ]

    /// The attributes a query needs: the base set plus the Spotlight attributes of every
    /// property it references (so the post-filter and "Matched in" see them).
    public static func attributes(for query: SearchQuery) -> [String] {
        var result = baseAttributes
        var seen = Set(result)
        for key in query.referencedProperties.sorted() {
            for attribute in PropertyRegistry.spotlightAttributes(for: key) where seen.insert(attribute).inserted {
                result.append(attribute)
            }
        }
        for attribute in rawAttributes(in: query) where seen.insert(attribute).inserted {
            result.append(attribute)
        }
        return result
    }

    static func rawAttributes(in query: SearchQuery) -> [String] {
        switch query {
        case .and(let operands), .or(let operands): return operands.flatMap(rawAttributes)
        case .not(let operand): return rawAttributes(in: operand)
        case .restriction(let restriction):
            if case .spotlightAttribute(let name) = restriction.property { return [name] }
            return []
        case .all, .nothing, .term: return []
        }
    }

    /// The item of a Spotlight result, `nil` for results without a path.
    public static func item(from result: SpotlightResult, referencedKeys: Set<PropertyKey> = []) -> FileItem {
        let url = SearchPaths.canonicalURL(result.url)
        let attributes = result.attributes
        let name = url.lastPathComponent
        let tree = Set(attributes["kMDItemContentTypeTree"]?.strings ?? [])
        let contentTypeID = attributes["kMDItemContentType"]?.string
        let contentType = contentTypeID.flatMap { UTType($0) } ?? UTType(filenameExtension: url.pathExtension)
        let kind: ItemKind
        if tree.contains("com.apple.alias-file") || contentTypeID == "com.apple.alias-file" {
            kind = .alias
        } else if tree.contains("public.symlink") {
            kind = .symlink
        } else if tree.contains("public.volume") {
            kind = .volume
        } else if tree.contains("com.apple.package") || tree.contains("com.apple.bundle") || (contentType?.conforms(to: .package) ?? false) {
            kind = tree.contains("public.folder") || tree.contains("public.directory") || contentType?.conforms(to: .directory) == true ? .package : .file
        } else if tree.contains("public.folder") || tree.contains("public.directory") {
            kind = .folder
        } else {
            kind = .file
        }
        var flags: ItemFlags = []
        if (attributes["kMDItemFSInvisible"]?.number ?? 0) != 0 || name.hasPrefix(".") { flags.insert(.hidden) }
        if (attributes["kMDItemFSIsExtensionHidden"]?.number ?? 0) != 0 { flags.insert(.extensionHidden) }
        if kind == .package { flags.insert(.package) }
        let tagNames = attributes["kMDItemUserTags"]?.strings ?? []
        var extra: [PropertyKey: PropertyValue] = [:]
        let texts: [(PropertyKey, String)] = [(.title, "kMDItemTitle"), (.authors, "kMDItemAuthors"), (.keywords, "kMDItemKeywords")]
        for (key, attribute) in texts {
            if let value = attributes[attribute] {
                let converted = PropertyRegistry.value(fromSpotlight: [value], for: key)
                if !converted.isNone { extra[key] = converted }
            }
        }
        if let width = attributes["kMDItemPixelWidth"]?.number, let height = attributes["kMDItemPixelHeight"]?.number {
            extra[.dimensions] = .dimensions(width: Int(width), height: Int(height))
            extra[.width] = .integer(Int64(width))
            extra[.height] = .integer(Int64(height))
        }
        // The Spotlight backend reads the kind-dependent dates from kMDItemContentCreationDate (C.1.9, C.1.13, C.1.15).
        if let created = attributes["kMDItemContentCreationDate"]?.date, let contentType {
            if contentType.conforms(to: .image) { extra[.dateTaken] = .date(created) }
            if contentType.conforms(to: .movie) || contentType.conforms(to: .video) { extra[.mediaCreated] = .date(created) }
            if contentType.identifier == "com.apple.mail.emlx" || contentType.identifier == "com.apple.mail.email" { extra[.dateSent] = .date(created) }
        }
        if let uid = attributes["kMDItemFSOwnerUserID"]?.number, let owner = AccountNames.userName(forID: uid_t(uid)) {
            extra[.owner] = .string(owner)
        }
        for key in referencedKeys where extra[key] == nil {
            let attributeNames = PropertyRegistry.spotlightAttributes(for: key)
            guard !attributeNames.isEmpty, key != .owner else { continue }
            let values = attributeNames.compactMap { attributes[$0] }
            guard !values.isEmpty else { continue }
            let value = PropertyRegistry.value(fromSpotlight: values, for: key)
            if !value.isNone { extra[key] = value }
        }
        for (attribute, value) in attributes where attribute.hasPrefix("kMDItem") || attribute.hasPrefix("_kMDItem") {
            let key = PropertyKey(attribute)
            if extra[key] == nil, !PropertyCatalog.contains(key) {
                switch value {
                case .string(let string): extra[key] = .string(string)
                case .strings(let strings): extra[key] = .strings(strings)
                case .number(let number): extra[key] = .number(number)
                case .date(let date): extra[key] = .date(date)
                }
            }
        }
        return FileItem(
            url: url, name: name, displayName: FileNameCodec.display(fromPOSIX: name), kind: kind, contentType: contentType,
            typeDescription: TypeDescriptionResolver.shared.typeDescription(kind: kind, name: name, contentType: contentType),
            size: kind == .folder ? nil : attributes["kMDItemFSSize"].flatMap(\.number).map { Int64($0) },
            dateCreated: attributes["kMDItemFSCreationDate"]?.date, dateModified: attributes["kMDItemFSContentChangeDate"]?.date,
            dateAccessed: attributes["kMDItemLastUsedDate"]?.date, dateAdded: attributes["kMDItemDateAdded"]?.date, flags: flags,
            tags: tagNames.map { FinderTag(name: $0) }, extra: extra
        )
    }

    /// The legacy Finder label of a result (`_kMDItemFinderLabel`, SEARCH-G013).
    static func legacyLabel(of result: SpotlightResult) -> TagColor? {
        guard let number = result.attributes["_kMDItemFinderLabel"]?.number else { return nil }
        return TagColor(rawValue: Int(number))
    }
}

/// Account names for uids (`getpwuid`, cached) and uids for names (`getpwnam`).
enum AccountNames {
    static func userName(forID uid: uid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 1024)
        var entry = passwd()
        var result: UnsafeMutablePointer<passwd>?
        guard getpwuid_r(uid, &entry, &buffer, buffer.count, &result) == 0, result != nil, let name = entry.pw_name else { return nil }
        return String(cString: name)
    }

    static func userID(forName name: String) -> uid_t? {
        var buffer = [CChar](repeating: 0, count: 1024)
        var entry = passwd()
        var result: UnsafeMutablePointer<passwd>?
        guard getpwnam_r(name, &entry, &buffer, buffer.count, &result) == 0, result != nil else { return nil }
        return entry.pw_uid
    }
}
