import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// Hit highlighting in search results (SRCH-024): the ranges of the positive name terms of the
/// tab's query in a displayed name — the same matcher that produced the hit (``AQSEvaluator``
/// with the tab's name-matching and diacritics settings, on the NFC display name, so a name
/// stored as `AC:DC.txt` highlights "AC/DC") — drawn bold and underlined on the find-highlight
/// colour with dark text, which keeps 4.5:1 contrast in light and dark mode. Off with
/// `search.highlightMatches` = false and outside searches.
struct HitHighlighter: Sendable {
    /// The query text the highlighter was built for.
    let query: String
    private let evaluator: AQSEvaluator

    /// A highlighter for a query (`nil` when the query has no name terms).
    init?(query: String, settings: AppSettings) {
        let parser = AQSParser(language: .current, locale: LocalizationOverride.formattingLocale)
        let parsed = parser.parse(query)
        guard !parsed.positiveTerms.isEmpty else { return nil }
        self.query = query
        evaluator = AQSEvaluator(query: parsed, options: AQSEvaluator.Options(
            nameMatching: settings[AppSettings.Keys.searchNameMatching],
            distinguishesDiacritics: settings[AppSettings.Keys.searchDistinguishDiacritics],
            showsFileNameExtensions: settings[AppSettings.Keys.viewShowFileNameExtensions]
        ))
    }

    /// The highlighter of a tab: its search query while a search is shown and
    /// `search.highlightMatches` is on.
    @MainActor
    static func current(for tab: TabModel) -> HitHighlighter? {
        guard tab.app.settings[AppSettings.Keys.searchHighlightMatches], case .search(let request) = tab.location else { return nil }
        return HitHighlighter(query: request.query, settings: tab.app.settings)
    }

    /// The highlighted ranges of a displayed name (UTF-16, merged, in order).
    func ranges(in text: String) -> [NSRange] {
        let found = evaluator.nameHighlightRanges(in: text).map { NSRange($0, in: text) }
        var merged: [NSRange] = []
        for range in found.sorted(by: { $0.location < $1.location }) {
            if let last = merged.last, range.location <= NSMaxRange(last) {
                merged[merged.count - 1] = NSRange(location: last.location, length: max(NSMaxRange(last), NSMaxRange(range)) - last.location)
            } else {
                merged.append(range)
            }
        }
        return merged
    }

    /// The attributes of a highlighted range over the base font: bold and underlined in every
    /// setting (the hit never depends on colour alone, A11Y-G092), on the find-highlight
    /// background with dark text.
    static func highlightAttributes(font: NSFont) -> [NSAttributedString.Key: Any] {
        [
            .font: NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask),
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .backgroundColor: Theme.hitHighlightFill,
            .foregroundColor: Theme.hitHighlightText,
        ]
    }

    /// `text` with the ranges applied over the base attributes.
    static func attributedString(_ text: String, ranges: [NSRange], attributes: [NSAttributedString.Key: Any]) -> NSAttributedString {
        let result = NSMutableAttributedString(string: text, attributes: attributes)
        guard !ranges.isEmpty else { return result }
        let font = attributes[.font] as? NSFont ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let highlight = highlightAttributes(font: font)
        let length = result.length
        for range in ranges where range.location < length {
            result.addAttributes(highlight, range: NSRange(location: range.location, length: min(range.length, length - range.location)))
        }
        return result
    }
}

extension BrowserContext {
    /// The hit highlighter of the tab's search (rebuilt when the query or the settings change).
    var hitHighlighter: HitHighlighter? {
        guard app.settings[AppSettings.Keys.searchHighlightMatches], case .search(let request) = tab.location else {
            cachedHighlighter = nil
            return nil
        }
        let key = HighlighterKey(query: request.query, nameMatching: setting(AppSettings.Keys.searchNameMatching),
                                 diacritics: setting(AppSettings.Keys.searchDistinguishDiacritics),
                                 extensions: setting(AppSettings.Keys.viewShowFileNameExtensions), language: LocalizationOverride.language)
        if let cachedHighlighter, cachedHighlighter.key == key { return cachedHighlighter.highlighter }
        let highlighter = HitHighlighter(query: request.query, settings: app.settings)
        cachedHighlighter = (key, highlighter)
        return highlighter
    }
}

/// What a cached highlighter depends on.
struct HighlighterKey: Hashable {
    var query: String
    var nameMatching: AppSettings.NameMatching
    var diacritics: Bool
    var extensions: Bool
    var language: String?
}
