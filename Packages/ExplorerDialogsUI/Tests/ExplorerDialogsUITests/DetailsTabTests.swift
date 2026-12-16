import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerDialogsUI

/// Properties ▸ Details (PANE-127, PANE-128, PANE-129, PANE-143).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct DetailsTabTests {
    private func detailsTab(_ fixture: PropertiesFixture, urls: [URL]) async throws -> (PropertiesWindowController, DetailsTab) {
        let controller = try await inLanguage("en") { try await fixture.open(urls) }
        let tab = try #require(controller.tab(.details) as? DetailsTab)
        await inLanguage("en") { await tab.pendingLoad?.value }
        return (controller, tab)
    }

    /// A11Y-G083: a read-only value longer than its column (a Word document's MIME type at a
    /// large text size) ends with "…" and shows its whole text as tooltip instead of being cut
    /// off; editable values still scroll while they are edited.
    @Test func aLongReadOnlyValueTruncatesWithItsTextAsTooltip() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/report.docx")
        var item = try await fixture.fileSystem.item(at: url)
        item.contentType = UTType(filenameExtension: "docx")
        fixture.fileSystem.add(item)
        let (_, tab) = try await detailsTab(fixture, urls: [url])
        let index = try #require(tab.rows.firstIndex { $0.value.hasPrefix("application/vnd.openxmlformats") }, "the MIME type row")
        let column = try #require(tab.tableView.tableColumns.firstIndex { $0.identifier.rawValue == "value" })
        let field = try #require(tab.tableView(tab.tableView, viewFor: tab.tableView.tableColumns[column], row: index) as? NSTextField)
        #expect(!field.isEditable)
        #expect(field.lineBreakMode == .byTruncatingTail)
        #expect(field.cell?.isScrollable == false)
        #expect(field.toolTip == tab.rows[index].value)
        if let editable = tab.rows.firstIndex(where: { $0.field != nil && !$0.isHeading }),
           let editField = tab.tableView(tab.tableView, viewFor: tab.tableView.tableColumns[column], row: editable) as? NSTextField {
            #expect(editField.isEditable)
            #expect(editField.cell?.isScrollable == true, "an editable value scrolls while it is edited")
        }
    }

    @Test func rowsAreGroupedUnderTheSectionHeadingsInOrder() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Pictures/photo.jpg")
        fixture.fakes.metadata.setValues([.title: .string("Harbour"), .cameraMaker: .string("Leica"), .dimensions: .dimensions(width: 4000, height: 3000)],
                                         for: url.path)
        let (_, tab) = try await detailsTab(fixture, urls: [url])
        let headings = tab.rows.filter(\.isHeading).map(\.kind)
        let sections = headings.compactMap { kind -> PropertiesDetailsSection? in
            if case .heading(let section) = kind { return section }
            return nil
        }
        let positions = sections.map { PropertiesDetailsSection.allCases.firstIndex(of: $0) ?? -1 }
        #expect(positions == positions.sorted())
        #expect(sections.first == .description)
        let title = try #require(tab.rows.first { $0.key == .title })
        #expect(title.value == "Harbour")
        #expect(title.field == .title)
        #expect(tab.rows.contains { $0.key == .cameraMaker && $0.value == "Leica" })
    }

    @Test func moreSpotlightListsTheOtherAttributesRawAndReadOnly() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Movies/clip.mov")
        let known = try #require(PropertyCatalog.all.flatMap(\.spotlightAttributes).first)
        fixture.dataSource.setSpotlightAttributes([
            SpotlightAttribute(name: "kMDItemExampleCodecs", value: .list([.text("H.264"), .text("AAC")])),
            SpotlightAttribute(name: known, value: .text("already shown")),
            SpotlightAttribute(name: "_kMDItemPrivate", value: .text("hidden")),
            SpotlightAttribute(name: "kMDItemExampleBitRate", value: .number(128.5)),
            SpotlightAttribute(name: "kMDItemExampleFlag", value: .flag(true)),
            SpotlightAttribute(name: "kMDItemExampleDate", value: .date(Date(timeIntervalSinceReferenceDate: 800_000_000))),
        ], for: url)
        let (_, tab) = try await detailsTab(fixture, urls: [url])
        #expect(!DetailsRowBuilder.catalogSpotlightAttributes.contains("kMDItemExampleCodecs"))
        let heading = try #require(tab.rows.firstIndex { $0.kind == .heading(.spotlight) })
        #expect(heading == tab.rows.count - 5)
        let raw = tab.rows[(heading + 1)...]
        #expect(raw.map(\.title) == ["kMDItemExampleBitRate", "kMDItemExampleCodecs", "kMDItemExampleDate", "kMDItemExampleFlag"])
        #expect(raw.allSatisfy { $0.field == nil })
        #expect(raw.first { $0.title == "kMDItemExampleCodecs" }?.value == "H.264; AAC")
        let locale = withLanguage("en") { fixture.base.environment.formatter.locale }
        #expect(raw.first { $0.title == "kMDItemExampleBitRate" }?.value == 128.5.formatted(.number.precision(.fractionLength(0...4)).locale(locale)))
        #expect(!tab.rows.contains { $0.title == known && $0.value == "already shown" })
        #expect(withLanguage("de") { PropertiesDetailsSection.spotlight.title } == "Weitere (Spotlight)")
    }

    @Test func severalItemsHaveNoSpotlightSection() async throws {
        let fixture = try await PropertiesFixture.make()
        let a = fixture.file("Movies/a.mov")
        let b = fixture.file("Movies/b.mov")
        fixture.dataSource.setSpotlightAttributes([SpotlightAttribute(name: "kMDItemExampleCodecs", value: .text("H.264"))], for: a)
        let (_, tab) = try await detailsTab(fixture, urls: [a, b])
        #expect(!tab.rows.contains { $0.kind == .heading(.spotlight) })
    }

    @Test func editsAreValidatedAndRecorded() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Music/song.mp3")
        let (controller, tab) = try await detailsTab(fixture, urls: [url])
        tab.enter("20x6", for: .year)
        #expect(controller.model.changes.details[.year] == nil)
        #expect(!tab.messageLabel.isHidden)
        #expect(tab.messageLabel.stringValue == loc("properties.details.invalidYear"))
        tab.enter("2026", for: .year)
        #expect(controller.model.changes.details[.year] == .year(2026))
        #expect(tab.messageLabel.isHidden)
        tab.enter("3/x", for: .track)
        #expect(controller.model.changes.details[.track] == nil)
        tab.enter("3/12", for: .track)
        #expect(controller.model.changes.details[.track] == .track(TrackNumber(number: 3, total: 12)))
        tab.enter("Anna; Ben", for: .authors)
        #expect(controller.model.changes.details[.authors] == .authors(["Anna", "Ben"]))
        #expect(await controller.apply() == .applied)
        guard case .writeProperties(_, let changes)? = fixture.intents.last else {
            Issue.record("details are written as one job")
            return
        }
        #expect(Set(changes.map(\.field)) == [.year, .track, .authors])
    }

    @Test func validationMessagesAreLocalized() {
        withLanguage("de") {
            #expect(loc("properties.details.invalidYear") == "Gib ein Jahr mit höchstens vier Ziffern ein.")
            #expect(loc("properties.details.multipleValues") == "Mehrere Werte")
        }
        #expect(DetailsRowBuilder.change(for: .year, text: "12345", locale: Locale(identifier: "en"), timeZone: .gmt) == .failure(.year))
        #expect(DetailsRowBuilder.change(for: .title, text: "  ", locale: Locale(identifier: "en"), timeZone: .gmt) == .success(.title(nil)))
        #expect(DetailsRowBuilder.change(for: .dateTaken, text: "not a date", locale: Locale(identifier: "en"), timeZone: .gmt) == .failure(.date))
    }

    @Test func readOnlyFormatsHaveNoEditableRows() async throws {
        let fixture = try await PropertiesFixture.make()
        fixture.dataSource.setWritableFields([])
        let url = fixture.file("Documents/data.bin")
        fixture.fakes.metadata.setValues([.title: .string("Blob")], for: url.path)
        let (_, tab) = try await detailsTab(fixture, urls: [url])
        #expect(tab.rows.allSatisfy { $0.field == nil })
        #expect(tab.rows.contains { $0.key == .title && $0.value == "Blob" })
    }

    @Test func differentValuesShowMultipleValuesAndOneEditWritesBoth() async throws {
        let fixture = try await PropertiesFixture.make()
        let a = fixture.file("Pictures/a.jpg")
        let b = fixture.file("Pictures/b.jpg")
        fixture.fakes.metadata.setValues([.title: .string("One")], for: a.path)
        fixture.fakes.metadata.setValues([.title: .string("Two")], for: b.path)
        let (controller, tab) = try await detailsTab(fixture, urls: [a, b])
        let title = try #require(tab.rows.first { $0.key == .title })
        #expect(title.isMixed)
        tab.enter("Harbour", for: .title)
        #expect(await controller.apply() == .applied)
        guard case .writeProperties(let targets, let changes)? = fixture.intents.last else {
            Issue.record("one job for both files")
            return
        }
        #expect(targets.count == 2)
        #expect(changes == [.title("Harbour")])
    }

    @Test func copyPutsPropertyValueLinesOnThePasteboard() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Pictures/photo.jpg")
        fixture.fakes.metadata.setValues([.title: .string("Harbour"), .subject: .string("Boats")], for: url.path)
        let (_, tab) = try await detailsTab(fixture, urls: [url])
        let rows = IndexSet(tab.rows.indices.filter { [.title, .subject].contains(tab.rows[$0].key) })
        tab.tableView.selectRowIndexes(rows, byExtendingSelection: false)
        tab.copySelection()
        let text = fixture.base.testPasteboard.pasteboard.string(forType: .string) ?? ""
        let titleName = withLanguage("en") { PropertyCatalog.descriptor(for: .title)?.title ?? "" }
        #expect(text.contains("\(titleName): Harbour"))
        #expect(text.split(separator: "\n").count == 2)
    }

    @Test func ratingControlIsAnAdjustableSlider() {
        let control = RatingControl(frame: .zero)
        #expect(control.accessibilityRole() == .slider)
        var reported: [Int] = []
        control.onChange = { reported.append($0) }
        #expect(control.accessibilityPerformIncrement())
        #expect(control.accessibilityPerformIncrement())
        #expect(control.stars == 2)
        control.set(9)
        #expect(control.stars == 5)
        #expect(control.accessibilityPerformDecrement())
        #expect(reported == [1, 2, 5, 4])
        #expect(control.accessibilityValue() as? String == ValueFormatter(options: .init(locale: LocalizationOverride.formattingLocale)).ratingString(4))
    }

    @Test func removePropertiesSubmitsOneJob() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Pictures/photo.jpg")
        let (controller, tab) = try await detailsTab(fixture, urls: [url])
        let sheet = RemovePropertiesSheet(context: tab.context, items: tab.loadedItems)
        await sheet.pendingLoad?.value
        #expect(sheet.fields.contains(.location))
        #expect(!sheet.okButton.isEnabled)
        sheet.setChecked(true, field: .location)
        sheet.setChecked(true, field: .whereFrom)
        #expect(sheet.okButton.isEnabled)
        let run = Task { await sheet.run() }
        try await eventuallyOnMain("sheet shown") { fixture.host.visible.contains { $0.window === sheet.window } }
        sheet.okButton.performClick(nil)
        #expect(await run.value)
        try await fixture.waitForIntents(1)
        try await eventuallyOnMain("job submitted") { !fixture.base.center.activeJobs.isEmpty }
        guard case .job(let job)? = fixture.intents.last, let remove = job as? RemovePropertiesJob else {
            Issue.record("a RemovePropertiesJob")
            return
        }
        #expect(remove.mode == .remove([.location, .whereFrom]))
        _ = controller
    }

    @Test func copyModeCreatesACleanCopy() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Pictures/photo.jpg")
        let (_, tab) = try await detailsTab(fixture, urls: [url])
        let sheet = RemovePropertiesSheet(context: tab.context, items: tab.loadedItems)
        await sheet.pendingLoad?.value
        sheet.copyRadio.performClick(nil)
        #expect(sheet.okButton.isEnabled)
        let run = Task { await sheet.run() }
        try await eventuallyOnMain("sheet shown") { fixture.host.visible.contains { $0.window === sheet.window } }
        sheet.okButton.performClick(nil)
        #expect(await run.value)
        try await fixture.waitForIntents(1)
        try await eventuallyOnMain("job submitted") { !fixture.base.center.activeJobs.isEmpty }
        guard case .job(let job)? = fixture.intents.last, let remove = job as? RemovePropertiesJob else {
            Issue.record("a RemovePropertiesJob")
            return
        }
        #expect(remove.mode == .copyWithAllRemoved)
    }
}
