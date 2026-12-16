import AVFoundation
import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// iTunes-style metadata of M4A (MPEG-4 audio) files through AVFoundation (D-26, PANE-075):
/// title, contributing artists, album, album artist, year, track, genre and composers. The
/// audio is copied with a passthrough export (no re-encoding) into a temporary file that
/// replaces the original; metadata items that are not edited (artwork, encoder data) are kept.
enum AudioMetadataWriter {
    static let fields: Set<PropertyField> = [.title, .artist, .album, .albumArtist, .year, .track, .genre, .composer]

    static func supports(_ type: UTType?) -> Bool {
        guard let type else { return false }
        return type.conforms(to: .mpeg4Audio) && !type.conforms(to: .appleProtectedMPEG4Audio)
    }

    /// The identifier each field is stored under.
    static func identifier(for field: PropertyField) -> AVMetadataIdentifier? {
        switch field {
        case .title: .iTunesMetadataSongName
        case .artist: .iTunesMetadataArtist
        case .album: .iTunesMetadataAlbum
        case .albumArtist: .iTunesMetadataAlbumArtist
        case .year: .iTunesMetadataReleaseDate
        case .track: .iTunesMetadataTrackNumber
        case .genre: .iTunesMetadataUserGenre
        case .composer: .iTunesMetadataComposer
        default: nil
        }
    }

    /// The identifiers of equivalent common items that are replaced along with a field.
    static func equivalents(of field: PropertyField) -> [AVMetadataIdentifier] {
        switch field {
        case .title: [.commonIdentifierTitle, .iTunesMetadataSongName]
        case .artist: [.commonIdentifierArtist, .iTunesMetadataArtist]
        case .album: [.commonIdentifierAlbumName, .iTunesMetadataAlbum]
        case .albumArtist: [.iTunesMetadataAlbumArtist]
        case .year: [.iTunesMetadataReleaseDate, .commonIdentifierCreationDate]
        case .track: [.iTunesMetadataTrackNumber]
        case .genre: [.iTunesMetadataUserGenre, .iTunesMetadataPredefinedGenre, .commonIdentifierType]
        case .composer: [.iTunesMetadataComposer]
        default: []
        }
    }

    static func current(_ fields: Set<PropertyField>, of url: URL) async throws -> [PropertyChange] {
        let asset = AVURLAsset(url: url)
        let items: [AVMetadataItem]
        do {
            items = try await asset.load(.metadata)
        } catch {
            throw ExplorerError(.corrupt, url: url, underlyingDescription: String(describing: error))
        }
        func first(_ field: PropertyField) async -> AVMetadataItem? {
            for identifier in equivalents(of: field) {
                if let item = items.first(where: { $0.identifier == identifier }) { return item }
            }
            return nil
        }
        func text(_ field: PropertyField) async -> String? {
            guard let item = await first(field) else { return nil }
            return try? await item.load(.stringValue)
        }
        var changes: [PropertyChange] = []
        for field in fields.sorted(by: { $0.rawValue < $1.rawValue }) {
            switch field {
            case .title: changes.append(.title(await text(.title)))
            case .artist: changes.append(.artist(splitList(await text(.artist))))
            case .album: changes.append(.album(await text(.album)))
            case .albumArtist: changes.append(.albumArtist(await text(.albumArtist)))
            case .genre: changes.append(.genre(await text(.genre)))
            case .composer: changes.append(.composer(splitList(await text(.composer))))
            case .year:
                let value = await text(.year)
                changes.append(.year(value.flatMap { Int($0.prefix(4)) }))
            case .track:
                var track: TrackNumber?
                if let item = await first(.track) {
                    if let data = try? await item.load(.dataValue), data.count >= 6 {
                        let number = Int(data[data.startIndex + 2]) << 8 | Int(data[data.startIndex + 3])
                        let total = Int(data[data.startIndex + 4]) << 8 | Int(data[data.startIndex + 5])
                        if number > 0 { track = TrackNumber(number: number, total: total > 0 ? total : nil) }
                    } else if let number = try? await item.load(.numberValue), number.intValue > 0 {
                        track = TrackNumber(number: number.intValue)
                    }
                }
                changes.append(.track(track))
            default:
                throw ExplorerError(.unsupported, url: url, itemName: field.rawValue)
            }
        }
        return changes
    }

    /// "A; B" → ["A", "B"] (Windows separates contributing artists with semicolons).
    static func splitList(_ text: String?) -> [String] {
        (text ?? "").split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Exports the audio with the new metadata to `temporary` (passthrough, no re-encoding).
    static func write(_ changes: [PropertyChange], of url: URL, to temporary: URL) async throws {
        let asset = AVURLAsset(url: url)
        let existing: [AVMetadataItem]
        do {
            existing = try await asset.load(.metadata)
        } catch {
            throw ExplorerError(.corrupt, url: url, underlyingDescription: String(describing: error))
        }
        var replaced = Set<AVMetadataIdentifier>()
        var added: [AVMetadataItem] = []
        for change in changes {
            guard let identifier = identifier(for: change.field) else {
                throw ExplorerError(.unsupported, url: url, itemName: change.field.rawValue)
            }
            replaced.formUnion(equivalents(of: change.field))
            if let item = item(for: change, identifier: identifier) { added.append(item) }
        }
        let kept = existing.filter { item in item.identifier.map { !replaced.contains($0) } ?? true }
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
            throw ExplorerError(.unsupported, url: url, underlyingDescription: "no passthrough export session")
        }
        session.metadata = kept + added
        do {
            try await session.export(to: temporary, as: .m4a)
        } catch {
            unlink(temporary.path)
            if error is CancellationError { throw error }
            throw ExplorerError(.writeFailed, url: url, underlyingDescription: String(describing: error))
        }
    }

    /// Exports a copy without metadata items (PANE-129).
    static func writeStripped(_ url: URL, to temporary: URL) async throws {
        let asset = AVURLAsset(url: url)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
            throw ExplorerError(.unsupported, url: url)
        }
        session.metadata = []
        do {
            try await session.export(to: temporary, as: .m4a)
        } catch {
            unlink(temporary.path)
            throw ExplorerError(.writeFailed, url: url, underlyingDescription: String(describing: error))
        }
    }

    private static func item(for change: PropertyChange, identifier: AVMetadataIdentifier) -> AVMetadataItem? {
        func textItem(_ text: String?) -> AVMetadataItem? {
            guard let text, !text.isEmpty else { return nil }
            let item = AVMutableMetadataItem()
            item.identifier = identifier
            item.value = text as NSString
            item.dataType = kCMMetadataBaseDataType_UTF8 as String
            return item
        }
        switch change {
        case .title(let text), .album(let text), .albumArtist(let text), .genre(let text):
            return textItem(text)
        case .artist(let values), .composer(let values):
            return textItem(values.isEmpty ? nil : values.joined(separator: "; "))
        case .year(let year):
            return textItem(year.map { String(format: "%04d", $0) })
        case .track(let track):
            guard let track else { return nil }
            let item = AVMutableMetadataItem()
            item.identifier = identifier
            let number = UInt16(clamping: track.number)
            let total = UInt16(clamping: track.total ?? 0)
            item.value = Data([0, 0, UInt8(number >> 8), UInt8(number & 0xFF), UInt8(total >> 8), UInt8(total & 0xFF), 0, 0]) as NSData
            item.dataType = kCMMetadataBaseDataType_RawData as String
            return item
        default:
            return nil
        }
    }
}
