import Foundation
import Synchronization

/// Forces the language of MacExplorer's own string lookups.
///
/// Normally every `loc(…)` call resolves against the system language (the app declares English
/// and German; English is the fallback). Tests need deterministic languages regardless of the
/// machine's language, and the debug menu offers a language switch, so the lookup honours:
///
/// 1. the task-local `LocalizationOverride.language` (set with `$language.withValue("de") { … }`;
///    safe for parallel tests because it only affects the current task tree),
/// 2. otherwise the process-wide `LocalizationOverride.globalLanguage` (debug menu, launch
///    argument `-MacExplorerLanguage de`),
/// 3. otherwise the system language.
///
/// `String(localized:locale:)` cannot be used for this: its `locale` parameter changes formatting
/// only, never the language of the looked-up string (verified during planning).
public enum LocalizationOverride {
    /// The language for lookups in the current task (for tests).
    @TaskLocal public static var language: String?

    private static let state = Mutex<State>(State())

    private struct State {
        var globalLanguage: String?
        var bundles: [String: Bundle] = [:]
    }

    /// The process-wide override (debug menu, launch argument). `nil` = system language.
    public static var globalLanguage: String? {
        get { state.withLock { $0.globalLanguage } }
        set { state.withLock { $0.globalLanguage = newValue } }
    }

    /// The language currently forced for this task, if any.
    public static var effectiveLanguage: String? { language ?? globalLanguage }

    /// The locale for formatting numbers inside localized strings: the forced language's locale,
    /// otherwise `Locale.current`. (`String(localized:)` formats interpolated numbers with the
    /// `locale` argument, which does not change the language of the string itself.)
    public static var formattingLocale: Locale {
        effectiveLanguage.map { Locale(identifier: $0) } ?? .current
    }

    /// Returns the `.lproj` sub-bundle of `base` for the forced language, or `nil` when no
    /// language is forced (use `base` then). Falls back to English when the forced language has
    /// no localization in `base`.
    public static func bundle(for base: Bundle) -> Bundle? {
        guard let language = effectiveLanguage else { return nil }
        let cacheKey = base.bundlePath + "|" + language
        if let cached = state.withLock({ $0.bundles[cacheKey] }) { return cached }
        let candidates = [language, String(language.prefix(2)), "en"]
        for candidate in candidates {
            if let path = base.path(forResource: candidate, ofType: "lproj"), let bundle = Bundle(path: path) {
                state.withLock { $0.bundles[cacheKey] = bundle }
                return bundle
            }
        }
        return nil
    }

    /// Runs `body` with the given language forced for all MacExplorer lookups in this task.
    public static func withLanguage<T>(_ language: String, _ body: () throws -> T) rethrows -> T {
        try $language.withValue(language, operation: body)
    }

    /// Async variant of ``withLanguage(_:_:)``.
    public nonisolated(nonsending) static func withLanguage<T>(_ language: String, _ body: nonisolated(nonsending) () async throws -> T) async rethrows -> T {
        try await $language.withValue(language, operation: body)
    }
}
