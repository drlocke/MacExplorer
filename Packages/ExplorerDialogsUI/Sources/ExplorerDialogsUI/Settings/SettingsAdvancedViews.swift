import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerStores
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Accessibility (A11Y-G080, A11Y-G140)

/// "Text size:" Follow system or a custom size from 85 % to 225 % (D-66 steps).
struct TextSizeRow: View {
    let model: SettingsModel
    let row: SettingsRow

    var body: some View {
        let key = AppSettings.Keys.accessibilityTextSize.name
        let title = SettingsStrings.plainLabel(for: key)
        let custom = model.customTextSize
        VStack(alignment: .leading, spacing: 6) {
            Picker(selection: Binding(
                get: { custom == nil ? "followSystem" : "custom" },
                set: { model.setCustomTextSize($0 == "custom" ? (custom ?? 1.0) : nil) }
            )) {
                Text(SettingsStrings.valueTitle(key: key, value: "followSystem")).tag("followSystem")
                Text(SettingsStrings.valueTitle(key: key, value: "custom")).tag("custom")
            } label: {
                SettingsRowLabel(model: model, row: row, title: title)
            }
            .accessibilityLabel(title)
            .accessibilityIdentifier("setting.\(key)")
            if let custom {
                let steps = SettingsModel.textSizeSteps
                let index = steps.firstIndex(of: custom) ?? 1
                HStack {
                    Text(verbatim: "A").font(.caption).accessibilityHidden(true)
                    Slider(value: Binding(
                        get: { Double(index) },
                        set: { model.setCustomTextSize(steps[min(max(Int($0.rounded()), 0), steps.count - 1)]) }
                    ), in: 0...Double(steps.count - 1), step: 1)
                    .accessibilityLabel(title)
                    .accessibilityValue(model.customTextSizeText ?? "")
                    .accessibilityIdentifier("setting.\(key).slider")
                    Text(verbatim: "A").font(.title2).accessibilityHidden(true)
                    Text(loc("settings.textSize.value \(model.customTextSizeText ?? "")"))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .frame(minWidth: 110, alignment: .trailing)
                }
            }
            TextSizePreview(model: model)
        }
    }
}

/// The live preview of the text size (A11Y-G081): an example item at the chosen size,
/// "Quarterly Report.pdf — PDF document — 2.10 MB".
struct TextSizePreview: View {
    let model: SettingsModel

    var body: some View {
        let factor = model.previewTextScale
        let parts = model.textSizePreviewParts
        HStack(spacing: 8) {
            Image(systemName: "doc.richtext")
                .font(.system(size: (16 * factor).rounded()))
                .foregroundStyle(.secondary)
            Text(parts.name)
                .font(.system(size: DialogTextScaling.scaledSize(Typography.bodySize, factor: factor)))
            Text(verbatim: "— \(parts.kind) — \(parts.size)")
                .font(.system(size: DialogTextScaling.scaledSize(Typography.secondarySize, factor: factor)))
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .controlBackgroundColor)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.textSizePreviewLabel)
        .accessibilityIdentifier("settings.textSize.preview")
    }
}

/// [Open System Accessibility Settings…].
struct AccessibilitySettingsRow: View {
    let model: SettingsModel

    var body: some View {
        HStack {
            Spacer()
            Button(loc("settings.accessibility.openSystemSettings")) { model.environment.system.open(.accessibility) }
                .accessibilityIdentifier("settings.accessibility.openSystemSettings")
        }
    }
}

// MARK: - Integrations (DEV-128, DEV-150, DEV-123, DEV-137, CMD-195, D-56)

/// An application chooser (`integrations.terminalApp`, `.diffTool`, `.securityScannerApp`):
/// the installed well-known apps, the current one, None where allowed and Other….
struct ApplicationRow: View {
    let model: SettingsModel
    let row: SettingsRow
    @State private var choices: [ApplicationChoice] = []

    private static let noneID = "__none__"
    private static let otherID = "__other__"

    var body: some View {
        let key = row.key ?? ""
        let title = SettingsStrings.plainLabel(for: key)
        Picker(selection: Binding(
            get: { model.string(key) ?? Self.noneID },
            set: { value in
                switch value {
                case Self.otherID: Task { await model.chooseOtherApplication(forKey: key); await reload() }
                case Self.noneID: model.setApplication(nil, forKey: key)
                default: model.setApplication(value, forKey: key)
                }
            }
        )) {
            if SettingsModel.applicationKeyAllowsNone(key) {
                Text(loc("settings.application.none")).tag(Self.noneID)
            }
            ForEach(choices) { choice in
                Text(choice.url == nil ? loc("settings.application.notInstalled \(choice.name)") : choice.name).tag(choice.bundleIdentifier)
            }
            Divider()
            Text(loc("settings.application.other")).tag(Self.otherID)
        } label: {
            SettingsRowLabel(model: model, row: row, title: title)
        }
        .accessibilityLabel(title)
        .accessibilityIdentifier("setting.\(key)")
        .task(id: model.string(key)) { await reload() }
    }

    private func reload() async {
        choices = await model.applicationChoices(forKey: row.key ?? "")
    }
}

/// "Edit with:" per type (DEV-150).
struct EditorsRow: View {
    let model: SettingsModel
    let row: SettingsRow

    var body: some View {
        let key = AppSettings.Keys.integrationsEditors.name
        VStack(alignment: .leading, spacing: 6) {
            Text(SettingsStrings.plainLabel(for: key))
            ForEach(model.editorTypes, id: \.self) { type in
                EditorTypeRow(model: model, type: type)
            }
            SettingsRowNotes(model: model, row: row)
        }
    }
}

/// The editor of one type.
struct EditorTypeRow: View {
    let model: SettingsModel
    let type: String
    @State private var choices: [ApplicationChoice] = []

    private static let otherID = "__other__"

    var body: some View {
        let title = SettingsModel.typeTitle(type)
        Picker(title, selection: Binding(
            get: { model.editor(forType: type) ?? "" },
            set: { value in
                if value == Self.otherID {
                    Task { await model.chooseOtherEditor(forType: type); await reload() }
                } else if !value.isEmpty {
                    model.setEditor(value, forType: type)
                }
            }
        )) {
            if model.editor(forType: type) == nil { Text(loc("settings.application.none")).tag("") }
            ForEach(choices) { choice in Text(choice.name).tag(choice.bundleIdentifier) }
            Divider()
            Text(loc("settings.application.other")).tag(Self.otherID)
        }
        .padding(.leading, 16)
        .accessibilityIdentifier("setting.integrations.editors.\(type)")
        .task(id: model.editor(forType: type)) { await reload() }
    }

    private func reload() async {
        choices = await model.editorChoices(forType: type)
    }
}

/// [Default Apps…] (`tools.defaultApps`, D-56, DEV-188).
struct DefaultAppsRow: View {
    let model: SettingsModel

    var body: some View {
        SettingsButtonRow(title: loc("settings.defaultApps.help"), buttonTitle: loc("settings.defaultApps"), identifier: "settings.defaultApps") {
            if let show = model.environment.showDefaultApps {
                show()
            } else {
                Task { await model.perform(.toolsDefaultApps) }
            }
        }
        .disabled(model.environment.showDefaultApps == nil && !model.canPerform(.toolsDefaultApps))
    }
}

/// The DEV-137 explanation while Apple Intelligence is unavailable.
struct AIAvailabilityRow: View {
    let model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(model.appleIntelligenceExplanation, id: \.self) { line in
                Text(line).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button(loc("settings.ai.openSettings")) { model.environment.system.open(.appleIntelligence) }
            }
        }
    }
}

/// The AI actions check list (the inverse of `integrations.ai.disabledActions`).
struct AIActionsRow: View {
    let model: SettingsModel
    let row: SettingsRow

    var body: some View {
        let key = AppSettings.Keys.integrationsAiDisabledActions.name
        VStack(alignment: .leading, spacing: 4) {
            Text(SettingsStrings.plainLabel(for: key))
            ForEach(AppSettings.AIActionID.allCases, id: \.self) { action in
                let note = model.aiActionUnavailableNote(action)
                Toggle(SettingsStrings.valueTitle(key: key, value: action.rawValue), isOn: Binding(
                    get: { model.isAIActionEnabled(action) },
                    set: { model.setAIAction(action, enabled: $0) }
                ))
                .toggleStyle(.checkbox)
                // Summarize and Ask About This File wait for Apple Intelligence (DEV-137); the
                // Vision actions stay available.
                .disabled(note != nil)
                .help(note ?? "")
                .accessibilityHint(note ?? "")
                .accessibilityIdentifier("setting.\(key).\(action.rawValue)")
            }
            SettingsRowNotes(model: model, row: row)
        }
        .disabled(!model.bool(AppSettings.Keys.integrationsAiEnabled.name))
    }
}

/// The custom actions with their switches and [Edit Custom Actions…] (CMD-195).
struct QuickActionsRow: View {
    let model: SettingsModel

    var body: some View {
        let actions = model.customActions
        VStack(alignment: .leading, spacing: 6) {
            if actions.isEmpty {
                Text(loc("settings.quickActions.empty")).foregroundStyle(.secondary)
            }
            ForEach(actions) { action in
                HStack {
                    Image(systemName: action.symbolName).frame(width: 18).accessibilityHidden(true)
                    Toggle(action.name, isOn: Binding(get: { action.isEnabled }, set: { model.setCustomAction(action.id, enabled: $0) }))
                        .toggleStyle(.checkbox)
                        .disabled(!action.isApproved)
                    if !action.isApproved {
                        Text(loc("settings.quickActions.awaitingApproval")).font(.caption).foregroundStyle(.orange)
                    }
                    Spacer()
                }
            }
            HStack {
                Spacer()
                Button(loc("settings.quickActions.editCustomActions")) { Task { await model.perform(.toolsEditCustomActions) } }
                    .disabled(!model.canPerform(.toolsEditCustomActions))
            }
        }
    }
}

// MARK: - Advanced (§7, DEV-192, NAV-053, MAC-G072 … MAC-G076, VIEW-075, VIEWS-G282)

/// The default file manager: the live state with [Make Default] / [Restore Finder]; nothing
/// changes without the click (§7).
struct DefaultFileManagerRow: View {
    let model: SettingsModel
    let row: SettingsRow

    var body: some View {
        let busy = model.busyRows.contains("advanced.defaultFileManager")
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: model.defaultFileManager?.isDefault == true ? "checkmark.circle.fill" : "circle.dashed")
                    .foregroundStyle(model.defaultFileManager?.isDefault == true ? Color.green : Color.secondary)
                    .font(.title3)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(SettingsStrings.plainLabel(for: "advanced.defaultFileManager"))
                    Text(model.defaultFileManagerStateLine).font(.footnote).foregroundStyle(.secondary)
                        .accessibilityIdentifier("settings.defaultFileManager.state")
                    if let note = model.makeDefaultUnavailableNote {
                        Label(note, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("settings.defaultFileManager.unavailable")
                    }
                    SettingsRowNotes(model: model, row: row)
                }
                Spacer()
                if busy { ProgressView().controlSize(.small) }
            }
            .accessibilityElement(children: .combine)
            HStack {
                Spacer()
                Button(loc("setting.advanced.defaultFileManager.restoreFinder")) { Task { await model.changeDefaultFileManager(makeDefault: false) } }
                    .disabled(!model.canRestoreFinder || busy)
                    .accessibilityIdentifier("settings.defaultFileManager.restoreFinder")
                Button(loc("setting.advanced.defaultFileManager.makeDefault")) { Task { await model.changeDefaultFileManager(makeDefault: true) } }
                    .disabled(!model.canMakeDefaultFileManager || busy)
                    .help(model.makeDefaultUnavailableNote ?? "")
                    .accessibilityIdentifier("settings.defaultFileManager.makeDefault")
            }
        }
    }
}

/// The drive letter table (NAV-053): letter → volume, + and −.
struct DriveLettersRow: View {
    let model: SettingsModel
    let row: SettingsRow

    var body: some View {
        let key = AppSettings.Keys.advancedDriveLetters.name
        let volumes = model.driveLetterVolumes
        VStack(alignment: .leading, spacing: 6) {
            Text(SettingsStrings.plainLabel(for: key))
            ForEach(model.driveLetters, id: \.letter) { entry in
                HStack {
                    Text(verbatim: entry.letter + ":").monospaced().frame(width: 28, alignment: .leading)
                    Picker(loc("settings.driveLetters.volume"), selection: Binding(
                        get: { entry.volume },
                        set: { model.setDriveLetter(entry.letter, volume: $0) }
                    )) {
                        ForEach(volumes) { choice in Text(choice.title).tag(choice.id) }
                        if !volumes.contains(where: { $0.id == entry.volume }) { Text(entry.volume).tag(entry.volume) }
                    }
                    .labelsHidden()
                    .accessibilityLabel(loc("settings.driveLetters.volume") + " " + entry.letter) // lint:allow VoiceOver label: the picker label, then its drive letter
                    Button { model.setDriveLetter(entry.letter, volume: nil) } label: {
                        Image(systemName: "minus.circle").accessibilityLabel(loc("settings.driveLetters.remove"))
                    }
                    .buttonStyle(.borderless)
                    .help(loc("settings.driveLetters.remove"))
                }
            }
            Menu(loc("settings.driveLetters.add")) {
                ForEach(model.freeDriveLetters, id: \.self) { letter in
                    Button(letter + ":") { model.setDriveLetter(letter, volume: volumes.first?.id ?? AppSettings.startupVolumeToken) }
                }
            }
            .fixedSize()
            .disabled(model.freeDriveLetters.isEmpty)
            SettingsRowNotes(model: model, row: row)
        }
    }
}

/// Maintenance: thumbnail cache, Reset All Folders…, Export/Import Settings…, Reset All
/// Settings…, Collect Diagnostics…, Uninstall MacExplorer….
struct MaintenanceRows: View {
    let model: SettingsModel
    @State private var sheet: MaintenanceSheet?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let line = model.thumbnailCacheLine {
                SettingsButtonRow(title: line, buttonTitle: loc("settings.maintenance.clearThumbnails"), identifier: "settings.maintenance.clearThumbnails") {
                    Task { await model.clearThumbnailCache() }
                }
            }
            SettingsButtonRow(title: loc("settings.maintenance.resetAllFolders.help"), buttonTitle: loc("settings.maintenance.resetAllFolders"),
                              identifier: "settings.maintenance.resetAllFolders") {
                Task { await model.perform(.viewResetAllFolders) }
            }
            .disabled(!model.canPerform(.viewResetAllFolders))
            LabeledContent {
                HStack {
                    Button(loc("settings.maintenance.export")) { sheet = .export }
                        .accessibilityIdentifier("settings.maintenance.export")
                    Button(loc("settings.maintenance.import")) { Task { await beginImport() } }
                        .accessibilityIdentifier("settings.maintenance.import")
                }
            } label: {
                Text(loc("settings.maintenance.transfer.help"))
            }
            SettingsButtonRow(title: loc("settings.maintenance.resetAll.help"), buttonTitle: loc("settings.maintenance.resetAll"),
                              identifier: "settings.maintenance.resetAll") {
                sheet = .resetAll
            }
            SettingsButtonRow(title: loc("settings.maintenance.collectDiagnostics.help"), buttonTitle: loc("settings.maintenance.collectDiagnostics"),
                              identifier: "settings.maintenance.collectDiagnostics") {
                Task { await model.perform(.helpCollectDiagnostics) }
            }
            .disabled(!model.canPerform(.helpCollectDiagnostics))
            SettingsButtonRow(title: loc("settings.maintenance.uninstall.help"), buttonTitle: loc("settings.maintenance.uninstall"),
                              identifier: "settings.maintenance.uninstall") {
                Task { await model.perform(.helpUninstall) }
            }
            .disabled(!model.canPerform(.helpUninstall))
            if let message = model.inlineErrors[SettingsModel.maintenanceRow] {
                SettingsNote(text: message, symbolName: "exclamationmark.triangle.fill", isError: true)
            }
            if let message = model.maintenanceMessage {
                SettingsNote(text: message, symbolName: "checkmark.circle.fill")
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .export: ExportSettingsSheet(model: model) { self.sheet = nil }
            case .resetAll: ResetAllSettingsSheet(model: model) { self.sheet = nil }
            case .importPreview(let preview): ImportSettingsSheet(model: model, preview: preview) { self.sheet = nil }
            }
        }
    }

    private func beginImport() async {
        guard let preview = await model.prepareImport() else { return }
        sheet = .importPreview(preview)
    }
}

/// The sheets of the Maintenance section.
enum MaintenanceSheet: Identifiable {
    case export
    case resetAll
    case importPreview(SettingsImportPreview)

    var id: String {
        switch self {
        case .export: "export"
        case .resetAll: "resetAll"
        case .importPreview(let preview): "import.\(preview.url.dialogPath)"
        }
    }
}

/// Export Settings…: the section check boxes, then the save panel (MAC-G075).
struct ExportSettingsSheet: View {
    let model: SettingsModel
    let dismiss: () -> Void
    @State private var sections = Set(SettingsTransfer.Section.allCases)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(loc("settings.export.title")).font(.headline)
            Text(loc("settings.export.message")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(SettingsTransfer.Section.allCases, id: \.self) { section in
                Toggle(section.title, isOn: Binding(
                    get: { sections.contains(section) },
                    set: { if $0 { sections.insert(section) } else { sections.remove(section) } }
                ))
                .toggleStyle(.checkbox)
            }
            HStack {
                Spacer()
                Button(loc("dialog.cancel"), role: .cancel, action: dismiss).keyboardShortcut(.cancelAction)
                Button(loc("settings.export.button")) {
                    let chosen = sections
                    dismiss()
                    Task { await model.exportSettings(sections: chosen) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(sections.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}

/// Import Settings…: the preview of the file's sections with counts, Merge or Replace.
struct ImportSettingsSheet: View {
    let model: SettingsModel
    let preview: SettingsImportPreview
    let dismiss: () -> Void
    @State private var sections: Set<SettingsTransfer.Section> = []
    @State private var mode: SettingsTransfer.ImportMode = .merge

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(loc("settings.import.title")).font(.headline)
            Text(preview.summary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if preview.preview.isFromNewerVersion {
                SettingsNote(text: loc("settings.import.newerVersion"), symbolName: "exclamationmark.triangle.fill")
            }
            ForEach(preview.preview.sections, id: \.self) { section in
                Toggle(SettingsTransfer.previewLine(for: section, count: preview.preview.counts[section] ?? 0), isOn: Binding(
                    get: { sections.contains(section) },
                    set: { if $0 { sections.insert(section) } else { sections.remove(section) } }
                ))
                .toggleStyle(.checkbox)
            }
            Picker(loc("settings.import.mode"), selection: $mode) {
                Text(loc("settings.import.merge")).tag(SettingsTransfer.ImportMode.merge)
                Text(loc("settings.import.replace")).tag(SettingsTransfer.ImportMode.replace)
            }
            .pickerStyle(.radioGroup)
            HStack {
                Spacer()
                Button(loc("dialog.cancel"), role: .cancel, action: dismiss).keyboardShortcut(.cancelAction)
                Button(loc("settings.import.button")) {
                    let chosen = sections
                    let chosenMode = mode
                    dismiss()
                    Task { await model.importSettings(preview, sections: chosen, mode: chosenMode) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(sections.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear { sections = Set(preview.preview.sections) }
    }
}

/// Reset All Settings… (MAC-G074): the check boxes of the sheet, [Reset and Relaunch]
/// (destructive) and [Cancel] (default, D-10).
struct ResetAllSettingsSheet: View {
    let model: SettingsModel
    let dismiss: () -> Void
    @State private var choices = SettingsResetChoices()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(loc("settings.resetAll.title"), systemImage: "exclamationmark.triangle")
                .font(.headline)
            Text(loc("settings.resetAll.message")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Toggle(loc("settings.resetAll.settings"), isOn: $choices.settingsAndShortcuts).toggleStyle(.checkbox)
            Toggle(loc("settings.resetAll.folderViews"), isOn: $choices.folderViews).toggleStyle(.checkbox)
            Toggle(loc("settings.resetAll.pins"), isOn: $choices.pinsAndFavorites).toggleStyle(.checkbox)
            Toggle(loc("settings.resetAll.tags"), isOn: $choices.tagRegistry).toggleStyle(.checkbox)
            Toggle(loc("settings.resetAll.customActions"), isOn: $choices.customActions).toggleStyle(.checkbox)
            Toggle(loc("settings.resetAll.restoreFinder"), isOn: $choices.restoresFinder).toggleStyle(.checkbox)
            HStack {
                Spacer()
                Button(loc("settings.resetAll.button"), role: .destructive) {
                    let selection = choices
                    dismiss()
                    Task { await model.resetAllSettings(selection) }
                }
                .disabled(!choices.hasSelection)
                .accessibilityIdentifier("settings.resetAll.confirm")
                Button(loc("dialog.cancel"), action: dismiss)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}
