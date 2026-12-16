import ExplorerCore
import Foundation

/// Finds the colour of a Finder tag (MAC-G022): from the tag xattr of an item that carries it,
/// or, for a tag without items, by asking the system to resolve the name.
public protocol TagColorResolving: Sendable {
    /// The colour of `name`: read from `sampleItem`'s `com.apple.metadata:_kMDItemUserTags` when
    /// given, otherwise resolved by the system. `nil` when it cannot be determined.
    func color(ofTag name: String, sampleItem: URL?) -> TagColor?
}

/// The production resolver (file-system I/O; call off the main actor).
///
/// - On disk a tag is the string `"<name>\n<colorIndex>"` in the binary property-list array of
///   the xattr `com.apple.metadata:_kMDItemUserTags`.
/// - A tag without items gets its colour by writing the name to a scratch file in the app's
///   Caches folder and reading `labelNumberKey` back: the system resolves known names from the
///   user's tag database. Tag names are never taken from `NSWorkspace.fileLabels`.
public struct SystemTagColorProbe: TagColorResolving {
    /// The xattr that holds an item's tags.
    public static let tagAttributeName = FinderTag.userTagsAttributeName

    /// The folder for scratch files (the app's Caches folder; tests pass a temporary folder).
    public let scratchDirectory: URL

    public init(scratchDirectory: URL) {
        self.scratchDirectory = scratchDirectory
    }

    /// `~/Library/Caches/de.macexplorer.MacExplorer/TagProbe` of the current user: inside the app's
    /// Caches folder, so "Also remove my data" and `brew uninstall --zap` remove it with the rest.
    public static var standard: SystemTagColorProbe {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return SystemTagColorProbe(scratchDirectory: caches.appendingPathComponent("de.macexplorer.MacExplorer/TagProbe", isDirectory: true))
    }

    public func color(ofTag name: String, sampleItem: URL?) -> TagColor? {
        if let sampleItem, let color = Self.storedTags(of: sampleItem).first(where: { TagMatcher.namesMatch($0.name, name) })?.color {
            return color
        }
        return resolveThroughScratchFile(name)
    }

    /// The tags stored on an item (name and colour), in stored order.
    public static func storedTags(of url: URL) -> [(name: String, color: TagColor)] {
        let path = url.path
        let size = getxattr(path, tagAttributeName, nil, 0, 0, 0)
        guard size > 0 else { return [] }
        var buffer = [UInt8](repeating: 0, count: size)
        let read = getxattr(path, tagAttributeName, &buffer, size, 0, 0)
        guard read > 0 else { return [] }
        return parse(Data(buffer.prefix(read)))
    }

    /// Parses the property-list array of the tag xattr (Core's coding,
    /// ``FinderTag/tags(fromUserTagsAttribute:)``).
    public static func parse(_ data: Data) -> [(name: String, color: TagColor)] {
        FinderTag.tags(fromUserTagsAttribute: data).map { ($0.name, $0.color) }
    }

    /// `"Rot\n6"` → ("Rot", .red); an entry without a numeric colour suffix has no colour
    /// (Core's ``FinderTag/init(userTagsEntry:)``).
    public static func parseEntry(_ entry: String) -> (name: String, color: TagColor) {
        let tag = FinderTag(userTagsEntry: entry)
        return (tag.name, tag.color)
    }

    private func resolveThroughScratchFile(_ name: String) -> TagColor? {
        let fileManager = FileManager.default
        do {
            try fileManager.createDirectory(at: scratchDirectory, withIntermediateDirectories: true)
            var file = scratchDirectory.appendingPathComponent("probe-\(UUID().uuidString)", isDirectory: false) // posix-name: generated ASCII name
            try Data().write(to: file)
            defer { try? fileManager.removeItem(at: file) }
            var values = URLResourceValues()
            values.tagNames = [name]
            try file.setResourceValues(values)
            file.removeAllCachedResourceValues()
            if let stored = Self.storedTags(of: file).first(where: { TagMatcher.namesMatch($0.name, name) }) {
                return stored.color
            }
            let label = try file.resourceValues(forKeys: [.labelNumberKey]).labelNumber
            return label.flatMap(TagColor.init(rawValue:))
        } catch {
            Log.stores.error("Could not resolve the colour of a tag: \(ExplorerError.logDescription(of: error), privacy: .public)")
            return nil
        }
    }
}

/// Fixed colours (tests, previews).
public struct StaticTagColorResolver: TagColorResolving {
    private let colors: [String: TagColor]

    /// Colours keyed by tag name (compared like Finder: case- and normalization-insensitive).
    public init(_ colors: [String: TagColor] = [:]) {
        var normalized: [String: TagColor] = [:]
        for (name, color) in colors { normalized[TagRef(name: name).normalizedName] = color }
        self.colors = normalized
    }

    public func color(ofTag name: String, sampleItem: URL?) -> TagColor? {
        if let sampleItem, let stored = SystemTagColorProbe.storedTags(of: sampleItem).first(where: { TagMatcher.namesMatch($0.name, name) }) {
            return stored.color
        }
        return colors[TagRef(name: name).normalizedName]
    }
}
