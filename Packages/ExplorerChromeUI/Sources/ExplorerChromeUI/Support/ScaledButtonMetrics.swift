import AppKit
import ExplorerDesign
import SwiftUI

/// Push buttons at the app's text size (A11Y-G081). A bordered push button keeps the height of
/// its control size whatever its font (small 20, regular 24, large 28, extra large 36 pt,
/// INSIGHTS), so a title scaled with the text size needs a larger control size, or it is clipped.
enum ScaledButtonMetrics {
    /// The control sizes from small up, with their heights.
    static let steps: [(size: ControlSize, appKit: NSControl.ControlSize, height: CGFloat)] = [
        (.small, .small, 20), (.regular, .regular, 24), (.large, .large, 28), (.extraLarge, .extraLarge, 36),
    ]

    /// The title size of a button whose title is `base` points at 100 % (a small button's 11 pt
    /// by default) at a text scale.
    static func fontSize(base: CGFloat = NSFont.smallSystemFontSize, textScale: Double) -> CGFloat {
        (base * CGFloat(TextScale.clamped(textScale))).rounded()
    }

    /// The height a title of `fontSize` needs: its line height and 2 pt.
    static func neededHeight(fontSize: CGFloat) -> CGFloat {
        let font = NSFont.systemFont(ofSize: fontSize)
        return ceil(font.ascender - font.descender + font.leading) + 2
    }

    /// The smallest step from `minimum` up whose height fits a title of `fontSize`.
    private static func step(fontSize: CGFloat, minimum: NSControl.ControlSize = .small) -> (size: ControlSize, appKit: NSControl.ControlSize, height: CGFloat) {
        let needed = neededHeight(fontSize: fontSize)
        let first = steps.firstIndex { $0.appKit == minimum } ?? 0
        return steps[first...].first { $0.height >= needed } ?? steps[steps.count - 1]
    }

    /// The SwiftUI control size that fits a title of `fontSize`.
    static func controlSize(fontSize: CGFloat) -> ControlSize { step(fontSize: fontSize).size }

    /// The AppKit control size, `minimum` or larger, that fits a title of `fontSize`.
    static func appKitControlSize(fontSize: CGFloat, atLeast minimum: NSControl.ControlSize = .small) -> NSControl.ControlSize {
        step(fontSize: fontSize, minimum: minimum).appKit
    }

    /// The height of a control size.
    static func height(of size: ControlSize) -> CGFloat {
        steps.first { $0.size == size }?.height ?? 36
    }
}
