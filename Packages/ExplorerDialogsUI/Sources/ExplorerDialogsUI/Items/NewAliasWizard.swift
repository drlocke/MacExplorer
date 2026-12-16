import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

// MARK: - Values

/// What the New Alias wizard starts with (OPS-102): the folder the alias is created in. The
/// wizard answers `DialogPresenting.newAlias` with the Model's contract types directly.
public typealias NewAliasWizardRequest = NewAliasRequest

/// The answer of the New Alias wizard (OPS-102): what to create and its name.
public typealias NewAliasWizardResult = NewAliasResult

// MARK: - Model

/// The state of the New Alias wizard (OPS-102): step 1 validates the typed location (a path,
/// `~`, variables, a path relative to the folder, or an address with a scheme), step 2 the name
/// (prefilled with the target's display name, the host for addresses).
@MainActor
public final class NewAliasWizardModel {
    /// The steps.
    public enum Step: Hashable, Sendable {
        /// "What item would you like to create an alias for?"
        case location
        /// "What would you like to name the alias?"
        case name
    }

    /// The request.
    public let request: NewAliasWizardRequest
    /// The current step.
    public private(set) var step: Step = .location
    /// The typed location.
    public var location = ""
    /// The name of step 2.
    public private(set) var name = ""
    /// The target found by step 1.
    public private(set) var target: NewAliasWizardResult.Target?
    /// Why the typed location cannot be used ("MacExplorer can’t find “…”."), shown on step 1.
    public private(set) var locationProblem: String?
    private var nameWasEdited = false
    private let homeDirectory: URL
    private let expandVariables: (String) -> String
    private let itemExists: (URL) async -> Bool

    /// The address schemes that become internet shortcuts; other schemes with a host become
    /// location files.
    public nonisolated static let shortcutSchemes: Set<String> = ["http", "https", "mailto"]

    /// A model; `expandVariables` expands `%HOME%`-style variables, `itemExists` checks a path.
    public init(request: NewAliasWizardRequest, homeDirectory: URL, expandVariables: @escaping (String) -> String = { $0 },
                itemExists: @escaping (URL) async -> Bool) {
        self.request = request
        self.homeDirectory = homeDirectory
        self.expandVariables = expandVariables
        self.itemExists = itemExists
    }

    /// Whether [Next] can be pressed (something is typed).
    public var canGoNext: Bool { !location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// [Next]: checks the location; on success the name is prefilled and step 2 is shown.
    @discardableResult
    public func next() async -> Bool {
        let typed = location.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return false }
        guard let target = await resolve(typed) else {
            locationProblem = loc("newAlias.cantFind \(typed)")
            return false
        }
        locationProblem = nil
        if self.target != target || !nameWasEdited {
            name = Self.suggestedName(for: target)
            nameWasEdited = false
        }
        self.target = target
        step = .name
        return true
    }

    /// [Back]: step 1 again (the typed location and an edited name stay).
    public func back() {
        step = .location
    }

    /// The user typed a location (clears the problem).
    public func setLocation(_ text: String) {
        location = text
        locationProblem = nil
    }

    /// The user edited the name.
    public func setName(_ text: String) {
        name = text
        nameWasEdited = true
    }

    /// Why [Finish] is not possible, `nil` when it is.
    public var nameProblem: String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return loc("newAlias.problem.name") }
        return NameValidator.validate(trimmed, rules: .apfs, isFolder: false).issues.first { !$0.isWarning }?.localizedDescription
    }

    /// The result of [Finish].
    public var result: NewAliasWizardResult? {
        guard step == .name, nameProblem == nil, let target else { return nil }
        return NewAliasWizardResult(target: target, name: name.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// The target of a typed location, `nil` when it cannot be found.
    func resolve(_ typed: String) async -> NewAliasWizardResult.Target? {
        if let address = Self.address(typed) {
            let scheme = address.scheme?.lowercased() ?? ""
            if scheme == "file" { return await resolvePath(address.path(percentEncoded: false)) }
            if Self.shortcutSchemes.contains(scheme) { return .internetShortcut(address) }
            return address.host().map { _ in .locationFile(address) }
        }
        return await resolvePath(typed)
    }

    private func resolvePath(_ typed: String) async -> NewAliasWizardResult.Target? {
        var path = expandVariables(typed)
        if path == "~" || path.hasPrefix("~/") { path = homeDirectory.path(percentEncoded: false) + path.dropFirst() }
        let url = path.hasPrefix("/") ? URL(filePath: path) : request.folder.appending(path: path)
        let standardized = url.standardizedFileURL
        guard await itemExists(standardized) else { return nil }
        return .item(standardized)
    }

    /// The address of typed text with a scheme ("https://example.com", "smb://server/share",
    /// "mailto:alex@example.com"); "www.example.com" counts as https. `nil` for paths.
    nonisolated static func address(_ typed: String) -> URL? {
        if typed.lowercased().hasPrefix("www."), !PathAutoSuggest.looksLikeURL(typed) {
            return URL(string: "https://" + typed).flatMap { $0.host() == nil ? nil : $0 }
        }
        guard PathAutoSuggest.looksLikeURL(typed), let url = URL(string: typed), let scheme = url.scheme, !scheme.isEmpty else { return nil }
        if scheme.lowercased() == "mailto" { return url.absoluteString.count > "mailto:".count ? url : nil }
        if scheme.lowercased() == "file" { return url }
        return url.host() == nil ? nil : url
    }

    /// The name step 2 starts with: the item's display name (apps without ".app"), the host of
    /// an address, the address of a mail link.
    nonisolated static func suggestedName(for target: NewAliasWizardResult.Target) -> String {
        switch target {
        case .item(let url):
            if url.path(percentEncoded: false) == "/" { return "/" }
            let name = FileNameCodec.displayName(of: url)
            return url.pathExtension.lowercased() == "app" ? String(name.dropLast(4)) : name
        case .internetShortcut(let url), .locationFile(let url):
            if url.scheme?.lowercased() == "mailto" { return String(url.absoluteString.dropFirst("mailto:".count)) }
            return url.host() ?? url.absoluteString
        }
    }
}

// MARK: - Sheet

/// The New Alias wizard (OPS-102, File ▸ New ▸ Alias…): step 1 "What item would you like to
/// create an alias for?" with the location field (address-bar completion) and [Browse…],
/// [Next] [Cancel]; step 2 "What would you like to name the alias?" with the prefilled name,
/// [Back] [Finish] [Cancel]. ⎋ cancels at both steps.
public final class NewAliasWizardSheet: NSObject, NSTextFieldDelegate {
    /// Refusals and announcements (set by the dialog owner).
    public var feedback: DialogFeedback = .none
    /// The model.
    public let model: NewAliasWizardModel
    /// The window.
    public let window: DialogWindow
    /// The step heading.
    public let heading: NSTextField
    /// The step 1 explanation.
    public let intro: NSTextField
    /// The location field.
    public let locationField: NSTextField
    /// [Browse…].
    public let browseButton: NSButton
    /// The name field.
    public let nameField: NSTextField
    /// The validation note.
    public let problemLabel: NSTextField
    /// [Back].
    public let backButton: DialogButton
    /// [Next] / [Finish].
    public let nextButton: DialogButton
    /// [Cancel].
    public let cancelButton: DialogButton
    /// The AutoSuggest list of the location field.
    public let autoSuggest: PathAutoSuggest
    private let locationGroup: NSStackView
    private let nameGroup: NSStackView
    private let openPanels: any OpenPanelPresenting
    private var session: DialogSession<NewAliasWizardResult?>?
    private var isChecking = false

    /// A wizard for `model`; [Browse…] asks `openPanels`; `completion` feeds the AutoSuggest list.
    public init(model: NewAliasWizardModel, openPanels: any OpenPanelPresenting, completion: @escaping () -> GoToFolderCompletion?) {
        self.model = model
        self.openPanels = openPanels
        let width: CGFloat = 460
        heading = FormGridView.heading("")
        intro = FormGridView.note(loc("newAlias.step1.intro"), width: width)
        let locationLabel = NSTextField(labelWithString: loc("newAlias.step1.label"))
        locationField = SheetBuilder.textField(model.location, policy: .path, width: width - 110, identifier: "newAlias.location",
                                               label: loc("newAlias.step1.label").trimmingColon)
        locationField.setAccessibilityTitleUIElement(locationLabel)
        browseButton = makeButton(loc("chooseApp.browse"), identifier: "newAlias.browse", target: nil, action: nil)
        let nameLabel = NSTextField(labelWithString: loc("newAlias.step2.label"))
        nameField = SheetBuilder.textField("", policy: .name(.apfs), width: width, identifier: "newAlias.name",
                                           label: loc("newAlias.step2.label").trimmingColon)
        nameField.setAccessibilityTitleUIElement(nameLabel)
        problemLabel = SheetBuilder.note(width: width, identifier: "newAlias.problem")
        backButton = DialogButton(spec: DialogButtonSpec(id: "back", title: loc("networkLocation.back"), role: .auxiliary), target: nil, action: nil)
        nextButton = DialogButton(spec: DialogButtonSpec(id: "next", title: loc("networkLocation.next"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        autoSuggest = PathAutoSuggest(field: locationField, width: width, includesFiles: true, completion: completion)
        locationGroup = FormGridView.column([locationLabel, FormGridView.row([locationField, browseButton]), autoSuggest.scrollView])
        nameGroup = FormGridView.column([nameLabel, nameField])
        let buttons = SheetBuilder.buttonRow([backButton, cancelButton, nextButton], width: width)
        let content = SheetBuilder.content([heading, intro, locationGroup, nameGroup, problemLabel, buttons])
        window = SheetBuilder.window(content: content, title: loc("newAlias.title"), cancelButton: cancelButton, initialFirstResponder: locationField)
        super.init()
        locationField.delegate = self
        nameField.delegate = self
        autoSuggest.onVisibilityChange = { [weak self] in self?.fit() }
        browseButton.target = self
        browseButton.action = #selector(browsePressed(_:))
        backButton.target = self
        backButton.action = #selector(backPressed(_:))
        nextButton.target = self
        nextButton.action = #selector(nextPressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        update(announcing: false)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// Shows the wizard; the result, `nil` = cancelled.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> NewAliasWizardResult? {
        let session = DialogSession<NewAliasWizardResult?>(window: window, host: host, placement: placement)
        self.session = session
        session.onPresented = { [weak self] in
            guard let self else { return }
            self.window.makeFirstResponder(self.locationField)
        }
        autoSuggest.announce = { [weak self] text in self?.feedback.announce(text, priority: .low) }
        return await session.run(cancelResult: nil)
    }

    /// Shows the controls of the current step.
    public func update(announcing: Bool = true) {
        let isLocation = model.step == .location
        heading.stringValue = isLocation ? loc("newAlias.step1.heading") : loc("newAlias.step2.heading")
        intro.isHidden = !isLocation
        locationGroup.isHidden = !isLocation
        nameGroup.isHidden = isLocation
        if !isLocation, nameField.stringValue != model.name { nameField.stringValue = model.name }
        backButton.isHidden = isLocation
        nextButton.apply(DialogButtonSpec(id: "next", title: isLocation ? loc("networkLocation.next") : loc("newAlias.finish"), role: .default))
        updateProblem()
        fit()
        if announcing { feedback.announce(heading.stringValue) }
    }

    private func updateProblem() {
        let problem = model.step == .location ? model.locationProblem : (nameField.stringValue.isEmpty ? nil : model.nameProblem)
        problemLabel.stringValue = problem ?? ""
        problemLabel.textColor = .systemRed
        problemLabel.isHidden = problem == nil
        nextButton.isEnabled = !isChecking && (model.step == .location ? model.canGoNext : model.nameProblem == nil)
    }

    private func fit() {
        window.setContentSize(window.contentView?.fittingSize ?? window.frame.size)
    }

    public func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        if field === locationField {
            model.setLocation(field.stringValue)
            autoSuggest.textDidChange()
        } else if field === nameField {
            model.setName(field.stringValue)
        }
        updateProblem()
    }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard control === locationField else { return false }
        return autoSuggest.handle(commandSelector)
    }

    // MARK: Actions

    @objc private func browsePressed(_ sender: Any?) {
        Task { await browse() }
    }

    /// [Browse…]: an open panel for files and folders; the choice goes into the field.
    public func browse() async {
        guard let url = await openPanels.chooseItem(for: .anyItem, prompt: loc("chooseApp.browsePrompt"), parent: window) else { return }
        let path = url.path(percentEncoded: false)
        locationField.stringValue = path
        model.setLocation(path)
        autoSuggest.hide()
        updateProblem()
    }

    @objc private func backPressed(_ sender: Any?) {
        model.back()
        update()
        window.makeFirstResponder(locationField)
    }

    @objc private func nextPressed(_ sender: Any?) {
        Task { await next() }
    }

    /// [Next] / [Finish].
    public func next() async {
        if model.step == .name {
            guard let result = model.result else {
                feedback.refuse(model.nameProblem ?? loc("newAlias.problem.name"))
                return
            }
            session?.finish(result)
            return
        }
        if let editor = locationField.currentEditor() { model.setLocation(editor.string) }
        autoSuggest.hide()
        isChecking = true
        updateProblem()
        let moved = await model.next()
        isChecking = false
        if moved {
            update()
            window.makeFirstResponder(nameField)
            nameField.currentEditor()?.selectAll(nil)
        } else {
            updateProblem()
            if let problem = model.locationProblem { feedback.refuse(problem) }
            window.makeFirstResponder(locationField)
        }
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(nil)
    }
}

// MARK: - Runner

extension ItemDialogs {
    /// The New Alias wizard (OPS-102) on the anchor's window; the target and name, `nil` when
    /// cancelled. `app` checks typed paths and feeds the AutoSuggest list.
    public func newAlias(_ request: NewAliasWizardRequest, app: AppModel, openPanels: any OpenPanelPresenting,
                         placement: DialogPlacement) async -> NewAliasWizardResult? {
        let fileSystem = app.services.fileSystem
        let context = app.addressContext(for: nil)
        let model = NewAliasWizardModel(request: request, homeDirectory: app.homeDirectory,
                                        expandVariables: { AddressResolver.expandVariables(in: $0, context: context).text },
                                        itemExists: { url in (try? await fileSystem.item(at: url)) != nil })
        let folder = request.folder
        let sheet = NewAliasWizardSheet(model: model, openPanels: openPanels) { [weak app] in
            app.map { GoToFolderCompletion(app: $0, history: [], currentLocation: .folder(folder)) }
        }
        sheet.feedback = DialogFeedback(environment: environment)
        currentAliasWizard = sheet
        environment.announce(sheet.window.title, .medium)
        return await sheet.run(host: host, placement: placement)
    }
}
