import AppKit
import ExplorerCore
import Foundation
import Testing
@testable import ExplorerDesign

@MainActor
final class RecordingMenuPopper: ContextMenuPresenter.MenuPopping {
    struct Call {
        var menu: NSMenu
        var location: NSPoint?
        var highlightsFirstItem: Bool
        var isContextMenu: Bool
    }

    var calls: [Call] = []

    func popUpContextMenu(_ menu: NSMenu, with event: NSEvent, for view: NSView) {
        calls.append(Call(menu: menu, location: nil, highlightsFirstItem: false, isContextMenu: true))
    }

    func popUp(_ menu: NSMenu, at location: NSPoint, in view: NSView, highlightsFirstItem: Bool) {
        calls.append(Call(menu: menu, location: location, highlightsFirstItem: highlightsFirstItem, isContextMenu: false))
    }
}

/// A11Y-G045, CMD-190, CMD-191, CMD-336: presenting context menus.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct ContextMenuPresenterTests {
    func mouseEvent(flags: NSEvent.ModifierFlags, window: NSWindow) -> NSEvent? {
        NSEvent.mouseEvent(with: .rightMouseDown, location: NSPoint(x: 50, y: 50), modifierFlags: flags, timestamp: 0,
                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
    }

    @Test func keyboardMenusOpenAtTheElementWithTheFirstItemHighlighted() throws {
        let window = makeWindow()
        let view = try #require(window.contentView)
        let popper = RecordingMenuPopper()
        let presenter = ContextMenuPresenter(builder: ContextMenuBuilder(), popper: popper)
        let rect = NSRect(x: 20, y: 100, width: 80, height: 24)
        presenter.present(.init(target: ContextMenuTarget(kind: .file), commands: FakeCommandSource(),
                                invocation: .keyboard(anchorRect: rect, modifierFlags: [])), in: view)
        let call = try #require(popper.calls.first)
        #expect(!call.isContextMenu)
        #expect(call.highlightsFirstItem)
        #expect(call.location == NSPoint(x: 20, y: view.isFlipped ? 124 : 100))
    }

    @Test func theAnchorIsTheBottomLeftCornerInFlippedAndUnflippedViews() {
        final class Flipped: NSView { override var isFlipped: Bool { true } }
        let rect = NSRect(x: 5, y: 10, width: 40, height: 20)
        #expect(ContextMenuPresenter.keyboardAnchor(for: rect, in: Flipped()) == NSPoint(x: 5, y: 30))
        #expect(ContextMenuPresenter.keyboardAnchor(for: rect, in: NSView()) == NSPoint(x: 5, y: 10))
    }

    @Test func optionOrShiftOpensTheFullStyleOnce() throws {
        let window = makeWindow()
        #expect(ContextMenuPresenter.styleOverride(for: .mouse(try #require(mouseEvent(flags: .option, window: window)))) == .full)
        #expect(ContextMenuPresenter.styleOverride(for: .mouse(try #require(mouseEvent(flags: .shift, window: window)))) == .full)
        #expect(ContextMenuPresenter.styleOverride(for: .mouse(try #require(mouseEvent(flags: [], window: window)))) == nil)
        #expect(ContextMenuPresenter.styleOverride(for: .keyboard(anchorRect: .zero, modifierFlags: .option)) == .full)
        #expect(ContextMenuPresenter.styleOverride(for: .keyboard(anchorRect: .zero, modifierFlags: .shift)) == nil)
    }

    @Test func mouseMenusUseTheContextMenuAPIAndTheFullStyleWithOption() throws {
        let window = makeWindow()
        let view = try #require(window.contentView)
        let popper = RecordingMenuPopper()
        let presenter = ContextMenuPresenter(builder: ContextMenuBuilder(), popper: popper)
        let event = try #require(mouseEvent(flags: .option, window: window))
        let menu = presenter.present(.init(target: ContextMenuTarget(kind: .file), commands: FakeCommandSource(), invocation: .mouse(event)), in: view)
        #expect(popper.calls.first?.isContextMenu == true)
        #expect(!menu.items.contains { $0.identifier?.rawValue == "file.moreOptionsMenu" })
        let plain = presenter.present(.init(target: ContextMenuTarget(kind: .file), commands: FakeCommandSource(),
                                            invocation: .mouse(try #require(mouseEvent(flags: [], window: window)))), in: view)
        #expect(plain.items.contains { $0.identifier?.rawValue == "file.moreOptionsMenu" })
    }

    @Test func menusNearTheBottomEdgeOpenUpwards() {
        let screen = NSRect(x: 0, y: 0, width: 1000, height: 800)
        #expect(ContextMenuPresenter.opensUpward(anchorOnScreen: NSPoint(x: 10, y: 100), menuHeight: 400, visibleFrame: screen))
        #expect(!ContextMenuPresenter.opensUpward(anchorOnScreen: NSPoint(x: 10, y: 700), menuHeight: 400, visibleFrame: screen))
        #expect(!ContextMenuPresenter.opensUpward(anchorOnScreen: NSPoint(x: 10, y: 500), menuHeight: 400, visibleFrame: screen))
    }
}

/// OPS-025, A11Y-G045: the drop menu.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct DropMenuTests {
    @Test func itemsFollowTheWindowsOrderWithTheDefaultInBold() throws {
        let menu = LocalizationOverride.withLanguage("en") {
            DropMenu.makeMenu(defaultChoice: .move, includesExtractHere: false) { _ in }
        }
        #expect(menu.items.map(\.title) == ["Copy Here", "Move Here", "Create Alias Here", "", "Cancel"])
        #expect(menu.items[3].isSeparatorItem)
        let move = menu.items[1]
        let font = try #require(move.attributedTitle?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        #expect(font.fontDescriptor.symbolicTraits.contains(.bold))
        #expect(menu.items[0].attributedTitle == nil)
    }

    @Test func extractHereAppearsOnlyForArchives() {
        let menu = LocalizationOverride.withLanguage("de") {
            DropMenu.makeMenu(defaultChoice: .copy, includesExtractHere: true) { _ in }
        }
        #expect(menu.items.map(\.title) == ["Hierher kopieren", "Hierher bewegen", "Alias hier erstellen", "Hier extrahieren", "", "Abbrechen"])
    }

    @Test func choosingReportsTheChoiceOnceAndClosingWithoutOneCancels() async {
        var choices: [DropMenu.Choice] = []
        let menu = DropMenu.makeMenu(defaultChoice: .copy, includesExtractHere: false) { choices.append($0) }
        let copy = menu.items[0]
        _ = copy.target?.perform(copy.action, with: copy)
        menu.delegate?.menuDidClose?(menu)
        await drainMainQueue()
        #expect(choices == [.copy])

        var cancelled: [DropMenu.Choice] = []
        let other = DropMenu.makeMenu(defaultChoice: nil, includesExtractHere: false) { cancelled.append($0) }
        other.delegate?.menuDidClose?(other)
        await drainMainQueue()
        #expect(cancelled == [.cancel])
    }

    @Test func theMenuIsAskedForForSecondaryDragsControlOptionOrTheSetting() {
        #expect(DropMenu.shouldAsk(isSecondaryButtonDrag: true, modifierFlags: [], alwaysAskOnDrop: false))
        #expect(DropMenu.shouldAsk(isSecondaryButtonDrag: false, modifierFlags: [.control, .option], alwaysAskOnDrop: false))
        #expect(DropMenu.shouldAsk(isSecondaryButtonDrag: false, modifierFlags: [], alwaysAskOnDrop: true))
        #expect(!DropMenu.shouldAsk(isSecondaryButtonDrag: false, modifierFlags: [.control], alwaysAskOnDrop: false))
        #expect(!DropMenu.shouldAsk(isSecondaryButtonDrag: false, modifierFlags: [.option], alwaysAskOnDrop: false))
    }

    @Test func thePlainDropOperationIsTheDefaultChoice() {
        #expect(DropMenu.Choice(.move) == .move)
        #expect(DropMenu.Choice(.copyIntoArchive) == .copy)
        #expect(DropMenu.Choice(.createAlias) == .createAlias)
        #expect(DropMenu.Choice(.moveToTrash) == nil)
    }

    @Test func presentingShowsTheMenuOnTheNextMainTurn() async throws {
        let window = makeWindow()
        let view = try #require(window.contentView)
        let popper = RecordingMenuPopper()
        DropMenu.present(at: NSPoint(x: 10, y: 10), in: view, defaultChoice: .move, includesExtractHere: false, popper: popper) { _ in }
        #expect(popper.calls.isEmpty)
        await drainMainQueue()
        #expect(popper.calls.count == 1)
        #expect(popper.calls.first?.location == NSPoint(x: 10, y: 10))
    }
}

/// OPS-024, A11Y-G110: the drop description HUD.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct DropDescriptionHUDTests {
    @Test func aPointerFactorOfThreeScalesByTwoAndAHalfWithA56PointOffset() {
        let layout = DropDescriptionHUDLayout(pointerFactor: 3)
        #expect(layout.scale == 2.5)
        #expect(layout.offset == 56)
        #expect(layout.countBadgeScale == 2.5)
        #expect(layout.fontSize == DropDescriptionHUDLayout.baseFontSize * 2.5)
    }

    @Test func largeLabelsUseTwoAndAHalfEvenWithoutAReadablePointerSize() {
        let layout = DropDescriptionHUDLayout(pointerFactor: .nan, dragLabelSize: .large)
        #expect(layout.factor == 2.5)
        #expect(layout.scale == 2.5)
    }

    @Test func aMissingOrMalformedFactorIsOne() {
        #expect(DropDescriptionHUDLayout(pointerFactor: .nan).factor == 1)
        #expect(DropDescriptionHUDLayout(pointerFactor: 0).factor == 1)
        #expect(DropDescriptionHUDLayout(pointerFactor: 1).offset == 24)
    }

    @Test func theLabelSitsBelowRightOfThePointerAndFlipsAtScreenEdges() {
        let layout = DropDescriptionHUDLayout(pointerFactor: 1)
        let screen = NSRect(x: 0, y: 0, width: 1000, height: 800)
        let size = CGSize(width: 120, height: 24)
        let normal = layout.frame(for: size, mouseLocation: CGPoint(x: 500, y: 400), visibleFrame: screen)
        #expect(normal.minX == 524 && normal.maxY == 376)
        let right = layout.frame(for: size, mouseLocation: CGPoint(x: 990, y: 400), visibleFrame: screen)
        #expect(right.maxX <= screen.maxX && right.maxX == 990 - 24)
        let bottom = layout.frame(for: size, mouseLocation: CGPoint(x: 500, y: 10), visibleFrame: screen)
        #expect(bottom.minY == 34)
    }

    @Test func descriptionsMapToDragOperationsAndSymbols() {
        #expect(DropDescription(operation: .move, destinationName: "Docs").dragOperation == .move)
        #expect(DropDescription(operation: .copy, destinationName: "Docs").dragOperation == .copy)
        #expect(DropDescription(operation: .createAlias, destinationName: "Docs").dragOperation == .link)
        #expect(DropDescription(operation: .copy).symbolName == "plus")
        #expect(DropDescription(operation: .moveToTrash).symbolName == "trash")
    }
}

/// OPS-024: the panel shows, updates and hides.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct DropDescriptionPanelTests {
    @Test func showsTheLabelNextToThePointerAndHidesOnInvalidTargets() throws {
        let environment = AccessibilityEnvironment(source: FakeAccessibilitySource(.init(reduceMotion: true)))
        let panel = DropDescriptionPanel(environment: environment)
        LocalizationOverride.withLanguage("en") {
            panel.update(DropDescription(operation: .move, destinationName: "Docs"), at: NSPoint(x: 400, y: 400))
            #expect(panel.text == "Move to “Docs”")
            #expect(panel.displayedText == "Move to “Docs”")
        }
        let frame = try #require(panel.frame)
        #expect(frame.minX >= 400 + 24 - 0.5 || frame.maxX <= 400)
        LocalizationOverride.withLanguage("en") {
            panel.update(DropDescription(operation: .copy, destinationName: "Docs"), at: NSPoint(x: 400, y: 400))
        }
        #expect(panel.displayedText == "Copy to “Docs”")
        panel.update(nil)
        #expect(panel.text == nil)
        #expect(panel.frame == nil)
    }

    @Test func theSettingSuppressesTheLabelAndLargeLabelsGrow() {
        let environment = AccessibilityEnvironment(source: FakeAccessibilitySource(.init(reduceMotion: true)))
        let panel = DropDescriptionPanel(environment: environment)
        panel.isEnabled = false
        panel.update(DropDescription(operation: .move, destinationName: "Docs"), at: NSPoint(x: 100, y: 100))
        #expect(panel.text == nil)
        panel.isEnabled = true
        environment.dragLabelSize = .large
        panel.update(DropDescription(operation: .move, destinationName: "Docs"), at: NSPoint(x: 100, y: 100))
        #expect(panel.fontSize == DropDescriptionHUDLayout.baseFontSize * 2.5)
        panel.hide()
        #expect(panel.frame == nil)
    }
}

/// A11Y-G064: spring-loading without timing.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct SpringLoadingControllerTests {
    @Test func tabsAndNavigationNodesAlwaysSpringOthersOnlyWithTheSetting() {
        let controller = SpringLoadingController()
        #expect(controller.springs(.tab) && controller.springs(.navigationNode))
        #expect(!controller.springs(.folder) && !controller.springs(.breadcrumbSegment) && !controller.springs(.navigationButton))
        controller.configuration.springLoadedFolders = true
        #expect(controller.springs(.folder) && controller.springs(.breadcrumbSegment) && controller.springs(.navigationItem))
    }

    @Test func triggersMapToSpringLoadingOptions() {
        let follow = SpringLoadingController()
        #expect(follow.options(for: .tab).contains(.enabled))
        #expect(!follow.options(for: .tab).contains(.noHover))
        #expect(follow.opensOnHover(.tab))
        let spaceOnly = SpringLoadingController(configuration: .init(trigger: .spaceBarOnly))
        #expect(spaceOnly.options(for: .tab).contains(.noHover))
        #expect(!spaceOnly.opensOnHover(.tab))
        #expect(spaceOnly.opensOnSpace(.tab))
        let off = SpringLoadingController(configuration: .init(trigger: .off))
        #expect(off.options(for: .tab) == [])
        #expect(!off.opensOnSpace(.tab) && !off.opensOnHover(.navigationNode))
    }

    @Test func spaceOpensTheHoveredTargetAtOnce() {
        let controller = SpringLoadingController()
        var opened = 0
        controller.dragEntered(.tab) { opened += 1 }
        #expect(controller.hasHoveredTarget)
        #expect(!controller.handleKey(keyCode: 0x00, isRepeat: false))
        #expect(controller.handleKey(keyCode: SpringLoadingController.spaceKeyCode, isRepeat: false))
        #expect(opened == 1)
        #expect(!controller.handleKey(keyCode: SpringLoadingController.spaceKeyCode, isRepeat: false))
        controller.dragEntered(.folder) { opened += 1 }
        #expect(!controller.hasHoveredTarget)
        controller.dragEntered(.tab) { opened += 1 }
        controller.dragExited()
        #expect(!controller.handleKey(keyCode: SpringLoadingController.spaceKeyCode, isRepeat: false))
        #expect(opened == 1)
    }

    @Test func reduceMotionUsesAStaticHighlight() {
        #expect(SpringLoadingController().highlightBehavior == .blink(count: 2))
        #expect(SpringLoadingController(configuration: .init(reducesMotion: true)).highlightBehavior == .staticHighlight)
    }
}

/// A11Y-G102: scroll bar preferences.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct ScrollerStyleTests {
    @MainActor
    final class FixedSource: ScrollerStyleObserver.Source {
        var style: NSScroller.Style = .overlay
        var jumps = false
        func preferredStyle() -> NSScroller.Style { style }
        func jumpsToClickedSpot() -> Bool { jumps }
    }

    @Test func alwaysShowsPermanentTabScrollButtonsAndTheScrubber() async {
        let source = FixedSource()
        let center = NotificationCenter()
        let observer = ScrollerStyleObserver(source: source, notificationCenter: center)
        #expect(!observer.showsScrollBarsAlways)
        #expect(!observer.showsTabScrollButtons(isOverflowing: true, isHovered: false))
        #expect(observer.showsTabScrollButtons(isOverflowing: true, isHovered: true))
        #expect(!observer.showsTabScrollButtons(isOverflowing: false, isHovered: true))
        #expect(!observer.showsGalleryScrubber(isScrolling: false, isHovered: false))
        source.style = .legacy
        source.jumps = true
        center.post(name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
        await drainMainQueue()
        #expect(observer.showsScrollBarsAlways)
        #expect(observer.showsTabScrollButtons(isOverflowing: true, isHovered: false))
        #expect(observer.showsGalleryScrubber(isScrolling: false, isHovered: false))
        #expect(observer.pagingBehavior == .clickedSpot)
    }
}
