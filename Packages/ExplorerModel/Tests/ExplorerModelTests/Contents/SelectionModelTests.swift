import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

@MainActor
@Suite struct SelectionModelTests {
    private func harness(_ names: [String], sizes: [Int64]? = nil) -> (ContentsHarness, SelectionModel) {
        let items = names.enumerated().map { index, name in
            name.hasSuffix("/") ? ContentsHarness.file(String(name.dropLast()), kind: .folder)
                : ContentsHarness.file(name, size: sizes?[index] ?? 100)
        }
        let harness = ContentsHarness(items: items)
        return (harness, SelectionModel(contents: harness.contents, scheduler: harness.scheduler))
    }

    private func id(_ name: String) -> ItemID { ContentsHarness.id(name) }

    // MARK: VIEW-188 … VIEW-190

    @Test func selectAllSelectsVisibleItemsIncludingCollapsedGroups() {
        let (harness, selection) = harness(["a.txt", "b.png", "c.txt", ".hidden"])
        harness.contents.settings.groupBy = .type
        harness.contents.collapsedGroups = Set(harness.contents.snapshot.groups.map(\.id))
        selection.selectAll()
        #expect(selection.count == 3)
        #expect(!selection.isSelected(id(".hidden")))
        harness.contents.settings.kindFilter = [.picture]
        #expect(selection.selectedIDs == [id("b.png")])
    }

    @Test func selectNoneKeepsTheFocusAndInvertComplements() {
        let (_, selection) = harness((0..<10).map { "f\($0).txt" })
        selection.select(id("f0.txt"))
        selection.extend(to: id("f2.txt"))
        #expect(selection.count == 3)
        selection.invert()
        #expect(selection.count == 7)
        #expect(!selection.isSelected(id("f1.txt")))
        let focus = selection.focusedID
        selection.selectNone()
        #expect(selection.isEmpty)
        #expect(selection.focusedID == focus)
    }

    @Test func toggleExtendAndCheckBoxes() {
        let (_, selection) = harness(["a.txt", "b.txt", "c.txt", "d.txt"])
        selection.select(id("a.txt"))
        selection.toggle(id("c.txt"))
        #expect(selection.selectedIDs == [id("a.txt"), id("c.txt")])
        selection.toggleCheckBox(id("a.txt"))
        #expect(selection.selectedIDs == [id("c.txt")])
        #expect(selection.lastChangeCause == .checkBox)
        // ⌘⇧-click adds the range from the anchor (the last ⌘-clicked item) to the target.
        selection.extend(to: id("d.txt"), adding: true)
        #expect(selection.selectedIDs == [id("a.txt"), id("b.txt"), id("c.txt"), id("d.txt")])
        selection.toggleFocused()
        #expect(!selection.isSelected(id("d.txt")))
    }

    // MARK: VIEW-193

    @Test func selectionSurvivesResortAndRefreshButNotRemoval() {
        let (harness, selection) = harness(["a.txt", "b.txt", "c.txt", "d.txt", "e.txt", "f.txt"])
        selection.setSelection([id("b.txt"), id("c.txt"), id("d.txt")])
        harness.contents.settings.sort = [ExplorerCore.SortDescriptor(key: .name, ascending: false)]
        #expect(selection.count == 3)
        harness.session?.send(.reset(harness.model.table.items, isCatchUp: false))
        #expect(selection.count == 3)
        harness.session?.send(.changes(LocationChangeSet(updated: [ContentsHarness.file("a.txt", size: 999)])))
        #expect(selection.count == 3)
        harness.contents.settings.sort = [ExplorerCore.SortDescriptor(key: .name)]
        selection.setSelection([id("d.txt"), id("e.txt")], focus: id("e.txt"))
        harness.session?.send(.changes(LocationChangeSet(removed: [id("d.txt"), id("e.txt")])))
        #expect(selection.selectedIDs == [id("f.txt")])
        #expect(selection.focusedID == id("f.txt"))
    }

    @Test func removedLastItemSelectsThePreviousOne() {
        let (harness, selection) = harness(["a.txt", "b.txt"])
        selection.select(id("b.txt"))
        harness.session?.send(.changes(LocationChangeSet(removed: [id("b.txt")])))
        #expect(selection.selectedIDs == [id("a.txt")])
    }

    @Test func navigationClearsTheSelection() {
        let (harness, selection) = harness(["a.txt"])
        selection.select(id("a.txt"))
        harness.contents.attach(nil)
        #expect(selection.isEmpty)
    }

    // MARK: OPS-011

    @Test func pendingSelectionAppliesWhenItemsAppearAndUserActionsWin() {
        let (harness, selection) = harness(["a.txt"])
        var applied: [ItemID] = []
        selection.onPendingSelectionApplied = { ids, _ in applied = ids }
        selection.expectSelection(of: [id("new1.txt"), id("new2.txt")])
        harness.session?.send(.changes(LocationChangeSet(added: [ContentsHarness.file("new1.txt")])))
        #expect(selection.pendingSelection.count == 2)
        harness.session?.send(.changes(LocationChangeSet(added: [ContentsHarness.file("new2.txt")])))
        #expect(selection.selectedIDs == [id("new1.txt"), id("new2.txt")])
        #expect(applied == [id("new1.txt"), id("new2.txt")])
        #expect(selection.lastChangeCause == .operationResult)

        selection.expectSelection(of: [id("later.txt")])
        selection.select(id("a.txt"))
        #expect(selection.pendingSelection.isEmpty)
        harness.session?.send(.changes(LocationChangeSet(added: [ContentsHarness.file("later.txt")])))
        #expect(selection.selectedIDs == [id("a.txt")])
    }

    // MARK: VIEW-194

    @Test func summaryCountsAndSizes() {
        let (_, selection) = harness(["a.bin", "b.bin", "c.bin", "Folder/"], sizes: [1_048_576, 1_048_576, 1_048_576, 0])
        selection.setSelection([id("a.bin"), id("b.bin"), id("c.bin")])
        #expect(selection.summary.count == 3)
        #expect(selection.summary.fileBytes == 3_145_728)
        LocalizationOverride.withLanguage("en") {
            #expect(selection.summary.countText == "3 items selected")
            #expect(selection.summary.sizeText(units: .binary, locale: Locale(identifier: "en_US")) == "3.00 MB")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(selection.summary.countText == "3 Objekte ausgewählt")
            #expect(selection.summary.sizeText(units: .binary, locale: Locale(identifier: "de_DE")) == "3,00 MB")
        }
        selection.select(id("a.bin"))
        LocalizationOverride.withLanguage("en") { #expect(selection.summary.countText == "1 item selected") }
        LocalizationOverride.withLanguage("de") { #expect(selection.summary.countText == "1 Objekt ausgewählt") }
        selection.setSelection([id("a.bin"), id("Folder")])
        #expect(selection.summary.fileBytes == 1_048_576)
        #expect(selection.summary.containsFoldersWithoutSize)
    }

    // MARK: VIEWS-G235

    @Test func normalizationDropsItemsInsideSelectedFolders() {
        let folder = FileItem.folder("/X/A")
        let inside = FileItem.file("/X/A/x.txt")
        let deep = FileItem.file("/X/A/B/y.txt")
        let other = FileItem.file("/X/b.txt")
        #expect(SelectionModel.normalize([folder, inside, deep, other]).map(\.url.lastPathComponent) == ["A", "b.txt"])
        #expect(SelectionModel.normalize([inside, other]).count == 2)
    }

    // MARK: Type-ahead (VIEW-187)

    @Test func typeAheadSelectsTheFirstMatch() {
        let (harness, selection) = harness(["apple.txt", "banana.txt", "berry.txt"])
        #expect(selection.typeAhead("b") == id("banana.txt"))
        #expect(selection.typeAhead("e") == id("berry.txt"))
        harness.scheduler.advance(by: 5)
        #expect(selection.typeAhead("x") == nil)
    }
}

@MainActor
@Suite struct SelectionAnnouncementTests {
    @Test func bulkChangesAreAnnouncedDebouncedAndSingleMovesAreNot() {
        let (harness, selection): (ContentsHarness, SelectionModel) = {
            let harness = ContentsHarness(items: (0..<340).map { ContentsHarness.file("f\($0).txt", size: 0) })
            return (harness, SelectionModel(contents: harness.contents, scheduler: harness.scheduler))
        }()
        var texts: [String] = []
        selection.announce = { texts.append($0) }
        LocalizationOverride.withLanguage("en") {
            selection.selectAll()
            harness.scheduler.advance(by: 0.5)
            #expect(texts.isEmpty)
            harness.scheduler.advance(by: 0.3)
            #expect(texts == ["All 340 items selected"])
            selection.selectNone()
            harness.scheduler.advance(by: 1)
            #expect(texts.last == "Selection cleared")
            selection.moveFocus(to: ContentsHarness.id("f1.txt"))
            selection.toggle(ContentsHarness.id("f2.txt"), cause: .keyboardToggle)
            harness.scheduler.advance(by: 1)
            #expect(texts.count == 2)
        }
    }

    @Test func rangesAnnounceCountAndSpokenSize() {
        let harness = ContentsHarness(items: (0..<12).map { ContentsHarness.file(String(format: "f%02d.txt", $0), size: 1_048_576) })
        let selection = SelectionModel(contents: harness.contents, scheduler: harness.scheduler)
        var texts: [String] = []
        selection.announce = { texts.append($0) }
        LocalizationOverride.withLanguage("en") {
            selection.select(ContentsHarness.id("f00.txt"))
            for index in 1..<12 {
                selection.extend(to: ContentsHarness.id(String(format: "f%02d.txt", index)), cause: .keyboardRange)
                harness.scheduler.advance(by: 0.1)
            }
            harness.scheduler.advance(by: 1)
        }
        #expect(texts.count == 1)
        #expect(texts.first?.hasPrefix("12 items selected, ") == true)
    }
}
