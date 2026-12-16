@preconcurrency import AVFoundation
import CoreMedia
import ExplorerCore
import Foundation

/// Reads the `AV:` properties of Appendix C (§C.1.11 – §C.1.13) with AVFoundation: duration,
/// codecs, bit and sample rates, channels, frame size and rate, and the common, ID3 and iTunes
/// metadata (title, artists, album, year, track, genre, composer …).
enum MediaMetadataReader {
    static let keys: Set<PropertyKey> = [
        .duration, .bitRate, .sampleRate, .channels, .audioSampleSize, .audioFormat, .frameWidth, .frameHeight, .frameRate,
        .dataRate, .totalBitrate, .videoCompression, .videoOrientation, .codecs, .mediaCreated, .dimensions, .width, .height,
        .title, .artist, .albumArtist, .album, .year, .track, .genre, .composer, .conductors, .copyright, .encodedBy, .publisher,
        .authorURL, .mood, .beatsPerMinute, .initialKey, .partOfSet, .partOfCompilation, .isProtected, .groupDescription,
        .subtitle, .dateReleased, .lyrics, .parentalRating, .language, .comments, .director, .rating, .latitude, .longitude,
    ]

    /// Reads the media properties of an audio or video file (async AVFoundation loading).
    static func read(_ url: URL) async -> [PropertyKey: PropertyValue] {
        // No asset options: an options dictionary made the loads fail on macOS 27 (INSIGHTS).
        let asset = AVURLAsset(url: url)
        var result: [PropertyKey: PropertyValue] = [:]
        guard let isPlayable = try? await asset.load(.isReadable), isPlayable else { return result }
        if let duration = try? await asset.load(.duration), duration.isNumeric, duration.seconds.isFinite, duration.seconds > 0 {
            result[.duration] = .duration(duration.seconds)
        }
        if let protected = try? await asset.load(.hasProtectedContent) { result[.isProtected] = .bool(protected) }
        var codecs: [String] = []
        var totalRate: Double = 0
        if let audioTracks = try? await asset.loadTracks(withMediaType: .audio), let track = audioTracks.first {
            if let rate = try? await track.load(.estimatedDataRate), rate > 0 {
                result[.bitRate] = .integer(Int64(rate.rounded()))
            }
            for audio in audioTracks {
                if let rate = try? await audio.load(.estimatedDataRate), rate > 0 { totalRate += Double(rate) }
            }
            if let descriptions = try? await track.load(.formatDescriptions), let description = descriptions.first,
               let basic = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee {
                if basic.mSampleRate > 0 { result[.sampleRate] = .integer(Int64(basic.mSampleRate.rounded())) }
                if basic.mChannelsPerFrame > 0 { result[.channels] = .integer(Int64(basic.mChannelsPerFrame)) }
                if basic.mBitsPerChannel > 0 { result[.audioSampleSize] = .integer(Int64(basic.mBitsPerChannel)) }
                let name = audioFormatName(basic.mFormatID)
                result[.audioFormat] = .string(name)
                codecs.append(name)
            }
        }
        if let videoTracks = try? await asset.loadTracks(withMediaType: .video), let track = videoTracks.first {
            if let size = try? await track.load(.naturalSize), let transform = try? await track.load(.preferredTransform) {
                let rect = CGRect(origin: .zero, size: size).applying(transform)
                let width = Int(abs(rect.width).rounded())
                let height = Int(abs(rect.height).rounded())
                if width > 0, height > 0 {
                    result[.frameWidth] = .integer(Int64(width))
                    result[.frameHeight] = .integer(Int64(height))
                    result[.dimensions] = .dimensions(width: width, height: height)
                    result[.width] = .integer(Int64(width))
                    result[.height] = .integer(Int64(height))
                }
                result[.videoOrientation] = .string(videoOrientationID(transform))
            }
            if let frameRate = try? await track.load(.nominalFrameRate), frameRate > 0 {
                result[.frameRate] = .number((Double(frameRate) * 100).rounded() / 100)
            }
            if let rate = try? await track.load(.estimatedDataRate), rate > 0 {
                result[.dataRate] = .integer(Int64(rate.rounded()))
                totalRate += Double(rate)
            }
            if let descriptions = try? await track.load(.formatDescriptions), let description = descriptions.first {
                let name = videoCodecName(CMFormatDescriptionGetMediaSubType(description))
                result[.videoCompression] = .string(name)
                codecs.insert(name, at: 0)
            }
        }
        if totalRate > 0 { result[.totalBitrate] = .integer(Int64(totalRate.rounded())) }
        if !codecs.isEmpty { result[.codecs] = .strings(codecs) }
        if let creation = try? await asset.load(.creationDate), let date = try? await creation.load(.dateValue) {
            result[.mediaCreated] = .date(date)
        }
        var items: [AVMetadataItem] = []
        if let common = try? await asset.load(.commonMetadata) { items += common }
        if let formats = try? await asset.load(.availableMetadataFormats) {
            for format in formats {
                if let formatItems = try? await asset.loadMetadata(for: format) { items += formatItems }
            }
        }
        var entries: [MetadataEntry] = []
        for item in items {
            let identifier = item.identifier?.rawValue ?? ""
            let commonKey = item.commonKey?.rawValue
            let string = try? await item.load(.stringValue)
            let number = try? await item.load(.numberValue)
            let date = try? await item.load(.dateValue)
            let data = try? await item.load(.dataValue)
            entries.append(MetadataEntry(identifier: identifier, commonKey: commonKey, string: string, number: number?.doubleValue, date: date, data: data))
        }
        for (key, value) in values(of: entries) where result[key] == nil {
            result[key] = value
        }
        return result
    }

    /// One metadata item copied out of AVFoundation (Sendable, testable).
    struct MetadataEntry: Sendable, Hashable {
        var identifier: String
        var commonKey: String?
        var string: String?
        var number: Double?
        var date: Date?
        var data: Data?
    }

    /// The identifiers of each property, in precedence order (common key, ID3, iTunes, QuickTime).
    static let identifierTable: [(PropertyKey, [String])] = [
        (.title, ["common/title", "id3/TIT2", "itsk/%A9nam", "uiso/nam", "mdta/com.apple.quicktime.title"]),
        (.artist, ["common/artist", "id3/TPE1", "itsk/%A9ART", "mdta/com.apple.quicktime.artist"]),
        (.albumArtist, ["id3/TPE2", "itsk/aART"]),
        (.album, ["common/albumName", "id3/TALB", "itsk/%A9alb", "mdta/com.apple.quicktime.album"]),
        (.year, ["id3/TDRC", "id3/TYER", "itsk/%A9day", "mdta/com.apple.quicktime.year"]),
        (.track, ["id3/TRCK", "itsk/trkn"]),
        (.genre, ["id3/TCON", "itsk/%A9gen", "itsk/gnre", "mdta/com.apple.quicktime.genre"]),
        (.composer, ["id3/TCOM", "itsk/%A9wrt", "mdta/com.apple.quicktime.composer"]),
        (.conductors, ["id3/TPE3"]),
        (.copyright, ["common/copyrights", "id3/TCOP", "itsk/cprt", "mdta/com.apple.quicktime.copyright"]),
        (.encodedBy, ["id3/TENC", "itsk/%A9too", "mdta/com.apple.quicktime.software"]),
        (.publisher, ["common/publisher", "id3/TPUB", "mdta/com.apple.quicktime.publisher"]),
        (.authorURL, ["id3/WOAR"]),
        (.mood, ["id3/TMOO"]),
        (.beatsPerMinute, ["id3/TBPM", "itsk/tmpo"]),
        (.initialKey, ["id3/TKEY"]),
        (.partOfSet, ["id3/TPOS", "itsk/disk"]),
        (.partOfCompilation, ["id3/TCMP", "itsk/cpil"]),
        (.groupDescription, ["id3/TIT1", "itsk/%A9grp"]),
        (.subtitle, ["id3/TIT3"]),
        (.dateReleased, ["id3/TDRL", "itsk/%A9day"]),
        (.lyrics, ["id3/USLT", "itsk/%A9lyr"]),
        (.language, ["common/language", "id3/TLAN"]),
        (.comments, ["id3/COMM", "itsk/%A9cmt", "mdta/com.apple.quicktime.comment"]),
        (.director, ["itsk/%A9dir", "mdta/com.apple.quicktime.director", "udta/%A9dir"]),
        (.rating, ["id3/POPM"]),
        (.parentalRating, ["itlk/com.apple.iTunes.iTunEXTC", "iTunEXTC"]),
    ]

    /// Converts metadata entries into catalog values (pure).
    static func values(of entries: [MetadataEntry]) -> [PropertyKey: PropertyValue] {
        var result: [PropertyKey: PropertyValue] = [:]
        func matching(_ identifiers: [String]) -> [MetadataEntry] {
            identifiers.flatMap { identifier in
                entries.filter { entry in
                    entry.identifier == identifier || (identifier.hasPrefix("common/") && entry.commonKey == String(identifier.dropFirst(7)))
                        || (!identifier.contains("/") && entry.identifier.contains(identifier))
                }
            }
        }
        for (key, identifiers) in identifierTable {
            let candidates = matching(identifiers)
            guard !candidates.isEmpty else { continue }
            if let value = value(for: key, from: candidates) { result[key] = value }
        }
        // Location of videos: ISO 6709 ("+48.8577+002.2950+035.000/").
        if let location = entries.first(where: { $0.identifier == "mdta/com.apple.quicktime.location.ISO6709" || $0.commonKey == "location" })?.string,
           let coordinates = iso6709(location) {
            result[.latitude] = .number(coordinates.latitude)
            result[.longitude] = .number(coordinates.longitude)
        }
        return result
    }

    static func value(for key: PropertyKey, from candidates: [MetadataEntry]) -> PropertyValue? {
        let strings = candidates.compactMap { $0.string?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        switch key {
        case .artist, .albumArtist, .composer, .conductors, .director:
            var list: [String] = []
            for string in strings {
                for part in OfficeDocumentReader.splitList(string, separators: ["/", ";"]) where !list.contains(part) { list.append(part) }
            }
            return list.isEmpty ? nil : .strings(list)
        case .genre:
            var list: [String] = []
            for candidate in candidates {
                if let string = candidate.string, !string.isEmpty {
                    for part in OfficeDocumentReader.splitList(string, separators: ["/", ";"]) {
                        let name = id3GenreName(part)
                        if !list.contains(name) { list.append(name) }
                    }
                } else if let number = candidate.number ?? candidate.data.flatMap(bigEndianInteger).map(Double.init), number > 0 {
                    // iTunes `gnre` stores the ID3v1 index plus one.
                    let name = id3GenreName("(\(Int(number) - 1))")
                    if !list.contains(name) { list.append(name) }
                }
            }
            return list.isEmpty ? nil : .strings(list)
        case .year:
            for string in strings {
                if let year = Int(string.prefix(4)), year > 0 { return .integer(Int64(year)) }
            }
            return candidates.compactMap(\.date).first.map { .integer(Int64(Calendar(identifier: .gregorian).component(.year, from: $0))) }
        case .track, .partOfSet:
            for candidate in candidates {
                if let string = candidate.string, let first = string.split(separator: "/").first.flatMap({ Int($0.trimmingCharacters(in: .whitespaces)) }) {
                    return key == .track ? .integer(Int64(first)) : .string(string)
                }
                if let data = candidate.data, data.count >= 4 {
                    // iTunes `trkn`/`disk`: 0x0000, number (UInt16 BE), total (UInt16 BE).
                    let bytes = [UInt8](data)
                    let number = Int(bytes[2]) << 8 | Int(bytes[3])
                    let total = bytes.count >= 6 ? Int(bytes[4]) << 8 | Int(bytes[5]) : 0
                    guard number > 0 else { continue }
                    if key == .track { return .integer(Int64(number)) }
                    return .string(total > 0 ? "\(number)/\(total)" : "\(number)")
                }
                if let number = candidate.number, number > 0 {
                    return key == .track ? .integer(Int64(number)) : .string(String(Int(number)))
                }
            }
            return nil
        case .beatsPerMinute:
            if let number = candidates.compactMap(\.number).first { return .integer(Int64(number.rounded())) }
            return strings.compactMap { Double($0) }.first.map { .integer(Int64($0.rounded())) }
        case .partOfCompilation:
            if let number = candidates.compactMap(\.number).first { return .bool(number != 0) }
            if let data = candidates.compactMap(\.data).first, let byte = data.first { return .bool(byte != 0) }
            return strings.first.flatMap(OfficeDocumentReader.bool).map(PropertyValue.bool)
        case .dateReleased:
            if let date = candidates.compactMap(\.date).first { return .date(date) }
            return strings.compactMap(ImageMetadataReader.iso8601Date).first.map(PropertyValue.date)
        case .language:
            return strings.isEmpty ? nil : .strings(strings)
        case .rating:
            // ID3 POPM: e-mail, NUL, rating byte, play counter (C.1.5 mapping).
            for data in candidates.compactMap(\.data) {
                guard let terminator = data.firstIndex(of: 0), data.index(after: terminator) < data.endIndex else { continue }
                return .rating(popmStars(Int(data[data.index(after: terminator)])))
            }
            if let number = candidates.compactMap(\.number).first { return .rating(popmStars(Int(number))) }
            return nil
        case .parentalRating:
            for string in strings {
                let parts = string.split(separator: "|", omittingEmptySubsequences: false)
                if parts.count >= 2, !parts[1].isEmpty { return .string(String(parts[1])) }
                return .string(string)
            }
            return nil
        default:
            return strings.first.map(PropertyValue.string)
        }
    }

    /// POPM rating byte → stars: 1–31 → 1, 32–95 → 2, 96–159 → 3, 160–223 → 4, 224–255 → 5.
    static func popmStars(_ value: Int) -> Int {
        switch value {
        case ...0: 0
        case 1...31: 1
        case 32...95: 2
        case 96...159: 3
        case 160...223: 4
        default: 5
        }
    }

    static func bigEndianInteger(_ data: Data) -> Int? {
        guard !data.isEmpty, data.count <= 8 else { return nil }
        return data.reduce(0) { $0 << 8 | Int($1) }
    }

    /// The ID3v1 genre table (indices 0–79), used for numeric `TCON` values like "(17)".
    static let id3Genres = [
        "Blues", "Classic Rock", "Country", "Dance", "Disco", "Funk", "Grunge", "Hip-Hop", "Jazz", "Metal", "New Age", "Oldies",
        "Other", "Pop", "R&B", "Rap", "Reggae", "Rock", "Techno", "Industrial", "Alternative", "Ska", "Death Metal", "Pranks",
        "Soundtrack", "Euro-Techno", "Ambient", "Trip-Hop", "Vocal", "Jazz+Funk", "Fusion", "Trance", "Classical", "Instrumental",
        "Acid", "House", "Game", "Sound Clip", "Gospel", "Noise", "AlternRock", "Bass", "Soul", "Punk", "Space", "Meditative",
        "Instrumental Pop", "Instrumental Rock", "Ethnic", "Gothic", "Darkwave", "Techno-Industrial", "Electronic", "Pop-Folk",
        "Eurodance", "Dream", "Southern Rock", "Comedy", "Cult", "Gangsta", "Top 40", "Christian Rap", "Pop/Funk", "Jungle",
        "Native American", "Cabaret", "New Wave", "Psychadelic", "Rave", "Showtunes", "Trailer", "Lo-Fi", "Tribal", "Acid Punk",
        "Acid Jazz", "Polka", "Retro", "Musical", "Rock & Roll", "Hard Rock",
    ]

    /// "(17)" or "17" → "Rock"; other texts are returned unchanged.
    static func id3GenreName(_ value: String) -> String {
        var text = value.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("("), let close = text.firstIndex(of: ")") {
            let number = text[text.index(after: text.startIndex)..<close]
            let rest = text[text.index(after: close)...].trimmingCharacters(in: .whitespaces)
            if !rest.isEmpty { return rest }
            text = String(number)
        }
        if let index = Int(text), id3Genres.indices.contains(index) { return id3Genres[index] }
        return value.trimmingCharacters(in: .whitespaces)
    }

    static func iso6709(_ text: String) -> (latitude: Double, longitude: Double)? {
        let pattern = #"^([+-]\d+(?:\.\d+)?)([+-]\d+(?:\.\d+)?)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let latitudeRange = Range(match.range(at: 1), in: text), let longitudeRange = Range(match.range(at: 2), in: text),
              let latitude = Double(text[latitudeRange]), let longitude = Double(text[longitudeRange]) else { return nil }
        return (latitude, longitude)
    }

    static func fourCC(_ code: FourCharCode) -> String {
        let bytes = [UInt8((code >> 24) & 0xFF), UInt8((code >> 16) & 0xFF), UInt8((code >> 8) & 0xFF), UInt8(code & 0xFF)]
        return String(decoding: bytes, as: UTF8.self)
    }

    static func audioFormatName(_ format: AudioFormatID) -> String {
        switch fourCC(format) {
        case "aac ": "AAC"
        case "aach": "HE-AAC"
        case "aacp": "HE-AAC v2"
        case ".mp3": "MP3"
        case "alac": "ALAC"
        case "flac": "FLAC"
        case "lpcm": "PCM"
        case "opus": "Opus"
        case "ac-3": "AC-3"
        case "ec-3": "E-AC-3"
        case "ima4": "IMA 4:1"
        case "ulaw": "µ-law"
        case "alaw": "A-law"
        case let other: other.trimmingCharacters(in: .whitespaces).uppercased()
        }
    }

    static func videoCodecName(_ subtype: FourCharCode) -> String {
        switch fourCC(subtype) {
        case "avc1", "avc3": "H.264"
        case "hvc1", "hev1": "HEVC"
        case "apcn": "ProRes 422"
        case "apch": "ProRes 422 HQ"
        case "apcs": "ProRes 422 LT"
        case "apco": "ProRes 422 Proxy"
        case "ap4h": "ProRes 4444"
        case "ap4x": "ProRes 4444 XQ"
        case "av01": "AV1"
        case "mp4v": "MPEG-4"
        case "jpeg": "Motion JPEG"
        case "vp09": "VP9"
        case "mp2v": "MPEG-2"
        case let other: other.trimmingCharacters(in: .whitespaces)
        }
    }

    /// The rotation of a track transform (0°, 90°, 180°, 270°).
    static func videoOrientationID(_ transform: CGAffineTransform) -> String {
        let degrees = (atan2(Double(transform.b), Double(transform.a)) * 180 / .pi).rounded()
        switch (Int(degrees) + 360) % 360 {
        case 90: return "rotate90"
        case 180: return "rotate180"
        case 270: return "rotate270"
        default: return "rotate0"
        }
    }
}
