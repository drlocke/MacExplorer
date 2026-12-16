import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The rule the Batch Rename sheet edits, with every field of every mode so switching modes
/// keeps the typed values (OPS-094).
public struct BulkRenameRuleState: Hashable, Sendable {
    /// The modes of the sheet.
    public enum Mode: String, Hashable, Sendable, CaseIterable {
        case replaceText, addText, format, changeCase

        /// The localized title.
        public var title: String {
            switch self {
            case .replaceText: loc("bulkRename.mode.replaceText")
            case .addText: loc("bulkRename.mode.addText")
            case .format: loc("bulkRename.mode.format")
            case .changeCase: loc("bulkRename.mode.changeCase")
            }
        }
    }

    public var mode: Mode = .replaceText
    public var replace = RenamePlan.ReplaceText(find: "", replacement: "")
    public var add = RenamePlan.AddText(text: "")
    public var format = RenamePlan.Format(customText: "")
    public var changeCase = RenamePlan.ChangeCase(mode: .lowercase)

    /// A default state.
    public init() {}

    /// The state of stored rules (`ui.batchRename.lastRules`); the first rule decides the mode.
    public init(rules: [SettingValue]) {
        self.init()
        for value in rules {
            guard let rule = try? value.decoded(as: RenamePlan.Rule.self) else { continue }
            switch rule {
            case .replaceText(let rule): replace = rule; mode = .replaceText
            case .addText(let rule): add = rule; mode = .addText
            case .format(let rule): format = rule; mode = .format
            case .changeCase(let rule): changeCase = rule; mode = .changeCase
            }
            break
        }
    }

    /// The rule of the current mode.
    public var rule: RenamePlan.Rule {
        switch mode {
        case .replaceText: .replaceText(replace)
        case .addText: .addText(add)
        case .format: .format(format)
        case .changeCase: .changeCase(changeCase)
        }
    }

    /// The plan.
    public var plan: RenamePlan { RenamePlan(rules: [rule]) }

    /// The rules to remember.
    public var storedRules: [SettingValue] { (try? SettingValue(encoding: rule)).map { [$0] } ?? [] }
}

/// The Batch Rename sheet (OPS-094): the modes Replace Text, Add Text, Format and Change Case,
/// and a live preview table (old name → new name) that marks invalid names, duplicates inside
/// the batch and collisions with other items; [Rename] is disabled while any row has a problem.
/// Every text field is a verbatim name field (OPS-G001).
public final class BulkRenameSheet: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    /// The window.
    public let window: DialogWindow
    /// The rule being edited.
    public private(set) var state: BulkRenameRuleState
    /// The preview.
    public private(set) var preview = RenamePlan().preview(items: [])
    /// The mode pop-up.
    public let modePopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    /// The preview table.
    public let tableView = NSTableView()
    /// The summary under the table ("2 names can’t be used").
    public let statusLabel = NSTextField(labelWithString: "")
    /// [Rename].
    public let renameButton: DialogButton
    /// [Cancel].
    public let cancelButton: DialogButton
    /// "?": the help topic on renaming (MAC-G084), installed by the runner.
    public private(set) var helpButton: ContextHelpButton?
    private var buttonRow: NSStackView?

    // Replace Text
    public let findField = BulkRenameSheet.nameField("bulkRename.find")
    public let replaceField = BulkRenameSheet.nameField("bulkRename.replaceWith")
    public let caseBox: NSButton
    public let regexBox: NSButton
    public let targetPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    // Add Text
    public let addField = BulkRenameSheet.nameField("bulkRename.addText")
    public let positionPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    // Format
    public let formatStylePopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    public let customField = BulkRenameSheet.nameField("bulkRename.customFormat")
    public let formatPositionPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    public let startField = NSTextField()
    public let digitsPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    public let dateFormatPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    // Change Case
    public let casePopUp = NSPopUpButton(frame: .zero, pullsDown: false)

    private let items: [FileItem]
    private let nameRules: NameValidator.NameRules
    private let locale: Locale
    private let timeZone: TimeZone
    private var takenNames: Set<String> = []
    private var session: DialogSession<BulkRenameResult?>?
    private let modeViews: [BulkRenameRuleState.Mode: NSView]
    /// The date formats of Format ▸ Name and Date.
    static let dateFormats = ["yyyy-MM-dd", "yyyyMMdd", "dd.MM.yyyy", "yyyy-MM-dd HH.mm.ss"] // lint:allow Format ▸ Name and Date: fixed file-name date patterns

    /// A sheet for the items (view order) with the name rules of their folder.
    public init(request: BulkRenameRequest, nameRules: NameValidator.NameRules, locale: Locale = LocalizationOverride.formattingLocale,
                timeZone: TimeZone = .autoupdatingCurrent) {
        items = request.items
        self.nameRules = nameRules
        self.locale = locale
        self.timeZone = timeZone
        state = BulkRenameRuleState(rules: request.lastRules)
        caseBox = makeCheckbox(loc("bulkRename.matchCase"), identifier: "bulkRename.matchCase", target: nil, action: nil)
        regexBox = makeCheckbox(loc("bulkRename.regex"), identifier: "bulkRename.regex", target: nil, action: nil)
        renameButton = DialogButton(spec: DialogButtonSpec(id: "rename", title: loc("bulkRename.rename"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)

        let valueWidth: CGFloat = 300
        func grid(_ rows: [(String, NSView)]) -> NSView {
            let form = FormGridView(valueWidth: valueWidth)
            for (index, row) in rows.enumerated() {
                if row.0.isEmpty { form.addValueOnlyRow("r\(index)", value: row.1) } else { form.addRow("r\(index)", label: row.0, value: row.1) }
            }
            return form
        }
        for field in [findField, replaceField, addField, customField] {
            field.translatesAutoresizingMaskIntoConstraints = false
            field.widthAnchor.constraint(equalToConstant: valueWidth).isActive = true
        }
        let startCell = NSTextFieldCell(textCell: "1")
        startCell.isEditable = true
        startCell.isBezeled = true
        startField.cell = startCell
        startField.bezelStyle = .roundedBezel
        let numberFormatter = NumberFormatter()
        numberFormatter.allowsFloats = false
        numberFormatter.minimum = 0
        numberFormatter.locale = locale
        startField.formatter = numberFormatter
        startField.setAccessibleName(loc("bulkRename.startAt"))
        startField.setAccessibilityIdentifier("bulkRename.startAt")
        startField.translatesAutoresizingMaskIntoConstraints = false
        startField.widthAnchor.constraint(equalToConstant: 80).isActive = true
        modeViews = [
            .replaceText: grid([(loc("bulkRename.findLabel"), findField), (loc("bulkRename.replaceLabel"), replaceField),
                                (loc("bulkRename.applyToLabel"), targetPopUp), ("", caseBox), ("", regexBox)]),
            .addText: grid([(loc("bulkRename.addLabel"), addField), (loc("bulkRename.whereLabel"), positionPopUp)]),
            .format: grid([(loc("bulkRename.formatLabel"), formatStylePopUp), (loc("bulkRename.customLabel"), customField),
                           (loc("bulkRename.whereLabel"), formatPositionPopUp), (loc("bulkRename.startLabel"), startField),
                           (loc("bulkRename.digitsLabel"), digitsPopUp), (loc("bulkRename.dateFormatLabel"), dateFormatPopUp)]),
            .changeCase: grid([(loc("bulkRename.caseLabel"), casePopUp)]),
        ]
        let modeRow = FormGridView.row([NSTextField(labelWithString: loc("bulkRename.modeLabel")), modePopUp])
        modeRow.alignment = .centerY
        let modeContainer = NSStackView(views: Array(modeViews.values))
        modeContainer.orientation = .vertical
        modeContainer.alignment = .leading
        let original = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("original"))
        original.title = loc("bulkRename.column.original")
        original.width = 230
        let proposed = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("proposed"))
        proposed.title = loc("bulkRename.column.proposed")
        proposed.width = 250
        tableView.addTableColumn(original)
        tableView.addTableColumn(proposed)
        tableView.rowHeight = 20
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.allowsEmptySelection = true
        tableView.setAccessibleName(loc("bulkRename.previewLabel"))
        tableView.setAccessibilityIdentifier("bulkRename.preview")
        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.widthAnchor.constraint(equalToConstant: 500).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 200).isActive = true
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        statusLabel.setAccessibilityIdentifier("bulkRename.status")
        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.spacing = DialogMetrics.buttonSpacing
        buttons.translatesAutoresizingMaskIntoConstraints = false
        buttons.widthAnchor.constraint(equalToConstant: 500).isActive = true
        buttons.addView(cancelButton, in: .trailing)
        buttons.addView(renameButton, in: .trailing)
        buttonRow = buttons
        let title = loc("bulkRename.title \(request.items.count)")
        let heading = FormGridView.heading(title)
        let stack = NSStackView(views: [heading, modeRow, modeContainer, scroll, statusLabel, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DialogMetrics.spacing + 2
        stack.edgeInsets = NSEdgeInsets(top: DialogMetrics.margin, left: DialogMetrics.margin, bottom: DialogMetrics.margin, right: DialogMetrics.margin)
        window = DialogWindow(contentView: stack, title: title)
        window.cancelButton = cancelButton
        super.init()
        configurePopUps()
        for field in [findField, replaceField, addField, customField, startField] { field.delegate = self }
        for control in [caseBox, regexBox, modePopUp, targetPopUp, positionPopUp, formatStylePopUp, formatPositionPopUp, digitsPopUp, dateFormatPopUp,
                        casePopUp] as [NSControl] {
            control.target = self
            control.action = #selector(controlChanged(_:))
        }
        tableView.dataSource = self
        tableView.delegate = self
        renameButton.target = self
        renameButton.action = #selector(renamePressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        showState()
        recompute()
        window.setContentSize(stack.fittingSize)
        window.initialFirstResponder = modePopUp
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// Puts the "?" button at the leading edge of the button row (MAC-G084).
    func installHelpButton(_ button: ContextHelpButton?) {
        guard helpButton == nil, let button else { return }
        helpButton = button
        buttonRow?.insertHelpButton(button)
    }

    /// A verbatim single-line field (OPS-G001).
    static func nameField(_ key: String) -> NSTextField {
        let field = NSTextField()
        let cell = FileNameTextFieldCell(textCell: "")
        cell.isEditable = true
        cell.isBezeled = true
        cell.isScrollable = true
        cell.wraps = false
        cell.inputPolicy = .search
        field.cell = cell
        field.bezelStyle = .roundedBezel
        field.setAccessibilityIdentifier(key)
        return field
    }

    private func configurePopUps() {
        func fill(_ popUp: NSPopUpButton, _ titles: [String], identifier: String, label: String) {
            popUp.removeAllItems()
            popUp.addItems(withTitles: titles)
            popUp.setAccessibilityIdentifier(identifier)
            popUp.setAccessibleName(label)
        }
        fill(modePopUp, BulkRenameRuleState.Mode.allCases.map(\.title), identifier: "bulkRename.mode", label: loc("bulkRename.modeLabel"))
        fill(targetPopUp, [loc("bulkRename.target.baseName"), loc("bulkRename.target.extension"), loc("bulkRename.target.wholeName")],
             identifier: "bulkRename.target", label: loc("bulkRename.applyToLabel"))
        fill(positionPopUp, [loc("bulkRename.position.after"), loc("bulkRename.position.before")], identifier: "bulkRename.position",
             label: loc("bulkRename.whereLabel"))
        fill(formatStylePopUp, [loc("bulkRename.style.index"), loc("bulkRename.style.counter"), loc("bulkRename.style.date")],
             identifier: "bulkRename.style", label: loc("bulkRename.formatLabel"))
        fill(formatPositionPopUp, [loc("bulkRename.position.after"), loc("bulkRename.position.before")], identifier: "bulkRename.formatPosition",
             label: loc("bulkRename.whereLabel"))
        fill(digitsPopUp, (1...6).map { String($0) }, identifier: "bulkRename.digits", label: loc("bulkRename.digitsLabel"))
        fill(dateFormatPopUp, Self.dateFormats.map { sample(forDateFormat: $0) }, identifier: "bulkRename.dateFormat", label: loc("bulkRename.dateFormatLabel"))
        fill(casePopUp, [loc("bulkRename.case.lower"), loc("bulkRename.case.upper"), loc("bulkRename.case.title"), loc("bulkRename.case.sentence")],
             identifier: "bulkRename.case", label: loc("bulkRename.caseLabel"))
        for field in [findField, replaceField, addField, customField] {
            field.setAccessibleName(field.accessibilityIdentifier() == "bulkRename.find" ? loc("bulkRename.findLabel")
                : field.accessibilityIdentifier() == "bulkRename.replaceWith" ? loc("bulkRename.replaceLabel")
                : field.accessibilityIdentifier() == "bulkRename.addText" ? loc("bulkRename.addLabel") : loc("bulkRename.customLabel"))
        }
    }

    private func sample(forDateFormat format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateFormat = format // lint:allow Format ▸ Name and Date: fixed file-name date patterns
        return formatter.string(from: Date(timeIntervalSinceReferenceDate: 812_000_000))
    }

    /// Shows the sheet; the renames and rules on Rename, `nil` on Cancel.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> BulkRenameResult? {
        let session = DialogSession<BulkRenameResult?>(window: window, host: host, placement: placement)
        self.session = session
        return await session.run(cancelResult: nil)
    }

    /// The names of other items in the folders (collisions, OPS-089).
    public func setTakenNames(_ names: Set<String>) {
        takenNames = Set(names.map { $0.precomposedStringWithCanonicalMapping.lowercased() })
        recompute()
    }

    // MARK: State ↔ controls

    private func showState() {
        modePopUp.selectItem(at: BulkRenameRuleState.Mode.allCases.firstIndex(of: state.mode) ?? 0)
        for (mode, view) in modeViews { view.isHidden = mode != state.mode }
        findField.stringValue = state.replace.find
        replaceField.stringValue = state.replace.replacement
        caseBox.state = state.replace.isCaseSensitive ? .on : .off
        regexBox.state = state.replace.usesRegularExpression ? .on : .off
        targetPopUp.selectItem(at: [RenamePlan.Target.baseName, .pathExtension, .wholeName].firstIndex(of: state.replace.target) ?? 0)
        addField.stringValue = state.add.text
        positionPopUp.selectItem(at: state.add.position == .afterName ? 0 : 1)
        formatStylePopUp.selectItem(at: [RenamePlan.Format.Style.nameAndIndex, .nameAndCounter, .nameAndDate].firstIndex(of: state.format.style) ?? 0)
        customField.stringValue = state.format.customText
        formatPositionPopUp.selectItem(at: state.format.position == .afterName ? 0 : 1)
        startField.integerValue = state.format.startNumber
        digitsPopUp.selectItem(at: max(0, min(5, state.format.minimumDigits - 1)))
        dateFormatPopUp.selectItem(at: Self.dateFormats.firstIndex(of: state.format.dateFormat) ?? 0)
        casePopUp.selectItem(at: [RenamePlan.ChangeCase.Mode.lowercase, .uppercase, .titleCase, .sentenceCase].firstIndex(of: state.changeCase.mode) ?? 0)
        let isDate = state.format.style == .nameAndDate
        digitsPopUp.isEnabled = state.format.style == .nameAndIndex
        dateFormatPopUp.isEnabled = isDate
        startField.isEnabled = !isDate
    }

    private func readControls() {
        state.mode = BulkRenameRuleState.Mode.allCases[max(0, modePopUp.indexOfSelectedItem)]
        state.replace.find = findField.stringValue
        state.replace.replacement = replaceField.stringValue
        state.replace.isCaseSensitive = caseBox.state == .on
        state.replace.usesRegularExpression = regexBox.state == .on
        state.replace.target = [RenamePlan.Target.baseName, .pathExtension, .wholeName][max(0, targetPopUp.indexOfSelectedItem)]
        state.add.text = addField.stringValue
        state.add.position = positionPopUp.indexOfSelectedItem == 1 ? .beforeName : .afterName
        state.format.style = [RenamePlan.Format.Style.nameAndIndex, .nameAndCounter, .nameAndDate][max(0, formatStylePopUp.indexOfSelectedItem)]
        state.format.customText = customField.stringValue
        state.format.position = formatPositionPopUp.indexOfSelectedItem == 1 ? .beforeName : .afterName
        state.format.startNumber = max(0, startField.integerValue)
        state.format.minimumDigits = digitsPopUp.indexOfSelectedItem + 1
        state.format.dateFormat = Self.dateFormats[max(0, dateFormatPopUp.indexOfSelectedItem)] // lint:allow Format ▸ Name and Date: fixed file-name date patterns
        state.changeCase.mode = [RenamePlan.ChangeCase.Mode.lowercase, .uppercase, .titleCase, .sentenceCase][max(0, casePopUp.indexOfSelectedItem)]
    }

    /// Replaces the rule (tests and the controls).
    public func setState(_ newState: BulkRenameRuleState) {
        state = newState
        showState()
        recompute()
    }

    @objc private func controlChanged(_ sender: Any?) {
        readControls()
        showState()
        recompute()
    }

    public func controlTextDidChange(_ obj: Notification) {
        readControls()
        recompute()
    }

    // MARK: Preview

    private func recompute() {
        let planItems = items.map { RenamePlan.Item(name: $0.displayName, isFolder: $0.isFolderLike, date: $0.dateCreated ?? $0.dateModified) }
        let taken = takenNames
        preview = state.plan.preview(items: planItems, nameRules: nameRules, locale: locale, timeZone: timeZone) { name in
            taken.contains(name.precomposedStringWithCanonicalMapping.lowercased())
        }
        tableView.reloadData()
        renameButton.isEnabled = preview.canRename
        let problems = preview.rows.filter { !$0.isValid }.count
        let changes = preview.rows.filter(\.isChanged).count
        statusLabel.stringValue = problems > 0 ? loc("bulkRename.status.problems \(problems)") : loc("bulkRename.status.changes \(changes)")
        statusLabel.textColor = problems > 0 ? .systemRed : .secondaryLabelColor
    }

    /// The text of a row's problem.
    public static func issueText(_ issues: [RenamePlan.Issue]) -> String? {
        guard let issue = issues.first else { return nil }
        switch issue {
        case .invalidName(let nameIssues): return nameIssues.first?.localizedDescription ?? loc("bulkRename.issue.invalid")
        case .duplicateInBatch: return loc("bulkRename.issue.duplicate")
        case .conflictsWithExistingItem: return loc("bulkRename.issue.exists")
        case .invalidPattern: return loc("bulkRename.issue.pattern")
        }
    }

    @objc private func renamePressed(_ sender: Any?) {
        readControls()
        recompute()
        guard preview.canRename else { return }
        let renames = zip(items, preview.rows).filter { $0.1.isChanged }.map { BatchRenameEntry(url: $0.0.url, newName: $0.1.proposed) }
        session?.finish(BulkRenameResult(renames: renames, rules: state.storedRules))
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(nil)
    }

    // MARK: Table

    public func numberOfRows(in tableView: NSTableView) -> Int { preview.rows.count }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let entry = preview.rows[row]
        let isProposed = tableColumn?.identifier.rawValue == "proposed"
        let text = NSTextField(labelWithString: isProposed ? entry.proposed : entry.original)
        text.lineBreakMode = .byTruncatingMiddle
        guard isProposed else {
            text.setAccessibleName(loc("bulkRename.column.original"))
            return text
        }
        let issue = Self.issueText(entry.issues)
        if let issue {
            text.textColor = .systemRed
            let marker = NSImageView(image: SymbolCatalog.image("exclamationmark.triangle.fill", accessibilityDescription: issue))
            marker.contentTintColor = .systemRed
            marker.toolTip = issue
            let stack = FormGridView.row([marker, text], spacing: 4)
            stack.alignment = .centerY
            stack.toolTip = issue
            stack.setAccessibilityElement(true)
            stack.setAccessibilityRole(.staticText)
            stack.setAccessibleName(loc("bulkRename.row.problem \(entry.proposed) \(issue)"))
            return stack
        }
        text.textColor = entry.isChanged ? .labelColor : .secondaryLabelColor
        text.setAccessibleName(loc("bulkRename.column.proposed"))
        return text
    }
}

/// Runs Batch Rename for `DialogPresenting.bulkRename(_:anchor:)`.
public final class BulkRenameDialog {
    /// The app model.
    public let app: AppModel
    /// The environment.
    public let environment: DialogEnvironment
    /// The host.
    public let host: any DialogPresentationHost
    /// Resolves anchors to browser windows, `nil` = app-modal.
    public var placement: DialogPlacementResolver?
    /// The sheet shown last (tests).
    public private(set) var currentSheet: BulkRenameSheet?

    /// A runner.
    public init(app: AppModel, environment: DialogEnvironment, host: any DialogPresentationHost, placement: DialogPlacementResolver? = nil) {
        self.app = app
        self.environment = environment
        self.host = host
        self.placement = placement
    }

    /// `DialogPresenting.bulkRename(_:anchor:)`; `nil` = cancelled.
    public func bulkRename(_ request: BulkRenameRequest, anchor: DialogAnchor) async -> BulkRenameResult? {
        let placement = placement?.placement(for: DialogAnchor(windowID: anchor.windowID)) ?? .applicationModal
        return await bulkRename(request, placement: placement)
    }

    /// Batch Rename at an explicit placement.
    public func bulkRename(_ request: BulkRenameRequest, placement: DialogPlacement) async -> BulkRenameResult? {
        guard let first = request.items.first else { return nil }
        let folder = first.url.deletingLastPathComponent()
        let sheet = BulkRenameSheet(request: request, nameRules: app.nameRules(for: folder), locale: environment.formatter.locale,
                                    timeZone: environment.formatter.timeZone)
        currentSheet = sheet
        sheet.installHelpButton(ContextHelpButton.make(anchor: ContextHelp.rename, environment: environment))
        environment.announce(sheet.window.title, .medium)
        let selected = Set(request.items.map { $0.url.dialogPath })
        let folders = Set(request.items.map { $0.url.deletingLastPathComponent() })
        let probe = app.services.addressProbe
        Task { [weak sheet] in
            var names = Set<String>()
            for folder in folders {
                for child in await probe.children(of: folder) where !selected.contains(folder.appending(component: child.name).dialogPath) { // posix-name: readdir name of the probe
                    names.insert(FileNameCodec.display(child.name))
                }
            }
            sheet?.setTakenNames(names)
        }
        return await sheet.run(host: host, placement: placement)
    }
}
