import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// VoiceOver semantics of the navigation pane (A11Y-G007, PANE-038): outline, level-1 section
/// headings, row values, separate eject buttons, custom actions and tooltips.
@MainActor
@Suite(.serialized, .limitedConcurrency, .timeLimit(.minutes(2))) struct NavigationPaneAccessibilityTests {
    private func pane(_ fixture: ChromeFixture, at path: String = "Documents") async throws -> (WindowModel, NavigationPaneViewController) {
        try await fixture.navigationPane(at: path)
    }

    private func node(_ pane: NavigationPaneViewController, kind: NavigationNodeKind, title: String? = nil) throws -> NavigationNode {
        try pane.visibleNode(kind: kind, title: title)
    }

    private func row(_ pane: NavigationPaneViewController, _ node: NavigationNode) throws -> Int {
        try pane.visibleRow(of: node)
    }

    private func key(_ pane: NavigationPaneViewController, _ code: UInt16, characters: String = "", modifiers: NSEvent.ModifierFlags = []) -> Bool {
        pane.press(code, characters: characters, modifiers: modifiers)
    }

    @Test func theCurrentFolderRowIsSelectedAndReadAsCurrentFolder() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, pane) = try await pane(fixture)
        let documents = try node(pane, kind: .pin, title: "Documents")
        pane.follow(try #require(window.activeTab?.location))
        await pane.waitForFollow()
        #expect(pane.currentNodeID == documents.id)
        #expect(pane.selectedNode?.id == documents.id)
        let documentsIndex = try row(pane, documents)
        let cell = try #require(pane.outlineView.view(atColumn: 0, row: documentsIndex, makeIfNecessary: true) as? NavigationCellView)
        let documentsRow = try row(pane, documents)
        let value = LocalizationOverride.withLanguage("en") { () -> String? in
            pane.hoveredRowChanged(from: -1, to: documentsRow)
            return cell.accessibilityValue() as? String
        }
        #expect(value?.hasPrefix("current folder") == true)
        let pinnedState = String(documents.accessibilityLabel.dropFirst(documents.title.count + 2))
        #expect(!pinnedState.isEmpty && value?.contains(pinnedState) == true)
    }

    @Test func rowsHaveLabelsActionsAndVolumeCapacity() async throws {
        let fixture = try await ChromeFixture.make()
        var usb = FakeVolumeEvents.volume(name: "USB", mountPoint: "/Volumes/USB", uuid: "USB", kind: .usbDrive)
        usb.capacity = VolumeCapacity(total: 16 * 1_073_741_824, available: 4 * 1_073_741_824)
        fixture.fakes.volumes.send(.volumesChanged(.init(volumes: [usb])))
        try await eventuallyOnMain { fixture.app.volumes.volumes.count == 1 }
        let (_, pane) = try await pane(fixture)
        try await fixture.advance(until: "the drive root") { pane.tree.rootNodes.contains { $0.kind == .volume } }
        try await eventuallyOnMain { pane.visibleNodeIDs.contains { pane.tree.node($0)?.kind == .volume } }
        let drive = try node(pane, kind: .volume)
        let index = try row(pane, drive)
        let cell = try #require(pane.outlineView.view(atColumn: 0, row: index, makeIfNecessary: true) as? NavigationCellView)
        LocalizationOverride.withLanguage("en") { pane.hoveredRowChanged(from: -1, to: index) }
        #expect(cell.accessibilityLabel() == "USB")
        #expect((cell.accessibilityValue() as? String)?.contains("free of") == true)
        #expect(!cell.ejectButton.isHidden)
        #expect(cell.accessibilityChildren()?.contains { ($0 as? NSView) === cell.ejectButton } == true)
        let actionNames = (cell.accessibilityCustomActions() ?? []).map(\.name)
        #expect(actionNames.count >= 5)
        #expect(LocalizationOverride.withLanguage("de") { pane.tree.ejectAccessibilityLabel(for: drive) } == "„USB“ auswerfen")
        let english = LocalizationOverride.withLanguage("en") {
            NavigationNodeFacts.spokenCapacity(free: 4 * 1_073_741_824, total: 16 * 1_073_741_824, units: .binary, locale: Locale(identifier: "en"))
        }
        #expect(english == "4 gigabytes free of 16 gigabytes")
        let german = LocalizationOverride.withLanguage("de") {
            NavigationNodeFacts.spokenCapacity(free: 4 * 1_073_741_824, total: 16 * 1_073_741_824, units: .binary, locale: Locale(identifier: "de"))
        }
        #expect(german.contains("frei von"))
    }

    @Test func theTreeIsAnOutlineWithLevelOneSectionHeadings() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.navigationPaneSectionStyle.name: .string("headings")])
        let (_, pane) = try await pane(fixture)
        #expect(pane.outlineView.accessibilityRole() == .outline)
        let heading = try #require(pane.tree.rootNodes.first { if case .heading = $0.kind { true } else { false } })
        let index = try row(pane, heading)
        let view = try #require(pane.outlineView.view(atColumn: 0, row: index, makeIfNecessary: true) as? NavigationHeadingView)
        #expect(view.accessibilityRole() == NavigationHeadingView.headingRole)
        #expect(view.accessibilityLabel() == heading.title)
        // Through the Objective-C selector: the Swift name of the attribute getter is deprecated.
        let level = view.perform(NSSelectorFromString("accessibilityAttributeValue:"), with: NavigationHeadingView.headingLevelAttribute)?
            .takeUnretainedValue() as? Int
        #expect(level == 1)
        #expect(view.isAccessibilityExpanded() == pane.tree.isExpanded(heading.id))
        #expect(pane.outlineView(pane.outlineView, isGroupItem: try #require(pane.rowObject(heading.id))))
    }

    @Test func pinRowsOfferOpenPinMoveAndMenuActions() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await pane(fixture)
        let downloads = try node(pane, kind: .pin, title: "Downloads")
        let index = try row(pane, downloads)
        let cell = try pane.cell(of: downloads)
        let names = LocalizationOverride.withLanguage("en") { () -> [String] in
            pane.hoveredRowChanged(from: -1, to: index)
            return (cell.accessibilityCustomActions() ?? []).map(\.name)
        }
        let expected = LocalizationOverride.withLanguage("en") { () -> [String] in
            [CommandID.fileOpen, .fileOpenInNewTab, .fileOpenInNewWindow, .navMovePinUp, .navMovePinDown].map {
                AccessibleControlLabel.removingEllipsis(CommandCatalog.title(of: $0))
            } + [loc("navigationPane.accessibility.showMenu")]
        }
        for name in expected { #expect(names.contains(name), "\(name)") }
        #expect(names.count == expected.count + 1)
    }

    @Test func hiddenDisclosureTrianglesStayAccessibilityElements() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.navigationPaneDisclosureTriangles.name: .string("onHover")])
        let (_, pane) = try await pane(fixture)
        pane.outlineView.setHover(row: -1, inside: false)
        pane.hoverOrFocusChanged()
        #expect(pane.disclosureAlpha == 0)
        var triangles: [NSView] = []
        pane.outlineView.enumerateAvailableRowViews { rowView, _ in
            triangles += rowView.subviews.filter { $0.identifier == NSOutlineView.disclosureButtonIdentifier }
        }
        #expect(!triangles.isEmpty)
        #expect(triangles.allSatisfy { !$0.isHidden })
    }

    @Test func rowsShowTheModelsTooltipsAndTruncatedNamesExpand() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await pane(fixture)
        #expect(pane.outlineView.allowsExpansionToolTips)
        let downloads = try node(pane, kind: .pin, title: "Downloads")
        let cell = try pane.cell(of: downloads)
        #expect(cell.toolTip == downloads.toolTip)
        let item: Any = try #require(pane.rowObject(downloads.id))
        let tip = pane.outlineView(pane.outlineView, toolTipFor: NSCell(), rect: UnsafeMutablePointer<NSRect>.allocate(capacity: 1), tableColumn: nil,
                                   item: item, mouseLocation: .zero)
        #expect(tip == (downloads.toolTip ?? downloads.title))
        cell.frame.size.width = 40
        cell.layoutSubtreeIfNeeded()
        #expect(cell.isTitleTruncated)
    }
}
