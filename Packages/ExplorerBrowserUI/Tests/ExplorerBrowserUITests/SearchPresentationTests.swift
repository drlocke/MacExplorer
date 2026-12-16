import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// SRCH-023, SRCH-024, SRCH-108, D-22, A11Y-G009: hit highlighting, the Folder column, date
/// column widths and the content headings of the rotor.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct SearchPresentationTests {
    // MARK: Hit highlighting (SRCH-024)

    @Test func theTermsOfTheQueryAreFoundInDisplayedNames() {
        let settings = AppSettings()
        let highlighter = HitHighlighter(query: "port", settings: settings)
        #expect(highlighter?.ranges(in: "Report.docx") == [NSRange(location: 2, length: 4)])
        #expect(highlighter?.ranges(in: "Summary.txt") == [])
        // A name stored as "AC:DC.txt" displays and highlights as "AC/DC".
        let slash = HitHighlighter(query: "AC/DC", settings: settings)
        #expect(slash?.ranges(in: "AC/DC.txt") == [NSRange(location: 0, length: 5)])
        // Overlapping terms merge into one range.
        let two = HitHighlighter(query: "rep repo", settings: settings)
        #expect(two?.ranges(in: "Report") == [NSRange(location: 0, length: 4)])
        // Restriction-only queries highlight nothing.
        #expect(HitHighlighter(query: "size:>1MB", settings: settings) == nil)
    }

    @Test func wordStartMatchingHighlightsOnlyWordStarts() throws {
        var settings = AppSettings()
        settings[AppSettings.Keys.searchNameMatching] = .wordStart
        let highlighter = try #require(HitHighlighter(query: "port", settings: settings))
        #expect(highlighter.ranges(in: "Report.docx").isEmpty)
        #expect(highlighter.ranges(in: "Port list.txt") == [NSRange(location: 0, length: 4)])
    }

    @Test func highlightsAreBoldOnTheFindColour() {
        let font = NSFont.systemFont(ofSize: 13)
        let text = HitHighlighter.attributedString("Report", ranges: [NSRange(location: 2, length: 4)], attributes: [.font: font])
        #expect(text.attribute(.backgroundColor, at: 0, effectiveRange: nil) == nil)
        #expect(text.attribute(.backgroundColor, at: 3, effectiveRange: nil) as? NSColor == NSColor.findHighlightColor)
        let bold = text.attribute(.font, at: 3, effectiveRange: nil) as? NSFont
        #expect(bold.map { NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } == true)
        // Underlined and bold whatever the settings: the hit never depends on colour alone (A11Y-G092).
        #expect(text.attribute(.underlineStyle, at: 3, effectiveRange: nil) as? Int == NSUnderlineStyle.single.rawValue)
        #expect(text.attribute(.underlineStyle, at: 0, effectiveRange: nil) == nil)
        // Ranges past the end are clipped.
        let clipped = HitHighlighter.attributedString("ab", ranges: [NSRange(location: 1, length: 10)], attributes: [.font: font])
        #expect(clipped.length == 2)
    }

    @Test func theHighlightColoursKeepTheirContrastInBothAppearances() {
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            guard let appearance = NSAppearance(named: name) else { continue }
            var ratio = 0.0
            appearance.performAsCurrentDrawingAppearance {
                let background = NSColor.findHighlightColor.usingColorSpace(.sRGB)
                let foreground = NSColor.black.usingColorSpace(.sRGB)
                if let background, let foreground { ratio = Self.contrast(foreground, background) }
            }
            #expect(ratio >= 4.5)
        }
    }

    nonisolated private static func contrast(_ a: NSColor, _ b: NSColor) -> Double {
        func luminance(_ color: NSColor) -> Double {
            func channel(_ value: CGFloat) -> Double {
                let v = Double(value)
                return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * channel(color.redComponent) + 0.7152 * channel(color.greenComponent) + 0.0722 * channel(color.blueComponent)
        }
        let (l1, l2) = (luminance(a), luminance(b))
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    private func openResults(_ fixture: BrowserFixture, query: String, names: [String]) async throws -> BrowserViewController {
        let request = SearchRequest(query: query, scope: fixture.location("Documents"))
        let items = fixture.files(names, in: "Documents")
        fixture.serve(.search(request), items: items)
        let controller = try await fixture.open(location: .search(request))
        try await eventuallyOnMain { fixture.tab.contents.snapshot.count == names.count }
        await fixture.settle()
        return controller
    }

    @Test func resultsHighlightTheirMatchesInDetailsAndIcons() async throws {
        let fixture = try await BrowserFixture.make()
        _ = try await openResults(fixture, query: "port", names: ["Report.docx", "notes.txt"])
        let row = try #require(fixture.details?.tree.firstRow(of: fixture.id("Documents/Report.docx")))
        let cell = try #require(fixture.outline.view(atColumn: 0, row: row, makeIfNecessary: true) as? NameCellView)
        #expect(cell.highlightRanges == [NSRange(location: 2, length: 4)])
        #expect(cell.nameLabel.attributedStringValue.attribute(.backgroundColor, at: 3, effectiveRange: nil) != nil)
        // The Folder column's tooltip is the full path.
        try await fixture.switchLayout(.largeIcons)
        let grid = try #require(fixture.grid)
        let view = try #require(grid.position(of: fixture.id("Documents/Report.docx")).flatMap { grid.view(at: $0) })
        #expect(view.nameLabel.highlighter?.query == "port")
        // Off with search.highlightMatches.
        try await fixture.set(false, for: AppSettings.Keys.searchHighlightMatches)
        #expect(fixture.context.hitHighlighter == nil)
    }

    // MARK: Snippet line (VIEW-009, SRCH-024)

    /// Opens Content results of `query` over 60 text files whose contents mention "budget".
    private func openContentResults(_ fixture: BrowserFixture, query: String) async throws -> (IconGridViewController, [FileItem]) {
        let names = (0..<60).map { String(format: "note-%02d.txt", $0) }
        let items = fixture.files(names, in: "Documents")
        for item in items { fixture.fakes.snippets.setContents("The plan for the budget of next year was approved.", forFile: item.url.path(percentEncoded: false)) }
        let request = SearchRequest(query: query, scope: fixture.location("Documents"))
        fixture.serve(.search(request), items: items)
        try await fixture.open(location: .search(request), size: NSSize(width: 900, height: 400))
        try await eventuallyOnMain { fixture.tab.contents.snapshot.count == names.count }
        try await fixture.switchLayout(.content)
        return (try #require(fixture.grid), items)
    }

    /// The realized view of a result.
    private func itemView(_ grid: IconGridViewController, _ item: FileItem) -> GridItemView? {
        grid.position(of: item.id).flatMap { grid.view(at: $0) }
    }

    @Test func contentResultsShowOneSnippetLineWithTheTermHighlighted() async throws {
        let fixture = try await BrowserFixture.make()
        let (grid, items) = try await openContentResults(fixture, query: "content:budget")
        #expect(grid.presentation.showsSnippetLine)
        // One secondary line more than plain Content rows (69 pt / 95 pt at 100 %).
        let metrics = Metrics(typography: fixture.context.environment.typography)
        #expect(grid.presentation.contentRowHeights.normal == max(metrics.contentRowHeight(secondaryLines: 3), GridPresentation.contentMinimumRowHeight))
        #expect(grid.presentation.contentRowHeights.narrow == metrics.contentRowHeight(secondaryLines: 5))
        try await eventuallyOnMain("the first row shows its snippet") {
            itemView(grid, items[0])?.snippetLabel != nil
        }
        let label = try #require(itemView(grid, items[0])?.snippetLabel)
        let text = try #require(label.layout.lines.first?.text)
        #expect(text.contains("budget"))
        let highlight = try #require(label.fixedHighlights?.first)
        #expect((text as NSString).substring(with: highlight).lowercased() == "budget")
        #expect(!label.isHidden && label.frame.height > 0)
        // Snippets are extracted only for the visible rows.
        let requested = Set(fixture.fakes.snippets.requestedPaths)
        #expect(requested.contains(items[0].url.path(percentEncoded: false)))
        #expect(!requested.contains(items[59].url.path(percentEncoded: false)))
        #expect(requested.count < items.count)
        // Turning highlighting off removes the line.
        try await fixture.set(false, for: AppSettings.Keys.searchHighlightMatches)
        try await eventuallyOnMain { !grid.presentation.showsSnippetLine }
    }

    @Test func nameSearchesKeepPlainContentRows() async throws {
        let fixture = try await BrowserFixture.make()
        let (grid, items) = try await openContentResults(fixture, query: "note")
        #expect(!grid.presentation.showsSnippetLine)
        let metrics = Metrics(typography: fixture.context.environment.typography)
        #expect(grid.presentation.contentRowHeights.normal == max(metrics.contentRowHeight(secondaryLines: 2), GridPresentation.contentMinimumRowHeight))
        await fixture.settle()
        #expect(itemView(grid, items[0]) != nil)
        #expect(itemView(grid, items[0])?.snippetLabel == nil)
        #expect(fixture.fakes.snippets.requestedPaths.isEmpty)
    }

    @Test func foldersAreNeverHighlightedOutsideSearches() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["Report.docx"], in: "Documents")
        try await fixture.open("Documents")
        #expect(fixture.context.hitHighlighter == nil)
        #expect(HitHighlighter.current(for: fixture.tab) == nil)
    }

    @Test func searchResultsShowTheFolderColumn() async throws {
        try await LocalizationOverride.$language.withValue("en") {
            let fixture = try await BrowserFixture.make()
            _ = try await openResults(fixture, query: "report", names: ["report.txt"])
            let item = try #require(fixture.tab.contents.snapshot.items.first)
            let text = fixture.context.valueFormatter.string(for: item.propertyValue(for: .folder, context: fixture.context.valueContext), key: .folder,
                                                           surface: .column, context: fixture.context.valueContext)
            #expect(text.hasPrefix("Documents"))
            #expect(fixture.tab.viewSettings.template == FolderTemplates.TemplateID.searchResults || fixture.tab.viewSettings.columns.contains { $0.key == .folder })
        }
    }

    // MARK: Date column widths (D-22)

    @Test func dateColumnsAtTheirDefaultWidthFitTheirDates() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents", modified: BrowserFixture.date(2026, 12, 28, hour: 22))
        try await fixture.open("Documents")
        let column = try #require(fixture.outline.tableColumns.first { $0.identifier.rawValue == PropertyKey.dateModified.rawValue })
        let fontSize = try #require(fixture.details).presentation.valueFontSize
        let needed = ColumnWidths.readableDateWidth(formatter: fixture.context.valueFormatter, context: fixture.context.valueContext, key: .dateModified,
                                                    fontSize: fontSize)
        #expect(column.width >= needed - 0.5)
        for language in ["en", "de"] {
            let width = LocalizationOverride.$language.withValue(language) {
                ColumnWidths.readableDateWidth(formatter: fixture.context.valueFormatter, context: fixture.context.valueContext, key: .dateModified, fontSize: 13)
            }
            let sample = LocalizationOverride.$language.withValue(language) {
                fixture.context.valueFormatter.string(for: .date(BrowserFixture.date(2026, 12, 28, hour: 22)), key: .dateModified, surface: .column,
                                                      context: fixture.context.valueContext)
            }
            let measured = NSAttributedString(string: sample, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)]).size().width
            #expect(width >= measured + ColumnWidths.cellPadding)
        }
    }

    @Test func aWidthTheUserChoseIsKept() {
        #expect(ColumnWidths.effectiveWidth(of: .dateModified, storedWidth: 90, defaultWidths: [140], readableDateWidth: 150) == 90)
        #expect(ColumnWidths.effectiveWidth(of: .dateModified, storedWidth: 140, defaultWidths: [140], readableDateWidth: 150) == 150)
        #expect(ColumnWidths.effectiveWidth(of: .dateModified, storedWidth: 160, defaultWidths: [160], readableDateWidth: 150) == 160)
        #expect(ColumnWidths.effectiveWidth(of: .size, storedWidth: 90, defaultWidths: [90], readableDateWidth: 150) == 90)
        #expect(ColumnWidths.isDate(.dateAccessed))
        #expect(!ColumnWidths.isDate(.name))
    }

    // MARK: Rotor (A11Y-G009)

    @Test func groupHeadersAreContentHeadingsInDetailsAndIcons() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.fileSystem.addFile(fixture.home + "/Documents/a.txt", typeDescription: "Text Document")
        fixture.fileSystem.addFile(fixture.home + "/Documents/b.pdf", typeDescription: "PDF Document")
        let controller = try await fixture.open("Documents")
        fixture.tab.updateView { $0.groupBy = .type }
        try await eventuallyOnMain { fixture.details?.tree.isGrouped == true }
        await fixture.settle()
        let headings = controller.accessibilityHeadings
        #expect(headings.count == 2)
        #expect(headings.allSatisfy { $0.id.hasPrefix("group.") })
        #expect(headings.first?.resolve() is GroupHeaderView)
        let element = controller.accessibilityElement(for: fixture.id("Documents/a.txt"))
        #expect(element is NameCellView)
        try await fixture.switchLayout(.largeIcons) { $0.groupBy = .type }
        let grid = controller.accessibilityHeadings
        #expect(grid.count == 2)
        #expect(grid.first?.resolve().map { ($0 as AnyObject) is GridHeaderElement } == true)
        #expect(controller.accessibilityElement(for: fixture.id("Documents/a.txt")).map { ($0 as AnyObject) is GridItemElement } == true)
    }
}
