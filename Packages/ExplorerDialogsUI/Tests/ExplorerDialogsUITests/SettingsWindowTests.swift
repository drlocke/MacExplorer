import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerStores
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import SwiftUI
import Testing
@testable import ExplorerDialogsUI

/// The Settings window (VIEW-097, VIEW-102, VIEW-106, VIEW-119, VIEW-128, DEV-101, DEV-102):
/// tabs, the Appendix B layout, immediate apply with undo, Restore Defaults, managed keys.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct SettingsWindowTests {
    // MARK: Structure

    @Test func theTabsAreTheTenOfAppendixBInOrder() async throws {
        let fixture = try await SettingsFixture.make()
        let (controller, _) = inLanguageSync("en") { fixture.makeWindow() }
        #expect(controller.tabTitles == ["General", "View", "Search", "Privacy", "Navigation", "Files", "Keyboard", "Accessibility", "Integrations", "Advanced"])
        let (german, _) = inLanguageSync("de") { fixture.makeWindow() }
        #expect(german.tabTitles == ["Allgemein", "Ansicht", "Suchen", "Datenschutz", "Navigation", "Dateien", "Tastatur", "Bedienungshilfen",
                                     "Integrationen", "Erweitert"])
        #expect(controller.tabController.tabStyle == .toolbar)
        #expect(controller.tabController.tabViewItems.allSatisfy { $0.image != nil })
    }

    @Test func showOpensTheLastSelectedTabAndRemembersTheChoice() async throws {
        let fixture = try await SettingsFixture.make(settings: ["ui.settingsWindow.selectedTab": .string("files")])
        let (controller, presenter) = fixture.makeWindow()
        #expect(controller.selectedTab == .files)
        controller.show()
        #expect(presenter.calls == [.orderFront(makeKey: true)])
        #expect(controller.isShown)
        #expect(controller.selectedTab == .files)
        controller.show(tab: .general)
        #expect(controller.selectedTab == .general)
        #expect(fixture.stored("ui.settingsWindow.selectedTab") == .string("general"))
        inLanguageSync("en") { controller.select(.keyboard) }
        #expect(controller.window.title == inLanguageSync("en") { SettingsTab.keyboard.title })
        controller.close()
        #expect(!controller.isShown)
    }

    @Test func aDeepLinkHighlightsItsSection() async throws {
        let fixture = try await SettingsFixture.make()
        let (controller, _) = fixture.makeWindow()
        controller.show(tab: .files, section: "files.deleteTrash")
        #expect(controller.model.highlightedSection == "files.deleteTrash")
        #expect(SettingsLayout.sections(for: .files).contains { $0.id == "files.deleteTrash" })
    }

    /// Find Command or Folder… (PAL-005): every setting of the window is found by its name in both
    /// languages and leads to its row.
    @Test func everySettingIsADestination() throws {
        let destinations = inLanguageSync("de") { SettingsDestinations.all() }
        #expect(Set(destinations.map(\.id)).count == destinations.count)
        for destination in destinations {
            #expect(!destination.title.isEmpty && !destination.path.isEmpty, "\(destination.id)")
            #expect(!destination.title.hasPrefix("setting"), "\(destination.id) has no text")
            guard case .settings(let tab, let section, let row) = destination.target else { continue }
            let target = try #require(SettingsLayout.sections(for: tab).first { $0.id == section }, "\(destination.id)")
            if let row { #expect(target.rows.contains { $0.id == row }, "\(destination.id)") }
        }
        let keys = SettingsLayout.allSections.flatMap(\.rows).filter { $0.dependency != .requiresAppleIntelligence }.compactMap(\.key)
        let missing = Set(keys).subtracting(destinations.map(\.id)).filter { SettingsStrings.labels[$0] != nil }
        #expect(missing.isEmpty, "\(missing)")
        let position = try #require(destinations.first { $0.id == "general.tabs.newTabPosition" })
        #expect(position.path == "Allgemein ▸ Tabs")
        #expect(position.otherTitles.count == 2, "found in English as well")
        #expect(!position.keywords.isEmpty, "found by its choices")
        let appearance = try #require(destinations.last)
        #expect(appearance.id == SettingsDestinations.appearanceID)
        #expect(appearance.keywords.contains { $0.localizedCaseInsensitiveContains("dunkel") } && appearance.keywords.contains { $0.contains("dark") })
    }

    @Test func aDestinationMarksItsRowForAMomentAndTheAppearanceOpensSystemSettings() async throws {
        let fixture = try await SettingsFixture.make()
        let (controller, _) = fixture.makeWindow()
        controller.show(tab: .general, section: "general.tabs", row: "general.tabs.newTabPosition")
        #expect(controller.selectedTab == .general)
        #expect(controller.model.highlightedSection == "general.tabs")
        #expect(controller.model.highlightedRow == "general.tabs.newTabPosition")
        controller.show(tab: .general, section: "general.tabs")
        #expect(controller.model.highlightedRow == nil)
        let url = try #require(URL(string: SettingsDestinations.appearanceSettingsURL))
        #expect(url.scheme == "x-apple.systempreferences")
    }

    @Test func theWindowUsesTheModelsUndoManager() async throws {
        let fixture = try await SettingsFixture.make()
        let (controller, _) = fixture.makeWindow()
        #expect(controller.windowWillReturnUndoManager(controller.window) === controller.model.undoManager)
    }

    @Test func everyTabRendersItsForm() async throws {
        let fixture = try await SettingsFixture.make()
        let (controller, _) = inLanguageSync("en") { fixture.makeWindow() }
        for (index, item) in controller.tabController.tabViewItems.enumerated() {
            guard let view = item.viewController?.view else { throw FixtureError.missingView }
            view.frame = NSRect(origin: .zero, size: item.viewController?.preferredContentSize ?? .zero)
            view.layoutSubtreeIfNeeded()
            #expect(view.frame.width == SettingsWindowController.contentWidth, "tab \(index)")
            #expect(view.frame.height >= 320, "tab \(index)")
        }
    }

    /// The grouped Form turned off scrolling in a SwiftUI table inside it (no scroller, no
    /// elasticity), so the shortcut list ended after the rows that fit. The table is an AppKit
    /// table in its own scrolling scroll view now.
    @Test func theShortcutTableScrollsInsideTheForm() async throws {
        let fixture = try await SettingsFixture.make()
        let (controller, _) = inLanguageSync("en") { fixture.makeWindow() }
        controller.show(tab: .keyboard)
        let window = controller.window
        window.setFrame(NSRect(x: 0, y: 0, width: SettingsWindowController.contentWidth, height: 900), display: true)
        func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }
        func shortcutTable(in view: NSView) -> NSTableView? {
            views(view).compactMap { $0 as? NSTableView }.first { $0.accessibilityIdentifier() == "settings.keyboard.table" }
        }
        let contentView = try #require(window.contentView)
        try await eventuallyOnMain("the shortcut table has its rows") {
            contentView.layoutSubtreeIfNeeded()
            return (shortcutTable(in: contentView)?.numberOfRows ?? 0) > 50
        }
        let table = try #require(shortcutTable(in: contentView))
        let scrollView = try #require(table.enclosingScrollView)
        #expect(scrollView.hasVerticalScroller)
        #expect(scrollView.verticalScrollElasticity != .none)
        #expect(table.frame.height > scrollView.documentVisibleRect.height * 3)
        controller.close()
    }

    // MARK: The layout mirrors Appendix B (B.1.3, B.5.2)

    @Test func everyCatalogKeyOfATabHasARowOnThatTab() {
        for tab in SettingsTab.allCases {
            let shown = Set(SettingsLayout.sections(for: tab).flatMap(\.keys))
            for descriptor in AppSettings.descriptors(for: tab) where !SettingsLayout.keysOutsideTheWindow.contains(descriptor.key) {
                #expect(shown.contains(descriptor.key), "\(descriptor.key) has no row on \(tab)")
            }
            for key in shown where !key.hasPrefix(tab.rawValue + ".") {
                Issue.record("\(key) is shown on \(tab)")
            }
        }
    }

    @Test func everyRowHasALabelInBothLanguages() {
        for section in SettingsLayout.allSections {
            for key in section.keys {
                let english = inLanguageSync("en") { SettingsStrings.label(for: key) }
                let german = inLanguageSync("de") { SettingsStrings.label(for: key) }
                #expect(english != key && !english.isEmpty, "\(key)")
                #expect(german != key && !german.isEmpty, "\(key)")
            }
            #expect(section.title == nil || !(section.title ?? "").hasPrefix("settings."), "\(section.id)")
        }
    }

    @Test func everyEnumChoiceHasATitle() {
        for (key, order) in SettingsStrings.valueOrder {
            let cases = Set(order)
            if case .enumeration(let raw)? = AppSettings.descriptor(forKey: key)?.valueType {
                #expect(cases == Set(raw), "\(key) lists \(order), the catalog has \(raw)")
            }
            for value in order {
                let title = inLanguageSync("de") { SettingsStrings.valueTitle(key: key, value: value) }
                #expect(title != value || value.count <= 3, "\(key).\(value)")
            }
        }
    }

    @Test func theSectionsFollowAppendixB() {
        let english = inLanguageSync("en") { SettingsLayout.sections(for: .general).compactMap(\.title) }
        #expect(english == ["New windows and tabs", "Browse folders", "Click items as follows", "Tabs", "Startup and session", "Global shortcuts",
                            "Windows and displays", "Notifications and sounds", "Language"])
        let privacy = inLanguageSync("de") { SettingsLayout.sections(for: .privacy).compactMap(\.title) }
        #expect(privacy == ["Start", "Verlauf"])
        let accessibility = inLanguageSync("en") { SettingsLayout.sections(for: .accessibility).compactMap(\.title) }
        #expect(accessibility == ["Text", "VoiceOver", "Keyboard and pointer", "Motion"])
    }

    /// VIEW-128: the 18 Advanced settings rows in the Windows order of Appendix B §B.2.2.
    @Test func advancedSettingsListTheEighteenLegacyRowsInOrder() throws {
        let section = try #require(SettingsLayout.sections(for: .view).first { $0.sectionID == "advanced" })
        #expect(section.keys == SettingsLayout.viewAdvancedKeys)
        #expect(section.keys.count == 18)
        #expect(section.keys.first == "view.alwaysShowIcons")
        #expect(section.keys.last == "view.typingInList")
        let labels = inLanguageSync("en") { section.keys.map(SettingsStrings.plainLabel(for:)) }
        for absent in ["Always show menus", "Launch folder windows in a separate process", "Show sync provider notifications", "Use Sharing Wizard"] {
            #expect(!labels.contains { $0.hasPrefix(absent) })
        }
        #expect(inLanguageSync("en") { locDynamic(section.subheadingKey ?? "") } == "Files and folders")
    }

    // MARK: Immediate apply and undo (VIEW-097)

    @Test func aSwitchAppliesAtOnceAndUndoRevertsIt() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        let key = AppSettings.Keys.viewCompactView.name
        #expect(!model.bool(key))
        inLanguageSync("en") { model.setToggle(true, forKey: key) }
        #expect(fixture.store.settings[AppSettings.Keys.viewCompactView])
        #expect(model.bool(key))
        #expect(model.undoManager.canUndo)
        #expect(inLanguageSync("en") { model.undoManager.undoActionName } == inLanguageSync("en") { SettingsStrings.plainLabel(for: key) })
        model.undoManager.undo()
        #expect(!fixture.store.settings[AppSettings.Keys.viewCompactView])
        #expect(fixture.stored(key) == nil)
        try await eventuallyOnMain { fixture.app.settings[AppSettings.Keys.viewCompactView] == false }
    }

    /// VIEW-102: the compact view row and View ▸ Compact View share the key; Restore Defaults turns it off.
    @Test func compactViewFollowsTheSharedKeyAndRestoreDefaults() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        let key = AppSettings.Keys.viewCompactView
        _ = fixture.store.set(true, for: key)
        model.refresh()
        #expect(model.bool(key.name))
        #expect(inLanguageSync("de") { SettingsStrings.plainLabel(for: key.name) } == "Abstand zwischen Objekten verringern (Kompaktansicht)")
        fixture.alertAnswers = ["restore"]
        #expect(await model.requestRestoreDefaults(.view))
        #expect(!fixture.store.settings[key])
    }

    /// VIEW-106: the hidden-files radio group.
    @Test func hiddenFilesAreARadioGroupWithTheWindowsChoices() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        let key = AppSettings.Keys.viewShowHiddenItems.name
        let row = try #require(SettingsLayout.sections(for: .view).flatMap(\.rows).first { $0.key == key })
        #expect(row.control == .radio)
        let english = inLanguageSync("en") { model.booleanChoices(for: key).map(\.title) }
        #expect(english == ["Don’t show hidden files, folders, or drives", "Show hidden files, folders, and drives"])
        let german = inLanguageSync("de") { model.booleanChoices(for: key).map(\.title) }
        #expect(german == ["Ausgeblendete Dateien, Ordner und Laufwerke nicht anzeigen", "Ausgeblendete Dateien, Ordner und Laufwerke anzeigen"])
        #expect(model.value(forKey: key) == .bool(false))
        model.write(.bool(true), forKey: key)
        #expect(fixture.store.settings[AppSettings.Keys.viewShowHiddenItems])
        try await eventuallyOnMain { fixture.app.settings[AppSettings.Keys.viewShowHiddenItems] }
    }

    /// VIEW-119: the check-box row and View ▸ Show ▸ Item Check Boxes show the same state.
    @Test func itemCheckBoxesFollowTheSharedKey() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        let key = AppSettings.Keys.viewItemCheckBoxes
        #expect(inLanguageSync("de") { SettingsStrings.plainLabel(for: key.name) } == "Kontrollkästchen zur Auswahl von Objekten verwenden")
        model.setToggle(true, forKey: key.name)
        try await eventuallyOnMain { fixture.app.settings[key] }
        _ = fixture.store.set(false, for: key)
        try await eventuallyOnMain { !model.bool(key.name) }
    }

    @Test func extensionsAreShownAsTheInvertedWindowsCheckBox() throws {
        let row = try #require(SettingsLayout.sections(for: .view).flatMap(\.rows).first { $0.key == "view.showFileNameExtensions" })
        #expect(row.control == .invertedToggle)
        #expect(inLanguageSync("en") { SettingsStrings.plainLabel(for: "view.showFileNameExtensions") } == "Hide extensions for known file types")
    }

    @Test func showingProtectedSystemFilesAsksFirst() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        let key = AppSettings.Keys.viewHideProtectedSystemFiles
        fixture.alertAnswers = ["cancel"]
        await model.setHidesProtectedSystemFiles(false)
        #expect(fixture.store.settings[key])
        #expect(fixture.alerts.count == 1)
        fixture.alertAnswers = ["show"]
        await model.setHidesProtectedSystemFiles(false)
        #expect(!fixture.store.settings[key])
        model.setToggle(true, forKey: key.name)
        #expect(fixture.store.settings[key])
        #expect(fixture.alerts.count == 2)
    }

    // MARK: Restore Defaults (B.5.6, D-10)

    @Test func restoreDefaultsIsDisabledWithoutChangesAndAsksWithTheCount() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        #expect(!model.canRestoreDefaults(.view))
        model.setToggle(true, forKey: "view.compactView")
        model.setToggle(true, forKey: "view.itemCheckBoxes")
        model.setToggle(false, forKey: "general.tabs.alwaysShowTabBar")
        #expect(model.canRestoreDefaults(.view))
        let alert = inLanguageSync("en") { model.restoreDefaultsAlert(for: .view) }
        #expect(alert.message == "Restore the default settings on the “View” tab?")
        #expect(alert.informativeText == "2 settings will change.")
        fixture.alertAnswers = ["cancel"]
        #expect(await model.requestRestoreDefaults(.view) == false)
        #expect(fixture.store.settings[AppSettings.Keys.viewCompactView])
        fixture.alertAnswers = ["restore"]
        #expect(await model.requestRestoreDefaults(.view))
        #expect(!fixture.store.settings[AppSettings.Keys.viewCompactView])
        #expect(!fixture.store.settings[AppSettings.Keys.viewItemCheckBoxes])
        // Only view.* keys are reset.
        #expect(!fixture.store.settings[AppSettings.Keys.generalTabsAlwaysShowTabBar])
        #expect(!model.canRestoreDefaults(.view))
        model.undoManager.undo()
        #expect(fixture.store.settings[AppSettings.Keys.viewCompactView])
        #expect(fixture.store.settings[AppSettings.Keys.viewItemCheckBoxes])
        #expect(!fixture.announcements.isEmpty)
    }

    @Test func theGermanRestoreDefaultsQuestionNamesTheTab() async throws {
        let fixture = try await SettingsFixture.make()
        fixture.model.setToggle(true, forKey: "view.compactView")
        let alert = inLanguageSync("de") { fixture.model.restoreDefaultsAlert(for: .view) }
        #expect(alert.message == "Standardwerte auf dem Tab „Ansicht“ wiederherstellen?")
        #expect(alert.buttons.map(\.id) == ["restore", "cancel"])
    }

    // MARK: Managed settings (B.5.5)

    @Test func aManagedKeyIsDisabledWithTheFootnote() async throws {
        let fixture = try await SettingsFixture.make(managed: ["view.showHiddenItems": .bool(true)])
        let model = fixture.model
        let key = "view.showHiddenItems"
        #expect(model.managedKeys.contains(key))
        #expect(!model.isEditable(key))
        let row = try #require(SettingsLayout.sections(for: .view).flatMap(\.rows).first { $0.key == key })
        #expect(!model.isEnabled(row))
        #expect(inLanguageSync("en") { model.footnote(for: key) } == "This setting is managed by your organization.")
        #expect(inLanguageSync("de") { model.footnote(for: key) } == "Diese Einstellung wird von deiner Organisation verwaltet.")
        #expect(!model.write(.bool(false), forKey: key))
        #expect(model.bool(key))
    }

    @Test func dependentRowsAreEnabledOnlyWithTheirSwitch() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        let underline = try #require(SettingsLayout.sections(for: .general).flatMap(\.rows).first { $0.key == "general.singleClickUnderline" })
        #expect(!model.isEnabled(underline))
        model.write(.string("singleClick"), forKey: "general.clickItems")
        #expect(model.isEnabled(underline))
        let preloading = try #require(SettingsLayout.sections(for: .view).flatMap(\.rows).first { $0.key == "view.windowPreloading" })
        #expect(model.isEnabled(preloading))
        model.setToggle(false, forKey: "general.keepRunningWithoutWindows")
        #expect(!model.isEnabled(preloading))
        #expect(inLanguageSync("en") { model.dependencyNote(for: preloading) } == "Requires “Keep running when all windows are closed”.")
    }

    /// VIEW-025: the switch, the list of filling columns and their weights.
    @Test func theColumnsThatFillTheEmptySpaceAreEdited() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        let key = AppSettings.Keys.viewDetailsFillWeights.name
        let rows = SettingsLayout.sections(for: .view).flatMap(\.rows)
        let fill = try #require(rows.first { $0.key == "view.details.fillEmptySpace" })
        let weights = try #require(rows.first { $0.key == key })
        #expect(model.bool("view.details.fillEmptySpace") && model.isEnabled(fill) && model.isEnabled(weights))
        #expect(model.columnFillEntries.map(\.key) == [.name] && model.columnFillEntries.first?.share == 1)
        // The last column cannot be removed.
        model.setColumnFillWeight(nil, for: .name)
        #expect(model.columnFillEntries.map(\.key) == [.name])
        #expect(!model.addableFillColumns.common.contains { $0.key == .name })
        model.setColumnFillWeight(1, for: .type)
        model.setColumnFillWeight(3, for: .name)
        #expect(fixture.stored(key) == .object(["name": .int(3), "type": .int(1)]))
        #expect(model.columnFillEntries.map(\.share) == [0.75, 0.25])
        model.setColumnFillWeight(99, for: .type)
        #expect(model.columnFillEntries.last?.weight == 10)
        model.setColumnFillWeight(nil, for: .name)
        #expect(model.columnFillEntries.map(\.key) == [.type])
        model.undoManager.undo()
        #expect(model.columnFillEntries.map(\.key) == [.name, .type])
        model.setToggle(false, forKey: "view.details.fillEmptySpace")
        #expect(!model.isEnabled(weights))
        model.setToggle(true, forKey: "view.details.fitColumnsToWindow")
        #expect(!model.isEnabled(fill))
        #expect(inLanguageSync("en") { model.dependencyNote(for: fill) } == "Has no effect while “Fit columns to the window width” is on.")
    }

    @Test func naturalLanguageSearchIsHiddenWithoutAppleIntelligence() async throws {
        let fixture = try await SettingsFixture.make()
        fixture.system.appleIntelligence = .unavailable(.deviceNotEligible)
        let model = fixture.model
        await model.refreshSystemState()
        let row = try #require(SettingsLayout.sections(for: .search).flatMap(\.rows).first { $0.key == "search.naturalLanguage" })
        #expect(!model.isVisible(row))
        let ai = try #require(SettingsLayout.sections(for: .integrations).first { $0.sectionID == "ai" })
        #expect(ai.rows.filter(model.isVisible).map(\.id) == ["aiAvailability", "integrations.ai.enabled", "integrations.ai.disabledActions"],
                "the Vision actions need no Apple Intelligence: the switch and the list stay")
    }

    /// DEV-130, DEV-137: the list always offers Remove Background, Blur Background and Visual
    /// Look Up; Summarize and Ask About This File are disabled with the explanation while Apple
    /// Intelligence is unavailable and offered while it is available.
    @Test func theAIActionListOffersTheVisionActionsWithoutAppleIntelligence() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        fixture.system.appleIntelligence = .unavailable(.appleIntelligenceNotEnabled)
        await model.refreshSystemState()
        let vision: [AppSettings.AIActionID] = [.removeBackground, .blurBackground, .visualLookUp]
        for action in vision {
            #expect(model.isAIActionAvailable(action), "\(action) works without Apple Intelligence")
            #expect(model.aiActionUnavailableNote(action) == nil)
        }
        for action in AIActionsCatalog.appleIntelligenceActions {
            #expect(!model.isAIActionAvailable(action), "\(action) needs Apple Intelligence")
        }
        let english = inLanguageSync("en") { model.aiActionUnavailableNote(.summarize) }
        #expect(english == "Turn on Apple Intelligence in System Settings to use AI actions.")
        let german = inLanguageSync("de") { model.aiActionUnavailableNote(.askAboutFile) }
        #expect(german == "Aktiviere Apple Intelligence in den Systemeinstellungen, um KI-Aktionen zu verwenden.")
        #expect(Set(AppSettings.AIActionID.allCases).isSuperset(of: vision), "the list shows every action")

        fixture.system.appleIntelligence = .available
        await model.refreshSystemState()
        #expect(AppSettings.AIActionID.allCases.allSatisfy { model.isAIActionAvailable($0) })
        let ai = try #require(SettingsLayout.sections(for: .integrations).first { $0.sectionID == "ai" })
        #expect(ai.rows.filter(model.isVisible).map(\.id) == ["integrations.ai.enabled", "integrations.ai.disabledActions"])
    }

    // MARK: Numbers

    @Test func numbersAreClampedToTheirRangeAndShowTheirUnit() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        let key = AppSettings.Keys.searchContentFileSizeLimitMB.name
        model.setNumber(50_000, forKey: key)
        #expect(fixture.stored(key) == .int(10_000))
        model.setNumber(0, forKey: key)
        #expect(fixture.stored(key) == .int(1))
        #expect(inLanguageSync("en") { model.unitTitle(forKey: key) } == "MB")
        let delay = AppSettings.Keys.accessibilityTypeAheadDelay.name
        #expect(!model.isIntegerKey(delay))
        model.setNumber(2.25, forKey: delay)
        #expect(fixture.stored(delay) == .double(2.25))
        #expect(inLanguageSync("de") { model.unitTitle(forKey: delay) } == "Sekunden")
    }

    // MARK: Trash (DEV-101, DEV-102)

    @Test func theTrashSectionListsEachVolumeWithItsPolicy() async throws {
        let fixture = try await SettingsFixture.make()
        let first = UUID().uuidString
        let startup = FakeVolumeEvents.volume(name: "Macintosh HD", mountPoint: "/", uuid: first, kind: .startup)
        let stick = FakeVolumeEvents.volume(name: "STICK", mountPoint: "/Volumes/STICK", uuid: UUID().uuidString, kind: .usbDrive)
        try await fixture.setVolumes([startup, stick])
        let model = fixture.model
        let rows = inLanguageSync("en") { model.trashVolumes }
        #expect(rows.map(\.name) == ["Macintosh HD", "STICK"])
        #expect(rows.first?.removesImmediately == false)
        model.setRemovesImmediately(true, volumeUUID: first)
        #expect(fixture.stored("files.trash.removeImmediately") == .object([first: .bool(true)]))
        #expect(model.trashVolumes.first?.removesImmediately == true)
        model.setTrashSizeLimit(1)
        #expect(fixture.stored("files.trash.maxSizeGB") == .int(1))
        model.setTrashSizeLimit(nil)
        #expect(model.trashSizeLimit == nil)
    }

    // MARK: Cloud (DEV-210)

    @Test func theCloudSectionListsEachCloudWithItsChoice() async throws {
        let fixture = try await SettingsFixture.make { temp, fakes in
            let home = temp.url("Users/alex").path
            fakes.cloudRoots.set(roots: [.init(path: home + "/Library/CloudStorage/OneDrive-Personal", name: "OneDrive – Personal"),
                                         .init(path: home + "/Library/CloudStorage/GoogleDrive-a", name: "Google Drive")], iCloudDrive: nil)
        }
        let model = fixture.model
        try await eventuallyOnMain("cloud roots load") { model.cloudSpaceClouds.count == 2 }
        #expect(model.cloudSpaceClouds.map(\.name) == ["OneDrive – Personal", "Google Drive"])
        #expect(model.cloudSpaceClouds.allSatisfy { $0.policy == .never && $0.problem == nil }, "off until the user turns it on")
        model.setCloudFreePolicy(.afterSevenDays, cloudID: "OneDrive-Personal")
        #expect(fixture.stored("files.cloud.freeAfterUpload") == .object(["OneDrive-Personal": AppSettings.CloudFreePolicy.afterSevenDays.settingValue]))
        #expect(model.cloudSpaceClouds.map(\.policy) == [.afterSevenDays, .never], "each cloud has its own choice")
        #expect(SettingsLayout.sections(for: .files).contains { $0.id == "files.cloud" })
        let titles = inLanguageSync("de") { AppSettings.CloudFreePolicy.allCases.map { SettingsModel.title(of: $0) } }
        #expect(titles == ["Nie", "Direkt nach dem Hochladen", "Nach 1 Tag ohne Öffnen", "Nach 7 Tagen ohne Öffnen"])
    }

    @Test func theThirtyDayRowReflectsFinder() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        await model.refreshSystemState()
        #expect(inLanguageSync("en") { model.trashAutomaticRemovalLine } == "Remove items from the Trash after 30 days: Off (set in Finder)")
        fixture.system.removesOldTrashItems = true
        await model.refreshSystemState()
        #expect(inLanguageSync("de") { model.trashAutomaticRemovalLine } == "Objekte nach 30 Tagen aus dem Papierkorb entfernen: Ein (im Finder festgelegt)")
        fixture.system.openFinderSettings()
        #expect(fixture.system.calls.contains(.openFinderSettings))
    }

    // MARK: Strings

    @Test func theLanguageRowNamesTheLanguage() async throws {
        let fixture = try await SettingsFixture.make()
        let english = inLanguageSync("en") { fixture.model.languageDescription }
        #expect(english == "Language: English (follows macOS)")
        let german = inLanguageSync("de") { fixture.model.languageDescription }
        #expect(german == "Sprache: Deutsch (wie macOS)")
    }
}

