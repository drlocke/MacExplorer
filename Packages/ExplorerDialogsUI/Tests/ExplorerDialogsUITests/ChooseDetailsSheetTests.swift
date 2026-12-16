import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// Choose Details (VIEW-022, A11Y-G044).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct ChooseDetailsSheetTests {
    static let columns = [ColumnSetting(.name, width: 250), ColumnSetting(.dateModified, width: 130), ColumnSetting(.type, width: 140),
                          ColumnSetting(.size, width: 90)]

    static func request() -> ChooseDetailsRequest {
        ChooseDetailsRequest(location: .folder(URL(filePath: "/Users/alex/Documents", directoryHint: .isDirectory)), columns: columns)
    }

    @Test func checkedColumnsComeFirstInOrderThenTheRestAlphabetically() {
        let model = withLanguage("en") { ChooseDetailsModel(location: Self.request().location, columns: Self.columns, locale: Locale(identifier: "en")) }
        let leading = model.rows.prefix(4).map { $0.key }
        #expect(leading == [.name, .dateModified, .type, .size])
        #expect(model.rows.prefix(4).allSatisfy { $0.isChecked })
        let rest = model.rows.dropFirst(4)
        #expect(rest.allSatisfy { !$0.isChecked })
        let titles = rest.map(\.title)
        let collation = NaturalCompare(numeric: true, locale: Locale(identifier: "en"))
        #expect(zip(titles, titles.dropFirst()).allSatisfy { collation.compare($0, $1) != .orderedDescending })
        #expect(model.row(.name)?.isLocked == true)
    }

    /// DEV-125: like the column header menu, Choose Details offers the Git columns inside a Git
    /// repository and the cloud columns in iCloud Drive or a File Provider domain, and neither in
    /// an ordinary folder.
    @Test func theLocationContextOffersTheGitAndCloudColumns() {
        let gitColumns: Set<PropertyKey> = [.gitStatus, .gitLastCommitMessage, .gitLastCommitDate]
        let cloudColumns: Set<PropertyKey> = [.cloudStatus, .availabilityStatus]
        let plain = Set(ChooseDetailsSheet(request: Self.request()).model.rows.map(\.key))
        #expect(plain.isDisjoint(with: gitColumns), "an ordinary folder offers no Git columns")
        #expect(plain.isDisjoint(with: cloudColumns), "an ordinary folder offers no cloud columns")

        var git = Self.request()
        git.locationContext = PropertyCatalog.LocationContext(isInsideGitRepository: true)
        let gitSheet = ChooseDetailsSheet(request: git)
        let inRepository = Set(gitSheet.model.rows.map(\.key))
        #expect(inRepository.isSuperset(of: gitColumns))
        #expect(inRepository.isDisjoint(with: cloudColumns))
        #expect(gitSheet.model.rows.prefix(4).map(\.key) == [.name, .dateModified, .type, .size], "the current columns still come first")

        var cloud = Self.request()
        cloud.locationContext = PropertyCatalog.LocationContext(isCloudFolder: true)
        let inCloud = Set(ChooseDetailsSheet(request: cloud).model.rows.map(\.key))
        #expect(inCloud.isSuperset(of: cloudColumns))
        #expect(inCloud.isDisjoint(with: gitColumns))

        // Checking a Git column returns it with the other columns.
        var model = gitSheet.model
        model.setChecked(true, for: .gitStatus)
        #expect(model.columns.map(\.key).contains(.gitStatus))
    }

    @Test func nameCannotBeHidden() {
        var model = ChooseDetailsModel(location: Self.request().location, columns: Self.columns)
        model.setChecked(false, for: .name)
        #expect(model.row(.name)?.isChecked == true)
        model.toggle(.name)
        #expect(model.columns.first?.key == .name)
    }

    @Test func searchFindsCameraPropertiesInBothLanguages() {
        var english = withLanguage("en") { ChooseDetailsModel(location: Self.request().location, columns: Self.columns, locale: Locale(identifier: "en")) }
        english.searchText = "camera"
        #expect(Set(english.visibleRows.map(\.key)).isSuperset(of: [.cameraMaker, .cameraModel, .cameraSerialNumber]))
        #expect(english.visibleRows.allSatisfy { $0.title.localizedCaseInsensitiveContains("camera") })
        var german = withLanguage("de") { ChooseDetailsModel(location: Self.request().location, columns: Self.columns, locale: Locale(identifier: "de")) }
        german.searchText = "kamera"
        #expect(Set(german.visibleRows.map(\.key)).isSuperset(of: [.cameraMaker, .cameraModel]))
    }

    @Test func moveUpAndDownReorderCheckedRowsOnly() {
        var model = ChooseDetailsModel(location: Self.request().location, columns: Self.columns)
        #expect(model.canMove(.size, by: -1))
        #expect(!model.canMove(.size, by: 1))
        model.move(.size, by: -1)
        #expect(model.columns.map(\.key) == [.name, .dateModified, .size, .type])
        #expect(!model.canMove(.dateCreated, by: -1))
        model.setChecked(true, for: .dateCreated)
        #expect(model.columns.map(\.key) == [.name, .dateModified, .size, .type, .dateCreated])
        model.move(.dateCreated, before: .dateModified)
        #expect(model.columns.map(\.key) == [.name, .dateCreated, .dateModified, .size, .type])
        model.setChecked(false, for: .dateCreated)
        #expect(!model.columns.contains { $0.key == .dateCreated })
    }

    @Test func widthsAreClampedTo20Through2000() {
        var model = ChooseDetailsModel(location: Self.request().location, columns: Self.columns)
        model.setWidth(5, for: .size)
        #expect(model.row(.size)?.width == 20)
        model.setWidth(3_000, for: .size)
        #expect(model.row(.size)?.width == 2_000)
        model.setWidth(123.6, for: .size)
        #expect(model.row(.size)?.width == 124)
        #expect(model.columns.first { $0.key == .size }?.width == 124)
    }

    @Test func theSheetTogglesWithSpaceAndStepsTheWidth() async throws {
        let fixture = try await DialogFixture.make()
        let dialog = ChooseDetailsDialog(environment: fixture.environment, host: fixture.host)
        let run = Task { await dialog.chooseDetails(Self.request(), placement: .applicationModal) }
        let presentation = try await fixture.waitForPresentation()
        let sheet = try #require(dialog.currentSheet)
        #expect(presentation.window === sheet.window)
        sheet.select(.size)
        sheet.setWidth(100)
        #expect(sheet.widthStepper.doubleValue == 100)
        #expect(sheet.widthStepper.increment == 10)
        sheet.setWidth(sheet.widthStepper.doubleValue + sheet.widthStepper.increment)
        #expect(sheet.model.row(.size)?.width == 110)
        sheet.setWidth(5)
        #expect(sheet.widthField.integerValue == 20)
        sheet.select(.dateModified)
        sheet.tableView.keyDown(with: keyEvent(" ", keyCode: 49))
        #expect(sheet.model.row(.dateModified)?.isChecked == false)
        sheet.setSearchText("camera")
        #expect(sheet.visibleTitles.allSatisfy { !$0.isEmpty })
        sheet.setSearchText("")
        sheet.okButton.performClick(nil)
        let columns = try #require(await run.value)
        #expect(columns.map(\.key) == [.name, .type, .size])
        #expect(columns.first { $0.key == .size }?.width == 20)
    }

    /// Delivers a key like the app does: the window's key equivalents first (↩ = OK), then a
    /// key-down to the first responder (arrows and typing).
    private func press(_ event: NSEvent, in window: NSWindow) {
        if deliver(event, to: window) { return }
        window.sendEvent(event)
    }

    private func isEditing(_ field: NSTextField, in window: NSWindow) -> Bool {
        guard let editor = field.currentEditor() else { return false }
        return window.firstResponder === editor
    }

    private static func arrow(_ key: Int, keyCode: UInt16) -> NSEvent {
        keyEvent(String(UnicodeScalar(UInt16(key)).map(Character.init) ?? " "), keyCode: keyCode, modifiers: [.numericPad, .function])
    }

    /// The width of a column is reached, changed and confirmed with the keyboard alone
    /// (A11Y-G133): ↓ selects the column in the list, ⇥ moves to the width field, typed digits
    /// replace the width, ↑ adds 10 pt, ↩ confirms the sheet with the new width.
    @Test func theWidthIsReachedChangedAndConfirmedWithKeysAlone() async throws {
        let fixture = try await DialogFixture.make()
        let dialog = ChooseDetailsDialog(environment: fixture.environment, host: fixture.host)
        let run = Task { await dialog.chooseDetails(Self.request(), placement: .applicationModal) }
        let window = try await fixture.waitForPresentation().window
        let sheet = try #require(dialog.currentSheet)
        // The sheet opens with the list focused; AppKit computes the key view loop when the
        // window appears (the recording host never orders it in).
        #expect(window.initialFirstResponder === sheet.tableView)
        #expect(window.autorecalculatesKeyViewLoop)
        window.recalculateKeyViewLoop()
        window.makeFirstResponder(window.initialFirstResponder)
        #expect(sheet.selectedKey == .name)
        for _ in 0..<3 { press(Self.arrow(NSDownArrowFunctionKey, keyCode: 125), in: window) }
        #expect(sheet.selectedKey == .size)
        #expect(sheet.widthField.integerValue == 90)

        // ⇥ is AppKit's keyboard interface, which runs only in the key window (a test window is
        // never key): it selects the next view of the window's key view loop.
        var visited: [String] = []
        while !isEditing(sheet.widthField, in: window), visited.count < 12 {
            window.selectNextKeyView(nil)
            visited.append(window.firstResponder.map { String(describing: type(of: $0)) } ?? "nil")
        }
        try #require(isEditing(sheet.widthField, in: window), "⇥ reaches the width field (visited \(visited))")
        #expect(sheet.selectedKey == .size, "leaving the list keeps its selection")

        // Entering the field selects its text, so typed digits replace the width.
        for (digit, keyCode) in [("1", 18), ("5", 23), ("0", 29)] as [(String, UInt16)] {
            press(keyEvent(digit, keyCode: keyCode), in: window)
        }
        #expect(sheet.widthField.currentEditor()?.string == "150")
        press(Self.arrow(NSUpArrowFunctionKey, keyCode: 126), in: window)
        #expect(sheet.model.row(.size)?.width == 160)
        #expect(sheet.widthField.currentEditor()?.string == "160")

        press(Keys.returnKey, in: window)
        let columns = try #require(await run.value)
        #expect(columns.map(\.key) == [.name, .dateModified, .type, .size])
        #expect(columns.first { $0.key == .size }?.width == 160)
    }

    @Test func cancelLeavesTheColumnsUnchanged() async throws {
        let fixture = try await DialogFixture.make()
        let dialog = ChooseDetailsDialog(environment: fixture.environment, host: fixture.host)
        let run = Task { await dialog.chooseDetails(Self.request(), placement: .applicationModal) }
        let presentation = try await fixture.waitForPresentation()
        #expect(deliver(Keys.escape, to: presentation.window))
        #expect(await run.value == nil)
    }

    @Test func returnIsOK() async throws {
        let fixture = try await DialogFixture.make()
        let dialog = ChooseDetailsDialog(environment: fixture.environment, host: fixture.host)
        let run = Task { await dialog.chooseDetails(Self.request(), placement: .applicationModal) }
        let presentation = try await fixture.waitForPresentation()
        #expect(deliver(Keys.returnKey, to: presentation.window))
        #expect(await run.value?.map(\.key) == [.name, .dateModified, .type, .size])
    }

    @Test func textsAreLocalized() {
        withLanguage("en") {
            #expect(loc("chooseDetails.title") == "Choose Details")
            #expect(loc("chooseDetails.widthLabel") == "Width of selected column (in points):")
        }
        withLanguage("de") {
            #expect(loc("chooseDetails.title") == "Details auswählen")
            #expect(loc("chooseDetails.widthLabel") == "Breite der ausgewählten Spalte (in Punkt):")
            #expect([loc("chooseDetails.moveUp"), loc("chooseDetails.moveDown"), loc("chooseDetails.show"), loc("chooseDetails.hide")]
                == ["Nach oben", "Nach unten", "Einblenden", "Ausblenden"])
        }
    }
}
