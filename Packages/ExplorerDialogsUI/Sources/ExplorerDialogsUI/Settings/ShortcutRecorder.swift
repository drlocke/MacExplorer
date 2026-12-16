import AppKit
import ExplorerCore
import SwiftUI

/// The key recorder of Settings (global shortcuts, the shortcut editor, MENUS-G15, MENUS-G18):
/// a rounded field showing the current shortcut. A click (or Space with Full Keyboard Access)
/// starts recording; the next key press with its modifiers is reported, ⎋ cancels and ⌫ / ⌦
/// clear. While recording, every key press — including ⌘ chords that would otherwise reach the
/// menu bar — goes to the recorder.
public final class ShortcutRecorderControl: NSControl {
    /// The shown shortcut ("⌥⌘E", "Off").
    public var displayTitle = "" {
        didSet { needsDisplay = true; updateAccessibility() }
    }
    /// The text shown while recording ("Type a shortcut").
    public var placeholder = "" {
        didSet { needsDisplay = true }
    }
    /// The spoken name.
    public var recorderLabel = "" {
        didSet { updateAccessibility() }
    }
    /// Called with a recorded key.
    public var onRecord: ((RecordedKey) -> Void)?
    /// Called for ⌫ / ⌦.
    public var onClear: (() -> Void)?
    /// Called when recording starts or ends.
    public var onRecordingChange: ((Bool) -> Void)?
    /// Announces the recorder's prompt through the app's `AnnouncementCenter` (A11Y-G020).
    public var announce: ((String) -> Void)?
    /// The chord pre-filled while recording (the catalog's suggestion for a command without a
    /// shortcut, MENUS-G23): Return assigns it, any other chord replaces it, ⎋ cancels.
    public var suggestion: RecordedKey? {
        didSet { needsDisplay = true; updateAccessibility() }
    }
    /// The display of ``suggestion`` ("⌃⇧⌘T").
    public var suggestionTitle: String? {
        didSet { needsDisplay = true; updateAccessibility() }
    }

    /// Whether the recorder waits for a key.
    public private(set) var isRecording = false {
        didSet {
            guard oldValue != isRecording else { return }
            needsDisplay = true
            updateAccessibility()
            onRecordingChange?(isRecording)
        }
    }

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        focusRingType = .default
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        updateAccessibility()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    public override var acceptsFirstResponder: Bool { true }
    public override var canBecomeKeyView: Bool { true }
    public override var intrinsicContentSize: NSSize { NSSize(width: 150, height: 22) }

    /// Starts recording (click, Space, VoiceOver press).
    public func startRecording() {
        guard isEnabled else { return }
        window?.makeFirstResponder(self)
        isRecording = true
        announce?(recordingText)
    }

    /// What the field shows and says while recording: the pre-filled suggestion or the prompt.
    var recordingText: String {
        guard let suggestionTitle, suggestion != nil else { return placeholder }
        return loc("settings.keyboard.suggestionPrefilled \(suggestionTitle)")
    }

    /// Stops recording without a result.
    public func cancelRecording() {
        isRecording = false
    }

    public override func mouseDown(with event: NSEvent) {
        if isRecording { cancelRecording() } else { startRecording() }
    }

    public override func resignFirstResponder() -> Bool {
        isRecording = false
        return super.resignFirstResponder()
    }

    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording, window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        handle(event)
        return true
    }

    public override func keyDown(with event: NSEvent) {
        guard isRecording else {
            if event.keyCode == 49 || event.keyCode == 36 { startRecording() } else { super.keyDown(with: event) }
            return
        }
        handle(event)
    }

    /// Handles a key press while recording (also the tests' entry point).
    public func handle(_ event: NSEvent) {
        guard let key = RecordedKey(event: event) else { return }
        if key.isCancel {
            cancelRecording()
            return
        }
        if let suggestion, key.chord.modifiers.isEmpty, event.keyCode == 36 || event.keyCode == 76 {
            // Return confirms the pre-filled suggestion.
            isRecording = false
            onRecord?(suggestion)
            return
        }
        isRecording = false
        if key.isClear {
            onClear?()
        } else {
            onRecord?(key)
        }
    }

    public override func accessibilityPerformPress() -> Bool {
        startRecording()
        return true
    }

    private func updateAccessibility() {
        setAccessibleName(recorderLabel)
        setAccessibilityValue(isRecording ? recordingText : displayTitle)
    }

    public override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        (isRecording ? NSColor.controlAccentColor.withAlphaComponent(0.12) : NSColor.controlBackgroundColor).setFill()
        path.fill()
        (isRecording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        path.lineWidth = 1
        path.stroke()
        let showsSuggestion = isRecording && suggestion != nil && suggestionTitle != nil
        let text = showsSuggestion ? (suggestionTitle ?? "") : (isRecording ? placeholder : displayTitle)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
            .foregroundColor: showsSuggestion ? NSColor.labelColor
                : (isRecording ? NSColor.secondaryLabelColor : (isEnabled ? NSColor.labelColor : NSColor.disabledControlTextColor)),
        ]
        let size = (text as NSString).size(withAttributes: attributes)
        let origin = NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2)
        (text as NSString).draw(at: origin, withAttributes: attributes)
    }

    public override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
    }

    public override var focusRingMaskBounds: NSRect { bounds }
}

/// ``ShortcutRecorderControl`` in SwiftUI.
struct ShortcutRecorderField: NSViewRepresentable {
    let title: String
    let placeholder: String
    let accessibilityLabel: String
    @Binding var isRecording: Bool
    var suggestion: RecordedKey?
    var suggestionTitle: String?
    var announce: ((String) -> Void)?
    let onRecord: (RecordedKey) -> Void
    let onClear: () -> Void

    func makeNSView(context: Context) -> ShortcutRecorderControl {
        let control = ShortcutRecorderControl()
        configure(control)
        return control
    }

    func updateNSView(_ control: ShortcutRecorderControl, context: Context) {
        configure(control)
        if isRecording, !control.isRecording {
            control.startRecording()
        } else if !isRecording, control.isRecording {
            control.cancelRecording()
        }
    }

    private func configure(_ control: ShortcutRecorderControl) {
        control.displayTitle = title
        control.placeholder = placeholder
        control.recorderLabel = accessibilityLabel
        control.onRecord = onRecord
        control.onClear = onClear
        control.suggestion = suggestion
        control.suggestionTitle = suggestionTitle
        control.announce = announce
        let binding = $isRecording
        control.onRecordingChange = { recording in
            // Never write the binding during a SwiftUI update pass.
            DispatchQueue.main.async {
                if binding.wrappedValue != recording { binding.wrappedValue = recording }
            }
        }
    }
}
