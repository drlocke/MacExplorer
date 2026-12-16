import Foundation

/// The on-disk form of Finder tags: the `com.apple.metadata:_kMDItemUserTags` extended
/// attribute, a binary property list of strings "Name\nN" where N is the Finder label number
/// (``TagColor`` raw value, 0 for colourless tags). The single coding of the app: the tag
/// reader (ExplorerFileSystem), the tag writers (ExplorerOperations) and the search crawler
/// (ExplorerSearch) all use it, so colours read and written always agree (MAC-G021, MAC-G023).
public extension FinderTag {
    /// The extended attribute that stores an item's tags.
    static let userTagsAttributeName = "com.apple.metadata:_kMDItemUserTags"

    /// The attribute entry of the tag ("Work\n6"; "Draft\n0" without a colour).
    var userTagsEntry: String { "\(name)\n\(color.rawValue)" }

    /// A tag from one attribute entry: "Name\nN" (unknown label numbers become colourless) or a
    /// bare "Name". A suffix that is not a number belongs to the name.
    init(userTagsEntry entry: String) {
        guard let newline = entry.lastIndex(of: "\n") else {
            self.init(name: entry)
            return
        }
        let suffix = entry[entry.index(after: newline)...]
        guard !suffix.isEmpty, suffix.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            self.init(name: entry)
            return
        }
        self.init(name: String(entry[..<newline]), color: Int(suffix).flatMap(TagColor.init(rawValue:)) ?? .none)
    }

    /// The tags of an attribute value in stored order; entries without a name, non-string
    /// entries and repeats (compared like tag names, ``TagRef/normalizedName``) are skipped. A
    /// value that is not a property list of strings yields no tags.
    static func tags(fromUserTagsAttribute data: Data) -> [FinderTag] {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil), let entries = plist as? [Any] else {
            return []
        }
        var result: [FinderTag] = []
        var seen = Set<String>()
        for case let entry as String in entries {
            let tag = FinderTag(userTagsEntry: entry)
            guard !tag.name.isEmpty, seen.insert(tag.reference.normalizedName).inserted else { continue }
            result.append(tag)
        }
        return result
    }

    /// The attribute value (binary property list) of `tags`.
    static func userTagsAttribute(for tags: [FinderTag]) -> Data {
        (try? PropertyListSerialization.data(fromPropertyList: tags.map(\.userTagsEntry), format: .binary, options: 0)) ?? Data()
    }
}
