import AppKit
import ExplorerCore
import ExplorerDialogsUITestSupport
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// The New Alias wizard (OPS-102): step 1 with the location field and Browse…, the "can't
/// find" validation, step 2 with the prefilled name, the result kinds, both languages and ⎋.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct NewAliasWizardTests {
    private func start(_ fixture: CoordinatorFixture) async throws -> (Task<NewAliasWizardResult?, Never>, NewAliasWizardSheet) {
        let coordinator = fixture.coordinator
        let folder = fixture.base.url("Documents")
        let anchor = fixture.anchor
        let task = Task { await coordinator.newAlias(NewAliasWizardRequest(folder: folder), anchor: anchor) }
        _ = try await fixture.base.waitForPresentation()
        let sheet = try #require(coordinator.items.currentAliasWizard)
        return (task, sheet)
    }

    private func type(_ text: String, into sheet: NewAliasWizardSheet) {
        sheet.locationField.stringValue = text
        sheet.model.setLocation(text)
        sheet.update(announcing: false)
    }

    @Test func stepOneShowsTheLocationFieldAndRejectsAnUnknownPath() async throws {
        let fixture = try await CoordinatorFixture.make()
        try await inLanguage("en") {
            let (task, sheet) = try await start(fixture)
            #expect(sheet.window.title == "Create Alias")
            #expect(sheet.heading.stringValue == "What item would you like to create an alias for?")
            #expect(sheet.intro.stringValue == "This wizard helps you to create aliases to local or network apps, files, folders, computers, or internet addresses.")
            #expect(sheet.browseButton.title == "Browse…")
            #expect(sheet.nextButton.title == "Next")
            #expect(sheet.backButton.isHidden)
            #expect(!sheet.nextButton.isEnabled, "nothing typed yet")
            type("/Users/alex/Nowhere/missing.txt", into: sheet)
            #expect(sheet.nextButton.isEnabled)
            await sheet.next()
            #expect(sheet.model.step == .location, "an invalid location stays on step 1")
            #expect(sheet.problemLabel.stringValue
                == "MacExplorer can’t find “/Users/alex/Nowhere/missing.txt”. Make sure you typed the name correctly, and then try again.")
            #expect(!sheet.problemLabel.isHidden)
            #expect(fixture.base.refusals.count == 1, "the alert sound and the message go through UserFeedback")
            sheet.cancelButton.performClick(nil)
            #expect(await task.value == nil)
        }
    }

    @Test func aPathGivesAnAliasWithThePrefilledName() async throws {
        let fixture = try await CoordinatorFixture.make()
        let report = fixture.base.url("Documents/Report.pdf")
        _ = fixture.base.fakes.fileSystem.addFile(report.path(percentEncoded: false))
        try await inLanguage("en") {
            let (task, sheet) = try await start(fixture)
            type("Report.pdf", into: sheet)
            await sheet.next()
            #expect(sheet.model.step == .name, "a path relative to the folder is found")
            #expect(sheet.heading.stringValue == "What would you like to name the alias?")
            #expect(sheet.nameField.stringValue == "Report.pdf")
            #expect(sheet.nextButton.title == "Finish")
            #expect(!sheet.backButton.isHidden)
            sheet.nameField.stringValue = "Quarterly Report"
            sheet.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: sheet.nameField))
            await sheet.next()
            let result = try #require(await task.value)
            #expect(result.target == .item(report.standardizedFileURL))
            #expect(result.name == "Quarterly Report")
        }
    }

    /// OPS-102: the coordinator answers the Model's `DialogPresenting.newAlias` with the wizard
    /// (not the protocol's default `nil`), and the result is the Model's contract type.
    @Test func theDialogPresentingRequirementRunsTheWizard() async throws {
        let fixture = try await CoordinatorFixture.make()
        let report = fixture.base.url("Documents/Report.pdf")
        _ = fixture.base.fakes.fileSystem.addFile(report.path(percentEncoded: false))
        let presenting: any DialogPresenting = fixture.coordinator
        let request = NewAliasRequest(folder: fixture.base.url("Documents"))
        let anchor = fixture.anchor
        let task = Task { await presenting.newAlias(request, anchor: anchor) }
        _ = try await fixture.base.waitForPresentation()
        let sheet = try #require(fixture.coordinator.items.currentAliasWizard, "the wizard is shown for the protocol call")
        type("Report.pdf", into: sheet)
        await sheet.next()
        await sheet.next()
        let result: NewAliasResult? = await task.value
        #expect(result?.target == .item(report.standardizedFileURL))
        #expect(result?.name == "Report.pdf")
    }

    @Test func addressesGiveInternetShortcutsAndLocationFiles() async throws {
        let model = NewAliasWizardModel(request: NewAliasWizardRequest(folder: URL(filePath: "/Users/alex/Documents")),
                                        homeDirectory: URL(filePath: "/Users/alex")) { _ in false }
        model.setLocation("https://example.com")
        #expect(await model.next())
        #expect(model.name == "example.com", "the host is the name")
        #expect(model.result?.target == .internetShortcut(URL(string: "https://example.com")!))
        model.back()
        model.setLocation("smb://server.local/Projects")
        #expect(await model.next())
        #expect(model.result?.target == .locationFile(URL(string: "smb://server.local/Projects")!))
        #expect(model.name == "server.local")
        model.back()
        model.setLocation("www.example.org")
        #expect(await model.next())
        #expect(model.result?.target == .internetShortcut(URL(string: "https://www.example.org")!))
        model.back()
        model.setLocation("mailto:alex@example.com")
        #expect(await model.next())
        #expect(model.name == "alex@example.com")
        model.back()
        model.setLocation("smb://")
        #expect(await !model.next(), "an address without a host cannot be found")
        #expect(model.locationProblem != nil)
    }

    @Test func browseFillsTheLocationFieldAndBackKeepsIt() async throws {
        let fixture = try await CoordinatorFixture.make()
        let projects = try fixture.base.temp.createFolder("Users/alex/Projects")
        _ = fixture.base.fakes.fileSystem.addFolder(projects.path(percentEncoded: false))
        let panels = try #require(fixture.coordinator.services.openPanels as? RecordingOpenPanels)
        panels.answers = [projects]
        let (task, sheet) = try await start(fixture)
        await sheet.browse()
        #expect(panels.requests == [.anyItem])
        #expect(sheet.locationField.stringValue == projects.path(percentEncoded: false))
        await sheet.next()
        #expect(sheet.model.step == .name)
        #expect(sheet.nameField.stringValue == "Projects")
        sheet.backButton.performClick(nil)
        #expect(sheet.model.step == .location)
        #expect(sheet.locationField.stringValue == projects.path(percentEncoded: false))
        sheet.cancelButton.performClick(nil)
        #expect(await task.value == nil)
    }

    @Test func escapeCancelsAtBothSteps() async throws {
        let fixture = try await CoordinatorFixture.make()
        let (first, sheet) = try await start(fixture)
        deliver(Keys.escape, to: sheet.window)
        #expect(await first.value == nil, "⎋ on step 1")
        let (second, wizard) = try await start(fixture)
        type("https://example.com", into: wizard)
        await wizard.next()
        #expect(wizard.model.step == .name)
        deliver(Keys.escape, to: wizard.window)
        #expect(await second.value == nil, "⎋ on step 2")
    }

    @Test func theTextsAreInGermanWithTheDuForm() async throws {
        let fixture = try await CoordinatorFixture.make()
        try await inLanguage("de") {
            let (task, sheet) = try await start(fixture)
            #expect(sheet.window.title == "Alias erstellen")
            #expect(sheet.heading.stringValue == "Für welches Objekt möchtest du einen Alias erstellen?")
            #expect(sheet.intro.stringValue == "Mit diesem Assistenten erstellst du Aliasse für lokale oder Netzwerk-Apps, Dateien, Ordner, Computer oder Internetadressen.")
            #expect(sheet.nextButton.title == "Weiter")
            type("/fehlt", into: sheet)
            await sheet.next()
            #expect(sheet.problemLabel.stringValue
                == "MacExplorer kann „/fehlt“ nicht finden. Überprüfe, ob du den Namen richtig eingegeben hast, und versuche es dann erneut.")
            type("https://example.com", into: sheet)
            await sheet.next()
            #expect(sheet.heading.stringValue == "Wie soll der Alias heißen?")
            #expect(sheet.nextButton.title == "Fertigstellen")
            #expect(sheet.backButton.title == "Zurück")
            #expect(loc("newAlias.step2.label") == "Gib einen Namen für diesen Alias ein:")
            #expect(loc("newAlias.step1.label") == "Gib den Speicherort des Objekts ein:")
            sheet.cancelButton.performClick(nil)
            _ = await task.value
        }
    }

    @Test func typedPathsGetAutoSuggest() async throws {
        let fixture = try await CoordinatorFixture.make()
        for name in ["Invoices", "Interviews"] {
            _ = fixture.base.fakes.fileSystem.addFolder(fixture.base.url("Documents/\(name)").path(percentEncoded: false))
        }
        let (task, sheet) = try await start(fixture)
        let documents = fixture.base.url("Documents").path(percentEncoded: false)
        sheet.locationField.stringValue = documents + "/In"
        await sheet.autoSuggest.refresh()
        #expect(sheet.autoSuggest.suggestions.map(\.title).sorted() == ["Interviews", "Invoices"])
        #expect(!sheet.autoSuggest.scrollView.isHidden)
        #expect(sheet.autoSuggest.complete())
        #expect(sheet.locationField.stringValue.hasPrefix(documents + "/In"))
        sheet.locationField.stringValue = "https://example.com"
        await sheet.autoSuggest.refresh()
        #expect(sheet.autoSuggest.suggestions.isEmpty, "addresses are not completed")
        sheet.cancelButton.performClick(nil)
        _ = await task.value
    }
}
