import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// PANE-057, PANE-060, PANE-061, PANE-063, PANE-067, A11Y-G005, D-49: the Gallery page.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct GalleryViewControllerTests {
    /// 50 pictures across September, August and July 2026 (20, 20, 10).
    private func fiftyPictures(_ fixture: BrowserFixture) -> [FileItem] {
        var items: [FileItem] = []
        for index in 0..<50 {
            let month = index < 20 ? 9 : (index < 40 ? 8 : 7)
            let day = 1 + index % 20
            let portrait = index % 3 == 0
            items.append(fixture.picture(String(format: "IMG_%04d.jpg", index), taken: BrowserFixture.date(2026, month, day),
                                         width: portrait ? 3_000 : 4_000, height: portrait ? 4_000 : 3_000))
        }
        return items
    }

    private func openGallery(_ fixture: BrowserFixture, items: [FileItem], size: NSSize = NSSize(width: 900, height: 600)) async throws -> GalleryViewController {
        fixture.serve(.gallery, items: items)
        try await fixture.open(location: .gallery, size: size)
        try await eventuallyOnMain("the gallery shows the items") { fixture.gallery?.items.count == items.count }
        await fixture.settle()
        return try #require(fixture.gallery)
    }

    @Test func picturesAreGroupedByMonthNewestFirstWithoutNames() async throws {
        try await LocalizationOverride.$language.withValue("en") {
            let fixture = try await BrowserFixture.make()
            let gallery = try await openGallery(fixture, items: fiftyPictures(fixture))
            #expect(fixture.controller?.layoutFamily == .gallery)
            #expect(gallery.timeline.sections.map(\.title) == ["September 2026", "August 2026", "July 2026"])
            #expect(gallery.headerViews.count == 3)
            #expect(gallery.headerViews["2026-09"]?.title == "September 2026")
            // Newest first inside a month too.
            #expect(gallery.items.first?.name == "IMG_0019.jpg")
            // Thumbnails only: the item views have no text.
            let view = try #require(gallery.itemViews.values.first)
            #expect(!view.subviews.contains { $0 is NSTextField })
            // Every thumbnail lies inside the grid's width.
            for frame in gallery.pageLayout.frames { #expect(frame.minX >= 0 && frame.maxX <= gallery.documentView.bounds.width + 0.5) }
        }
    }

    @Test func monthTitlesAreLocalized() async throws {
        try await LocalizationOverride.$language.withValue("de") {
            let fixture = try await BrowserFixture.make()
            let gallery = try await openGallery(fixture, items: [fixture.picture("a.jpg", taken: BrowserFixture.date(2025, 3, 2))])
            #expect(gallery.timeline.sections.first?.title == "März 2025")
        }
    }

    @Test func homeAndEndSelectTheNewestAndOldestPicture() async throws {
        let fixture = try await BrowserFixture.make()
        let gallery = try await openGallery(fixture, items: fiftyPictures(fixture))
        fixture.hostWindow?.makeFirstResponder(gallery.documentView)
        fixture.press(GridKey.end, in: gallery.documentView)
        #expect(fixture.selectedNames == ["IMG_0040.jpg"])
        fixture.press(GridKey.home, in: gallery.documentView)
        #expect(fixture.selectedNames == ["IMG_0019.jpg"])
        // → moves in timeline order.
        fixture.press(GridKey.right, in: gallery.documentView)
        #expect(fixture.selectedNames == ["IMG_0018.jpg"])
        #expect(gallery.showsKeyboardFocus)
    }

    @Test func shiftRangesFollowTheTimeline() async throws {
        let fixture = try await BrowserFixture.make()
        let gallery = try await openGallery(fixture, items: fiftyPictures(fixture))
        let first = try #require(gallery.pageLayout.frames.first)
        let third = gallery.pageLayout.frames[2]
        fixture.click(at: NSPoint(x: first.midX, y: first.midY), in: gallery.documentView)
        fixture.click(at: NSPoint(x: third.midX, y: third.midY), in: gallery.documentView, modifiers: .shift)
        #expect(Set(fixture.tab.selection.selectedIDs) == Set(gallery.items.prefix(3).map(\.id)))
        #expect(gallery.itemViews[gallery.items[1].id]?.showsSelection == true)
    }

    @Test func doubleClickOpensThePicture() async throws {
        let fixture = try await BrowserFixture.make()
        let gallery = try await openGallery(fixture, items: fiftyPictures(fixture))
        let frame = try #require(gallery.pageLayout.frames.first)
        let opened = fixture.context.selection.openCount
        fixture.click(at: NSPoint(x: frame.midX, y: frame.midY), in: gallery.documentView, clickCount: 2)
        #expect(fixture.context.selection.openCount == opened + 1)
    }

    @Test func theTooltipShowsNameDateAndDimensions() async throws {
        try await LocalizationOverride.$language.withValue("en") {
            let fixture = try await BrowserFixture.make()
            let gallery = try await openGallery(fixture, items: [fixture.picture("IMG_4211.jpg", taken: BrowserFixture.date(2026, 3, 3, hour: 10))])
            let tip = try #require(gallery.toolTip(forItemAt: 0))
            #expect(tip.hasPrefix("IMG_4211.jpg · "))
            #expect(tip.hasSuffix(" · 4000 × 3000"))
            #expect(tip.contains("2026"))
        }
    }

    @Test func itemsSpeakPhotoNameDateAndDimensions() async throws {
        try await LocalizationOverride.$language.withValue("de") {
            let fixture = try await BrowserFixture.make()
            let gallery = try await openGallery(fixture, items: [fixture.picture("IMG_4211.HEIC", taken: BrowserFixture.date(2026, 3, 3, hour: 10))])
            let label = gallery.accessibilityLabel(of: gallery.items[0])
            #expect(label.hasPrefix("Foto, IMG_4211.HEIC, aufgenommen am 3. März 2026 um 10:00"))
            #expect(label.hasSuffix("4000 × 3000"))
            let element = try #require(gallery.accessibility.element(for: gallery.items[0].id))
            #expect(element.accessibilityLabel() == label)
            #expect(element.accessibilityRole() == .cell)
        }
    }

    @Test func theGridIsACollectionListOfMonthLists() async throws {
        let fixture = try await BrowserFixture.make()
        let gallery = try await openGallery(fixture, items: fiftyPictures(fixture))
        let view = gallery.documentView
        #expect(view.accessibilityRole() == .list)
        #expect(view.accessibilitySubrole() == GridAccessibilityNames.collectionList)
        let sections = try #require(view.accessibilityChildren() as? [GallerySectionElement])
        #expect(sections.count == 3)
        #expect(sections[0].accessibilitySubrole() == GridAccessibilityNames.sectionList)
        let children = try #require(sections[0].accessibilityChildren())
        #expect(children.first is GalleryHeaderView)
        #expect(children.count == 21)
        let second = try #require(children[2] as? GalleryItemElement)
        #expect(second.accessibilityIndex() == 1)
        #expect(second.accessibilityRowIndexRange().location == 0)
        // Headings for the rotor, in reading order.
        #expect(gallery.accessibilityHeadings.map(\.id) == ["gallery.2026-09", "gallery.2026-08", "gallery.2026-07"])
        #expect(gallery.accessibilityHeadings.last?.resolve() is GalleryHeaderView)
    }

    @Test func videosShowThePlayBadge() async throws {
        let fixture = try await BrowserFixture.make()
        let items = [fixture.picture("clip.mov", taken: BrowserFixture.date(2026, 9, 1), width: 1_920, height: 1_080, video: true),
                     fixture.picture("still.jpg", taken: BrowserFixture.date(2026, 9, 2))]
        let gallery = try await openGallery(fixture, items: items)
        let clip = try #require(gallery.items.first { $0.name == "clip.mov" })
        let still = try #require(gallery.items.first { $0.name == "still.jpg" })
        #expect(gallery.itemViews[clip.id]?.showsPlayBadge == true)
        #expect(gallery.itemViews[still.id]?.showsPlayBadge == false)
        #expect(LocalizationOverride.$language.withValue("en") { gallery.accessibilityLabel(of: clip) }.hasPrefix("Video, clip.mov"))
    }

    @Test func videosPlayMutedOnHoverOnlyWhenAskedAndMotionIsAllowed() async throws {
        let fixture = try await BrowserFixture.make(settings: ["navigation.gallery.playVideosOnHover": .bool(true)])
        let items = [fixture.picture("clip.mov", taken: BrowserFixture.date(2026, 9, 1), width: 1_920, height: 1_080, video: true),
                     fixture.picture("still.jpg", taken: BrowserFixture.date(2026, 9, 2))]
        let gallery = try await openGallery(fixture, items: items)
        let clip = try #require(gallery.items.firstIndex { $0.name == "clip.mov" })
        let still = try #require(gallery.items.firstIndex { $0.name == "still.jpg" })
        let clipFrame = gallery.pageLayout.frames[clip]
        gallery.pointerMoved(to: NSPoint(x: clipFrame.midX, y: clipFrame.midY), modifiers: [])
        #expect(gallery.previewItem == gallery.items[clip].id)
        #expect(gallery.itemViews[gallery.items[clip].id]?.isPlayingPreview == true)
        let stillFrame = gallery.pageLayout.frames[still]
        gallery.pointerMoved(to: NSPoint(x: stillFrame.midX, y: stillFrame.midY), modifiers: [])
        #expect(gallery.previewItem == nil)
        #expect(gallery.itemViews[gallery.items[clip].id]?.isPlayingPreview == false)
        // Reduce Motion turns the previews off.
        fixture.accessibilitySource.change { $0.reduceMotion = true }
        gallery.pointerMoved(to: NSPoint(x: clipFrame.midX, y: clipFrame.midY), modifiers: [])
        #expect(gallery.previewItem == nil)
    }

    @Test func selectionAndKeyboardFocusAreDrawn() async throws {
        let fixture = try await BrowserFixture.make()
        let gallery = try await openGallery(fixture, items: fiftyPictures(fixture))
        fixture.hostWindow?.makeFirstResponder(gallery.documentView)
        fixture.press(GridKey.right, in: gallery.documentView)
        let focused = try #require(fixture.tab.selection.focusedID)
        let view = try #require(gallery.itemViews[focused])
        #expect(view.showsSelection)
        #expect(view.showsFocus)
        // With check boxes on, the selected thumbnail shows its box.
        try await fixture.set(true, for: AppSettings.Keys.viewItemCheckBoxes)
        gallery.refreshStates()
        #expect(view.checkBoxFrame != nil)
        let box = try #require(view.checkBoxFrame)
        let point = gallery.documentView.convert(NSPoint(x: box.midX, y: box.midY), from: view)
        #expect(gallery.hit(at: point) == .item(focused, .checkBox))
    }

    @Test func zoomChangesTheRowHeightWithinItsRange() async throws {
        let fixture = try await BrowserFixture.make()
        let gallery = try await openGallery(fixture, items: fiftyPictures(fixture))
        let controller = try #require(fixture.controller)
        #expect(gallery.rowHeight == 180)
        #expect(controller.canZoom(.zoomIn))
        #expect(!controller.canZoom(.actualSize))
        controller.zoom(.zoomIn)
        #expect(gallery.rowHeight == 225)
        #expect(gallery.pageLayout.metrics.rowHeight == 225)
        try await eventuallyOnMain("the size persists") { fixture.app.gallery.thumbnailSize == 225 }
        controller.setIconSize(400)
        #expect(gallery.rowHeight == 400)
        #expect(!controller.canZoom(.zoomIn))
        #expect(controller.iconSize == 400)
        controller.setIconSize(10)
        #expect(gallery.rowHeight == 80)
        #expect(!controller.canZoom(.zoomOut))
        controller.zoom(.actualSize)
        #expect(gallery.rowHeight == 180)
        // The bar's slider follows.
        #expect(gallery.bar.slider.doubleValue == 180)
    }

    @Test func theSliderOfTheBarSetsTheSize() async throws {
        let fixture = try await BrowserFixture.make()
        let gallery = try await openGallery(fixture, items: fiftyPictures(fixture))
        gallery.bar.slider.doubleValue = 250
        gallery.bar.slider.sendAction(gallery.bar.slider.action, to: gallery.bar.slider.target)
        #expect(gallery.rowHeight == 250)
        try await eventuallyOnMain { fixture.app.gallery.thumbnailSize == 250 }
    }

    @Test func aStoredSizeIsShownWhenTheGalleryOpens() async throws {
        let fixture = try await BrowserFixture.make(settings: ["ui.gallery.thumbnailSize": .double(300)])
        let gallery = try await openGallery(fixture, items: fiftyPictures(fixture))
        #expect(gallery.rowHeight == 300)
    }

    @Test func theScrubberShowsMarksAndScrollsToAMonth() async throws {
        try await LocalizationOverride.$language.withValue("en") {
            let fixture = try await BrowserFixture.make()
            let gallery = try await openGallery(fixture, items: fiftyPictures(fixture), size: NSSize(width: 700, height: 400))
            #expect(gallery.showsScrubber)
            #expect(!gallery.scrubber.isHidden)
            #expect(gallery.scrubber.marks.map(\.sectionID) == ["2026-09", "2026-08", "2026-07"])
            #expect(gallery.scrubber.marks.first?.isYear == true)
            #expect(gallery.scrubber.marks.last?.isYear == false)
            gallery.scroll(toSection: "2026-08")
            await fixture.settle()
            let august = gallery.pageLayout.sections[1].frame.minY
            let top = gallery.documentView.visibleRect.minY
            #expect(abs(top - min(august, gallery.documentView.bounds.height - gallery.documentView.visibleRect.height)) < 1)
            #expect(gallery.scrubber.accessibilityRole() == .slider)
            #expect(gallery.scrubber.accessibilityValue() as? String == "August 2026")
            // VoiceOver increment moves one month on.
            #expect(gallery.scrubber.accessibilityPerformIncrement())
            #expect(gallery.scrubber.accessibilityValue() as? String == "July 2026")
        }
    }

    /// PANE-060 with *Show scroll bars: Always* (or a mouse attached): the scrubber replaces the
    /// legacy vertical scroller, so showing it widens the clip view. A scrubber decision taken
    /// at the current clip width flipped with every tile, and the clip view's frame
    /// notification re-entered the layout until the main thread's stack ran out. At every
    /// window size and with either scroller style the layout settles in one consistent state.
    @Test(arguments: [NSScroller.Style.legacy, .overlay])
    func theScrubberAndScrollerSettleAtEveryWindowSize(style: NSScroller.Style) async throws {
        let fixture = try await BrowserFixture.make()
        let items = (0..<12).map { fixture.picture("IMG_\($0).jpg", taken: BrowserFixture.date(2026, 9, 1 + $0)) }
        let gallery = try await openGallery(fixture, items: items)
        let window = try #require(fixture.hostWindow)
        let scroll = gallery.scrollView
        let clip = scroll.contentView
        scroll.scrollerStyle = style
        var failures: [String] = []
        for width in [700, 800, 900] as [CGFloat] {
            for height in stride(from: 300 as CGFloat, through: 800, by: 3) {
                window.setContentSize(NSSize(width: width, height: height))
                fixture.controller?.view.layoutSubtreeIfNeeded()
                // A new timeline lays out with force (the path of attaching the Gallery).
                gallery.layoutPage(force: true)
                let size = "\(Int(width))×\(Int(height))"
                let chrome = gallery.gridChrome
                if scroll.hasVerticalScroller != (chrome == .scroller) { failures.append("\(size): \(chrome) with the scroller \(scroll.hasVerticalScroller)") }
                if abs(gallery.pageLayout.width - clip.bounds.width) > 0.5 { failures.append("\(size): laid out for \(gallery.pageLayout.width), clip \(clip.bounds.width)") }
                if abs(gallery.documentView.frame.width - clip.bounds.width) > 0.5 { failures.append("\(size): grid \(gallery.documentView.frame.width), clip \(clip.bounds.width)") }
                let overflows = gallery.pageLayout.contentHeight > clip.bounds.height + 1
                if chrome == .scrubber, !overflows { failures.append("\(size): scrubber for content that fits") }
                if chrome == .none, overflows { failures.append("\(size): no scroller for content that overflows") }
            }
        }
        #expect(failures.isEmpty, "\(failures.prefix(5))")
        #expect(gallery.layoutPassLimitHits == 0)
    }

    @Test func draggingTheScrubberScrollsToTheMonthUnderThePointer() async throws {
        let fixture = try await BrowserFixture.make()
        let gallery = try await openGallery(fixture, items: fiftyPictures(fixture), size: NSSize(width: 700, height: 400))
        let scrubber = gallery.scrubber
        let y = scrubber.y(ofFraction: gallery.pageLayout.fraction(ofSection: 2) + 0.01)
        scrubber.scrub(toY: y)
        await fixture.settle()
        #expect(gallery.pageLayout.section(atY: gallery.documentView.visibleRect.minY + 1) != 0)
        #expect(scrubber.bubbleTitle != nil)
    }

    @Test func theHeaderOfTheTopMonthStaysPinned() async throws {
        let fixture = try await BrowserFixture.make()
        let gallery = try await openGallery(fixture, items: fiftyPictures(fixture), size: NSSize(width: 700, height: 400))
        #expect(gallery.pinnedSectionID == nil)
        let firstRow = gallery.pageLayout.allRows[1]
        gallery.scroll(to: NSPoint(x: 0, y: firstRow.minY))
        await fixture.settle()
        #expect(gallery.pinnedSectionID == "2026-09")
        let header = try #require(gallery.headerViews["2026-09"])
        #expect(abs(header.frame.minY - gallery.documentView.visibleRect.minY) < 1)
    }

    @Test func theScrollPositionSurvivesAReload() async throws {
        let fixture = try await BrowserFixture.make()
        let gallery = try await openGallery(fixture, items: fiftyPictures(fixture), size: NSSize(width: 700, height: 400))
        gallery.scroll(toSection: "2026-08")
        await fixture.settle()
        let anchor = try #require(gallery.scrollAnchor)
        gallery.scroll(to: .zero)
        gallery.restoreScroll(anchor)
        #expect(gallery.scrollAnchor?.itemID == anchor.itemID)
    }

    @Test func theSortOrderRegroupsTheTimeline() async throws {
        let fixture = try await BrowserFixture.make()
        let gallery = try await openGallery(fixture, items: fiftyPictures(fixture))
        try await fixture.set(AppSettings.GallerySort.dateTakenOldest, for: AppSettings.Keys.uiGallerySort)
        try await eventuallyOnMain { gallery.timeline.sections.first?.id == "2026-07" }
        try await fixture.set(AppSettings.GallerySort.name, for: AppSettings.Keys.uiGallerySort)
        try await eventuallyOnMain { gallery.timeline.sections.count == 1 }
        #expect(gallery.headerViews.isEmpty)
        #expect(gallery.items.first?.name == "IMG_0000.jpg")
    }

    @Test func theCollectionPullDownNarrowsTheGrid() async throws {
        try await LocalizationOverride.$language.withValue("en") {
            let fixture = try await BrowserFixture.make()
            var items = [fixture.picture("desk.jpg", in: "Desktop", taken: BrowserFixture.date(2026, 9, 1))]
            items.append(fixture.picture("pic.jpg", in: "Pictures", taken: BrowserFixture.date(2026, 9, 2)))
            let gallery = try await openGallery(fixture, items: items)
            let menu = try #require(gallery.bar.collectionButton.menu)
            let titles = menu.items.map(\.title)
            // The bar is configured when the Gallery attaches (in this test's language) and again
            // by an observation turn when the collection's folders arrive (in the process
            // language), whichever came last.
            func normalized(_ text: String?) -> String? { text?.replacingOccurrences(of: "\u{00A0}", with: " ") }
            let candidates = [nil, "en"].map { language in
                LocalizationOverride.$language.withValue(language) { (GalleryModel.allCollectionsTitle, GalleryModel.manageCollectionTitle) }
            }
            #expect(candidates.contains { $0.0 == titles.first && normalized($0.1) == normalized(titles.last) }, "\(titles)")
            #expect(titles.contains("Desktop"))
            #expect(titles.contains("Pictures"))
            #expect(GalleryModel.allCollectionsTitle == "All Collections")
            let desktop = try #require(fixture.app.gallery.collection.first { $0.name == "Desktop" })
            gallery.bar.onChooseCollection?(desktop)
            try await eventuallyOnMain { gallery.items.map(\.name) == ["desk.jpg"] }
            #expect(fixture.tab.galleryCollectionFilter != nil)
            #expect(gallery.bar.collectionButton.menu?.items.first?.title == "Desktop")
            gallery.bar.onChooseCollection?(nil)
            try await eventuallyOnMain { gallery.items.count == 2 }
        }
    }

    /// A11Y-G130, A11Y-G066: the bar's pull-down and slider have hit targets of at least 20 pt
    /// and names; the slider is a slider for VoiceOver also while macOS hosts its drawing.
    @Test func theBarsControlsAreLargeEnoughAndNamed() async throws {
        let fixture = try await BrowserFixture.make()
        let gallery = try await openGallery(fixture, items: fiftyPictures(fixture))
        let bar = gallery.bar
        bar.layoutSubtreeIfNeeded()
        for control in [bar.collectionButton, bar.slider] as [NSControl] {
            #expect(control.frame.height >= Metrics.minimumHitTarget, "\(control.frame)")
            #expect(control.frame.minY >= 0 && control.frame.maxY <= bar.bounds.height, "inside the bar")
        }
        #expect(bar.preferredHeight >= GalleryBarView.controlHeight + 8)
        #expect(bar.slider.accessibilityRole() == .slider)
        LocalizationOverride.$language.withValue("en") {
            #expect(bar.slider.accessibilityLabel() == "Thumbnail size")
            #expect(loc("gallery.bar.collection") == "Collection")
        }
        LocalizationOverride.$language.withValue("de") {
            #expect(bar.slider.accessibilityLabel() == "Miniaturgröße")
            #expect(loc("gallery.bar.collection") == "Sammlung")
        }
        // Label in name (A11Y-G060): VoiceOver and Voice Control use the shown title.
        let shownTitle = try #require(bar.collectionButton.menu?.items.first?.title)
        #expect(bar.collectionButton.accessibilityLabel() == shownTitle)
        #expect(bar.collectionButton.accessibilityHelp()?.isEmpty == false)
        #expect(bar.accessibilityChildren()?.count == 2)
        // In a normal window the whole title fits.
        #expect(!bar.isCollectionTitleTruncated)
        #expect(bar.collectionButton.frame.width >= bar.collectionButtonNeededWidth)
        #expect(bar.collectionButton.toolTip == nil)
    }

    /// A11Y-G130: the accessibility tree below the Gallery bar has no unnamed element in English
    /// and German; the size slider is one named slider (its cell is not a second, unnamed
    /// slider below it) with its value, range and increment.
    @Test func theBarsAccessibilityTreeHasNoUnnamedElement() async throws {
        let fixture = try await BrowserFixture.make()
        let gallery = try await openGallery(fixture, items: fiftyPictures(fixture))
        let bar = gallery.bar
        bar.layoutSubtreeIfNeeded()
        /// Every element below `element` with its role and label (depth first).
        func walk(_ element: Any, path: String, into found: inout [(path: String, role: NSAccessibility.Role?, label: String?)]) {
            guard let node = element as? (any NSObject & NSAccessibilityProtocol), found.count < 200 else { return }
            let role = node.accessibilityRole()
            let label = node.accessibilityLabel() ?? node.accessibilityTitle()
            let here = path + " > " + (role?.rawValue ?? "?") + " “" + (label ?? "") + "”"
            // Elements VoiceOver reaches; ignored containers pass their children on.
            if node.isAccessibilityElement() { found.append((here, role, label)) }
            for child in node.accessibilityChildren() ?? [] { walk(child, path: here, into: &found) }
        }
        for language in ["en", "de"] {
            var found: [(path: String, role: NSAccessibility.Role?, label: String?)] = []
            LocalizationOverride.$language.withValue(language) {
                for child in bar.accessibilityChildren() ?? [] { walk(child, path: "AXToolbar", into: &found) }
            }
            #expect(!found.isEmpty)
            let unnamed = found.filter { ($0.label ?? "").isEmpty }
            #expect(unnamed.isEmpty, "unnamed elements in \(language): \(unnamed.map(\.path))")
            #expect(found.filter { $0.role == .slider }.count == 1, "one slider in \(language): \(found.map(\.path))")
        }
        let slider = bar.slider
        #expect(slider.isAccessibilityElement())
        #expect(slider.accessibilityChildren()?.isEmpty ?? true)
        #expect((slider.accessibilityValue() as? NSNumber)?.doubleValue == slider.doubleValue)
        #expect((slider.accessibilityMinValue() as? NSNumber)?.doubleValue == GalleryModel.thumbnailSizes.lowerBound)
        #expect((slider.accessibilityMaxValue() as? NSNumber)?.doubleValue == GalleryModel.thumbnailSizes.upperBound)
        #expect(slider.accessibilityValueDescription()?.isEmpty == false)
        // VoiceOver's increment moves the knob and changes the thumbnail size like a drag.
        let before = slider.doubleValue
        #expect(slider.accessibilityPerformIncrement())
        #expect(slider.doubleValue > before)
        #expect((slider.accessibilityValue() as? NSNumber)?.doubleValue == slider.doubleValue)
        try await eventuallyOnMain("the size follows") { abs(gallery.rowHeight - CGFloat(slider.doubleValue)) < 0.5 }
        #expect(slider.accessibilityPerformDecrement())
        #expect(slider.doubleValue == before)
        // The pull-down is one menu button named by the collection it shows (label in name,
        // A11Y-G060), with "Collection" as its help.
        let button = bar.collectionButton
        #expect(button.isAccessibilityElement())
        #expect(button.accessibilityRole() == .menuButton)
        #expect(button.accessibilityChildren()?.isEmpty ?? true)
        let collection = LocalizationOverride.$language.withValue(nil) { GalleryModel.allCollectionsTitle }
        #expect(button.accessibilityLabel() == collection)
        #expect(button.accessibilityHelp() == LocalizationOverride.$language.withValue(nil) { loc("gallery.bar.collection") })
        #expect(button.accessibilityValue() == nil)
    }

    /// The German „Alle Sammlungen“ is never cut off silently: the pull-down is as wide as the
    /// cell needs, and where the bar is too narrow its tooltip shows the whole title.
    @Test func aCutCollectionTitleShowsItsTooltip() {
        let bar = GalleryBarView(frame: NSRect(x: 0, y: 0, width: 700, height: 32))
        LocalizationOverride.$language.withValue("de") {
            bar.configure(folders: [], selected: nil, size: 180, typography: Typography(), palette: Theme.Palette())
        }
        let title = LocalizationOverride.$language.withValue("de") { GalleryModel.allCollectionsTitle }
        #expect(title == "Alle Sammlungen")
        bar.layoutSubtreeIfNeeded()
        #expect(!bar.isCollectionTitleTruncated)
        #expect(bar.collectionButton.frame.width >= bar.collectionButtonNeededWidth)
        #expect(bar.collectionButton.frame.maxX < bar.slider.frame.minX, "the pull-down never covers the slider")

        bar.setFrameSize(NSSize(width: 170, height: 32))
        bar.layoutSubtreeIfNeeded()
        #expect(bar.isCollectionTitleTruncated)
        #expect(bar.collectionButton.toolTip == title)
        #expect(bar.collectionButton.frame.maxX < bar.slider.frame.minX)
    }

    @Test func manageCollectionRunsTheCommand() async throws {
        let fixture = try await BrowserFixture.make()
        let recorder = fixture.record([.viewManageCollection])
        let gallery = try await openGallery(fixture, items: fiftyPictures(fixture))
        gallery.bar.onManageCollection?()
        try await eventuallyOnMain { recorder.commands == [.viewManageCollection] }
        #expect(recorder.performed.first?.1.surface == .pane)
    }

    @Test func anEmptyGalleryOffersManageCollection() async throws {
        // The state is resolved either while the tab opens or on a later observation turn, so a
        // task-local language would reach it only sometimes: the view is built in the process
        // language and the English wording is checked on its own.
        let fixture = try await BrowserFixture.make()
        fixture.serve(.gallery, items: [])
        let controller = try await fixture.open(location: .gallery)
        try await eventuallyOnMain { !controller.contentState.showsItems }
        let expected = BrowserContentState.pageEmptyState(for: .gallery)
        #expect(controller.stateView.state == expected)
        #expect(controller.stateView.state.actions == [.command(.viewManageCollection)])
        LocalizationOverride.$language.withValue("en") {
            #expect(BrowserContentState.pageEmptyState(for: .gallery)?.content.title == "No photos or videos in your collection")
        }
        // The overlay starts below the Gallery's bar.
        #expect(controller.stateView.topInset == fixture.gallery?.bar.preferredHeight)
    }

    @Test func theLayoutCommandsDoNotReplaceTheGallery() async throws {
        let fixture = try await BrowserFixture.make()
        _ = try await openGallery(fixture, items: fiftyPictures(fixture))
        fixture.tab.updateView { $0.setLayout(.details) }
        await fixture.settle()
        #expect(fixture.controller?.layoutFamily == .gallery)
    }
}
