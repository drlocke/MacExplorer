import AppKit
import CoreGraphics
import ExplorerTestSupport
import Foundation
import ImageIO
import SceneKit
import UniformTypeIdentifiers

/// Generated fixtures for formats ImageIO cannot write (WebP, camera RAW), documents (RTF,
/// DOCX, Pages, Keynote) and 3D models (USDZ); VIEW-151, VIEW-153, VIEW-154. Nothing is checked
/// into the repository.
enum FormatFixtures {
    // MARK: - WebP

    /// A lossless WebP (VP8L) of one colour: every prefix code is a "simple code" with one
    /// symbol, so each pixel takes zero bits and any size stays a few bytes long.
    @discardableResult
    static func writeWebP(to url: URL, width: Int, height: Int, red: UInt8 = 30, green: UInt8 = 120, blue: UInt8 = 200) throws -> URL {
        var bits = LSBBitWriter()
        bits.write(0x2F, count: 8) // VP8L signature
        bits.write(UInt32(width - 1), count: 14)
        bits.write(UInt32(height - 1), count: 14)
        bits.write(0, count: 1) // alpha is not used
        bits.write(0, count: 3) // version 0
        bits.write(0, count: 1) // no transform
        bits.write(0, count: 1) // no colour cache
        bits.write(0, count: 1) // no meta prefix codes
        // Green, red, blue and alpha: one 8-bit symbol each; distance: one 1-bit symbol.
        for symbol in [green, red, blue, 255] {
            bits.write(1, count: 1) // simple code
            bits.write(0, count: 1) // one symbol
            bits.write(1, count: 1) // the symbol has 8 bits
            bits.write(UInt32(symbol), count: 8)
        }
        bits.write(1, count: 1)
        bits.write(0, count: 1)
        bits.write(0, count: 1)
        bits.write(0, count: 1)
        var chunk = Data("VP8L".utf8) + littleEndian(UInt32(bits.bytes.count)) + Data(bits.bytes)
        if bits.bytes.count % 2 == 1 { chunk.append(0) }
        let file = Data("RIFF".utf8) + littleEndian(UInt32(4 + chunk.count)) + Data("WEBP".utf8) + chunk
        try file.write(to: url)
        return url
    }

    /// Writes bits least significant bit first (the VP8L bit order).
    struct LSBBitWriter {
        private(set) var bytes: [UInt8] = []
        private var count = 0

        mutating func write(_ value: UInt32, count bitCount: Int) {
            for index in 0..<bitCount {
                if count % 8 == 0 { bytes.append(0) }
                if (value >> UInt32(index)) & 1 == 1 { bytes[bytes.count - 1] |= UInt8(1 << (count % 8)) }
                count += 1
            }
        }
    }

    static func littleEndian(_ value: UInt32) -> Data { Data((0..<4).map { UInt8((value >> (8 * UInt32($0))) & 0xFF) }) }
    static func littleEndian(_ value: UInt16) -> Data { Data([UInt8(value & 0xFF), UInt8(value >> 8)]) }

    // MARK: - Camera RAW (DNG)

    /// A DNG 1.4 file as cameras and converters write it: IFD 0 holds an 8-bit RGB preview of
    /// `width` × `height` pixels (NewSubFileType 1), its SubIFD the 16-bit Bayer (CFA) raw image
    /// with the colour matrices, black and white levels and crop of the DNG specification.
    @discardableResult
    static func writeDNG(to url: URL, width: Int = 128, height: Int = 96) throws -> URL {
        var preview = [UInt8]()
        preview.reserveCapacity(width * height * 3)
        for y in 0..<height {
            for x in 0..<width { preview += [UInt8(x * 255 / width), UInt8(y * 255 / height), 128] }
        }
        var raw = Data()
        raw.reserveCapacity(width * height * 2)
        for y in 0..<height {
            for x in 0..<width { raw += littleEndian(UInt16(300 + ((x + y) % 2 == 1 ? 2_000 : x * 3_000 / width))) }
        }
        let matrix: [(Int32, Int32)] = [(8_000, 10_000), (-2_000, 10_000), (-1_000, 10_000), (-4_000, 10_000), (12_000, 10_000),
                                        (2_000, 10_000), (-500, 10_000), (1_500, 10_000), (6_000, 10_000)]
        var main = TIFFDirectory()
        main.long(254, [1])
        main.long(256, [UInt32(width)])
        main.long(257, [UInt32(height)])
        main.short(258, [8, 8, 8])
        main.short(259, [1])
        main.short(262, [2])
        main.ascii(271, "Fixture")
        main.ascii(272, "Fixture One")
        main.blob(273, "preview")
        main.short(274, [1])
        main.short(277, [3])
        main.long(278, [UInt32(height)])
        main.long(279, [UInt32(preview.count)])
        main.short(284, [1])
        main.ascii(305, "MacExplorer tests")
        main.directory(330, 1)
        main.byte(50706, [1, 4, 0, 0])
        main.byte(50707, [1, 3, 0, 0])
        main.ascii(50708, "Fixture One")
        main.signedRational(50721, matrix)
        main.signedRational(50722, matrix)
        main.short(50778, [17])
        main.short(50779, [21])
        main.rational(50728, [(5, 10), (10, 10), (7, 10)])
        main.signedRational(50730, [(0, 100)])
        main.rational(50731, [(1, 1)])
        main.rational(50732, [(1, 1)])
        main.rational(50734, [(1, 1)])
        var rawDirectory = TIFFDirectory()
        rawDirectory.long(254, [0])
        rawDirectory.long(256, [UInt32(width)])
        rawDirectory.long(257, [UInt32(height)])
        rawDirectory.short(258, [16])
        rawDirectory.short(259, [1])
        rawDirectory.short(262, [32803])
        rawDirectory.blob(273, "raw")
        rawDirectory.short(277, [1])
        rawDirectory.long(278, [UInt32(height)])
        rawDirectory.long(279, [UInt32(raw.count)])
        rawDirectory.short(284, [1])
        rawDirectory.short(33421, [2, 2])
        rawDirectory.byte(33422, [0, 1, 1, 2])
        rawDirectory.byte(50710, [0, 1, 2])
        rawDirectory.short(50711, [1])
        rawDirectory.short(50713, [1, 1])
        rawDirectory.rational(50714, [(256, 1)])
        rawDirectory.short(50717, [4095])
        rawDirectory.rational(50718, [(1, 1), (1, 1)])
        rawDirectory.rational(50719, [(8, 1), (8, 1)])
        rawDirectory.rational(50720, [(UInt32(width - 16), 1), (UInt32(height - 16), 1)])
        rawDirectory.rational(50780, [(1, 1)])
        rawDirectory.long(50733, [0])
        rawDirectory.rational(50738, [(1, 1)])
        rawDirectory.long(50829, [0, 0, UInt32(height), UInt32(width)])
        try TIFFDirectory.write([main, rawDirectory], blobs: ["preview": Data(preview), "raw": raw]).write(to: url)
        return url
    }

    /// One little-endian TIFF image file directory.
    struct TIFFDirectory {
        enum Value {
            case data(type: UInt16, count: UInt32, bytes: Data)
            case blob(String)
            case directory(Int)
        }

        var entries: [UInt16: Value] = [:]

        mutating func byte(_ tag: UInt16, _ values: [UInt8]) { entries[tag] = .data(type: 1, count: UInt32(values.count), bytes: Data(values)) }
        mutating func ascii(_ tag: UInt16, _ text: String) {
            let bytes = Data(text.utf8) + [0]
            entries[tag] = .data(type: 2, count: UInt32(bytes.count), bytes: bytes)
        }
        mutating func short(_ tag: UInt16, _ values: [UInt16]) {
            entries[tag] = .data(type: 3, count: UInt32(values.count), bytes: values.reduce(into: Data()) { $0 += FormatFixtures.littleEndian($1) })
        }
        mutating func long(_ tag: UInt16, _ values: [UInt32]) {
            entries[tag] = .data(type: 4, count: UInt32(values.count), bytes: values.reduce(into: Data()) { $0 += FormatFixtures.littleEndian($1) })
        }
        mutating func rational(_ tag: UInt16, _ values: [(UInt32, UInt32)]) {
            let bytes = values.reduce(into: Data()) { $0 += FormatFixtures.littleEndian($1.0) + FormatFixtures.littleEndian($1.1) }
            entries[tag] = .data(type: 5, count: UInt32(values.count), bytes: bytes)
        }
        mutating func signedRational(_ tag: UInt16, _ values: [(Int32, Int32)]) {
            let bytes = values.reduce(into: Data()) {
                $0 += FormatFixtures.littleEndian(UInt32(bitPattern: $1.0)) + FormatFixtures.littleEndian(UInt32(bitPattern: $1.1))
            }
            entries[tag] = .data(type: 10, count: UInt32(values.count), bytes: bytes)
        }
        mutating func blob(_ tag: UInt16, _ name: String) { entries[tag] = .blob(name) }
        mutating func directory(_ tag: UInt16, _ index: Int) { entries[tag] = .directory(index) }

        /// The bytes of the directory at `offset`: entry table, next-IFD 0, then the values
        /// that do not fit into an entry.
        func encoded(at offset: Int, blobOffsets: [String: Int], directoryOffsets: [Int]) -> Data {
            let tags = entries.keys.sorted()
            var table = FormatFixtures.littleEndian(UInt16(tags.count))
            var overflow = Data()
            let overflowStart = offset + 2 + 12 * tags.count + 4
            for tag in tags {
                table += FormatFixtures.littleEndian(tag)
                switch entries[tag] {
                case .data(let type, let count, let bytes):
                    table += FormatFixtures.littleEndian(type) + FormatFixtures.littleEndian(count)
                    if bytes.count <= 4 {
                        table += bytes + Data(count: 4 - bytes.count)
                    } else {
                        table += FormatFixtures.littleEndian(UInt32(overflowStart + overflow.count))
                        overflow += bytes
                        if overflow.count % 2 == 1 { overflow.append(0) }
                    }
                case .blob(let name):
                    table += FormatFixtures.littleEndian(UInt16(4)) + FormatFixtures.littleEndian(UInt32(1))
                        + FormatFixtures.littleEndian(UInt32(blobOffsets[name] ?? 0))
                case .directory(let index):
                    table += FormatFixtures.littleEndian(UInt16(4)) + FormatFixtures.littleEndian(UInt32(1))
                        + FormatFixtures.littleEndian(UInt32(directoryOffsets.indices.contains(index) ? directoryOffsets[index] : 0))
                case nil:
                    break
                }
            }
            table += FormatFixtures.littleEndian(UInt32(0))
            return table + overflow
        }

        /// A TIFF file: header, the blobs, then the directories (the first one is IFD 0).
        static func write(_ directories: [TIFFDirectory], blobs: [String: Data]) -> Data {
            var file = Data([0x49, 0x49, 42, 0, 0, 0, 0, 0])
            var blobOffsets: [String: Int] = [:]
            for (name, bytes) in blobs.sorted(by: { $0.key < $1.key }) {
                if file.count % 2 == 1 { file.append(0) }
                blobOffsets[name] = file.count
                file += bytes
            }
            if file.count % 2 == 1 { file.append(0) }
            // Directory sizes do not depend on offsets, so one sizing pass places them.
            var offsets: [Int] = []
            var position = file.count
            for directory in directories {
                offsets.append(position)
                position += directory.encoded(at: position, blobOffsets: blobOffsets, directoryOffsets: []).count
                if position % 2 == 1 { position += 1 }
            }
            for (index, directory) in directories.enumerated() {
                if file.count % 2 == 1 { file.append(0) }
                file += directory.encoded(at: offsets[index], blobOffsets: blobOffsets, directoryOffsets: offsets)
            }
            let first = UInt32(offsets.first ?? 0)
            file.replaceSubrange(4..<8, with: FormatFixtures.littleEndian(first))
            return file
        }
    }

    // MARK: - Documents

    /// Forty lines of text as an attributed string.
    static func documentText() -> NSAttributedString {
        let lines = (1...40).map { "Line \($0) of the fixture document" }.joined(separator: "\n")
        return NSAttributedString(string: lines, attributes: [.font: NSFont.systemFont(ofSize: 14)])
    }

    /// An RTF document written by AppKit.
    @discardableResult
    static func writeRTF(to url: URL) throws -> URL {
        let text = documentText()
        try text.data(from: NSRange(location: 0, length: text.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
            .write(to: url)
        return url
    }

    /// A Word (Office Open XML) document written by AppKit.
    @discardableResult
    static func writeDOCX(to url: URL) throws -> URL {
        let text = documentText()
        try text.data(from: NSRange(location: 0, length: text.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML])
            .write(to: url)
        return url
    }

    /// An iWork document (Pages `.pages`, Keynote `.key`) with its embedded first-page preview
    /// `preview.jpg` of `width` × `height` pixels, as a single ZIP file (the default since 2013)
    /// or as a package folder.
    @discardableResult
    static func writeIWorkDocument(to url: URL, width: Int, height: Int, asPackage: Bool = false) throws -> URL {
        let staging = asPackage ? url : url.deletingLastPathComponent().appendingPathComponent(".staging-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: staging.appendingPathComponent("Index"), withIntermediateDirectories: true)
        try Data([0x00, 0x01, 0x02, 0x03]).write(to: staging.appendingPathComponent("Index/Document.iwa"))
        try FileManager.default.createDirectory(at: staging.appendingPathComponent("Metadata"), withIntermediateDirectories: true)
        try Data("<plist/>".utf8).write(to: staging.appendingPathComponent("Metadata/Properties.plist"))
        try Fixtures.writeImage(to: staging.appendingPathComponent("preview.jpg"), width: width, height: height, type: .jpeg)
        try Fixtures.writeImage(to: staging.appendingPathComponent("preview-micro.jpg"), width: max(1, width / 8), height: max(1, height / 8), type: .jpeg)
        guard !asPackage else { return url }
        defer { try? FileManager.default.removeItem(at: staging) }
        return try Fixtures.writeZip(of: staging, to: url)
    }

    // MARK: - 3D

    /// A USDZ model (a red cube) written by SceneKit.
    @MainActor
    @discardableResult
    static func writeUSDZ(to url: URL) throws -> URL {
        let scene = SCNScene()
        let cube = SCNNode(geometry: SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0.1))
        cube.geometry?.firstMaterial?.diffuse.contents = NSColor.systemRed
        scene.rootNode.addChildNode(cube)
        guard scene.write(to: url, options: nil, delegate: nil, progressHandler: nil) else { throw CocoaError(.fileWriteUnknown) }
        return url
    }
}
