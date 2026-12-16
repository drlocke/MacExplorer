import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerSystem
import Foundation

/// How Blur Background ended (DEV-132).
public nonisolated enum BlurBackgroundOutcome: Hashable, Sendable {
    /// [Save as Copy]: "Name - blurred.jpg" next to the original.
    case savedCopy(URL)
    /// [Replace Original]: the original went to the Trash (Edit ▸ Undo puts it back).
    case replaced(ImageReplacement)
    /// [Cancel], or no subject was found.
    case cancelled
}

/// The Blur Background editor (DEV-132, `image.blurBackground`): the picture with a
/// Before/After switch, the intensity slider (default 50 %), [Cancel] [Replace Original…]
/// [Save as Copy] (default). An image without a subject shows "No subject was found in this
/// image." and offers only [Cancel]. Everything runs on this Mac.
public final class BlurBackgroundSheet: NSObject {
    /// Refusals and announcements (set by the dialog owner).
    public var feedback: DialogFeedback = .none
    /// The image.
    public let imageURL: URL
    /// The window.
    public let window: DialogWindow
    /// The picture (before or after).
    public let imageView = NSImageView()
    /// Before / After.
    public let beforeAfterControl: NSSegmentedControl
    /// The blur intensity, 0–100 %.
    public let intensitySlider: NSSlider
    /// "50 %".
    public let intensityLabel = NSTextField(labelWithString: "")
    /// "No subject was found in this image." or another error.
    public let problemLabel: NSTextField
    /// [Save as Copy].
    public let saveCopyButton: DialogButton
    /// [Replace Original…].
    public let replaceButton: DialogButton
    /// [Cancel].
    public let cancelButton: DialogButton
    /// The original picture.
    public private(set) var originalImage: NSImage?
    /// The blurred preview at the current intensity.
    public private(set) var blurredImage: NSImage?
    private let actions: BackgroundActions
    private let namingStyle: NameGenerator.Style
    private let formatter: DialogFormatter
    private let confirmReplace: (String) async -> Bool
    private var session: DialogSession<BlurBackgroundOutcome>?
    private var previewTask: Task<Void, Never>?
    private var isWorking = false

    /// A sheet for `url`; [Replace Original…] asks `confirmReplace` with the image name first.
    public init(image url: URL, actions: BackgroundActions, namingStyle: NameGenerator.Style, formatter: DialogFormatter,
                confirmReplace: @escaping (String) async -> Bool) {
        imageURL = url
        self.actions = actions
        self.namingStyle = namingStyle
        self.formatter = formatter
        self.confirmReplace = confirmReplace
        let width: CGFloat = 480
        beforeAfterControl = NSSegmentedControl(labels: [loc("blur.before"), loc("blur.after")], trackingMode: .selectOne, target: nil, action: nil)
        beforeAfterControl.selectedSegment = 1
        beforeAfterControl.setAccessibleName(loc("blur.preview"))
        beforeAfterControl.setAccessibilityIdentifier("blur.beforeAfter")
        intensitySlider = NSSlider(value: BackgroundActions.defaultBlurIntensity * 100, minValue: 0, maxValue: 100, target: nil, action: nil)
        intensitySlider.isContinuous = false
        intensitySlider.setAccessibleName(loc("blur.intensity").trimmingColon)
        intensitySlider.setAccessibilityIdentifier("blur.intensity")
        intensitySlider.translatesAutoresizingMaskIntoConstraints = false
        intensitySlider.widthAnchor.constraint(equalToConstant: 260).isActive = true
        intensitySlider.heightAnchor.constraint(greaterThanOrEqualToConstant: Metrics.minimumHitTarget).isActive = true
        problemLabel = SheetBuilder.note(width: width, identifier: "blur.problem")
        problemLabel.textColor = .systemRed
        saveCopyButton = DialogButton(spec: DialogButtonSpec(id: "saveCopy", title: loc("blur.saveCopy"), role: .default), target: nil, action: nil)
        replaceButton = DialogButton(spec: DialogButtonSpec(id: "replace", title: loc("blur.replace"), role: .normal), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.setAccessibleName(loc("blur.preview"))
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.widthAnchor.constraint(equalToConstant: width).isActive = true
        imageView.heightAnchor.constraint(equalToConstant: 300).isActive = true
        let title = loc("blur.title \(FileNameCodec.displayName(of: url))")
        let intensityRow = FormGridView.row([NSTextField(labelWithString: loc("blur.intensity")), intensitySlider, intensityLabel])
        let buttons = SheetBuilder.buttonRow([cancelButton, replaceButton, saveCopyButton], width: width)
        let content = SheetBuilder.content([FormGridView.heading(title), imageView, beforeAfterControl, intensityRow, problemLabel,
                                            FormGridView.note(AIActions.onDeviceNote, width: width), buttons])
        window = SheetBuilder.window(content: content, title: title, cancelButton: cancelButton, initialFirstResponder: intensitySlider)
        super.init()
        beforeAfterControl.target = self
        beforeAfterControl.action = #selector(beforeAfterChanged(_:))
        intensitySlider.target = self
        intensitySlider.action = #selector(intensityChanged(_:))
        for button in [saveCopyButton, replaceButton, cancelButton] {
            button.target = self
            button.action = #selector(buttonPressed(_:))
        }
        updateIntensityLabel()
        updateButtons()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    isolated deinit {
        previewTask?.cancel()
    }

    /// The intensity, 0…1.
    public var intensity: Double { intensitySlider.doubleValue / 100 }

    /// Shows the sheet until a choice.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> BlurBackgroundOutcome {
        let session = DialogSession<BlurBackgroundOutcome>(window: window, host: host, placement: placement)
        self.session = session
        if previewTask == nil { refreshPreview() }
        return await session.run(cancelResult: .cancelled)
    }

    /// Renders the preview at the current intensity.
    public func refreshPreview() {
        previewTask?.cancel()
        let url = imageURL
        let actions = actions
        let intensity = intensity
        previewTask = Task { [weak self] in
            if self?.originalImage == nil {
                let original = await Task.detached { NSImage(contentsOf: url) }.value
                self?.originalImage = original
            }
            do throws(ExplorerError) {
                let blurred = try await actions.blurredImage(of: url, intensity: intensity)
                guard let self, !Task.isCancelled else { return }
                self.blurredImage = NSImage(cgImage: blurred, size: .zero)
                self.problemLabel.isHidden = true
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.blurredImage = nil
                self.problemLabel.stringValue = error.underlyingDescription ?? error.message
                self.problemLabel.isHidden = false
                self.feedback.refuse(self.problemLabel.stringValue)
            }
            self?.showImage()
            self?.updateButtons()
        }
    }

    /// Waits for the preview (tests).
    public func waitForPreview() async {
        await previewTask?.value
    }

    private func showImage() {
        imageView.image = beforeAfterControl.selectedSegment == 0 ? originalImage : (blurredImage ?? originalImage)
        imageView.setAccessibilityValueDescription(beforeAfterControl.selectedSegment == 0 ? loc("blur.before") : loc("blur.after"))
    }

    private func updateIntensityLabel() {
        intensityLabel.stringValue = formatter.percent(intensity)
        intensitySlider.setAccessibilityValueDescription(intensityLabel.stringValue)
    }

    private func updateButtons() {
        let ready = blurredImage != nil && !isWorking
        saveCopyButton.isEnabled = ready
        replaceButton.isEnabled = ready
    }

    @objc private func beforeAfterChanged(_ sender: NSSegmentedControl) {
        showImage()
    }

    @objc private func intensityChanged(_ sender: NSSlider) {
        updateIntensityLabel()
        refreshPreview()
    }

    @objc private func buttonPressed(_ sender: DialogButton) {
        Task { await perform(sender.spec.id) }
    }

    /// Runs a button ("saveCopy", "replace", "cancel").
    public func perform(_ id: String) async {
        guard !isWorking else { return }
        switch id {
        case "saveCopy":
            isWorking = true
            updateButtons()
            defer {
                isWorking = false
                updateButtons()
            }
            do throws(ExplorerError) {
                let output = try await actions.saveBlurredCopy(of: imageURL, intensity: intensity, naming: namingStyle)
                session?.finish(.savedCopy(output.output))
            } catch {
                show(error)
            }
        case "replace":
            guard await confirmReplace(FileNameCodec.displayName(of: imageURL)) else { return }
            isWorking = true
            updateButtons()
            defer {
                isWorking = false
                updateButtons()
            }
            do throws(ExplorerError) {
                let replacement = try await actions.replaceWithBlurred(imageURL, intensity: intensity)
                session?.finish(.replaced(replacement))
            } catch {
                show(error)
            }
        default:
            session?.finish(.cancelled)
        }
    }

    private func show(_ error: ExplorerError) {
        problemLabel.stringValue = error.underlyingDescription ?? error.message
        problemLabel.isHidden = false
        feedback.refuse(problemLabel.stringValue)
    }
}

extension DialogCoordinator {
    /// Blur Background (DEV-132) on the anchor's window: the editor sheet; [Replace Original…]
    /// asks first and registers Edit ▸ Undo (the original comes back from the Trash).
    public func blurBackground(_ url: URL, actions: BackgroundActions = BackgroundActions(), anchor: DialogAnchor) async -> BlurBackgroundOutcome {
        let environment = environment
        let host = host
        let parent = placement.placement(for: DialogAnchor(windowID: anchor.windowID))
        var sheetWindow: NSWindow?
        let sheet = BlurBackgroundSheet(image: url, actions: actions, namingStyle: app.settings[AppSettings.Keys.filesCopyNaming], formatter: environment.formatter) { name in
            let content = AlertContent(message: loc("blur.replaceQuestion \(name)"), informativeText: loc("blur.replaceDetail"), style: .warning,
                                       buttons: [DialogButtonSpec(id: "replace", title: loc("blur.replaceConfirm"), role: .default),
                                                 DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel)])
            let placement: DialogPlacement = sheetWindow.map { .sheet(parent: $0) } ?? .applicationModal
            return await AlertRunner.run(content, environment: environment, host: host, placement: placement).buttonID == "replace"
        }
        sheetWindow = sheet.window
        sheet.feedback = DialogFeedback(environment: environment)
        currentBlurSheet = sheet
        environment.announce(sheet.window.title, .medium)
        let outcome = await sheet.run(host: host, placement: parent)
        if case .replaced(let replacement) = outcome {
            app.undo.register(Self.undoReplace(replacement, actionName: loc("blur.undoAction")), windowID: anchor.windowID)
        }
        return outcome
    }

    /// The undo of Replace Original: the original comes back from the Trash and the blurred
    /// picture goes there; its inverse replaces it again.
    static func undoReplace(_ replacement: ImageReplacement, actionName: String) -> ModelUndoStep {
        ModelUndoStep(actionName: actionName) {
            let swapped = await Task.detached { () -> ImageReplacement? in
                // No service swaps two files through the Trash; the undo moves the files the
                // Blur Background action (ExplorerSystem) itself wrote.
                let manager = FileManager.default // lint:allow undo of Replace Original swaps the action's own output and the trashed original
                let trashFolder = replacement.originalInTrash.deletingLastPathComponent()
                let blurredInTrash = trashFolder.appendingPathComponent(UUID().uuidString + "-" + replacement.url.lastPathComponent) // posix-name: lastPathComponent of the replaced file
                do {
                    try manager.moveItem(at: replacement.url, to: blurredInTrash)
                    try manager.moveItem(at: replacement.originalInTrash, to: replacement.url)
                    return ImageReplacement(url: replacement.url, originalInTrash: blurredInTrash)
                } catch {
                    Log.ui.error("Undoing Blur Background failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
                    return nil
                }
            }.value
            return swapped.map { undoReplace($0, actionName: actionName) }
        }
    }
}
