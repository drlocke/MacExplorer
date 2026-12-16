import ExplorerCore
import Foundation

/// Reads Finder tags (T2): the `com.apple.metadata:_kMDItemUserTags` extended attribute, a
/// binary property list of strings "Name\nN" where N is the Finder label number (TagColor). The
/// coding is Core's (``FinderTag/tags(fromUserTagsAttribute:)``), shared with the tag writers.
public enum TagReader {
    /// The extended attribute that stores the tags.
    public static let attributeName = FinderTag.userTagsAttributeName

    /// The tags of the item at `url` (blocking); an item without tags returns `[]`.
    public static func tags(at url: URL) throws(ExplorerError) -> [FinderTag] {
        BlockingCallGuard.check()
        guard let data = try ExtendedAttributes.value(attributeName, atPath: POSIX.path(url)) else { return [] }
        return parse(data)
    }

    /// Parses the attribute value; malformed entries and repeats are skipped.
    public static func parse(_ data: Data) -> [FinderTag] {
        FinderTag.tags(fromUserTagsAttribute: data)
    }

    /// Parses one "Name\nN" entry.
    public static func parse(entry: String) -> FinderTag {
        FinderTag(userTagsEntry: entry)
    }

    /// Encodes tags in the attribute format (used by tests and by writers).
    public static func encode(_ tags: [FinderTag]) -> Data {
        FinderTag.userTagsAttribute(for: tags)
    }
}

/// The quarantine properties of a downloaded file (DEV-169, attribute letter Q).
public struct QuarantineInfo: Sendable, Hashable {
    /// `LSQuarantineAgentName` ("Safari").
    public var agentName: String?
    /// `LSQuarantineAgentBundleIdentifier`.
    public var agentBundleIdentifier: String?
    /// `LSQuarantineDataURL`: the download address.
    public var dataURL: URL?
    /// `LSQuarantineOriginURL`: the page the download came from.
    public var originURL: URL?
    /// `LSQuarantineTimeStamp`: when the file was downloaded (Date downloaded fallback).
    public var timestamp: Date?
    /// `LSQuarantineType` (`LSQuarantineTypeWebDownload` …).
    public var type: String?
    /// The raw `com.apple.quarantine` value, restored by Undo of Unblock.
    public var rawValue: Data?

    public init(agentName: String? = nil, agentBundleIdentifier: String? = nil, dataURL: URL? = nil, originURL: URL? = nil,
                timestamp: Date? = nil, type: String? = nil, rawValue: Data? = nil) {
        self.agentName = agentName
        self.agentBundleIdentifier = agentBundleIdentifier
        self.dataURL = dataURL
        self.originURL = originURL
        self.timestamp = timestamp
        self.type = type
        self.rawValue = rawValue
    }

    /// The extended attribute holding the raw quarantine value.
    public static let attributeName = "com.apple.quarantine"

    /// The address shown after "Downloaded from:": the data URL, else the origin URL.
    public var sourceURL: URL? { dataURL ?? originURL }

    /// "Downloaded from: <URL> by Safari on 24.09.2026 10:02" / „Geladen von: <URL> mit Safari am
    /// 24.09.2026 10:02“ (Properties ▸ General, DEV-169); `dateText` is formatted by the caller
    /// in the D-22 style. `nil` without a source address.
    public func downloadedFromText(dateText: String?) -> String? {
        guard let address = sourceURL?.absoluteString else { return nil }
        switch (agentName, dateText) {
        case (let agent?, let date?): return loc("fs.quarantine.downloadedFromByOn \(address) \(agent) \(date)")
        case (let agent?, nil): return loc("fs.quarantine.downloadedFromBy \(address) \(agent)")
        case (nil, let date?): return loc("fs.quarantine.downloadedFromOn \(address) \(date)")
        case (nil, nil): return loc("fs.quarantine.downloadedFrom \(address)")
        }
    }

    /// "This file came from another computer and might be blocked to help protect this Mac."
    public static var blockedExplanation: String { loc("fs.quarantine.blocked") }
    /// "Removing the quarantine skips the macOS first-launch safety check." (unblocking an app).
    public static var unblockAppWarning: String { loc("fs.quarantine.unblockAppWarning") }

    /// Reads the quarantine of an item (blocking); `nil` when it is not quarantined.
    public static func read(at url: URL) throws(ExplorerError) -> QuarantineInfo? {
        BlockingCallGuard.check()
        guard let raw = try ExtendedAttributes.value(attributeName, atPath: POSIX.path(url)) else { return nil }
        var info = parse(rawValue: raw)
        var copy = url
        if let properties = try? copy.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties {
            info.merge(properties: properties)
        }
        copy.removeAllCachedResourceValues()
        return info
    }

    /// Parses the raw attribute "flags;hex-time;agent;UUID" (the fields LaunchServices writes).
    public static func parse(rawValue: Data) -> QuarantineInfo {
        var info = QuarantineInfo(rawValue: rawValue)
        let text = String(decoding: rawValue, as: UTF8.self).trimmingCharacters(in: .controlCharacters)
        let fields = text.split(separator: ";", omittingEmptySubsequences: false).map(String.init)
        if fields.count > 1, let seconds = UInt64(fields[1], radix: 16) {
            info.timestamp = Date(timeIntervalSince1970: TimeInterval(seconds))
        }
        if fields.count > 2, !fields[2].isEmpty { info.agentName = fields[2] }
        return info
    }

    /// Adds the LaunchServices quarantine dictionary (`URLResourceValues.quarantineProperties`).
    public mutating func merge(properties: [String: Any]) {
        if let agent = properties["LSQuarantineAgentName"] as? String, !agent.isEmpty { agentName = agent }
        if let bundle = properties["LSQuarantineAgentBundleIdentifier"] as? String { agentBundleIdentifier = bundle }
        if let data = properties["LSQuarantineDataURL"] as? URL { dataURL = data }
        if let data = properties["LSQuarantineDataURL"] as? String { dataURL = URL(string: data) }
        if let origin = properties["LSQuarantineOriginURL"] as? URL { originURL = origin }
        if let origin = properties["LSQuarantineOriginURL"] as? String { originURL = URL(string: origin) }
        if let date = properties["LSQuarantineTimeStamp"] as? Date { timestamp = date }
        if let kind = properties["LSQuarantineType"] as? String { type = kind }
    }
}

/// "Where from" (`kMDItemWhereFroms`, DEV-169, Appendix C `whereFrom`): the list of URLs a
/// downloaded file came from, read from the `com.apple.metadata:kMDItemWhereFroms` extended
/// attribute (a binary property list; works on non-indexed volumes).
public enum WhereFrom {
    /// The extended attribute name.
    public static let attributeName = "com.apple.metadata:kMDItemWhereFroms"

    /// The recorded sources of an item (blocking), `[]` when none.
    public static func sources(at url: URL) throws(ExplorerError) -> [String] {
        BlockingCallGuard.check()
        guard let data = try ExtendedAttributes.value(attributeName, atPath: POSIX.path(url)) else { return [] }
        return parse(data)
    }

    /// Parses the attribute value (an array of strings, or a single string).
    public static func parse(_ data: Data) -> [String] {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) else { return [] }
        if let list = plist as? [Any] { return list.compactMap { $0 as? String }.filter { !$0.isEmpty } }
        if let single = plist as? String, !single.isEmpty { return [single] }
        return []
    }
}
