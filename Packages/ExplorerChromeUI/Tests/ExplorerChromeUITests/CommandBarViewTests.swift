import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// The command bar (CMD-001, CMD-012, CMD-019, SRCH-083, D-14, D-17): base layout, states,
/// contextual groups, labels, See more, the ▾ menus, keyboard and accessibility.
@MainActor
@Suite(.serialized, .limitedConcurrency, .timeLimit(.minutes(2))) struct CommandBarViewTests {
    private func bar(_ fixture: ChromeFixture, at path: String = "Documents", width: CGFloat = 1_400) async throws -> (WindowModel, CommandBarView) {
        fixture.installPaneHandlers()
        fixture.folders([path])
        let window = try await fixture.openWindow(at: path)
        let bar = CommandBarView(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(bar, size: NSSize(width: width, height: CommandBarView.height))
        bar.update()
        bar.layoutSubtreeIfNeeded()
        return (window, bar)
    }

    private func visibleCommands(_ bar: CommandBarView) -> [CommandID] {
        bar.visibleButtons.map(\.command)
    }

    private func button(_ bar: CommandBarView, _ command: CommandID) throws -> CommandBarButton {
        try #require(bar.buttons[command])
    }

    // MARK: Layout (CMD-001, CMD-510)

    @Test func aFolderShowsTheWindows11BaseLayoutWithFilterAndNoContextualGroup() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, bar) = try await bar(fixture)
        #expect(bar.items == CommandBarLayout.defaultItems)
        #expect(visibleCommands(bar) == CommandBarLayout.defaultItems)
        #expect(bar.contextualItems.isEmpty)
        #expect(bar.accessibilityRole() == .toolbar)
        #expect(LocalizationOverride.withLanguage("de") { loc("commandBar.accessibility.label") } == "Befehlsleiste")
        // "…" and Details sit at the trailing edge, right of the flexible space.
        let details = try button(bar, .viewDetailsPane)
        let seeMore = try button(bar, .viewSeeMore)
        let filter = try button(bar, .viewFilterMenu)
        #expect(details.frame.maxX > seeMore.frame.maxX)
        #expect(seeMore.frame.minX - filter.frame.maxX > 100)
        #expect(abs(details.frame.maxX - (bar.bounds.width - CommandBarArrangement.Metrics().horizontalPadding)) < 1)
    }

    @Test func storedLayoutsAreSanitizedAndKeepSeeMore() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.uiCommandBarItems.name: .array([.string("edit.cut"), .string("no.such"), .string("view.detailsPane")])])
        let (_, bar) = try await bar(fixture)
        #expect(bar.items == [.editCut, .viewSeeMore, .viewDetailsPane])
        #expect(visibleCommands(bar) == [.editCut, .viewSeeMore, .viewDetailsPane])
    }

    // MARK: States (CMD-019)

    @Test func clipboardButtonsAreDimmedWithoutASelectionAndFollowTheModel() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.files(["a.txt", "b.txt"])
        let (window, bar) = try await bar(fixture)
        try await fixture.waitUntilLoaded(window.activeTab)
        bar.update()
        for command in [CommandID.editCut, .editCopy, .fileRename, .shareShare, .fileMoveToTrash] {
            let button = try button(bar, command)
            #expect(!button.isEnabled, "\(command)")
            #expect(!button.isHidden, "\(command) stays in place")
        }
        #expect(try !button(bar, .editPaste).isEnabled)
        try fixture.select(["a.txt", "b.txt"], in: window.activeTab)
        bar.update()
        for command in [CommandID.editCut, .editCopy, .fileRename, .shareShare, .fileMoveToTrash] {
            #expect(try button(bar, command).isEnabled, "\(command)")
        }
        // The bar shows exactly the dispatcher's states (the menu bar reads the same).
        let context = bar.context()
        for (command, state) in bar.states {
            #expect(state == fixture.app.dispatcher.state(of: command, in: context), "\(command)")
        }
    }

    @Test func pasteNeedsFilesOnThePasteboard() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, bar) = try await bar(fixture)
        #expect(try !button(bar, .editPaste).isEnabled)
        fixture.testPasteboard.pasteboard.clearContents()
        fixture.testPasteboard.pasteboard.writeObjects([URL(filePath: fixture.home + "/Documents") as NSURL])
        #expect(fixture.app.clipboard.canPaste)
        bar.update()
        #expect(window.activeTab?.capabilities.pasteDestination != nil)
        #expect(try button(bar, .editPaste).isEnabled)
    }

    @Test func tooltipsShowTitleAndEffectiveShortcutInBothLanguages() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, bar) = try await bar(fixture)
        LocalizationOverride.withLanguage("en") {
            bar.update()
            #expect(bar.buttons[.editCut]?.toolTip == "Cut (⌘X)")
            #expect(bar.buttons[.editCut]?.accessibilityLabel() == "Cut")
            #expect(bar.buttons[.editCut]?.accessibilityHelp() == "⌘X")
            #expect(bar.buttons[.fileRename]?.toolTip == "Rename (fn F2)")
            #expect(bar.buttons[.viewSeeMore]?.accessibilityLabel() == "See More")
        }
        LocalizationOverride.withLanguage("de") {
            bar.update()
            #expect(bar.buttons[.editCut]?.toolTip == "Ausschneiden (⌘X)")
            #expect(bar.buttons[.viewSeeMore]?.accessibilityLabel() == "Mehr anzeigen")
        }
    }

    @Test func detailsIsAPressedToggleWhileTheDetailsPaneIsShown() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, bar) = try await bar(fixture)
        let details = try button(bar, .viewDetailsPane)
        #expect(!details.isPressed)
        #expect(details.accessibilityRole() == .checkBox)
        try await fixture.set(AppSettings.RightPane.details, for: AppSettings.Keys.uiRightPane)
        bar.update()
        #expect(details.isPressed)
        #expect(details.state == .on)
        details.primaryAction?([])
        try await fixture.set(AppSettings.RightPane.none, for: AppSettings.Keys.uiRightPane)
        bar.update()
        #expect(!details.isPressed)
        #expect(fixture.log.commands.contains(.viewDetailsPane))
    }

    @Test func filterIsHighlightedWhileAFilterIsActive() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.files(["a.txt"])
        let (window, bar) = try await bar(fixture)
        let tab = try #require(window.activeTab)
        #expect(try !button(bar, .viewFilterMenu).isPressed)
        tab.contents.settings.kindFilter.insert(.document)
        bar.update()
        #expect(try button(bar, .viewFilterMenu).isPressed)
        #expect(LocalizationOverride.withLanguage("en") {
            bar.update()
            return bar.buttons[.viewFilterMenu]?.accessibilityValue() as? String
        } == "Filtered")
    }

    @Test func viewAndSortReportTheCurrentChoiceAsValue() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, bar) = try await bar(fixture)
        window.activeTab?.updateView { $0.setLayout(.details) }
        LocalizationOverride.withLanguage("en") {
            bar.update()
            #expect(bar.buttons[.viewLayoutMenu]?.accessibilityValue() as? String == "Details")
            #expect(bar.buttons[.viewLayoutMenu]?.accessibilityRole() == .menuButton)
        }
    }

    // MARK: Contextual groups (CMD-001, §6.2)

    @Test func twoImagesShowTheImageGroup() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.files(["one.jpg", "two.jpg", "notes.txt"])
        let (window, bar) = try await bar(fixture)
        try await fixture.waitUntilLoaded(window.activeTab)
        try fixture.select(["one.jpg", "two.jpg"], in: window.activeTab)
        bar.update()
        bar.layoutSubtreeIfNeeded()
        #expect(bar.contextualItems.map(\.command) == [.imageSetDesktopPicture, .imageRotateLeft, .imageRotateRight])
        let visible = visibleCommands(bar)
        let filterIndex = try #require(visible.firstIndex(of: .viewFilterMenu))
        #expect(Array(visible[(filterIndex + 1)...(filterIndex + 3)]) == [.imageSetDesktopPicture, .imageRotateLeft, .imageRotateRight])
        #expect(bar.buttons[.imageRotateLeft]?.presentation == .iconAndLabel)
        // Contextual buttons disappear with the selection (never shown disabled).
        try fixture.select(["notes.txt"], in: window.activeTab)
        bar.update()
        #expect(bar.contextualItems.isEmpty)
        #expect(bar.buttons[.imageRotateLeft] == nil)
    }

    @Test func searchShowsSearchOptionsSaveAndCloseAndDisablesNew() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, bar) = try await bar(fixture)
        let tab = try #require(window.activeTab)
        await tab.search.search("report", commit: true)
        try await eventuallyOnMain("search location") {
            if case .search = tab.location { return true }
            return false
        }
        bar.update()
        bar.layoutSubtreeIfNeeded()
        #expect(bar.contextualItems.map(\.command) == [.searchOptionsMenu, .searchSave, .searchClose])
        #expect(try !button(bar, .fileNewMenu).isEnabled)
        #expect(bar.buttons[.searchOptionsMenu]?.behavior == .pullDown)
    }

    // MARK: Narrowing (CMD-001, §6.4)

    @Test func narrowBarsCollapseLabelsAndOverflowIntoSeeMore() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.files(["one.jpg", "two.jpg"])
        let (window, bar) = try await bar(fixture)
        try await fixture.waitUntilLoaded(window.activeTab)
        try fixture.select(["one.jpg", "two.jpg"], in: window.activeTab)
        bar.update()
        bar.frame.size.width = 1_600
        bar.layoutSubtreeIfNeeded()
        #expect(bar.arrangement?.collapseStage == 0)
        bar.frame.size.width = 420
        bar.needsLayout = true
        bar.layoutSubtreeIfNeeded()
        let arrangement = try #require(bar.arrangement)
        #expect(arrangement.collapseStage == CommandBarLayout.lastLabelStage)
        #expect(!bar.overflowedCommands.isEmpty)
        #expect(bar.overflowedCommands.first == .imageSetDesktopPicture || bar.overflowedCommands.contains(.imageRotateRight))
        for command in CommandBarLayout.neverOverflow where bar.items.contains(command) {
            #expect(!bar.overflowedCommands.contains(command), "\(command)")
            #expect(bar.buttons[command]?.isHidden == false, "\(command)")
        }
        // The overflowed items are in See more, ▾ items as submenus.
        let seeMore = try button(bar, .viewSeeMore)
        bar.openMenu(of: seeMore)
        let menu = try #require(bar.lastMenu)
        for command in bar.overflowedCommands { #expect(menu.item(forCommand: command) != nil, "\(command)") }
    }

    @Test func labelModesApplyToEveryBar() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, bar) = try await bar(fixture)
        let second = CommandBarView(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(second, size: NSSize(width: 1_400, height: CommandBarView.height))
        #expect(CommandBarLabelPreference.set(.iconsOnly, in: fixture.app))
        try await eventuallyOnMain("label mode propagates") { CommandBarLabelPreference.mode(in: fixture.app.settings) == .iconsOnly }
        for view in [bar, second] {
            view.update()
            view.layoutSubtreeIfNeeded()
            #expect(view.labelMode == .iconsOnly)
            #expect(view.buttons[.sortMenu]?.presentation == .iconOnly)
        }
        CommandBarLabelPreference.set(.alwaysShowLabels, in: fixture.app)
        try await eventuallyOnMain("always show labels") { CommandBarLabelPreference.mode(in: fixture.app.settings) == .alwaysShowLabels }
        bar.update()
        bar.frame.size.width = 700
        bar.layoutSubtreeIfNeeded()
        #expect(bar.arrangement?.collapseStage == 0)
    }

    // MARK: Buttons

    @Test func newCreatesAFolderAndItsChevronOpensNew() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, bar) = try await bar(fixture)
        let new = try button(bar, .fileNewMenu)
        #expect(new.behavior == .split)
        new.primaryAction?([])
        try await eventuallyOnMain { fixture.log.commands.contains(.fileNewFolder) }
        bar.openMenu(of: new)
        let menu = try #require(bar.lastMenu)
        #expect(menu.item(forCommand: .fileNewFolder) != nil)
        #expect(menu.item(forCommand: .fileNewTextDocument) != nil)
        // The ▾ part of the split button is at the trailing edge.
        #expect(new.isOnMenuPart(NSPoint(x: new.bounds.maxX - 4, y: 10)))
        #expect(!new.isOnMenuPart(NSPoint(x: 6, y: 10)))
    }

    @Test func optionClickOnDeletePassesTheOptionModifier() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.files(["a.txt"])
        let (window, bar) = try await bar(fixture)
        try await fixture.waitUntilLoaded(window.activeTab)
        try fixture.select(["a.txt"], in: window.activeTab)
        bar.update()
        try button(bar, .fileMoveToTrash).primaryAction?([.option])
        try await eventuallyOnMain { fixture.log.last(.fileMoveToTrash) != nil }
        #expect(fixture.log.last(.fileMoveToTrash)?.modifiers.contains(.option) == true)
        #expect(fixture.log.last(.fileMoveToTrash)?.surface == .commandBar)
    }

    @Test func seeMoreListsUndoPinSelectionPropertiesOptionsAndCustomize() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.files(["a.txt"])
        let (window, bar) = try await bar(fixture)
        let seeMore = try button(bar, .viewSeeMore)
        bar.openMenu(of: seeMore)
        var menu = try #require(bar.lastMenu)
        let ids = menu.items.compactMap { $0.identifier?.rawValue }
        #expect(ids == ["edit.undo", "file.pinToQuickAccess", "select.all", "select.none", "select.invert", "file.properties", "app.settings", "view.customizeCommandBar"])
        #expect(menu.item(forCommand: .editUndo)?.isEnabled == false)
        #expect(LocalizationOverride.withLanguage("de") {
            bar.openMenu(of: seeMore)
            return bar.lastMenu?.item(forCommand: .appSettings)?.title
        } == "Optionen")
        try await fixture.waitUntilLoaded(window.activeTab)
        try fixture.select(["a.txt"], in: window.activeTab)
        bar.update()
        bar.openMenu(of: seeMore)
        menu = try #require(bar.lastMenu)
        #expect(menu.item(forCommand: .editCopyAsPath) != nil)
        #expect(menu.item(forCommand: .archiveCompressToZip) != nil)
        // Choosing an item performs its command through the dispatcher.
        let builder = try #require((menu as? CommandMenu)?.builder)
        builder.perform(.selectAll, payload: nil)
        try await eventuallyOnMain { fixture.log.commands.contains(.selectAll) }
    }

    @Test func dynamicSectionsLoadBeforeTheMenuOpens() async throws {
        let fixture = try await ChromeFixture.make()
        var requested: [MenuLayout.DynamicSource] = []
        fixture.dependencies.commandMenuEntries = { source, parent, _ in
            requested.append(source)
            guard source == .kindFilters else { return [] }
            return [ChromeMenuEntry(command: parent, title: "Pictures", payload: .string("picture"), check: .on)]
        }
        let (_, bar) = try await bar(fixture)
        bar.openMenu(of: try button(bar, .viewFilterMenu))
        await bar.waitForMenu()
        let menu = try #require(bar.lastMenu)
        let entry = try #require(menu.items.first { $0.title == "Pictures" })
        #expect(entry.state == .on)
        #expect(requested.contains(.kindFilters))
        let builder = try #require((menu as? CommandMenu)?.builder)
        builder.performItem(entry)
        try await eventuallyOnMain { fixture.log.last(.viewFilterMenu) != nil }
        #expect(fixture.log.last(.viewFilterMenu)?.payload == .string("picture"))
        #expect(menu.item(forCommand: .viewClearFilters) != nil)
    }

    @Test func sortMenuNestsGroupBy() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, bar) = try await bar(fixture)
        bar.openMenu(of: try button(bar, .sortMenu))
        let menu = try #require(bar.lastMenu)
        #expect(menu.item(forCommand: .sortByName)?.state == .on)
        let group = try #require(menu.items.first { $0.identifier?.rawValue == CommandID.groupMenu.rawValue })
        #expect(group.submenu != nil)
    }

    // MARK: Context menu (§5.29)

    @Test func contextMenuOffersLabelModesCustomizeAndHide() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, bar) = try await bar(fixture)
        let menu = bar.showContextMenu(event: nil)
        let labels = try #require(menu.items.first { $0.identifier?.rawValue == CommandID.viewCommandBarLabels.rawValue })
        #expect(labels.isEnabled)
        let submenu = try #require(labels.submenu)
        submenu.delegate?.menuNeedsUpdate?(submenu)
        #expect(submenu.items.filter { !$0.isSeparatorItem }.count == 3)
        #expect(menu.item(forCommand: .viewCustomizeCommandBar) != nil)
        #expect(menu.item(forCommand: .viewCommandBar) != nil)
        let source = try #require(bar.menus.lastSource)
        #expect(source.perform(.viewCommandBarLabels, commandPayload: .string(CommandBarLayout.LabelMode.iconsOnly.rawValue)))
        try await eventuallyOnMain { CommandBarLabelPreference.mode(in: fixture.app.settings) == .iconsOnly }
    }

    // MARK: Keyboard (CMD-001)

    @Test func arrowKeysMoveBetweenButtonsAndDownOpensMenus() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.files(["a.txt"])
        let (window, bar) = try await bar(fixture)
        try await fixture.waitUntilLoaded(window.activeTab)
        try fixture.select(["a.txt"], in: window.activeTab)
        bar.update()
        let hostWindow = try #require(bar.window)
        #expect(bar.focusFirstButton())
        #expect(hostWindow.firstResponder === bar.buttons[.fileNewMenu])
        bar.buttons[.fileNewMenu]?.keyDown(with: Events.key(ChromeKeyCode.rightArrow, window: hostWindow))
        #expect(hostWindow.firstResponder === bar.buttons[.editCut])
        bar.buttons[.editCut]?.keyDown(with: Events.key(ChromeKeyCode.end, window: hostWindow))
        #expect(hostWindow.firstResponder === bar.buttons[.viewDetailsPane])
        bar.buttons[.viewDetailsPane]?.keyDown(with: Events.key(ChromeKeyCode.home, window: hostWindow))
        #expect(hostWindow.firstResponder === bar.buttons[.fileNewMenu])
        let sort = try button(bar, .sortMenu)
        hostWindow.makeFirstResponder(sort)
        sort.keyDown(with: Events.key(ChromeKeyCode.downArrow, window: hostWindow))
        #expect(bar.lastMenu?.item(forCommand: .sortByName) != nil)
        let cut = try button(bar, .editCut)
        cut.keyDown(with: Events.key(ChromeKeyCode.space, characters: " ", window: hostWindow))
        try await eventuallyOnMain { fixture.log.commands.contains(.editCut) }
    }

    @Test func clicksDoNotTakeFocusFromTheItemList() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, bar) = try await bar(fixture)
        let hostWindow = try #require(bar.window)
        let cut = try button(bar, .editCopy)
        let down = Events.mouse(.leftMouseDown, at: .zero, in: hostWindow)
        #expect(ChromeFocus.isPointerEvent(down))
        #expect(!ChromeFocus.isPointerEvent(Events.key(ChromeKeyCode.tab, window: hostWindow)))
        #expect(cut.acceptsFirstResponder == cut.isEnabled)
    }
}

/// The divider of the split New ▾ button sits between the label and the ▾ with an empty gap on
/// both sides (CMD-001), in both layout directions.
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct CommandBarSplitDividerTests {
    @Test(arguments: [NSUserInterfaceLayoutDirection.leftToRight, .rightToLeft])
    func theDividerKeepsAGapToTheLabelAndTheChevron(direction: NSUserInterfaceLayoutDirection) throws {
        let new = CommandBarButton(command: .fileNewMenu, behavior: .split, isContextual: false, label: "Neu", symbolName: "plus.circle")
        new.userInterfaceLayoutDirection = direction
        new.frame = NSRect(x: 0, y: 0, width: new.width(for: .iconAndLabel), height: CommandBarButton.height)
        let divider = try #require(new.splitDividerRect)
        let bitmap = try #require(new.bitmapImageRepForCachingDisplay(in: new.bounds))
        new.cacheDisplay(in: new.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / new.bounds.width

        /// Whether any pixel in the column band [minX, maxX) (points) is drawn.
        func isDrawn(_ minX: CGFloat, _ maxX: CGFloat) -> Bool {
            for x in Int(minX * scale)..<Int(maxX * scale) {
                for y in 0..<bitmap.pixelsHigh where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.05 { return true }
            }
            return false
        }

        #expect(isDrawn(divider.minX, divider.maxX), "the divider is drawn")
        #expect(!isDrawn(divider.minX - 4, divider.minX), "an empty gap before the divider")
        #expect(!isDrawn(divider.maxX, divider.maxX + 4), "an empty gap after the divider")
        // Both sides of the divider have content: the label on one, the ▾ on the other.
        #expect(isDrawn(0, divider.minX - 4))
        #expect(isDrawn(divider.maxX + 4, new.bounds.maxX))
        #expect(new.isOnMenuPart(NSPoint(x: new.chevronRect.midX, y: 10)))
        #expect(!new.isOnMenuPart(NSPoint(x: direction == .leftToRight ? 6 : new.bounds.maxX - 6, y: 10)))
    }
}
