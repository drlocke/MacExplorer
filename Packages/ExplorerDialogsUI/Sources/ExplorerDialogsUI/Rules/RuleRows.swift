import ExplorerCore
import ExplorerModel
import SwiftUI

/// "and [all of these are true]:" with the conditions; groups are nested boxes (RULE-004).
struct RuleGroupView: View {
    let model: RulesWindowModel
    let group: RuleConditionGroup
    let depth: Int

    /// Groups in groups in groups are as deep as anybody can read.
    static let maximumDepth = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if group.nodes.isEmpty {
                RuleFlow {
                    RuleWord(loc("rules.word.everyItem"))
                    addButton
                }
            } else {
                RuleFlow {
                    if depth == 0 { RuleWord(loc("rules.word.and")) }
                    RulePicker(loc("rules.editor.mode"), value: group.mode, values: RuleConditionGroup.Mode.allCases, title: \.title) { mode in
                        update { $0.mode = mode }
                    }
                    if depth > 0 {
                        Button(loc("rules.group.remove")) { model.edit { $0.conditions.updateNode(group.id) { _ in nil } } }.controlSize(.small)
                    }
                }
                ForEach(group.nodes) { node in
                    switch node {
                    case .condition(let condition): RuleConditionRow(model: model, condition: condition, allowsGroup: depth < Self.maximumDepth - 1)
                    case .group(let group): AnyView(RuleGroupView(model: model, group: group, depth: depth + 1))
                    }
                }
            }
        }
        .padding(depth > 0 ? 10 : 0)
        .background { if depth > 0 { RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .quaternarySystemFill)) } }
        .accessibilityElement(children: .contain)
    }

    private var addButton: some View {
        Button { update { $0.nodes.append(.condition(RuleCondition(.kind))) } } label: { Label(loc("rules.condition.add"), systemImage: "plus") }
            .accessibilityIdentifier("rules.addCondition")
    }

    private func update(_ body: (inout RuleConditionGroup) -> Void) {
        model.edit { rule in
            if rule.conditions.id == group.id { return body(&rule.conditions) }
            rule.conditions.updateNode(group.id) { node in
                guard case .group(var group) = node else { return node }
                body(&group)
                return .group(group)
            }
        }
    }
}

/// One condition: "[Kind] [is] [PDF]" with − and +.
struct RuleConditionRow: View {
    let model: RulesWindowModel
    let condition: RuleCondition
    let allowsGroup: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if condition.isUnsupported {
                SettingsNote(text: loc("rules.condition.unsupported"), symbolName: "questionmark.circle")
            } else {
                RuleFlow {
                    RulePicker(loc("rules.editor.subject"), value: condition.subject, values: RuleCondition.Subject.allCases, title: \.title) { subject in
                        update { $0.setSubject(subject) }
                    }
                    RulePicker(loc("rules.editor.comparison"), value: condition.comparison, values: condition.subject.comparisons,
                               title: { $0.title(for: condition.subject) }) { comparison in update { $0.comparison = comparison } }
                    value
                }
            }
            Spacer(minLength: 0)
            RuleRowButtons(removeLabel: loc("rules.condition.remove"), addLabel: loc("rules.condition.add")) {
                model.edit { $0.conditions.updateNode(condition.id) { _ in nil } }
            } onAdd: {
                model.edit { $0.conditions.insert(.condition(RuleCondition(.name)), after: condition.id) }
            }
            if allowsGroup {
                Menu {
                    Button(loc("rules.group.add")) {
                        model.edit { $0.conditions.insert(.group(RuleConditionGroup(mode: .any, nodes: [.condition(RuleCondition(.name)), .condition(RuleCondition(.name))])),
                                                          after: condition.id) }
                    }
                } label: { Label(loc("rules.button.more"), systemImage: "ellipsis") }
                    .labelStyle(.iconOnly)
                    .menuIndicator(.hidden)
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help(loc("rules.group.add"))
            }
        }
    }

    @ViewBuilder private var value: some View {
        switch condition.valueKind {
        case .kind:
            RulePicker(loc("rules.editor.value"), value: condition.kind, values: RuleItemKind.allCases, title: \.title) { kind in update { $0.kind = kind } }
        case .size:
            RuleNumberField(label: loc("rules.editor.value"), value: condition.size) { size in update { $0.size = size } }
            RulePicker(loc("rules.editor.unit"), value: condition.sizeUnit, values: RuleCondition.SizeUnit.allCases, title: \.title) { unit in update { $0.sizeUnit = unit } }
        case .age:
            RuleNumberField(label: loc("rules.editor.value"), value: Double(condition.age)) { age in update { $0.age = Int(age) } }
            RulePicker(loc("rules.editor.unit"), value: condition.ageUnit, values: RuleCondition.AgeUnit.allCases, title: { $0.title(for: condition.age) }) { unit in
                update { $0.ageUnit = unit }
            }
        case .date:
            DatePicker(loc("rules.editor.value"), selection: Binding(get: { condition.date }, set: { date in update { $0.date = date } }), displayedComponents: .date)
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel(loc("rules.editor.value"))
        case .tag:
            RuleTextField(label: loc("rules.editor.value"), prompt: loc("rules.tags.new"), text: condition.text, width: 130) { text in update { $0.text = text } }
            Menu {
                ForEach(model.knownTags, id: \.name) { tag in Button(tag.name) { update { $0.text = tag.name } } }
            } label: { Label(loc("rules.tags.choose"), systemImage: "tag") }
                .labelStyle(.iconOnly)
                .fixedSize()
                .help(loc("rules.tags.choose"))
        case .text:
            RuleTextField(label: loc("rules.editor.value"), prompt: prompt, text: condition.text, width: condition.subject == .search ? 240 : 170) { text in
                update { $0.text = text }
            }
        case .nothing: EmptyView()
        }
    }

    /// An example of what to type.
    private var prompt: String {
        switch condition.subject {
        case .fileExtension: loc("rules.prompt.extension")
        case .whereFrom: loc("rules.prompt.whereFrom")
        case .folderPath: loc("rules.prompt.folderPath")
        case .search: loc("rules.prompt.search")
        case .name where condition.comparison == .matches: loc("rules.prompt.pattern")
        default: loc("rules.prompt.text")
        }
    }

    private func update(_ body: (inout RuleCondition) -> Void) {
        model.edit { rule in
            rule.conditions.updateNode(condition.id) { node in
                guard case .condition(var condition) = node else { return node }
                body(&condition)
                return .condition(condition)
            }
        }
    }
}

/// One action: "[move to] [Invoices]" with its controls, its place and − and +.
struct RuleActionRow: View {
    let model: RulesWindowModel
    let action: RuleAction
    let index: Int
    let count: Int
    let issue: String?
    /// The pattern is shown as text only on request: the ready-made ones have names.
    @State private var isEditingSubfolder = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                if action.isUnsupported {
                    SettingsNote(text: loc("rules.action.unsupported"), symbolName: "questionmark.circle")
                } else {
                    RuleFlow {
                        Text(verbatim: "\(index + 1).").foregroundStyle(.secondary).monospacedDigit().accessibilityHidden(true)
                        kindMenu
                        controls
                    }
                }
                Spacer(minLength: 0)
                RuleRowButtons(removeLabel: loc("rules.action.remove"), addLabel: loc("rules.action.add")) {
                    model.edit { $0.actions.removeAll { $0.id == action.id } }
                } onAdd: {
                    // A second Move makes little sense; tagging is what usually comes along.
                    model.edit { $0.actions.insert(RuleAction(.addTags), at: min(index + 1, $0.actions.count)) }
                }
                Menu {
                    Button(loc("rules.menu.moveUp")) { move(by: -1) }.disabled(index == 0)
                    Button(loc("rules.menu.moveDown")) { move(by: 1) }.disabled(index == count - 1)
                } label: { Label(loc("rules.button.more"), systemImage: "ellipsis") }
                    .labelStyle(.iconOnly)
                    .menuIndicator(.hidden)
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help(loc("rules.action.order"))
            }
            script
            if let issue { SettingsNote(text: issue, symbolName: "exclamationmark.triangle.fill", isError: true) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(loc("rules.action.label \(index + 1)"))
    }

    private func move(by offset: Int) {
        model.edit { rule in
            guard let index = rule.actions.firstIndex(where: { $0.id == action.id }), rule.actions.indices.contains(index + offset) else { return }
            rule.actions.swapAt(index, index + offset)
        }
    }

    private func update(_ body: (inout RuleAction) -> Void) {
        model.edit { rule in
            guard let index = rule.actions.firstIndex(where: { $0.id == action.id }) else { return }
            body(&rule.actions[index])
        }
    }

    private var kindMenu: some View {
        Picker(loc("rules.editor.action"), selection: Binding(get: { action.kind }, set: { kind in update { $0.kind = kind } })) {
            ForEach(Array(RuleAction.Kind.menuGroups.enumerated()), id: \.offset) { index, group in
                if index > 0 { Divider() }
                ForEach(group, id: \.self) { kind in Label(kind.title, systemImage: kind.symbolName).tag(kind) }
            }
        }
        .labelsHidden()
        .fixedSize()
        .accessibilityLabel(loc("rules.editor.action"))
        .accessibilityIdentifier("rules.action.\(index)")
    }

    @ViewBuilder private var controls: some View {
        switch action.kind {
        case .move, .copy, .createAlias: folder(emptyTitle: loc("rules.folder.choose"))
        case .sortIntoSubfolder:
            subfolder
            RuleWord(loc("rules.word.in"))
            folder(emptyTitle: loc("rules.folder.same"), noFolderTitle: loc("rules.folder.same"))
        case .compress, .extract:
            RuleWord(loc("rules.word.in"))
            folder(emptyTitle: loc("rules.folder.same"), noFolderTitle: loc("rules.folder.same"))
        case .rename: rename
        case .addTags, .removeTags: RuleTagsControl(model: model, tags: action.tags) { tags in update { $0.tags = tags } }
        case .openWith:
            Button(action.applicationPath.isEmpty ? loc("rules.app.choose") : RuleSentence.applicationName(action.applicationPath)) {
                Task {
                    guard let url = await model.actions.chooseApplication() else { return }
                    update { $0.applicationPath = Location.normalizedPath(url.path(percentEncoded: false)) }
                }
            }
        case .notify:
            RulePatternField(label: loc("rules.editor.message"), pattern: action.message) { message in update { $0.message = message } }
        case .runShortcut: shortcut
        case .freeUpSpace, .moveToTrash, .runShellScript, .runAppleScript: EmptyView()
        }
    }

    private func folder(emptyTitle: String, noFolderTitle: String? = nil) -> some View {
        RuleFolderControl(model: model, path: action.folderPath, emptyTitle: emptyTitle, label: loc("rules.editor.targetFolder"), noFolderTitle: noFolderTitle) { path in
            update { $0.folderPath = path }
        }
    }

    // MARK: Sort into a subfolder

    @ViewBuilder private var subfolder: some View {
        let presets = RulePattern.subfolderPresets
        let preset = isEditingSubfolder ? nil : presets.first { $0.pattern == action.subfolder }
        let title = preset?.title ?? loc("rules.preset.custom")
        Menu(title) {
            ForEach(presets, id: \.pattern) { preset in
                Button(preset.title) {
                    isEditingSubfolder = false
                    update { $0.subfolder = preset.pattern }
                }
            }
            Divider()
            Button(loc("rules.preset.custom")) { isEditingSubfolder = true }
        }
        .fixedSize()
        .accessibilityLabel(loc("rules.editor.subfolder"))
        .accessibilityValue(title)
        if preset == nil {
            RulePatternField(label: loc("rules.editor.subfolder"), pattern: action.subfolder) { pattern in update { $0.subfolder = pattern } }
        }
    }

    // MARK: Rename

    @ViewBuilder private var rename: some View {
        RulePicker(loc("rules.editor.renameStyle"), value: action.renameStyle, values: RuleAction.RenameStyle.allCases, title: \.title) { style in
            update { $0.renameStyle = style }
        }
        switch action.renameStyle {
        case .pattern:
            RulePatternField(label: loc("rules.editor.newName"), pattern: action.namePattern) { pattern in update { $0.namePattern = pattern } }
        case .replaceText:
            RuleTextField(label: loc("rules.prompt.find"), prompt: loc("rules.prompt.find"), text: action.text, width: 130) { text in update { $0.text = text } }
            RuleWord(loc("rules.word.with"))
            RuleTextField(label: loc("rules.prompt.replacement"), prompt: loc("rules.prompt.replacement"), text: action.replacement, width: 130) { text in
                update { $0.replacement = text }
            }
        case .addBefore, .addAfter:
            RuleTextField(label: loc("rules.prompt.text"), prompt: loc("rules.prompt.text"), text: action.text) { text in update { $0.text = text } }
        case .lowercase, .uppercase: EmptyView()
        }
    }

    // MARK: Shortcuts and scripts

    private var shortcut: some View {
        Menu(action.shortcutName.isEmpty ? loc("rules.shortcut.choose") : action.shortcutName) {
            if model.shortcutNames.isEmpty { Text(loc("rules.shortcut.none")) }
            ForEach(model.shortcutNames, id: \.self) { name in Button(name) { update { $0.shortcutName = name } } }
        }
        .fixedSize()
        .task { await model.loadShortcutNames() }
        .accessibilityLabel(loc("rules.shortcut.choose"))
    }

    @ViewBuilder private var script: some View {
        if action.kind == .runShellScript || action.kind == .runAppleScript, !action.isUnsupported {
            TextEditor(text: Binding(get: { action.script }, set: { script in update { $0.script = script } }))
                .font(.system(.body, design: .monospaced))
                .autocorrectionDisabled()
                .frame(height: 96)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(nsColor: .separatorColor)))
                .accessibilityLabel(action.kind.title)
                .accessibilityIdentifier("rules.script")
            SettingsNote(text: action.kind == .runShellScript ? loc("rules.script.shellHelp") : loc("rules.script.appleHelp"))
        }
    }
}
