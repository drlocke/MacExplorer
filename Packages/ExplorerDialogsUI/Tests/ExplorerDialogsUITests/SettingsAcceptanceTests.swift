import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// Settings ▸ General: the start location's fallback and the login item's approval button
/// (TAB-035, TAB-071).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct SettingsGeneralAcceptanceTests {
    @Test func anOtherFolderStillOpensAfterARenameAndTheRowShowsTheFallbackAfterItIsDeleted() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        let folder = try fixture.base.temp.createFolder("Users/alex/Projects")
        fixture.base.fakes.fileSystem.addFolder(folder.path(percentEncoded: false))
        fixture.panels.folderAnswers = [[folder]]
        await model.chooseStartLocation(AppSettings.StartLocation.custom.rawValue)
        #expect(fixture.store.settings[AppSettings.Keys.generalStartLocation] == .custom)
        try await eventuallyOnMain("the app follows the new start location") {
            fixture.app.settings[AppSettings.Keys.generalStartLocation] == .custom && model.checkedStartLocation?.hasPrefix("custom|") == true
        }
        await model.refreshStartLocationFallback()
        #expect(!model.startLocationFallsBack)
        #expect(model.startLocationFallbackNote == nil)

        // Renamed: the bookmark follows the folder, new tabs open it under its new name.
        let renamed = folder.deletingLastPathComponent().appending(component: "Projects 2026", directoryHint: .isDirectory)
        try FileManager.default.moveItem(at: folder, to: renamed)
        fixture.base.fakes.fileSystem.move(folder.path(percentEncoded: false), to: renamed.path(percentEncoded: false))
        let afterRename = await fixture.app.startLocations.resolve()
        #expect(!afterRename.didFallBack)
        #expect(afterRename.location.folderURL?.lastPathComponent == "Projects 2026")
        await model.refreshSystemState()
        #expect(model.startLocationFallbackNote == nil)

        // Deleted: new tabs open Home and the row says so.
        try FileManager.default.removeItem(at: renamed)
        fixture.base.fakes.fileSystem.remove(renamed.path(percentEncoded: false))
        let afterDelete = await fixture.app.startLocations.resolve()
        #expect(afterDelete.didFallBack)
        #expect(afterDelete.location == .home)
        await model.refreshSystemState()
        #expect(model.startLocationFallsBack)
        #expect(inLanguageSync("en") { model.startLocationFallbackNote } == "This location isn’t available, so MacExplorer opens Home instead.")
        #expect(inLanguageSync("de") { model.startLocationFallbackNote } == "Dieser Ort ist nicht verfügbar. MacExplorer öffnet stattdessen „Start“.")

        // Choosing another start location clears the note once the app follows it.
        await model.chooseStartLocation(AppSettings.StartLocation.home.rawValue)
        try await eventuallyOnMain("the note disappears") { model.startLocationFallbackNote == nil }
    }

    @Test func theApprovalButtonOpensTheLoginItemsSettings() async throws {
        let fixture = try await SettingsFixture.make()
        fixture.system.loginItem = .requiresApproval
        let model = fixture.model
        await model.refreshSystemState()
        #expect(model.loginItemNote != nil)
        #expect(inLanguageSync("en") { model.loginItemsButtonTitle } == "Open Login Items Settings…")
        #expect(inLanguageSync("de") { model.loginItemsButtonTitle } == "Anmeldeobjekte-Einstellungen öffnen\u{00A0}…")
    }
}

/// Settings ▸ View ▸ Folder views (VIEW-074, VIEW-075) and the Finder-mirrored Hidden items
/// row (VIEW-212).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct SettingsFolderViewsTests {
    @Test func theTargetFollowsTheKeyWindowsActiveTab() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        #expect(model.folderViewTarget == nil, "no browser window")
        let window = try await fixture.base.openWindow(at: "Documents")
        let target = try #require(model.folderViewTarget)
        #expect(target.folderName == "Documents")
        let english = inLanguageSync("en") { FolderViewTarget(folderName: target.folderName, folderTypeTitle: "Documents", template: target.template,
                                                              preset: target.preset).line }
        #expect(english == "Current folder: Documents (Documents)")
        #expect(inLanguageSync("de") { target.line }.hasPrefix("Aktueller Ordner: "))

        // Another tab becomes active: the line names its folder.
        let downloads = fixture.base.url("Downloads")
        fixture.base.fakes.fileSystem.addFolder(downloads.path(percentEncoded: false))
        let tab = window.openTab(at: .folder(downloads), activate: true)
        try await fixture.base.waitUntilResolved(tab)
        #expect(model.folderViewTarget?.folderName == "Downloads")

        // Home has no folder view: the buttons are disabled.
        _ = await tab.navigate(to: .home)
        try await eventuallyOnMain("Home is shown") { tab.location == .home }
        #expect(model.folderViewTarget == nil)
    }

    @Test func applyToFoldersAsksAndIsUndoable() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        try await fixture.base.openWindow(at: "Documents")
        let before = fixture.app.stores.viewSettings.records

        fixture.alertAnswers = ["cancel"]
        await inLanguage("en") { await model.applyToFolders() }
        let question = try #require(fixture.alerts.last)
        #expect(question.message == "Do you want all folders of this type to match this folder’s view settings?")
        #expect(question.buttons.map(\.title) == ["Apply", "Cancel"])
        #expect(question.buttons.map(\.role) == [.default, .cancel])
        #expect(fixture.app.stores.viewSettings.records == before, "Cancel changes nothing")

        fixture.alertAnswers = ["apply"]
        await model.applyToFolders()
        #expect(fixture.app.stores.viewSettings.records != before, "the template default is recorded")
        #expect(model.undoManager.canUndo)
        model.undoManager.undo()
        #expect(fixture.app.stores.viewSettings.records == before, "Undo restores the previous records")
    }

    @Test func applyToFoldersMentionsPinnedFolders() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        let window = try await fixture.base.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let resolution = try #require(tab.resolvedView.resolution)
        let other = fixture.base.url("Documents/Pinned")
        let context = ViewSettingsResolver.Context(key: ViewSettingsResolver.FolderKey(path: other.path(percentEncoded: false)),
                                                   detectedTemplate: tab.resolvedView.settings.template)
        fixture.app.stores.viewSettings.setPinned(true, for: context, effective: tab.resolvedView.settings, basePreset: resolution.basePreset)
        #expect(fixture.app.stores.viewSettings.hasPinnedEntries(of: tab.resolvedView.settings.template))
        fixture.alertAnswers = ["cancel"]
        await inLanguage("en") { await model.applyToFolders() }
        #expect(fixture.alerts.last?.informativeText == "Folders set to “Always open in this view” keep their settings.")
    }

    @Test func resetFoldersIsDestructiveWithCancelAsDefaultAndUndoable() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        try await fixture.base.openWindow(at: "Documents")
        fixture.alertAnswers = ["apply"]
        await model.applyToFolders()
        let applied = fixture.app.stores.viewSettings.records

        fixture.alertAnswers = ["cancel"]
        await inLanguage("en") { await model.resetFolders() }
        let alert = try #require(fixture.alerts.last)
        #expect(alert.message == "Do you want to reset all folders of this type to their default view settings?")
        #expect(alert.style == .warning)
        #expect(alert.buttons.first?.id == "cancel")
        #expect(alert.buttons.first?.role == .default, "Cancel is the default button")
        #expect(alert.buttons.last?.role == .destructive)
        #expect(alert.buttons.last?.title == "Reset Folders")
        #expect(fixture.app.stores.viewSettings.records == applied, "Cancel keeps the records")

        fixture.alertAnswers = ["reset"]
        await model.resetFolders()
        #expect(fixture.app.stores.viewSettings.records != applied)
        model.undoManager.undo()
        #expect(fixture.app.stores.viewSettings.records == applied, "Undo reverts Reset Folders")
    }

    @Test func libraryAndGalleryTabsHaveNoTarget() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        try await fixture.base.openWindow(at: .gallery)
        #expect(model.folderViewTarget == nil)
    }

    @Test func aFinderMirroredHiddenItemsRowIsDisabledWithTheFootnote() async throws {
        let fixture = try await SettingsFixture.make(settings: ["integrations.finder.useFinderVisibilitySettings": .bool(true)],
                                                     finder: ["AppleShowAllFiles": .bool(true)])
        fixture.store.refreshFinderPreferences()
        let model = fixture.model
        model.refresh()
        let key = AppSettings.Keys.viewShowHiddenItems.name
        #expect(model.mirroredKeys.contains(key))
        #expect(model.bool(key), "Finder shows all files")
        #expect(!model.isEditable(key))
        #expect(model.footnote(for: key) == SettingsStore.finderMirrorFootnote)
        let row = try #require(SettingsLayout.sections(for: .view).flatMap(\.rows).first { $0.key == key })
        #expect(!model.isEnabled(row))
        #expect(!model.write(.bool(false), forKey: key), "a mirrored key cannot be written")
        #expect(model.bool(key))
    }
}

/// Settings ▸ Navigation ▸ Navigation pane (PANE-169: the order of the sections without a mouse).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct SettingsNavigationSectionsTests {
    @Test func theArrowsMoveASectionAndUndoRestoresTheOrder() async throws {
        let key = AppSettings.Keys.navigationPaneSectionOrder
        let stored = ["cloud", "quickAccess", "locations", "tags", "workspaces", "timeline", "servers"]
        let fixture = try await SettingsFixture.make(settings: [key.name: stored.settingValue])
        let model = fixture.model
        #expect(SettingsLayout.sections(for: .navigation).contains { $0.rows.contains { $0.control == .custom(.navigationSections) && $0.key == key.name } })
        #expect(model.navigationSections == [.cloud, .quickAccess, .locations, .tags, .workspaces, .servers])
        model.moveNavigationSection(.servers, by: -1)
        #expect(fixture.store.settings[key] == ["cloud", "quickAccess", "locations", "tags", "servers", "workspaces", "timeline"], "the unknown section stays")
        model.moveNavigationSection(.cloud, by: -1)
        #expect(fixture.store.settings[key].first == "cloud", "the first one cannot move up")
        model.undoManager.undo()
        #expect(fixture.store.settings[key].last == "servers")
    }
}

/// Settings ▸ Navigation ▸ Home (PANE-040: Customize Home… hides a section and moves Recent
/// above Quick access).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct SettingsHomeSectionsTests {
    @Test func favoritesCanBeHiddenAndRecentMovedAboveQuickAccess() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        let section = try #require(SettingsLayout.sections(for: .navigation).first { $0.rows.contains { $0.control == .custom(.homeSections) } })
        #expect(section.keys.contains(AppSettings.Keys.navigationHomeSections.name))

        model.setHomeSection(.favorites, visible: false)
        #expect(model.homeSections.first { $0.id == .favorites }?.visible == false)
        while let recent = model.homeSections.firstIndex(where: { $0.id == .recent }),
              let quickAccess = model.homeSections.firstIndex(where: { $0.id == .quickAccess }), recent > quickAccess {
            model.moveHomeSection(.recent, by: -1)
        }
        let stored = fixture.store.settings[AppSettings.Keys.navigationHomeSections]
        let recentIndex = try #require(stored.firstIndex { $0.id == .recent })
        let quickAccessIndex = try #require(stored.firstIndex { $0.id == .quickAccess })
        #expect(recentIndex < quickAccessIndex, "the order persists in navigation.home.sections")
        #expect(stored.first { $0.id == .favorites }?.visible == false)
        #expect(fixture.stored(AppSettings.Keys.navigationHomeSections.name) != nil)

        // Moving the first section further up does nothing; each change is one undo step.
        let first = stored[0].id
        model.moveHomeSection(first, by: -1)
        #expect(fixture.store.settings[AppSettings.Keys.navigationHomeSections] == stored)
        model.undoManager.undo()
        #expect(fixture.store.settings[AppSettings.Keys.navigationHomeSections] != stored)
        #expect(inLanguageSync("en") { SettingsModel.homeSectionTitle(.recent) } == "Recent")
        #expect(inLanguageSync("de") { SettingsModel.homeSectionTitle(.quickAccess) } == "Schnellzugriff")
    }
}

/// Settings ▸ Search ▸ Search scope and Index (SEARCH-G001, SRCH-100, SRCH-101).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct SettingsSearchAcceptanceTests {
    @Test func theScopePopUpListsTheThreeChoicesInFindersOrderWithTheFootnote() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        let key = AppSettings.Keys.searchDefaultScope.name
        #expect(inLanguageSync("en") { model.choices(for: key).map(\.title) }
            == ["Search This Mac", "Search the Current Folder", "Use the Previous Search Scope"])
        #expect(inLanguageSync("de") { model.choices(for: key).map(\.title) }
            == ["Diesen Mac durchsuchen", "Aktuellen Ordner durchsuchen", "Letzten Suchbereich verwenden"])
        #expect(model.settings[AppSettings.Keys.searchDefaultScope] == .currentFolder, "a fresh install searches the current folder")
        #expect(inLanguageSync("en") { model.defaultSearchScopeFootnote }
            == "“Search the Current Folder” includes all subfolders, like Windows File Explorer.")
        #expect(inLanguageSync("de") { model.defaultSearchScopeFootnote }
            == "„Aktuellen Ordner durchsuchen“ schließt alle Unterordner ein – wie im Windows-Explorer.")
        #expect(model.defaultSearchScopeValueHelp == nil)
        model.write(.string("previous"), forKey: key)
        #expect(inLanguageSync("en") { model.defaultSearchScopeValueHelp } == "Starts each new search with the scope you last chose in the scope bar.")
        #expect(inLanguageSync("de") { model.defaultSearchScopeValueHelp }
            == "Startet jede neue Suche mit dem Suchbereich, den du zuletzt in der Suchleiste ausgewählt hast.")
        fixture.alertAnswers = ["restore"]
        #expect(await model.requestRestoreDefaults(.search))
        #expect(fixture.store.settings[AppSettings.Keys.searchDefaultScope] == .currentFolder)
    }

    @Test func mountingAndUnmountingAVolumeRefreshesTheIndexTable() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        let data = FakeVolumeEvents.volume(name: "Data", mountPoint: "/Volumes/Data", uuid: "DATA-1", kind: .usbDrive)
        try await fixture.setVolumes([data])
        await model.refreshSystemState()
        try await eventuallyOnMain("the table lists Data") { model.indexVolumes.map(\.name) == ["Data"] && model.indexVolumes[0].status != nil }
        let image = FakeVolumeEvents.volume(name: "Image", mountPoint: "/Volumes/Image", uuid: "IMG-2", kind: .diskImage)
        fixture.system.indexStatuses["/Volumes/Image"] = .disabled
        let started = ContinuousClock.now
        try await fixture.setVolumes([data, image])
        try await eventuallyOnMain("the mounted image appears with its status") {
            model.indexVolumes.map(\.name) == ["Data", "Image"] && model.indexVolumes.last?.status == .disabled
        }
        try await fixture.setVolumes([data])
        try await eventuallyOnMain("the unmounted image disappears") { model.indexVolumes.map(\.name) == ["Data"] }
        #expect(ContinuousClock.now - started < .seconds(2), "the table follows mounts within 2 s")
    }

    @Test func theMayStillBeIndexingHintFollowsTheProbe() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        fixture.system.probeResult = .upToDate
        await model.refreshSystemState()
        await model.waitForIndexingProbe()
        #expect(model.indexHint == nil)
        let second = SettingsModel(app: fixture.app, environment: fixture.environment)
        fixture.system.probeResult = .mayStillBeIndexing
        await second.refreshSystemState()
        await second.waitForIndexingProbe()
        #expect(second.indexMayStillBeIndexing)
        #expect(second.indexHint == IndexStatusService.mayStillBeIndexingHint)
        #expect(inLanguageSync("en") { second.indexHint } == "Spotlight may still be indexing; results can be incomplete.")
    }

    @Test func theIndexSectionExplainsTheSpotlightModelInBothLanguages() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        let english = inLanguageSync("en") { model.indexExplanation }
        let german = inLanguageSync("de") { model.indexExplanation }
        #expect(english.contains("Spotlight"))
        #expect(german.contains("Spotlight"))
        #expect(english != german)
        #expect(SettingsLayout.sections(for: .search).first { $0.sectionID == "index" }?.rows.first?.control == .custom(.indexTable))
    }
}

/// Settings ▸ Integrations ▸ Source control without git (DEV-127).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct SettingsGitAcceptanceTests {
    @Test func withoutGitTheHintAppearsAndGitIsNeverRun() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        await model.refreshSystemState()
        #expect(model.gitUnavailableNote == nil)
        fixture.system.gitReason = .gitNotInstalled
        await model.refreshSystemState()
        #expect(model.gitUnavailableNote == GitUnavailableReason.gitNotInstalled.message)
        #expect(model.gitUnavailableNote?.isEmpty == false)
    }

    @Test func theLiveServiceReportsAMissingGitWithoutRunningIt() async {
        let runner = RecordingNoGitRunner()
        let service = GitStatusService(processRunner: runner, toolLocator: GitToolLocator(processRunner: runner, isExecutable: { _ in false }),
                                       watchesMetadata: false)
        let system = LiveSettingsSystemServices(git: service)
        #expect(await system.gitUnavailableReason() == .gitNotInstalled)
        #expect(!runner.executables.contains { $0.lastPathComponent == "git" }, "git is never executed")
    }
}

/// The key recorder pre-fills the catalog's suggested chords (MENUS-G23).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct ShortcutSuggestionTests {
    @Test func theRecorderPrefillsTheSuggestionsOfCommandsWithoutShortcuts() async throws {
        let fixture = try await SettingsFixture.make()
        let keyboard = KeyboardSettingsModel(settings: fixture.model)
        let expected: [(CommandID, Character)] = [(.toolsOpenInTerminal, "t"), (.editMoveTo, "m"), (.editCopyTo, "c"), (.fileNewTextDocument, "n")]
        for (command, character) in expected {
            let suggestion = try #require(keyboard.suggestedRecording(for: command), "\(command)")
            #expect(suggestion.chord == KeyChord(.character(character), [.control, .shift, .command]))
            #expect(keyboard.suggestionTitle(for: command)?.hasPrefix("⌃⇧⌘") == true)
        }
        #expect(keyboard.suggestedRecording(for: .editCopy) == nil, "a command with a shortcut gets no suggestion")
    }

    @Test func nothingIsAssignedUntilReturnConfirms() async throws {
        let fixture = try await SettingsFixture.make()
        let keyboard = KeyboardSettingsModel(settings: fixture.model)
        let command = CommandID.toolsOpenInTerminal
        let suggestion = try #require(keyboard.suggestedRecording(for: command))
        let control = ShortcutRecorderControl()
        var announced: [String] = []
        var recorded: [RecordedKey] = []
        control.placeholder = "Type a shortcut"
        control.suggestion = suggestion
        control.suggestionTitle = keyboard.suggestionTitle(for: command)
        control.announce = { announced.append($0) }
        control.onRecord = { recorded.append($0) }
        inLanguageSync("en") { control.startRecording() }
        #expect(control.isRecording)
        #expect(announced.last?.contains("⌃⇧⌘") == true, "the pre-filled chord is announced")
        #expect(fixture.app.keyBindings.shortcuts(for: command).isEmpty, "opening the recorder assigns nothing")

        // ⎋ cancels: still nothing assigned.
        control.handle(keyEvent("\u{1b}", keyCode: 53))
        #expect(recorded.isEmpty)
        #expect(!control.isRecording)

        // Return confirms the suggestion.
        control.startRecording()
        control.handle(keyEvent("\r", keyCode: 36))
        #expect(recorded == [suggestion])
        #expect(await keyboard.record(suggestion, for: command) == .assigned)
        #expect(keyboard.suggestedRecording(for: command) == nil, "once assigned, nothing is suggested")
    }
}

/// A process runner that records whether anything ran (git must not run without git).
nonisolated final class RecordingNoGitRunner: ProcessRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var ran: [URL] = []

    /// The executables that were started.
    var executables: [URL] { lock.withLock { ran } }

    func run(_ request: ProcessRequest) async throws -> ProcessResult {
        lock.withLock { ran.append(request.executable) }
        throw ExplorerError(.notFound)
    }

    func stream(_ request: ProcessRequest) -> AsyncThrowingStream<ProcessOutput, any Error> {
        lock.withLock { ran.append(request.executable) }
        return AsyncThrowingStream { $0.finish(throwing: ExplorerError(.notFound)) }
    }
}
