import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerSystem
import Foundation

// MARK: - Model

/// The state of the sheet Free Up Space in a cloud (DEV-212): counting, choosing, freeing, done.
@MainActor
public final class FreeUpCloudModel {
    /// Which files are freed.
    public enum Age: Int, CaseIterable, Sendable {
        case all = 0
        case thirtyDays = 30
        case ninetyDays = 90

        var title: String {
            switch self {
            case .all: loc("cloudSpace.age.all")
            case .thirtyDays, .ninetyDays: loc("cloudSpace.age.days \(rawValue)")
            }
        }
    }

    /// Where the sheet is.
    public enum Phase: Hashable, Sendable {
        /// Looking at the files; what was found so far.
        case counting(CloudSpaceSurvey.Tally)
        /// Waits for the user.
        case ready
        /// Works.
        case freeing(CloudSpaceSummary)
        /// Ended.
        case finished(CloudSpaceSummary)
    }

    /// The cloud.
    public let cloud: CloudProvider
    /// What the cloud has on this Mac.
    public private(set) var survey = CloudSpaceSurvey()
    /// Where the sheet is.
    public private(set) var phase: Phase = .counting(.init()) { didSet { onChange() } }
    /// Which files are freed.
    public var age: Age = .all { didSet { if age != oldValue { onChange() } } }
    /// Runs after every change.
    var onChange: () -> Void = {}

    private let service: any CloudSpaceServicing
    private let center: CloudSpaceCenter
    private let now: Date
    private var work: Task<Void, Never>?

    /// A model for a cloud; ages count from `now`.
    public init(cloud: CloudProvider, service: any CloudSpaceServicing, center: CloudSpaceCenter, now: Date = Date()) {
        self.cloud = cloud
        self.service = service
        self.center = center
        self.now = now
    }

    /// A model that shows given numbers (snapshots).
    init(cloud: CloudProvider, service: any CloudSpaceServicing, center: CloudSpaceCenter, now: Date, survey: CloudSpaceSurvey, phase: Phase) {
        (self.cloud, self.service, self.center, self.now, self.survey, self.phase) = (cloud, service, center, now, survey, phase)
    }

    /// The files that are freed with the chosen age.
    public var files: [CloudSpaceSurvey.File] {
        survey.freeableFiles(unopenedSince: age == .all ? nil : now.addingTimeInterval(-Double(age.rawValue) * 86_400))
    }

    /// The same as a number.
    public var selected: CloudSpaceSurvey.Tally { files.reduce(into: .init()) { $0.add($1.bytes) } }

    /// Looks at the cloud. Nothing is downloaded for it.
    public func count() {
        guard work == nil else { return }
        work = Task { [weak self, service, cloud] in
            let (tallies, continuation) = AsyncStream.makeStream(of: CloudSpaceSurvey.Tally.self, bufferingPolicy: .bufferingNewest(1))
            let shown = Task { [weak self] in
                for await tally in tallies {
                    self?.show(tally)
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
            let survey = try? await service.survey(service.roots(of: cloud)) { continuation.yield($0) }
            continuation.finish()
            shown.cancel()
            guard let self, let survey, !Task.isCancelled else { return }
            self.work = nil
            self.survey = survey
            self.phase = .ready
        }
    }

    private func show(_ tally: CloudSpaceSurvey.Tally) {
        if case .counting = phase { phase = .counting(tally) }
    }

    /// Frees the chosen files.
    public func free() {
        guard work == nil, case .ready = phase else { return }
        let files = files
        phase = .freeing(.init())
        work = Task { [weak self, center, cloud] in
            let summary = await center.free(files, in: cloud) { [weak self] summary in
                // Redrawing for every small file would take longer than freeing it.
                if summary.checkedCount % 5 == 0 || files.count < 50 { self?.phase = .freeing(summary) }
            }
            self?.work = nil
            self?.phase = .finished(summary)
        }
    }

    /// Stops counting or freeing. What is freed already stays freed.
    public func cancel() { work?.cancel() }

    /// Waits until counting or freeing ended (tests).
    func waitUntilIdle() async { await work?.value }

    /// Opens the app of the cloud.
    func openApp() {
        Task { [service, cloud] in _ = await service.openApp(of: cloud) }
    }
}

// MARK: - Sheet

/// Free Up Space in a cloud (DEV-212, `cloud.freeUpSpaceInCloud`): how much of the cloud is on
/// this Mac, how much of it can be freed, what stays and why, [Cancel] and [Free Up]. While it
/// works, the sheet shows the progress; at the end it says what really happened.
public final class FreeUpCloudSheet: NSObject {
    /// Announcements (set by the dialog owner).
    public var feedback: DialogFeedback = .none
    /// The model.
    public let model: FreeUpCloudModel
    /// The window.
    public let window: DialogWindow
    /// What the sheet does, then what it did.
    let explanation: NSTextField
    /// The numbers.
    let form = FormGridView(valueWidth: valueWidth)
    /// "On this Mac".
    let storedLabel = FormGridView.value(width: valueWidth)
    /// "Can be freed".
    let freeableLabel = FormGridView.value(width: valueWidth)
    /// "Stays on this Mac", with the reasons.
    let keptLabel = FormGridView.value(width: valueWidth)
    /// Which files.
    let agePopUp: NSPopUpButton
    /// The progress of counting and freeing.
    let progressBar = NSProgressIndicator()
    /// What the progress is about.
    let progressLabel: NSTextField
    /// Something the user should know: folders that could not be read, a cloud that refuses.
    let noteLabel: NSTextField
    /// [Open OneDrive].
    let openAppButton: NSButton
    /// [Free Up].
    let freeButton: DialogButton
    /// [Cancel], [Done] at the end.
    let cancelButton: DialogButton
    private let formatter: DialogFormatter
    private var session: DialogSession<Bool>?

    private static let width: CGFloat = 500
    private static let valueWidth: CGFloat = 330

    /// A sheet for a model; sizes follow the settings (D-02).
    public init(model: FreeUpCloudModel, formatter: DialogFormatter) {
        self.model = model
        self.formatter = formatter
        let width = Self.width, title = loc("cloudSpace.sheet.title \(model.cloud.displayName)")
        explanation = FormGridView.note("", width: width)
        explanation.textColor = .labelColor
        explanation.setAccessibilityIdentifier("cloudSpace.explanation")
        // Values break between letters (paths); the reasons are sentences.
        keptLabel.lineBreakMode = .byWordWrapping
        agePopUp = SheetBuilder.popUp(identifier: "cloudSpace.age", label: loc("cloudSpace.sheet.files"))
        for age in FreeUpCloudModel.Age.allCases { SheetBuilder.addItem(age.title, identifier: String(age.rawValue), to: agePopUp) }
        form.addRow("stored", label: loc("cloudSpace.sheet.stored"), value: storedLabel)
        form.addRow("freeable", label: loc("cloudSpace.sheet.freeable"), value: freeableLabel)
        form.addRow("kept", label: loc("cloudSpace.sheet.kept"), value: keptLabel)
        form.addRow("files", label: loc("cloudSpace.sheet.files"), value: agePopUp)
        progressBar.style = .bar
        progressBar.minValue = 0
        progressBar.setAccessibleName(title)
        progressBar.translatesAutoresizingMaskIntoConstraints = false
        progressBar.widthAnchor.constraint(equalToConstant: width).isActive = true
        progressLabel = SheetBuilder.note(width: width, identifier: "cloudSpace.progress")
        noteLabel = SheetBuilder.note(width: width, identifier: "cloudSpace.note")
        openAppButton = makeButton(model.cloud.openAppTitle, identifier: "cloudSpace.openApp", target: nil, action: nil)
        freeButton = DialogButton(spec: DialogButtonSpec(id: "free", title: loc("cloudSpace.sheet.free"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        let content = SheetBuilder.content([
            FormGridView.heading(title), explanation, form, progressBar, progressLabel, noteLabel,
            SheetBuilder.buttonRow([cancelButton, freeButton], leading: [openAppButton], width: width),
        ])
        window = SheetBuilder.window(content: content, title: title, cancelButton: cancelButton, initialFirstResponder: freeButton)
        super.init()
        for (control, action) in [(freeButton, #selector(freePressed)), (cancelButton, #selector(cancelPressed)), (openAppButton, #selector(openAppPressed)),
                                  (agePopUp, #selector(ageChosen))] as [(NSControl, Selector)] {
            control.target = self
            control.action = action
        }
        model.onChange = { [weak self] in self?.refresh() }
        refresh()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// Counts and shows the sheet until the user closes it; `true` when files were freed.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> Bool {
        let session = DialogSession<Bool>(window: window, host: host, placement: placement)
        self.session = session
        model.count()
        let isDone = await session.run(cancelResult: false)
        model.cancel()
        return isDone
    }

    // MARK: Texts

    private func text(_ tally: CloudSpaceSurvey.Tally) -> String {
        loc("cloudSpace.sheet.tally \(formatter.size(tally.bytes)) \(tally.count)")
    }

    /// What stays, the largest part first: "1.2 GB (3 files)\n• always kept on this device: 1.1 GB (2 files)".
    private var keptText: String {
        let parts = model.survey.kept.sorted { ($0.value.bytes, $0.key.rawValue) > ($1.value.bytes, $1.key.rawValue) }
        guard !parts.isEmpty else { return loc("cloudSpace.sheet.nothingStays") }
        let sum = parts.reduce(into: CloudSpaceSurvey.Tally()) { $0 = .init(count: $0.count + $1.value.count, bytes: $0.bytes + $1.value.bytes) }
        return ([text(sum)] + parts.map { loc("cloudSpace.sheet.reason \($0.key.text) \(text($0.value))") }).joined(separator: "\n")
    }

    /// What happened, without glossing over what did not.
    static func text(of summary: CloudSpaceSummary, cloud: CloudProvider, formatter: DialogFormatter) -> String {
        var lines: [String] = []
        if summary.freed.count > 0 {
            lines.append(loc("cloudSpace.result.freed \(formatter.size(summary.freed.bytes)) \(summary.freed.count)"))
        } else {
            lines.append(loc("cloudSpace.result.nothing"))
        }
        if summary.wasCancelled { lines.append(loc("cloudSpace.result.cancelled")) }
        for (obstacle, count) in summary.stayed.sorted(by: { ($0.value, $0.key.rawValue) > ($1.value, $1.key.rawValue) }) {
            lines.append(loc("cloudSpace.result.stayed \(count) \(obstacle.text)"))
        }
        if summary.refusedCount > 0, !summary.isStoppedByCloud {
            lines.append(loc("cloudSpace.result.refused \(summary.refusedCount) \(cloud.displayName)"))
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Updating

    private func refresh() {
        let survey = model.survey
        var isReady = false, isCounting = false, isEnded = false
        var note: String?
        var offersApp = false
        explanation.stringValue = loc("cloudSpace.sheet.explanation")
        switch model.phase {
        case .counting(let tally):
            isCounting = true
            progressBar.isIndeterminate = true
            progressBar.startAnimation(nil)
            progressLabel.stringValue = tally.count == 0 ? loc("cloudSpace.sheet.counting") : loc("cloudSpace.sheet.countingFound \(text(tally))")
        case .ready:
            isReady = true
            if survey.unreadableFolderCount > 0 { note = loc("cloudSpace.sheet.unreadable \(survey.unreadableFolderCount)") }
            if survey.kept[.unknownStatus] != nil {
                note = CloudSpaceCenter.explanation(of: .unknownStatus, cloudName: model.cloud.displayName)
                offersApp = true
            }
        case .freeing(let summary):
            let total = model.selected.count
            progressBar.isIndeterminate = false
            progressBar.maxValue = Double(max(total, 1))
            progressBar.doubleValue = Double(summary.checkedCount)
            progressLabel.stringValue = loc("cloudSpace.sheet.freeing \(formatter.size(summary.freed.bytes)) \(formatter.size(model.selected.bytes))")
        case .finished(let summary):
            isEnded = true
            explanation.stringValue = Self.text(of: summary, cloud: model.cloud, formatter: formatter)
            if summary.isStoppedByCloud {
                note = CloudSpaceCenter.explanation(of: .refused, cloudName: model.cloud.displayName)
                offersApp = true
            }
        }
        storedLabel.stringValue = text(survey.stored)
        freeableLabel.stringValue = text(survey.freeableTally(unopenedSince: nil))
        keptLabel.stringValue = keptText
        form.isHidden = !isReady
        SheetBuilder.select(String(model.age.rawValue), in: agePopUp)
        agePopUp.isEnabled = !survey.freeable.isEmpty
        progressBar.isHidden = isReady || isEnded
        progressLabel.isHidden = isReady || isEnded
        if progressBar.isHidden { progressBar.stopAnimation(nil) }
        noteLabel.stringValue = note ?? ""
        noteLabel.isHidden = note == nil
        openAppButton.isHidden = !offersApp || model.cloud.appBundleIdentifier == nil
        freeButton.isHidden = isEnded
        freeButton.isEnabled = isReady && model.selected.count > 0
        freeButton.title = isReady && model.selected.count > 0 ? loc("cloudSpace.sheet.freeAmount \(formatter.size(model.selected.bytes))") : loc("cloudSpace.sheet.free")
        cancelButton.title = isEnded ? loc("cloudSpace.sheet.done") : loc("dialog.cancel")
        SheetBuilder.fitToContent(window)
        if isReady, !isCounting { feedback.announce(loc("cloudSpace.sheet.freeableSpoken \(freeableLabel.stringValue)")) }
        if isEnded { feedback.announce(explanation.stringValue) }
    }

    // MARK: Actions

    @objc private func freePressed() { model.free() }

    @objc private func ageChosen() {
        model.age = SheetBuilder.selectedIdentifier(of: agePopUp).flatMap(Int.init).flatMap(FreeUpCloudModel.Age.init) ?? .all
    }

    @objc private func openAppPressed() { model.openApp() }

    /// [Cancel] stops the work first and shows what was done; [Done] closes.
    @objc private func cancelPressed() {
        switch model.phase {
        case .counting, .ready: session?.finish(false)
        case .freeing: model.cancel()
        case .finished(let summary): session?.finish(summary.freed.count > 0)
        }
    }
}

public extension CloudDialogs {
    /// Free Up Space in a cloud (DEV-212); `true` when files were freed. The files come from the
    /// app's service, or from `service` (snapshots).
    func freeUpSpace(in cloud: CloudProvider, app: AppModel, service: (any CloudSpaceServicing)? = nil, anchor: DialogAnchor) async -> Bool {
        guard let service = service ?? app.services.cloudSpace else { return false }
        let model = FreeUpCloudModel(cloud: cloud, service: service, center: app.cloudSpace, now: app.services.scheduler.date)
        let sheet = FreeUpCloudSheet(model: model, formatter: environment.formatter)
        sheet.feedback = DialogFeedback(environment: environment)
        environment.announce(sheet.window.title, .medium)
        return await sheet.run(host: host, placement: placement.placement(for: DialogAnchor(windowID: anchor.windowID)))
    }
}
