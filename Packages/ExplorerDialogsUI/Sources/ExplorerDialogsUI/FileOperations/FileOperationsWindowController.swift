import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation
import os

/// The app-wide File Operations window (OPS-041 … OPS-044, OPS-047, OPS-052, OPS-G034,
/// A11Y-G012): one row per job bound to `FileOperationCenter`.
///
/// - It appears by itself only for a job that still runs 1.0 s after it was submitted (fast
///   operations never flash a window) and without taking keyboard focus from the file list.
/// - Closing only hides it; jobs continue; `window.fileOperations` shows it again
///   (``toggleWindow()``). New jobs show it again after the delay; jobs that were running when
///   the user closed it do not.
/// - It hides itself when every row has finished; rows with a summary stay (OPS-G034).
/// - ⎋ cancels the focused job (moves ask "Stop moving?"), Space pauses or resumes it.
/// - The list scrolls; the window is at most 60 % of the screen height (OPS-043).
/// - It is the sheet parent of job decisions (``OperationsWindowProviding``).
public final class FileOperationsWindowController: NSWindowController, OperationsWindowProviding {
    /// The delay before the window appears (OPS-041).
    public static let showDelay: TimeInterval = 1.0
    /// The largest share of the screen height (OPS-043).
    public static let maximumScreenShare: CGFloat = 0.6

    /// The state.
    public let model: FileOperationsModel
    /// The window.
    public let panel: DialogWindow
    /// The row views by job.
    public private(set) var rowViews: [UUID: FileOperationRowView] = [:]
    /// The rows in order.
    public private(set) var orderedJobIDs: [UUID] = []
    /// "More details" / "Fewer details": one disclosure row (triangle and title).
    public let moreDetails: DisclosureRow
    /// The triangle of More details.
    public var moreDetailsDisclosure: NSButton { moreDetails.triangle }
    /// The title next to the triangle.
    public var moreDetailsTitle: NSButton { moreDetails.titleButton }
    /// The host of the "Stop moving?" alert.
    public var host: any DialogPresentationHost
    /// Where Save Report… writes.
    public var reportDestination: any ReportDestinationChoosing = SavePanelReportDestination()
    /// The number of times the window appeared by itself (tests).
    public private(set) var automaticShowCount = 0
    /// Orders the window in and out.
    public let windowPresenter: any WindowPresenting
    /// "Recent activity": the last status-bar messages (A11Y-G065).
    public let activityDisclosure: DisclosureRow
    /// The messages of the activity section, newest first.
    public let activityStack = NSStackView()

    private let environment: DialogEnvironment
    private let listStack = NSStackView()
    private let scrollView = NSScrollView()
    private var tracker: ObservationTracker?
    private var showWork: [UUID: ScheduledWork] = [:]
    private var scheduledJobs: Set<UUID> = []
    private var hiddenByUser: Set<UUID> = []
    private var isClosingProgrammatically = false
    private var activityTracker: ObservationTracker?
    private var shownActivity: [FileOperationsModel.ActivityEntry] = []
    private let footer: NSStackView
    private let activitySection: NSStackView
    /// Whether the user opened the window (Window ▸ File Operations): it then stays open
    /// without rows and shows the activity section.
    private var isShownByUser = false

    /// A controller over `center`; `host` shows the "Stop moving?" alert, `windowPresenter` orders
    /// the window in and out.
    public init(center: FileOperationCenter, environment: DialogEnvironment, host: any DialogPresentationHost,
                windowPresenter: any WindowPresenting = AppKitWindowPresenter()) {
        model = FileOperationsModel(center: center, environment: environment)
        self.environment = environment
        self.host = host
        self.windowPresenter = windowPresenter
        listStack.orientation = .vertical
        listStack.alignment = .leading
        listStack.spacing = 0
        listStack.translatesAutoresizingMaskIntoConstraints = false
        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(listStack)
        NSLayoutConstraint.activate([
            listStack.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            listStack.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            listStack.topAnchor.constraint(equalTo: document.topAnchor),
            listStack.bottomAnchor.constraint(equalTo: document.bottomAnchor),
        ])
        scrollView.documentView = document
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        document.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor).isActive = true

        moreDetails = DisclosureRow(title: loc("dialog.moreDetails"), identifier: "fileOperations.moreDetails")
        footer = NSStackView(views: [moreDetails])
        footer.orientation = .horizontal
        footer.spacing = 4
        footer.edgeInsets = NSEdgeInsets(top: 6, left: 12, bottom: 8, right: 12)
        activityDisclosure = DisclosureRow(title: loc("ops.progress.activity"), identifier: "fileOperations.activity")
        activityStack.orientation = .vertical
        activityStack.alignment = .leading
        activityStack.spacing = 2
        activityStack.isHidden = true
        activityStack.setAccessibilityElement(true)
        activityStack.setAccessibilityRole(.list)
        activityStack.setAccessibleName(loc("ops.progress.activity"))
        activityStack.setAccessibilityIdentifier("fileOperations.activity.list")
        activitySection = NSStackView(views: [activityDisclosure, activityStack])
        activitySection.orientation = .vertical
        activitySection.alignment = .leading
        activitySection.spacing = 4
        activitySection.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 8, right: 12)

        let content = NSStackView(views: [scrollView, footer, activitySection])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 0
        content.translatesAutoresizingMaskIntoConstraints = false
        scrollView.widthAnchor.constraint(equalToConstant: FileOperationRowView.contentWidth).isActive = true
        let container = NSView(frame: NSRect(x: 0, y: 0, width: FileOperationRowView.contentWidth, height: 160))
        container.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            content.topAnchor.constraint(equalTo: container.topAnchor),
            content.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        panel = DialogWindow(contentView: container, title: loc("ops.progress.windowTitle"), styleMask: [.titled, .closable, .miniaturizable])
        panel.setAccessibilitySubrole(.standardWindow)
        panel.isExcludedFromWindowsMenu = false
        panel.animationBehavior = .utilityWindow
        panel.identifier = NSUserInterfaceItemIdentifier("fileOperations")
        panel.center()
        super.init(window: panel)
        panel.delegate = self
        panel.keyHandler = { [weak self] key in self?.handle(key) ?? false }
        moreDetails.onToggle = { [weak self] expanded in
            guard let self else { return }
            self.model.showsMoreDetails = expanded
            self.update()
        }
        activityDisclosure.onToggle = { [weak self] expanded in
            self?.activityStack.isHidden = !expanded
            self?.resize()
        }
        activityTracker = ObservationTracker.track { [weak self] in
            guard let self else { return }
            self.model.recordFeedback(self.environment.feedbackMessages(), at: Date())
        }
        tracker = ObservationTracker.track { [weak self] in self?.update() }
        environment.textScaling.register(panel, sizing: .keep)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    isolated deinit {
        tracker?.invalidate()
        activityTracker?.invalidate()
        for work in showWork.values { work.cancel() }
    }

    /// The frame autosave name of the window.
    public static let frameAutosaveName = "MacExplorer.FileOperations"

    /// Remembers the window position across launches (called by the composition root; tests
    /// leave it off so they write no defaults).
    public func enableFrameAutosave() {
        panel.setFrameAutosaveName(Self.frameAutosaveName)
    }

    // MARK: OperationsWindowProviding

    public var operationsWindow: NSWindow { panel }
    public var isOperationsWindowVisible: Bool { windowPresenter.isVisible(panel) }

    public func showOperationsWindowForDecision() {
        update()
        windowPresenter.orderFront(panel, makeKey: environment.isApplicationActive())
    }

    // MARK: Showing (Window ▸ File Operations, status bar activity item)

    /// Shows the window and makes it key (`window.fileOperations`, PANE-104).
    public func showWindowFromCommand() {
        hiddenByUser.removeAll()
        isShownByUser = true
        update()
        windowPresenter.orderFront(panel, makeKey: true)
    }

    /// Shows or hides the window (the toggle `window.fileOperations`).
    public func toggleWindow() {
        if isShown { closeWindow() } else { showWindowFromCommand() }
    }

    /// Hides the window like its close button: the jobs continue, and the jobs running now do
    /// not bring it back (OPS-041).
    public func closeWindow() {
        isShownByUser = false
        hiddenByUser.formUnion(model.center.activeJobs.map(\.id))
        windowPresenter.orderOut(panel)
    }

    /// Whether the window is on screen (the menu item's check mark).
    public var isShown: Bool { windowPresenter.isVisible(panel) }

    // MARK: Updating

    /// Brings rows, title, subtitle, the automatic show and the automatic hide up to date. Runs
    /// on every change of the center (ObservationTracker).
    public func update() {
        let rows = model.rows
        let showsDetails = model.showsMoreDetails
        let ids = rows.map(\.id)
        for id in rowViews.keys where !ids.contains(id) {
            rowViews[id]?.removeFromSuperview()
            rowViews[id] = nil
        }
        for (index, row) in rows.enumerated() {
            if let view = rowViews[row.id] {
                view.update(row, showsDetails: showsDetails)
                // A rebuilt headline or error row keeps the app text size (A11Y-G081).
                environment.textScaling.prepare(view)
            } else {
                let view = makeRowView(row, showsDetails: showsDetails)
                rowViews[row.id] = view
                listStack.insertArrangedSubview(view, at: min(index, listStack.arrangedSubviews.count))
            }
        }
        orderedJobIDs = ids
        panel.subtitle = model.subtitle ?? ""
        moreDetails.show(expanded: showsDetails)
        let detailsTitle = showsDetails ? loc("dialog.fewerDetails") : loc("dialog.moreDetails")
        if moreDetails.title != detailsTitle { moreDetails.setTitle(detailsTitle) }
        updateActivity()
        scheduleAutomaticShow()
        resize()
        if !model.hasRows, isShown, panel.attachedSheet == nil, !isShownByUser {
            isClosingProgrammatically = true
            windowPresenter.orderOut(panel)
            isClosingProgrammatically = false
        }
    }

    private func makeRowView(_ row: FileOperationRow, showsDetails: Bool) -> FileOperationRowView {
        let scheduler = environment.scheduler
        let view = FileOperationRowView(row: row, showsDetails: showsDetails, environment: environment.accessibility, clock: { scheduler.now })
        environment.textScaling.register(view)
        view.onPause = { [weak self] in self?.model.pause($0) }
        view.onErrorButton = { [weak self] id, button in self?.model.answerError(of: id, buttonID: button) }
        view.onResume = { [weak self] in self?.model.resume($0) }
        view.onCancel = { [weak self] in self?.model.cancel($0) }
        view.onStartNow = { [weak self] in self?.model.startNow($0) }
        view.onResumeCopy = { [weak self] id in
            Task { [weak self] in
                await self?.model.resumeCopy(id)
                self?.update()
            }
        }
        view.onDismiss = { [weak self] in
            self?.model.dismissSummary($0)
            self?.update()
        }
        view.onFocus = { [weak self] in self?.model.focusedJobID = $0 }
        if let openFolder = environment.openFolder {
            view.onOpenFolder = openFolder
            view.refreshLinks()
        }
        view.setCanShowItems(environment.showItems != nil)
        view.onShowItems = { [weak self] summary in self?.environment.showItems?(summary.itemURLs) }
        view.onCopyList = { [weak self] summary, rows in self?.model.copyList(of: summary, rows: rows) }
        view.onSaveReport = { [weak self] summary in
            guard let self else { return }
            Task { await self.saveReport(summary) }
        }
        view.onOpenDiskUtility = { [weak self] in self?.environment.systemActions.openDiskUtility() }
        return view
    }

    private func scheduleAutomaticShow() {
        let scheduler = environment.scheduler
        for job in model.center.activeJobs where !scheduledJobs.contains(job.id) && !job.origin.isAutomatic {
            scheduledJobs.insert(job.id)
            let delay = max(0, job.submittedAt + Self.showDelay - scheduler.now)
            let id = job.id
            showWork[id] = scheduler.schedule(after: delay) { [weak self] in self?.showAutomatically(for: id) }
        }
        let active = Set(model.center.activeJobs.map(\.id))
        for id in Array(showWork.keys) where !active.contains(id) {
            showWork.removeValue(forKey: id)?.cancel()
        }
    }

    private func showAutomatically(for id: UUID) {
        showWork[id] = nil
        guard let job = model.center.job(id), !job.isFinished, !job.origin.isAutomatic, !hiddenByUser.contains(id), !isShown else { return }
        automaticShowCount += 1
        resize()
        // Never takes keyboard focus from the browser window (A11Y-G012).
        windowPresenter.orderFront(panel, makeKey: false)
    }

    private func resize() {
        guard let container = panel.contentView else { return }
        container.layoutSubtreeIfNeeded()
        let listHeight = listStack.fittingSize.height
        let screenHeight = (panel.screen ?? NSScreen.main)?.visibleFrame.height ?? 900
        let maximum = screenHeight * Self.maximumScreenShare
        let footerHeight = footer.fittingSize.height + activitySection.fittingSize.height
        let height = min(max(listHeight, 60) + footerHeight, maximum)
        let size = NSSize(width: FileOperationRowView.contentWidth, height: height)
        let current = panel.contentRect(forFrameRect: panel.frame)
        if current.size != size {
            // Grow and shrink from the top edge, so the rows under the title bar stay in place.
            let target = panel.frameRect(forContentRect: NSRect(origin: .zero, size: size))
            var frame = panel.frame
            frame.origin.y += frame.height - target.height
            frame.size = target.size
            panel.setFrame(frame, display: isShown)
        }
        scrollView.hasVerticalScroller = listHeight + footerHeight > maximum
    }

    /// Shows the recent status-bar messages (A11Y-G065), newest first.
    private func updateActivity() {
        let entries = model.activity
        guard entries != shownActivity else { return }
        shownActivity = entries
        for view in activityStack.arrangedSubviews { activityStack.removeView(view) }
        let formatter = environment.formatter
        if entries.isEmpty {
            let empty = NSTextField(labelWithString: loc("ops.progress.activity.empty"))
            empty.textColor = .secondaryLabelColor
            empty.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            activityStack.addArrangedSubview(empty)
        }
        for entry in entries {
            let time = entry.date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(formatter.locale))
            let label = NSTextField(wrappingLabelWithString: loc("ops.progress.activity.entry \(time) \(entry.text)"))
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            label.preferredMaxLayoutWidth = FileOperationRowView.contentWidth - 60
            label.textColor = .labelColor
            label.setAccessibilityIdentifier("fileOperations.activity.\(entry.id.uuidString)")
            var views: [NSView] = []
            if entry.kind == .error {
                let glyph = NSImageView(image: SymbolCatalog.image("exclamationmark.triangle.fill", accessibilityDescription: nil))
                glyph.contentTintColor = .systemOrange
                glyph.hideFromAccessibility()
                views.append(glyph)
                label.setAccessibleName(loc("accessibility.fileOperations.error \(label.stringValue)"))
            }
            views.append(label)
            let row = NSStackView(views: views)
            row.orientation = .horizontal
            row.spacing = 4
            activityStack.addArrangedSubview(row)
        }
        environment.textScaling.prepare(activityStack)
    }

    /// The window's content height limit for the current screen.
    public var maximumContentHeight: CGFloat {
        ((panel.screen ?? NSScreen.main)?.visibleFrame.height ?? 900) * Self.maximumScreenShare
    }

    // MARK: Keys (Appendix A §3.3, scope OP)

    private func handle(_ key: DialogKey) -> Bool {
        switch key {
        case .cancel:
            escapeFocusedJob()
            return true
        case .space:
            if panel.firstResponder is NSButton || panel.firstResponder is NSText { return false }
            guard let id = model.effectiveFocusedJobID else { return false }
            model.togglePause(id)
            return true
        case .defaultAction, .command:
            return false
        }
    }

    /// ⎋: cancels the focused copy at once; a move asks "Stop moving?" first (OPS-044).
    public func escapeFocusedJob() {
        switch model.escapeFocusedJob() {
        case .none, .cancelled:
            break
        case .confirmStopMoving(let id, let destination):
            let alert = AlertDialog(content: FileOperationsModel.stopMovingContent(destinationName: destination))
            let host = host
            let panel = panel
            Task { [weak self] in
                let result = await alert.run(host: host, placement: .sheet(parent: panel))
                if result.buttonID == "stop" { self?.model.cancel(id) }
            }
        }
    }

    // MARK: Save Report… (OPS-G034)

    /// Asks for a file and writes the report (CSV for `.csv`, else plain text) off the main actor.
    public func saveReport(_ summary: OperationSummary) async {
        let name = loc("ops.summary.reportName") + ".csv" // lint:allow file name: localized base name, then the extension
        guard let url = await reportDestination.chooseReportDestination(suggestedName: name, for: panel) else { return }
        let text = summary.report(asCSV: url.pathExtension.lowercased() == "csv")
        let result = await Task.detached(priority: .userInitiated) { () -> Bool in
            do {
                try Data(text.utf8).write(to: url, options: .atomic)
                return true
            } catch {
                Log.ui.error("Saving the operation report failed: \(error.localizedDescription, privacy: .public)")
                return false
            }
        }.value
        if !result { environment.playAlertSound() }
    }
}

extension FileOperationsWindowController: NSWindowDelegate {
    public func windowWillClose(_ notification: Notification) {
        guard !isClosingProgrammatically else { return }
        // Closing only hides the window; the running jobs do not bring it back (OPS-041).
        isShownByUser = false
        hiddenByUser.formUnion(model.center.activeJobs.map(\.id))
        windowPresenter.orderOut(panel)
    }
}

/// Orders windows in and out (AppKit in production; tests record instead of showing windows).
@MainActor
public protocol WindowPresenting: AnyObject {
    /// Shows `window`; `makeKey` makes it the key window (Window ▸ File Operations), otherwise
    /// it appears without taking keyboard focus (A11Y-G012).
    func orderFront(_ window: NSWindow, makeKey: Bool)
    /// Hides `window`.
    func orderOut(_ window: NSWindow)
    /// Whether `window` is shown.
    func isVisible(_ window: NSWindow) -> Bool
}

/// The production presenter.
public final class AppKitWindowPresenter: WindowPresenting {
    /// A presenter.
    public init() {}

    public func orderFront(_ window: NSWindow, makeKey: Bool) {
        if makeKey { window.makeKeyAndOrderFront(nil) } else { window.orderFront(nil) }
    }

    public func orderOut(_ window: NSWindow) { window.orderOut(nil) }
    public func isVisible(_ window: NSWindow) -> Bool { window.isVisible }
}

/// A flipped container, so the job list starts at the top of its scroll view.
final class FlippedView: NSView {
    nonisolated override var isFlipped: Bool { true }
}
