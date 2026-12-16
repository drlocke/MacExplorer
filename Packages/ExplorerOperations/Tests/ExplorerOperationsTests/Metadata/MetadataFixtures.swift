import ExplorerCore
import ExplorerTestSupport
import Foundation
import ImageIO
@testable import ExplorerOperations

/// Media fixtures of the metadata writer tests, generated on demand.
enum MetadataFixtures {
    /// A JPEG with EXIF date, camera, serial number and GPS.
    static func jpeg(at url: URL) throws -> URL {
        try Fixtures.writeImage(to: url, type: .jpeg)
        // Add GPS and the serial number (Fixtures writes date, make and model).
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let type = CGImageSourceGetType(source),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw ExplorerError(.corrupt, url: url) }
        var properties = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        var exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        exif[kCGImagePropertyExifBodySerialNumber] = "SN-4711"
        properties[kCGImagePropertyExifDictionary] = exif
        properties[kCGImagePropertyGPSDictionary] = [
            kCGImagePropertyGPSLatitude: 48.137, kCGImagePropertyGPSLatitudeRef: "N",
            kCGImagePropertyGPSLongitude: 11.575, kCGImagePropertyGPSLongitudeRef: "E",
        ]
        let temporary = url.deletingLastPathComponent().appending(component: "fixture-\(UUID().uuidString).jpg")
        guard let destination = CGImageDestinationCreateWithURL(temporary as CFURL, type, 1, nil) else { throw ExplorerError(.writeFailed, url: url) }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ExplorerError(.writeFailed, url: url) }
        _ = try FileManager.default.replaceItemAt(url, withItemAt: temporary)
        return url
    }

    /// The decoded RGBA pixels of an image (8 bits per channel, premultiplied, sRGB).
    static func pixels(_ url: URL) throws -> Data {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw ExplorerError(.corrupt, url: url)
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let data = context.data else { throw ExplorerError(.corrupt, url: url) }
        return Data(bytes: data, count: image.width * image.height * 4)
    }

    /// The image properties of a file.
    static func properties(_ url: URL) -> [CFString: Any] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return [:] }
        return (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
    }

    /// The compressed scan data of a JPEG (everything from the first SOS marker).
    static func jpegScanData(_ url: URL) throws -> Data {
        let data = try Data(contentsOf: url)
        var index = 2
        while index + 4 < data.count {
            guard data[index] == 0xFF else { break }
            if data[index + 1] == 0xDA { return data[index...] }
            let length = Int(data[index + 2]) << 8 | Int(data[index + 3])
            index += 2 + length
        }
        return Data()
    }

    /// A short M4A (AAC) made with `afconvert` from generated silence; `nil` when the tool fails.
    static func m4a(at url: URL) -> URL? {
        let samples = 8_820
        var wav = Data()
        func u32(_ value: UInt32) { withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) } }
        func u16(_ value: UInt16) { withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) } }
        wav.append(Data("RIFF".utf8))
        u32(UInt32(36 + samples * 2))
        wav.append(Data("WAVEfmt ".utf8))
        u32(16); u16(1); u16(1); u32(44_100); u32(88_200); u16(2); u16(16)
        wav.append(Data("data".utf8))
        u32(UInt32(samples * 2))
        wav.append(Data(count: samples * 2))
        let wavURL = url.deletingPathExtension().appendingPathExtension("wav")
        do {
            try wav.write(to: wavURL)
            let result = try runTool("/usr/bin/afconvert", ["-f", "m4af", "-d", "aac", wavURL.path, url.path])
            try? FileManager.default.removeItem(at: wavURL)
            return result.status == 0 ? url : nil
        } catch {
            return nil
        }
    }

    /// Fake MP3 audio bytes (the ID3 writer never interprets them).
    static let audioPayload = Data((0..<4_096).map { UInt8(truncatingIfNeeded: $0 &* 7) })

    /// An ID3v2.3 tag with a title, an artist and an unknown frame, in front of the payload.
    static func mp3WithVersion23Tag(at url: URL) throws -> URL {
        func frame(_ id: String, _ payload: Data) -> Data {
            var data = Data(id.utf8)
            let size = UInt32(payload.count)
            data.append(contentsOf: [UInt8(size >> 24), UInt8((size >> 16) & 0xFF), UInt8((size >> 8) & 0xFF), UInt8(size & 0xFF)])
            data.append(contentsOf: [0, 0])
            data.append(payload)
            return data
        }
        var frames = Data()
        frames.append(frame("TIT2", Data([0]) + Data("Old Title".utf8)))
        frames.append(frame("TPE1", Data([1, 0xFF, 0xFE]) + "Old Artist".data(using: .utf16LittleEndian)!))
        frames.append(frame("PRIV", Data("owner\u{0}".utf8) + Data([1, 2, 3, 4])))
        frames.append(Data(count: 64))
        var tag = Data("ID3".utf8)
        tag.append(contentsOf: [3, 0, 0])
        tag.append(contentsOf: ID3TagWriter.encodeSyncsafe(frames.count))
        tag.append(frames)
        try (tag + audioPayload).write(to: url)
        return url
    }

    /// A minimal Office Open XML package (docx) with or without core properties.
    static func docx(at url: URL, withCoreProperties: Bool, title: String = "Original Title") throws -> URL {
        let writer = try ZipStreamWriter(creating: url)
        let date = Date()
        let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>\(withCoreProperties ? "<Override PartName=\"/docProps/core.xml\" ContentType=\"application/vnd.openxmlformats-package.core-properties+xml\"/>" : "")</Types>
        """
        let rels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>\(withCoreProperties ? "<Relationship Id=\"rId2\" Type=\"http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties\" Target=\"docProps/core.xml\"/>" : "")</Relationships>
        """
        let document = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p><w:r><w:t>Hello</w:t></w:r></w:p></w:body></w:document>
        """
        let core = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"><dc:title>\(title)</dc:title><dc:creator>Alex</dc:creator><cp:lastModifiedBy>Alex</cp:lastModifiedBy></cp:coreProperties>
        """
        try writer.add(ZipEntrySpec(path: "[Content_Types].xml", kind: .file, modificationDate: date), data: Data(contentTypes.utf8))
        try writer.add(ZipEntrySpec(path: "_rels/.rels", kind: .file, modificationDate: date), data: Data(rels.utf8))
        try writer.add(ZipEntrySpec(path: "word/document.xml", kind: .file, modificationDate: date), data: Data(document.utf8))
        if withCoreProperties {
            try writer.add(ZipEntrySpec(path: "docProps/core.xml", kind: .file, modificationDate: date), data: Data(core.utf8))
        }
        try writer.finish()
        return url
    }
}
