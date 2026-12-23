import AppKit

/// The fixed hues of the disk space chart (DEV-206) and of the bars and dots that name the same
/// items in its list.
///
/// Seven hues in a fixed order, validated for colour vision deficiencies and for contrast on the
/// content background in light and dark mode; everything else shares a neutral grey. The rings
/// further out mix their item's hue with the background. Colour never carries information alone:
/// the list names every item, and the segments are separated by gaps.
public nonisolated enum StorageChartPalette {
    /// The items with a hue of their own.
    public static let slotCount = 7

    private static let light: [UInt32] = [0x257DE0, 0xF47230, 0x00B894, 0xF2A600, 0xEE7FAC, 0x008A17, 0x6A4CE2]
    private static let dark: [UInt32] = [0x338CED, 0xE76624, 0x00A888, 0xD28E05, 0xE24D8B, 0x0AAC23, 0x9887EF]
    private static let lightRest: UInt32 = 0xC4C4C9
    private static let darkRest: UInt32 = 0x5A5A5F
    /// How much of the hue each ring keeps.
    private static let strengths: [CGFloat] = [1, 0.72, 0.5, 0.34]

    /// The rings of the chart.
    public static var ringCount: Int { strengths.count }

    private static let colors: [[NSColor]] = (0...slotCount).map { slot in
        strengths.indices.map { ring in
            Theme.dynamic("storageChart.\(slot).\(ring)") { kind in value(slot: slot < slotCount ? slot : nil, ring: ring, in: kind) }
        }
    }

    /// The dynamic colour of a segment; without a slot the neutral grey.
    public static func color(slot: Int?, ring: Int = 0) -> NSColor {
        let slot = slot.flatMap { (0..<slotCount).contains($0) ? $0 : nil } ?? slotCount
        return colors[slot][min(max(0, ring), strengths.count - 1)]
    }

    /// The value of a segment's colour in an appearance.
    public static func value(slot: Int?, ring: Int, in kind: Theme.AppearanceKind) -> NSColor {
        let hex = slot.map { (kind.isDark ? dark : light)[$0] } ?? (kind.isDark ? darkRest : lightRest)
        let hue = NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        let strength = strengths[min(max(0, ring), strengths.count - 1)]
        guard strength < 1 else { return hue }
        return Theme.resolve(Theme.contentBackground, in: kind).blended(withFraction: strength, of: hue) ?? hue
    }
}
