import AppKit
import Foundation

/// WCAG 2.x contrast arithmetic for the colour tokens of ``Theme`` (A11Y-G093).
///
/// Colours are compared in sRGB after compositing a translucent foreground over an opaque
/// background, which is how AppKit draws `labelColor`-derived tokens on
/// `controlBackgroundColor`.
public nonisolated enum ContrastMath {
    /// An opaque or translucent sRGB colour with components in 0…1.
    public struct RGBA: Hashable, Sendable {
        /// The red component.
        public var red: Double
        /// The green component.
        public var green: Double
        /// The blue component.
        public var blue: Double
        /// The opacity.
        public var alpha: Double

        /// A colour from its components.
        public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
            self.red = red
            self.green = green
            self.blue = blue
            self.alpha = alpha
        }

        /// A colour from a hex value such as `0x0040C0`.
        public init(hex: UInt32, alpha: Double = 1) {
            self.init(
                red: Double((hex >> 16) & 0xFF) / 255,
                green: Double((hex >> 8) & 0xFF) / 255,
                blue: Double(hex & 0xFF) / 255,
                alpha: alpha
            )
        }

        /// This colour drawn over an opaque `background` (source-over compositing).
        public func composited(over background: RGBA) -> RGBA {
            let a = alpha
            return RGBA(
                red: red * a + background.red * (1 - a),
                green: green * a + background.green * (1 - a),
                blue: blue * a + background.blue * (1 - a),
                alpha: 1
            )
        }
    }

    /// The WCAG relative luminance of an opaque sRGB colour.
    public static func relativeLuminance(_ color: RGBA) -> Double {
        func linear(_ component: Double) -> Double {
            component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(color.red) + 0.7152 * linear(color.green) + 0.0722 * linear(color.blue)
    }

    /// The contrast ratio (1…21) of `foreground` drawn over the opaque `background`.
    public static func contrastRatio(_ foreground: RGBA, on background: RGBA) -> Double {
        let composed = foreground.composited(over: background)
        let first = relativeLuminance(composed)
        let second = relativeLuminance(background)
        let lighter = max(first, second), darker = min(first, second)
        return (lighter + 0.05) / (darker + 0.05)
    }

    /// The WCAG 1.4.3 minimum for text: 4.5 : 1, or 3 : 1 for large text (≥ 18 pt, or ≥ 14 pt bold).
    public static func minimumTextContrast(pointSize: CGFloat, isBold: Bool) -> Double {
        (pointSize >= 18 || (isBold && pointSize >= 14)) ? 3 : 4.5
    }

    /// The WCAG 1.4.11 minimum for user-interface graphics (3 : 1).
    public static let minimumGraphicsContrast = 3.0
}

nonisolated extension ContrastMath.RGBA {
    /// The sRGB components of an `NSColor` resolved in `appearance` (dynamic system colours
    /// resolve to that appearance's value).
    public init?(_ color: NSColor, in appearance: NSAppearance) {
        var result: ContrastMath.RGBA?
        appearance.performAsCurrentDrawingAppearance {
            guard let srgb = color.usingColorSpace(.sRGB) else { return }
            result = ContrastMath.RGBA(
                red: Double(srgb.redComponent), green: Double(srgb.greenComponent), blue: Double(srgb.blueComponent),
                alpha: Double(srgb.alphaComponent)
            )
        }
        guard let result else { return nil }
        self = result
    }
}
