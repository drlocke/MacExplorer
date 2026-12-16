import AppKit
import Foundation
@testable import MacExplorer

/// One element of the accessibility tree as the audits see it.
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
    /// `accessibilityHelp()` (the tooltip of most controls).
    let help: String
    /// The text the control shows (a button's title), empty for icon-only controls.
    let visibleText: String
    /// The tooltip of a view.
    let toolTip: String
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
        guard let role, AccessibilityWalker.actionableRoles.contains(role) else { return false }
        if let subrole, AccessibilityWalker.systemSubroles.contains(subrole) { return false }
        if path.contains("AXScrollBar") { return false }
        return true
    }

    /// Whether the control shows a text title next to its glyph (a check box or radio button
    /// with a label: the label is part of its hit region).
    var isLabelledToggle: Bool {
        (role == .checkBox || role == .radioButton) && (!visibleText.isEmpty || (!name.isEmpty && frame.width >= 2 * frame.height))
    }
}

/// Walks the accessibility tree of a window (the in-process audits of A11Y-G130 and A11Y-G060,
/// D-43: no XCUITest): every element `accessibilityChildren()` reaches, depth first.
@MainActor
enum AccessibilityWalker {
    /// The subroles of AppKit's window buttons (named and sized by the system).
    static let systemSubroles: Set<NSAccessibility.Subrole> = [.closeButton, .minimizeButton, .zoomButton, .fullScreenButton, .toolbarButton]

    /// The roles that need a name and a hit region.
    static let actionableRoles: Set<NSAccessibility.Role> = [
        .button, .checkBox, .radioButton, .popUpButton, .menuButton, .disclosureTriangle, .slider, .link, .comboBox, .incrementor,
    ]

    /// Every element below `root` (at most `limit` elements, `depth` levels).
    static func elements(of root: Any, limit: Int = 20_000, depth: Int = 40) -> [AuditedElement] {
        var result: [AuditedElement] = []
        var seen = Set<ObjectIdentifier>()
        func visit(_ element: Any, parent: AnyObject?, path: [String], level: Int) {
            guard result.count < limit, level < depth, let object = element as? NSObject,
                  seen.insert(ObjectIdentifier(object)).inserted else { return }
            if let view = object as? NSView, view.isHiddenOrHasHiddenAncestor { return }
            guard let element = object as? any NSAccessibilityProtocol else { return }
            let role = element.accessibilityRole()
            let roleName = role?.rawValue ?? "?"
            let current = path + [roleName]
            let isElement = (object as? NSView).map { $0.isAccessibilityElement() } ?? true
            // Evaluated before the `||`: its autoclosure would capture `object` (a Release-build
            // "sending 'object' risks causing data races" warning).
            let isWindow = object is NSWindow
            if isElement || isWindow {
                let button = object as? NSButton
                let visibleText: String = {
                    if let button, button.imagePosition != .imageOnly { return button.title }
                    if let popUp = object as? NSPopUpButton { return popUp.titleOfSelectedItem ?? "" }
                    return ""
                }()
                let label = element.accessibilityLabel() ?? ""
                result.append(AuditedElement(
                    object: object, role: role, subrole: element.accessibilitySubrole(), label: label,
                    title: element.accessibilityTitle() ?? "", help: element.accessibilityHelp() ?? "", visibleText: visibleText,
                    toolTip: (object as? NSView)?.toolTip ?? "", frame: element.accessibilityFrame(),
                    reportedParent: element.accessibilityParent() as AnyObject?, listingParent: parent, path: current.joined(separator: " > ")
                ))
            }
            for child in element.accessibilityChildren() ?? [] {
                visit(child, parent: object, path: current, level: level + 1)
            }
        }
        visit(root, parent: nil, path: [], level: 0)
        return result
    }

    // MARK: Audits (A11Y-G130)

    /// The issues of a window's tree: actionable elements without a name, hit regions under
    /// 20 pt, children whose parent is not the element that lists them, clipped labels and
    /// undetected elements.
    static func audit(_ window: NSWindow) -> [String] {
        var issues: [String] = []
        let elements = Self.elements(of: window)
        let visible = window.frame
        for element in elements {
            if element.isActionable, element.name.trimmingCharacters(in: .whitespaces).isEmpty {
                issues.append("sufficientElementDescription: \(element.summary)")
            }
            // Hit regions of at least 20 × 20 pt; a labelled check box or radio button counts its
            // label, so its regular 16 pt control height is enough.
            let minimumHeight: CGFloat = element.isLabelledToggle ? 14 : 20
            if element.isActionable, element.frame.intersects(visible), element.frame.width > 0, element.frame.height > 0,
               element.frame.width < 20 || element.frame.height < minimumHeight {
                issues.append("hitRegion: \(element.summary) is \(Int(element.frame.width))×\(Int(element.frame.height)) pt")
            }
            if let listing = element.listingParent, let reported = element.reportedParent, !(element.object is NSWindow),
               !isSameElement(listing, reported) {
                issues.append("parentChild: \(element.summary) reports another parent")
            }
            if element.role == nil || element.role?.rawValue == "AXUnknown" {
                issues.append("elementDetection: \(element.summary) has no role")
            }
            if let field = element.object as? NSTextField, isClipped(field) {
                issues.append("textClipped: \(element.summary) “\(field.stringValue)”")
            }

        }
        return issues
    }

    /// Whether two parents are the same element (a view and its cell, or an ignored container
    /// AppKit skips, count as the same).
    static func isSameElement(_ listing: AnyObject, _ reported: AnyObject) -> Bool {
        if listing === reported { return true }
        if let view = listing as? NSView, let reportedView = reported as? NSView {
            return view.isDescendant(of: reportedView) || reportedView.isDescendant(of: view)
        }
        if let view = listing as? NSView, (view as? NSControl)?.cell === reported { return true }
        if let window = reported as? NSWindow, let view = listing as? NSView { return view.window === window }
        return false
    }

    /// Whether a label's text does not fit and is neither truncated with an ellipsis nor wrapped.
    static func isClipped(_ field: NSTextField) -> Bool {
        guard !field.isHidden, !field.stringValue.isEmpty, field.window != nil, field.bounds.width > 0,
              field.lineBreakMode == .byClipping, !field.isEditable else { return false }
        let needed = field.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: CGFloat.greatestFiniteMagnitude, height: field.bounds.height)).width ?? 0
        return needed > field.bounds.width + 1
    }

    // MARK: Growth (A11Y-G083)

    /// The labels, fields, button titles and tab bars that do not fit (the rule of the snapshot
    /// review, ``SnapshotReview/collectClippedTexts(in:into:)``) and the visible controls and
    /// labels that overlap a sibling (a dialog that does not grow with its text).
    static func growthIssues(_ window: NSWindow) -> [String] {
        var issues: [String] = []
        func describe(_ view: NSView) -> String {
            let text = (view as? NSTextField)?.stringValue ?? (view as? NSButton)?.title ?? ""
            return "\(type(of: view)) “\(text)”"
        }
        func isLeaf(_ view: NSView) -> Bool {
            (view is NSTextField || view is NSButton || view is NSPopUpButton || view is NSSlider || view is NSSegmentedControl)
                && !view.isHiddenOrHasHiddenAncestor && view.alphaValue > 0 && view.frame.width > 1 && view.frame.height > 1
        }
        var clipped: [String] = []
        if let content = window.contentView { SnapshotReview.collectClippedTexts(in: content, into: &clipped) }
        issues += clipped.map { "textClipped: \($0)" }
        func visit(_ view: NSView) {
            let leaves = view.subviews.filter(isLeaf)
            for (index, first) in leaves.enumerated() {
                for second in leaves.dropFirst(index + 1) {
                    let overlap = first.frame.intersection(second.frame)
                    if !overlap.isNull, overlap.width > 2, overlap.height > 2 {
                        issues.append("overlap: \(describe(first)) and \(describe(second))")
                    }
                }
            }
            for subview in view.subviews where !subview.isHidden { visit(subview) }
        }
        if let content = window.contentView { visit(content) }
        return issues
    }

    // MARK: Label in name (A11Y-G060)

    /// The elements whose name does not start with the text they show (or, for icon-only
    /// controls, with their tooltip's title).
    static func labelInNameIssues(_ window: NSWindow) -> [String] {
        elements(of: window).compactMap { element in
            guard let role = element.role, [.button, .menuButton, .checkBox, .radioButton, .disclosureTriangle, .popUpButton].contains(role) else { return nil }
            // Icon-only controls start with their tooltip's title; a tooltip that is a path (the
            // breadcrumb's segments) is information, not the control's title.
            let tip = element.toolTip.components(separatedBy: "\n").first ?? ""
            let title = element.visibleText.isEmpty ? (tip.hasPrefix("/") || tip.hasPrefix("~") || tip.contains("://") ? "" : tip) : element.visibleText
            let shown = normalized(title)
            guard !shown.isEmpty else { return nil }
            let name = normalized(element.name)
            guard !name.isEmpty else { return nil }
            return name.hasPrefix(shown) ? nil : "labelInName: \(element.summary) does not start with “\(shown)”"
        }
    }

    /// A text for comparison: case and diacritics folded, ellipses and spacing unified.
    static func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "…", with: "").replacingOccurrences(of: "...", with: "")
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
