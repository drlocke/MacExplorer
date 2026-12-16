import Foundation

// Typed bridges from the settings to the option values of the Core APIs. The setting enums are
// the Core types themselves (see AppSettings+Types.swift), so these initializers only gather the
// keys an API reads; callers never map raw values by hand.

extension ContextMenuLayout.Options {
    /// The context menu options of *Settings ▸ Files ▸ Context menus* (Appendix B §B.2.6) and
    /// the key binding preset (`keyboard.preset`).
    public init(settings: AppSettings) {
        self.init(
            style: settings[AppSettings.Keys.filesContextMenuStyle],
            groupManageFile: settings[AppSettings.Keys.filesContextMenuGroupManageFile],
            clipboardCommands: settings[AppSettings.Keys.filesContextMenuClipboardCommands],
            propertiesAtBottom: settings[AppSettings.Keys.filesContextMenuPropertiesAtBottom],
            quickActions: settings[AppSettings.Keys.filesContextMenuQuickActions],
            macAdditions: settings[AppSettings.Keys.filesContextMenuMacAdditions],
            hiddenCommands: Set(settings[AppSettings.Keys.filesContextMenuHiddenCommands]),
            preset: settings[AppSettings.Keys.keyboardPreset]
        )
    }
}

extension AQSEvaluator.Options {
    /// The matching options of the settings: `search.nameMatching`, `search.distinguishDiacritics`,
    /// `search.fuzzyNames`, `view.showFileNameExtensions` and `view.calculateFolderSizes`.
    /// `matchesContentsForTerms` depends on the scope and the *File Contents* option of the
    /// search, not on a setting.
    public init(settings: AppSettings, matchesContentsForTerms: Bool = false) {
        self.init(
            nameMatching: settings[AppSettings.Keys.searchNameMatching],
            distinguishesDiacritics: settings[AppSettings.Keys.searchDistinguishDiacritics],
            fuzzyNames: settings[AppSettings.Keys.searchFuzzyNames],
            showsFileNameExtensions: settings[AppSettings.Keys.viewShowFileNameExtensions],
            matchesContentsForTerms: matchesContentsForTerms,
            calculatesFolderSizes: settings[AppSettings.Keys.viewCalculateFolderSizes]
        )
    }
}

extension KeyBindingPreset.LinkedSettings {
    /// The stored values of the preset-linked keyboard settings (`keyboard.returnKeyRenames`,
    /// `keyboard.deleteKeyAction`, `keyboard.commandYAction`, `keyboard.optionDoubleClick`).
    public init(settings: AppSettings) {
        self.init(
            returnKeyRenames: settings[AppSettings.Keys.keyboardReturnKeyRenames],
            deleteKeyAction: settings[AppSettings.Keys.keyboardDeleteKeyAction],
            commandYAction: settings[AppSettings.Keys.keyboardCommandYAction],
            optionDoubleClick: settings[AppSettings.Keys.keyboardOptionDoubleClick]
        )
    }
}

extension SizeFormatter {
    /// A formatter with the units of `view.sizeUnits` (D-02).
    public init(settings: AppSettings, locale: Locale = .autoupdatingCurrent) {
        self.init(units: settings[AppSettings.Keys.viewSizeUnits], locale: locale)
    }
}

extension NameGenerator {
    /// A generator with the duplicate naming style of `files.copyNaming` (D-11).
    public init(settings: AppSettings, maximumBytes: Int = NameGenerator.defaultMaximumBytes) {
        self.init(style: settings[AppSettings.Keys.filesCopyNaming], maximumBytes: maximumBytes)
    }
}

extension SearchScopeResolver {
    /// The initial scope of a new search with `search.defaultScope` and the remembered
    /// `ui.search.previousScope` (SEARCH-G001, SEARCH-G002).
    public static func initialScope(location: Location, settings: AppSettings, context: Context) -> Resolution {
        initialScope(
            location: location,
            setting: settings[AppSettings.Keys.searchDefaultScope],
            previous: settings[AppSettings.Keys.uiSearchPreviousScope],
            context: context
        )
    }
}
