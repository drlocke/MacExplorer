import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// The tab strip (TAB-001, TAB-004, TAB-007, TAB-008, TAB-012, TAB-015, TAB-020, TAB-021, TAB-024,
/// TAB-025, TAB-026, TAB-029, TAB-076, TAB-077, SEARCH-G012) with a real window model over fakes.
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct TabStripViewTests {
    private func window(_ fixture: ChromeFixture, tabs names: [String]) async throws -> WindowModel {
        fixture.folders(names)
        return try await fixture.openWindow(at: names[0], tabs: Array(names.dropFirst()))
    }

    // MARK: Widths and overflow (TAB-024, TAB-025)

    @Test func tabsShareTheWidthWithinTheWinUILimits() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: ["A", "B", "C"])
        let strip = fixture.makeStrip(window, width: 900)
        let layout = try #require(strip.currentLayout)
        let available = Double(strip.stripWidth) - TabStripMetrics.buttonWidth - 2 * TabStripMetrics.padding
        #expect(layout.tabWidth == min(max(available / 3, 100), 240))
        #expect(!layout.overflows)
        #expect(strip.scrollBackButton.isHidden && strip.scrollForwardButton.isHidden)
        let frames = window.tabs.compactMap { strip.view(for: $0.id)?.frame }
        #expect(frames.count == 3)
        #expect(frames.allSatisfy { abs($0.height - CGFloat(TabStripMetrics.tabHeight)) < 0.5 })
        #expect(frames[1].minX == frames[0].maxX)
        // The + button follows the last tab.
        let plus = strip.newTabButton.frame
        let lastInStrip = strip.convert(frames[2], from: strip.container)
        #expect(abs(plus.minX - lastInStrip.maxX) < 1)
        #expect(plus.width == CGFloat(TabStripMetrics.buttonWidth))
    }

    /// A11Y-G083: the narrowest tab grows with the app's text size (100 pt × the scale), so a tab
    /// keeps room for its title; tabs that no longer fit overflow and scroll. Live, both ways.
    @Test func theMinimumTabWidthFollowsTheTextSize() async throws {
        let fixture = try await ChromeFixture.make()
        let names = (1...6).map { "W\($0)" }
        let window = try await window(fixture, tabs: names)
        let strip = fixture.makeStrip(window, width: 900)
        let available = Double(strip.stripWidth) - TabStripMetrics.buttonWidth - 2 * TabStripMetrics.padding
        #expect(TabStripView.minimumTabWidth(forTextScale: 1) == CGFloat(TabStripMetrics.minimumTabWidth))
        let normal = try #require(strip.currentLayout)
        #expect(!normal.overflows, "six tabs fit at 100 %")
        #expect(normal.tabWidth == min(max(available / 6, 100), 240))
        strip.applyTextScale(2.25)
        strip.layoutSubtreeIfNeeded()
        let scaledMinimum = TabStripView.minimumTabWidth(forTextScale: 2.25)
        #expect(scaledMinimum == (100 * 2.25).rounded(.up))
        let large = try #require(strip.currentLayout)
        #expect(large.tabWidth >= Double(scaledMinimum), "\(large.tabWidth) pt per tab at 225 %")
        #expect(large.overflows, "six 225-pt tabs do not fit in \(available) pt")
        #expect(!strip.scrollForwardButton.isHidden)
        for tab in window.tabs {
            guard let view = strip.realizedView(for: tab.id) else { continue }
            #expect(view.frame.width >= scaledMinimum - 0.5)
        }
        strip.applyTextScale(1)
        strip.layoutSubtreeIfNeeded()
        #expect(strip.currentLayout?.overflows == false)
        #expect(strip.currentLayout?.tabWidth == normal.tabWidth)
    }

    @Test func manyTabsOverflowWithChevronsThatScrollFiftyPoints() async throws {
        let fixture = try await ChromeFixture.make()
        let names = (1...30).map { "F\($0)" }
        let window = try await window(fixture, tabs: names)
        window.select(window.tabs[0])
        let strip = fixture.makeStrip(window, width: 800)
        let layout = try #require(strip.currentLayout)
        #expect(layout.overflows)
        #expect(!strip.scrollBackButton.isHidden && !strip.scrollForwardButton.isHidden)
        #expect(!strip.scrollBackButton.isEnabled)
        #expect(strip.scrollForwardButton.isEnabled)
        strip.scrollTabs(by: CGFloat(TabStripMetrics.scrollStep), animated: false)
        #expect(strip.scrollOffset == 50)
        #expect(strip.scrollBackButton.isEnabled)
        strip.scrollTabs(by: 100_000, animated: false)
        #expect(strip.scrollOffset == strip.maximumScrollOffset)
        #expect(!strip.scrollForwardButton.isEnabled)
        #expect(!strip.newTabButton.isHidden)
        #expect(strip.newTabButton.frame.maxX <= strip.bounds.width)
    }

    @Test func selectingAHiddenTabScrollsItFullyIntoView() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: (1...30).map { "G\($0)" })
        window.select(window.tabs[0])
        let strip = fixture.makeStrip(window, width: 800)
        let last = try #require(window.tabs.last)
        window.select(last)
        strip.synchronize()
        let layout = try #require(strip.currentLayout)
        let slot = layout.tabs[window.tabs.count - 1]
        #expect(CGFloat(slot.x) >= strip.scrollOffset - 0.5)
        #expect(CGFloat(slot.maxX) <= strip.scrollOffset + CGFloat(layout.visibleWidth) + 0.5)
    }

    @Test func chevronLabelsInBothLanguages() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: ["A"])
        let english = LocalizationOverride.withLanguage("en") { TabStripView(windowModel: window, dependencies: fixture.dependencies) }
        #expect(english.scrollBackButton.accessibilityLabel() == "Scroll tab list backward")
        #expect(english.scrollForwardButton.accessibilityLabel() == "Scroll tab list forward")
        let german = LocalizationOverride.withLanguage("de") { TabStripView(windowModel: window, dependencies: fixture.dependencies) }
        #expect(german.scrollBackButton.accessibilityLabel() == "Tab-Liste zurückblättern")
        #expect(german.scrollForwardButton.accessibilityLabel() == "Tab-Liste vorblättern")
        #expect(german.newTabButton.accessibilityLabel() == "Neuer Tab")
    }

    // MARK: Presentation (TAB-012, TAB-020, TAB-021, TAB-004)

    @Test func activeAndInactiveTabsUseTheirTokens() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: ["A", "B"])
        window.select(window.tabs[0])
        let strip = fixture.makeStrip(window)
        let active = try #require(strip.view(for: window.tabs[0].id))
        let inactive = try #require(strip.view(for: window.tabs[1].id))
        #expect(active.backgroundFill == ChromeTheme.tabSelectedFill)
        #expect(active.titleUsesPrimaryColor)
        #expect(inactive.backgroundFill == nil)
        #expect(!inactive.titleUsesPrimaryColor)
        inactive.setHovered(true)
        #expect(inactive.backgroundFill == ChromeTheme.tabHoverFill)
        #expect(!inactive.titleUsesPrimaryColor)
    }

    @Test func closeButtonsOnTheActiveHoveredAndWideTabs() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: (1...8).map { "C\($0)" })
        window.select(window.tabs[0])
        let narrow = fixture.makeStrip(window, width: 900)
        let tabWidth = try #require(narrow.currentLayout?.tabWidth)
        #expect(tabWidth <= 120)
        let active = try #require(narrow.view(for: window.tabs[0].id))
        let other = try #require(narrow.view(for: window.tabs[3].id))
        #expect(active.showsCloseButton)
        #expect(!other.showsCloseButton)
        other.setHovered(true)
        #expect(other.showsCloseButton)
        other.setHovered(false)
        let wideWindow = try await self.window(fixture, tabs: ["W1", "W2"])
        let wide = fixture.makeStrip(wideWindow, width: 900)
        let wideInactive = try #require(wide.view(for: wideWindow.tabs[1].id))
        #expect(wideInactive.frame.width > 120)
        #expect(wideInactive.showsCloseButton)
    }

    @Test func tooltipsShowTheNameAndThePathButNotDuringDrags() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: ["Docs"])
        window.openTab(at: .home, activate: false)
        await fixture.settle()
        let strip = fixture.makeStrip(window)
        let folder = try #require(strip.view(for: window.tabs[0].id))
        #expect(folder.toolTip == "Docs\n" + fixture.home + "/Docs")
        let home = try #require(strip.view(for: window.tabs[1].id))
        #expect(home.toolTip == window.tabs[1].titleInfo.baseTitle)
        strip.suppressesToolTips = true
        #expect(folder.toolTip == nil)
        strip.suppressesToolTips = false
        #expect(folder.toolTip != nil)
    }

    @Test func folderTabsLoadTheirOwnIconAndVirtualTabsUseSymbols() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: ["Icons"])
        window.openTab(at: .home, activate: false)
        await fixture.settle()
        let strip = fixture.makeStrip(window)
        try await eventuallyOnMain { strip.view(for: window.tabs[0].id)?.icon === FakeLocationIcons.folderImage }
        #expect(fixture.icons.folderRequests.contains { $0.chromePath == fixture.home + "/Icons" })
        let home = try #require(strip.view(for: window.tabs[1].id))
        #expect(home.icon?.isTemplate == true)
    }

    @Test func aSlowLocationShowsASpinnerAfter300Milliseconds() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: ["Fast"])
        fixture.folders(["Slow"])
        let gate = fixture.fileSystem.holdListing(of: fixture.home + "/Slow")
        let strip = fixture.makeStrip(window)
        let tab = try #require(window.activeTab)
        let navigation = Task { await tab.navigate(to: fixture.location("Slow")) }
        try await eventuallyOnMain { tab.isNavigating }
        strip.synchronize()
        #expect(strip.view(for: tab.id)?.presentation.isLoading == false)
        fixture.scheduler.advance(by: 0.31)
        #expect(strip.view(for: tab.id)?.presentation.isLoading == true)
        gate.open()
        _ = await navigation.value
        try await eventuallyOnMain { !tab.isNavigating }
        strip.synchronize()
        #expect(strip.view(for: tab.id)?.presentation.isLoading == false)
    }

    @Test func tagViewTabsUseTheTagTitleDotAndTooltip() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: ["X"])
        let tag = TagRef(name: "Red", color: .red)
        window.openTab(at: .tag(tag), activate: false)
        await fixture.settle()
        let strip = LocalizationOverride.withLanguage("en") { fixture.makeStrip(window) }
        let view = try #require(strip.view(for: window.tabs[1].id))
        #expect(view.presentation.title.name == "Red")
        #expect(view.icon?.isTemplate == false)
        LocalizationOverride.withLanguage("en") {
            strip.synchronize()
        }
    }

    // MARK: Closing (TAB-004, TAB-007)

    @Test func closeButtonClosesThatTabAndFreezesWidthsWhileThePointerStays() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: (1...10).map { "Z\($0)" })
        let strip = fixture.makeStrip(window, width: 1100)
        let width = try #require(strip.currentLayout?.tabWidth)
        strip.isPointerInside = true
        let second = window.tabs[1]
        strip.closeByPointer(second.id, closesOthers: false)
        try await eventuallyOnMain { window.tabs.count == 9 }
        #expect(fixture.log.last(.tabClose)?.clickedTabID == second.id)
        #expect(fixture.log.last(.tabClose)?.surface == .tabStrip)
        strip.synchronize()
        #expect(strip.frozenTabWidth.map(Double.init) == width)
        #expect(strip.currentLayout?.tabWidth == width)
        strip.pointerLeftStrip()
        #expect(strip.frozenTabWidth == nil)
        #expect(try #require(strip.currentLayout?.tabWidth) >= width)
    }

    @Test func optionClickOnACloseButtonClosesTheOtherTabs() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: ["O1", "O2", "O3"])
        let strip = fixture.makeStrip(window)
        let keep = window.tabs[1]
        strip.closeByPointer(keep.id, closesOthers: true)
        try await eventuallyOnMain { window.tabs.count == 1 }
        #expect(window.tabs.first === keep)
        #expect(fixture.log.last(.tabCloseOthers)?.clickedTabID == keep.id)
    }

    @Test func middleClickOnATabClosesIt() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: ["M1", "M2"])
        let strip = fixture.makeStrip(window)
        let view = try #require(strip.view(for: window.tabs[1].id))
        strip.tabViewMiddleClicked(view)
        try await eventuallyOnMain { window.tabs.count == 1 }
    }

    // MARK: Empty strip (TAB-026)

    @Test func emptyStripDoubleClickFollowsTheSystemSetting() async throws {
        let fixture = try await ChromeFixture.make()
        let model = try await window(fixture, tabs: ["E"])
        let strip = TabStripView(windowModel: model, dependencies: fixture.dependencies)
        let host = RecordingWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 40), styleMask: [.titled], backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false
        defer { host.close() }
        host.contentView = strip
        let doubleClick = Events.mouse(.leftMouseDown, at: NSPoint(x: 700, y: 20), in: host, clickCount: 2)
        fixture.titleBar.action = .zoom
        strip.emptyAreaMouseDown(with: doubleClick)
        #expect(host.zoomCount == 1)
        fixture.titleBar.action = .minimize
        strip.emptyAreaMouseDown(with: doubleClick)
        #expect(host.miniaturizeCount == 1)
        fixture.titleBar.action = .none
        strip.emptyAreaMouseDown(with: doubleClick)
        #expect(host.zoomCount == 1 && host.miniaturizeCount == 1)
        #expect(model.tabs.count == 1)
    }

    @Test func middleClickOnEmptySpaceOpensATab() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: ["N"])
        let strip = fixture.makeStrip(window)
        let host = try #require(strip.window)
        let free = strip.convert(NSPoint(x: strip.bounds.maxX - 20, y: strip.bounds.midY), to: nil)
        // A release without a press on free space opens nothing.
        strip.emptyAreaOtherMouseUp(with: Events.middle(.otherMouseUp, at: free, in: host))
        await fixture.settle()
        #expect(window.tabs.count == 1)
        strip.emptyAreaOtherMouseDown(with: Events.middle(.otherMouseDown, at: free, in: host))
        strip.emptyAreaOtherMouseUp(with: Events.middle(.otherMouseUp, at: free, in: host))
        try await eventuallyOnMain { window.tabs.count == 2 }
        #expect(fixture.log.last(.tabNew)?.surface == .tabStrip)
    }

    /// Free strip space is where a tab could be: the `+` button and the space after the tabs, not
    /// a tab or a chevron.
    @Test func chevronsAndTabsAreNoFreeStripSpace() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: (1...12).map { "F\($0)" })
        let strip = fixture.makeStrip(window, width: 700)
        #expect(strip.currentLayout?.overflows == true)
        let center: (NSRect) -> NSPoint = { NSPoint(x: $0.midX, y: $0.midY) }
        #expect(!strip.isFreeSpace(at: center(strip.scrollBackButton.frame)))
        #expect(!strip.isFreeSpace(at: center(strip.scrollForwardButton.frame)))
        #expect(strip.isFreeSpace(at: center(strip.newTabButton.frame)))
        let active = try #require(window.activeTab)
        strip.revealTab(active.id, animated: false)
        let tab = try #require(strip.view(for: active.id))
        #expect(!strip.isFreeSpace(at: strip.convert(center(tab.frame), from: strip.container)))
    }

    @Test func emptyStripMenuInBothLanguages() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: ["S"])
        let strip = fixture.makeStrip(window)
        let english = LocalizationOverride.withLanguage("en") { strip.showStripMenu(invocation: .keyboard(anchorRect: .zero, modifierFlags: [])) }
        #expect(english.visibleTitles == ["New Tab", "Reopen Closed Tab", "—", "Merge All Windows", "—", "Always Show Tab Bar"])
        let german = LocalizationOverride.withLanguage("de") { strip.showStripMenu(invocation: .keyboard(anchorRect: .zero, modifierFlags: [])) }
        #expect(german.visibleTitles.first == "Neuer Tab")
        #expect(german.visibleTitles.contains("Alle Fenster zusammenführen"))
        #expect(fixture.popper.menus.count == 2)
    }

    // MARK: Context menu (TAB-008, TAB-077)

    @Test func tabMenuActsOnTheClickedTab() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: ["T1", "T2", "T3"])
        window.select(window.tabs[0])
        let strip = fixture.makeStrip(window)
        let clicked = window.tabs[2]
        let menu = try #require(LocalizationOverride.withLanguage("en") { strip.showContextMenu(for: clicked.id) })
        #expect(menu.visibleTitles == [
            "Duplicate Tab", "—", "Close Tab", "Close Other Tabs", "Close Tabs to the Right", "—",
            "Move Tab to New Window", "Move Tab Left", "Move Tab Right", "—", "Copy Address", "Pin to Quick Access", "—",
            "New Tab", "Reopen Closed Tab",
        ])
        let source = try #require(strip.menus.lastSource)
        #expect(source.perform(.tabDuplicate, payload: nil))
        try await eventuallyOnMain { window.tabs.count == 4 }
        #expect(fixture.log.last(.tabDuplicate)?.clickedTabID == clicked.id)
        #expect(window.tabs[3].location == clicked.location)
    }

    @Test func tabMenuInGermanAndRightToLeft() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: ["R1", "R2"])
        let strip = fixture.makeStrip(window)
        strip.userInterfaceLayoutDirection = .rightToLeft
        let menu = try #require(LocalizationOverride.withLanguage("de") { strip.showContextMenu(for: window.tabs[0].id) })
        #expect(menu.visibleTitles.contains("Tab duplizieren"))
        #expect(menu.visibleTitles.contains("Tabs links schließen"))
        #expect(!menu.visibleTitles.contains("Tabs rechts schließen"))
    }

    @Test func disabledStatesComeFromTheHandlers() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: ["D1"])
        let strip = fixture.makeStrip(window)
        let menu = try #require(strip.showContextMenu(for: window.tabs[0].id))
        let closeOthers = try #require(menu.items.first { $0.title == CommandCatalog.title(of: .tabCloseOthers) })
        #expect(!closeOthers.isEnabled)
        let moveToNewWindow = try #require(menu.items.first { $0.title == CommandCatalog.title(of: .tabMoveToNewWindow) })
        #expect(!moveToNewWindow.isEnabled)
    }

    // MARK: Keyboard (TAB-015)

    @Test func arrowsMoveFocusSpaceActivatesAndTypingFindsATab() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: ["Alpha", "Documents", "Downloads"])
        window.select(window.tabs[0])
        let strip = fixture.makeStrip(window)
        let host = try #require(strip.window)
        #expect(strip.focusActiveTab())
        let first = try #require(strip.view(for: window.tabs[0].id))
        #expect(host.firstResponder === first)
        _ = strip.tabViewKeyDown(first, event: Events.key(ChromeKeyCode.rightArrow, characters: "\u{F703}", window: host))
        let second = try #require(strip.view(for: window.tabs[1].id))
        #expect(host.firstResponder === second)
        #expect(window.activeTab === window.tabs[0])
        _ = strip.tabViewKeyDown(second, event: Events.key(ChromeKeyCode.space, characters: " ", window: host))
        #expect(window.activeTab === window.tabs[1])
        _ = strip.tabViewKeyDown(second, event: Events.key(0x02, characters: "d", window: host))
        _ = strip.tabViewKeyDown(second, event: Events.key(0x1F, characters: "o", window: host))
        _ = strip.tabViewKeyDown(second, event: Events.key(0x02, characters: "w", window: host))
        #expect(host.firstResponder === strip.view(for: window.tabs[2].id))
    }

    @Test func controlShiftPageDownMovesTheActiveTab() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: ["K1", "K2", "K3"])
        window.select(window.tabs[0])
        let moved = window.tabs[0]
        let strip = fixture.makeStrip(window)
        let view = try #require(strip.view(for: moved.id))
        let handled = strip.tabViewKeyDown(view, event: Events.key(0x79, characters: "\u{F72D}", modifiers: [.control, .shift], window: strip.window))
        #expect(handled)
        try await eventuallyOnMain { window.tabs[1] === moved }
        #expect(fixture.log.commands.contains(.tabMoveRight))
    }

    // MARK: Accessibility (TAB-076)

    @Test func stripIsATabGroupAndTabsAreRadioButtons() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: ["Acc1", "Acc2"])
        window.select(window.tabs[0])
        let strip = LocalizationOverride.withLanguage("en") { fixture.makeStrip(window) }
        #expect(strip.accessibilityRole() == .tabGroup)
        #expect(strip.accessibilityTabs()?.count == 2)
        let active = try #require(strip.view(for: window.tabs[0].id))
        let inactive = try #require(strip.view(for: window.tabs[1].id))
        #expect(active.accessibilityRole() == .radioButton)
        #expect(active.accessibilitySubrole() == .tabButtonSubrole)
        #expect(active.accessibilityLabel() == "Acc1")
        #expect(active.accessibilityHelp() == fixture.home + "/Acc1")
        #expect(active.accessibilityValue() as? Int == 1)
        #expect(inactive.accessibilityValue() as? Int == 0)
        let actions = active.accessibilityCustomActions()?.map(\.name) ?? []
        #expect(actions.contains(CommandCatalog.title(of: .tabClose)))
        #expect(actions.contains(CommandCatalog.title(of: .tabDuplicate)))
        #expect(actions.contains(CommandCatalog.title(of: .tabMoveRight)))
        #expect(active.accessibilityPerformShowMenu())
        #expect(fixture.popper.lastMenu != nil)
        #expect(inactive.accessibilityPerformPress())
        #expect(window.activeTab === window.tabs[1])
        #expect(active.closeButton.accessibilityLabel() == "Close Tab")
    }

    @Test func increaseContrastDrawsTabBorders() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: ["IC"])
        let strip = fixture.makeStrip(window)
        let view = try #require(strip.view(for: window.tabs[0].id))
        #expect(!view.drawsBorder)
        fixture.accessibility.change { $0.increaseContrast = true }
        try await eventuallyOnMain { view.drawsBorder }
    }

    // MARK: Right to left (TAB-077)

    @Test func rightToLeftMirrorsTheStrip() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: ["L1", "L2"])
        let strip = fixture.makeStrip(window, width: 900)
        strip.userInterfaceLayoutDirection = .rightToLeft
        strip.layoutTabs(animated: false)
        let first = try #require(strip.view(for: window.tabs[0].id))
        let second = try #require(strip.view(for: window.tabs[1].id))
        #expect(first.frame.minX > second.frame.minX)
        #expect(strip.scrollView.frame.maxX <= strip.bounds.width - strip.leadingInset + 0.5)
        let lastTab = strip.convert(second.frame, from: strip.container)
        #expect(strip.newTabButton.frame.maxX <= lastTab.minX + 0.5)
    }

    // MARK: Drops (TAB-029)

    @Test func filesDroppedOnAFolderTabMoveOnTheSameVolume() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: ["Source", "Target"])
        let file = fixture.fileSystem.addFile(fixture.home + "/Source/report.txt")
        let strip = fixture.makeStrip(window)
        let target = try #require(strip.view(for: window.tabs[1].id))
        let info = FakeDraggingInfo.files([file.url], pasteboard: fixture.testPasteboard.pasteboard)
        let operation = strip.tabViewDraggingEntered(target, info: info)
        #expect(operation == .move)
        #expect(target.isDropTarget)
        #expect(strip.suppressesToolTips)
        #expect(strip.tabViewPerformDrop(target, info: info))
        try await eventuallyOnMain { !fixture.fakes.jobs.intents.isEmpty }
        guard case .move(let sources, let destination) = fixture.fakes.jobs.intents.last else {
            Issue.record("expected a move, got \(fixture.fakes.jobs.intents)")
            return
        }
        #expect(sources.map(\.chromePath) == [file.url.chromePath])
        #expect(destination.chromePath == fixture.home + "/Target")
    }

    @Test func homeTabsRefuseDropsAndTabDragsAreNoFileDrops() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: ["F"])
        window.openTab(at: .home, activate: false)
        await fixture.settle()
        let file = fixture.fileSystem.addFile(fixture.home + "/F/a.txt")
        let strip = fixture.makeStrip(window)
        let home = try #require(strip.view(for: window.tabs[1].id))
        let info = FakeDraggingInfo.files([file.url], pasteboard: fixture.testPasteboard.pasteboard)
        #expect(strip.tabViewDraggingEntered(home, info: info) == [])
        #expect(!home.isDropTarget)
        let folder = try #require(strip.view(for: window.tabs[0].id))
        fixture.testPasteboard.pasteboard.clearContents()
        fixture.testPasteboard.pasteboard.writeObjects([TabProxyDrag.pasteboardItem(url: fixture.url("F"), tabID: window.tabs[0].id)])
        let tabDrag = FakeDraggingInfo(pasteboard: fixture.testPasteboard.pasteboard)
        #expect(strip.tabViewDraggingEntered(folder, info: tabDrag) == [])
        #expect(strip.tabViewSpringLoadingOptions(folder, info: tabDrag) == [])
    }

    @Test func tabsSpringOnHoverUnlessSpringLoadingIsOff() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: ["S1", "S2"])
        window.select(window.tabs[0])
        window.spring.system = { SystemSpringLoading(isEnabled: true, delay: 0.5) }
        let strip = fixture.makeStrip(window)
        let inactive = try #require(strip.view(for: window.tabs[1].id))
        let file = fixture.fileSystem.addFile(fixture.home + "/S1/x.txt")
        let info = FakeDraggingInfo.files([file.url], pasteboard: fixture.testPasteboard.pasteboard)
        #expect(strip.tabViewSpringLoadingOptions(inactive, info: info).contains(.enabled))
        strip.tabViewSpringLoadingActivated(inactive)
        try await eventuallyOnMain { window.activeTab === window.tabs[1] }
        try await fixture.set(.off, for: AppSettings.Keys.accessibilitySpringLoading)
        window.select(window.tabs[0])
        #expect(strip.tabViewSpringLoadingOptions(inactive, info: info) == [])
    }

    // MARK: Clicks (TAB-012)

    @Test func mouseDownActivatesTheTabBeforeMouseUp() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: ["P1", "P2"])
        window.select(window.tabs[0])
        let strip = fixture.makeStrip(window)
        let host = try #require(strip.window)
        let view = try #require(strip.view(for: window.tabs[1].id))
        let point = view.convert(NSPoint(x: 30, y: 10), to: nil)
        NSApp.postEvent(Events.mouse(.leftMouseUp, at: point, in: host), atStart: false)
        strip.tabViewMouseDown(view, event: Events.mouse(.leftMouseDown, at: point, in: host))
        #expect(window.activeTab === window.tabs[1])
        #expect(strip.dragController.session == nil)
        #expect(window.tabs.count == 2)
    }

    @Test func keyboardClosesRecomputeFrozenWidths() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: (1...10).map { "Q\($0)" })
        let strip = fixture.makeStrip(window, width: 1100)
        strip.isPointerInside = true
        strip.closeByPointer(window.tabs[1].id, closesOthers: false)
        try await eventuallyOnMain { window.tabs.count == 9 }
        strip.synchronize()
        #expect(strip.frozenTabWidth != nil)
        window.closeTab(window.tabs[0])
        strip.synchronize()
        #expect(strip.frozenTabWidth == nil)
    }
}
