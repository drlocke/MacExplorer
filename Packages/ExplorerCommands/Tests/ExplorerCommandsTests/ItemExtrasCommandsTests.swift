import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// Edit with <app> (DEV-150).
extension FileCommandsTests {
    private func editSetup(editors: [String: String] = [:]) async throws -> (CommandFixture, TabModel) {
        let settings: [String: SettingValue] = editors.isEmpty ? [:] : [AppSettings.Keys.integrationsEditors.name: editors.settingValue]
        let fixture = try await CommandFixture.make(settings: settings)
        fixture.files(["notes.txt", "photo.png", "data.xyz123"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        return (fixture, try #require(window.activeTab))
    }

    /// The Edit with title once the editor is resolved.
    private func editTitle(_ fixture: CommandFixture) async throws -> CommandState {
        _ = fixture.state(.fileEdit, surface: .contextMenu)
        try await eventuallyOnMain("the editor resolves") { fixture.state(.fileEdit, surface: .contextMenu).title != nil || fixture.state(.fileEdit, surface: .contextMenu).isHidden }
        return fixture.state(.fileEdit, surface: .contextMenu)
    }

    @Test func editWithNamesTheEditorOfTheType() async throws {
        let (fixture, tab) = try await editSetup()
        try await fixture.select(["Documents/notes.txt"], in: tab)
        #expect(try await editTitle(fixture).title == .selection(.name("TextEdit")))
        LocalizationOverride.withLanguage("de") {
            #expect(fixture.title(.fileEdit, in: fixture.context(surface: .contextMenu)) == "Mit TextEdit bearbeiten")
        }
        try await fixture.select(["Documents/photo.png"], in: tab)
        #expect(try await editTitle(fixture).title == .selection(.name("Preview")))
        #expect(await fixture.perform(.fileEdit, surface: .contextMenu) == .performed)
        try await eventuallyOnMain("the editor opens the file") { !fixture.fakes.applications.openedWithApplication.isEmpty }
        #expect(fixture.fakes.applications.openedWithApplication.last?.application.lastPathComponent == "Preview.app")
    }

    @Test func aConfiguredEditorChangesTheTitle() async throws {
        let (fixture, tab) = try await editSetup(editors: ["public.image": "com.pixelmatorteam.pixelmator.x", "public.plain-text": "com.apple.TextEdit"])
        try await fixture.select(["Documents/photo.png"], in: tab)
        #expect(try await editTitle(fixture).title == .selection(.name("Pixelmator Pro")))
    }

    @Test func editWithIsHiddenWhenTheConfiguredAppIsMissing() async throws {
        let (fixture, tab) = try await editSetup(editors: ["public.image": "com.example.missing"])
        try await fixture.select(["Documents/photo.png"], in: tab)
        #expect(try await editTitle(fixture).isHidden)
        try await fixture.select(["Documents/data.xyz123"], in: tab)
        #expect(try await editTitle(fixture).isHidden, "no editor for the type")
    }
}

/// The item commands beyond round 1 (OPS-G012, DEV-152 … DEV-160, DEV-178, PANE-122 … PANE-140,
/// CMD-502, D-56).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct ItemExtrasCommandsTests {
    private func setup() async throws -> (CommandFixture, WindowModel, TabModel) {
        let fixture = try await CommandFixture.make()
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        fixture.folder("Documents/Folder")
        let window = try await fixture.openWindow(at: "Documents")
        return (fixture, window, try #require(window.activeTab))
    }

    // MARK: D-56

    @Test func newHardLinkLinksTheChosenFileIntoTheFolder() async throws {
        let (fixture, _, _) = try await setup()
        #expect(fixture.state(.fileNewHardLink).isEnabled)
        fixture.dialogs.chosenFolder = nil
        #expect(await fixture.perform(.fileNewHardLink) == .cancelled)
        fixture.dialogs.chosenFolder = fixture.url("Downloads/big.iso")
        #expect(await fixture.perform(.fileNewHardLink) == .performed)
        guard case .createHardLink(let target, let folder, let name)? = fixture.jobs.intents.last else {
            Issue.record("expected a hard link intent, got \(String(describing: fixture.jobs.intents.last))")
            return
        }
        #expect(target == fixture.url("Downloads/big.iso"))
        #expect(folder.commandPath == fixture.folderURL("Documents").commandPath)
        #expect(name == nil, "the engine names it “<name> - Link”")
        guard case .chooseFolder(let request)? = fixture.dialogs.calls.last else { return }
        #expect(request.allowsFiles)
    }

    // MARK: DEV-178

    @Test func fixAliasPointsASymbolicLinkToTheChosenItem() async throws {
        let fixture = try await CommandFixture.make()
        let documents = fixture.folderURL("Documents")
        let link = documents.appending(component: "Link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: documents.appending(component: "gone.txt"))
        let target = try fixture.temp.createFile("root/Users/alex/Documents/new.txt", contents: "new")
        fixture.fileSystem.addFile(link.commandPath, kind: .symlink)
        fixture.fileSystem.addFile(target.commandPath)
        let window = try await fixture.openWindow(at: "Documents")
        try await fixture.select(["Documents/Link"], in: window.activeTab)
        #expect(fixture.state(.fileFixAlias).isEnabled)
        fixture.dialogs.chosenFolder = target
        #expect(await fixture.perform(.fileFixAlias) == .performed)
        guard case .chooseFolder(let request)? = fixture.dialogs.calls.last else { return }
        #expect(request.purpose == .fixAlias)
        #expect(request.itemName == "Link")
        guard case .retargetSymbolicLink(let retargeted, let newTarget)? = fixture.jobs.intents.last else {
            Issue.record("expected a symbolic link retarget, got \(String(describing: fixture.jobs.intents.last))")
            return
        }
        #expect(retargeted == link)
        #expect(newTarget == target)
        // The job the production factory builds for the intent.
        let outcome = try await SymbolicLinkRetargetJob(link: retargeted, newTarget: newTarget).run(in: RecordingOperationContext())
        #expect(outcome.affectedItems == [link])
        #expect(outcome.undo != nil, "Fix Alias can be undone")
        let destination = try FileManager.default.destinationOfSymbolicLink(atPath: link.path(percentEncoded: false))
        #expect(URL(filePath: destination).lastPathComponent == "new.txt")
    }

    @Test func fixAliasPointsAnAliasFileAtTheChosenOriginal() async throws {
        let fixture = try await CommandFixture.make()
        let documents = fixture.folderURL("Documents")
        let old = try fixture.temp.createFile("root/Users/alex/Documents/old.txt", contents: "old")
        let target = try fixture.temp.createFile("root/Users/alex/Documents/new.txt", contents: "new")
        let alias = documents.appending(component: "Report alias")
        let bookmark = try old.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil)
        try URL.writeBookmarkData(bookmark, to: alias)
        fixture.fileSystem.addFile(alias.commandPath, kind: .alias)
        fixture.fileSystem.addFile(target.commandPath)
        let window = try await fixture.openWindow(at: "Documents")
        try await fixture.select(["Documents/Report alias"], in: window.activeTab)
        #expect(fixture.state(.fileFixAlias).isEnabled)
        fixture.dialogs.chosenFolder = target
        #expect(await fixture.perform(.fileFixAlias) == .performed)
        guard case .replaceAliasTarget(let replaced, let newTarget)? = fixture.jobs.intents.last else {
            Issue.record("expected an alias replacement, got \(String(describing: fixture.jobs.intents.last))")
            return
        }
        #expect(replaced == alias)
        #expect(newTarget == target)
        let outcome = try await ReplaceAliasJob(alias: replaced, newTarget: newTarget).run(in: RecordingOperationContext())
        #expect(outcome.failures.isEmpty)
        #expect(outcome.undo != nil)
        let resolved = try URL(resolvingAliasFileAt: alias, options: [.withoutUI, .withoutMounting])
        #expect(resolved.lastPathComponent == "new.txt")
    }

    @Test func fixAliasIsHiddenForOrdinaryFiles() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        let clicked = try #require(tab.contents.item(withID: fixture.id("Documents/a.txt")))
        let context = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .file, clickedItem: clicked)
        #expect(fixture.app.dispatcher.state(of: .fileFixAlias, in: context).isHidden)
    }

    // MARK: OPS-G012

    @Test func resumeCopyReportsAFolderThatIsNoPartialCopy() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Documents/Folder"], in: tab)
        #expect(fixture.state(.fileResumeCopy).isEnabled)
        await fixture.perform(.fileResumeCopy)
        #expect(fixture.jobs.intents.isEmpty)
        #expect(fixture.app.feedback.message(for: window.id)?.text == CommandTexts.notPartialCopy("Folder"))
    }

    /// OPS-G012: File ▸ Resume Copy on the top-level folder of an interrupted copy (it carries
    /// the `de.macexplorer.MacExplorer.partial-copy` attribute, and the operation's journal
    /// exists) submits the job that copies only what is missing; the job finishes the copy and
    /// removes the marker and the journal. When the job ends, the Model's cached "Partial copy"
    /// answer is dropped and the tab redraws the folder, so the badge goes at once.
    @Test func resumeCopyFinishesAnInterruptedCopyAndTheBadgeGoes() async throws {
        let fixture = try await CommandFixture.make()
        for index in 1...4 { try fixture.temp.createFile("Source/Tree/f\(index).txt", contents: "content \(index)") }
        let source = fixture.temp.url("Source/Tree")
        let documents = fixture.folderURL("Documents")
        let partial = documents.appending(component: "Tree", directoryHint: .isDirectory)

        // A copy into Documents that was cancelled after two files.
        let interrupted = RecordingOperationContext(cancelsAfterItems: 2)
        let first = try await TransferJob(mode: .copy, sources: [source], destination: documents, services: fixture.operationServices).run(in: interrupted)
        #expect(first.wasCancelled)
        let operationID = try #require(OperationRecovery.partialCopyOperationID(of: partial), "the partial copy is marked")
        #expect(operationID == interrupted.jobID)
        #expect(fixture.operationServices.journals.journal(for: operationID) != nil, "its journal is kept")
        let copied = Set(try FileManager.default.contentsOfDirectory(atPath: partial.path(percentEncoded: false)).filter { $0.hasSuffix(".txt") })
        #expect(copied.count < 4, "the copy is incomplete")
        let committedInodes = try copied.map { try FileManager.default.attributesOfItem(atPath: partial.appending(component: $0).path(percentEncoded: false))[.systemFileNumber] as? Int }

        // The folder in the window, with its "Partial copy" answer cached by the Model.
        fixture.folder("Documents/Tree")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        try await fixture.select(["Documents/Tree"], in: tab)
        let folder = try #require(tab.contents.item(withID: fixture.id("Documents/Tree")))
        await fixture.app.itemFacts.prepare([folder])
        #expect(fixture.app.itemFacts.partialCopyState(of: folder) == .macExplorer(operationID))
        #expect(fixture.app.itemFacts.partialCopyBadge(of: folder) != nil)
        #expect(fixture.state(.fileResumeCopy).isEnabled)

        #expect(await fixture.perform(.fileResumeCopy) == .performed)
        let job = try #require(fixture.submittedJobs.last as? TransferJob)
        #expect(job.mode == .copy)
        #expect(job.options.resumedOperationID == operationID, "the job resumes the recorded operation")
        #expect(job.items.map(\.source.lastPathComponent) == ["Tree"])
        #expect(job.items.map(\.destinationFolder.commandPath) == [documents.commandPath])

        let outcome = try await fixture.runLastJob()
        #expect(!outcome.wasCancelled)
        #expect(outcome.failures.isEmpty)
        for index in 1...4 {
            #expect(try String(contentsOf: partial.appending(component: "f\(index).txt"), encoding: .utf8) == "content \(index)")
        }
        let inodesAfter = try copied.map { try FileManager.default.attributesOfItem(atPath: partial.appending(component: $0).path(percentEncoded: false))[.systemFileNumber] as? Int }
        #expect(inodesAfter == committedInodes, "files copied before the interruption are not copied again")
        #expect(OperationRecovery.partialCopyOperationID(of: partial) == nil, "the partial-copy marker is gone")
        #expect(fixture.operationServices.journals.journal(for: operationID) == nil, "the journal is gone")
        #expect(fixture.app.itemFacts.partialCopyState(of: folder) == .macExplorer(operationID), "the answer is cached until the job ends")
        #expect(fixture.browser(tab)?.invalidatedItems.contains(folder.id) == false)

        // The engine reports the end of the job: the answer is read again and the tab redraws.
        let engineID = try #require(fixture.fakes.runner.submittedJobs.last?.id)
        fixture.fakes.runner.finish(engineID, outcome: outcome)
        try await eventuallyOnMain("the tab redraws the folder") { fixture.browser(tab)?.invalidatedItems.contains(folder.id) == true }
        await fixture.app.itemFacts.prepare([folder])
        #expect(fixture.app.itemFacts.partialCopyState(of: folder) == .complete)
        #expect(fixture.app.itemFacts.partialCopyBadge(of: folder) == nil, "no badge after the resume")
    }

    @Test func resumeInFinderRevealsTheItem() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/Folder"], in: tab)
        await fixture.perform(.fileResumeInFinder)
        #expect(fixture.finder.revealed.map { $0.map(\.lastPathComponent) } == [["Folder"]])
    }

    // MARK: PANE-122 … PANE-140

    @Test func propertiesTabsOpenForPreviousVersionsDetailsAndCustomize() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        await fixture.perform(.fileRestorePreviousVersions)
        await fixture.perform(.fileRemoveProperties)
        try await fixture.select(["Documents/Folder"], in: tab)
        await fixture.perform(.fileCustomizeFolder)
        let tabs = fixture.dialogs.calls.compactMap { call -> PropertiesRequest.Tab? in
            if case .showProperties(let request) = call { return request.tab }
            return nil
        }
        #expect(tabs == [.previousVersions, .details, .customize])
        #expect(!fixture.state(.fileRemoveProperties).isEnabled, "folders have no removable properties")
    }

    @Test func restorePreviousVersionsFollowsTheVersionProbe() async throws {
        let (fixture, _, tab) = try await setup()
        fixture.versionProbe.withoutVersions.update { $0.insert(fixture.url("Documents/b.txt").commandPath) }
        let handler = try #require(fixture.handlers.handlers.first { $0 is ItemExtrasCommands } as? ItemExtrasCommands)
        try await fixture.select(["Documents/b.txt"], in: tab)
        #expect(fixture.state(.fileRestorePreviousVersions).isEnabled, "enabled while the probe runs")
        await handler.versions.waitForProbes()
        #expect(!fixture.state(.fileRestorePreviousVersions).isEnabled, "no versions found")
        try await fixture.select(["Documents/a.txt"], in: tab)
        _ = fixture.state(.fileRestorePreviousVersions)
        await handler.versions.waitForProbes()
        #expect(fixture.state(.fileRestorePreviousVersions).isEnabled, "versions found")
        _ = fixture.state(.fileRestorePreviousVersions)
        #expect(fixture.versionProbe.probes.current == ["b.txt", "a.txt"], "results are cached")
    }

    @Test func customizeThisFolderTargetsTheCurrentFolderOnTheBackground() async throws {
        let (fixture, window, tab) = try await setup()
        let background = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .folderBackground)
        await fixture.app.dispatcher.perform(.fileCustomizeFolder, in: background)
        guard case .showProperties(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected Properties")
            return
        }
        #expect(request.items.map(\.commandPath) == [fixture.folderURL("Documents").commandPath])
    }

    @Test func browseTimeMachineOpensTheFolder() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        await fixture.perform(.fileBrowseTimeMachine)
        #expect(fixture.systemLinks.opened.current == ["app:" + SystemApp.timeMachine.rawValue + ":Documents"], "a file's folder")
    }

    /// DEV-154: the explanation comes before Time Machine opens; Cancel opens nothing and "Don't
    /// show again" skips it from then on.
    @Test func browseTimeMachineExplainsFirst() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        var shown: [AlertRequest] = []
        fixture.dialogs.alertResponse = { request in
            shown.append(request)
            #expect(fixture.systemLinks.opened.current.isEmpty, "the explanation comes first")
            return AlertResponse(buttonID: "cancel")
        }
        #expect(await fixture.perform(.fileBrowseTimeMachine) == .cancelled)
        #expect(fixture.systemLinks.opened.current.isEmpty, "Cancel opens nothing")
        #expect(shown.map(\.message) == [FileVersionService.browseTimeMachineExplanation])
        #expect(shown.first?.buttons.map(\.id) == ["continue", "cancel"])
        #expect(shown.first?.suppressionTitle == CommandTexts.dontShowAgain)
        LocalizationOverride.withLanguage("en") {
            #expect(FileVersionService.browseTimeMachineExplanation.hasPrefix("Time Machine opens and shows the backups of the folder that is open in Finder."))
        }
        LocalizationOverride.withLanguage("de") {
            #expect(FileVersionService.browseTimeMachineExplanation.hasPrefix("Time Machine wird geöffnet und zeigt die Backups des Ordners"))
        }

        fixture.dialogs.alertResponse = { request in
            shown.append(request)
            return AlertResponse(buttonID: "continue", suppressesFutureAlerts: true)
        }
        #expect(await fixture.perform(.fileBrowseTimeMachine) == .performed)
        #expect(fixture.systemLinks.opened.current == ["app:" + SystemApp.timeMachine.rawValue + ":Documents"])
        #expect(fixture.app.settings[AppSettings.Keys.uiDismissedTips].contains(ItemExtrasCommands.timeMachineTipID))
        await fixture.perform(.fileBrowseTimeMachine)
        #expect(shown.count == 2, "a dismissed explanation is not shown again")
        #expect(fixture.systemLinks.opened.current.count == 2)
    }

    // MARK: DEV-160

    @Test func takeOwnershipConfirmsAndChangesTheOwnerRecursively() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/Folder"], in: tab)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.perform(.fileTakeOwnership) == .cancelled)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "take") }
        #expect(await fixture.perform(.fileTakeOwnership) == .performed)
        guard case .setPermissions(let targets, .takeOwnership(let uid, let recursive))? = fixture.lastIntent else {
            Issue.record("expected Take Ownership")
            return
        }
        #expect(targets.map(\.lastPathComponent) == ["Folder"])
        #expect(uid == getuid() && recursive)
    }

    // MARK: CMD-502

    @Test func showClipboardOpensTheViewer() async throws {
        let (fixture, _, _) = try await setup()
        #expect(fixture.state(.editShowClipboard).isEnabled)
        await fixture.perform(.editShowClipboard)
        #expect(fixture.dialogs.callNames.last == "showClipboard")
        fixture.dialogs.canShowClipboard = false
        #expect(!fixture.state(.editShowClipboard).isEnabled, "a presenter without the window disables it")
    }
}
