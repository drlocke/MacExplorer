import AppKit
import Foundation

/// One element of a dialog's accessibility tree as the audit sees it.
@MainActor
struct AuditedElement {
    /// The element.
    let object: NSObject
    /// Its role.
    let role: NSAccessibility.Role?
    /// Its subrole.
    let subrole: NSAccessibility.Subrole?
    /// `accessibilityLabel()`.
    let label: String
    /// `accessibilityTitle()`.
    let title: String
    /// The text the control shows (a button's title), empty for icon-only controls.
    let visibleText: String
    /// The frame in screen coordinates.
    let frame: NSRect
    /// The element's parent as it reports it.
    let reportedParent: AnyObject?
    /// The element that listed it as a child.
    let listingParent: AnyObject?
    /// The roles from the root to the element ("AXWindow > AXGroup > AXButton").
    let path: String

    /// The name a user hears: the label, else the title.
    var name: String { label.isEmpty ? title : label }

    /// A short description for issue lists.
    var summary: String { "\(path) “\(name)”" + (visibleText.isEmpty ? "" : " [shows “\(visibleText)”]") }

    /// Whether the element is actionable (it needs a name and a hit region). AppKit's own
    /// window buttons and scroll-bar parts are the system's and are left out.
    var isActionable: Bool {
        guard let role, DialogAccessibilityAudit.actionableRoles.contains(role) else { return false }
        if let subrole, DialogAccessibilityAudit.systemSubroles.contains(subrole) { return false }
        return !path.contains("AXScrollBar")
    }

    /// Whether the control shows a text title next to its glyph (a check box or radio button
    /// with a label: the label is part of its hit region).
    var isLabelledToggle: Bool {
        (role == .checkBox || role == .radioButton) && (!visibleText.isEmpty || (!name.isEmpty && frame.width >= 2 * frame.height))
    }
}

/// The in-process accessibility audit of the dialogs (A11Y-G060, A11Y-G066, A11Y-G083,
/// A11Y-G130), the same rules as the App's hosted `AccessibilityWalker`: every actionable
/// element has a name, every hit region is at least 20 × 20 pt (a labelled check box or radio
/// button 14 pt high), every element reports the parent that lists it and has a role, and no
/// label is clipped. The package tests run it on every dialog state so a regression fails
/// here, before the hosted walk.
@MainActor
enum DialogAccessibilityAudit {
    /// The subroles of AppKit's window buttons (named and sized by the system).
    static let systemSubroles: Set<NSAccessibility.Subrole> = [.closeButton, .minimizeButton, .zoomButton, .fullScreenButton, .toolbarButton]

    /// The roles that need a name and a hit region.
    static let actionableRoles: Set<NSAccessibility.Role> = [
        .button, .checkBox, .radioButton, .popUpButton, .menuButton, .disclosureTriangle, .slider, .link, .comboBox, .incrementor,
    ]

    /// Every element below `root`, depth first.
    static func elements(of root: Any, limit: Int = 20_000, depth: Int = 40) -> [AuditedElement] {
        var result: [AuditedElement] = []
        var seen = Set<ObjectIdentifier>()
        func visit(_ element: Any, parent: AnyObject?, path: [String], level: Int) {
            guard result.count < limit, level < depth, let object = element as? NSObject,
                  seen.insert(ObjectIdentifier(object)).inserted else { return }
            if let view = object as? NSView, view.isHiddenOrHasHiddenAncestor { return }
            guard let element = object as? any NSAccessibilityProtocol else { return }
            let role = element.accessibilityRole()
            let current = path + [role?.rawValue ?? "?"]
            let isElement = (object as? NSView).map { $0.isAccessibilityElement() } ?? true
            if isElement || object is NSWindow {
                let visibleText: String = {
                    if let button = object as? NSButton, button.imagePosition != .imageOnly { return button.title }
                    if let popUp = object as? NSPopUpButton { return popUp.titleOfSelectedItem ?? "" }
                    return ""
                }()
                result.append(AuditedElement(object: object, role: role, subrole: element.accessibilitySubrole(),
                                             label: element.accessibilityLabel() ?? "", title: element.accessibilityTitle() ?? "",
                                             visibleText: visibleText, frame: element.accessibilityFrame(),
                                             reportedParent: element.accessibilityParent() as AnyObject?, listingParent: parent,
                                             path: current.joined(separator: " > ")))
            }
            for child in element.accessibilityChildren() ?? [] {
                visit(child, parent: object, path: current, level: level + 1)
            }
        }
        visit(root, parent: nil, path: [], level: 0)
        return result
    }

    /// Actionable elements without a name (A11Y-G060).
    static func unnamedControls(in window: NSWindow) -> [String] {
        elements(of: window).filter { $0.isActionable && $0.name.trimmingCharacters(in: .whitespaces).isEmpty }.map(\.summary)
    }

    /// Actionable elements whose hit region is under 20 × 20 pt (A11Y-G066, A11Y-G130); a
    /// labelled check box or radio button counts its label, so 14 pt of height are enough.
    static func smallHitRegions(in window: NSWindow) -> [String] {
        elements(of: window).compactMap { element in
            guard element.isActionable, element.frame.width > 0, element.frame.height > 0 else { return nil }
            let minimumHeight: CGFloat = element.isLabelledToggle ? 14 : 20
            guard element.frame.width < 20 || element.frame.height < minimumHeight else { return nil }
            return "\(element.summary) is \(Int(element.frame.width))×\(Int(element.frame.height)) pt"
        }
    }

    /// Elements whose reported parent is not the element that lists them as a child, and
    /// elements without a role (the hosted walk's `parentChild` and `elementDetection` rules):
    /// VoiceOver cannot move between them and their container.
    static func treeIssues(in window: NSWindow) -> [String] {
        elements(of: window).compactMap { element in
            if element.role == nil || element.role?.rawValue == "AXUnknown" { return "\(element.summary) has no role" }
            guard let listing = element.listingParent, let reported = element.reportedParent, !(element.object is NSWindow),
                  !isSameElement(listing, reported) else { return nil }
            return "\(element.summary) reports another parent"
        }
    }

    /// Whether two parents are the same element (a view and its cell, or an ignored container
    /// AppKit skips, count as the same), as the hosted walk decides it.
    static func isSameElement(_ listing: AnyObject, _ reported: AnyObject) -> Bool {
        if listing === reported { return true }
        if let view = listing as? NSView, let reportedView = reported as? NSView {
            return view.isDescendant(of: reportedView) || reportedView.isDescendant(of: view)
        }
        if let view = listing as? NSView, (view as? NSControl)?.cell === reported { return true }
        if let window = reported as? NSWindow, let view = listing as? NSView { return view.window === window }
        return false
    }

    /// Labels whose text does not fit and is neither truncated nor wrapped (A11Y-G083).
    static func clippedLabels(in window: NSWindow) -> [String] {
        guard let content = window.contentView else { return [] }
        return ([content] + content.allSubviews).compactMap { view in
            guard let field = view as? NSTextField, !field.isHiddenOrHasHiddenAncestor, isClipped(field) else { return nil }
            return "“\(field.stringValue)” needs \(Int(neededWidth(of: field))) pt, has \(Int(field.bounds.width)) pt"
        }
    }

    /// Visible controls and labels of one container that overlap each other (a dialog that does
    /// not grow with its text, A11Y-G083).
    static func overlaps(in window: NSWindow) -> [String] {
        var issues: [String] = []
        func describe(_ view: NSView) -> String {
            "\(type(of: view)) “\((view as? NSTextField)?.stringValue ?? (view as? NSButton)?.title ?? "")”"
        }
        func isLeaf(_ view: NSView) -> Bool {
            (view is NSTextField || view is NSButton || view is NSPopUpButton || view is NSSlider || view is NSSegmentedControl)
                && !view.isHiddenOrHasHiddenAncestor && view.alphaValue > 0 && view.frame.width > 1 && view.frame.height > 1
        }
        func visit(_ view: NSView) {
            let leaves = view.subviews.filter(isLeaf)
            for (index, first) in leaves.enumerated() {
                for second in leaves.dropFirst(index + 1) {
                    let overlap = first.frame.intersection(second.frame)
                    if !overlap.isNull, overlap.width > 2, overlap.height > 2 { issues.append("\(describe(first)) and \(describe(second))") }
                }
            }
            for subview in view.subviews where !subview.isHidden { visit(subview) }
        }
        if let content = window.contentView { visit(content) }
        return issues
    }

    // MARK: Text that does not fit (the App's SnapshotReview rules, A11Y-G083, MAC-G088)

    /// Every text below the window's content that does not fit, by the rules of the App's
    /// localization and display-settings review (`SnapshotReview.collectClippedTexts`): a label
    /// that needs more width (truncated without a tooltip) or more height (wrapped) than it has, a
    /// button whose title is cut off without a tooltip, plus what that review only sees in the
    /// picture: a single-line label or editable field lower than its line, a placeholder cut
    /// off, and a tab whose title the tab bar truncates.
    static func clippedTexts(in window: NSWindow) -> [String] {
        var result: [String] = []
        if let content = window.contentView { collectClippedTexts(in: content, into: &result) }
        return result
    }

    private static func collectClippedTexts(in view: NSView, into result: inout [String]) {
        guard !view.isHidden, view.alphaValue > 0 else { return }
        if let field = view as? NSTextField {
            if let issue = clippedText(of: field) { result.append(issue) }
        } else if let button = view as? NSButton {
            if let issue = clippedTitle(of: button) { result.append(issue) }
        } else if let tabView = view as? NSTabView {
            result += clippedTabTitles(of: tabView)
        }
        for subview in view.subviews { collectClippedTexts(in: subview, into: &result) }
    }

    /// The height one line of `font` needs.
    static func lineHeight(of font: NSFont?) -> CGFloat {
        NSLayoutManager().defaultLineHeight(for: font ?? .systemFont(ofSize: NSFont.systemFontSize))
    }

    /// A label (or an empty field's placeholder) whose text does not fit.
    static func clippedText(of field: NSTextField) -> String? {
        guard field.window != nil, field.bounds.width > 0, field.bounds.height > 0, let cell = field.cell else { return nil }
        let unbounded = NSRect(x: 0, y: 0, width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        if field.isEditable {
            // An editable field scrolls its text; its placeholder and its line must fit.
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
        // Truncating and clipping labels show one line whatever their maximum number of lines.
        let wraps = field.lineBreakMode == .byWordWrapping || field.lineBreakMode == .byCharWrapping || field.maximumNumberOfLines > 1
        if wraps {
            let needed = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: field.bounds.width, height: .greatestFiniteMagnitude)).height
            guard needed > field.bounds.height + 1, !cell.truncatesLastVisibleLine || !hasTooltip(field) else { return nil }
            return "label “\(text)” needs \(Int(needed)) pt height, has \(Int(field.bounds.height)) pt"
        }
        let lineHeight = cell.cellSize(forBounds: unbounded).height
        if field.bounds.height + 1 < lineHeight {
            return "label “\(text)” needs \(Int(lineHeight)) pt height, has \(Int(field.bounds.height)) pt"
        }
        let needed = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: .greatestFiniteMagnitude, height: field.bounds.height)).width
        guard needed > field.bounds.width + 1 else { return nil }
        let truncates = field.lineBreakMode == .byTruncatingTail || field.lineBreakMode == .byTruncatingMiddle || field.lineBreakMode == .byTruncatingHead
        if truncates, hasTooltip(field) || field.allowsExpansionToolTips { return nil }
        return "label “\(text)” needs \(Int(needed)) pt, has \(Int(field.bounds.width)) pt"
    }

    /// A button whose title is cut off (buttons never truncate their titles) and that offers no
    /// tooltip with it.
    static func clippedTitle(of button: NSButton) -> String? {
        let title = button.title
        guard !title.isEmpty, button.imagePosition != .imageOnly, button.window != nil, button.bounds.width > 0, let cell = button.cell else { return nil }
        let needed = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: .greatestFiniteMagnitude, height: button.bounds.height)).width
        guard needed > button.bounds.width + 1, !hasTooltip(button) else { return nil }
        return "button “\(title)” needs \(Int(needed)) pt, has \(Int(button.bounds.width)) pt"
    }

    /// A tab bar that cuts off its titles: AppKit draws the tabs with a control inside the tab
    /// view, which must be as wide as its titles need and as high as one line of them.
    static func clippedTabTitles(of tabView: NSTabView) -> [String] {
        guard tabView.window != nil, tabView.tabViewType == .topTabsBezelBorder || tabView.tabViewType == .bottomTabsBezelBorder,
              let bar = tabView.subviews.first(where: { subview in !tabView.tabViewItems.contains { $0.view === subview } && subview is NSControl }),
              bar.bounds.width > 0 else { return [] }
        let titles = tabView.tabViewItems.map(\.label).joined(separator: " | ")
        var issues: [String] = []
        let needed = bar.intrinsicContentSize
        let available = min(bar.frame.width, tabView.bounds.width)
        if needed.width > available + 1 { issues.append("tabs “\(titles)” need \(Int(needed.width)) pt, have \(Int(available)) pt") }
        if bar.bounds.height + 1 < lineHeight(of: tabView.font) {
            issues.append("tabs “\(titles)” need \(Int(lineHeight(of: tabView.font))) pt height, have \(Int(bar.bounds.height)) pt")
        }
        return issues
    }

    /// Whether hovering the view shows a tooltip: its own, or that of the control it is part of
    /// (the two closest ancestors count, as in the App's review).
    static func hasTooltip(_ view: NSView) -> Bool {
        var current: NSView? = view
        for _ in 0..<3 {
            guard let candidate = current else { return false }
            if !(candidate.toolTip ?? "").isEmpty { return true }
            current = candidate.superview
        }
        return false
    }

    // MARK: German double length (MAC-G088)

    /// Doubles every visible text below `view` like `-NSDoubleLocalizedStrings YES` (labels,
    /// button titles, pop-up items, placeholders, tab labels); the dialog then has to fit it.
    static func doubleTexts(in view: NSView) {
        switch view {
        case let popUp as NSPopUpButton:
            for item in popUp.itemArray where !item.title.isEmpty { item.title += item.title }
            popUp.synchronizeTitleAndSelectedItem()
        case let button as NSButton:
            if !button.title.isEmpty, button.imagePosition != .imageOnly { button.title += button.title }
        case let field as NSTextField:
            if !field.isEditable, !field.stringValue.isEmpty { field.stringValue += field.stringValue }
            if let placeholder = field.placeholderString, !placeholder.isEmpty { field.placeholderString = placeholder + placeholder }
        case let tabView as NSTabView:
            for item in tabView.tabViewItems where !item.label.isEmpty { item.label += item.label }
        default:
            break
        }
        for subview in view.subviews { doubleTexts(in: subview) }
        if let tabView = view as? NSTabView {
            for item in tabView.tabViewItems {
                if let itemView = item.view, itemView.superview == nil { doubleTexts(in: itemView) }
            }
        }
        view.invalidateIntrinsicContentSize()
    }

    /// Every issue of the audit, prefixed with its rule.
    static func issues(in window: NSWindow) -> [String] {
        unnamedControls(in: window).map { "unnamed: \($0)" } + smallHitRegions(in: window).map { "hitRegion: \($0)" }
            + treeIssues(in: window).map { "tree: \($0)" } + clippedLabels(in: window).map { "clipped: \($0)" }
    }

    /// The width a label needs for its text on one line.
    static func neededWidth(of field: NSTextField) -> CGFloat {
        field.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: CGFloat.greatestFiniteMagnitude, height: field.bounds.height)).width ?? 0
    }

    /// Whether a label's text does not fit and is neither truncated with an ellipsis nor wrapped.
    static func isClipped(_ field: NSTextField) -> Bool {
        guard !field.isHidden, !field.stringValue.isEmpty, field.bounds.width > 0, field.lineBreakMode == .byClipping, !field.isEditable else {
            return false
        }
        return neededWidth(of: field) > field.bounds.width + 1
    }

    /// Lays a window out the way the hosted walk sees it: the content is laid out and displayed
    /// off screen.
    static func prepare(_ window: NSWindow) {
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
    }
}
