import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerSystem
import Foundation

/// Turns what the user typed into a server URL (DEV-050): UNC paths, `smb://`, `afp://`, `nfs://`,
/// `ftp://`, WebDAV `http(s)://`, `vnc://` and friends, and bare names (`server`,
/// `server/share`), which mean SMB like in Finder.
public nonisolated enum ServerAddress {
    /// The outcome of reading an address.
    public enum Reading: Hashable, Sendable {
        /// A server or share URL.
        case url(URL)
        /// A Windows device path (`\\?\`), which macOS cannot open.
        case devicePath
        /// Not an address.
        case invalid
    }

    /// Reads `text`.
    public static func read(_ text: String) -> Reading {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .invalid }
        switch NetworkPathParser.parse(trimmed) {
        case .address(let address)?:
            return address.fullURL.map(Reading.url) ?? .invalid
        case .remoteAccess(let url)?:
            return .url(url)
        case .rejectedDevicePath?:
            return .devicePath
        case nil:
            break
        }
        // A bare name: "server" or "server/share/sub" (SMB).
        guard !trimmed.contains("://"), !trimmed.hasPrefix("/"), !trimmed.contains(" "),
              case .address(let address)? = NetworkPathParser.parse("smb://" + trimmed) else { return .invalid }
        return address.fullURL.map(Reading.url) ?? .invalid
    }

    /// The URL of `text`, `nil` when it is none.
    public static func url(from text: String) -> URL? {
        if case .url(let url) = read(text) { return url }
        return nil
    }

    /// Whether the URL is an FTP server (Add Network Location asks for the log-on step).
    public static func isFTP(_ url: URL) -> Bool { url.scheme?.lowercased() == "ftp" }

    /// The display form of a server URL in the combo box.
    public static func displayString(of url: URL) -> String { url.absoluteString.removingPercentEncoding ?? url.absoluteString }

    /// The proposed name of a network location ("share on server", "server").
    public static func suggestedName(for url: URL) -> String {
        let host = url.host(percentEncoded: false) ?? url.absoluteString
        let components = url.pathComponents.filter { $0 != "/" }
        guard let last = components.last else { return host }
        return loc("networkLocation.suggestedName \(last) \(host)")
    }
}

// MARK: - Connect to Server / Map Network Drive (DEV-044, DEV-047)

/// The state of Connect to Server.
@MainActor
public final class ConnectToServerModel {
    /// The request.
    public let request: ConnectToServerRequest
    /// The typed address.
    public var address: String
    /// "Reconnect at login" (checked by default).
    public var reconnectsAtLogin = true
    /// "Connect using different credentials".
    public var usesOtherCredentials = false
    /// The optional label (Windows' drive letter: "Z:").
    public var label = ""
    /// "Keep in the server list" (SRV-009).
    public var keepsAsServer = false

    /// A model for `request`.
    public init(request: ConnectToServerRequest) {
        self.request = request
        address = request.initialAddress ?? request.recentServers.first.map(ServerAddress.displayString(of:)) ?? ""
    }

    /// The combo box entries: favorites first, then recent servers (without duplicates).
    public var suggestions: [String] {
        var seen = Set<String>()
        return (request.favoriteServers + request.recentServers).map(ServerAddress.displayString(of:)).filter { seen.insert($0).inserted }
    }

    /// Why Connect is not possible, `nil` when it is.
    public var problem: String? {
        switch ServerAddress.read(address) {
        case .url: nil
        case .devicePath: NetworkPathParser.devicePathMessage
        case .invalid: address.trimmingCharacters(in: .whitespaces).isEmpty ? loc("connect.problem.empty") : loc("connect.problem.invalid")
        }
    }

    /// The result of [Connect].
    public var result: ConnectToServerResult? {
        guard let url = ServerAddress.url(from: address) else { return nil }
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        return ConnectToServerResult(url: url, reconnectsAtLogin: reconnectsAtLogin, usesOtherCredentials: usesOtherCredentials,
                                     driveLetter: trimmedLabel.isEmpty ? nil : trimmedLabel, keepsAsServer: keepsAsServer)
    }
}

/// What the Connect to Server sheet ended with.
public enum ConnectToServerOutcome: Hashable, Sendable {
    /// [Connect].
    case connect(ConnectToServerResult)
    /// The "Connect to a Web site…" link (DEV-047): the sheet closes and Add a Network Location opens.
    case addNetworkLocation
    /// [Cancel].
    case cancel
}

/// The Connect to Server sheet (also Map Network Drive…): the Folder combo box with favorites and
/// recent servers, [Browse…] (the discovered servers), [+] (add to favorites), the examples,
/// Reconnect at login, Connect using different credentials, Keep in the server list, the optional label, the "Connect to
/// a Web site…" link, [Cancel] [Connect].
public final class ConnectToServerSheet: NSObject, NSComboBoxDelegate, NSTextFieldDelegate {
    /// Refusals and announcements (A11Y-G020, A11Y-G121; set by the dialog owner).
    public var feedback: DialogFeedback = .none
    /// The model.
    public let model: ConnectToServerModel
    /// The window.
    public let window: DialogWindow
    /// The address.
    public let addressBox: NSComboBox
    /// [Browse…] (a pull-down of the discovered servers).
    public let browseButton: NSPopUpButton
    /// [+] Add to favorites.
    public let favoriteButton: NSButton
    /// Reconnect at login.
    public let reconnectBox: NSButton
    /// Connect using different credentials.
    public let credentialsBox: NSButton
    /// Keep in the server list (SRV-009).
    public let serverBox: NSButton
    /// The label.
    public let labelField: NSTextField
    /// The "Connect to a Web site…" link.
    public let webSiteLink: NSButton
    /// The validation note.
    public let problemLabel: NSTextField
    /// [Connect].
    public let connectButton: DialogButton
    /// [Cancel].
    public let cancelButton: DialogButton
    /// The servers offered by [Browse…] (`smb://host`), filled when the sheet opens.
    public var browseHosts: () -> [(name: String, url: URL)] = { [] }
    /// Called when a server was added to the favorites.
    public var addFavorite: ((URL) -> Void)? {
        didSet { updateProblem() }
    }
    private var session: DialogSession<ConnectToServerOutcome>?

    /// A sheet for `model`.
    public init(model: ConnectToServerModel) {
        self.model = model
        let width: CGFloat = 460
        addressBox = NSComboBox()
        let cell = FileNameComboBoxCell(textCell: model.address)
        cell.isEditable = true
        cell.isBezeled = true
        cell.completes = true
        addressBox.cell = cell
        addressBox.stringValue = model.address
        addressBox.placeholderString = loc("connect.placeholder")
        addressBox.setAccessibleName(loc("connect.folder").trimmingColon)
        addressBox.setAccessibilityIdentifier("connect.address")
        addressBox.translatesAutoresizingMaskIntoConstraints = false
        addressBox.widthAnchor.constraint(equalToConstant: 300).isActive = true
        browseButton = NSPopUpButton(frame: .zero, pullsDown: true)
        browseButton.setAccessibleName(loc("connect.browse"))
        browseButton.setAccessibilityIdentifier("connect.browse")
        favoriteButton = makeButton("", identifier: "connect.addFavorite", target: nil, action: nil, help: loc("connect.addFavorite"))
        favoriteButton.image = SymbolCatalog.image("plus", accessibilityDescription: loc("connect.addFavorite"))
        favoriteButton.setAccessibleName(loc("connect.addFavorite"))
        reconnectBox = makeCheckbox(loc("connect.reconnect"), identifier: "connect.reconnect", target: nil, action: nil)
        credentialsBox = makeCheckbox(loc("connect.credentials"), identifier: "connect.credentials", target: nil, action: nil,
                                      help: loc("connect.credentials.help"))
        serverBox = makeCheckbox(loc("connect.keepsAsServer"), identifier: "connect.keepsAsServer", target: nil, action: nil,
                                 help: loc("connect.keepsAsServer.help"))
        labelField = SheetBuilder.textField("", policy: .name(.apfs), width: 120, identifier: "connect.label", label: loc("connect.label").trimmingColon,
                                            placeholder: loc("connect.labelPlaceholder"))
        webSiteLink = NSButton(title: loc("connect.webSiteLink"), target: nil, action: nil)
        webSiteLink.isBordered = false
        webSiteLink.contentTintColor = .linkColor
        webSiteLink.attributedTitle = NSAttributedString(string: loc("connect.webSiteLink"), attributes: [.foregroundColor: NSColor.linkColor,
                                                                                                        .font: NSFont.systemFont(ofSize: NSFont.systemFontSize)])
        webSiteLink.setAccessibilityRole(.link)
        webSiteLink.setAccessibilityIdentifier("connect.webSite")
        webSiteLink.alignment = .left
        (webSiteLink.cell as? NSButtonCell)?.wraps = true
        webSiteLink.lineBreakMode = .byWordWrapping
        webSiteLink.translatesAutoresizingMaskIntoConstraints = false
        webSiteLink.widthAnchor.constraint(equalToConstant: 340).isActive = true
        problemLabel = SheetBuilder.note(width: width, identifier: "connect.problem")
        connectButton = DialogButton(spec: DialogButtonSpec(id: "connect", title: loc("connect.connect"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)

        let form = FormGridView(valueWidth: 340)
        form.addRow("address", label: loc("connect.folder"), value: FormGridView.row([addressBox, browseButton, favoriteButton], spacing: 6))
        addressBox.setAccessibilityTitleUIElement(form.rows["address"]?.labelField)
        form.addValueOnlyRow("examples", value: FormGridView.note(loc("connect.examples"), width: 340))
        form.addValueOnlyRow("reconnect", value: reconnectBox)
        form.addValueOnlyRow("credentials", value: credentialsBox)
        form.addValueOnlyRow("keepsAsServer", value: serverBox)
        form.addRow("label", label: loc("connect.label"), value: labelField)
        form.addValueOnlyRow("webSite", value: webSiteLink)
        let heading = FormGridView.heading(loc("connect.title"))
        let intro = FormGridView.note(loc("connect.intro"), width: width)
        let buttons = SheetBuilder.buttonRow([cancelButton, connectButton], width: width)
        let content = SheetBuilder.content([heading, intro, form, problemLabel, buttons])
        window = SheetBuilder.window(content: content, title: loc("connect.title"), cancelButton: cancelButton, initialFirstResponder: addressBox)
        super.init()
        for suggestion in model.suggestions { addressBox.addItem(withObjectValue: suggestion) }
        addressBox.numberOfVisibleItems = 10
        addressBox.delegate = self
        reconnectBox.state = model.reconnectsAtLogin ? .on : .off
        credentialsBox.state = model.usesOtherCredentials ? .on : .off
        for box in [reconnectBox, credentialsBox, serverBox] {
            box.target = self
            box.action = #selector(boxChanged(_:))
        }
        labelField.delegate = self
        browseButton.target = self
        browseButton.action = #selector(browseChosen(_:))
        favoriteButton.target = self
        favoriteButton.action = #selector(addFavoritePressed(_:))
        webSiteLink.target = self
        webSiteLink.action = #selector(webSitePressed(_:))
        connectButton.target = self
        connectButton.action = #selector(connectPressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        fillBrowseMenu()
        updateProblem()
        // [Browse…] gets its title only now: fit the sheet again.
        SheetBuilder.fitToContent(window)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// Shows the sheet.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> ConnectToServerOutcome {
        let session = DialogSession<ConnectToServerOutcome>(window: window, host: host, placement: placement)
        self.session = session
        session.onPresented = { [weak self] in
            guard let self else { return }
            self.fillBrowseMenu()
            self.window.makeFirstResponder(self.addressBox)
            self.addressBox.currentEditor()?.selectAll(nil)
        }
        return await session.run(cancelResult: .cancel)
    }

    /// Rebuilds the [Browse…] pull-down from the discovered servers.
    public func fillBrowseMenu() {
        browseButton.removeAllItems()
        browseButton.addItem(withTitle: loc("connect.browse"))
        let hosts = browseHosts()
        if hosts.isEmpty {
            let item = NSMenuItem(title: loc("connect.browse.none"), action: nil, keyEquivalent: "")
            item.isEnabled = false
            browseButton.menu?.addItem(item)
        }
        for host in hosts {
            let item = NSMenuItem(title: host.name, action: nil, keyEquivalent: "")
            item.representedObject = host.url
            item.setVisibleImage(SymbolCatalog.image("server.rack", accessibilityDescription: nil))
            browseButton.menu?.addItem(item)
        }
        browseButton.autoenablesItems = false
    }

    /// Types an address (tests and the pull-down).
    public func setAddress(_ text: String) {
        addressBox.stringValue = text
        model.address = text
        updateProblem()
    }

    private func updateProblem() {
        let problem = model.problem
        let isEmpty = model.address.trimmingCharacters(in: .whitespaces).isEmpty
        problemLabel.stringValue = problem ?? ""
        problemLabel.textColor = .systemRed
        problemLabel.isHidden = problem == nil || isEmpty
        connectButton.isEnabled = problem == nil
        favoriteButton.isEnabled = problem == nil && addFavorite != nil
    }

    // MARK: Delegates and actions

    public func controlTextDidChange(_ notification: Notification) {
        if (notification.object as? NSComboBox) === addressBox { model.address = addressBox.stringValue }
        model.label = labelField.stringValue
        updateProblem()
    }

    public func comboBoxSelectionDidChange(_ notification: Notification) {
        guard addressBox.indexOfSelectedItem >= 0, let value = addressBox.objectValueOfSelectedItem as? String else { return }
        model.address = value
        updateProblem()
    }

    @objc private func boxChanged(_ sender: NSButton) {
        model.reconnectsAtLogin = reconnectBox.state == .on
        model.usesOtherCredentials = credentialsBox.state == .on
        model.keepsAsServer = serverBox.state == .on
    }

    @objc private func browseChosen(_ sender: NSPopUpButton) {
        guard let url = sender.selectedItem?.representedObject as? URL else { return }
        setAddress(ServerAddress.displayString(of: url))
        window.makeFirstResponder(addressBox)
    }

    @objc private func addFavoritePressed(_ sender: Any?) {
        guard let url = ServerAddress.url(from: model.address) else { return }
        addFavorite?(url)
        let text = ServerAddress.displayString(of: url)
        if addressBox.indexOfItem(withObjectValue: text) == NSNotFound { addressBox.insertItem(withObjectValue: text, at: 0) }
    }

    @objc private func webSitePressed(_ sender: Any?) {
        session?.finish(.addNetworkLocation)
    }

    @objc private func connectPressed(_ sender: Any?) {
        model.address = addressBox.currentEditor()?.string ?? addressBox.stringValue
        model.label = labelField.stringValue
        guard let result = model.result else {
            updateProblem()
            feedback.refuse(model.problem ?? loc("connect.problem.empty"))
            return
        }
        session?.finish(.connect(result))
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(.cancel)
    }
}

// MARK: - Add a Network Location (DEV-049)

/// The state of the three-step Add a Network Location sheet.
@MainActor
public final class AddNetworkLocationModel {
    /// The steps.
    public enum Step: Int, Hashable, Sendable {
        /// "Specify the location of your website".
        case address
        /// FTP only: log on anonymously or with a user name.
        case ftpLogOn
        /// "What do you want to name this location?"
        case name
    }

    /// The current step.
    public private(set) var step: Step = .address
    /// The typed address.
    public var address = ""
    /// "Log on anonymously" (FTP; checked by default).
    public var logsOnAnonymously = true
    /// The FTP user name.
    public var userName = ""
    /// The name of the location.
    public var name = ""
    private var nameWasEdited = false

    /// A model.
    public init() {}

    /// The server URL of the address step.
    public var url: URL? { ServerAddress.url(from: address) }

    /// Whether the address is an FTP server.
    public var isFTP: Bool { url.map(ServerAddress.isFTP) ?? false }

    /// Why the current step cannot go on, `nil` when it can.
    public var problem: String? {
        switch step {
        case .address:
            if address.trimmingCharacters(in: .whitespaces).isEmpty { return loc("connect.problem.empty") }
            if case .devicePath = ServerAddress.read(address) { return NetworkPathParser.devicePathMessage }
            guard let url, url.scheme.map({ ["smb", "afp", "nfs", "ftp", "http", "https"].contains($0.lowercased()) }) == true else {
                return loc("networkLocation.problem.address")
            }
            return nil
        case .ftpLogOn:
            return !logsOnAnonymously && userName.trimmingCharacters(in: .whitespaces).isEmpty ? loc("networkLocation.problem.userName") : nil
        case .name:
            return name.trimmingCharacters(in: .whitespaces).isEmpty ? loc("networkLocation.problem.name") : nil
        }
    }

    /// Whether the step is the last one.
    public var isLastStep: Bool { step == .name }

    /// Whether Back is possible.
    public var canGoBack: Bool { step != .address }

    /// Next: the FTP step only for `ftp://` addresses.
    public func next() {
        guard problem == nil else { return }
        switch step {
        case .address:
            step = isFTP ? .ftpLogOn : .name
            if !nameWasEdited, let url = resultURL { name = ServerAddress.suggestedName(for: url) }
        case .ftpLogOn:
            step = .name
            if !nameWasEdited, let url = resultURL { name = ServerAddress.suggestedName(for: url) }
        case .name:
            break
        }
    }

    /// Back.
    public func back() {
        switch step {
        case .address: break
        case .ftpLogOn: step = .address
        case .name: step = isFTP ? .ftpLogOn : .address
        }
    }

    /// Sets the name (the user edited it; later steps keep it).
    public func setName(_ text: String) {
        name = text
        nameWasEdited = true
    }

    /// The URL to save: the FTP user name becomes part of the address (`ftp://user@host`).
    public var resultURL: URL? {
        guard let url else { return nil }
        guard isFTP, !logsOnAnonymously, !userName.trimmingCharacters(in: .whitespaces).isEmpty,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        components.user = userName.trimmingCharacters(in: .whitespaces)
        return components.url ?? url
    }

    /// The result of Finish.
    public var result: AddNetworkLocationResult? {
        guard step == .name, problem == nil, let url = resultURL else { return nil }
        return AddNetworkLocationResult(url: url, name: name.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// The Add a Network Location sheet: three steps (address with examples; FTP log-on; name) with
/// [Back] [Cancel] [Next] / [Finish]. It saves a record without mounting.
public final class AddNetworkLocationSheet: NSObject, NSTextFieldDelegate {
    /// Refusals and announcements (A11Y-G020, A11Y-G121; set by the dialog owner).
    public var feedback: DialogFeedback = .none
    /// The model.
    public let model: AddNetworkLocationModel
    /// The window.
    public let window: DialogWindow
    /// The step heading.
    public let stepHeading: NSTextField
    /// The step explanation.
    public let stepText: NSTextField
    /// The address.
    public let addressField: NSTextField
    /// Log on anonymously.
    public let anonymousBox: NSButton
    /// The FTP user name.
    public let userNameField: NSTextField
    /// The name.
    public let nameField: NSTextField
    /// The validation note.
    public let problemLabel: NSTextField
    /// [Back].
    public let backButton: DialogButton
    /// [Next] / [Finish].
    public let nextButton: DialogButton
    /// [Cancel].
    public let cancelButton: DialogButton
    private let addressGroup: NSStackView
    private let ftpGroup: NSStackView
    private let nameGroup: NSStackView
    private var session: DialogSession<AddNetworkLocationResult?>?

    /// A sheet for `model`.
    public init(model: AddNetworkLocationModel) {
        self.model = model
        let width: CGFloat = 440
        stepHeading = FormGridView.heading("")
        stepText = FormGridView.note("", width: width)
        addressField = SheetBuilder.textField(model.address, policy: .path, width: width, identifier: "networkLocation.address",
                                              label: loc("networkLocation.addressLabel").trimmingColon, placeholder: loc("networkLocation.addressPlaceholder"))
        anonymousBox = makeCheckbox(loc("networkLocation.anonymous"), identifier: "networkLocation.anonymous", target: nil, action: nil)
        userNameField = SheetBuilder.textField("", policy: .path, width: 240, identifier: "networkLocation.userName",
                                               label: loc("networkLocation.userName").trimmingColon)
        nameField = SheetBuilder.textField("", policy: .name(.apfs), width: width, identifier: "networkLocation.name",
                                           label: loc("networkLocation.nameLabel").trimmingColon)
        problemLabel = SheetBuilder.note(width: width, identifier: "networkLocation.problem")
        backButton = DialogButton(spec: DialogButtonSpec(id: "back", title: loc("networkLocation.back"), role: .normal), target: nil, action: nil)
        nextButton = DialogButton(spec: DialogButtonSpec(id: "next", title: loc("networkLocation.next"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        let addressLabel = NSTextField(labelWithString: loc("networkLocation.addressLabel"))
        addressField.setAccessibilityTitleUIElement(addressLabel)
        addressGroup = FormGridView.column([addressLabel, addressField, FormGridView.note(loc("networkLocation.examples"), width: width)])
        let userLabel = NSTextField(labelWithString: loc("networkLocation.userName"))
        userNameField.setAccessibilityTitleUIElement(userLabel)
        ftpGroup = FormGridView.column([anonymousBox, FormGridView.row([userLabel, userNameField])])
        let nameLabel = NSTextField(labelWithString: loc("networkLocation.nameLabel"))
        nameField.setAccessibilityTitleUIElement(nameLabel)
        nameGroup = FormGridView.column([nameLabel, nameField])
        let buttons = SheetBuilder.buttonRow([cancelButton, nextButton], leading: [backButton], width: width)
        let content = SheetBuilder.content([stepHeading, stepText, addressGroup, ftpGroup, nameGroup, problemLabel, buttons])
        window = SheetBuilder.window(content: content, title: loc("networkLocation.title"), cancelButton: cancelButton, initialFirstResponder: addressField)
        super.init()
        addressField.delegate = self
        userNameField.delegate = self
        nameField.delegate = self
        anonymousBox.state = model.logsOnAnonymously ? .on : .off
        anonymousBox.target = self
        anonymousBox.action = #selector(anonymousChanged(_:))
        backButton.target = self
        backButton.action = #selector(backPressed(_:))
        nextButton.target = self
        nextButton.action = #selector(nextPressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        update()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// Shows the sheet; the result, `nil` = cancelled.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> AddNetworkLocationResult? {
        let session = DialogSession<AddNetworkLocationResult?>(window: window, host: host, placement: placement)
        self.session = session
        session.onPresented = { [weak self] in
            guard let self else { return }
            self.window.makeFirstResponder(self.addressField)
        }
        return await session.run(cancelResult: nil)
    }

    /// Shows the controls of the current step.
    public func update() {
        switch model.step {
        case .address:
            stepHeading.stringValue = loc("networkLocation.step.address")
            stepText.stringValue = loc("networkLocation.step.address.detail")
        case .ftpLogOn:
            stepHeading.stringValue = loc("networkLocation.step.ftp")
            stepText.stringValue = loc("networkLocation.step.ftp.detail")
        case .name:
            stepHeading.stringValue = loc("networkLocation.step.name")
            stepText.stringValue = loc("networkLocation.step.name.detail")
        }
        addressGroup.isHidden = model.step != .address
        ftpGroup.isHidden = model.step != .ftpLogOn
        nameGroup.isHidden = model.step != .name
        userNameField.isEnabled = !model.logsOnAnonymously
        if nameField.stringValue != model.name { nameField.stringValue = model.name }
        backButton.isHidden = !model.canGoBack
        nextButton.apply(DialogButtonSpec(id: "next", title: model.isLastStep ? loc("networkLocation.finish") : loc("networkLocation.next"), role: .default))
        let problem = model.problem
        let isEmpty = model.step == .address && model.address.trimmingCharacters(in: .whitespaces).isEmpty
        problemLabel.stringValue = problem ?? ""
        problemLabel.textColor = .systemRed
        problemLabel.isHidden = problem == nil || isEmpty
        nextButton.isEnabled = problem == nil
        window.setContentSize(window.contentView?.fittingSize ?? window.frame.size)
        feedback.announce(stepHeading.stringValue)
    }

    public func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        switch field {
        case addressField: model.address = field.stringValue
        case userNameField: model.userName = field.stringValue
        case nameField: model.setName(field.stringValue)
        default: break
        }
        let problem = model.problem
        let isEmpty = model.step == .address && model.address.trimmingCharacters(in: .whitespaces).isEmpty
        problemLabel.stringValue = problem ?? ""
        problemLabel.isHidden = problem == nil || isEmpty
        nextButton.isEnabled = problem == nil
    }

    @objc private func anonymousChanged(_ sender: NSButton) {
        model.logsOnAnonymously = sender.state == .on
        update()
    }

    @objc private func backPressed(_ sender: Any?) {
        model.back()
        update()
    }

    /// Next / Finish.
    @objc public func nextPressed(_ sender: Any?) {
        if model.isLastStep {
            guard let result = model.result else {
                feedback.refuse(model.problem ?? loc("networkLocation.problem.address"))
                return
            }
            session?.finish(result)
            return
        }
        model.next()
        update()
        window.makeFirstResponder(model.step == .name ? nameField : (model.step == .ftpLogOn ? anonymousBox : addressField))
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(nil)
    }
}

// MARK: - Runner

/// Runs Connect to Server and Add a Network Location for `DialogPresenting`.
public final class NetworkDialogs {
    /// The app model.
    public let app: AppModel
    /// The environment.
    public let environment: DialogEnvironment
    /// The host.
    public let host: any DialogPresentationHost
    /// Resolves anchors to browser windows.
    public var placement: DialogPlacementResolver?
    /// The Connect to Server sheet shown last (tests).
    public private(set) var currentConnectSheet: ConnectToServerSheet?
    /// The Add Network Location sheet shown last (tests).
    public private(set) var currentLocationSheet: AddNetworkLocationSheet?

    /// A runner.
    public init(app: AppModel, environment: DialogEnvironment, host: any DialogPresentationHost, placement: DialogPlacementResolver? = nil) {
        self.app = app
        self.environment = environment
        self.host = host
        self.placement = placement
    }

    private func resolve(_ anchor: DialogAnchor) -> DialogPlacement {
        placement?.placement(for: DialogAnchor(windowID: anchor.windowID)) ?? .applicationModal
    }

    /// `DialogPresenting.connectToServer(_:anchor:)`. The "Connect to a Web site…" link closes the
    /// sheet and runs Add a Network Location through its command (the handler saves the record).
    public func connectToServer(_ request: ConnectToServerRequest, anchor: DialogAnchor) async -> ConnectToServerResult? {
        let outcome = await connectToServerOutcome(request, placement: resolve(anchor))
        switch outcome {
        case .connect(let result):
            return result
        case .addNetworkLocation:
            let window = anchor.windowID.flatMap { id in app.windows.first { $0.id == id } }
            let context = CommandContext(app: app, window: window, surface: .dialog, items: [])
            Task { _ = await app.dispatcher.perform(.networkAddNetworkLocation, in: context) }
            return nil
        case .cancel:
            return nil
        }
    }

    /// Connect to Server at an explicit placement, with the link outcome.
    public func connectToServerOutcome(_ request: ConnectToServerRequest, placement: DialogPlacement) async -> ConnectToServerOutcome {
        let sheet = ConnectToServerSheet(model: ConnectToServerModel(request: request))
        sheet.feedback = DialogFeedback(environment: environment)
        let network = app.network
        sheet.browseHosts = {
            network.hosts.compactMap { host in
                guard let url = URL(string: "smb://" + host.connectionHost) else { return nil }
                return (host.name, url)
            }
        }
        let store = app.stores.networkLocations
        sheet.addFavorite = { url in store.addFavoriteServer(url) }
        let browsing = network.beginBrowsing()
        defer { browsing.cancel() }
        currentConnectSheet = sheet
        environment.announce(sheet.window.title, .medium)
        return await sheet.run(host: host, placement: placement)
    }

    /// The server editor shown last (tests).
    public private(set) var currentServerSheet: ServerEditorSheet?
    /// The SSH import shown last (tests).
    public private(set) var currentImportSheet: SSHImportSheet?

    /// `DialogPresenting.editServer(_:anchor:)` (SRV-006).
    public func editServer(_ request: ServerEditorRequest, anchor: DialogAnchor) async -> ServerEditorResult? {
        let sheet = ServerEditorSheet(model: ServerEditorModel(request: request))
        sheet.feedback = DialogFeedback(environment: environment)
        currentServerSheet = sheet
        environment.announce(sheet.window.title, .medium)
        return await sheet.run(host: host, placement: resolve(anchor))
    }

    /// `DialogPresenting.chooseSSHHosts(_:anchor:)` (SRV-009).
    public func chooseSSHHosts(_ request: SSHImportRequest, anchor: DialogAnchor) async -> SSHImportResult? {
        let sheet = SSHImportSheet(request: request)
        currentImportSheet = sheet
        environment.announce(sheet.window.title, .medium)
        return await sheet.run(host: host, placement: resolve(anchor))
    }

    /// `DialogPresenting.addNetworkLocation(anchor:)`.
    public func addNetworkLocation(anchor: DialogAnchor) async -> AddNetworkLocationResult? {
        await addNetworkLocation(placement: resolve(anchor))
    }

    /// Add a Network Location at an explicit placement.
    public func addNetworkLocation(placement: DialogPlacement) async -> AddNetworkLocationResult? {
        let sheet = AddNetworkLocationSheet(model: AddNetworkLocationModel())
        sheet.feedback = DialogFeedback(environment: environment)
        currentLocationSheet = sheet
        environment.announce(sheet.window.title, .medium)
        return await sheet.run(host: host, placement: placement)
    }
}
