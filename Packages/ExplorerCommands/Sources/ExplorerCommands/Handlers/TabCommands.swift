import ExplorerCore
import ExplorerModel
import Foundation

/// The `tab.*` commands (TAB-002 … TAB-081, A11Y-G043, D-67): New, Close, Close Others, Close to
/// the Right, Duplicate, Reopen Closed Tab/Window, Next/Previous, Tab 1…9, Move to New Window,
/// Merge All Windows and Move Left/Right. Tab context menus act on the clicked tab (TAB-008).
final class TabCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    /// The tab number of each Tab n command.
    static let numbers: [CommandID: Int] = [
        .tabSelect1: 1, .tabSelect2: 2, .tabSelect3: 3, .tabSelect4: 4, .tabSelect5: 5, .tabSelect6: 6, .tabSelect7: 7, .tabSelect8: 8,
        .tabSelect9: 9,
    ]

    let commandIDs: [CommandID] = [
        .tabNew, .tabClose, .tabCloseOthers, .tabCloseToRight, .tabDuplicate, .tabReopenClosed, .tabNext, .tabPrevious, .tabSelectMenu,
        .tabMoveToNewWindow, .tabMergeAllWindows, .tabMoveLeft, .tabMoveRight,
    ] + Array(TabCommands.numbers.keys).sorted()

    /// The tab a command acts on: the clicked tab of a tab context menu, else the active tab.
    private func targetTab(in context: CommandContext) -> TabModel? {
        if let id = context.clickedTabID, let tab = context.app.tab(withID: id) { return tab.stripTab }
        return context.window?.activeStripTab
    }

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        baseState(for: command, in: context).withOptionAlternate(of: command, in: context)
    }

    private func baseState(for command: CommandID, in context: CommandContext) -> CommandState {
        let app = context.app
        if let number = Self.numbers[command] {
            guard let window = context.window else { return .disabled }
            // TAB-014: ⌘ with a keypad digit never selects a tab (the key equivalent falls through).
            if Self.isKeypadInvocation(context, environment: environment) { return .disabled }
            let ninthSelectsLast = app.settings[AppSettings.Keys.keyboardCommandNineSelectsLastTab]
            let index = TabSelectionRules.index(forShortcutNumber: number, count: window.tabs.count, ninthSelectsLast: ninthSelectsLast)
            let title: CommandTitle? = number == 9 && ninthSelectsLast ? .selection(.variant(.alternate)) : nil
            return CommandState(isEnabled: index != nil, title: title)
        }
        switch command {
        case .tabNew:
            return .enabled
        case .tabReopenClosed:
            let stack = app.closedItems
            return CommandState(isEnabled: !stack.isEmpty, title: stack.nextIsWindow ? .selection(.variant(.alternate)) : nil)
        case .tabMergeAllWindows:
            return .enabledIf(app.windows.count > 1)
        case .tabSelectMenu:
            return .enabledIf(context.window != nil)
        default:
            break
        }
        guard let window = context.window ?? targetTab(in: context)?.window, let tab = targetTab(in: context),
              let index = window.tabs.firstIndex(where: { $0 === tab }) else { return .disabled }
        let count = window.tabs.count
        switch command {
        case .tabClose, .tabDuplicate:
            return .enabled
        case .tabCloseOthers, .tabMoveToNewWindow, .tabNext, .tabPrevious:
            return .enabledIf(count > 1)
        case .tabCloseToRight:
            // "Close Tabs to the Left" under a right-to-left layout, where the tabs after this
            // one are drawn on its left (TAB-011).
            let title: CommandTitle? = environment.isRightToLeft() ? .selection(.variant(.rightToLeft)) : nil
            return CommandState(isEnabled: index < count - 1, title: title)
        case .tabMoveRight:
            return .enabledIf(index < count - 1)
        case .tabMoveLeft:
            return .enabledIf(index > 0)
        default:
            return .disabled
        }
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        if let number = Self.numbers[command] {
            guard let window = context.window, !Self.isKeypadInvocation(context, environment: environment) else { return .unavailable }
            Self.commitPendingRename(in: window)
            window.selectTab(number: number)
            return .performed
        }
        switch command {
        case .tabNew:
            // TAB-002: a window without one (Dock menu) opens a window instead.
            guard let window = context.window ?? app.targetWindow else {
                await app.openWindow(at: await app.startLocations.resolve().location)
                return .performed
            }
            let tab = await window.newTab()
            Self.focusItemList(of: tab, in: window)
        case .tabReopenClosed:
            return app.reopenClosedItem() ? .performed : .unavailable
        case .tabMergeAllWindows:
            mergeAllWindows(into: context.window ?? app.targetWindow, app: app, frontToBack: environment.application.frontToBackWindowIDs())
        case .tabSelectMenu:
            break
        default:
            guard let tab = targetTab(in: context), let window = tab.window else { return .unavailable }
            perform(command, tab: tab, window: window)
        }
        return .performed
    }

    private func perform(_ command: CommandID, tab: TabModel, window: WindowModel) {
        switch command {
        case .tabClose:
            window.closeTab(tab)
        case .tabCloseOthers:
            window.closeOtherTabs(except: tab)
        case .tabCloseToRight:
            window.closeTabsToRight(of: tab)
        case .tabDuplicate:
            window.duplicateTab(tab)
        case .tabNext, .tabPrevious:
            Self.commitPendingRename(in: window)
            if window.activeStripTab !== tab { window.select(tab) }
            window.selectAdjacentTab(forward: command == .tabNext)
        case .tabMoveToNewWindow:
            guard let moved = window.moveTabToNewWindow(tab) else { return }
            cascade(moved, from: window)
        case .tabMoveLeft, .tabMoveRight:
            guard let index = window.tabs.firstIndex(where: { $0 === tab }) else { return }
            window.moveTab(tab, to: index + (command == .tabMoveLeft ? -1 : 1))
        default:
            break
        }
    }

    /// TAB-013: an inline rename in the active tab is committed before another tab is shown. The
    /// item list takes the focus, so the rename field ends editing the way a click elsewhere
    /// ends it (the typed name is committed, not discarded with the old tab's view).
    static func commitPendingRename(in window: WindowModel) {
        guard let tab = window.activeTab, tab.rename.isEditing else { return }
        tab.browserView?.focusItemList()
    }

    /// TAB-081: the window of Move Tab to New Window is cascaded 20 pt from the source window as
    /// soon as both `NSWindow`s exist (the window controller creates the new one on a later
    /// main-queue turn).
    private func cascade(_ moved: WindowModel, from source: WindowModel) {
        let application = environment.application
        if application.cascade(windowID: moved.id, from: source.id) { return }
        let movedID = moved.id
        let sourceID = source.id
        Task { [weak application] in
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: Self.itemListFocusTimeout)
            while clock.now < deadline {
                try? await Task.sleep(for: .milliseconds(10))
                guard let application else { return }
                if application.cascade(windowID: movedID, from: sourceID) { return }
            }
        }
    }

    /// Whether a Tab n command comes from ⌘ plus a keypad digit (TAB-014): those keys leave the
    /// tabs alone in every preset.
    static func isKeypadInvocation(_ context: CommandContext, environment: CommandEnvironment) -> Bool {
        (context.surface == .menuBar || context.surface == .keyboard) && environment.isNumericKeypadKeyEvent()
    }

    /// The longest a new tab waits for its item list view (the window controller creates it on a
    /// later main-queue turn).
    static let itemListFocusTimeout: Duration = .seconds(2)

    /// TAB-002: the new tab gets the keyboard focus in its item list as soon as its view exists,
    /// unless another tab became active in the meantime.
    static func focusItemList(of tab: TabModel, in window: WindowModel) {
        if let view = tab.browserView {
            view.focusItemList()
            return
        }
        Task { [weak tab, weak window] in
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: itemListFocusTimeout)
            while clock.now < deadline {
                guard let tab, let window, window.activeTab === tab else { return }
                if let view = tab.browserView {
                    view.focusItemList()
                    return
                }
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
    }

    /// Merge All Windows (TAB-018, TAB-081): the key window's tabs first, then the other windows'
    /// tabs in front-to-back order (`frontToBack` lists window IDs from the frontmost; windows it
    /// does not name follow in opening order); the emptied windows close.
    func mergeAllWindows(into target: WindowModel?, app: AppModel, frontToBack: [UUID]) {
        guard let target else { return }
        let active = target.activeTab
        let order = Dictionary(frontToBack.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let others = app.windows.enumerated().filter { $0.element !== target }.sorted { lhs, rhs in
            (order[lhs.element.id] ?? Int.max, lhs.offset) < (order[rhs.element.id] ?? Int.max, rhs.offset)
        }.map(\.element)
        for window in others {
            for tab in window.tabs {
                app.move(tab, to: target, at: target.tabs.count)
            }
        }
        if let active { target.select(active) }
    }
}
