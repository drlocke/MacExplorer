import AppKit
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// The clip rule of the snapshot review (PANE-165, MAC-G088, A11Y-G083) that the localization,
    /// display-settings and 225 % dialog runs share: what counts as clipped and what does not.
    @Suite struct SnapshotClipRuleTests {
        /// A window that is never shown, with a content view of `size`.
        static func window(_ size: NSSize = NSSize(width: 400, height: 200)) -> NSWindow {
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            return window
        }

        /// The clipped texts of `window`.
        static func clipped(in window: NSWindow) -> [String] {
            var result: [String] = []
            if let content = window.contentView { SnapshotReview.collectClippedTexts(in: content, into: &result) }
            return result
        }

        static let longText = "A label whose text is far wider than the room it has"

        @Test func aPlainLabelThatIsTooNarrowIsClipped() {
            // `NSTextField(labelWithString:)` has no line limit but shows one line: it is checked.
            let window = Self.window()
            let label = NSTextField(labelWithString: Self.longText)
            label.frame = NSRect(x: 10, y: 10, width: 60, height: 20)
            window.contentView?.addSubview(label)
            #expect(Self.clipped(in: window).count == 1, "\(Self.clipped(in: window))")
        }

        @Test func aTruncatedLabelWithATooltipIsNotClipped() {
            let window = Self.window()
            let label = NSTextField(labelWithString: Self.longText)
            label.lineBreakMode = .byTruncatingTail
            label.toolTip = Self.longText
            label.frame = NSRect(x: 10, y: 10, width: 60, height: 20)
            window.contentView?.addSubview(label)
            #expect(Self.clipped(in: window).isEmpty)
        }

        @Test func aTruncatedCellOfATableWithExpansionToolTipsIsNotClipped() {
            let window = Self.window()
            let table = NSTableView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
            table.allowsExpansionToolTips = true
            window.contentView?.addSubview(table)
            let label = NSTextField(labelWithString: Self.longText)
            label.lineBreakMode = .byTruncatingTail
            label.frame = NSRect(x: 10, y: 10, width: 60, height: 20)
            table.addSubview(label)
            #expect(Self.clipped(in: window).isEmpty)
            table.allowsExpansionToolTips = false
            #expect(Self.clipped(in: window).count == 1, "without expansion tooltips the cell is clipped")
        }

        @Test func anEditableFieldLowerThanItsLineIsClipped() {
            let window = Self.window()
            let field = NSTextField(string: "Documents")
            field.font = .systemFont(ofSize: 30)
            field.frame = NSRect(x: 10, y: 10, width: 300, height: 12)
            window.contentView?.addSubview(field)
            let clipped = Self.clipped(in: window)
            #expect(clipped.count == 1 && clipped.first?.contains("height") == true, "\(clipped)")
        }

        @Test func aWrappingLabelThatFitsItsLinesIsNotClipped() {
            let window = Self.window()
            let label = NSTextField(wrappingLabelWithString: Self.longText)
            label.frame = NSRect(x: 10, y: 10, width: 120, height: 120)
            window.contentView?.addSubview(label)
            #expect(Self.clipped(in: window).isEmpty)
        }

        @Test func anEditableFieldCutsOffItsPlaceholderOnlyWithoutATooltip() {
            let window = Self.window()
            let field = NSTextField(frame: NSRect(x: 10, y: 10, width: 60, height: 24))
            field.placeholderString = Self.longText
            window.contentView?.addSubview(field)
            #expect(Self.clipped(in: window).first?.hasPrefix("placeholder") == true, "\(Self.clipped(in: window))")
            field.toolTip = Self.longText
            #expect(Self.clipped(in: window).isEmpty)
        }

        @Test func aButtonThatCutsOffItsTitleIsClipped() {
            let window = Self.window()
            let button = NSButton(title: Self.longText, target: nil, action: nil)
            button.frame = NSRect(x: 10, y: 10, width: 60, height: 24)
            window.contentView?.addSubview(button)
            #expect(Self.clipped(in: window).first?.hasPrefix("button") == true, "\(Self.clipped(in: window))")
        }
    }
}
