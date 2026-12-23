import Foundation
import Testing
@testable import ExplorerCore

struct AppSettingsTests {
    // MARK: Defaults (Appendix B, decision log)

    /// Selected defaults of Appendix B and the decision-log changes D-01, D-02, D-05, D-07,
    /// D-08, D-09, D-10 and the new keys of this revision.
    static let defaultCases: [(String, SettingValue)] = [
        ("view.keepFoldersOnTop", .bool(true)),                       // D-01
        ("view.sizeColumnFormat", .string("adaptive")),               // D-02
        ("view.sizeUnits", .string("binary")),                        // D-02
        ("keyboard.deleteKeyAction", .string("goBack")),              // D-07
        ("view.showFileNameExtensions", .bool(true)),                 // D-08
        ("files.confirmTrash", .bool(false)),                         // D-10
        ("general.startLocation", .string("home")),
        ("general.newWindowOpens", .string("currentFolder")),
        ("general.newTabOpens", .string("startLocation")),
        ("general.browseFolders", .string("sameWindow")),
        ("general.reopenWindows", .string("always")),
        ("general.tabs.alwaysShowTabBar", .bool(true)),
        ("general.tabs.openInBackground", .bool(false)),              // D-32
        ("general.tabs.newTabPosition", .string("end")),
        ("view.dateFormat", .string("short")),                        // D-22
        ("view.details.fillEmptySpace", .bool(true)),                 // VIEW-025
        ("view.details.fillWeights", .object(["name": .int(1)])),     // VIEW-025
        ("view.showHiddenItems", .bool(false)),
        ("view.hideFolderMergeConflicts", .bool(true)),
        ("view.network.previewAutoLoadLimitMB", .int(50)),
        ("search.defaultScope", .string("currentFolder")),
        ("search.webSearchURL", .string("https://www.google.com/search?q=%@")),
        ("search.contentFileSizeLimitMB", .int(100)),
        ("navigation.pane.showLibraries", .bool(false)),
        ("navigation.pane.showTrash", .bool(true)),
        ("navigation.addressBar.networkPathStyle", .string("url")),
        ("navigation.abbreviateHome", .bool(false)),
        ("navigation.home.frequentFolderLimit", .int(10)),
        ("navigation.home.recentFileLimit", .int(20)),
        ("files.parallelJobsPerVolume", .int(2)),
        ("files.confirmOpeningMoreThan", .int(15)),
        ("files.copyNaming", .string("windows")),                     // D-11
        ("files.undoLevels", .int(100)),
        ("files.drag.springLoadedFolders", .bool(false)),
        ("files.trash.maxSizeGB", .null),
        ("keyboard.preset", .string("windows")),
        ("keyboard.returnKeyRenames", .bool(false)),
        ("keyboard.commandYAction", .string("redo")),
        ("accessibility.typeAheadDelay", .double(1.0)),
        ("accessibility.textSize", .null),
        ("integrations.terminalApp", .string("com.apple.Terminal")),
        ("integrations.securityScannerApp", .null),                   // new key
        ("advanced.viewSettingsLimit", .int(10_000)),
        ("ui.navigationPane.width", .double(220)),
        ("ui.rightPane", .string("none")),
        ("ui.searchField.width", .double(240)),
        ("ui.search.previousScope", .null),                           // new key
        ("ui.extractArchive.showWhenComplete", .bool(true)),          // new key
        ("ui.gallery.thumbnailSize", .double(180)),
        ("ui.settingsWindow.selectedTab", .string("general")),
    ]

    @Test(arguments: defaultCases)
    func builtInDefault(key: String, expected: SettingValue) {
        let settings = AppSettings()
        #expect(settings.resolvedValue(forKey: key) == expected, "\(key)")
    }

    /// D-05: the default global shortcut is ⌥⌘E (Option-Command-E, physical key E).
    @Test func globalShortcutDefaultIsOptionCommandE() {
        let shortcut = AppSettings().general.globalShortcutOpenWindow
        #expect(shortcut == .defaultOpenWindow)
        #expect(shortcut?.keyCode == 14)
        #expect(shortcut?.modifiers == [.option, .command])
        #expect(shortcut?.chord == "opt+cmd+e")
        #expect(shortcut?.displayString == "⌥⌘E")
        #expect(AppSettings().general.globalShortcutSearch == nil)
        #expect(AppSettings.GlobalShortcut.suggestedSearch.chord == "ctrl+shift+cmd+f")
    }

    /// Only the built-in default changed (D-05): a chord the user stored, also the former default
    /// ⌃⇧⌘E or "off", is kept; an absent key and Restore Defaults resolve to ⌥⌘E.
    @Test func aStoredGlobalShortcutIsKeptAndRestoreDefaultsReturnsToOptionCommandE() {
        let key = AppSettings.Keys.generalGlobalShortcutOpenWindow
        let former = AppSettings.GlobalShortcut(keyCode: 14, modifiers: [.control, .shift, .command], key: "e")
        var settings = AppSettings()
        #expect(!settings.isExplicitlySet(key.name), "nothing is written until something is set")
        #expect(settings.resolvedValue(forKey: key.name) == AppSettings.GlobalShortcut.defaultOpenWindow.settingValue)
        settings[key] = former
        #expect(settings[key] == former)
        #expect(AppSettings(schemaVersion: settings.schemaVersion, values: settings.values)[key] == former, "a reloaded document keeps it")
        settings[key] = nil
        #expect(settings.isExplicitlySet(key.name))
        #expect(settings[key] == nil, "switched off stays off")
        settings.restoreDefaults(for: .general)
        #expect(!settings.isExplicitlySet(key.name))
        #expect(settings[key] == .defaultOpenWindow)
        #expect(settings[key]?.displayString == "⌥⌘E")
    }

    @Test func launchAtLoginAndDefaultFileManagerAreSystemRowsNeverStored() throws {
        for key in ["general.openAtLogin", "advanced.defaultFileManager"] {
            let descriptor = try #require(AppSettings.descriptor(forKey: key))
            #expect(descriptor.isSystemBacked)
            #expect(descriptor.storage == .system)
            #expect(!descriptor.resetByRestoreDefaults)
            var settings = AppSettings()
            let stored = settings.setStoredValue(.bool(true), forKey: key)
            #expect(!stored)
            #expect(settings.values[key] == nil)
            #expect(settings.resolvedValue(forKey: key) == nil)
        }
    }

    @Test func noMobileDeviceStartLocation() {
        // NAV-171: `general.startLocation` offers no mobile-device value.
        #expect(AppSettings.StartLocation.storedValues == ["home", "thisMac", "homeFolder", "desktop", "documents", "downloads", "iCloudDrive", "custom"])
        #expect(!AppSettings.StartLocation.storedValues.contains { $0.lowercased().contains("mobile") || $0.lowercased().contains("phone") })
    }

    @Test func structuredDefaults() {
        let settings = AppSettings()
        #expect(settings.view.textSizePerLayout == ["icons": 12, "list": 13, "details": 13, "tiles": 13, "content": 13])
        #expect(settings.view.textSize(for: .icons) == 12)
        #expect(settings.view.textSize(for: .details) == 13)
        #expect(settings.navigation.homeSections.map(\.id) == [.recommended, .quickAccess, .tags, .favorites, .recent, .shared])
        #expect(settings.navigation.homeSections.allSatisfy { $0.visible })
        #expect(settings.navigation.galleryCollection.map(\.path) == ["~/Pictures", "~/Desktop", "~/Downloads"])
        #expect(settings.integrations.editors == ["public.plain-text": "com.apple.TextEdit", "public.image": "com.apple.Preview", "public.movie": "com.apple.QuickTimePlayerX"])
        #expect(settings.advanced.driveLetters == ["C": AppSettings.startupVolumeToken])
        #expect(settings.ui.commandBarItems == [.fileNewMenu, .editCut, .editCopy, .editPaste, .fileRename, .shareShare, .fileMoveToTrash, .sortMenu, .viewLayoutMenu, .viewFilterMenu, .viewSeeMore, .viewTwoFolders, .viewDetailsPane])
        #expect(settings.ui.homeExpandedSections.values.allSatisfy { $0 })
        #expect(settings.ui.createArchiveLastOptions == .default)
        #expect(settings.ui.createArchiveLastOptions.format == .zip)
        #expect(settings.ui.createArchiveLastOptions.level == 6)
        #expect(settings.search.contentTypes == AppSettings.ContentExtractor.allCases.filter { $0 != .imageText })
        #expect(settings.files.trashRemoveImmediately.isEmpty)
        #expect(settings.keyboard.bindingOverrides.isEmpty)
        #expect(settings.ui.dismissedTips.isEmpty)
        #expect(settings.ui.batchRenameLastRules.isEmpty)
    }

    // MARK: Explicit values

    @Test func onlyExplicitValuesAreStored() throws {
        var settings = AppSettings()
        #expect(settings.values.isEmpty)
        settings.view.showHiddenItems = true
        settings.general.startLocation = .downloads
        #expect(settings.values == ["view.showHiddenItems": .bool(true), "general.startLocation": .string("downloads")])
        let data = try settings.encodedDocument()
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let values = try #require(json["values"] as? [String: Any])
        #expect(Set(values.keys) == ["view.showHiddenItems", "general.startLocation"])
        #expect(json["schemaVersion"] as? Int == 1)
    }

    @Test func settingTheDefaultExplicitlyKeepsItStored() {
        var settings = AppSettings()
        settings.view.showHiddenItems = false
        #expect(settings.isExplicitlySet("view.showHiddenItems"))
        settings.reset(AppSettings.Keys.viewShowHiddenItems)
        #expect(!settings.isExplicitlySet("view.showHiddenItems"))
    }

    @Test func changedDefaultReachesUsersWhoNeverSetTheKey() throws {
        // The document stores nothing for untouched keys, so a document written today resolves
        // every untouched key to whatever the catalog's default is when it is read.
        var settings = AppSettings()
        settings.view.compactView = true
        let decoded = try JSONDecoder().decode(AppSettings.self, from: try settings.encodedDocument())
        #expect(decoded.values.keys.sorted() == ["view.compactView"])
        #expect(decoded.view.sizeUnits == .binary)
    }

    @Test func codableRoundTripKeepsEveryValue() throws {
        var settings = AppSettings()
        settings.general.globalShortcutOpenWindow = AppSettings.GlobalShortcut(keyCode: 11, modifiers: [.command, .option], key: "B")
        settings.general.startLocationFolder = StoredBookmark(data: Data([1, 2, 3]), path: "/Users/alex/Projects")
        settings.view.setTextSize(15, for: .details)
        settings.navigation.homeSections = [AppSettings.HomeSection(id: .recent), AppSettings.HomeSection(id: .favorites, visible: false)]
        settings.files.setRemovesImmediately(true, onVolume: "8C2B1A70-1C1B-4B6C-9F0E-6C1B7F0A1D11")
        settings.keyboard.setOverride(["ctrl+shift+cmd+t"], for: .fileRename)
        settings.accessibility.textSize = 1.25
        settings.ui.createArchiveLastOptions = AppSettings.CreateArchiveOptions(format: .sevenZip, level: 9)
        settings.ui.searchPreviousScope = .thisMac
        let decoded = try JSONDecoder().decode(AppSettings.self, from: try settings.encodedDocument())
        #expect(decoded == settings.removingKeys(for: [.keyBindings]))
        #expect(decoded.general.globalShortcutOpenWindow?.chord == "opt+cmd+b")
        #expect(decoded.general.startLocationFolder?.data == Data([1, 2, 3]))
        #expect(decoded.view.textSize(for: .details) == 15)
        #expect(decoded.view.textSize(for: .icons) == 12)
        #expect(decoded.navigation.homeSections.map(\.visible) == [true, false])
        #expect(decoded.accessibility.textSize == 1.25)
        #expect(decoded.ui.createArchiveLastOptions.method == .lzma2)
        #expect(decoded.ui.searchPreviousScope == .thisMac)
    }

    @Test func keyBindingRowsAndCommandBarLayoutStayOutOfTheSettingsDocument() throws {
        var settings = AppSettings()
        settings.keyboard.preset = .finder
        settings.keyboard.setOverride([], for: .fileDuplicate)
        settings.keyboard.avoidVoiceOverKeys = true
        settings.ui.commandBarItems = [.editCut]
        #expect(Set(settings.storedValues(for: .keyBindings).keys) == ["keyboard.preset", "keyboard.bindingOverrides"])
        #expect(Set(settings.storedValues(for: .commandBarLayout).keys) == ["ui.commandBar.items"])
        let json = try #require(JSONSerialization.jsonObject(with: settings.encodedDocument()) as? [String: Any])
        let values = try #require(json["values"] as? [String: Any])
        #expect(Set(values.keys) == ["keyboard.avoidVoiceOverKeys"])
    }

    // MARK: Tolerant decoding (§B.5.4)

    @Test func unknownKeysArePreservedAcrossWrites() throws {
        let stored = #"{"schemaVersion":1,"values":{"future.setting":{"a":[1,2]},"view.compactView":true}}"#
        var settings = try #require(AppSettings.decodeDocument(Data(stored.utf8)))
        #expect(settings.unknownKeys == ["future.setting"])
        settings.view.showStatusBar = false
        let json = try #require(JSONSerialization.jsonObject(with: settings.encodedDocument()) as? [String: Any])
        let values = try #require(json["values"] as? [String: Any])
        #expect(values["future.setting"] != nil)
        #expect(values["view.showStatusBar"] as? Bool == false)
        #expect(settings.validationIssues().contains(AppSettings.Issue(key: "future.setting", kind: .unknownKey)))
    }

    static let invalidCases: [(String, SettingValue)] = [
        ("view.showHiddenItems", .string("yes")),
        ("general.startLocation", .string("mobileDevice")),
        ("view.sizeUnits", .int(2)),
        ("search.webSearchURL", .string("not a template")),
        ("integrations.terminalApp", .string("has spaces")),
        ("general.globalShortcut.openWindow", .object(["keyCode": .int(14), "modifiers": .array([.string("shift")]), "key": .string("e")])),
        ("navigation.home.sections", .string("recent")),
        ("ui.rightPane", .null),
    ]

    @Test(arguments: invalidCases)
    func invalidValueFallsBackToDefaultAndStaysStored(key: String, stored: SettingValue) throws {
        let settings = AppSettings(schemaVersion: 1, values: [key: stored])
        let descriptor = try #require(AppSettings.descriptor(forKey: key))
        #expect(settings.resolvedValue(forKey: key) == descriptor.defaultValue)
        #expect(settings.values[key] == stored)
        #expect(settings.validationIssues() == [AppSettings.Issue(key: key, kind: .invalid)])
    }

    static let clampCases: [(String, SettingValue, SettingValue)] = [
        ("files.parallelJobsPerVolume", .int(20), .int(8)),
        ("files.parallelJobsPerVolume", .int(0), .int(1)),
        ("files.undoLevels", .int(5), .int(10)),
        ("advanced.viewSettingsLimit", .int(50_000), .int(20_000)),
        ("ui.navigationPane.width", .int(10), .double(150)),
        ("ui.previewPane.width", .double(2000), .double(900)),
        ("accessibility.typeAheadDelay", .double(9), .double(5)),
        ("accessibility.textSize", .double(0.5), .double(0.85)),
        ("navigation.home.recentFileLimit", .int(1), .int(5)),
        ("view.network.previewAutoLoadLimitMB", .int(-1), .int(0)),
        ("files.trash.maxSizeGB", .int(0), .int(1)),
    ]

    @Test(arguments: clampCases)
    func outOfRangeValuesAreClampedOnRead(key: String, stored: SettingValue, expected: SettingValue) {
        let settings = AppSettings(schemaVersion: 1, values: [key: stored])
        #expect(settings.resolvedValue(forKey: key) == expected)
        #expect(settings.values[key] == stored, "the stored value stays untouched")
        #expect(settings.validationIssues() == [AppSettings.Issue(key: key, kind: .adjusted)])
    }

    @Test func typedWritesAreClampedBeforeTheyAreStored() {
        var settings = AppSettings()
        settings.files.parallelJobsPerVolume = 99
        #expect(settings.values["files.parallelJobsPerVolume"] == .int(8))
        settings.ui.navigationPaneWidth = 1
        #expect(settings.ui.navigationPaneWidth == 150)
        settings.view.setTextSize(30, for: .tiles)
        #expect(settings.view.textSize(for: .tiles) == 16)
    }

    @Test func listsDropUnknownElements() {
        let settings = AppSettings(schemaVersion: 1, values: [
            "integrations.ai.disabledActions": .array([.string("summarize"), .string("futureAction")]),
            "search.contentTypes": .array([.string("pdf"), .int(3)]),
        ])
        #expect(settings.integrations.aiDisabledActions == [.summarize])
        #expect(settings.search.contentTypes == [.pdf])
    }

    @Test func closedKeyDictionariesMergeWithTheirDefaults() {
        let settings = AppSettings(schemaVersion: 1, values: [
            "view.textSizePerLayout": .object(["details": .int(15), "unknownFamily": .int(12), "icons": .int(40)]),
            "ui.home.expandedSections": .object(["recent": .bool(false)]),
        ])
        #expect(settings.view.textSizePerLayout == ["icons": 16, "list": 13, "details": 15, "tiles": 13, "content": 13])
        #expect(settings.ui.isHomeSectionExpanded(.recent) == false)
        #expect(settings.ui.isHomeSectionExpanded(.favorites))
    }

    @Test func fillWeightsKeepKnownColumnsAndClampTheirWeights() {
        let settings = AppSettings(schemaVersion: 1, values: [
            "view.details.fillWeights": .object(["type": .int(40), "noSuchColumn": .int(2)]),
        ])
        #expect(settings.view.detailsFillWeights == ["type": 10])
    }

    @Test func corruptDocumentIsNotDecoded() {
        #expect(AppSettings.decodeDocument(Data("not json".utf8)) == nil)
        #expect(AppSettings.decodeDocument(Data("[1,2]".utf8)) == nil)
        #expect(AppSettings.decodeDocument(Data(#"{"values":{}}"#.utf8))?.schemaVersion == 1)
    }

    // MARK: Keyboard preset defaults (§B.2.7)

    @Test func finderPresetChangesThePresetDependentDefaults() {
        var settings = AppSettings()
        #expect(settings.keyboard.returnKeyRenames == false)
        #expect(settings.keyboard.deleteKeyAction == .goBack)
        #expect(settings.keyboard.commandYAction == .redo)
        #expect(settings.keyboard.optionDoubleClick == .properties)
        settings.keyboard.preset = .finder
        #expect(settings.keyboard.returnKeyRenames == true)
        #expect(settings.keyboard.deleteKeyAction == .nothing)
        #expect(settings.keyboard.commandYAction == .quickLook)
        #expect(settings.keyboard.optionDoubleClick == .openAndCloseWindow)
        #expect(settings.resolvedValue(forKey: "keyboard.deleteKeyAction") == .string("nothing"))
        // An explicit choice wins over the preset.
        settings.keyboard.deleteKeyAction = .goBack
        #expect(settings.keyboard.deleteKeyAction == .goBack)
        #expect(settings.keyboard.commandNineSelectsLastTab == false)
    }

    // MARK: Restore Defaults (§B.5.6)

    static let restoreCases: [(SettingsTab, [String], [String])] = [
        (.general, ["general.startLocation", "general.globalShortcut.openWindow", "general.tabs.alwaysShowTabBar"], []),
        (.view, ["view.showHiddenItems", "view.textSizePerLayout", "view.sizeUnits"], ["navigation.pane.showNetwork"]),
        (.search, ["search.defaultScope", "search.nameIndex.enabled"], ["search.nameIndex.locations"]),
        (.privacy, ["privacy.showRecentFiles", "privacy.saveSearchHistory"], []),
        (.navigation, ["navigation.pane.showNetwork", "navigation.abbreviateHome"], ["navigation.gallery.collection"]),
        (.files, ["files.confirmTrash", "files.trash.removeImmediately"], []),
        (.keyboard, ["keyboard.preset", "keyboard.bindingOverrides", "keyboard.avoidVoiceOverKeys", "keyboard.alwaysAskOnDrop"], []),
        (.accessibility, ["accessibility.textSize", "accessibility.springLoading"], []),
        (.integrations, ["integrations.terminalApp", "integrations.git.detectRepositories"], ["integrations.git.repositories"]),
        (.advanced, ["advanced.viewSettingsLimit", "advanced.interpretDriveLetters"], ["advanced.driveLetters"]),
    ]

    private static func nonDefaultValue(for key: String) throws -> SettingValue {
        let descriptor = try #require(AppSettings.descriptor(forKey: key))
        switch descriptor.valueType {
        case .bool: return .bool(!(descriptor.defaultValue.boolValue ?? false))
        case .enumeration(let cases): return .string(try #require(cases.first { $0 != descriptor.defaultValue.stringValue }))
        case .integer(let range): return .int(descriptor.defaultValue.intValue == range.lowerBound ? range.upperBound : range.lowerBound)
        case .optional(.number): return .double(1.5)
        case .string(.bundleIdentifier): return .string("com.googlecode.iterm2")
        case .optional(.record(.globalShortcut)): return AppSettings.GlobalShortcut.suggestedSearch.settingValue
        case .dictionary(.enumeration(let keys), .integer): return .object([try #require(keys.first): .int(16)])
        case .dictionary(.strings(.volumeUUID), .bool): return .object(["8C2B1A70-1C1B-4B6C-9F0E-6C1B7F0A1D11": .bool(true)])
        case .dictionary(.strings(.commandID), _): return .object(["file.rename": .array([.string("f2")])])
        case .dictionary(.strings(.driveLetter), _): return .object(["D": .string("8C2B1A70-1C1B-4B6C-9F0E-6C1B7F0A1D11")])
        case .list(.record(.bookmark)): return .array([StoredBookmark.path("/Volumes/Data").settingValue])
        default: throw NonDefaultValueMissing(key: key)
        }
    }

    struct NonDefaultValueMissing: Error { let key: String }

    @Test(arguments: restoreCases)
    func restoreDefaultsResetsExactlyTheTabsResettableKeys(tab: SettingsTab, reset: [String], kept: [String]) throws {
        var settings = AppSettings()
        for key in reset + kept {
            let stored = settings.setStoredValue(try Self.nonDefaultValue(for: key), forKey: key)
            #expect(stored, "\(key)")
        }
        settings.ui.viewOptionsPanelOpen = true
        #expect(settings.canRestoreDefaults(for: tab))
        // Resetting the keyboard preset also changes the effective values of the preset-dependent
        // rows, so they count as changes (§B.2.7).
        let presetDependent: Set<String> = tab == .keyboard
            ? ["keyboard.returnKeyRenames", "keyboard.deleteKeyAction", "keyboard.commandYAction", "keyboard.optionDoubleClick"] : []
        #expect(Set(settings.keysChangedByRestoreDefaults(for: tab)) == Set(reset).union(presetDependent))
        let before = settings
        let removed = settings.restoreDefaults(for: tab)
        #expect(Set(removed.keys) == Set(reset))
        for key in reset { #expect(!settings.isExplicitlySet(key), "\(key)") }
        for key in kept { #expect(settings.isExplicitlySet(key), "\(key) is not reset by \(tab)") }
        #expect(settings.ui.viewOptionsPanelOpen, "UI state is never touched")
        #expect(!settings.canRestoreDefaults(for: tab))
        settings.reapply(removed)
        #expect(settings == before, "undoable once")
    }

    @Test func restoreDefaultsNeverTouchesManagedKeys() {
        var settings = AppSettings()
        settings.view.showHiddenItems = true
        settings.view.naturalSort = false
        let removed = settings.restoreDefaults(for: .view, managedKeys: ["view.naturalSort"])
        #expect(Set(removed.keys) == ["view.showHiddenItems"])
        #expect(settings.view.naturalSort == false)
        #expect(settings.keysChangedByRestoreDefaults(for: .view, managedKeys: ["view.naturalSort"]).isEmpty)
    }

    @Test func explicitDefaultsDoNotCountAsChanges() {
        var settings = AppSettings()
        settings.view.showHiddenItems = false
        #expect(!settings.canRestoreDefaults(for: .view))
        #expect(settings.restoreDefaults(for: .view).keys.sorted() == ["view.showHiddenItems"])
    }

    @Test func resetAllRemovesEverythingIncludingUIState() {
        var settings = AppSettings(schemaVersion: 1, values: ["x.unknown": .int(1)])
        settings.ui.navigationPaneVisible = false
        settings.general.reopenWindows = .never
        settings.resetAll()
        #expect(settings.values.isEmpty)
        #expect(settings.schemaVersion == AppSettings.currentSchemaVersion)
    }

    // MARK: Overrides (§B.5.5)

    @Test func managedAndArgumentOverridesApplyWithoutBeingStored() {
        var settings = AppSettings()
        settings.view.naturalSort = true
        let effective = settings.applying(overrides: [
            "view.naturalSort": .bool(false),
            "privacy.saveSearchHistory": .bool(false),
            "files.undoLevels": .int(5000),
            "view.sizeUnits": .string("bogus"),
            "general.openAtLogin": .bool(true),
        ])
        #expect(effective.view.naturalSort == false)
        #expect(effective.privacy.saveSearchHistory == false)
        #expect(effective.files.undoLevels == 1000)
        #expect(effective.view.sizeUnits == .binary)
        #expect(effective.values["general.openAtLogin"] == nil)
        #expect(settings.view.naturalSort == true)
    }

    @Test func launchArgumentStringsAreCoercedToTheDescriptorType() throws {
        func value(_ key: String, _ plist: Any) throws -> SettingValue? {
            try #require(AppSettings.descriptor(forKey: key)).value(fromPropertyList: plist)
        }
        #expect(try value("view.showHiddenItems", "YES") == .bool(true))
        #expect(try value("view.showHiddenItems", "0") == .bool(false))
        #expect(try value("view.showHiddenItems", NSNumber(value: true)) == .bool(true))
        #expect(try value("files.undoLevels", "25") == .int(25))
        #expect(try value("files.undoLevels", NSNumber(value: 5)) == .int(10))
        #expect(try value("accessibility.typeAheadDelay", "1.5") == .double(1.5))
        #expect(try value("accessibility.textSize", "nil") == .null)
        #expect(try value("search.defaultScope", "thisMac") == .string("thisMac"))
        #expect(try value("search.defaultScope", "everywhere") == nil)
        #expect(try value("integrations.ai.disabledActions", ["summarize"]) == .array([.string("summarize")]))
        #expect(try value("integrations.ai.disabledActions", #"["blurBackground"]"#) == .array([.string("blurBackground")]))
        #expect(try value("general.openAtLogin", "YES") == nil)
    }

    @Test func exportExcludesUIStateAndSystemRows() {
        var settings = AppSettings(schemaVersion: 1, values: ["x.unknown": .int(1)])
        settings.view.compactView = true
        settings.ui.dismissedTips = ["tip"]
        #expect(Set(settings.exportableValues.keys) == ["view.compactView"])
    }

    // MARK: Texts

    @Test func tabTitlesInEnglishAndGerman() {
        LocalizationOverride.withLanguage("en") {
            #expect(SettingsTab.allCases.map(\.title) == ["General", "View", "Search", "Privacy", "Navigation", "Files", "Keyboard", "Accessibility", "Integrations", "Advanced"])
            #expect(SettingsTab.view.restoreDefaultsQuestion == "Restore the default settings on the “View” tab?")
            #expect(SettingsTab.restoreDefaultsChangeCount(1) == "1 setting will change.")
            #expect(SettingsTab.restoreDefaultsChangeCount(3) == "3 settings will change.")
            #expect(AppSettings.managedSettingFootnote == "This setting is managed by your organization.")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(SettingsTab.allCases.map(\.title) == ["Allgemein", "Ansicht", "Suchen", "Datenschutz", "Navigation", "Dateien", "Tastatur", "Bedienungshilfen", "Integrationen", "Erweitert"])
            #expect(SettingsTab.view.restoreDefaultsQuestion == "Standardwerte auf dem Tab „Ansicht“ wiederherstellen?")
            #expect(SettingsTab.restoreDefaultsChangeCount(1) == "1 Einstellung wird geändert.")
            #expect(SettingsTab.restoreDefaultsChangeCount(3) == "3 Einstellungen werden geändert.")
            #expect(AppSettings.managedSettingFootnote == "Diese Einstellung wird von deiner Organisation verwaltet.")
        }
    }

    @Test func tabSymbolsFollowTheSettingsWindowStructure() {
        #expect(SettingsTab.allCases.map(\.symbolName) == ["gearshape", "eye", "magnifyingglass", "hand.raised", "sidebar.left", "doc.on.doc", "keyboard", "accessibility", "puzzlepiece.extension", "gearshape.2"])
        #expect(SettingsTab(key: "view.showHiddenItems") == .view)
        #expect(SettingsTab(key: "ui.rightPane") == nil)
    }

    // MARK: Helpers of structured values

    @Test func createArchiveOptionsNormalizeInvalidMethodsAndLevels() {
        let options = AppSettings.CreateArchiveOptions(format: .zip, method: .lzma2, level: 12)
        #expect(options.normalized() == AppSettings.CreateArchiveOptions(format: .zip, method: .deflate, level: 9))
        #expect(AppSettings.CreateArchiveOptions(format: .tarGNU).method == .none)
        #expect(AppSettings.CreateArchiveOptions(format: .tarGNU, level: 5).normalized().level == 0)
        let stored = AppSettings(schemaVersion: 1, values: ["ui.createArchive.lastOptions": AppSettings.CreateArchiveOptions(format: .zip, method: .xz, level: 4).settingValue])
        #expect(stored.ui.createArchiveLastOptions.method == .deflate)
        #expect(stored.validationIssues() == [AppSettings.Issue(key: "ui.createArchive.lastOptions", kind: .adjusted)])
    }

    @Test func globalShortcutsNeedCommandOrControl() {
        #expect(!AppSettings.GlobalShortcut(keyCode: 14, modifiers: [.shift, .option], key: "e").isValidGlobalShortcut)
        #expect(AppSettings.GlobalShortcut(keyCode: 14, modifiers: [.control], key: "e").isValidGlobalShortcut)
        #expect(!AppSettings.GlobalShortcut(keyCode: 300, modifiers: [.command], key: "e").isValidGlobalShortcut)
    }

    @Test func layoutFamiliesCoverEveryLayout() {
        #expect(ViewLayout.allCases.map { AppSettings.LayoutFamily(layout: $0) } == [.icons, .icons, .icons, .icons, .list, .details, .tiles, .content])
    }

    @Test func keyboardOverridesByCommand() {
        var settings = AppSettings()
        settings.keyboard.setOverride(["f2", "return@list"], for: .fileRename)
        settings.keyboard.setOverride([], for: .fileDuplicate)
        #expect(settings.keyboard.overridesByCommand == [.fileRename: ["f2", "return@list"], .fileDuplicate: []])
        settings.keyboard.setOverride(nil, for: .fileRename)
        #expect(settings.keyboard.overridesByCommand == [.fileDuplicate: []])
        #expect(settings.advanced.volume(forDriveLetter: "c") == AppSettings.startupVolumeToken)
    }
}

fileprivate extension AppSettings {
    /// A copy without the keys that belong to another store (they are not part of the document).
    func removingKeys(for storages: Set<SettingStorage>) -> AppSettings {
        AppSettings(schemaVersion: schemaVersion, values: values.filter { key, _ in
            guard let storage = AppSettings.descriptor(forKey: key)?.storage else { return true }
            return !storages.contains(storage)
        })
    }
}
