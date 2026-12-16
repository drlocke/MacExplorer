import ExplorerCore
import Foundation

/// The `Backups/` folder of the store directory: copies written before migrations and resets,
/// and unreadable documents moved out of the way (MAC-G073, TAB-070).
///
/// File names end in a UTC timestamp `yyyyMMdd-HHmmss` (plus `-2`, `-3` … when two backups fall
/// into the same second), so they sort chronologically; ``prune(prefix:keep:)`` keeps the newest.
struct BackupFolder: Sendable {
    let url: URL
    let clock: StoreClock

    init(url: URL, clock: StoreClock) {
        self.url = url
        self.clock = clock
    }

    /// `<base>-<timestamp>.json` (unique in the folder).
    func timestampedName(_ base: String, date: Date? = nil) -> String {
        base + "-" + JSONCoding.timestamp(date ?? clock.now()) + ".json"
    }

    /// A URL in the folder for `name` that does not exist yet (`-2`, `-3` … inserted before the
    /// extension when needed).
    func uniqueURL(for name: String) -> URL {
        let fileManager = FileManager.default
        var candidate = url.appendingPathComponent(name) // posix-name: generated backup name
        guard fileManager.fileExists(atPath: candidate.path) else { return candidate }
        let stem = (name as NSString).deletingPathExtension
        let pathExtension = (name as NSString).pathExtension
        var counter = 2
        repeat {
            let numbered = stem + "-\(counter)" + (pathExtension.isEmpty ? "" : "." + pathExtension)
            candidate = url.appendingPathComponent(numbered) // posix-name: numbered backup name
            counter += 1
        } while fileManager.fileExists(atPath: candidate.path)
        return candidate
    }

    private func ensureExists() throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    /// Writes `data` as a new backup file named `name` (made unique) and returns its URL.
    @discardableResult
    func write(_ data: Data, named name: String) throws -> URL {
        try ensureExists()
        let target = uniqueURL(for: name)
        try data.write(to: target, options: [.atomic])
        return target
    }

    /// Copies `source` into the folder as `name` (made unique).
    @discardableResult
    func copy(_ source: URL, named name: String) throws -> URL {
        try ensureExists()
        let target = uniqueURL(for: name)
        try FileManager.default.copyItem(at: source, to: target)
        return target
    }

    /// Moves `source` into the folder as `name` (made unique).
    @discardableResult
    func move(_ source: URL, named name: String) throws -> URL {
        try ensureExists()
        let target = uniqueURL(for: name)
        try FileManager.default.moveItem(at: source, to: target)
        return target
    }

    /// The file names in the folder that start with `prefix`, oldest first.
    func files(withPrefix prefix: String) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        return names.filter { $0.hasPrefix(prefix) }.sorted { Self.sortKey($0) < Self.sortKey($1) }
    }

    /// Deletes the oldest files starting with `prefix` beyond the newest `keep`.
    func prune(prefix: String, keep: Int) {
        let matching = files(withPrefix: prefix)
        guard matching.count > keep else { return }
        for name in matching.dropLast(max(keep, 0)) {
            do {
                try FileManager.default.removeItem(at: url.appendingPathComponent(name)) // posix-name: readdir name
            } catch {
                Log.stores.error("Could not remove old backup \(name, privacy: .public): \(ExplorerError.logDescription(of: error), privacy: .public)")
            }
        }
    }

    /// Orders by the trailing timestamp, then by the uniqueness counter, then by name.
    static func sortKey(_ name: String) -> String {
        let stem = (name as NSString).deletingPathExtension
        let parts = stem.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        // …-yyyyMMdd-HHmmss or …-yyyyMMdd-HHmmss-n
        func isDigits(_ text: String, count: Int) -> Bool { text.count == count && text.allSatisfy(\.isNumber) }
        var counter = 1
        var end = parts.count
        if end >= 3, let last = parts.last, !isDigits(last, count: 6), let number = Int(last), isDigits(parts[end - 2], count: 6) {
            counter = number
            end -= 1
        }
        guard end >= 2, isDigits(parts[end - 1], count: 6), isDigits(parts[end - 2], count: 8) else { return "0-" + name }
        return parts[end - 2] + parts[end - 1] + String(format: "%06d", counter) + name
    }
}
