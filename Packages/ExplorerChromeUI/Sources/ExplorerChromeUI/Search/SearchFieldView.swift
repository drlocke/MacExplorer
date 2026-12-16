import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The search box of the navigation bar (SRCH-001): an `NSSearchField` that edits with the
/// window's ``SearchFieldEditor``; no recents menu (the own drop-down replaces it).
@MainActor
final class ChromeSearchField: NSSearchField {
    override class var cellClass: AnyClass? {
        get { ChromeSearchFieldCell.self }
        set {}
    }

    override var mouseDownCanMoveWindow: Bool { false }
    /// Called when the field becomes first responder (the empty field shows recent searches).
    var onFocus: (() -> Void)?
    /// Called when the field's size changes (its text may start or stop being truncated).
    var onResize: (() -> Void)?

    /// The room the text container's line fragment padding takes beside the text (2 pt on
    /// each side): a text wider than the search text rect minus this ends in "…".
    static let textPadding: CGFloat = 4

    /// The whole text the field shows truncated with "…" while it does not edit: the query,
    /// else the placeholder; `nil` when it fits or the field edits (A11Y-G083).
    var truncatedText: String? {
        guard currentEditor() == nil, let cell = cell as? NSSearchFieldCell, bounds.width > 0 else { return nil }
        let text = stringValue.isEmpty ? (placeholderString ?? "") : stringValue
        guard !text.isEmpty else { return nil }
        let font = self.font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let width = (text as NSString).size(withAttributes: [.font: font]).width
        return width > cell.searchTextRect(forBounds: bounds).width - Self.textPadding ? text : nil
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize != frame.size
        super.setFrameSize(newSize)
        if changed { onResize?() }
    }

    init() {
        super.init(frame: .zero)
        // `cellClass` makes AppKit create a ChromeSearchFieldCell with the standard search-field
        // bezel; replacing it with a fresh cell would lose the bezel and the vertical centring.
        if let cell = cell as? NSSearchFieldCell {
            cell.isEditable = true
            cell.wraps = false
            cell.usesSingleLineMode = true
            // A placeholder or query wider than the field ends in "…" instead of being cut
            // mid-word ("Dokumente d…" at 225 %, A11Y-G083); the full text stays in the
            // accessibility label and the tooltip, and the field editor still scrolls to the
            // caret while typing. A truncating mode turns `isScrollable` off (a scrollable cell
            // clips).
            cell.lineBreakMode = .byTruncatingTail
            cell.sendsSearchStringImmediately = false
            cell.sendsWholeSearchString = false
            cell.searchMenuTemplate = nil
            cell.recentsAutosaveName = nil
            cell.maximumRecents = 0
        }
        isBezeled = true
        bezelStyle = .roundedBezel
        focusRingType = .default
        setAccessibilityIdentifier("searchField")
        // Explicit, like the system search field reports on screen (the hosted glass field
        // reports an unknown role until then).
        setAccessibilityRole(.textField)
        setAccessibilitySubrole(.searchField)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { onFocus?() }
        return accepted
    }
}

/// One row of the search drop-down.
nonisolated struct SearchSuggestion: Hashable, Identifiable, Sendable {
    enum Kind: Hashable {
        case header
        /// A recent search: runs the query in the current scope.
        case history(String)
        /// A tag: adds `tags:="Name"` (⌘↩ opens the tag view in a new tab, SEARCH-G017).
        case tag(TagRef)
        /// "Show All Items Tagged “Name”": opens the tag view in the current tab.
        case showAllTagged(TagRef)
        /// A file or folder: opens it (SRCH-088).
        case file(SearchFileSuggestion)
        /// A filter keyword: inserts `<keyword>:` (SRCH-064).
        case filter(String)
        /// A value of the keyword before the caret: the whole query text with the value inserted
        /// (SRCH-064).
        case value(String)
        /// "No Recent Searches".
        case placeholder
    }

    var id: String
    var kind: Kind
    var title: String
    var detail: String
    var badge: String
    var highlight: NSRange?

    var isSelectable: Bool {
        switch kind {
        case .header, .placeholder: false
        default: true
        }
    }

    var isRemovable: Bool {
        if case .history = kind { return true }
        return false
    }
}

/// The search field's behaviour (SRCH-001, SRCH-003 … SRCH-005, SRCH-008, SRCH-009, SRCH-064,
/// SRCH-085, SEARCH-G017): the scope placeholder, live results 250 ms after the last keystroke
/// (1 character minimum in folders, 2 for This Mac and Shared), ↩ to run at once, the ⎋ sequence,
/// the clear button, the drop-down with recent searches, tags, files and filter keywords, and
/// the values of a typed filter keyword (the calendar popover for dates).
@MainActor
public final class SearchFieldController: NSObject, NSSearchFieldDelegate {
    /// The window's model.
    public let windowModel: WindowModel
    let app: AppModel
    let dependencies: ChromeDependencies
    let commands: ChromeCommands
    let field = ChromeSearchField()
    /// The magnifier shown while the field is collapsed (below 140 pt, SRCH-001).
    let collapsedButton: ChromeIconButton
    /// The sparkle toggle of natural-language search (`search.naturalLanguage`, SRCH-065): shown
    /// only on Macs that can translate queries (Apple Intelligence).
    let naturalLanguageButton: ChromeIconButton
    /// ↩ was pressed while queries are read as natural language: the AQS translation replaces
    /// the field's text once it arrives, also while the field keeps focus (SRCH-065).
    private(set) var awaitsTranslation = false
    let panel: SuggestionListPanel
    /// The calendar of date keywords (SRCH-064), created when a date keyword first needs it
    /// (every window has a search field; most never show the calendar).
    private(set) lazy var datePopover: SearchDatePopover = makeDatePopover()
    private var hasDatePopover = false
    /// Whether the calendar is shown.
    var isDatePopoverPresented: Bool { hasDatePopover && datePopover.isPresented }
    /// The locale of inserted dates (the one the query parser reads them with).
    var dateLocale: Locale = .autoupdatingCurrent
    /// The drop-down rows.
    private(set) var rows: [SearchSuggestion] = []
    /// Whether the field is collapsed to the magnifier.
    public private(set) var isCollapsed = false
    /// Called when the collapse state changes (the navigation bar relayouts).
    var onCollapseChange: (() -> Void)?
    private var tracker: ObservationTracker?
    private var searchWork: ScheduledWork?
    private var suggestionWork: ScheduledWork?
    private var suggestionTask: Task<Void, Never>?
    private var shownTabID: UUID?
    private var isExpandedTemporarily = false
    private var typedText = ""

    /// The debounce of live results (SRCH-003).
    static let searchDelay: TimeInterval = 0.25
    /// The debounce of suggestions (SRCH-088).
    static let suggestionDelay: TimeInterval = 0.1
    /// The most recent searches, tags and files shown.
    static let recentLimit = 10
    static let tagLimit = 5
    static let fileLimit = 8

    public init(windowModel: WindowModel, dependencies: ChromeDependencies) {
        self.windowModel = windowModel
        app = windowModel.app
        self.dependencies = dependencies
        commands = ChromeCommands(app: windowModel.app, window: windowModel)
        collapsedButton = ChromeIconButton(symbolName: "magnifyingglass", label: AccessibleControlLabel(command: .searchFind))
        naturalLanguageButton = ChromeIconButton(symbolName: "sparkles", label: AccessibleControlLabel(label: loc("search.ui.naturalLanguage.label")))
        let panel = SuggestionListPanel(environment: dependencies.environment)
        panel.textScale = { [weak dependencies] in dependencies?.textScale?.factor ?? 1 }
        self.panel = panel
        super.init()
        naturalLanguageButton.target = self
        naturalLanguageButton.action = #selector(naturalLanguageClicked(_:))
        naturalLanguageButton.setButtonType(.pushOnPushOff)
        naturalLanguageButton.isHidden = true
        naturalLanguageButton.environment = dependencies.environment
        naturalLanguageButton.setAccessibilityRole(.checkBox)
        naturalLanguageButton.setAccessibilityIdentifier("searchField.naturalLanguage")
        field.delegate = self
        field.target = self
        field.action = #selector(fieldAction(_:))
        if let cancel = (field.cell as? NSSearchFieldCell)?.cancelButtonCell {
            cancel.target = self
            cancel.action = #selector(clearClicked(_:))
            cancel.setAccessibilityLabel(AccessibleControlLabel.clearSearch.label)
        }
        field.onFocus = { [weak self] in self?.fieldDidFocus() }
        field.onResize = { [weak self] in self?.updateToolTip() }
        if let searchButton = (field.cell as? NSSearchFieldCell)?.searchButtonCell {
            searchButton.target = self
            searchButton.action = #selector(searchButtonClicked(_:))
            searchButton.setAccessibilityLabel(CommandCatalog.title(of: .searchOptionsMenu))
        }
        collapsedButton.target = self
        collapsedButton.action = #selector(expandClicked(_:))
        collapsedButton.isHidden = true
        collapsedButton.setAccessibilityIdentifier("searchField.collapsed")
        panel.accessibilityLabel = loc("suggestions.accessibility.label")
        panel.onChoose = { [weak self] index, modifiers in self?.choose(at: index, modifiers: modifiers) }
        panel.onRemove = { [weak self] index in self?.removeHistory(at: index) }
        panel.onSelectionChange = { [weak self] index in self?.highlighted(index) }
        panel.rowMenu = { [weak self] index in self?.contextMenu(forRow: index) }
        tracker = ObservationTracker.track { [weak self] in self?.update() }
    }

    isolated deinit {
        tracker?.invalidate()
        searchWork?.cancel()
        suggestionWork?.cancel()
        suggestionTask?.cancel()
        optionsTask?.cancel()
        closeDatePopover()
    }

    /// The active tab.
    var tab: TabModel? { windowModel.activeTab }

    /// Whether the field edits.
    var isEditing: Bool {
        guard let editor = field.currentEditor() else { return false }
        return field.window?.firstResponder === editor
    }

    // MARK: State

    /// Follows the active tab: placeholder, accessibility label, tooltip and query (observed).
    func update() {
        let tab = self.tab
        let placeholder = tab?.search.placeholder ?? ""
        let query = tab?.search.queryText ?? ""
        _ = tab?.location
        if field.placeholderString != placeholder {
            field.placeholderString = placeholder
            field.setAccessibilityLabel(placeholder)
        }
        field.setAccessibilityValue(field.stringValue)
        scopeToolTip = toolTip(for: tab)
        if let editor = field.currentEditor() as? SearchFieldEditor {
            editor.colorsFilters = app.settings[AppSettings.Keys.searchColorFilters]
        }
        updateNaturalLanguageButton(tab: tab)
        if shownTabID != tab?.id {
            shownTabID = tab?.id
            awaitsTranslation = false
            field.stringValue = query
            typedText = query
            hidePanel()
        } else if awaitsTranslation, tab?.search.naturalLanguageQuery != nil, !query.isEmpty {
            // SRCH-065: the AQS translation replaces the typed words in the field, editable,
            // before the results arrive (the field keeps focus after ↩).
            awaitsTranslation = false
            if field.stringValue != query {
                setFieldText(query)
                NSAccessibility.post(element: field, notification: .valueChanged)
            }
        } else if !isEditing, field.stringValue != query {
            field.stringValue = query
        }
        updateToolTip()
    }

    /// The tooltip of the scope ("Search the current folder and its subfolders (⌘F)").
    private var scopeToolTip = ""

    /// Sets the tooltips: the scope's; on the field after the field's whole text while the
    /// field shows it truncated with "…" (the placeholder at a large text size or in a narrow
    /// field, a long query; A11Y-G083).
    func updateToolTip() {
        let tip = field.truncatedText.map { $0 + "\n" + scopeToolTip } ?? scopeToolTip // lint:allow tooltip lines: the truncated text, then the scope
        if field.toolTip != tip { field.toolTip = tip }
        if collapsedButton.toolTip != scopeToolTip { collapsedButton.toolTip = scopeToolTip }
    }

    // MARK: Natural language (SRCH-065)

    /// Shows the sparkle toggle on Macs that can translate queries, checked while queries are
    /// read as natural language; its help names the words a shown translation came from.
    private func updateNaturalLanguageButton(tab: TabModel?) {
        let search = tab?.search
        let available = search?.isNaturalLanguageAvailable ?? false
        _ = app.settings[AppSettings.Keys.searchNaturalLanguage]
        let isOn = search?.readsNaturalLanguage ?? false
        let original = search?.naturalLanguageQuery
        let wasHidden = naturalLanguageButton.isHidden
        naturalLanguageButton.isHidden = !available || isCollapsed && !isExpandedTemporarily
        naturalLanguageButton.state = isOn ? .on : .off
        naturalLanguageButton.contentTintColor = isOn ? .controlAccentColor : .secondaryLabelColor
        let help = original.map { loc("search.ui.naturalLanguage.translatedFrom \($0)") }
        naturalLanguageButton.controlLabel = AccessibleControlLabel(label: loc("search.ui.naturalLanguage.label"), help: help)
        naturalLanguageButton.setAccessibilityValue(isOn ? 1 : 0)
        naturalLanguageButton.toolTip = help.map { loc("search.ui.naturalLanguage.label") + "\n" + $0 } ?? loc("search.ui.naturalLanguage.label") // lint:allow tooltip lines: the title, then the translated words
        if wasHidden != naturalLanguageButton.isHidden { onCollapseChange?() }
    }

    /// Whether the sparkle toggle is shown (the navigation bar lays it out before the field).
    var showsNaturalLanguageButton: Bool { !naturalLanguageButton.isHidden }

    @objc private func naturalLanguageClicked(_ sender: Any?) {
        toggleNaturalLanguage()
    }

    /// Turns natural-language search on or off (`search.naturalLanguage`).
    func toggleNaturalLanguage() {
        let current = app.settings[AppSettings.Keys.searchNaturalLanguage]
        _ = app.stores.settings.set(!current, for: AppSettings.Keys.searchNaturalLanguage)
    }

    private func toolTip(for tab: TabModel?) -> String {
        guard let tab else { return "" }
        // The tab's own title names its folder (no title lookup on a tab switch, TABS-G16); a
        // search tab names the folder it searches.
        let name: String
        let base: Location
        if case .search(let request) = tab.location {
            base = request.scope
            name = app.titles.info(for: base, cachedTitle: nil).baseTitle
        } else {
            base = tab.location
            name = tab.titleInfo.baseTitle
        }
        let resolution = app.searchScopeMemory.initialScope(at: base, locationName: name, hasSharedVolumes: app.hasSharedVolumes)
        let shortcut = commands.shortcutText(for: .searchFind, formatter: dependencies.functionKeys) ?? ""
        return SearchScopeResolver.toolTip(for: resolution.scope, shortcut: shortcut)
    }

    /// Whether the current scope needs 2 characters while typing (This Mac, Shared; SRCH-003).
    var minimumLiveQueryLength: Int {
        guard let tab else { return 1 }
        let scope: SearchScope
        if let current = tab.search.scope {
            scope = current
        } else {
            let base = tab.location
            scope = app.searchScopeMemory.initialScope(at: base, locationName: tab.titleInfo.baseTitle, hasSharedVolumes: app.hasSharedVolumes).scope
        }
        switch scope {
        case .thisMac, .shared: return 2
        default: return 1
        }
    }

    // MARK: Focus and collapse (SRCH-001, SRCH-002)

    /// Focuses the field with its text selected; an optional query replaces the text.
    public func focus(query: String? = nil) {
        if isCollapsed {
            isExpandedTemporarily = true
            onCollapseChange?()
        }
        if let query {
            field.stringValue = query
            typedText = query
        }
        field.window?.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }

    /// Collapses to the magnifier below 140 pt (the navigation bar decides).
    /// Applies the app's text size: the field types and shows its query in the scaled body font
    /// (A11Y-G081).
    func applyTextScale(_ scale: Double) {
        field.font = Typography(scale: scale).font(.body)
        updateToolTip()
    }

    func setCollapsed(_ collapsed: Bool) {
        guard collapsed != isCollapsed else { return }
        isCollapsed = collapsed
        if !collapsed { isExpandedTemporarily = false }
    }

    /// Whether the collapsed field is expanded for editing right now.
    var showsExpandedField: Bool { !isCollapsed || isExpandedTemporarily }

    @objc private func expandClicked(_ sender: Any?) {
        focus()
    }

    // MARK: Options menu (SRCH-082)

    /// The Search Options menu of the magnifier: Date Modified ▸, Kind ▸, Size ▸, Other
    /// Properties ▸ and Search Syntax, the same menu as the command bar's Search Options ▾. The
    /// states come from the command handlers, the dynamic entries from
    /// `ChromeDependencies.commandMenuEntries` (ExplorerCommands' refine lists).
    func optionsMenu() async -> NSMenu? {
        guard tab != nil else { return nil }
        let context = commands.context(surface: .navigationBar)
        let elements = CommandBarLayout.menu(for: .searchOptionsMenu) ?? []
        let source = ChromeMenuCommandSource(app: app, context: context)
        let builder = CommandMenuBuilder(source: source) { [app] command in
            app.keyBindings.resolver.displayedShortcut(for: command, inTrash: context.isInTrash)
        }
        if let provider = dependencies.commandMenuEntries {
            for (dynamicSource, parent) in CommandMenuBuilder.dynamicSources(in: elements) where builder.dynamicEntries[dynamicSource] == nil {
                builder.dynamicEntries[dynamicSource] = await provider(dynamicSource, parent ?? .searchOptionsMenu, context)
            }
        }
        return builder.makeMenu(title: CommandCatalog.title(of: .searchOptionsMenu), elements: elements, context: context.menuContext)
    }

    /// The last options menu shown (tests).
    private(set) var lastOptionsMenu: NSMenu?
    private var optionsTask: Task<Void, Never>?

    @objc private func searchButtonClicked(_ sender: Any?) {
        showOptionsMenu()
    }

    /// Shows the options menu below the field once its entries are loaded.
    func showOptionsMenu() {
        optionsTask?.cancel()
        optionsTask = Task { [weak self] in
            guard let self, let menu = await self.optionsMenu(), !Task.isCancelled, menu.numberOfItems > 0 else { return }
            self.lastOptionsMenu = menu
            self.dependencies.menuPopper.popUp(menu, at: NSPoint(x: 0, y: self.field.bounds.maxY + 4), in: self.field, highlightsFirstItem: false)
        }
    }

    /// Waits until a requested options menu is shown (tests).
    func waitForOptionsMenu() async {
        await optionsTask?.value
    }

    private func fieldDidFocus() {
        if let editor = field.currentEditor() as? SearchFieldEditor {
            editor.colorsFilters = app.settings[AppSettings.Keys.searchColorFilters]
            editor.language = .current
            editor.rehighlight()
        }
    }

    // MARK: Typing (SRCH-003)

    public func controlTextDidChange(_ obj: Notification) {
        let text = field.stringValue
        typedText = text
        awaitsTranslation = false
        field.setAccessibilityValue(text)
        (field.currentEditor() as? SearchFieldEditor)?.rehighlight()
        scheduleSuggestions(for: text)
        searchWork?.cancel()
        searchWork = nil
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            closeSearch(focusList: false)
            return
        }
        // A keyword waiting for its value is not searched yet (SRCH-064).
        guard pendingValue(in: text) == nil else { return }
        scheduleLiveSearch(for: text)
    }

    /// Runs the live search 250 ms after the last change (SRCH-003).
    private func scheduleLiveSearch(for text: String) {
        searchWork?.cancel()
        searchWork = nil
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard app.settings[AppSettings.Keys.searchResultsWhileTyping], trimmed.count >= minimumLiveQueryLength else { return }
        searchWork = app.scheduler.schedule(after: Self.searchDelay) { [weak self] in
            guard let self, let tab = self.tab else { return }
            self.searchWork = nil
            Task { await tab.search.search(text, commit: false) }
        }
    }

    /// ↩: runs at once, bypassing the debounce and the minimum length (SRCH-003).
    func runNow(modifiers: CommandModifiers = []) {
        searchWork?.cancel()
        searchWork = nil
        hidePanel()
        closeDatePopover()
        let text = field.stringValue
        guard let tab else { return }
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else {
            closeSearch(focusList: false)
            return
        }
        if modifiers.contains(.command) {
            commands.start(.searchInNewTab, surface: .keyboard, modifiers: modifiers, payload: .string(text))
            return
        }
        // With natural language on, the translation replaces the text when it arrives (SRCH-065).
        awaitsTranslation = tab.search.readsNaturalLanguage
        Task { await tab.search.search(text, commit: true) }
    }

    /// Clears the text and closes the search, restoring the searched location (SRCH-004, SRCH-030).
    func closeSearch(focusList: Bool) {
        searchWork?.cancel()
        searchWork = nil
        hidePanel()
        closeDatePopover()
        field.stringValue = ""
        typedText = ""
        guard let tab else { return }
        Task {
            await tab.search.close()
            if focusList { tab.browserView?.focusItemList() }
        }
    }

    @objc private func clearClicked(_ sender: Any?) {
        closeSearch(focusList: false)
    }

    @objc private func fieldAction(_ sender: Any?) {}

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        let flags = NSApp.currentEvent?.modifierFlags ?? []
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            if panel.isVisible, let index = panel.selectedIndex {
                choose(at: index, modifiers: CommandModifiers(flags))
            } else {
                runNow(modifiers: CommandModifiers(flags))
            }
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            escape()
            return true
        case #selector(NSResponder.moveDown(_:)):
            if panel.isVisible {
                panel.moveSelection(down: true)
            } else if isDatePopoverPresented {
                datePopover.focusContent()
            } else {
                showSuggestions(for: field.stringValue, selectFirst: true)
            }
            return true
        case #selector(NSResponder.moveUp(_:)):
            guard panel.isVisible else { return false }
            panel.moveSelection(down: false)
            return true
        case #selector(NSResponder.deleteForward(_:)), #selector(NSResponder.deleteBackward(_:)):
            guard panel.isVisible, panel.selectedIndex != nil else { return false }
            return panel.removeSelected()
        case #selector(NSResponder.insertTab(_:)):
            hidePanel()
            // While search results are shown, ⇥ moves from the box straight to them and ⇧⇥ comes
            // back (SRCH-005); otherwise ⇥ follows the window's ⇥ order (A11Y-G047: the command
            // bar, or the navigation pane with Keyboard navigation off).
            guard tab?.search.isActive == true, let browserView = tab?.browserView else { return false }
            browserView.focusItemList()
            (field.window as? ExplorerWindow)?.noteTabShortcut(from: field)
            return true
        default:
            return false
        }
    }

    /// The ⎋ sequence (SRCH-004): close the drop-down; else clear and close the search; else move
    /// focus to the item list.
    func escape() {
        if isDatePopoverPresented {
            closeDatePopover()
            return
        }
        if panel.isVisible {
            hidePanel()
            return
        }
        if !field.stringValue.isEmpty || (tab?.search.isActive ?? false) {
            closeSearch(focusList: false)
            return
        }
        tab?.browserView?.focusItemList()
    }

    public func controlTextDidEndEditing(_ obj: Notification) {
        hidePanel()
        closeDatePopover()
        updateToolTip()
    }

    // MARK: Drop-down (SRCH-005, SRCH-084 … SRCH-088, SEARCH-G017, SRCH-064)

    private func scheduleSuggestions(for text: String) {
        suggestionWork?.cancel()
        suggestionWork = app.scheduler.schedule(after: Self.suggestionDelay) { [weak self] in
            self?.suggestionWork = nil
            self?.showSuggestions(for: text, selectFirst: false)
        }
    }

    /// Computes and shows the drop-down for a text.
    func showSuggestions(for text: String, selectFirst: Bool) {
        suggestionTask?.cancel()
        suggestionTask = Task { [weak self] in
            guard let self else { return }
            let rows = await self.suggestions(for: text)
            guard !Task.isCancelled, self.field.stringValue == text else { return }
            self.present(rows)
            self.updateDatePopover(for: text)
            if selectFirst { self.panel.moveSelection(down: true) }
        }
    }

    /// The rows for a text: recent searches, tags, files, filter keywords (in that order).
    func suggestions(for text: String) async -> [SearchSuggestion] {
        if let pending = pendingValue(in: text) {
            return pending.usesCalendar ? [] : await valueRows(for: pending)
        }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        var result: [SearchSuggestion] = []
        let history = app.stores.searchHistory.recentEntries(limit: Self.recentLimit).map(\.query)
            .filter { trimmed.isEmpty || AddressSuggestionEngine.hasPrefix($0, trimmed) }
        if !history.isEmpty || trimmed.isEmpty {
            result.append(header("recent", loc("search.ui.suggestions.recent")))
            if history.isEmpty {
                result.append(SearchSuggestion(id: "none", kind: .placeholder, title: loc("search.ui.recent.none"), detail: "", badge: ""))
            }
            for query in history {
                result.append(SearchSuggestion(id: "history:" + query, kind: .history(query), title: query, detail: "", badge: ""))
            }
        }
        guard !trimmed.isEmpty else { return result }
        let word = Self.lastWord(of: trimmed)
        let tags = await tagSuggestions(for: word)
        if !tags.isEmpty {
            result.append(header("tags", loc("search.ui.suggestions.tags")))
            for suggestion in tags.prefix(Self.tagLimit) {
                result.append(SearchSuggestion(id: "tag:" + suggestion.tag.normalizedName, kind: .tag(suggestion.tag), title: suggestion.tag.name,
                                               detail: "", badge: suggestion.count.map { "\($0)" } ?? ""))
            }
            if let first = tags.first {
                result.append(SearchSuggestion(id: "tagAll:" + first.tag.normalizedName, kind: .showAllTagged(first.tag),
                                               title: loc("tag.showAll \(first.tag.name)"), detail: "", badge: ""))
            }
        }
        if app.settings[AppSettings.Keys.searchFileSuggestions], let provider = dependencies.searchSuggestions, let tab {
            let files = await provider.fileSuggestions(for: trimmed, in: tab)
            if !files.isEmpty {
                result.append(header("files", loc("search.ui.suggestions.files")))
                for file in files.prefix(Self.fileLimit) {
                    let highlight = file.matchedRange.map { NSRange($0, in: file.displayName) }
                    result.append(SearchSuggestion(id: "file:" + file.url.chromePath, kind: .file(file), title: file.displayName, detail: file.parentPath,
                                                   badge: "", highlight: highlight))
                }
            }
        }
        if app.settings[AppSettings.Keys.searchFileSuggestions] {
            let filters = filterKeywords(excluding: trimmed)
            if !filters.isEmpty {
                result.append(header("filters", loc("search.ui.suggestions.filters")))
                for keyword in filters {
                    result.append(SearchSuggestion(id: "filter:" + keyword, kind: .filter(keyword), title: keyword + ":", detail: "", badge: ""))
                }
            }
        }
        return result
    }

    // MARK: Values of a filter keyword (SRCH-064)

    /// The keyword before the caret that waits for its value, while filter suggestions are on
    /// (`search.fileSuggestions`).
    func pendingValue(in text: String) -> SearchValueCompletion.Pending? {
        guard app.settings[AppSettings.Keys.searchFileSuggestions] else { return nil }
        return SearchValueCompletion.pending(in: text)
    }

    /// The drop-down rows of a keyword's values: the fixed kinds, sizes, durations and Yes/No,
    /// or the values of the scope with their counts (the suggestion provider's Spotlight value
    /// lists, else the tab's items).
    func valueRows(for pending: SearchValueCompletion.Pending) async -> [SearchSuggestion] {
        let title = PropertyCatalog.descriptor(for: pending.key)?.title ?? pending.key.rawValue
        let items = tab?.contents.snapshot.items ?? []
        let decimal = app.settings[AppSettings.Keys.viewSizeUnits] == .decimal
        let language = AQSKeywordTable.Language.current
        var values: [SearchValueCompletion.Value]
        if let fixed = SearchValueCompletion.fixedValues(for: pending, language: language, decimalUnits: decimal, items: items) {
            values = fixed
        } else {
            var suggestions: [SearchValueSuggestion]?
            if let provider = dependencies.searchSuggestions, let tab { suggestions = await provider.valueSuggestions(for: pending.key, in: tab) }
            if suggestions == nil {
                let key = pending.key
                suggestions = await Task.detached(priority: .userInitiated) { SearchValueCompletion.counted(items, key: key) }.value
            }
            values = (suggestions ?? []).prefix(SearchValueCompletion.valueLimit).map { suggestion in
                SearchValueCompletion.Value(title: suggestion.value, insertion: SearchValueCompletion.quotedIfNeeded(suggestion.value), count: suggestion.count)
            }
        }
        guard !values.isEmpty else { return [] }
        var rows = [header("values", title)]
        for value in values {
            rows.append(SearchSuggestion(id: "value:" + value.insertion, kind: .value(pending.prefix + value.insertion), title: value.title, detail: "",
                                         badge: value.count.map { "\($0)" } ?? ""))
        }
        return rows
    }

    private func makeDatePopover() -> SearchDatePopover {
        hasDatePopover = true
        let popover = SearchDatePopover()
        popover.onRange = { [weak self] start, end in self?.insertDateRange(from: start, to: end) }
        popover.onChoice = { [weak self] period in self?.insertDatePeriod(period) }
        popover.onDismiss = { [weak self] in self?.returnFromDatePopover() }
        return popover
    }

    /// Closes the calendar (nothing to do before it was first needed).
    func closeDatePopover() {
        guard hasDatePopover else { return }
        datePopover.close()
    }

    /// Shows the calendar at the caret while a date keyword waits for its value.
    private func updateDatePopover(for text: String) {
        guard let pending = pendingValue(in: text), pending.usesCalendar else {
            closeDatePopover()
            return
        }
        guard !isDatePopoverPresented || datePopover.key != pending.key else { return }
        closeDatePopover()
        datePopover.applyTextScale(dependencies.textScale?.factor ?? 1)
        datePopover.show(for: pending.key, relativeTo: caretRect(), of: field)
    }

    /// The rect of the insertion point in field coordinates (the field's bounds when unknown).
    private func caretRect() -> NSRect {
        guard let editor = field.currentEditor() as? NSTextView, let window = field.window else { return field.bounds }
        let range = NSRange(location: (editor.string as NSString).length, length: 0)
        let screen = editor.firstRect(forCharacterRange: range, actualRange: nil)
        // Off-screen or not laid out yet the text system returns an empty or unbounded rect.
        guard screen != .zero, screen.minX.isFinite, screen.minY.isFinite, abs(screen.minX) < 1e7 else { return field.bounds }
        let local = field.convert(window.convertFromScreen(screen), from: nil)
        let x = min(max(local.minX, field.bounds.minX), field.bounds.maxX - 1)
        return NSRect(x: x, y: field.bounds.minY, width: 1, height: field.bounds.height)
    }

    /// A day or a range picked in the calendar: the value replaces what followed the keyword;
    /// the popover stays for more picks, the live search follows.
    private func insertDateRange(from start: Date, to end: Date) {
        guard let pending = datePending() else { return }
        let text = pending.prefix + SearchValueCompletion.dateText(from: start, to: end, locale: dateLocale, calendar: datePopover.calendar)
        setFieldText(text)
        scheduleLiveSearch(for: text)
    }

    /// A period chosen in the popover: inserted and searched at once.
    private func insertDatePeriod(_ period: DatePeriodResolver.Period) {
        guard let pending = datePending() else { return }
        closeDatePopover()
        setFieldText(pending.prefix + SearchValueCompletion.value(of: period, language: .current))
        runNow()
    }

    /// The date keyword the popover completes: the text up to its colon, even after a picked
    /// range was inserted behind it.
    private func datePending() -> SearchValueCompletion.Pending? {
        let text = field.stringValue
        if let pending = pendingValue(in: text), pending.usesCalendar { return pending }
        guard hasDatePopover, let key = datePopover.key, let colon = text.lastIndex(of: ":") else { return nil }
        let prefix = String(text[...colon])
        guard let pending = pendingValue(in: prefix), pending.key == key else { return nil }
        return pending
    }

    /// ⎋ or ↩ in the calendar: back to the field; ↩ also runs the search.
    private func returnFromDatePopover() {
        closeDatePopover()
        field.window?.makeKey()
        if field.currentEditor() == nil { field.window?.makeFirstResponder(field) }
        field.currentEditor()?.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
        if pendingValue(in: field.stringValue) == nil { runNow() }
    }

    private func setFieldText(_ text: String) {
        field.stringValue = text
        typedText = text
        field.setAccessibilityValue(text)
        field.currentEditor()?.selectedRange = NSRange(location: (text as NSString).length, length: 0)
        (field.currentEditor() as? SearchFieldEditor)?.rehighlight()
    }

    private func header(_ id: String, _ title: String) -> SearchSuggestion {
        SearchSuggestion(id: "header:" + id, kind: .header, title: title, detail: "", badge: "")
    }

    /// The word being typed (tag suggestions match it).
    static func lastWord(of text: String) -> String {
        String(text.split(separator: " ", omittingEmptySubsequences: true).last ?? "")
    }

    private func tagSuggestions(for word: String) async -> [SearchTagSuggestion] {
        guard !word.isEmpty, !word.contains(":") else { return [] }
        if let provider = dependencies.searchSuggestions { return await provider.tagSuggestions(for: word) }
        return Self.registryTagSuggestions(for: word, tags: app.stores.tags.tagRefs)
    }

    /// Tags of the registry whose name, or whose colour name in the UI language or in English,
    /// starts with `word` (SEARCH-G017; without Spotlight counts).
    static func registryTagSuggestions(for word: String, tags: [TagRef]) -> [SearchTagSuggestion] {
        tags.filter { tag in
            if AddressSuggestionEngine.hasPrefix(tag.name, word) { return true }
            guard tag.color != .none else { return false }
            let names = [locDynamic(colorNameKeys[tag.color.rawValue]), Self.englishColorNames[tag.color.rawValue]]
            return names.contains { AddressSuggestionEngine.hasPrefix($0, word) }
        }.prefix(tagLimit).map { SearchTagSuggestion(tag: $0) }
    }

    static let englishColorNames = ["No Color", "Gray", "Green", "Purple", "Blue", "Yellow", "Red", "Orange"]

    /// The catalog keys of the colour names in the UI language (SEARCH-G012, SEARCH-G017).
    static let colorNameKeys = [
        locKey("tag.color.0"), locKey("tag.color.1"), locKey("tag.color.2"), locKey("tag.color.3"),
        locKey("tag.color.4"), locKey("tag.color.5"), locKey("tag.color.6"), locKey("tag.color.7"),
    ]

    /// The filter keywords of the tab's folder type that the query does not use yet (SRCH-064).
    func filterKeywords(excluding query: String) -> [String] {
        let folderType = tab?.viewSettings.folderType ?? .generalItems
        var keys: [PropertyKey] = [.kind, .dateModified, .type, .size, .name, .tags]
        switch folderType {
        case .documents: keys.append(.authors)
        case .pictures: keys.append(.dateTaken)
        case .music: keys += [.album, .artist, .genre, .duration]
        case .videos: keys.append(.duration)
        default: break
        }
        let language = AQSKeywordTable.Language.current
        let used = query.lowercased()
        return keys.compactMap { AQSKeywordTable.keyword(for: $0, language: language) }.filter { keyword in
            !used.contains(keyword.lowercased() + ":")
        }
    }

    /// Shows rows in the drop-down.
    func present(_ newRows: [SearchSuggestion]) {
        rows = newRows
        guard newRows.contains(where: \.isSelectable) || newRows.contains(where: { $0.kind == .placeholder }) else {
            hidePanel()
            return
        }
        panel.setRows(newRows.map(row(for:)))
        panel.show(below: field, minimumWidth: 320)
    }

    private func row(for suggestion: SearchSuggestion) -> SuggestionRow {
        var image: NSImage?
        switch suggestion.kind {
        case .history: image = SymbolCatalog.image("clock.arrow.circlepath", pointSize: 12)
        case .tag(let tag), .showAllTagged(let tag):
            image = tag.color.systemColor.map { NSImage.chromeDot(color: $0, diameter: 10, canvas: 16) } ?? SymbolCatalog.image("tag", pointSize: 12)
        case .file(let file):
            image = file.isFolder ? dependencies.icons.immediateIcon(for: .chromeFolder(file.url), pointSize: 16) : SymbolCatalog.image("doc", pointSize: 12)
        case .filter, .value: image = SymbolCatalog.image("line.3.horizontal.decrease", pointSize: 12)
        case .header, .placeholder: image = nil
        }
        let style: SuggestionRow.Style = suggestion.kind == .header ? .header : .entry
        return SuggestionRow(id: suggestion.id, style: suggestion.isSelectable || suggestion.kind == .placeholder ? style : .header,
                             title: suggestion.title, highlight: suggestion.highlight, detail: suggestion.detail, badge: suggestion.badge, image: image,
                             isRemovable: suggestion.isRemovable)
    }

    func hidePanel() {
        suggestionWork?.cancel()
        suggestionTask?.cancel()
        panel.hide()
    }

    private func highlighted(_ index: Int?) {
        guard let index, rows.indices.contains(index) else { return }
        if let cell = panel.table.view(atColumn: 0, row: index, makeIfNecessary: false) {
            NSAccessibility.post(element: cell, notification: .focusedUIElementChanged)
        }
    }

    /// Performs a row (↩, click, middle-click = ⌘).
    func choose(at index: Int, modifiers: CommandModifiers) {
        guard rows.indices.contains(index), let tab else { return }
        let suggestion = rows[index]
        switch suggestion.kind {
        case .history(let query):
            field.stringValue = query
            typedText = query
            runNow()
        case .tag(let tag):
            if modifiers.contains(.command) {
                hidePanel()
                windowModel.openTab(at: .tag(tag), activate: true)
                return
            }
            let condition = "tags:=\"" + tag.name.replacingOccurrences(of: "\"", with: "\\\"") + "\""
            let text = Self.replacingLastWord(of: field.stringValue, with: condition)
            field.stringValue = text
            typedText = text
            runNow()
        case .showAllTagged(let tag):
            hidePanel()
            Task { await tab.navigate(to: .tag(tag), origin: .user) }
        case .file(let file):
            hidePanel()
            if file.isFolder {
                let location = Location.chromeFolder(file.url)
                if modifiers.contains(.command) { windowModel.openTab(at: location, activate: true) } else { Task { await tab.navigate(to: location, origin: .user) } }
            } else {
                let openIntents = app.openIntents
                let window = windowModel
                Task { await openIntents.openFiles([file.url], window: window) }
            }
        case .filter(let keyword):
            let current = field.stringValue
            let text = current.isEmpty ? keyword + ":" : current + (current.hasSuffix(" ") ? "" : " ") + keyword + ":"
            setFieldText(text)
            hidePanel()
            // The keyword's values follow at once (the list or the calendar).
            if pendingValue(in: text) != nil { showSuggestions(for: text, selectFirst: false) }
        case .value(let text):
            setFieldText(text)
            runNow()
        case .header, .placeholder:
            break
        }
    }

    // MARK: Row menus (SRCH-088)

    /// The context menu of a file or folder suggestion: Open File Location (the folder that
    /// contains it, with the item selected); other rows have none.
    func contextMenu(forRow index: Int) -> NSMenu? {
        guard rows.indices.contains(index), case .file(let file) = rows[index].kind else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        let item = NSMenuItem(title: CommandCatalog.title(of: .fileOpenFileLocation), action: #selector(SuggestionMenuTarget.choose(_:)), keyEquivalent: "")
        item.target = suggestionMenuTarget
        item.representedObject = file.url
        item.setVisibleImage(SymbolCatalog.image(SymbolCatalog.symbolName(for: .fileOpenFileLocation), pointSize: 13))
        menu.addItem(item)
        lastRowMenu = menu
        return menu
    }

    /// The last row menu built (tests).
    private(set) var lastRowMenu: NSMenu?

    private lazy var suggestionMenuTarget: SuggestionMenuTarget = {
        let target = SuggestionMenuTarget()
        target.onOpenFileLocation = { [weak self] url in self?.openFileLocation(of: url) }
        return target
    }()

    /// Opens the folder that contains a suggestion with it selected (SRCH-088, SRCH-026).
    func openFileLocation(of url: URL) {
        guard let tab else { return }
        hidePanel()
        let parent = Location.chromeFolder(url.deletingLastPathComponent())
        Task { await tab.navigate(to: parent, selecting: [ItemID(url: url)], origin: .user) }
    }

    /// Replaces the word being typed (or appends after a space).
    static func replacingLastWord(of text: String, with replacement: String) -> String {
        guard !text.isEmpty else { return replacement }
        if text.hasSuffix(" ") { return text + replacement }
        var words = text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        if let last = words.last, last.contains(":") { return text + " " + replacement }
        words[words.count - 1] = replacement
        return words.joined(separator: " ")
    }

    private func removeHistory(at index: Int) {
        guard rows.indices.contains(index), case .history(let query) = rows[index].kind else { return }
        app.stores.searchHistory.remove(query)
        rows.remove(at: index)
        panel.removeRow(at: index)
    }
}

/// The target of the suggestion rows' context menu items.
@MainActor
final class SuggestionMenuTarget: NSObject {
    var onOpenFileLocation: ((URL) -> Void)?

    @objc func choose(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        onOpenFileLocation?(url)
    }
}
