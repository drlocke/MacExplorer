import ExplorerCore
import ExplorerModel
import SwiftUI

/// The editor of a rule: one sentence of controls, "When … in … and … then …", and below it what
/// would happen right now (RULE-003 … RULE-007).
struct RuleEditorView: View {
    let model: RulesWindowModel
    let rule: FileRule

    private var saved: FileRule { model.center.rule(rule.id) ?? rule }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if model.hasDraft(rule.id) { draftBar }
                if let pause = rule.pause { banner(pause.message, symbol: "pause.circle.fill") }
                whenSection
                thenSection
                RulePreviewView(model: model, rule: rule)
            }
            .padding(20)
        }
        .accessibilityIdentifier("rules.editor")
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            TextField(loc("rules.editor.name"), text: Binding(get: { rule.name }, set: { name in model.edit { $0.name = name } }),
                      prompt: Text(RuleSentence.automaticName(for: rule)))
                .textFieldStyle(.plain)
                .font(.title2.weight(.semibold))
                .labelsHidden()
                .accessibilityLabel(loc("rules.editor.name"))
                .accessibilityIdentifier("rules.name")
            Button { Task { await model.runNow(rule.id) } } label: { Label(loc("rules.menu.runNow"), systemImage: "play.fill") }
                .disabled(model.runningRule != nil || model.hasDraft(rule.id) || !model.center.issues(of: rule).isEmpty)
                .help(loc("rules.runNow.help"))
                .accessibilityIdentifier("rules.runNow")
            Toggle(saved.isEnabled ? loc("rules.editor.on") : loc("rules.editor.off"), isOn: Binding(get: { saved.isEnabled }, set: { isOn in
                Task { await model.setOn(rule.id, isOn) }
            }))
            .toggleStyle(.switch)
            .accessibilityLabel(loc("rules.switch \(RuleSentence.title(of: rule))"))
            .accessibilityIdentifier("rules.enabled")
        }
    }

    private var draftBar: some View {
        let issue = model.center.issues(of: rule).first
        return HStack(spacing: 10) {
            Label(issue?.message ?? loc("rules.draft.info"), systemImage: issue == nil ? "pencil.circle.fill" : "exclamationmark.triangle.fill")
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(loc("rules.button.discard")) { model.discardDraft(rule.id) }.accessibilityIdentifier("rules.discard")
            Button(loc("rules.button.apply")) { model.applyDraft(rule.id) }
                .keyboardShortcut("s")
                .buttonStyle(.borderedProminent)
                .disabled(issue != nil)
                .accessibilityIdentifier("rules.apply")
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.12)))
    }

    private func banner(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .fixedSize(horizontal: false, vertical: true)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.15)))
    }

    // MARK: When

    private var whenSection: some View {
        RuleSection {
            RuleFlow {
                RuleWord(loc("rules.word.when"))
                RulePicker(loc("rules.editor.trigger"), value: rule.trigger.event, values: RuleTrigger.Event.allCases, title: \.title) { event in
                    model.edit { $0.trigger.event = event }
                }
                .accessibilityIdentifier("rules.trigger")
                if rule.trigger.event == .schedule { RuleScheduleControls(model: model, schedule: rule.trigger.schedule) }
            }
            RuleFlow {
                RuleWord(loc("rules.word.inFolder"))
                RuleFolderControl(model: model, path: rule.folderPath, emptyTitle: loc("rules.folder.choose"), label: loc("rules.editor.folder")) { path in
                    model.edit { $0.folderPath = path }
                }
                .accessibilityIdentifier("rules.folder")
                Toggle(loc("rules.editor.subfolders"), isOn: Binding(get: { rule.includesSubfolders }, set: { isOn in model.edit { $0.includesSubfolders = isOn } }))
                    .toggleStyle(.checkbox)
                    .accessibilityIdentifier("rules.subfolders")
            }
            issues { issue in
                switch issue {
                case .noFolder, .protectedFolder, .homeWithSubfolders, .folderNotOnDrive: true
                default: false
                }
            }
            RuleGroupView(model: model, group: rule.conditions, depth: 0)
        }
    }

    // MARK: Then

    private var thenSection: some View {
        RuleSection {
            RuleWord(loc("rules.word.then"))
            ForEach(Array(rule.actions.enumerated()), id: \.element.id) { index, action in
                RuleActionRow(model: model, action: action, index: index, count: rule.actions.count, issue: issue(of: action.id))
            }
            if rule.actions.isEmpty {
                Button { model.edit { $0.actions = [RuleAction(.move)] } } label: { Label(loc("rules.action.add"), systemImage: "plus") }
                    .accessibilityIdentifier("rules.addAction")
            }
            RuleFlow {
                RuleWord(loc("rules.word.nameTaken"))
                RulePicker(loc("rules.word.nameTaken"), value: rule.conflicts, values: RuleConflictPolicy.allCases, title: \.title) { policy in
                    model.edit { $0.conflicts = policy }
                }
                .accessibilityIdentifier("rules.conflicts")
            }
            .padding(.top, 4)
        }
    }

    private func issue(of id: UUID) -> String? {
        // A part that is only not filled in yet is no error: its empty control shows it.
        model.center.issues(of: rule).first { issue in
            if case .incompleteAction = issue { return false }
            return issue.partID == id
        }?.message
    }

    @ViewBuilder private func issues(_ isIncluded: (RuleIssue) -> Bool) -> some View {
        if let issue = model.center.issues(of: rule).first(where: isIncluded), issue != .noFolder {
            SettingsNote(text: issue.message, symbolName: "exclamationmark.triangle.fill", isError: true)
        }
    }
}

/// The rounded box of a part of the sentence.
struct RuleSection<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .quaternarySystemFill)))
    }
}

/// The times of a schedule.
struct RuleScheduleControls: View {
    let model: RulesWindowModel
    let schedule: RuleSchedule

    var body: some View {
        RulePicker(loc("rules.editor.interval"), value: schedule.interval, values: RuleSchedule.Interval.allCases, title: \.title) { interval in
            model.edit { $0.trigger.schedule.interval = interval }
        }
        if schedule.interval == .week {
            RulePicker(loc("rules.editor.weekday"), value: schedule.weekday, values: weekdays, title: { RuleSentence.weekday($0) }) { day in
                model.edit { $0.trigger.schedule.weekday = day }
            }
        }
        RuleWord(schedule.interval == .hour ? loc("rules.word.atMinute") : loc("rules.word.at"))
        if schedule.interval == .hour {
            RuleNumberField(label: loc("rules.word.atMinute"), value: Double(schedule.minute), range: 0...59) { minute in
                model.edit { $0.trigger.schedule.minute = Int(minute) }
            }
        } else {
            DatePicker(loc("rules.word.at"), selection: time, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel(loc("rules.editor.time"))
        }
    }

    private var weekdays: [Int] { (0..<7).map { (Calendar.current.firstWeekday - 1 + $0) % 7 + 1 } }

    private var time: Binding<Date> {
        Binding {
            Calendar.current.date(from: DateComponents(year: 2_001, month: 1, day: 1, hour: schedule.hour, minute: schedule.minute)) ?? Date()
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            model.edit { $0.trigger.schedule = RuleSchedule(interval: schedule.interval, hour: parts.hour ?? 9, minute: parts.minute ?? 0, weekday: schedule.weekday) }
        }
    }
}

/// The live preview (RULE-007).
struct RulePreviewView: View {
    let model: RulesWindowModel
    let rule: FileRule

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(loc("rules.preview.title")).font(.headline).accessibilityAddTraits(.isHeader)
                Text(summary).foregroundStyle(.secondary).accessibilityIdentifier("rules.preview.summary")
                Spacer()
                Button { model.refreshPreview() } label: { Label(loc("rules.preview.refresh"), systemImage: "arrow.clockwise") }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help(loc("rules.preview.refresh"))
            }
            if let result = model.runResult { SettingsNote(text: result, symbolName: "checkmark.circle") }
            if case .loaded(let preview) = model.preview {
                if let problem = preview.problem, let message = problem.message { SettingsNote(text: message, symbolName: "info.circle") }
                if !preview.items.isEmpty { items(preview) }
                SettingsNote(text: note)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var summary: String {
        guard case .loaded(let preview) = model.preview else { return loc("rules.preview.loading") }
        // A missing action does not hide what the conditions find.
        guard preview.problem == nil || preview.itemCount > 0 else { return "" }
        return loc("rules.preview.match \(preview.matchCount) \(preview.itemCount)")
    }

    private var note: String {
        rule.trigger.event == .manual ? loc("rules.preview.noteManual") : loc("rules.preview.note")
    }

    private func items(_ preview: RulePreview) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // The first items are enough to see what the rule does; a long list hides the editor.
            ForEach(Array(preview.items.prefix(Self.limit).enumerated()), id: \.element.id) { index, item in
                if index > 0 { Divider() }
                row(item)
            }
            let rest = preview.matchCount - min(preview.items.count, Self.limit)
            if rest > 0 {
                Divider()
                Text(loc("rules.preview.more \(rest)")).font(.callout).foregroundStyle(.secondary).padding(.vertical, 6)
            }
        }
        .padding(.horizontal, 12)
        .background(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(nsColor: .separatorColor)))
    }

    private static let limit = 12

    private func row(_ item: RulePreview.Item) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: RuleItemKind.primary(of: item.plan.item)?.symbolName ?? "doc").foregroundStyle(.secondary).frame(width: 18).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.plan.item.displayName).lineLimit(1).truncationMode(.middle)
                Text(details(item)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private func details(_ item: RulePreview.Item) -> String {
        let conflict: String? = switch item.conflict {
        case nil: nil
        case .renamed(let name): loc("rules.preview.renamed \(name)")
        case .skipped: loc("rules.preview.skipped")
        case .replaces: loc("rules.preview.replaces")
        }
        // An item the rule leaves alone for now gets no steps, or they would sound like a promise.
        if let obstacle = item.obstacle { return obstacle }
        return (item.plan.steps.map { $0.title(folderName: folderName) } + [conflict].compactMap(\.self)).joined(separator: " · ")
    }

    /// Subfolders of the rule's own folders show their path below it ("3D Models/2026-07").
    private func folderName(_ path: String) -> String {
        let bases = rule.actions.map(\.folderPath).filter { !$0.isEmpty } + [rule.folderPath]
        guard let base = bases.first(where: { path.hasPrefix($0 + "/") }) else { return RuleSentence.folderName(path) }
        return RuleSentence.folderName(base) + "/" + path.dropFirst(base.count + 1)
    }
}
