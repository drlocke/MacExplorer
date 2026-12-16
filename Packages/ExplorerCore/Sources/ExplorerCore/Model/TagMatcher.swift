import Foundation

/// Finder tag matching rules (SEARCH-G013), shared by the Spotlight predicate builder and the
/// in-memory evaluator.
///
/// 1. Membership: the item has a tag with the same name (case- and normalization-insensitive,
///    diacritic-sensitive: "Grun" ≠ "Grün"), or the *legacy clause* applies: the query tag's
///    color is 1–7, its name equals the color name in the UI language or in English ("Rot",
///    "Red") and the item is a label-only file with that color.
/// 2. Canonical spelling: a view opened from a differently spelled tag resolves to the registry
///    entry; without one the first occurrence's spelling is used.
/// 3. Tags in other languages stay separate ("Red" is not "Rot").
/// 4. `*`, `?`, `"` and `\` in names match literally.
/// 5. Saved-search query strings escape `"` and `\`; names with `*` or `?` have no exact query form.
public enum TagMatcher {
    /// Whether two tag names are the same tag.
    public static func namesMatch(_ lhs: String, _ rhs: String) -> Bool {
        TagRef(name: lhs).normalizedName == TagRef(name: rhs).normalizedName
    }

    /// The localized Finder color name ("Red" / „Rot“), `nil` for `.none`. `language` forces a
    /// language ("en"); `nil` uses the UI language.
    public static func colorName(for color: TagColor, language: String? = nil) -> String? {
        guard color != .none else { return nil }
        let lookup: () -> String = {
            switch color {
            case .none: ""
            case .gray: loc("property.tags.color.gray")
            case .green: loc("property.tags.color.green")
            case .purple: loc("property.tags.color.purple")
            case .blue: loc("property.tags.color.blue")
            case .yellow: loc("property.tags.color.yellow")
            case .red: loc("property.tags.color.red")
            case .orange: loc("property.tags.color.orange")
            }
        }
        if let language { return LocalizationOverride.withLanguage(language) { lookup() } }
        return lookup()
    }

    /// Whether the legacy color-label clause applies to a query tag (rule 1).
    public static func usesLegacyLabelClause(_ tag: TagRef) -> Bool {
        guard tag.color != .none else { return false }
        let names = [colorName(for: tag.color), colorName(for: tag.color, language: "en")].compactMap { $0 }
        return names.contains { namesMatch($0, tag.name) }
    }

    /// Whether an item with `tags` (and, for label-only files, the Finder label `legacyLabel`)
    /// belongs to the view of `tag`.
    public static func matches(tags: [FinderTag], legacyLabel: TagColor? = nil, tag: TagRef) -> Bool {
        let target = tag.normalizedName
        if tags.contains(where: { $0.reference.normalizedName == target }) { return true }
        guard let legacyLabel, legacyLabel != .none, legacyLabel == tag.color else { return false }
        return usesLegacyLabelClause(tag)
    }

    /// Whether `item` belongs to the view of `tag`.
    public static func matches(_ item: FileItem, tag: TagRef, legacyLabel: TagColor? = nil) -> Bool {
        matches(tags: item.tags, legacyLabel: legacyLabel, tag: tag)
    }

    /// The canonical tag for a spelling (rule 2): the registry entry with the same name, else
    /// the first occurrence among `occurrences`, else the spelling itself.
    public static func canonicalTag(for name: String, color: TagColor = .none, registry: [TagRef], occurrences: [String] = []) -> TagRef {
        let normalized = TagRef(name: name).normalizedName
        if let entry = registry.first(where: { $0.normalizedName == normalized }) { return entry }
        if let first = occurrences.first(where: { TagRef(name: $0).normalizedName == normalized }) {
            return TagRef(name: first, color: color)
        }
        return TagRef(name: name, color: color)
    }

    /// The tag name escaped for a Spotlight query string (`"` and `\` get a backslash), `nil`
    /// when the name contains `*` or `?`, which a query string cannot express exactly (rule 5).
    public static func escapedForQueryString(_ name: String) -> String? {
        guard !name.contains("*"), !name.contains("?") else { return nil }
        var result = ""
        for character in name {
            if character == "\"" || character == "\\" { result.append("\\") }
            result.append(character)
        }
        return result
    }

    /// The saved-search query of a tag view (`kMDItemUserTags == "Rot"c`: case-insensitive,
    /// diacritic-sensitive), `nil` when the tag can only be saved with the MacExplorer tag key.
    /// The legacy label clause is evaluated in memory (``matches(tags:legacyLabel:tag:)``),
    /// because label-only files cannot be told apart from tagged files in a query string.
    public static func savedSearchQuery(for tag: TagRef) -> String? {
        guard let escaped = escapedForQueryString(tag.name.precomposedStringWithCanonicalMapping) else { return nil }
        return "kMDItemUserTags == \"\(escaped)\"c"
    }
}
