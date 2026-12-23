import Foundation

/// A placeholder of subfolder, name and message patterns (RULE-005).
public enum RulePlaceholder: String, Hashable, Sendable, CaseIterable {
    case name, `extension`, kind, date, year, month, day, source, tag, firstLetter

    /// "Year", "Kind", "Website" … (the Insert menu).
    public var title: String {
        switch self {
        case .name: loc("rules.placeholder.name")
        case .extension: loc("rules.placeholder.extension")
        case .kind: loc("rules.placeholder.kind")
        case .date: loc("rules.placeholder.date")
        case .year: loc("rules.placeholder.year")
        case .month: loc("rules.placeholder.month")
        case .day: loc("rules.placeholder.day")
        case .source: loc("rules.placeholder.source")
        case .tag: loc("rules.placeholder.tag")
        case .firstLetter: loc("rules.placeholder.firstLetter")
        }
    }

    /// The stored form, the same in every language.
    var token: String { "{" + rawValue + "}" }
    /// The form the user sees and types, in the language of the app.
    public var displayToken: String { "{" + title + "}" }

    /// The folder name when an item has no value.
    var folderFallback: String {
        switch self {
        case .extension: loc("rules.placeholder.none.extension")
        case .source: loc("rules.placeholder.none.source")
        case .tag: loc("rules.placeholder.none.tag")
        default: loc("rules.placeholder.none")
        }
    }
}

/// Text with placeholders: `{year}/{month}` for a subfolder, `{date} {name}` for a name.
///
/// ``text`` is stored and language-neutral; ``displayText`` shows the placeholders in the
/// user's language (`{Jahr}/{Monat}`). Values never add path separators, so a file name cannot
/// lead out of the target folder.
public struct RulePattern: Hashable, Sendable {
    /// The stored text.
    public var text: String

    /// A pattern from its stored form.
    public init(_ text: String) {
        self.text = text
    }

    /// A pattern from what the user typed: placeholders are recognized in the app's language and
    /// in their stored form, whatever the case.
    public init(displayText: String) {
        var text = displayText
        for placeholder in RulePlaceholder.allCases {
            text = text.replacingOccurrences(of: placeholder.displayToken, with: placeholder.token, options: .caseInsensitive)
            text = text.replacingOccurrences(of: placeholder.token, with: placeholder.token, options: .caseInsensitive)
        }
        self.text = text
    }

    /// The pattern as the user reads it.
    public var displayText: String {
        RulePlaceholder.allCases.reduce(text) { $0.replacingOccurrences(of: $1.token, with: $1.displayToken) }
    }

    /// The placeholders in the pattern.
    public var placeholders: Set<RulePlaceholder> { Set(RulePlaceholder.allCases.filter { text.contains($0.token) }) }

    // MARK: Presets

    /// One folder per year.
    public static let year = RulePattern("{year}")
    /// A folder per year with a folder per month inside.
    public static let yearAndMonth = RulePattern("{year}/{month}")
    /// One folder per month ("2026-07").
    public static let month = RulePattern("{year}-{month}")
    /// One folder per kind.
    public static let kind = RulePattern("{kind}")
    /// One folder per file name extension.
    public static let fileExtension = RulePattern("{extension}")
    /// One folder per website the files came from.
    public static let source = RulePattern("{source}")
    /// The date before the name.
    public static let dateAndName = RulePattern("{date} {name}")

    /// The ready-made subfolder patterns with their titles, in menu order.
    public static var subfolderPresets: [(pattern: RulePattern, title: String)] {
        [
            (.yearAndMonth, loc("rules.preset.yearAndMonth")), (.month, loc("rules.preset.month")), (.year, loc("rules.preset.year")),
            (.kind, loc("rules.preset.kind")), (.fileExtension, loc("rules.preset.extension")), (.source, loc("rules.preset.source")),
        ]
    }

    // MARK: Values

    /// The values an item gives the placeholders.
    public struct Values: Hashable, Sendable {
        /// The display name without its extension.
        public var name: String
        /// The extension without the dot.
        public var fileExtension: String
        /// The folder name of the kind.
        public var kind: String
        /// The item's date.
        public var date: Date
        /// The website the item was downloaded from.
        public var source: String
        /// The first tag.
        public var tag: String

        /// Values.
        public init(name: String, fileExtension: String = "", kind: String = "", date: Date, source: String = "", tag: String = "") {
            self.name = name
            self.fileExtension = fileExtension
            self.kind = kind
            self.date = date
            self.source = source
            self.tag = tag
        }
    }

    /// The names of the subfolders, outermost first; never empty names, `.` or `..`.
    public func folderComponents(_ values: Values, calendar: Calendar) -> [String] {
        text.split(separator: "/").compactMap { part in
            let expanded = Self.expand(String(part), values, calendar: calendar) { $0.folderFallback }
            let name = Self.safeName(expanded)
            return name.isEmpty ? nil : name
        }
    }

    /// The text with every value filled in; a missing value is left out. Separators in the
    /// result become dashes when `isName`.
    public func expanded(_ values: Values, calendar: Calendar, isName: Bool) -> String {
        let expanded = Self.expand(text, values, calendar: calendar) { _ in "" }
        return isName ? Self.safeName(expanded) : expanded.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A display name without path separators, control characters and leading dots (a rule never
    /// hides an item).
    static func safeName(_ text: String) -> String {
        var name = String(text.map { $0 == "/" || $0 == ":" || $0.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) } ? "-" : $0 })
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        while name.hasPrefix(".") { name.removeFirst() }
        return NameGenerator.truncated(name, toBytes: 200).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func expand(_ text: String, _ values: Values, calendar: Calendar, fallback: (RulePlaceholder) -> String) -> String {
        var result = ""
        var rest = Substring(text)
        // One pass from left to right: a file name that contains "{year}" stays as it is.
        while let open = rest.firstIndex(of: "{") {
            result += rest[..<open]
            rest = rest[open...]
            guard let placeholder = RulePlaceholder.allCases.first(where: { rest.hasPrefix($0.token) }) else {
                result.append(rest.removeFirst())
                continue
            }
            let value = safeName(self.value(placeholder, values, calendar: calendar))
            result += value.isEmpty ? fallback(placeholder) : value
            rest = rest.dropFirst(placeholder.token.count)
        }
        return result + rest
    }

    private static func value(_ placeholder: RulePlaceholder, _ values: Values, calendar: Calendar) -> String {
        let day = calendar.dateComponents([.year, .month, .day], from: values.date)
        func number(_ value: Int?, digits: Int) -> String { RenamePlan.padded(value ?? 0, digits: digits) }
        switch placeholder {
        case .name: return values.name
        case .extension: return values.fileExtension
        case .kind: return values.kind
        case .date: return "\(number(day.year, digits: 4))-\(number(day.month, digits: 2))-\(number(day.day, digits: 2))"
        case .year: return number(day.year, digits: 4)
        case .month: return number(day.month, digits: 2)
        case .day: return number(day.day, digits: 2)
        case .source: return values.source
        case .tag: return values.tag
        case .firstLetter: return values.name.first { $0.isLetter || $0.isNumber }.map { String($0).uppercased() } ?? ""
        }
    }
}
