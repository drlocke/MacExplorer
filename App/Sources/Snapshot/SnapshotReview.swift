#if !DISTRIBUTION
import AppKit
import ExplorerChromeUI
import ExplorerCore
import Foundation

/// The localization review of a snapshot window (MAC-G088, PANE-165): written into the
/// snapshot's texts, so the localization runs of the hosted tests (English, German, German
/// double length, pseudo accented, fallback French, missing strings shown, right-to-left) can
/// check a real window of a separately launched app without reading the picture.
nonisolated struct SnapshotReview: Codable, Hashable, Sendable {
    /// The names, titles, values and help texts of the window's accessibility tree, in walk order
    /// (at most ``elementLimit`` elements).
    var accessibilityTexts: [String]
    /// The visible controls and labels whose text does not fit and that offer no tooltip with the
    /// full text ("role “text” needs N pt, has M pt").
    var clippedTexts: [String]
    /// The command bar's commands that moved into its "…" menu.
    var commandBarOverflow: [String]
    /// How far the command bar collapsed its labels to fit (0 = every label shown).
    var commandBarCollapseStage: Int?
    /// The horizontal position of the navigation pane and the content area in the window (both
    /// in window coordinates; the pane is right of the content when the layout is mirrored).
    var navigationPaneMinX: Double?
    var contentMinX: Double?
    /// The horizontal position of the right (details or preview) pane in the window, when shown.
    var rightPaneMinX: Double?
    /// The texts of the right pane's accessibility tree (PANE-165: the details and preview panes
    /// are reviewed like the rest of the window).
    var rightPaneTexts: [String] = []
    /// The layout direction of the window's content ("leftToRight" or "rightToLeft").
    var layoutDirection: String
    /// The largest font of the content area's labels in points (the app text size scales it,
    /// A11Y-G081, A11Y-G135).
    var largestFontSize: Double?
    /// The reviews of the dialogs opened with `--snapshot-dialog`, by name
    /// ("properties.general", "properties.details" …).
    var dialogs: [String: DialogReview] = [:]

    /// The review of one dialog window or tab: the texts of its accessibility tree and the texts
    /// that do not fit.
    struct DialogReview: Codable, Hashable, Sendable {
        /// The window title.
        var title: String
        /// The names, titles, values and help texts of the window's accessibility tree.
        var accessibilityTexts: [String]
        /// The visible controls and labels whose text does not fit and that offer no tooltip.
        var clippedTexts: [String]

        /// The review of a dialog window.
        @MainActor
        init(window: NSWindow) {
            title = window.title
            var texts: [String] = []
            SnapshotReview.walk(window) { element in
                for text in [element.accessibilityLabel(), element.accessibilityTitle(), element.accessibilityValue() as? String, element.accessibilityHelp()] {
                    if let text, !text.isEmpty { texts.append(text) }
                }
            }
            accessibilityTexts = texts
            var clipped: [String] = []
            if let content = window.contentView { SnapshotReview.collectClippedTexts(in: content, into: &clipped) }
            clippedTexts = clipped
        }
    }

    /// The most elements the walk visits.
    static let elementLimit = 6_000

    /// The review of a browser window.
    @MainActor
    init(window: NSWindow, controller: ExplorerWindowController) {
        var texts: [String] = []
        Self.walk(window) { element in
            for text in [element.accessibilityLabel(), element.accessibilityTitle(), element.accessibilityValue() as? String, element.accessibilityHelp()] {
                if let text, !text.isEmpty { texts.append(text) }
            }
        }
        accessibilityTexts = texts
        var clipped: [String] = []
        if let content = window.contentView { Self.collectClippedTexts(in: content, into: &clipped) }
        clippedTexts = clipped
        commandBarOverflow = controller.panes.commandBar.overflowedCommands.map(\.rawValue)
        commandBarCollapseStage = controller.panes.commandBar.arrangement?.collapseStage
        let navigation = controller.panes.navigationPane.view
        if navigation.window != nil, !navigation.isHiddenOrHasHiddenAncestor, navigation.bounds.width > 0 {
            navigationPaneMinX = Double(navigation.convert(navigation.bounds, to: nil).minX)
        }
        let content = controller.currentContentViewController.view
        if content.window != nil, content.bounds.width > 0 {
            contentMinX = Double(content.convert(content.bounds, to: nil).minX)
        }
        let rightPane = controller.panes.rightPane
        if rightPane.mode != .none, rightPane.view.window != nil, !rightPane.view.isHiddenOrHasHiddenAncestor, rightPane.view.bounds.width > 0 {
            rightPaneMinX = Double(rightPane.view.convert(rightPane.view.bounds, to: nil).minX)
            var paneTexts: [String] = []
            Self.walk(rightPane.view) { element in
                for text in [element.accessibilityLabel(), element.accessibilityTitle(), element.accessibilityValue() as? String, element.accessibilityHelp()] {
                    if let text, !text.isEmpty { paneTexts.append(text) }
                }
            }
            // The details pane is SwiftUI, whose accessibility tree is not walkable from inside
            // the process: its texts come from the content the view renders.
            if rightPane.mode.showsDetails, let content = rightPane.details?.model.content {
                paneTexts += [content.header.title] + [content.header.subtitle].compactMap { $0 }
                for section in content.sections {
                    paneTexts.append(section.title)
                    for row in section.rows { paneTexts += [row.label, row.valueText] }
                }
                paneTexts += content.actions.map(\.title)
                paneTexts = paneTexts.filter { !$0.isEmpty }
            }
            rightPaneTexts = paneTexts
        }
        layoutDirection = window.contentView?.userInterfaceLayoutDirection == .rightToLeft ? "rightToLeft" : "leftToRight"
        largestFontSize = Self.largestFontSize(in: content).map(Double.init)
    }

    /// The largest point size of the visible labels below `view`.
    @MainActor
    static func largestFontSize(in view: NSView) -> CGFloat? {
        guard !view.isHidden else { return nil }
        var largest = (view as? NSTextField).flatMap { $0.stringValue.isEmpty ? nil : $0.font?.pointSize }
        for subview in view.subviews {
            if let size = largestFontSize(in: subview) { largest = max(largest ?? 0, size) }
        }
        return largest
    }

    /// Visits every element `accessibilityChildren()` reaches below `root`, depth first.
    @MainActor
    static func walk(_ root: Any, visit: (any NSAccessibilityProtocol) -> Void) {
        var seen = Set<ObjectIdentifier>()
        var count = 0
        func step(_ element: Any, depth: Int) {
            guard count < elementLimit, depth < 40, let object = element as? NSObject, seen.insert(ObjectIdentifier(object)).inserted else { return }
            if let view = object as? NSView, view.isHiddenOrHasHiddenAncestor { return }
            guard let accessible = object as? any NSAccessibilityProtocol else { return }
            count += 1
            visit(accessible)
            for child in accessible.accessibilityChildren() ?? [] { step(child, depth: depth + 1) }
        }
        step(root, depth: 0)
    }

    /// The labels and titled controls below `view` whose text does not fit (PANE-165: no label
    /// is clipped without a tooltip).
    @MainActor
    static func collectClippedTexts(in view: NSView, into result: inout [String]) {
        guard !view.isHidden, view.alphaValue > 0 else { return }
        if let field = view as? NSTextField, let issue = clippedText(of: field) {
            result.append(issue)
        } else if let button = view as? NSButton, let issue = clippedTitle(of: button) {
            result.append(issue)
        } else if let tabView = view as? NSTabView {
            result += clippedTabTitles(of: tabView)
        }
        for subview in view.subviews { collectClippedTexts(in: subview, into: &result) }
    }

    /// The height one line of `font` needs.
    @MainActor
    static func lineHeight(of font: NSFont?) -> CGFloat {
        NSLayoutManager().defaultLineHeight(for: font ?? .systemFont(ofSize: NSFont.systemFontSize))
    }

    /// A label whose text does not fit and that neither truncates with a tooltip nor wraps, or an
    /// editable field that is lower than its line or cuts off its placeholder without a tooltip.
    @MainActor
    static func clippedText(of field: NSTextField) -> String? {
        guard field.window != nil, field.bounds.width > 0, field.bounds.height > 0, let cell = field.cell else { return nil }
        let unbounded = NSRect(x: 0, y: 0, width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        if field.isEditable {
            // An editable field scrolls its text; its line and its placeholder must fit.
            guard field.isBezeled || field.drawsBackground || cell.isBezeled else { return nil }
            let height = cell.cellSize(forBounds: unbounded).height
            if field.bounds.height + 1 < height {
                return "field “\(field.placeholderString ?? field.stringValue)” needs \(Int(height)) pt height, has \(Int(field.bounds.height)) pt"
            }
            guard field.stringValue.isEmpty, let placeholder = field.placeholderString, !placeholder.isEmpty, !hasTooltip(field) else { return nil }
            let attributes: [NSAttributedString.Key: Any] = [.font: field.font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)]
            let needed = ceil((placeholder as NSString).size(withAttributes: attributes).width)
            let available = cell.drawingRect(forBounds: field.bounds).width
            guard needed > available + 1 else { return nil }
            return "placeholder “\(placeholder)” needs \(Int(needed)) pt, has \(Int(available)) pt"
        }
        let text = field.stringValue
        guard !text.isEmpty else { return nil }
        // Truncating and clipping labels show one line whatever their maximum number of lines
        // (`NSTextField(labelWithString:)` has no limit but clips).
        let wraps = field.lineBreakMode == .byWordWrapping || field.lineBreakMode == .byCharWrapping || field.maximumNumberOfLines > 1
        if wraps {
            let needed = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: field.bounds.width, height: .greatestFiniteMagnitude)).height
            guard needed > field.bounds.height + 1, !cell.truncatesLastVisibleLine || !hasTooltip(field) else { return nil }
            return "label “\(text)” needs \(Int(needed)) pt height, has \(Int(field.bounds.height)) pt"
        }
        let needed = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: .greatestFiniteMagnitude, height: field.bounds.height)).width
        guard needed > field.bounds.width + 1 else { return nil }
        let truncates = field.lineBreakMode == .byTruncatingTail || field.lineBreakMode == .byTruncatingMiddle || field.lineBreakMode == .byTruncatingHead
        if truncates, hasTooltip(field) || field.allowsExpansionToolTips || showsExpansionToolTips(field) { return nil }
        return "label “\(text)” needs \(Int(needed)) pt, has \(Int(field.bounds.width)) pt"
    }

    /// A button whose title is cut off (buttons never truncate their titles).
    @MainActor
    static func clippedTitle(of button: NSButton) -> String? {
        let title = button.title
        guard !title.isEmpty, button.imagePosition != .imageOnly, button.window != nil, button.bounds.width > 0, let cell = button.cell else { return nil }
        let needed = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: .greatestFiniteMagnitude, height: button.bounds.height)).width
        guard needed > button.bounds.width + 1, !hasTooltip(button) else { return nil }
        return "button “\(title)” needs \(Int(needed)) pt, has \(Int(button.bounds.width)) pt"
    }

    /// A tab bar that cuts off its titles: AppKit draws the tabs with a control inside the tab
    /// view, which must be as wide as its titles need and as high as one line of them.
    @MainActor
    static func clippedTabTitles(of tabView: NSTabView) -> [String] {
        guard tabView.window != nil, tabView.tabViewType == .topTabsBezelBorder || tabView.tabViewType == .bottomTabsBezelBorder,
              let bar = tabView.subviews.first(where: { subview in !tabView.tabViewItems.contains { $0.view === subview } && subview is NSControl }),
              bar.bounds.width > 0 else { return [] }
        let titles = tabView.tabViewItems.map(\.label).joined(separator: " | ")
        var issues: [String] = []
        let needed = bar.intrinsicContentSize
        let available = min(bar.frame.width, tabView.bounds.width)
        if needed.width > available + 1 { issues.append("tabs “\(titles)” need \(Int(needed.width)) pt, have \(Int(available)) pt") }
        let line = lineHeight(of: tabView.font)
        if bar.bounds.height + 1 < line {
            issues.append("tabs “\(titles)” need \(Int(line)) pt height, have \(Int(bar.bounds.height)) pt")
        }
        return issues
    }

    /// Whether the view is a cell of a table or outline view that shows the whole text of a
    /// truncated cell when the pointer rests on it (`NSTableView.allowsExpansionToolTips`, as the
    /// navigation pane does).
    @MainActor
    private static func showsExpansionToolTips(_ view: NSView) -> Bool {
        var current = view.superview
        while let candidate = current {
            if let table = candidate as? NSTableView { return table.allowsExpansionToolTips }
            current = candidate.superview
        }
        return false
    }

    /// Whether hovering the view shows a tooltip: its own, or that of the control it is part of
    /// (a tab's title label shows the tab's tooltip; the two closest ancestors count).
    @MainActor
    private static func hasTooltip(_ view: NSView) -> Bool {
        var current: NSView? = view
        for _ in 0..<3 {
            guard let candidate = current else { return false }
            if !(candidate.toolTip ?? "").isEmpty { return true }
            current = candidate.superview
        }
        return false
    }

    /// Whether a text is a String Catalog key shown in capitals (`-NSShowNonLocalizedStrings YES`
    /// marks keys without a value of the language that way).
    static func isUppercasedKey(_ text: String) -> Bool {
        text.range(of: #"^[A-Z][A-Z0-9_]*(\.[A-Z0-9_%@ ]+)+$"#, options: .regularExpression) != nil
    }
}
#endif
