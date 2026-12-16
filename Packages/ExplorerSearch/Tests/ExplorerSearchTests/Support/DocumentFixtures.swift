import AppKit
import AVFoundation
import ExplorerCore
import ExplorerTestSupport
import Foundation
@testable import ExplorerSearch

/// Office, OpenDocument, mail and media fixtures generated on demand (no binary files in the
/// repository).
enum DocumentFixtures {
    /// Writes a ZIP package from `entries` (path → UTF-8 text) with `ditto`.
    @discardableResult
    static func writePackage(_ entries: [String: String], to url: URL, in directory: TemporaryDirectory) throws -> URL {
        let staging = directory.url("staging-\(UUID().uuidString)")
        for (path, text) in entries {
            let file = staging.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Fixtures.run("/usr/bin/ditto", ["-c", "-k", "--norsrc", staging.path, url.path])
        try FileManager.default.removeItem(at: staging)
        return url
    }

    static func coreXML(title: String, creator: String, keywords: String = "", description: String = "", lastModifiedBy: String = "", category: String = "") -> String {
        """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
        <dc:title>\(title)</dc:title><dc:subject>Quarterly</dc:subject><dc:creator>\(creator)</dc:creator><cp:keywords>\(keywords)</cp:keywords>
        <dc:description>\(description)</dc:description><cp:lastModifiedBy>\(lastModifiedBy)</cp:lastModifiedBy><cp:revision>7</cp:revision>
        <dcterms:created xsi:type="dcterms:W3CDTF">2024-03-01T10:00:00Z</dcterms:created><dcterms:modified xsi:type="dcterms:W3CDTF">2024-03-02T11:00:00Z</dcterms:modified>
        <cp:category>\(category)</cp:category>
        </cp:coreProperties>
        """
    }

    static func appXML(_ fields: [String: String]) -> String {
        let body = fields.sorted { $0.key < $1.key }.map { "<\($0.key)>\($0.value)</\($0.key)>" }.joined()
        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties" xmlns:vt="http://schemas.openxmlformats.org/officeDocument/2006/docPropsVTypes">\(body)<HeadingPairs><vt:vector size="1"><vt:variant><vt:lpstr>Title</vt:lpstr></vt:variant></vt:vector></HeadingPairs></Properties>
        """
    }

    static let contentTypes = #"<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"></Types>"#

    @discardableResult
    static func writeDOCX(to url: URL, in directory: TemporaryDirectory, text: String, title: String = "Annual Report", creator: String = "Stephen King", words: Int = 1_234) throws -> URL {
        try writePackage([
            "[Content_Types].xml": contentTypes,
            "docProps/core.xml": coreXML(title: title, creator: creator, keywords: "finance, Workflow", description: "Embedded comment", lastModifiedBy: "Alex", category: "Reports;Finance"),
            "docProps/app.xml": appXML(["Application": "Microsoft Office Word", "Pages": "12", "Words": "\(words)", "Characters": "8000", "Company": "Contoso", "Manager": "Jordan", "TotalTime": "90", "Template": "Normal.dotm"]),
            "docProps/custom.xml": #"<?xml version="1.0" encoding="UTF-8"?><Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/custom-properties" xmlns:vt="http://schemas.openxmlformats.org/officeDocument/2006/docPropsVTypes"><property fmtid="{D5CDD505-2E9C-101B-9397-08002B2CF9AE}" pid="2" name="Project"><vt:lpwstr>Apollo</vt:lpwstr></property><property fmtid="{D5CDD505-2E9C-101B-9397-08002B2CF9AE}" pid="3" name="Budget"><vt:i4>42</vt:i4></property></Properties>"#,
            "word/document.xml": """
            <?xml version="1.0" encoding="UTF-8"?><w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p><w:r><w:t>\(text)</w:t></w:r></w:p><w:p><w:r><w:t>Second paragraph</w:t></w:r></w:p></w:body></w:document>
            """,
        ], to: url, in: directory)
    }

    @discardableResult
    static func writeXLSX(to url: URL, in directory: TemporaryDirectory, sharedString: String) throws -> URL {
        try writePackage([
            "[Content_Types].xml": contentTypes,
            "xl/sharedStrings.xml": #"<?xml version="1.0"?><sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><si><t>"# + sharedString + "</t></si></sst>",
            "xl/worksheets/sheet1.xml": #"<?xml version="1.0"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData><row><c t="s"><v>0</v></c><c t="inlineStr"><is><t>inline cell</t></is></c></row></sheetData></worksheet>"#,
        ], to: url, in: directory)
    }

    @discardableResult
    static func writePPTX(to url: URL, in directory: TemporaryDirectory, slideText: String, slides: Int = 25) throws -> URL {
        try writePackage([
            "[Content_Types].xml": contentTypes,
            "docProps/app.xml": appXML(["Slides": "\(slides)", "Notes": "3", "HiddenSlides": "1", "PresentationFormat": "Widescreen"]),
            "ppt/slides/slide1.xml": #"<?xml version="1.0"?><p:sld xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"><p:cSld><p:spTree><p:sp><p:txBody><a:p><a:r><a:t>"# + slideText + "</a:t></a:r></a:p></p:txBody></p:sp></p:spTree></p:cSld></p:sld>",
        ], to: url, in: directory)
    }

    @discardableResult
    static func writeODT(to url: URL, in directory: TemporaryDirectory, text: String) throws -> URL {
        try writePackage([
            "mimetype": "application/vnd.oasis.opendocument.text",
            "content.xml": #"<?xml version="1.0"?><office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0"><office:body><office:text><text:p>"# + text + "</text:p></office:text></office:body></office:document-content>",
            "meta.xml": #"<?xml version="1.0"?><office:document-meta xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:meta="urn:oasis:names:tc:opendocument:xmlns:meta:1.0" xmlns:dc="http://purl.org/dc/elements/1.1/"><office:meta><dc:title>ODT Title</dc:title><meta:initial-creator>Ada Lovelace</meta:initial-creator><dc:creator>Charles</dc:creator><meta:keyword>alpha</meta:keyword><meta:keyword>beta</meta:keyword><meta:editing-duration>PT1H2M3S</meta:editing-duration><meta:document-statistic meta:page-count="3" meta:word-count="321"/></office:meta></office:document-meta>"#,
        ], to: url, in: directory)
    }

    @discardableResult
    static func writeRTF(to url: URL, text: String, author: String = "Jane Doe") throws -> URL {
        let string = NSAttributedString(string: text)
        let data = try string.data(from: NSRange(location: 0, length: string.length), documentAttributes: [
            .documentType: NSAttributedString.DocumentType.rtf, .author: author, .title: "RTF Title",
        ])
        try data.write(to: url)
        return url
    }

    @discardableResult
    static func writeEML(to url: URL, from: String, to recipient: String, subject: String, attachment: Bool) throws -> URL {
        var text = """
        From: \(from)\r
        To: \(recipient)\r
        Cc: Carol <carol@example.com>\r
        Subject: \(subject)\r
        Date: Tue, 14 May 2024 10:30:00 +0200\r
        Received: from mail.example.com by mx.example.com; Tue, 14 May 2024 10:31:00 +0200\r
        MIME-Version: 1.0\r
        Content-Type: multipart/mixed; boundary="b1"\r
        \r
        --b1\r
        Content-Type: text/plain\r
        \r
        Hello Bob.\r
        """
        if attachment {
            text += "\r\n--b1\r\nContent-Type: application/pdf\r\nContent-Disposition: attachment; filename=\"invoice.pdf\"\r\n\r\nJVBERi0=\r\n"
        }
        text += "\r\n--b1--\r\n"
        try Data(text.utf8).write(to: url)
        return url
    }

    /// Writes a one-second 44.1 kHz stereo WAV file.
    @discardableResult
    static func writeAudio(to url: URL, seconds: Double = 1) throws -> URL {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
        let file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
        ])
        let frames = AVAudioFrameCount(44_100 * seconds)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        try file.write(from: buffer)
        return url
    }

    /// Writes a small H.264 movie with `frames` frames at `fps` frames per second.
    @discardableResult
    static func writeMovie(to url: URL, width: Int = 64, height: Int = 48, fps: Int32 = 60, frames: Int = 30) async throws -> URL {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<frames {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, nil, &buffer)
            guard let buffer else { throw CocoaError(.fileWriteUnknown) }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let base = CVPixelBufferGetBaseAddress(buffer) {
                memset(base, Int32(frame * 8 % 255), CVPixelBufferGetDataSize(buffer))
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: fps))
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        return url
    }
}

/// A fixture folder that Spotlight indexes: below the repository's build folder (temporary
/// folders under `/var/folders` are not indexed). Integration tests skip when Spotlight does not
/// index it within the probe time.
final class SpotlightFixtureDirectory: @unchecked Sendable {
    let url: URL

    static var base: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/search-fixtures", isDirectory: true)
    }

    init() throws {
        url = Self.base.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    @discardableResult
    func createFile(_ path: String, contents: String = "") throws -> URL {
        let file = url.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: file)
        return file
    }
}

