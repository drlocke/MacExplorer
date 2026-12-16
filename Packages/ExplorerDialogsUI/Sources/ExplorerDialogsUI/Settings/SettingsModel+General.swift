import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerStores
import ExplorerSystem
import Foundation

/// The recorder's verdict for a global shortcut (MENUS-G18).
public enum GlobalShortcutVerdict: Hashable, Sendable {
    /// The shortcut was stored.
    case stored
    /// The shortcut was refused; the message explains why ("Taken by another app").
    case refused(String)
}

// MARK: - General tab

extension SettingsModel {
    // MARK: Start location (NAV-120, TAB-035)

    /// The display name of the home folder choice ("⟨user name⟩" of Appendix B).
    public var homeFolderChoiceTitle: String {
        let name = app.displayName(ofFolder: app.homeDirectory)
        return name.isEmpty ? SettingsStrings.valueTitle(key: "general.startLocation", value: "homeFolder") : name
    }

    /// The choices of "Open MacExplorer to:" (Other… opens the folder chooser).
    public var startLocationChoices: [SettingsChoice] {
        choices(for: AppSettings.Keys.generalStartLocation.name).map { choice in
            choice.id == AppSettings.StartLocation.homeFolder.rawValue ? SettingsChoice(value: choice.value, title: homeFolderChoiceTitle) : choice
        }
    }

    /// The folder of Other… (`general.startLocationFolder`), for display.
    public var startLocationFolderPath: String? {
        settings[AppSettings.Keys.generalStartLocationFolder].map { $0.expandedPath(homeDirectory: app.homeDirectory) }
    }

    /// Chooses a start location; Other… asks for a folder first and keeps the previous choice
    /// when the panel is cancelled.
    public func chooseStartLocation(_ raw: String) async {
        guard raw == AppSettings.StartLocation.custom.rawValue else {
            write(.string(raw), forKey: AppSettings.Keys.generalStartLocation.name)
            return
        }
        await chooseStartLocationFolder()
    }

    /// The start location choice and folder of the app's settings ("custom|/Users/alex/Projects").
    private var startLocationSignature: String {
        let settings = app.settings
        let folder = settings[AppSettings.Keys.generalStartLocationFolder].map { $0.expandedPath(homeDirectory: app.homeDirectory) } ?? ""
        return settings[AppSettings.Keys.generalStartLocation].rawValue + "|" + folder
    }

    /// Re-checks the fallback once the app's settings carry a changed start location (the
    /// resolver reads the app's settings, which follow the store a moment later).
    func startLocationMayHaveChanged() {
        guard startLocationSignature != checkedStartLocation else { return }
        Task { [weak self] in await self?.refreshStartLocationFallback() }
    }

    /// Resolves the start location like new tabs do and remembers whether it fell back to Home
    /// (a deleted Other… folder, iCloud Drive that is not set up).
    public func refreshStartLocationFallback() async {
        checkedStartLocation = startLocationSignature
        startLocationFallsBack = await app.startLocations.resolve().didFallBack
    }

    /// The inline note of "Open MacExplorer to:" while the start location falls back to Home.
    public var startLocationFallbackNote: String? {
        startLocationFallsBack ? loc("settings.startLocation.fallback") : nil
    }

    /// Other…: the folder chooser; the chosen folder is stored as a bookmark with its path.
    public func chooseStartLocationFolder() async {
        guard let folder = await environment.panels.chooseFolders(allowsMultiple: false, prompt: loc("settings.startLocation.choose")).first else { return }
        let bookmarks = app.bookmarks
        let bookmark = await Task.detached { bookmarks.bookmark(for: folder) }.value
        undoManager.beginUndoGrouping()
        write(bookmark.settingValue, forKey: AppSettings.Keys.generalStartLocationFolder.name)
        write(.string(AppSettings.StartLocation.custom.rawValue), forKey: AppSettings.Keys.generalStartLocation.name)
        undoManager.endUndoGrouping()
    }

    // MARK: Open at login (DEV-196, D-09)

    /// Registers or unregisters the login item after the user's click; failures show inline.
    public func setOpenAtLogin(_ enabled: Bool) async {
        let row = "general.openAtLogin"
        markBusy(row, true)
        defer { markBusy(row, false) }
        do throws(ExplorerError) {
            try await environment.system.setOpenAtLogin(enabled)
            setError(nil, for: row)
        } catch {
            setError(error.message, for: row)
        }
        loginItem = await environment.system.loginItemStatus()
    }

    /// The button next to the approval note: [Open Login Items Settings…] (TAB-071).
    public var loginItemsButtonTitle: String { loc("settings.openAtLogin.openLoginItems") }

    /// The note under the login item row (approval needed, unavailable).
    public var loginItemNote: String? {
        switch loginItem {
        case .requiresApproval: loc("settings.openAtLogin.requiresApproval")
        case .unavailable: loc("settings.openAtLogin.unavailable")
        case .enabled, .disabled: nil
        }
    }

    // MARK: Global shortcuts (MENUS-G18, D-05)

    /// The command a global shortcut key belongs to.
    static func globalCommand(forKey key: String) -> CommandID {
        key == AppSettings.Keys.generalGlobalShortcutSearch.name ? .appGlobalSearch : .appGlobalNewWindow
    }

    /// The stored global shortcut of a key.
    public func globalShortcut(forKey key: String) -> AppSettings.GlobalShortcut? {
        guard let value = value(forKey: key), !value.isNull else { return nil }
        return AppSettings.GlobalShortcut(settingValue: value)
    }

    /// The effective display of a global shortcut on the current layout ("⌥⌘E").
    public func displayString(of shortcut: AppSettings.GlobalShortcut) -> String {
        guard let chord = shortcut.keyChord, let code = UInt16(exactly: shortcut.keyCode) else { return shortcut.displayString }
        return app.keyBindings.displayString(physical: PhysicalChord(keyCode: code, modifiers: chord.modifiers), canonical: chord)
    }

    /// The chord the recorder suggests for an unassigned key: the default ⌥⌘E for "Open
    /// MacExplorer from anywhere" (D-05; its [Use Suggestion] button restores the default after
    /// Turn Off) and ⌃⇧⌘F for the search shortcut.
    public func suggestedGlobalShortcut(forKey key: String) -> AppSettings.GlobalShortcut? {
        key == AppSettings.Keys.generalGlobalShortcutSearch.name ? .suggestedSearch : .defaultOpenWindow
    }

    /// Checks and stores a recorded global shortcut (`nil` switches the shortcut off). The
    /// recorder refuses chords without ⌘ or ⌃, ⌃⌥ chords, system hot keys, in-app bindings,
    /// the other global shortcut and chords another app holds (MENUS-G18).
    @discardableResult
    public func setGlobalShortcut(_ shortcut: AppSettings.GlobalShortcut?, forKey key: String) -> GlobalShortcutVerdict {
        guard let shortcut else {
            write(.null, forKey: key)
            return .stored
        }
        if let message = globalShortcutProblem(shortcut, forKey: key) { return .refused(message) }
        write(shortcut.settingValue, forKey: key)
        return .stored
    }

    /// Why a global shortcut cannot be used, `nil` when it can.
    public func globalShortcutProblem(_ shortcut: AppSettings.GlobalShortcut, forKey key: String) -> String? {
        guard shortcut.isValidGlobalShortcut, let binding = shortcut.keyShortcut else { return loc("settings.globalShortcut.needsModifier") }
        let command = Self.globalCommand(forKey: key)
        let findings = KeyBindingRules.evaluateAssignment(binding, to: command, in: app.keyBindings.resolver)
        if let refused = findings.first(where: { $0.severity == .refused }) { return refused.message }
        let physical = PhysicalChord(keyCode: UInt16(shortcut.keyCode), modifiers: shortcut.chordModifiers)
        if let conflict = app.keyBindings.systemShortcuts.conflict(for: physical), conflict.blocksBinding {
            if case .hard(_, let name) = conflict { return loc("settings.globalShortcut.takenByMacOSNamed \(name)") }
            return loc("settings.globalShortcut.takenByMacOS")
        }
        let otherKey = key == AppSettings.Keys.generalGlobalShortcutSearch.name
            ? AppSettings.Keys.generalGlobalShortcutOpenWindow.name : AppSettings.Keys.generalGlobalShortcutSearch.name
        if let other = globalShortcut(forKey: otherKey), other.keyCode == shortcut.keyCode, other.modifiers == shortcut.modifiers {
            let otherTitle = SettingsStrings.plainLabel(for: otherKey)
            return loc("settings.globalShortcut.usedByOther \(otherTitle)")
        }
        let isOwn = globalShortcut(forKey: key).map { $0.keyCode == shortcut.keyCode && $0.modifiers == shortcut.modifiers } ?? false
        if !isOwn, environment.hotKeys.isTakenByAnotherApp(shortcut) { return loc("settings.globalShortcut.takenByOtherApp") }
        return nil
    }

    // MARK: Navigation click sound (NAV-G030)

    /// The choices of "Sound:": Click, the system alert sounds, the chosen file, Other….
    public var navigationClickSoundChoices: [SettingsChoice] {
        let key = AppSettings.Keys.generalSoundsNavigationClickSound.name
        var choices = [SettingsChoice(value: .string(NavigationClickSound.settingDefault), title: SettingsStrings.valueTitle(key: key, value: "click"))]
        choices += systemSounds.map { SettingsChoice(value: .string($0), title: $0) }
        if let current = string(key), current.hasPrefix("/") {
            choices.append(SettingsChoice(value: .string(current), title: URL(fileURLWithPath: current).deletingPathExtension().lastPathComponent))
        }
        return choices
    }

    /// Chooses a click sound (plays it as a preview).
    public func chooseNavigationClickSound(_ value: String) {
        write(.string(value), forKey: AppSettings.Keys.generalSoundsNavigationClickSound.name)
        environment.system.playSound(value)
    }

    /// Other…: a sound file.
    public func chooseCustomNavigationClickSound() async {
        guard let url = await environment.panels.chooseSoundFile() else { return }
        chooseNavigationClickSound(url.path(percentEncoded: false))
    }

    /// The note shown while macOS plays no user interface sounds (the click stays silent then).
    public var userInterfaceSoundsNote: String? {
        guard !playsUserInterfaceSounds, bool(AppSettings.Keys.generalSoundsNavigationClick.name) else { return nil }
        return UISoundPlayer.uiSoundEffectsOffNote
    }

    // MARK: Language (MAC-G086)

    /// "Language: English (follows macOS)".
    public var languageDescription: String {
        let code = LocalizationOverride.effectiveLanguage ?? ExplorerDialogsUIResources.bundle.preferredLocalizations.first ?? "en"
        let locale = Locale(identifier: code)
        let name = locale.localizedString(forLanguageCode: code).map { $0.prefix(1).uppercased(with: locale) + $0.dropFirst() } ?? code
        return loc("settings.language.current \(name)")
    }

    // MARK: Protected operating system files (VIEW-110)

    /// Toggles "Hide protected operating system files"; showing them asks first (Windows).
    public func setHidesProtectedSystemFiles(_ hides: Bool) async {
        let key = AppSettings.Keys.viewHideProtectedSystemFiles.name
        if !hides {
            let content = AlertContent(message: loc("settings.protectedFiles.question"), informativeText: loc("settings.protectedFiles.detail"),
                                       style: .warning,
                                       buttons: [DialogButtonSpec(id: "show", title: loc("settings.protectedFiles.show"), role: .default),
                                                 DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel)])
            guard await environment.presentAlert(content).buttonID == "show" else {
                refresh()
                return
            }
        }
        setBool(hides, forKey: key)
    }
}
