import ExplorerCore
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Reads the `IIO:` properties of Appendix C (§C.1.8 – §C.1.10) with ImageIO: dimensions,
/// resolution, color, EXIF camera data, GPS, IPTC and XMP (title, keywords, creator, rating,
/// rights, date created). Blocking; runs on the metadata provider's private queues.
enum ImageMetadataReader {
    /// The properties this reader can produce.
    static let keys: Set<PropertyKey> = [
        .dimensions, .width, .height, .horizontalResolution, .verticalResolution, .bitDepth, .colorRepresentation, .compression,
        .resolutionUnit, .compressedBitsPerPixel, .orientation, .imageID, .dateTaken, .cameraMaker, .cameraModel, .fStop,
        .exposureTime, .isoSpeed, .exposureBias, .focalLength, .focalLength35mm, .maxAperture, .meteringMode, .subjectDistance,
        .flashMode, .flashEnergy, .lensMaker, .lensModel, .cameraSerialNumber, .contrast, .brightness, .lightSource,
        .exposureProgram, .saturation, .sharpness, .whiteBalance, .photometricInterpretation, .digitalZoom, .exifVersion,
        .latitude, .longitude, .altitude, .title, .keywords, .authors, .copyright, .rating, .comments,
    ]

    /// Reads every image property of the file; empty for files ImageIO cannot open.
    static func read(_ url: URL) -> [PropertyKey: PropertyValue] {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options), CGImageSourceGetCount(source) > 0 else { return [:] }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any] ?? [:]
        let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, options)
        let typeIdentifier = CGImageSourceGetType(source) as String?
        return values(properties: properties, metadata: metadata, typeIdentifier: typeIdentifier)
    }

    /// Converts ImageIO property dictionaries into catalog values (pure except for the XMP lookups).
    static func values(properties: [CFString: Any], metadata: CGImageMetadata?, typeIdentifier: String?) -> [PropertyKey: PropertyValue] {
        var result: [PropertyKey: PropertyValue] = [:]
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let gps = properties[kCGImagePropertyGPSDictionary] as? [CFString: Any] ?? [:]
        let iptc = properties[kCGImagePropertyIPTCDictionary] as? [CFString: Any] ?? [:]
        let exifAux = properties[kCGImagePropertyExifAuxDictionary] as? [CFString: Any] ?? [:]

        // Dimensions: swapped for the rotated EXIF orientations 5–8 (C.1.8).
        let orientation = number(properties[kCGImagePropertyOrientation]).map { Int($0) } ?? number(tiff[kCGImagePropertyTIFFOrientation]).map { Int($0) }
        if let pixelWidth = number(properties[kCGImagePropertyPixelWidth]), let pixelHeight = number(properties[kCGImagePropertyPixelHeight]) {
            let rotated = (5...8).contains(orientation ?? 1)
            let width = Int(rotated ? pixelHeight : pixelWidth)
            let height = Int(rotated ? pixelWidth : pixelHeight)
            result[.dimensions] = .dimensions(width: width, height: height)
            result[.width] = .integer(Int64(width))
            result[.height] = .integer(Int64(height))
        }
        if let orientation, let id = orientationID(orientation) { result[.orientation] = .string(id) }
        if let dpi = number(properties[kCGImagePropertyDPIWidth]) { result[.horizontalResolution] = numeric(dpi) }
        if let dpi = number(properties[kCGImagePropertyDPIHeight]) { result[.verticalResolution] = numeric(dpi) }
        if let depth = number(properties[kCGImagePropertyDepth]) {
            let components: Int
            switch properties[kCGImagePropertyColorModel] as? String {
            case String(kCGImagePropertyColorModelGray): components = 1
            case String(kCGImagePropertyColorModelCMYK): components = 4
            default: components = 3
            }
            let alpha = (properties[kCGImagePropertyHasAlpha] as? Bool) == true ? 1 : 0
            result[.bitDepth] = .integer(Int64(depth) * Int64(components + alpha))
        }
        if let profile = properties[kCGImagePropertyProfileName] as? String, !profile.isEmpty {
            result[.colorRepresentation] = .string(profile)
        } else if let colorSpace = number(exif[kCGImagePropertyExifColorSpace]) {
            result[.colorRepresentation] = .string(colorSpace == 1 ? "sRGB" : (colorSpace == 0xFFFF ? "Uncalibrated" : String(Int(colorSpace))))
        } else if let model = properties[kCGImagePropertyColorModel] as? String {
            result[.colorRepresentation] = .string(model)
        }
        if let compression = compressionID(tiff: number(tiff[kCGImagePropertyTIFFCompression]).map { Int($0) }, typeIdentifier: typeIdentifier) {
            result[.compression] = .string(compression)
        }
        if let unit = number(tiff[kCGImagePropertyTIFFResolutionUnit]) {
            switch Int(unit) {
            case 1: result[.resolutionUnit] = .string("none")
            case 2: result[.resolutionUnit] = .string("inch")
            case 3: result[.resolutionUnit] = .string("centimeter")
            default: break
            }
        }
        if let photometric = number(tiff[kCGImagePropertyTIFFPhotometricInterpretation]), let id = photometricID(Int(photometric)) {
            result[.photometricInterpretation] = .string(id)
        }
        if let value = number(exif[kCGImagePropertyExifCompressedBitsPerPixel]) { result[.compressedBitsPerPixel] = numeric(value) }
        if let value = string(exif[kCGImagePropertyExifImageUniqueID]) { result[.imageID] = .string(value) }
        if let taken = dateTaken(exif: exif, metadata: metadata) { result[.dateTaken] = .date(taken) }
        if let make = string(tiff[kCGImagePropertyTIFFMake]) { result[.cameraMaker] = .string(make) }
        if let model = string(tiff[kCGImagePropertyTIFFModel]) { result[.cameraModel] = .string(model) }
        if let value = number(exif[kCGImagePropertyExifFNumber]) { result[.fStop] = numeric(value) }
        if let value = number(exif[kCGImagePropertyExifExposureTime]) { result[.exposureTime] = .number(value) }
        if let values = exif[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber], let first = values.first {
            result[.isoSpeed] = .integer(first.int64Value)
        } else if let value = number(exif[kCGImagePropertyExifISOSpeedRatings]) {
            result[.isoSpeed] = numeric(value)
        }
        if let value = number(exif[kCGImagePropertyExifExposureBiasValue]) { result[.exposureBias] = .number(value) }
        if let value = number(exif[kCGImagePropertyExifFocalLength]) { result[.focalLength] = numeric(value) }
        if let value = number(exif[kCGImagePropertyExifFocalLenIn35mmFilm]) { result[.focalLength35mm] = numeric(value) }
        if let apex = number(exif[kCGImagePropertyExifMaxApertureValue]) {
            // APEX aperture value v → f-number 2^(v/2), rounded to one decimal (C.1.9).
            result[.maxAperture] = .number((pow(2, apex / 2) * 10).rounded() / 10)
        }
        if let value = number(exif[kCGImagePropertyExifMeteringMode]) { result[.meteringMode] = .string(meteringModeID(Int(value))) }
        if let value = number(exif[kCGImagePropertyExifSubjectDistance]) { result[.subjectDistance] = .number(value) }
        if let value = number(exif[kCGImagePropertyExifFlash]) { result[.flashMode] = .string(flashModeID(Int(value))) }
        if let value = number(exif[kCGImagePropertyExifFlashEnergy]) { result[.flashEnergy] = .number(value) }
        if let value = string(exif[kCGImagePropertyExifLensMake]) { result[.lensMaker] = .string(value) }
        if let value = string(exif[kCGImagePropertyExifLensModel]) ?? string(exifAux[kCGImagePropertyExifAuxLensModel]) {
            result[.lensModel] = .string(value)
        }
        if let value = string(exif[kCGImagePropertyExifBodySerialNumber]) ?? string(exifAux[kCGImagePropertyExifAuxSerialNumber]) {
            result[.cameraSerialNumber] = .string(value)
        }
        if let value = number(exif[kCGImagePropertyExifContrast]), let id = normalSoftHard(Int(value)) { result[.contrast] = .string(id) }
        if let value = number(exif[kCGImagePropertyExifSharpness]), let id = normalSoftHard(Int(value)) { result[.sharpness] = .string(id) }
        if let value = number(exif[kCGImagePropertyExifSaturation]) {
            switch Int(value) {
            case 0: result[.saturation] = .string("normal")
            case 1: result[.saturation] = .string("low")
            case 2: result[.saturation] = .string("high")
            default: break
            }
        }
        if let value = number(exif[kCGImagePropertyExifBrightnessValue]) { result[.brightness] = .number(value) }
        if let value = number(exif[kCGImagePropertyExifLightSource]) { result[.lightSource] = .string(lightSourceID(Int(value))) }
        if let value = number(exif[kCGImagePropertyExifExposureProgram]) { result[.exposureProgram] = .string(exposureProgramID(Int(value))) }
        if let value = number(exif[kCGImagePropertyExifWhiteBalance]) {
            result[.whiteBalance] = .string(Int(value) == 1 ? "manual" : "auto")
        }
        if let value = number(exif[kCGImagePropertyExifDigitalZoomRatio]) { result[.digitalZoom] = .number(value) }
        if let version = exifVersion(exif[kCGImagePropertyExifVersion]) { result[.exifVersion] = .string(version) }
        if let latitude = coordinate(gps[kCGImagePropertyGPSLatitude], reference: gps[kCGImagePropertyGPSLatitudeRef], negative: "S") {
            result[.latitude] = .number(latitude)
        }
        if let longitude = coordinate(gps[kCGImagePropertyGPSLongitude], reference: gps[kCGImagePropertyGPSLongitudeRef], negative: "W") {
            result[.longitude] = .number(longitude)
        }
        if let altitude = number(gps[kCGImagePropertyGPSAltitude]) {
            let below = number(gps[kCGImagePropertyGPSAltitudeRef]) == 1
            result[.altitude] = .number(below ? -altitude : altitude)
        }

        // Document-like properties: IPTC first, XMP as the fallback (C.1.5, C.1.6).
        if let title = string(iptc[kCGImagePropertyIPTCObjectName]) ?? xmpString(metadata, "dc:title") { result[.title] = .string(title) }
        var keywords = strings(iptc[kCGImagePropertyIPTCKeywords])
        if keywords.isEmpty { keywords = xmpStrings(metadata, "dc:subject") }
        if !keywords.isEmpty { result[.keywords] = .strings(keywords) }
        var creators = xmpStrings(metadata, "dc:creator")
        if creators.isEmpty { creators = strings(iptc[kCGImagePropertyIPTCByline]) }
        if !creators.isEmpty { result[.authors] = .strings(creators) }
        if let rights = string(tiff[kCGImagePropertyTIFFCopyright]) ?? string(iptc[kCGImagePropertyIPTCCopyrightNotice]) ?? xmpString(metadata, "dc:rights") {
            result[.copyright] = .string(rights)
        }
        if let rating = rating(metadata: metadata, iptc: iptc) { result[.rating] = .rating(rating) }
        if let comment = string(exif[kCGImagePropertyExifUserComment]) ?? xmpString(metadata, "exif:UserComment") {
            result[.comments] = .string(comment)
        }
        return result
    }

    // MARK: - Value helpers

    static func number(_ value: Any?) -> Double? {
        switch value {
        case let number as NSNumber: number.doubleValue
        case let string as String: Double(string)
        default: nil
        }
    }

    static func numeric(_ value: Double) -> PropertyValue {
        value.rounded() == value && abs(value) < 1e15 ? .integer(Int64(value)) : .number(value)
    }

    static func string(_ value: Any?) -> String? {
        switch value {
        case let string as String:
            let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
            return trimmed.isEmpty ? nil : trimmed
        case let strings as [String]:
            return strings.first.flatMap { string($0) }
        default:
            return nil
        }
    }

    static func strings(_ value: Any?) -> [String] {
        switch value {
        case let string as String: return self.string(string).map { [$0] } ?? []
        case let strings as [String]: return strings.compactMap { self.string($0) }
        default: return []
        }
    }

    static func xmpTag(_ metadata: CGImageMetadata?, _ path: String) -> CGImageMetadataTag? {
        guard let metadata else { return nil }
        return CGImageMetadataCopyTagWithPath(metadata, nil, path as CFString)
    }

    /// The first string of an XMP property (plain, language alternative or array).
    static func xmpString(_ metadata: CGImageMetadata?, _ path: String) -> String? {
        xmpStrings(metadata, path).first
    }

    static func xmpStrings(_ metadata: CGImageMetadata?, _ path: String) -> [String] {
        guard let tag = xmpTag(metadata, path), let value = CGImageMetadataTagCopyValue(tag) else { return [] }
        return xmpValueStrings(value)
    }

    static func xmpValueStrings(_ value: CFTypeRef) -> [String] {
        if let string = value as? String { return self.string(string).map { [$0] } ?? [] }
        if let array = value as? [Any] {
            return array.flatMap { element -> [String] in
                if CFGetTypeID(element as CFTypeRef) == CGImageMetadataTagGetTypeID() {
                    let tag = unsafeDowncast(element as AnyObject, to: CGImageMetadataTag.self)
                    return CGImageMetadataTagCopyValue(tag).map(xmpValueStrings) ?? []
                }
                return xmpValueStrings(element as CFTypeRef)
            }
        }
        if let dictionary = value as? [String: Any] {
            // Language alternatives: prefer x-default.
            if let preferred = dictionary["x-default"] { return xmpValueStrings(preferred as CFTypeRef) }
            return dictionary.values.flatMap { xmpValueStrings($0 as CFTypeRef) }
        }
        return []
    }

    /// EXIF `DateTimeOriginal` with `OffsetTimeOriginal` (local time without offset), else XMP
    /// `photoshop:DateCreated`.
    static func dateTaken(exif: [CFString: Any], metadata: CGImageMetadata?) -> Date? {
        if let text = string(exif[kCGImagePropertyExifDateTimeOriginal]) {
            let offset = string(exif[kCGImagePropertyExifOffsetTimeOriginal])
            if let date = exifDate(text, offset: offset) { return date }
        }
        if let text = xmpString(metadata, "photoshop:DateCreated") {
            return iso8601Date(text)
        }
        return nil
    }

    /// Parses "yyyy:MM:dd HH:mm:ss" with an optional "+hh:mm" offset.
    static func exifDate(_ text: String, offset: String?) -> Date? {
        let parts = text.split(whereSeparator: { $0 == ":" || $0 == " " || $0 == "-" || $0 == "T" }).compactMap { Int($0) }
        guard parts.count >= 6 else { return nil }
        var components = DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: parts[3], minute: parts[4], second: parts[5])
        var calendar = Calendar(identifier: .gregorian)
        if let offset, let seconds = offsetSeconds(offset) {
            calendar.timeZone = TimeZone(secondsFromGMT: seconds) ?? .current
        } else {
            calendar.timeZone = .current
        }
        components.calendar = calendar
        return calendar.date(from: components)
    }

    static func offsetSeconds(_ offset: String) -> Int? {
        let trimmed = offset.trimmingCharacters(in: .whitespaces)
        guard let sign = trimmed.first, sign == "+" || sign == "-" else { return nil }
        let digits = trimmed.dropFirst().split(separator: ":").compactMap { Int($0) }
        guard digits.count == 2 else { return nil }
        let seconds = digits[0] * 3_600 + digits[1] * 60
        return sign == "-" ? -seconds : seconds
    }

    static func iso8601Date(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        for options: ISO8601DateFormatter.Options in [[.withInternetDateTime], [.withInternetDateTime, .withFractionalSeconds], [.withFullDate]] {
            formatter.formatOptions = options
            if let date = formatter.date(from: text) { return date }
        }
        return exifDate(text, offset: nil)
    }

    static func coordinate(_ value: Any?, reference: Any?, negative: String) -> Double? {
        guard let degrees = number(value) else { return nil }
        let ref = (reference as? String)?.uppercased()
        return ref == negative ? -degrees : degrees
    }

    static func exifVersion(_ value: Any?) -> String? {
        if let numbers = value as? [NSNumber], !numbers.isEmpty {
            // ImageIO reports [2, 3, 2] for "0232".
            let digits = numbers.map { String($0.intValue) }.joined()
            return digits.count == 3 ? "0" + digits : digits
        }
        return string(value)
    }

    static func rating(metadata: CGImageMetadata?, iptc: [CFString: Any]) -> Int? {
        if let text = xmpString(metadata, "xmp:Rating"), let value = Double(text) {
            return min(max(Int(value.rounded()), 0), 5)
        }
        if let text = xmpString(metadata, "MicrosoftPhoto:Rating"), let value = Int(text) {
            return windowsRatingStars(value)
        }
        if let value = number(iptc[kCGImagePropertyIPTCStarRating]) {
            return min(max(Int(value), 0), 5)
        }
        return nil
    }

    /// The Windows 1–99 rating scale in stars (Appendix C §C.3.4 "read" column).
    static func windowsRatingStars(_ value: Int) -> Int {
        switch value {
        case ...0: 0
        case 1...12: 1
        case 13...37: 2
        case 38...62: 3
        case 63...87: 4
        default: 5
        }
    }

    // MARK: - Enumerations (Appendix C value ids)

    static func orientationID(_ value: Int) -> String? {
        let ids = ["normal", "flipHorizontal", "rotate180", "flipVertical", "transpose", "rotate90", "transverse", "rotate270"]
        return (1...8).contains(value) ? ids[value - 1] : nil
    }

    static func meteringModeID(_ value: Int) -> String {
        switch value {
        case 1: "average"
        case 2: "centerWeightedAverage"
        case 3: "spot"
        case 4: "multiSpot"
        case 5: "pattern"
        case 6: "partial"
        case 255: "other"
        default: "unknown"
        }
    }

    static func exposureProgramID(_ value: Int) -> String {
        switch value {
        case 1: "manual"
        case 2: "normal"
        case 3: "aperturePriority"
        case 4: "shutterPriority"
        case 5: "creative"
        case 6: "action"
        case 7: "portrait"
        case 8: "landscape"
        default: "notDefined"
        }
    }

    static func lightSourceID(_ value: Int) -> String {
        switch value {
        case 1: "daylight"
        case 2: "fluorescent"
        case 3: "tungsten"
        case 4: "flash"
        case 9: "fineWeather"
        case 10: "cloudyWeather"
        case 11: "shade"
        case 12: "daylightFluorescent"
        case 13: "dayWhiteFluorescent"
        case 14: "coolWhiteFluorescent"
        case 15: "whiteFluorescent"
        case 17: "standardLightA"
        case 18: "standardLightB"
        case 19: "standardLightC"
        case 20: "d55"
        case 21: "d65"
        case 22: "d75"
        case 23: "d50"
        case 24: "isoStudioTungsten"
        case 255: "other"
        default: "unknown"
        }
    }

    static func normalSoftHard(_ value: Int) -> String? {
        switch value {
        case 0: "normal"
        case 1: "soft"
        case 2: "hard"
        default: nil
        }
    }

    static func photometricID(_ value: Int) -> String? {
        switch value {
        case 0: "whiteIsZero"
        case 1: "blackIsZero"
        case 2: "rgb"
        case 3: "palette"
        case 4: "transparencyMask"
        case 5: "cmyk"
        case 6: "yCbCr"
        case 8: "cieLab"
        default: nil
        }
    }

    /// Decodes the EXIF `Flash` bit field into the Windows flash texts (C.1.9): bit 0 fired,
    /// bits 3–4 mode (1 compulsory firing, 2 compulsory suppression, 3 auto), bit 5 no flash
    /// function, bit 6 red-eye reduction.
    static func flashModeID(_ value: Int) -> String {
        let fired = value & 0x01 != 0
        let mode = (value >> 3) & 0x03
        let noFunction = value & 0x20 != 0
        let redEye = value & 0x40 != 0
        if noFunction { return "noFlashFunction" }
        if fired {
            if redEye {
                switch mode {
                case 1: return "flashCompulsoryRedEye"
                case 3: return "flashAutoRedEye"
                default: return "flashRedEye"
                }
            }
            switch mode {
            case 1: return "flashCompulsory"
            case 3: return "flashAuto"
            default: return "flash"
            }
        }
        switch mode {
        case 2: return "noFlashCompulsory"
        case 3: return "noFlashAuto"
        default: return "noFlash"
        }
    }

    /// Whether a flash mode id means the flash fired (`flash:on` / `blitz:ein`, SRCH-061).
    static func flashFired(_ id: String) -> Bool? {
        switch id {
        case "flash", "flashCompulsory", "flashAuto", "flashRedEye", "flashCompulsoryRedEye", "flashAutoRedEye": true
        case "noFlash", "noFlashCompulsory", "noFlashAuto", "noFlashFunction": false
        default: nil
        }
    }

    /// The compression id from the TIFF tag, otherwise the codec implied by the image type.
    static func compressionID(tiff: Int?, typeIdentifier: String?) -> String? {
        if let tiff {
            switch tiff {
            case 1: return "uncompressed"
            case 2: return "ccittRLE"
            case 3: return "ccittGroup3"
            case 4: return "ccittGroup4"
            case 5: return "lzw"
            case 6, 7: return "jpeg"
            case 8, 32_946: return "deflate"
            case 32_773: return "packBits"
            default: break
            }
        }
        guard let typeIdentifier, let type = UTType(typeIdentifier) else { return nil }
        if type.conforms(to: .jpeg) { return "jpeg" }
        if type.conforms(to: .png) { return "png" }
        if type.conforms(to: .heic) || type.conforms(to: .heif) { return "heic" }
        if type.conforms(to: .gif) { return "gif" }
        if type.conforms(to: .webP) { return "webp" }
        if typeIdentifier == "public.jpeg-2000" { return "jpeg2000" }
        if type.conforms(to: .bmp) { return "uncompressed" }
        return nil
    }
}
