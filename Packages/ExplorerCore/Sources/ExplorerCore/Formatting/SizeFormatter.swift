import Foundation

/// Formats byte counts for every surface of the app (Appendix C §C.4.2, D-02, MAC-G087).
///
/// - **Binary adaptive** (default): Windows `StrFormatByteSize`, which truncates to three
///   significant digits: 1,340 → "1.30 KB", 23,506 → "22.9 KB", 1,573,376 → "1.50 MB";
///   below 1,024 bytes "N bytes" with a plural variation and grouping ("1,023 bytes").
/// - **Decimal adaptive** (`view.sizeUnits = decimal`): Finder's
///   `ByteCountFormatStyle(style: .file, allowedUnits: .all, spellsOutZero: true)`.
/// - **Size column, always in KB** (`view.sizeColumnFormat = alwaysKB`, classic Windows):
///   `ceil(bytes ÷ 1024)` + " KB" (decimal: ÷ 1000 with the formatter's kilobyte symbol).
///
/// Numbers follow `locale` ("1,50 MB" in German); boundaries of the size buckets are always
/// binary (`GroupBucket.SizeRange`).
public struct SizeFormatter: Sendable, Hashable {
    /// `view.sizeUnits`.
    public enum Units: String, Sendable, Hashable, Codable, CaseIterable {
        /// 1 KB = 1,024 bytes (Windows, default).
        case binary
        /// 1 kB = 1,000 bytes (Finder).
        case decimal
    }

    /// `view.sizeColumnFormat` (affects only the size columns).
    public enum ColumnFormat: String, Sendable, Hashable, Codable, CaseIterable {
        /// KB, MB, GB … (newest Windows 11, default).
        case adaptive
        /// Always in KB (classic Windows).
        case alwaysKB
    }

    /// The unit of an adaptive size string.
    public enum Unit: Int, Sendable, Hashable, CaseIterable {
        /// Bytes.
        case bytes
        /// KB (kB with decimal units).
        case kilobytes
        /// MB.
        case megabytes
        /// GB.
        case gigabytes
        /// TB.
        case terabytes
        /// PB.
        case petabytes
        /// EB.
        case exabytes
    }

    /// The parts of an adaptive size string: the number exactly as displayed and its unit.
    public struct Components: Sendable, Hashable {
        /// The localized number ("1,50", "532", "Zero" for Finder's spelled-out zero).
        public let number: String
        /// The unit of the number.
        public let unit: Unit
        /// Whether the displayed number is exactly one without fraction digits (plural selection).
        public let isExactlyOne: Bool
    }

    /// `view.sizeUnits`.
    public var units: Units
    /// The number format locale.
    public var locale: Locale

    /// A formatter; binary units in the current locale by default (D-02).
    public init(units: Units = .binary, locale: Locale = .autoupdatingCurrent) {
        self.units = units
        self.locale = locale
    }

    // MARK: - Adaptive strings

    /// The adaptive size string used everywhere except the always-KB Size column.
    public func string(fromByteCount byteCount: Int64) -> String {
        let bytes = max(0, byteCount)
        switch units {
        case .binary:
            if bytes < 1024 { return byteCountString(bytes) }
            let parts = binaryComponents(bytes)
            return unitString(number: parts.number, unit: parts.unit)
        case .decimal:
            return bytes.formatted(decimalStyle)
        }
    }

    /// The number and unit of the adaptive size string (for spoken forms and custom layouts).
    public func components(fromByteCount byteCount: Int64) -> Components {
        let bytes = max(0, byteCount)
        switch units {
        case .binary:
            if bytes < 1024 {
                return Components(number: bytes.formatted(.number.grouping(.automatic).locale(locale)), unit: .bytes, isExactlyOne: bytes == 1)
            }
            return binaryComponents(bytes)
        case .decimal:
            return decimalComponents(bytes)
        }
    }

    /// The Size column string (`size`, `sizeOnDisk`, `compressedSize`).
    public func columnString(fromByteCount byteCount: Int64, format: ColumnFormat) -> String {
        let bytes = max(0, byteCount)
        switch format {
        case .adaptive:
            return string(fromByteCount: bytes)
        case .alwaysKB:
            switch units {
            case .binary:
                let kilobytes = bytes / 1024 + (bytes % 1024 == 0 ? 0 : 1)
                return unitString(number: kilobytes.formatted(.number.grouping(.automatic).locale(locale)), unit: .kilobytes)
            case .decimal:
                let kilobytes = bytes / 1000 + (bytes % 1000 == 0 ? 0 : 1)
                return (kilobytes * 1000).formatted(.byteCount(style: .file, allowedUnits: .kb, spellsOutZero: false).locale(locale))
            }
        }
    }

    /// The exact byte count with grouping and a plural-correct unit: "1,573,376 bytes", "1 byte".
    public func byteCountString(_ byteCount: Int64) -> String {
        let bytes = max(0, byteCount)
        return FormattingLocalization.loc("format.size.bytes \(bytes)", locale: locale)
    }

    /// Properties ▸ General (PANE-112): "1.50 MB (1,573,376 bytes)".
    public func detailedString(fromByteCount byteCount: Int64) -> String {
        let bytes = max(0, byteCount)
        let adaptive = string(fromByteCount: bytes)
        let exact = byteCountString(bytes)
        return FormattingLocalization.loc("format.size.detailed \(adaptive) \(exact)", locale: locale)
    }

    /// Capacity (DEV-002): "123 GB free of 465 GB".
    public func capacityString(free: Int64, total: Int64) -> String {
        let freeText = string(fromByteCount: free)
        let totalText = string(fromByteCount: total)
        return FormattingLocalization.loc("format.size.capacity \(freeText) \(totalText)", locale: locale)
    }

    /// Free space of a volume (VIEWS-G242): "123 GB free".
    public func freeString(_ free: Int64) -> String {
        let freeText = string(fromByteCount: free)
        return FormattingLocalization.loc("format.size.free \(freeText)", locale: locale)
    }

    /// The spoken size (A11Y-G002): the visible digits with the unit spelled out and
    /// plural-correct ("2.10 megabytes", "532 bytes", „2,10 Megabyte“).
    public func spokenString(fromByteCount byteCount: Int64) -> String {
        let parts = components(fromByteCount: byteCount)
        let selector = parts.isExactlyOne ? 1 : 2
        let number = parts.number
        switch parts.unit {
        case .bytes:
            if units == .binary || Int64(parts.number) != nil {
                return FormattingLocalization.loc("a11y.item.size.bytes \(max(0, byteCount))", locale: locale)
            }
            return FormattingLocalization.loc("a11y.item.size.bytesText \(selector) \(number)", locale: locale)
        case .kilobytes: return FormattingLocalization.loc("a11y.item.size.kilobytes \(selector) \(number)", locale: locale)
        case .megabytes: return FormattingLocalization.loc("a11y.item.size.megabytes \(selector) \(number)", locale: locale)
        case .gigabytes: return FormattingLocalization.loc("a11y.item.size.gigabytes \(selector) \(number)", locale: locale)
        case .terabytes: return FormattingLocalization.loc("a11y.item.size.terabytes \(selector) \(number)", locale: locale)
        case .petabytes: return FormattingLocalization.loc("a11y.item.size.petabytes \(selector) \(number)", locale: locale)
        case .exabytes: return FormattingLocalization.loc("a11y.item.size.exabytes \(selector) \(number)", locale: locale)
        }
    }

    /// "Calculating…" / „Wird berechnet …“ for sizes being computed (VIEW-029).
    public static var calculatingText: String { loc("format.size.calculating") }

    // MARK: - Binary algorithm (StrFormatByteSize, truncating)

    private func binaryComponents(_ bytes: Int64) -> Components {
        var unitIndex = 0
        var divisor: UInt128 = 1
        let value = UInt128(bytes)
        while value / divisor >= 1024, unitIndex < Unit.exabytes.rawValue {
            divisor *= 1024
            unitIndex += 1
        }
        let integerPart = value / divisor
        let fractionDigits = integerPart < 10 ? 2 : (integerPart < 100 ? 1 : 0)
        var scale: UInt128 = 1
        for _ in 0..<fractionDigits { scale *= 10 }
        let scaled = value * scale / divisor
        let decimal = Decimal(string: String(scaled)).map { $0 / Decimal(Int(scale)) } ?? Decimal(Int(integerPart))
        let number = decimal.formatted(
            .number.precision(.fractionLength(fractionDigits)).grouping(.automatic).locale(locale)
        )
        return Components(number: number, unit: Unit(rawValue: unitIndex) ?? .exabytes, isExactlyOne: false)
    }

    private func unitString(number: String, unit: Unit) -> String {
        switch unit {
        case .bytes: FormattingLocalization.loc("format.size.bytesText \(number)", locale: locale)
        case .kilobytes: FormattingLocalization.loc("format.size.kb \(number)", locale: locale)
        case .megabytes: FormattingLocalization.loc("format.size.mb \(number)", locale: locale)
        case .gigabytes: FormattingLocalization.loc("format.size.gb \(number)", locale: locale)
        case .terabytes: FormattingLocalization.loc("format.size.tb \(number)", locale: locale)
        case .petabytes: FormattingLocalization.loc("format.size.pb \(number)", locale: locale)
        case .exabytes: FormattingLocalization.loc("format.size.eb \(number)", locale: locale)
        }
    }

    // MARK: - Decimal (Finder)

    private var decimalStyle: ByteCountFormatStyle {
        ByteCountFormatStyle(style: .file, allowedUnits: .all, spellsOutZero: true, includesActualByteCount: false, locale: locale)
    }

    private func decimalComponents(_ bytes: Int64) -> Components {
        let attributed = bytes.formatted(decimalStyle.attributed)
        var number = ""
        var unit: Unit = .bytes
        for run in attributed.runs {
            let text = String(attributed[run.range].characters)
            switch run.byteCount {
            case .value?, .spelledOutValue?:
                number += text
            case .unit(let byteUnit)?:
                unit = Self.unit(of: byteUnit)
            default:
                break
            }
        }
        return Components(number: number, unit: unit, isExactlyOne: number == "1")
    }

    private static func unit(of byteUnit: AttributeScopes.FoundationAttributes.ByteCountAttribute.Unit) -> Unit {
        switch byteUnit {
        case .byte: .bytes
        case .kb: .kilobytes
        case .mb: .megabytes
        case .gb: .gigabytes
        case .tb: .terabytes
        case .pb: .petabytes
        default: .exabytes
        }
    }
}
