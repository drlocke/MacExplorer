import AppKit
import ExplorerCore
import ExplorerDesign
import Foundation

/// The content of an "Interrupted Action" sheet (OPS-065): the layout of every error and
/// question of a running job.
public nonisolated struct DecisionSheetContent: Hashable, Sendable {
    /// The inline name field of "Rename…" (OPS-068).
    public struct RenameField: Hashable, Sendable {
        /// The button that shows the field and then commits the name.
        public var buttonID: String
        /// The name to start with.
        public var initialName: String
        /// The destination's rules (length limit, forbidden characters).
        public var rules: NameValidator.NameRules
        /// Whether the item is a folder (validation).
        public var isFolder: Bool

        /// A field.
        public init(buttonID: String, initialName: String, rules: NameValidator.NameRules, isFolder: Bool) {
            self.buttonID = buttonID
            self.initialName = initialName
            self.rules = rules
            self.isFolder = isFolder
        }
    }

    /// The job's headline above the title ("Copying 3 items from “A” to “B”").
    public var header: String?
    /// The title ("File Access Denied"); `nil` for alert-style questions.
    public var title: String?
    /// The plain-language message that names the item.
    public var message: String
    /// The text below the message.
    public var informativeText: String?
    /// The item block (icon, name, type, size, date modified).
    public var item: ItemSummary?
    /// The buttons (placed in macOS order).
    public var buttons: [DialogButtonSpec]
    /// The button pressed by ⎋ and ⌘. (`nil`: the button with the cancel role).
    public var escapeButtonID: String?
    /// ⌘-letter shortcuts to buttons that already have another key equivalent (⌘T Try Again
    /// while Try Again is the default button).
    public var commandShortcuts: [Character: String]
    /// The check box title ("Do this for all current items", "Don't ask again").
    public var checkboxTitle: String?
    /// Whether the check box starts checked.
    public var checkboxInitiallyOn: Bool
    /// The More details text (error domain, code, POSIX name, path).
    public var technicalDetails: String?
    /// Buttons shown in More details ("Copy Readable Parts").
    public var detailButtons: [DialogButtonSpec]
    /// The Rename… field, if offered.
    public var rename: RenameField?
    /// Whether the sheet is about an error (warning icon, alert sound).
    public var isError: Bool

    /// A sheet.
    public init(header: String? = nil, title: String? = nil, message: String, informativeText: String? = nil, item: ItemSummary? = nil,
                buttons: [DialogButtonSpec], escapeButtonID: String? = nil, commandShortcuts: [Character: String] = [:],
                checkboxTitle: String? = nil, checkboxInitiallyOn: Bool = false, technicalDetails: String? = nil,
                detailButtons: [DialogButtonSpec] = [], rename: RenameField? = nil, isError: Bool = false) {
        self.header = header
        self.title = title
        self.message = message
        self.informativeText = informativeText
        self.item = item
        self.buttons = buttons
        self.escapeButtonID = escapeButtonID
        self.commandShortcuts = commandShortcuts
        self.checkboxTitle = checkboxTitle
        self.checkboxInitiallyOn = checkboxInitiallyOn
        self.technicalDetails = technicalDetails
        self.detailButtons = detailButtons
        self.rename = rename
        self.isError = isError
    }

    /// The identifier of the ⎋ button.
    public var effectiveEscapeButtonID: String? {
        escapeButtonID ?? buttons.first { $0.role == .cancel }?.id
    }

    /// What VoiceOver hears when the sheet appears: title, message and informative text.
    public var announcement: String {
        [title, message, informativeText].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// The answer of an "Interrupted Action" sheet.
public nonisolated struct DecisionSheetResult: Hashable, Sendable {
    /// The chosen button (or the ⎋ button).
    public var buttonID: String
    /// Whether the check box was checked.
    public var isCheckboxOn: Bool
    /// The shorter name typed in the Rename… field.
    public var renamedName: String?

    /// A result.
    public init(buttonID: String, isCheckboxOn: Bool = false, renamedName: String? = nil) {
        self.buttonID = buttonID
        self.isCheckboxOn = isCheckboxOn
        self.renamedName = renamedName
    }
}

/// The "Interrupted Action" sheet (Windows layout, Mac presentation): header, title, message,
/// item block, the optional Rename… field, the check box, More details and the button row with
/// auxiliary buttons at the leading edge (they keep the sheet open) and the default button at
/// the trailing edge.
public final class DecisionSheet: NSObject {
    /// The content.
    public let content: DecisionSheetContent
    /// The window.
    public let window: DialogWindow
    /// The buttons by identifier (row and details buttons).
    public private(set) var buttons: [String: DialogButton] = [:]
    /// The check box.
    public let checkbox: NSButton?
    /// "More details" / "Fewer details": the disclosure row of the technical details.
    public let detailsRow: DisclosureRow?
    /// The More details disclosure triangle.
    public var detailsDisclosure: NSButton? { detailsRow?.triangle }
    /// The clickable "More details" / "Fewer details" title next to the triangle.
    public var detailsTitleButton: NSButton? { detailsRow?.titleButton }
    /// The container of the technical details (hidden until disclosed).
    public let detailsContainer: NSStackView?
    /// The technical details text.
    public let detailsLabel: NSTextField?
    /// The item block.
    public let itemView: ItemSummaryView?
    /// The message label.
    public let messageLabel: NSTextField
    /// The title label.
    public let titleLabel: NSTextField?
    /// The Rename… field and its byte counter.
    public let renameField: NSTextField?
    /// "12 of 255 bytes".
    public let renameCounter: NSTextField?
    /// The row of the Rename… field (hidden until Rename… is pressed).
    public let renameRow: NSStackView?
    /// Called for auxiliary buttons (Open Disk Utility …); the sheet stays open.
    public var onAuxiliary: ((String) -> Void)?
    /// Called for ⎋ when no button is the ⎋ button (questions whose job ⎋ cancels, OPS-G015).
    public var onUnhandledEscape: (() -> DecisionSheetResult?)?
    private var session: DialogSession<DecisionSheetResult>?
    private var pendingResult: DecisionSheetResult?
    private let environment: DialogEnvironment

    /// Builds the sheet (off-screen until ``run(host:placement:)``).
    public init(content: DecisionSheetContent, environment: DialogEnvironment) {
        self.content = content
        self.environment = environment
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DialogMetrics.spacing + 4
        stack.edgeInsets = NSEdgeInsets(top: DialogMetrics.margin, left: DialogMetrics.margin, bottom: DialogMetrics.margin, right: DialogMetrics.margin)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let textWidth = DialogMetrics.sheetWidth - 2 * DialogMetrics.margin

        if let header = content.header {
            let label = NSTextField(wrappingLabelWithString: header)
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            label.textColor = .secondaryLabelColor
            label.preferredMaxLayoutWidth = textWidth
            stack.addArrangedSubview(label)
        }
        if let title = content.title {
            let label = NSTextField(wrappingLabelWithString: title)
            label.font = .boldSystemFont(ofSize: NSFont.systemFontSize + 2)
            label.preferredMaxLayoutWidth = textWidth
            label.setAccessibilityRole(.staticText)
            stack.addArrangedSubview(label)
            titleLabel = label
        } else {
            titleLabel = nil
        }
        let message = NSTextField(wrappingLabelWithString: content.message)
        message.font = content.title == nil ? .boldSystemFont(ofSize: NSFont.systemFontSize) : .systemFont(ofSize: NSFont.systemFontSize)
        message.preferredMaxLayoutWidth = textWidth
        message.isSelectable = true
        messageLabel = message
        let icon = NSImageView()
        icon.image = SymbolCatalog.image(content.isError ? SymbolCatalog.Glyph.warning.name : "questionmark.circle",
                                         accessibilityDescription: nil, pointSize: 28)
        icon.contentTintColor = content.isError ? .systemYellow : .secondaryLabelColor
        icon.hideFromAccessibility()
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 32).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 32).isActive = true
        let messageColumn = NSStackView(views: [message])
        messageColumn.orientation = .vertical
        messageColumn.alignment = .leading
        messageColumn.spacing = 4
        if let informative = content.informativeText, !informative.isEmpty {
            let label = NSTextField(wrappingLabelWithString: informative)
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            label.textColor = .secondaryLabelColor
            label.preferredMaxLayoutWidth = textWidth - 40
            label.isSelectable = true
            messageColumn.addArrangedSubview(label)
        }
        message.preferredMaxLayoutWidth = textWidth - 40
        let messageRow = NSStackView(views: [icon, messageColumn])
        messageRow.orientation = .horizontal
        messageRow.alignment = .top
        messageRow.spacing = DialogMetrics.spacing
        stack.addArrangedSubview(messageRow)

        if let item = content.item {
            let view = ItemSummaryView(summary: item, environment: environment, width: textWidth - 40)
            let indent = NSStackView(views: [view])
            indent.edgeInsets = NSEdgeInsets(top: 0, left: 40, bottom: 0, right: 0)
            stack.addArrangedSubview(indent)
            itemView = view
        } else {
            itemView = nil
        }

        if let rename = content.rename {
            let field = NSTextField()
            let cell = FileNameTextFieldCell(textCell: rename.initialName)
            cell.isEditable = true
            cell.isBezeled = true
            cell.isScrollable = true
            cell.wraps = false
            cell.inputPolicy = .name(rename.rules)
            field.cell = cell
            field.stringValue = rename.initialName
            field.bezelStyle = .roundedBezel
            field.setAccessibleName(loc("ops.rename.interrupted.fieldLabel"))
            field.setAccessibilityIdentifier("dialog.renameField")
            field.translatesAutoresizingMaskIntoConstraints = false
            field.widthAnchor.constraint(equalToConstant: textWidth - 40 - 110).isActive = true
            let counter = NSTextField(labelWithString: "")
            counter.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
            counter.textColor = .secondaryLabelColor
            let row = NSStackView(views: [field, counter])
            row.orientation = .horizontal
            row.spacing = DialogMetrics.spacing
            row.edgeInsets = NSEdgeInsets(top: 0, left: 40, bottom: 0, right: 0)
            row.isHidden = true
            stack.addArrangedSubview(row)
            renameField = field
            renameCounter = counter
            renameRow = row
        } else {
            renameField = nil
            renameCounter = nil
            renameRow = nil
        }

        if let title = content.checkboxTitle {
            let box = NSButton(checkboxWithTitle: title, target: nil, action: nil)
            box.state = content.checkboxInitiallyOn ? .on : .off
            box.setAccessibilityIdentifier("dialog.checkbox")
            let indent = NSStackView(views: [box])
            indent.edgeInsets = NSEdgeInsets(top: 0, left: 40, bottom: 0, right: 0)
            stack.addArrangedSubview(indent)
            checkbox = box
        } else {
            checkbox = nil
        }

        if let details = content.technicalDetails, !details.isEmpty {
            let disclosureRow = DisclosureRow(title: loc("dialog.moreDetails"), identifier: "dialog.moreDetails")
            stack.addArrangedSubview(disclosureRow)
            let text = NSTextField(wrappingLabelWithString: details)
            text.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
            text.textColor = .secondaryLabelColor
            text.isSelectable = true
            text.preferredMaxLayoutWidth = textWidth
            text.setAccessibilityIdentifier("dialog.technicalDetails")
            let container = NSStackView(views: [text])
            container.orientation = .vertical
            container.alignment = .leading
            container.spacing = DialogMetrics.spacing
            container.isHidden = true
            stack.addArrangedSubview(container)
            detailsRow = disclosureRow
            detailsContainer = container
            detailsLabel = text
        } else {
            detailsRow = nil
            detailsContainer = nil
            detailsLabel = nil
        }

        let buttonRow = NSStackView()
        buttonRow.orientation = .horizontal
        buttonRow.spacing = DialogMetrics.buttonSpacing
        buttonRow.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(buttonRow)
        buttonRow.widthAnchor.constraint(equalToConstant: textWidth).isActive = true

        window = DialogWindow(contentView: stack, title: content.title ?? content.message)
        super.init()

        let ordered = DialogButtonSpec.macOrder(content.buttons)
        let auxiliary = ordered.filter { $0.role == .auxiliary }
        let trailing = ordered.filter { $0.role != .auxiliary }
        for spec in auxiliary {
            let button = DialogButton(spec: spec, target: self, action: #selector(buttonPressed(_:)))
            buttons[spec.id] = button
            buttonRow.addView(button, in: .leading)
        }
        for spec in trailing {
            let button = DialogButton(spec: spec, target: self, action: #selector(buttonPressed(_:)))
            buttons[spec.id] = button
            buttonRow.addView(button, in: .trailing)
        }
        for spec in content.detailButtons {
            let button = DialogButton(spec: spec, target: self, action: #selector(buttonPressed(_:)))
            buttons[spec.id] = button
            detailsContainer?.addArrangedSubview(button)
        }
        detailsRow?.onToggle = { [weak self] expanded in self?.setShowsDetails(expanded) }
        renameField?.target = self
        renameField?.action = #selector(renameFieldCommitted(_:))
        renameField?.delegate = self
        if let id = content.effectiveEscapeButtonID { window.cancelButton = buttons[id] }
        window.keyHandler = { [weak self] key in self?.handle(key) ?? false }
        window.setContentSize(stack.fittingSize)
        window.initialFirstResponder = initialFocusButton
        updateRenameCounter()
    }

    /// The button that gets the initial keyboard focus: the default button, else the ⎋ button,
    /// else the first trailing button.
    public var initialFocusButton: NSButton? {
        if let primary = content.buttons.first(where: { $0.role == .default }) { return buttons[primary.id] }
        if let escape = content.effectiveEscapeButtonID { return buttons[escape] }
        return content.buttons.first.flatMap { buttons[$0.id] }
    }

    /// Presents the sheet and waits for a choice; `cancelResult` answers task cancellation.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement, cancelResult: DecisionSheetResult) async -> DecisionSheetResult {
        if let pendingResult { return pendingResult }
        let session = DialogSession<DecisionSheetResult>(window: window, host: host, placement: placement)
        self.session = session
        session.onPresented = { [weak self] in self?.didPresent() }
        return await session.run(cancelResult: cancelResult)
    }

    /// Presses a button as the user would.
    public func press(_ id: String) {
        guard let button = buttons[id] else { return }
        buttonPressed(button)
    }

    /// Whether the Rename… field is shown.
    public var isRenaming: Bool { renameRow.map { !$0.isHidden } ?? false }

    /// Whether the More details section is expanded.
    public var showsDetails: Bool { detailsContainer.map { !$0.isHidden } ?? false }

    /// Expands or collapses More details.
    public func setShowsDetails(_ shows: Bool) {
        detailsContainer?.isHidden = !shows
        detailsRow?.show(expanded: shows)
        detailsRow?.setTitle(shows ? loc("dialog.fewerDetails") : loc("dialog.moreDetails"))
        window.setContentSize(window.contentView?.fittingSize ?? window.frame.size)
    }

    // MARK: Actions

    private func didPresent() {
        if content.isError { environment.playAlertSound() }
        environment.announce(content.announcement, content.isError ? .high : .medium)
    }

    private func handle(_ key: DialogKey) -> Bool {
        switch key {
        case .command(let character):
            guard let id = content.commandShortcuts[character], let button = buttons[id], button.isEnabled else { return false }
            buttonPressed(button)
            return true
        case .cancel:
            guard content.effectiveEscapeButtonID == nil, let result = onUnhandledEscape?() else { return false }
            finish(result)
            return true
        case .defaultAction:
            if isRenaming, let rename = content.rename, let button = buttons[rename.buttonID] {
                buttonPressed(button)
                return true
            }
            return false
        case .space:
            return false
        }
    }

    @objc private func renameFieldCommitted(_ sender: NSTextField) {
        guard let rename = content.rename, let button = buttons[rename.buttonID] else { return }
        buttonPressed(button)
    }

    @objc private func buttonPressed(_ sender: NSButton) {
        guard let button = sender as? DialogButton, button.isEnabled else { return }
        let spec = button.spec
        if let rename = content.rename, spec.id == rename.buttonID {
            if !isRenaming {
                showRenameField()
                return
            }
            guard let name = validatedRename() else {
                environment.reportRefusal(renameProblem() ?? loc("bulkRename.issue.invalid"))
                return
            }
            finish(DecisionSheetResult(buttonID: spec.id, isCheckboxOn: checkbox?.state == .on, renamedName: name))
            return
        }
        if spec.role == .auxiliary {
            onAuxiliary?(spec.id)
            return
        }
        finish(DecisionSheetResult(buttonID: spec.id, isCheckboxOn: checkbox?.state == .on))
    }

    private func finish(_ result: DecisionSheetResult) {
        if let session {
            session.finish(result)
        } else {
            pendingResult = result
        }
    }

    // MARK: Rename… (OPS-068)

    private func showRenameField() {
        guard let rename = content.rename, let row = renameRow, let field = renameField, let button = buttons[rename.buttonID] else { return }
        row.isHidden = false
        var spec = button.spec
        spec.title = loc("ops.rename.interrupted.commit")
        spec.keyEquivalent = DialogKeyEquivalent.none
        button.apply(spec)
        window.setContentSize(window.contentView?.fittingSize ?? window.frame.size)
        window.makeFirstResponder(field)
        field.currentEditor()?.selectedRange = NSRange(location: 0, length: (field.stringValue as NSString).length)
        updateRenameCounter()
    }

    /// The typed name when it is valid for the destination, else `nil`.
    /// Why the typed name cannot be used, `nil` when it can.
    public func renameProblem() -> String? {
        guard let rename = content.rename, let field = renameField else { return nil }
        let validation = NameValidator.validate(field.stringValue, rules: rename.rules, isFolder: rename.isFolder)
        if validation.isValid { return nil }
        return validation.issues.first { !$0.isWarning }?.localizedDescription
    }

    public func validatedRename() -> String? {
        guard let rename = content.rename, let field = renameField else { return nil }
        let validation = NameValidator.validate(field.stringValue, rules: rename.rules, isFolder: rename.isFolder)
        guard validation.isValid, let name = validation.name else { return nil }
        return name
    }

    /// Updates "12 of 255 bytes" and the commit button.
    public func updateRenameCounter() {
        guard let rename = content.rename, let field = renameField, let counter = renameCounter else { return }
        let posix = FileNameCodec.posix(fromDisplay: field.stringValue)
        let limit = rename.rules.maximumLength
        let used: Int
        switch limit {
        case .utf8Bytes: used = posix.utf8.count
        case .utf16Units: used = posix.utf16.count
        }
        switch limit {
        case .utf8Bytes(let maximum): counter.stringValue = loc("ops.rename.interrupted.bytes \(used) \(maximum)")
        case .utf16Units(let maximum): counter.stringValue = loc("ops.rename.interrupted.characters \(used) \(maximum)")
        }
        let tooLong = used > limit.value
        counter.textColor = tooLong ? .systemRed : .secondaryLabelColor
        counter.setAccessibilityValue(counter.stringValue)
        if isRenaming { buttons[rename.buttonID]?.isEnabled = validatedRename() != nil }
    }
}

extension DecisionSheet: NSTextFieldDelegate {
    public func controlTextDidChange(_ notification: Notification) {
        updateRenameCounter()
    }
}
