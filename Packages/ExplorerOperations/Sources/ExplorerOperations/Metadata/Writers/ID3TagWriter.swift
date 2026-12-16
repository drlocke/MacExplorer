import Darwin
import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// MacExplorer's own minimal ID3v2.4 writer for MP3 files (D-26, P2; no TagLib, D-31).
///
/// Reads ID3v2.2, v2.3 and v2.4 tags (unsynchronisation, extended headers and footers
/// included), replaces the edited text frames (TIT2, TPE1, TALB, TPE2, TDRC, TRCK, TCON, TCOM),
/// keeps every other frame (v2.3 frames are converted to v2.4 unless they are compressed or
/// encrypted, v2.2 text frames are converted, other v2.2 frames are dropped) and writes a v2.4
/// tag with UTF-8 text in front of the unchanged audio data, into a temporary file that replaces
/// the original.
enum ID3TagWriter {
    static let fields: Set<PropertyField> = [.title, .artist, .album, .albumArtist, .year, .track, .genre, .composer]

    static func supports(_ type: UTType?) -> Bool {
        type?.conforms(to: .mp3) == true
    }

    /// One frame in v2.4 form.
    struct Frame: Hashable, Sendable {
        var id: String
        /// The frame data (after the 10-byte header).
        var data: Data
        /// The v2.4 format flags (second flag byte); 0 for plain frames.
        var formatFlags: UInt8 = 0
    }

    /// A parsed tag.
    struct Tag: Hashable, Sendable {
        var frames: [Frame]
        /// The length of the tag in the file (0 without tag): the audio starts there.
        var length: Int
    }

    /// The frame of each field.
    static func frameID(for field: PropertyField) -> String? {
        switch field {
        case .title: "TIT2"
        case .artist: "TPE1"
        case .album: "TALB"
        case .albumArtist: "TPE2"
        case .year: "TDRC"
        case .track: "TRCK"
        case .genre: "TCON"
        case .composer: "TCOM"
        default: nil
        }
    }

    /// v2.2 text frame IDs and their v2.4 equivalents.
    static let version22TextFrames: [String: String] = [
        "TT2": "TIT2", "TP1": "TPE1", "TAL": "TALB", "TP2": "TPE2", "TYE": "TDRC", "TRK": "TRCK", "TCO": "TCON", "TCM": "TCOM",
    ]

    // MARK: Parsing

    /// Parses the tag at the start of `data` (at least the whole tag); a file without tag yields
    /// an empty tag of length 0.
    static func parse(_ data: Data) throws(ExplorerError) -> Tag {
        let bytes = [UInt8](data)
        guard bytes.count >= 10, bytes[0] == 0x49, bytes[1] == 0x44, bytes[2] == 0x33 else { return Tag(frames: [], length: 0) }
        let major = bytes[3]
        let flags = bytes[5]
        guard (2...4).contains(major), bytes[6..<10].allSatisfy({ $0 < 0x80 }) else {
            throw ExplorerError(.corrupt, underlyingDescription: "invalid ID3 header")
        }
        let size = syncsafe(bytes[6..<10])
        let hasFooter = major == 4 && flags & 0x10 != 0
        let length = 10 + size + (hasFooter ? 10 : 0)
        guard bytes.count >= 10 + size else { throw ExplorerError(.corrupt, underlyingDescription: "truncated ID3 tag") }
        var body = Array(bytes[10..<(10 + size)])
        if major < 4, flags & 0x80 != 0 { body = removeUnsynchronisation(body) }
        var position = 0
        if flags & 0x40 != 0, major >= 3 {
            // Extended header: v2.3 size excludes itself (plain), v2.4 includes itself (syncsafe).
            guard body.count >= 4 else { throw ExplorerError(.corrupt, underlyingDescription: "truncated extended header") }
            position = major == 3 ? 4 + plain(body[0..<4]) : syncsafe(body[0..<4])
        }
        var frames: [Frame] = []
        let headerLength = major == 2 ? 6 : 10
        while position + headerLength <= body.count {
            if body[position] == 0 { break }
            if major == 2 {
                let id = String(decoding: body[position..<(position + 3)], as: UTF8.self)
                let frameSize = Int(body[position + 3]) << 16 | Int(body[position + 4]) << 8 | Int(body[position + 5])
                let start = position + 6
                guard frameSize >= 0, start + frameSize <= body.count else { break }
                if let converted = version22TextFrames[id] {
                    frames.append(Frame(id: converted, data: Data(body[start..<(start + frameSize)])))
                }
                position = start + frameSize
                continue
            }
            let id = String(decoding: body[position..<(position + 4)], as: UTF8.self)
            guard id.allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) }) else { break }
            let sizeBytes = body[(position + 4)..<(position + 8)]
            var frameSize = major == 4 ? syncsafe(sizeBytes) : plain(sizeBytes)
            // Some v2.4 writers store plain sizes; fall back when the syncsafe size does not fit.
            if major == 4, sizeBytes.contains(where: { $0 >= 0x80 }) { frameSize = plain(sizeBytes) }
            let formatFlags = body[position + 9]
            let start = position + 10
            guard frameSize >= 0, start + frameSize <= body.count else { break }
            var frameData = Array(body[start..<(start + frameSize)])
            position = start + frameSize
            if major == 3 {
                // v2.3 compression (0x80) and encryption (0x40) cannot be converted.
                if formatFlags & 0xC0 != 0 { continue }
                frames.append(Frame(id: id, data: Data(frameData)))
            } else {
                var keptFlags = formatFlags
                if formatFlags & 0x02 != 0, formatFlags & 0x0D == 0 {
                    frameData = removeUnsynchronisation(frameData)
                    keptFlags &= ~0x02
                } else if flags & 0x80 != 0, formatFlags == 0 {
                    frameData = removeUnsynchronisation(frameData)
                }
                frames.append(Frame(id: id, data: Data(frameData), formatFlags: keptFlags))
            }
        }
        return Tag(frames: frames, length: length)
    }

    /// Reads the tag of a file.
    static func read(_ url: URL) throws(ExplorerError) -> Tag {
        let descriptor = open(url.path, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else { throw ExplorerError.posix(errno, url: url) }
        defer { close(descriptor) }
        var header = [UInt8](repeating: 0, count: 10)
        guard pread(descriptor, &header, 10, 0) == 10, header[0] == 0x49, header[1] == 0x44, header[2] == 0x33,
              header[6..<10].allSatisfy({ $0 < 0x80 }) else {
            return Tag(frames: [], length: 0)
        }
        let size = syncsafe(header[6..<10]) + 10
        var data = Data(count: size)
        let read = data.withUnsafeMutableBytes { pread(descriptor, $0.baseAddress, size, 0) }
        guard read == size else { throw ExplorerError(.corrupt, url: url, underlyingDescription: "truncated ID3 tag") }
        do {
            return try parse(data)
        } catch {
            throw ExplorerError(.corrupt, url: url, underlyingDescription: error.underlyingDescription)
        }
    }

    // MARK: Text frames

    /// The values of a text frame (v2.4 separates several values with NUL).
    static func textValues(_ data: Data) -> [String] {
        guard let encoding = data.first else { return [] }
        let payload = data.dropFirst()
        let text: String
        switch encoding {
        case 0: text = String(data: payload, encoding: .isoLatin1) ?? ""
        case 1: text = String(data: payload, encoding: .utf16) ?? ""
        case 2: text = String(data: payload, encoding: .utf16BigEndian) ?? ""
        default: text = String(decoding: payload, as: UTF8.self)
        }
        return text.split(separator: "\u{0}", omittingEmptySubsequences: true).map(String.init).filter { !$0.isEmpty }
    }

    /// A UTF-8 text frame with the values separated by NUL.
    static func textFrame(_ id: String, values: [String]) -> Frame {
        var data = Data([3])
        data.append(Data(values.joined(separator: "\u{0}").utf8))
        return Frame(id: id, data: data)
    }

    static func current(_ fields: Set<PropertyField>, of url: URL) throws(ExplorerError) -> [PropertyChange] {
        let tag = try read(url)
        func values(_ id: String) -> [String] {
            tag.frames.first { $0.id == id }.map { textValues($0.data) } ?? []
        }
        func first(_ id: String) -> String? { values(id).first }
        func list(_ id: String) -> [String] {
            values(id).flatMap { $0.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) } }.filter { !$0.isEmpty }
        }
        var changes: [PropertyChange] = []
        for field in fields.sorted(by: { $0.rawValue < $1.rawValue }) {
            switch field {
            case .title: changes.append(.title(first("TIT2")))
            case .artist: changes.append(.artist(list("TPE1")))
            case .album: changes.append(.album(first("TALB")))
            case .albumArtist: changes.append(.albumArtist(first("TPE2")))
            case .year: changes.append(.year((first("TDRC") ?? first("TYER")).flatMap { Int($0.prefix(4)) }))
            case .track: changes.append(.track(first("TRCK").flatMap(TrackNumber.init(parsing:))))
            case .genre: changes.append(.genre(first("TCON").map(genreName)))
            case .composer: changes.append(.composer(list("TCOM")))
            default: throw ExplorerError(.unsupported, url: url, itemName: field.rawValue)
            }
        }
        return changes
    }

    /// Resolves numeric ID3v1 genre references ("(17)", "17") to names.
    static func genreName(_ value: String) -> String {
        var digits = value
        if digits.hasPrefix("("), let close = digits.firstIndex(of: ")") {
            let remainder = digits[digits.index(after: close)...]
            if !remainder.isEmpty { return String(remainder) }
            digits = String(digits[digits.index(after: digits.startIndex)..<close])
        }
        if let index = Int(digits), genres.indices.contains(index) { return genres[index] }
        return value
    }

    /// The ID3v1 genres 0…79 and the Winamp extensions 80…125.
    static let genres = [
        "Blues", "Classic Rock", "Country", "Dance", "Disco", "Funk", "Grunge", "Hip-Hop", "Jazz", "Metal", "New Age", "Oldies",
        "Other", "Pop", "R&B", "Rap", "Reggae", "Rock", "Techno", "Industrial", "Alternative", "Ska", "Death Metal", "Pranks",
        "Soundtrack", "Euro-Techno", "Ambient", "Trip-Hop", "Vocal", "Jazz+Funk", "Fusion", "Trance", "Classical", "Instrumental",
        "Acid", "House", "Game", "Sound Clip", "Gospel", "Noise", "AlternRock", "Bass", "Soul", "Punk", "Space", "Meditative",
        "Instrumental Pop", "Instrumental Rock", "Ethnic", "Gothic", "Darkwave", "Techno-Industrial", "Electronic", "Pop-Folk",
        "Eurodance", "Dream", "Southern Rock", "Comedy", "Cult", "Gangsta", "Top 40", "Christian Rap", "Pop/Funk", "Jungle",
        "Native American", "Cabaret", "New Wave", "Psychedelic", "Rave", "Showtunes", "Trailer", "Lo-Fi", "Tribal", "Acid Punk",
        "Acid Jazz", "Polka", "Retro", "Musical", "Rock & Roll", "Hard Rock", "Folk", "Folk-Rock", "National Folk", "Swing",
        "Fast Fusion", "Bebop", "Latin", "Revival", "Celtic", "Bluegrass", "Avantgarde", "Gothic Rock", "Progressive Rock",
        "Psychedelic Rock", "Symphonic Rock", "Slow Rock", "Big Band", "Chorus", "Easy Listening", "Acoustic", "Humour", "Speech",
        "Chanson", "Opera", "Chamber Music", "Sonata", "Symphony", "Booty Bass", "Primus", "Porn Groove", "Satire", "Slow Jam",
        "Club", "Tango", "Samba", "Folklore", "Ballad", "Power Ballad", "Rhythmic Soul", "Freestyle", "Duet", "Punk Rock",
        "Drum Solo", "A cappella", "Euro-House", "Dance Hall",
    ]

    // MARK: Writing

    /// The frames of the tag after the changes.
    static func applying(_ changes: [PropertyChange], to frames: [Frame]) throws(ExplorerError) -> [Frame] {
        var frames = frames
        for change in changes {
            guard let id = frameID(for: change.field) else { throw ExplorerError(.unsupported, itemName: change.field.rawValue) }
            var removed: Set<String> = [id]
            if id == "TDRC" { removed.formUnion(["TYER", "TDAT", "TIME", "TRDA"]) }
            frames.removeAll { removed.contains($0.id) }
            let values: [String]
            switch change {
            case .title(let text), .album(let text), .albumArtist(let text), .genre(let text):
                values = text.flatMap { $0.isEmpty ? nil : [$0] } ?? []
            case .artist(let list), .composer(let list):
                values = list.filter { !$0.isEmpty }
            case .year(let year):
                values = year.map { [String(format: "%04d", $0)] } ?? []
            case .track(let track):
                values = track.map { [$0.description] } ?? []
            default:
                throw ExplorerError(.unsupported, itemName: change.field.rawValue)
            }
            if !values.isEmpty { frames.append(textFrame(id, values: values)) }
        }
        return frames
    }

    /// Serializes a v2.4 tag with `padding` zero bytes; empty when there are no frames.
    static func serialize(_ frames: [Frame], padding: Int = 1_024) -> Data {
        guard !frames.isEmpty else { return Data() }
        var body = Data()
        for frame in frames {
            body.append(Data(frame.id.utf8.prefix(4)))
            body.append(contentsOf: encodeSyncsafe(frame.data.count))
            body.append(contentsOf: [0, frame.formatFlags])
            body.append(frame.data)
        }
        body.append(Data(count: padding))
        var tag = Data([0x49, 0x44, 0x33, 4, 0, 0])
        tag.append(contentsOf: encodeSyncsafe(body.count))
        tag.append(body)
        return tag
    }

    /// Writes the file with the changed tag to `temporary`.
    static func write(_ changes: [PropertyChange], of url: URL, to temporary: URL) throws(ExplorerError) {
        let tag = try read(url)
        let frames = try applying(changes, to: tag.frames)
        try copy(url, audioOffset: tag.length, tag: serialize(frames), to: temporary)
    }

    /// Writes the audio without tag (PANE-129).
    static func writeStripped(_ url: URL, to temporary: URL) throws(ExplorerError) {
        let tag = try read(url)
        try copy(url, audioOffset: tag.length, tag: Data(), to: temporary)
    }

    private static func copy(_ url: URL, audioOffset: Int, tag: Data, to temporary: URL) throws(ExplorerError) {
        let input = open(url.path, O_RDONLY | O_CLOEXEC)
        guard input >= 0 else { throw ExplorerError.posix(errno, url: url) }
        defer { close(input) }
        let output = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o644)
        guard output >= 0 else { throw ExplorerError.posix(errno, url: temporary) }
        var failure: ExplorerError?
        func writeAll(_ bytes: UnsafeRawBufferPointer) -> Bool {
            var written = 0
            while written < bytes.count {
                let result = Darwin.write(output, bytes.baseAddress! + written, bytes.count - written)
                if result < 0 {
                    if errno == EINTR { continue }
                    failure = ExplorerError.posix(errno, url: temporary)
                    return false
                }
                written += result
            }
            return true
        }
        _ = tag.withUnsafeBytes { writeAll($0) }
        var buffer = [UInt8](repeating: 0, count: 1 << 20)
        var offset = off_t(audioOffset)
        while failure == nil {
            let count = buffer.withUnsafeMutableBytes { pread(input, $0.baseAddress, $0.count, offset) }
            if count < 0 {
                if errno == EINTR { continue }
                failure = ExplorerError.posix(errno, url: url)
                break
            }
            if count == 0 { break }
            offset += off_t(count)
            _ = buffer.withUnsafeBytes { writeAll(UnsafeRawBufferPointer(rebasing: $0[0..<count])) }
        }
        if failure == nil { WriterPOSIX.fullSync(output) }
        close(output)
        if let failure {
            unlink(temporary.path)
            throw failure
        }
    }

    // MARK: Integers

    static func syncsafe(_ bytes: ArraySlice<UInt8>) -> Int {
        bytes.reduce(0) { $0 << 7 | Int($1 & 0x7F) }
    }

    static func plain(_ bytes: ArraySlice<UInt8>) -> Int {
        bytes.reduce(0) { $0 << 8 | Int($1) }
    }

    static func encodeSyncsafe(_ value: Int) -> [UInt8] {
        [UInt8((value >> 21) & 0x7F), UInt8((value >> 14) & 0x7F), UInt8((value >> 7) & 0x7F), UInt8(value & 0x7F)]
    }

    /// Reverses unsynchronisation (`FF 00` → `FF`).
    static func removeUnsynchronisation(_ bytes: [UInt8]) -> [UInt8] {
        var result: [UInt8] = []
        result.reserveCapacity(bytes.count)
        var index = 0
        while index < bytes.count {
            result.append(bytes[index])
            if bytes[index] == 0xFF, index + 1 < bytes.count, bytes[index + 1] == 0x00 { index += 1 }
            index += 1
        }
        return result
    }
}
