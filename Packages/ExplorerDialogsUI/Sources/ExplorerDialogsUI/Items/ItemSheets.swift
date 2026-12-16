import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerOperations
import ExplorerStores
import Foundation
import UniformTypeIdentifiers

// MARK: - New from template (D-44, OPS-096 … OPS-098)

/// The state of the New from Template sheet: the templates, the chosen one and the name of the
/// new item (the template's default name until the user edits it).
@MainActor
public final class NewFromTemplateModel {
    /// The request.
    public let request: NewFromTemplateRequest
    /// The chosen template's index.
    public private(set) var selectedIndex: Int?
    /// The name of the new item.
    public private(set) var name = ""
    private var nameWasEdited = false

    /// A model; the first template is chosen.
    public init(request: NewFromTemplateRequest) {
        self.request = request
        if !request.templates.isEmpty { select(0) }
    }

    /// The chosen template.
    public var selectedTemplate: NewItemTemplate? { selectedIndex.map { request.templates[$0] } }

    /// Chooses a template; an unedited name follows it.
    public func select(_ index: Int) {
        guard request.templates.indices.contains(index) else { return }
        selectedIndex = index
        if !nameWasEdited { name = request.templates[index].defaultName }
    }

    /// The user edited the name.
    public func setName(_ text: String) {
        name = text
        nameWasEdited = true
    }

    /// Why Create is not possible, `nil` when it is.
    public var problem: String? {
        guard let template = selectedTemplate else { return loc("newFromTemplate.problem.template") }
        let validation = NameValidator.validate(name, rules: .apfs, isFolder: template.isFolder)
        if name.trimmingCharacters(in: .whitespaces).isEmpty { return loc("newFromTemplate.problem.name") }
        return validation.issues.first { !$0.isWarning }?.localizedDescription
    }

    /// The result of [Create].
    public var result: NewFromTemplateResult? {
        guard problem == nil, let template = selectedTemplate else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return NewFromTemplateResult(template: template, name: trimmed == template.defaultName ? "" : trimmed)
    }

    /// The SF Symbol of a template.
    public static func symbolName(of template: NewItemTemplate) -> String {
        switch template.source {
        case .builtIn(let type):
            switch type {
            case .textDocument, .markdownDocument: "doc.text"
            case .richTextDocument: "doc.richtext"
            case .bitmapImage: "photo"
            case .compressedFolder: "doc.zipper"
            case .wordDocument, .excelWorksheet, .powerPointPresentation: "doc"
            }
        case .user: template.isFolder ? "folder" : "doc.badge.plus"
        }
    }
}

/// The New from Template sheet: the templates (built-ins of D-44 and the Templates folder), the
/// name of the new item, [Cancel] [Create].
public final class NewFromTemplateSheet: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    /// Refusals and announcements (A11Y-G020, A11Y-G121; set by the dialog owner).
    public var feedback: DialogFeedback = .none
    /// The model.
    public let model: NewFromTemplateModel
    /// The window.
    public let window: DialogWindow
    /// The template list.
    public let tableView = NSTableView()
    /// The name.
    public let nameField: NSTextField
    /// The validation note.
    public let problemLabel: NSTextField
    /// [Create].
    public let createButton: DialogButton
    /// [Cancel].
    public let cancelButton: DialogButton
    private var session: DialogSession<NewFromTemplateResult?>?

    /// A sheet for `model`.
    public init(model: NewFromTemplateModel) {
        self.model = model
        let width: CGFloat = 420
        nameField = SheetBuilder.textField(model.name, policy: .name(.apfs), width: width, identifier: "newFromTemplate.name",
                                           label: loc("newFromTemplate.name").trimmingColon)
        problemLabel = SheetBuilder.note(width: width, identifier: "newFromTemplate.problem")
        createButton = DialogButton(spec: DialogButtonSpec(id: "create", title: loc("newFromTemplate.create"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("template"))
        column.width = width - 20
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.rowHeight = 28
        tableView.style = .inset
        tableView.setAccessibleName(loc("newFromTemplate.listLabel"))
        tableView.setAccessibilityIdentifier("newFromTemplate.list")
        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.widthAnchor.constraint(equalToConstant: width).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 200).isActive = true
        let heading = FormGridView.heading(loc("newFromTemplate.title"))
        let intro = FormGridView.note(loc("newFromTemplate.intro \(model.request.destination.lastPathComponent)"), width: width)
        let nameLabel = NSTextField(labelWithString: loc("newFromTemplate.name"))
        nameField.setAccessibilityTitleUIElement(nameLabel)
        let buttons = SheetBuilder.buttonRow([cancelButton, createButton], width: width)
        let content = SheetBuilder.content([heading, intro, scroll, nameLabel, nameField, problemLabel, buttons])
        window = SheetBuilder.window(content: content, title: loc("newFromTemplate.title"), cancelButton: cancelButton, initialFirstResponder: tableView)
        super.init()
        tableView.dataSource = self
        tableView.delegate = self
        nameField.delegate = self
        createButton.target = self
        createButton.action = #selector(createPressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        tableView.doubleAction = #selector(createPressed(_:))
        tableView.target = self
        tableView.reloadData()
        if let index = model.selectedIndex { tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false) }
        updateProblem()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// Shows the sheet.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> NewFromTemplateResult? {
        let session = DialogSession<NewFromTemplateResult?>(window: window, host: host, placement: placement)
        self.session = session
        session.onPresented = { [weak self] in
            guard let self else { return }
            self.window.makeFirstResponder(self.tableView)
        }
        return await session.run(cancelResult: nil)
    }

    private func updateProblem() {
        let problem = model.problem
        problemLabel.stringValue = problem ?? ""
        problemLabel.textColor = .systemRed
        problemLabel.isHidden = problem == nil
        createButton.isEnabled = problem == nil
    }

    // MARK: Table

    public func numberOfRows(in tableView: NSTableView) -> Int { model.request.templates.count }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let template = model.request.templates[row]
        let cell = NSTableCellView()
        let image = NSImageView(image: SymbolCatalog.image(NewFromTemplateModel.symbolName(of: template), accessibilityDescription: nil))
        image.contentTintColor = .secondaryLabelColor
        image.hideFromAccessibility()
        let title = NSTextField(labelWithString: template.menuTitle)
        title.lineBreakMode = .byTruncatingMiddle
        let stack = FormGridView.row([image, title], spacing: 8)
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor),
            stack.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        cell.setAccessibleName(template.menuTitle)
        return cell
    }

    public func tableViewSelectionDidChange(_ notification: Notification) {
        guard tableView.selectedRow >= 0 else { return }
        model.select(tableView.selectedRow)
        if nameField.stringValue != model.name { nameField.stringValue = model.name }
        updateProblem()
    }

    public func controlTextDidChange(_ notification: Notification) {
        model.setName(nameField.stringValue)
        updateProblem()
    }

    @objc private func createPressed(_ sender: Any?) {
        guard let result = model.result else {
            updateProblem()
            feedback.refuse(model.problem ?? loc("newFromTemplate.problem.name"))
            return
        }
        session?.finish(result)
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(nil)
    }
}

// MARK: - Save Search (SRCH-089, D-59)

/// Presents the save panel of Save Search… (tests answer from a script).
@MainActor
public protocol SaveSearchPanelPresenting: AnyObject {
    /// The file to write and whether to pin it to Quick access; `nil` = cancelled.
    func saveSearch(_ request: SaveSearchRequest, parent: NSWindow?) async -> SaveSearchResult?
}

/// The production save panel: `~/Library/Saved Searches` with the query as the name, the
/// `.savedSearch` type (Finder's Smart Folder) and an "Add to Quick access" accessory.
public final class SystemSaveSearchPanel: SaveSearchPanelPresenting {
    /// A presenter.
    public init() {}

    /// The type of `.savedSearch` files.
    public static var savedSearchType: UTType {
        UTType("com.apple.finder.smart-folder") ?? UTType(filenameExtension: SavedSearchStore.fileExtension) ?? .propertyList
    }

    public func saveSearch(_ request: SaveSearchRequest, parent: NSWindow?) async -> SaveSearchResult? {
        let panel = NSSavePanel()
        panel.title = loc("saveSearch.title")
        panel.prompt = loc("saveSearch.save")
        panel.nameFieldStringValue = request.suggestedName
        panel.directoryURL = request.suggestedFolder
        panel.allowedContentTypes = [Self.savedSearchType]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = true
        panel.showsTagField = true
        panel.tagNames = []
        let accessory = SaveSearchAccessory()
        panel.accessoryView = accessory.view
        let response: NSApplication.ModalResponse
        if let parent, parent.isVisible {
            response = await panel.beginSheetModal(for: parent)
        } else {
            response = panel.runModal()
        }
        guard response == .OK, let url = panel.url else { return nil }
        return SaveSearchResult(url: url, addsToQuickAccess: accessory.addsToQuickAccess, tags: panel.tagNames ?? [])
    }
}

/// The accessory of the save panel: [ ] Add to Quick access.
@MainActor
final class SaveSearchAccessory {
    let checkbox = makeCheckbox(loc("saveSearch.addToQuickAccess"), identifier: "saveSearch.addToQuickAccess", target: nil, action: nil,
                                help: loc("saveSearch.addToQuickAccess.help"))
    let view: NSView

    init() {
        let stack = NSStackView(views: [checkbox])
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 20, bottom: 8, right: 20)
        view = stack
        view.frame = NSRect(origin: .zero, size: stack.fittingSize)
    }

    var addsToQuickAccess: Bool { checkbox.state == .on }
}

// MARK: - Runner

/// Runs New from Template and Save Search for `DialogPresenting`.
public final class ItemDialogs {
    /// The environment.
    public let environment: DialogEnvironment
    /// The host.
    public let host: any DialogPresentationHost
    /// Resolves anchors to browser windows.
    public var placement: DialogPlacementResolver?
    /// The save panel.
    public var saveSearchPanel: any SaveSearchPanelPresenting
    /// The template sheet shown last (tests).
    public private(set) var currentTemplateSheet: NewFromTemplateSheet?
    /// The New Alias wizard shown last (tests).
    public internal(set) var currentAliasWizard: NewAliasWizardSheet?

    /// A runner.
    public init(environment: DialogEnvironment, host: any DialogPresentationHost, placement: DialogPlacementResolver? = nil,
                saveSearchPanel: any SaveSearchPanelPresenting = SystemSaveSearchPanel()) {
        self.environment = environment
        self.host = host
        self.placement = placement
        self.saveSearchPanel = saveSearchPanel
    }

    private func resolve(_ anchor: DialogAnchor) -> DialogPlacement {
        placement?.placement(for: DialogAnchor(windowID: anchor.windowID)) ?? .applicationModal
    }

    /// `DialogPresenting.newFromTemplate(_:anchor:)`.
    public func newFromTemplate(_ request: NewFromTemplateRequest, anchor: DialogAnchor) async -> NewFromTemplateResult? {
        await newFromTemplate(request, placement: resolve(anchor))
    }

    /// New from Template at an explicit placement.
    public func newFromTemplate(_ request: NewFromTemplateRequest, placement: DialogPlacement) async -> NewFromTemplateResult? {
        guard !request.templates.isEmpty else { return nil }
        let sheet = NewFromTemplateSheet(model: NewFromTemplateModel(request: request))
        sheet.feedback = DialogFeedback(environment: environment)
        currentTemplateSheet = sheet
        environment.announce(sheet.window.title, .medium)
        return await sheet.run(host: host, placement: placement)
    }

    /// `DialogPresenting.saveSearch(_:anchor:)`: the save panel as a sheet on the browser window.
    public func saveSearch(_ request: SaveSearchRequest, anchor: DialogAnchor) async -> SaveSearchResult? {
        await saveSearchPanel.saveSearch(request, parent: resolve(anchor).parent)
    }
}
