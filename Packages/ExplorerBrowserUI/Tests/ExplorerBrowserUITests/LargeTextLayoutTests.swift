import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// A11Y-G083 (and A11Y-G081 for live changes): at the largest text size in German the content
/// area's bars, headers, column titles, problem states, the disconnected drive's Trash list and
/// the rename balloon keep every text and button whole — the 225 % render of the search results
/// showed the non-indexed notice squeezed to „Su c…“ under a button cut at its start, push
/// buttons shorter than their titles and the Size column title cut to „Größ“.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct LargeTextLayoutTests {
    // MARK: Helpers

    /// The non-indexed search notice of SRCH-022 in a language.
    private func searchNotice(_ language: String) -> InfoBarContent {
        LocalizationOverride.$language.withValue(language) {
            InfoBarContent(id: "search.nonIndexed", style: .notice, symbolName: "tortoise", text: loc("search.notice.nonIndexed \("~/Documents")"),
                           actions: [InfoBarAction(title: loc("search.notice.spotlightSettings")) {}, InfoBarAction(title: loc("search.notice.turnOnIndexing")) {},
                                     InfoBarAction(title: loc("search.notice.dontShowAgain")) {}])
        }
    }

    private func bar(_ content: InfoBarContent, scale: Double, width: CGFloat) -> InfoBarView {
        let bar = InfoBarView(content: content)
        bar.typography = Typography(scale: scale)
        bar.frame = NSRect(x: 0, y: 0, width: width, height: bar.preferredHeight(forWidth: width))
        bar.layoutSubtreeIfNeeded()
        return bar
    }

    /// Nothing of the bar is cut, squeezed or covered: the text shows whole (or ends with "…"
    /// only where it may), every button holds its title inside the bar, nothing overlaps.
    private func expectNothingCut(_ bar: InfoBarView, sourceLocation: SourceLocation = #_sourceLocation) {
        let bounds = bar.bounds
        let text = bar.textLabel.frame
        let font = bar.textLabel.font ?? bar.typography.font(.body)
        #expect(InfoBarView.wrappedHeight(of: bar.content.text, font: font, width: text.width) <= text.height + 0.5,
                "the text shows whole: \(text)", sourceLocation: sourceLocation)
        #expect(text.minX >= 0 && text.maxX <= bounds.maxX + 0.5 && text.maxY <= bounds.maxY + 0.5, "text \(text) in \(bounds)", sourceLocation: sourceLocation)
        var parts: [(String, NSRect)] = [("text", text)]
        if bar.content.symbolName != nil { parts.append(("symbol", bar.subviews.compactMap { $0 as? NSImageView }.first?.frame ?? .zero)) }
        for button in bar.buttons {
            let frame = button.frame
            #expect(frame.minX >= -0.5 && frame.maxX <= bounds.maxX + 0.5 && frame.minY >= -0.5 && frame.maxY <= bounds.maxY + 0.5,
                    "\(button.title) \(frame) lies in the bar \(bounds)", sourceLocation: sourceLocation)
            #expect(!ButtonTextFitting.clipsTitle(button), "\(button.title) holds its title", sourceLocation: sourceLocation)
            #expect(frame.width >= min(ceil(button.intrinsicContentSize.width), bounds.width - bar.textLabel.frame.minX - InfoBarView.horizontalPadding) - 0.5,
                    "\(button.title) is not squeezed", sourceLocation: sourceLocation)
            parts.append((button.title, frame))
        }
        if let close = bar.closeButton { parts.append(("close", close.frame)) }
        for (index, part) in parts.enumerated() {
            for other in parts[(index + 1)...] {
                #expect(!part.1.intersects(other.1), "\(part.0) \(part.1) and \(other.0) \(other.1) overlap", sourceLocation: sourceLocation)
            }
        }
        #expect(bar.frame.height == bar.preferredHeight(forWidth: bounds.width), sourceLocation: sourceLocation)
    }

    // MARK: Info bars

    @Test func theSearchNoticeMovesItsButtonsBelowItsTextAtTheLargestTextSizeInGerman() {
        let bar = bar(searchNotice("de"), scale: 2.25, width: 960)
        #expect(bar.isStacked)
        expectNothingCut(bar)
        // The text has the bar's width (not 40 pt) and the buttons start below it, at its edge.
        #expect(bar.textLabel.frame.width > 800)
        let below = bar.textLabel.frame.maxY
        #expect(bar.buttons.allSatisfy { $0.frame.minY >= below })
        #expect(bar.buttons.allSatisfy { $0.frame.minX >= bar.textLabel.frame.minX - 0.5 })
        // The symbol grows with the text.
        #expect(bar.symbolPointSize > 14)
    }

    @Test func atTheDefaultTextSizeTheButtonsStayBesideTheText() {
        let bar = bar(searchNotice("en"), scale: 1, width: 1_200)
        #expect(!bar.isStacked)
        expectNothingCut(bar)
        for button in bar.buttons {
            #expect(button.frame.minX > bar.textLabel.frame.maxX, "\(button.title) is beside the text")
            #expect(abs(button.frame.midY - bar.bounds.midY) <= 1, "\(button.title) is centred in the one-row bar")
            #expect(button.controlSize == InfoBarView.buttonDesignSize && button.bezelStyle == .push)
        }
        #expect(bar.frame.height < 40)
    }

    @Test func inANarrowBarTheButtonsWrapIntoRows() {
        let bar = bar(searchNotice("de"), scale: 1, width: 420)
        #expect(bar.isStacked)
        expectNothingCut(bar)
        let rows = Set(bar.buttons.map { $0.frame.minY.rounded() })
        #expect(rows.count >= 2, "the three buttons need more than one row in 420 pt: \(bar.buttons.map(\.frame))")
    }

    @Test func aDismissibleBannerKeepsItsCloseButtonClearOfTheTextAndButtons() {
        let content = LocalizationOverride.$language.withValue("de") {
            InfoBarContent(id: "network.localNetwork", style: .warning, symbolName: "wifi.exclamationmark", text: loc("search.notice.nonIndexed \("~/Documents")"),
                           actions: [InfoBarAction(title: loc("search.notice.spotlightSettings")) {}], isDismissible: true)
        }
        for (scale, width) in [(1.0, 1_000.0), (2.25, 700.0)] {
            let bar = bar(content, scale: scale, width: width)
            #expect(bar.closeButton != nil)
            expectNothingCut(bar)
        }
    }

    @Test func aRefreshedBarKeepsItsButtonsAndTheirFocus() throws {
        let bar = bar(searchNotice("en"), scale: 1, width: 1_000)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1_000, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(bar)
        let buttons = bar.buttons.map(ObjectIdentifier.init)
        let first = try #require(bar.buttons.first)
        #expect(window.makeFirstResponder(first))
        var pressed = 0
        var refreshed = searchNotice("en")
        refreshed.actions[0] = InfoBarAction(title: refreshed.actions[0].title) { pressed += 1 }
        bar.apply(refreshed)
        #expect(bar.buttons.map(ObjectIdentifier.init) == buttons, "the same buttons")
        #expect(window.firstResponder === first)
        first.performClick(nil)
        #expect(pressed == 1, "the refreshed action runs")
        // Another number of actions rebuilds them.
        refreshed.actions.removeLast()
        bar.apply(refreshed)
        #expect(bar.buttons.count == 2)
        window.close()
    }

    /// The whole content area at 225 %: the notice of a settled search in the browser view.
    @Test func theNoticeOfASettledSearchFitsTheContentAreaAtTheLargestTextSize() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.environment.textScale.customFactor = 2.25
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents", size: NSSize(width: 960, height: 600))
        await fixture.tab.search.search("invoice", commit: true)
        try await eventuallyOnMain { fixture.fakes.search.openStreamCount > 0 }
        fixture.fakes.search.send(.finished(.init(nonIndexedRoots: [URL(filePath: fixture.home + "/Documents", directoryHint: .isDirectory)])))
        let controller = try #require(fixture.controller)
        try await eventuallyOnMain("the notice appears") { controller.pageBars.views["search.nonIndexed"] is InfoBarView }
        let notice = try #require(controller.pageBars.views["search.nonIndexed"] as? InfoBarView)
        #expect(notice.typography.scale == 2.25)
        controller.view.layoutSubtreeIfNeeded()
        notice.layoutSubtreeIfNeeded()
        #expect(notice.frame.width == controller.view.bounds.width)
        expectNothingCut(notice)
        // The items start below the taller bar.
        let container = try #require(controller.view as? BrowserContainerView)
        #expect(container.itemArea.minY >= notice.frame.maxY - 0.5)
        fixture.environment.textScale.customFactor = nil
    }

    // MARK: Page headers

    private func computerHeader(_ language: String) -> PageHeaderContent {
        LocalizationOverride.$language.withValue(language) {
            PageHeaderContent(id: "network.host.mini", symbolName: "macmini", title: "Alex’s Mac mini", subtitle: loc("search.notice.dontShowAgain"),
                              actions: [InfoBarAction(title: CommandCatalog.title(of: .networkShareScreen)) {},
                                        InfoBarAction(title: CommandCatalog.title(of: .networkRemoteDesktop)) {},
                                        InfoBarAction(title: loc("search.notice.spotlightSettings")) {}])
        }
    }

    private func expectNothingCut(_ header: PageHeaderView, sourceLocation: SourceLocation = #_sourceLocation) {
        let bounds = header.bounds
        let title = header.arrangement(forWidth: bounds.width, height: bounds.height).title
        var parts: [(String, NSRect)] = [("title", title), ("symbol", header.arrangement(forWidth: bounds.width).icon)]
        for button in header.buttons {
            let frame = button.frame
            #expect(frame.minX >= -0.5 && frame.maxX <= bounds.maxX + 0.5 && frame.minY >= -0.5 && frame.maxY <= bounds.maxY + 0.5,
                    "\(button.title) \(frame) lies in the header \(bounds)", sourceLocation: sourceLocation)
            #expect(!ButtonTextFitting.clipsTitle(button), "\(button.title) holds its title", sourceLocation: sourceLocation)
            parts.append((button.title, frame))
        }
        for (index, part) in parts.enumerated() {
            for other in parts[(index + 1)...] {
                #expect(!part.1.intersects(other.1), "\(part.0) \(part.1) and \(other.0) \(other.1) overlap", sourceLocation: sourceLocation)
            }
        }
        #expect(header.frame.height == header.preferredHeight(forWidth: bounds.width), sourceLocation: sourceLocation)
    }

    @Test func aComputerHeaderMovesItsButtonsBelowTheNameWhenTheyDoNotFitBesideIt() {
        let header = PageHeaderView(content: computerHeader("de"))
        header.typography = Typography(scale: 2.25)
        header.frame = NSRect(x: 0, y: 0, width: 900, height: header.preferredHeight(forWidth: 900))
        header.layoutSubtreeIfNeeded()
        #expect(header.isStacked)
        expectNothingCut(header)
        let arrangement = header.arrangement(forWidth: 900)
        // The name is not squeezed: it has its full width.
        #expect(arrangement.title.width >= ceil(LocalizationOverride.$language.withValue("de") {
            NSAttributedString(string: "Alex’s Mac mini", attributes: [.font: NSFont.systemFont(ofSize: (Typography(scale: 2.25).pointSize(.body) * 1.15).rounded(), weight: .semibold)]).size().width
        }))
        #expect(header.buttons.allSatisfy { $0.frame.minY >= arrangement.title.maxY })
        #expect(header.frame.height > PageHeaderView.baseHeight)

        // At 100 % in a wide window the buttons stay beside the name, centred.
        let wide = PageHeaderView(content: computerHeader("en"))
        wide.frame = NSRect(x: 0, y: 0, width: 1_200, height: wide.preferredHeight(forWidth: 1_200))
        wide.layoutSubtreeIfNeeded()
        #expect(!wide.isStacked)
        expectNothingCut(wide)
        #expect(wide.frame.height == PageHeaderView.baseHeight)
        #expect(wide.buttons.allSatisfy { abs($0.frame.midY - wide.bounds.midY) <= 1 })
    }

    @Test func aRefreshedHeaderKeepsItsButtons() {
        let header = PageHeaderView(content: computerHeader("en"))
        let buttons = header.buttons.map(ObjectIdentifier.init)
        header.typography = Typography(scale: 1.5)
        header.apply(computerHeader("en"))
        #expect(header.buttons.map(ObjectIdentifier.init) == buttons)
        #expect(header.buttons.allSatisfy { $0.font?.pointSize == Typography(scale: 1.5).pointSize(.body) && !ButtonTextFitting.clipsTitle($0) })
    }

    // MARK: Details column titles

    @Test func columnTitlesEndWithAnEllipsisInsteadOfBeingCut() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.environment.textScale.customFactor = 2.25
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        for column in fixture.outline.tableColumns {
            let cell = try #require(column.headerCell as? DetailsHeaderCell)
            #expect(cell.lineBreakMode == .byTruncatingTail, "\(cell.key.rawValue)")
            #expect(!cell.wraps, "\(cell.key.rawValue) stays on one line")
            #expect(column.headerToolTip?.isEmpty == false, "the full title is the tooltip")
            let copy = try #require(cell.copy() as? DetailsHeaderCell)
            #expect(copy.lineBreakMode == .byTruncatingTail)
        }
        // Every header cell, also one made for another table (the Trash records list).
        let cell = DetailsHeaderCell(textCell: "Größe")
        #expect(cell.lineBreakMode == .byTruncatingTail && !cell.wraps)
        fixture.environment.textScale.customFactor = nil
    }

    // MARK: Problem states (live)

    @Test func aDeniedFolderPageFollowsALiveTextSizeChangeAndKeepsItsFocusedButton() async throws {
        let fixture = try await BrowserFixture.make()
        let path = fixture.root + "/Users/sam"
        fixture.fileSystem.addFolder(path)
        let folder = URL(filePath: path, directoryHint: .isDirectory)
        fixture.fileSystem.setListingError(ExplorerError(.accessDenied, url: folder), for: path)
        fixture.fileSystem.setAccessClass(.noAccess, for: path)
        let controller = try await fixture.open(location: .folder(folder))
        try await eventuallyOnMain("the placeholder shows") {
            if case .access(.noAccess, _) = controller.stateView.state { return true }
            return false
        }
        let view = try #require(controller.stateView.emptyStateView)
        let buttons = view.buttons.map(ObjectIdentifier.init)
        let first = try #require(view.buttons.first)
        let window = try #require(controller.view.window)
        #expect(window.makeFirstResponder(first))

        fixture.environment.textScale.customFactor = 2.25
        try await eventuallyOnMain("the state takes the text size") { view.typography.scale == 2.25 }
        #expect(controller.stateView.emptyStateView === view, "restyled in place")
        #expect(view.buttons.map(ObjectIdentifier.init) == buttons)
        #expect(window.firstResponder === first, "the focused button keeps the focus")
        controller.view.layoutSubtreeIfNeeded()
        controller.stateView.layoutSubtreeIfNeeded()
        for button in view.buttons {
            #expect(!ButtonTextFitting.clipsTitle(button), "\(button.title)")
            #expect(button.font?.pointSize == Typography(scale: 2.25).pointSize(.body))
        }
        for (index, button) in view.buttons.enumerated() {
            for other in view.buttons[(index + 1)...] {
                #expect(!button.frame.intersects(other.frame), "\(button.title) and \(other.title) overlap")
            }
        }
        // The state is wider at the larger text size (up to its share of the area).
        #expect(view.frame.width <= (BrowserStateView.maximumWidth * 2.25).rounded())
        #expect(view.frame.width == min(controller.stateView.bounds.width - 32, (BrowserStateView.maximumWidth * 2.25).rounded()))

        fixture.environment.textScale.customFactor = nil
        try await eventuallyOnMain("back to the system size") { view.typography.scale == 1 }
        #expect(first.controlSize == EmptyStateView.buttonDesignSize)
    }

    // MARK: Trash records and the rename balloon

    @Test func theDisconnectedDrivesTrashListGrowsWithTheTextSize() async throws {
        let fixture = try await BrowserFixture.make()
        try await fixture.open("")
        let record = TrashRecord(trashedPath: ".Trashes/501/report.pdf", trashVolumeUUID: "V", originalPath: "Users/alex/Documents/report.pdf",
                                 originalVolumeUUID: "V", dateDeleted: BrowserFixture.date(2026, 9, 1))
        let volume = DisconnectedTrashVolume(volumeUUID: "V", volumeName: "KINGSTON", records: [record])
        func content(at scale: Double?) throws -> (TrashRecordsPopover, NSView) {
            fixture.environment.textScale.customFactor = scale
            let popover = TrashRecordsPopover(volume: volume, context: fixture.context)
            return (popover, try #require(popover.contentView))
        }
        let (small, smallView) = try content(at: nil)
        let (large, largeView) = try content(at: 2.25)
        #expect(largeView.frame.width > smallView.frame.width)
        #expect(largeView.frame.height > smallView.frame.height)
        let typography = Typography(scale: 2.25)
        #expect(large.titleLabel.frame.height >= ceil(Typography.lineHeight(of: typography.font(.headline))))
        #expect(large.hintLabel.frame.height >= ceil(Typography.lineHeight(of: typography.font(.secondary))))
        #expect(!ButtonTextFitting.clipsTitle(large.restoreButton))
        #expect(!large.restoreButton.frame.intersects(large.hintLabel.frame))
        #expect(large.restoreButton.frame.maxX <= largeView.bounds.maxX && large.titleLabel.frame.maxY <= largeView.bounds.maxY)
        #expect(large.tableView.rowHeight >= ceil(Typography.lineHeight(of: typography.font(.body))))
        let header = try #require(large.tableView.tableColumns.first?.headerCell as? DetailsHeaderCell)
        #expect(header.font?.pointSize == typography.pointSize(.secondary))
        #expect((large.tableView.headerView?.frame.height ?? 0) >= DetailsViewController.headerHeight(for: typography.font(.secondary)))
        #expect(small.restoreButton.controlSize == .regular)
        fixture.environment.textScale.customFactor = nil
    }

    @Test func theRenameBalloonTakesTheAppTextSize() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.environment.textScale.customFactor = 2.25
        fixture.files(["b.txt"], in: "Documents")
        try await fixture.open("Documents")
        fixture.focusList()
        let id = fixture.rowID("b.txt")
        fixture.tab.selection.select(id)
        #expect(fixture.tab.rename.begin(item: id))
        let field = try #require(fixture.context.rename.field)
        #expect(field.balloon.typography == Typography(scale: 2.25))
        fixture.tab.rename.cancel()
        fixture.environment.textScale.customFactor = nil
    }
}
