import ExplorerCore
import Foundation

/// Legacy iCloud placeholder stubs `.Name.ext.icloud` (DEV-074).
///
/// Before File Provider, iCloud represented evicted files by a hidden stub next to the missing
/// file: a small binary property list with `NSURLNameKey` (the real name), `NSURLFileSizeKey`
/// (the logical size) and `NSURLFileResourceTypeKey`. Listings present the stub as the real item
/// ("Report.pdf", cloud-only, logical size); the stub itself is never shown, renamed or copied.
/// Downloading uses `FileManager.startDownloadingUbiquitousItem(at:)` on the real URL.
public enum LegacyCloudPlaceholder {
    /// The parsed stub.
    public struct Stub: Sendable, Hashable {
        /// The real item's name ("Report.pdf").
        public var name: String
        /// The logical size of the real item, when recorded.
        public var size: Int64?
        /// Whether the real item is a folder.
        public var isDirectory: Bool
    }

    /// The largest stub that is read (stubs are a few hundred bytes).
    static let maximumStubSize = 64 * 1024

    /// Whether a name is a placeholder stub name (`.X.icloud`).
    public static func isStubName(_ name: String) -> Bool {
        name.hasPrefix(".") && name.hasSuffix(".icloud") && name.count > ".x.icloud".count - 1
    }

    /// The real name encoded in a stub name (`.Report.pdf.icloud` → `Report.pdf`).
    public static func realName(fromStubName name: String) -> String? {
        guard isStubName(name) else { return nil }
        let inner = name.dropFirst().dropLast(".icloud".count)
        return inner.isEmpty ? nil : String(inner)
    }

    /// Parses the stub's property list; the name falls back to the stub name.
    public static func parse(_ data: Data, stubName: String) -> Stub? {
        let fallback = realName(fromStubName: stubName)
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return fallback.map { Stub(name: $0, size: nil, isDirectory: false) }
        }
        let name = (plist["NSURLNameKey"] as? String).flatMap { $0.isEmpty || $0.contains("/") ? nil : $0 } ?? fallback
        guard let name else { return nil }
        let size = (plist["NSURLFileSizeKey"] as? NSNumber)?.int64Value
        let type = plist["NSURLFileResourceTypeKey"] as? String
        return Stub(name: name, size: size, isDirectory: type == "NSURLFileResourceTypeDirectory")
    }

    /// Requests the download of a presented placeholder item (DEV-074: opening it or Download
    /// Now downloads the real file). `start` defaults to
    /// `FileManager.startDownloadingUbiquitousItem(at:)` on the real URL.
    public static func requestDownload(
        of item: FileItem,
        start: (URL) throws -> Void = { try FileManager.default.startDownloadingUbiquitousItem(at: $0) }
    ) throws(ExplorerError) {
        do {
            try start(item.url)
        } catch {
            throw ExplorerError(error, url: item.url)
        }
    }

    /// Reads and parses a stub (T2 read of a small file; never on network volumes).
    static func read(atPath path: String) -> Stub? {
        let stubName = POSIX.lastComponent(path)
        guard let handle = FileHandle(forReadingAtPath: path) else {
            return realName(fromStubName: stubName).map { Stub(name: $0, size: nil, isDirectory: false) }
        }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: maximumStubSize)) ?? Data()
        return parse(data, stubName: stubName)
    }
}
