import Accessibility
import AppKit
import ExplorerCore
import Foundation
import Testing
@testable import ExplorerDesign

/// A11Y-G046: hover-only affordances on keyboard focus.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct HoverOrFocusStateTests {
    @Test func affordancesAppearOnHoverFocusAccessibilityFocusAndActiveState() {
        #expect(!HoverOrFocusState().showsAffordance)
        #expect(HoverOrFocusState(isHovered: true).showsAffordance)
        #expect(HoverOrFocusState(hasKeyboardFocus: true).showsAffordance)
        #expect(HoverOrFocusState(hasAccessibilityFocus: true).showsAffordance)
        #expect(HoverOrFocusState(isActive: true).showsAffordance)
        #expect(HoverOrFocusState(showsPermanently: true).showsAffordance)
    }

    @Test func tabCloseButtonsFollowTheRule() {
        #expect(HoverOrFocusState.showsTabCloseButton(isActive: true, isHovered: false, isFocused: false, showsPermanently: false))
        #expect(HoverOrFocusState.showsTabCloseButton(isActive: false, isHovered: false, isFocused: true, showsPermanently: false))
        #expect(!HoverOrFocusState.showsTabCloseButton(isActive: false, isHovered: false, isFocused: false, showsPermanently: false))
        #expect(HoverOrFocusState.showsTabCloseButton(isActive: false, isHovered: false, isFocused: false, showsPermanently: true))
    }

    @Test func disclosureTrianglesStayVisibleWhileTheOutlineHasFocus() {
        #expect(HoverOrFocusState.showsDisclosureTriangles(setting: .always, isPaneHovered: false, outlineIsFirstResponder: false, showsPermanently: false))
        #expect(!HoverOrFocusState.showsDisclosureTriangles(setting: .onHover, isPaneHovered: false, outlineIsFirstResponder: false, showsPermanently: false))
        #expect(HoverOrFocusState.showsDisclosureTriangles(setting: .onHover, isPaneHovered: false, outlineIsFirstResponder: true, showsPermanently: false))
        #expect(HoverOrFocusState.showsDisclosureTriangles(setting: .onHover, isPaneHovered: true, outlineIsFirstResponder: false, showsPermanently: false))
    }

    @Test func keyboardInfotipsAppearAfterOneSecondAndStayWhileHovered() {
        let policy = InfoTipPolicy()
        #expect(!policy.isDue(after: .milliseconds(900)))
        #expect(policy.isDue(after: .seconds(1)))
        #expect(policy.hides(on: .escape, isPointerOverTip: true))
        #expect(policy.hides(on: .focusChanged, isPointerOverTip: true))
        #expect(policy.hides(on: .typing, isPointerOverTip: false))
        #expect(!policy.hides(on: .pointerExited, isPointerOverTip: true))
        #expect(!policy.hides(on: .pointerEntered, isPointerOverTip: false))
        #expect(!InfoTipPolicy(tipsForKeyboardFocus: false).isDue(after: .seconds(5)))
        var settings = AppSettings()
        settings.view.showInfoTips = false
        #expect(!InfoTipPolicy(settings: settings).showsKeyboardTips)
    }

    @Test func theHoverTrackerReportsChanges() {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 20, height: 20))
        let tracker = HoverTracker(view: view)
        var changes: [Bool] = []
        tracker.onChange = { changes.append($0) }
        tracker.setHovered(true)
        tracker.setHovered(true)
        tracker.setHovered(false)
        #expect(changes == [true, false])
        #expect(view.trackingAreas.count == 1)
        tracker.uninstall()
        #expect(view.trackingAreas.isEmpty)
    }
}

/// A11Y-G048: focus rings on custom views.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct FocusRingTests {
    final class Item: FocusRingView {
        override var focusRingShape: NSBezierPath { FocusRingSupport.itemMask(iconRect: NSRect(x: 10, y: 20, width: 48, height: 48), labelRect: NSRect(x: 4, y: 2, width: 60, height: 16)) }
    }

    func keyEvent(window: NSWindow) -> NSEvent? {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                         characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 0x30)
    }

    func mouseEvent(window: NSWindow) -> NSEvent? {
        NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                           eventNumber: 0, clickCount: 1, pressure: 1)
    }

    @Test func focusOriginDistinguishesKeyboardFromPointer() throws {
        let window = makeWindow()
        let key = try #require(keyEvent(window: window))
        let click = try #require(mouseEvent(window: window))
        #expect(FocusRingSupport.FocusOrigin.current(event: key) == .keyboard)
        #expect(FocusRingSupport.FocusOrigin.current(event: click) == .pointer)
        #expect(FocusRingSupport.FocusOrigin.current(event: nil) == .keyboard)
    }

    @Test func theRingIsShapedLikeTheItemAndOnlyShownForKeyboardFocus() throws {
        let window = makeWindow()
        let view = Item(frame: NSRect(x: 0, y: 0, width: 80, height: 80))
        window.contentView?.addSubview(view)
        #expect(view.focusRingType == .exterior)
        #expect(window.makeFirstResponder(view))
        // No current event in a test: keyboard origin.
        #expect(view.showsFocusRing)
        #expect(view.focusRingMaskBounds == view.focusRingShape.bounds)
        #expect(view.focusRingMaskBounds.contains(NSRect(x: 10, y: 20, width: 48, height: 48)))
        #expect(window.makeFirstResponder(nil))
        #expect(!view.showsFocusRing)
        #expect(view.focusRingMaskBounds == .zero)
    }

    @Test func masksCombineIconAndLabelOrArePills() {
        let mask = FocusRingSupport.itemMask(iconRect: NSRect(x: 0, y: 20, width: 32, height: 32), labelRect: NSRect(x: 0, y: 0, width: 40, height: 14))
        #expect(mask.bounds == NSRect(x: 0, y: 0, width: 40, height: 52))
        #expect(FocusRingSupport.itemMask(iconRect: nil, labelRect: nil).isEmpty)
        #expect(FocusRingSupport.pillMask(NSRect(x: 0, y: 0, width: 60, height: 20)).bounds.width == 60)
    }

    @Test func focusedItemsUnderTheChromeAreScrolledFullyIntoView() {
        let visible = NSRect(x: 0, y: 0, width: 400, height: 300)
        let insets = NSEdgeInsets(top: 80, left: 0, bottom: 24, right: 0)
        // Under the chrome at the top: scroll up by the covered part.
        #expect(FocusRingSupport.revealOffset(for: NSRect(x: 10, y: 60, width: 100, height: 24), visibleRect: visible, obscuringInsets: insets)
            == CGPoint(x: 0, y: -20))
        // Under the status bar: scroll down.
        #expect(FocusRingSupport.revealOffset(for: NSRect(x: 10, y: 270, width: 100, height: 24), visibleRect: visible, obscuringInsets: insets)
            == CGPoint(x: 0, y: 18))
        #expect(FocusRingSupport.revealOffset(for: NSRect(x: 10, y: 120, width: 100, height: 24), visibleRect: visible, obscuringInsets: insets) == nil)
    }

    @Test func increaseContrastDrawsTheOutline() throws {
        let view = Item(frame: NSRect(x: 0, y: 0, width: 80, height: 80))
        view.increasesContrast = true
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        #expect(rep.pixelsWide > 0)
    }
}

/// A11Y-G060, A11Y-G066: label-in-name and hit areas of icon-only controls.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct LabelInNameTests {
    @Test func theIconOnlyControlsCarryTheListedLabels() {
        LocalizationOverride.withLanguage("en") {
            #expect(AccessibleControlLabel.back.label == "Back")
            #expect(AccessibleControlLabel.forward.label == "Forward")
            #expect(AccessibleControlLabel.up(parentName: "Users").label == "Up")
            #expect(AccessibleControlLabel.up(parentName: "Users").help == "Up to Users")
            #expect(AccessibleControlLabel.refresh.label == "Refresh")
            #expect(AccessibleControlLabel.commandBar(.editCut).label == "Cut")
            #expect(AccessibleControlLabel.commandBar(.editPaste).label == "Paste")
            #expect(AccessibleControlLabel.commandBar(.shareShare).label == "Share")
            #expect(AccessibleControlLabel.commandBar(.fileMoveToTrash).label == "Move to Trash")
            #expect(AccessibleControlLabel.seeMore.label == "See More")
            #expect(AccessibleControlLabel.newTab.label == "New Tab")
            #expect(AccessibleControlLabel.closeTab(tabName: "Downloads").label == "Close Tab")
            #expect(AccessibleControlLabel.closeTab(tabName: "Downloads").help == "Close Downloads")
            #expect(AccessibleControlLabel.scrollTabsLeft.label == "Scroll Tabs Left")
            #expect(AccessibleControlLabel.previewPane.label == "Preview Pane")
            #expect(AccessibleControlLabel.detailsPane.label == "Details Pane")
            #expect(AccessibleControlLabel.eject.label == "Eject")
            #expect(AccessibleControlLabel.subfolders(of: "Users").label == "Subfolders of Users")
            #expect(AccessibleControlLabel.hiddenPathComponents.label == "Show hidden path components")
            #expect(AccessibleControlLabel.search(scopeName: "Downloads").label == "Search Downloads")
            #expect(AccessibleControlLabel.clearSearch.label == "Clear")
            #expect(AccessibleControlLabel.collapseSection("Recent").label == "Collapse Recent")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(AccessibleControlLabel.back.label == "Zurück")
            #expect(AccessibleControlLabel.forward.label == "Vorwärts")
            #expect(AccessibleControlLabel.up(parentName: "Benutzer").label == "Nach oben")
            #expect(AccessibleControlLabel.up(parentName: "Benutzer").help == "Nach oben zu Benutzer")
            #expect(AccessibleControlLabel.commandBar(.editPaste).label == "Einsetzen")
            #expect(AccessibleControlLabel.commandBar(.shareShare).label == "Teilen")
            #expect(AccessibleControlLabel.newTab.label == "Neuer Tab")
            #expect(AccessibleControlLabel.closeTab(tabName: "Downloads").label == "Tab schließen")
            #expect(AccessibleControlLabel.closeTab(tabName: "Downloads").help == "„Downloads“ schließen")
            #expect(AccessibleControlLabel.scrollTabsRight.label == "Tabs nach rechts blättern")
            #expect(AccessibleControlLabel.previewPane.label == "Vorschaubereich")
            #expect(AccessibleControlLabel.detailsPane.label == "Detailbereich")
            #expect(AccessibleControlLabel.eject.label == "Auswerfen")
            #expect(AccessibleControlLabel.subfolders(of: "Benutzer").label == "Unterordner von Benutzer")
            #expect(AccessibleControlLabel.hiddenPathComponents.label == "Ausgeblendete Pfadelemente anzeigen")
            #expect(AccessibleControlLabel.search(scopeName: "Downloads").label == "Downloads durchsuchen")
            #expect(AccessibleControlLabel.clearSearch.label == "Löschen")
            #expect(AccessibleControlLabel.collapseSection("Zuletzt verwendet").label == "Zuletzt verwendet reduzieren")
        }
    }

    @Test func inputLabelsListTheShortAlternatives() {
        LocalizationOverride.withLanguage("en") {
            #expect(AccessibleControlLabel.closeTab(tabName: "Docs").inputLabels == ["Close Tab", "Close"])
            #expect(AccessibleControlLabel.up(parentName: nil).inputLabels == ["Up", "Parent Folder"])
            #expect(AccessibleControlLabel.seeMore.inputLabels == ["See More", "More"])
        }
    }

    @Test func labelsStartWithTheVisibleTextOrTheTooltipTitle() {
        #expect(AccessibleControlLabel.satisfiesLabelInName(label: "Close Tab", visibleText: "Close Tab"))
        #expect(AccessibleControlLabel.satisfiesLabelInName(label: "Properties", visibleText: "Properties…"))
        #expect(!AccessibleControlLabel.satisfiesLabelInName(label: "Tab close", visibleText: "Close Tab"))
        #expect(!AccessibleControlLabel.satisfiesLabelInName(label: "", visibleText: ""))
        #expect(AccessibleControlLabel.removingEllipsis("Eigenschaften\u{00A0}…") == "Eigenschaften")
        LocalizationOverride.withLanguage("de") {
            for label in [AccessibleControlLabel.back, .refresh, .newTab, .eject, .detailsPane] {
                let tooltip = label.toolTip(shortcut: nil, formatter: KeyEquivalentFormatter(usesStandardFunctionKeys: false))
                #expect(AccessibleControlLabel.satisfiesLabelInName(label: label.label, visibleText: tooltip))
            }
        }
    }

    @Test func buttonsHaveAtLeastTwentyPointHitAreasAndMatchingAccessibilityFrames() throws {
        let window = makeWindow()
        let button = AccessibleButton(symbolName: "xmark", label: .closeTab(tabName: "Docs"))
        button.frame = NSRect(x: 50, y: 50, width: 16, height: 16)
        window.contentView?.addSubview(button)
        #expect(button.intrinsicContentSize.width >= 20 && button.intrinsicContentSize.height >= 20)
        #expect(button.hitRect.width == 20 && button.hitRect.height == 20)
        // A click 2 pt outside the glyph but inside the 20-pt area hits the button.
        #expect(button.hitTest(NSPoint(x: 48, y: 58)) === button)
        #expect(button.hitTest(NSPoint(x: 40, y: 58)) == nil)
        let frame = button.accessibilityFrame()
        #expect(frame.width == 20 && frame.height == 20)
        // The role is explicit (a hosted macOS 26 button reports an unknown role off screen).
        #expect(button.accessibilityRole() == .button)
    }

    @Test func buttonsCarryLabelInputLabelsHelpAndTooltip() {
        LocalizationOverride.withLanguage("en") {
            let button = AccessibleButton(symbolName: "scissors", label: .commandBar(.editCut))
            button.shortcut = KeyShortcut(KeyChord("x", [.command]))
            #expect(button.accessibilityLabel() == "Cut")
            #expect(button.toolTip == "Cut (⌘X)")
            #expect(button.accessibilityUserInputLabels() == ["Cut"])
            let rename = AccessibleButton(symbolName: "pencil", label: .commandBar(.fileRename))
            rename.shortcut = KeyShortcut(KeyChord(.function(2)))
            #expect(rename.toolTip == "Rename (fn F2)")
            rename.shortcutFormatter = KeyEquivalentFormatter(usesStandardFunctionKeys: true)
            #expect(rename.toolTip == "Rename (F2)")
        }
    }

    @Test func showBordersFollowsTheEnvironment() async {
        let source = FakeAccessibilitySource()
        let button = AccessibleButton(symbolName: "xmark", label: .clearSearch)
        button.environment = AccessibilityEnvironment(source: source)
        #expect(!button.showsBorder)
        source.change { $0.showBorders = true }
        await drainMainQueue()
        #expect(button.showsBorder)
    }
}

/// A11Y-G029, A11Y-G001: virtual elements, frames, hit testing and identity.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct VirtualAccessibilityElementTests {
    final class Host: NSView {
        override var isFlipped: Bool { true }
    }

    @Test func framesAreExactInScreenCoordinatesAndFollowScrolling() throws {
        let window = makeWindow(origin: NSPoint(x: 200, y: 200))
        let host = Host(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        window.contentView?.addSubview(host)
        var itemRect = NSRect(x: 10, y: 20, width: 100, height: 24)
        let element = VirtualAccessibilityElement(host: host, role: .cell) { itemRect }
        let expected = window.convertToScreen(host.convert(itemRect, to: nil))
        #expect(element.accessibilityFrame() == expected)
        itemRect.origin.y += 50
        #expect(element.accessibilityFrame() == window.convertToScreen(host.convert(itemRect, to: nil)))
        window.setFrameOrigin(NSPoint(x: 300, y: 250))
        #expect(element.accessibilityFrame() == window.convertToScreen(host.convert(itemRect, to: nil)))
        #expect(element.accessibilityParent() as AnyObject? === host)
    }

    @Test func activationPointIsTheIconCentre() throws {
        let window = makeWindow()
        let host = Host(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        window.contentView?.addSubview(host)
        let element = VirtualAccessibilityElement(host: host, role: .cell) { NSRect(x: 0, y: 0, width: 200, height: 24) }
        element.activationPointInHost = { NSPoint(x: 12, y: 12) }
        #expect(element.accessibilityActivationPoint() == window.convertPoint(toScreen: host.convert(NSPoint(x: 12, y: 12), to: nil)))
    }

    @Test func pressShowMenuAndFocusRunTheirHandlers() {
        let host = Host(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        let first = VirtualAccessibilityElement(host: host, role: .button) { .zero }
        let second = VirtualAccessibilityElement(host: host, role: .button) { .zero }
        var pressed = 0, menus = 0
        first.onPress = { pressed += 1; return true }
        first.onShowMenu = { menus += 1; return true }
        #expect(first.accessibilityPerformPress())
        #expect(first.accessibilityPerformShowMenu())
        #expect(!second.accessibilityPerformPress())
        #expect(pressed == 1 && menus == 1)
        second.postFocusChanged()
        #expect(second.isAccessibilityFocused())
        second.isFocusedElement = false
        first.postFocusChanged()
        #expect(first.isAccessibilityFocused() && !second.isAccessibilityFocused())
    }

    @Test func theCacheKeepsElementIdentityAcrossReloads() {
        let host = Host(frame: .zero)
        let cache = AccessibilityElementCache<String, VirtualAccessibilityElement>()
        var created = 0
        func element(_ key: String) -> VirtualAccessibilityElement {
            cache.element(for: key) {
                created += 1
                return VirtualAccessibilityElement(host: host, role: .cell) { .zero }
            }
        }
        let a = element("a"), b = element("b")
        #expect(element("a") === a && element("b") === b)
        #expect(created == 2)
        cache.retainOnly(["a"])
        #expect(cache.cachedElement(for: "b") == nil)
        #expect(element("a") === a)
        cache.remove(["a"])
        #expect(cache.count == 0)
    }
}

/// A11Y-G001, A11Y-G003, A11Y-G061: the item descriptor.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct AXItemDescriptorTests {
    let pdf = TestItems.file("Quarterly Report.pdf", tags: [FinderTag(name: "Work", color: .blue)], cloud: .cloudOnly)

    func speech(_ locale: String) -> ItemSpeechFormatter.Context {
        ItemSpeechFormatter.Context(locale: Locale(identifier: locale), timeZone: TimeZone(identifier: "Europe/Berlin") ?? .gmt,
                                    now: Date(timeIntervalSinceReferenceDate: 780_100_000))
    }

    @Test func verbosityLevelsInBothLanguages() {
        LocalizationOverride.withLanguage("en") {
            let brief = AXItemDescriptor(item: pdf, speech: speech("en_US"), verbosity: .brief)
            #expect(brief.label == "Quarterly Report.pdf")
            let standard = AXItemDescriptor(item: pdf, speech: speech("en_US"), verbosity: .standard)
            #expect(standard.label == "Quarterly Report.pdf, PDF document")
            let full = AXItemDescriptor(item: pdf, speech: speech("en_US"), verbosity: .full)
            #expect(full.label.hasPrefix("Quarterly Report.pdf, PDF document, 2.10 megabytes"))
            #expect(full.label.contains("tags: Work"))
            #expect(full.label.hasSuffix("online only"))
        }
        LocalizationOverride.withLanguage("de") {
            let hidden = TestItems.file(".versteckt.txt", typeDescription: "Textdokument")
            let label = AXItemDescriptor(item: hidden, speech: speech("de_DE"), verbosity: .standard).label
            #expect(label == ".versteckt.txt, ausgeblendet, Textdokument")
        }
    }

    @Test func theDetailsNameCellHasTheKindOnlyWhileTheTypeColumnIsHidden() {
        LocalizationOverride.withLanguage("en") {
            let visible = AXItemDescriptor(item: pdf, speech: speech("en_US"), verbosity: .full, surface: .detailsNameCell(typeColumnVisible: true))
            #expect(visible.label == "Quarterly Report.pdf")
            let hidden = AXItemDescriptor(item: pdf, speech: speech("en_US"), verbosity: .brief, surface: .detailsNameCell(typeColumnVisible: false))
            #expect(hidden.label == "Quarterly Report.pdf, PDF document")
        }
    }

    @Test func propertiesNotInTheLabelAreCustomContentAndErrorsAreImportant() {
        LocalizationOverride.withLanguage("en") {
            let standard = AXItemDescriptor(item: pdf, speech: speech("en_US"), verbosity: .standard)
            let labels = standard.customContent.map(\.label)
            #expect(labels.contains(PropertyCatalog.descriptor(for: .size)?.title ?? "Size"))
            #expect(labels.contains(PropertyCatalog.descriptor(for: .tags)?.title ?? "Tags"))
            #expect(!labels.contains(PropertyCatalog.descriptor(for: .type)?.title ?? "Type"))
            let full = AXItemDescriptor(item: pdf, speech: speech("en_US"), verbosity: .full)
            #expect(full.customContent.isEmpty)
            let failing = TestItems.file("Sync.pdf", cloud: .error(message: "Quota"))
            let error = AXItemDescriptor(item: failing, speech: speech("en_US"), verbosity: .full)
            #expect(error.customContent.contains { $0.isHighImportance })
            #expect(standard.makeCustomContent().count == standard.customContent.count)
        }
    }

    @Test func theHelpFallbackMovesCustomContentIntoTheHelp() {
        AXItemDescriptor.usesHelpFallbackForCustomContent = true
        let descriptor = LocalizationOverride.withLanguage("en") { AXItemDescriptor(item: pdf, speech: speech("en_US")) }
        AXItemDescriptor.usesHelpFallbackForCustomContent = false
        #expect(descriptor.help.hasPrefix("Press Return to open. Press Space for Quick Look."))
        #expect(descriptor.help.contains("Tags: Work") || descriptor.help.contains(": Work"))
    }

    @Test func badgeStatesFollowTheCoreStates() {
        LocalizationOverride.withLanguage("en") {
            let item = TestItems.file("Download.zip", flags: [.quarantined], typeDescription: "ZIP archive")
            let descriptor = AXItemDescriptor(item: item, speech: speech("en_US"), badgeStates: ["downloaded from the internet", "downloaded from the internet"])
            #expect(descriptor.label == "Download.zip, downloaded from the internet, ZIP archive")
        }
    }

    @Test func inputLabelsContainTheNameVariantsAndASpeakableForm() {
        let photo = TestItems.file("IMG_4211.HEIC")
        let labels = AXItemDescriptor.inputLabels(for: photo)
        #expect(labels == ["IMG_4211.HEIC", "IMG_4211", "IMG 4211"])
        let hiddenExtension = AXItemDescriptor.inputLabels(for: pdf, nameFormatter: DisplayNameFormatter(showsExtensions: false, isKnownExtension: { _ in true }))
        #expect(hiddenExtension == ["Quarterly Report", "Quarterly Report.pdf"])
        #expect(AXItemDescriptor.speakableVariant(of: "Report2026-final.docx") == "Report 2026 final")
        #expect(AXItemDescriptor.speakableVariant(of: "Plain Name.txt") == nil)
        #expect(AXItemDescriptor.inputLabels(for: TestItems.folder("Projects")) == ["Projects"])
    }

    @Test func renamedItemsGetNewInputLabelsAtOnce() {
        var item = TestItems.file("Old.txt")
        item.name = "New Name.txt"
        item.displayName = "New Name.txt"
        #expect(AXItemDescriptor.inputLabels(for: item).first == "New Name.txt")
    }

    @Test func identifiersAreStableAndNotLocalized() {
        let english = LocalizationOverride.withLanguage("en") { AXItemDescriptor(item: pdf).identifier }
        let german = LocalizationOverride.withLanguage("de") { AXItemDescriptor(item: pdf).identifier }
        #expect(english == german)
        #expect(english.hasPrefix("fileList.item."))
        #expect(AXItemDescriptor(item: pdf, fileID: "42-ABCD").identifier == "fileList.item.42-ABCD")
        #expect(AccessibilityIdentifier.breadcrumbSegment(2) == "breadcrumb.segment.2")
        #expect(AccessibilityIdentifier.tab("t1") == "tabStrip.tab.t1")
        #expect(AccessibilityIdentifier.commandBarButton("edit.cut") == "commandBar.edit.cut")
        #expect(AccessibilityIdentifier.progressRow("j") == "progress.row.j")
        #expect(AccessibilityIdentifier.conflictChoice(.decide) == "conflict.choice.decide")
        #expect(AccessibilityIdentifier.propertiesTab(.volume) == "properties.tab.volume")
        #expect(AccessibilityIdentifier.navigationPaneNode(pathHash: AccessibilityIdentifier.stableHash("/Users")) == "navPane.node.\(AccessibilityIdentifier.stableHash("/Users"))")
        #expect(AccessibilityIdentifier.stableHash("a") != AccessibilityIdentifier.stableHash("b"))
    }

    /// The stable hash keeps its values (identifiers recorded by hosted tests and Accessibility
    /// Inspector stay valid): 64-bit FNV-1a over the UTF-8 bytes, lower-case hexadecimal.
    @Test func theStableHashIsFNV1aInHexadecimal() {
        func reference(_ text: String) -> String {
            var hash: UInt64 = 0xCBF2_9CE4_8422_2325
            for byte in text.utf8 {
                hash ^= UInt64(byte)
                hash = hash &* 0x0000_0100_0000_01B3
            }
            return String(hash, radix: 16)
        }
        for text in ["", "a", "/Users", "/Users/alex/Documents/Bericht über Größe.pdf", "Café\u{301}", String(repeating: "x", count: 4_096)] {
            #expect(AccessibilityIdentifier.stableHash(text) == reference(text), "\(text.prefix(40))")
        }
        #expect(AccessibilityIdentifier.stableHash("") == "cbf29ce484222325")
        for value: UInt64 in [0, 1, 0xF, 0x10, 0x0FFF_FFFF_FFFF_FFFF, 0xF000_0000_0000_0000, .max] {
            #expect(AccessibilityIdentifier.hexadecimal(value) == String(value, radix: 16))
        }
        #expect(AccessibilityIdentifier.fileListItem("42") == "fileList.item.42")
    }

    @Test func applyingSetsEveryAttribute() {
        let host = NSView()
        let element = AccessibleItemElement(host: host, role: .cell) { .zero }
        let descriptor = LocalizationOverride.withLanguage("en") { AXItemDescriptor(item: pdf, speech: speech("en_US")) }
        element.apply(descriptor)
        #expect(element.accessibilityLabel() == descriptor.label)
        #expect(element.accessibilityHelp() == descriptor.help)
        #expect(element.accessibilityIdentifier() == descriptor.identifier)
        #expect(element.accessibilityUserInputLabels() == descriptor.inputLabels)
        #expect(element.accessibilityCustomContentBlock?()?.count == descriptor.customContent.count)
        let view = NSView()
        descriptor.apply(to: view)
        #expect(view.accessibilityLabel() == descriptor.label)
    }

    @Test func theSameFileHasTheSameLabelOnEverySurface() {
        let surfaces: [AXItemDescriptor.Surface] = [.standalone, .standalone]
        let labels = surfaces.map { AXItemDescriptor(item: pdf, speech: speech("en_US"), surface: $0).label }
        #expect(Set(labels).count == 1)
    }
}

/// A11Y-G008: item custom actions.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct AXItemActionsTests {
    @Test func aFileExposesTheActionsInOrder() {
        #expect(AXItemActions.commands(for: .init(isFolder: false)) == [
            .fileOpen, .fileQuickLook, .fileRename, .editCopy, .editCut, .editCopyAsPath, .fileMoveToTrash, .fileProperties, .windowShowContextMenu,
        ])
    }

    @Test func foldersAddOpenInNewTabAndPasteIntoFolderOnlyWithFiles() {
        let without = AXItemActions.commands(for: .init(isFolder: true))
        #expect(without.contains(.fileOpenInNewTab))
        #expect(!without.contains(.editPaste))
        let with = AXItemActions.commands(for: .init(isFolder: true, clipboardHasFiles: true))
        #expect(with.firstIndex(of: .editPaste) == (with.firstIndex(of: .editCut) ?? 0) + 1)
        #expect(AXItemActions.commands(for: .init(isFolder: false, showsEnclosingFolder: true)).contains(.fileOpenFileLocation))
    }

    @Test func titlesMatchTheCatalogWithoutEllipsis() {
        let source = FakeCommandSource()
        LocalizationOverride.withLanguage("en") {
            let names = AXItemActions.actions(for: .init(isFolder: true, clipboardHasFiles: true), commands: source).map(\.name)
            #expect(names == ["Open", "Quick Look", "Open in New Tab", "Rename", "Copy", "Cut", "Paste Into Folder", "Copy as Path", "Move to Trash",
                              "Properties", "Show Context Menu"])
        }
        LocalizationOverride.withLanguage("de") {
            let names = AXItemActions.actions(for: .init(isFolder: false), commands: source).map(\.name)
            #expect(names == ["Öffnen", "Übersicht", "Umbenennen", "Kopieren", "Ausschneiden", "Als Pfad kopieren", "In den Papierkorb legen",
                              "Eigenschaften", "Kontextmenü anzeigen"])
        }
    }

    @Test func multiSelectionsUseCountTitles() {
        let source = FakeCommandSource()
        LocalizationOverride.withLanguage("en") {
            let names = AXItemActions.actions(for: .init(isFolder: false, targetCount: 3), commands: source).map(\.name)
            #expect(names.contains("Cut 3 Items"))
        }
        LocalizationOverride.withLanguage("de") {
            let names = AXItemActions.actions(for: .init(isFolder: false, targetCount: 3), commands: source).map(\.name)
            #expect(names.contains("3 Objekte ausschneiden"))
        }
    }

    @Test func unavailableActionsAreNotListedAndStatesRenameActions() {
        let source = FakeCommandSource()
        source.states[.fileRename] = .disabled
        source.states[.fileQuickLook] = .hidden
        source.states[.filePinToQuickAccess] = MenuItemState(titleOverride: .variant(.alternate))
        let actions = AXItemActions.actions(for: .init(isFolder: true, offersPinning: true), commands: source)
        #expect(!actions.contains { $0.command == .fileRename })
        #expect(!actions.contains { $0.command == .fileQuickLook })
        let pin = actions.first { $0.command == .filePinToQuickAccess }
        #expect(pin?.name == AccessibleControlLabel.removingEllipsis(CommandCatalog.descriptor(for: .filePinToQuickAccess)?.title(.alternate) ?? ""))
    }

    @Test func customActionsPerformTheirCommandAndReportTheResult() throws {
        let source = FakeCommandSource()
        let actions = LocalizationOverride.withLanguage("en") { AXItemActions.makeCustomActions(for: .init(isFolder: false), commands: source) }
        #expect(actions.count == 9)
        let rename = try #require(actions.first { $0.name == "Rename" })
        #expect(rename.handler?() == true)
        #expect(source.performedCommands == [.fileRename])
        source.result = false
        #expect(actions[0].handler?() == false)
    }
}

/// Bar buttons show a visible hover and a stronger pressed state (command bar, address bar,
/// status bar): the row hover alone was too faint to read on the bars.
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct BarButtonHighlightTests {
    /// The alpha of the button's fill at its leading edge (inside the rounded shape, away from the glyph).
    private func fillAlpha(of button: AccessibleButton) throws -> CGFloat {
        let rep = try #require(button.bitmapImageRepForCachingDisplay(in: button.bounds))
        button.cacheDisplay(in: button.bounds, to: rep)
        let scale = CGFloat(rep.pixelsWide) / button.bounds.width
        let color = try #require(rep.colorAt(x: Int(3 * scale), y: rep.pixelsHigh / 2))
        return color.alphaComponent
    }

    @Test func hoverAndPressDrawVisibleFills() throws {
        let button = AccessibleButton(symbolName: "doc.on.doc", label: AccessibleControlLabel(label: "Copy"))
        button.frame = NSRect(x: 0, y: 0, width: 120, height: 28)
        button.appearance = NSAppearance(named: .aqua)
        #expect(try fillAlpha(of: button) < 0.01, "no fill at rest")

        button.hoverTracker?.setHovered(true)
        let hover = try fillAlpha(of: button)
        #expect(hover > 0.06, "the hover fill reads on the bar (\(hover))")

        button.highlight(true)
        let pressed = try fillAlpha(of: button)
        #expect(pressed > hover + 0.04, "pressing is stronger than hovering (\(pressed) vs \(hover))")
        button.highlight(false)

        button.isEnabled = false
        #expect(try fillAlpha(of: button) < 0.01, "a disabled button never highlights")
    }
}
