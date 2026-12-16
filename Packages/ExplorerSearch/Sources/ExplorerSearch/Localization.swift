import ExplorerCore
import Foundation

/// Returns the localized string for `key` from this package's String Catalog (`ExplorerSearch.xcstrings`).
///
/// Keys are semantic identifiers (for example `"command.cut.title"`), never English sentences, so
/// that missing translations are detectable by `make l10n-check`. Interpolations become format
/// placeholders of the key: `loc("status.items \(count)")` looks up `"status.items %lld"`.
/// A language forced through `LocalizationOverride` (tests, debug menu) takes precedence over the
/// system language.
nonisolated func loc(_ key: String.LocalizationValue) -> String {
    String(localized: key, table: "ExplorerSearch", bundle: LocalizationOverride.bundle(for: .module) ?? .module,
                locale: LocalizationOverride.formattingLocale)
}

/// Marks a string literal as a key of this package's String Catalog that is resolved later with
/// `locDynamic(_:)` (for example keys stored in a static table). `make l10n-check` treats keys
/// declared this way as used.
nonisolated func locKey(_ key: String) -> String { key }

/// Resolves a key that is only known at run time (declared elsewhere with `locKey(_:)`).
nonisolated func locDynamic(_ key: String) -> String {
    (LocalizationOverride.bundle(for: .module) ?? .module).localizedString(forKey: key, value: nil, table: "ExplorerSearch")
}

/// The resource bundle of this package. Exposed for localization audits in tests.
public nonisolated enum ExplorerSearchResources {
    /// The package's resource bundle (String Catalog).
    public static var bundle: Bundle { .module }
}
