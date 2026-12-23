import ExplorerCore
import ExplorerDesign
import ExplorerModel
import SwiftUI

/// The right side of the window: the editor, the templates or the activity list.
struct RuleDetailView: View {
    let model: RulesWindowModel
    var isOpaque = false

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch model.selection {
                case .gallery: RuleGalleryView(model: model)
                case .activity: RuleActivityView(model: model)
                case .rule(let id):
                    if let rule = model.editedRule(id) {
                        RuleEditorView(model: model, rule: rule).id(id)
                    } else {
                        RuleGalleryView(model: model)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            // The footer has its own line; only the title bar needs the soft edge.
            .scrollEdgeEffectHidden(true, for: isOpaque ? .all : .bottom)
            footer
        }
        .font(.system(size: DialogTextScaling.scaledSize(Typography.bodySize, factor: model.textScaling?.factor ?? 1)))
    }

    /// Always visible: rules need the running app (RULE-010).
    private var footer: some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                SettingsNote(text: loc("rules.window.runningNote"), symbolName: "info.circle")
                    .accessibilityIdentifier("rules.runningNote")
                Spacer()
                HelpLink { model.actions.showHelp() }.accessibilityLabel(loc("dialog.help"))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
    }
}

/// A new rule starts from a template (RULE-003).
struct RuleGalleryView: View {
    let model: RulesWindowModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(loc("rules.gallery.title")).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    Text(subtitle).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 12, alignment: .top)], spacing: 12) {
                    ForEach(RuleTemplate.allCases) { card($0) }
                }
            }
            .padding(20)
        }
    }

    private var subtitle: String {
        model.newRuleFolder.map { loc("rules.gallery.subtitleFolder \(RuleSentence.folderName($0.path(percentEncoded: false)))") } ?? loc("rules.gallery.subtitle")
    }

    private func card(_ template: RuleTemplate) -> some View {
        Button { model.add(template) } label: {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: template.symbolName).font(.title2).foregroundStyle(.tint).frame(height: 26).accessibilityHidden(true)
                Text(template.title).fontWeight(.semibold)
                Text(template.details).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 128, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .quaternarySystemFill)))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("rules.template.\(template.rawValue)")
    }
}

/// What the rules did, newest first, each line with Undo (RULE-007).
struct RuleActivityView: View {
    let model: RulesWindowModel

    var body: some View {
        let activities = model.center.activities
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(loc("rules.activity.title")).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(loc("rules.activity.clear")) { model.center.clearActivity() }
                    .disabled(activities.isEmpty)
                    .help(loc("rules.activity.clearHelp"))
                    .accessibilityIdentifier("rules.activity.clear")
            }
            .padding(20)
            if activities.isEmpty {
                ContentUnavailableView(loc("rules.activity.empty"), systemImage: "clock.arrow.circlepath", description: Text(loc("rules.activity.emptyInfo")))
            } else {
                List(activities) { row($0) }
                    .scrollContentBackground(.hidden)
                    .accessibilityIdentifier("rules.activity.list")
            }
        }
    }

    private func row(_ activity: RuleActivity) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            symbol(activity)
            VStack(alignment: .leading, spacing: 2) {
                Text(activity.itemName).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Text(activity.details).foregroundStyle(activity.failure == nil || activity.undoneAt != nil ? Color.secondary : Color.red)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: activity.ruleTitle + " · " + activity.date.formatted(date: .abbreviated, time: .shortened))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            if activity.resultPath != nil {
                Button { model.reveal(activity) } label: { Label(loc("rules.activity.show"), systemImage: "arrow.right.circle") }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help(loc("rules.activity.show"))
            }
            if activity.canUndo {
                Button(loc("rules.activity.undo")) { Task { await model.undo(activity) } }
                    .accessibilityLabel(loc("rules.activity.undoItem \(activity.itemName)"))
            }
        }
        .padding(.vertical, 4)
    }

    private func symbol(_ activity: RuleActivity) -> some View {
        let (name, style): (String, AnyShapeStyle) = if activity.undoneAt != nil {
            ("arrow.uturn.backward.circle", AnyShapeStyle(.secondary))
        } else if activity.failure != nil {
            ("exclamationmark.triangle.fill", AnyShapeStyle(.orange))
        } else {
            ("checkmark.circle.fill", AnyShapeStyle(.green))
        }
        return Image(systemName: name).foregroundStyle(style).accessibilityHidden(true)
    }
}
