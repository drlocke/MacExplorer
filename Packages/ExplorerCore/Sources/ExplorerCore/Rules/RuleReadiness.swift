import Foundation

/// Whether an item is complete (RULE-010): rules never touch a running download or copy.
public enum RuleReadiness {
    /// Extensions of downloads and copies in progress.
    static let unfinishedExtensions: Set<String> = [
        "crdownload", "download", "part", "partial", "opdownload", "aria2", "filepart", "tmp", "temp", "!ut", "!qb", "bc!",
    ]

    /// Whether the name is the one of an unfinished or helper file: `x.pdf.crdownload`,
    /// `~$letter.docx`, `.x.swp`.
    public static func hasTemporaryName(_ name: String) -> Bool {
        if name.hasPrefix(".") || name.hasPrefix("~$") || name.hasSuffix("~") { return true }
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return false }
        return unfinishedExtensions.contains(name[name.index(after: dot)...].lowercased())
    }

    /// The items of one folder that may be handled: no hidden items, no temporary names, and no
    /// items another file in the folder shows to be unfinished (Firefox writes `x.pdf.part` next
    /// to an empty `x.pdf`).
    public static func finishedItems(in items: [FileItem]) -> [FileItem] {
        let unfinished = items.filter { hasTemporaryName($0.name) && !$0.name.hasPrefix(".") }
        let namesInProgress = Set(unfinished.map { item in
            (item.name as NSString).deletingPathExtension.lowercased()
        })
        let hasPartialDownload = unfinished.contains { ($0.name as NSString).pathExtension.lowercased() == "part" }
        return items.filter { item in
            if item.isHidden || hasTemporaryName(item.name) || namesInProgress.contains(item.name.lowercased()) { return false }
            return !(hasPartialDownload && !item.isFolderLike && item.size == 0)
        }
    }
}

/// Waits until items stop changing (RULE-010): the same size and date in two looks that are
/// ``quietTime`` apart. Items nobody touched for a while need no second look.
public struct RuleSettling: Sendable {
    /// The time without a change.
    public static let quietTime: TimeInterval = 2
    /// The age at which one look is enough.
    static let restingAge: TimeInterval = 60

    private var seen: [String: (signature: Signature, since: Date)] = [:]

    private struct Signature: Hashable {
        var size: Int64?
        var modified: Date?
        var contents: Int
    }

    /// Nothing seen yet.
    public init() {}

    /// Whether an item is settled at `now`. `contents` is a signature of what a folder holds
    /// (0 for files).
    public mutating func isSettled(_ item: FileItem, contents: Int = 0, now: Date) -> Bool {
        let path = Location.normalizedPath(item.url.path(percentEncoded: false))
        let signature = Signature(size: item.size, modified: item.dateModified, contents: contents)
        let isResting = [item.dateModified, item.dateAdded ?? item.dateCreated].allSatisfy { date in
            date.map { now.timeIntervalSince($0) > Self.restingAge } ?? false
        }
        if isResting, !item.isFolderLike || contents == 0 {
            seen[path] = nil
            return true
        }
        guard let known = seen[path], known.signature == signature else {
            seen[path] = (signature, now)
            return false
        }
        guard now.timeIntervalSince(known.since) >= Self.quietTime else { return false }
        seen[path] = nil
        return true
    }

    /// Whether an item waits for a second look.
    public var isWaiting: Bool { !seen.isEmpty }

    /// Forgets items that are gone.
    public mutating func keep(only paths: Set<String>) {
        seen = seen.filter { paths.contains($0.key) }
    }
}
