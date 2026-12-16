import AppKit
import ExplorerCore
import ExplorerModel
import Foundation

/// The default widths of date columns (D-22, the round-2 snapshot finding): at the default
/// width a date never truncates in English ("12/28/2026 10:58 PM") or German
/// ("28.12.2026 22:58"). A date column whose width is still its default (the template's or
/// the catalog's) is widened to the widest sample of the current date format and text size; a
/// width the user chose stays as it is.
@MainActor
enum ColumnWidths {
    /// The padding of a value cell (the label inset on both sides).
    static let cellPadding: CGFloat = ColumnSizer.cellPadding

    /// Whether a property is a date.
    static func isDate(_ key: PropertyKey) -> Bool {
        guard let descriptor = PropertyCatalog.descriptor(for: key) else { return false }
        if case .date = descriptor.valueType { return true }
        return false
    }

    /// The samples measured: the widest month, day and hour digits in the absolute format, and
    /// the relative words ("Yesterday") for the relative format.
    static func sampleDates(now: Date = Date(), calendar: Calendar = Calendar(identifier: .gregorian)) -> [Date] {
        var components = DateComponents()
        components.year = calendar.component(.year, from: now)
        components.month = 12
        components.day = 28
        components.hour = 22
        components.minute = 58
        var samples: [Date] = []
        if let date = calendar.date(from: components) { samples.append(date) }
        components.month = 9
        components.hour = 10
        if let date = calendar.date(from: components) { samples.append(date) }
        samples.append(now.addingTimeInterval(-86_400))
        samples.append(now)
        return samples
    }

    /// The width a date column needs so that its values never truncate.
    static func readableDateWidth(formatter: ValueFormatter, context: PropertyValueContext, key: PropertyKey, fontSize: CGFloat) -> CGFloat {
        let font = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .regular)
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        var widest: CGFloat = 0
        for date in sampleDates() {
            let text = formatter.string(for: .date(date), key: key, surface: .column, context: context)
            widest = max(widest, NSAttributedString(string: text, attributes: attributes).size().width)
        }
        return ceil(widest + cellPadding + 2)
    }

    /// The width of a column: a date column still at a default width becomes wide enough for
    /// its values; every other width is kept.
    static func effectiveWidth(of key: PropertyKey, storedWidth: CGFloat, defaultWidths: [CGFloat], readableDateWidth: @autoclosure () -> CGFloat) -> CGFloat {
        guard isDate(key), defaultWidths.contains(where: { abs($0 - storedWidth) < 0.5 }) else { return storedWidth }
        return max(storedWidth, readableDateWidth())
    }

    /// The default widths of a column in a folder: the template's preset width and the catalog
    /// width.
    static func defaultWidths(of key: PropertyKey, template: FolderTemplates.TemplateID) -> [CGFloat] {
        var widths: [CGFloat] = []
        if let preset = FolderTemplates.builtInPreset(for: template), let column = preset.columns.first(where: { $0.key == key }) {
            widths.append(CGFloat(column.width))
        }
        if let descriptor = PropertyCatalog.descriptor(for: key) { widths.append(CGFloat(descriptor.defaultWidth)) }
        return widths
    }
}
