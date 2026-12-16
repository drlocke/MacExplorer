import ExplorerCore
import Foundation

/// Recognizes in-flight download containers without published progress (MAC-G052).
///
/// Safari `.download` bundles, Chrome/Edge `.crdownload`, Firefox `.part`, generic `.partial`
/// and `.download` files are partial downloads. The classification is T1 (name and kind only);
/// the Safari bundle's `Info.plist` (bytes so far and total) is a T2 read. The extension table
/// is shared with the busy-item pre-flight of ExplorerOperations (OPS-G016) through
/// ``partialDownloadExtensions``.
public enum PartialDownloadDetector {
    /// The container kinds.
    public enum Kind: String, Sendable, Hashable, CaseIterable {
        /// A Safari `.download` bundle (a package; opening it resumes the download in Safari).
        case safariBundle
        /// Chrome or Edge `.crdownload`.
        case chromium
        /// Firefox `.part`.
        case firefox
        /// A generic `.partial` or `.download` file.
        case generic
    }

    /// Progress read from a Safari bundle's `Info.plist`.
    public struct BundleProgress: Sendable, Hashable {
        public var bytesSoFar: Int64?
        public var totalBytes: Int64?
        /// The download's source address, when recorded.
        public var sourceURL: URL?

        public init(bytesSoFar: Int64? = nil, totalBytes: Int64? = nil, sourceURL: URL? = nil) {
            self.bytesSoFar = bytesSoFar
            self.totalBytes = totalBytes
            self.sourceURL = sourceURL
        }
    }

    /// The SF Symbol of the "Partial download" badge.
    public static let badgeSymbolName = "arrow.down.circle.dotted"

    /// Lower-case extensions of partial download files (OPS-G016 shares this table).
    public static let partialDownloadExtensions: Set<String> = ["download", "crdownload", "part", "partial"]

    /// The `Info.plist` keys of a Safari download bundle (verification item of MAC-G052).
    public static let bytesSoFarKeys = ["DownloadEntryProgressBytesSoFar"]
    public static let totalBytesKeys = ["DownloadEntryProgressTotalToLoad"]
    public static let sourceURLKeys = ["DownloadEntryURL"]

    /// The partial-download kind of an item, `nil` for everything else.
    public static func kind(of item: FileItem) -> Kind? {
        kind(name: item.name, isDirectory: item.kind == .package || item.kind == .folder)
    }

    /// The partial-download kind from a name and whether the item is a folder or package.
    public static func kind(name: String, isDirectory: Bool) -> Kind? {
        let fileExtension = (name as NSString).pathExtension.lowercased()
        guard (name as NSString).deletingPathExtension.isEmpty == false else { return nil }
        switch fileExtension {
        case "download": return isDirectory ? .safariBundle : .generic
        case "crdownload": return isDirectory ? nil : .chromium
        case "part": return isDirectory ? nil : .firefox
        case "partial": return isDirectory ? nil : .generic
        default: return nil
        }
    }

    /// Reads the progress recorded in a Safari download bundle (T2; `nil` when the bundle has
    /// no readable `Info.plist`).
    public static func bundleProgress(ofBundleAt url: URL) -> BundleProgress? {
        BlockingCallGuard.check()
        let plistURL = url.appending(components: "Info.plist")
        guard let data = try? Data(contentsOf: plistURL, options: .mappedIfSafe), data.count < 1 << 20,
              let dictionary = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return nil
        }
        func integer(_ keys: [String]) -> Int64? {
            for key in keys {
                if let number = dictionary[key] as? NSNumber { return number.int64Value }
                if let text = dictionary[key] as? String, let value = Int64(text) { return value }
            }
            return nil
        }
        let source = sourceURLKeys.lazy.compactMap { (dictionary[$0] as? String).flatMap(URL.init(string:)) }.first
        return BundleProgress(bytesSoFar: integer(bytesSoFarKeys), totalBytes: integer(totalBytesKeys), sourceURL: source)
    }

    /// Stores `progress` on `item` (``ItemDetails/apply(to:)``): the bytes so far, the total and
    /// the source address go into ``FileItem/extra`` under the non-catalog keys
    /// ``PropertyKey/partialDownloadBytesSoFar``, ``PropertyKey/partialDownloadTotalBytes`` and
    /// ``PropertyKey/partialDownloadSource``. `nil` (a bundle without a readable `Info.plist`)
    /// records every value as known-absent, so a stale progress of an earlier load is cleared.
    public static func record(_ progress: BundleProgress?, in item: inout FileItem) {
        item.extra[.partialDownloadBytesSoFar] = progress?.bytesSoFar.map(PropertyValue.size) ?? PropertyValue.none
        item.extra[.partialDownloadTotalBytes] = progress?.totalBytes.map(PropertyValue.size) ?? PropertyValue.none
        item.extra[.partialDownloadSource] = progress?.sourceURL.map { PropertyValue.string($0.absoluteString) } ?? PropertyValue.none
    }

    /// The progress that ``record(_:in:)`` stored on `item`; `nil` when none was loaded or the
    /// bundle records none.
    public static func recordedProgress(of item: FileItem) -> BundleProgress? {
        func bytes(_ key: PropertyKey) -> Int64? {
            switch item.extra[key] {
            case .size(let value)?, .integer(let value)?: value
            default: nil
            }
        }
        var source: URL?
        if case .string(let text)? = item.extra[.partialDownloadSource] { source = URL(string: text) }
        let progress = BundleProgress(bytesSoFar: bytes(.partialDownloadBytesSoFar), totalBytes: bytes(.partialDownloadTotalBytes), sourceURL: source)
        return progress == BundleProgress() ? nil : progress
    }

    /// The Status column text of a listed item: ``statusText(progress:sizeFormatter:)`` with the
    /// progress its details recorded (a Safari bundle shows the bytes so far and the total).
    public static func statusText(for item: FileItem, sizeFormatter: SizeFormatter = SizeFormatter()) -> String {
        statusText(progress: recordedProgress(of: item), sizeFormatter: sizeFormatter)
    }

    /// The Status column text: "Incomplete download" / „Download unvollständig“, with the bytes
    /// so far and the total when known ("Incomplete download (12 MB of 80 MB)").
    public static func statusText(progress: BundleProgress? = nil, sizeFormatter: SizeFormatter = SizeFormatter()) -> String {
        if let progress, let soFar = progress.bytesSoFar, let total = progress.totalBytes, total > 0 {
            let done = sizeFormatter.string(fromByteCount: soFar)
            let all = sizeFormatter.string(fromByteCount: total)
            return loc("fs.download.incompleteProgress \(done) \(all)")
        }
        return loc("fs.download.incomplete")
    }

    /// The badge label "Partial download" / „Unvollständiger Download“.
    public static var badgeText: String { loc("fs.download.partialBadge") }
}

public extension PropertyKey {
    /// The bytes a Safari `.download` bundle has received so far (MAC-G052), carried in
    /// ``FileItem/extra`` as a size by ``PartialDownloadDetector/record(_:in:)``. Not a catalog
    /// property: no column, sort or AQS keyword addresses it.
    static let partialDownloadBytesSoFar = PropertyKey("_partialDownloadBytesSoFar")
    /// The total size of a Safari `.download` bundle's download (MAC-G052; see
    /// ``partialDownloadBytesSoFar``).
    static let partialDownloadTotalBytes = PropertyKey("_partialDownloadTotalBytes")
    /// The source address recorded in a Safari `.download` bundle (MAC-G052; see
    /// ``partialDownloadBytesSoFar``).
    static let partialDownloadSource = PropertyKey("_partialDownloadSource")
}
