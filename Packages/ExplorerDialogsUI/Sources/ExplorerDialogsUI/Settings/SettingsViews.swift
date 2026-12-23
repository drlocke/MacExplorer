import ExplorerCore
import ExplorerDesign
import ExplorerModel
import SwiftUI

/// The models one Settings tab needs.
@MainActor
struct SettingsModels {
    /// The settings.
    let settings: SettingsModel
    /// The Keyboard tab's editor.
    let keyboard: KeyboardSettingsModel
    /// The Navigation tab's tag registry editor.
    let tags: TagSettingsModel
}

/// One tab of the Settings window (Appendix B §B.1.1): a grouped form with the tab's sections in
/// Appendix B order and the tab's Restore Defaults button at the bottom leading edge.
struct SettingsTabView: View {
    let models: SettingsModels
    let tab: SettingsTab

    private var model: SettingsModel { models.settings }

    /// Scrolls to the marked row, or to the section without one.
    private func showHighlight(_ proxy: ScrollViewProxy) {
        guard let section = model.highlightedSection, section.hasPrefix(tab.rawValue + ".") else { return }
        if let row = model.highlightedRow {
            proxy.scrollTo(SettingsRowView.scrollID(row), anchor: .center)
        } else {
            proxy.scrollTo(section, anchor: .top)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                Form {
                    if let notice = model.newerVersionNotice, tab == .general {
                        Section {
                            Label(notice, systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.secondary)
                        }
                    }
                    ForEach(model.sections(for: tab)) { section in
                        SettingsSectionView(models: models, section: section)
                            .id(section.id)
                    }
                }
                .formStyle(.grouped)
                .onChange(of: [model.highlightedSection, model.highlightedRow]) { old, new in
                    // The mark of a row that fades must not scroll the form again.
                    guard new[0] != nil, old[0] != new[0] || new[1] != nil else { return }
                    withAnimation(model.reducesMotion ? nil : .default) { showHighlight(proxy) }
                }
                .onAppear { showHighlight(proxy) }
            }
            Divider()
            HStack {
                Button(loc("settings.restoreDefaults.buttonEllipsis")) {
                    Task { await model.requestRestoreDefaults(tab) }
                }
                .disabled(!model.canRestoreDefaults(tab))
                .help(loc("settings.restoreDefaults.help"))
                .accessibilityHint(loc("settings.restoreDefaults.help"))
                .accessibilityIdentifier("settings.restoreDefaults.\(tab.rawValue)")
                Spacer()
                // "?" opens the pane's help topic (MAC-G084).
                HelpLink { Task { await model.showHelp(for: tab) } }
                    .help(loc("dialog.help.hint"))
                    .accessibilityLabel(loc("dialog.help"))
                    .accessibilityHint(loc("dialog.help.hint"))
                    .accessibilityIdentifier("help.\(ContextHelp.anchor(for: tab))")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(width: SettingsWindowController.contentWidth)
        .font(.system(size: DialogTextScaling.scaledSize(Typography.bodySize, factor: model.textScaling?.factor ?? 1)))
    }
}

/// A section: the heading, the rows and the footnote.
struct SettingsSectionView: View {
    let models: SettingsModels
    let section: SettingsSection

    private var model: SettingsModel { models.settings }

    var body: some View {
        Section {
            if let subheading = section.subheadingKey {
                Text(locDynamic(subheading))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
            }
            ForEach(section.rows.filter(model.isVisible)) { row in
                SettingsRowView(models: models, row: row)
                    .id(SettingsRowView.scrollID(row.id))
            }
        } header: {
            if let title = section.title {
                Text(title)
                    .accessibilityAddTraits(.isHeader)
                    .foregroundStyle(model.highlightedSection == section.id ? Color.accentColor : Color.primary)
            }
        } footer: {
            if let footnote = section.footnoteKey {
                Text(locDynamic(footnote))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// One row: the generic controls for Booleans, enums and numbers, the dedicated controls of
/// ``SettingsCustomControl``, and the managed, Finder-mirrored, dependency and inline-error
/// notes under the control (§B.1.1: footnotes are the accessibility help).
struct SettingsRowView: View {
    let models: SettingsModels
    let row: SettingsRow

    private var model: SettingsModel { models.settings }

    /// The identity the form scrolls to.
    static func scrollID(_ row: String) -> String { "row." + row }

    var body: some View {
        control
            .background {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.accentColor.opacity(0.2))
                    .padding(.horizontal, -8)
                    .padding(.vertical, -6)
                    .opacity(model.highlightedRow == row.id ? 1 : 0)
                    .animation(model.reducesMotion ? nil : .easeInOut(duration: 0.3), value: model.highlightedRow)
            }
            .disabled(!model.isEnabled(row))
            .help(row.key.flatMap(SettingsStrings.help(for:)) ?? "")
            .accessibilityHint(accessibilityHelp)
    }

    private var accessibilityHelp: String {
        [row.key.flatMap(model.footnote(for:)), row.key.flatMap(SettingsStrings.help(for:)), model.dependencyNote(for: row)]
            .compactMap { $0 }.joined(separator: " ")
    }

    @ViewBuilder
    private var control: some View {
        switch row.control {
        case .toggle:
            if let key = row.key { SettingsToggle(model: model, row: row, key: key, inverted: false) }
        case .invertedToggle:
            if let key = row.key { SettingsToggle(model: model, row: row, key: key, inverted: true) }
        case .popUp:
            if let key = row.key { SettingsPicker(model: model, row: row, key: key, style: .menu) }
        case .radio:
            if let key = row.key { SettingsPicker(model: model, row: row, key: key, style: .radio) }
        case .number(let step):
            if let key = row.key { SettingsNumberField(model: model, row: row, key: key, step: step) }
        case .custom(let custom):
            SettingsCustomRow(models: models, row: row, control: custom)
        }
    }
}

/// The visible label of a row plus its notes: the label, then the key's help, the managed or
/// Finder-mirrored footnote, the dependency note and an inline error (System Settings style
/// title and subtitle).
struct SettingsRowLabel: View {
    let model: SettingsModel
    let row: SettingsRow
    let title: String
    var showsHelp = true

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            SettingsRowNotes(model: model, row: row, showsHelp: showsHelp)
        }
    }
}

/// The notes under a row's label.
struct SettingsRowNotes: View {
    let model: SettingsModel
    let row: SettingsRow
    var showsHelp = true

    var body: some View {
        if showsHelp, let key = row.key, let help = SettingsStrings.help(for: key) {
            SettingsNote(text: help)
        }
        if let key = row.key, let footnote = model.footnote(for: key) {
            SettingsNote(text: footnote, symbolName: "lock.fill")
        }
        if let note = model.dependencyNote(for: row) {
            SettingsNote(text: note)
        }
        if let error = model.inlineErrors[row.id] {
            SettingsNote(text: error, symbolName: "exclamationmark.triangle.fill", isError: true)
        }
    }
}

/// A small secondary note (footnote, managed state, error).
struct SettingsNote: View {
    let text: String
    var symbolName: String?
    var isError = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if let symbolName {
                Image(systemName: symbolName)
                    .imageScale(.small)
                    .foregroundStyle(isError ? Color.red : Color.secondary)
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(.footnote)
                .foregroundStyle(isError ? Color.red : Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Generic controls

/// A switch for a Boolean key (inverted for "Hide extensions for known file types").
struct SettingsToggle: View {
    let model: SettingsModel
    let row: SettingsRow
    let key: String
    let inverted: Bool

    var body: some View {
        let title = SettingsStrings.plainLabel(for: key)
        Toggle(isOn: Binding(
            get: { inverted ? !model.bool(key) : model.bool(key) },
            set: { value in model.setToggle(inverted ? !value : value, forKey: key) }
        )) {
            SettingsRowLabel(model: model, row: row, title: title)
        }
        .toggleStyle(.switch)
        .accessibilityLabel(title)
        .accessibilityIdentifier("setting.\(key)")
    }
}

/// A pop-up button or radio group for an enum key (or a Boolean shown as two choices).
struct SettingsPicker: View {
    enum Style {
        case menu
        case radio
    }

    let model: SettingsModel
    let row: SettingsRow
    let key: String
    let style: Style

    private var choices: [SettingsChoice] {
        if AppSettings.descriptor(forKey: key)?.valueType == .bool { return model.booleanChoices(for: key) }
        return model.choices(for: key)
    }

    private var selection: Binding<String> {
        Binding(
            get: {
                let value = model.value(forKey: key)
                return choices.first { $0.value == value }?.id ?? ""
            },
            set: { id in
                guard let choice = choices.first(where: { $0.id == id }) else { return }
                model.write(choice.value, forKey: key)
            }
        )
    }

    var body: some View {
        let title = SettingsStrings.plainLabel(for: key)
        switch style {
        case .menu:
            Picker(selection: selection) {
                ForEach(choices) { choice in Text(choice.title).tag(choice.id) }
            } label: {
                SettingsRowLabel(model: model, row: row, title: title)
            }
            .pickerStyle(.menu)
            .accessibilityLabel(title)
            .accessibilityIdentifier("setting.\(key)")
        case .radio:
            if SettingsLayout.section(containing: key)?.title == title {
                // The label would repeat the section heading ("Browse folders"): only the notes,
                // under the choices like every other row's notes.
                VStack(alignment: .leading, spacing: 6) {
                    Picker(title, selection: selection) {
                        ForEach(choices) { choice in Text(choice.title).tag(choice.id) }
                    }
                    .pickerStyle(.radioGroup)
                    .labelsHidden()
                    .accessibilityLabel(title)
                    .accessibilityIdentifier("setting.\(key)")
                    SettingsRowNotes(model: model, row: row)
                }
            } else {
                Picker(selection: selection) {
                    ForEach(choices) { choice in Text(choice.title).tag(choice.id) }
                } label: {
                    SettingsRowLabel(model: model, row: row, title: title)
                }
                .pickerStyle(.radioGroup)
                .accessibilityLabel(title)
                .accessibilityIdentifier("setting.\(key)")
            }
        }
    }
}

/// A number field with a stepper and the key's unit; values are clamped to the key's range.
struct SettingsNumberField: View {
    let model: SettingsModel
    let row: SettingsRow
    let key: String
    let step: Double

    var body: some View {
        let title = SettingsStrings.plainLabel(for: key)
        let range = model.numberRange(forKey: key)
        let binding = Binding<Double>(
            get: { model.number(key) ?? range.lowerBound },
            set: { model.setNumber($0, forKey: key) }
        )
        LabeledContent {
            HStack(spacing: 6) {
                TextField(title, value: binding, format: .number.precision(.fractionLength(model.isIntegerKey(key) ? 0 : 1)))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 72)
                    .accessibilityLabel(title)
                    .accessibilityIdentifier("setting.\(key)")
                Stepper(title, value: binding, in: range, step: step)
                    .labelsHidden()
                    .accessibilityLabel(title)
                if let unit = model.unitTitle(forKey: key) {
                    Text(unit).foregroundStyle(.secondary)
                }
            }
        } label: {
            SettingsRowLabel(model: model, row: row, title: title)
        }
    }
}

/// A trailing push button inside a row (Change…, Open Finder Settings …).
struct SettingsButtonRow: View {
    let title: String
    var detail: String?
    let buttonTitle: String
    var identifier: String
    let action: () -> Void

    var body: some View {
        LabeledContent {
            Button(buttonTitle, action: action)
                .accessibilityIdentifier(identifier)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail { SettingsNote(text: detail) }
            }
        }
    }
}
