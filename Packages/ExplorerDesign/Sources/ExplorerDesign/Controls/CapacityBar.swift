import AppKit
import ExplorerCore
import Foundation
import SwiftUI

/// The values and texts of a volume capacity bar (DEV-002, A11Y-G092, A11Y-G093).
///
/// "N GB free of M GB" / „N GB frei von M GB“ with adaptive units per `view.sizeUnits` (D-02).
/// The bar turns red when free space is below 10 % of the capacity, and then the warning glyph
/// and "Low disk space" / „Wenig Speicherplatz“ appear next to the text (never colour alone).
/// The tooltip adds the strictly available value and the purgeable amount; the bar's
/// accessibility value is "73 percent used". Network volumes without a reported capacity show
/// no bar (``hasCapacity``).
public nonisolated struct CapacityBarModel: Hashable, Sendable {
    /// The threshold below which free space counts as low (10 %).
    public static let lowSpaceFraction = 0.1

    /// The space available for important use (`volumeAvailableCapacityForImportantUsageKey`;
    /// `volumeAvailableCapacityKey` on network volumes).
    public var freeBytes: Int64
    /// The capacity (`volumeTotalCapacityKey`); 0 when unknown.
    public var totalBytes: Int64
    /// The strictly available space (`volumeAvailableCapacityKey`), when known.
    public var strictlyAvailableBytes: Int64?
    /// Purgeable space = important-usage − available (Appendix C §C.1.18), when known.
    public var purgeableBytes: Int64?
    /// `view.sizeUnits`.
    public var sizeUnits: SizeFormatter.Units
    /// The number format locale.
    public var locale: Locale

    /// A model.
    public init(freeBytes: Int64, totalBytes: Int64, strictlyAvailableBytes: Int64? = nil, purgeableBytes: Int64? = nil,
                sizeUnits: SizeFormatter.Units = .binary, locale: Locale = LocalizationOverride.formattingLocale) {
        self.freeBytes = max(0, freeBytes)
        self.totalBytes = max(0, totalBytes)
        self.strictlyAvailableBytes = strictlyAvailableBytes
        self.purgeableBytes = purgeableBytes
        self.sizeUnits = sizeUnits
        self.locale = locale
    }

    /// Whether a capacity is known (network servers may not report one).
    public var hasCapacity: Bool { totalBytes > 0 }

    /// The used fraction 0…1.
    public var usedFraction: Double {
        guard hasCapacity else { return 0 }
        let used = Double(max(0, totalBytes - min(freeBytes, totalBytes)))
        return min(max(used / Double(totalBytes), 0), 1)
    }

    /// The free fraction 0…1.
    public var freeFraction: Double { hasCapacity ? 1 - usedFraction : 0 }

    /// Free space is below 10 % of the capacity: red bar, warning glyph and text.
    public var isLowOnSpace: Bool { hasCapacity && Double(freeBytes) < Double(totalBytes) * Self.lowSpaceFraction }

    private var formatter: SizeFormatter { SizeFormatter(units: sizeUnits, locale: locale) }

    /// "123 GB free of 465 GB".
    public var text: String {
        hasCapacity ? formatter.capacityString(free: freeBytes, total: totalBytes) : formatter.freeString(freeBytes)
    }

    /// "Low disk space" while ``isLowOnSpace``, else `nil`.
    public var warningText: String? { isLowOnSpace ? loc("design.capacity.lowDiskSpace") : nil }

    /// The used percentage, rounded.
    public var usedPercent: Int { Int((usedFraction * 100).rounded()) }

    /// The accessibility value "73 percent used" / „73 Prozent belegt“.
    public var accessibilityValue: String { FormattingLocalizationBridge.percentUsed(usedPercent, locale: locale) }

    /// The tooltip: the free text, the strictly available space and the purgeable amount.
    public var toolTip: String {
        var lines = [text]
        if let strictlyAvailableBytes { lines.append(loc("design.capacity.available \(formatter.string(fromByteCount: strictlyAvailableBytes))")) }
        if let purgeableBytes, purgeableBytes > 0 { lines.append(loc("design.capacity.purgeable \(formatter.string(fromByteCount: purgeableBytes))")) }
        if let warningText { lines.append(warningText) }
        return lines.joined(separator: "\n")
    }
}

/// Number formatting in the forced UI language's locale for the capacity texts.
nonisolated enum FormattingLocalizationBridge {
    static func percentUsed(_ percent: Int, locale: Locale) -> String {
        loc("design.capacity.percentUsed \(percent.formatted(.number.locale(locale).grouping(.never)))")
    }
}

/// A horizontal capacity bar (DEV-002, VIEW-017): accent fill, red below 10 % free, track with a
/// border in light mode and with Increase Contrast (A11Y-G093 d). A level-indicator accessibility
/// element with the value "73 percent used" and the tooltip of ``CapacityBarModel/toolTip``.
@MainActor
public final class CapacityBarView: NSView {
    /// The values shown.
    public var model: CapacityBarModel? {
        didSet {
            if model != oldValue { modelDidChange() }
        }
    }

    /// Increase Contrast is on (draws the track border in dark mode too).
    public var increasesContrast = false {
        didSet { needsDisplay = true }
    }

    /// The bar height.
    public var barHeight: CGFloat = 6 {
        didSet { invalidateIntrinsicContentSize(); needsDisplay = true }
    }

    /// A capacity bar.
    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.levelIndicator)
        modelDidChange()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setAccessibilityElement(true)
        setAccessibilityRole(.levelIndicator)
        modelDidChange()
    }

    public override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: barHeight) }

    /// The fill colour for the current model.
    public var fillColor: NSColor { model?.isLowOnSpace == true ? Theme.capacityFillLow : Theme.capacityFill }

    /// Whether the track border is drawn in the current appearance.
    public var drawsTrackBorder: Bool {
        Theme.Palette(increasesContrast: increasesContrast).drawsCapacityTrackBorder(in: Theme.AppearanceKind(effectiveAppearance))
    }

    public override func draw(_ dirtyRect: NSRect) {
        guard let model, model.hasCapacity else { return }
        let track = NSRect(x: bounds.minX, y: bounds.midY - barHeight / 2, width: bounds.width, height: barHeight).insetBy(dx: 0.5, dy: 0.5)
        let radius = barHeight / 2
        let trackPath = NSBezierPath(roundedRect: track, xRadius: radius, yRadius: radius)
        Theme.capacityTrack.setFill()
        trackPath.fill()
        var fill = track
        fill.size.width = max(0, track.width * CGFloat(model.usedFraction))
        if fill.width > 0 {
            NSGraphicsContext.saveGraphicsState()
            trackPath.addClip()
            fillColor.setFill()
            NSBezierPath(roundedRect: fill, xRadius: radius, yRadius: radius).fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        if drawsTrackBorder {
            Theme.capacityTrackBorder.setStroke()
            trackPath.lineWidth = 1
            trackPath.stroke()
        }
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    private func modelDidChange() {
        isHidden = !(model?.hasCapacity ?? false)
        setAccessibilityValue(model?.accessibilityValue)
        setAccessibilityLabel(model?.text)
        setAccessibilityHelp(model?.warningText)
        setAccessibilityMinValue(0)
        setAccessibilityMaxValue(100)
        toolTip = model?.toolTip
        needsDisplay = true
    }
}

/// The capacity bar with its texts for SwiftUI surfaces (This Mac tiles, Properties ▸ General):
/// the bar, "N GB free of M GB" and, when low, the warning glyph with "Low disk space".
public struct CapacityBar: View {
    /// The values.
    public var model: CapacityBarModel

    /// A capacity bar.
    public init(model: CapacityBarModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if model.hasCapacity {
                CapacityBarRepresentable(model: model)
                    .frame(height: 6)
            }
            HStack(spacing: 4) {
                if let warning = model.warningText {
                    Image(systemName: SymbolCatalog.Glyph.warning.name)
                        .foregroundStyle(Color(nsColor: Theme.warning))
                        .accessibilityHidden(true)
                    Text(verbatim: model.text)
                    Text(verbatim: warning)
                        .foregroundStyle(Color(nsColor: Theme.warning))
                } else {
                    Text(verbatim: model.text)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .help(Text(verbatim: model.toolTip))
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(verbatim: model.accessibilityValue))
    }
}

private struct CapacityBarRepresentable: NSViewRepresentable {
    var model: CapacityBarModel

    func makeNSView(context: Context) -> CapacityBarView {
        let view = CapacityBarView()
        view.model = model
        return view
    }

    func updateNSView(_ view: CapacityBarView, context: Context) {
        view.model = model
    }
}
