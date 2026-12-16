import AppKit
import CoreText
import ExplorerDesign
import Foundation

/// How the last visible line of a name that does not fit is shortened (VIEW-014).
nonisolated enum NameTruncation: Hashable, Sendable {
    /// `view.truncateInMiddle` (default): the text is cut before the extension, which stays
    /// visible ("A very long docu….pdf"); names without an extension lose their middle.
    case middle
    /// Windows: the end is cut ("A very long docu…").
    case tail
}

/// The lines of an item name laid out into a width (VIEW-014, A11Y-G083): word wrapping (a
/// word longer than the line breaks between characters), at most `maximumLines` lines, the last
/// visible line shortened by the truncation rule. CoreText only, so it runs on any thread (List
/// measures its column widths in the background).
nonisolated struct NameLabelLayout: Hashable, Sendable {
    /// One line of text.
    struct Line: Hashable, Sendable {
        /// The text drawn.
        var text: String
        /// Its typographic width.
        var width: CGFloat
    }

    /// The lines.
    var lines: [Line]
    /// Whether text was cut off.
    var isTruncated: Bool
    /// The height of one line.
    var lineHeight: CGFloat

    /// The height of all lines.
    var height: CGFloat { CGFloat(lines.count) * lineHeight }

    /// The widest line.
    var widestLine: CGFloat { lines.map(\.width).max() ?? 0 }

    /// The ellipsis.
    static let ellipsis = "…"

    /// Lays out `text`.
    ///
    /// - Parameters:
    ///   - text: the display name.
    ///   - font: the font (CoreText font of the item-name size).
    ///   - width: the line width.
    ///   - maximumLines: the most lines; 0 for as many as needed (the expanded label of the only
    ///     selected item).
    ///   - truncation: how the last line is shortened.
    ///   - firstLineIndent: space kept free before the first line (tag dots).
    ///   - lineHeight: the line height of the font.
    static func make(_ text: String, font: CTFont, width: CGFloat, maximumLines: Int, truncation: NameTruncation, firstLineIndent: CGFloat = 0,
                     lineHeight: CGFloat) -> NameLabelLayout {
        let width = max(1, width)
        guard !text.isEmpty else { return NameLabelLayout(lines: [], isTruncated: false, lineHeight: lineHeight) }
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let attributed = NSAttributedString(string: text, attributes: attributes)
        let typesetter = CTTypesetterCreateWithAttributedString(attributed)
        let utf16 = Array(text.utf16)
        let length = utf16.count
        var start = 0
        var lines: [Line] = []
        var truncated = false
        while start < length {
            let available = max(1, width - (lines.isEmpty ? firstLineIndent : 0))
            let isLastAllowed = maximumLines > 0 && lines.count == maximumLines - 1
            var count = CTTypesetterSuggestLineBreak(typesetter, start, Double(available))
            if count <= 0 { count = CTTypesetterSuggestClusterBreak(typesetter, start, Double(available)) }
            if count <= 0 { count = 1 }
            let rest = String(utf16CodeUnits: Array(utf16[start..<length]), count: length - start)
            if isLastAllowed, start + count < length {
                let restWidth = measure(rest, font: font)
                if restWidth <= available {
                    lines.append(Line(text: rest, width: restWidth))
                } else {
                    let shortened = shorten(rest, fullName: text, font: font, width: available, truncation: truncation)
                    lines.append(Line(text: shortened, width: measure(shortened, font: font)))
                    truncated = true
                }
                break
            }
            let end = min(length, start + count)
            var lineText = String(utf16CodeUnits: Array(utf16[start..<end]), count: end - start)
            lineText = String(lineText.reversed().drop { $0 == " " || $0.isNewline }.reversed())
            let lineWidth = measure(lineText, font: font)
            if lineWidth > available + 0.5 {
                // A single cluster wider than the line (very narrow cells): shorten it.
                let shortened = shorten(lineText, fullName: text, font: font, width: available, truncation: truncation)
                lines.append(Line(text: shortened, width: measure(shortened, font: font)))
                truncated = truncated || shortened != lineText
            } else {
                lines.append(Line(text: lineText, width: lineWidth))
            }
            start = end
            if maximumLines > 0, lines.count >= maximumLines, start < length {
                truncated = true
                break
            }
        }
        return NameLabelLayout(lines: lines, isTruncated: truncated, lineHeight: lineHeight)
    }

    /// The typographic width of a single line of text.
    static func measure(_ text: String, font: CTFont) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)).rounded(.up)
    }

    /// `text` shortened to `width` with the rule: middle truncation keeps the extension of
    /// `fullName` after the ellipsis, tail truncation cuts the end.
    static func shorten(_ text: String, fullName: String, font: CTFont, width: CGFloat, truncation: NameTruncation) -> String {
        guard measure(text, font: font) > width else { return text }
        let characters = Array(text)
        switch truncation {
        case .tail:
            return longest(characters.count, fits: { trimmed(characters.prefix($0)) + ellipsis }, font: font, width: width) ?? ellipsis
        case .middle:
            let ext = (fullName as NSString).pathExtension
            if !ext.isEmpty, ext.count + 1 < fullName.count, text.hasSuffix("." + ext), text.count > ext.count + 1 {
                let tail = "." + ext
                let head = Array(characters.dropLast(tail.count))
                if let kept = longest(head.count, fits: { trimmed(head.prefix($0)) + ellipsis + tail }, font: font, width: width) {
                    return kept
                }
            }
            return longest(characters.count, fits: { total in
                let front = (total + 1) / 2
                let back = total / 2
                return trimmed(characters.prefix(front)) + ellipsis + String(characters.suffix(back)).trimmingCharacters(in: .whitespaces)
            }, font: font, width: width) ?? ellipsis
        }
    }

    /// Text before an ellipsis without trailing spaces ("document…", not "document …").
    private static func trimmed(_ characters: ArraySlice<Character>) -> String {
        String(String(characters).reversed().drop { $0 == " " }.reversed())
    }

    /// The candidate with the most characters (1…`upperBound`) that fits, by binary search;
    /// `nil` when not even one character fits.
    private static func longest(_ upperBound: Int, fits candidate: (Int) -> String, font: CTFont, width: CGFloat) -> String? {
        var low = 1, high = upperBound, best: String?
        while low <= high {
            let middle = (low + high) / 2
            let text = candidate(middle)
            if measure(text, font: font) <= width {
                best = text
                low = middle + 1
            } else {
                high = middle - 1
            }
        }
        return best
    }
}

/// Draws the lines of a ``NameLabelLayout`` (the names of the collection layouts): centred under
/// icons, leading in rows; the plate behind labels on custom backgrounds and with Increase
/// Contrast (VIEWS-G246). Not an accessibility element: the item's element speaks the full name.
@MainActor
final class ItemLabelView: NSView {
    /// The lines.
    var layout = NameLabelLayout(lines: [], isTruncated: false, lineHeight: 16) {
        didSet { if layout != oldValue { needsDisplay = true } }
    }
    /// The font.
    var font = Typography().font(.secondary) {
        didSet { if font != oldValue { needsDisplay = true } }
    }
    /// The text colour.
    var textColor = NSColor.labelColor {
        didSet { if textColor != oldValue { needsDisplay = true } }
    }
    /// Centre the lines (icons with the label below) or align them leading.
    var centersLines = true {
        didSet { if centersLines != oldValue { needsDisplay = true } }
    }
    /// The space before the first line (tag dots).
    var firstLineIndent: CGFloat = 0 {
        didSet { if firstLineIndent != oldValue { needsDisplay = true } }
    }
    /// Underline the text (single-click mode, VIEW-092).
    var underlines = false {
        didSet { if underlines != oldValue { needsDisplay = true } }
    }
    /// The plate colour behind the text, `nil` for none (VIEWS-G246).
    var plateColor: NSColor? {
        didSet { if plateColor != oldValue { needsDisplay = true } }
    }
    /// The search hit highlighter (SRCH-024): the matched ranges of each drawn line.
    var highlighter: HitHighlighter? {
        didSet { if highlighter?.query != oldValue?.query { needsDisplay = true } }
    }
    /// Fixed hit ranges of a one-line label instead of the highlighter's (the snippet line of
    /// Content, SRCH-024); ranges past a truncation are clipped.
    var fixedHighlights: [NSRange]? {
        didSet { if fixedHighlights != oldValue { needsDisplay = true } }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setAccessibilityElement(false)
    }

    nonisolated override var isFlipped: Bool { true }

    /// The rectangle of each line in the view (the selection pill surrounds their union).
    var lineRects: [NSRect] {
        layout.lines.enumerated().map { index, line in
            let indent = index == 0 ? firstLineIndent : 0
            let lineWidth = min(bounds.width, line.width + indent)
            let x = centersLines ? ((bounds.width - lineWidth) / 2).rounded() : 0
            return NSRect(x: x, y: CGFloat(index) * layout.lineHeight, width: lineWidth, height: layout.lineHeight)
        }
    }

    /// The union of the line rectangles.
    var textRect: NSRect {
        lineRects.reduce(NSRect.null) { $0.union($1) }
    }

    /// The first line's rectangle (tag dots are placed at its leading edge).
    var firstLineRect: NSRect? { lineRects.first }

    override func draw(_ dirtyRect: NSRect) {
        let rects = lineRects
        if let plateColor, !rects.isEmpty {
            plateColor.setFill()
            let plate = textRect.insetBy(dx: -4, dy: -1)
            NSBezierPath(roundedRect: plate, xRadius: min(6, plate.height / 2), yRadius: min(6, plate.height / 2)).fill()
        }
        var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: textColor]
        if underlines { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        let ascenderOffset = ((layout.lineHeight - (font.ascender - font.descender + font.leading)) / 2).rounded()
        for (index, line) in layout.lines.enumerated() {
            let rect = rects[index]
            let indent = index == 0 ? firstLineIndent : 0
            let origin = NSPoint(x: rect.minX + indent, y: rect.minY + max(0, ascenderOffset))
            let ranges = fixedHighlights ?? highlighter?.ranges(in: line.text) ?? []
            HitHighlighter.attributedString(line.text, ranges: ranges, attributes: attributes).draw(at: origin)
        }
    }
}
