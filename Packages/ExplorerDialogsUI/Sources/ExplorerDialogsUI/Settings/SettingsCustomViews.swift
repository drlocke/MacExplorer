import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerSearch
import ExplorerSystem
import SwiftUI

/// The dedicated control of a row (``SettingsCustomControl``).
struct SettingsCustomRow: View {
    let models: SettingsModels
    let row: SettingsRow
    let control: SettingsCustomControl

    private var model: SettingsModel { models.settings }

    var body: some View {
        switch control {
        case .startLocation: StartLocationRow(model: model, row: row)
        case .openAtLogin: OpenAtLoginRow(model: model, row: row)
        case .globalShortcut: GlobalShortcutRow(model: model, row: row)
        case .navigationClickSound: ClickSoundRow(model: model, row: row)
        case .language: LanguageRow(model: model)
        case .folderViews: FolderViewsRow(model: model)
        case .columnFillWeights: ColumnFillWeightsRow(model: model, row: row)
        case .defaultSearchScope: DefaultSearchScopeRow(model: model, row: row)
        case .webSearchURL: WebSearchURLRow(model: model, row: row)
        case .contentTypes: ContentTypesRow(model: model, row: row)
        case .indexTable: IndexTableRow(model: model)
        case .nameIndexLocations: BookmarkListRow(model: model, row: row)
        case .clearHistory: ClearHistoryRow(model: model)
        case .tags: TagRegistryRow(tags: models.tags)
        case .navigationSections: NavigationSectionsRow(model: model, row: row)
        case .homeSections: HomeSectionsRow(model: model, row: row)
        case .galleryCollection: GalleryCollectionRow(model: model, row: row)
        case .importFinderSidebar: ImportFinderSidebarRow(model: model)
        case .trashVolumes: TrashVolumesRow(model: model, row: row)
        case .cloudSpace: CloudSpaceRow(model: model, row: row)
        case .trashMaxSize: TrashMaxSizeRow(model: model, row: row)
        case .trashAutomaticRemoval: TrashAutomaticRemovalRow(model: model)
        case .newItemsButtons: NewItemsButtonsRow(model: model)
        case .hiddenContextMenuCommands: HiddenContextMenuCommandsRow(model: model, row: row)
        case .contextMenuPreview: ContextMenuPreviewRow(model: model)
        case .keyboardPreset: KeyboardPresetRow(keyboard: models.keyboard, row: row)
        case .voiceOverSuggestion: VoiceOverSuggestionRow(keyboard: models.keyboard)
        case .shortcutEditor: ShortcutEditorView(keyboard: models.keyboard)
        case .textSize: TextSizeRow(model: model, row: row)
        case .accessibilitySettingsButton: AccessibilitySettingsRow(model: model)
        case .application: ApplicationRow(model: model, row: row)
        case .editors: EditorsRow(model: model, row: row)
        case .defaultAppsButton: DefaultAppsRow(model: model)
        case .gitRepositories: GitRepositoriesRow(model: model, row: row)
        case .aiAvailability: AIAvailabilityRow(model: model)
        case .aiActions: AIActionsRow(model: model, row: row)
        case .quickActions: QuickActionsRow(model: model)
        case .defaultFileManager: DefaultFileManagerRow(model: model, row: row)
        case .driveLetters: DriveLettersRow(model: model, row: row)
        case .maintenance: MaintenanceRows(model: model)
        }
    }
}

// MARK: - View

/// The columns that fill the empty space of Details view (VIEW-025): each with its share, its
/// weight and −, and the Add Column menu.
struct ColumnFillWeightsRow: View {
    let model: SettingsModel
    let row: SettingsRow

    var body: some View {
        let entries = model.columnFillEntries
        VStack(alignment: .leading, spacing: 6) {
            SettingsRowLabel(model: model, row: row, title: SettingsStrings.plainLabel(for: AppSettings.Keys.viewDetailsFillWeights.name))
            ForEach(entries) { entry in
                HStack(spacing: 8) {
                    Text(entry.title).lineLimit(1)
                    Spacer()
                    Text(entry.share.formatted(.percent.precision(.fractionLength(0)).locale(LocalizationOverride.formattingLocale)))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Stepper(value: Binding(get: { entry.weight }, set: { model.setColumnFillWeight($0, for: entry.key) }),
                            in: AppSettings.detailsFillWeightRange) {
                        Text(verbatim: loc("settings.columnFill.weight") + " \(entry.weight)").monospacedDigit() // lint:allow the label, then its number
                    }
                    .fixedSize()
                    .accessibilityLabel(loc("settings.columnFill.weight") + " " + entry.title) // lint:allow VoiceOver label: the control, then its column
                    .accessibilityValue(Text(verbatim: "\(entry.weight)"))
                    .accessibilityIdentifier("settings.columnFill.weight.\(entry.key.rawValue)")
                    Button { model.setColumnFillWeight(nil, for: entry.key) } label: {
                        Image(systemName: "minus.circle").accessibilityLabel(loc("settings.columnFill.remove") + " " + entry.title) // lint:allow VoiceOver label: the action, then its column
                    }
                    .buttonStyle(.borderless)
                    .disabled(entries.count == 1)
                    .help(loc("settings.columnFill.remove"))
                    .accessibilityIdentifier("settings.columnFill.remove.\(entry.key.rawValue)")
                }
            }
            Menu(loc("settings.columnFill.add")) {
                let columns = model.addableFillColumns
                ForEach(columns.common, id: \.key) { column in
                    Button(column.title) { model.setColumnFillWeight(1, for: column.key) }
                }
                Divider()
                Menu(loc("settings.columnFill.more")) {
                    ForEach(columns.others, id: \.key) { column in
                        Button(column.title) { model.setColumnFillWeight(1, for: column.key) }
                    }
                }
            }
            .fixedSize()
            .accessibilityIdentifier("settings.columnFill.add")
        }
    }
}

// MARK: - General

/// "Open MacExplorer to:" with Other… and the chosen folder (NAV-120, TAB-035).
struct StartLocationRow: View {
    let model: SettingsModel
    let row: SettingsRow

    var body: some View {
        let key = AppSettings.Keys.generalStartLocation.name
        let title = SettingsStrings.plainLabel(for: key)
        let choices = model.startLocationChoices
        VStack(alignment: .leading, spacing: 6) {
            Picker(selection: Binding(
                get: { model.string(key) ?? AppSettings.StartLocation.home.rawValue },
                set: { raw in Task { await model.chooseStartLocation(raw) } }
            )) {
                ForEach(choices) { choice in Text(choice.title).tag(choice.id) }
            } label: {
                SettingsRowLabel(model: model, row: row, title: title)
            }
            .accessibilityLabel(title)
            .accessibilityIdentifier("setting.\(key)")
            if model.string(key) == AppSettings.StartLocation.custom.rawValue {
                HStack {
                    Image(systemName: "folder").foregroundStyle(.secondary).accessibilityHidden(true)
                    Text(model.startLocationFolderPath ?? "")
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(SettingsStrings.plainLabel(for: AppSettings.Keys.generalStartLocationFolder.name))
                        .accessibilityValue(model.startLocationFolderPath ?? "")
                    Spacer()
                    Button(loc("settings.startLocation.change")) { Task { await model.chooseStartLocationFolder() } }
                        .accessibilityIdentifier("settings.startLocation.change")
                }
            }
            if let note = model.startLocationFallbackNote {
                SettingsNote(text: note, symbolName: "exclamationmark.triangle.fill")
                    .accessibilityIdentifier("settings.startLocation.fallback")
            }
        }
    }
}

/// "Open MacExplorer at login" (`SMAppService`, D-09): the live state; the switch registers or
/// unregisters only on the user's click.
struct OpenAtLoginRow: View {
    let model: SettingsModel
    let row: SettingsRow

    var body: some View {
        let title = SettingsStrings.plainLabel(for: "general.openAtLogin")
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: Binding(get: { model.loginItem.isOn }, set: { value in Task { await model.setOpenAtLogin(value) } })) {
                SettingsRowLabel(model: model, row: row, title: title)
            }
            .toggleStyle(.switch)
            .disabled(model.busyRows.contains("general.openAtLogin") || model.loginItem == .unavailable)
            .accessibilityLabel(title)
            .accessibilityIdentifier("setting.general.openAtLogin")
            if let note = model.loginItemNote {
                HStack {
                    SettingsNote(text: note)
                    Spacer()
                    if model.loginItem == .requiresApproval {
                        Button(model.loginItemsButtonTitle) { model.environment.system.open(.loginItems) }
                            .accessibilityIdentifier("settings.openAtLogin.openLoginItems")
                    }
                }
            }
        }
    }
}

/// A global shortcut with its recorder (MENUS-G18): the current chord, Record, Turn Off and the
/// suggestion; refused chords say why.
struct GlobalShortcutRow: View {
    let model: SettingsModel
    let row: SettingsRow
    @State private var isRecording = false
    @State private var problem: String?

    var body: some View {
        let key = row.key ?? AppSettings.Keys.generalGlobalShortcutOpenWindow.name
        let title = SettingsStrings.plainLabel(for: key)
        let current = model.globalShortcut(forKey: key)
        LabeledContent {
            HStack(spacing: 8) {
                ShortcutRecorderField(
                    title: current.map(model.displayString(of:)) ?? loc("settings.globalShortcut.off"),
                    placeholder: loc("settings.keyboard.typeShortcut"),
                    accessibilityLabel: title,
                    isRecording: $isRecording,
                    announce: model.environment.announce,
                    onRecord: { recorded in record(recorded) },
                    onClear: { problem = nil; model.setGlobalShortcut(nil, forKey: key) }
                )
                .frame(width: 150, height: 24)
                .accessibilityIdentifier("setting.\(key)")
                if current != nil {
                    Button {
                        problem = nil
                        model.setGlobalShortcut(nil, forKey: key)
                    } label: {
                        Image(systemName: "xmark.circle.fill").accessibilityLabel(loc("settings.globalShortcut.clear"))
                    }
                    .buttonStyle(.borderless)
                    .help(loc("settings.globalShortcut.clear"))
                } else if let suggestion = model.suggestedGlobalShortcut(forKey: key) {
                    Button(loc("settings.globalShortcut.useSuggestion")) {
                        if case .refused(let message) = model.setGlobalShortcut(suggestion, forKey: key) { problem = message } else { problem = nil }
                    }
                    .help(loc("settings.globalShortcut.suggestion \(model.displayString(of: suggestion))"))
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                SettingsRowNotes(model: model, row: row)
                if let problem { SettingsNote(text: problem, symbolName: "exclamationmark.triangle.fill", isError: true) }
            }
        }
    }

    private func record(_ recorded: RecordedKey) {
        guard let key = row.key else { return }
        guard var shortcut = AppSettings.GlobalShortcut(recorded.chord) else {
            problem = loc("settings.globalShortcut.needsModifier")
            return
        }
        shortcut.keyCode = Int(recorded.physical.keyCode)
        switch model.setGlobalShortcut(shortcut, forKey: key) {
        case .stored: problem = nil
        case .refused(let message): problem = message
        }
    }
}

/// The navigation click sound with its preview (NAV-G030).
struct ClickSoundRow: View {
    let model: SettingsModel
    let row: SettingsRow

    private static let otherID = "__other__"

    var body: some View {
        let key = AppSettings.Keys.generalSoundsNavigationClickSound.name
        let title = SettingsStrings.plainLabel(for: key)
        let choices = model.navigationClickSoundChoices
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent {
                HStack {
                    Picker(title, selection: Binding(
                        get: { model.string(key) ?? NavigationClickSound.settingDefault },
                        set: { value in
                            if value == Self.otherID {
                                Task { await model.chooseCustomNavigationClickSound() }
                            } else {
                                model.chooseNavigationClickSound(value)
                            }
                        }
                    )) {
                        ForEach(choices) { choice in Text(choice.title).tag(choice.id) }
                        Divider()
                        Text(SettingsStrings.valueTitle(key: key, value: "other")).tag(Self.otherID)
                    }
                    .labelsHidden()
                    .fixedSize()
                    .accessibilityLabel(title)
                    .accessibilityIdentifier("setting.\(key)")
                    Button {
                        model.environment.system.playSound(model.string(key) ?? NavigationClickSound.settingDefault)
                    } label: {
                        Image(systemName: "play.fill").accessibilityLabel(loc("settings.sound.preview"))
                    }
                    .help(loc("settings.sound.preview"))
                }
            } label: {
                SettingsRowLabel(model: model, row: row, title: title)
            }
            if let note = model.userInterfaceSoundsNote {
                HStack {
                    SettingsNote(text: note)
                    Spacer()
                    Button(loc("settings.sound.openSoundSettings")) { model.environment.system.open(.sound) }
                }
            }
        }
    }
}

/// "Language: English (follows macOS)" with Change in System Settings… (MAC-G086).
struct LanguageRow: View {
    let model: SettingsModel

    var body: some View {
        LabeledContent {
            Button(loc("settings.language.change")) { model.environment.system.openLanguageSettings() }
                .accessibilityIdentifier("settings.language.change")
        } label: {
            Text(model.languageDescription)
        }
    }
}

// MARK: - View

/// Folder views (B.4.5, VIEW-074, VIEW-075): the explanation, the target folder and [Apply to
/// Folders] [Reset Folders].
struct FolderViewsRow: View {
    let model: SettingsModel

    var body: some View {
        let target = model.folderViewTarget
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                // Twice the body size, scaled with the dialogs' text size like the text next to it
                // (A11Y-G083: no literal size).
                Image(systemName: "folder.badge.gearshape")
                    .font(.system(size: DialogTextScaling.scaledSize(Typography.bodySize * 2, factor: model.textScaling?.factor ?? 1)))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(loc("settings.folderViews.explanation")).fixedSize(horizontal: false, vertical: true)
                    Text(target?.line ?? loc("settings.folderViews.noTarget"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Spacer()
                Button(loc("settings.folderViews.apply")) { Task { await model.applyToFolders() } }
                    .disabled(target == nil)
                    .accessibilityIdentifier("settings.folderViews.apply")
                Button(loc("settings.folderViews.reset")) { Task { await model.resetFolders() } }
                    .disabled(target == nil)
                    .accessibilityIdentifier("settings.folderViews.reset")
            }
        }
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Search

/// "When performing a search:" with [Use Finder's Setting] (SEARCH-G006).
struct DefaultSearchScopeRow: View {
    let model: SettingsModel
    let row: SettingsRow

    var body: some View {
        let key = AppSettings.Keys.searchDefaultScope.name
        VStack(alignment: .leading, spacing: 6) {
            SettingsPicker(model: model, row: row, key: key, style: .menu)
            if let help = model.defaultSearchScopeValueHelp {
                SettingsNote(text: help).accessibilityIdentifier("settings.search.defaultScope.valueHelp")
            }
            HStack {
                Spacer()
                Button(loc("settings.search.useFinderSetting")) { model.adoptFinderSearchScope() }
                    .disabled(!model.canAdoptFinderSearchScope)
                    .accessibilityIdentifier("settings.search.useFinderSetting")
            }
        }
    }
}

/// The Internet search URL template, validated on submit (SRCH-013).
struct WebSearchURLRow: View {
    let model: SettingsModel
    let row: SettingsRow
    @State private var text = ""
    @State private var isEditing = false

    var body: some View {
        let key = AppSettings.Keys.searchWebSearchURL.name
        let title = SettingsStrings.plainLabel(for: key)
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
            TextField(title, text: $text, onEditingChanged: { editing in
                isEditing = editing
                if !editing { model.setWebSearchURL(text) }
            })
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .onSubmit { model.setWebSearchURL(text) }
            .accessibilityLabel(title)
            .accessibilityIdentifier("setting.\(key)")
            SettingsRowNotes(model: model, row: row)
        }
        .onAppear { text = model.string(key) ?? "" }
        .onChange(of: model.revision) { _, _ in
            if !isEditing, model.inlineErrors[key] == nil { text = model.string(key) ?? "" }
        }
    }
}

/// "Search the contents of:" as a check list (SRCH-072).
struct ContentTypesRow: View {
    let model: SettingsModel
    let row: SettingsRow

    var body: some View {
        let key = AppSettings.Keys.searchContentTypes.name
        let columns = [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)]
        VStack(alignment: .leading, spacing: 6) {
            Text(SettingsStrings.plainLabel(for: key))
            LazyVGrid(columns: columns, alignment: .leading, spacing: 4) {
                ForEach(AppSettings.ContentExtractor.allCases, id: \.self) { extractor in
                    Toggle(SettingsStrings.valueTitle(key: key, value: extractor.rawValue), isOn: Binding(
                        get: { model.isContentTypeEnabled(extractor) },
                        set: { model.setContentType(extractor, enabled: $0) }
                    ))
                    .toggleStyle(.checkbox)
                    .accessibilityIdentifier("setting.\(key).\(extractor.rawValue)")
                }
            }
            SettingsRowNotes(model: model, row: row)
        }
    }
}

/// The volumes with their Spotlight status, [Spotlight Settings…] and [Rebuild Spotlight Index
/// for Volume…] (SRCH-100, SRCH-103).
struct IndexTableRow: View {
    let model: SettingsModel
    @State private var selection: SettingsIndexVolume.ID?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.indexVolumes.isEmpty {
                Text(loc("settings.index.noVolumes")).foregroundStyle(.secondary)
            } else {
                Table(model.indexVolumes, selection: $selection) {
                    TableColumn(loc("settings.index.volume")) { volume in
                        Label(volume.name, systemImage: volume.isLocal ? "internaldrive" : "server.rack")
                    }
                    TableColumn(loc("settings.index.status")) { volume in
                        Text(volume.status?.localizedTitle ?? loc("settings.index.reading"))
                            .foregroundStyle(.secondary)
                    }
                }
                .contextMenu(forSelectionType: SettingsIndexVolume.ID.self) { ids in
                    if let id = ids.first, let volume = model.indexVolumes.first(where: { $0.id == id }),
                       !model.turnOnIndexingState(for: volume).isHidden {
                        Button(model.turnOnIndexingTitle(for: volume)) { Task { await model.turnOnIndexing(for: volume) } }
                            .disabled(!model.turnOnIndexingState(for: volume).isEnabled)
                    }
                }
                .frame(height: min(CGFloat(model.indexVolumes.count) * 24 + 32, 160))
                .accessibilityIdentifier("settings.index.table")
                ForEach(model.indexVolumes.filter { model.inlineErrors["index.\($0.id)"] != nil }) { volume in
                    SettingsNote(text: model.inlineErrors["index.\(volume.id)"] ?? "", symbolName: "exclamationmark.triangle.fill", isError: true)
                }
            }
            if let hint = model.indexHint {
                SettingsNote(text: hint, symbolName: "hourglass").accessibilityIdentifier("settings.index.hint")
            }
            SettingsNote(text: model.indexExplanation).accessibilityIdentifier("settings.index.explanation")
            HStack {
                Button(loc("settings.index.spotlightSettings")) { model.environment.system.open(.spotlight) }
                Spacer()
                if let volume = selectedVolume, !model.turnOnIndexingState(for: volume).isHidden {
                    // SRCH-102: Turn On Indexing for This Volume… for a local volume without indexing.
                    Button(model.turnOnIndexingTitle(for: volume)) { Task { await model.turnOnIndexing(for: volume) } }
                        .disabled(!model.turnOnIndexingState(for: volume).isEnabled || model.busyRows.contains("index.\(volume.id)"))
                        .accessibilityIdentifier("settings.index.turnOn")
                }
                Button(loc("settings.index.rebuild")) {
                    guard let volume = model.indexVolumes.first(where: { $0.id == selection }) else { return }
                    Task { await model.rebuildIndex(of: volume) }
                }
                .disabled(!canRebuild)
                .accessibilityIdentifier("settings.index.rebuild")
            }
        }
    }

    private var canRebuild: Bool {
        guard let volume = selectedVolume else { return false }
        return volume.isLocal && !model.busyRows.contains("index.\(volume.id)")
    }

    private var selectedVolume: SettingsIndexVolume? { model.indexVolumes.first { $0.id == selection } }
}

/// The Git repositories list with the hint shown while git is not installed (DEV-127).
struct GitRepositoriesRow: View {
    let model: SettingsModel
    let row: SettingsRow

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let note = model.gitUnavailableNote {
                SettingsNote(text: note, symbolName: "exclamationmark.triangle.fill").accessibilityIdentifier("settings.git.unavailable")
            }
            BookmarkListRow(model: model, row: row)
        }
    }
}

/// A list of folders with + and − (`search.nameIndex.locations`, `integrations.git.repositories`).
/// Search ▸ Locations also lists the locations the name index added by itself with "Added
/// automatically"; − removes them from the index for good (SRCH-104).
struct BookmarkListRow: View {
    let model: SettingsModel
    let row: SettingsRow
    @State private var selection = Set<String>()

    var body: some View {
        let key = row.key ?? ""
        let entries = model.listEntries(forKey: key)
        VStack(alignment: .leading, spacing: 4) {
            Text(SettingsStrings.plainLabel(for: key))
            List(selection: $selection) {
                if entries.isEmpty {
                    Text(loc("settings.list.empty")).foregroundStyle(.secondary)
                }
                ForEach(entries) { entry in
                    HStack {
                        Label(entry.title, systemImage: entry.detail == nil ? "folder" : "folder.badge.gearshape")
                        if let detail = entry.detail {
                            Spacer()
                            Text(detail).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .tag(entry.id)
                }
            }
            .frame(height: 96)
            .listStyle(.bordered)
            .accessibilityLabel(SettingsStrings.plainLabel(for: key))
            .accessibilityIdentifier("setting.\(key)")
            HStack(spacing: 0) {
                Button { Task { await model.addFolders(toKey: key) } } label: {
                    Image(systemName: "plus").frame(width: 20, height: 16).accessibilityLabel(loc("settings.list.addHelp"))
                }
                .help(loc("settings.list.addHelp"))
                Button {
                    let removed = selection
                    selection = []
                    Task { await model.removeListEntries(removed, fromKey: key) }
                } label: {
                    Image(systemName: "minus").frame(width: 20, height: 16).accessibilityLabel(loc("settings.list.removeHelp"))
                }
                .help(loc("settings.list.removeHelp"))
                .disabled(selection.isEmpty)
                Spacer()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            SettingsRowNotes(model: model, row: row)
        }
    }
}

// MARK: - Privacy

/// [Clear MacExplorer History…] (B.1.4, D-10): the command asks for confirmation; ⌥-click
/// skips it.
struct ClearHistoryRow: View {
    let model: SettingsModel

    var body: some View {
        HStack {
            Spacer()
            Button(loc("settings.clearHistory.button")) {
                let optionHeld = NSEvent.modifierFlags.contains(.option)
                Task { await model.clearHistory(optionHeld: optionHeld) }
            }
            .disabled(!model.canPerform(.toolsClearHistory))
            .accessibilityIdentifier("settings.clearHistory")
        }
    }
}
