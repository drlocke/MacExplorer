import AppKit
import Foundation

/// Push buttons whose titles follow the app text size (A11Y-G081, A11Y-G083).
///
/// A push button keeps one height per control size whatever its font (mini 16, small 20,
/// regular 24, large 28, extra large 36 pt; measured on macOS 26 and 27), so a title at a large
/// text size is cut at the top and bottom and runs into the buttons above and below it.
/// ``fit(_:font:designSize:)`` gives the button its font and the smallest control size, from its
/// design size up, whose height is at least one line of the font plus 6 pt (``preferredHeight(for:)``:
/// the visible bezel is about 4 pt shorter than the control, and a fixed bezel lifts a title that
/// fills it, so this keeps the title centred as at 100 %); a title taller than every size gets
/// the flexible push bezel, which grows with its font and centres it. Back at a smaller text
/// size the button returns to its design size and the push bezel. Borderless (link) buttons
/// grow with their font by themselves and only take the font.
@MainActor
public enum ButtonTextFitting {
    /// The control sizes from the smallest to the largest.
    public static let controlSizesByHeight: [NSControl.ControlSize] = [.mini, .small, .regular, .large, .extraLarge]

    /// The least height a push button needs for one line of `font` (below it the title is cut).
    public static func requiredHeight(for font: NSFont) -> CGFloat {
        Typography.lineHeight(of: font) + 2
    }

    /// The height of a fixed control size that shows one line of `font` centred in its bezel
    /// (13 pt in a regular and 11 pt in a small button at 100 %).
    public static func preferredHeight(for font: NSFont) -> CGFloat {
        Typography.lineHeight(of: font) + 6
    }

    /// Gives `button` `font` and the control size (or the flexible push bezel) that holds one
    /// line of it; `designSize` is the size the button has at 100 %.
    public static func fit(_ button: NSButton, font: NSFont, designSize: NSControl.ControlSize = .regular) {
        guard button.isBordered else {
            button.font = font
            return
        }
        button.bezelStyle = .push
        let needed = preferredHeight(for: font)
        let start = controlSizesByHeight.firstIndex(of: designSize) ?? 0
        for size in controlSizesByHeight[start...] {
            if button.controlSize != size { button.controlSize = size }
            button.font = font
            if button.intrinsicContentSize.height >= needed { return }
        }
        button.bezelStyle = .flexiblePush
        button.controlSize = designSize
        button.font = font
    }

    /// Whether `button` cuts its title at the top or bottom: a bordered button whose height is
    /// less than one line of its font needs (what ``fit(_:font:designSize:)`` prevents).
    public static func clipsTitle(_ button: NSButton) -> Bool {
        guard button.isBordered, let font = button.font else { return false }
        return max(button.frame.height, button.intrinsicContentSize.height) + 0.5 < requiredHeight(for: font)
    }
}
