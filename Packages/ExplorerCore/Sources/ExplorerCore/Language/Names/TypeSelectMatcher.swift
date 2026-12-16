import Foundation

/// The matching and timing rules of type-ahead selection (NAV-093, VIEW-187, NAV-G006).
///
/// `TypeSelectMatcher` is the pure core of the browser's `TypeSelectController`: it keeps the
/// typed prefix, decides when a pause starts a new prefix and finds the item to select.
///
/// - The prefix is matched against the *displayed* names in display order, ignoring case and
///   diacritics (`range(of:options: [.anchored, .caseInsensitive, .diacriticInsensitive])`).
/// - A typed `:` counts as `/`, because display names never contain `:` (NAV-G006).
/// - A new or extended prefix is always searched from the first item, never from the focused
///   item (Appendix A §3.1).
/// - Repeating one character cycles through the items that start with it, beginning after the
///   focused item and wrapping around.
/// - Characters typed within ``delay`` extend the prefix; after a longer pause a new prefix
///   starts (`accessibility.typeAheadDelay`, default 1.0 s, 0.5–5.0 s).
public struct TypeSelectMatcher: Hashable, Sendable {
    /// The default type-ahead delay in seconds.
    public static let defaultDelay: TimeInterval = 1.0
    /// The allowed range of `accessibility.typeAheadDelay`.
    public static let delayRange: ClosedRange<TimeInterval> = 0.5...5.0

    /// The pause after which typing starts a new prefix.
    public var delay: TimeInterval
    /// The prefix typed so far (after `:` → `/` mapping).
    public private(set) var prefix: String = ""
    /// The time of the last accepted keystroke.
    public private(set) var lastInputTime: TimeInterval?

    /// A matcher; the delay is clamped to the allowed range.
    public init(delay: TimeInterval = TypeSelectMatcher.defaultDelay) {
        self.delay = min(max(delay, Self.delayRange.lowerBound), Self.delayRange.upperBound)
    }

    /// Whether a prefix is being typed at `time`: Space is then added to the prefix instead of
    /// opening Quick Look.
    public func isTyping(at time: TimeInterval) -> Bool {
        guard let lastInputTime, !prefix.isEmpty else { return false }
        return time - lastInputTime <= delay
    }

    /// Forgets the prefix (focus change, navigation, Escape).
    public mutating func reset() {
        prefix = ""
        lastInputTime = nil
    }

    /// Handles typed characters (`event.characters`, already composed) and returns the index of
    /// the item to select, or `nil` when nothing matches (the selection stays unchanged).
    ///
    /// - Parameters:
    ///   - characters: the typed text; control characters are ignored.
    ///   - time: a monotonic timestamp in seconds (for example `ProcessInfo.systemUptime`).
    ///   - names: the displayed names of the visible items in display order (items inside
    ///     collapsed groups excluded, hidden extensions not included).
    ///   - focusedIndex: the focused item, used only when one character is repeated.
    public mutating func handle(_ characters: String, at time: TimeInterval, names: [String], focusedIndex: Int?) -> Int? {
        let typed = String(characters.filter { character in
            !character.unicodeScalars.allSatisfy { $0.properties.generalCategory == .control }
        }).replacingOccurrences(of: ":", with: "/")
        guard !typed.isEmpty else { return nil }
        if let lastInputTime, time - lastInputTime <= delay {
            prefix += typed
        } else {
            prefix = typed
        }
        lastInputTime = time

        if prefix.count > 1, let repeated = Self.repeatedCharacter(of: prefix) {
            // Cycling: one character typed several times.
            if let index = Self.nextMatch(for: String(repeated), in: names, after: focusedIndex) {
                return index
            }
        }
        return Self.firstMatch(for: prefix, in: names)
    }

    /// Whether `name` starts with `prefix` under the type-ahead rules.
    public static func matches(_ name: String, prefix: String) -> Bool {
        let prefix = prefix.replacingOccurrences(of: ":", with: "/")
        guard !prefix.isEmpty else { return false }
        return name.precomposedStringWithCanonicalMapping.range(
            of: prefix.precomposedStringWithCanonicalMapping,
            options: [.anchored, .caseInsensitive, .diacriticInsensitive]
        ) != nil
    }

    /// The first item in display order that starts with `prefix`.
    public static func firstMatch(for prefix: String, in names: [String]) -> Int? {
        names.firstIndex { matches($0, prefix: prefix) }
    }

    /// The next item after `index` (wrapping around) that starts with `prefix`; without a focused
    /// item, the first match.
    public static func nextMatch(for prefix: String, in names: [String], after index: Int?) -> Int? {
        guard !names.isEmpty else { return nil }
        guard let index, names.indices.contains(index) else { return firstMatch(for: prefix, in: names) }
        for offset in 1...names.count {
            let candidate = (index + offset) % names.count
            if matches(names[candidate], prefix: prefix) { return candidate }
        }
        return nil
    }

    /// The character when `text` consists of one character repeated (`"rrr"` → `r`), compared
    /// case- and diacritic-insensitively.
    static func repeatedCharacter(of text: String) -> Character? {
        guard let first = text.first else { return nil }
        let folded = String(first).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        for character in text.dropFirst() where String(character).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) != folded {
            return nil
        }
        return first
    }
}
