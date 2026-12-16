import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// The localization review of every Properties tab (PANE-165): in German no English string is
/// shown, with double-length German texts no label, button or pop-up is clipped without a
/// tooltip, and with a right-to-left layout the forms mirror (labels on the right).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct PropertiesLocalizationReviewTests {
    /// The English texts of every catalog that have a different German text (a German window
    /// that shows one of them shows an untranslated string).
    static func englishOnlyTexts() throws -> Set<String> {
        let entries = try OpsCatalogTests.catalogEntries()
        let german = Set(entries.map(\.german))
        return Set(entries.filter { $0.english != $0.german && !$0.english.contains("%") }.map(\.english)).subtracting(german)
    }

    /// The windows under review: a file, a folder and a volume, opened in `language`.
    private func windows(_ fixture: PropertiesFixture, language: String) async throws -> [(String, PropertiesWindowController)] {
        let file = fixture.file("Documents/Quarterly Report.txt", typeDescription: "Plain Text")
        let folder = fixture.folder("Projects")
        var volume = FakeVolumeEvents.volume(name: "Photos", mountPoint: "/Volumes/Photos", uuid: "IMG-1", kind: .diskImage)
        volume.bsdName = "disk5s1"
        volume.capacity = VolumeCapacity(total: 1_000_000_000, available: 400_000_000, availableForImportantUsage: 400_000_000)
        fixture.dataSource.setDisks([VolumeTabsTests.imageDisk], for: volume)
        try await fixture.setVolumes([volume])
        fixture.fileSystem.addFolder(volume.mountPoint.path(percentEncoded: false))
        var result: [(String, PropertiesWindowController)] = []
        for (name, url) in [("file", file), ("folder", folder), ("volume", volume.mountPoint)] {
            let controller = try await inLanguage(language) { try await fixture.open([url]) }
            for tab in controller.tabs {
                if let volumeTab = tab as? VolumeGeneralTab { await volumeTab.pendingQuotaLoad?.value }
                if let versions = tab as? PreviousVersionsTab { await versions.pendingLoad?.value }
                if let customize = tab as? CustomizeTab { await customize.pendingLoad?.value }
            }
            // Asynchronous loads may have refreshed outside the language; refresh every tab in it.
            inLanguageSync(language) {
                for tab in controller.tabs { tab.modelDidChange(.entries) }
                controller.updateTabViewSize()
            }
            result.append((name, controller))
        }
        return result
    }

    /// The visible views of a tree (a hidden ancestor hides its subtree).
    static func visibleViews(in view: NSView) -> [NSView] {
        guard !view.isHidden else { return [] }
        return [view] + view.subviews.flatMap { visibleViews(in: $0) }
    }

    /// The texts a view shows.
    static func texts(of view: NSView) -> [String] {
        switch view {
        case let popUp as NSPopUpButton: popUp.itemTitles
        case let button as NSButton: [button.title]
        case let field as NSTextField: [field.stringValue]
        default: []
        }
    }

    /// Whether a control is narrower than its text (wrapping labels and truncating values with a
    /// tooltip are fine).
    static func isClipped(_ view: NSView) -> Bool {
        guard let control = view as? NSControl, control.toolTip?.isEmpty != false, control.frame.width > 0 else { return false }
        if let field = control as? NSTextField {
            guard !field.stringValue.isEmpty, field.cell?.wraps == false, !field.isEditable else { return false }
        } else if let button = control as? NSButton {
            guard !button.title.isEmpty || button is NSPopUpButton else { return false }
        } else {
            return false
        }
        let needed = control.intrinsicContentSize.width
        return needed != NSView.noIntrinsicMetric && needed > control.frame.width + 1
    }

    /// Runs `check` on every tab's content while it is selected and laid out.
    private func forEachTab(of controller: PropertiesWindowController, _ check: (PropertiesTabID, NSView) -> Void) {
        for id in controller.tabIDs {
            controller.select(id)
            guard let content = controller.tab(id)?.contentView else { continue }
            controller.window?.contentView?.layoutSubtreeIfNeeded()
            check(id, content)
        }
    }

    @Test func theGermanTabsShowNoEnglishString() async throws {
        let fixture = try await PropertiesFixture.make()
        let englishOnly = try Self.englishOnlyTexts()
        var findings: [String] = []
        for (name, controller) in try await windows(fixture, language: "de") {
            for tab in controller.tabs where englishOnly.contains(OpsCatalogTests.normalized(tab.title)) { findings.append("\(name) tab “\(tab.title)”") }
            forEachTab(of: controller) { id, content in
                for view in Self.visibleViews(in: content) {
                    for text in Self.texts(of: view) where englishOnly.contains(OpsCatalogTests.normalized(text)) {
                        findings.append("\(name)/\(id.rawValue): “\(text)” (\(view.accessibilityIdentifier()))")
                    }
                }
            }
            for text in [controller.okButton.title, controller.cancelButton.title, controller.applyButton.title]
                where englishOnly.contains(OpsCatalogTests.normalized(text)) {
                findings.append("\(name) button “\(text)”")
            }
        }
        #expect(findings.isEmpty, "English in the German Properties: \(findings)")
    }

    @Test func doubleLengthGermanIsNotClipped() async throws {
        let fixture = try await PropertiesFixture.make()
        var findings: [String] = []
        for (name, controller) in try await windows(fixture, language: "de") {
            // Pseudo-localization: every label, button and menu item says its text twice.
            for tab in controller.tabs {
                for view in Self.visibleViews(in: tab.contentView) {
                    switch view {
                    case let popUp as NSPopUpButton:
                        for item in popUp.itemArray where !item.title.isEmpty { item.title += " " + item.title }
                    case let button as NSButton where !button.title.isEmpty:
                        button.title += " " + button.title
                    case let field as NSTextField where !field.isEditable && !field.stringValue.isEmpty:
                        field.stringValue += " " + field.stringValue
                    default:
                        break
                    }
                }
            }
            controller.updateTabViewSize()
            forEachTab(of: controller) { id, content in
                for view in Self.visibleViews(in: content) where Self.isClipped(view) {
                    findings.append("\(name)/\(id.rawValue): \(type(of: view)) “\(Self.texts(of: view).first ?? "")” "
                                    + "\(Int(view.frame.width)) < \(Int(view.intrinsicContentSize.width))")
                }
            }
        }
        #expect(findings.isEmpty, "clipped without a tooltip: \(findings)")
    }

    @Test func rightToLeftMirrorsTheForms() async throws {
        let fixture = try await PropertiesFixture.make()
        var checked = 0
        for (name, controller) in try await windows(fixture, language: "en") {
            // A right-to-left layout is decided before the first layout pass (the app's writing
            // direction): fresh tabs of the window get it on every view, then they are laid out.
            for tab in PropertiesTabFactory.tabs(for: controller.model, context: controller.context) {
                let content = tab.contentView
                for view in Self.visibleViews(in: content) { view.userInterfaceLayoutDirection = .rightToLeft }
                let container = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 900))
                container.userInterfaceLayoutDirection = .rightToLeft
                content.translatesAutoresizingMaskIntoConstraints = false
                container.addSubview(content)
                NSLayoutConstraint.activate([content.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                                             content.topAnchor.constraint(equalTo: container.topAnchor)])
                container.layoutSubtreeIfNeeded()
                for form in Self.visibleViews(in: content).compactMap({ $0 as? FormGridView }) {
                    for row in form.rowOrder.compactMap({ form.rows[$0] }) {
                        guard let label = row.labelField, !label.isHiddenOrHasHiddenAncestor, !row.value.isHiddenOrHasHiddenAncestor,
                              row.value.frame.width > 0 else { continue }
                        let labelFrame = container.convert(label.frame, from: label.superview)
                        let valueFrame = container.convert(row.value.frame, from: row.value.superview)
                        #expect(labelFrame.minX >= valueFrame.maxX - 1, "\(name)/\(tab.tabID.rawValue)/\(row.identifier): the label stands right of its value")
                        checked += 1
                    }
                }
            }
        }
        #expect(checked >= 20, "\(checked) form rows checked")
    }
}
