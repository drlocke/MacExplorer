import Foundation
import UniformTypeIdentifiers

/// Formats property values for columns, the details pane, Tiles, Content, info tips and copied
/// text (Appendix C §C.4, VIEW-027).
///
/// Sizes follow ``SizeFormatter`` (D-02), dates ``DateFormatterStyle`` (D-22), and every other
/// value the rules of §C.4.4–§C.4.7 in the given locale. Missing values format as an empty
/// string; pending sizes and unreadable values have their own texts (``SizeFormatter/calculatingText``,
/// ``unavailableText``).
public struct ValueFormatter: Sendable {
    /// The formatting settings (Settings ▸ View ▸ Sorting and formats) and the locale.
    public struct Options: Sendable, Hashable {
        /// `view.sizeUnits`.
        public var sizeUnits: SizeFormatter.Units
        /// `view.sizeColumnFormat`.
        public var sizeColumnFormat: SizeFormatter.ColumnFormat
        /// `view.dateFormat`; ``DateFormatterStyle/medium`` also selects the macOS forms of
        /// durations, dimensions and GPS values.
        public var dateFormat: DateFormatterStyle
        /// The locale of numbers and dates.
        public var locale: Locale
        /// The time zone of dates.
        public var timeZone: TimeZone
        /// The reference time for relative dates; `nil` = the current time.
        public var now: Date?

        /// Options; the defaults are the Windows formats of the current locale.
        public init(
            sizeUnits: SizeFormatter.Units = .binary,
            sizeColumnFormat: SizeFormatter.ColumnFormat = .adaptive,
            dateFormat: DateFormatterStyle = .short,
            locale: Locale = .autoupdatingCurrent,
            timeZone: TimeZone = .autoupdatingCurrent,
            now: Date? = nil
        ) {
            self.sizeUnits = sizeUnits
            self.sizeColumnFormat = sizeColumnFormat
            self.dateFormat = dateFormat
            self.locale = locale
            self.timeZone = timeZone
            self.now = now
        }
    }

    /// Where a value is shown: size columns honour `view.sizeColumnFormat`, every other surface
    /// uses adaptive sizes.
    public enum Surface: Sendable, Hashable {
        /// A Size, date or other column of the Details view.
        case column
        /// Every other surface (details pane, Properties, tooltips, status bar).
        case text
    }

    /// The settings in effect.
    public var options: Options

    /// A formatter.
    public init(options: Options = Options()) {
        self.options = options
    }

    /// The separator of multi-valued properties (Windows style "Anna; Ben").
    public static let listSeparator = "; "

    /// "—" for unreadable values (limited-access folders, dataless folder counts, C.4.8).
    public static var unavailableText: String { loc("format.unavailable") }

    /// The notifications after which formatted values must be re-rendered.
    public static let invalidatingNotifications: [Notification.Name] = DateFormatterStyle.invalidatingNotifications

    private var locale: Locale { options.locale }
    private var sizeFormatter: SizeFormatter { SizeFormatter(units: options.sizeUnits, locale: options.locale) }

    // MARK: - Items and values

    /// The formatted value of `key` for `item`; `nameFormatter` applies extension hiding to `name`.
    public func string(
        for item: FileItem, key: PropertyKey, surface: Surface = .column,
        context: PropertyValueContext = PropertyValueContext(), nameFormatter: DisplayNameFormatter? = nil
    ) -> String {
        if key == .name, let nameFormatter, item.extra[.name] == nil { return nameFormatter.displayName(for: item) }
        if key == .availabilityStatus, let status = item.cloudStatus, let progress = Self.syncProgress(of: status) {
            let percent = percentString(fraction: progress)
            return FormattingLocalization.loc("property.value.cloudStatus.syncingPercent \(percent)", locale: locale)
        }
        return string(for: item.propertyValue(for: key, context: context), key: key, surface: surface, context: context)
    }

    /// The formatted string of a value of `key`.
    public func string(
        for value: PropertyValue, key: PropertyKey, surface: Surface = .column,
        context: PropertyValueContext = PropertyValueContext()
    ) -> String {
        let descriptor = PropertyCatalog.descriptor(for: key)
        switch value {
        case .none:
            return ""
        case .string(let text):
            return stringValue(text, key: key, descriptor: descriptor, context: context)
        case .strings(let list):
            return listValue(list, key: key, descriptor: descriptor)
        case .integer(let number):
            return numberValue(Double(number), integer: number, key: key, descriptor: descriptor)
        case .number(let number):
            return numberValue(number, integer: nil, key: key, descriptor: descriptor)
        case .size(let bytes):
            return surface == .column ? sizeFormatter.columnString(fromByteCount: bytes, format: options.sizeColumnFormat)
                : sizeFormatter.string(fromByteCount: bytes)
        case .date(let date):
            return options.dateFormat.string(from: date, locale: locale, timeZone: options.timeZone, now: options.now ?? Date())
        case .duration(let seconds):
            return durationString(seconds)
        case .rating(let stars):
            return ratingString(stars)
        case .bool(let flag):
            return boolString(flag)
        case .dimensions(let width, let height):
            return dimensionsString(width: width, height: height)
        }
    }

    private func stringValue(_ text: String, key: PropertyKey, descriptor: PropertyDescriptor?, context: PropertyValueContext) -> String {
        if let enumeration = descriptor?.enumeration {
            return enumeration.label(for: text) ?? text
        }
        switch key {
        case .originalLocation:
            return context.abbreviatingHome(text)
        default:
            return text
        }
    }

    private func listValue(_ list: [String], key: PropertyKey, descriptor: PropertyDescriptor?) -> String {
        let labels: [String]
        if let enumeration = descriptor?.enumeration {
            labels = list.map { enumeration.label(for: $0) ?? $0 }
        } else if key == .language {
            let displayLocale = FormattingLocalization.uiLocale
            labels = list.map { displayLocale.localizedString(forIdentifier: $0) ?? $0 }
        } else {
            labels = list
        }
        return listString(labels)
    }

    private func numberValue(_ number: Double, integer: Int64?, key: PropertyKey, descriptor: PropertyDescriptor?) -> String {
        switch key {
        case .fStop: return fStopString(number)
        case .isoSpeed: return isoSpeedString(Int(number.rounded()))
        case .channels: return channelsString(Int(number.rounded()))
        case .maxAperture, .digitalZoom, .brightness, .compressedBitsPerPixel, .flashEnergy: return decimalString(number, maxFractionDigits: 2)
        case .hardLinkCount: return number == 1 ? "" : countString(Int64(number))
        case .bitDepth: return plainNumberString(Int64(number.rounded()))
        case .frameWidth, .frameHeight: return plainNumberString(Int64(number.rounded()))
        default: break
        }
        guard case .number(let unit) = descriptor?.valueType else {
            return integer.map(countString) ?? decimalString(number, maxFractionDigits: 2)
        }
        switch unit {
        case .none: return integer.map(countString) ?? decimalString(number, maxFractionDigits: 2)
        case .plain, .rank: return plainNumberString(integer ?? Int64(number.rounded()))
        case .pixels: return pixelsString(Int(number.rounded()))
        case .dotsPerInch: return resolutionString(dpi: number)
        case .seconds: return exposureTimeString(seconds: number)
        case .exposureValue: return exposureBiasString(number)
        case .millimeters: return millimetersString(number)
        case .apex: return decimalString(number, maxFractionDigits: 2)
        case .meters: return metersString(number)
        case .degrees: return coordinateString(degrees: number, isLatitude: key != .longitude)
        case .bitsPerSecond: return bitRateString(bitsPerSecond: number)
        case .hertz: return sampleRateString(hertz: number)
        case .bits: return bitsString(Int(number.rounded()))
        case .framesPerSecond: return frameRateString(number)
        case .percent: return percentString(fraction: number)
        case .beamCandlePowerSeconds: return decimalString(number, maxFractionDigits: 2)
        }
    }

    // MARK: - Numbers

    /// A count with grouping: "1,234" / „1.234“.
    public func countString(_ value: Int64) -> String {
        value.formatted(.number.grouping(.automatic).locale(locale))
    }

    /// A number without grouping (years, track numbers): "2026".
    public func plainNumberString(_ value: Int64) -> String {
        value.formatted(.number.grouping(.never).locale(locale))
    }

    /// A decimal number with up to `maxFractionDigits` fraction digits: "1.69" / „1,69“.
    public func decimalString(_ value: Double, maxFractionDigits: Int) -> String {
        value.formatted(.number.precision(.fractionLength(0...maxFractionDigits)).grouping(.never).locale(locale))
    }

    /// A whole percentage: "58%" / „58 %“.
    public func percentString(fraction: Double) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    /// Yes / No („Ja“ / „Nein“).
    public func boolString(_ value: Bool) -> String {
        value ? loc("format.bool.yes") : loc("format.bool.no")
    }

    /// Values of a multi-valued property joined Windows style: "Anna; Ben".
    public func listString(_ values: [String]) -> String {
        values.joined(separator: Self.listSeparator)
    }

    /// The text form of Finder tags: names joined with "; ", optionally preceded by up to three
    /// color dots ("● ● Work; Home", VIEW-210).
    public func tagsString(_ tags: [FinderTag], includesColorDots: Bool = false) -> String {
        let names = listString(tags.map(\.name))
        guard includesColorDots else { return names }
        let dots = tags.filter { $0.color != .none }.prefix(3).map { _ in "●" }.joined(separator: " ")
        return dots.isEmpty ? names : dots + " " + names
    }

    /// Text form of a rating (C.4.6): "3 stars" / „3 Sterne“, "Unrated" / „Nicht bewertet“.
    public func ratingString(_ stars: Int) -> String {
        guard stars > 0 else { return loc("format.rating.unrated") }
        let clamped = min(stars, 5)
        return FormattingLocalization.loc("format.rating.stars \(clamped)", locale: locale)
    }

    // MARK: - Durations (C.4.4)

    /// Windows "HH:MM:SS" (hours grow beyond 99, seconds truncated: 205 s → "00:03:25"); with
    /// the macOS style "3:25" below one hour and "1:02:03" from one hour.
    public func durationString(_ seconds: TimeInterval) -> String {
        options.dateFormat.usesWindowsValueForms ? Self.windowsDuration(seconds) : positionalDurationString(seconds)
    }

    /// The positional form used by *Show item info* in both styles ("3:12", "1:02:03").
    public func positionalDurationString(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let duration = Duration.seconds(total)
        if total < 3600 {
            return duration.formatted(.time(pattern: .minuteSecond).locale(locale))
        }
        return duration.formatted(.time(pattern: .hourMinuteSecond).locale(locale))
    }

    static func windowsDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let hours = total / 3600, minutes = (total % 3600) / 60, secs = total % 60
        func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
        return "\(two(hours)):\(two(minutes)):\(two(secs))"
    }

    // MARK: - Dimensions and pixels (C.4.5)

    /// "1920 x 1080" (Windows style) or "1920 × 1080" (macOS style), no grouping.
    public func dimensionsString(width: Int, height: Int) -> String {
        let w = plainNumberString(Int64(width)), h = plainNumberString(Int64(height))
        return options.dateFormat.usesWindowsValueForms
            ? FormattingLocalization.loc("format.dimensions.windows \(w) \(h)", locale: locale)
            : FormattingLocalization.loc("format.dimensions.mac \(w) \(h)", locale: locale)
    }

    /// "1920 pixels" / „1920 Pixel“ (`width`, `height`).
    public func pixelsString(_ pixels: Int) -> String {
        let number = plainNumberString(Int64(pixels))
        let selector = pixels == 1 ? 1 : 2
        return FormattingLocalization.loc("format.pixels \(selector) \(number)", locale: locale)
    }

    /// "72 dpi".
    public func resolutionString(dpi: Double) -> String {
        let number = decimalString(dpi, maxFractionDigits: 0)
        return FormattingLocalization.loc("format.dpi \(number)", locale: locale)
    }

    // MARK: - Media (C.4.7)

    /// "320kbps" / „320 kBit/s“: bit/s ÷ 1000, rounded.
    public func bitRateString(bitsPerSecond: Double) -> String {
        let number = plainNumberString(Int64((bitsPerSecond / 1000).rounded()))
        return FormattingLocalization.loc("format.bitRate \(number)", locale: locale)
    }

    /// "44.100 kHz" / „44,100 kHz“: Hz ÷ 1000 with three fraction digits.
    public func sampleRateString(hertz: Double) -> String {
        let number = (hertz / 1000).formatted(.number.precision(.fractionLength(3)).grouping(.never).locale(locale))
        return FormattingLocalization.loc("format.sampleRate \(number)", locale: locale)
    }

    /// "29.97 frames/second" / „29,97 Bilder/Sekunde“.
    public func frameRateString(_ framesPerSecond: Double) -> String {
        let number = framesPerSecond.formatted(.number.precision(.fractionLength(2)).grouping(.never).locale(locale))
        return FormattingLocalization.loc("format.frameRate \(number)", locale: locale)
    }

    /// "2 (stereo)", "1 (mono)", "6".
    public func channelsString(_ channels: Int) -> String {
        switch channels {
        case 1: return loc("format.channels.mono")
        case 2: return loc("format.channels.stereo")
        default: return plainNumberString(Int64(channels))
        }
    }

    /// "16 bit" / „16 Bit“.
    public func bitsString(_ bits: Int) -> String {
        let number = plainNumberString(Int64(bits))
        return FormattingLocalization.loc("format.bits \(number)", locale: locale)
    }

    // MARK: - Camera (C.4.7)

    /// "f/2.8" (one fraction digit, two when needed).
    public func fStopString(_ value: Double) -> String {
        let number = value.formatted(.number.precision(.fractionLength(1...2)).grouping(.never).locale(locale))
        return FormattingLocalization.loc("format.fStop \(number)", locale: locale)
    }

    /// "1/250 sec." below one second, otherwise "2 sec." / „2 Sek.“.
    public func exposureTimeString(seconds: Double) -> String {
        let number: String
        if seconds > 0 && seconds < 1 {
            number = "1/" + plainNumberString(Int64((1 / seconds).rounded()))
        } else {
            number = decimalString(seconds, maxFractionDigits: 1)
        }
        return FormattingLocalization.loc("format.exposureTime \(number)", locale: locale)
    }

    /// "ISO-200".
    public func isoSpeedString(_ value: Int) -> String {
        let number = plainNumberString(Int64(value))
        return FormattingLocalization.loc("format.iso \(number)", locale: locale)
    }

    /// "+0.7 step", "0 step" / „+0,7 Schritt“ (one fraction digit, sign shown).
    public func exposureBiasString(_ value: Double) -> String {
        let number = value == 0 ? plainNumberString(0)
            : value.formatted(.number.sign(strategy: .always()).precision(.fractionLength(1)).grouping(.never).locale(locale))
        return FormattingLocalization.loc("format.exposureBias \(number)", locale: locale)
    }

    /// "50 mm".
    public func millimetersString(_ value: Double) -> String {
        let number = decimalString(value, maxFractionDigits: 1)
        return FormattingLocalization.loc("format.millimeters \(number)", locale: locale)
    }

    /// "2.5 m" / „2,5 m“.
    public func metersString(_ value: Double) -> String {
        let number = decimalString(value, maxFractionDigits: 2)
        return FormattingLocalization.loc("format.meters \(number)", locale: locale)
    }

    /// A GPS coordinate: Windows "48; 8; 12.35 N", macOS "48° 8′ 12.35″ N" (German hemisphere
    /// letters N/S, O/W).
    public func coordinateString(degrees: Double, isLatitude: Bool) -> String {
        let magnitude = abs(degrees)
        var whole = Int(magnitude)
        var minutes = Int((magnitude - Double(whole)) * 60)
        var seconds = ((magnitude - Double(whole)) * 60 - Double(minutes)) * 60
        seconds = (seconds * 100).rounded() / 100
        if seconds >= 60 { seconds -= 60; minutes += 1 }
        if minutes >= 60 { minutes -= 60; whole += 1 }
        let hemisphere: String
        if isLatitude {
            hemisphere = degrees >= 0 ? loc("format.gps.north") : loc("format.gps.south")
        } else {
            hemisphere = degrees >= 0 ? loc("format.gps.east") : loc("format.gps.west")
        }
        let d = plainNumberString(Int64(whole)), m = plainNumberString(Int64(minutes))
        let s = seconds.formatted(.number.precision(.fractionLength(2)).grouping(.never).locale(locale))
        return options.dateFormat.usesWindowsValueForms
            ? FormattingLocalization.loc("format.gps.windows \(d) \(m) \(s) \(hemisphere)", locale: locale)
            : FormattingLocalization.loc("format.gps.mac \(d) \(m) \(s) \(hemisphere)", locale: locale)
    }

    // MARK: - Types

    /// The Type column text (VIEW-027): folders "Folder" / „Ordner“; a declared type its system
    /// description; unknown or dynamic types "<EXT> File" / „<EXT>-Datei“; no extension
    /// "File" / „Datei“.
    public static func typeDescription(
        systemDescription: String?, fileExtension: String, isFolder: Bool, contentType: UTType?
    ) -> String {
        if isFolder { return loc("format.type.folder") }
        let isKnown = contentType.map { !$0.isDynamic } ?? false
        if isKnown, let systemDescription, !systemDescription.isEmpty { return systemDescription }
        let ext = fileExtension.uppercased()
        return ext.isEmpty ? loc("format.type.file") : loc("format.type.unknownExtension \(ext)")
    }

    // MARK: - Helpers

    private static func syncProgress(of status: CloudItemStatus) -> Double? {
        switch status {
        case .downloading(let progress), .uploading(let progress): progress
        default: nil
        }
    }
}
