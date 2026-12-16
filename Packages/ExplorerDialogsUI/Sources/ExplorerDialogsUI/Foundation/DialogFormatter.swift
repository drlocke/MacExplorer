import ExplorerCore
import Foundation

/// Sizes, dates, percentages and durations of the dialogs, formatted with the settings and the
/// forced language (`LocalizationOverride`): sizes follow `view.sizeUnits` (D-02), dates
/// `view.dateFormat` (D-22), numbers the formatting locale (INSIGHTS: `String(localized:)` uses
/// `Locale.current` for interpolated numbers, so every number is formatted here first).
public nonisolated struct DialogFormatter: Sendable {
    /// The size formatter (binary or decimal units).
    public let sizes: SizeFormatter
    /// The date style.
    public let dateStyle: DateFormatterStyle
    /// The locale of numbers and dates.
    public let locale: Locale
    /// The time zone of dates (the system's; tests pass a fixed one).
    public let timeZone: TimeZone

    /// A formatter for `settings`.
    public init(settings: AppSettings, locale: Locale = LocalizationOverride.formattingLocale, timeZone: TimeZone = .autoupdatingCurrent) {
        self.locale = locale
        self.timeZone = timeZone
        sizes = SizeFormatter(units: settings[AppSettings.Keys.viewSizeUnits], locale: locale)
        dateStyle = settings[AppSettings.Keys.viewDateFormat]
    }

    /// "14.0 KB" (adaptive units).
    public func size(_ bytes: Int64) -> String { sizes.string(fromByteCount: bytes) }

    /// "14 kilobytes" for VoiceOver.
    public func spokenSize(_ bytes: Int64) -> String { sizes.spokenString(fromByteCount: bytes) }

    /// The date in the `view.dateFormat` style ("03.03.2026 10:02").
    public func date(_ date: Date, now: Date = Date()) -> String {
        dateStyle.string(from: date, locale: locale, timeZone: timeZone, now: now)
    }

    /// The spoken date ("March 3, 2026 at 10:02 AM").
    public func spokenDate(_ date: Date, now: Date = Date()) -> String {
        dateStyle.spokenString(from: date, locale: locale, timeZone: timeZone, now: now)
    }

    /// "45 %" / "45%" for a fraction 0…1.
    public func percent(_ fraction: Double) -> String {
        let clamped = fraction.isFinite ? min(max(fraction, 0), 1) : 0
        return clamped.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    /// "225 %" / "225%" for a scale factor such as the app text size (2.25). Unlike
    /// ``percent(_:)`` it is not clamped to 0…1, so a size above 100 % reads as set (A11Y-G081).
    public func scalePercent(_ factor: Double) -> String {
        let value = factor.isFinite ? max(factor, 0) : 0
        return value.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    /// A count with grouping ("4,812" / „4.812“).
    public func count(_ value: Int) -> String {
        value.formatted(.number.locale(locale))
    }

    /// The percentage formatter closure of Core's progress texts.
    public var percentFormat: @Sendable (Double) -> String {
        let locale = locale
        return { fraction in
            let clamped = fraction.isFinite ? min(max(fraction, 0), 1) : 0
            return clamped.formatted(.percent.precision(.fractionLength(0)).locale(locale))
        }
    }

    /// The size formatter closure of Core's progress texts.
    public var sizeFormat: @Sendable (Int64) -> String {
        let sizes = sizes
        return { sizes.string(fromByteCount: $0) }
    }

    // MARK: Durations (A11Y-G012)

    /// The spoken remaining time with the Windows rounding of OPS-042: up to 55 s a multiple of
    /// 5 s (at least 5 s), below an hour whole minutes (at least 1), above hours and minutes.
    /// "2 minutes", "1 hour, 5 minutes" / „2 Minuten“, „1 Stunde, 5 Minuten“.
    public func spokenDuration(_ seconds: TimeInterval) -> String {
        let seconds = seconds.isFinite ? max(seconds, 0) : 0
        var components = DateComponents()
        if seconds <= 55 {
            components.second = max(Int((seconds / 5).rounded(.up)) * 5, 5)
        } else {
            let minutes = max(Int((seconds / 60).rounded()), 1)
            if minutes < 60 {
                components.minute = minutes
            } else {
                components.hour = minutes / 60
                let rest = minutes % 60
                if rest > 0 { components.minute = rest }
            }
        }
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.allowedUnits = [.hour, .minute, .second]
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        formatter.calendar = calendar
        return formatter.string(from: components) ?? ""
    }
}
