import AppKit
import AVFoundation
import CoreGraphics
import CoreText
import ExplorerCore
import ExplorerTestSupport
import Foundation
import ImageIO
import UniformTypeIdentifiers
@testable import ExplorerPreview

/// Small bitmaps.
enum TestImages {
    static func solid(width: Int, height: Int, alpha: Bool = false) -> CGImage {
        let context = CGContext(data: nil, width: max(1, width), height: max(1, height), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: 0.2, green: 0.4, blue: 0.8, alpha: alpha ? 0.5 : 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    static func nsImage(color: NSColor, size: CGFloat = 32) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            color.setFill()
            rect.fill()
            return true
        }
    }

    /// Writes a multi-frame or multi-page image (animated GIF, multi-page TIFF).
    @discardableResult
    static func writeFrames(to url: URL, type: UTType, count: Int, width: Int = 40, height: Int = 30, delay: Double = 0.05) throws -> URL {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, count, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        for index in 0..<count {
            let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.setFillColor(CGColor(srgbRed: CGFloat(index) / CGFloat(max(1, count)), green: 0.5, blue: 0.5, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            var properties: [CFString: Any] = [:]
            if type == .gif { properties[kCGImagePropertyGIFDictionary] = [kCGImagePropertyGIFDelayTime: delay] }
            if type == .png { properties[kCGImagePropertyPNGDictionary] = [kCGImagePropertyAPNGDelayTime: delay] }
            CGImageDestinationAddImage(destination, context.makeImage()!, properties as CFDictionary)
        }
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        return url
    }

    /// Writes a transparent PNG.
    @discardableResult
    static func writeTransparentPNG(to url: URL, width: Int = 20, height: Int = 20) throws -> URL {
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, solid(width: width, height: height, alpha: true), nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        return url
    }

    /// Whether ImageIO can write a type on this machine.
    static func canWrite(_ type: UTType) -> Bool {
        ((CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? []).contains(type.identifier)
    }

    /// Encodes RGBA pixels as QOI (reference encoder logic for fixtures).
    static func qoi(width: Int, height: Int, pixel: (Int, Int) -> (UInt8, UInt8, UInt8, UInt8)) -> Data {
        var bytes: [UInt8] = Array("qoif".utf8)
        func be32(_ value: Int) { bytes += [UInt8(value >> 24 & 0xFF), UInt8(value >> 16 & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)] }
        be32(width)
        be32(height)
        bytes += [4, 0]
        for y in 0..<height {
            for x in 0..<width {
                let (r, g, b, a) = pixel(x, y)
                bytes += [0xFF, r, g, b, a] // QOI_OP_RGBA for every pixel: valid and simple
            }
        }
        bytes += [0, 0, 0, 0, 0, 0, 0, 1]
        return Data(bytes)
    }
}

/// Media fixtures written with AVFoundation.
enum MediaFixtures {
    /// Writes a short H.264 movie of `seconds` at 10 fps.
    static func writeMovie(to url: URL, seconds: Int = 2, width: Int = 64, height: Int = 48, fileType: AVFileType = .mov) async throws -> URL {
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: fileType)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB, kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        let frames = seconds * 10
        for frame in 0..<frames {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32ARGB, nil, &buffer)
            guard let buffer else { continue }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let base = CVPixelBufferGetBaseAddress(buffer) {
                memset(base, Int32(frame * 20 % 255), CVPixelBufferGetDataSize(buffer))
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 10))
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        return url
    }

    /// Writes an MP3 of about one second (40 silent MPEG-1 Layer III frames, 128 kbit/s mono)
    /// with an ID3v2.3 tag holding title, artist, album and a PNG cover. macOS has no MP3
    /// encoder, so the frames are written by hand: a zeroed side information block decodes as
    /// silence.
    @discardableResult
    static func writeMP3(to url: URL, title: String = "Fixture Song", artist: String = "Fixture Band", album: String = "Fixture Album",
                         artwork: Bool = true) throws -> URL {
        func be32(_ value: Int) -> [UInt8] { [UInt8(value >> 24 & 0xFF), UInt8(value >> 16 & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)] }
        func syncsafe(_ value: Int) -> [UInt8] { [UInt8(value >> 21 & 0x7F), UInt8(value >> 14 & 0x7F), UInt8(value >> 7 & 0x7F), UInt8(value & 0x7F)] }
        func frame(_ id: String, _ body: [UInt8]) -> [UInt8] { Array(id.utf8) + be32(body.count) + [0, 0] + body }
        func text(_ id: String, _ value: String) -> [UInt8] { frame(id, [0] + Array(value.data(using: .isoLatin1) ?? Data())) }
        var frames = text("TIT2", title) + text("TPE1", artist) + text("TALB", album)
        if artwork {
            let png = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
            CGImageDestinationAddImage(destination, TestImages.solid(width: 48, height: 48), nil)
            guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
            frames += frame("APIC", [0] + Array("image/png".utf8) + [0, 3, 0] + [UInt8](png as Data))
        }
        var bytes: [UInt8] = Array("ID3".utf8) + [3, 0, 0] + syncsafe(frames.count) + frames
        let header: [UInt8] = [0xFF, 0xFB, 0x90, 0xC0] // MPEG-1 Layer III, 128 kbit/s, 44.1 kHz, mono: 417-byte frames
        for _ in 0..<40 { bytes += header + [UInt8](repeating: 0, count: 417 - header.count) }
        try Data(bytes).write(to: url)
        return url
    }

    /// Writes one second of a sine tone in a format of `AVAudioFile` (WAV, AIFF, CAF, M4A, FLAC).
    static func writeAudio(to url: URL, format: AudioFormatID, fileType: String) throws -> URL {
        try? FileManager.default.removeItem(at: url)
        let sampleRate = 44_100.0
        var settings: [String: Any] = [AVFormatIDKey: format, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1]
        if format == kAudioFormatLinearPCM {
            settings[AVLinearPCMBitDepthKey] = 16
            settings[AVLinearPCMIsFloatKey] = false
            settings[AVLinearPCMIsBigEndianKey] = fileType == "aiff"
        }
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let pcm = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: pcm, frameCapacity: AVAudioFrameCount(sampleRate))!
        buffer.frameLength = buffer.frameCapacity
        let samples = buffer.floatChannelData![0]
        for index in 0..<Int(buffer.frameLength) { samples[index] = sinf(Float(index) * 2 * .pi * 440 / Float(sampleRate)) * 0.2 }
        try file.write(from: buffer)
        // Finalizes the header (sizes) before the file is read.
        file.close()
        return url
    }
}

/// PDF fixtures.
enum PDFFixtures {
    /// A PDF with `pages` pages showing "Page n" and a searchable word.
    @discardableResult
    static func write(to url: URL, pages: Int, word: String = "Kalimera", userPassword: String? = nil) throws -> URL {
        var box = CGRect(x: 0, y: 0, width: 300, height: 400)
        var info: [CFString: Any] = [kCGPDFContextTitle: "Fixture"]
        if let userPassword {
            info[kCGPDFContextUserPassword] = userPassword
            info[kCGPDFContextOwnerPassword] = userPassword + "-owner"
        }
        guard let context = CGContext(url as CFURL, mediaBox: &box, info as CFDictionary) else { throw CocoaError(.fileWriteUnknown) }
        for page in 1...pages {
            context.beginPDFPage(nil)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            ("Page \(page) \(page == pages ? word : "")" as NSString).draw(at: CGPoint(x: 20, y: 300), withAttributes: [.font: NSFont.systemFont(ofSize: 18)])
            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
        }
        context.closePDF()
        return url
    }
}

/// A minimal Compound File Binary writer for `.msg` fixtures (MS-CFB version 3, 512-byte
/// sectors, streams below 4096 bytes in the mini stream).
enum CompoundFileWriter {
    struct Node {
        var name: String
        var data: Data? // nil = storage
        var children: [Node] = []
    }

    static func le16(_ value: Int) -> [UInt8] { [UInt8(value & 0xFF), UInt8(value >> 8 & 0xFF)] }
    static func le32(_ value: UInt32) -> [UInt8] { (0..<4).map { UInt8(value >> (8 * UInt32($0)) & 0xFF) } }

    static func build(root children: [Node]) -> Data {
        // Flatten the tree: index 0 = root.
        struct Flat {
            var name: String
            var type: UInt8
            var data: Data
            var children: [Int]
        }
        var flat: [Flat] = [Flat(name: "Root Entry", type: 5, data: Data(), children: [])]
        func add(_ node: Node) -> Int {
            let index = flat.count
            flat.append(Flat(name: node.name, type: node.data == nil ? 1 : 2, data: node.data ?? Data(), children: []))
            let childIndices = node.children.map(add)
            flat[index].children = childIndices
            return index
        }
        flat[0].children = children.map(add)

        // Mini stream for small streams (64-byte sectors).
        var miniStream = Data()
        var miniFAT: [UInt32] = []
        var starts = [UInt32](repeating: 0xFFFF_FFFE, count: flat.count)
        var bigStreams: [(Int, Data)] = []
        for (index, entry) in flat.enumerated() where entry.type == 2 {
            if entry.data.count < 4096 {
                guard !entry.data.isEmpty else { continue }
                let first = UInt32(miniFAT.count)
                let sectors = (entry.data.count + 63) / 64
                for sector in 0..<sectors { miniFAT.append(sector == sectors - 1 ? 0xFFFF_FFFE : first + UInt32(sector) + 1) }
                var padded = entry.data
                padded.append(Data(count: sectors * 64 - entry.data.count))
                miniStream.append(padded)
                starts[index] = first
            } else {
                bigStreams.append((index, entry.data))
            }
        }

        // Sector layout: [FAT][directory][mini FAT][mini stream][big streams].
        var sectors: [Data] = []
        var fat: [UInt32] = []
        func allocate(_ data: Data) -> UInt32 {
            let count = max(1, (data.count + 511) / 512)
            let first = UInt32(sectors.count)
            for index in 0..<count {
                var chunk = data.count > index * 512 ? data.subdata(in: (index * 512)..<min(data.count, (index + 1) * 512)) : Data()
                chunk.append(Data(count: 512 - chunk.count))
                sectors.append(chunk)
                fat.append(index == count - 1 ? 0xFFFF_FFFE : first + UInt32(index) + 1)
            }
            return first
        }
        // Reserve the FAT sector first (one sector holds 128 entries, enough for fixtures).
        sectors.append(Data(count: 512))
        fat.append(0xFFFF_FFFD) // FATSECT

        // Directory entries.
        func entryBytes(_ index: Int) -> [UInt8] {
            let entry = flat[index]
            var bytes = [UInt8](repeating: 0, count: 128)
            let units = Array(entry.name.utf16.prefix(31))
            for (offset, unit) in units.enumerated() {
                bytes[offset * 2] = UInt8(unit & 0xFF)
                bytes[offset * 2 + 1] = UInt8(unit >> 8)
            }
            let nameLength = (units.count + 1) * 2
            bytes[64] = UInt8(nameLength & 0xFF)
            bytes[66] = entry.type
            bytes[67] = 1 // black
            return bytes
        }
        var directory: [[UInt8]] = (0..<flat.count).map(entryBytes)
        func setU32(_ entry: Int, _ offset: Int, _ value: UInt32) {
            for byte in 0..<4 { directory[entry][offset + byte] = UInt8(value >> (8 * UInt32(byte)) & 0xFF) }
        }
        for index in flat.indices {
            setU32(index, 0x44, 0xFFFF_FFFF)
            setU32(index, 0x48, 0xFFFF_FFFF)
            setU32(index, 0x4C, 0xFFFF_FFFF)
        }
        for index in flat.indices {
            // Children: a right-leaning chain (left = none, right = next sibling) is a valid tree.
            let children = flat[index].children
            if let first = children.first { setU32(index, 0x4C, UInt32(first)) }
            for (position, child) in children.enumerated() where position + 1 < children.count {
                setU32(child, 0x48, UInt32(children[position + 1]))
            }
        }
        var directoryData = Data(directory.flatMap { $0 })
        while directoryData.count % 512 != 0 { directoryData.append(Data(repeating: 0, count: 128)) }
        let directoryStart = allocate(directoryData)
        var miniFATData = Data(miniFAT.flatMap { le32($0) })
        while miniFATData.count % 512 != 0 { miniFATData.append(contentsOf: le32(0xFFFF_FFFF)) }
        let miniFATStart: UInt32 = miniFAT.isEmpty ? 0xFFFF_FFFE : allocate(miniFATData)
        let miniStreamStart: UInt32 = miniStream.isEmpty ? 0xFFFF_FFFE : allocate(miniStream)
        for (index, data) in bigStreams { starts[index] = allocate(data) }

        // Patch start sectors and sizes into the directory.
        for index in flat.indices {
            let start: UInt32 = index == 0 ? miniStreamStart : starts[index]
            let size: UInt32 = index == 0 ? UInt32(miniStream.count) : UInt32(flat[index].type == 2 ? flat[index].data.count : 0)
            let base = index * 128
            let startBytes = le32(flat[index].type == 1 ? 0 : start)
            let sizeBytes = le32(size)
            directoryData.replaceSubrange((base + 0x74)..<(base + 0x78), with: startBytes)
            directoryData.replaceSubrange((base + 0x78)..<(base + 0x7C), with: sizeBytes)
        }
        for (offset, index) in stride(from: 0, to: directoryData.count, by: 512).enumerated() {
            sectors[Int(directoryStart) + offset] = directoryData.subdata(in: index..<(index + 512))
        }
        var fatData = Data(fat.flatMap { le32($0) })
        while fatData.count < 512 { fatData.append(contentsOf: le32(0xFFFF_FFFF)) }
        sectors[0] = fatData

        var header = Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1])
        header.append(Data(count: 16))
        header.append(contentsOf: le16(0x3E) + le16(3) + le16(0xFFFE) + le16(9) + le16(6))
        header.append(Data(count: 6))
        header.append(contentsOf: le32(0) + le32(1) + le32(directoryStart) + le32(0) + le32(4096) + le32(miniFATStart)
                      + le32(miniFAT.isEmpty ? 0 : UInt32(miniFATData.count / 512)) + le32(0xFFFF_FFFE) + le32(0))
        header.append(contentsOf: le32(0)) // DIFAT[0] = sector 0 (the FAT)
        for _ in 1..<109 { header.append(contentsOf: le32(0xFFFF_FFFF)) }
        var file = header
        for sector in sectors { file.append(sector) }
        return file
    }

    /// A UTF-16LE property stream.
    static func unicode(_ text: String) -> Data { Data(text.utf16.flatMap { le16(Int($0)) }) }
}

/// Windows `.lnk` bytes with a local target, arguments and a working folder (MS-SHLLINK).
enum ShellLinkFixture {
    static func le16(_ value: UInt16) -> [UInt8] { [UInt8(value & 0xFF), UInt8(value >> 8)] }
    static func le32(_ value: UInt32) -> [UInt8] { (0..<4).map { UInt8((value >> (8 * UInt32($0))) & 0xFF) } }
    static func ansi(_ text: String) -> [UInt8] { Array(text.data(using: .windowsCP1252) ?? Data()) + [0] }
    static let clsid: [UInt8] = [0x01, 0x14, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46]

    static func build(target: String, arguments: String, workingDirectory: String) -> Data {
        let headerSize: UInt32 = 0x1C
        var volume = le32(0) + le32(3) + le32(0x1234_5678) + le32(0x10) + ansi("OS")
        volume.replaceSubrange(0..<4, with: le32(UInt32(volume.count)))
        let baseOffset = headerSize + UInt32(volume.count)
        let baseBytes = ansi(target)
        let suffixOffset = baseOffset + UInt32(baseBytes.count)
        var info = le32(0) + le32(headerSize) + le32(0x1) + le32(headerSize) + le32(baseOffset) + le32(0) + le32(suffixOffset) + volume + baseBytes + ansi("")
        info.replaceSubrange(0..<4, with: le32(UInt32(info.count)))
        let flags: UInt32 = (1 << 1) | (1 << 4) | (1 << 5) | (1 << 7) // link info, working dir, arguments, unicode
        var bytes: [UInt8] = le32(0x4C) + clsid + le32(flags) + le32(0x20)
        bytes += [UInt8](repeating: 0, count: 24) + le32(0)
        bytes += le32(0) + le32(1) + le16(0) + le16(0) + le32(0) + le32(0)
        bytes += info
        for text in [workingDirectory, arguments] {
            bytes += le16(UInt16(text.utf16.count)) + text.utf16.flatMap { le16($0) }
        }
        bytes += le32(0)
        return Data(bytes)
    }
}

/// A system font file for font tests (skipped when missing).
enum FontFixtures {
    static let singleCandidates = ["/System/Library/Fonts/Supplemental/Arial.ttf", "/System/Library/Fonts/Supplemental/Georgia.ttf",
                                   "/System/Library/Fonts/Supplemental/Verdana.ttf", "/Library/Fonts/Arial Unicode.ttf"]
    static let collectionCandidates = ["/System/Library/Fonts/Helvetica.ttc", "/System/Library/Fonts/Avenir.ttc", "/System/Library/Fonts/Menlo.ttc"]

    static var singleFont: URL? { singleCandidates.map(URL.init(fileURLWithPath:)).first { FileManager.default.fileExists(atPath: $0.path) } }
    static var collectionFont: URL? { collectionCandidates.map(URL.init(fileURLWithPath:)).first { FileManager.default.fileExists(atPath: $0.path) } }
}

/// Helpers for view tests.
@MainActor
enum ViewTesting {
    /// An offscreen window hosting a view controller.
    static func window(for controller: NSViewController, size: NSSize = NSSize(width: 420, height: 520)) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = controller
        window.setContentSize(size)
        controller.view.layoutSubtreeIfNeeded()
        return window
    }

    /// Finds every subview of a type.
    static func subviews<T: NSView>(of type: T.Type, in view: NSView) -> [T] {
        var result: [T] = []
        for subview in view.subviews {
            if let match = subview as? T { result.append(match) }
            result += subviews(of: type, in: subview)
        }
        return result
    }

    /// Every static text of a view tree.
    static func texts(in view: NSView) -> [String] {
        subviews(of: NSTextField.self, in: view).map(\.stringValue).filter { !$0.isEmpty }
    }

    /// A key event.
    static func key(_ code: UInt16, characters: String = "", modifiers: NSEvent.ModifierFlags = [], window: NSWindow? = nil) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window?.windowNumber ?? 0,
                         context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    }
}

/// Registry builders.
enum Registries {
    static func standard(archive: (any ArchiveListing)? = nil, fonts: any FontInstalling = FakeFontInstaller(),
                         temporary: URL = FileManager.default.temporaryDirectory.appendingPathComponent("MacExplorerTests-Preview"),
                         permissions: PreviewSessionPermissions = PreviewSessionPermissions()) -> (PreviewProviderRegistry, ThumbnailService, IconService) {
        let conditions = PreviewSystemConditions.testing()
        let thumbnails = ThumbnailService(configuration: ThumbnailService.Configuration(cacheByteLimit: 64 << 20, localConcurrency: 4), conditions: conditions)
        let icons = IconService()
        let dependencies = PreviewDependencies(thumbnailService: thumbnails, iconService: icons, archiveListing: archive, fontInstaller: fonts,
                                               temporaryDirectory: temporary, conditions: conditions, permissions: permissions)
        return (.standard(dependencies), thumbnails, icons)
    }
}

extension PreviewItem {
    /// The item of a file created by the test (metadata read from disk).
    static func file(_ url: URL, volumeClass: VolumeClass = .localFast) async -> PreviewItem {
        await PreviewItem.load(url: url, volumeClass: volumeClass)
    }
}
