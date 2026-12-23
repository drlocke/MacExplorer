import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The page of a comparison tab (CMP-001): the head with both sides, the filters of a folder
/// comparison, and the pairs, lines, images or bytes. The commands of the comparison are in the
/// command bar and the menus; its result and progress are in the status bar.
@MainActor
final class ComparisonViewController: NSViewController, BrowserLayout, ItemSurface {
    /// The comparison shown.
    private(set) var model: ComparisonModel?
    private weak var context: BrowserContext?
    private let container = ComparisonContainerView(frame: NSRect(x: 0, y: 0, width: 800, height: 500))
    let header = ComparisonHeaderView(frame: .zero)
    let filterBar = ComparisonFilterBar(frame: .zero)
    private let browserScrollView = BrowserScrollView(frame: NSRect(x: 0, y: 0, width: 800, height: 400))
    private(set) var folders: ComparisonFolderController?
    private(set) var textController: ComparisonTextController?
    private(set) var byteController: ComparisonByteController?
    private(set) var imageView: ComparisonImageView?
    /// What the page says while it has nothing else to show.
    let message = EmptyStateView(content: .init(title: ""))
    /// Has the focus while there is no table (loading, images, failures).
    private let focusView = ComparisonFocusView(frame: .zero)
    private var trackers: [ObservationTracker] = []
    private var notificationTokens: [any NSObjectProtocol] = []
    private var shownReveal = 0
    private var body = Body.message

    private enum Body { case message, folders, text, images, bytes }

    // MARK: BrowserLayout

    var family: BrowserLayoutFamily { .comparison }
    var viewController: NSViewController { self }
    var surface: any ItemSurface { self }
    var itemView: NSView { table ?? focusView }
    var scrollView: NSScrollView { browserScrollView }
    var contentInsetsForOverlays: NSEdgeInsets { NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0) }
    var initialFirstResponder: NSView { table ?? focusView }

    var keyViews: [NSView] {
        switch body {
        case .folders: (table.map { [$0] } ?? []) + filterBar.keyViews
        case .text, .bytes: table.map { [$0] } ?? []
        case .images: [focusView] + (imageView?.keyViews ?? [])
        case .message: [focusView]
        }
    }

    /// The table of the shown body.
    var table: ComparisonTableView? {
        switch body {
        case .folders: folders?.table
        case .text: textController?.table
        case .bytes: byteController?.table
        case .images, .message: nil
        }
    }

    isolated deinit {
        for token in notificationTokens { NotificationCenter.default.removeObserver(token) }
        trackers.forEach { $0.invalidate() }
    }

    override func loadView() {
        browserScrollView.hasVerticalScroller = true
        browserScrollView.hasHorizontalScroller = false
        browserScrollView.autohidesScrollers = true
        browserScrollView.borderType = .noBorder
        browserScrollView.drawsBackground = true
        browserScrollView.backgroundColor = Theme.contentBackground
        browserScrollView.automaticallyAdjustsContentInsets = false
        container.setAccessibilityElement(false)
        container.onLayout = { [weak self] in self?.arrange() }
        for view in [focusView, browserScrollView, message, header, filterBar] as [NSView] { container.addSubview(view) }
        filterBar.onToggle = { [weak self] filter in self?.model?.toggle(filter) }
        focusView.onKey = { [weak self] chord, event in self?.handleKey(chord, event: event) ?? false }
        focusView.setAccessibilityIdentifier("comparison.page")
        view = container
        let clip = browserScrollView.contentView
        clip.postsFrameChangedNotifications = true
        clip.postsBoundsChangedNotifications = true
        let center = NotificationCenter.default
        notificationTokens.append(center.addObserver(forName: NSView.frameDidChangeNotification, object: clip, queue: .main, using: Self.deliver { [weak self] in self?.widthChanged() }))
        notificationTokens.append(center.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main, using: Self.deliver { [weak self] in
            if self?.body == .text { self?.textController?.updateVisibleRange() }
        }))
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            notificationTokens.append(center.addObserver(forName: name, object: nil, queue: .main, using: Self.deliver { [weak self] in self?.redrawSelection() }))
        }
    }

    private nonisolated static func deliver(_ action: @escaping @MainActor @Sendable () -> Void) -> @Sendable (Notification) -> Void {
        { _ in MainActor.assumeIsolated { action() } }
    }

    func attach(to context: BrowserContext) {
        loadViewIfNeeded()
        self.context = context
        // One tracker for both steps: `model` is no observable property, so a tracker of its own
        // for update() would keep watching the comparison shown before.
        trackers.append(ObservationTracker.track { [weak self] in
            self?.showCurrentModel()
            self?.update()
        })
    }

    func detach() {
        trackers.forEach { $0.invalidate() }
        trackers.removeAll()
        context = nil
    }

    /// The tab shows another comparison (a pair was opened, Back, Swap Sides).
    private func showCurrentModel() {
        guard let context, let current = context.tab.comparison else { return }
        if current !== model {
            model = current
            shownReveal = current.revealRequest?.serial ?? 0
            folders = nil
            textController = nil
            byteController = nil
            imageView?.removeFromSuperview()
            imageView = nil
        }
        // A background tab compares when it is shown.
        if context.tab.activityTier == .foreground { current.activate() }
    }

    // MARK: Showing the model

    private func update() {
        guard let context, let model else { return }
        let hadFocus = view.window.map { $0.firstResponder === initialFirstResponder } ?? false
        let previous = body
        switch model.content {
        case .loading:
            body = .message
            message.content = .init(title: model.progressText ?? "", showsProgress: true)
        case .failed(let text):
            body = .message
            message.content = .init(title: text, symbolName: "exclamationmark.triangle",
                                    actions: [.init(title: loc("comparison.tryAgain")) { [weak model] in model?.refresh() }])
        case .folders:
            if model.pairCount == 0, model.progress == nil {
                body = .message
                message.content = .init(title: loc("comparison.folders.empty"))
            } else {
                showFolders(model, context: context)
            }
        case .text(let text): showText(text, context: context)
        case .bytes(let bytes):
            if bytes.isEqual {
                body = .message
                message.content = .init(title: loc("comparison.files.same"), symbolName: "checkmark.circle")
            } else {
                showBytes(bytes, context: context)
            }
        case .images: showImages(model)
        }
        updateHeader()
        browserScrollView.isHidden = table == nil
        message.isHidden = body != .message
        imageView?.isHidden = body != .images
        textController?.ruler.isHidden = body != .text
        filterBar.isHidden = body != .folders
        filterBar.update(total: model.pairCount, counts: model.filterCounts, active: model.filters, style: ComparisonStyle(context: context))
        if previous != body { bodyChanged(hadFocus: hadFocus) }
        container.needsLayout = true
        if let request = model.revealRequest, request.serial != shownReveal {
            shownReveal = request.serial
            container.layoutSubtreeIfNeeded()
            reveal(request.row)
        }
    }

    private func bodyChanged(hadFocus: Bool) {
        if let table { browserScrollView.documentView = table }
        container.layoutSubtreeIfNeeded()
        widthChanged()
        if hadFocus { view.window?.makeFirstResponder(initialFirstResponder) }
        (view.superview as? BrowserContainerView)?.rebuildKeyViewChain()
    }

    private func wire(_ table: ComparisonTableView) {
        table.onKey = { [weak self] chord, event in self?.handleKey(chord, event: event) ?? false }
        table.onMenu = { [weak self] row, event in self?.showMenu(row: row, event: event) }
    }

    private func showFolders(_ model: ComparisonModel, context: BrowserContext) {
        if folders == nil {
            let controller = ComparisonFolderController(model: model, context: context)
            controller.onOpen = { [weak self] row in self?.open(row: row) }
            wire(controller.table)
            folders = controller
            if body == .folders { bodyChanged(hadFocus: true) }
        }
        let isNew = body != .folders
        body = .folders
        if isNew, let table { browserScrollView.documentView = table }
        folders?.update()
    }

    private func showText(_ text: TextComparison, context: BrowserContext) {
        if textController == nil {
            let controller = ComparisonTextController(context: context)
            wire(controller.table)
            container.addSubview(controller.ruler)
            textController = controller
            browserScrollView.documentView = controller.table
        }
        body = .text
        textController?.show(text)
    }

    private func showBytes(_ bytes: ByteComparison, context: BrowserContext) {
        if byteController == nil {
            let controller = ComparisonByteController(context: context)
            wire(controller.table)
            byteController = controller
            browserScrollView.documentView = controller.table
        }
        body = .bytes
        byteController?.show(bytes)
    }

    private func showImages(_ model: ComparisonModel) {
        if imageView == nil {
            let images = ComparisonImageView(frame: .zero)
            images.onKeyViewsChange = { [weak self] in (self?.view.superview as? BrowserContainerView)?.rebuildKeyViewChain() }
            container.addSubview(images)
            imageView = images
        }
        body = .images
        imageView?.style = context.map(ComparisonStyle.init(context:))
        imageView?.show(left: model.request.url(.left), right: model.request.url(.right), leftInfo: model.leftInfo, rightInfo: model.rightInfo)
    }

    private func reveal(_ row: Int) {
        switch body {
        case .folders: folders?.table.reveal(row)
        case .text: textController?.reveal(row: row)
        case .bytes: byteController?.reveal(row: row)
        case .images, .message: break
        }
    }

    private func updateHeader() {
        guard let context, let model else { return }
        let style = ComparisonStyle(context: context)
        func side(_ side: ComparisonSide) -> ComparisonHeaderView.Side {
            let url = model.request.url(side)
            let full = url.path(percentEncoded: false)
            let path = full.count > 1 && full.hasSuffix("/") ? String(full.dropLast()) : full
            let home = context.app.homeDirectory.path(percentEncoded: false)
            let folder = PropertyValueContext(homeDirectory: context.app.homeDirectory).abbreviatingHome(path)
            var detail = path.hasPrefix(home) ? folder : path
            if let info = model.info(side) {
                var facts = [style.date(info.modified), style.size(info.size)]
                if let pixels = info.pixelSize { facts.append(style.formatter.dimensionsString(width: Int(pixels.width), height: Int(pixels.height))) }
                facts += [info.encoding, info.lineEnding].compactMap { $0 }
                detail = facts.joined(separator: " · ")
            }
            return .init(title: FileNameCodec.displayName(of: url), detail: detail, toolTip: path)
        }
        var content = ComparisonHeaderView.Content(left: side(.left), right: side(.right), style: style)
        switch model.content {
        case .images(let isEqual): content.result = .init(text: model.statusText, isEqual: isEqual)
        case .bytes(let bytes): content.result = .init(text: model.statusText, isEqual: bytes.isEqual)
        case .text(let text) where text.differences.isEmpty: content.result = .init(text: model.statusText, isEqual: true)
        default: break
        }
        content.contentWidth = table == nil ? container.bounds.width : browserScrollView.contentView.bounds.width
        if body == .folders { content.columns = folders?.columns(width: content.contentWidth) }
        header.content = content
        header.needsLayout = true
    }

    // MARK: Layout

    private func arrange() {
        let width = container.bounds.width
        var y: CGFloat = 0
        if !filterBar.isHidden {
            let height = filterBar.height(width: width)
            filterBar.frame = NSRect(x: 0, y: y, width: width, height: height)
            y += height
        }
        if let content = header.content {
            let height = ComparisonHeaderView.height(of: content)
            header.frame = NSRect(x: 0, y: y, width: width, height: height)
            y += height
        }
        let area = NSRect(x: 0, y: y, width: width, height: max(0, container.bounds.height - y))
        let rulerWidth = body == .text ? ComparisonOverviewRuler.width : 0
        browserScrollView.frame = NSRect(x: 0, y: y, width: max(0, width - rulerWidth), height: area.height)
        textController?.ruler.frame = NSRect(x: width - rulerWidth, y: y, width: rulerWidth, height: area.height)
        for view in [message, imageView, focusView] as [NSView?] { view?.frame = area }
    }

    private func widthChanged() {
        guard let table else { return }
        let width = browserScrollView.contentView.bounds.width
        table.tableColumns.first?.width = width
        table.setFrameSize(NSSize(width: width, height: table.frame.height))
        switch body {
        case .text: textController?.widthChanged()
        case .bytes: byteController?.widthChanged()
        default: break
        }
        updateHeader()
    }

    private func redrawSelection() {
        guard body == .text || body == .bytes else { return }
        table?.enumerateAvailableRowViews { view, _ in (view.view(atColumn: 0) as? NSView)?.needsDisplay = true }
    }

    // MARK: Keyboard

    /// The keys of the comparison: ↩ opens, ← and → open and close folders, ⎋ stops the work; the
    /// other list keys (⌫ Back, ⌘↑ Up …) run their commands.
    private func handleKey(_ chord: KeyChord, event: NSEvent) -> Bool {
        guard let context, let model else { return false }
        switch chord.key {
        case .return where chord.modifiers.isEmpty, .enter where chord.modifiers.isEmpty, .downArrow where chord.modifiers == [.command]:
            guard let row = table?.selectedRow, row >= 0, body == .folders else { return false }
            open(row: row)
            return true
        case .leftArrow where chord.modifiers.isEmpty && body == .folders, .rightArrow where chord.modifiers.isEmpty && body == .folders:
            folders?.setSelectionExpanded(chord.key == .rightArrow)
            return true
        case .leftArrow where chord.modifiers == [.option] && body == .folders, .rightArrow where chord.modifiers == [.option] && body == .folders:
            model.setAllExpanded(chord.key == .rightArrow)
            return true
        case .escape where chord.modifiers.isEmpty:
            guard model.isWorking else { return false }
            model.cancel()
            return true
        case .character(".") where chord.modifiers == [.command]:
            guard model.isWorking else { return false }
            model.cancel()
            return true
        case .menu, .function(10) where chord.modifiers == [.shift]:
            showMenu(row: table?.selectedRow ?? -1, event: nil)
            return true
        case .upArrow where chord.modifiers.isSubset(of: [.shift]), .downArrow where chord.modifiers.isSubset(of: [.shift]), .pageUp, .pageDown, .home, .end, .space:
            return false
        default:
            guard let command = context.keys.responderCommand(for: chord) else { return false }
            context.send(command, modifiers: CommandModifiers(event.modifierFlags))
            return true
        }
    }

    // MARK: Opening

    /// Opens a pair: folders open and close, two files show their comparison, and a file on one
    /// side only opens in its app.
    func open(row: Int) {
        guard let context, let model, let action = model.openAction(atRow: row) else { return }
        switch action {
        case .toggle: if let pair = model.pair(atRow: row) { folders?.toggle(pair) }
        case .compare(let request):
            let tab = context.tab
            Task { _ = await tab.navigate(to: .comparison(request)) }
        case .open(let url):
            open(url)
        }
    }

    private func open(_ url: URL) {
        guard let context else { return }
        let item = Self.item(at: url)
        context.sendPaneCommand(.fileOpen, clickedItem: item, items: [item])
    }

    private static func item(at url: URL) -> FileItem { FileItem(url: url, kind: url.hasDirectoryPath ? .folder : .file) }

    // MARK: Menu

    private func showMenu(row: Int, event: NSEvent?) {
        guard let context, let table else { return }
        let menu = makeMenu(row: row)
        let popper = context.environment.menuPopper
        if let event {
            if let popper { popper.popUpContextMenu(menu, with: event, for: table) } else { NSMenu.popUpContextMenu(menu, with: event, for: table) }
        } else {
            let frame = row >= 0 ? table.rect(ofRow: row) : NSRect(origin: table.visibleRect.origin, size: .zero)
            let point = NSPoint(x: frame.minX + 24, y: frame.maxY)
            if let popper { popper.popUp(menu, at: point, in: table, highlightsFirstItem: true) } else { menu.popUp(positioning: menu.items.first, at: point, in: table) }
        }
    }

    /// The context menu of a row.
    func makeMenu(row: Int) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        guard let context, let model else { return menu }
        func add(_ title: String, isEnabled: Bool = true, _ action: @escaping @MainActor () -> Void) {
            let item = ComparisonMenuAction.item(title: title, handler: action)
            item.isEnabled = isEnabled
            menu.addItem(item)
        }
        func addCommand(_ command: CommandID) {
            add(CommandCatalog.title(of: command), isEnabled: context.isPaneCommandEnabled(command)) { [weak context] in context?.send(command, surface: .contextMenu) }
        }
        if body == .folders, row >= 0, let title = folders?.openTitle(row: row) {
            add(title) { [weak self] in self?.open(row: row) }
            menu.addItem(.separator())
        }
        if body == .text, let textController {
            for (side, title) in [(ComparisonSide.left, loc("comparison.menu.copyLeftLines")), (.right, loc("comparison.menu.copyRightLines"))] {
                let text = textController.selectedText(side)
                add(title, isEnabled: text != nil) { if let text { context.app.clipboard.copyText(text) } }
            }
            menu.addItem(.separator())
        }
        addCommand(.compareCopyToLeft)
        addCommand(.compareCopyToRight)
        menu.addItem(.separator())
        for (side, open, reveal) in [(ComparisonSide.left, loc("comparison.menu.openLeft"), loc("comparison.menu.showLeft")),
                                     (.right, loc("comparison.menu.openRight"), loc("comparison.menu.showRight"))] {
            let url = body == .folders ? model.url(atRow: row, side) : model.request.url(side)
            guard let url else { continue }
            add(open) { [weak self] in self?.open(url) }
            add(reveal) { [weak context] in
                guard let context else { return }
                let window = context.tab.window
                Task { _ = await window?.openTab(at: .folder(url.deletingLastPathComponent()), selecting: [ItemID(url: url)]) }
            }
        }
        return menu
    }

    // MARK: Changes of the tab

    func contentsDidChange(_ change: ContentsChange) {}

    func viewSettingsDidChange() {
        folders?.styleChanged()
        textController?.styleChanged()
        byteController?.styleChanged()
        update()
    }

    func invalidateAppearance(of ids: Set<ItemID>) {}

    // MARK: A comparison has no items of its own

    var visibleItemIDs: [ItemID] { [] }
    var scrollAnchor: NavigationHistory.ScrollAnchor? { nil }
    func restoreScroll(_ anchor: NavigationHistory.ScrollAnchor) {}
    func reveal(_ ids: [ItemID], position: ScrollPosition) {}
    func renameHost(for id: ItemID) -> (any RenameEditorHost)? { nil }
    func sizeColumnsToFit() {}
    func iconImage(of id: ItemID) -> NSImage? { nil }
    func isNameTruncated(_ id: ItemID) -> Bool { false }
    func setEmptyStateAccessibility(label: String?, value: String?) {}
    func hit(at point: NSPoint) -> ItemHit { .background }
    func frame(of stop: ItemStop) -> NSRect? { nil }
    func iconFrame(of id: ItemID) -> NSRect? { nil }
    func items(intersecting rect: NSRect) -> [ItemID] { [] }
    func stop(from current: ItemStop?, move: ItemMove) -> ItemStop? { nil }
    func scroll(toVisible stop: ItemStop, position: ScrollPosition) {}
    var focusedGroupID: String?
    var showsKeyboardFocus = false
    func selectionDidChange() {}
}

/// The page's root view.
@MainActor
final class ComparisonContainerView: NSView {
    var onLayout: (() -> Void)?
    nonisolated override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        onLayout?()
    }

    override func draw(_ dirtyRect: NSRect) {
        Theme.contentBackground.setFill()
        bounds.fill()
    }
}

/// Takes the keyboard focus while no table shows.
@MainActor
final class ComparisonFocusView: NSView {
    var onKey: ((KeyChord, NSEvent) -> Bool)?
    override var acceptsFirstResponder: Bool { true }
    nonisolated override var isFlipped: Bool { true }

    override func keyDown(with event: NSEvent) {
        if let chord = KeyChordTranslation.chord(for: event) {
            if chord.key == .tab, chord.modifiers.isSubset(of: [.shift]) {
                if chord.modifiers.contains(.shift) { window?.selectPreviousKeyView(self) } else { window?.selectNextKeyView(self) }
                return
            }
            if onKey?(chord, event) == true { return }
        }
        super.keyDown(with: event)
    }
}

/// Runs a closure for a menu item. Menu items do not retain their target, so the item keeps the
/// action as its represented object.
@MainActor
final class ComparisonMenuAction: NSObject {
    private let handler: @MainActor () -> Void

    private init(_ handler: @escaping @MainActor () -> Void) { self.handler = handler }

    static func item(title: String, handler: @escaping @MainActor () -> Void) -> NSMenuItem {
        let action = ComparisonMenuAction(handler)
        let item = NSMenuItem(title: title, action: #selector(run), keyEquivalent: "")
        item.target = action
        item.representedObject = action
        return item
    }

    @objc func run() { handler() }
}
