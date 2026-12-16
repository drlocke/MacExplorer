import ExplorerCore
import Foundation

/// The bundled help (MAC-G084, plan §11): `Help/<language>/<page>.html` in the app's resources
/// with a topic index `Help/<language>/topics.json` for the Help menu's search field.
///
/// The help is English only (decision D-61): every app language shows the English pages, whose
/// generated parts (menu paths, chords; ``HelpGeneratedContent``) follow the app's language and
/// the keyboard layout. The folder structure keeps one sub-folder per language, so a translation
/// can be added later by adding its folder and its code to ``languages``; a language without
/// help pages falls back to English, and so does a page that a language lacks.
nonisolated struct HelpLibrary: Sendable {
    /// One entry of the topic index.
    struct Topic: Codable, Hashable, Sendable {
        /// The stable identity (also the help anchor callers pass, for example `search-syntax`).
        var id: String
        /// The localized title shown in the Help menu's search results.
        var title: String
        /// The page file name without extension (`index`, `search` …).
        var page: String
        /// The anchor inside the page (`nil` = the top of the page).
        var anchor: String?
        /// Further words the search matches (localized).
        var keywords: [String] = []

        init(id: String, title: String, page: String, anchor: String? = nil, keywords: [String] = []) {
            self.id = id
            self.title = title
            self.page = page
            self.anchor = anchor
            self.keywords = keywords
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(String.self, forKey: .id)
            title = try container.decode(String.self, forKey: .title)
            page = try container.decode(String.self, forKey: .page)
            anchor = try container.decodeIfPresent(String.self, forKey: .anchor)
            keywords = try container.decodeIfPresent([String].self, forKey: .keywords) ?? []
        }
    }

    /// The help languages; the first is the fallback (D-61: English only).
    static let languages = ["en"]
    /// The start page.
    static let startPage = "index"
    /// The file name of the topic index.
    static let topicIndexName = "topics.json"

    /// The folder that holds one sub-folder per language.
    let root: URL

    /// A library over a folder.
    init(root: URL) {
        // `Bundle.resourceURL` is relative to the bundle URL; the pages need absolute URLs.
        self.root = root.absoluteURL
    }

    /// The help of the app bundle (`Contents/Resources/Help`).
    static var bundled: HelpLibrary {
        HelpLibrary(root: (Bundle.main.resourceURL ?? Bundle.main.bundleURL).absoluteURL.appending(component: "Help", directoryHint: .isDirectory))
    }

    /// The help language for the app's language: the forced language, else the bundle's
    /// preferred localization; languages without help get English.
    static func language(for appLanguage: String?) -> String {
        guard let appLanguage else { return languages[0] }
        let code = Locale(identifier: appLanguage).language.languageCode?.identifier ?? appLanguage
        return languages.contains(code) ? code : languages[0]
    }

    /// The help language of the running app (a forced `-MacExplorerLanguage` wins).
    static var currentLanguage: String {
        language(for: LocalizationOverride.effectiveLanguage ?? Bundle.main.preferredLocalizations.first)
    }

    /// The file of a page in a language, falling back to English; `nil` when neither exists.
    func pageFile(_ page: String, language: String) -> URL? {
        for candidate in [language, Self.languages[0]] {
            let file = root.appending(components: candidate, page + ".html") // posix-name: bundled help folder and page names
            if FileManager.default.fileExists(atPath: file.path) { return file }
        }
        return nil
    }

    /// The topics of a language (English topics when the language has no index).
    func topics(language: String) -> [Topic] {
        for candidate in [language, Self.languages[0]] {
            let file = root.appending(components: candidate, Self.topicIndexName) // posix-name: bundled help folder and index names
            guard let data = try? Data(contentsOf: file) else { continue }
            do {
                return try JSONDecoder().decode([Topic].self, from: data)
            } catch {
                Log.app.error("The help topic index of \(candidate, privacy: .public) cannot be read: \(ExplorerError.logDescription(of: error), privacy: .public)")
            }
        }
        return []
    }

    /// The URL a help anchor opens: the topic's page at its anchor, else the start page at that
    /// anchor (`nil` anchor = the start page); `nil` when the bundle has no help.
    func url(forAnchor anchor: String?, language: String) -> URL? {
        if let anchor, let topic = topics(language: language).first(where: { $0.id == anchor }) {
            return url(for: topic, language: language)
        }
        guard let file = pageFile(Self.startPage, language: language) else { return nil }
        return Self.url(file, fragment: anchor)
    }

    /// The URL of a topic.
    func url(for topic: Topic, language: String) -> URL? {
        guard let file = pageFile(topic.page, language: language) else { return nil }
        return Self.url(file, fragment: topic.anchor)
    }

    /// A file URL with a fragment.
    static func url(_ file: URL, fragment: String?) -> URL {
        guard let fragment, !fragment.isEmpty, var components = URLComponents(url: file.absoluteURL, resolvingAgainstBaseURL: true) else { return file }
        components.fragment = fragment
        return components.url ?? file
    }

    /// The topics whose title or keywords contain every word of `text` (case- and
    /// diacritic-insensitive), best matches first: title prefix, then title words, then keywords.
    func search(_ text: String, language: String, limit: Int) -> [Topic] {
        let words = text.split(whereSeparator: \.isWhitespace).map { Self.folded(String($0)) }
        guard !words.isEmpty, limit > 0 else { return [] }
        var scored: [(topic: Topic, score: Int, index: Int)] = []
        for (index, topic) in topics(language: language).enumerated() {
            let title = Self.folded(topic.title)
            let keywords = topic.keywords.map(Self.folded)
            var score = 0
            var matchesAll = true
            for word in words {
                if title.hasPrefix(word) {
                    score += 3
                } else if title.split(separator: " ").contains(where: { $0.hasPrefix(word) }) || title.contains(word) {
                    score += 2
                } else if keywords.contains(where: { $0.contains(word) }) {
                    score += 1
                } else {
                    matchesAll = false
                    break
                }
            }
            if matchesAll { scored.append((topic, score, index)) }
        }
        return scored.sorted { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }.prefix(limit).map(\.topic)
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
}
