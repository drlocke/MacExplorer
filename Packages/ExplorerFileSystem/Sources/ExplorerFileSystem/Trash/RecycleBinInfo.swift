import ExplorerCore
import Foundation

/// A Windows Recycle Bin `$I` file (DEVICES-G11): the original path, size and deletion date of
/// the matching `$R` item in `$RECYCLE.BIN\<SID>\`.
///
/// - Version 2 (Windows 10 and later): int64 version, int64 size, int64 FILETIME, int32 path
///   length in UTF-16 units including the NUL, UTF-16LE path.
/// - Version 1 (Vista to 8.1): int64 version, int64 size, int64 FILETIME, fixed 260-unit
///   UTF-16LE path.
///
/// FILETIME counts 100-ns ticks since 1601-01-01 UTC.
public struct RecycleBinInfo: Sendable, Hashable {
    public var version: Int64
    /// The original size in bytes.
    public var size: Int64
    /// The deletion date (UTC).
    public var dateDeleted: Date
    /// The original path as Windows wrote it ("E:\Photos\x.jpg").
    public var originalPath: String

    public init(version: Int64, size: Int64, dateDeleted: Date, originalPath: String) {
        self.version = version
        self.size = size
        self.dateDeleted = dateDeleted
        self.originalPath = originalPath
    }

    /// Seconds between 1601-01-01 and 1970-01-01.
    static let fileTimeEpochOffset: TimeInterval = 11_644_473_600

    /// A FILETIME value as a date.
    public static func date(fileTime: Int64) -> Date {
        Date(timeIntervalSince1970: TimeInterval(fileTime) / 10_000_000 - fileTimeEpochOffset)
    }

    /// The FILETIME of a date.
    public static func fileTime(of date: Date) -> Int64 {
        Int64(((date.timeIntervalSince1970 + fileTimeEpochOffset) * 10_000_000).rounded())
    }

    /// Parses a `$I` file; `nil` for anything else.
    public init?(data: Data) {
        func int64(_ offset: Int) -> Int64? {
            guard offset + 8 <= data.count else { return nil }
            var value: UInt64 = 0
            for index in (0..<8).reversed() { value = value << 8 | UInt64(data[data.startIndex + offset + index]) }
            return Int64(bitPattern: value)
        }
        func int32(_ offset: Int) -> Int32? {
            guard offset + 4 <= data.count else { return nil }
            var value: UInt32 = 0
            for index in (0..<4).reversed() { value = value << 8 | UInt32(data[data.startIndex + offset + index]) }
            return Int32(bitPattern: value)
        }
        func utf16(_ offset: Int, units: Int) -> String? {
            guard units > 0, offset + units * 2 <= data.count else { return nil }
            let raw = data.subdata(in: (data.startIndex + offset)..<(data.startIndex + offset + units * 2))
            guard let text = String(data: raw, encoding: .utf16LittleEndian) else { return nil }
            return text.split(separator: "\0", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init)
        }
        guard let version = int64(0), let size = int64(8), let fileTime = int64(16) else { return nil }
        let path: String?
        switch version {
        case 1:
            path = utf16(24, units: min(260, (data.count - 24) / 2))
        case 2:
            guard let units = int32(24), units > 0, units < 32_768 else { return nil }
            path = utf16(28, units: Int(units))
        default:
            return nil
        }
        guard let path, !path.isEmpty else { return nil }
        self.init(version: version, size: size, dateDeleted: Self.date(fileTime: fileTime), originalPath: path)
    }

    /// Encodes a version 2 `$I` file (fixtures and tests).
    public func encodedVersion2() -> Data {
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        append(Int64(2))
        append(size)
        append(Self.fileTime(of: dateDeleted))
        let units = Array((originalPath + "\0").utf16)
        append(Int32(units.count))
        for unit in units { append(unit) }
        return data
    }

    /// The original name (last path component).
    public var originalName: String {
        originalPath.split(whereSeparator: { $0 == "\\" || $0 == "/" }).last.map(String.init) ?? originalPath
    }

    /// The original folder as written ("E:\Photos").
    public var originalFolder: String {
        guard let separator = originalPath.lastIndex(where: { $0 == "\\" }) else { return "" }
        return String(originalPath[..<separator])
    }

    /// The restore target on a volume mounted at `volumeRoot`: the path relative to the volume
    /// root with the drive letter dropped (`E:\Photos\x.jpg` → `/Volumes/X/Photos/x.jpg`).
    public func restorePath(volumeRoot: String) -> String {
        var components = originalPath.split(whereSeparator: { $0 == "\\" || $0 == "/" }).map(String.init)
        if let first = components.first, first.count == 2, first.last == ":" { components.removeFirst() }
        return TrashRecord.absolutePath(components.joined(separator: "/"), volumeRoot: volumeRoot)
    }

    /// The `$I` name of a `$R` item (`$RABC123.jpg` → `$IABC123.jpg`).
    public static func infoName(forItemName name: String) -> String? {
        guard name.hasPrefix("$R"), name.count > 2 else { return nil }
        return "$I" + name.dropFirst(2)
    }
}
