import ExplorerCore
import Foundation

/// Returns the localized string for `key` from the app's String Catalog (`Localizable.xcstrings`).
///
/// Keys are semantic identifiers (`"services.openInMacExplorer"`), never English sentences, so
/// that missing translations are detectable by `make l10n-check`. Interpolations become format
/// placeholders of the key: `loc("quit.runningOperations \(count)")` looks up
/// `"quit.runningOperations %lld"`. A language forced through `LocalizationOverride` (the
/// `-MacExplorerLanguage` launch argument, tests) takes precedence over the system language.
nonisolated func loc(_ key: String.LocalizationValue) -> String {
    String(localized: key, table: "Localizable", bundle: LocalizationOverride.bundle(for: AppResources.bundle) ?? AppResources.bundle,
           locale: LocalizationOverride.formattingLocale)
}

/// Marks a string literal as a key of the app's String Catalog that is resolved later with
/// ``locDynamic(_:)``. `make l10n-check` treats keys declared this way as used.
nonisolated func locKey(_ key: String) -> String { key }

/// Resolves a key that is only known at run time (declared elsewhere with ``locKey(_:)``).
nonisolated func locDynamic(_ key: String) -> String {
    (LocalizationOverride.bundle(for: AppResources.bundle) ?? AppResources.bundle).localizedString(forKey: key, value: nil, table: "Localizable")
}

/// The app's resource bundle (the main bundle of `MacExplorer.app`).
nonisolated enum AppResources {
    /// The bundle that holds `Localizable.xcstrings`, `InfoPlist.xcstrings` and `ServicesMenu.xcstrings`.
    static var bundle: Bundle { .main }
}

extension Location {
    /// The folder location of a URL in the model's canonical form (standardized POSIX path,
    /// directory URL).
    nonisolated static func appFolder(_ url: URL) -> Location {
        .folder(URL(filePath: Location.normalizedPath(url.standardizedFileURL.path(percentEncoded: false)), directoryHint: .isDirectory))
    }
}
