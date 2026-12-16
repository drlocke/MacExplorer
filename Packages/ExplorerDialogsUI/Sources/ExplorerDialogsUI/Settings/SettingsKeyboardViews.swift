import AppKit
import ExplorerCore
import ExplorerModel
import SwiftUI

/// "Keyboard shortcuts:" Windows · Finder-compatible; switching asks first and lists the
/// changed bindings (CMD-000).
struct KeyboardPresetRow: View {
    let keyboard: KeyboardSettingsModel
    let row: SettingsRow

    var body: some View {
        let model = keyboard.settings
        let key = AppSettings.Keys.keyboardPreset.name
        let title = SettingsStrings.plainLabel(for: key)
        Picker(selection: Binding(
            get: { keyboard.preset.rawValue },
            set: { raw in
                guard let preset = KeyBindingPreset(rawValue: raw) else { return }
                Task { await keyboard.switchPreset(to: preset) }
            }
        )) {
            ForEach(KeyBindingPreset.allCases, id: \.self) { preset in
                Text(KeyboardSettingsModel.presetTitle(preset)).tag(preset.rawValue)
            }
        } label: {
            SettingsRowLabel(model: model, row: row, title: title)
        }
        .accessibilityLabel(title)
        .accessibilityIdentifier("setting.\(key)")
    }
}

/// The inline suggestion to avoid ⌃⌥ while VoiceOver runs (D-60, MENUS-G17).
struct VoiceOverSuggestionRow: View {
    let keyboard: KeyboardSettingsModel

    var body: some View {
        if keyboard.showsVoiceOverSuggestion {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: "voiceover").foregroundStyle(.secondary).accessibilityHidden(true)
                Text(loc("settings.keyboard.voiceOverSuggestion")).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(loc("settings.keyboard.turnOn")) { keyboard.acceptVoiceOverSuggestion() }
                    .accessibilityIdentifier("settings.keyboard.voiceOverTurnOn")
            }
        }
    }
}

/// The searchable shortcut editor (Appendix A §1.6, MENUS-G15, MENUS-G16): every command with
/// its shortcuts, the Windows chord and badges; the recorder assigns, Replace resolves conflicts;
/// Reset to Preset, Shortcut Diagnostics… and the list of bindings this keyboard cannot type.
struct ShortcutEditorView: View {
    @Bindable var keyboard: KeyboardSettingsModel
    @State private var isRecording = false
    @State private var addsShortcut = false

    var body: some View {
        let rows = keyboard.rows
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField(loc("settings.keyboard.search"), text: $keyboard.searchText, prompt: Text(loc("settings.keyboard.search")))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel(loc("settings.keyboard.search"))
                    .accessibilityIdentifier("settings.keyboard.search")
                Button(loc("settings.keyboard.diagnostics")) { keyboard.settings.environment.showShortcutDiagnostics?() }
                    .disabled(keyboard.settings.environment.showShortcutDiagnostics == nil)
                    .accessibilityIdentifier("settings.keyboard.diagnostics")
            }
            Table(rows, selection: selectionBinding) {
                TableColumn(loc("settings.keyboard.column.command")) { row in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.title)
                        if !row.badges.isEmpty {
                            Text(row.badges.joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(row.hasProblem ? Color.orange : Color.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                .width(min: 200, ideal: 300)
                TableColumn(loc("settings.keyboard.column.shortcut")) { row in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.shortcuts.joined(separator: ", ")).monospacedDigit()
                        if !row.canonical.isEmpty {
                            Text(row.canonical.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .width(min: 100, ideal: 140)
                TableColumn(loc("settings.keyboard.column.windows")) { row in
                    Text(row.windows).foregroundStyle(.secondary)
                }
                .width(min: 80, ideal: 110)
            }
            .frame(height: 280)
            .accessibilityIdentifier("settings.keyboard.table")
            .overlay {
                if rows.isEmpty { Text(loc("settings.keyboard.noMatches")).foregroundStyle(.secondary) }
            }
            editorButtons
            if let message = keyboard.recorderMessage {
                SettingsNote(text: message, symbolName: "exclamationmark.triangle.fill", isError: true)
            }
            unreachableList
            HStack {
                Button(loc("settings.keyboard.resetEllipsis")) { Task { await keyboard.resetToPreset() } }
                    .disabled(!keyboard.hasOverrides)
                    .accessibilityIdentifier("settings.keyboard.reset")
                Spacer()
                Button(loc("settings.keyboard.systemShortcuts")) { keyboard.settings.environment.system.open(.keyboard) }
            }
        }
        .onChange(of: keyboard.recordingCommand) { _, command in isRecording = command != nil }
    }

    private var selectionBinding: Binding<String?> {
        Binding(get: { keyboard.selectedCommand?.rawValue }, set: { keyboard.selectedCommand = $0.map { CommandID(rawValue: $0) } })
    }

    @ViewBuilder
    private var editorButtons: some View {
        let selected = keyboard.rows.first { $0.command == keyboard.selectedCommand }
        let isReadOnly = selected == nil || selected?.isAppShortcut == true
        HStack(spacing: 8) {
            Text(selected?.title ?? loc("settings.keyboard.noSelection"))
                .foregroundStyle(selected == nil ? .secondary : .primary)
                .lineLimit(1)
            Spacer()
            ShortcutRecorderField(
                title: selected?.shortcuts.first ?? loc("settings.keyboard.none"),
                placeholder: loc("settings.keyboard.typeShortcut"),
                accessibilityLabel: loc("settings.keyboard.changeShortcut"),
                isRecording: $isRecording,
                suggestion: keyboard.selectedCommand.flatMap(keyboard.suggestedRecording(for:)),
                suggestionTitle: keyboard.selectedCommand.flatMap(keyboard.suggestionTitle(for:)),
                announce: keyboard.settings.environment.announce,
                onRecord: { recorded in
                    guard let command = keyboard.selectedCommand else { return }
                    let adding = addsShortcut
                    addsShortcut = false
                    Task { await keyboard.record(recorded, for: command, adding: adding) }
                },
                onClear: {
                    guard let command = keyboard.selectedCommand else { return }
                    keyboard.removeShortcuts(of: command)
                }
            )
            .frame(width: 160, height: 24)
            .disabled(isReadOnly)
            .help(loc("settings.keyboard.recorderHelp"))
            .accessibilityIdentifier("settings.keyboard.recorder")
        }
        HStack(spacing: 8) {
            Spacer()
            Button(loc("settings.keyboard.addShortcut")) {
                addsShortcut = true
                isRecording = true
            }
            .disabled(isReadOnly)
            Button(loc("settings.keyboard.removeShortcut")) {
                if let command = keyboard.selectedCommand { keyboard.removeShortcuts(of: command) }
            }
            .disabled(isReadOnly || selected?.shortcuts.isEmpty ?? true)
            Button(loc("settings.keyboard.restoreShortcut")) {
                if let command = keyboard.selectedCommand { keyboard.restoreDefault(of: command) }
            }
            .disabled(!(selected?.isCustomized ?? false))
        }
        .controlSize(.small)
        if selected?.isAppShortcut == true {
            SettingsNote(text: loc("settings.keyboard.readOnlyAppShortcut"))
        }
    }

    @ViewBuilder
    private var unreachableList: some View {
        let unreachable = keyboard.unreachable
        if !unreachable.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(loc("settings.keyboard.unreachable")).font(.subheadline.weight(.semibold))
                ForEach(unreachable, id: \.command) { entry in
                    HStack {
                        Text(entry.title)
                        Text(entry.shortcut).foregroundStyle(.secondary)
                        Spacer()
                        Button(loc("settings.keyboard.chooseAnother")) {
                            keyboard.chooseAnotherShortcut(for: entry.command)
                        }
                    }
                }
            }
        }
    }
}
