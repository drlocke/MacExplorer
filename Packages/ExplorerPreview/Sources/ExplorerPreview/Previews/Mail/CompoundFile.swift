import Foundation

/// A reader of Compound File Binary files (MS-CFB), the container of Outlook `.msg` files
/// (PANE-089). Own implementation of the published specification.
public struct CompoundFile: Sendable {
    public enum ReadError: Error, Sendable, Hashable {
        case notCompoundFile
        case corrupt
    }

    /// A directory entry.
    public struct Entry: Sendable, Hashable {
        public enum Kind: UInt8, Sendable, Hashable {
            case unknown = 0
            case storage = 1
            case stream = 2
            case root = 5
        }

        public var index: Int
        public var name: String
        public var kind: Kind
        var left: UInt32
        var right: UInt32
        var child: UInt32
        var startSector: UInt32
        public var size: UInt64
    }

    static let signature: [UInt8] = [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]
    static let endOfChain: UInt32 = 0xFFFF_FFFE
    static let freeSector: UInt32 = 0xFFFF_FFFF
    static let noStream: UInt32 = 0xFFFF_FFFF

    private let bytes: [UInt8]
    private let sectorSize: Int
    private let miniSectorSize: Int
    private let miniStreamCutoff: UInt64
    private let fat: [UInt32]
    private let miniFAT: [UInt32]
    private let miniStream: [UInt8]
    /// Every directory entry by index.
    public let entries: [Entry]

    /// Whether data starts with the CFB signature.
    public static func isCompoundFile(_ data: Data) -> Bool { data.starts(with: signature) }

    public init(data: Data) throws(ReadError) {
        let bytes = [UInt8](data)
        guard bytes.count >= 512, bytes.starts(with: Self.signature) else { throw .notCompoundFile }
        func u16(_ offset: Int) -> Int { Int(bytes[offset]) | Int(bytes[offset + 1]) << 8 }
        func u32(_ offset: Int) -> UInt32 {
            UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8 | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24
        }
        let sectorShift = u16(0x1E), miniShift = u16(0x20)
        guard sectorShift == 9 || sectorShift == 12, miniShift == 6 else { throw .corrupt }
        let sectorSize = 1 << sectorShift
        self.bytes = bytes
        self.sectorSize = sectorSize
        self.miniSectorSize = 1 << miniShift
        self.miniStreamCutoff = UInt64(u32(0x38))
        let fatSectorCount = Int(u32(0x2C))
        let firstDirectory = u32(0x30)
        let firstMiniFAT = u32(0x3C)
        var difatSector = u32(0x44)
        guard fatSectorCount < 1 << 20 else { throw .corrupt }

        // The DIFAT: 109 entries in the header, then chained DIFAT sectors.
        var fatSectors: [UInt32] = []
        for index in 0..<109 {
            let value = u32(0x4C + index * 4)
            if value != Self.freeSector, value != Self.endOfChain { fatSectors.append(value) }
        }
        var visited = Set<UInt32>()
        while difatSector != Self.endOfChain, difatSector != Self.freeSector, fatSectors.count < fatSectorCount {
            guard visited.insert(difatSector).inserted else { throw .corrupt }
            let offset = (Int(difatSector) + 1) * sectorSize
            guard offset + sectorSize <= bytes.count else { throw .corrupt }
            for index in 0..<(sectorSize / 4 - 1) {
                let value = u32(offset + index * 4)
                if value != Self.freeSector, value != Self.endOfChain { fatSectors.append(value) }
            }
            difatSector = u32(offset + sectorSize - 4)
        }
        var fat: [UInt32] = []
        fat.reserveCapacity(fatSectors.count * sectorSize / 4)
        for sector in fatSectors.prefix(fatSectorCount) {
            let offset = (Int(sector) + 1) * sectorSize
            guard offset + sectorSize <= bytes.count else { throw .corrupt }
            for index in 0..<(sectorSize / 4) { fat.append(u32(offset + index * 4)) }
        }
        self.fat = fat

        func chain(_ start: UInt32, table: [UInt32]) throws(ReadError) -> [UInt32] {
            var sectors: [UInt32] = []
            var current = start
            var seen = Set<UInt32>()
            while current != Self.endOfChain, current != Self.freeSector {
                guard Int(current) < table.count, seen.insert(current).inserted else { throw .corrupt }
                sectors.append(current)
                current = table[Int(current)]
            }
            return sectors
        }
        func read(_ start: UInt32) throws(ReadError) -> [UInt8] {
            var result: [UInt8] = []
            for sector in try chain(start, table: fat) {
                let offset = (Int(sector) + 1) * sectorSize
                guard offset + sectorSize <= bytes.count else {
                    if offset < bytes.count { result += bytes[offset...] }
                    break
                }
                result += bytes[offset..<offset + sectorSize]
            }
            return result
        }

        // Directory entries (128 bytes each).
        let directory = try read(firstDirectory)
        var entries: [Entry] = []
        for index in 0..<(directory.count / 128) {
            let base = index * 128
            let nameLength = Int(directory[base + 64]) | Int(directory[base + 65]) << 8
            let units = stride(from: 0, to: max(0, min(64, nameLength) - 2), by: 2).map {
                UInt16(directory[base + $0]) | UInt16(directory[base + $0 + 1]) << 8
            }
            func d32(_ offset: Int) -> UInt32 {
                UInt32(directory[base + offset]) | UInt32(directory[base + offset + 1]) << 8
                    | UInt32(directory[base + offset + 2]) << 16 | UInt32(directory[base + offset + 3]) << 24
            }
            let size = UInt64(d32(0x78)) | (sectorShift == 12 ? UInt64(d32(0x7C)) << 32 : 0)
            entries.append(Entry(index: index, name: String(decoding: units, as: UTF16.self), kind: Entry.Kind(rawValue: directory[base + 66]) ?? .unknown,
                                 left: d32(0x44), right: d32(0x48), child: d32(0x4C), startSector: d32(0x74), size: size))
        }
        guard let root = entries.first, root.kind == .root else { throw .corrupt }
        self.entries = entries

        // The mini FAT and the mini stream (held by the root entry).
        var miniFAT: [UInt32] = []
        if firstMiniFAT != Self.endOfChain {
            let raw = try read(firstMiniFAT)
            for index in 0..<(raw.count / 4) {
                miniFAT.append(UInt32(raw[index * 4]) | UInt32(raw[index * 4 + 1]) << 8 | UInt32(raw[index * 4 + 2]) << 16 | UInt32(raw[index * 4 + 3]) << 24)
            }
        }
        self.miniFAT = miniFAT
        self.miniStream = root.startSector == Self.endOfChain ? [] : Array(try read(root.startSector).prefix(Int(root.size)))
    }

    /// The root storage.
    public var root: Entry { entries[0] }

    /// The children of a storage (in-order walk of the sibling tree).
    public func children(of storage: Entry) -> [Entry] {
        var result: [Entry] = []
        var visited = Set<UInt32>()
        func walk(_ index: UInt32) {
            guard index != Self.noStream, Int(index) < entries.count, visited.insert(index).inserted else { return }
            let entry = entries[Int(index)]
            walk(entry.left)
            result.append(entry)
            walk(entry.right)
        }
        walk(storage.child)
        return result
    }

    /// The child with a name (case-insensitive, as in MS-CFB).
    public func child(named name: String, of storage: Entry) -> Entry? {
        children(of: storage).first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// The contents of a stream.
    public func data(of entry: Entry) -> Data? {
        guard entry.kind == .stream else { return nil }
        let size = Int(min(entry.size, UInt64(Int.max)))
        if entry.size < miniStreamCutoff {
            var result: [UInt8] = []
            var current = entry.startSector
            var seen = Set<UInt32>()
            while current != Self.endOfChain, current != Self.freeSector, result.count < size {
                guard seen.insert(current).inserted else { return nil }
                let offset = Int(current) * miniSectorSize
                guard offset < miniStream.count else { break }
                result += miniStream[offset..<min(miniStream.count, offset + miniSectorSize)]
                guard Int(current) < miniFAT.count else { break }
                current = miniFAT[Int(current)]
            }
            return Data(result.prefix(size))
        }
        var result: [UInt8] = []
        var current = entry.startSector
        var seen = Set<UInt32>()
        while current != Self.endOfChain, current != Self.freeSector, result.count < size {
            guard Int(current) < fat.count, seen.insert(current).inserted else { return nil }
            let offset = (Int(current) + 1) * sectorSize
            guard offset < bytes.count else { break }
            result += bytes[offset..<min(bytes.count, offset + sectorSize)]
            current = fat[Int(current)]
        }
        return Data(result.prefix(size))
    }
}

/// An Outlook message read from its property streams (MS-OXMSG, PANE-089, read-only).
public enum OutlookMessageReader {
    public enum ReadError: Error, Sendable, Hashable {
        case notOutlookMessage
    }

    /// Reads a `.msg` file into a mail message.
    public static func read(_ data: Data) throws -> MailMessage {
        let file = try CompoundFile(data: data)
        let root = file.root
        guard file.children(of: root).contains(where: { $0.name.hasPrefix("__substg1.0_") || $0.name.hasPrefix("__properties_version1.0") }) else {
            throw ReadError.notOutlookMessage
        }
        func string(_ id: String, in storage: CompoundFile.Entry) -> String? {
            if let entry = file.child(named: "__substg1.0_\(id)001F", of: storage), let data = file.data(of: entry) {
                return String(decoding: data.chunkedUTF16LE, as: UTF16.self).trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
            }
            if let entry = file.child(named: "__substg1.0_\(id)001E", of: storage), let data = file.data(of: entry) {
                return (String(data: data, encoding: .windowsCP1252) ?? String(decoding: data, as: UTF8.self)).trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
            }
            return nil
        }
        func binary(_ id: String, in storage: CompoundFile.Entry) -> Data? {
            file.child(named: "__substg1.0_\(id)0102", of: storage).flatMap(file.data(of:))
        }
        let senderName = string("0C1A", in: root)
        let senderAddress = string("0C1F", in: root) ?? string("5D01", in: root)
        var from = senderName ?? senderAddress ?? ""
        if let senderName, let senderAddress, senderName != senderAddress, senderAddress.contains("@") { from = "\(senderName) <\(senderAddress)>" }
        var html: String?
        if let data = binary("1013", in: root) { html = MIMEParser.decodeText(data, charset: nil) } else if let text = string("1013", in: root) { html = text }
        var attachments: [MailAttachment] = []
        for storage in file.children(of: root) where storage.kind == .storage && storage.name.hasPrefix("__attach_version1.0_") {
            let name = string("3707", in: storage) ?? string("3704", in: storage) ?? loc("preview.mail.unnamedAttachment")
            let data = binary("3701", in: storage) ?? Data()
            attachments.append(MailAttachment(name: name, mimeType: string("370E", in: storage) ?? "application/octet-stream",
                                              data: data, contentID: string("3712", in: storage), isInline: false))
        }
        return MailMessage(
            from: from, to: string("0E04", in: root) ?? "", cc: string("0E03", in: root) ?? "", subject: string("0037", in: root) ?? "",
            date: date(in: file), htmlBody: html, textBody: string("1000", in: root), attachments: attachments
        )
    }

    /// PidTagClientSubmitTime (0x0039) or PidTagMessageDeliveryTime (0x0E06) from the property stream.
    static func date(in file: CompoundFile) -> Date? {
        guard let entry = file.child(named: "__properties_version1.0", of: file.root), let data = file.data(of: entry) else { return nil }
        let bytes = [UInt8](data)
        var offset = 32 // header of the top-level message object
        var found: [UInt32: UInt64] = [:]
        while offset + 16 <= bytes.count {
            let tag = UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8 | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24
            var value: UInt64 = 0
            for byte in (0..<8).reversed() { value = value << 8 | UInt64(bytes[offset + 8 + byte]) }
            found[tag] = value
            offset += 16
        }
        guard let fileTime = found[0x0039_0040] ?? found[0x0E06_0040], fileTime > 0 else { return nil }
        let seconds = Double(fileTime) / 10_000_000 - 11_644_473_600
        return Date(timeIntervalSince1970: seconds)
    }
}

extension Data {
    /// The bytes as little-endian UTF-16 code units.
    var chunkedUTF16LE: [UInt16] {
        var units: [UInt16] = []
        units.reserveCapacity(count / 2)
        var index = startIndex
        while index + 1 < endIndex {
            units.append(UInt16(self[index]) | UInt16(self[index + 1]) << 8)
            index += 2
        }
        return units
    }
}
