import AppKit
import ExplorerDesign
import ExplorerModel
import Foundation

/// One job of the File Operations window (OPS-041, OPS-042, A11Y-G012): the headline with the
/// source and destination names as links (each opens a new tab), the status line, the progress
/// bar, Pause/Resume, Cancel and Start Now, the error the job waits on (warning glyph, text,
/// Skip / Try Again), More details (current item, time and items remaining, speed and the
/// speed graph) and the summary of a finished job.
///
/// The row is a VoiceOver group labelled with the headline; it can take keyboard focus, so ⎋
/// and Space in the window act on it.
public final class FileOperationRowView: NSView, DialogTextScaleObserving {
    /// The job.
    public let jobID: UUID
    /// The row shown.
    public private(set) var row: FileOperationRow
    /// The headline.
    public private(set) var headlineLabel: LinkLabel
    /// The status line.
    public let statusLabel = NSTextField(labelWithString: "")
    /// The bar.
    public let progressBar = OperationProgressBar(frame: NSRect(x: 0, y: 0, width: 400, height: OperationProgressBar.height))
    /// Pause / Resume.
    public let pauseButton: AccessibleButton
    /// Cancel.
    public let cancelButton: AccessibleButton
    /// Start Now (waiting for admission).
    public let startNowButton: NSButton
    /// [Resume] of a cancelled copy (OPS-G012).
    public let resumeCopyButton: NSButton
    /// The More details lines.
    public let currentItemLabel = NSTextField(labelWithString: "")
    public let timeRemainingLabel = NSTextField(labelWithString: "")
    public let itemsRemainingLabel = NSTextField(labelWithString: "")
    public let speedLabel = NSTextField(labelWithString: "")
    /// The speed graph.
    public let speedGraph: SpeedGraphView
    /// The details block.
    public let detailsStack = NSStackView()
    /// The error the job waits on (A11Y-G012): glyph, text and buttons.
    public let errorRow = NSStackView()
    /// The error text.
    public let errorLabel = NSTextField(wrappingLabelWithString: "")
    /// The row's error buttons (Skip, Try Again), by sheet button identifier.
    public private(set) var errorButtons: [String: NSButton] = [:]
    /// Called with a pressed error button.
    public var onErrorButton: ((UUID, String) -> Void)?
    private let errorGlyph = NSImageView()
    /// The glyph and the text of the error.
    private let errorLine = NSStackView()
    private let errorButtonStack = NSStackView()
    /// The summary of a finished job.
    public private(set) var summaryView: OperationSummaryView?
    /// "Close" of a finished row's summary.
    public let dismissButton: AccessibleButton
    /// The throttled VoiceOver value (A11Y-G012).
    public private(set) var accessibilityThrottle = ProgressAccessibilityThrottle()
    /// Called for the row's actions.
    public var onPause: ((UUID) -> Void)?
    public var onResume: ((UUID) -> Void)?
    public var onCancel: ((UUID) -> Void)?
    public var onStartNow: ((UUID) -> Void)?
    /// [Resume] of a cancelled copy (OPS-G012).
    public var onResumeCopy: ((UUID) -> Void)?
    public var onDismiss: ((UUID) -> Void)?
    public var onFocus: ((UUID) -> Void)?
    public var onOpenFolder: ((URL) -> Void)?
    /// Summary actions.
    public var onShowItems: ((OperationSummary) -> Void)?
    public var onCopyList: ((OperationSummary, IndexSet?) -> Void)?
    public var onSaveReport: ((OperationSummary) -> Void)?
    public var onOpenDiskUtility: (() -> Void)?
    /// Whether Show in MacExplorer is available.
    public var canShowItems = false
    private let clock: () -> TimeInterval
    private let mainStack = NSStackView()
    private let headlineRow = NSStackView()
    private let environment: AccessibilityEnvironment
    private var showsDetails: Bool
    private var hasFocus = false

    /// The width of a row's content.
    public static let contentWidth: CGFloat = 440

    /// A row for `row`; `clock` is the model's monotonic time (accessibility throttle).
    public init(row: FileOperationRow, showsDetails: Bool, environment: AccessibilityEnvironment, clock: @escaping () -> TimeInterval) {
        jobID = row.id
        self.row = row
        self.showsDetails = showsDetails
        self.environment = environment
        self.clock = clock
        headlineLabel = LinkLabel(text: row.headline, links: [], font: .systemFont(ofSize: NSFont.systemFontSize), color: .labelColor,
                                  width: Self.contentWidth - 90)
        pauseButton = AccessibleButton(symbolName: "pause.fill", label: AccessibleControlLabel(label: loc("ops.progress.pause"), help: row.pauseHelp))
        cancelButton = AccessibleButton(symbolName: "xmark.circle.fill", label: AccessibleControlLabel(label: loc("ops.progress.cancel"), help: row.cancelHelp))
        dismissButton = AccessibleButton(symbolName: "xmark", label: AccessibleControlLabel(label: loc("ops.progress.dismiss")))
        startNowButton = NSButton(title: loc("ops.progress.startNow"), target: nil, action: nil)
        resumeCopyButton = NSButton(title: loc("ops.progress.resume"), target: nil, action: nil)
        speedGraph = SpeedGraphView(data: SpeedGraphData(samples: row.speedSamples, currentSpeed: row.bytesPerSecond, speedText: row.speedText))
        super.init(frame: NSRect(x: 0, y: 0, width: Self.contentWidth, height: 60))
        translatesAutoresizingMaskIntoConstraints = false
        for button in [pauseButton, cancelButton, dismissButton] {
            button.environment = environment
            button.target = self
        }
        pauseButton.action = #selector(pausePressed(_:))
        cancelButton.action = #selector(cancelPressed(_:))
        dismissButton.action = #selector(dismissPressed(_:))
        startNowButton.bezelStyle = .push
        startNowButton.controlSize = .small
        startNowButton.target = self
        startNowButton.action = #selector(startNowPressed(_:))
        resumeCopyButton.bezelStyle = .push
        resumeCopyButton.controlSize = .small
        resumeCopyButton.target = self
        resumeCopyButton.action = #selector(resumeCopyPressed(_:))
        resumeCopyButton.isHidden = true
        resumeCopyButton.setAccessibilityIdentifier("progress.resumeCopy.\(row.id.uuidString)")
        pauseButton.setAccessibilityIdentifier("progress.pause.\(row.id.uuidString)")
        cancelButton.setAccessibilityIdentifier("progress.cancel.\(row.id.uuidString)")

        headlineRow.orientation = .horizontal
        headlineRow.alignment = .top
        headlineRow.spacing = 4
        headlineRow.addView(headlineLabel, in: .leading)
        headlineRow.addView(pauseButton, in: .trailing)
        headlineRow.addView(cancelButton, in: .trailing)
        headlineRow.addView(dismissButton, in: .trailing)
        statusLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        statusLabel.textColor = .secondaryLabelColor
        let statusRow = NSStackView()
        statusRow.orientation = .horizontal
        statusRow.addView(statusLabel, in: .leading)
        statusRow.addView(startNowButton, in: .trailing)
        statusRow.addView(resumeCopyButton, in: .trailing)
        for label in [currentItemLabel, timeRemainingLabel, itemsRemainingLabel, speedLabel] {
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            label.textColor = .secondaryLabelColor
            label.lineBreakMode = .byTruncatingMiddle
            detailsStack.addArrangedSubview(label)
        }
        detailsStack.addArrangedSubview(speedGraph)
        detailsStack.orientation = .vertical
        detailsStack.alignment = .leading
        detailsStack.spacing = 2
        detailsStack.setCustomSpacing(6, after: speedLabel)

        mainStack.orientation = .vertical
        mainStack.alignment = .leading
        mainStack.spacing = 4
        mainStack.edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        errorGlyph.image = SymbolCatalog.image("exclamationmark.triangle.fill", accessibilityDescription: loc("accessibility.fileOperations.errorGlyph"))
        errorGlyph.contentTintColor = .systemRed
        errorGlyph.hideFromAccessibility()
        errorLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        errorLabel.textColor = .labelColor
        errorLabel.preferredMaxLayoutWidth = Self.contentWidth - 200
        errorLabel.setAccessibilityIdentifier("progress.error.\(row.id.uuidString)")
        errorButtonStack.orientation = .horizontal
        errorButtonStack.spacing = 6
        errorLine.orientation = .horizontal
        errorLine.alignment = .centerY
        errorLine.spacing = 6
        errorLine.addView(errorGlyph, in: .leading)
        errorLine.addView(errorLabel, in: .leading)
        errorRow.orientation = .horizontal
        errorRow.alignment = .centerY
        errorRow.spacing = 6
        errorRow.addView(errorLine, in: .leading)
        errorRow.addView(errorButtonStack, in: .trailing)
        errorRow.isHidden = true
        mainStack.addArrangedSubview(headlineRow)
        mainStack.addArrangedSubview(statusRow)
        mainStack.addArrangedSubview(progressBar)
        mainStack.addArrangedSubview(errorRow)
        mainStack.addArrangedSubview(detailsStack)
        addSubview(mainStack)
        let inner = Self.contentWidth - 20
        NSLayoutConstraint.activate([
            mainStack.leadingAnchor.constraint(equalTo: leadingAnchor),
            mainStack.trailingAnchor.constraint(equalTo: trailingAnchor),
            mainStack.topAnchor.constraint(equalTo: topAnchor),
            mainStack.bottomAnchor.constraint(equalTo: bottomAnchor),
            widthAnchor.constraint(equalToConstant: Self.contentWidth),
            headlineRow.widthAnchor.constraint(equalToConstant: inner),
            statusRow.widthAnchor.constraint(equalToConstant: inner),
            progressBar.widthAnchor.constraint(equalToConstant: inner),
            errorRow.widthAnchor.constraint(equalToConstant: inner),
            speedGraph.widthAnchor.constraint(equalToConstant: inner),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityIdentifier(AccessibilityIdentifier.progressRow(row.id.uuidString))
        focusRingType = .default
        progressBar.reducesMotion = environment.reducesMotion
        update(row, showsDetails: showsDetails)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// Shows a new state of the job.
    public func update(_ row: FileOperationRow, showsDetails: Bool) {
        let headlineChanged = row.headline != self.row.headline || row.destinationFolder != self.row.destinationFolder
            || row.sourceFolder != self.row.sourceFolder
        let errorChanged = row.pendingError != self.row.pendingError
        self.row = row
        if errorChanged || errorRow.isHidden == (row.pendingError != nil) { updateError() }
        self.showsDetails = showsDetails
        if headlineChanged || headlineLabel.string.isEmpty { rebuildHeadline() }
        setAccessibleName(row.headline)
        statusLabel.stringValue = row.statusText
        progressBar.fraction = row.isFinished ? (row.summary == nil ? 1 : nil) : row.fraction
        progressBar.tint = row.tint
        progressBar.isHidden = row.isFinished
        progressBar.reducesMotion = environment.reducesMotion
        progressBar.showsTrackBorder = environment.increasesContrast
        let phaseKey = [row.canResume ? "paused" : "running", row.isWaitingForUser ? "waiting" : "", row.isFinished ? "done" : ""].joined()
        if accessibilityThrottle.offer(value: row.accessibilityValue, percent: row.percent, phaseKey: phaseKey, at: clock()),
           let value = accessibilityThrottle.value {
            progressBar.setValueDescription(value, percent: row.percent)
        }

        pauseButton.isHidden = !(row.canPause || row.canResume)
        let pauseSymbol = row.canResume ? "play.fill" : "pause.fill"
        pauseButton.image = SymbolCatalog.image(pauseSymbol, accessibilityDescription: nil)
        pauseButton.controlLabel = row.canResume
            ? AccessibleControlLabel(label: loc("ops.progress.resume"), help: row.resumeHelp)
            : AccessibleControlLabel(label: loc("ops.progress.pause"), help: row.pauseHelp)
        cancelButton.isHidden = !row.canCancel
        cancelButton.controlLabel = AccessibleControlLabel(label: loc("ops.progress.cancel"), help: row.cancelHelp)
        startNowButton.isHidden = !row.canStartNow
        resumeCopyButton.isHidden = !row.canResumeCopy
        resumeCopyButton.toolTip = row.resumeHelp
        resumeCopyButton.setAccessibilityHelp(row.resumeHelp)
        dismissButton.isHidden = !(row.isFinished && (row.summary != nil || row.canResumeCopy))

        let details = showsDetails && !row.isFinished
        detailsStack.isHidden = !details
        if details {
            set(currentItemLabel, row.currentItemText, accessibility: row.currentItemAccessibilityText)
            set(timeRemainingLabel, row.timeRemainingText)
            set(itemsRemainingLabel, row.itemsRemainingText)
            set(speedLabel, row.speedText)
            speedGraph.update(SpeedGraphData(samples: row.speedSamples, currentSpeed: row.bytesPerSecond, speedText: row.speedText))
            speedGraph.isHidden = row.speedSamples.isEmpty
        }

        if let summary = row.summary {
            if let summaryView {
                summaryView.show(summary)
            } else {
                let view = OperationSummaryView(summary: summary, canShowItems: canShowItems)
                view.onShow = { [weak self] in
                    guard let self, let summary = self.row.summary else { return }
                    self.onShowItems?(summary)
                }
                view.onCopy = { [weak self] rows in
                    guard let self, let summary = self.row.summary else { return }
                    self.onCopyList?(summary, rows)
                }
                view.onSave = { [weak self] in
                    guard let self, let summary = self.row.summary else { return }
                    self.onSaveReport?(summary)
                }
                view.onDiskUtility = { [weak self] in self?.onOpenDiskUtility?() }
                mainStack.addArrangedSubview(view)
                view.widthAnchor.constraint(equalToConstant: Self.contentWidth - 20).isActive = true
                summaryView = view
            }
        } else if let summaryView {
            summaryView.removeFromSuperview()
            self.summaryView = nil
        }
    }

    /// Re-applies the Show in MacExplorer availability.
    public func setCanShowItems(_ can: Bool) {
        canShowItems = can
        summaryView?.showButton.isHidden = !can
    }

    private func set(_ label: NSTextField, _ text: String?, accessibility: String? = nil) {
        label.stringValue = text ?? ""
        label.isHidden = text == nil
        label.setAccessibleName(accessibility)
    }

    /// Shows or hides the error the job waits on with its buttons (A11Y-G012).
    private func updateError() {
        guard let error = row.pendingError else {
            errorRow.isHidden = true
            errorLabel.stringValue = ""
            return
        }
        errorLabel.stringValue = error.text
        errorLabel.setAccessibleName(loc("accessibility.fileOperations.error \(error.text)"))
        for view in errorButtonStack.arrangedSubviews { errorButtonStack.removeView(view) }
        errorButtons = [:]
        for spec in error.buttons {
            let button = NSButton(title: spec.title, target: self, action: #selector(errorButtonPressed(_:)))
            button.bezelStyle = .push
            button.controlSize = .small
            button.identifier = NSUserInterfaceItemIdentifier(spec.id)
            button.setAccessibilityIdentifier("progress.error.\(spec.id).\(row.id.uuidString)")
            errorButtonStack.addArrangedSubview(button)
            errorButtons[spec.id] = button
        }
        errorRow.isHidden = false
        arrangeError()
    }

    /// The error text keeps at least about ten characters next to the buttons; when the
    /// buttons leave less (German, the app text size: A11Y-G083), they move below the text, and
    /// when they are wider than the row, below each other.
    private func arrangeError() {
        let inner = Self.contentWidth - 20
        errorButtonStack.orientation = .horizontal
        errorButtonStack.alignment = .centerY
        if errorButtonStack.fittingSize.width > inner {
            errorButtonStack.orientation = .vertical
            errorButtonStack.alignment = .leading
        }
        let glyph = errorGlyph.intrinsicContentSize.width + errorLine.spacing
        let buttons = errorButtons.isEmpty ? 0 : errorButtonStack.fittingSize.width + errorRow.spacing
        let besideButtons = inner - glyph - buttons
        let minimum = max(120, ceil((errorLabel.font?.pointSize ?? NSFont.smallSystemFontSize) * 10))
        if besideButtons >= minimum {
            errorRow.orientation = .horizontal
            errorRow.alignment = .centerY
            errorLabel.preferredMaxLayoutWidth = floor(besideButtons)
        } else {
            errorRow.orientation = .vertical
            errorRow.alignment = .leading
            errorLabel.preferredMaxLayoutWidth = floor(inner - glyph)
        }
        errorLabel.invalidateIntrinsicContentSize()
    }

    /// The fonts have the app text size now: the error is arranged for them.
    public func dialogTextScaleDidChange(to factor: Double) {
        arrangeError()
    }

    @objc private func errorButtonPressed(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        onErrorButton?(jobID, id)
    }

    private func rebuildHeadline() {
        var links: [(range: NSRange, url: URL)] = []
        if onOpenFolder != nil {
            let ranges = ConflictTexts.linkRanges(in: row.headline, source: row.sourceName, destination: row.destinationName)
            if let folder = row.sourceFolder, let range = ranges.source { links.append((range, folder)) }
            if let folder = row.destinationFolder, let range = ranges.destination { links.append((range, folder)) }
        }
        let label = LinkLabel(text: row.headline, links: links, font: .systemFont(ofSize: NSFont.systemFontSize), color: .labelColor,
                              width: Self.contentWidth - 90)
        label.onLink = { [weak self] url in self?.onOpenFolder?(url) }
        headlineRow.removeView(headlineLabel)
        headlineRow.insertView(label, at: 0, in: .leading)
        headlineLabel = label
    }

    /// Re-creates the headline links after ``onOpenFolder`` was installed.
    public func refreshLinks() { rebuildHeadline() }

    // MARK: Focus (⎋ and Space act on the focused row)

    public override var acceptsFirstResponder: Bool { true }

    public override func becomeFirstResponder() -> Bool {
        hasFocus = true
        onFocus?(jobID)
        noteFocusRingMaskChanged()
        return true
    }

    public override func resignFirstResponder() -> Bool {
        hasFocus = false
        noteFocusRingMaskChanged()
        return true
    }

    public override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        super.mouseDown(with: event)
    }

    public override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 6, yRadius: 6).fill()
    }

    public override var focusRingMaskBounds: NSRect { bounds }

    // MARK: Actions

    @objc private func pausePressed(_ sender: Any?) {
        if row.canResume { onResume?(jobID) } else { onPause?(jobID) }
    }

    @objc private func cancelPressed(_ sender: Any?) { onCancel?(jobID) }
    @objc private func startNowPressed(_ sender: Any?) { onStartNow?(jobID) }
    @objc private func resumeCopyPressed(_ sender: Any?) { onResumeCopy?(jobID) }
    @objc private func dismissPressed(_ sender: Any?) { onDismiss?(jobID) }
}
