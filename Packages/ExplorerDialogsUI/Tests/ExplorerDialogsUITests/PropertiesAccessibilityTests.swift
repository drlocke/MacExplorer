import AppKit
import Darwin
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// The Tags field of Properties ▸ General (PANE-119, MAC-G026).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct PropertiesTagsFieldTests {
    static let mixed = PropertiesTag(tag: FinderTag(name: "Work", color: .blue), count: 3, total: 7)
    static let common = PropertiesTag(tag: FinderTag(name: "Home", color: .none), count: 7, total: 7)

    @Test func mixedTokensSayOnHowManyItemsTheyAre() {
        withLanguage("en") {
            let token = TagTokenButton(tag: Self.mixed)
            #expect(token.toolTip == "On 3 of 7 items")
            #expect(token.accessibilityValue() as? String == "On 3 of 7 items")
            #expect(token.accessibilityLabel() == "Work")
            #expect(token.accessibilityRole() == .button)
            #expect(TagTokenButton(tag: PropertiesTag(tag: FinderTag(name: "A"), count: 1, total: 1)).toolTip == nil)
        }
        withLanguage("de") {
            #expect(TagTokenButton(tag: Self.mixed).toolTip == "Bei 3 von 7 Objekten")
            #expect(TagTokenButton(tag: PropertiesTag(tag: FinderTag(name: "A"), count: 1, total: 2)).toolTip == "Bei 1 von 2 Objekten")
        }
    }

    @Test func theTokenMenuOffersAddToAllItemsOnlyForMixedTags() {
        let editor = TagEditorView(width: 280)
        var added: [FinderTag] = []
        var removed: [String] = []
        editor.onAdd = { added.append($0) }
        editor.onRemove = { removed.append($0) }
        editor.show([Self.mixed, Self.common])
        #expect(editor.tokens.map(\.title) == ["Work", "Home"])
        let mixedMenu = withLanguage("en") { editor.menu(for: Self.mixed) }
        #expect(mixedMenu?.items.map(\.title) == ["Add to All Items", "Remove from All Items"], "MAC-G026")
        let commonMenu = withLanguage("en") { editor.menu(for: Self.common) }
        #expect(commonMenu?.items.map(\.title) == ["Remove from All Items"])
        let single = withLanguage("en") { editor.menu(for: PropertiesTag(tag: FinderTag(name: "Solo"), count: 1, total: 1)) }
        #expect(single?.items.map(\.title) == ["Remove"], "one item: plain Remove")
        if let item = mixedMenu?.items.first, let action = item.action {
            NSApplication.shared.sendAction(action, to: item.target, from: item)
        }
        #expect(added == [Self.mixed.tag])
        if let item = commonMenu?.items.first, let action = item.action {
            NSApplication.shared.sendAction(action, to: item.target, from: item)
        }
        #expect(removed == ["Home"])
        editor.tokens.first?.keyDown(with: keyEvent("\u{7f}", keyCode: 51))
        #expect(removed == ["Home", "Work"])
    }

    @Test func typedTagsUseTheRegistryColourAndCompleteKnownNames() {
        let editor = TagEditorView(width: 280)
        editor.knownTags = [FinderTag(name: "Urgent", color: .red), FinderTag(name: "Upcoming", color: .green), FinderTag(name: "Work", color: .blue)]
        var added: [FinderTag] = []
        editor.onAdd = { added.append($0) }
        editor.show([Self.mixed])
        editor.inputField.stringValue = "  urgent "
        _ = editor.inputField.sendAction(editor.inputField.action, to: editor.inputField.target)
        #expect(added == [FinderTag(name: "Urgent", color: .red)])
        #expect(editor.inputField.stringValue.isEmpty)
        editor.add(named: "Brand new")
        #expect(added.last == FinderTag(name: "Brand new"))
        let textView = NSTextView()
        textView.string = "u"
        var index = 0
        let completions = editor.control(editor.inputField, textView: textView, completions: [], forPartialWordRange: NSRange(location: 0, length: 1),
                                         indexOfSelectedItem: &index)
        #expect(completions == ["Urgent", "Upcoming"])
        textView.string = "w"
        #expect(editor.control(editor.inputField, textView: textView, completions: [], forPartialWordRange: NSRange(location: 0, length: 1),
                               indexOfSelectedItem: &index).isEmpty)
    }

    @Test func tokensAndTheFieldFormOneKeyViewLoop() {
        let editor = TagEditorView(width: 120)
        editor.show([Self.mixed, Self.common, PropertiesTag(tag: FinderTag(name: "Third"), count: 7, total: 7)])
        #expect(editor.tokens[0].nextKeyView === editor.tokens[1])
        #expect(editor.tokens[2].nextKeyView === editor.inputField)
        #expect(editor.intrinsicContentSize.height > 24)
        #expect(editor.accessibilityRole() == .group)
    }
}

/// VoiceOver structure of the Properties windows (A11Y-G015).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct PropertiesAccessibilityTests {
    @Test func everyLabelledValueIsPairedWithItsLabel() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/notes.txt")
        let controller = try await fixture.open([url])
        let content = try #require(controller.window?.contentView)
        let forms = content.descendants.compactMap { $0 as? FormGridView }
        #expect(!forms.isEmpty)
        var checked = 0
        for form in forms {
            for identifier in form.rowOrder {
                guard let row = form.rows[identifier], let label = row.labelField else { continue }
                #expect(row.value.accessibilityTitleUIElement() as? NSTextField === label, "row \(identifier)")
                #expect(!label.isAccessibilityElement())
                #expect(!(row.value.accessibilityLabel() ?? "").isEmpty, "row \(identifier) has a spoken label")
                checked += 1
            }
        }
        #expect(checked > 5)
    }

    @Test func sectionHeadingsAreHeadingsAndTheTabsAreATabGroup() async throws {
        let fixture = try await PropertiesFixture.make()
        let folder = fixture.folder("Documents/Project")
        let controller = try await fixture.open([folder])
        #expect(controller.tabView.accessibilityRole() == .tabGroup)
        let headings = controller.tabView.tabViewItems.flatMap { ($0.view?.descendants ?? []).compactMap { $0 as? HeadingLabel } }
        #expect(!headings.isEmpty)
        for heading in headings {
            #expect(heading.accessibilityRole()?.rawValue == "AXHeading")
            #expect(heading.accessibilityHeadingLevel == 2)
        }
    }

    @Test func applyingAnnouncesThatTheChangesWereApplied() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/notes.txt")
        let controller = try await fixture.open([url])
        controller.model.changes.hidden = true
        #expect(await controller.apply() == .applied)
        #expect(fixture.base.announcements.contains { $0.0 == loc("accessibility.properties.changesApplied") })
    }

    // MARK: A11Y-G001

    @Test func everyTabHasItsLanguageIndependentIdentifier() async throws {
        let fixture = try await PropertiesFixture.make()
        let folder = fixture.folder("Documents/Project")
        func identifiers(_ language: String) async throws -> [String] {
            let controller = try await inLanguage(language) { try await fixture.open([folder]) }
            let identifiers = controller.tabView.tabViewItems.compactMap { $0.view?.accessibilityIdentifier() }
            controller.cancel()
            return identifiers
        }
        let english = try await identifiers("en")
        let german = try await identifiers("de")
        #expect(english == german, "identifiers are never localized")
        #expect(english == [AccessibilityIdentifier.propertiesTab(.general), "properties.tab.sharing", AccessibilityIdentifier.propertiesTab(.security),
                            AccessibilityIdentifier.propertiesTab(.versions), AccessibilityIdentifier.propertiesTab(.customize)])
        let alias = try await fixture.open([fixture.file("Desktop/Report alias", kind: .alias)])
        let aliasIdentifiers = alias.tabView.tabViewItems.compactMap { $0.view?.accessibilityIdentifier() }
        #expect(aliasIdentifiers.contains(AccessibilityIdentifier.propertiesTab(.alias)))
        let volume = VolumePropertiesTests.volume()
        try await fixture.setVolumes([volume])
        fixture.fileSystem.addFolder("/Volumes/Photos")
        let drive = try await fixture.open([volume.mountPoint])
        #expect(drive.tabView.tabViewItems.first?.view?.accessibilityIdentifier() == AccessibilityIdentifier.propertiesTab(.volume))
    }

    // MARK: A11Y-G122

    /// A real PNG at a fixture path with an optional Finder comment (the metadata is read from
    /// the file).
    private func picture(_ fixture: PropertiesFixture, _ relative: String, comment: String?) throws -> URL {
        let url = fixture.file(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let bitmap = NSBitmapImageRep(cgImage: TestImages.solid(pixels: 8))
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)
        if let comment {
            let data = try PropertyListSerialization.data(fromPropertyList: comment, format: .binary, options: 0)
            let result = data.withUnsafeBytes { setxattr(url.path(percentEncoded: false), "com.apple.metadata:kMDItemFinderComment", $0.baseAddress, data.count, 0, 0) }
            #expect(result == 0, "the Finder comment is written")
        }
        return url
    }

    @Test func thePropertiesHeaderReadsThePicturesOwnDescription() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = try picture(fixture, "Pictures/beach.png", comment: "Two people on a beach at sunset")
        let english = try await inLanguage("en") { try await fixture.open([url]) }
        let tab = try #require(english.tab(.general) as? GeneralTab)
        await tab.waitForIcon()
        #expect(tab.iconView.accessibilityRole() == .image, "the header picture stays an image element")
        #expect(tab.iconView.accessibilityLabel() == "Photo, beach.png, “Two people on a beach at sunset”")
        english.cancel()
        let german = try await inLanguage("de") { try await fixture.open([url]) }
        let germanTab = try #require(german.tab(.general) as? GeneralTab)
        await germanTab.waitForIcon()
        #expect(germanTab.iconView.accessibilityLabel() == "Foto, beach.png, „Two people on a beach at sunset“")
    }

    @Test func aPictureWithoutDescriptionAndOtherFilesKeepThePlainIconLabel() async throws {
        let fixture = try await PropertiesFixture.make()
        let plain = try picture(fixture, "Pictures/plain.png", comment: nil)
        let controller = try await inLanguage("en") { try await fixture.open([plain]) }
        let tab = try #require(controller.tab(.general) as? GeneralTab)
        await tab.waitForIcon()
        #expect(tab.iconView.accessibilityLabel() == "Icon")
        let text = fixture.file("Documents/notes.txt")
        let other = try await inLanguage("en") { try await fixture.open([text]) }
        let otherTab = try #require(other.tab(.general) as? GeneralTab)
        await otherTab.waitForIcon()
        #expect(otherTab.iconView.accessibilityLabel() == "Icon", "only pictures are described")
    }

    @Test func accessibilityTextsAreLocalized() {
        withLanguage("de") {
            #expect(loc("accessibility.properties.changesApplied") == "Änderungen übernommen")
        }
        withLanguage("en") {
            #expect(loc("accessibility.properties.changesApplied") == "Changes applied")
        }
    }
}

/// Properties ▸ General ▸ Advanced… (PANE-115, PANE-116, PANE-117).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct AdvancedAttributesSheetTests {
    private func sheet(_ fixture: PropertiesFixture, _ urls: [URL]) async throws -> (PropertiesWindowController, AdvancedAttributesSheet) {
        let controller = try await fixture.open(urls)
        let general = try #require(controller.tab(.general) as? GeneralTab)
        return (controller, AdvancedAttributesSheet(context: general.context))
    }

    private func run(_ sheet: AdvancedAttributesSheet, _ fixture: PropertiesFixture, pressing button: NSButton) async throws -> Bool {
        let run = Task { await sheet.run() }
        try await eventuallyOnMain("sheet shown") { fixture.host.visible.contains { $0.window === sheet.window } }
        button.performClick(nil)
        return await run.value
    }

    @Test func okRecordsOnlyTheChangedChoices() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/notes.txt")
        let (controller, sheet) = try await sheet(fixture, [url])
        #expect(sheet.backupBox.state == .on)
        #expect(sheet.compressBox.state == .off)
        #expect(!sheet.encryptBox.isEnabled)
        sheet.backupBox.performClick(nil)
        #expect(sheet.backupBox.state == .off)
        #expect(try await run(sheet, fixture, pressing: sheet.okButton))
        #expect(controller.model.changes.excludedFromBackup == true)
        #expect(controller.model.changes.compressed == nil)
        #expect(controller.model.changes.spotlightIndexing == nil)
        #expect(controller.applyButton.isEnabled)
    }

    @Test func foldersOfferAnEncryptedDiskImage() async throws {
        let fixture = try await PropertiesFixture.make()
        let folder = fixture.folder("Secrets")
        var payloads: [CommandPayload?] = []
        fixture.app.commands.register(BlockCommandHandler([.driveNewDiskImageFromFolder]) { _, context in
            payloads.append(context.payload)
            return .performed
        })
        let file = try await sheet(fixture, [fixture.file("Documents/a.txt")]).1
        #expect(file.encryptedImageButton.isHidden)
        let (_, advanced) = try await sheet(fixture, [folder])
        #expect(!advanced.encryptedImageButton.isHidden)
        #expect(advanced.encryptedImageButton.isEnabled)
        let run = Task { await advanced.run() }
        try await eventuallyOnMain("sheet shown") { fixture.host.visible.contains { $0.window === advanced.window } }
        advanced.encryptedImageButton.performClick(nil)
        #expect(await run.value == false)
        try await eventuallyOnMain("command ran") { payloads.count == 1 }
        #expect(payloads.first == AdvancedAttributesSheet.encryptedImagePayload)
    }

    @Test func cancelChangesNothing() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/notes.txt")
        let (controller, sheet) = try await sheet(fixture, [url])
        sheet.compressBox.performClick(nil)
        #expect(sheet.compressBox.state == .on)
        #expect(!(try await run(sheet, fixture, pressing: sheet.cancelButton)))
        #expect(controller.model.changes == PropertiesChanges())
    }

    @Test func compressionBecomesACompressionJob() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/notes.txt")
        let (controller, sheet) = try await sheet(fixture, [url])
        sheet.compressBox.performClick(nil)
        #expect(try await run(sheet, fixture, pressing: sheet.okButton))
        #expect(controller.model.changes.compressed == true)
        let apply = Task { await controller.apply() }
        try await fixture.waitForIntents(1)
        #expect(fixture.intents.contains { $0.summary.hasPrefix("job") })
        #expect(try await fixture.finishJobs(of: apply) == .applied)
    }

    @Test func startupVolumeItemsLinkToTheSpotlightSettings() async throws {
        let fixture = try await PropertiesFixture.make()
        let folder = fixture.folder("Documents/Project")
        let (_, sheet) = try await sheet(fixture, [folder])
        #expect(sheet.indexingBox.isHidden)
        #expect(!sheet.spotlightSettingsButton.isHidden)
        sheet.spotlightSettingsButton.performClick(nil)
        #expect(fixture.openedURLs.last == AdvancedAttributesSheet.spotlightSettingsURL)
        #expect(sheet.indexedValue.stringValue == loc("properties.advanced.indexedYes"))
    }

    @Test func noindexFoldersAreReportedAsNotIndexed() async throws {
        let fixture = try await PropertiesFixture.make()
        fixture.folder("Documents/Cache.noindex")
        let url = fixture.file("Documents/Cache.noindex/data.bin")
        let (_, sheet) = try await sheet(fixture, [url])
        #expect(sheet.indexedValue.stringValue == loc("properties.advanced.indexedNo"))
    }

    @Test func severalItemsWithDifferentStatesStartMixed() async throws {
        let fixture = try await PropertiesFixture.make()
        let a = fixture.file("Documents/a.txt")
        let b = fixture.file("Documents/b.txt", flags: [.excludedFromBackup])
        let (controller, sheet) = try await sheet(fixture, [a, b])
        #expect(sheet.backupBox.allowsMixedState)
        #expect(sheet.backupBox.state == .mixed)
        #expect(try await run(sheet, fixture, pressing: sheet.okButton))
        #expect(controller.model.changes.excludedFromBackup == nil)
    }
}
