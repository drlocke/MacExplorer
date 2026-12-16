import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation
import Observation

/// The app text size in MacExplorer's dialogs (A11Y-G081): every font of a dialog is its
/// design size multiplied by the app text scale (`accessibility.textSize`, 85–225 %); text
/// smaller than the 13-pt body never goes below 10 pt. Table rows grow with their text.
///
/// The design size of each view is remembered the first time it is scaled, so applying another
/// factor (a live change in Settings or View ▸ Text Size) never compounds. Menus and system
/// dialogs (`NSAlert`, open panels) are system-drawn and keep the system size (A11Y-G141).
///
/// Push buttons, pop-ups, segmented controls and search fields keep a fixed height per control
/// size on macOS 26 and 27 (regular 24 pt, INSIGHTS), so a scaled title would be cut off: they
/// get the smallest control size, from their design size up, that is at least one line of the
/// scaled font plus 2 pt high; a push button whose title is taller than the largest size becomes
/// a flexible push button, which grows with its font (A11Y-G081, A11Y-G083).
@MainActor
public enum DialogTextScaling {
    /// The design point sizes of the scaled fonts and the design row heights of tables.
    private static let baseSizes = NSMapTable<NSObject, NSNumber>.weakToStrongObjects()
    /// The design control sizes of controls with a fixed height.
    private static let designControlSizes = NSMapTable<NSControl, NSNumber>.weakToStrongObjects()
    /// The design bezel styles of push buttons that became flexible.
    private static let designBezels = NSMapTable<NSButton, NSNumber>.weakToStrongObjects()
    /// The control sizes from the lowest to the highest.
    private static let controlSizesByHeight: [NSControl.ControlSize] = [.mini, .small, .regular, .large, .extraLarge]

    /// The point size of `base` at `factor`.
    public static func scaledSize(_ base: CGFloat, factor: Double) -> CGFloat {
        let scaled = base * CGFloat(TextScale.clamped(factor))
        guard base < Typography.bodySize else { return scaled }
        return max(min(base, Typography.minimumSecondarySize), scaled)
    }

    /// Scales every font in `view` and its descendants to `factor`. The views of a tab view's
    /// other tabs are not in the view tree until their tab is selected; they are scaled too, so
    /// every tab has the app text size when it appears (A11Y-G083: Properties ▸ Security kept
    /// its 22-pt rows). Views that lay themselves out by their fonts are told afterwards
    /// (``DialogTextScaleObserving``).
    public static func apply(_ factor: Double, to view: NSView) {
        scale(view, factor: factor)
        if let tabView = view as? NSTabView {
            // The tab bar is AppKit's own control inside the tab view and follows the tab view's
            // font (scaled above); the tabs' views are scaled whether they are shown or not.
            for item in tabView.tabViewItems {
                if let itemView = item.view { apply(factor, to: itemView) }
            }
        } else {
            for subview in view.subviews { apply(factor, to: subview) }
        }
        (view as? any DialogTextScaleObserving)?.dialogTextScaleDidChange(to: TextScale.clamped(factor))
    }

    private static func base(of object: NSObject, current: CGFloat) -> CGFloat {
        if let stored = baseSizes.object(forKey: object) { return CGFloat(stored.doubleValue) }
        baseSizes.setObject(NSNumber(value: Double(current)), forKey: object)
        return current
    }

    private static func scale(_ view: NSView, factor: Double) {
        switch view {
        case let tabView as NSTabView:
            // Tab views without tabs (the Settings window's) have no titles to scale.
            guard ![.noTabsNoBorder, .noTabsBezelBorder, .noTabsLineBorder].contains(tabView.tabViewType) else { return }
            let size = scaledSize(base(of: tabView, current: tabView.font.pointSize), factor: factor)
            guard abs(tabView.font.pointSize - size) > 0.01 else { return }
            fitTabBar(of: tabView, to: tabView.font.withSize(size))
        case let tableView as NSTableView:
            let height = base(of: tableView, current: tableView.rowHeight)
            let scaled = max(height, (height * CGFloat(TextScale.clamped(factor))).rounded(.up))
            if tableView.rowHeight != scaled {
                tableView.rowHeight = scaled
                if tableView.numberOfRows > 0 { tableView.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<tableView.numberOfRows)) }
            }
        case let textView as NSTextView:
            guard let storage = textView.textStorage, storage.length > 0 else { return }
            var first: NSFont?
            storage.enumerateAttribute(.font, in: NSRange(location: 0, length: storage.length)) { value, _, stop in
                first = value as? NSFont
                stop.pointee = true
            }
            guard let font = first else { return }
            let size = scaledSize(base(of: textView, current: font.pointSize), factor: factor)
            guard abs(font.pointSize - size) > 0.01 else { return }
            storage.beginEditing()
            storage.enumerateAttribute(.font, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
                guard let font = value as? NSFont else { return }
                storage.addAttribute(.font, value: font.withSize(size), range: range)
            }
            storage.endEditing()
            textView.invalidateIntrinsicContentSize()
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
    /// title, pop-up buttons, segmented controls, search fields); labels, check boxes, radio
    /// buttons and text fields grow with their font by themselves.
    static func hasFixedHeight(_ control: NSControl) -> Bool {
        switch control {
        case is NSPopUpButton, is NSSegmentedControl, is NSSearchField:
            return true
        case let button as NSButton:
            guard !button.title.isEmpty, button.imagePosition != .imageOnly else { return false }
            let bezel = designBezels.object(forKey: button).flatMap { NSButton.BezelStyle(rawValue: $0.uintValue) } ?? button.bezelStyle
            return [.push, .recessed, .accessoryBarAction, .accessoryBar].contains(bezel)
        default:
            return false
        }
    }

    /// The control size `control` has at `font`: the smallest size from its design size up whose
    /// height holds one line of `font` plus 2 pt; a push button taller than every size becomes a
    /// flexible push button (its design bezel comes back at a smaller text size).
    private static func fitControlSize(of control: NSControl, to font: NSFont) {
        let design: NSControl.ControlSize
        if let stored = designControlSizes.object(forKey: control), let size = NSControl.ControlSize(rawValue: stored.uintValue) {
            design = size
        } else {
            design = control.controlSize
            designControlSizes.setObject(NSNumber(value: design.rawValue), forKey: control)
        }
        let button = control as? NSButton
        if let button, let stored = designBezels.object(forKey: button), let bezel = NSButton.BezelStyle(rawValue: stored.uintValue) {
            button.bezelStyle = bezel
            designBezels.removeObject(forKey: button)
        }
        let needed = requiredHeight(for: font)
        let start = controlSizesByHeight.firstIndex(of: design) ?? 0
        for size in controlSizesByHeight[start...] {
            if control.controlSize != size { control.controlSize = size }
            control.font = font
            if control.intrinsicContentSize.height >= needed { return }
        }
        guard let button, button.bezelStyle == .push else { return }
        designBezels.setObject(NSNumber(value: button.bezelStyle.rawValue), forKey: button)
        button.bezelStyle = .flexiblePush
        button.controlSize = design
        button.font = font
    }

    /// The design control sizes of tab views.
    private static let designTabSizes = NSMapTable<NSTabView, NSNumber>.weakToStrongObjects()

    /// Gives a tab view `font` for its tab titles and the smallest control size, from its design
    /// size up, whose tab bar holds one line of it (the tab bar keeps a fixed height per control
    /// size, like a segmented control).
    private static func fitTabBar(of tabView: NSTabView, to font: NSFont) {
        let design: NSControl.ControlSize
        if let stored = designTabSizes.object(forKey: tabView), let size = NSControl.ControlSize(rawValue: stored.uintValue) {
            design = size
        } else {
            design = tabView.controlSize
            designTabSizes.setObject(NSNumber(value: design.rawValue), forKey: tabView)
        }
        tabView.font = font
        let needed = requiredHeight(for: font)
        let start = controlSizesByHeight.firstIndex(of: design) ?? 0
        for size in controlSizesByHeight[start...] {
            if tabView.controlSize != size { tabView.controlSize = size }
            if tabBarHeight(of: tabView) >= needed { break }
        }
        tabView.needsLayout = true
    }

    /// The control AppKit draws a tab view's tabs with (a subview that is no tab's view).
    static func tabBar(of tabView: NSTabView) -> NSControl? {
        tabView.subviews.first { subview in subview is NSControl && !tabView.tabViewItems.contains { $0.view === subview } } as? NSControl
    }

    /// The height of a tab view's tab bar.
    static func tabBarHeight(of tabView: NSTabView) -> CGFloat {
        tabBar(of: tabView)?.intrinsicContentSize.height ?? (tabView.frame.height - tabView.contentRect.height)
    }

    /// The height a fixed-height control needs for one line of `font`.
    static func requiredHeight(for font: NSFont) -> CGFloat {
        NSLayoutManager().defaultLineHeight(for: font) + 2
    }
}

/// A view whose layout depends on its fonts beyond its intrinsic size (column widths, token
/// rows, a list that widens with its text): ``DialogTextScaling/apply(_:to:)`` calls it after it
/// scaled the view and its descendants (A11Y-G081, A11Y-G083).
@MainActor
public protocol DialogTextScaleObserving: AnyObject {
    /// The fonts below the view now have the app text size `factor`.
    func dialogTextScaleDidChange(to factor: Double)
}

/// A vertical or horizontal stack that tells its owner when the app text size changed the fonts
/// inside it, so the owner can widen lists and columns before the window relayouts.
public final class TextScaleObservingStackView: NSStackView, DialogTextScaleObserving {
    /// Called with the new factor after the stack's fonts were scaled.
    public var onTextScaleChange: ((Double) -> Void)?

    public func dialogTextScaleDidChange(to factor: Double) {
        onTextScaleChange?(factor)
    }
}

/// Keeps the open dialogs of one environment at the app text size (A11Y-G081): sheets are
/// scaled when they appear, long-lived windows (Properties, File Operations) and table cells
/// are registered, and a change of the scale re-applies it to everything that is open.
@Observable
@MainActor
public final class DialogTextScaler {
    /// How a registered window follows a change of its content's size.
    public enum Sizing: Int {
        /// Sheets fit their content.
        case fit
        /// Windows with their own size grow when their content no longer fits.
        case grow
        /// Windows that size themselves (the File Operations window).
        case keep
    }

    /// The current factor (1 = 100 %).
    public private(set) var factor: Double = 1
    /// Whether texts are strengthened to 4.5 : 1 (Increase Contrast, "Increase text contrast",
    /// OPS-052).
    @ObservationIgnored public var increasesContrast: () -> Bool = { false }
    @ObservationIgnored private let windows = NSMapTable<NSWindow, NSNumber>.weakToStrongObjects()
    @ObservationIgnored private let relayouts = NSMapTable<NSWindow, Relayout>.weakToStrongObjects()
    @ObservationIgnored private let views = NSHashTable<NSView>.weakObjects()

    /// The relayout of a window that sizes itself from its content (Properties).
    private final class Relayout {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
    }

    /// A scaler at 100 %.
    public init() {}

    /// The typography at the current factor.
    public var typography: Typography { Typography(scale: factor) }

    /// Scales `window` now and whenever the factor changes; `relayout` runs after each scaling,
    /// before the window is sized (a window whose content has fixed sizes recomputes them, as
    /// Properties does for its tab view).
    public func register(_ window: NSWindow, sizing: Sizing, relayout: (() -> Void)? = nil) {
        windows.setObject(NSNumber(value: sizing.rawValue), forKey: window)
        if let relayout { relayouts.setObject(Relayout(relayout), forKey: window) } else { relayouts.removeObject(forKey: window) }
        apply(to: window, sizing: sizing)
    }

    /// Scales `view` (a row created later than its window) now and on changes.
    public func register(_ view: NSView) {
        views.add(view)
        DialogTextScaling.apply(factor, to: view)
        if increasesContrast() { DialogContrast.strengthen(view) }
    }

    /// Scales a table row as it is added (not tracked; the table re-creates its rows).
    public func prepare(_ view: NSView) {
        DialogTextScaling.apply(factor, to: view)
        if increasesContrast() { DialogContrast.strengthen(view) }
    }

    /// Sets the factor and re-applies it to every open dialog.
    public func setFactor(_ newValue: Double) {
        let clamped = TextScale.clamped(newValue)
        guard clamped != factor else { return }
        factor = clamped
        for window in windows.keyEnumerator().allObjects.compactMap({ $0 as? NSWindow }) {
            let sizing = windows.object(forKey: window).flatMap { Sizing(rawValue: $0.intValue) } ?? .keep
            apply(to: window, sizing: sizing)
        }
        for view in views.allObjects { DialogTextScaling.apply(factor, to: view) }
    }

    private func apply(to window: NSWindow, sizing: Sizing) {
        guard let content = window.contentView else { return }
        DialogTextScaling.apply(factor, to: content)
        if increasesContrast() { DialogContrast.strengthen(content) }
        relayouts.object(forKey: window)?.run()
        switch sizing {
        case .fit:
            SheetBuilder.fitToContent(window)
        case .grow:
            content.layoutSubtreeIfNeeded()
            let fitting = content.fittingSize
            let current = window.contentRect(forFrameRect: window.frame).size
            if fitting.width > current.width || fitting.height > current.height {
                window.setContentSize(NSSize(width: max(fitting.width, current.width), height: max(fitting.height, current.height)))
            }
        case .keep:
            break
        }
    }
}

/// A dialog host that scales every sheet to the app text size before it appears (A11Y-G081).
@MainActor
final class ScalingDialogHost: DialogPresentationHost {
    private let base: any DialogPresentationHost
    private let scaler: DialogTextScaler

    init(base: any DialogPresentationHost, scaler: DialogTextScaler) {
        self.base = base
        self.scaler = scaler
    }

    func present(_ window: NSWindow, placement: DialogPlacement) {
        if window is DialogWindow { scaler.register(window, sizing: .fit) }
        base.present(window, placement: placement)
    }

    func dismiss(_ window: NSWindow) {
        base.dismiss(window)
    }
}

/// Text contrast of the dialogs with Increase Contrast or "Increase text contrast" (OPS-052,
/// A11Y-G093): every text whose colour falls below 4.5 : 1 (3 : 1 for large text) on the window
/// background in light or dark appearance is drawn in a stronger variant of its own semantic
/// colour — blended towards the label colour of each appearance until it meets the minimum —
/// so error texts stay red and notes stay grey, but readable.
@MainActor
public enum DialogContrast {
    /// The appearances the dialogs are checked in.
    public static var appearances: [NSAppearance] {
        [NSAppearance.Name.aqua, .darkAqua].compactMap { NSAppearance(named: $0) }
    }

    /// The contrast of `color` on `background` in `appearance`, `nil` when it cannot be resolved.
    public static func ratio(of color: NSColor, on background: NSColor, in appearance: NSAppearance) -> Double? {
        guard let foreground = ContrastMath.RGBA(color, in: appearance), let back = ContrastMath.RGBA(background, in: appearance) else { return nil }
        return ContrastMath.contrastRatio(foreground, on: back.composited(over: ContrastMath.RGBA(red: 1, green: 1, blue: 1)))
    }

    /// The minimum contrast of a text field's font (WCAG 1.4.3).
    static func minimum(for font: NSFont?) -> Double {
        let size = font?.pointSize ?? Typography.bodySize
        let isBold = font?.fontDescriptor.symbolicTraits.contains(.bold) ?? false
        return ContrastMath.minimumTextContrast(pointSize: size, isBold: isBold)
    }

    /// The texts of `view` that fall below their minimum in light or dark appearance, as
    /// "text: ratio (appearance)" (the audit of the tests).
    public static func lowContrastTexts(in view: NSView, background: NSColor = .windowBackgroundColor) -> [String] {
        var findings: [String] = []
        for field in textFields(in: view) {
            guard let color = field.textColor else { continue }
            let minimum = minimum(for: field.font)
            for appearance in appearances {
                guard let ratio = ratio(of: color, on: background, in: appearance), ratio < minimum else { continue }
                findings.append("“\(field.stringValue)”: \(String(format: "%.2f", ratio)) (\(appearance.name.rawValue))") // lint:allow contrast audit text for tests, not user-visible
            }
        }
        return findings
    }

    /// Strengthens every text of `view` that falls below its minimum.
    public static func strengthen(_ view: NSView, background: NSColor = .windowBackgroundColor) {
        for field in textFields(in: view) {
            guard let color = field.textColor else { continue }
            let minimum = minimum(for: field.font)
            let weak = appearances.contains { appearance in (ratio(of: color, on: background, in: appearance) ?? 21) < minimum }
            if weak { field.textColor = strengthened(color, minimum: minimum, background: background) }
        }
    }

    /// `color` blended towards the label colour in each appearance until it reaches `minimum`.
    public static func strengthened(_ color: NSColor, minimum: Double, background: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            var resolved = color
            appearance.performAsCurrentDrawingAppearance {
                let base = color.usingColorSpace(.sRGB) ?? color
                let label = NSColor.labelColor.withAlphaComponent(1).usingColorSpace(.sRGB) ?? .labelColor
                for fraction in stride(from: 0.0, through: 1.0, by: 0.1) {
                    let candidate = (base.withAlphaComponent(1).blended(withFraction: fraction, of: label) ?? label)
                    resolved = candidate
                    if let ratio = ratio(of: candidate, on: background, in: appearance), ratio >= minimum { break }
                }
            }
            return resolved
        }
    }

    private static func textFields(in view: NSView) -> [NSTextField] {
        var result: [NSTextField] = []
        if let field = view as? NSTextField, !field.isHidden, !field.stringValue.isEmpty, !field.isBezeled { result.append(field) }
        for subview in view.subviews where !subview.isHidden { result += textFields(in: subview) }
        // The other tabs of a tab view are outside the view tree until they are selected.
        if let tabView = view as? NSTabView {
            for item in tabView.tabViewItems {
                guard let itemView = item.view, !itemView.isDescendant(of: tabView) else { continue }
                result += textFields(in: itemView)
            }
        }
        return result
    }
}
