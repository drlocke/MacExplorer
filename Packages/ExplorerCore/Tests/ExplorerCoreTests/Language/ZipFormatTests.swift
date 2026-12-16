import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCore

/// ZIP structures, CRC-32, timestamps and name decoding (DEV-089, DEV-092).
@Suite("ZIP format")
struct ZipFormatTests {
    typealias Z = ZipFormat

    /// Builds an in-memory archive with stored entries.
    static func archive(_ entries: [(name: Data, flags: Z.GeneralPurposeFlags, data: Data, extra: [Z.ExtraField], external: UInt32)], comment: Data = Data()) -> Data {
        var body = Data()
        var central = Data()
        for entry in entries {
            let offset = UInt64(body.count)
            let crc = Z.CRC32.checksum(entry.data)
            let local = Z.LocalFileHeader(flags: entry.flags, method: .stored, dosTime: 0x6000, dosDate: 0x5A21, crc32: crc,
                                          compressedSize: UInt64(entry.data.count), uncompressedSize: UInt64(entry.data.count),
                                          rawName: entry.name, extraFields: entry.extra)
            body.append(local.serialized())
            body.append(entry.data)
            let header = Z.CentralDirectoryEntry(versionMadeBy: 0x031E, flags: entry.flags, method: .stored, dosTime: 0x6000, dosDate: 0x5A21,
                                                 crc32: crc, compressedSize: UInt64(entry.data.count), uncompressedSize: UInt64(entry.data.count),
                                                 externalAttributes: entry.external, localHeaderOffset: offset, rawName: entry.name, extraFields: entry.extra)
            central.append(header.serialized())
        }
        let end = Z.EndOfCentralDirectory(entriesOnDisk: UInt64(entries.count), totalEntries: UInt64(entries.count),
                                          centralDirectorySize: UInt64(central.count), centralDirectoryOffset: UInt64(body.count), comment: comment)
        return body + central + end.serialized()
    }

    static func read(_ data: Data) throws -> [Z.CentralDirectoryEntry] {
        let tailStart = max(0, data.count - Z.maximumTailLength)
        var end = try Z.locateEndOfCentralDirectory(inTail: data.subdata(in: tailStart..<data.count), tailOffset: UInt64(tailStart))
        if let zip64 = end.zip64RecordOffset {
            try end.applyZip64EndOfCentralDirectory(data.subdata(in: Int(zip64)..<(Int(zip64) + Z.zip64EndOfCentralDirectoryLength)))
        }
        let start = Int(end.centralDirectoryOffset)
        return try Z.parseCentralDirectory(data.subdata(in: start..<(start + Int(end.centralDirectorySize))), expectedCount: Int(end.totalEntries))
    }

    // MARK: CRC and time

    @Test func crc32() {
        #expect(Z.CRC32.checksum(Data("123456789".utf8)) == 0xCBF4_3926)
        #expect(Z.CRC32.checksum(Data()) == 0)
        var incremental = Z.CRC32()
        incremental.update(Data("1234".utf8))
        incremental.update(Data("56789".utf8))
        #expect(incremental.value == 0xCBF4_3926)
        #expect(Z.CRC32.checksum(Data("The quick brown fox jumps over the lazy dog".utf8)) == 0x414F_A339)
    }

    @Test func dosTimestamps() {
        let zone = TimeZone(identifier: "Europe/Berlin") ?? .gmt
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let date = calendar.date(from: DateComponents(year: 2024, month: 5, day: 17, hour: 10, minute: 30, second: 42)) ?? Date()
        let fields = Z.dosDateTime(from: date, timeZone: zone)
        #expect(Z.date(dosTime: fields.time, dosDate: fields.date, timeZone: zone) == date)
        let odd = calendar.date(from: DateComponents(year: 2024, month: 5, day: 17, hour: 10, minute: 30, second: 43)) ?? Date()
        let rounded = Z.dosDateTime(from: odd, timeZone: zone)
        #expect(Z.date(dosTime: rounded.time, dosDate: rounded.date, timeZone: zone) == date)
        #expect(Z.date(dosTime: 0, dosDate: 0, timeZone: zone) == nil)
        #expect(Z.date(dosTime: 0, dosDate: (44 << 9) | (2 << 5) | 30, timeZone: zone) == nil)
        let early = calendar.date(from: DateComponents(year: 1970, month: 1, day: 1)) ?? Date()
        #expect(Z.dosDateTime(from: early, timeZone: zone) == (0, 33))
    }

    // MARK: Round trips

    @Test func archiveRoundTrip() throws {
        let entries: [(name: Data, flags: Z.GeneralPurposeFlags, data: Data, extra: [Z.ExtraField], external: UInt32)] = [
            (Z.encodeName("docs", isDirectory: true), [.utf8], Data(), [], Z.externalAttributes(unixMode: 0o040755, isDirectory: true)),
            (Z.encodeName("docs/readme.txt"), [.utf8], Data("hello".utf8), [Z.ExtraField(id: Z.ExtraField.extendedTimestampID, data: Z.ExtendedTimestamp(modification: Date(timeIntervalSince1970: 1_700_000_000)).serialized(includeAll: false))], Z.externalAttributes(unixMode: 0o100644, isDirectory: false)),
            (Z.encodeName("link"), [.utf8], Data("docs/readme.txt".utf8), [], Z.externalAttributes(unixMode: 0o120777, isDirectory: false)),
            (Z.encodeName("Cafe\u{0301}.txt"), [.utf8], Data("x".utf8), [], 0),
        ]
        let data = Self.archive(entries, comment: Data("comment".utf8))
        let parsed = try Self.read(data)
        #expect(parsed.count == 4)
        #expect(parsed.map { $0.name(legacyEncoding: .cp437) } == ["docs/", "docs/readme.txt", "link", "Café.txt"])
        #expect(parsed[0].isDirectory)
        #expect(!parsed[1].isDirectory)
        #expect(parsed[2].isSymbolicLink)
        #expect(!parsed[1].isSymbolicLink)
        #expect(parsed[1].unixMode == 0o100644)
        #expect(parsed[1].crc32 == Z.CRC32.checksum(Data("hello".utf8)))
        #expect(parsed[1].uncompressedSize == 5)
        #expect(parsed[1].modificationDate() == Date(timeIntervalSince1970: 1_700_000_000))
        #expect(parsed[3].rawName == Data("Café.txt".utf8))
        #expect(parsed[1].compressionRatio == 1)
        let local = try Z.parseLocalFileHeader(data.subdata(in: Int(parsed[1].localHeaderOffset)..<data.count))
        #expect(local.rawName == Data("docs/readme.txt".utf8))
        #expect(local.uncompressedSize == 5)
        let contentStart = Int(parsed[1].localHeaderOffset) + local.headerLength
        #expect(data.subdata(in: contentStart..<(contentStart + 5)) == Data("hello".utf8))
        let tailStart = max(0, data.count - Z.maximumTailLength)
        let end = try Z.locateEndOfCentralDirectory(inTail: data.subdata(in: tailStart..<data.count), tailOffset: UInt64(tailStart))
        #expect(end.comment == Data("comment".utf8))
        #expect(end.totalEntries == 4)
        #expect(!end.needsZip64)
    }

    @Test func emptyArchive() throws {
        #expect(Z.emptyArchive.count == 22)
        #expect(try Self.read(Z.emptyArchive).isEmpty)
    }

    @Test func zip64Values() throws {
        let big: UInt64 = 5_000_000_000
        let header = Z.CentralDirectoryEntry(compressedSize: big, uncompressedSize: big + 1, localHeaderOffset: big + 2, rawName: Data("big.bin".utf8))
        let serialized = header.serialized()
        let parsed = try Z.parseCentralDirectory(serialized)
        #expect(parsed.first?.compressedSize == big)
        #expect(parsed.first?.uncompressedSize == big + 1)
        #expect(parsed.first?.localHeaderOffset == big + 2)
        #expect(parsed.first?.versionNeeded == 45)
        let local = Z.LocalFileHeader(compressedSize: big, uncompressedSize: big, rawName: Data("big.bin".utf8))
        let parsedLocal = try Z.parseLocalFileHeader(local.serialized())
        #expect(parsedLocal.compressedSize == big)
        #expect(parsedLocal.uncompressedSize == big)
        var end = Z.EndOfCentralDirectory(entriesOnDisk: 70_000, totalEntries: 70_000, centralDirectorySize: 100, centralDirectoryOffset: big)
        #expect(end.needsZip64)
        let records = end.serializedZip64(recordOffset: big + 100)
        var file = Data(repeating: 0, count: 10) + records + end.serialized()
        let located = try Z.locateEndOfCentralDirectory(inTail: file, tailOffset: 0)
        #expect(located.zip64RecordOffset == big + 100)
        #expect(located.totalEntries == 0xFFFF)
        end.totalEntries = 0
        try end.applyZip64EndOfCentralDirectory(records.prefix(Z.zip64EndOfCentralDirectoryLength))
        #expect(end.totalEntries == 70_000)
        #expect(end.centralDirectoryOffset == big)
        file.removeAll()
        let descriptor = Z.serializedDataDescriptor(crc32: 1, compressedSize: big, uncompressedSize: big)
        #expect(descriptor.count == 24)
        #expect(Z.serializedDataDescriptor(crc32: 1, compressedSize: 5, uncompressedSize: 5).count == 16)
    }

    @Test func structuralErrors() {
        #expect(throws: Z.FormatError.missingEndOfCentralDirectory) { try Z.locateEndOfCentralDirectory(inTail: Data("not a zip at all, sorry".utf8), tailOffset: 0) }
        #expect(throws: Z.FormatError.missingEndOfCentralDirectory) { try Z.locateEndOfCentralDirectory(inTail: Data([1, 2]), tailOffset: 0) }
        #expect(throws: Z.FormatError.self) { try Z.parseCentralDirectory(Data([0x50, 0x4B, 0x01, 0x02, 0, 0])) }
        #expect(throws: Z.FormatError.badSignature(expected: Z.localFileHeaderSignature, found: 0)) { try Z.parseLocalFileHeader(Data(repeating: 0, count: 40)) }
        var multiDisk = Z.emptyArchive
        multiDisk[4] = 1
        #expect(throws: Z.FormatError.multiDiskArchive) { try Z.locateEndOfCentralDirectory(inTail: multiDisk, tailOffset: 0) }
        let header = Z.CentralDirectoryEntry(rawName: Data("a".utf8)).serialized()
        #expect(throws: Z.FormatError.entryCountMismatch(expected: 2, found: 1)) { try Z.parseCentralDirectory(header, expectedCount: 2) }
    }

    // MARK: Names (DEV-089)

    @Test func legacyCodePages() {
        // "Übersicht.txt" in CP850 and CP437 (Ü = 0x9A in both), without the UTF-8 flag.
        let raw = Data([0x9A] + Array("bersicht.txt".utf8))
        let entry = Z.CentralDirectoryEntry(flags: [], rawName: raw)
        #expect(entry.needsLegacyNameDecoding)
        #expect(entry.name(legacyEncoding: .cp850) == "Übersicht.txt")
        #expect(entry.name(legacyEncoding: .cp437) == "Übersicht.txt")
        // "é" is 0x82 in CP850/CP437 and 0xE9 in CP1252.
        let accent = Data(Array("caf".utf8) + [0x82])
        #expect(Z.decodeName(accent, using: .cp850) == "café")
        #expect(Z.decodeName(Data(Array("caf".utf8) + [0xE9]), using: .cp1252) == "café")
        #expect(Z.decodeName(Data([0x82, 0xA0]), using: .cp932) != nil)
        for encoding in Z.NameEncoding.allCases {
            #expect(Z.decodeName(Data("plain.txt".utf8), using: encoding) == "plain.txt", "\(encoding)")
        }
    }

    @Test func utf8Names() {
        let utf8 = Data("日本語.txt".utf8)
        #expect(Z.CentralDirectoryEntry(flags: [.utf8], rawName: utf8).name(legacyEncoding: .cp437) == "日本語.txt")
        // Valid UTF-8 without the flag is shown as is.
        #expect(Z.CentralDirectoryEntry(flags: [], rawName: utf8).name(legacyEncoding: .cp437) == "日本語.txt")
        #expect(!Z.CentralDirectoryEntry(flags: [], rawName: utf8).needsLegacyNameDecoding)
        #expect(!Z.CentralDirectoryEntry(flags: [], rawName: Data("ascii.txt".utf8)).needsLegacyNameDecoding)
        let nfd = Data("Cafe\u{0301}".utf8)
        #expect(Z.decodeName(nfd, flags: [.utf8], legacyEncoding: .cp437) == "Café")
        #expect(Z.encodeName("Cafe\u{0301}") == Data("Café".utf8))
        #expect(Z.encodeName("folder", isDirectory: true) == Data("folder/".utf8))
    }

    @Test func unicodePathExtraField() {
        let raw = Data([0x9A] + Array("bersicht.txt".utf8))
        var fieldData = Data([1])
        let crc = Z.CRC32.checksum(raw)
        fieldData.append(contentsOf: (0..<4).map { UInt8((crc >> (8 * UInt32($0))) & 0xFF) })
        fieldData.append(Data("Überblick.txt".utf8))
        let entry = Z.CentralDirectoryEntry(flags: [], rawName: raw, extraFields: [Z.ExtraField(id: Z.ExtraField.unicodePathID, data: fieldData)])
        #expect(entry.name(legacyEncoding: .cp437) == "Überblick.txt")
        #expect(!entry.needsLegacyNameDecoding)
        var stale = fieldData
        stale[1] ^= 0xFF
        let staleEntry = Z.CentralDirectoryEntry(flags: [], rawName: raw, extraFields: [Z.ExtraField(id: Z.ExtraField.unicodePathID, data: stale)])
        #expect(staleEntry.name(legacyEncoding: .cp850) == "Übersicht.txt")
    }

    @Test(arguments: [("de-DE", Z.NameEncoding.cp850), ("fr", .cp850), ("es_ES", .cp850), ("it", .cp850), ("en-US", .cp437), ("en", .cp437),
                      ("ja", .cp932), ("zh-Hans", .cp936), ("zh-Hant-TW", .cp437), ("ru", .cp866), ("pl", .cp852), ("ko", .cp949), ("xx", .cp437)])
    func legacyEncodingForLanguage(_ language: String, _ expected: Z.NameEncoding) {
        #expect(Z.NameEncoding.legacyEncoding(forLanguage: language) == expected)
    }

    @Test func encodingNames() {
        LocalizationOverride.withLanguage("en") {
            #expect(Z.NameEncoding.cp850.localizedName == "DOS Western European (CP850)")
            #expect(Z.NameEncoding.utf8.localizedName == "Unicode (UTF-8)")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(Z.NameEncoding.cp850.localizedName == "DOS Westeuropäisch (CP850)")
            #expect(Z.NameEncoding.cp936.localizedName == "Chinesisch vereinfacht (CP936)")
        }
        #expect(Set(Z.NameEncoding.allCases.map(\.localizedName)).count == Z.NameEncoding.allCases.count)
    }

    // MARK: Extra fields

    @Test func extraFields() {
        let stamp = Z.ExtendedTimestamp(modification: Date(timeIntervalSince1970: 1_000), access: Date(timeIntervalSince1970: 2_000), creation: Date(timeIntervalSince1970: 3_000))
        let full = Z.ExtendedTimestamp(data: stamp.serialized())
        #expect(full == stamp)
        let central = Z.ExtendedTimestamp(data: stamp.serialized(includeAll: false))
        #expect(central?.modification == Date(timeIntervalSince1970: 1_000))
        #expect(central?.access == nil)
        #expect(Z.ExtendedTimestamp(data: Data()) == nil)
        let aes = Z.AESExtraField(vendorVersion: 2, strength: 3, actualMethod: .deflated)
        let parsedAES = Z.AESExtraField(data: aes.serialized())
        #expect(parsedAES == aes)
        #expect(parsedAES?.keyBits == 256)
        #expect(parsedAES?.saltLength == 16)
        #expect(Z.AESExtraField(vendorVersion: 1, strength: 1).keyBits == 128)
        #expect(Z.AESExtraField(vendorVersion: 1, strength: 9).keyBits == nil)
        let entry = Z.CentralDirectoryEntry(flags: [.encrypted, .utf8], method: .aes, rawName: Data("s".utf8), extraFields: [Z.ExtraField(id: Z.ExtraField.aesID, data: aes.serialized())])
        #expect(entry.isEncrypted)
        #expect(entry.effectiveMethod == .deflated)
        #expect(entry.aes?.strength == 3)
        let block = Z.ExtraField.serialize([Z.ExtraField(id: 1, data: Data([1, 2])), Z.ExtraField(id: 0x5455, data: Data([3]))])
        #expect(Z.ExtraField.parse(block) == [Z.ExtraField(id: 1, data: Data([1, 2])), Z.ExtraField(id: 0x5455, data: Data([3]))])
        #expect(Z.ExtraField.parse(block + Data([9, 9, 50, 0])).count == 2)
        #expect(Z.CompressionMethod.deflated.isSupported)
        #expect(!Z.CompressionMethod.lzma.isSupported)
    }

    @Test func dosDirectoryAttribute() {
        let entry = Z.CentralDirectoryEntry(versionMadeBy: 0x0014, externalAttributes: 0x10, rawName: Data("Folder".utf8))
        #expect(entry.isDirectory)
        #expect(entry.unixMode == nil)
        #expect(entry.hostSystem == .msdos)
    }

    // MARK: Oracle: /usr/bin/zip

    @Test(.enabled(if: FileManager.default.isExecutableFile(atPath: "/usr/bin/zip")))
    func readsArchivesWrittenByZip() throws {
        let directory = try TemporaryDirectory()
        let source = directory.url.appending(component: "src", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: source.appending(component: "sub"), withIntermediateDirectories: true)
        try Data("alpha".utf8).write(to: source.appending(component: "a.txt"))
        try Data(repeating: 65, count: 10_000).write(to: source.appending(component: "sub/b.txt"))
        let archive = directory.url.appending(component: "out.zip")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = source
        process.arguments = ["-q", "-r", archive.path(percentEncoded: false), "."]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        let data = try Data(contentsOf: archive)
        let entries = try Self.read(data)
        let names = Set(entries.map { $0.name(legacyEncoding: .cp437) })
        #expect(names.isSuperset(of: ["a.txt", "sub/", "sub/b.txt"]))
        let big = try #require(entries.first { $0.name(legacyEncoding: .cp437) == "sub/b.txt" })
        #expect(big.uncompressedSize == 10_000)
        #expect(big.method == .deflated)
        #expect(big.compressedSize < 10_000)
        #expect(big.crc32 == Z.CRC32.checksum(Data(repeating: 65, count: 10_000)))
        let small = try #require(entries.first { $0.name(legacyEncoding: .cp437) == "a.txt" })
        let local = try Z.parseLocalFileHeader(data.subdata(in: Int(small.localHeaderOffset)..<data.count))
        #expect(local.rawName == Data("a.txt".utf8))
        #expect(small.modificationDate() != nil)
    }
}
