import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerStores
import ExplorerSystem
import Foundation

/// The actions of the onboarding (DEV-199, DEV-192, D-09, MAC-G030). Every one of them is the
/// direct result of a click in the onboarding window; nothing changes on its own (§2 principle 5).
@MainActor
public protocol OnboardingActions: AnyObject {
    /// The current Full Disk Access state.
    func fullDiskAccessStatus() async -> PrivacyAccessStatus
    /// Opens Privacy & Security ▸ Full Disk Access.
    func openFullDiskAccessSettings() async
    /// Imports Finder's sidebar favorites into Quick access (`nav.importFinderFavorites`, its own
    /// confirmation lists the favorites).
    func importFinderFavorites() async
    /// The default file manager state.
    func defaultFileManagerStatus() async -> DefaultFileViewerStatus
    /// Makes MacExplorer the default file manager.
    func makeDefaultFileViewer() async throws(ExplorerError)
    /// The login item state.
    func loginItemStatus() async -> LoginItemStatus
    /// Registers the login item.
    func openAtLogin() async throws(ExplorerError)
    /// The global shortcut ("⌥⌘E"), `nil` when it is off.
    func globalShortcutDisplay() -> String?
    /// Opens Settings ▸ General at the global shortcuts.
    func showGlobalShortcutSettings()
    /// The scope new searches start with (`search.defaultScope`, SEARCH-G006).
    func defaultSearchScope() -> AppSettings.SearchDefaultScope
    /// Stores the scope the user chose on the Searching page.
    func setDefaultSearchScope(_ scope: AppSettings.SearchDefaultScope)
    /// Finder's scope (`FXDefaultSearchScope`, read only), `nil` when unknown.
    func finderSearchScope() -> AppSettings.SearchDefaultScope?
    /// Whether a configuration profile forces `search.defaultScope`.
    func isDefaultSearchScopeManaged() -> Bool
    /// Whether Finder's sidebar can be read for the import (MAC-G030): `false` without Full
    /// Disk Access, for an unreadable list or after the 2-second timeout; the page is skipped.
    func canImportFinderFavorites() async -> Bool
    /// Why this copy may not change system defaults (MAC-G077), `nil` when it may.
    func launchLocationIssue() async -> LaunchLocationIssue?
}

public extension OnboardingActions {
    /// Without settings access the scope is Search the Current Folder.
    func defaultSearchScope() -> AppSettings.SearchDefaultScope { .currentFolder }
    /// Without settings access nothing is stored.
    func setDefaultSearchScope(_ scope: AppSettings.SearchDefaultScope) {}
    /// Without Finder's preferences no Finder setting is shown.
    func finderSearchScope() -> AppSettings.SearchDefaultScope? { nil }
    /// Without a store nothing is managed.
    func isDefaultSearchScopeManaged() -> Bool { false }
    /// Without a probe the import is offered.
    func canImportFinderFavorites() async -> Bool { true }
    /// Without the health check every copy may change the defaults.
    func launchLocationIssue() async -> LaunchLocationIssue? { nil }
}

/// A page of the onboarding: a step of the request, or the Searching page (SEARCH-G006) that
/// follows the Finder sidebar import.
public enum OnboardingPage: Hashable, Sendable {
    /// A step of the request.
    case step(OnboardingStep)
    /// "Searching": Windows-like (the current folder and its subfolders) or Finder-like (This Mac).
    case searching
}

/// The state of the onboarding window: the steps of the request, the current one, the live
/// states and the steps the user completed (moved past or acted on).
@MainActor
public final class OnboardingModel {
    /// The steps in order.
    public let steps: [OnboardingStep]
    /// The pages in order: the steps, with the Searching page after the Finder sidebar import
    /// (which ``prepare()`` drops when Finder's sidebar cannot be read, MAC-G030).
    public private(set) var pages: [OnboardingPage]
    /// The choice of the Searching page.
    public var searchChoice: AppSettings.SearchDefaultScope
    /// The actions.
    public let actions: any OnboardingActions
    /// The index of the current step.
    public private(set) var index = 0
    /// The steps the user completed.
    public private(set) var completed: [OnboardingStep] = []
    /// The Full Disk Access state.
    public private(set) var fullDiskAccess: PrivacyAccessStatus?
    /// The default file manager state.
    public private(set) var defaultFileManager: DefaultFileViewerStatus?
    /// The login item state.
    public private(set) var loginItem: LoginItemStatus?
    /// Why this copy may not become the default file manager (MAC-G077): the step then offers
    /// no [Make Default] and says why.
    public private(set) var launchLocationIssue: LaunchLocationIssue?
    /// The error of the last action, shown under the step.
    public private(set) var lastError: String?
    /// Whether an action runs (its button is disabled meanwhile).
    public private(set) var isBusy = false

    /// A model for the request.
    public init(request: OnboardingRequest, actions: any OnboardingActions) {
        let steps = request.steps.isEmpty ? OnboardingStep.allCases : request.steps
        self.steps = steps
        pages = steps.flatMap { step -> [OnboardingPage] in step == .finderSidebarImport ? [.step(step), .searching] : [.step(step)] }
        self.actions = actions
        fullDiskAccess = request.fullDiskAccess
        let current = actions.defaultSearchScope()
        searchChoice = current == .thisMac ? .thisMac : .currentFolder
    }

    /// The current page.
    public var page: OnboardingPage { pages[index] }

    /// The current step, `nil` on the Searching page.
    public var step: OnboardingStep? {
        if case .step(let step) = page { return step }
        return nil
    }

    /// Whether the current page is the last.
    public var isLastStep: Bool { index == pages.count - 1 }

    /// Whether Back is possible.
    public var canGoBack: Bool { index > 0 }

    /// "Step 2 of 6".
    public var progressText: String { loc("onboarding.progress \(String(index + 1)) \(String(pages.count))") }

    /// Re-reads the live states (when the window appears, on activation and while the Full Disk
    /// Access step is shown).
    public func refresh() async {
        fullDiskAccess = await actions.fullDiskAccessStatus()
        defaultFileManager = await actions.defaultFileManagerStatus()
        launchLocationIssue = await actions.launchLocationIssue()
        loginItem = await actions.loginItemStatus()
    }

    /// Before the window appears: the Finder sidebar import page is left out when Finder's
    /// sidebar cannot be read (no Full Disk Access, an unreadable list or the 2-second timeout;
    /// MAC-G030), without an error and with a log entry. The Searching page stays; the step
    /// does not count as completed, so a later onboarding offers it again.
    public func prepare() async {
        guard pages.contains(.step(.finderSidebarImport)), !(await actions.canImportFinderFavorites()) else { return }
        let current = page
        pages.removeAll { $0 == .step(.finderSidebarImport) }
        index = pages.firstIndex(of: current) ?? min(index, max(pages.count - 1, 0))
        Log.ui.notice("Onboarding: Finder's sidebar can't be read; the import page is skipped")
    }

    /// Continue: the step counts as completed; on the Searching page the choice is stored.
    public func next() {
        if let step { markCompleted(step) } else { applySearchChoice() }
        lastError = nil
        if !isLastStep { index += 1 }
    }

    /// Skip: the step counts as seen; the Searching page keeps the stored scope.
    public func skip() {
        if let step { markCompleted(step) }
        lastError = nil
        if !isLastStep { index += 1 }
    }

    // MARK: Searching (SEARCH-G006)

    /// Whether the scope is forced by a configuration profile (the choices are disabled).
    public var isSearchScopeManaged: Bool { actions.isDefaultSearchScopeManaged() }

    /// "Your current Finder setting: Search This Mac", `nil` when Finder's setting is unknown.
    public var finderSettingLine: String? {
        actions.finderSearchScope().map { loc("onboarding.searching.finderSetting \(SettingsStrings.valueTitle(key: AppSettings.Keys.searchDefaultScope.name, value: $0.rawValue))") }
    }

    /// Stores the chosen scope when it differs (MacExplorer never writes Finder's domain).
    private func applySearchChoice() {
        guard !isSearchScopeManaged, searchChoice != actions.defaultSearchScope() else { return }
        actions.setDefaultSearchScope(searchChoice)
    }

    /// Back.
    public func back() {
        lastError = nil
        if index > 0 { index -= 1 }
    }

    private func markCompleted(_ step: OnboardingStep) {
        if !completed.contains(step) { completed.append(step) }
    }

    /// The action of the current step (Open Privacy Settings, Import, Make Default, Open at
    /// Login, Change Shortcut).
    public func performAction() async {
        guard let step else { return }
        isBusy = true
        defer { isBusy = false }
        lastError = nil
        switch step {
        case .welcome:
            break
        case .fullDiskAccess:
            await actions.openFullDiskAccessSettings()
        case .finderSidebarImport:
            await actions.importFinderFavorites()
            markCompleted(.finderSidebarImport)
        case .defaultFileViewer:
            // A copy on a disk image or a translocated path changes nothing (MAC-G077).
            guard launchLocationIssue == nil else { break }
            do throws(ExplorerError) {
                try await actions.makeDefaultFileViewer()
                markCompleted(.defaultFileViewer)
            } catch {
                lastError = error.message
            }
            defaultFileManager = await actions.defaultFileManagerStatus()
        case .launchAtLogin:
            do throws(ExplorerError) {
                try await actions.openAtLogin()
                markCompleted(.launchAtLogin)
            } catch {
                lastError = error.message
            }
            loginItem = await actions.loginItemStatus()
        case .globalShortcut:
            actions.showGlobalShortcutSettings()
        }
    }

    /// Whether the step's goal is reached (the check mark: access granted, default set …).
    public var isStepSatisfied: Bool {
        guard let step else { return false }
        return switch step {
        case .welcome, .finderSidebarImport: false
        case .fullDiskAccess: fullDiskAccess == .granted
        case .defaultFileViewer: defaultFileManager?.isDefault == true
        case .launchAtLogin: loginItem?.isOn == true
        case .globalShortcut: actions.globalShortcutDisplay() != nil
        }
    }

    // MARK: Texts

    /// The step's title.
    public var title: String {
        guard let step else { return loc("onboarding.searching.title") }
        return switch step {
        case .welcome: loc("onboarding.welcome.title")
        case .fullDiskAccess: loc("onboarding.fullDiskAccess.title")
        case .finderSidebarImport: loc("onboarding.finderSidebar.title")
        case .defaultFileViewer: loc("onboarding.defaultFileViewer.title")
        case .launchAtLogin: loc("onboarding.launchAtLogin.title")
        case .globalShortcut: loc("onboarding.globalShortcut.title")
        }
    }

    /// The step's explanation lines.
    public var lines: [String] {
        guard let step else { return [loc("onboarding.searching.text")] }
        return switch step {
        case .welcome:
            [loc("onboarding.welcome.text")]
        case .fullDiskAccess:
            [loc("onboarding.fullDiskAccess.text"), "• " + loc("onboarding.fullDiskAccess.trash"), "• " + loc("onboarding.fullDiskAccess.timeMachine"), // lint:allow bulleted list, one complete item per line
             "• " + loc("onboarding.fullDiskAccess.appData"), "• " + loc("onboarding.fullDiskAccess.otherUsers"), loc("onboarding.fullDiskAccess.skip")] // lint:allow bulleted list, one complete item per line
        case .finderSidebarImport:
            [loc("onboarding.finderSidebar.text")]
        case .defaultFileViewer:
            [loc("onboarding.defaultFileViewer.text")] + DefaultFileViewerService.changedBehaviours.map { "• " + $0 }
                + [loc("onboarding.defaultFileViewer.stays")] + DefaultFileViewerService.behavioursStayingWithFinder.map { "• " + $0 }
        case .launchAtLogin:
            [loc("onboarding.launchAtLogin.text")]
        case .globalShortcut:
            [actions.globalShortcutDisplay().map { loc("onboarding.globalShortcut.text \($0)") } ?? loc("onboarding.globalShortcut.off")]
        }
    }

    /// The step's SF Symbol.
    public var symbolName: String {
        guard let step else { return "magnifyingglass" }
        return switch step {
        case .welcome: "folder"
        case .fullDiskAccess: "lock.shield"
        case .finderSidebarImport: "sidebar.left"
        case .defaultFileViewer: "folder.badge.gearshape"
        case .launchAtLogin: "power"
        case .globalShortcut: "keyboard"
        }
    }

    /// The title of the step's action button, `nil` for steps without one.
    public var actionTitle: String? {
        guard let step else { return nil }
        return switch step {
        case .welcome: nil
        case .fullDiskAccess: loc("onboarding.fullDiskAccess.action")
        case .finderSidebarImport: loc("onboarding.finderSidebar.action")
        case .defaultFileViewer: isStepSatisfied || launchLocationIssue != nil ? nil : loc("onboarding.defaultFileViewer.action")
        case .launchAtLogin: isStepSatisfied ? nil : loc("onboarding.launchAtLogin.action")
        case .globalShortcut: loc("onboarding.globalShortcut.action")
        }
    }

    /// The live status line ("Full Disk Access is on.").
    public var statusLine: String? {
        guard let step else { return finderSettingLine }
        return switch step {
        case .fullDiskAccess:
            switch fullDiskAccess {
            case .granted?: loc("onboarding.fullDiskAccess.granted")
            case .denied?: loc("onboarding.fullDiskAccess.denied")
            case .undetermined?, nil: loc("onboarding.fullDiskAccess.undetermined")
            }
        case .defaultFileViewer: isStepSatisfied ? loc("onboarding.defaultFileViewer.done") : launchLocationIssue?.message
        case .launchAtLogin: isStepSatisfied ? loc("onboarding.launchAtLogin.done") : nil
        default: nil
        }
    }

    /// The result: the completed steps in step order.
    public var result: OnboardingResult {
        OnboardingResult(completedSteps: steps.filter(completed.contains))
    }
}

/// The onboarding window (Help ▸ Set Up MacExplorer…, first run): one page per step with an
/// icon, the explanation, the step's action, a live check mark, [Back] [Skip] [Continue] /
/// [Done]. Closing the window ends it with the steps completed so far.
public final class OnboardingWindowController: NSObject, NSWindowDelegate {
    /// Announcements (A11Y-G020; set by the coordinator).
    public var feedback: DialogFeedback = .none
    /// The model.
    public let model: OnboardingModel
    /// The window.
    public let window: NSWindow
    /// The step icon.
    public let iconView = NSImageView()
    /// The step title.
    public let titleLabel = NSTextField(labelWithString: "")
    /// The explanation.
    public let textLabel = NSTextField(wrappingLabelWithString: "")
    /// The live status (check mark).
    public let statusLabel = NSTextField(labelWithString: "")
    /// The step's action.
    public let actionButton: NSButton
    /// "Step 2 of 6".
    public let progressLabel = NSTextField(labelWithString: "")
    /// [Back].
    public let backButton: DialogButton
    /// [Skip].
    public let skipButton: DialogButton
    /// [Continue] / [Done].
    public let continueButton: DialogButton
    /// "Like Windows File Explorer: search the current folder and its subfolders" (SEARCH-G006).
    public let searchWindowsRadio: NSButton
    /// "Like Finder: search This Mac".
    public let searchFinderRadio: NSButton
    /// "This setting is managed by your organization." while the scope is forced.
    public let searchManagedNote: NSTextField
    private let searchGroup: NSStackView
    private let presenter: any WindowPresenting
    private var continuation: CheckedContinuation<OnboardingResult, Never>?
    /// Whether the onboarding ended (closed or finished).
    public private(set) var isFinished = false
    private var pollTask: Task<Void, Never>?
    private var activationObserver: (any NSObjectProtocol)?

    /// A window for `model`.
    public init(model: OnboardingModel, presenter: any WindowPresenting = AppKitWindowPresenter()) {
        self.model = model
        self.presenter = presenter
        let width: CGFloat = 520
        actionButton = makeButton("", identifier: "onboarding.action", target: nil, action: nil)
        backButton = DialogButton(spec: DialogButtonSpec(id: "back", title: loc("onboarding.back"), role: .auxiliary), target: nil, action: nil)
        skipButton = DialogButton(spec: DialogButtonSpec(id: "skip", title: loc("onboarding.skip"), role: .normal), target: nil, action: nil)
        continueButton = DialogButton(spec: DialogButtonSpec(id: "continue", title: loc("onboarding.continue"), role: .default), target: nil, action: nil)
        searchWindowsRadio = NSButton(radioButtonWithTitle: loc("onboarding.searching.windows"), target: nil, action: nil)
        searchWindowsRadio.setAccessibilityIdentifier("onboarding.searching.windows")
        searchFinderRadio = NSButton(radioButtonWithTitle: loc("onboarding.searching.finder"), target: nil, action: nil)
        searchFinderRadio.setAccessibilityIdentifier("onboarding.searching.finder")
        searchManagedNote = FormGridView.note(SettingsStore.managedFootnote, width: width)
        searchGroup = FormGridView.column([searchWindowsRadio, searchFinderRadio, searchManagedNote], spacing: 6)
        searchGroup.setAccessibilityElement(true)
        searchGroup.setAccessibilityRole(.radioGroup)
        searchGroup.setAccessibleName(loc("onboarding.searching.title"))
        iconView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 44, weight: .regular)
        iconView.contentTintColor = .controlAccentColor
        iconView.hideFromAccessibility()
        // The large title style of the system, semibold; the dialog text scale applies on top
        // (A11Y-G083: no literal size).
        let titleDescriptor = NSFontDescriptor.preferredFontDescriptor(forTextStyle: .title1)
            .addingAttributes([.traits: [NSFontDescriptor.TraitKey.weight: NSFont.Weight.semibold]])
        titleLabel.font = NSFont(descriptor: titleDescriptor, size: titleDescriptor.pointSize) ?? .preferredFont(forTextStyle: .title1)
        titleLabel.setAccessibilityRole(HeadingLabel.headingRole)
        textLabel.preferredMaxLayoutWidth = width
        textLabel.isSelectable = true
        statusLabel.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        statusLabel.setAccessibilityIdentifier("onboarding.status")
        progressLabel.textColor = .secondaryLabelColor
        progressLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        let buttons = SheetBuilder.buttonRow([backButton, skipButton, continueButton], leading: [progressLabel], width: width)
        let body = FormGridView.column([iconView, titleLabel, textLabel, searchGroup, statusLabel, actionButton], spacing: 12)
        body.translatesAutoresizingMaskIntoConstraints = false
        body.heightAnchor.constraint(greaterThanOrEqualToConstant: 320).isActive = true
        let content = SheetBuilder.content([body, buttons], spacing: DialogMetrics.groupSpacing)
        window = NSWindow(contentRect: NSRect(origin: .zero, size: content.fittingSize), styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.contentView = content
        window.title = loc("onboarding.windowTitle")
        window.isReleasedWhenClosed = false
        window.setAccessibilityIdentifier("onboarding.window")
        super.init()
        window.delegate = self
        actionButton.target = self
        actionButton.action = #selector(actionPressed(_:))
        backButton.target = self
        backButton.action = #selector(backPressed(_:))
        skipButton.target = self
        skipButton.action = #selector(skipPressed(_:))
        continueButton.target = self
        continueButton.action = #selector(continuePressed(_:))
        for radio in [searchWindowsRadio, searchFinderRadio] {
            radio.target = self
            radio.action = #selector(searchChoiceChanged(_:))
        }
        update()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    isolated deinit {
        pollTask?.cancel()
        if let activationObserver { NotificationCenter.default.removeObserver(activationObserver) }
    }

    /// Shows the window and waits until it is closed or finished.
    public func run() async -> OnboardingResult {
        await model.prepare()
        update()
        window.center()
        presenter.orderFront(window, makeKey: true)
        startPolling()
        await model.refresh()
        update()
        // Closed while the states were read: end at once.
        guard !isFinished else { return model.result }
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
        }
    }

    /// Whether the window is shown.
    public var isShown: Bool { presenter.isVisible(window) }

    /// Brings every control in line with the model.
    public func update() {
        iconView.image = SymbolCatalog.image(model.symbolName, accessibilityDescription: nil, pointSize: 44)
        titleLabel.stringValue = model.title
        textLabel.stringValue = model.lines.joined(separator: "\n")
        if let error = model.lastError {
            statusLabel.stringValue = error
            statusLabel.textColor = .systemRed
            statusLabel.isHidden = false
        } else if let status = model.statusLine {
            statusLabel.stringValue = (model.isStepSatisfied ? "✓ " : "") + status
            statusLabel.textColor = model.isStepSatisfied ? .systemGreen : .secondaryLabelColor
            statusLabel.isHidden = false
        } else {
            statusLabel.isHidden = true
        }
        if let title = model.actionTitle {
            actionButton.title = title
            actionButton.isHidden = false
            actionButton.isEnabled = !model.isBusy
        } else {
            actionButton.isHidden = true
        }
        let isSearching = model.page == .searching
        searchGroup.isHidden = !isSearching
        if isSearching {
            searchWindowsRadio.state = model.searchChoice == .thisMac ? .off : .on
            searchFinderRadio.state = model.searchChoice == .thisMac ? .on : .off
            let managed = model.isSearchScopeManaged
            searchWindowsRadio.isEnabled = !managed
            searchFinderRadio.isEnabled = !managed
            searchManagedNote.isHidden = !managed
            statusLabel.textColor = .secondaryLabelColor
        }
        progressLabel.stringValue = model.progressText
        backButton.isHidden = !model.canGoBack
        skipButton.isHidden = model.step == .welcome || model.isLastStep
        continueButton.apply(DialogButtonSpec(id: "continue", title: model.isLastStep ? loc("onboarding.done") : loc("onboarding.continue"), role: .default))
        window.title = loc("onboarding.windowTitle")
        feedback.announce(model.title)
    }

    /// The Full Disk Access check mark follows the system while the window is shown.
    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self, !Task.isCancelled else { return }
                guard self.model.step == .fullDiskAccess else { continue }
                await self.model.refresh()
                self.update()
            }
        }
        activationObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task {
                    await self.model.refresh()
                    self.update()
                }
            }
        }
    }

    // MARK: Actions

    /// The step's action.
    @objc public func actionPressed(_ sender: Any?) {
        Task {
            update()
            await model.performAction()
            update()
        }
    }

    @objc private func backPressed(_ sender: Any?) {
        model.back()
        update()
    }

    /// Skip.
    @objc public func skipPressed(_ sender: Any?) {
        model.skip()
        update()
    }

    @objc private func searchChoiceChanged(_ sender: NSButton) {
        model.searchChoice = sender === searchFinderRadio ? .thisMac : .currentFolder
        update()
    }

    /// Continue / Done.
    @objc public func continuePressed(_ sender: Any?) {
        if model.isLastStep {
            model.next()
            finish()
            return
        }
        model.next()
        update()
    }

    /// Ends the onboarding with the steps completed so far.
    public func finish() {
        isFinished = true
        pollTask?.cancel()
        pollTask = nil
        if let activationObserver { NotificationCenter.default.removeObserver(activationObserver) }
        activationObserver = nil
        presenter.orderOut(window)
        continuation?.resume(returning: model.result)
        continuation = nil
    }

    public func windowShouldClose(_ sender: NSWindow) -> Bool {
        finish()
        return false
    }
}
