import AppKit
import ExplorerCore
import Foundation

/// The root view of the pane: a labelled group (A11Y-G016) that returns focus to the item list
/// on ⎋ (PANE-098).
@MainActor
final class PreviewPaneRootView: NSView {
    var onCancel: (() -> Void)?

    nonisolated override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }

    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// The preview pane (PANE-081…PANE-099, A11Y-G016, A11Y-G049, MAC-G011).
///
/// The host (ExplorerChromeUI) hands it the active tab's selection after its 100 ms debounce
/// with ``show(_:)``. Each render is a cancellable task; the running render is cancelled before
/// the next one starts, and results of stale renders are dropped. Non-content states are
/// centred messages; the spinner appears only after 300 ms.
///
/// The pane never takes focus on a selection change; it is entered with a click, F6/⇧F6 or Tab
/// (``focusContent()``). While it has focus ⌘A/⌘C act on the content, ⎋ returns focus to the
/// item list, Space plays and pauses media, and F6/⇧F6 always leave it, even from web, PDF,
/// Quick Look and media views.
@MainActor
public final class PreviewPaneViewController: NSViewController {
    /// The host's actions (open, reveal, download, return focus …).
    public weak var delegate: (any PreviewPaneDelegate)?
    /// Chooses and runs the renderers.
    public let registry: PreviewProviderRegistry
    /// Reduce Motion, animated images, thermal state.
    public let conditions: PreviewSystemConditions

    /// The pane settings; changes re-render the current selection (PANE-096: no relaunch).
    public var settings: PreviewSettings {
        didSet { if settings != oldValue { reload() } }
    }

    /// The current selection.
    public private(set) var selection: PreviewSelection = .none
    /// The current state.
    public private(set) var state: PreviewState = .empty
    /// The view controller of the current content.
    public private(set) var contentController: PreviewContentViewController?
    /// Whether the spinner is visible (PANE-094: only after 300 ms).
    public private(set) var isShowingSpinner = false
    /// The number of renders started (tests, diagnostics).
    public private(set) var renderCount = 0

    /// The app's announcements and user feedback (A11Y-G020, A11Y-G121); the host connects them
    /// to `AnnouncementCenter` and `UserFeedback`. Failures inside a preview are also shown in it.
    public var feedback: PreviewFeedback = .none

    /// The app text scale (A11Y-G081): the host passes `TextScale.factor` (85–225 %) and sets it
    /// again when it changes; the state messages, labels, bars, tables and the text preview
    /// relayout live.
    public var textScale: Double {
        get { appliedTextScale }
        set {
            let factor = PreviewTextScaling.clamped(newValue)
            guard factor != appliedTextScale else { return }
            appliedTextScale = factor
            applyTextScale()
        }
    }

    /// Another app's progress on the previewed item (MAC-G051): "Being downloaded by another app
    /// (45%)" above the preview, with Pause/Resume only when the publisher allows it. The host sets
    /// it for the current item and updates it (at most 10 times a second); a new selection clears
    /// it.
    public var foreignProgress: PreviewForeignProgress? {
        didSet { if foreignProgress != oldValue { updateForeignProgress() } }
    }

    /// The buttons of the foreign-progress bar; the host forwards them to the publisher.
    public var onForeignProgressAction: (@MainActor (PreviewForeignProgressAction) -> Void)?

    private let stateView = PreviewStateView()
    /// The area below the foreign-progress bar that holds the state view or the content.
    private let contentArea = PreviewContainerView()
    private let foreignProgressView = PreviewForeignProgressView()
    private var appliedTextScale = 1.0
    private var renderTask: Task<Void, Never>?
    private var spinnerTask: Task<Void, Never>?
    private var generation = 0
    private var options: PreviewRenderOptions = []
    private var keyMonitor: Any?
    private var observers: [any NSObjectProtocol] = []
    /// The menu whose F6 / ⇧F6 items (Window ▸ Move Focus to Next/Previous Pane) move focus out
    /// of the pane: the main menu; tests install their own (A11Y-G049).
    var focusCommandMenu: @MainActor () -> NSMenu? = { NSApp?.mainMenu }

    /// Creates the pane; the app passes `PreviewProviderRegistry.standard(_:)` and the settings
    /// of Appendix B §B.2.2.
    public init(registry: PreviewProviderRegistry, settings: PreviewSettings = PreviewSettings(), conditions: PreviewSystemConditions = .live) {
        self.registry = registry
        self.settings = settings
        self.conditions = conditions
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    isolated deinit {
        renderTask?.cancel()
        spinnerTask?.cancel()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    public override func loadView() {
        let root = PreviewPaneRootView(frame: NSRect(x: 0, y: 0, width: 360, height: 480))
        root.onCancel = { [weak self] in self?.returnFocus() }
        root.setAccessibilityElement(true)
        root.setAccessibilityRole(.group)
        foreignProgressView.isHidden = true
        foreignProgressView.onAction = { [weak self] action in self?.onForeignProgressAction?(action) }
        let column = NSStackView(views: [foreignProgressView, contentArea])
        column.orientation = .vertical
        column.spacing = 0
        column.alignment = .leading
        column.distribution = .fill
        column.detachesHiddenViews = true
        for child in [foreignProgressView, contentArea] {
            child.translatesAutoresizingMaskIntoConstraints = false
            child.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
        contentArea.setContentHuggingPriority(.init(1), for: .vertical)
        contentArea.setContentCompressionResistancePriority(.init(1), for: .vertical)
        root.addSubview(column)
        column.pin(to: root)
        contentArea.addSubview(stateView)
        stateView.pin(to: contentArea)
        view = root
        apply(.empty)
        PreviewTextScaling.apply(appliedTextScale, to: root)
        observers.append(NotificationCenter.default.addObserver(forName: QuickLookPanelController.willShowItemNotification, object: nil, queue: .main) { [weak self] note in
            let url = note.userInfo?[QuickLookPanelController.urlKey] as? URL
            MainActor.assumeIsolated { self?.quickLookWillShow(url) }
        })
    }

    public override func viewDidAppear() {
        super.viewDidAppear()
        installKeyMonitor()
    }

    public override func viewDidDisappear() {
        super.viewDidDisappear()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        contentController?.pauseMedia()
    }

    // MARK: - Selection

    /// Shows a selection; cancels the running render first (PANE-081). Another item clears the
    /// foreign progress of the previous one.
    public func show(_ selection: PreviewSelection) {
        if Self.identity(of: selection) != Self.identity(of: self.selection) { foreignProgress = nil }
        self.selection = selection
        options = []
        render()
    }

    /// Renders the current selection again ([Try Again], content changed on disk).
    public func reload() {
        render()
    }

    /// Waits until the current render finished (tests and the host's scripted checks).
    public func waitForRender() async {
        await renderTask?.value
    }

    /// Stops playback and releases the content (the pane closes, PANE-087).
    public func clear() {
        show(.none)
    }

    private func render(options newOptions: PreviewRenderOptions? = nil) {
        if let newOptions { options = newOptions }
        renderTask?.cancel()
        spinnerTask?.cancel()
        generation += 1
        let current = generation
        renderCount += 1
        loadViewIfNeeded()
        updateAccessibilityLabel()
        if case .none = selection {
            apply(.empty)
            return
        }
        // The previous content goes away at once; the spinner follows after the delay.
        removeContent()
        stateView.isHidden = true
        isShowingSpinner = false
        let delay = settings.spinnerDelay
        spinnerTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !Task.isCancelled, self.generation == current else { return }
            self.isShowingSpinner = true
            self.apply(.loading)
        }
        let context = makeContext()
        let selection = selection
        let options = options
        let registry = registry
        renderTask = Task { [weak self] in
            let state = await registry.render(selection, context: context, options: options)
            guard let self, !Task.isCancelled, self.generation == current else { return }
            self.spinnerTask?.cancel()
            self.isShowingSpinner = false
            self.apply(state)
        }
    }

    private static func identity(of selection: PreviewSelection) -> ItemID? {
        switch selection {
        case .none: nil
        case .single(let item): item.id
        case .multiple(_, let focused): focused?.id
        }
    }

    private func makeContext() -> PreviewContext {
        let size = view.bounds.size
        return PreviewContext(
            settings: settings, pointSize: CGSize(width: max(size.width, 220), height: max(size.height, 240)),
            scale: view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2, allowsRemoteContent: false, conditions: conditions
        )
    }

    // MARK: - States

    private func apply(_ newState: PreviewState) {
        state = newState
        removeContent()
        if let content = newState.content {
            stateView.isHidden = true
            let viewContext = PreviewViewContext(item: currentItem ?? PreviewItem(url: URL(fileURLWithPath: "/")), linkSource: nil,
                                                 conditions: conditions, permissions: registry.permissions, pane: self,
                                                 textScale: appliedTextScale) { [weak self] options in
                self?.render(options: options)
            }
            let controller = content.makeViewController(context: viewContext)
            addChild(controller)
            contentArea.addSubview(controller.view)
            controller.view.pin(to: contentArea)
            contentController = controller
            PreviewTextScaling.apply(appliedTextScale, to: controller.view)
        } else if let presentation = newState.presentation() {
            stateView.isHidden = false
            stateView.apply(presentation) { [weak self] action in self?.perform(action) }
            PreviewTextScaling.apply(appliedTextScale, to: stateView)
        }
    }

    // MARK: - Text size (A11Y-G081)

    private func applyTextScale() {
        guard isViewLoaded else { return }
        PreviewTextScaling.apply(appliedTextScale, to: stateView)
        PreviewTextScaling.apply(appliedTextScale, to: foreignProgressView)
        if let contentController {
            contentController.context.textScale = appliedTextScale
            PreviewTextScaling.apply(appliedTextScale, to: contentController.view)
            contentController.textScaleDidChange()
        }
        view.needsLayout = true
    }

    // MARK: - Foreign progress (MAC-G051)

    /// The foreign-progress bar (tests).
    var foreignProgressViewForTesting: PreviewForeignProgressView { foreignProgressView }

    private func updateForeignProgress() {
        loadViewIfNeeded()
        foreignProgressView.progress = foreignProgress
        foreignProgressView.isHidden = foreignProgress == nil
        PreviewTextScaling.apply(appliedTextScale, to: foreignProgressView)
    }

    private func removeContent() {
        guard let controller = contentController else { return }
        controller.tearDown()
        controller.view.removeFromSuperview()
        controller.removeFromParent()
        contentController = nil
    }

    /// The item being previewed (single selection or the focused item).
    public var currentItem: PreviewItem? {
        switch selection {
        case .none: nil
        case .single(let item): item
        case .multiple(_, let focused): settings.multipleSelection == .focusedItem ? focused : nil
        }
    }

    /// The state view (tests).
    var stateViewForTesting: PreviewStateView { stateView }

    /// Performs the button of a state message.
    func perform(_ action: PreviewStateAction) {
        guard let item = currentItem else { return }
        switch action {
        case .tryAgain:
            reload()
        case .downloadNow:
            delegate?.previewPane(self, download: item)
        case .openPrivacySettings:
            delegate?.previewPaneOpenPrivacySettings(self)
        case .previewAnyway:
            registry.permissions.allowPreview(of: item.url)
            reload()
        case .open:
            delegate?.previewPane(self, open: item.url)
        case .loadPreview:
            render(options: options.union(.ignoresSizeLimit))
        }
    }

    // MARK: - Accessibility

    private func updateAccessibilityLabel() {
        let label: String
        switch selection {
        case .none: label = loc("preview.pane.accessibility.empty")
        case .single(let item): label = loc("preview.pane.accessibility \(item.displayName)")
        case .multiple(let count, let focused):
            if settings.multipleSelection == .focusedItem, let focused {
                label = loc("preview.pane.accessibility \(focused.displayName)")
            } else {
                let summary = loc("preview.state.multiple \(count)")
                label = loc("preview.pane.accessibility \(summary)")
            }
        }
        view.setAccessibilityLabel(label)
        // The label follows the selection without an announcement (A11Y-G016).
        NSAccessibility.post(element: view, notification: .titleChanged)
    }

    // MARK: - Focus and keys

    /// Moves keyboard focus into the pane (F6, Tab, a click; PANE-098). Returns whether the
    /// content accepted it.
    @discardableResult
    public func focusContent() -> Bool {
        guard let window = view.window else { return false }
        let target = contentController?.preferredFocusView ?? stateView.buttons.first
        guard let target else { return false }
        return window.makeFirstResponder(target)
    }

    /// Whether the first responder is inside the pane.
    public var hasFocus: Bool {
        guard let responder = view.window?.firstResponder as? NSView else { return false }
        return responder.isDescendant(of: view)
    }

    private func returnFocus() {
        delegate?.previewPaneReturnFocusToItemList(self)
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handleKey(event) ?? event
        }
    }

    /// Keys that must never be trapped by embedded views (A11Y-G049): F6/⇧F6 go to the menu,
    /// ⎋ returns to the item list, Space toggles media.
    func handleKey(_ event: NSEvent) -> NSEvent? {
        guard event.window === view.window, hasFocus else { return event }
        let editingText = (view.window?.firstResponder as? NSTextView)?.isFieldEditor == true
        switch event.keyCode {
        case 97: // F6 and ⇧F6: handled before the embedded web, PDF, Quick Look or player view sees them.
            if focusCommandMenu()?.performKeyEquivalent(with: event) == true { return nil }
            return event
        case 53 where !editingText: // Esc
            returnFocus()
            return nil
        case 49 where !editingText && event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty: // Space
            if let responder = view.window?.firstResponder, responder is NSTextView { return event }
            if contentController?.togglePlayback() == true { return nil }
            return event
        default:
            return event
        }
    }

    // MARK: - Quick Look coexistence (MAC-G011)

    private func quickLookWillShow(_ url: URL?) {
        guard let url, let mediaURL = contentController?.mediaURL else { return }
        if mediaURL.standardizedFileURL == url.standardizedFileURL { contentController?.pauseMedia() }
    }
}
