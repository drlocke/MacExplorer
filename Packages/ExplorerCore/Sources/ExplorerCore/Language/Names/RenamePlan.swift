import Foundation

/// The rules of the Batch Rename sheet and their live preview (OPS-094).
///
/// A plan is an ordered list of rules. Each rule transforms the name of every item; the result
/// is validated for the destination (``NameValidator``), checked for duplicates inside the batch
/// and for collisions with items outside the selection. The sheet disables *Rename* while any row
/// is invalid; the execution itself is a journaled two-phase rename in ExplorerOperations.
///
/// Rules work on the *base name* (the name without its last extension, OPS-006 split rule)
/// unless a rule says otherwise; folders have no extension. All names are display names.
/// Generated names that contain `:` are refused (NAV-G005 rule 4).
public struct RenamePlan: Hashable, Codable, Sendable {
    /// Which part of a name a rule changes.
    public enum Target: String, Hashable, Codable, Sendable {
        /// The base name without the extension (default).
        case baseName
        /// The extension only.
        case pathExtension
        /// The whole name including the extension.
        case wholeName
    }

    /// Replace Text: find a string (or a regular expression) and replace it.
    public struct ReplaceText: Hashable, Codable, Sendable {
        /// The text to find (a pattern when ``usesRegularExpression`` is on).
        public var find: String
        /// The replacement text.
        public var replacement: String
        /// Whether matching respects letter case (off by default, like Finder).
        public var isCaseSensitive: Bool
        /// Interpret `find` as an `NSRegularExpression` pattern; `replacement` may use `$1` …
        public var usesRegularExpression: Bool
        /// Replace every occurrence (default) or only the first one.
        public var replacesAllOccurrences: Bool
        /// The part of the name the rule changes.
        public var target: Target

        /// A Replace Text rule; the defaults replace every case-insensitive occurrence in the base name.
        public init(
            find: String,
            replacement: String,
            isCaseSensitive: Bool = false,
            usesRegularExpression: Bool = false,
            replacesAllOccurrences: Bool = true,
            target: Target = .baseName
        ) {
            self.find = find
            self.replacement = replacement
            self.isCaseSensitive = isCaseSensitive
            self.usesRegularExpression = usesRegularExpression
            self.replacesAllOccurrences = replacesAllOccurrences
            self.target = target
        }
    }

    /// Where added text or a number goes.
    public enum Position: String, Hashable, Codable, Sendable {
        /// Before the base name.
        case beforeName
        /// After the base name (default).
        case afterName
    }

    /// Add Text: put text before or after the base name.
    public struct AddText: Hashable, Codable, Sendable {
        /// The text to add.
        public var text: String
        /// Where the text goes.
        public var position: Position

        /// An Add Text rule.
        public init(text: String, position: Position = .afterName) {
            self.text = text
            self.position = position
        }
    }

    /// Format: replace the base name by a custom text plus an index, a counter or a date.
    public struct Format: Hashable, Codable, Sendable {
        /// What follows the custom text.
        public enum Style: String, Hashable, Codable, Sendable {
            /// Custom text + index starting at ``startNumber`` with ``minimumDigits`` digits.
            case nameAndIndex
            /// Custom text + a five-digit counter starting at ``startNumber`` (Finder).
            case nameAndCounter
            /// Custom text + the item's date formatted with ``dateFormat``.
            case nameAndDate
        }

        /// What follows the custom text.
        public var style: Style
        /// The new base text ("Name" in "Name 001"); empty keeps the original base name.
        public var customText: String
        /// Where the number or date goes relative to the custom text.
        public var position: Position
        /// The first index or counter value.
        public var startNumber: Int
        /// Zero padding of the index (1 = no padding).
        public var minimumDigits: Int
        /// Between the custom text and the number or date.
        public var separator: String
        /// A `DateFormatter` pattern for ``Style/nameAndDate``.
        public var dateFormat: String

        /// A Format rule; `minimumDigits` below 1 is raised to 1.
        public init(
            style: Style = .nameAndIndex,
            customText: String,
            position: Position = .afterName,
            startNumber: Int = 1,
            minimumDigits: Int = 1,
            separator: String = " ",
            dateFormat: String = "yyyy-MM-dd"
        ) {
            self.style = style
            self.customText = customText
            self.position = position
            self.startNumber = startNumber
            self.minimumDigits = max(1, minimumDigits)
            self.separator = separator
            self.dateFormat = dateFormat
        }
    }

    /// Change the letter case.
    public struct ChangeCase: Hashable, Codable, Sendable {
        /// The case transformations of Finder's Batch Rename.
        public enum Mode: String, Hashable, Codable, Sendable {
            /// Every letter lower case.
            case lowercase
            /// Every letter upper case.
            case uppercase
            /// Every word capitalized ("Annual Report").
            case titleCase
            /// First letter upper case, the rest lower case ("Annual report").
            case sentenceCase
        }

        /// The case transformation.
        public var mode: Mode
        /// The part of the name the rule changes.
        public var target: Target

        /// A Change Case rule.
        public init(mode: Mode, target: Target = .baseName) {
            self.mode = mode
            self.target = target
        }
    }

    /// One transformation step.
    public enum Rule: Hashable, Codable, Sendable {
        /// Replace Text.
        case replaceText(ReplaceText)
        /// Add Text.
        case addText(AddText)
        /// Format (custom text plus index, counter or date).
        case format(Format)
        /// Change Case.
        case changeCase(ChangeCase)
    }

    /// An item to rename, in view order.
    public struct Item: Hashable, Sendable {
        /// The current display name including the extension.
        public var name: String
        /// Whether the item is a folder (folders have no extension).
        public var isFolder: Bool
        /// The date used by ``Format/Style/nameAndDate`` (for example the creation date).
        public var date: Date?

        /// An item.
        public init(name: String, isFolder: Bool = false, date: Date? = nil) {
            self.name = name
            self.isFolder = isFolder
            self.date = date
        }
    }

    /// A problem in one preview row.
    public enum Issue: Hashable, Sendable {
        /// The new name is not valid on the destination.
        case invalidName([NameValidator.Issue])
        /// Two items of the batch would get the same name.
        case duplicateInBatch
        /// An item outside the selection already has the name.
        case conflictsWithExistingItem
        /// The regular expression cannot be compiled.
        case invalidPattern
    }

    /// One row of the preview table (old name → new name).
    public struct Row: Hashable, Sendable {
        /// The current name.
        public var original: String
        /// The name after the rules.
        public var proposed: String
        /// The problems of the proposed name (empty = valid).
        public var issues: [Issue]

        /// Whether the rules change the name (not only its normalization).
        public var isChanged: Bool { !NameValidator.isSameName(original, proposed) }
        /// Whether the row has no problem.
        public var isValid: Bool { issues.isEmpty }
    }

    /// The whole preview.
    public struct Preview: Hashable, Sendable {
        /// One row per item, in batch order.
        public var rows: [Row]
        /// *Rename* is enabled: no row has a problem and at least one name changes.
        public var canRename: Bool { rows.allSatisfy(\.isValid) && rows.contains(where: \.isChanged) }
    }

    /// The rules in the order they apply.
    public var rules: [Rule]

    /// A plan.
    public init(rules: [Rule] = []) {
        self.rules = rules
    }

    // MARK: - Applying

    /// The new name of the item at `index` of the batch (before validation).
    public func proposedName(for item: Item, at index: Int, locale: Locale = .autoupdatingCurrent, timeZone: TimeZone = .autoupdatingCurrent) throws -> String {
        var name = item.name
        for rule in rules {
            name = try Self.apply(rule, to: name, isFolder: item.isFolder, index: index, date: item.date, locale: locale, timeZone: timeZone)
        }
        return name
    }

    /// Computes every new name and checks it.
    ///
    /// - Parameters:
    ///   - items: the selection in view order.
    ///   - nameRules: the rules of the folder's volume.
    ///   - isTaken: whether an item *outside* the selection has the name (a file-system probe).
    public func preview(
        items: [Item],
        nameRules: NameValidator.NameRules = .apfs,
        locale: Locale = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent,
        isTaken: (String) -> Bool = { _ in false }
    ) -> Preview {
        var rows: [Row] = []
        var patternFailed = false
        for (index, item) in items.enumerated() {
            do {
                let proposed = try proposedName(for: item, at: index, locale: locale, timeZone: timeZone)
                rows.append(Row(original: item.name, proposed: proposed, issues: []))
            } catch {
                patternFailed = true
                rows.append(Row(original: item.name, proposed: item.name, issues: [.invalidPattern]))
            }
        }
        guard !patternFailed else {
            return Preview(rows: rows.map { Row(original: $0.original, proposed: $0.original, issues: [.invalidPattern]) })
        }
        for index in rows.indices {
            let row = rows[index]
            guard row.isChanged else { continue }
            let validation = NameValidator.validate(
                row.proposed,
                rules: nameRules,
                isFolder: items[index].isFolder,
                originalName: row.original,
                isGenerated: true
            )
            if !validation.errors.isEmpty {
                rows[index].issues.append(.invalidName(validation.errors))
            }
            let collides = rows.indices.contains { other in
                other != index && NameValidator.namesCollide(rows[other].proposed, row.proposed, isCaseSensitive: nameRules.isCaseSensitive)
            }
            if collides {
                rows[index].issues.append(.duplicateInBatch)
            } else if isTaken(row.proposed) {
                rows[index].issues.append(.conflictsWithExistingItem)
            }
        }
        return Preview(rows: rows)
    }

    /// The preview of a Windows multiple rename (OPS-091): every item gets the typed name plus
    /// ` (n)` numbered from (1) in view order and keeps its own extension (see
    /// ``NameGenerator/multiRenameNames(typedName:focusedItemName:items:showsExtensions:isTaken:)``);
    /// every generated name is validated for the destination.
    public static func multipleRenamePreview(
        typedName: String,
        focusedItemName: String,
        items: [Item],
        showsExtensions: Bool,
        nameRules: NameValidator.NameRules = .apfs,
        isTaken: (String) -> Bool = { _ in false }
    ) -> Preview {
        let generated = NameGenerator(style: .windows).multiRenameNames(
            typedName: typedName,
            focusedItemName: focusedItemName,
            items: items.map { NameGenerator.MultiRenameItem(name: $0.name, isFolder: $0.isFolder) },
            showsExtensions: showsExtensions,
            isTaken: isTaken
        )
        let rows = zip(items, generated).map { item, name in
            let validation = NameValidator.validate(name, rules: nameRules, isFolder: item.isFolder, originalName: item.name, isGenerated: true)
            return Row(original: item.name, proposed: name, issues: validation.errors.isEmpty ? [] : [.invalidName(validation.errors)])
        }
        return Preview(rows: rows)
    }

    // MARK: - Rules

    static func apply(_ rule: Rule, to name: String, isFolder: Bool, index: Int, date: Date?, locale: Locale, timeZone: TimeZone) throws -> String {
        let (base, ext) = NameGenerator.split(name, isFolder: isFolder)
        func rejoin(_ newBase: String, _ newExtension: String?) -> String {
            guard let newExtension, !newExtension.isEmpty else { return newBase }
            return newBase + "." + newExtension
        }
        switch rule {
        case .replaceText(let replace):
            guard !replace.find.isEmpty else { return name }
            switch replace.target {
            case .baseName: return rejoin(try replaceText(in: base, replace), ext)
            case .pathExtension: return rejoin(base, try ext.map { try replaceText(in: $0, replace) })
            case .wholeName: return try replaceText(in: name, replace)
            }
        case .addText(let add):
            switch add.position {
            case .beforeName: return rejoin(add.text + base, ext)
            case .afterName: return rejoin(base + add.text, ext)
            }
        case .format(let format):
            let text = format.customText.isEmpty ? base : format.customText
            let token: String
            switch format.style {
            case .nameAndIndex:
                token = padded(format.startNumber + index, digits: format.minimumDigits)
            case .nameAndCounter:
                token = padded(format.startNumber + index, digits: 5)
            case .nameAndDate:
                let formatter = DateFormatter()
                formatter.locale = locale
                formatter.timeZone = timeZone
                formatter.dateFormat = format.dateFormat
                token = date.map { formatter.string(from: $0) } ?? ""
            }
            let joined: String
            if token.isEmpty {
                joined = text
            } else {
                joined = format.position == .afterName ? text + format.separator + token : token + format.separator + text
            }
            return rejoin(joined, ext)
        case .changeCase(let change):
            switch change.target {
            case .baseName: return rejoin(changeCase(base, change.mode, locale: locale), ext)
            case .pathExtension: return rejoin(base, ext.map { changeCase($0, change.mode, locale: locale) })
            case .wholeName: return changeCase(name, change.mode, locale: locale)
            }
        }
    }

    static func replaceText(in text: String, _ rule: ReplaceText) throws -> String {
        if rule.usesRegularExpression {
            let expression = try NSRegularExpression(pattern: rule.find, options: rule.isCaseSensitive ? [] : [.caseInsensitive])
            let range = NSRange(text.startIndex..., in: text)
            if rule.replacesAllOccurrences {
                return expression.stringByReplacingMatches(in: text, range: range, withTemplate: rule.replacement)
            }
            guard let match = expression.firstMatch(in: text, range: range), let matchRange = Range(match.range, in: text) else { return text }
            let replacement = expression.replacementString(for: match, in: text, offset: 0, template: rule.replacement)
            return text.replacingCharacters(in: matchRange, with: replacement)
        }
        let options: String.CompareOptions = rule.isCaseSensitive ? [.literal] : [.caseInsensitive]
        if rule.replacesAllOccurrences {
            return text.replacingOccurrences(of: rule.find, with: rule.replacement, options: options)
        }
        guard let range = text.range(of: rule.find, options: options) else { return text }
        return text.replacingCharacters(in: range, with: rule.replacement)
    }

    static func changeCase(_ text: String, _ mode: ChangeCase.Mode, locale: Locale) -> String {
        switch mode {
        case .lowercase:
            return text.lowercased(with: locale)
        case .uppercase:
            return text.uppercased(with: locale)
        case .titleCase:
            return text.capitalized(with: locale)
        case .sentenceCase:
            let lower = text.lowercased(with: locale)
            guard let first = lower.first else { return lower }
            return String(first).uppercased(with: locale) + lower.dropFirst()
        }
    }

    static func padded(_ number: Int, digits: Int) -> String {
        let text = String(abs(number))
        let padding = String(repeating: "0", count: max(0, digits - text.count))
        return (number < 0 ? "-" : "") + padding + text
    }
}
