import ExplorerCore
import Foundation

/// A tolerant reader of Finder's `.DS_Store` files (DEV-098): the buddy-allocator container
/// ("Bud1") with the "DSDB" B-tree of records `(file name, structure code, typed value)`.
///
/// Layout (all integers big-endian; file offsets are relative to byte 4):
/// - header: `00 00 00 01`, `"Bud1"`, root block offset, size, offset copy;
/// - root block: block count, block addresses (offset | log2 size in the low 5 bits, padded to a
///   multiple of 256), table of contents (`"DSDB"` → block number), free lists;
/// - DSDB block: root node, tree height, record count, node count, page size;
/// - nodes: `P` (0 for leaves, else the rightmost child), record count, records (internal nodes
///   put a child block number before each record).
///
/// Every read is bounds-checked; a damaged file yields the records that could be read, never a
/// crash. Trash folders use `ptbL` (original parent folder, relative to the volume root) and
/// `ptbN` (original name).
public struct DSStoreReader: Sendable {
    /// A record value.
    public enum Value: Sendable, Hashable {
        case bool(Bool)
        case long(Int32)
        case short(Int16)
        case type(String)
        case unicodeString(String)
        case blob(Data)
        case comp(UInt64)
        /// `dutc`: 1/65536 seconds since 1904-01-01.
        case date(Date)
    }

    /// One record.
    public struct Record: Sendable, Hashable {
        /// The file name the record describes ("." for the folder itself).
        public var fileName: String
        /// The four-character structure code ("ptbL", "Iloc", "bwsp").
        public var code: String
        public var value: Value
    }

    /// The Finder put-back facts of a trashed item.
    public struct PutBack: Sendable, Hashable {
        /// `ptbL`: the original parent folder relative to the volume root ("Users/alex/Documents/").
        public var parentPath: String?
        /// `ptbN`: the original name.
        public var originalName: String?

        /// The original absolute path of the item on a volume mounted at `volumeRoot`.
        public func originalPath(volumeRoot: String, trashedName: String) -> String? {
            guard let parentPath else { return nil }
            let name = originalName ?? trashedName
            let folder = TrashRecord.absolutePath(parentPath.split(separator: "/").joined(separator: "/"), volumeRoot: volumeRoot)
            return folder == "/" ? "/" + name : folder + "/" + name
        }
    }

    /// Every record that could be read, in file order.
    public let records: [Record]

    /// The largest file read (a `.DS_Store` of a huge folder stays far below).
    public static let maximumFileSize = 64 * 1024 * 1024

    /// Parses `data`; returns an empty reader for anything that is not a `.DS_Store`.
    public init(data: Data) {
        var parser = Parser(data: data)
        records = parser.parse()
    }

    /// Reads the file at `url` (blocking); a missing or unreadable file yields no records.
    public init(contentsOf url: URL) {
        BlockingCallGuard.check()
        guard let handle = FileHandle(forReadingAtPath: POSIX.path(url)) else {
            records = []
            return
        }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: Self.maximumFileSize)) ?? Data()
        var parser = Parser(data: data)
        records = parser.parse()
    }

    /// The records of one file name.
    public func records(for fileName: String) -> [Record] {
        records.filter { $0.fileName == fileName }
    }

    /// The put-back facts per trashed file name (records with `ptbL` or `ptbN`).
    public var putBackLocations: [String: PutBack] {
        var result: [String: PutBack] = [:]
        for record in records where record.code == "ptbL" || record.code == "ptbN" {
            guard case .unicodeString(let text) = record.value else { continue }
            var entry = result[record.fileName] ?? PutBack()
            if record.code == "ptbL" { entry.parentPath = text } else { entry.originalName = text }
            result[record.fileName] = entry
        }
        return result
    }

    // MARK: - Parser

    private struct Parser {
        let data: Data
        var visitedNodes = Set<UInt32>()
        var records: [Record] = []

        init(data: Data) {
            self.data = data
        }

        func uint32(at offset: Int) -> UInt32? {
            guard offset >= 0, offset + 4 <= data.count else { return nil }
            let base = data.startIndex + offset
            return UInt32(data[base]) << 24 | UInt32(data[base + 1]) << 16 | UInt32(data[base + 2]) << 8 | UInt32(data[base + 3])
        }

        func bytes(at offset: Int, count: Int) -> Data? {
            guard offset >= 0, count >= 0, offset + count <= data.count else { return nil }
            let base = data.startIndex + offset
            return data.subdata(in: base..<(base + count))
        }

        func fourCC(at offset: Int) -> String? {
            bytes(at: offset, count: 4).map { String(decoding: $0, as: UTF8.self) }
        }

        func utf16(at offset: Int, units: Int) -> String? {
            guard units >= 0, units < 1 << 20, let raw = bytes(at: offset, count: units * 2) else { return nil }
            return String(data: raw, encoding: .utf16BigEndian)
        }

        mutating func parse() -> [Record] {
            guard data.count >= 36, uint32(at: 0) == 1, fourCC(at: 4) == "Bud1",
                  let rootOffset = uint32(at: 8), let rootSize = uint32(at: 12) else { return [] }
            let root = Int(rootOffset) + 4
            guard rootSize > 0, root + Int(rootSize) <= data.count, let blockCount = uint32(at: root), blockCount < 1 << 20 else { return [] }
            var addresses: [UInt32] = []
            for index in 0..<Int(blockCount) {
                guard let address = uint32(at: root + 8 + index * 4) else { return [] }
                addresses.append(address)
            }
            let paddedCount = (Int(blockCount) + 255) / 256 * 256
            var cursor = root + 8 + paddedCount * 4
            guard let tocCount = uint32(at: cursor), tocCount < 1 << 16 else { return [] }
            cursor += 4
            var directory: [String: UInt32] = [:]
            for _ in 0..<Int(tocCount) {
                guard let lengthData = bytes(at: cursor, count: 1) else { break }
                let length = Int(lengthData[lengthData.startIndex])
                guard let name = bytes(at: cursor + 1, count: length), let block = uint32(at: cursor + 1 + length) else { break }
                directory[String(decoding: name, as: UTF8.self)] = block
                cursor += 5 + length
            }
            guard let dsdb = directory["DSDB"], let header = block(Int(dsdb), in: addresses), let rootNode = uint32(at: header.offset) else {
                return []
            }
            parseNode(rootNode, addresses: addresses, depth: 0)
            return records
        }

        func block(_ number: Int, in addresses: [UInt32]) -> (offset: Int, size: Int)? {
            guard number >= 0, number < addresses.count else { return nil }
            let address = addresses[number]
            let offset = Int(address & ~0x1F) + 4
            let size = 1 << Int(address & 0x1F)
            guard offset + min(size, 8) <= data.count else { return nil }
            return (offset, size)
        }

        mutating func parseNode(_ number: UInt32, addresses: [UInt32], depth: Int) {
            guard depth < 32, visitedNodes.insert(number).inserted, let node = block(Int(number), in: addresses),
                  let pointer = uint32(at: node.offset), let count = uint32(at: node.offset + 4), count < 1 << 20 else { return }
            var cursor = node.offset + 8
            let end = min(data.count, node.offset + node.size)
            for _ in 0..<Int(count) {
                if pointer != 0 {
                    guard let child = uint32(at: cursor) else { return }
                    cursor += 4
                    parseNode(child, addresses: addresses, depth: depth + 1)
                }
                guard cursor < end, let (record, next) = parseRecord(at: cursor) else { return }
                records.append(record)
                cursor = next
            }
            if pointer != 0 { parseNode(pointer, addresses: addresses, depth: depth + 1) }
        }

        func parseRecord(at offset: Int) -> (Record, Int)? {
            guard let length = uint32(at: offset), let name = utf16(at: offset + 4, units: Int(length)) else { return nil }
            var cursor = offset + 4 + Int(length) * 2
            guard let code = fourCC(at: cursor), let type = fourCC(at: cursor + 4) else { return nil }
            cursor += 8
            let value: Value
            switch type {
            case "bool":
                guard let byte = bytes(at: cursor, count: 1) else { return nil }
                value = .bool(byte[byte.startIndex] != 0)
                cursor += 1
            case "long":
                guard let raw = uint32(at: cursor) else { return nil }
                value = .long(Int32(bitPattern: raw))
                cursor += 4
            case "shor":
                guard let raw = uint32(at: cursor) else { return nil }
                value = .short(Int16(truncatingIfNeeded: raw))
                cursor += 4
            case "type":
                guard let text = fourCC(at: cursor) else { return nil }
                value = .type(text)
                cursor += 4
            case "ustr":
                guard let units = uint32(at: cursor), let text = utf16(at: cursor + 4, units: Int(units)) else { return nil }
                value = .unicodeString(text)
                cursor += 4 + Int(units) * 2
            case "blob":
                guard let count = uint32(at: cursor), let blob = bytes(at: cursor + 4, count: Int(count)) else { return nil }
                value = .blob(blob)
                cursor += 4 + Int(count)
            case "comp", "dutc":
                guard let high = uint32(at: cursor), let low = uint32(at: cursor + 4) else { return nil }
                let raw = UInt64(high) << 32 | UInt64(low)
                if type == "dutc" {
                    value = .date(Date(timeIntervalSince1970: Double(raw) / 65_536 - 2_082_844_800))
                } else {
                    value = .comp(raw)
                }
                cursor += 8
            default:
                return nil
            }
            return (Record(fileName: name, code: code, value: value), cursor)
        }
    }
}
