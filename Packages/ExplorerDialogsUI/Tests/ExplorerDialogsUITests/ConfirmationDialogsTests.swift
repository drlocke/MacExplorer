import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// Delete, rename, navigation, undo and generic alerts (OPS-076 … OPS-078, OPS-088, OPS-089,
/// OPS-093, NAV-052, NAV-150, NAV-151, NAV-155, NAV-G022, DEV-176, DEV-178, OPS-110,
/// DEVICES-G9, VIEWS-G272, D-68).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct ConfirmationDialogsTests {
    private func dialogs(_ fixture: DialogFixture, browser: NSWindow? = nil, id: UUID = UUID()) -> ConfirmationDialogs {
        ConfirmationDialogs(environment: fixture.environment, host: fixture.host,
                            placement: DialogPlacementResolver(browserWindow: { $0 == id ? browser : nil }))
    }

    /// Answers the next alert with the button `id`.
    private func answer(_ fixture: DialogFixture, with id: String, check: Bool = false) {
        fixture.host.onPresent = { presentation in
            if check { presentation.window.button(identifier: "dialog.checkbox")?.state = .on }
            presentation.window.button(identifier: "dialog.button.\(id)")?.performClick(nil)
        }
    }

    /// Answers the next alert with a key.
    private func press(_ fixture: DialogFixture, _ event: NSEvent) {
        fixture.host.onPresent = { presentation in _ = deliver(event, to: presentation.window) }
    }

    // MARK: Delete (OPS-076, OPS-077, DEV-100, MAC-G042)

    @Test func permanentDeleteDefaultsToCancel() async throws {
        let fixture = try await DialogFixture.make()
        await inLanguage("en") {
            let confirmation = DeleteConfirmation(kind: .deletePermanently, names: ["a.txt"])
            let content = ConfirmationContent.delete(confirmation)
            #expect(content.message == "Are you sure you want to permanently delete “a.txt”?")
            #expect(content.informativeText == "You can’t undo this action.")
            #expect(content.buttons.first { $0.role == .default }?.id == "cancel")
            #expect(content.buttons.first { $0.id == "confirm" }?.role == .destructive)
            #expect(content.style == .critical)
            #expect(content.escapeID == "cancel")
            let sut = dialogs(fixture)
            press(fixture, Keys.returnKey)
            #expect(await sut.confirmDelete(confirmation, anchor: .application) == DeleteConfirmationResponse(confirmed: false))
            answer(fixture, with: "confirm")
            #expect(await sut.confirmDelete(confirmation, anchor: .application).confirmed)
            press(fixture, Keys.escape)
            #expect(!(await sut.confirmDelete(confirmation, anchor: .application).confirmed))
        }
    }

    @Test func moveToTrashDefaultsToTheConfirmButton() async throws {
        let fixture = try await DialogFixture.make()
        await inLanguage("de") {
            let confirmation = DeleteConfirmation(kind: .moveToTrash, names: ["a.txt", "b.txt", "c.txt"])
            let content = ConfirmationContent.delete(confirmation)
            #expect(content.message == "Möchtest du diese 3 Objekte wirklich in den Papierkorb legen?")
            #expect(content.buttons.first { $0.role == .default }?.title == "In den Papierkorb legen")
            #expect(content.checkboxTitle == nil)
            press(fixture, Keys.returnKey)
            #expect(await dialogs(fixture).confirmDelete(confirmation, anchor: .application).confirmed)
        }
    }

    @Test func emptyTrashAndRestoreAll() async throws {
        let fixture = try await DialogFixture.make()
        _ = fixture
        LocalizationOverride.withLanguage("en") {
            let empty = ConfirmationContent.delete(DeleteConfirmation(kind: .emptyTrash, names: [], count: 42))
            #expect(empty.message == "Are you sure you want to permanently delete these 42 items?")
            #expect(empty.buttons.map(\.title).contains("Empty Trash"))
            #expect(empty.buttons.first { $0.role == .default }?.id == "cancel")
            let restore = ConfirmationContent.delete(DeleteConfirmation(kind: .restoreAll, names: [], count: 42))
            #expect(restore.buttons.first { $0.role == .default }?.id == "confirm")
        }
    }

    @Test func cloudWarningsReplaceTheConfirmationAndDontAskAgainTurnsThemOff() async throws {
        let fixture = try await DialogFixture.make()
        let warning = CloudRemovalWarning(kind: .moveToTrash, names: ["Report.pdf"])
        let confirmation = DeleteConfirmation(kind: .cloud(warning), names: ["Report.pdf"])
        let content = ConfirmationContent.delete(confirmation)
        #expect(content.message == warning.title)
        #expect(content.checkboxTitle != nil)
        answer(fixture, with: "confirm", check: true)
        let response = await dialogs(fixture).confirmDelete(confirmation, anchor: .application)
        #expect(response == DeleteConfirmationResponse(confirmed: true, suppressesFutureConfirmations: true))
        try await eventuallyOnMain { fixture.app.settings[AppSettings.Keys.filesICloudWarnBeforeRemoving] == false }
    }

    @Test func oneItemShowsItsDetailsAndSheetsGoOnTheBrowserWindow() async throws {
        let fixture = try await DialogFixture.make()
        let browser = VisibleWindowProbe()
        let id = UUID()
        let sut = dialogs(fixture, browser: browser, id: id)
        answer(fixture, with: "cancel")
        _ = await sut.confirmDelete(DeleteConfirmation(kind: .deletePermanently, names: ["a.txt"]), items: [URL(filePath: "/tmp/a.txt")],
                                    anchor: .window(id))
        #expect(fixture.host.presentations.last?.placement == .sheet(parent: browser))
        #expect(sut.currentAlert?.alert.accessoryView is ItemSummaryView)
        answer(fixture, with: "cancel")
        _ = await sut.confirmDelete(DeleteConfirmation(kind: .deletePermanently, names: ["a", "b"]), items: [URL(filePath: "/a"), URL(filePath: "/b")],
                                    anchor: .window(id))
        #expect(sut.currentAlert?.alert.accessoryView == nil)
    }

    // MARK: Rename (OPS-088, OPS-089, OPS-093)

    @Test func theExtensionWarningKeepsByDefaultAndEscapeReturnsToTheEditor() async throws {
        let fixture = try await DialogFixture.make()
        let request = ExtensionChangeRequest(item: URL(filePath: "/tmp/a.txt"), oldExtension: "txt", newExtension: "md", message: "Change?",
                                             useTitle: "Use “.md”", keepTitle: "Keep “.txt”")
        let sut = dialogs(fixture)
        press(fixture, Keys.returnKey)
        #expect(await sut.confirmExtensionChange(request, anchor: .application) == .keepOld)
        answer(fixture, with: "useNew")
        #expect(await sut.confirmExtensionChange(request, anchor: .application) == .useNew)
        press(fixture, Keys.escape)
        #expect(await sut.confirmExtensionChange(request, anchor: .application) == .cancel)
        press(fixture, Keys.commandPeriod)
        #expect(await sut.confirmExtensionChange(request, anchor: .application) == .cancel)
    }

    @Test func dotNamesDefaultToCancel() async throws {
        let fixture = try await DialogFixture.make()
        let request = LeadingDotRequest(name: ".env", message: "Dot?", informativeText: "Hidden.", useTitle: "Use “.”")
        let sut = dialogs(fixture)
        press(fixture, Keys.returnKey)
        #expect(!(await sut.confirmLeadingDot(request, anchor: .application)))
        answer(fixture, with: "use")
        #expect(await sut.confirmLeadingDot(request, anchor: .application))
        #expect(ConfirmationContent.leadingDot(request).informativeText == "Hidden.")
    }

    @Test func renameConflictsOfferTheSuggestionMergeOrOnlyOK() async throws {
        let fixture = try await DialogFixture.make()
        let sut = dialogs(fixture)
        let file = RenameConflictRequest(item: URL(filePath: "/tmp/a.txt"), existing: URL(filePath: "/tmp/b.txt"), proposedName: "b.txt",
                                         kind: .file(suggestedName: "b (2).txt"), message: "Exists.", informativeText: "Rename?",
                                         confirmTitle: "Rename to “b (2).txt”", itemSize: 10, existingSize: 20)
        press(fixture, Keys.returnKey)
        #expect(await sut.resolveRenameConflict(file, anchor: .application) == .renameToSuggestion)
        #expect(sut.currentAlert?.alert.accessoryView != nil)
        let folder = RenameConflictRequest(item: URL(filePath: "/tmp/A"), existing: URL(filePath: "/tmp/B"), proposedName: "B", kind: .folder,
                                           message: "Merge?", informativeText: nil, confirmTitle: "Merge")
        press(fixture, Keys.escape)
        #expect(await sut.resolveRenameConflict(folder, anchor: .application) == .cancel)
        let mismatch = RenameConflictRequest(item: URL(filePath: "/tmp/A"), existing: URL(filePath: "/tmp/B"), proposedName: "B", kind: .typeMismatch,
                                             message: "There is already a file…", informativeText: nil, confirmTitle: nil)
        let content = ConfirmationContent.renameConflict(mismatch)
        #expect(content.buttons.count == 1)
        press(fixture, Keys.returnKey)
        #expect(await sut.resolveRenameConflict(mismatch, anchor: .application) == .cancel)
    }

    // MARK: Navigation (NAV-052, NAV-150, NAV-151, NAV-155, DEV-176, NAV-G022)

    @Test func locationUnavailableOffersTryAgainAndReconnect() async throws {
        let fixture = try await DialogFixture.make()
        let request = LocationUnavailableRequest(location: .home, title: "Location is not available", message: "“/Volumes/X” is unavailable.",
                                                 offersReconnect: true, remountURL: URL(string: "smb://server/share"))
        await inLanguage("en") {
            let content = ConfirmationContent.locationUnavailable(request)
            #expect(content.message == "Location is not available")
            #expect(content.informativeText == "“/Volumes/X” is unavailable.")
            #expect(content.buttons.map(\.title) == ["OK", "Try Again", "Reconnect"])
            let sut = dialogs(fixture)
            answer(fixture, with: "reconnect")
            #expect(await sut.showLocationUnavailable(request, anchor: .application) == .reconnect)
            press(fixture, Keys.escape)
            #expect(await sut.showLocationUnavailable(request, anchor: .application) == .ok)
        }
        var local = request
        local.offersReconnect = false
        #expect(ConfirmationContent.locationUnavailable(local).buttons.count == 2)
    }

    @Test func accessDeniedExplainsFullDiskAccess() async throws {
        let fixture = try await DialogFixture.make()
        let request = AccessDeniedRequest(blockingFolder: URL(filePath: "/Users/other"), message: "You don’t have permission to access “other”.")
        let sut = dialogs(fixture)
        fixture.lacksFullDiskAccess = true
        await inLanguage("en") {
            let content = ConfirmationContent.accessDenied(request, offersFullDiskAccess: true)
            #expect(content.buttons.map(\.title) == ["OK", "Open Privacy Settings"])
            #expect(content.informativeText?.contains("Full Disk Access") == true)
        }
        await inLanguage("de") {
            #expect(ConfirmationContent.accessDenied(request, offersFullDiskAccess: true).informativeText?.contains("Festplattenvollzugriff") == true)
        }
        answer(fixture, with: "privacy")
        await sut.showAccessDenied(request, anchor: .application)
        #expect(fixture.systemActions.actions == [.privacySettings(fullDiskAccess: true)])
        fixture.lacksFullDiskAccess = false
        #expect(ConfirmationContent.accessDenied(request, offersFullDiskAccess: false).buttons.count == 1)
        press(fixture, Keys.returnKey)
        await sut.showAccessDenied(request, anchor: .application)
        #expect(fixture.systemActions.actions.count == 1)
    }

    @Test func brokenAliasesOfferFixAndDelete() async throws {
        let fixture = try await DialogFixture.make()
        let alias = BrokenAliasRequest(alias: URL(filePath: "/tmp/X"), rawTarget: "/Volumes/Gone/X", message: "The alias “X” can’t be opened.", isAlias: true)
        await inLanguage("en") {
            let content = ConfirmationContent.brokenAlias(alias)
            #expect(content.buttons.map(\.title) == ["OK", "Fix Alias…", "Delete Alias"])
            #expect(content.informativeText == "Original: /Volumes/Gone/X")
            let sut = dialogs(fixture)
            answer(fixture, with: "deleteAlias")
            #expect(await sut.showBrokenAlias(alias, anchor: .application) == .deleteAlias)
            answer(fixture, with: "fixAlias")
            #expect(await sut.showBrokenAlias(alias, anchor: .application) == .fixAlias)
            press(fixture, Keys.escape)
            #expect(await sut.showBrokenAlias(alias, anchor: .application) == .ok)
        }
        let link = BrokenAliasRequest(alias: URL(filePath: "/tmp/L"), rawTarget: nil, message: "Points nowhere.", isAlias: false)
        #expect(ConfirmationContent.brokenAlias(link).buttons.map(\.id) == ["ok"])
    }

    @Test func cantFindOffersTheCloseMatch() async throws {
        let fixture = try await DialogFixture.make()
        let suggestion = AddressResolution.NotFound.Suggestion(displayName: "Documents", target: .home, url: URL(filePath: "/Users/alex/Documents"))
        let notFound = AddressResolution.NotFound(input: "Documnts", suggestion: suggestion)
        await inLanguage("en") {
            let content = ConfirmationContent.cantFind(notFound)
            #expect(content.message == "MacExplorer can’t find “Documnts”.")
            #expect(content.informativeText == "Check the spelling and try again.")
            #expect(content.buttons.map(\.title) == ["OK", "Go to “Documents”"])
            #expect(content.style == .warning)
        }
        let sut = dialogs(fixture)
        answer(fixture, with: "goTo")
        #expect(await sut.showCantFind(notFound, anchor: .application))
        press(fixture, Keys.returnKey)
        #expect(!(await sut.showCantFind(notFound, anchor: .application)))
        press(fixture, Keys.escape)
        #expect(!(await sut.showCantFind(AddressResolution.NotFound(input: "xyz"), anchor: .application)))
    }

    @Test func connectDropBoxAndOpenMany() async throws {
        let fixture = try await DialogFixture.make()
        let sut = dialogs(fixture)
        await inLanguage("de") {
            #expect(ConfirmationContent.connect(server: "nas", itemName: "Fotos").message == "Mit „nas“ verbinden, um „Fotos“ zu öffnen?")
            #expect(ConfirmationContent.openMany(count: 23, verb: .open).message == "Möchtest du wirklich 23 Objekte öffnen?")
            #expect(ConfirmationContent.openMany(count: 23, verb: .print).buttons.first?.title == "Drucken")
        }
        press(fixture, Keys.returnKey)
        #expect(await sut.confirmConnect(server: "nas", itemName: "Fotos", anchor: .application))
        press(fixture, Keys.escape)
        #expect(!(await sut.confirmConnect(server: "nas", itemName: "Fotos", anchor: .application)))
        press(fixture, Keys.returnKey)
        #expect(await sut.confirmDropBox(DropBoxWarningRequest(destination: URL(filePath: "/Users/x/Public/Drop Box"), message: "Drop?", itemCount: 5),
                                         anchor: .application))
        press(fixture, Keys.commandPeriod)
        #expect(!(await sut.confirmOpeningMany(count: 23, anchor: .application)))
        press(fixture, Keys.returnKey)
        #expect(await sut.confirmOpeningMany(count: 23, verb: .edit, anchor: .application))
    }

    // MARK: Undo and views

    @Test func undoProblemsMapTheirButtons() async throws {
        let fixture = try await DialogFixture.make()
        let sut = dialogs(fixture)
        let disconnected = UndoProblemRequest(kind: .volumeDisconnected, message: "Can’t undo “Move to Trash”. The items are on “KINGSTON”, which isn’t connected.",
                                              actionName: "Move to Trash", isRedo: false)
        let content = ConfirmationContent.undoProblem(disconnected)
        #expect(content.message == "Can’t undo “Move to Trash”.")
        #expect(content.informativeText == "The items are on “KINGSTON”, which isn’t connected.")
        await inLanguage("en") {
            #expect(ConfirmationContent.undoProblem(disconnected).buttons.map(\.title) == ["OK", "Skip This Step"])
            #expect(ConfirmationContent.undoProblem(UndoProblemRequest(kind: .partial, message: "Some.", actionName: "Move", isRedo: false))
                .buttons.map(\.title) == ["Undo Remaining", "Cancel"])
            #expect(ConfirmationContent.undoProblem(UndoProblemRequest(kind: .partial, message: "Some.", actionName: "Move", isRedo: true))
                .buttons.first?.title == "Redo Remaining")
        }
        answer(fixture, with: "skipStep")
        #expect(await sut.showUndoProblem(disconnected, anchor: .application) == .skipStep)
        press(fixture, Keys.returnKey)
        #expect(await sut.showUndoProblem(disconnected, anchor: .application) == .keep)
        let partial = UndoProblemRequest(kind: .partial, message: "Can’t undo “Move” because some items were moved.", actionName: "Move", isRedo: false)
        press(fixture, Keys.escape)
        #expect(await sut.showUndoProblem(partial, anchor: .application) == .cancel)
        press(fixture, Keys.returnKey)
        #expect(await sut.showUndoProblem(partial, anchor: .application) == .proceed)
        let impossible = UndoProblemRequest(kind: .impossible, message: "Can’t undo.", actionName: "Copy", isRedo: false)
        press(fixture, Keys.escape)
        #expect(await sut.showUndoProblem(impossible, anchor: .application) == .keep)
        let changed = UndoProblemRequest(kind: .needsConfirmation, message: "“a” was changed.", actionName: "Copy", isRedo: false)
        press(fixture, Keys.returnKey)
        #expect(await sut.showUndoProblem(changed, anchor: .application) == .proceed)
    }

    @Test func metadataReadAsksToContinue() async throws {
        let fixture = try await DialogFixture.make()
        let request = MetadataReadConfirmation(property: .dimensions, itemCount: 4_812, volumeName: "server", message: "Sorting needs reads. Continue?")
        let sut = dialogs(fixture)
        press(fixture, Keys.returnKey)
        #expect(await sut.confirmMetadataRead(request, anchor: .application))
        press(fixture, Keys.escape)
        #expect(!(await sut.confirmMetadataRead(request, anchor: .application)))
    }

    // MARK: Generic alerts

    @Test func genericAlertsKeepTheirOrderRolesAndSuppression() async throws {
        let fixture = try await DialogFixture.make()
        let request = AlertRequest(message: "Open the link?", informativeText: "https://example.com",
                                   buttons: [AlertButton(id: "open", title: "Open", role: .default), AlertButton(id: "cancel", title: "Cancel", role: .cancel)],
                                   style: .warning, suppressionTitle: "Don’t ask again", playsAlertSound: true)
        let content = ConfirmationContent.alert(request)
        #expect(content.keepsButtonOrder)
        #expect(content.playsAlertSound)
        let sut = dialogs(fixture)
        answer(fixture, with: "open", check: true)
        #expect(await sut.showAlert(request, anchor: .application) == AlertResponse(buttonID: "open", suppressesFutureAlerts: true))
        #expect(fixture.alertSounds == 1)
        #expect(sut.currentAlert?.buttons.map(\.title) == ["Open", "Cancel"])
        press(fixture, Keys.escape)
        #expect(await sut.showAlert(request, anchor: .application).buttonID == "cancel")
        let plain = AlertRequest(message: "Done")
        press(fixture, Keys.returnKey)
        #expect(await sut.showAlert(plain, anchor: .application) == AlertResponse(buttonID: "ok"))
    }

    @Test func dismissedAlertsAnswerTheCancelChoice() async throws {
        let fixture = try await DialogFixture.make()
        let sut = dialogs(fixture)
        let task = Task { await sut.confirmDropBox(DropBoxWarningRequest(destination: URL(filePath: "/x"), message: "Drop?", itemCount: 1), anchor: .application) }
        _ = try await fixture.waitForPresentation()
        task.cancel()
        #expect(!(await task.value))
        #expect(fixture.host.visible.isEmpty)
    }
}
