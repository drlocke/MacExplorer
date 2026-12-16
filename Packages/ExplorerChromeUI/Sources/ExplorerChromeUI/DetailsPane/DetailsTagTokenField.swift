import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import SwiftUI

/// The editable Tags value of the details pane (PANE-075, A11Y-G016): an `NSTokenField` with one
/// token per tag, so VoiceOver reads every tag as its own element ("Work, tag") and the value is
/// edited as tokens, not as one comma-joined string. Typing a comma, ↩ or ⇥ ends a token; ↩
/// saves the pending edits, ⎋ discards them.
@MainActor
final class DetailsTagTokenField: NSTokenField, NSTokenFieldDelegate {
    /// The tag names shown as tokens.
    private(set) var tagNames: [String] = []
    /// Called with the tag names after every change of the tokens or the typed text.
    var onChange: (([String]) -> Void)?
    /// ↩: saves the pending edits.
    var onSubmit: (() -> Void)?
    /// ⎋: discards the pending edits.
    var onCancel: (() -> Void)?

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 200, height: 22))
        delegate = self
        tokenStyle = .rounded
        tokenizingCharacterSet = CharacterSet(charactersIn: ",;")
        isBordered = false
        drawsBackground = false
        focusRingType = .default
        font = Typography().font(.body)
        setAccessibilityIdentifier("detailsPane.tags")
    }

    required init?(coder: NSCoder) {
        return nil
    }

    /// Shows tags (does nothing while the user edits the same names).
    func setTags(_ tags: [FinderTag]) {
        let names = tags.map(\.name)
        guard names != tagNames || (objectValue as? [String]) != names else { return }
        tagNames = names
        objectValue = names
    }

    /// The names of the tokens and of text not tokenized yet.
    var currentNames: [String] {
        var names: [String] = []
        if let tokens = objectValue as? [Any] {
            for token in tokens {
                for part in String(describing: token).split(whereSeparator: { $0 == "," || $0 == ";" }) {
                    let name = part.trimmingCharacters(in: .whitespaces)
                    if !name.isEmpty { names.append(name) }
                }
            }
        } else {
            for part in stringValue.split(whereSeparator: { $0 == "," || $0 == ";" }) {
                let name = part.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { names.append(name) }
            }
        }
        return names
    }

    /// The tokens as the accessibility children see them: one element per tag ("Work, tag").
    var tokenAccessibilityLabels: [String] {
        currentNames.map { DetailsTagView.accessibilityLabel(of: FinderTag(name: $0, color: .none)) }
    }

    override func textDidChange(_ notification: Notification) {
        super.textDidChange(notification)
        publish()
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        publish()
    }

    /// Reports the current names when they differ from the shown tags.
    func publish() {
        let names = currentNames
        guard names != tagNames else { return }
        tagNames = names
        onChange?(names)
    }

    // MARK: NSTokenFieldDelegate

    func tokenField(_ tokenField: NSTokenField, shouldAdd tokens: [Any], at index: Int) -> [Any] {
        defer { DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.publish() } } }
        return tokens
    }

    func tokenField(_ tokenField: NSTokenField, displayStringForRepresentedObject representedObject: Any) -> String? {
        String(describing: representedObject)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            publish()
            onSubmit?()
            return false
        case #selector(NSResponder.cancelOperation(_:)):
            onCancel?()
            return true
        default:
            return false
        }
    }
}

/// The SwiftUI wrapper of ``DetailsTagTokenField``.
struct DetailsTagTokenFieldView: NSViewRepresentable {
    let tags: [FinderTag]
    let placeholder: String
    let label: String
    /// The app's text scale (the tokens follow the text size, A11Y-G081).
    var textScale: Double = 1
    let onChange: ([String]) -> Void
    let onSubmit: () -> Void
    let onCancel: () -> Void

    func makeNSView(context: Context) -> DetailsTagTokenField {
        let field = DetailsTagTokenField()
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: DetailsTagTokenField, context: Context) {
        field.placeholderString = placeholder
        field.setAccessibilityLabel(label)
        let font = Typography(scale: textScale).font(.body)
        if field.font != font { field.font = font }
        field.onChange = onChange
        field.onSubmit = onSubmit
        field.onCancel = onCancel
        if field.currentEditor() == nil { field.setTags(tags) }
    }
}
