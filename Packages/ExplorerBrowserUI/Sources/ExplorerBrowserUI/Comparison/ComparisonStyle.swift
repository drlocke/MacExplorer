import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The fonts, sizes and formatters the comparison views share.
struct ComparisonStyle {
    var typography: Typography
    var palette: Theme.Palette
    var formatter: ValueFormatter

    init(context: BrowserContext) {
        typography = context.environment.typography
        palette = Theme.Palette(increasesTextContrast: context.environment.accessibility.increasesTextContrast,
                                increasesContrast: context.environment.accessibility.increasesContrast)
        formatter = context.valueFormatter
    }

    var scale: CGFloat { CGFloat(typography.scale) }
    var bodyFont: NSFont { typography.font(.body) }
    var secondaryFont: NSFont { .monospacedDigitSystemFont(ofSize: typography.pointSize(.secondary), weight: .regular) }
    /// The font of text lines and bytes.
    var codeFont: NSFont { .monospacedSystemFont(ofSize: typography.pointSize(.secondary) + 1, weight: .regular) }

    func size(_ bytes: Int64) -> String { formatter.string(for: .size(bytes), key: .size, surface: .text) }
    func date(_ date: Date) -> String { formatter.string(for: .date(date), key: .dateModified) }

    /// The colour of a state (CMP-003).
    func color(of state: ComparisonState) -> NSColor {
        switch state {
        case .same: palette.secondaryText
        case .different, .leftNewer, .rightNewer: Theme.comparisonDifferent
        case .onlyLeft, .onlyRight: Theme.comparisonOneSided
        case .unreadable: Theme.warning
        }
    }

    /// The symbol between the sides; it tells the states apart without colour.
    static func symbolName(of state: ComparisonState, isUnverified: Bool) -> String {
        switch state {
        case .same: isUnverified ? "equal.circle" : "equal"
        case .different: "notequal"
        case .leftNewer: "chevron.backward.circle"
        case .rightNewer: "chevron.forward.circle"
        case .onlyLeft: "arrow.left"
        case .onlyRight: "arrow.right"
        case .unreadable: "exclamationmark.triangle"
        }
    }

    /// The state in words.
    static func text(of state: ComparisonState) -> String {
        switch state {
        case .same: loc("comparison.state.same")
        case .different: loc("comparison.state.different")
        case .leftNewer: loc("comparison.state.leftNewer")
        case .rightNewer: loc("comparison.state.rightNewer")
        case .onlyLeft: loc("comparison.state.onlyLeft")
        case .onlyRight: loc("comparison.state.onlyRight")
        case .unreadable: loc("comparison.state.unreadable")
        }
    }

    /// Draws one line of text, vertically centred and shortened to `rect`.
    static func draw(_ text: String, in rect: NSRect, font: NSFont, color: NSColor, alignment: NSTextAlignment = .left,
                     truncation: NSLineBreakMode = .byTruncatingMiddle) {
        guard rect.width > 4, !text.isEmpty else { return }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = truncation
        paragraph.alignment = alignment
        let height = Typography.lineHeight(of: font)
        let line = NSRect(x: rect.minX, y: rect.midY - height / 2, width: rect.width, height: height)
        (text as NSString).draw(in: line, withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph])
    }

    /// Draws a tinted SF Symbol centred in `rect`.
    static func drawSymbol(_ name: String, in rect: NSRect, pointSize: CGFloat, color: NSColor, weight: NSFont.Weight = .regular) {
        let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight).applying(.init(paletteColors: [color]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) else { return }
        let size = image.size
        image.draw(in: NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height),
                   from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}

/// The columns of a folder comparison: the same three on both sides of the symbol. Narrow
/// windows drop the date first, then the size.
struct ComparisonColumns: Equatable {
    struct Side: Equatable {
        var area = NSRect.zero
        var name = NSRect.zero
        var size: NSRect?
        var date: NSRect?
    }

    var left = Side()
    var right = Side()
    var center = NSRect.zero

    static let padding: CGFloat = 10

    init(width: CGFloat, height: CGFloat, sizeWidth: CGFloat, dateWidth: CGFloat, scale: CGFloat) {
        let centerWidth = (34 * scale).rounded()
        let half = max(0, ((width - centerWidth) / 2).rounded(.down))
        center = NSRect(x: half, y: 0, width: centerWidth, height: height)
        let nameMinimum = 150 * scale
        let showsSize = half >= nameMinimum + sizeWidth
        let showsDate = half >= nameMinimum + sizeWidth + dateWidth
        func side(_ x: CGFloat) -> Side {
            var result = Side(area: NSRect(x: x, y: 0, width: half, height: height))
            var end = x + half - Self.padding
            if showsDate {
                result.date = NSRect(x: end - dateWidth, y: 0, width: dateWidth, height: height)
                end -= dateWidth
            }
            if showsSize {
                result.size = NSRect(x: end - sizeWidth, y: 0, width: sizeWidth - Self.padding, height: height)
                end -= sizeWidth
            }
            result.name = NSRect(x: x + Self.padding, y: 0, width: max(0, end - x - Self.padding), height: height)
            return result
        }
        left = side(0)
        right = side(half + centerWidth)
    }

    func side(_ side: ComparisonSide) -> Side { side == .left ? left : right }
}
