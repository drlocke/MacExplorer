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

/// Settings ▸ Search (SRCH-071, SRCH-013, SEARCH-G006).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct SettingsSearchTabTests {
    @Test func theSixSectionsAreInWindowsOrder() {
        let english = inLanguageSync("en") { SettingsLayout.sections(for: .search).compactMap(\.title) }
        #expect(english == ["How to search", "When searching non-indexed locations", "Search scope", "While typing", "Matching", "Index"])
        let german = inLanguageSync("de") { SettingsLayout.sections(for: .search).compactMap(\.title) }
        #expect(german == ["Suchmethode", "Beim Durchsuchen nicht indizierter Orte", "Suchbereich", "Während der Eingabe", "Übereinstimmung", "Index"])
        #expect(inLanguageSync("en") { SettingsStrings.plainLabel(for: "search.bypassIndex") }
                == "Don’t use the Spotlight index when searching folders (searches might take longer)")
    }

    @Test func restoreDefaultsKeepsTheNameIndexLocations() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        let folder = try fixture.base.temp.createFolder("Users/alex/Index")
        fixture.panels.folderAnswers = [[folder]]
        await model.addFolders(toKey: AppSettings.Keys.searchNameIndexLocations.name)
        #expect(model.bookmarks(forKey: AppSettings.Keys.searchNameIndexLocations.name).count == 1)
        model.setToggle(true, forKey: "search.fuzzyNames")
        model.setToggle(false, forKey: "search.resultsWhileTyping")
        let alert = inLanguageSync("en") { model.restoreDefaultsAlert(for: .search) }
        #expect(alert.message == "Restore the default settings on the “Search” tab?")
        #expect(alert.informativeText == "2 settings will change.")
        fixture.alertAnswers = ["restore"]
        #expect(await model.requestRestoreDefaults(.search))
        #expect(!fixture.store.settings[AppSettings.Keys.searchFuzzyNames])
        #expect(fixture.store.settings[AppSettings.Keys.searchResultsWhileTyping])
        #expect(model.bookmarks(forKey: AppSettings.Keys.searchNameIndexLocations.name).count == 1)
        model.undoManager.undo()
        #expect(fixture.store.settings[AppSettings.Keys.searchFuzzyNames])
    }

    @Test func aChangeFromTheSearchOptionsMenuReachesTheOpenWindow() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        #expect(!model.bool("search.includeCompressedFiles"))
        _ = fixture.store.set(true, for: AppSettings.Keys.searchIncludeCompressedFiles)
        try await eventuallyOnMain("the model follows the store") { model.bool("search.includeCompressedFiles") }
    }

    @Test func theWebSearchTemplateIsValidated() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        let key = AppSettings.Keys.searchWebSearchURL.name
        let problem = inLanguageSync("en") { model.setWebSearchURL("ftp://example.com") }
        #expect(problem == "Enter a web address that starts with https:// and contains %@ where the search terms go.")
        #expect(model.inlineErrors[key] != nil)
        #expect(model.setWebSearchURL("  https://duckduckgo.com/?q=%@ ") == nil)
        #expect(fixture.stored(key) == .string("https://duckduckgo.com/?q=%@"))
        #expect(model.inlineErrors[key] == nil)
    }

    @Test func finderSearchScopeIsAdoptedOnlyWhenItDiffers() async throws {
        let fixture = try await SettingsFixture.make()
        fixture.system.finderSearchScope = .thisMac
        let model = fixture.model
        #expect(model.canAdoptFinderSearchScope)
        model.adoptFinderSearchScope()
        #expect(fixture.store.settings[AppSettings.Keys.searchDefaultScope] == .thisMac)
        #expect(!model.canAdoptFinderSearchScope)
    }

    @Test func contentExtractorsKeepTheCatalogOrder() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        model.setContentType(.imageText, enabled: true)
        model.setContentType(.plainText, enabled: false)
        let stored = fixture.store.settings[AppSettings.Keys.searchContentTypes]
        #expect(stored.last == .imageText)
        #expect(!stored.contains(.plainText))
        #expect(stored == AppSettings.ContentExtractor.allCases.filter(stored.contains))
    }

    // MARK: SRCH-102

    @Test func theIndexTableOffersTurnOnIndexingForLocalVolumesWithoutIndexing() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        var performed: [CommandPayload?] = []
        // Like ExplorerCommands' handler: offered (titled) for a `.url` payload, the plain menu
        // command otherwise.
        fixture.app.commands.register(BlockCommandHandler([.searchChangeIndexedLocations]) { _, context in
            guard case .url? = context.payload else { return .disabled }
            return CommandState(title: .text("Turn On Indexing for This Volume…"))
        } perform: { _, context in
            performed.append(context.payload)
            return .performed
        })
        let usb = FakeVolumeEvents.volume(name: "USB", mountPoint: "/Volumes/USB")
        let data = FakeVolumeEvents.volume(name: "Data", mountPoint: "/Volumes/Data")
        let share = FakeVolumeEvents.volume(name: "Share", mountPoint: "/Volumes/Share", kind: .network, fileSystemType: "smbfs",
                                            remountURL: URL(string: "smb://nas/Share"), volumeClass: .network)
        fixture.system.indexStatuses = ["/Volumes/USB": .disabled, "/Volumes/Data": .enabled]
        try await fixture.setVolumes([usb, data, share])
        model.refreshIndexVolumes()
        try await eventuallyOnMain("the states are read") { model.indexVolumes.allSatisfy { $0.status != nil } }
        let rows = Dictionary(uniqueKeysWithValues: model.indexVolumes.map { ($0.name, $0) })
        let usbRow = try #require(rows["USB"])
        #expect(!model.turnOnIndexingState(for: usbRow).isHidden, "offered for a local volume with indexing off")
        #expect(model.turnOnIndexingState(for: usbRow).isEnabled)
        #expect(model.turnOnIndexingTitle(for: usbRow) == "Turn On Indexing for This Volume…", "the handler's title")
        #expect(model.turnOnIndexingState(for: try #require(rows["Data"])).isHidden, "not for an indexed volume")
        #expect(model.turnOnIndexingState(for: try #require(rows["Share"])).isHidden, "not for a network share")
        await model.turnOnIndexing(for: usbRow)
        #expect(performed == [.url(usb.mountPoint)], "search.changeIndexedLocations with the volume as payload")
        await model.turnOnIndexing(for: try #require(rows["Data"]))
        #expect(performed.count == 1, "a hidden command does nothing")
    }

    // MARK: SRCH-104

    @Test func automaticNameIndexLocationsAreListedAndRemovedForGood() async throws {
        var databaseFolder: URL?
        let fixture = try await SettingsFixture.make(settings: [AppSettings.Keys.searchNameIndexEnabled.name: .bool(true),
                                                                AppSettings.Keys.searchNameIndexAddFrequentLocations.name: .bool(true)]) { temp, fakes in
            let folder = temp.url("NameIndex")
            databaseFolder = folder
            fakes.nameIndex = NameIndex(directory: folder, enumerator: FileManagerDirectoryEnumerator(), scheduler: nil)
        }
        #expect(databaseFolder != nil)
        let controller = try #require(fixture.app.nameIndex)
        let index = try #require(controller.index)
        await controller.waitUntilApplied()
        #expect(controller.isOpen)
        let projects = try fixture.base.temp.createFolder("Users/alex/Projects")
        let now = Date()
        let days = (0..<5).compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: now) }
        #expect(try await index.considerAutomaticAddition(of: projects, visitDates: days, now: now, isIndexedBySpotlight: false))
        let key = AppSettings.Keys.searchNameIndexLocations.name
        let model = fixture.model
        await model.refreshSystemState()
        let english = inLanguageSync("en") { model.listEntries(forKey: key) }
        let automatic = try #require(english.first { if case .automatic = $0.kind { true } else { false } })
        #expect(automatic.title == "~/Projects")
        #expect(automatic.detail == "Added automatically")
        #expect(inLanguageSync("de") { model.listEntries(forKey: key) }.last?.detail == "Automatisch hinzugefügt")
        #expect(model.bookmarks(forKey: key).isEmpty, "automatic locations are not stored in the setting")
        await model.removeListEntries([automatic.id], fromKey: key)
        #expect(!model.listEntries(forKey: key).contains { $0.id == automatic.id }, "− removes it")
        #expect(index.locations().isEmpty)
        #expect(try await !index.considerAutomaticAddition(of: projects, visitDates: days, now: now, isIndexedBySpotlight: false),
                "a removed location is never added automatically again")
    }

    @Test func manualLocationsAreRemovedFromTheSettingWithMinus() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        let first = try fixture.base.temp.createFolder("Users/alex/One")
        let second = try fixture.base.temp.createFolder("Users/alex/Two")
        fixture.panels.folderAnswers = [[first, second]]
        let key = AppSettings.Keys.searchNameIndexLocations.name
        await model.addFolders(toKey: key)
        let entries = model.listEntries(forKey: key)
        #expect(entries.map(\.title) == ["~/One", "~/Two"])
        #expect(entries.allSatisfy { $0.detail == nil })
        await model.removeListEntries([entries[0].id], fromKey: key)
        #expect(model.listEntries(forKey: key).map(\.title) == ["~/Two"])
    }

    @Test func rebuildingAnIndexAsksFirstAndRunsWithAdministratorRights() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        let volume = SettingsIndexVolume(mountPoint: URL(filePath: "/Volumes/Data"), name: "Data", isLocal: true)
        fixture.alertAnswers = ["cancel"]
        await model.rebuildIndex(of: volume)
        #expect(!fixture.system.calls.contains(.rebuildIndex(volume.mountPoint)))
        fixture.alertAnswers = ["rebuild"]
        await model.rebuildIndex(of: volume)
        #expect(fixture.system.calls.contains(.rebuildIndex(volume.mountPoint)))
    }
}

/// Settings ▸ Files ▸ Context menus (CMD-194).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct SettingsFilesTabTests {
    @Test func theContextMenuSectionHasTheSevenControlsAndThePreview() throws {
        let section = try #require(SettingsLayout.sections(for: .files).first { $0.sectionID == "contextMenus" })
        #expect(section.keys == ["files.contextMenu.style", "files.contextMenu.groupManageFile", "files.contextMenu.clipboardCommands",
                                 "files.contextMenu.propertiesAtBottom", "files.contextMenu.quickActions", "files.contextMenu.macAdditions",
                                 "files.contextMenu.hiddenCommands"])
        #expect(section.rows.last?.control == .custom(.contextMenuPreview))
        #expect(inLanguageSync("de") { SettingsStrings.plainLabel(for: "files.contextMenu.style") } == "Menüstil")
        #expect(inLanguageSync("en") { SettingsStrings.valueTitle(key: "files.contextMenu.style", value: "full") } == "Full (Windows 10 classic)")
    }

    @Test func hidingSendToRemovesItFromThePreview() async throws {
        let fixture = try await SettingsFixture.make(settings: ["files.contextMenu.style": .string("full")])
        let model = fixture.model
        #expect(SettingsModel.hideableContextMenuCommands.contains(.shareSendToMenu))
        let title = CommandCatalog.title(of: .shareSendToMenu)
        #expect(model.contextMenuPreview.contains { $0.title == title })
        model.setContextMenuCommand(.shareSendToMenu, hidden: true)
        #expect(model.isContextMenuCommandHidden(.shareSendToMenu))
        #expect(fixture.store.settings[AppSettings.Keys.filesContextMenuHiddenCommands] == [.shareSendToMenu])
        #expect(!model.contextMenuPreview.contains { $0.title == title })
        model.setContextMenuCommand(.shareSendToMenu, hidden: false)
        #expect(model.contextMenuPreview.contains { $0.title == title })
    }

    @Test func propertiesMoveUpWhenNotAtTheBottom() async throws {
        let fixture = try await SettingsFixture.make(settings: ["files.contextMenu.style": .string("full")])
        let model = fixture.model
        let title = CommandCatalog.title(of: .fileProperties)
        let before = try #require(model.contextMenuPreview.lastIndex { $0.title == title && $0.level == 0 })
        model.setToggle(false, forKey: "files.contextMenu.propertiesAtBottom")
        let after = try #require(model.contextMenuPreview.lastIndex { $0.title == title && $0.level == 0 })
        #expect(after < before)
    }

    @Test func restoreDefaultsOfTheFilesTabRestoresTheContextMenuDefaults() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        model.write(.string("full"), forKey: "files.contextMenu.style")
        model.setContextMenuCommand(.shareSendToMenu, hidden: true)
        fixture.alertAnswers = ["restore"]
        #expect(await model.requestRestoreDefaults(.files))
        #expect(fixture.store.settings[AppSettings.Keys.filesContextMenuStyle] == .compact)
        #expect(fixture.store.settings[AppSettings.Keys.filesContextMenuHiddenCommands].isEmpty)
    }
}

/// Settings ▸ Accessibility (A11Y-G140, A11Y-G080).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct AccessibilitySettingsPaneTests {
    @Test func theTabHasTheFourSectionsWithExactlyTheAppendixKeys() {
        let sections = SettingsLayout.sections(for: .accessibility)
        #expect(inLanguageSync("de") { sections.compactMap(\.title) } == ["Text", "VoiceOver", "Tastatur und Zeiger", "Bewegung"])
        let keys = Set(sections.flatMap(\.keys))
        #expect(keys == Set(AppSettings.descriptors(for: .accessibility).map(\.key)))
        #expect(sections.flatMap(\.rows).contains { $0.control == .custom(.accessibilitySettingsButton) })
        #expect(inLanguageSync("en") { loc("settings.accessibility.openSystemSettings") } == "Open System Accessibility Settings…")
        #expect(inLanguageSync("en") { SettingsTab.accessibility.title } == "Accessibility")
        #expect(inLanguageSync("de") { SettingsTab.accessibility.title } == "Bedienungshilfen")
    }

    @Test func textSizeFollowsTheSystemOrSnapsToTheSteps() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        #expect(model.customTextSize == nil)
        model.setCustomTextSize(1.3)
        #expect(model.customTextSize == 1.25)
        #expect(fixture.stored("accessibility.textSize") == .double(1.25))
        model.setCustomTextSize(nil)
        #expect(model.customTextSize == nil)
        #expect(SettingsModel.textSizeSteps == [0.85, 1.0, 1.25, 1.5, 1.75, 2.0, 2.25])
    }

    @Test func restoreDefaultsResetsOnlyAccessibilityKeys() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        model.setToggle(false, forKey: "accessibility.announceOperations")
        model.setToggle(true, forKey: "view.compactView")
        fixture.alertAnswers = ["restore"]
        #expect(await model.requestRestoreDefaults(.accessibility))
        #expect(fixture.store.settings[AppSettings.Keys.accessibilityAnnounceOperations])
        #expect(fixture.store.settings[AppSettings.Keys.viewCompactView])
    }

    @Test func everyControlsAccessibilityLabelIsItsVisibleLabel() {
        for row in SettingsLayout.sections(for: .accessibility).flatMap(\.rows) {
            guard let key = row.key else { continue }
            let label = inLanguageSync("en") { SettingsStrings.plainLabel(for: key) }
            #expect(!label.isEmpty && !label.hasSuffix(":"), "\(key)")
        }
    }
}

/// The `System` rows and the General tab's dedicated controls (DEV-196, D-09, MENUS-G18, NAV-120).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct SettingsSystemRowsTests {
    @Test func theLoginItemChangesOnlyOnTheUsersClick() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        await model.refreshSystemState()
        #expect(fixture.system.calls.isEmpty)
        #expect(!model.loginItem.isOn)
        await model.setOpenAtLogin(true)
        #expect(fixture.system.calls == [.setOpenAtLogin(true)])
        #expect(model.loginItem == .enabled)
        fixture.system.loginItemError = ExplorerError(.unsupported)
        await model.setOpenAtLogin(false)
        #expect(model.inlineErrors["general.openAtLogin"] != nil)
        #expect(model.loginItem == .enabled)
        fixture.system.loginItem = .requiresApproval
        await model.refreshSystemState()
        #expect(inLanguageSync("en") { model.loginItemNote } == "Allow MacExplorer in System Settings ▸ General ▸ Login Items & Extensions.")
    }

    @Test func theDefaultFileManagerChangesOnlyAfterConfirmation() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        await model.refreshSystemState()
        #expect(model.canMakeDefaultFileManager)
        #expect(!model.canRestoreFinder)
        #expect(inLanguageSync("en") { model.defaultFileManagerStateLine } == "Finder opens folders.")
        fixture.alertAnswers = ["cancel"]
        await model.changeDefaultFileManager(makeDefault: true)
        #expect(fixture.system.calls.isEmpty)
        fixture.alertAnswers = ["confirm"]
        await model.changeDefaultFileManager(makeDefault: true)
        #expect(fixture.system.calls == [.makeDefaultFileViewer])
        #expect(model.defaultFileManager?.isDefault == true)
        #expect(model.canRestoreFinder)
        let question = try #require(fixture.alerts.last)
        #expect(question.informativeText?.contains("•") == true)
        fixture.alertAnswers = ["confirm"]
        await model.changeDefaultFileManager(makeDefault: false)
        #expect(fixture.system.calls.last == .restoreFinder)
        #expect(model.defaultFileManager?.isDefault == false)
    }

    /// MAC-G077: a copy running from a disk image or a translocated path cannot become the
    /// default file manager; [Make Default] is disabled with a note and asks nothing.
    @Test(arguments: [LaunchLocationIssue.readOnlyVolume, .appTranslocation])
    func makeDefaultIsDisabledForACopyOnADiskImageOrTranslocated(issue: LaunchLocationIssue) async throws {
        let fixture = try await SettingsFixture.make()
        fixture.system.launchIssue = issue
        let model = fixture.model
        await model.refreshSystemState()
        #expect(model.launchLocationIssue == issue)
        #expect(!model.canMakeDefaultFileManager, "[Make Default] is disabled")
        #expect(inLanguageSync("en") { model.makeDefaultUnavailableNote }
            == "MacExplorer is running from a disk image or a temporary location. Move it to the Applications folder to make it the default file manager.")
        #expect(inLanguageSync("de") { model.makeDefaultUnavailableNote }?.contains("„Programme“") == true)
        fixture.alertAnswers = ["confirm"]
        await model.changeDefaultFileManager(makeDefault: true)
        #expect(fixture.alerts.isEmpty, "no confirmation sheet")
        #expect(fixture.system.calls.isEmpty, "no system default changes")
        #expect(fixture.announcements.last == model.makeDefaultUnavailableNote)
        fixture.system.launchIssue = nil
        await model.refreshSystemState()
        #expect(model.canMakeDefaultFileManager, "a copy in Applications may")
        #expect(model.makeDefaultUnavailableNote == nil)
    }

    @Test func aFailedDefaultChangeShowsInline() async throws {
        let fixture = try await SettingsFixture.make()
        fixture.system.defaultFileManagerError = ExplorerError(.accessDenied)
        let model = fixture.model
        await model.refreshSystemState()
        fixture.alertAnswers = ["confirm"]
        await model.changeDefaultFileManager(makeDefault: true)
        #expect(model.inlineErrors["advanced.defaultFileManager"] != nil)
    }

    /// macOS 26.6.2 and later refuse every folder handler but Finder; the service still makes
    /// MacExplorer the reveal handler and throws `protectedBySystem`. The row shows no error, an
    /// alert explains the limit, and the state line says that reveal requests come to MacExplorer.
    @Test func aRefusedFolderHandlerStillHandlesRevealRequests() async throws {
        let fixture = try await SettingsFixture.make()
        fixture.system.defaultFileManagerError = ExplorerError(.protectedBySystem, itemName: "MacExplorer.app")
        let model = fixture.model
        await model.refreshSystemState()
        fixture.alertAnswers = ["confirm", "ok"]
        await model.changeDefaultFileManager(makeDefault: true)
        #expect(model.inlineErrors["advanced.defaultFileManager"] == nil)
        #expect(fixture.alerts.last?.message == loc("settings.defaultFileManager.revealOnly"))
        #expect(fixture.alerts.last?.informativeText == loc("settings.defaultFileManager.revealOnlyDetail"))
        fixture.system.defaultFileManager = DefaultFileViewerStatus(folderHandler: .finder, fileViewer: "de.macexplorer.MacExplorer",
                                                                    fileViewerIsMacExplorer: true)
        await model.refreshSystemState()
        #expect(model.defaultFileManagerStateLine == loc("settings.defaultFileManager.revealOnly"))
        #expect(model.canRestoreFinder)
    }

    /// LaunchServices refuses the folder handler with a generic Cocoa error ("can't be read");
    /// the inline error says that macOS refused instead.
    @Test func aRefusedDefaultChangeSaysMacOSRefused() async throws {
        let fixture = try await SettingsFixture.make()
        fixture.system.defaultFileManagerError = ExplorerError(.readFailed, itemName: "MacExplorer.app")
        let model = fixture.model
        await model.refreshSystemState()
        fixture.alertAnswers = ["confirm"]
        await model.changeDefaultFileManager(makeDefault: true)
        let message = try #require(model.inlineErrors["advanced.defaultFileManager"])
        #expect(message == loc("settings.defaultFileManager.refused"))
        #expect(!message.contains("MacExplorer.app"))
    }

    @Test func globalShortcutsAreCheckedBeforeTheyAreStored() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        let key = AppSettings.Keys.generalGlobalShortcutSearch.name
        let plain = try #require(AppSettings.GlobalShortcut(KeyChord(.character("f"), [])))
        if case .refused(let message) = inLanguageSync("en", { model.setGlobalShortcut(plain, forKey: key) }) {
            #expect(message == "A shortcut for use from anywhere needs ⌘ or ⌃.")
        } else {
            Issue.record("a chord without ⌘ or ⌃ was stored")
        }
        let same = try #require(model.globalShortcut(forKey: AppSettings.Keys.generalGlobalShortcutOpenWindow.name))
        if case .refused = model.setGlobalShortcut(same, forKey: key) {} else { Issue.record("the other global shortcut was accepted") }
        let search = try #require(AppSettings.GlobalShortcut(KeyChord(.character("f"), [.control, .shift, .command])))
        fixture.hotKeys.takenChords = [search.chord]
        if case .refused(let message) = inLanguageSync("en", { model.setGlobalShortcut(search, forKey: key) }) {
            #expect(message == "Taken by another app")
        } else {
            Issue.record("a chord of another app was accepted")
        }
        fixture.hotKeys.takenChords = []
        #expect(model.setGlobalShortcut(search, forKey: key) == .stored)
        #expect(model.globalShortcut(forKey: key) == search)
        #expect(model.setGlobalShortcut(nil, forKey: key) == .stored)
        #expect(model.globalShortcut(forKey: key) == nil)
    }

    @Test func otherAsksForAFolderAndKeepsTheChoiceWhenCancelled() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        await model.chooseStartLocation("desktop")
        #expect(fixture.store.settings[AppSettings.Keys.generalStartLocation] == .desktop)
        await model.chooseStartLocation("custom")
        #expect(fixture.store.settings[AppSettings.Keys.generalStartLocation] == .desktop)
        let folder = try fixture.base.temp.createFolder("Users/alex/Projects")
        fixture.panels.folderAnswers = [[folder]]
        await model.chooseStartLocation("custom")
        #expect(fixture.store.settings[AppSettings.Keys.generalStartLocation] == .custom)
        #expect(model.startLocationFolderPath?.hasSuffix("/Projects") == true)
        model.undoManager.undo()
        #expect(fixture.store.settings[AppSettings.Keys.generalStartLocation] == .desktop)
    }

    @Test func theClickSoundPlaysItsPreview() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        await model.refreshSystemState()
        #expect(model.navigationClickSoundChoices.map(\.title).dropFirst() == ["Basso", "Pop", "Tink"])
        model.chooseNavigationClickSound("Pop")
        #expect(fixture.system.calls.last == .playSound("Pop"))
        #expect(fixture.stored("general.sounds.navigationClickSound") == .string("Pop"))
    }

    @Test func applicationsListTheInstalledChoices() async throws {
        let fixture = try await SettingsFixture.make()
        fixture.system.applications["com.apple.Terminal"] = ApplicationInfo(url: URL(filePath: "/System/Applications/Utilities/Terminal.app"),
                                                                            bundleIdentifier: "com.apple.Terminal", name: "Terminal")
        let model = fixture.model
        let choices = await model.applicationChoices(forKey: AppSettings.Keys.integrationsTerminalApp.name)
        #expect(choices.map(\.name) == ["Terminal"])
        #expect(!SettingsModel.applicationKeyAllowsNone(AppSettings.Keys.integrationsTerminalApp.name))
        #expect(SettingsModel.applicationKeyAllowsNone(AppSettings.Keys.integrationsDiffTool.name))
        model.setApplication(nil, forKey: AppSettings.Keys.integrationsDiffTool.name)
        #expect(fixture.stored(AppSettings.Keys.integrationsDiffTool.name) == .null)
    }
}

/// Settings ▸ Advanced ▸ Maintenance (MAC-G074, MAC-G075, VIEWS-G282).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct SettingsMaintenanceTests {
    @Test func settingsExportAndImportRoundTrip() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        model.setToggle(true, forKey: "view.compactView")
        let file = fixture.base.temp.url("Export/settings.mexsettings")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        fixture.panels.exportAnswers = [file]
        await model.exportSettings(sections: [.settings])
        #expect(FileManager.default.fileExists(atPath: file.path))
        #expect(fixture.panels.requests.last?.hasPrefix("export:") == true)
        #expect(model.maintenanceMessage != nil)
        model.setToggle(false, forKey: "view.compactView")
        fixture.panels.settingsFileAnswers = [file]
        let preview = try #require(await model.prepareImport())
        #expect(preview.preview.sections == [.settings])
        await model.importSettings(preview, sections: [.settings], mode: .replace)
        #expect(fixture.store.settings[AppSettings.Keys.viewCompactView])
        #expect(model.inlineErrors[SettingsModel.maintenanceRow] == nil)
    }

    @Test func aFileThatIsNotASettingsFileIsRefused() async throws {
        let fixture = try await SettingsFixture.make()
        let file = try fixture.base.temp.createFile("Users/alex/notes.mexsettings", contents: "hello")
        fixture.panels.settingsFileAnswers = [file]
        #expect(await fixture.model.prepareImport() == nil)
        #expect(inLanguageSync("en") { fixture.model.inlineErrors[SettingsModel.maintenanceRow] } != nil)
    }

    @Test func resetAllSettingsResetsTheChosenDataAndRelaunches() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        model.setToggle(true, forKey: "view.compactView")
        var choices = SettingsResetChoices()
        #expect(choices.selection == StoreSet.ResetSelection.defaultSelection)
        choices.restoresFinder = true
        await model.resetAllSettings(choices)
        #expect(fixture.system.calls == [.restoreFinder, .relaunch])
        #expect(!fixture.store.settings[AppSettings.Keys.viewCompactView])
        var none = SettingsResetChoices()
        none.settingsAndShortcuts = false
        none.folderViews = false
        #expect(!none.hasSelection)
    }

    @Test func theThumbnailCacheIsClearedOnRequest() async throws {
        let fixture = try await SettingsFixture.make()
        fixture.system.thumbnailCacheUsage = 12_000_000
        let model = fixture.model
        #expect(model.thumbnailCacheLine != nil)
        await model.clearThumbnailCache()
        #expect(fixture.system.calls == [.clearThumbnailCache])
        #expect(!fixture.announcements.isEmpty)
    }
}
