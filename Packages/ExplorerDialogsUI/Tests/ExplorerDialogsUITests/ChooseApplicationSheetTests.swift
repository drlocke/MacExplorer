import AppKit
import ExplorerCore
import ExplorerDialogsUITestSupport
import ExplorerModel
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// Choose Application (CMD-202, DEV-186, PANE-110).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct ChooseApplicationSheetTests {
    static let textEdit = ApplicationInfo(url: URL(filePath: "/System/Applications/TextEdit.app"), bundleIdentifier: "com.apple.TextEdit", name: "TextEdit")
    static let code = ApplicationInfo(url: URL(filePath: "/Applications/Code.app"), bundleIdentifier: "com.example.code", name: "Code")
    static let pages = ApplicationInfo(url: URL(filePath: "/Applications/Pages.app"), bundleIdentifier: "com.apple.Pages", name: "Pages")

    private func make() async throws -> (DialogFixture, FakePropertiesDataSource, ChooseApplicationDialog, RecordingOpenPanels) {
        let fixture = try await DialogFixture.make()
        let dataSource = FakePropertiesDataSource()
        let dialog = ChooseApplicationDialog(environment: fixture.environment, dataSource: dataSource, host: fixture.host)
        let panels = RecordingOpenPanels()
        dialog.openPanels = panels
        return (fixture, dataSource, dialog, panels)
    }

    @Test func titlesNameTheExtensionOrTheFile() {
        withLanguage("en") {
            #expect(ChooseApplicationModel.title(for: [URL(filePath: "/a/notes.txt")]) == "Select an app to open this .txt file")
            #expect(ChooseApplicationModel.title(for: [URL(filePath: "/a/README")]) == "Select an app to open “README”")
            #expect(ChooseApplicationModel.title(for: [URL(filePath: "/a/a.txt"), URL(filePath: "/a/b.txt")]) == "Select an app to open these 2 .txt files")
        }
        withLanguage("de") {
            #expect(ChooseApplicationModel.title(for: [URL(filePath: "/a/notes.txt")]) == "Wähle eine App zum Öffnen dieser .txt-Datei aus")
            #expect(ChooseApplicationModel.title(for: [URL(filePath: "/a/README")]) == "Wähle eine App zum Öffnen von „README“ aus")
        }
        #expect(ChooseApplicationModel.allowsAlways(for: [URL(filePath: "/a/a.txt"), URL(filePath: "/a/b.txt")]))
        #expect(!ChooseApplicationModel.allowsAlways(for: [URL(filePath: "/a/a.txt"), URL(filePath: "/a/b.png")]))
    }

    @Test func sectionsSearchAndAllApps() {
        var model = ChooseApplicationModel(currentDefault: Self.textEdit, suggested: [Self.code], allApplications: [Self.pages, Self.code, Self.textEdit],
                                           locale: Locale(identifier: "en"))
        #expect(model.rows == [.header(.currentDefault), .application(Self.textEdit, .currentDefault), .header(.suggested), .application(Self.code, .suggested)])
        model.showsAllApplications = true
        #expect(model.rows.suffix(2) == [.header(.all), .application(Self.pages, .all)])
        model.searchText = "text"
        #expect(model.rows.compactMap(\.application) == [Self.textEdit])
        model.searchText = "zzz"
        #expect(model.rows.isEmpty)
    }

    @Test func justOnceIsTheDefaultAndAlwaysIsTypeWide() async throws {
        let (fixture, dataSource, dialog, _) = try await make()
        let url = URL(filePath: "/Users/alex/notes.txt")
        dataSource.setDefaultApplication(Self.textEdit, for: url)
        dataSource.setApplications([Self.textEdit, Self.code], for: url)
        let run = Task { await dialog.chooseApplication(ChooseApplicationRequest(items: [url], list: nil), placement: .applicationModal) }
        let presentation = try await fixture.waitForPresentation()
        let sheet = try #require(dialog.currentSheet)
        #expect(sheet.selectedApplication == Self.textEdit)
        #expect(sheet.primaryButton.keyEquivalent == "\r")
        sheet.select(Self.code)
        #expect(deliver(Keys.returnKey, to: presentation.window))
        #expect(await run.value == ChooseApplicationResult(applicationURL: Self.code.url, always: false))

        let again = Task { await dialog.chooseApplication(ChooseApplicationRequest(items: [url], list: nil), placement: .applicationModal) }
        _ = try await fixture.waitForPresentation()
        let second = try #require(dialog.currentSheet)
        second.alwaysButton.performClick(nil)
        #expect(await again.value == ChooseApplicationResult(applicationURL: Self.textEdit.url, always: true))
    }

    @Test func escapeCancelsWithoutOpening() async throws {
        let (fixture, _, dialog, _) = try await make()
        let run = Task { await dialog.chooseApplication(ChooseApplicationRequest(items: [URL(filePath: "/a/b.txt")], list: nil), placement: .applicationModal) }
        let presentation = try await fixture.waitForPresentation()
        #expect(deliver(Keys.escape, to: presentation.window))
        #expect(await run.value == nil)
    }

    @Test func showAllAppsLoadsTheInstalledAppsAndSearchFilters() async throws {
        let (fixture, dataSource, dialog, _) = try await make()
        dataSource.setInstalledApplications([Self.pages, Self.code])
        let run = Task { await dialog.chooseApplication(ChooseApplicationRequest(items: [URL(filePath: "/a/b.txt")], list: nil), placement: .applicationModal) }
        let presentation = try await fixture.waitForPresentation()
        let sheet = try #require(dialog.currentSheet)
        await sheet.setShowsAllApplications(true)
        #expect(dataSource.callLog.contains("installedApplications"))
        #expect(sheet.applicationRows.map(\.name) == ["Code", "Pages"])
        sheet.setSearchText("pag")
        #expect(sheet.applicationRows.map(\.name) == ["Pages"])
        #expect(deliver(Keys.escape, to: presentation.window))
        _ = await run.value
    }

    @Test func browseAddsAnyAppAndSelectsIt() async throws {
        let (fixture, _, dialog, panels) = try await make()
        panels.answers = [URL(filePath: "/Applications/Other.app")]
        let run = Task { await dialog.chooseApplication(ChooseApplicationRequest(items: [URL(filePath: "/a/b.txt")], list: nil), placement: .applicationModal) }
        _ = try await fixture.waitForPresentation()
        let sheet = try #require(dialog.currentSheet)
        await sheet.browse()
        #expect(panels.requests == [.application])
        #expect(sheet.selectedApplication?.name == "Other")
        sheet.primaryButton.performClick(nil)
        #expect(await run.value?.applicationURL == URL(filePath: "/Applications/Other.app"))
    }

    @Test func alwaysIsDisabledForDifferentTypes() async throws {
        let (fixture, _, dialog, _) = try await make()
        let items = [URL(filePath: "/a/b.txt"), URL(filePath: "/a/c.png")]
        let list = OpenWithList(entries: [OpenWithList.Entry(application: Self.code, isDefault: false)], defaultApplication: nil, appStoreSearchURL: nil)
        let run = Task { await dialog.chooseApplication(ChooseApplicationRequest(items: items, list: list), placement: .applicationModal) }
        let presentation = try await fixture.waitForPresentation()
        let sheet = try #require(dialog.currentSheet)
        #expect(!sheet.alwaysButton.isEnabled)
        #expect(sheet.applicationRows == [Self.code])
        #expect(deliver(Keys.escape, to: presentation.window))
        _ = await run.value
    }

    @Test func changeDefaultModeOffersOnlyForThisFile() async throws {
        let (fixture, dataSource, dialog, _) = try await make()
        let url = URL(filePath: "/a/notes.txt")
        dataSource.setApplications([Self.textEdit, Self.code], for: url)
        let run = Task { await dialog.chooseDefaultApplication(for: url, current: Self.textEdit, placement: .applicationModal) }
        _ = try await fixture.waitForPresentation()
        let sheet = try #require(dialog.currentSheet)
        #expect(sheet.mode == .changeDefault)
        #expect(sheet.alwaysButton.superview == nil)
        sheet.select(Self.code)
        sheet.onlyThisFileBox.performClick(nil)
        sheet.primaryButton.performClick(nil)
        #expect(await run.value == ChooseDefaultApplicationResult(application: Self.code, onlyThisFile: true))
    }

    @Test func textsAreLocalized() {
        withLanguage("de") {
            #expect(loc("chooseApp.justOnce") == "Nur einmal")
            #expect(loc("chooseApp.always") == "Immer")
            #expect(loc("chooseApp.showAll") == "Alle Apps anzeigen")
            #expect(loc("chooseApp.browse") == "Durchsuchen\u{00A0}…")
            #expect(loc("chooseApp.appStore") == "Im App Store suchen")
        }
    }
}
