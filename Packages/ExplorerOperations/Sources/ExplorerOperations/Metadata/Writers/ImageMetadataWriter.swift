import CoreGraphics
import ExplorerCore
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Embedded image metadata through ImageIO (D-26, PANE-075, PANE-129, DEV-145): title, authors,
/// keywords and rating in XMP (with IPTC), the rating also as `MicrosoftPhoto:Rating`, the EXIF
/// date taken, GPS, camera maker/model/serial and the orientation.
///
/// Every write uses `CGImageDestinationCopyImageSource`, which rewrites only the metadata: the
/// compressed image data of JPEG, HEIC and TIFF stays byte-identical (lossless), PNG pixels are
/// untouched. The result goes to a temporary file that replaces the original.
enum ImageMetadataWriter {
    /// The image types whose metadata ImageIO rewrites without re-encoding.
    static let supportedTypes: [UTType] = [.jpeg, .png, .tiff, .heic, .heif]

    static let fields: Set<PropertyField> = [
        .title, .authors, .keywords, .rating, .dateTaken, .location, .orientation, .cameraMaker, .cameraModel, .cameraSerialNumber,
    ]

    static let microsoftPhotoNamespace = "http://ns.microsoft.com/photo/1.0/"
    static let microsoftPhotoPrefix = "MicrosoftPhoto"

    /// Whether ImageIO can rewrite the metadata of `url`.
    static func supports(_ type: UTType?) -> Bool {
        guard let type else { return false }
        return supportedTypes.contains { type.conforms(to: $0) }
    }

    // MARK: Reading

    private static func source(_ url: URL) throws(ExplorerError) -> CGImageSource {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0 else {
            throw ExplorerError(.corrupt, url: url)
        }
        return source
    }

    /// The current values of `fields` as the changes that restore them.
    static func current(_ fields: Set<PropertyField>, of url: URL) throws(ExplorerError) -> [PropertyChange] {
        let source = try source(url)
        let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil)
        let properties = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let gps = properties[kCGImagePropertyGPSDictionary] as? [CFString: Any]
        func tagValue(_ path: String) -> Any? {
            guard let metadata, let tag = CGImageMetadataCopyTagWithPath(metadata, nil, path as CFString) else { return nil }
            return CGImageMetadataTagCopyValue(tag)
        }
        func text(_ path: String) -> String? {
            let value = tagValue(path)
            if let string = value as? String { return string }
            if let array = value as? [Any] {
                // Alternative text: the x-default entry is the first.
                for element in array {
                    if let tag = element as? String { return tag }
                    if CFGetTypeID(element as CFTypeRef) == CGImageMetadataTagGetTypeID() {
                        let tag = element as! CGImageMetadataTag
                        if let string = CGImageMetadataTagCopyValue(tag) as? String { return string }
                    }
                }
            }
            return nil
        }
        func list(_ path: String) -> [String] {
            guard let array = tagValue(path) as? [Any] else { return text(path).map { [$0] } ?? [] }
            return array.compactMap { element in
                if let string = element as? String { return string }
                if CFGetTypeID(element as CFTypeRef) == CGImageMetadataTagGetTypeID() {
                    let tag = element as! CGImageMetadataTag
                    return CGImageMetadataTagCopyValue(tag) as? String
                }
                return nil
            }
        }
        var changes: [PropertyChange] = []
        for field in fields.sorted(by: { $0.rawValue < $1.rawValue }) {
            switch field {
            case .title: changes.append(.title(text("dc:title")))
            case .authors: changes.append(.authors(list("dc:creator")))
            case .keywords:
                var keywords = list("dc:subject")
                if keywords.isEmpty, let iptc = properties[kCGImagePropertyIPTCDictionary] as? [CFString: Any] {
                    keywords = iptc[kCGImagePropertyIPTCKeywords] as? [String] ?? []
                }
                changes.append(.keywords(keywords))
            case .rating:
                let value = tagValue("xmp:Rating")
                let stars = (value as? NSNumber)?.intValue ?? (value as? String).flatMap { Int($0) }
                changes.append(.rating(stars.flatMap { $0 > 0 ? min($0, 5) : nil }))
            case .dateTaken:
                changes.append(.dateTaken((exif[kCGImagePropertyExifDateTimeOriginal] as? String).flatMap {
                    exifDate($0, offset: exif[kCGImagePropertyExifOffsetTimeOriginal] as? String)
                }))
            case .location:
                changes.append(.location(gps.flatMap(location(from:))))
            case .orientation:
                changes.append(.orientation((properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1))
            case .cameraMaker: changes.append(.cameraMaker(tiff[kCGImagePropertyTIFFMake] as? String))
            case .cameraModel: changes.append(.cameraModel(tiff[kCGImagePropertyTIFFModel] as? String))
            case .cameraSerialNumber: changes.append(.cameraSerialNumber(exif[kCGImagePropertyExifBodySerialNumber] as? String))
            default: throw ExplorerError(.unsupported, url: url, itemName: field.rawValue)
            }
        }
        return changes
    }

    // MARK: Writing

    /// Writes the changes into `temporary` (a new file), leaving `url` untouched.
    static func write(_ changes: [PropertyChange], of url: URL, to temporary: URL) throws(ExplorerError) {
        let source = try source(url)
        guard let type = CGImageSourceGetType(source) else { throw ExplorerError(.unsupported, url: url) }
        let orientation = changes.compactMap { change -> Int? in
            if case .orientation(let value) = change { return value }
            return nil
        }.last
        let metadataChanges = changes.filter { $0.field != .orientation }
        var removesLocation = false
        let metadata: CGMutableImageMetadata
        if let existing = CGImageSourceCopyMetadataAtIndex(source, 0, nil), let copy = CGImageMetadataCreateMutableCopy(existing) {
            metadata = copy
        } else {
            metadata = CGImageMetadataCreateMutable()
        }
        // Windows reads MicrosoftPhoto:Rating from JPEG and TIFF; other containers keep plain XMP.
        let writesMicrosoftRating = UTType(type as String).map { $0.conforms(to: .jpeg) || $0.conforms(to: .tiff) } ?? false
        if writesMicrosoftRating {
            CGImageMetadataRegisterNamespaceForPrefix(metadata, microsoftPhotoNamespace as CFString, microsoftPhotoPrefix as CFString, nil)
        }
        for change in metadataChanges {
            switch change {
            case .title(let title):
                setAlternateText(metadata, path: "dc:title", name: "title", value: title)
            case .authors(let authors):
                setArray(metadata, path: "dc:creator", name: "creator", type: .arrayOrdered, values: authors)
            case .keywords(let keywords):
                setArray(metadata, path: "dc:subject", name: "subject", type: .arrayUnordered, values: keywords)
                if keywords.isEmpty {
                    CGImageMetadataRemoveTagWithPath(metadata, nil, "Iptc4xmpCore:Keywords" as CFString)
                    CGImageMetadataRemoveTagWithPath(metadata, nil, "photoshop:Keywords" as CFString)
                }
            case .rating(let stars):
                if let stars, stars > 0 {
                    CGImageMetadataSetValueWithPath(metadata, nil, "xmp:Rating" as CFString, NSNumber(value: min(stars, 5)))
                    if writesMicrosoftRating {
                        CGImageMetadataSetValueWithPath(metadata, nil, "MicrosoftPhoto:Rating" as CFString, NSNumber(value: microsoftRating(stars)))
                    }
                } else {
                    CGImageMetadataRemoveTagWithPath(metadata, nil, "xmp:Rating" as CFString)
                    if writesMicrosoftRating { CGImageMetadataRemoveTagWithPath(metadata, nil, "MicrosoftPhoto:Rating" as CFString) }
                }
            case .dateTaken(let date):
                if let date {
                    let (text, offset) = exifDateText(date)
                    CGImageMetadataSetValueMatchingImageProperty(metadata, kCGImagePropertyExifDictionary, kCGImagePropertyExifDateTimeOriginal, text as CFString)
                    CGImageMetadataSetValueMatchingImageProperty(metadata, kCGImagePropertyExifDictionary, kCGImagePropertyExifOffsetTimeOriginal, offset as CFString)
                } else {
                    for path in ["exif:DateTimeOriginal", "exifEX:OffsetTimeOriginal", "exif:OffsetTimeOriginal", "photoshop:DateCreated"] {
                        CGImageMetadataRemoveTagWithPath(metadata, nil, path as CFString)
                    }
                }
            case .location(let location):
                if let location {
                    setLocation(metadata, location)
                } else {
                    removesLocation = true
                }
            case .cameraMaker(let value):
                setProperty(metadata, dictionary: kCGImagePropertyTIFFDictionary, key: kCGImagePropertyTIFFMake, path: "tiff:Make", value: value)
            case .cameraModel(let value):
                setProperty(metadata, dictionary: kCGImagePropertyTIFFDictionary, key: kCGImagePropertyTIFFModel, path: "tiff:Model", value: value)
            case .cameraSerialNumber(let value):
                setProperty(metadata, dictionary: kCGImagePropertyExifDictionary, key: kCGImagePropertyExifBodySerialNumber,
                            path: "exifEX:BodySerialNumber", value: value)
            default:
                throw ExplorerError(.unsupported, url: url, itemName: change.field.rawValue)
            }
        }
        var intermediate: URL?
        if !metadataChanges.isEmpty {
            let target = orientation == nil ? temporary : temporary.appendingPathExtension("step")
            try copy(source, type: type, to: target, options: [
                kCGImageDestinationMetadata: metadata, kCGImageDestinationMergeMetadata: false,
                kCGImageMetadataShouldExcludeGPS: removesLocation,
            ], url: url)
            // ImageIO's metadata-only copy does not add an XMP packet to a PNG that has none.
            // PNG is lossless, so re-encoding the decoded pixels with the new metadata keeps
            // every pixel value; lossy formats never take this path.
            if isLossless(type), !written(metadataChanges, in: target) {
                unlink(target.path)
                if removesLocation { removeGPSTags(metadata) }
                try reencode(source, type: type, metadata: metadata, to: target, url: url)
            }
            intermediate = orientation == nil ? nil : target
        }
        if let orientation {
            // The orientation cannot be combined with a metadata rewrite in one pass.
            let input = try intermediate.map { url throws(ExplorerError) in try Self.source(url) } ?? source
            defer { if let intermediate { unlink(intermediate.path) } }
            try copy(input, type: type, to: temporary, options: [kCGImageDestinationOrientation: orientation, kCGImageDestinationMergeMetadata: true], url: url)
        }
        // ImageIO does not rewrite every block of every container: check that the new file says
        // what was asked, otherwise the format is not writable for these properties.
        let written = try current(Set(changes.map(\.field)), of: temporary)
        for change in changes where !(written.contains { Self.matches(change, $0) }) {
            unlink(temporary.path)
            throw ExplorerError(.unsupported, url: url, itemName: FileNameCodec.displayName(of: url),
                                underlyingDescription: "ImageIO did not write \(change.field.rawValue)")
        }
    }

    /// Whether `target` reads back every change.
    private static func written(_ changes: [PropertyChange], in target: URL) -> Bool {
        guard let read = try? current(Set(changes.map(\.field)), of: target) else { return false }
        return changes.allSatisfy { change in read.contains { matches(change, $0) } }
    }

    /// Containers whose image data survives decoding and re-encoding unchanged.
    private static func isLossless(_ type: CFString) -> Bool {
        UTType(type as String)?.conforms(to: .png) ?? false
    }

    /// Writes the decoded image with `metadata` into `target` (lossless containers only).
    private static func reencode(_ source: CGImageSource, type: CFString, metadata: CGImageMetadata, to target: URL, url: URL) throws(ExplorerError) {
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary),
              let destination = CGImageDestinationCreateWithURL(target as CFURL, type, 1, nil) else {
            throw ExplorerError(.corrupt, url: url)
        }
        CGImageDestinationAddImageAndMetadata(destination, image, metadata, nil)
        guard CGImageDestinationFinalize(destination) else {
            unlink(target.path)
            throw ExplorerError(.writeFailed, url: url, domain: "ImageIO")
        }
    }

    /// Removes the EXIF GPS tags of an XMP tree.
    private static func removeGPSTags(_ metadata: CGMutableImageMetadata) {
        guard let tags = CGImageMetadataCopyTags(metadata) as? [CGImageMetadataTag] else { return }
        for tag in tags {
            guard let prefix = CGImageMetadataTagCopyPrefix(tag) as String?, let name = CGImageMetadataTagCopyName(tag) as String?,
                  prefix == "exif", name.hasPrefix("GPS") else { continue }
            CGImageMetadataRemoveTagWithPath(metadata, nil, "\(prefix):\(name)" as CFString)
        }
    }

    /// Whether a value read back matches the requested change (dates within a second, positions
    /// within 10⁻⁴ degrees, empty lists and removed values alike).
    static func matches(_ expected: PropertyChange, _ actual: PropertyChange) -> Bool {
        guard expected.field == actual.field else { return false }
        switch (expected, actual) {
        case (.dateTaken(let lhs), .dateTaken(let rhs)):
            switch (lhs, rhs) {
            case (nil, nil): return true
            case (let lhs?, let rhs?): return abs(lhs.timeIntervalSince(rhs)) < 1
            default: return false
            }
        case (.location(let lhs), .location(let rhs)):
            switch (lhs, rhs) {
            case (nil, nil): return true
            case (let lhs?, let rhs?):
                return abs(lhs.latitude - rhs.latitude) < 1e-4 && abs(lhs.longitude - rhs.longitude) < 1e-4
            default: return false
            }
        case (.title(let lhs), .title(let rhs)), (.cameraMaker(let lhs), .cameraMaker(let rhs)), (.cameraModel(let lhs), .cameraModel(let rhs)),
             (.cameraSerialNumber(let lhs), .cameraSerialNumber(let rhs)):
            return (lhs ?? "").isEmpty ? (rhs ?? "").isEmpty : lhs == rhs
        case (.rating(let lhs), .rating(let rhs)):
            return (lhs ?? 0) == (rhs ?? 0)
        case (.keywords(let lhs), .keywords(let rhs)), (.authors(let lhs), .authors(let rhs)):
            return Set(lhs.filter { !$0.isEmpty }) == Set(rhs)
        default:
            return expected == actual
        }
    }

    /// Writes a copy with every removable property removed (PANE-129 "Create a copy with all
    /// possible properties removed"): EXIF, TIFF, IPTC, GPS and XMP go, the image data stays.
    static func writeStripped(_ url: URL, to temporary: URL) throws(ExplorerError) {
        let source = try source(url)
        guard let type = CGImageSourceGetType(source) else { throw ExplorerError(.unsupported, url: url) }
        try copy(source, type: type, to: temporary, options: [
            kCGImageDestinationMetadata: CGImageMetadataCreateMutable(), kCGImageDestinationMergeMetadata: false,
            kCGImageMetadataShouldExcludeGPS: true, kCGImageMetadataShouldExcludeXMP: true,
        ], url: url)
    }

    private static func copy(_ source: CGImageSource, type: CFString, to target: URL, options: [CFString: Any], url: URL) throws(ExplorerError) {
        guard let destination = CGImageDestinationCreateWithURL(target as CFURL, type, 1, nil) else {
            throw ExplorerError(.unsupported, url: url)
        }
        var error: Unmanaged<CFError>?
        guard CGImageDestinationCopyImageSource(destination, source, options as CFDictionary, &error) else {
            unlink(target.path)
            let description = error.map { String(describing: $0.takeRetainedValue()) }
            throw ExplorerError(.unsupported, url: url, domain: "ImageIO", underlyingDescription: description)
        }
    }

    // MARK: Tag helpers

    private static func setAlternateText(_ metadata: CGMutableImageMetadata, path: String, name: String, value: String?) {
        guard let value, !value.isEmpty else {
            CGImageMetadataRemoveTagWithPath(metadata, nil, path as CFString)
            return
        }
        // A string on the path of an alternate-text tag becomes its x-default entry (a tag built
        // from a language dictionary stays empty).
        CGImageMetadataSetValueWithPath(metadata, nil, path as CFString, value as CFString)
    }

    private static func setArray(_ metadata: CGMutableImageMetadata, path: String, name: String, type: CGImageMetadataType, values: [String]) {
        let cleaned = values.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !cleaned.isEmpty else {
            CGImageMetadataRemoveTagWithPath(metadata, nil, path as CFString)
            return
        }
        if let tag = CGImageMetadataTagCreate(kCGImageMetadataNamespaceDublinCore, kCGImageMetadataPrefixDublinCore, name as CFString,
                                              type, cleaned as CFArray) {
            CGImageMetadataSetTagWithPath(metadata, nil, path as CFString, tag)
        }
    }

    private static func setProperty(_ metadata: CGMutableImageMetadata, dictionary: CFString, key: CFString, path: String, value: String?) {
        if let value, !value.isEmpty {
            CGImageMetadataSetValueMatchingImageProperty(metadata, dictionary, key, value as CFString)
        } else {
            CGImageMetadataRemoveTagWithPath(metadata, nil, path as CFString)
            if path.hasPrefix("exifEX:") {
                CGImageMetadataRemoveTagWithPath(metadata, nil, ("exif:" + path.dropFirst("exifEX:".count)) as CFString)
            }
        }
    }

    private static func setLocation(_ metadata: CGMutableImageMetadata, _ location: GPSLocation) {
        let dictionary = kCGImagePropertyGPSDictionary
        CGImageMetadataSetValueMatchingImageProperty(metadata, dictionary, kCGImagePropertyGPSLatitude, NSNumber(value: abs(location.latitude)))
        CGImageMetadataSetValueMatchingImageProperty(metadata, dictionary, kCGImagePropertyGPSLatitudeRef, (location.latitude < 0 ? "S" : "N") as CFString)
        CGImageMetadataSetValueMatchingImageProperty(metadata, dictionary, kCGImagePropertyGPSLongitude, NSNumber(value: abs(location.longitude)))
        CGImageMetadataSetValueMatchingImageProperty(metadata, dictionary, kCGImagePropertyGPSLongitudeRef, (location.longitude < 0 ? "W" : "E") as CFString)
        if let altitude = location.altitude {
            CGImageMetadataSetValueMatchingImageProperty(metadata, dictionary, kCGImagePropertyGPSAltitude, NSNumber(value: abs(altitude)))
            CGImageMetadataSetValueMatchingImageProperty(metadata, dictionary, kCGImagePropertyGPSAltitudeRef, NSNumber(value: altitude < 0 ? 1 : 0))
        }
    }

    /// The location of an EXIF GPS dictionary.
    static func location(from gps: [CFString: Any]) -> GPSLocation? {
        func number(_ key: CFString) -> Double? {
            if let value = gps[key] as? NSNumber { return value.doubleValue }
            if let value = gps[key] as? String { return Double(value) }
            return nil
        }
        guard var latitude = number(kCGImagePropertyGPSLatitude), var longitude = number(kCGImagePropertyGPSLongitude) else { return nil }
        if (gps[kCGImagePropertyGPSLatitudeRef] as? String)?.uppercased() == "S" { latitude = -latitude }
        if (gps[kCGImagePropertyGPSLongitudeRef] as? String)?.uppercased() == "W" { longitude = -longitude }
        var altitude = number(kCGImagePropertyGPSAltitude)
        if let value = altitude, (gps[kCGImagePropertyGPSAltitudeRef] as? NSNumber)?.intValue == 1 { altitude = -value }
        return GPSLocation(latitude: latitude, longitude: longitude, altitude: altitude)
    }

    /// Windows' `MicrosoftPhoto:Rating` percent value of a star rating (1 → 1, 2 → 25, 3 → 50, 4 → 75, 5 → 99).
    static func microsoftRating(_ stars: Int) -> Int {
        switch stars {
        case ...0: 0
        case 1: 1
        case 2: 25
        case 3: 50
        case 4: 75
        default: 99
        }
    }

    // MARK: EXIF dates

    /// "yyyy:MM:dd HH:mm:ss" plus the offset "+02:00" of the local time zone (EXIF 2.31).
    static func exifDateText(_ date: Date, timeZone: TimeZone = .current) -> (String, String) {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        let seconds = timeZone.secondsFromGMT(for: date)
        let sign = seconds < 0 ? "-" : "+"
        let offset = String(format: "%@%02d:%02d", sign, abs(seconds) / 3_600, abs(seconds) % 3_600 / 60)
        return (formatter.string(from: date), offset)
    }

    /// Parses an EXIF date; without an offset the local time zone applies (EXIF has none).
    static func exifDate(_ text: String, offset: String?) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        if let offset, let zone = timeZone(fromOffset: offset) {
            formatter.timeZone = zone
        } else {
            formatter.timeZone = .current
        }
        return formatter.date(from: text)
    }

    private static func timeZone(fromOffset offset: String) -> TimeZone? {
        let parts = offset.dropFirst().split(separator: ":")
        guard let sign = offset.first, sign == "+" || sign == "-", parts.count == 2, let hours = Int(parts[0]), let minutes = Int(parts[1]) else {
            return nil
        }
        let seconds = (hours * 3_600 + minutes * 60) * (sign == "-" ? -1 : 1)
        return TimeZone(secondsFromGMT: seconds)
    }
}
