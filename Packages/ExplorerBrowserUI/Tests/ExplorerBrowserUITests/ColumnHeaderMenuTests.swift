import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// Titles with no-break spaces (German ellipsis style) compared as plain text.
func plain(_ text: String) -> String {
    text.replacingOccurrences(of: "\u{00A0}", with: " ")
}

/// VIEW-021, VIEW-024, VIEW-026: the column header menu and column sizing.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct ColumnHeaderMenuTests {
    private func openMenu(_ fixture: BrowserFixture, on key: PropertyKey = .type) throws -> NSMenu {
        let details = try #require(fixture.details)
        details.headerMenuRequested(key, invocation: .keyboard(anchorRect: NSRect(x: 0, y: 0, width: 80, height: 20), modifierFlags: []),
                                    in: details.headerView)
        let menu = try #require(fixture.popper.lastMenu)
        menu.delegate?.menuNeedsUpdate?(menu)
        return menu
    }

    @Test func theMenuListsTheCommandsInOrderWithTheColumns() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        let menu = try openMenu(fixture)
        let titles = menu.items.map { $0.isSeparatorItem ? "---" : plain($0.title) }
        #expect(titles.first == CommandCatalog.title(of: .columnSizeToFit))
        #expect(titles[1] == CommandCatalog.title(of: .columnSizeAllToFit))
        #expect(titles[2] == "---")
        let nameTitle = PropertyCatalog.descriptor(for: .name)?.title ?? ""
        let nameItem = try #require(menu.items.first { $0.title == nameTitle })
        #expect(nameItem.state == .on)
        #expect(!nameItem.isEnabled)
        let moreIndex = try #require(titles.firstIndex(of: plain(CommandCatalog.descriptor(for: .columnChooseDetails)?.title(.headerMenu) ?? "")))
        #expect(titles[moreIndex + 1] == CommandCatalog.title(of: .columnResetToDefault))
        #expect(titles.contains(CommandCatalog.title(of: .columnMoveLeft)))
        #expect(titles.contains(CommandCatalog.title(of: .columnMoveRight)))
        let current = fixture.tab.viewSettings.columns.map(\.key)
        let columnTitles = current.compactMap { PropertyCatalog.descriptor(for: $0)?.title }
        let listed = titles.filter { columnTitles.contains($0) }
        #expect(listed == columnTitles)
        #expect(titles.contains(PropertyCatalog.descriptor(for: .dateCreated)?.title ?? "?"))
    }

    @Test func germanTitlesMatchAppendixA() async throws {
        try await LocalizationOverride.$language.withValue("de") {
            let fixture = try await BrowserFixture.make()
            fixture.files(["a.txt"], in: "Documents")
            try await fixture.open("Documents")
            let menu = try openMenu(fixture)
            let titles = menu.items.map { plain($0.title) }
            #expect(titles.contains("Spaltenbreite anpassen"))
            #expect(titles.contains("Größe aller Spalten anpassen"))
            #expect(titles.contains("Weitere …"))
            #expect(titles.contains("Spalte nach links bewegen"))
            #expect(titles.contains("Spalte nach rechts bewegen"))
        }
    }

    @Test func checkingAColumnInTheMenuAddsItAtTheEnd() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        let menu = try openMenu(fixture)
        let title = PropertyCatalog.descriptor(for: .dateCreated)?.title ?? ""
        let item = try #require(menu.items.first { $0.title == title })
        #expect(item.state == .off)
        menu.performActionForItem(at: menu.index(of: item))
        await fixture.settle()
        #expect(fixture.tab.viewSettings.columns.last?.key == .dateCreated)
        #expect(fixture.outline.tableColumns.last?.identifier.rawValue == PropertyKey.dateCreated.rawValue)
    }

    @Test func moveLeftIsDisabledNextToNameAndMoveRightAtTheEnd() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        let columns = fixture.tab.viewSettings.columns.map(\.key)
        let first = try openMenu(fixture, on: columns[1])
        #expect(first.items.first { $0.title == CommandCatalog.title(of: .columnMoveLeft) }?.isEnabled == false)
        #expect(first.items.first { $0.title == CommandCatalog.title(of: .columnMoveRight) }?.isEnabled == true)
        let last = try openMenu(fixture, on: columns[columns.count - 1])
        #expect(last.items.first { $0.title == CommandCatalog.title(of: .columnMoveRight) }?.isEnabled == false)
    }

    @Test func moreOpensChooseDetailsAndAppliesTheResult() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        fixture.dialogs.chooseDetailsResult = [ColumnSetting(.name, width: 300), ColumnSetting(.size, width: 90)]
        ColumnHeaderMenu.chooseDetails(tab: fixture.tab, anchor: fixture.context.dialogAnchor)
        try await eventuallyOnMain { fixture.tab.viewSettings.columns.map(\.key) == [.name, .size] }
        #expect(fixture.dialogs.callNames.contains("chooseDetails"))
    }

    @Test func chooseDetailsOffersTheCloudColumnsInACloudFolderLikeTheMenu() async throws {
        // DEV-125: Choose Details gets the location context the header menu uses.
        let fixture = try await BrowserFixture.make()
        fixture.files(["report.docx"], in: "Library/CloudStorage/OneDrive-Personal")
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Library/CloudStorage/OneDrive-Personal")
        ColumnHeaderMenu.chooseDetails(tab: fixture.tab, anchor: fixture.context.dialogAnchor)
        try await eventuallyOnMain { fixture.dialogs.callNames.contains("chooseDetails") }
        guard case .chooseDetails(let request)? = fixture.dialogs.calls.last else {
            Issue.record("no Choose Details request")
            return
        }
        #expect(request.locationContext.isCloudFolder)
        #expect(request.locationContext == ColumnHeaderMenu.locationContext(of: fixture.tab))

        _ = await fixture.tab.navigate(to: fixture.location("Documents"))
        try await fixture.waitUntilLoaded(fixture.tab)
        ColumnHeaderMenu.chooseDetails(tab: fixture.tab, anchor: fixture.context.dialogAnchor)
        try await eventuallyOnMain { fixture.dialogs.callNames.filter { $0 == "chooseDetails" }.count == 2 }
        guard case .chooseDetails(let plain)? = fixture.dialogs.calls.last else {
            Issue.record("no second Choose Details request")
            return
        }
        #expect(!plain.locationContext.isCloudFolder)
    }

    @Test func resetRestoresTheTemplateColumns() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        let original = fixture.tab.viewSettings.columns.map(\.key)
        ColumnHeaderMenu.toggleColumn(.dateCreated, in: fixture.tab)
        ColumnHeaderMenu.resetColumns(in: fixture.tab)
        #expect(fixture.tab.viewSettings.columns.map(\.key) == original)
    }

    @Test func theFilterSubmenuListsTheValuesOfTheColumn() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.fileSystem.addFile(fixture.home + "/Documents/a.txt", typeDescription: "Text Document")
        fixture.fileSystem.addFile(fixture.home + "/Documents/b.txt", typeDescription: "Text Document")
        fixture.fileSystem.addFile(fixture.home + "/Documents/c.pdf", typeDescription: "PDF document")
        try await fixture.open("Documents")
        let menu = try openMenu(fixture, on: .type)
        let filterItem = try #require(menu.items.first { $0.hasSubmenu && $0.title.contains(PropertyCatalog.descriptor(for: .type)?.title ?? "?") })
        let submenu = try #require(filterItem.submenu)
        submenu.delegate?.menuNeedsUpdate?(submenu)
        let titles = submenu.items.map(\.title)
        #expect(titles.contains("Text Document (2)"))
        #expect(titles.contains("PDF document (1)"))
        let pdf = try #require(submenu.items.first { $0.title == "PDF document (1)" })
        submenu.performActionForItem(at: submenu.index(of: pdf))
        try await eventuallyOnMain { fixture.rowNames == ["c.pdf"] }
    }

    @Test func sizeToFitWidensTheNameColumnForTheLongestName() async throws {
        let fixture = try await BrowserFixture.make()
        let long = String(repeating: "Quarterly report ", count: 5).trimmingCharacters(in: .whitespaces) + ".txt"
        fixture.files(["a.txt", long], in: "Documents")
        try await fixture.open("Documents")
        let details = try #require(fixture.details)
        details.sizer.sizeColumnToFit(.name)
        await fixture.settle()
        let column = try #require(details.tableColumn(for: .name))
        let font = NSFont.systemFont(ofSize: fixture.environment.typography.itemNameSize(for: .details))
        let textWidth = NSAttributedString(string: long, attributes: [.font: font]).size().width
        #expect(column.width > textWidth)
        #expect(column.width <= 2_000)
        // Name may be wider than its own width while it fills the empty space (VIEW-025).
        let own = try #require(fixture.tab.viewSettings.columns.first?.width)
        #expect(own > textWidth && own <= Double(column.width))
        let cell = try #require(fixture.outline.view(atColumn: 0, row: 1, makeIfNecessary: true) as? NameCellView)
        cell.layoutSubtreeIfNeeded()
        #expect(!cell.isNameTruncated)
    }

    @Test func sizeAllColumnsToFitClampsEveryColumn() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        let controller = try await fixture.open("Documents")
        controller.sizeColumnsToFit()
        await fixture.settle()
        for column in fixture.outline.tableColumns {
            #expect(column.width >= 20 && column.width <= 2_000)
            #expect(column.width >= (column.headerCell as? DetailsHeaderCell)?.cellSize.width ?? 0)
        }
    }
}
