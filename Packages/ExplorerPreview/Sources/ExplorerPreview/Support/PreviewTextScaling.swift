import AppKit
import AVKit
import Foundation
import PDFKit
import Quartz
import WebKit

/// The app text size in the preview pane and the preview windows (A11Y-G081).
///
/// ExplorerPreview cannot import ExplorerDesign's `TextScale`/`Typography`, so the host hands the
/// effective factor (`TextScale.factor`, 85–225 %) to ``PreviewPaneViewController/textScale``
/// (and ``VisualLookUpWindowController/textScale``), and this type applies it with the formulas
/// of `Typography`: every font is its design size multiplied by the factor, and text smaller than
/// the 13-pt body never goes below 10 pt.
///
/// ``apply(_:to:)`` walks a view tree: labels, buttons and fields get their scaled font (the
/// design size of each control is remembered the first time, so a live change never compounds),
/// table and outline rows and headers grow with their text, and web previews zoom. Document
/// content keeps its own size: PDF pages, images, media, Quick Look and the font specimen. Text
/// views are left to their owners (the text preview re-applies its highlighted text in the
/// scaled monospaced font). Cells that tables create later are styled with
/// ``setFont(_:of:factor:)``.
@MainActor
public enum PreviewTextScaling {
    /// The smallest factor (85 %).
    public nonisolated static let minimum = 0.85
    /// The largest factor (225 %).
    public nonisolated static let maximum = 2.25
    /// The body size at 100 % (`Typography.bodySize`).
    nonisolated static let bodySize: CGFloat = 13
    /// The smallest size of text below the body size (`Typography.minimumSecondarySize`).
    nonisolated static let minimumSecondarySize: CGFloat = 10

    /// The design sizes of scaled fonts, row heights and header heights.
    private static let baseSizes = NSMapTable<NSObject, NSNumber>.weakToStrongObjects()
    /// The design control sizes of controls with a fixed height.
    private static let designControlSizes = NSMapTable<NSControl, NSNumber>.weakToStrongObjects()
    /// The control sizes from the lowest to the highest.
    private static let controlSizesByHeight: [NSControl.ControlSize] = [.mini, .small, .regular, .large, .extraLarge]

    /// The factor clamped to 85–225 %; non-finite values give 100 %.
    public nonisolated static func clamped(_ factor: Double) -> Double {
        guard factor.isFinite else { return 1 }
        return min(max(factor, minimum), maximum)
    }

    /// The point size of a design size at `factor` (`Typography`: text below the 13-pt body
    /// never goes below 10 pt, or below its design size when that is smaller).
    public nonisolated static func scaledSize(_ base: CGFloat, factor: Double) -> CGFloat {
        let scaled = base * CGFloat(clamped(factor))
        guard base < bodySize else { return scaled }
        return max(min(base, minimumSecondarySize), scaled)
    }

    /// Gives `control` the font `font` (at its design size) scaled to `factor`, and remembers the
    /// design size for later changes. Table cells use it when they are created.
    public static func setFont(_ font: NSFont, of control: NSControl, factor: Double) {
        baseSizes.setObject(NSNumber(value: Double(font.pointSize)), forKey: control)
        let size = scaledSize(font.pointSize, factor: factor)
        control.font = abs(size - font.pointSize) < 0.01 ? font : font.withSize(size)
        control.invalidateIntrinsicContentSize()
    }

    /// The design size remembered for an object, recorded from `current` the first time.
    static func base(of object: NSObject, current: CGFloat) -> CGFloat {
        if let stored = baseSizes.object(forKey: object) { return CGFloat(stored.doubleValue) }
        baseSizes.setObject(NSNumber(value: Double(current)), forKey: object)
        return current
    }

    /// Applies `factor` to `view` and its descendants.
    public static func apply(_ factor: Double, to view: NSView) {
        // Text views (the text preview, the font specimen, field editors) keep their text; their
        // owners scale what belongs to the app.
        if view is NSTextView { return }
        scale(view, factor: factor)
        // System-drawn document views lay out their own controls: the web view zooms as a
        // whole, PDF pages, players and Quick Look keep their size.
        if view is WKWebView || view is PDFView || view is AVPlayerView || view is QLPreviewView { return }
        for subview in view.subviews { apply(factor, to: subview) }
    }

    private static func scale(_ view: NSView, factor: Double) {
        switch view {
        case let webView as WKWebView:
            let zoom = CGFloat(clamped(factor))
            if abs(webView.pageZoom - zoom) > 0.001 { webView.pageZoom = zoom }
        case let tableView as NSTableView:
            scaleRows(of: tableView, factor: factor)
        case let control as NSControl:
            guard let font = control.font else { return }
            let size = scaledSize(base(of: control, current: font.pointSize), factor: factor)
            guard abs(font.pointSize - size) > 0.01 else { return }
            let scaled = font.withSize(size)
            if hasFixedHeight(control) { fitControlSize(of: control, to: scaled) }
            control.font = scaled
            control.invalidateIntrinsicContentSize()
        default:
            break
        }
    }

    /// Controls whose height follows only their control size (push and bar buttons with a
    /// title, pop-up buttons, segmented controls, search fields); labels, check boxes and text
    /// fields grow with their font by themselves.
    static func hasFixedHeight(_ control: NSControl) -> Bool {
        switch control {
        case is NSPopUpButton, is NSSegmentedControl, is NSSearchField:
            return true
        case let button as NSButton:
            guard !button.title.isEmpty, button.imagePosition != .imageOnly else { return false }
            return [.push, .recessed, .accessoryBarAction, .accessoryBar].contains(button.bezelStyle)
        default:
            return false
        }
    }

    /// Picks the smallest control size, from the control's design size up, that is tall enough
    /// for one line of `font`, so scaled titles are never clipped.
    private static func fitControlSize(of control: NSControl, to font: NSFont) {
        let design: NSControl.ControlSize
        if let stored = designControlSizes.object(forKey: control), let size = NSControl.ControlSize(rawValue: UInt(stored.uintValue)) {
            design = size
        } else {
            design = control.controlSize
            designControlSizes.setObject(NSNumber(value: design.rawValue), forKey: control)
        }
        let needed = NSLayoutManager().defaultLineHeight(for: font) + 2
        let start = controlSizesByHeight.firstIndex(of: design) ?? 0
        for size in controlSizesByHeight[start...] {
            if control.controlSize != size { control.controlSize = size }
            control.font = font
            if control.intrinsicContentSize.height >= needed { return }
        }
    }

    /// Rows and the header of a table grow with their text, never below their design height.
    private static func scaleRows(of tableView: NSTableView, factor: Double) {
        let grow = CGFloat(clamped(factor))
        if !tableView.usesAutomaticRowHeights, tableView.rowHeight > 0 {
            let height = base(of: tableView, current: tableView.rowHeight)
            let scaled = max(height, (height * grow).rounded(.up))
            if tableView.rowHeight != scaled {
                tableView.rowHeight = scaled
                if tableView.numberOfRows > 0 { tableView.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<tableView.numberOfRows)) }
            }
        }
        for column in tableView.tableColumns {
            let cell = column.headerCell
            guard let font = cell.font else { continue }
            let size = scaledSize(base(of: cell, current: font.pointSize), factor: factor)
            if abs(font.pointSize - size) > 0.01 { cell.font = font.withSize(size) }
        }
        // A header that has not been laid out yet (height 0) keeps the table's own height.
        if let header = tableView.headerView, header.frame.height > 0 {
            let height = base(of: header, current: header.frame.height)
            let scaled = max(height, (height * grow).rounded(.up))
            if header.frame.height != scaled {
                header.frame.size.height = scaled
                header.needsDisplay = true
                tableView.enclosingScrollView?.tile()
            }
        }
    }
}
