import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The sheet for a new or an existing server (SRV-006): address, name, system, group and the ways
/// in with their order. A pasted address fills in the rest. File ways and Terminal can have a
/// password, which goes to the keychain (SRV-011); the sheet never shows a saved one.
public final class ServerEditorSheet: NSObject, NSTextFieldDelegate, NSComboBoxDelegate {
    /// Refusals and announcements (set by the dialog owner).
    public var feedback: DialogFeedback = .none
    /// The model.
    public let model: ServerEditorModel
    /// The window.
    public let window: DialogWindow
    /// The address.
    public let addressField: NSTextField
    /// What is wrong with the address.
    public let addressProblem: NSTextField
    /// The name.
    public let nameField: NSTextField
    /// Linux, Windows, Mac, NAS or cloud.
    public let systemControl: NSSegmentedControl
    /// The group; a new name makes a new group.
    public let groupBox: NSComboBox
    /// The ways in, in their order.
    public private(set) var wayRows: [ServerWayRow] = []
    /// What is missing in the list of ways.
    public let waysProblem: NSTextField
    /// Adds a way in.
    public let addWayButton: NSPopUpButton
    /// [Add] or [Save].
    public let saveButton: DialogButton
    /// [Cancel].
    public let cancelButton: DialogButton
    private let waysStack = FormGridView.column([], spacing: 8)
    private let waysScroll = NSScrollView()
    private let waysHeight: NSLayoutConstraint
    private var session: DialogSession<ServerEditorResult?>?
    private var addressLength = 0
    /// Problems show below their field once Save was pressed or the field was left.
    private var shownFields: Set<ServerEditorModel.Field> = []

    static let valueWidth: CGFloat = 470
    static let systems = ServerSystem.all

    /// A sheet for `model`.
    public init(model: ServerEditorModel) {
        self.model = model
        let width = Self.valueWidth
        addressField = SheetBuilder.textField(model.address, policy: .path, width: width, identifier: "server.address", label: loc("serverEditor.address").trimmingColon,
                                              placeholder: loc("serverEditor.address.placeholder"))
        addressProblem = SheetBuilder.note(width: width, identifier: "server.address.problem")
        nameField = SheetBuilder.textField(model.name, policy: .path, width: width, identifier: "server.name", label: loc("serverEditor.name").trimmingColon,
                                           placeholder: loc("serverEditor.name.placeholder"))
        systemControl = NSSegmentedControl(labels: Self.systems.map(\.title), trackingMode: .selectOne, target: nil, action: nil)
        systemControl.segmentDistribution = .fillProportionally
        systemControl.setAccessibleName(loc("serverEditor.system").trimmingColon)
        systemControl.setAccessibilityIdentifier("server.system")
        for (index, system) in Self.systems.enumerated() {
            systemControl.setImage(SymbolCatalog.image(system.symbolName, pointSize: 12), forSegment: index)
        }
        groupBox = Self.makeGroupBox(groups: model.request.groups, value: model.groupName, identifier: "server.group")
        waysProblem = SheetBuilder.note(width: width, identifier: "server.ways.problem")
        addWayButton = NSPopUpButton(frame: .zero, pullsDown: true)
        addWayButton.setAccessibleName(loc("serverEditor.addWay"))
        addWayButton.setAccessibilityIdentifier("server.addWay")
        addWayButton.addItem(withTitle: loc("serverEditor.addWay"))
        for kind in ServerWayKind.all {
            let item = NSMenuItem(title: kind.detailedTitle, action: nil, keyEquivalent: "")
            item.representedObject = kind.rawValue
            item.setVisibleImage(SymbolCatalog.image(kind.symbolName, accessibilityDescription: nil))
            addWayButton.menu?.addItem(item)
        }
        saveButton = DialogButton(spec: DialogButtonSpec(id: "save", title: model.request.isNew ? loc("serverEditor.add") : loc("serverEditor.save"), role: .default),
                                  target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        waysHeight = waysScroll.heightAnchor.constraint(equalToConstant: 60)

        let form = FormGridView(valueWidth: width)
        form.addRow("address", label: loc("serverEditor.address"), value: FormGridView.column([addressField, addressProblem], spacing: 3))
        addressField.setAccessibilityTitleUIElement(form.rows["address"]?.labelField)
        form.addRow("name", label: loc("serverEditor.name"), value: nameField)
        nameField.setAccessibilityTitleUIElement(form.rows["name"]?.labelField)
        form.addRow("system", label: loc("serverEditor.system"), value: systemControl)
        form.addRow("group", label: loc("serverEditor.group"), value: groupBox)
        groupBox.setAccessibilityTitleUIElement(form.rows["group"]?.labelField)
        form.addRow("ways", label: loc("serverEditor.ways"), value: FormGridView.column([waysScroll, waysProblem, addWayButton], spacing: 8))
        form.addValueOnlyRow("passwords", value: FormGridView.note(loc("serverEditor.passwords"), width: width))
        let heading = FormGridView.heading(model.request.isNew ? loc("serverEditor.title.new") : loc("serverEditor.title.edit"))
        let buttons = SheetBuilder.buttonRow([cancelButton, saveButton], width: width)
        window = SheetBuilder.window(content: SheetBuilder.content([heading, form, buttons]), title: heading.stringValue, cancelButton: cancelButton,
                                     initialFirstResponder: addressField)
        super.init()
        let clip = FlippedView()
        clip.translatesAutoresizingMaskIntoConstraints = false
        waysStack.translatesAutoresizingMaskIntoConstraints = false
        clip.addSubview(waysStack)
        waysScroll.documentView = clip
        waysScroll.hasVerticalScroller = true
        waysScroll.autohidesScrollers = true
        waysScroll.drawsBackground = false
        waysScroll.borderType = .noBorder
        waysScroll.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            waysStack.leadingAnchor.constraint(equalTo: clip.leadingAnchor), waysStack.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            waysStack.topAnchor.constraint(equalTo: clip.topAnchor), waysStack.bottomAnchor.constraint(equalTo: clip.bottomAnchor),
            clip.widthAnchor.constraint(equalTo: waysScroll.contentView.widthAnchor),
            waysScroll.widthAnchor.constraint(equalToConstant: width), waysHeight,
        ])
        addressLength = model.address.count
        for field in [addressField, nameField] { field.delegate = self }
        groupBox.delegate = self
        systemControl.target = self
        systemControl.action = #selector(systemChosen(_:))
        addWayButton.target = self
        addWayButton.action = #selector(wayChosen(_:))
        saveButton.target = self
        saveButton.action = #selector(savePressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        update(rebuildsWays: true)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// A box to choose or type a group.
    static func makeGroupBox(groups: [String], value: String, identifier: String) -> NSComboBox {
        let box = NSComboBox()
        box.addItems(withObjectValues: groups)
        box.numberOfVisibleItems = 10
        box.completes = true
        box.stringValue = value
        box.placeholderString = loc("serverEditor.group.placeholder")
        box.setAccessibleName(loc("serverEditor.group").trimmingColon)
        box.setAccessibilityIdentifier(identifier)
        box.translatesAutoresizingMaskIntoConstraints = false
        box.widthAnchor.constraint(equalToConstant: 260).isActive = true
        return box
    }

    /// Shows the sheet; `nil` = cancelled.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> ServerEditorResult? {
        let session = DialogSession<ServerEditorResult?>(window: window, host: host, placement: placement)
        self.session = session
        session.onPresented = { [weak self] in
            guard let self else { return }
            self.window.makeFirstResponder(self.addressField)
        }
        return await session.run(cancelResult: nil)
    }

    // MARK: Showing the model

    private func update(rebuildsWays: Bool) {
        if addressField.stringValue != model.address { addressField.stringValue = model.address }
        if nameField.stringValue != model.name { nameField.stringValue = model.name }
        systemControl.selectedSegment = Self.systems.firstIndex(of: model.system) ?? -1
        if rebuildsWays { rebuildWays() }
        updateProblems()
    }

    private func rebuildWays() {
        for row in wayRows { row.removeFromSuperview() }
        wayRows = model.ways.enumerated().map { index, way in
            let row = ServerWayRow(way: way, portText: model.portText(of: way), isDefault: way.id == model.ways.first(where: \.kind.isKnown)?.id,
                                   canMoveUp: index > 0, canMoveDown: index + 1 < model.ways.count, width: Self.valueWidth - 4)
            row.onUserName = { [weak self] text in self?.edit(way.id) { $0.setUserName(text, way: way.id) } }
            row.onPort = { [weak self] text in self?.edit(way.id) { $0.setPort(text, way: way.id) } }
            row.onPath = { [weak self] text in self?.edit(way.id) { $0.setPath(text, way: way.id) } }
            row.onPassword = { [weak self] text in self?.edit(way.id) { $0.setPassword(text, way: way.id) } }
            row.onRemovePassword = { [weak self] in
                self?.edit(way.id) { $0.removePassword(way: way.id) }
                self?.feedback.announce(loc("serverEditor.password.removed"))
            }
            row.onSecure = { [weak self] isSecure in
                self?.model.updateWay(way.id) { $0.isSecure = isSecure }
                self?.update(rebuildsWays: true)
            }
            row.onMove = { [weak self] offset in self?.change(focus: way.id) { $0.moveWay(way.id, by: offset) } }
            row.onRemove = { [weak self] in self?.change(focus: nil) { $0.removeWay(way.id) } }
            row.onEndEditing = { [weak self] in
                self?.shownFields.insert(.way(way.id))
                self?.updateProblems()
            }
            waysStack.addArrangedSubview(row)
            return row
        }
    }

    private func edit(_ way: UUID, _ body: (ServerEditorModel) -> Void) {
        body(model)
        updateProblems()
    }

    /// A change of the list itself: its rows are made anew.
    private func change(focus way: UUID?, _ body: (ServerEditorModel) -> Void) {
        body(model)
        update(rebuildsWays: true)
        if let row = wayRows.first(where: { $0.way.id == way }) {
            window.makeFirstResponder(row.initialFocus)
            feedback.announce(loc("serverEditor.wayPosition \(row.way.kind.detailedTitle) \((wayRows.firstIndex(of: row) ?? 0) + 1) \(wayRows.count)"))
        }
    }

    private func updateProblems() {
        let problems = model.problems
        func show(_ field: ServerEditorModel.Field, in label: NSTextField) {
            let problem = shownFields.contains(field) ? problems[field] : nil
            label.stringValue = problem?.message ?? ""
            label.textColor = .systemRed
            label.isHidden = problem == nil
        }
        show(.address, in: addressProblem)
        show(.ways, in: waysProblem)
        for row in wayRows { show(.way(row.way.id), in: row.problemLabel) }
        for row in wayRows { if let way = model.ways.first(where: { $0.id == row.way.id }) { row.showPassword(model.passwordState(of: way), text: model.passwordText(of: way)) } }
        waysStack.layoutSubtreeIfNeeded()
        waysHeight.constant = min(340, max(24, waysStack.fittingSize.height))
        SheetBuilder.fitToContent(window)
    }

    // MARK: Fields

    /// Types an address (tests); `isPasted` fills in the other fields at once.
    public func setAddress(_ text: String, isPasted: Bool) {
        addressField.stringValue = text
        addressChanged(isPasted: isPasted)
    }

    private func addressChanged(isPasted: Bool) {
        let text = addressField.stringValue
        addressLength = text.count
        model.setAddress(text)
        if isPasted, model.takeOverAddress() {
            addressLength = model.address.count
            update(rebuildsWays: true)
        } else {
            updateProblems()
        }
    }

    public func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        if field === addressField {
            // Typing adds one character at a time.
            addressChanged(isPasted: field.stringValue.count > addressLength + 1)
        } else if field === nameField {
            model.setName(field.stringValue)
        } else if field === groupBox {
            model.groupName = groupBox.stringValue
        }
    }

    public func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField, field === addressField, !model.address.isEmpty else { return }
        shownFields.insert(.address)
        let changed = model.takeOverAddress()
        addressLength = model.address.count
        update(rebuildsWays: changed)
    }

    public func comboBoxSelectionDidChange(_ notification: Notification) {
        guard groupBox.indexOfSelectedItem >= 0, let name = groupBox.objectValueOfSelectedItem as? String else { return }
        model.groupName = name
    }

    @objc private func systemChosen(_ sender: NSSegmentedControl) {
        guard Self.systems.indices.contains(sender.selectedSegment) else { return }
        model.setSystem(Self.systems[sender.selectedSegment])
        update(rebuildsWays: true)
    }

    @objc private func wayChosen(_ sender: NSPopUpButton) {
        guard let kind = sender.selectedItem?.representedObject as? String else { return }
        model.addWay(ServerWayKind(rawValue: kind))
        update(rebuildsWays: true)
        if let row = wayRows.last {
            row.scrollToVisible(row.bounds)
            window.makeFirstResponder(row.initialFocus)
        }
    }

    // MARK: Buttons

    /// [Add] or [Save]: saves, or shows what is wrong and goes to the first field with a problem.
    @objc public func savePressed(_ sender: Any?) {
        if let editor = addressField.currentEditor() { model.setAddress(editor.string) }
        if groupBox.currentEditor() != nil { model.groupName = groupBox.stringValue }
        if let result = model.result {
            session?.finish(result)
            return
        }
        shownFields.formUnion([.address, .ways] + model.ways.map { .way($0.id) })
        update(rebuildsWays: false)
        guard let first = model.firstProblem else { return }
        feedback.refuse(first.problem.message)
        switch first.field {
        case .address: window.makeFirstResponder(addressField)
        case .ways: window.makeFirstResponder(addWayButton)
        case .way(let id):
            guard let row = wayRows.first(where: { $0.way.id == id }) else { return }
            row.scrollToVisible(row.bounds)
            window.makeFirstResponder(row.field(for: first.problem))
        }
    }

    @objc private func cancelPressed(_ sender: Any?) { session?.finish(nil) }
}

/// One way in of the editor: its kind, user, port and folder, with buttons for the order.
public final class ServerWayRow: NSStackView, NSTextFieldDelegate {
    /// The way shown.
    public let way: ServerWay
    /// The user name, `nil` for ways without one.
    public private(set) var userField: NSTextField?
    private var userLabel: NSView?
    /// The port.
    public private(set) var portField: NSTextField?
    /// The shared folder of a file way.
    public private(set) var pathField: NSTextField?
    /// The password, `nil` for ways that take none.
    public private(set) var passwordField: NSSecureTextField?
    /// Deletes the saved password.
    public private(set) var removePasswordButton: NSButton?
    /// WebDAV over https.
    public private(set) var secureBox: NSButton?
    /// What is wrong with the way.
    public let problemLabel: NSTextField
    let upButton: NSButton
    let downButton: NSButton
    let removeButton: NSButton
    var onUserName: ((String) -> Void)?
    var onPort: ((String) -> Void)?
    var onPath: ((String) -> Void)?
    var onPassword: ((String) -> Void)?
    var onRemovePassword: (() -> Void)?
    var onSecure: ((Bool) -> Void)?
    var onMove: ((Int) -> Void)?
    var onRemove: (() -> Void)?
    var onEndEditing: (() -> Void)?

    init(way: ServerWay, portText: String, isDefault: Bool, canMoveUp: Bool, canMoveDown: Bool, width: CGFloat) {
        self.way = way
        let title = way.kind.detailedTitle
        problemLabel = SheetBuilder.note(width: width - 20, identifier: "server.way.problem")
        func symbolControl(_ symbol: String, _ label: String) -> NSButton {
            let button = makeButton("", identifier: "server.way.\(symbol)", target: nil, action: nil, help: label)
            button.image = SymbolCatalog.image(symbol, accessibilityDescription: label)
            button.setAccessibleName("\(label), \(title)")
            return button
        }
        upButton = symbolControl("arrow.up", loc("serverEditor.moveUp"))
        downButton = symbolControl("arrow.down", loc("serverEditor.moveDown"))
        removeButton = symbolControl("minus", loc("serverEditor.removeWay"))
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 6
        edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: width).isActive = true
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(isDefault ? "\(title), \(loc("serverEditor.default"))" : title) // lint:allow VoiceOver "name, state"

        let icon = NSImageView(image: SymbolCatalog.image(way.kind.symbolName, pointSize: 13))
        icon.contentTintColor = .secondaryLabelColor
        icon.setAccessibilityElement(false)
        let name = NSTextField(labelWithString: title)
        name.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        let header = NSStackView()
        header.orientation = .horizontal
        header.spacing = 6
        header.translatesAutoresizingMaskIntoConstraints = false
        header.addView(icon, in: .leading)
        header.addView(name, in: .leading)
        if isDefault {
            let badge = NSTextField(labelWithString: loc("serverEditor.default"))
            badge.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            badge.textColor = .secondaryLabelColor
            badge.toolTip = loc("serverEditor.default.help")
            header.addView(badge, in: .leading)
        }
        upButton.isEnabled = canMoveUp
        downButton.isEnabled = canMoveDown
        for (button, action) in [(upButton, #selector(moveWayUp)), (downButton, #selector(moveWayDown)), (removeButton, #selector(removePressed))] {
            button.controlSize = .small
            button.target = self
            button.action = action
            header.addView(button, in: .trailing)
        }
        addArrangedSubview(header)
        header.widthAnchor.constraint(equalToConstant: width - 20).isActive = true
        addDetails(portText: portText)
        addArrangedSubview(problemLabel)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private func addDetails(portText: String) {
        guard way.kind.isKnown else { return }
        if let alias = way.sshAlias {
            addArrangedSubview(FormGridView.note(loc("serverEditor.sshAlias \(alias)"), width: 420))
            return
        }
        func field(_ value: String, _ label: String, width: CGFloat, identifier: String, placeholder: String) -> NSTextField {
            let field = SheetBuilder.textField(value, policy: .path, width: width, identifier: identifier,
                                               label: "\(label.trimmingColon), \(way.kind.detailedTitle)", placeholder: placeholder)
            field.delegate = self
            return field
        }
        var details: [NSView] = []
        func add(_ field: NSTextField, _ label: String) {
            let text = NSTextField(labelWithString: label)
            text.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            text.textColor = .secondaryLabelColor
            text.setAccessibilityElement(false)
            details += [text, field]
        }
        // NFS knows no user name; the shares of the server say who may read them.
        if way.kind != .nfs {
            let user = field(way.userName ?? "", loc("serverEditor.user"), width: 130, identifier: "server.way.user", placeholder: loc("serverEditor.optional"))
            userField = user
            add(user, loc("serverEditor.user"))
            userLabel = details.first
        }
        let usualPort = way.kind.defaultPort(isSecure: way.isSecure).map(String.init) ?? ""
        let port = field(portText, loc("serverEditor.port"), width: 58, identifier: "server.way.port", placeholder: usualPort)
        portField = port
        add(port, loc("serverEditor.port"))
        if way.kind.isFiles {
            let path = field(way.path, loc("serverEditor.path"), width: 124, identifier: "server.way.path",
                             placeholder: way.kind == .nfs ? "" : loc("serverEditor.optional"))
            pathField = path
            add(path, loc("serverEditor.path"))
        }
        addArrangedSubview(FormGridView.row(details, spacing: 6))
        if way.kind.takesPassword { addPassword() }
        if way.kind == .webDAV {
            let box = makeCheckbox(loc("serverEditor.secure"), identifier: "server.way.secure", target: self, action: #selector(secureChanged(_:)))
            box.state = way.isSecure ? .on : .off
            secureBox = box
            addArrangedSubview(box)
        }
    }

    private func addPassword() {
        let label = loc("serverEditor.password")
        let text = NSTextField(labelWithString: label)
        text.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        text.textColor = .secondaryLabelColor
        text.setAccessibilityElement(false)
        let field = SheetBuilder.secureField(width: 200, identifier: "server.way.password", label: "\(label.trimmingColon), \(way.kind.detailedTitle)")
        field.delegate = self
        passwordField = field
        let remove = makeButton(loc("serverEditor.password.remove"), identifier: "server.way.password.remove", target: self, action: #selector(removePasswordPressed),
                                help: loc("serverEditor.password.remove.help"))
        remove.controlSize = .small
        remove.setAccessibleName("\(loc("serverEditor.password.remove.help")), \(way.kind.detailedTitle)") // lint:allow VoiceOver "action, way"
        removePasswordButton = remove
        addArrangedSubview(FormGridView.row([text, field, remove], spacing: 6))
        // The fields of both lines start at the same place.
        if let userLabel { userLabel.widthAnchor.constraint(equalTo: text.widthAnchor).isActive = true }
    }

    /// Shows whether a password is saved, typed or possible.
    func showPassword(_ state: ServerEditorModel.PasswordState, text: String) {
        guard let field = passwordField else { return }
        if field.stringValue != text { field.stringValue = text }
        field.isEnabled = state != .needsUser
        field.placeholderString = switch state {
        case .needsUser: loc("serverEditor.password.needsUser")
        case .saved: loc("serverEditor.password.saved")
        case .empty, .typed: loc("serverEditor.optional")
        }
        removePasswordButton?.isHidden = state != .saved
    }

    /// The control that gets the focus after the row was added or moved.
    var initialFocus: NSView { userField ?? portField ?? removeButton }

    /// The field a problem belongs to.
    func field(for problem: ServerFieldProblem) -> NSView {
        switch problem {
        case .invalidPort: portField ?? initialFocus
        case .invalidPath, .missingPath: pathField ?? initialFocus
        default: initialFocus
        }
    }

    public override func draw(_ dirtyRect: NSRect) {
        NSColor.quaternarySystemFill.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
    }

    public func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        if field === userField { onUserName?(field.stringValue) }
        if field === portField { onPort?(field.stringValue) }
        if field === pathField { onPath?(field.stringValue) }
        if field === passwordField { onPassword?(field.stringValue) }
    }

    public func controlTextDidEndEditing(_ notification: Notification) { onEndEditing?() }

    @objc private func secureChanged(_ sender: NSButton) { onSecure?(sender.state == .on) }
    @objc private func removePasswordPressed() {
        onRemovePassword?()
        // The button goes away; the focus stays in the row.
        window?.makeFirstResponder(passwordField)
    }
    @objc private func moveWayUp() { onMove?(-1) }
    @objc private func moveWayDown() { onMove?(1) }
    @objc private func removePressed() { onRemove?() }
}
