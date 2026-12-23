import ExplorerCore
import ExplorerDesign
import ExplorerModel
import SwiftUI

/// The sidebar of the Automatic Rules window: Activity, the rules with their switches, and the
/// buttons for the list (RULE-001).
struct RuleListView: View {
    let model: RulesWindowModel
    var isOpaque = false

    private var selection: Binding<RulesWindowModel.Selection?> {
        Binding(get: { model.selection }, set: { if let selection = $0 { model.select(selection) } })
    }

    var body: some View {
        VStack(spacing: 0) {
            List(selection: selection) {
                Label(loc("rules.activity.title"), systemImage: "clock.arrow.circlepath")
                    .tag(RulesWindowModel.Selection.activity)
                    .accessibilityIdentifier("rules.activity")
                Section(loc("rules.list.title")) {
                    ForEach(model.center.rules) { rule in
                        RuleListRow(model: model, rule: rule)
                            .tag(RulesWindowModel.Selection.rule(rule.id))
                            .contextMenu { RuleMenu(model: model, id: rule.id) }
                    }
                    .onMove { source, target in move(source, to: target) }
                    if model.center.rules.isEmpty {
                        Text(loc("rules.list.empty")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(isOpaque ? .hidden : .automatic)
            .onDeleteCommand { if case .rule(let id) = model.selection { Task { await model.delete(id) } } }
            .accessibilityLabel(loc("rules.list.title"))
            .accessibilityIdentifier("rules.list")
            Divider()
            bar
        }
        .background(isOpaque ? Color(nsColor: Theme.opaqueChrome) : .clear)
    }

    private func move(_ source: IndexSet, to target: Int) {
        let rules = model.center.rules
        guard let index = source.first, rules.indices.contains(index) else { return }
        model.center.move(rules[index].id, before: rules.indices.contains(target) ? rules[target].id : nil)
    }

    private var bar: some View {
        HStack(spacing: 2) {
            Button { model.startNewRule() } label: { Label(loc("rules.button.new"), systemImage: "plus") }
                .keyboardShortcut("n")
                .help(loc("rules.button.new"))
                .accessibilityIdentifier("rules.new")
            Button {
                if case .rule(let id) = model.selection { Task { await model.delete(id) } }
            } label: { Label(loc("rules.button.deleteRule"), systemImage: "minus").frame(height: 16) }
                .help(loc("rules.button.deleteRule"))
                .disabled(selectedID == nil)
                .accessibilityIdentifier("rules.delete")
            Spacer()
            Menu {
                if let id = selectedID {
                    RuleMenu(model: model, id: id)
                    Divider()
                }
                Button(loc("rules.menu.import")) { Task { await model.importRules() } }
                Button(loc("rules.menu.exportAll")) { Task { await model.export(Set(model.center.rules.map(\.id))) } }
                    .disabled(model.center.rules.isEmpty)
            } label: { Label(loc("rules.button.more"), systemImage: "ellipsis.circle") }
                .menuIndicator(.hidden)
                .fixedSize()
                .help(loc("rules.button.more"))
                .accessibilityIdentifier("rules.more")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .menuStyle(.borderlessButton)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var selectedID: UUID? {
        if case .rule(let id) = model.selection { id } else { nil }
    }
}

/// The commands for one rule (its context menu and the … menu).
struct RuleMenu: View {
    let model: RulesWindowModel
    let id: UUID

    var body: some View {
        let index = model.center.rules.firstIndex { $0.id == id }
        Button(loc("rules.menu.runNow")) { Task { await model.runNow(id) } }.disabled(model.runningRule != nil)
        Divider()
        Button(loc("rules.menu.duplicate")) { model.duplicate(id) }.keyboardShortcut("d")
        Button(loc("rules.menu.moveUp")) { model.move(id, by: -1) }
            .keyboardShortcut(.upArrow, modifiers: [.command, .option])
            .disabled(index == 0)
        Button(loc("rules.menu.moveDown")) { model.move(id, by: 1) }
            .keyboardShortcut(.downArrow, modifiers: [.command, .option])
            .disabled(index == model.center.rules.count - 1)
        Button(loc("rules.menu.export")) { Task { await model.export([id]) } }
        Divider()
        Button(loc("rules.menu.delete"), role: .destructive) { Task { await model.delete(id) } }
    }
}

/// One rule: its switch, its name, what it does in one line, and a hint when something is wrong.
struct RuleListRow: View {
    let model: RulesWindowModel
    let rule: FileRule

    var body: some View {
        let status = model.center.status(of: rule)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(RuleSentence.title(of: rule)).fontWeight(.medium).lineLimit(1)
                Text(RuleSentence.summary(of: rule)).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                if let message = hint(status) {
                    Label(message, systemImage: status.needsAttention ? "exclamationmark.triangle.fill" : "clock")
                        .font(.footnote)
                        .foregroundStyle(status.needsAttention ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 4)
            Toggle(loc("rules.switch \(RuleSentence.title(of: rule))"), isOn: Binding(get: { rule.isEnabled }, set: { isOn in
                Task { await model.setOn(rule.id, isOn) }
            }))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)
            .accessibilityIdentifier("rules.switch.\(rule.id.uuidString)")
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(RuleSentence.title(of: rule))
    }

    /// Something missing in a rule that is off is not a problem yet: the editor says it.
    private func hint(_ status: RuleStatus) -> String? {
        if case .incomplete = status, !rule.isEnabled { return loc("rules.list.incomplete") }
        if model.hasDraft(rule.id) { return loc("rules.list.draft") }
        return status.message
    }
}
