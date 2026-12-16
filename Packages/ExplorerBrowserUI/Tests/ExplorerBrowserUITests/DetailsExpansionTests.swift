import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// VIEWS-G230, VIEWS-G231: disclosure triangles in Details, expanding and collapsing with the
/// chevron, the keyboard and VoiceOver.
extension DetailsViewControllerTests {
    /// Documents with two folders (A has a subfolder and files), a file, an app, an alias and a
    /// symbolic link to a folder.
    static func expansionFixture() async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make()
        fixture.folders(["A", "B"], in: "Documents")
        fixture.files(["x.txt", "y.txt"], in: "Documents/A")
        fixture.folders(["Sub"], in: "Documents/A")
        fixture.files(["deep.txt"], in: "Documents/A/Sub")
        fixture.files(["z.txt"], in: "Documents/B")
        fixture.files(["a.txt"], in: "Documents")
        fixture.fileSystem.addFile(fixture.home + "/Documents/Tool.app", kind: .package)
        var alias = fixture.fileSystem.addFile(fixture.home + "/Documents/A alias", kind: .alias, flags: [.linkTargetIsDirectory])
        alias.linkTarget = URL(filePath: fixture.home + "/Documents/A", directoryHint: .isDirectory)
        fixture.fileSystem.add(alias)
        var link = fixture.fileSystem.addFile(fixture.home + "/Documents/B link", kind: .symlink, flags: [.linkTargetIsDirectory])
        link.linkTarget = URL(filePath: fixture.home + "/Documents/B", directoryHint: .isDirectory)
        fixture.fileSystem.add(link)
        try await fixture.open("Documents")
        return fixture
    }

    private func nameCell(_ fixture: BrowserFixture, _ relativePath: String) throws -> NameCellView {
        let row = try #require(fixture.details?.tree.firstRow(of: fixture.id(relativePath)))
        return try #require(fixture.outline.view(atColumn: 0, row: row, makeIfNecessary: true) as? NameCellView)
    }

    private func rowView(_ fixture: BrowserFixture, _ relativePath: String) throws -> DetailsRowView {
        let row = try #require(fixture.details?.tree.firstRow(of: fixture.id(relativePath)))
        return try #require(fixture.outline.rowView(atRow: row, makeIfNecessary: true) as? DetailsRowView)
    }

    private func waitForRow(_ fixture: BrowserFixture, _ relativePath: String, shown: Bool = true) async throws {
        try await eventuallyOnMain(timeout: BrowserFixture.loadTimeout, "row \(relativePath) shown: \(shown)") {
            (fixture.details?.tree.firstRow(of: fixture.id(relativePath)) != nil) == shown
        }
        await fixture.settle()
    }

    /// The point of a row's chevron in outline coordinates.
    private func chevronPoint(_ fixture: BrowserFixture, _ relativePath: String) throws -> NSPoint {
        let cell = try nameCell(fixture, relativePath)
        cell.layoutSubtreeIfNeeded()
        let frame = try #require(cell.disclosureFrame)
        return fixture.outline.convert(NSPoint(x: frame.midX, y: frame.midY), from: cell)
    }

    // MARK: VIEWS-G230

    @Test func folderRowsShowAChevronAndPackagesAliasesAndLinksShowNone() async throws {
        let fixture = try await Self.expansionFixture()
        #expect(fixture.details?.handlesDisclosureKeys == true)
        #expect(try nameCell(fixture, "Documents/A").disclosure == .collapsed)
        #expect(try nameCell(fixture, "Documents/B").disclosure == .collapsed)
        #expect(try !nameCell(fixture, "Documents/A").disclosureView.isHidden)
        for leaf in ["Documents/a.txt", "Documents/Tool.app", "Documents/A alias", "Documents/B link"] {
            let cell = try nameCell(fixture, leaf)
            #expect(cell.disclosure == .leaf, "\(leaf)")
            #expect(cell.disclosureFrame == nil)
            #expect(cell.disclosureView.isHidden)
        }
        // Names of files line up with the names of folders of the same level.
        #expect(abs(try nameCell(fixture, "Documents/a.txt").iconFrame.minX - nameCell(fixture, "Documents/A").iconFrame.minX) < 0.5)
    }

    @Test func clickingTheChevronExpandsInPlaceIndentedWithoutChangingTheSelection() async throws {
        let fixture = try await Self.expansionFixture()
        fixture.tab.selection.select(fixture.id("Documents/a.txt"))
        await fixture.settle()
        fixture.click(at: try chevronPoint(fixture, "Documents/A"))
        try await waitForRow(fixture, "Documents/A/x.txt")
        #expect(fixture.tab.expandedFolders == [fixture.id("Documents/A")])
        #expect(fixture.selectedNames == ["a.txt"])
        // The children follow their folder, sorted with folders first, one level deeper.
        let names = fixture.rowNames
        let folderIndex = try #require(names.firstIndex(of: "A"))
        #expect(Array(names[(folderIndex + 1)...(folderIndex + 3)]) == ["Sub", "x.txt", "y.txt"])
        #expect(try nameCell(fixture, "Documents/A").disclosure == .expanded)
        let child = try nameCell(fixture, "Documents/A/x.txt")
        let parent = try nameCell(fixture, "Documents/A")
        child.layoutSubtreeIfNeeded()
        parent.layoutSubtreeIfNeeded()
        #expect(abs(child.iconFrame.minX - parent.iconFrame.minX - 16) < 0.5)
        #expect(child.indentation == 16)
        #expect(try nameCell(fixture, "Documents/A/Sub").disclosure == .collapsed)
        // A second click collapses; the selection still did not change.
        fixture.click(at: try chevronPoint(fixture, "Documents/A"))
        try await waitForRow(fixture, "Documents/A/x.txt", shown: false)
        #expect(fixture.tab.expandedFolders.isEmpty)
        #expect(fixture.selectedNames == ["a.txt"])
    }

    @Test func turningTheSettingOffRemovesEveryChevronAndChildRowAtOnce() async throws {
        let fixture = try await Self.expansionFixture()
        fixture.tab.inlineExpansion.expand([fixture.id("Documents/A")])
        try await waitForRow(fixture, "Documents/A/x.txt")
        try await fixture.set(false, for: AppSettings.Keys.viewDetailsDisclosureTriangles)
        try await waitForRow(fixture, "Documents/A/x.txt", shown: false)
        #expect(fixture.details?.tree.showsTriangles == false)
        #expect(try nameCell(fixture, "Documents/A").disclosure == .none)
        #expect(try nameCell(fixture, "Documents/A").disclosureView.isHidden)
        #expect(fixture.details?.handlesDisclosureKeys == false)
        try await fixture.set(true, for: AppSettings.Keys.viewDetailsDisclosureTriangles)
        try await eventuallyOnMain { fixture.details?.tree.showsTriangles == true }
        await fixture.settle()
        #expect(try nameCell(fixture, "Documents/A").disclosure != .none)
    }

    @Test func searchResultsAndThisMacShowNoChevrons() async throws {
        let fixture = try await BrowserFixture.make()
        let request = SearchRequest(query: "a", scope: fixture.location("Documents"))
        let items = fixture.folders(["Alpha"], in: "Documents")
        fixture.serve(.search(request), items: items)
        try await fixture.open(location: .search(request))
        try await eventuallyOnMain { fixture.tab.contents.snapshot.count == 1 }
        await fixture.settle()
        #expect(fixture.details?.tree.showsTriangles == false)
        #expect(try nameCell(fixture, "Documents/Alpha").disclosure == .none)
        #expect(!InlineExpansionSource(tab: fixture.tab).showsTriangles)
        await fixture.tab.navigate(to: .thisMac)
        try await fixture.waitUntilLoaded(fixture.tab)
        #expect(!InlineExpansionSource(tab: fixture.tab).showsTriangles)
        await fixture.tab.navigate(to: .network)
        #expect(!InlineExpansionSource(tab: fixture.tab).showsTriangles)
    }

    @Test func voiceOverReceivesTheLevelAndTheExpandedState() async throws {
        let fixture = try await Self.expansionFixture()
        let folderRow = try rowView(fixture, "Documents/A")
        #expect(folderRow.accessibilityDisclosureLevel() == 0)
        #expect(!folderRow.isAccessibilityDisclosed())
        // VoiceOver's toggle expands the row.
        folderRow.setAccessibilityDisclosed(true)
        try await waitForRow(fixture, "Documents/A/x.txt")
        let expandedRow = try rowView(fixture, "Documents/A")
        #expect(expandedRow.isAccessibilityDisclosed())
        let childRow = try rowView(fixture, "Documents/A/x.txt")
        #expect(childRow.accessibilityDisclosureLevel() == 1)
        #expect((childRow.accessibilityDisclosedByRow() as AnyObject?) === expandedRow)
        let disclosed = (expandedRow.accessibilityDisclosedRows() as? [AnyObject]) ?? []
        #expect(disclosed.contains { $0 === childRow })
        // The name cell offers Collapse Folder as an action.
        let actions = try nameCell(fixture, "Documents/A").accessibilityCustomActions() ?? []
        let collapseTitle = AccessibleControlLabel.removingEllipsis(CommandCatalog.title(of: .viewCollapseFolder))
        #expect(actions.first?.name == collapseTitle)
        expandedRow.setAccessibilityDisclosed(false)
        try await waitForRow(fixture, "Documents/A/x.txt", shown: false)
    }

    @Test func anUnreadableFolderExpandsToOneErrorRow() async throws {
        let fixture = try await Self.expansionFixture()
        let path = fixture.home + "/Documents/B"
        fixture.fileSystem.setListingError(ExplorerError(.accessDenied, url: URL(filePath: path)), for: path)
        fixture.tab.inlineExpansion.expand([fixture.id("Documents/B")])
        try await eventuallyOnMain(timeout: BrowserFixture.loadTimeout) {
            fixture.details?.tree.rows.contains { $0.placeholder == .message(DirectoryTree.accessDeniedText) } == true
        }
        await fixture.settle()
        let details = try #require(fixture.details)
        let row = try #require(details.tree.rows.firstIndex { $0.placeholder != nil })
        let cell = try #require(fixture.outline.view(atColumn: 0, row: row, makeIfNecessary: true) as? PlaceholderCellView)
        #expect(cell.label.stringValue == DirectoryTree.accessDeniedText)
        #expect(cell.spinner.isHidden)
        #expect(!details.outlineView(fixture.outline, shouldSelectItem: details.tree.rows[row]))
        // The placeholder is skipped by the keyboard.
        #expect(details.tree.stop(from: .item(fixture.id("Documents/B")), move: .down, pageRows: 10) != nil)
        #expect(details.tree.rows[row].stop == nil)
    }

    // MARK: VIEWS-G231

    @Test func rightExpandsAndLeftCollapsesEverySelectedFolder() async throws {
        let fixture = try await Self.expansionFixture()
        fixture.focusList()
        fixture.tab.selection.setSelection([fixture.id("Documents/A"), fixture.id("Documents/B")], cause: .programmatic)
        await fixture.settle()
        fixture.press(124)
        try await waitForRow(fixture, "Documents/B/z.txt")
        #expect(Set(fixture.tab.expandedFolders) == [fixture.id("Documents/A"), fixture.id("Documents/B")])
        #expect(fixture.rowNames.contains("x.txt"))
        fixture.press(123)
        try await waitForRow(fixture, "Documents/B/z.txt", shown: false)
        #expect(fixture.tab.expandedFolders.isEmpty)
        #expect(Set(fixture.selectedNames) == ["A", "B"])
    }

    @Test func leftOnAChildRowOfACollapsedItemSelectsItsFolder() async throws {
        let fixture = try await Self.expansionFixture()
        fixture.focusList()
        fixture.tab.inlineExpansion.expand([fixture.id("Documents/A")])
        try await waitForRow(fixture, "Documents/A/x.txt")
        fixture.tab.selection.select(fixture.id("Documents/A/x.txt"))
        await fixture.settle()
        fixture.press(123)
        await fixture.settle()
        #expect(fixture.selectedNames == ["A"])
        #expect(fixture.tab.selection.focusedID == fixture.id("Documents/A"))
        // The folder row stays expanded; a second ← collapses it.
        #expect(fixture.tab.expandedFolders == [fixture.id("Documents/A")])
        fixture.press(123)
        try await waitForRow(fixture, "Documents/A/x.txt", shown: false)
    }

    @Test func optionArrowsAndOptionClickExpandAndCollapseRecursively() async throws {
        let fixture = try await Self.expansionFixture()
        fixture.focusList()
        fixture.tab.selection.select(fixture.id("Documents/A"))
        await fixture.settle()
        fixture.press(124, modifiers: .option)
        try await waitForRow(fixture, "Documents/A/Sub/deep.txt")
        #expect(Set(fixture.tab.expandedFolders) == [fixture.id("Documents/A"), fixture.id("Documents/A/Sub")])
        fixture.press(123, modifiers: .option)
        try await waitForRow(fixture, "Documents/A/x.txt", shown: false)
        #expect(fixture.tab.expandedFolders.isEmpty)
        // ⌥-click on the chevron does the same and keeps the selection.
        fixture.tab.selection.select(fixture.id("Documents/a.txt"))
        await fixture.settle()
        fixture.click(at: try chevronPoint(fixture, "Documents/A"), modifiers: .option)
        try await waitForRow(fixture, "Documents/A/Sub/deep.txt")
        #expect(fixture.selectedNames == ["a.txt"])
        fixture.click(at: try chevronPoint(fixture, "Documents/A"), modifiers: .option)
        try await waitForRow(fixture, "Documents/A/Sub/deep.txt", shown: false)
        #expect(fixture.tab.expandedFolders.isEmpty)
    }

    @Test func commandArrowsAndReturnNeverExpand() async throws {
        let fixture = try await Self.expansionFixture()
        let recorder = fixture.record([.fileOpen, .goBack, .goForward])
        fixture.focusList()
        fixture.tab.selection.select(fixture.id("Documents/A"))
        await fixture.settle()
        fixture.press(124, modifiers: .command)
        fixture.press(123, modifiers: .command)
        fixture.press(36, "\r")
        try await eventuallyOnMain { recorder.commands.contains(.fileOpen) }
        await fixture.settle()
        #expect(fixture.tab.expandedFolders.isEmpty)
        #expect(fixture.details?.tree.firstRow(of: fixture.id("Documents/A/x.txt")) == nil)
    }

    @Test func theExpansionCommandsGoThroughTheDispatcherWithTheSelection() async throws {
        let fixture = try await Self.expansionFixture()
        let recorder = fixture.record([.viewExpandFolder, .viewCollapseFolder, .viewExpandAllSubfolders, .viewCollapseAllFolders])
        fixture.focusList()
        fixture.tab.selection.select(fixture.id("Documents/A"))
        await fixture.settle()
        fixture.press(124)
        fixture.press(124, modifiers: .option)
        try await eventuallyOnMain { recorder.commands.count == 2 }
        #expect(recorder.commands == [.viewExpandFolder, .viewExpandAllSubfolders])
        #expect(recorder.performed.first?.1.items.map(\.name) == ["A"])
        // The handler decides (here: nothing happened).
        #expect(fixture.tab.expandedFolders.isEmpty)
    }
}
