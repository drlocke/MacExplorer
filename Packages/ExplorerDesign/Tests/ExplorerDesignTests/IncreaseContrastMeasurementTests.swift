import AppKit
import Foundation
import Testing
@testable import ExplorerDesign

/// A11Y-G093, docs/RELEASE_CHECKLIST.md §4.2: the Increase Contrast appearance values.
///
/// AppKit resolves the Increase Contrast appearances only while System Settings ▸ Accessibility
/// ▸ Display ▸ Increase contrast is on (`NSAppearance(named: .accessibilityHighContrastAqua)` is
/// plain Aqua otherwise, see INSIGHTS.md), so the measurement runs only on a Mac with the
/// setting on. It resolves every pair of the checklist in the light and dark Increase Contrast
/// appearances with the palette MacExplorer draws with there (`accessibility.increaseTextContrast`
/// automatic), checks the WCAG thresholds and attaches the table (composited foreground and
/// background as sRGB hex, the ratio) for the release record. The table itself is checked in
/// every run.
@Suite(.limitedConcurrency, .timeLimit(.minutes(1)))
struct IncreaseContrastMeasurementTests {
    /// A foreground drawn on a background and the ratio it has to reach.
    struct Pair {
        var name: String
        var foreground: NSColor
        var background: NSColor
        var minimum: Double
    }

    /// One measured pair in one appearance.
    struct Row: Equatable {
        var name: String
        var appearance: Theme.AppearanceKind
        var foregroundHex: String
        var backgroundHex: String
        var ratio: Double
        var minimum: Double

        var passes: Bool { ratio >= minimum }
    }

    /// The pairs of the checklist: the item texts on the list background (4.5 : 1 for 13 pt
    /// text) and the capacity track border and the keyboard focus ring (3 : 1 for graphics).
    static func pairs() -> [Pair] {
        let palette = Theme.Palette(increasesTextContrast: true, increasesContrast: true)
        let text = ContrastMath.minimumTextContrast(pointSize: 13, isBold: false)
        let graphics = ContrastMath.minimumGraphicsContrast
        return [
            Pair(name: "Primary text (Name)", foreground: Theme.primaryText, background: Theme.contentBackground, minimum: text),
            Pair(name: "Secondary text (Date modified)", foreground: palette.secondaryText, background: Theme.contentBackground, minimum: text),
            Pair(name: "Ghosted name (cut, hidden)", foreground: Theme.ghostedName, background: Theme.contentBackground, minimum: text),
            Pair(name: "Compressed name (VIEW-114)", foreground: Theme.compressedName, background: Theme.contentBackground, minimum: text),
            Pair(name: "Encrypted name (VIEW-114)", foreground: Theme.encryptedName, background: Theme.contentBackground, minimum: text),
            Pair(name: "Capacity track border", foreground: Theme.capacityTrackBorder, background: Theme.contentBackground, minimum: graphics),
            Pair(name: "Keyboard focus ring", foreground: Theme.focusRing, background: Theme.contentBackground, minimum: graphics),
        ]
    }

    /// The pairs resolved in each appearance; `nil` when a colour has no sRGB value there.
    static func measure(_ kinds: [Theme.AppearanceKind]) -> [Row]? {
        var rows: [Row] = []
        for kind in kinds {
            guard let appearance = NSAppearance(named: kind.appearanceName) else { return nil }
            for pair in pairs() {
                guard let front = ContrastMath.RGBA(pair.foreground, in: appearance),
                      var back = ContrastMath.RGBA(pair.background, in: appearance) else { return nil }
                back.alpha = 1
                let composited = front.composited(over: back)
                rows.append(Row(name: pair.name, appearance: kind, foregroundHex: hex(composited), backgroundHex: hex(back),
                                ratio: ContrastMath.contrastRatio(front, on: back), minimum: pair.minimum))
            }
        }
        return rows
    }

    /// `#RRGGBB` of an opaque colour.
    static func hex(_ color: ContrastMath.RGBA) -> String {
        func byte(_ component: Double) -> Int { Int((min(max(component, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(color.red), byte(color.green), byte(color.blue))
    }

    /// The Markdown table of the release record (§4.2).
    static func table(_ rows: [Row]) -> String {
        var lines = ["| Pair | Appearance | Foreground | Background | Ratio | Required |", "|---|---|---|---|---|---|"]
        for row in rows {
            let ratio = String(format: "%.2f : 1", row.ratio)
            let required = String(format: "%.1f : 1", row.minimum)
            lines.append("| \(row.name) | \(row.appearance.rawValue) | \(row.foregroundHex) | \(row.backgroundHex) | \(ratio) | \(required) |")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    @Test func theRecordListsEveryPairWithItsHexValuesAndRatio() throws {
        let rows = try #require(Self.measure([.light, .dark]))
        #expect(rows.count == Self.pairs().count * 2)
        let table = Self.table(rows)
        let lines = table.split(separator: "\n")
        #expect(lines.count == rows.count + 2)
        for line in lines.dropFirst(2) {
            #expect(line.contains(" : 1 |"), "\(line)")
            #expect(line.matches(of: /#[0-9A-F]{6}/).count == 2, "\(line)")
        }
        // The values the release record compares against: white is #FFFFFF, black text 21 : 1.
        #expect(Self.hex(.init(red: 1, green: 1, blue: 1)) == "#FFFFFF")
        #expect(Self.hex(.init(hex: 0x0040C0)) == "#0040C0")
        // In the default light appearance the documented platform deviation shows up: system
        // secondary text stays below 4.5 : 1 (A11Y-G093 a), the palette's high-contrast text passes.
        let light = rows.filter { $0.appearance == .light }
        #expect(light.first { $0.name.hasPrefix("Secondary") }?.passes == true)
        #expect(try #require(Theme.contrast(of: Theme.secondaryText, in: .light)) < 4.5)
    }

    /// Whether Increase contrast is on (only then AppKit resolves its appearances).
    nonisolated static func increasesContrast() async -> Bool {
        await MainActor.run { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }
    }

    @Test(.enabled("needs System Settings ▸ Accessibility ▸ Display ▸ Increase contrast turned on") { await Self.increasesContrast() })
    func increaseContrastValuesReachTheirThresholdsInLightAndDarkMode() throws {
        let rows = try #require(Self.measure([.lightHighContrast, .darkHighContrast]))
        let table = Self.table(rows)
        Attachment.record(table, named: "A11Y-G093 Increase Contrast.md")
        for row in rows {
            #expect(row.passes, "\(row.name) in \(row.appearance.rawValue): \(row.foregroundHex) on \(row.backgroundHex) = \(row.ratio) (needs \(row.minimum))")
        }
    }
}
