import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The texts of the folder picker per purpose (OPS-017, OPS-018, DEV-083 …).
public enum FolderPickerTexts {
    /// The sheet title.
    public static func title(for purpose: FolderPickerRequest.Purpose) -> String {
        switch purpose {
        case .moveTo: loc("folderPicker.title.moveTo")
        case .copyTo: loc("folderPicker.title.copyTo")
        case .extractTo: loc("folderPicker.title.extractTo")
        case .chooseFolder, .startLocation, .gitRepository: loc("folderPicker.title.chooseFolder")
        case .fixAlias: loc("folderPicker.title.fixAlias")
        case .newLibraryLocation: loc("folderPicker.title.libraryLocation")
        }
    }

    /// The message: "Select the place where you want to move “Report.pdf”. Then click the Move
    /// button." (plural for several items).
    public static func message(for request: FolderPickerRequest, itemName: String?) -> String {
        switch request.purpose {
        case .moveTo:
            if request.itemCount == 1, let itemName { return loc("folderPicker.message.moveOne \(itemName)") }
            return loc("folderPicker.message.moveMany \(request.itemCount)")
        case .copyTo:
            if request.itemCount == 1, let itemName { return loc("folderPicker.message.copyOne \(itemName)") }
            return loc("folderPicker.message.copyMany \(request.itemCount)")
        case .extractTo: return loc("folderPicker.message.extractTo")
        case .fixAlias: return loc("folderPicker.message.fixAlias")
        case .newLibraryLocation: return loc("folderPicker.message.libraryLocation")
        case .startLocation: return loc("folderPicker.message.startLocation")
        case .gitRepository: return loc("folderPicker.message.gitRepository")
        case .chooseFolder: return loc("folderPicker.message.chooseFolder")
        }
    }

    /// The default button: Move / Copy / Extract / Choose.
    public static func prompt(for purpose: FolderPickerRequest.Purpose) -> String {
        switch purpose {
        case .moveTo: loc("folderPicker.button.move")
        case .copyTo: loc("folderPicker.button.copy")
        case .extractTo: loc("folderPicker.button.extract")
        case .chooseFolder, .startLocation, .fixAlias, .newLibraryLocation, .gitRepository: loc("folderPicker.button.choose")
        }
    }
}

/// A row of the folder picker's outline.
@MainActor
final class FolderPickerNode: NSObject {
    enum Kind: Equatable {
        case header(String)
        case folder(DirectoryTreeKey)
    }

    let kind: Kind
    let title: String
    let isRoot: Bool

    init(kind: Kind, title: String, isRoot: Bool) {
        self.kind = kind
        self.title = title
        self.isRoot = isRoot
    }

    var key: DirectoryTreeKey? {
        if case .folder(let key) = kind { return key }
        return nil
    }

    var url: URL? { key?.folderURL }
}

/// MacExplorer's own folder picker (Move to Folder…, Copy to Folder…, Extract to…, Choose
/// Folder…; OPS-017, OPS-018, OPS-019, CMD-456, NAV-172): recent destinations, the folders
/// of the Mac as a lazily loaded tree, the breadcrumb of the selected folder (a click on a
/// component selects that folder), a path field that accepts typed paths (`~` and variables)
/// with AutoSuggest (the Go to Folder completion: ↓/↑ choose, ⇥ completes, ↩ goes), [New
/// Folder], and ⌘↑ for the enclosing folder with the previous folder selected.
///
/// The breadcrumb, the path field, the lists and the button row share one width that grows
/// when the buttons need more (German, the app text size: A11Y-G083), and the button row ends at
/// the trailing margin.
public final class FolderPickerSheet: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate, NSTextFieldDelegate {
    /// Refusals and announcements (A11Y-G020, A11Y-G121; set by the dialog owner).
    public var feedback: DialogFeedback = .none
    /// The app text size of the rows (A11Y-G081; set by the dialog owner).
    public var textScaling: DialogTextScaler?
    /// The window.
    public let window: DialogWindow
    /// The outline.
    public let outlineView = FolderPickerOutlineView()
    /// The path field.
    public let pathField = NSTextField()
    /// The breadcrumb of the selected folder (NAV-172).
    public let breadcrumb: NSPathControl = FolderPickerBreadcrumb()
    /// The AutoSuggest list under the path field (hidden while there is nothing to suggest).
    public let suggestionTable = NSTableView()
    /// Why a typed path cannot be shown ("MacExplorer can’t find “…”.").
    public let problemLabel = NSTextField(wrappingLabelWithString: "")
    /// The suggestions for the typed path.
    public private(set) var suggestions: [GoToFolderSuggestion] = []
    /// The folders of the breadcrumb's components, root first.
    public private(set) var breadcrumbFolders: [URL] = []
    /// [New Folder].
    public let newFolderButton: DialogButton
    /// The default button (Move, Copy, Extract, Choose).
    public let chooseButton: DialogButton
    /// [Cancel].
    public let cancelButton: DialogButton
    /// The message.
    public let messageLabel: NSTextField
    /// The request.
    public let request: FolderPickerRequest

    private let app: AppModel
    private let tree: DirectoryTree
    private var treeObserver: ObserverToken?
    private var roots: [FolderPickerNode] = []
    private var nodes: [DirectoryTreeKey: FolderPickerNode] = [:]
    private var session: DialogSession<URL?>?
    private var selectedURL: URL?
    private let suggestionScroll = NSScrollView()
    private lazy var suggestionList = FolderPickerSuggestionList(sheet: self)
    private var suggestionTask: Task<Void, Never>?
    private var isApplyingSuggestion = false

    /// A picker for `request`.
    public init(request: FolderPickerRequest, app: AppModel, itemName: String? = nil) {
        self.request = request
        self.app = app
        let options = DirectoryTreeOptions(foldersOnly: !request.allowsFiles, includesArchives: false,
                                           showsHiddenItems: app.settings[AppSettings.Keys.viewShowHiddenItems])
        tree = DirectoryTree(lister: app.services.lister, watcher: app.services.watcher, subfolders: app.services.locations.subfolders,
                             archives: nil, scheduler: app.scheduler, options: options)
        let title = FolderPickerTexts.title(for: request.purpose)
        messageLabel = NSTextField(wrappingLabelWithString: FolderPickerTexts.message(for: request, itemName: itemName))
        newFolderButton = DialogButton(spec: DialogButtonSpec(id: "newFolder", title: loc("folderPicker.newFolder"), role: .auxiliary),
                                       target: nil, action: nil)
        chooseButton = DialogButton(spec: DialogButtonSpec(id: "choose", title: FolderPickerTexts.prompt(for: request.purpose), role: .default),
                                    target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        let width: CGFloat = 440
        messageLabel.preferredMaxLayoutWidth = width
        let pathCell = FileNameTextFieldCell(textCell: "")
        pathCell.isEditable = true
        pathCell.isBezeled = true
        pathCell.isScrollable = true
        pathCell.wraps = false
        pathCell.inputPolicy = .path
        pathField.cell = pathCell
        pathField.bezelStyle = .roundedBezel
        pathField.placeholderString = loc("folderPicker.pathPlaceholder")
        pathField.setAccessibleName(loc("folderPicker.pathLabel"))
        pathField.setAccessibilityIdentifier("folderPicker.path")
        pathField.translatesAutoresizingMaskIntoConstraints = false
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("folder"))
        column.width = width - 24
        column.resizingMask = .autoresizingMask
        outlineView.addTableColumn(column)
        outlineView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        outlineView.outlineTableColumn = column
        outlineView.headerView = nil
        outlineView.rowHeight = 22
        outlineView.style = .sourceList
        outlineView.floatsGroupRows = false
        outlineView.setAccessibleName(loc("folderPicker.treeLabel"))
        outlineView.setAccessibilityIdentifier("folderPicker.tree")
        let scroll = NSScrollView()
        scroll.documentView = outlineView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.heightAnchor.constraint(equalToConstant: 300).isActive = true
        breadcrumb.pathStyle = .standard
        breadcrumb.isEditable = false
        breadcrumb.focusRingType = .default
        breadcrumb.translatesAutoresizingMaskIntoConstraints = false
        // A deep folder shortens its components instead of widening the sheet (also below the
        // priority the sheet's fitting size compresses with).
        breadcrumb.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(NSLayoutConstraint.Priority.fittingSizeCompression.rawValue - 1),
                                                           for: .horizontal)
        breadcrumb.setAccessibleName(loc("folderPicker.breadcrumbLabel"))
        breadcrumb.setAccessibilityIdentifier("folderPicker.breadcrumb")
        let suggestionColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("suggestion"))
        suggestionColumn.width = width - 24
        suggestionColumn.resizingMask = .autoresizingMask
        suggestionTable.addTableColumn(suggestionColumn)
        suggestionTable.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        suggestionTable.headerView = nil
        suggestionTable.rowHeight = 20
        suggestionTable.style = .plain
        suggestionTable.setAccessibleName(loc("folderPicker.suggestionsLabel"))
        suggestionTable.setAccessibilityIdentifier("folderPicker.suggestions")
        suggestionScroll.documentView = suggestionTable
        suggestionScroll.hasVerticalScroller = true
        suggestionScroll.borderType = .bezelBorder
        suggestionScroll.translatesAutoresizingMaskIntoConstraints = false
        suggestionScroll.heightAnchor.constraint(equalToConstant: 104).isActive = true
        suggestionScroll.isHidden = true
        problemLabel.textColor = .systemRed
        problemLabel.preferredMaxLayoutWidth = width
        problemLabel.isHidden = true
        problemLabel.setAccessibilityIdentifier("folderPicker.problem")
        // At least `width` wide; wider when the buttons need it. The other rows share its width.
        let buttons = SheetBuilder.buttonRow([newFolderButton, cancelButton, chooseButton], width: width)
        let heading = FormGridView.heading(title)
        let stack = SheetBuilder.content([heading, messageLabel, breadcrumb, pathField, problemLabel, suggestionScroll, scroll, buttons],
                                         spacing: DialogMetrics.spacing + 2)
        // Constraints between siblings need their common ancestor first.
        for view in [pathField, scroll, breadcrumb, suggestionScroll] as [NSView] {
            view.widthAnchor.constraint(equalTo: buttons.widthAnchor).isActive = true
        }
        window = DialogWindow(contentView: stack, title: title)
        window.cancelButton = cancelButton
        super.init()
        outlineView.dataSource = self
        outlineView.delegate = self
        outlineView.target = self
        outlineView.doubleAction = #selector(doubleClicked(_:))
        outlineView.onEnclosingFolder = { [weak self] in self?.goToEnclosingFolder() }
        pathField.delegate = self
        pathField.target = self
        pathField.action = #selector(pathCommitted(_:))
        breadcrumb.target = self
        breadcrumb.action = #selector(breadcrumbClicked(_:))
        suggestionTable.dataSource = suggestionList
        suggestionTable.delegate = suggestionList
        suggestionTable.target = self
        suggestionTable.action = #selector(suggestionClicked(_:))
        for button in [newFolderButton, chooseButton, cancelButton] { button.target = self }
        newFolderButton.action = #selector(newFolderPressed(_:))
        chooseButton.action = #selector(choosePressed(_:))
        cancelButton.action = #selector(cancelPressed(_:))
        treeObserver = tree.addObserver { [weak self] change in self?.treeChanged(change) }
        buildRoots()
        window.setContentSize(stack.fittingSize)
        window.initialFirstResponder = outlineView
        updateButtons()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    isolated deinit {
        treeObserver?.cancel()
        suggestionTask?.cancel()
        tree.tearDown()
    }

    // MARK: Roots

    private func buildRoots() {
        var list: [FolderPickerNode] = []
        let recent = request.recentDestinations
        if !recent.isEmpty {
            list.append(FolderPickerNode(kind: .header(loc("folderPicker.section.recent")), title: loc("folderPicker.section.recent"), isRoot: true))
            for url in recent { list.append(node(for: .folder(url), title: app.displayName(ofFolder: url), isRoot: true)) }
        }
        list.append(FolderPickerNode(kind: .header(loc("folderPicker.section.locations")), title: loc("folderPicker.section.locations"), isRoot: true))
        let home = app.homeDirectory
        var seen = Set<String>()
        for url in [home] + ["Desktop", "Documents", "Downloads"].map({ home.appending(component: $0, directoryHint: .isDirectory) }) { // posix-name: fixed home folder names
            guard seen.insert(url.dialogPath).inserted else { continue }
            list.append(node(for: .folder(url), title: app.displayName(ofFolder: url), isRoot: true))
        }
        for volume in app.volumes.volumes where volume.isBrowsable || volume.isStartupVolume {
            guard seen.insert(volume.mountPoint.dialogPath).inserted else { continue }
            list.append(node(for: .folder(volume.mountPoint), title: volume.name, isRoot: true))
        }
        if app.volumes.volumes.isEmpty, seen.insert("/").inserted {
            list.append(node(for: .folder(URL(filePath: "/", directoryHint: .isDirectory)), title: app.displayName(ofFolder: URL(filePath: "/")), isRoot: true))
        }
        roots = list
        outlineView.reloadData()
        if let initial = request.initialFolder {
            Task { await reveal(initial) }
        } else if let first = roots.first(where: { $0.key != nil }) {
            select(first)
        }
    }

    private func node(for key: DirectoryTreeKey, title: String, isRoot: Bool) -> FolderPickerNode {
        if isRoot { return FolderPickerNode(kind: .folder(key), title: title, isRoot: true) }
        if let existing = nodes[key] { return existing }
        let created = FolderPickerNode(kind: .folder(key), title: title, isRoot: false)
        nodes[key] = created
        return created
    }

    private func children(of node: FolderPickerNode) -> [FolderPickerNode] {
        guard let key = node.key else { return [] }
        return tree.children(of: key).filter { $0.isExpandable || request.allowsFiles || $0.item.isFolderLike }.map { entry in
            self.node(for: entry.key, title: entry.item.displayName, isRoot: false)
        }
    }

    private func treeChanged(_ change: DirectoryTreeChange) {
        switch change {
        case .children(let key, _), .state(let key):
            for item in items(for: key) { outlineView.reloadItem(item, reloadChildren: true) }
        case .probes(let keys):
            for key in keys { for item in items(for: key) { outlineView.reloadItem(item, reloadChildren: false) } }
        }
    }

    private func items(for key: DirectoryTreeKey) -> [FolderPickerNode] {
        roots.filter { $0.key == key } + [nodes[key]].compactMap { $0 }
    }

    // MARK: Selection

    /// The chosen folder (the selected row, or the typed path).
    public var selectedFolder: URL? { selectedURL }

    private func select(_ node: FolderPickerNode) {
        let row = outlineView.row(forItem: node)
        guard row >= 0 else { return }
        outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        outlineView.scrollRowToVisible(row)
    }

    public func outlineViewSelectionDidChange(_ notification: Notification) {
        let node = outlineView.item(atRow: outlineView.selectedRow) as? FolderPickerNode
        selectedURL = node?.url
        if let url = selectedURL, pathField.currentEditor() == nil { pathField.stringValue = url.dialogPath }
        updateButtons()
    }

    private func updateButtons() {
        chooseButton.isEnabled = selectedURL != nil
        newFolderButton.isEnabled = selectedURL != nil && !request.allowsFiles
        updateBreadcrumb()
    }

    // MARK: Breadcrumb (NAV-172)

    /// Shows the selected folder's path as components with their display names (no file-system
    /// access: the names come from the app's folder names).
    private func updateBreadcrumb() {
        guard let url = selectedURL else {
            breadcrumbFolders = []
            breadcrumb.pathItems = []
            return
        }
        var folders: [URL] = []
        var current = url.standardizedFileURL
        while true {
            folders.insert(current, at: 0)
            let parent = current.deletingLastPathComponent()
            if parent.dialogPath == current.dialogPath || current.dialogPath == "/" { break }
            current = parent
        }
        // Volumes other than the startup volume start at their mount point.
        if let volume = app.volumes.volumes.filter({ !$0.isStartupVolume && url.dialogPath.hasPrefix($0.mountPoint.dialogPath) })
            .max(by: { $0.mountPoint.dialogPath.count < $1.mountPoint.dialogPath.count }),
           let start = folders.firstIndex(where: { $0.dialogPath == volume.mountPoint.dialogPath }) {
            folders = Array(folders[start...])
        }
        breadcrumbFolders = folders
        breadcrumb.pathItems = folders.map { folder in
            let item = NSPathControlItem()
            item.title = breadcrumbTitle(of: folder)
            item.image = SymbolCatalog.image(folder.dialogPath == app.homeDirectory.dialogPath ? "house" : (folder.dialogPath == "/" ? "internaldrive" : "folder"),
                                             accessibilityDescription: nil)
            return item
        }
        breadcrumb.setAccessibilityValue(breadcrumbFolders.map(breadcrumbTitle(of:)).joined(separator: " › "))
    }

    /// The title of a breadcrumb component.
    func breadcrumbTitle(of folder: URL) -> String {
        if folder.dialogPath == "/" {
            return app.volumes.volumes.first(where: \.isStartupVolume)?.name ?? app.displayName(ofFolder: folder)
        }
        if let volume = app.volumes.volumes.first(where: { $0.mountPoint.dialogPath == folder.dialogPath }) { return volume.name }
        return app.displayName(ofFolder: folder)
    }

    @objc private func breadcrumbClicked(_ sender: NSPathControl) {
        guard let clicked = sender.clickedPathItem, let index = sender.pathItems.firstIndex(of: clicked) else { return }
        selectBreadcrumbComponent(at: index)
    }

    /// Selects the folder of a breadcrumb component (a click on it).
    public func selectBreadcrumbComponent(at index: Int) {
        guard breadcrumbFolders.indices.contains(index) else { return }
        let folder = breadcrumbFolders[index]
        Task { await reveal(folder) }
    }

    // MARK: AutoSuggest (NAV-172, NAV-060 rules)

    /// Types text into the path field and refreshes the suggestions (tests and the list).
    public func setPathText(_ text: String) async {
        pathField.stringValue = text
        hideProblem()
        await refreshSuggestions()
    }

    /// Recomputes the suggestions for the path field's text: the folders (and with
    /// `allowsFiles` the files) whose names start with the typed last component.
    public func refreshSuggestions() async {
        let text = pathField.stringValue
        let base = selectedURL ?? app.homeDirectory
        let completion = GoToFolderCompletion(app: app, history: [], currentLocation: .folder(base))
        let rows = text.trimmingCharacters(in: .whitespaces).isEmpty ? [] : await completion.suggestions(for: text)
        guard text == pathField.stringValue else { return }
        suggestions = rows.filter { request.allowsFiles || $0.kind == .folder }
        suggestionTable.reloadData()
        suggestionTable.deselectAll(nil)
        let shouldShow = !suggestions.isEmpty
        if suggestionScroll.isHidden == shouldShow {
            suggestionScroll.isHidden = !shouldShow
            fitWindow()
        }
        if shouldShow { feedback.announce(loc("accessibility.goToFolder.suggestions \(suggestions.count)"), priority: .low) }
    }

    /// ↓/↑: selects the next/previous suggestion and puts its text into the field.
    public func moveSuggestionSelection(by delta: Int) {
        guard !suggestions.isEmpty else { return }
        let current = suggestionTable.selectedRow
        let next = current < 0 ? (delta > 0 ? 0 : suggestions.count - 1) : min(max(current + delta, 0), suggestions.count - 1)
        suggestionTable.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        suggestionTable.scrollRowToVisible(next)
        applySuggestion(suggestions[next])
    }

    /// ⇥: completes the selected (or first) suggestion; returns whether something was completed.
    @discardableResult
    public func completeSuggestion() -> Bool {
        let index = suggestionTable.selectedRow >= 0 ? suggestionTable.selectedRow : 0
        guard suggestions.indices.contains(index) else { return false }
        applySuggestion(suggestions[index])
        Task { await refreshSuggestions() }
        return true
    }

    private func applySuggestion(_ suggestion: GoToFolderSuggestion) {
        isApplyingSuggestion = true
        pathField.stringValue = suggestion.insertionText
        if let editor = pathField.currentEditor() {
            editor.string = suggestion.insertionText
            editor.selectedRange = NSRange(location: (suggestion.insertionText as NSString).length, length: 0)
        }
        isApplyingSuggestion = false
    }

    @objc private func suggestionClicked(_ sender: Any?) {
        guard suggestions.indices.contains(suggestionTable.clickedRow) else { return }
        applySuggestion(suggestions[suggestionTable.clickedRow])
        Task { await refreshSuggestions() }
    }

    private func hideSuggestions() {
        suggestionTask?.cancel()
        suggestions = []
        suggestionTable.reloadData()
        if !suggestionScroll.isHidden {
            suggestionScroll.isHidden = true
            fitWindow()
        }
    }

    public func controlTextDidChange(_ obj: Notification) {
        guard !isApplyingSuggestion, (obj.object as? NSTextField) === pathField else { return }
        hideProblem()
        suggestionTask?.cancel()
        suggestionTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            await self?.refreshSuggestions()
        }
    }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard control === pathField else { return false }
        switch commandSelector {
        case #selector(NSResponder.moveDown(_:)):
            guard !suggestions.isEmpty else { return false }
            moveSuggestionSelection(by: 1)
            return true
        case #selector(NSResponder.moveUp(_:)):
            guard !suggestions.isEmpty else { return false }
            moveSuggestionSelection(by: -1)
            return true
        case #selector(NSResponder.insertTab(_:)):
            return completeSuggestion()
        default:
            return false
        }
    }

    // MARK: Problems

    private func showProblem(_ message: String) {
        problemLabel.stringValue = message
        if problemLabel.isHidden {
            problemLabel.isHidden = false
            fitWindow()
        }
        feedback.refuse(message)
    }

    private func hideProblem() {
        guard !problemLabel.isHidden else { return }
        problemLabel.isHidden = true
        problemLabel.stringValue = ""
        fitWindow()
    }

    private func fitWindow() {
        guard let content = window.contentView else { return }
        window.setContentSize(content.fittingSize)
    }

    /// Reveals `folder` in the tree: expands its ancestors under the closest root and selects it.
    public func reveal(_ folder: URL) async {
        let target = folder.dialogPath
        guard let root = roots.filter({ node in
            guard let path = node.url?.dialogPath else { return false }
            return target == path || target.hasPrefix(path == "/" ? "/" : path + "/")
        }).max(by: { ($0.url?.dialogPath.count ?? 0) < ($1.url?.dialogPath.count ?? 0) }), let rootPath = root.url?.dialogPath else {
            selectedURL = folder
            pathField.stringValue = folder.dialogPath
            updateButtons()
            return
        }
        var current: FolderPickerNode = root
        outlineView.expandItem(current)
        if target != rootPath {
            let relative = target.dropFirst(rootPath == "/" ? 1 : rootPath.count + 1)
            var path = rootPath == "/" ? "" : rootPath
            for component in relative.split(separator: "/") {
                guard let key = current.key else { break }
                tree.expand(key, loadsCloudOnly: true)
                await tree.waitUntilLoaded(key)
                outlineView.reloadItem(current, reloadChildren: true)
                outlineView.expandItem(current)
                path += "/" + component
                guard let next = children(of: current).first(where: { $0.url?.dialogPath == path }) else { break }
                current = next
            }
        }
        select(current)
        if current.url?.dialogPath != target {
            selectedURL = folder
            pathField.stringValue = folder.dialogPath
            updateButtons()
        }
    }

    /// ⌘↑: shows the enclosing folder with the previous folder selected (CMD-456).
    public func goToEnclosingFolder() {
        guard let url = selectedURL else { return }
        let parent = url.deletingLastPathComponent()
        guard parent.dialogPath != url.dialogPath else { return }
        Task { await reveal(parent) }
    }

    // MARK: Actions

    @objc private func pathCommitted(_ sender: NSTextField) {
        Task { await commitPath(sender.stringValue) }
    }

    /// ↩ in the path field: shows the typed folder in the tree; a path that is not absolute or
    /// does not exist shows why under the field (with the alert sound, A11Y-G121).
    public func commitPath(_ typed: String) async {
        hideSuggestions()
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let context = app.addressContext(for: nil)
        var expanded = AddressResolver.expandVariables(in: text, context: context).text
        if expanded == "~" || expanded.hasPrefix("~/") { expanded = app.homeDirectory.path(percentEncoded: false) + expanded.dropFirst() }
        guard expanded.hasPrefix("/") else {
            showProblem(loc("folderPicker.problem.fullPath"))
            return
        }
        if expanded.count > 1, expanded.hasSuffix("/") { expanded.removeLast() }
        let url = URL(filePath: expanded, directoryHint: .isDirectory)
        guard (try? await app.services.fileSystem.item(at: url))?.isFolderLike == true || request.allowsFiles else {
            showProblem(loc("navigation.cantFind.message \(text)"))
            return
        }
        hideProblem()
        await reveal(url)
    }

    @objc private func doubleClicked(_ sender: Any?) {
        guard let node = outlineView.item(atRow: outlineView.clickedRow) as? FolderPickerNode else { return }
        if outlineView.isItemExpanded(node) { outlineView.collapseItem(node) } else { outlineView.expandItem(node) }
    }

    @objc private func newFolderPressed(_ sender: Any?) {
        Task { await createFolder() }
    }

    /// [New Folder]: creates "New folder" in the selected folder and selects it.
    public func createFolder() async {
        guard let parent = selectedURL else { return }
        newFolderButton.isEnabled = false
        defer { updateButtons() }
        guard let id = await app.operations.submit(.newFolder(in: parent, name: nil), origin: OperationOrigin(selectsResults: false)),
              let state = await app.operations.completion(of: id), let created = state.outcome?.createdItems.first else { return }
        tree.reload(.folder(parent))
        await reveal(created)
    }

    @objc private func choosePressed(_ sender: Any?) {
        guard let url = selectedURL else { return }
        session?.finish(url)
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(nil)
    }

    /// Shows the sheet; `nil` = cancelled.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> URL? {
        let session = DialogSession<URL?>(window: window, host: host, placement: placement)
        self.session = session
        let result = await session.run(cancelResult: nil)
        tree.tearDown()
        return result
    }

    // MARK: Outline

    public func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        guard let node = item as? FolderPickerNode else { return roots.count }
        return children(of: node).count
    }

    public func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        guard let node = item as? FolderPickerNode else { return roots[index] }
        return children(of: node)[index]
    }

    public func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        guard let node = item as? FolderPickerNode, let key = node.key else { return false }
        return tree.hasChildren(key) ?? true
    }

    public func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool {
        (item as? FolderPickerNode)?.key == nil
    }

    public func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        (item as? FolderPickerNode)?.key != nil
    }

    public func outlineViewItemWillExpand(_ notification: Notification) {
        guard let node = notification.userInfo?["NSObject"] as? FolderPickerNode, let key = node.key else { return }
        tree.expand(key, loadsCloudOnly: true)
    }

    public func outlineViewItemDidCollapse(_ notification: Notification) {
        guard let node = notification.userInfo?["NSObject"] as? FolderPickerNode, let key = node.key else { return }
        tree.collapse(key)
    }

    public func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? FolderPickerNode else { return nil }
        let cell = NSTableCellView()
        let text = NSTextField(labelWithString: node.title)
        text.lineBreakMode = .byTruncatingMiddle
        text.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(text)
        cell.textField = text
        if let url = node.url {
            let image = NSImageView()
            image.image = SymbolCatalog.image(node.isRoot && url.dialogPath == app.homeDirectory.dialogPath ? "house" : "folder",
                                              accessibilityDescription: nil)
            image.contentTintColor = .controlAccentColor
            image.translatesAutoresizingMaskIntoConstraints = false
            image.hideFromAccessibility()
            cell.addSubview(image)
            cell.imageView = image
            NSLayoutConstraint.activate([
                image.leadingAnchor.constraint(equalTo: cell.leadingAnchor),
                image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                image.widthAnchor.constraint(equalToConstant: 16),
                text.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 6),
            ])
            cell.toolTip = url.path(percentEncoded: false)
            cell.setAccessibleName(node.title)
            cell.setAccessibilityHelp(url.path(percentEncoded: false))
        } else {
            text.font = .boldSystemFont(ofSize: NSFont.smallSystemFontSize)
            text.textColor = .secondaryLabelColor
            text.leadingAnchor.constraint(equalTo: cell.leadingAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            text.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor),
            text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        // Every cell takes the app text size, also those a reloaded folder puts into an existing
        // row (A11Y-G081).
        textScaling?.prepare(cell)
        return cell
    }
}

/// The picker's breadcrumb: its components are drawn in the control's font, which follows the
/// app text size (A11Y-G081); plain path items keep the system font.
final class FolderPickerBreadcrumb: NSPathControl {
    override var font: NSFont? {
        didSet { applyFont() }
    }

    override var pathItems: [NSPathControlItem] {
        didSet { applyFont() }
    }

    private var isApplyingFont = false

    private func applyFont() {
        guard let font, !isApplyingFont else { return }
        func titleFont(of item: NSPathControlItem) -> NSFont? {
            item.attributedTitle.length > 0 ? item.attributedTitle.attribute(.font, at: 0, effectiveRange: nil) as? NSFont : font
        }
        let items = pathItems
        guard items.contains(where: { titleFont(of: $0) != font }) else { return }
        isApplyingFont = true
        defer { isApplyingFont = false }
        for item in items {
            item.attributedTitle = NSAttributedString(string: item.attributedTitle.string, attributes: [.font: font])
        }
        pathItems = items
        invalidateIntrinsicContentSize()
    }
}

/// The picker's outline: ⌘↑ shows the enclosing folder (CMD-456).
public final class FolderPickerOutlineView: NSOutlineView {
    var onEnclosingFolder: (() -> Void)?

    public override func keyDown(with event: NSEvent) {
        if event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command, event.keyCode == 126 {
            onEnclosingFolder?()
            return
        }
        super.keyDown(with: event)
    }
}

/// Runs the folder picker for `DialogPresenting.chooseFolder` (Move To, Copy To, Extract To …).
public final class FolderPickerDialog {
    /// The app model.
    public let app: AppModel
    /// The environment.
    public let environment: DialogEnvironment
    /// The host.
    public let host: any DialogPresentationHost
    /// Resolves anchors to browser windows, `nil` = app-modal.
    public var placement: DialogPlacementResolver?
    /// The sheet shown last (tests).
    public private(set) var currentSheet: FolderPickerSheet?

    /// A runner.
    public init(app: AppModel, environment: DialogEnvironment, host: any DialogPresentationHost, placement: DialogPlacementResolver? = nil) {
        self.app = app
        self.environment = environment
        self.host = host
        self.placement = placement
    }

    /// `DialogPresenting.chooseFolder(_:anchor:)`; `nil` = cancelled.
    public func chooseFolder(_ request: FolderPickerRequest, anchor: DialogAnchor, itemName: String? = nil) async -> URL? {
        let placement = placement?.placement(for: DialogAnchor(windowID: anchor.windowID)) ?? .applicationModal
        return await chooseFolder(request, placement: placement, itemName: itemName)
    }

    /// The picker at an explicit placement.
    public func chooseFolder(_ request: FolderPickerRequest, placement: DialogPlacement, itemName: String? = nil) async -> URL? {
        let sheet = FolderPickerSheet(request: request, app: app, itemName: itemName)
        sheet.feedback = DialogFeedback(environment: environment)
        sheet.textScaling = environment.textScaling
        currentSheet = sheet
        environment.announce(sheet.window.title, .medium)
        return await sheet.run(host: host, placement: placement)
    }
}

/// The rows of the folder picker's AutoSuggest list.
@MainActor
final class FolderPickerSuggestionList: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private weak var sheet: FolderPickerSheet?

    init(sheet: FolderPickerSheet) {
        self.sheet = sheet
    }

    func numberOfRows(in tableView: NSTableView) -> Int { sheet?.suggestions.count ?? 0 }

    /// New rows take the app text size (A11Y-G081).
    func tableView(_ tableView: NSTableView, didAdd rowView: NSTableRowView, forRow row: Int) {
        sheet?.textScaling?.prepare(rowView)
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let suggestions = sheet?.suggestions, suggestions.indices.contains(row) else { return nil }
        let suggestion = suggestions[row]
        let cell = NSTableCellView()
        let image = NSImageView(image: SymbolCatalog.image(suggestion.kind == .file ? "doc" : "folder", accessibilityDescription: nil))
        image.translatesAutoresizingMaskIntoConstraints = false
        image.hideFromAccessibility()
        let text = NSTextField(labelWithString: suggestion.title)
        text.lineBreakMode = .byTruncatingMiddle
        text.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(image)
        cell.addSubview(text)
        cell.imageView = image
        cell.textField = text
        NSLayoutConstraint.activate([
            image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            image.widthAnchor.constraint(equalToConstant: 16),
            text.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 6),
            text.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor),
            text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        cell.toolTip = suggestion.detail
        cell.setAccessibleName(suggestion.title)
        cell.setAccessibilityHelp(suggestion.detail)
        return cell
    }
}
