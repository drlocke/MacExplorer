import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import SwiftUI
import UniformTypeIdentifiers

/// The Automatic Rules window (RULE-001): the rules in a sidebar, the editor, the templates or
/// the activity list beside it.
public final class RulesWindowController: NSObject, NSWindowDelegate {
    /// The smallest content size; German texts fit in it.
    public static let minimumSize = NSSize(width: 780, height: 460)
    /// The content size of the first time.
    public static let defaultSize = NSSize(width: 1_020, height: 700)

    private static let frameName = "MacExplorer Automatic Rules"

    /// The state.
    public let model: RulesWindowModel
    /// The window.
    public let window: NSWindow
    /// The alert shown last (tests answer through it).
    public private(set) var currentAlert: AlertDialog?
    private let presenter: any WindowPresenting
    private let environment: DialogEnvironment
    private let host: any DialogPresentationHost
    private var isClosing = false
    /// Whether the window has a place already: a saved one, or the one the user gave it.
    private var isPlaced = false

    /// A window over the rules of `app`.
    public init(app: AppModel, environment: DialogEnvironment, host: any DialogPresentationHost, folderChooser: any FolderChoosing,
                openPanels: any OpenPanelPresenting, presenter: any WindowPresenting = AppKitWindowPresenter()) {
        model = RulesWindowModel(app: app)
        model.textScaling = environment.textScaling
        self.environment = environment
        self.host = host
        self.presenter = presenter
        // Reduce Transparency: a plain column below the title bar instead of the glass sidebar
        // (A11Y-G091).
        let isOpaque = environment.accessibility.usesOpaqueSurfaces
        var style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
        if !isOpaque { style.insert(.fullSizeContentView) }
        let rulesWindow = RulesWindow(contentRect: NSRect(origin: .zero, size: Self.defaultSize), styleMask: style, backing: .buffered, defer: true)
        window = rulesWindow
        super.init()
        rulesWindow.handleKeyEquivalent = { [weak model = model] in model?.performShortcut($0) ?? false }
        let split = NSSplitViewController()
        let list = Self.hosting(RuleListView(model: model, isOpaque: isOpaque))
        let sidebar = isOpaque ? NSSplitViewItem(viewController: list) : NSSplitViewItem(sidebarWithViewController: list)
        sidebar.holdingPriority = NSLayoutConstraint.Priority(rawValue: 260)
        sidebar.minimumThickness = 240
        sidebar.maximumThickness = 380
        sidebar.canCollapse = false
        let detail = NSSplitViewItem(viewController: Self.hosting(RuleDetailView(model: model, isOpaque: isOpaque)))
        detail.minimumThickness = 500
        split.addSplitViewItem(sidebar)
        split.addSplitViewItem(detail)
        window.contentViewController = split
        window.setContentSize(Self.defaultSize)
        window.contentMinSize = Self.minimumSize
        window.title = loc("rules.window.title")
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.toolbarStyle = .unified
        window.toolbar = NSToolbar(identifier: "MacExplorer.AutomaticRules")
        window.delegate = self
        window.setAccessibilityIdentifier("rules.window")
        model.actions = makeActions(folderChooser: folderChooser, openPanels: openPanels)
    }

    private static func hosting(_ view: some View) -> NSViewController {
        let controller = NSHostingController(rootView: view)
        controller.sizingOptions = []
        return controller
    }

    private func makeActions(folderChooser: any FolderChoosing, openPanels: any OpenPanelPresenting) -> RulesWindowModel.Actions {
        var actions = RulesWindowModel.Actions()
        actions.ask = { [weak self] content in
            guard let self else { return AlertResult(buttonID: content.escapeID ?? "") }
            let placement: DialogPlacement = self.presenter.isVisible(self.window) ? .sheet(parent: self.window) : .applicationModal
            return await AlertRunner.run(content, environment: self.environment, host: self.host, placement: placement) { [weak self] in self?.currentAlert = $0 }
        }
        actions.chooseFolder = { [weak self] start in
            await folderChooser.chooseFolder(prompt: loc("rules.button.choose"), startingAt: start, parent: self?.window)
        }
        actions.chooseApplication = { [weak self] in
            await openPanels.chooseItem(for: .application, prompt: loc("rules.button.choose"), parent: self?.window)
        }
        actions.chooseImportFile = { [weak self] in
            await openPanels.chooseItem(for: .rulesFile, prompt: loc("rules.button.import"), parent: self?.window)
        }
        actions.chooseExportFile = { [weak self] name in await self?.chooseExportFile(name: name) }
        actions.showItems = { [environment] in environment.showItems?($0) }
        actions.showHelp = { [environment] in environment.showHelp?(ContextHelp.automaticRules) }
        actions.announce = { [environment] in environment.announceNavigation($0, .medium) }
        return actions
    }

    private func chooseExportFile(name: String) async -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        return await panel.beginSheetModal(for: window) == .OK ? panel.url : nil
    }

    // MARK: Showing

    /// Whether the window is on screen.
    public var isShown: Bool { presenter.isVisible(window) }

    /// Shows the window, with the templates for a folder when given.
    public func show(newRuleFor folder: URL? = nil) {
        if let folder { model.startNewRule(folder: folder) }
        if !isPlaced { window.center() }
        isPlaced = true
        presenter.orderFront(window, makeKey: true)
        model.refreshPreview()
    }

    /// Opts into frame autosave (the app; tests keep the defaults of the test runner untouched).
    public func enableFrameAutosave() {
        isPlaced = window.setFrameUsingName(Self.frameName)
        window.setFrameAutosaveName(Self.frameName)
    }

    // MARK: NSWindowDelegate

    public func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !model.drafts.isEmpty else { return true }
        guard !isClosing else { return false }
        isClosing = true
        Task {
            if await model.confirmClose() { presenter.orderOut(window) }
            isClosing = false
        }
        return false
    }

    public func windowDidBecomeKey(_ notification: Notification) {
        model.refreshPreview()
    }
}

/// The window of the rules. The keys of the … menu work while it is closed, too: SwiftUI builds the
/// items of a menu, and with them their key equivalents, only when it opens.
private final class RulesWindow: NSWindow {
    var handleKeyEquivalent: ((NSEvent) -> Bool)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        super.performKeyEquivalent(with: event) || (attachedSheet == nil && handleKeyEquivalent?(event) == true)
    }
}
