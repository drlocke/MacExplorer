import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// A11Y-G019: localized system names ("Schreibtisch" for Desktop) carry the UI language for
/// VoiceOver on the element (`NSAccessibilityLanguageAttribute`) and on the drawn name
/// (`NSAttributedString.Key.accessibilityLanguage`); file names carry none.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct NameLanguageTests {
    /// The element's `AXLanguage` as the accessibility server reads it.
    private func axLanguage(_ element: NSObject) -> String? {
        element.perform(NSSelectorFromString("accessibilityAttributeValue:"), with: AccessibilityLanguage.attribute.rawValue)?.takeUnretainedValue() as? String
    }

    private func axAttributeNames(_ element: NSObject) -> [String] {
        (element.perform(NSSelectorFromString("accessibilityAttributeNames"))?.takeUnretainedValue() as? [String]) ?? []
    }

    /// Home with a Desktop whose displayed name is the German system name.
    private func makeFixture() async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make()
        fixture.fileSystem.add(FileItem(url: URL(filePath: fixture.home + "/Desktop", directoryHint: .isDirectory), displayName: "Schreibtisch", kind: .folder))
        fixture.files(["notes.txt"], in: "")
        return fixture
    }

    @Test func detailsNameCellsSpeakLocalizedSystemNamesInTheUILanguage() async throws {
        let fixture = try await makeFixture()
        try await fixture.open("")
        let details = try #require(fixture.details)
        LocalizationOverride.$language.withValue("de") { details.refreshVisibleRows() }
        func cell(_ name: String) throws -> NameCellView {
            let row = try #require(details.tree.firstRow(of: fixture.rowID(name)))
            return try #require(fixture.outline.view(atColumn: 0, row: row, makeIfNecessary: true) as? NameCellView)
        }
        let desktop = try cell("Desktop")
        #expect(desktop.nameLabel.stringValue == "Schreibtisch")
        #expect(desktop.accessibilityLanguageCode == "de")
        #expect(axLanguage(desktop) == "de")
        #expect(axAttributeNames(desktop).contains(AccessibilityLanguage.attribute.rawValue))
        #expect(AccessibilityLanguage.language(of: desktop.nameLabel.attributedStringValue) == "de")
        #expect(desktop.accessibilityLabel()?.hasPrefix("Schreibtisch") == true)

        let file = try cell("notes.txt")
        #expect(file.accessibilityLanguageCode == nil)
        #expect(axLanguage(file) == nil)
        #expect(!axAttributeNames(file).contains(AccessibilityLanguage.attribute.rawValue))
        #expect(AccessibilityLanguage.language(of: file.nameLabel.attributedStringValue) == nil)

        // The UI language decides: in English the same localized name is English.
        LocalizationOverride.$language.withValue("en") { details.refreshVisibleRows() }
        #expect(try cell("Desktop").accessibilityLanguageCode == "en")
    }

    @Test func iconLayoutElementsSpeakLocalizedSystemNamesInTheUILanguage() async throws {
        let fixture = try await makeFixture()
        try await fixture.openGrid("", layout: .largeIcons)
        let grid = try #require(fixture.grid)
        let desktop = try #require(grid.accessibility.element(forItem: fixture.rowID("Desktop")))
        let file = try #require(grid.accessibility.element(forItem: fixture.rowID("notes.txt")))
        LocalizationOverride.$language.withValue("de") {
            #expect(desktop.accessibilityLanguageCode == "de")
            #expect(axLanguage(desktop) == "de")
            #expect(file.accessibilityLanguageCode == nil)
            #expect(axLanguage(file) == nil)
        }
    }

    @Test func theDescriptorDecidesTheLanguageAndAppliesItToVirtualElements() {
        let desktop = FileItem(url: URL(filePath: "/Users/alex/Desktop", directoryHint: .isDirectory), displayName: "Schreibtisch", kind: .folder)
        let file = FileItem(url: URL(filePath: "/Users/alex/Desktop.txt"), kind: .file)
        LocalizationOverride.$language.withValue("de") {
            #expect(AXItemDescriptor(item: desktop).language == "de")
            #expect(AXItemDescriptor(item: file).language == nil)
            let host = NSView(frame: .zero)
            let element = VirtualAccessibilityElement(host: host, role: .cell) { .zero }
            AXItemDescriptor(item: desktop).apply(to: element)
            #expect(element.accessibilityLanguageCode == "de")
            AXItemDescriptor(item: file).apply(to: element)
            #expect(element.accessibilityLanguageCode == nil)
        }
    }
}
