import ExplorerCore
import ExplorerModel
import SwiftUI

/// Lays the words and controls of the sentence out in a line that wraps in narrow windows.
struct RuleFlow: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    private struct Line {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func lines(_ subviews: Subviews, width: CGFloat) -> (lines: [Line], sizes: [CGSize]) {
        let sizes = subviews.map { view -> CGSize in
            let ideal = view.sizeThatFits(.unspecified)
            guard ideal.width > width else { return ideal }
            let fitted = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            return CGSize(width: min(fitted.width, width), height: fitted.height)
        }
        var lines = [Line()]
        for (index, size) in sizes.enumerated() {
            if !lines[lines.count - 1].indices.isEmpty, lines[lines.count - 1].width + spacing + size.width > width { lines.append(Line()) }
            var line = lines[lines.count - 1]
            line.width += (line.indices.isEmpty ? 0 : spacing) + size.width
            line.height = max(line.height, size.height)
            line.indices.append(index)
            lines[lines.count - 1] = line
        }
        return (lines, sizes)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = lines(subviews, width: proposal.width ?? .infinity).lines
        return CGSize(width: lines.map(\.width).max() ?? 0, height: lines.map(\.height).reduce(0, +) + lineSpacing * CGFloat(lines.count - 1))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (lines, sizes) = lines(subviews, width: bounds.width)
        var y = bounds.minY
        for line in lines {
            var x = bounds.minX
            for index in line.indices {
                subviews[index].place(at: CGPoint(x: x, y: y + (line.height - sizes[index].height) / 2), proposal: ProposedViewSize(sizes[index]))
                x += sizes[index].width + spacing
            }
            y += line.height + lineSpacing
        }
    }
}

/// A word of the sentence between the controls.
struct RuleWord: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).fontWeight(.medium).fixedSize()
    }
}

/// A pop-up menu of the sentence.
struct RulePicker<Value: Hashable>: View {
    let label: String
    let value: Value
    let values: [Value]
    let title: (Value) -> String
    let onChange: (Value) -> Void

    init(_ label: String, value: Value, values: [Value], title: @escaping (Value) -> String, onChange: @escaping (Value) -> Void) {
        self.label = label
        self.value = value
        self.values = values
        self.title = title
        self.onChange = onChange
    }

    var body: some View {
        Picker(label, selection: Binding(get: { value }, set: { if $0 != value { onChange($0) } })) {
            ForEach(values, id: \.self) { Text(title($0)).tag($0) }
        }
        .labelsHidden()
        .fixedSize()
        .accessibilityLabel(label)
    }
}

/// A number with a stepper.
struct RuleNumberField: View {
    let label: String
    let value: Double
    var range: ClosedRange<Double> = 1...99_999
    let onChange: (Double) -> Void

    var body: some View {
        let binding = Binding(get: { value }, set: { new in
            let new = min(max(new, range.lowerBound), range.upperBound)
            if new != value { onChange(new) }
        })
        HStack(spacing: 2) {
            TextField(label, value: binding, format: .number.precision(.fractionLength(0...2)))
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .frame(width: 56)
            Stepper(label, value: binding, in: range).labelsHidden()
        }
        .fixedSize()
        .accessibilityLabel(label)
    }
}

/// A text of a condition or action.
struct RuleTextField: View {
    let label: String
    let prompt: String
    let text: String
    var width: CGFloat = 170
    let onChange: (String) -> Void

    var body: some View {
        TextField(label, text: Binding(get: { text }, set: { if $0 != text { onChange($0) } }), prompt: Text(prompt))
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .frame(width: width)
            .accessibilityLabel(label)
    }
}

/// A folder of the sentence: a menu with the usual folders and Choose…; folders can be dropped
/// on it.
struct RuleFolderControl: View {
    let model: RulesWindowModel
    let path: String
    /// The title without a folder.
    let emptyTitle: String
    /// What the folder is for (VoiceOver).
    let label: String
    /// The title of the entry that leaves the folder out, when the action allows that.
    var noFolderTitle: String?
    let onChange: (String) -> Void
    @State private var isTargeted = false

    var body: some View {
        Menu {
            if let noFolderTitle {
                Button(noFolderTitle) { onChange("") }
                Divider()
            }
            ForEach(model.suggestedFolders(besides: path), id: \.self) { folder in
                Button { onChange(folder) } label: { Label(RuleSentence.folderName(folder), systemImage: "folder") }
            }
            Divider()
            Button(loc("rules.folder.other")) {
                Task { if let folder = await model.chooseFolder(startingAt: path) { onChange(folder) } }
            }
        } label: {
            Label(path.isEmpty ? emptyTitle : RuleSentence.folderName(path), systemImage: path.isEmpty ? "folder.badge.questionmark" : "folder.fill")
                .labelStyle(.titleAndIcon)
        }
        .fixedSize()
        .help(path.isEmpty ? emptyTitle : FileNameCodec.display(fromPOSIX: path))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.accentColor, lineWidth: isTargeted ? 2 : 0))
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first(where: \.hasDirectoryPath) else { return false }
            onChange(Location.normalizedPath(url.path(percentEncoded: false)))
            return true
        } isTargeted: { isTargeted = $0 }
        .accessibilityLabel(label)
        .accessibilityValue(path.isEmpty ? emptyTitle : RuleSentence.folderName(path))
    }
}

/// Text with placeholders: a field and a menu that inserts them.
struct RulePatternField: View {
    let label: String
    let pattern: RulePattern
    var placeholders: [RulePlaceholder] = RulePlaceholder.allCases
    let onChange: (RulePattern) -> Void

    var body: some View {
        HStack(spacing: 4) {
            RuleTextField(label: label, prompt: RulePattern.dateAndName.displayText, text: pattern.displayText, width: 220) { onChange(RulePattern(displayText: $0)) }
            Menu(loc("rules.pattern.insert")) {
                ForEach(placeholders, id: \.self) { placeholder in
                    Button(placeholder.title) { onChange(RulePattern(displayText: pattern.displayText + placeholder.displayToken)) }
                }
            }
            .fixedSize()
        }
        .fixedSize()
    }
}

/// The tags of an action: chips with a remove button, the user's tags in a menu, and a field for
/// a new one.
struct RuleTagsControl: View {
    let model: RulesWindowModel
    let tags: [FinderTag]
    let onChange: ([FinderTag]) -> Void
    @State private var newName = ""

    var body: some View {
        RuleFlow(spacing: 4, lineSpacing: 4) {
            ForEach(tags, id: \.name) { tag in
                HStack(spacing: 4) {
                    TagColorDot(color: tag.color)
                    Text(tag.name).lineLimit(1)
                    Button { onChange(tags.filter { $0.name != tag.name }) } label: { Image(systemName: "xmark").imageScale(.small) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(loc("rules.tags.remove \(tag.name)"))
                }
                .padding(.horizontal, 8)
                .frame(minHeight: 22)
                .background(Capsule().fill(Color(nsColor: .quaternaryLabelColor)))
            }
            TextField(loc("rules.tags.new"), text: $newName, prompt: Text(loc("rules.tags.new")))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .frame(width: 110)
                .onSubmit(add)
                .accessibilityLabel(loc("rules.tags.new"))
                .accessibilityIdentifier("rules.tags.field")
            Menu {
                ForEach(model.knownTags.filter { known in !tags.contains { $0.name == known.name } }, id: \.name) { tag in
                    Button(tag.name) { onChange(tags + [tag]) }
                }
            } label: { Label(loc("rules.tags.choose"), systemImage: "tag") }
                .labelStyle(.iconOnly)
                .fixedSize()
                .help(loc("rules.tags.choose"))
        }
        // A name typed without ↩ counts, too, once the user goes on.
        .onDisappear(perform: add)
    }

    private func add() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        newName = ""
        guard !name.isEmpty, !tags.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else { return }
        onChange(tags + [model.knownTags.first { $0.name.caseInsensitiveCompare(name) == .orderedSame } ?? FinderTag(name: name)])
    }
}

/// The − and + at the end of a row.
struct RuleRowButtons: View {
    let removeLabel: String
    let addLabel: String
    let onRemove: () -> Void
    let onAdd: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onRemove) { Image(systemName: "minus").frame(width: 14, height: 14) }
                .help(removeLabel)
                .accessibilityLabel(removeLabel)
            Button(action: onAdd) { Image(systemName: "plus").frame(width: 14, height: 14) }
                .help(addLabel)
                .accessibilityLabel(addLabel)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .fixedSize()
    }
}
