import ExplorerCore
import ExplorerModel
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// `app.*` (CMD-500, CMD-377, DEV-192, TAB-031, SRCH-093).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct AppCommandsTests {
    @Test func aboutAndSettingsOpenTheirWindows() async throws {
        let fixture = try await CommandFixture.make()
        #expect(await fixture.perform(.appAbout) == .performed)
        #expect(await fixture.perform(.appSettings) == .performed)
        #expect(fixture.dialogs.callNames == ["showAbout", "showSettings"])
        fixture.app.dialogs = nil
        #expect(!fixture.state(.appAbout).isEnabled)
    }

    @Test func folderOptionsAndTheCommandBarOpenTheGeneralTab() async throws {
        // VIEW-097: ⌘, opens the last tab; Folder Options… and "…" ▸ Options open General.
        let fixture = try await CommandFixture.make()
        func lastTab() -> SettingsTab?? {
            guard case .showSettings(let tab)? = fixture.dialogs.calls.last else { return nil }
            return .some(tab)
        }
        #expect(await fixture.perform(.appSettings) == .performed)
        #expect(lastTab() == .some(nil))
        #expect(await fixture.perform(.appSettings, surface: .commandBar) == .performed)
        #expect(lastTab() == .some(.general))
        #expect(await fixture.perform(.appSettings, payload: .string(SettingsTab.general.rawValue)) == .performed)
        #expect(lastTab() == .some(.general))
        #expect(await fixture.perform(.appSettings, payload: .string("search")) == .performed)
        #expect(lastTab() == .some(.search))
        #expect(await fixture.perform(.appSettings, payload: .string("unknown")) == .performed)
        #expect(lastTab() == .some(nil))
    }

    @Test func hideShowAndQuitGoThroughTheApplicationActions() async throws {
        let fixture = try await CommandFixture.make()
        for command in [CommandID.appHide, .appHideOthers, .appShowAll, .appQuit] {
            #expect(fixture.state(command).isEnabled)
            #expect(await fixture.perform(command) == .performed)
        }
        #expect(fixture.actions.calls == ["hide", "hideOthers", "unhideAll", "terminate"])
    }

    @Test func makeDefaultAsksAndThenChangesTheDefault() async throws {
        let fixture = try await CommandFixture.make()
        LocalizationOverride.withLanguage("en") {
            let state = fixture.state(.appMakeDefaultFileBrowser)
            #expect(state.isEnabled && !state.isChecked)
            #expect(fixture.title(.appMakeDefaultFileBrowser, in: fixture.context()) == "Make MacExplorer the Default File Browser…")
        }
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.perform(.appMakeDefaultFileBrowser) == .cancelled)
        #expect(!fixture.defaultBrowser.calls.contains("makeDefault"), "nothing changes without the user's click")
        fixture.dialogs.alertResponse = { $0.buttons[0].id == "makeDefault" ? AlertResponse(buttonID: "makeDefault") : AlertResponse(buttonID: "cancel") }
        #expect(await fixture.perform(.appMakeDefaultFileBrowser) == .performed)
        #expect(fixture.defaultBrowser.calls.contains("makeDefault"))
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the DEV-192 sheet")
            return
        }
        #expect(request.informativeText?.contains("•") == true, "the sheet lists what changes and what stays with Finder")
        LocalizationOverride.withLanguage("en") {
            let state = fixture.state(.appMakeDefaultFileBrowser)
            #expect(state.isChecked)
            #expect(fixture.title(.appMakeDefaultFileBrowser, in: fixture.context()) == "Restore Finder as Default…")
        }
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "restore") }
        #expect(await fixture.perform(.appMakeDefaultFileBrowser) == .performed)
        #expect(fixture.defaultBrowser.calls.contains("restoreFinder"))
        #expect(fixture.defaultBrowser.isDefault == false)
    }

    /// macOS 26.6.2 and later refuse every folder handler but Finder: MacExplorer still handles
    /// reveal requests, and the feedback explains the limit instead of reporting an error.
    @Test func aRefusedFolderHandlerIsReportedAsRevealOnly() async throws {
        let fixture = try await CommandFixture.make()
        fixture.defaultBrowser.makeDefaultError = ExplorerError(.protectedBySystem, itemName: "MacExplorer.app")
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "makeDefault") }
        #expect(await fixture.perform(.appMakeDefaultFileBrowser) == .performed)
        let messages = fixture.app.feedback.messages.values
        #expect(messages.contains { $0.text == loc("defaultBrowser.make.revealOnly") && $0.kind == .information })
        #expect(!messages.contains { $0.kind == .error })
    }

    /// MAC-G077: a copy that runs from a disk image or an App Translocation path never changes
    /// system defaults: the menu item is dimmed with the info bar's reason, and performing it
    /// anyway (a script, a stale menu) asks nothing and changes nothing.
    @Test(arguments: [LaunchLocationIssue.readOnlyVolume, .appTranslocation])
    func makeDefaultIsDisabledForACopyOnADiskImageOrTranslocated(_ issue: LaunchLocationIssue) async throws {
        let fixture = try await CommandFixture.make()
        fixture.defaultBrowser.launchLocationIssue = issue
        for isDefault in [false, true] {
            fixture.defaultBrowser.isDefault = isDefault
            let state = fixture.state(.appMakeDefaultFileBrowser)
            #expect(!state.isEnabled, "Make Default and Restore Finder are both dimmed")
            #expect(state.toolTip == issue.message && state.unavailableMessage == issue.message)
            #expect(state.isChecked == isDefault, "the check mark still tells the state")
        }
        fixture.defaultBrowser.isDefault = false
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "makeDefault") }
        let context = fixture.context()
        let handler = try #require(fixture.app.commands.handler(for: .appMakeDefaultFileBrowser))
        #expect(await handler.perform(.appMakeDefaultFileBrowser, in: context) == .unavailable)
        #expect(fixture.dialogs.calls.isEmpty, "no confirmation is shown")
        #expect(!fixture.defaultBrowser.calls.contains("makeDefault") && !fixture.defaultBrowser.calls.contains("restoreFinder"))
        #expect(fixture.app.feedback.messages.values.contains { $0.text == issue.message }, "the reason is reported")
        LocalizationOverride.withLanguage("de") {
            #expect(issue.message.hasPrefix("MacExplorer wird von einem Disk-Image"))
        }
        fixture.defaultBrowser.launchLocationIssue = nil
        #expect(fixture.state(.appMakeDefaultFileBrowser).isEnabled, "an installed copy offers it again")
    }

    @Test func servicesRunWithTheCurrentFolder() async throws {
        let fixture = try await CommandFixture.make()
        try await fixture.openWindow(at: "Documents")
        #expect(fixture.state(.appServices).isEnabled)
        #expect(await fixture.perform(.appServices, payload: .string("New Terminal at Folder")) == .performed)
        #expect(fixture.services.performed.map(\.name) == ["New Terminal at Folder"])
        #expect(fixture.services.performed.first?.folder.commandPath == fixture.folderURL("Documents").commandPath)
    }

    @Test func globalNewWindowFollowsTheSetting() async throws {
        let fixture = try await CommandFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        #expect(await fixture.perform(.appGlobalNewWindow, surface: .keyboard) == .performed)
        #expect(fixture.app.windows.count == 2, "Win+E always opens a new window by default")
        #expect(fixture.actions.calls.first == "activate")

        try await fixture.set(AppSettings.GlobalShortcutAction.newTabInFrontWindow, for: AppSettings.Keys.generalGlobalShortcutOpens)
        fixture.app.keyWindowID = window.id
        let tabs = window.tabs.count
        await fixture.perform(.appGlobalNewWindow, surface: .keyboard)
        #expect(window.tabs.count == tabs + 1)
        #expect(fixture.app.windows.count == 2)

        try await fixture.set(AppSettings.GlobalShortcutAction.frontWindow, for: AppSettings.Keys.generalGlobalShortcutOpens)
        await fixture.perform(.appGlobalNewWindow, surface: .keyboard)
        #expect(fixture.app.windows.count == 2)
        #expect(fixture.actions.calls.last == "bringToFront:\(window.id)")
    }

    @Test func globalSearchFocusesTheFrontWindowsSearchField() async throws {
        let fixture = try await CommandFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        await fixture.perform(.appGlobalSearch, surface: .keyboard)
        #expect(fixture.chrome(window).calls.contains("focusSearchField"))
        #expect(fixture.actions.calls.contains("activate"))
    }

    @Test func globalSearchWithoutWindowsOpensOne() async throws {
        let fixture = try await CommandFixture.make()
        #expect(fixture.app.windows.isEmpty)
        await fixture.perform(.appGlobalSearch, surface: .keyboard)
        #expect(fixture.app.windows.count == 1)
    }
}
