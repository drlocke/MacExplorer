import ExplorerCore
import ExplorerModel
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// The cloud commands (DEV-062 … DEV-075) against a fake OneDrive domain and iCloud Drive.
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct CloudCommandsTests {
    private func setup(kind: CloudProviderKind = .oneDrive, name: String = "OneDrive") async throws -> (CommandFixture, WindowModel, TabModel) {
        let fixture = try await CommandFixture.make()
        let root = fixture.folderURL("Cloud")
        fixture.folder("Cloud")
        for (fileName, status) in [("online.txt", CloudItemStatus.cloudOnly), ("local.txt", .downloaded), ("pinned.txt", .pinned), ("paused.txt", .paused),
                                   ("excluded.txt", .excluded)] {
            var item = fixture.fileSystem.addFile(root.commandPath + "/" + fileName)
            item.cloudStatus = status
            fixture.fileSystem.add(item)
        }
        fixture.files(["plain.txt"], in: "Documents")
        fixture.cloud.addProvider(kind, name: name, root: root)
        let window = try await fixture.openWindow(at: "Cloud")
        return (fixture, window, try #require(window.activeTab))
    }

    // MARK: DEV-071

    @Test func theProviderSubmenuIsTitledWithTheProvider() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Cloud/online.txt"], in: tab)
        #expect(fixture.state(.cloudProviderMenu).title == .text("OneDrive"))
        let open = fixture.state(.cloudOpenProviderApp)
        #expect(open.title == .selection(.name("OneDrive")))
        #expect(await fixture.perform(.cloudOpenProviderApp) == .performed)
        #expect(fixture.cloud.calls == ["openApp:com.microsoft.OneDrive"])
        #expect(fixture.state(.cloudICloudSettings).isHidden, "not iCloud Drive")
    }

    @Test func itemsOutsideADomainHaveNoCloudCommands() async throws {
        let (fixture, _, _) = try await setup()
        let window = try await fixture.openWindow(at: "Documents")
        try await fixture.select(["Documents/plain.txt"], in: window.activeTab)
        #expect(!fixture.state(.cloudMenu).isEnabled)
        #expect(fixture.state(.cloudProviderMenu).isHidden)
        #expect(!fixture.state(.cloudDownloadNow).isEnabled)
    }

    @Test func withoutASelectionTheFolderIsTheTarget() async throws {
        let (fixture, _, _) = try await setup()
        #expect(fixture.state(.cloudMenu).isEnabled)
        await fixture.perform(.cloudDownloadNow)
        #expect(fixture.cloud.calls == ["download:Cloud"])
    }

    // MARK: DEV-062 … DEV-066

    @Test func downloadNowKeepOnDeviceAndFreeUpSpace() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Cloud/online.txt"], in: tab)
        #expect(fixture.state(.cloudDownloadNow).isEnabled)
        #expect(!fixture.state(.cloudFreeUpSpace).isEnabled, "nothing local to free")
        await fixture.perform(.cloudDownloadNow)
        try await fixture.select(["Cloud/pinned.txt"], in: tab)
        #expect(fixture.state(.cloudKeepOnDevice).isChecked)
        await fixture.perform(.cloudKeepOnDevice)
        try await fixture.select(["Cloud/local.txt"], in: tab)
        #expect(!fixture.state(.cloudKeepOnDevice).isChecked)
        await fixture.perform(.cloudKeepOnDevice)
        await fixture.perform(.cloudFreeUpSpace)
        #expect(fixture.cloud.calls == ["download:online.txt", "unkeep:pinned.txt", "keep:local.txt", "free:local.txt"])
    }

    /// DEV-066: Download Now starts the downloads and the status bar names them ("Downloading 2
    /// items…" / „2 Objekte werden geladen …“).
    @Test func downloadNowShowsTheDownloadsInTheStatusBar() async throws {
        let (fixture, window, tab) = try await setup()
        let online = fixture.fileSystem.addFile(fixture.folderURL("Cloud").commandPath + "/second.txt")
        var cloudOnly = online
        cloudOnly.cloudStatus = .cloudOnly
        fixture.fileSystem.add(cloudOnly)
        tab.refresh()
        try await eventuallyOnMain("the new item is listed") { tab.contents.item(withID: fixture.id("Cloud/second.txt")) != nil }
        try await fixture.select(["Cloud/online.txt", "Cloud/second.txt"], in: tab)
        #expect(await fixture.perform(.cloudDownloadNow) == .performed)
        #expect(fixture.cloud.calls == ["download:online.txt,second.txt"])
        #expect(fixture.app.feedback.message(for: window.id)?.text == CloudStatusService.downloadingItemsText(count: 2))
        LocalizationOverride.withLanguage("en") { #expect(CloudStatusService.downloadingItemsText(count: 2) == "Downloading 2 items…") }
        LocalizationOverride.withLanguage("de") {
            #expect(CloudStatusService.downloadingItemsText(count: 2).replacingOccurrences(of: "\u{00A0}", with: " ") == "2 Objekte werden geladen …")
        }
    }

    /// DEV-064: Always Keep on This Device is one undo step that restores the previous state of
    /// the changed items only; Redo applies it again.
    @Test func keepOnDeviceIsUndoable() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Cloud/local.txt", "Cloud/pinned.txt"], in: tab)
        #expect(!fixture.state(.cloudKeepOnDevice).isChecked, "not every item is pinned")
        #expect(await fixture.perform(.cloudKeepOnDevice) == .performed)
        #expect(fixture.app.undo.undoActionName == CommandCatalog.title(of: .cloudKeepOnDevice))
        #expect(await fixture.perform(.editUndo) == .performed)
        #expect(fixture.cloud.calls == ["keep:local.txt,pinned.txt", "unkeep:local.txt"], "the already pinned item stays pinned")
        #expect(fixture.app.undo.canRedo)
        #expect(await fixture.perform(.editRedo) == .performed)
        #expect(fixture.cloud.calls.last == "keep:local.txt")
    }

    @Test func failedItemsAreReported() async throws {
        let (fixture, window, tab) = try await setup()
        let online = fixture.url("Cloud/online.txt")
        fixture.cloud.state.update { $0.failures[online] = ExplorerError(.network(.unreachable), url: online) }
        try await fixture.select(["Cloud/online.txt"], in: tab)
        await fixture.perform(.cloudDownloadNow)
        #expect(fixture.app.feedback.message(for: window.id)?.kind == .error)
    }

    // MARK: DEV-069

    @Test func pauseAndResumeSyncing() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Cloud/local.txt"], in: tab)
        #expect(!fixture.state(.cloudPauseSync).isChecked)
        await fixture.perform(.cloudPauseSync)
        try await fixture.select(["Cloud/paused.txt"], in: tab)
        let paused = fixture.state(.cloudPauseSync)
        #expect(paused.isChecked && paused.title == .selection(.variant(.alternate)))
        await fixture.perform(.cloudPauseSync)
        #expect(fixture.cloud.calls == ["pause:local.txt", "resume:paused.txt:-"])
    }

    @Test func resumingWithAConflictAsksWhichVersionWins() async throws {
        let (fixture, _, tab) = try await setup()
        fixture.cloud.state.update { $0.resumeOutcomes = [.conflict, .resumed] }
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cloud") }
        try await fixture.select(["Cloud/paused.txt"], in: tab)
        await fixture.perform(.cloudPauseSync)
        #expect(fixture.cloud.calls == ["resume:paused.txt:-", "resume:paused.txt:" + CloudResumeBehavior.useCloudVersion.rawValue])
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else { return }
        #expect(request.message == CommandTexts.cloudResumeConflict("paused.txt"))
        #expect(request.buttons.map(\.title).prefix(2) == [CloudStatusService.keepMyChangesTitle, CloudStatusService.useCloudVersionTitle])
    }

    // MARK: DEV-067

    @Test func dontSyncThisItemWarnsFirst() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Cloud/local.txt"], in: tab)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.perform(.cloudExcludeFromSync) == .cancelled)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "exclude") }
        await fixture.perform(.cloudExcludeFromSync)
        try await fixture.select(["Cloud/excluded.txt"], in: tab)
        #expect(fixture.state(.cloudExcludeFromSync).isChecked)
        fixture.dialogs.reset()
        await fixture.perform(.cloudExcludeFromSync)
        #expect(fixture.dialogs.calls.isEmpty, "syncing again needs no warning")
        #expect(fixture.cloud.calls == ["exclude:local.txt", "include:excluded.txt"])
    }

    // MARK: DEV-068

    @Test func resolveConflictsKeepsAllVersionsOrTheCurrentOne() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Cloud/local.txt"], in: tab)
        await fixture.perform(.cloudResolveConflicts)
        #expect(fixture.app.feedback.message(for: window.id)?.text == CommandTexts.cloudNoConflicts("local.txt"))
        let contents = fixture.url("Cloud/local.txt")
        fixture.cloud.state.update {
            $0.versions = [CloudFileVersion(id: "v1", isCurrent: true, modificationDate: nil, savingComputer: "MacBook", contentsURL: contents),
                           CloudFileVersion(id: "v2", isCurrent: false, modificationDate: nil, savingComputer: "iMac", contentsURL: contents)]
        }
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "all") }
        await fixture.perform(.cloudResolveConflicts)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the question")
            return
        }
        #expect(request.message == CommandTexts.cloudConflictQuestion("local.txt", count: 2))
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "current") }
        await fixture.perform(.cloudResolveConflicts)
        #expect(fixture.cloud.calls == ["keepAll:local.txt", "keep:v1"])
        try await fixture.select(["Cloud/local.txt", "Cloud/online.txt"], in: tab)
        #expect(!fixture.state(.cloudResolveConflicts).isEnabled, "one file only")
    }

    /// DEV-068: Resolve Conflicts… opens the app's sheet, which lists the current and the
    /// conflicting versions (Keep This Version, Keep Both, Keep All) and resolves the conflict
    /// itself; the fallback alert does not appear.
    @Test func resolveConflictsOpensTheAppsSheet() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Cloud/local.txt"], in: tab)
        fixture.panels.sheets.cloudConflicts = .completed
        #expect(fixture.state(.cloudResolveConflicts).isEnabled)
        #expect(await fixture.perform(.cloudResolveConflicts) == .performed)
        #expect(fixture.panels.sheets.conflictItems.map(\.commandPath) == [fixture.url("Cloud/local.txt").commandPath])
        #expect(!fixture.dialogs.callNames.contains("showAlert"))
        #expect(fixture.cloud.calls.isEmpty, "the sheet keeps the versions itself")
        fixture.panels.sheets.cloudConflicts = .cancelled
        #expect(await fixture.perform(.cloudResolveConflicts) == .cancelled)
        #expect(fixture.panels.sheets.conflictItems.count == 2)
    }

    // MARK: DEV-212

    /// Free Up Space in a whole cloud opens the sheet, which counts first; nothing is freed
    /// before that.
    @Test func freeUpSpaceInACloudOpensTheSheet() async throws {
        let (fixture, _, tab) = try await setup()
        #expect(fixture.state(.cloudFreeUpSpaceInCloud).title == .selection(.name("OneDrive")), "the folder of the cloud is the target")
        #expect(await fixture.perform(.cloudFreeUpSpaceInCloud) == .unavailable, "no sheet, nothing freed")
        fixture.panels.sheets.freeUpCloud = .cancelled
        #expect(await fixture.perform(.cloudFreeUpSpaceInCloud) == .cancelled)
        fixture.panels.sheets.freeUpCloud = .completed
        #expect(await fixture.perform(.cloudFreeUpSpaceInCloud) == .performed)
        try await fixture.select(["Cloud/local.txt"], in: tab)
        #expect(await fixture.perform(.cloudFreeUpSpaceInCloud) == .performed, "from an item in the cloud too")
        #expect(fixture.panels.calls == Array(repeating: "freeUpSpace:OneDrive", count: 4))
        #expect(fixture.cloud.calls.isEmpty)
    }

    /// The plain Free Up Space on the folder of a whole cloud looks first, too.
    @Test func freeUpSpaceOnTheFolderOfACloudOpensTheSheet() async throws {
        let (fixture, _, _) = try await setup()
        fixture.panels.sheets.freeUpCloud = .completed
        #expect(await fixture.perform(.cloudFreeUpSpace) == .performed)
        #expect(fixture.panels.calls == ["freeUpSpace:OneDrive"])
        #expect(fixture.cloud.calls.isEmpty)
    }

    @Test func outsideACloudThereIsNoFreeUpSpaceInACloud() async throws {
        let (fixture, _, _) = try await setup()
        _ = try await fixture.openWindow(at: "Documents")
        #expect(fixture.state(.cloudFreeUpSpaceInCloud).isHidden)
    }

    // MARK: DEV-072

    @Test func iCloudDriveOffersICloudSettings() async throws {
        let (fixture, _, tab) = try await setup(kind: .iCloudDrive, name: "iCloud Drive")
        try await fixture.select(["Cloud/online.txt"], in: tab)
        #expect(fixture.state(.cloudOpenProviderApp).isHidden)
        #expect(fixture.state(.cloudICloudSettings).isEnabled)
        await fixture.perform(.cloudICloudSettings)
        #expect(fixture.fakes.applications.openedAddresses == [CloudCommands.iCloudSettingsURL])
    }
}
