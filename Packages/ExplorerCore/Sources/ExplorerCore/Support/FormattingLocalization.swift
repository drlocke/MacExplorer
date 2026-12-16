import Foundation

/// Localized lookups whose interpolated numbers are formatted with an explicit locale.
///
/// `loc(_:)` formats interpolated integers with `Locale.current`, independent of the forced
/// language (verified: an English lookup on a German system prints "1.023 bytes"). Formatters
/// that take a `locale` use ``loc(_:locale:)`` so the digits follow that locale.
enum FormattingLocalization {
    /// Looks up `key` in the ExplorerCore catalog (language from `LocalizationOverride` or the
    /// system) and formats its interpolations with `locale`.
    static func loc(_ key: String.LocalizationValue, locale: Locale) -> String {
        String(localized: key, table: "ExplorerCore", bundle: LocalizationOverride.bundle(for: .module) ?? .module, locale: locale)
    }

    /// The locale for localized names from Foundation (script names, languages): the forced UI
    /// language when one is set, otherwise the current locale.
    static var uiLocale: Locale {
        if let language = LocalizationOverride.effectiveLanguage { return Locale(identifier: language) }
        return .autoupdatingCurrent
    }
}
