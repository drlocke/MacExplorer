import AppKit
import ExplorerCore
import Foundation

/// Another app's progress on the previewed file (MAC-G051): a browser download, a copy by
/// another app. The host builds it from the model's foreign progress (ExplorerFileSystem's
/// `ForeignProgressMonitor.Snapshot`) for the previewed item.
public struct PreviewForeignProgress: Sendable, Hashable {
    /// What the other app does with the file.
    public enum Activity: Sendable, Hashable {
        /// Downloading or receiving: "Being downloaded by another app".
        case downloading
        /// Any other publication (copying, writing): "Being written by another app".
        case writing
    }

    /// The activity.
    public var activity: Activity
    /// The completed fraction 0…1; `nil` for an indeterminate progress.
    public var fraction: Double?
    /// The publisher's description ("12 MB of 80 MB — 2 minutes remaining"), if any.
    public var additionalDescription: String?
    /// Whether the publisher can cancel.
    public var isCancellable: Bool
    /// Whether the publisher can pause and resume (Chrome publishes non-pausable progress).
    public var isPausable: Bool
    /// Whether the progress is paused now.
    public var isPaused: Bool

    /// A progress; the fraction is clamped to 0…1.
    public init(activity: Activity, fraction: Double?, additionalDescription: String? = nil, isCancellable: Bool = false,
                isPausable: Bool = false, isPaused: Bool = false) {
        self.activity = activity
        self.fraction = fraction.map { $0.isFinite ? min(max($0, 0), 1) : 0 }
        self.additionalDescription = additionalDescription.flatMap { $0.isEmpty ? nil : $0 }
        self.isCancellable = isCancellable
        self.isPausable = isPausable
        self.isPaused = isPaused
    }

    /// The activity of a publication: `Progress.FileOperationKind` downloading and receiving
    /// (AirDrop) are downloads, everything else writes.
    public static func activity(fileOperationKind: String?) -> Activity {
        switch fileOperationKind {
        case Progress.FileOperationKind.downloading.rawValue, Progress.FileOperationKind.receiving.rawValue: .downloading
        default: .writing
        }
    }

    /// The whole percentage, `nil` while indeterminate.
    public var percent: Int? { fraction.map { Int(($0 * 100).rounded(.down)) } }

    /// "Being downloaded by another app (45%)" / „Wird von einer anderen App geladen (45 %)“,
    /// without the percentage while indeterminate.
    public var text: String {
        guard let fraction else {
            return activity == .downloading ? loc("preview.foreignProgress.downloading") : loc("preview.foreignProgress.writing")
        }
        let formatter = NumberFormatter()
        formatter.numberStyle = .percent
        formatter.locale = LocalizationOverride.formattingLocale
        formatter.maximumFractionDigits = 0
        formatter.roundingMode = .down
        let percentText = formatter.string(from: NSNumber(value: fraction)) ?? "\(Int(fraction * 100))"
        return activity == .downloading ? loc("preview.foreignProgress.downloading.percent \(percentText)")
            : loc("preview.foreignProgress.writing.percent \(percentText)")
    }
}

/// A button of the foreign-progress bar.
public enum PreviewForeignProgressAction: String, Sendable, Hashable, CaseIterable {
    /// Cancels the publisher (only for cancellable progress).
    case cancel
    /// Pauses the publisher (only for pausable progress).
    case pause
    /// Resumes a paused publisher.
    case resume
}

/// The bar above the preview that shows another app's progress (MAC-G051): the text, a
/// determinate or indeterminate progress bar, the publisher's description, and Pause/Resume and
/// Cancel when the publisher offers them. A labelled group for VoiceOver.
@MainActor
final class PreviewForeignProgressView: NSView {
    let textField = PreviewUI.label("", font: .systemFont(ofSize: NSFont.smallSystemFontSize), color: .labelColor, lines: 2)
    let detailField = PreviewUI.label("", font: .systemFont(ofSize: NSFont.smallSystemFontSize), color: .secondaryLabelColor, lines: 2)
    let indicator = NSProgressIndicator()
    private(set) var pauseButton: ClosureButton!
    private(set) var cancelButton: ClosureButton!
    var onAction: ((PreviewForeignProgressAction) -> Void)?

    /// The progress shown.
    var progress: PreviewForeignProgress? {
        didSet { update() }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let effect = NSVisualEffectView()
        effect.material = .headerView
        effect.blendingMode = .withinWindow
        effect.state = .followsWindowActiveState
        addSubview(effect)
        effect.pin(to: self)
        indicator.style = .bar
        indicator.controlSize = .small
        indicator.minValue = 0
        indicator.maxValue = 1
        indicator.isDisplayedWhenStopped = true
        pauseButton = PreviewUI.button(loc("preview.foreignProgress.pause")) { [weak self] in
            guard let self, let progress = self.progress else { return }
            self.onAction?(progress.isPaused ? .resume : .pause)
        }
        cancelButton = PreviewUI.button(loc("preview.foreignProgress.cancel")) { [weak self] in self?.onAction?(.cancel) }
        for button in [pauseButton!, cancelButton!] { button.controlSize = .small }
        let buttons = NSStackView(views: [PreviewUI.spacer(), pauseButton, cancelButton])
        buttons.orientation = .horizontal
        buttons.spacing = 6
        let stack = NSStackView(views: [textField, indicator, detailField, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.detachesHiddenViews = true
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
        for view in [indicator, buttons] {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -20).isActive = true
        }
        addSubview(stack)
        stack.pin(to: self)
        let separator = NSBox()
        separator.boxType = .separator
        addSubview(separator)
        separator.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        update()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private func update() {
        guard let progress else {
            indicator.stopAnimation(nil)
            return
        }
        let text = progress.text
        textField.stringValue = text
        setAccessibilityLabel(text)
        if let fraction = progress.fraction {
            indicator.stopAnimation(nil)
            indicator.isIndeterminate = false
            indicator.doubleValue = fraction
        } else {
            indicator.isIndeterminate = true
            indicator.startAnimation(nil)
        }
        indicator.setAccessibilityLabel(text)
        detailField.stringValue = progress.additionalDescription ?? ""
        detailField.isHidden = progress.additionalDescription == nil
        pauseButton.title = progress.isPaused ? loc("preview.foreignProgress.resume") : loc("preview.foreignProgress.pause")
        pauseButton.isHidden = !progress.isPausable
        cancelButton.isHidden = !progress.isCancellable
        pauseButton.superview?.isHidden = !progress.isPausable && !progress.isCancellable
    }
}
