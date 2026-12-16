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
            ShortcutTable(keyboard: keyboard, rows: rows)
                .frame(height: 280)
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

/// The command table of the shortcut editor: an AppKit table, because the grouped Form turns off
/// scrolling in a SwiftUI `Table` it contains (also in a nested hosting view), which cut the list
/// off after the rows that fit. A nested `NSScrollView` scrolls before the Form does.
struct ShortcutTable: NSViewRepresentable {
    @Bindable var keyboard: KeyboardSettingsModel
    let rows: [ShortcutEditorRow]

    func makeCoordinator() -> ShortcutTableCoordinator { ShortcutTableCoordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let coordinator = context.coordinator
        let table = NSTableView()
        table.style = .inset
        table.usesAutomaticRowHeights = true
        table.allowsMultipleSelection = false
        table.allowsEmptySelection = true
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.setAccessibilityIdentifier("settings.keyboard.table")
        for column in ShortcutTableCoordinator.Column.allCases {
            let tableColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(column.rawValue))
            tableColumn.title = column.title
            tableColumn.minWidth = column.minWidth
            tableColumn.width = column.idealWidth
            table.addTableColumn(tableColumn)
        }
        table.dataSource = coordinator
        table.delegate = coordinator
        coordinator.table = table
        let scrollView = NSScrollView()
        scrollView.documentView = table
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onSelect = { command in keyboard.selectedCommand = command }
        coordinator.update(rows: rows, selected: keyboard.selectedCommand)
    }
}

/// Data source and delegate of ``ShortcutTable``.
@MainActor
final class ShortcutTableCoordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    enum Column: String, CaseIterable {
        case command, shortcut, windows

        var title: String {
            switch self {
            case .command: loc("settings.keyboard.column.command")
            case .shortcut: loc("settings.keyboard.column.shortcut")
            case .windows: loc("settings.keyboard.column.windows")
            }
        }
        var minWidth: CGFloat { switch self { case .command: 200; case .shortcut: 100; case .windows: 80 } }
        var idealWidth: CGFloat { switch self { case .command: 300; case .shortcut: 140; case .windows: 110 } }
    }

    weak var table: NSTableView?
    var onSelect: ((CommandID?) -> Void)?
    private(set) var rows: [ShortcutEditorRow] = []
    private var isUpdating = false

    func update(rows newRows: [ShortcutEditorRow], selected: CommandID?) {
        guard let table else { return }
        isUpdating = true
        defer { isUpdating = false }
        if newRows != rows {
            rows = newRows
            table.reloadData()
        }
        let index = selected.flatMap { command in rows.firstIndex { $0.command == command } }
        if let index {
            if table.selectedRow != index {
                table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
                table.scrollRowToVisible(index)
            }
        } else if table.selectedRow >= 0 {
            table.deselectAll(nil)
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard rows.indices.contains(row), let identifier = tableColumn?.identifier, let column = Column(rawValue: identifier.rawValue) else { return nil }
        let entry = rows[row]
        let cell = (tableView.makeView(withIdentifier: identifier, owner: nil) as? ShortcutTableCell) ?? ShortcutTableCell(identifier: identifier)
        switch column {
        case .command:
            cell.configure(primary: entry.title, secondary: entry.badges.joined(separator: " · "),
                           secondaryColor: entry.hasProblem ? .systemOrange : .secondaryLabelColor)
        case .shortcut:
            cell.configure(primary: entry.shortcuts.joined(separator: ", "), secondary: entry.canonical.joined(separator: ", "),
                           secondaryColor: .secondaryLabelColor, monospacedDigits: true)
        case .windows:
            cell.configure(primary: entry.windows, secondary: "", secondaryColor: .secondaryLabelColor, primaryColor: .secondaryLabelColor)
        }
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isUpdating, let table else { return }
        let row = table.selectedRow
        onSelect?(rows.indices.contains(row) ? rows[row].command : nil)
    }
}

/// A cell with a primary line and an optional caption line.
final class ShortcutTableCell: NSTableCellView {
    private let primary = NSTextField(labelWithString: "")
    private let secondary = NSTextField(labelWithString: "")

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        primary.lineBreakMode = .byTruncatingTail
        secondary.lineBreakMode = .byTruncatingTail
        secondary.font = .preferredFont(forTextStyle: .caption1)
        let stack = NSStackView(views: [primary, secondary])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 1
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -2),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 3),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3),
        ])
        textField = primary
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func configure(primary text: String, secondary caption: String, secondaryColor: NSColor, primaryColor: NSColor = .labelColor,
                   monospacedDigits: Bool = false) {
        primary.stringValue = text
        primary.textColor = primaryColor
        let size = NSFont.systemFontSize
        primary.font = monospacedDigits ? .monospacedDigitSystemFont(ofSize: size, weight: .regular) : .systemFont(ofSize: size)
        secondary.stringValue = caption
        secondary.textColor = secondaryColor
        secondary.isHidden = caption.isEmpty
        setAccessibilityLabel(caption.isEmpty ? text : "\(text), \(caption)")
    }
}
