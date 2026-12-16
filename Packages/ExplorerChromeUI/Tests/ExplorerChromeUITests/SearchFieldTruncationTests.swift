import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// The search field never cuts its text mid-word (A11Y-G083): a placeholder or query wider than
/// the field ends in "…" (at 225 % in German too), the tooltip then names the whole text,
/// VoiceOver reads it whole, and typing still scrolls to the caret.
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct SearchFieldTruncationTests {
    private func render(_ view: NSView) throws -> Data {
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        return try #require(rep.tiffRepresentation)
    }

    /// Whether the field draws its text truncated: its render differs from the one a clipping
    /// (scrollable) cell draws, which cuts the text at the edge.
    private func drawsTruncated(_ field: ChromeSearchField) throws -> Bool {
        let cell = try #require(field.cell as? NSSearchFieldCell)
        let drawn = try render(field)
        cell.isScrollable = true
        let clipped = try render(field)
        cell.lineBreakMode = .byTruncatingTail
        return drawn != clipped
    }

    private func germanController(_ fixture: ChromeFixture) async throws -> SearchFieldController {
        fixture.folders(["Documents"])
        let window = try await fixture.openWindow(at: "Documents")
        return LocalizationOverride.withLanguage("de") {
            let controller = SearchFieldController(windowModel: window, dependencies: fixture.dependencies)
            controller.update()
            return controller
        }
    }

    @Test func aPlaceholderWiderThanTheFieldEndsInAnEllipsisAndTheTooltipNamesIt() async throws {
        let fixture = try await ChromeFixture.make()
        let controller = try await germanController(fixture)
        let field = controller.field
        let host = fixture.host(field, size: NSSize(width: 200, height: 60))
        controller.applyTextScale(2.25)
        let cell = try #require(field.cell as? NSSearchFieldCell)
        #expect(cell.lineBreakMode == .byTruncatingTail)
        #expect(!cell.isScrollable, "a scrollable cell would clip")
        #expect(field.font?.pointSize == Typography(scale: 2.25).pointSize(.body))
        #expect(field.placeholderString == "Documents durchsuchen")
        #expect(field.accessibilityLabel() == "Documents durchsuchen", "VoiceOver reads the whole placeholder")
        #expect(field.truncatedText == "Documents durchsuchen")
        let tip = try #require(field.toolTip)
        #expect(tip.hasPrefix("Documents durchsuchen\n"), "\(tip)")
        #expect(tip.contains("Aktuellen Ordner und Unterordner durchsuchen"), "\(tip)")
        #expect(controller.collapsedButton.toolTip?.hasPrefix("Aktuellen Ordner und Unterordner durchsuchen") == true)
        #expect(try drawsTruncated(field), "the placeholder ends in an ellipsis instead of being cut")

        // Wide enough, the field draws the placeholder whole and the tooltip names the scope.
        host.setContentSize(NSSize(width: 700, height: 60))
        #expect(field.frame.width == 700)
        #expect(field.truncatedText == nil)
        #expect(field.toolTip?.hasPrefix("Aktuellen Ordner und Unterordner durchsuchen") == true)
        #expect(try !drawsTruncated(field))

        // Back to 100 % the placeholder fits a narrower field too.
        host.setContentSize(NSSize(width: 260, height: 60))
        #expect(field.truncatedText == "Documents durchsuchen")
        controller.applyTextScale(1)
        #expect(field.truncatedText == nil)
        #expect(field.toolTip?.hasPrefix("Aktuellen Ordner") == true)
    }

    @Test func aLongQueryIsTruncatedOnlyWhileTheFieldDoesNotEdit() async throws {
        let fixture = try await ChromeFixture.make()
        let controller = try await germanController(fixture)
        let field = controller.field
        fixture.host(field, size: NSSize(width: 220, height: 26))
        let query = "kind:document datemodified:yesterday report"
        field.stringValue = query
        LocalizationOverride.withLanguage("de") { controller.updateToolTip() }
        #expect(field.truncatedText == query)
        #expect(field.toolTip?.hasPrefix(query + "\n") == true)
        #expect(try drawsTruncated(field))

        // While the field edits, its editor scrolls to the caret instead of truncating.
        controller.focus()
        let editor = try #require(field.currentEditor() as? NSTextView)
        #expect(editor.string == query)
        #expect(field.truncatedText == nil, "the editing field shows the text, not an ellipsis")
        #expect(editor.isHorizontallyResizable, "the text runs past the field's edge while editing")
        let end = NSRange(location: (query as NSString).length, length: 0)
        editor.setSelectedRange(end)
        editor.scrollRangeToVisible(end)
        #expect(editor.frame.width > field.bounds.width)
        #expect(editor.visibleRect.minX > 0, "the start scrolls out of view")
        #expect(abs(editor.visibleRect.maxX - editor.bounds.maxX) <= 1, "the caret at the end is visible")
    }

    @Test func theSearchFieldOfAWindowAt225PercentInGermanEndsItsPlaceholderInAnEllipsis() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.dependencies.textScale = TextScale(customFactor: 2.25)
        fixture.folders(["Documents"])
        let model = try await fixture.openWindow(at: "Documents")
        let controller = LocalizationOverride.withLanguage("de") { fixture.makeController(model) }
        let bar = controller.navigationBar
        try await eventuallyOnMain("the window takes 225 %") { bar.textScale == 2.25 }
        LocalizationOverride.withLanguage("de") { bar.search.update() }
        controller.layoutChrome()
        bar.layoutSubtreeIfNeeded()
        let field = bar.search.field
        #expect(!field.isHidden)
        #expect(field.font?.pointSize == Typography(scale: 2.25).pointSize(.body))
        let placeholder = try #require(field.placeholderString)
        #expect(placeholder == "Documents durchsuchen")
        #expect(field.truncatedText == placeholder, "the default field width cannot show the scaled placeholder")
        #expect(field.toolTip?.hasPrefix(placeholder + "\n") == true)
        #expect(try drawsTruncated(field), "the placeholder ends in an ellipsis instead of being cut mid-word")
    }
}
