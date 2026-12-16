import CoreGraphics
import ExplorerCore
import ExplorerModel
import Foundation

/// The frames of the window chrome (§5.2, TAB-001, TAB-055, D-67), in the flipped coordinates of
/// the window's full-size content view (y = 0 at the top edge of the title bar).
///
/// Rows from the top: the title-bar row (the tab strip right of the traffic lights; the
/// navigation bar while the tab bar is hidden), the navigation bar, the command bar (a round-2
/// slot, 0 pt until it is filled); then the body (navigation pane, content, right pane) and the
/// status bar (a round-2 slot). Rows 1–3 share one glass surface.
public nonisolated struct WindowChromeLayout: Hashable, Sendable {
    /// What the layout depends on.
    public struct Input: Hashable, Sendable {
        /// The size of the content view.
        public var size: CGSize
        /// The height of the system title bar (40 pt with the compact toolbar on macOS 26/27).
        public var titleBarHeight: CGFloat
        /// The traffic lights' horizontal extent in view coordinates (`nil` in full screen).
        public var trafficLights: ClosedRange<CGFloat>?
        /// Whether the tab strip is shown (`general.tabs.alwaysShowTabBar` or several tabs).
        public var showsTabBar: Bool
        /// Whether the window is in full screen.
        public var isFullScreen: Bool
        /// Whether rows 1–3 are hidden (full screen with the toolbar setting off, pointer away).
        public var chromeHidden: Bool
        /// The navigation bar height (grows with the app's text size, A11Y-G081).
        public var navigationBarHeight: CGFloat
        /// The tab height of the tab strip (grows with the app's text size, A11Y-G083).
        public var tabHeight: CGFloat
        /// The command bar height (0 while the slot is empty or hidden).
        public var commandBarHeight: CGFloat
        /// The search scope bar height (0 unless a search or tag view is shown, SRCH-073).
        public var scopeBarHeight: CGFloat
        /// The status bar height (0 while the slot is empty or hidden).
        public var statusBarHeight: CGFloat
        /// Right-to-left layout (the traffic lights sit on the right).
        public var isRightToLeft: Bool

        /// An input.
        public init(size: CGSize, titleBarHeight: CGFloat, trafficLights: ClosedRange<CGFloat>?, showsTabBar: Bool, isFullScreen: Bool = false,
                    chromeHidden: Bool = false, navigationBarHeight: CGFloat = 36, tabHeight: CGFloat = CGFloat(TabStripMetrics.tabHeight),
                    commandBarHeight: CGFloat = 0, scopeBarHeight: CGFloat = 0, statusBarHeight: CGFloat = 0, isRightToLeft: Bool = false) {
            self.size = size
            self.titleBarHeight = titleBarHeight
            self.trafficLights = trafficLights
            self.showsTabBar = showsTabBar
            self.isFullScreen = isFullScreen
            self.chromeHidden = chromeHidden
            self.navigationBarHeight = navigationBarHeight
            self.tabHeight = tabHeight
            self.commandBarHeight = commandBarHeight
            self.scopeBarHeight = scopeBarHeight
            self.statusBarHeight = statusBarHeight
            self.isRightToLeft = isRightToLeft
        }
    }

    /// The title-bar row.
    public var titleRow: CGRect
    /// The tab strip, `nil` while the tab bar is hidden.
    public var tabStrip: CGRect?
    /// The leading inset of the row that sits in the title bar (right of the traffic lights).
    public var titleRowLeadingInset: CGFloat
    /// The navigation bar.
    public var navigationBar: CGRect
    /// Whether the navigation bar sits in the title-bar row (hidden tab bar).
    public var navigationBarInTitleRow: Bool
    /// The command bar slot.
    public var commandBar: CGRect
    /// The search scope bar (below the command bar, SRCH-073).
    public var scopeBar: CGRect
    /// The glass surface behind rows 1–3.
    public var chrome: CGRect
    /// The body: navigation pane, content, details or preview pane.
    public var body: CGRect
    /// The status bar slot.
    public var statusBar: CGRect

    /// The height of the title-bar row: the system title bar, at least the tab height + 6 (the
    /// tabs grow with the app's text size, A11Y-G081).
    public static func titleRowHeight(titleBarHeight: CGFloat, tabHeight: CGFloat = CGFloat(TabStripMetrics.tabHeight)) -> CGFloat {
        max(titleBarHeight, tabHeight + 6)
    }

    /// The leading inset right of the traffic lights: the zoom button's edge + 12 pt (§5.2); in
    /// full screen a small margin.
    public static func leadingInset(trafficLights: ClosedRange<CGFloat>?, width: CGFloat, isRightToLeft: Bool) -> CGFloat {
        guard let trafficLights else { return ChromeTheme.fullScreenLeadingInset }
        if isRightToLeft { return max(width - trafficLights.lowerBound, 0) + ChromeTheme.trafficLightGap }
        return trafficLights.upperBound + ChromeTheme.trafficLightGap
    }

    /// Computes the layout.
    public static func compute(_ input: Input) -> WindowChromeLayout {
        let width = input.size.width
        var rowHeight = titleRowHeight(titleBarHeight: input.titleBarHeight, tabHeight: input.tabHeight)
        // Without the tab bar the navigation bar sits in the row, which is then at least as tall
        // as the bar (larger text, A11Y-G081).
        if !input.showsTabBar { rowHeight = max(rowHeight, input.navigationBarHeight) }
        let inset = leadingInset(trafficLights: input.isFullScreen ? nil : input.trafficLights, width: width, isRightToLeft: input.isRightToLeft)
        let top: CGFloat = 0
        let titleRow = CGRect(x: 0, y: top, width: width, height: rowHeight)
        var y = rowHeight
        let navigationBar: CGRect
        if input.showsTabBar {
            navigationBar = CGRect(x: 0, y: y, width: width, height: input.navigationBarHeight)
            y += input.navigationBarHeight
        } else {
            navigationBar = CGRect(x: 0, y: top, width: width, height: rowHeight)
        }
        let commandBar = CGRect(x: 0, y: y, width: width, height: input.commandBarHeight)
        y += input.commandBarHeight
        let scopeBar = CGRect(x: 0, y: y, width: width, height: input.scopeBarHeight)
        y += input.scopeBarHeight
        var chrome = CGRect(x: 0, y: top, width: width, height: y)
        let statusHeight = input.statusBarHeight
        var bodyTop = y
        if input.chromeHidden {
            chrome.origin.y = -y
            bodyTop = 0
        }
        let body = CGRect(x: 0, y: bodyTop, width: width, height: max(input.size.height - bodyTop - statusHeight, 0))
        let statusBar = CGRect(x: 0, y: input.size.height - statusHeight, width: width, height: statusHeight)
        func shifted(_ rect: CGRect) -> CGRect {
            input.chromeHidden ? rect.offsetBy(dx: 0, dy: -y) : rect
        }
        return WindowChromeLayout(
            titleRow: shifted(titleRow), tabStrip: input.showsTabBar ? shifted(titleRow) : nil, titleRowLeadingInset: inset,
            navigationBar: shifted(navigationBar), navigationBarInTitleRow: !input.showsTabBar, commandBar: shifted(commandBar),
            scopeBar: shifted(scopeBar), chrome: chrome,
            body: body, statusBar: statusBar
        )
    }
}

/// A stop of F6 focus cycling (NAV-092, D-20): the window areas in their order.
public nonisolated enum FocusStop: String, Hashable, Sendable, CaseIterable {
    case tabStrip, addressBar, searchField, commandBar, scopeBar, navigationPane, content, rightPane, statusBar

    /// The Model's area of the stop (the search scope bar belongs to the command bar's row).
    public var area: ChromeArea {
        switch self {
        case .tabStrip: .tabStrip
        case .addressBar, .searchField: .navigationBar
        case .commandBar, .scopeBar: .commandBar
        case .navigationPane: .navigationPane
        case .content: .content
        case .rightPane: .rightPane
        case .statusBar: .statusBar
        }
    }

    /// The first stop of a Model area.
    public init(area: ChromeArea) {
        switch area {
        case .tabStrip: self = .tabStrip
        case .navigationBar: self = .addressBar
        case .commandBar: self = .commandBar
        case .navigationPane: self = .navigationPane
        case .content: self = .content
        case .rightPane: self = .rightPane
        case .statusBar: self = .statusBar
        }
    }
}

/// The F6 / ⇧F6 order (NAV-092): cycles through the available stops and wraps around; hidden
/// areas are skipped.
public nonisolated enum FocusCycle {
    /// The stop after (or before) `current` among `available` (in canonical order).
    public static func next(from current: FocusStop?, forward: Bool, available: Set<FocusStop>) -> FocusStop? {
        let order = FocusStop.allCases.filter { available.contains($0) }
        guard !order.isEmpty else { return nil }
        guard let current else { return forward ? order.first : order.last }
        let all = FocusStop.allCases
        guard let position = all.firstIndex(of: current) else { return order.first }
        for step in 1...all.count {
            let index = (position + (forward ? step : -step) + all.count * 2) % all.count
            if available.contains(all[index]) { return all[index] }
        }
        return nil
    }
}
