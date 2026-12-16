import Foundation
import Testing
@testable import ExplorerCore

/// The settings use the Core types as their value types where the Appendix B raw values match,
/// with typed bridges to the Core option values, the global shortcut bridge to the key binding
/// types, and logged validation issues.
struct SettingsCoreTypesTests {
    // MARK: Core types as setting values

    @Test func settingEnumsAreTheCoreTypes() {
        let pairs: [(Any.Type, Any.Type)] = [
            (AppSettings.SizeUnits.self, SizeFormatter.Units.self),
            (AppSettings.SizeColumnFormat.self, SizeFormatter.ColumnFormat.self),
            (AppSettings.DateFormat.self, DateFormatterStyle.self),
            (AppSettings.SearchDefaultScope.self, SearchScopeResolver.Setting.self),
            (AppSettings.PreviousSearchScope.self, SearchScopeResolver.ScopeKind.self),
            (AppSettings.NameMatching.self, AQSEvaluator.NameMatching.self),
            (AppSettings.NetworkPathStyle.self, NetworkPathParser.PathStyle.self),
            (AppSettings.CopyNaming.self, NameGenerator.Style.self),
            (AppSettings.ArchiveOpenMode.self, AddressResolver.ArchiveOpenMode.self),
            (AppSettings.ContextMenuStyle.self, ContextMenuLayout.Options.Style.self),
            (AppSettings.ClipboardCommandsStyle.self, ContextMenuLayout.Options.ClipboardCommands.self),
            (AppSettings.QuickActionsPlacement.self, ContextMenuLayout.Options.QuickActionsPlacement.self),
            (AppSettings.KeyboardPreset.self, KeyBindingPreset.self),
            (AppSettings.DeleteKeyAction.self, KeyBindingPreset.DeleteKeyAction.self),
            (AppSettings.CommandYAction.self, KeyBindingPreset.CommandYAction.self),
            (AppSettings.OptionDoubleClick.self, KeyBindingPreset.OptionDoubleClickAction.self),
        ]
        for (setting, core) in pairs {
            #expect(ObjectIdentifier(setting) == ObjectIdentifier(core), "\(setting)")
        }
    }

    /// The stored raw values are the Appendix B values of the replaced setting enums (the JSON
    /// format of `settings.v1` is unchanged).
    @Test func storedValuesAreUnchanged() {
        #expect(AppSettings.SizeUnits.storedValues == ["binary", "decimal"])
        #expect(AppSettings.SizeColumnFormat.storedValues == ["adaptive", "alwaysKB"])
        #expect(AppSettings.DateFormat.storedValues == ["short", "relative", "medium"])
        #expect(AppSettings.SearchDefaultScope.storedValues == ["currentFolder", "thisMac", "previous"])
        #expect(AppSettings.PreviousSearchScope.storedValues == ["thisMac", "currentFolder", "currentFolderOnly", "shared"])
        #expect(AppSettings.NameMatching.storedValues == ["anywhere", "wordStart"])
        #expect(AppSettings.NetworkPathStyle.storedValues == ["url", "unc"])
        #expect(AppSettings.CopyNaming.storedValues == ["windows", "finder"])
        #expect(AppSettings.ArchiveOpenMode.storedValues == ["asFolder", "archiveUtility"])
        #expect(AppSettings.ContextMenuStyle.storedValues == ["compact", "full"])
        #expect(AppSettings.ClipboardCommandsStyle.storedValues == ["menuItems", "iconRow"])
        #expect(AppSettings.QuickActionsPlacement.storedValues == ["submenu", "mainMenu"])
        #expect(AppSettings.KeyboardPreset.storedValues == ["windows", "finder"])
        #expect(AppSettings.DeleteKeyAction.storedValues == ["goBack", "nothing"])
        #expect(AppSettings.CommandYAction.storedValues == ["redo", "quickLook"])
        #expect(AppSettings.OptionDoubleClick.storedValues == ["properties", "openAndCloseWindow"])
        #expect(CommandBarLayout.LabelMode.storedValues == ["automatic", "alwaysShowLabels", "iconsOnly"])
    }

    @Test func typedWritesStoreTheRawValues() throws {
        var settings = AppSettings()
        settings.view.sizeUnits = .decimal
        settings.view.dateFormat = .relative
        settings.files.copyNaming = .finder
        settings.keyboard.optionDoubleClick = .openAndCloseWindow
        #expect(settings.values["view.sizeUnits"] == .string("decimal"))
        #expect(settings.values["view.dateFormat"] == .string("relative"))
        #expect(settings.values["files.copyNaming"] == .string("finder"))
        #expect(settings.values["keyboard.optionDoubleClick"] == .string("openAndCloseWindow"))
        let decoded = try #require(AppSettings.decodeDocument(settings.encodedDocument()))
        #expect(decoded.view.sizeUnits == SizeFormatter.Units.decimal)
        #expect(decoded.view.dateFormat == DateFormatterStyle.relative)
        #expect(decoded.values == settings.settingsDocumentValues, "keyboard.* rows live in KeyBindings.json")
    }

    @Test func labelModeUsesTheSettingValueEncoding() {
        #expect(CommandBarLayout.LabelMode.iconsOnly.settingValue == .string("iconsOnly"))
        #expect(CommandBarLayout.LabelMode(settingValue: .string("alwaysShowLabels")) == .alwaysShowLabels)
        #expect(CommandBarLayout.LabelMode(settingValue: .string("labels")) == nil)
    }

    // MARK: Typed bridges to the Core options

    @Test func defaultSettingsGiveTheDefaultOptions() {
        let settings = AppSettings()
        #expect(ContextMenuLayout.Options(settings: settings) == ContextMenuLayout.Options())
        #expect(AQSEvaluator.Options(settings: settings) == AQSEvaluator.Options())
        #expect(KeyBindingPreset.LinkedSettings(settings: settings) == KeyBindingPreset.windows.linkedSettingDefaults)
        #expect(NameGenerator(settings: settings) == NameGenerator())
        #expect(SizeFormatter(settings: settings, locale: Locale(identifier: "en_US")) == SizeFormatter(units: .binary, locale: Locale(identifier: "en_US")))
    }

    @Test func contextMenuOptionsFollowTheSettings() {
        var settings = AppSettings()
        settings.files.contextMenuStyle = .full
        settings[AppSettings.Keys.filesContextMenuClipboardCommands] = .iconRow
        settings[AppSettings.Keys.filesContextMenuQuickActions] = .mainMenu
        settings[AppSettings.Keys.filesContextMenuGroupManageFile] = true
        settings[AppSettings.Keys.filesContextMenuPropertiesAtBottom] = false
        settings[AppSettings.Keys.filesContextMenuMacAdditions] = false
        settings[AppSettings.Keys.filesContextMenuHiddenCommands] = [.filePrint, .searchCopySearchLink]
        settings[AppSettings.Keys.keyboardPreset] = .finder
        let options = ContextMenuLayout.Options(settings: settings)
        #expect(options == ContextMenuLayout.Options(
            style: .full, groupManageFile: true, clipboardCommands: .iconRow, propertiesAtBottom: false,
            quickActions: .mainMenu, macAdditions: false, hiddenCommands: [.filePrint, .searchCopySearchLink], preset: .finder
        ))
    }

    @Test func evaluatorOptionsFollowTheSettings() {
        var settings = AppSettings()
        settings.search.nameMatching = .wordStart
        settings[AppSettings.Keys.searchDistinguishDiacritics] = true
        settings[AppSettings.Keys.searchFuzzyNames] = true
        settings[AppSettings.Keys.viewShowFileNameExtensions] = false
        settings[AppSettings.Keys.viewCalculateFolderSizes] = true
        let options = AQSEvaluator.Options(settings: settings, matchesContentsForTerms: true)
        #expect(options == AQSEvaluator.Options(
            nameMatching: .wordStart, distinguishesDiacritics: true, fuzzyNames: true, showsFileNameExtensions: false,
            matchesContentsForTerms: true, calculatesFolderSizes: true
        ))
    }

    @Test func linkedKeyboardSettingsFollowThePreset() {
        var settings = AppSettings()
        settings[AppSettings.Keys.keyboardPreset] = .finder
        #expect(KeyBindingPreset.LinkedSettings(settings: settings) == KeyBindingPreset.finder.linkedSettingDefaults)
        settings[AppSettings.Keys.keyboardCommandYAction] = .redo
        #expect(KeyBindingPreset.LinkedSettings(settings: settings).commandYAction == .redo)
    }

    @Test func formatterAndGeneratorFollowTheSettings() {
        var settings = AppSettings()
        settings.view.sizeUnits = .decimal
        settings.files.copyNaming = .finder
        let locale = Locale(identifier: "en_US")
        #expect(SizeFormatter(settings: settings, locale: locale) == SizeFormatter(units: .decimal, locale: locale))
        #expect(NameGenerator(settings: settings) == NameGenerator(style: .finder))
    }

    @Test func initialSearchScopeFollowsTheSettings() {
        let documents = Location.folder(URL(fileURLWithPath: "/Users/alex/Documents", isDirectory: true))
        let context = SearchScopeResolver.Context(locationName: "Documents")
        var settings = AppSettings()
        settings.search.defaultScope = .previous
        settings[AppSettings.Keys.uiSearchPreviousScope] = .thisMac
        let resolved = SearchScopeResolver.initialScope(location: documents, settings: settings, context: context)
        #expect(resolved == SearchScopeResolver.initialScope(location: documents, setting: .previous, previous: .thisMac, context: context))
        #expect(resolved.kind == .thisMac)
    }

    // MARK: Global shortcut ↔ KeyChord / KeyShortcut

    typealias Shortcut = AppSettings.GlobalShortcut

    @Test func defaultShortcutAsChordAndBinding() throws {
        let shortcut = Shortcut.defaultOpenWindow
        let chord = try #require(shortcut.keyChord)
        #expect(chord == KeyChord("e", [.option, .command]))
        #expect(chord.grammar == "opt+cmd+e")
        #expect(chord.grammar == shortcut.chord)
        #expect(shortcut.chordModifiers == [.option, .command])
        let binding = try #require(shortcut.keyShortcut)
        #expect(binding.scope == .global)
        #expect(binding.kind == .physical(keyCode: 14))
        #expect(binding.isGlobal)
        #expect(binding == KeyShortcut(chord, scope: .global))
        #expect(binding == KeyBindingPreset.windows.bindings(for: .appGlobalNewWindow).first, "the setting's default is the catalog's [G] binding")
        #expect(binding == KeyBindingPreset.finder.bindings(for: .appGlobalNewWindow).first)
    }

    @Test func grammarParsesToTheStoredShortcut() {
        #expect(Shortcut(grammar: "opt+cmd+e") == .defaultOpenWindow)
        #expect(Shortcut(grammar: "ctrl+shift+cmd+e") == Shortcut(keyCode: 14, modifiers: [.control, .shift, .command], key: "e"))
        #expect(Shortcut(grammar: "ctrl+shift+cmd+f") == .suggestedSearch)
        #expect(Shortcut(grammar: "ctrl+opt+space") == Shortcut(keyCode: 0x31, modifiers: [.control, .option], key: "space"))
        #expect(Shortcut(grammar: "cmd+E") == nil, "uppercase letters are not canonical")
        #expect(Shortcut(grammar: "shift+ctrl+e") == nil, "modifiers out of order")
        #expect(Shortcut(grammar: "ctrl+") == nil)
        #expect(Shortcut(grammar: "fn+ctrl+f") == nil, "fn has no global-shortcut modifier")
    }

    @Test func chordsBecomePhysicalShortcuts() throws {
        let question = try #require(Shortcut(KeyChord("?", [.command])))
        #expect(question.key == "/")
        #expect(question.modifiers == [.shift, .command])
        #expect(question.keyCode == 0x2C)
        #expect(question.chord == "shift+cmd+/")
        let f5 = try #require(Shortcut(KeyChord(.function(5), [.control])))
        #expect(f5.key == "f5" && f5.keyCode == 0x60)
        #expect(f5.keyChord == KeyChord(.function(5), [.control]))
        let plus = try #require(Shortcut(KeyChord("=", [.control, .command])))
        #expect(plus.chord == "ctrl+cmd+=")
        #expect(plus.keyChord == KeyChord("=", [.control, .command]))
    }

    @Test func bindingsKeepTheirPhysicalKeyCode() throws {
        let recorded = KeyShortcut(KeyChord("z", [.control, .command]), scope: .global, kind: .physical(keyCode: 0x10))
        let shortcut = try #require(Shortcut(recorded))
        #expect(shortcut.keyCode == 0x10, "the key recorded on a German layout (Y/Z swapped) stays the physical key")
        #expect(shortcut.key == "z")
        #expect(shortcut.keyShortcut == recorded)
        let window = KeyShortcut(KeyChord("e", [.option, .command]))
        #expect(Shortcut(window) == .defaultOpenWindow, "non-global bindings use the US key code")
    }

    @Test func unusableShortcutsHaveNoBinding() {
        let unknownKey = Shortcut(keyCode: 14, modifiers: [.command], key: "foo")
        #expect(unknownKey.keyChord == nil)
        #expect(unknownKey.keyShortcut == nil)
        let badCode = Shortcut(keyCode: 300, modifiers: [.command], key: "e")
        #expect(badCode.keyChord != nil)
        #expect(badCode.keyShortcut == nil)
    }

    @Test func modifiersMapBothWays() {
        let all: KeyChord.Modifiers = [.control, .option, .shift, .command, .function]
        #expect(Shortcut.Modifier.modifiers(of: all) == Set(Shortcut.Modifier.allCases))
        for modifier in Shortcut.Modifier.allCases {
            #expect(Shortcut.Modifier.modifiers(of: modifier.chordModifier) == [modifier])
        }
    }

    // MARK: Logged validation issues

    @Test func loggedIssuesAreTheValidationIssues() {
        let stored = AppSettings(schemaVersion: AppSettings.currentSchemaVersion, values: [
            "future.setting": .string("x"), "files.parallelJobsPerVolume": .int(20), "view.sizeUnits": .int(2),
        ])
        let issues = stored.logValidationIssues()
        #expect(issues == stored.validationIssues())
        #expect(Set(issues.map(\.kind)) == [.unknownKey, .invalid, .adjusted])
        #expect(AppSettings().logValidationIssues(category: .app).isEmpty)
    }

    @Test func issueLogMessagesNameTheKey() {
        let kinds: [AppSettings.Issue.Kind] = [.invalid, .adjusted, .unknownKey, .misplaced]
        let messages = kinds.map { AppSettings.Issue(key: "view.sizeUnits", kind: $0).logMessage }
        #expect(messages.allSatisfy { $0.contains("view.sizeUnits") })
        #expect(Set(messages).count == kinds.count)
    }

    @Test func undecodableDocumentsAreRejected() {
        #expect(AppSettings.decodeDocument(Data("[1, 2]".utf8)) == nil)
        #expect(AppSettings.decodeDocument(Data("{\"schemaVersion\": \"one\"}".utf8)) == nil)
        #expect(AppSettings.decodeDocument(Data("{}".utf8)) == AppSettings(schemaVersion: 1, values: [:]))
    }

    @Test func lossyContainersCountDroppedElements() throws {
        let data = Data("[1, \"two\", 3, {\"x\": 4}]".utf8)
        let session = try JSONDecoder().decode(SessionState.LossyList<Int>.self, from: data)
        #expect(session.elements == [1, 3])
        #expect(session.droppedCount == 2)
        let records = try JSONDecoder().decode(ViewSettingsResolver.Records.Lossy<Int>.self, from: data)
        #expect(records.elements == [1, 3])
        #expect(records.droppedCount == 2)
    }
}
