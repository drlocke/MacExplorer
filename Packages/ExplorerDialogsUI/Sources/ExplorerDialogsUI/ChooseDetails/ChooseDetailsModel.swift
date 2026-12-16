import ExplorerCore
import Foundation

/// The state of the Choose Details sheet (VIEW-022, A11Y-G044): every property that can be a
/// column in the location, the checked ones first in column order, then the others
/// alphabetically (``PropertyCatalog/chooseDetailsList(for:checked:context:locale:)``); Name is
/// checked and cannot be hidden. Widths are clamped to 20–2,000 pt. Pure logic; the sheet
/// renders it and returns ``columns`` on OK (Windows commit semantics).
public struct ChooseDetailsModel: Hashable, Sendable {
    /// One row of the list.
    public struct Row: Hashable, Sendable, Identifiable {
        /// The property.
        public var key: PropertyKey
        /// The localized title.
        public var title: String
        /// Whether the property is a column.
        public var isChecked: Bool
        /// The column width in points.
        public var width: Double
        /// Name can't be hidden.
        public var isLocked: Bool

        public var id: PropertyKey { key }
    }

    /// Every row in list order (checked rows first).
    public private(set) var rows: [Row]
    /// The search text.
    public var searchText: String = ""
    /// The locale of the title search.
    public var locale: Locale

    /// The model for a location's current columns.
    public init(location: Location, columns: [ColumnSetting], context: PropertyCatalog.LocationContext = PropertyCatalog.LocationContext(),
                locale: Locale = .autoupdatingCurrent) {
        self.locale = locale
        let widths = Dictionary(columns.map { ($0.key, $0.width) }, uniquingKeysWith: { first, _ in first })
        let checked = Set(columns.map(\.key)).union([.name])
        let descriptors = PropertyCatalog.chooseDetailsList(for: location, checked: [.name] + columns.map(\.key).filter { $0 != .name },
                                                            context: context, locale: locale)
        rows = descriptors.map { descriptor in
            Row(key: descriptor.key, title: descriptor.title, isChecked: checked.contains(descriptor.key),
                width: widths[descriptor.key] ?? descriptor.defaultWidth, isLocked: descriptor.key == .name)
        }
    }

    /// The rows the search shows (title contains the text, case- and diacritic-insensitive).
    public var visibleRows: [Row] {
        let text = searchText.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return rows }
        return rows.filter { $0.title.range(of: text, options: [.caseInsensitive, .diacriticInsensitive], locale: locale) != nil }
    }

    /// The columns in order with their widths (OK).
    public var columns: [ColumnSetting] {
        rows.filter(\.isChecked).map { ColumnSetting($0.key, width: $0.width) }
    }

    /// The row of a key.
    public func row(_ key: PropertyKey) -> Row? { rows.first { $0.key == key } }

    /// Checks or unchecks a property (Show / Hide / Space). A checked property moves behind the
    /// last checked row; an unchecked one goes back among the others, alphabetically.
    public mutating func setChecked(_ checked: Bool, for key: PropertyKey) {
        guard let index = rows.firstIndex(where: { $0.key == key }), !rows[index].isLocked, rows[index].isChecked != checked else { return }
        var row = rows.remove(at: index)
        row.isChecked = checked
        let lastChecked = rows.lastIndex(where: \.isChecked).map { $0 + 1 } ?? 0
        if checked {
            rows.insert(row, at: lastChecked)
        } else {
            let collation = NaturalCompare(numeric: true, locale: locale)
            let unchecked = rows[lastChecked...]
            let position = unchecked.firstIndex { collation.compare(row.title, $0.title) == .orderedAscending } ?? rows.endIndex
            rows.insert(row, at: position)
        }
    }

    /// Toggles a property.
    public mutating func toggle(_ key: PropertyKey) {
        guard let row = row(key) else { return }
        setChecked(!row.isChecked, for: key)
    }

    /// Whether a checked row can move up / down among the checked rows.
    public func canMove(_ key: PropertyKey, by delta: Int) -> Bool {
        guard let index = rows.firstIndex(where: { $0.key == key }), rows[index].isChecked else { return false }
        let target = index + delta
        return rows.indices.contains(target) && rows[target].isChecked
    }

    /// Move Up / Move Down.
    public mutating func move(_ key: PropertyKey, by delta: Int) {
        guard canMove(key, by: delta), let index = rows.firstIndex(where: { $0.key == key }) else { return }
        rows.swapAt(index, index + delta)
    }

    /// Moves a checked row to the position of another checked row (drag reorder).
    public mutating func move(_ key: PropertyKey, before target: PropertyKey?) {
        guard let from = rows.firstIndex(where: { $0.key == key }), rows[from].isChecked else { return }
        let row = rows.remove(at: from)
        let lastChecked = rows.lastIndex(where: \.isChecked).map { $0 + 1 } ?? 0
        let destination = target.flatMap { target in rows.firstIndex { $0.key == target && $0.isChecked } } ?? lastChecked
        rows.insert(row, at: min(destination, lastChecked))
    }

    /// Sets the width of a property; values outside 20–2,000 pt are clamped (A11Y-G044).
    public mutating func setWidth(_ width: Double, for key: PropertyKey) {
        guard let index = rows.firstIndex(where: { $0.key == key }) else { return }
        rows[index].width = Self.clamped(width)
    }

    /// A width clamped to ``ColumnSetting/widthRange``.
    public static func clamped(_ width: Double) -> Double {
        guard width.isFinite else { return 100 }
        return min(max(width.rounded(), ColumnSetting.widthRange.lowerBound), ColumnSetting.widthRange.upperBound)
    }
}
