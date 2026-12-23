# Research: Tabs, windows and session (prefix TAB)

This file lists every Windows File Explorer behaviour around **tabs, windows and session restore**. It covers the Windows 11 22H2 tab introduction, the 23H2 tear-out and merge work, the 24H2/25H2 changes (Duplicate tab, external folder links opening in new tabs, tab restore at sign-in) and the 2026 Insider changes (middle-click in the address bar and on Home). It also covers the Windows 10 ribbon-era window features that still apply (Ctrl+N, Browse folders, restore at logon, separate process, full path in title bar, jump lists). Each entry maps the Windows behaviour to a concrete macOS 26 / Swift 6 / AppKit + SwiftUI implementation for MacExplorer.

Explorer's tab strip is built on the WinUI `TabView` control. Where Microsoft does not document Explorer's own values, this file quotes the TabView defaults from the WinUI source (`TabView_themeresources.xaml`, `TabView.cpp`, `TabViewItem.cpp`). Entries marked **(verify)** come from observation or secondary sources and should be checked on a real Windows 11 25H2 machine before the acceptance list is final. Features that Windows does not have, but that a Mac user expects next to them, are collected in a separate section at the end and marked **Mac extension**.

Conventions used below:
- "Mac shortcut" uses ⌘ (Command), ⌥ (Option), ⌃ (Control), ⇧ (Shift). Ctrl maps to ⌘ unless noted.
- The persistence/bundle identifier is written as `<bundle-id>`. Take it from the project; never derive it from the user or machine.
- Menu item names in the Mac column use macOS title case (HIG). German Mac strings use the macOS term "Tab", not the Windows term "Registerkarte", for example "Neuer Tab", "Tab schließen", "Andere Tabs schließen".

---

### 1. Tab strip fundamentals

#### TAB-001 · Tab strip in the title bar
- **id:** TAB-001
- **name:** Tab strip in the title bar
- **windows:** Since Windows 11 22H2 (build 22621.675 "Moment 1", Oct 2022; Insider build 25136 and 22621.160), every Explorer window shows a tab strip in the title bar row, to the left of the caption buttons (minimize, maximize, close). The strip is **always visible, even with a single tab**. Row order from the top: tabs, then the navigation bar (Back, Forward, Up, Refresh, address bar, search box), then the command bar, then the content. Empty strip space to the right of "+" is the window drag area. Tabs cannot be turned off in the UI.
- **shortcut:** none
- **mac:** Build a custom tab strip. Do not use native `NSWindowTabGroup`, because native tabs cannot provide middle-click close, per-tab icons, drop-on-tab with folder semantics, overflow arrows or the Windows context menu. Call `NSWindow.allowsAutomaticWindowTabbing = false` at launch and set `window.tabbingMode = .disallowed`. This stops AppKit from adding its own tab bar or the "Show Tab Bar / Show All Tabs" menu items, even when the user has set "Prefer tabs when opening documents: Always". Use `styleMask.insert(.fullSizeContentView)`, `titlebarAppearsTransparent = true`, `titleVisibility = .hidden` and `titlebarSeparatorStyle = .none`. Place the strip view in the title-bar row with a leading inset computed from `standardWindowButton(.zoomButton)!.frame.maxX + 12`, so it stays correct across macOS versions and in RTL. Empty areas return `mouseDownCanMoveWindow == true` or call `window.performDrag(with:)`. Tab views return `false`. Use an AppKit `NSView` for the strip (precise mouse, drag and accessibility control) and host it in SwiftUI only if needed.
- **design:** This follows the Chrome-on-Mac and Safari "compact" layout: traffic lights at the left, then tabs, then free drag space. On macOS 26 use Liquid Glass materials (`NSGlassEffectView` for the strip background, capsule-like tab shapes as in Safari 26). The strip stays visible with one tab (Windows parity). An optional View setting "Hide Tab Bar When Only One Tab" (P2) can offer Finder-like behaviour.
- **feasibility:** full
- **priority:** P0

#### TAB-002 · New tab
- **id:** TAB-002
- **name:** New tab (Ctrl+T, "+" button)
- **windows:** Ctrl+T or the "+" button to the right of the last tab opens a new tab showing the location set in Folder Options > General > **"Open File Explorer to"**: **Home** (default), **This PC**, or a signed-in **OneDrive** account. The setting applies to new windows and new tabs alike. The new tab is appended **at the end** of the strip and becomes the **active** tab. The "+" tooltip (WinUI string) is "Add new tab". Narrator announces "New tab added." There is no tab limit.
- **shortcut:** Windows Ctrl+T → Mac **⌘T** (same as Finder and Safari, no conflict).
- **mac:** `File > New Tab ⌘T`. Create a `TabModel(location: Preferences.startLocation)` and append it to `WindowModel.tabs`. Set `selectedTabID`, move keyboard focus to the content view (file list), and post `NSAccessibility.post(element:notification: .announcementRequested, userInfo: [.announcement: "New tab added", .priority: .medium])`. The start location comes from TAB-035.
- **design:** "+" is a borderless, template-image button (SF Symbol `plus`) placed right after the last tab. When tabs overflow it stays pinned right of the scroll area, as in WinUI. Tooltip "New Tab (⌘T)" / "Neuer Tab (⌘T)".
- **feasibility:** full
- **priority:** P0

#### TAB-003 · Placement and focus of newly opened tabs
- **id:** TAB-003
- **name:** Where new tabs are inserted and whether they take focus
- **windows:** A new tab from Ctrl+T or "+" goes to the far right (after all existing tabs). Tabs from "Open in new tab" and middle-click also appear at the right and **take focus immediately**. Microsoft Q&A (2024) confirms there is no setting to open them in the background. Duplicate tab creates a new focused tab with the same folder (insert position **(verify)**; observed at the end).
- **shortcut:** n/a
- **mac:** One `TabInsertionPolicy` in the window model: `.end` (Windows parity, default) or `.afterCurrent` (for a later preference). `activate: Bool` defaults to `true`.
- **design:** Default is Windows parity. A P2 preference "Open new tabs in background" can cover Safari-style ⌘-click behaviour.
- **feasibility:** full
- **priority:** P0

#### TAB-004 · Close tab
- **id:** TAB-004
- **name:** Close tab (X button, keyboard, middle-click, context menu)
- **windows:** Each tab has an **X** close button (WinUI tooltip "Close tab"; default `CloseButtonOverlayMode.Auto` shows it on every closable tab). Ways to close: click X, **Ctrl+W**, **Ctrl+F4** (TabView built-in accelerator), **middle-click on the tab** (press and release must both land on the same tab, since the pointer is captured on press), or context menu **"Close tab"**. Closing never asks for confirmation.
- **shortcut:** Windows Ctrl+W / Ctrl+F4 / middle-click → Mac **⌘W**. Ctrl+F4 has **no Mac equivalent**: macOS reserves ⌃F4 for "Move focus to active or next window" and F4 is a hardware key (Spotlight/Launchpad). Middle-click stays middle-click.
- **mac:** `File > Close Tab ⌘W`. When the window has one tab, the menu title changes to "Close Window" and ⌘W closes the window (TAB-005). Middle-click: override `otherMouseDown(with:)` / `otherMouseUp(with:)` on the tab view with `event.buttonNumber == 2`. Close only if the release hits the same tab. Close button: an `NSButton` with SF Symbol `xmark`, 16×16 pt hit area inside a 24×24 pt target.
- **design:** Show the close button on the active tab and on the hovered tab, and on all tabs while a tab is wider than 120 pt (Windows parity for wide tabs, Safari-like on narrow ones). Tooltip "Close Tab (⌘W)".
- **feasibility:** full (Ctrl+F4 dropped on purpose because of a system conflict)
- **priority:** P0

#### TAB-005 · Closing the last tab closes the window
- **id:** TAB-005
- **name:** Last-tab close closes the window
- **windows:** Closing the only or last tab (X, Ctrl+W, middle-click) closes the whole Explorer window. Explorer.exe keeps running as the shell.
- **shortcut:** Ctrl+W → ⌘W
- **mac:** When `tabs.isEmpty` after removal, call `window.performClose(nil)`. Use `close()` if nothing can veto (no running operation dialog bound to the window). The app keeps running (`applicationShouldTerminateAfterLastWindowClosed` returns `false`), as a Mac file manager should.
- **design:** Mac norm: the app stays in the Dock with no window. Clicking the Dock icon opens a new window (TAB-059).
- **feasibility:** full
- **priority:** P0

#### TAB-006 · Which tab becomes active after a close
- **id:** TAB-006
- **name:** Selection after closing the active tab
- **windows:** WinUI TabView (`OnItemsChanged`, `ItemRemoved`) selects the tab that now sits **at the same index** (the right neighbour). If the closed tab was last, it selects the new last tab (the left neighbour). Disabled or hidden tabs are skipped. Closing an inactive tab does not change the selection.
- **shortcut:** n/a
- **mac:** Pure function `nextSelection(afterRemoving index: Int, count: Int, removedWasSelected: Bool) -> Int?`. Unit-test it for all edges.
- **design:** Matches Safari and Chrome, so no deviation.
- **feasibility:** full
- **priority:** P0

#### TAB-007 · Tab width freezes while closing with the mouse
- **id:** TAB-007
- **name:** Deferred re-layout after closing tabs with the pointer in the strip
- **windows:** In Equal width mode TabView sets `m_updateTabWidthOnPointerLeave` when a tab is removed while the pointer is inside the strip. Widths are **not** recomputed until the pointer leaves the strip, so the next tab's X lands under the cursor and the user can close several tabs in a row. On pointer exit the widths are recomputed. If the last tab was removed, or the close came from the keyboard, widths update immediately.
- **shortcut:** n/a
- **mac:** Add an `NSTrackingArea(.mouseEnteredAndExited, .activeInKeyWindow)` on the strip. Keep a `frozenTabWidth: CGFloat?` while `pointerInside && lastRemovalWasPointer`. Relayout with animation (`NSAnimationContext`, 0.2 s) on `mouseExited`.
- **design:** The same polish as Safari and Chrome.
- **feasibility:** full
- **priority:** P1

#### TAB-008 · Tab context menu
- **id:** TAB-008
- **name:** Right-click menu on a tab
- **windows:** Right-clicking a tab shows, in this order: **Duplicate tab**, **Close tab**, **Close other tabs**, **Close tabs to the right**. Duplicate tab arrived in 22635.3570 (Beta, May 2024), then 22631.3958 and 24H2. Older builds only had the three Close items. There is **no** "Move tab to new window", "Open in new window" or "Reopen closed tab" item. Exact item order **(verify)**; separators **(verify)**.
- **shortcut:** Shift+F10 / the Menu key open it for the focused tab → Mac ⌃-click / two-finger click. Keyboard: when the tab strip has focus, ⇧F10 or the VoiceOver "Show menu" action (`accessibilityPerformShowMenu`).
- **mac:** `NSMenu` returned from `menu(for:)` on the tab view. Items: "Duplicate Tab", separator, "Close Tab", "Close Other Tabs", "Close Tabs to the Right" (use "Close Tabs to the Left" in RTL layouts), then the Mac extensions after a separator: "Move Tab to New Window" (TAB-081). Disable "Close Other Tabs" with one tab, and "Close Tabs to the Right" on the last tab.
- **design:** HIG title case. German: "Tab duplizieren", "Tab schließen", "Andere Tabs schließen", "Tabs rechts schließen", "Tab in neues Fenster bewegen" (Safari German wording).
- **feasibility:** full
- **priority:** P0

#### TAB-009 · Duplicate tab
- **id:** TAB-009
- **name:** Duplicate tab
- **windows:** The context-menu item opens another tab in the same window with the same folder. Early builds only offered it on the focused (active) tab (Windows Latest). **No keyboard shortcut** exists (Windows Central's 2024 report of a planned one never shipped as documented). Whether back/forward history is copied is undocumented **(verify)**.
- **shortcut:** Windows: none → Mac: **no default shortcut**, but the item is listed in the Window menu so users can bind one under System Settings > Keyboard > Keyboard Shortcuts > App Shortcuts. Do not use ⌘D (a file command) or ⌥⌘D (system Dock hiding).
- **mac:** `TabModel.duplicate()` copies location, view state (view mode, sort, group, column widths), scroll position and back/forward stack. Copying the history is a harmless superset of Windows and matches Safari. Insert the copy right after the source tab and activate it. Offer it for **any** tab, not only the active one.
- **design:** Also available in the Window menu as "Duplicate Tab".
- **feasibility:** full
- **priority:** P1

#### TAB-010 · Close other tabs
- **id:** TAB-010
- **name:** Close other tabs
- **windows:** Context menu "Close other tabs" closes every tab except the one right-clicked, which becomes active. No confirmation.
- **shortcut:** none → Mac: none by default. Mac extension: ⌥-click on a tab's X closes the other tabs (Safari convention), and ⌥⌘W is **not** used for this because it means "Close All Windows" (TAB-046).
- **mac:** `window.closeTabs(where: { $0.id != keep.id })`, then `select(keep)`. Record the closed tabs in the reopen stack (TAB-080) as one batch.
- **design:** In the context menu and Window menu.
- **feasibility:** full
- **priority:** P0

#### TAB-011 · Close tabs to the right
- **id:** TAB-011
- **name:** Close tabs to the right
- **windows:** Closes every tab to the right of the right-clicked tab. If the active tab was among them, the right-clicked tab becomes active. The item is disabled when nothing lies to the right **(verify)**.
- **shortcut:** none → none
- **mac:** Index-based removal. In RTL layouts label it by visual direction ("Close Tabs to the Left") and keep the logical "after this tab" semantics.
- **design:** Context menu and Window menu.
- **feasibility:** full
- **priority:** P0

#### TAB-012 · Switch tab by click
- **id:** TAB-012
- **name:** Activate a tab by clicking it
- **windows:** A left click selects the tab and shows its folder, keeping its own history, selection and scroll (TAB-023). Ctrl+click also only selects (TabView `ctrlDown → IsSelected`), with no multi-select. Double-clicking a tab does nothing.
- **shortcut:** n/a
- **mac:** Activate on `mouseDown` (not on `mouseUp`) so that a drag from the same press can start reordering. Clicking the already active tab does nothing.
- **design:** The active tab is visually raised (glass or selected material). Inactive tabs are dimmed. Keyboard focus ring only with Full Keyboard Access.
- **feasibility:** full
- **priority:** P0

#### TAB-013 · Next / previous tab
- **id:** TAB-013
- **name:** Cycle tabs with the keyboard
- **windows:** **Ctrl+Tab** selects the next tab and **Ctrl+Shift+Tab** the previous one. The list **wraps around** (TabView `MoveSelection`: after the last tab comes the first).
- **shortcut:** Windows Ctrl+Tab / Ctrl+Shift+Tab → Mac **⌃⇥ / ⌃⇧⇥** (same keys, as in Finder and Safari; ⌘⇥ is the system app switcher and must not be used) plus the alternates **⇧⌘] / ⇧⌘[** (Safari and Finder "Show Next Tab" / "Show Previous Tab").
- **mac:** Window menu items "Show Previous Tab" and "Show Next Tab" with those key equivalents. Menu key equivalents fire before `keyDown` reaches the first responder, so ⌃⇥ works even while the file list or a text field has focus. On German and other layouts where [ and ] need ⌥, rely on AppKit's automatic key-equivalent localization (`NSMenuItem.allowsAutomaticKeyEquivalentLocalization`, default on).
- **design:** Wrap-around like Windows.
- **feasibility:** full
- **priority:** P0

#### TAB-014 · Jump to tab by number
- **id:** TAB-014
- **name:** Ctrl+1 … Ctrl+9
- **windows:** Ctrl+1 to Ctrl+9 select tab 1 to 9. Microsoft Support: "Move to that tab number". MakeUseOf confirms only the first nine tabs are reachable. Explorer therefore treats **Ctrl+9 as the ninth tab**, not the last one (WinUI guidance would make it the last) **(verify)**. Top-row digits only, not the numeric keypad. A number beyond the tab count does nothing.
- **shortcut:** Windows Ctrl+1…9 → Mac **⌘1…⌘9**. **Conflict:** in Finder ⌘1–⌘4 switch view modes. MacExplorer gives ⌘1–⌘9 to tabs (Windows parity, and the same as Safari and Chrome) and moves view modes to **⌃⌘1…⌃⌘8** (coordinate with the View area). The Windows view shortcuts Ctrl+Shift+1…8 must **not** become ⇧⌘1…8, because ⇧⌘3/4/5 are system screenshot shortcuts.
- **mac:** Hidden or alternate menu items in the Window menu ("Select Tab 1" … "Select Tab 9") so they are discoverable and rebindable. Default ⌘9 = ninth tab (parity). A P2 preference "⌘9 selects last tab" covers the Safari convention.
- **design:** Document the difference from Finder in the help and on the shortcut cheat sheet.
- **feasibility:** full
- **priority:** P0

#### TAB-015 · Keyboard focus in the tab strip
- **id:** TAB-015
- **name:** Keyboard navigation inside the tab strip
- **windows:** Tab or F6 move focus into the strip, onto the selected tab. **Left/Right arrows** move focus (not selection) between tabs and the "+" button, and focus stays trapped in the strip. **Space/Enter** select the focused tab. Tab leaves the strip. The context menu opens with Shift+F10 or the Menu key. (TabView built-in keyboard model.)
- **shortcut:** n/a → Mac: with Full Keyboard Access on, ⇥ reaches the strip; ←/→ move focus; Space/Return select. ⌃F6 does not apply (F6 pane cycling belongs to the Navigation area).
- **mac:** Make each tab `acceptsFirstResponder` only when `NSApp.isFullKeyboardAccessEnabled`. Draw the focus ring with `drawFocusRingMask()`. Maintain the key-view loop: strip, toolbar, sidebar, content, preview.
- **design:** A standard macOS focus ring.
- **feasibility:** full
- **priority:** P1

#### TAB-016 · Reorder tabs by drag
- **id:** TAB-016
- **name:** Drag to reorder within a window
- **windows:** Press and drag a tab left or right. The other tabs animate aside to open a gap and the tab lands where it is released. The strip auto-scrolls when dragging near an overflowed edge.
- **shortcut:** n/a (no keyboard reorder in Windows) → Mac extension: none by default. "Move Tab Left/Right" can be bound through App Shortcuts (P2).
- **mac:** Track in-strip reordering with a `mouseDragged` tracking loop, not an `NSDraggingSession`, for 60/120 Hz smoothness. Start after 3 pt of horizontal movement. Move other tab frames with implicit Core Animation. Auto-scroll with a timer when within 24 pt of an edge. Hand over to tear-out (TAB-017) once the pointer leaves the strip rect by more than about 24 pt vertically.
- **design:** Tabs move with spring animations (`NSAnimationContext` with `allowsImplicitAnimation`).
- **feasibility:** full
- **priority:** P0

#### TAB-017 · Tear a tab out into a new window
- **id:** TAB-017
- **name:** Drag a tab out of the window to create a new window
- **windows:** Hidden in Insider build 25290 (Jan 2023), rolled out from Dev build 23471 (June 2023), in Beta 22621/22631.2048 (July 2023) and in release 22621.2361 (KB5030310, Sept 2023); standard in 23H2 and 24H2. Dragging a tab outside the strip creates a new Explorer window with that tab. With WinUI tear-out (`CanTearOutTabs`), the new window is created **immediately during the drag** and follows the pointer, so it can be snapped or maximized "in one smooth motion". Tearing out the only tab of a window just moves the window.
- **shortcut:** n/a
- **mac:** When the reorder loop (TAB-016) detects a vertical exit, remove the tab model from the source window and create a new `ExplorerWindowController` whose frame has the source size, positioned so the tab sits under the pointer. Then keep **moving the new window yourself inside the same tracking loop** (`NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], …)`, then `setFrameOrigin`). This keeps merge detection (TAB-018) possible. The alternative, handing off to `newWindow.performDrag(with:)`, enables macOS edge tiling but loses the ability to merge on hover, so it is only an option for single-tab windows. Snapshot the content (`cacheDisplay(in:to:)`) for an instant first frame. If the source had one tab, move the window instead of re-creating it.
- **design:** It should feel like Safari and Chrome on Mac. The new window becomes key. Respect Reduce Motion (`NSWorkspace.shared.accessibilityDisplayShouldReduceMotion`).
- **feasibility:** full. With the manual loop, system edge-tiling during the drag is lost; the user can tile afterwards through the green button or the Window menu.
- **priority:** P0

#### TAB-018 · Drag tabs between windows (merge)
- **id:** TAB-018
- **name:** Drop a tab into another window's tab strip
- **windows:** Same builds as TAB-017 ("tear out and merge tabs"). Dragging a tab, or a single-tab window by its tab, over another Explorer window's strip inserts it at the hovered index. WinUI raises `ExternalTornOutTabsDropping/Dropped` **while hovering, without needing a release**, and the source window disappears if it becomes empty. The target strip opens a gap as for a reorder.
- **shortcut:** n/a
- **mac:** During the tear-out loop, hit-test `NSApp.orderedWindows` of our class under `NSEvent.mouseLocation` using each strip's screen rect. On a hit, hide the floating window, show an insertion gap in the target and move the tab model on release, or after a 150 ms hover for WinUI parity **(choose one; recommend release, which matches Safari)**. Tab state lives in a model object (`TabModel`, main-actor isolated) so it can move between windows without rebuilding views or losing history. Cross-process drops (a second app instance) are not supported, and a single-instance app does not need them.
- **design:** Also offer Window > "Merge All Windows" (TAB-081).
- **feasibility:** full
- **priority:** P1

#### TAB-019 · Tab title
- **id:** TAB-019
- **name:** What text a tab shows
- **windows:** The tab shows the **display name** of the current location: the folder name, or the localized name of special locations ("Home", "Gallery", "This PC", "Network", "Recycle Bin", "Downloads", "Documents", drive labels such as "Local Disk (C:)", "Control Panel", etc.). Search results show "Search Results in <folder>". With Folder Options > View > **"Display the full path in the title bar"** on, the tab shows the full path (for example `C:\Users\Name\Documents`). Long titles are trimmed with an ellipsis at the end.
- **shortcut:** n/a
- **mac:** Title source: `URLResourceValues.localizedName` (gives "Dokumente" on a German system), a volume's `volumeLocalizedName`, virtual locations from the String Catalog ("Home", "This PC", "Network", "Recycle Bin" → macOS Trash (the name follows the Trash-area decision), "Gallery", "Search Results in %@"). Full-path mode: POSIX path with `~` abbreviation off (Windows shows the full path) **(design choice: allow `~`-abbreviation as an option)**. Truncate with `NSLineBreakMode.byTruncatingTail`, or `.byTruncatingHead` in full-path mode so the folder name stays visible (Mac deviation, recommended).
- **design:** A tooltip always shows the full name and path (TAB-021).
- **feasibility:** full
- **priority:** P0

#### TAB-020 · Tab icon
- **id:** TAB-020
- **name:** Icon on each tab
- **windows:** Each tab shows a small (16 px) icon of the current location: a folder icon, special icons for Home, This PC, drives, Downloads, Documents, Pictures and so on, a custom folder icon if set (desktop.ini), a magnifier for search results.
- **shortcut:** n/a
- **mac:** `NSWorkspace.shared.icon(forFile:)` at 16×16 pt (use `bestRepresentation` for @2x), which honours custom folder icons and the special-folder icons. Virtual locations use SF Symbols (`house`, `desktopcomputer`, `network`, `trash`, `photo.on.rectangle`, `magnifyingglass`). Load icons off the main thread (`Task.detached`) and cache them per path plus modification date. Show a spinner in the icon slot while a slow (network) location loads (Mac extension, Safari-like).
- **design:** Full-color system icons (the macOS 26 folder tint follows the accent color automatically).
- **feasibility:** full
- **priority:** P1

#### TAB-021 · Tab tooltip
- **id:** TAB-021
- **name:** Hover tooltip on tabs
- **windows:** Hovering a tab shows a tooltip with the tab title. In full-path mode it shows the full path, which is useful because tabs are narrow.
- **shortcut:** n/a
- **mac:** `toolTip` = display name + newline + full POSIX path (a small, harmless superset). Update it on navigation. The tooltip must not appear during drags.
- **design:** Standard system tooltip delay.
- **feasibility:** full
- **priority:** P1

#### TAB-022 · Live update of tab title and icon
- **id:** TAB-022
- **name:** Title and icon follow navigation and external changes
- **windows:** Tab title and icon update on every navigation. If the shown folder is renamed, the title changes. If it is deleted, the tab navigates to the nearest existing parent **(verify)**. If its drive is ejected or unplugged, the tab or window leaves that location **(verify: Windows 10/11 usually closes windows that show a removed drive, or goes to This PC)**.
- **shortcut:** n/a
- **mac:** Per tab, watch the current folder with `DispatchSource.makeFileSystemObjectSource(fileDescriptor: open(path, O_EVTONLY), eventMask: [.rename, .delete, .revoke])`. `O_EVTONLY` does not block volume unmount. On `.rename`, resolve the new path with `fcntl(F_GETPATH)` and update the title. On `.delete`, walk up to the first existing ancestor. On `NSWorkspace.willUnmountNotification`, close the descriptors and move affected tabs to "This PC". Show a brief inline banner such as "The folder no longer exists" (Mac extension).
- **design:** No modal alerts; navigate quietly and show an unobtrusive banner.
- **feasibility:** full
- **priority:** P1

#### TAB-023 · Independent per-tab state
- **id:** TAB-023
- **name:** Each tab keeps its own navigation state
- **windows:** Each tab has its own Back/Forward history (including the Recent locations drop-down), current folder, selection, scroll position and search query. View settings (layout, sort, grouping, columns) come from the per-folder view store, not per tab. Window-level UI (navigation pane, details and preview pane, ribbon/command bar) is shared by all tabs of a window.
- **shortcut:** n/a
- **mac:** `@MainActor final class TabModel: Observable { id: UUID; location: Location; history: NavigationHistory; selection: Set<ItemID>; scrollAnchor; searchState; }`. The content view controller is kept alive for background tabs up to a limit (for example the 8 most recent), after which the view is released and the model kept (lazy reload with restored selection and scroll). Each tab's directory watcher runs even in the background so titles stay correct.
- **design:** Switching tabs must be instant, below 16 ms for cached tabs.
- **feasibility:** full
- **priority:** P0

#### TAB-024 · Tab overflow and scrolling
- **id:** TAB-024
- **name:** What happens when tabs don't fit
- **windows:** When tabs at minimum width no longer fit, TabView shows **scroll buttons**: a left arrow at the left end of the strip and a right arrow after the last visible tab (tooltips "Scroll tab list backward" / "Scroll tab list forward"). Each click scrolls 50 px. The **mouse wheel** over the strip scrolls it horizontally. The selected tab is always brought fully into view when selected or after a resize. "+" stays visible.
- **shortcut:** n/a
- **mac:** Put the tabs in an `NSScrollView` with the horizontal scroller hidden. Add chevron buttons (`chevron.left` / `chevron.right`) that show only when `contentWidth > visibleWidth` and are disabled at the ends, scrolling by 50 pt with animation. Handle `scrollWheel(with:)`: use `scrollingDeltaX`, or map `scrollingDeltaY` to x for mice, and let trackpads scroll naturally with momentum. After selection changes call `scrollToVisible(tabFrame)`. Mac extension: a "Show All Tabs" overflow menu (chevron with a list of all tabs) (P2).
- **design:** Chevrons follow the Safari 26 tab-bar style.
- **feasibility:** full
- **priority:** P0

#### TAB-025 · Tab width rules
- **id:** TAB-025
- **name:** How wide tabs are
- **windows:** TabView `TabWidthMode.Equal` (default): all tabs share one width = clamp((available width − header/footer/padding) ÷ tab count, **min 100**, **max 240**) epx. Tab min height is 32, "+" button 32×24, scroll buttons 32×24. During a drag-over the strip reserves room for one extra tab (the gap). Explorer's exact values may differ slightly from the TabView defaults **(verify)**.
- **shortcut:** n/a
- **mac:** Same formula in points: `width = min(max(avail / n, 100), 240)`. Tab height 32 pt inside a title-bar row of about 38 pt (fit to the macOS 26 unified title-bar metrics). Pure function, unit-tested.
- **design:** Equal widths as in Windows and Safari.
- **feasibility:** full
- **priority:** P1

#### TAB-026 · Tab strip empty-area mouse behaviour
- **id:** TAB-026
- **name:** Double-click and right-click on empty strip or title-bar space
- **windows:** The empty strip area is part of the title bar. **Double-click** toggles maximize/restore, **right-click** opens the window system menu (Restore, Move, Size, Minimize, Maximize, Close Alt+F4), and dragging moves the window. Double-clicking the empty strip does **not** create a new tab.
- **shortcut:** Alt+Space opens the system menu (Windows) → no Mac equivalent.
- **mac:** On a double-click in empty strip space, read `UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick")` ("Maximize" means zoom/fill, "Minimize", "None") and call `window.zoom(nil)` or `miniaturize(nil)`. Right-click: optional small menu with "New Tab" (Mac extension). Otherwise no menu, since macOS has no window system menu.
- **design:** Respect System Settings > Desktop & Dock > "Double-click a window's title bar to".
- **feasibility:** partial. The window system menu does not exist on macOS; its commands live in the Window menu (TAB-054).
- **priority:** P1

---

### 2. Opening locations in tabs and windows

#### TAB-027 · "Open in new tab" command
- **id:** TAB-027
- **name:** Open folder in new tab from context menus
- **windows:** Right-clicking a folder, drive or library in the content area, the **navigation pane**, Home or This PC shows **"Open in new tab"** near the top of the Windows 11 context menu (Open, Open in new tab, Open in new window, then Pin to Quick access, and so on). The new tab opens at the end and becomes active (TAB-003). Behaviour with several selected folders **(verify)**; each probably opens in its own tab.
- **shortcut:** Windows: none → Mac proposal: **⇧⌘↩** (unused in Finder).
- **mac:** A context-menu item "Open in New Tab" for folders, packages shown as folders, volumes and sidebar items. With several folders selected, open one tab per folder in selection order, and ask for confirmation above 15 items (Windows' `MultipleInvokePromptMinimum` = 15 rule, from the Open/Launch area) **(verify)**.
- **design:** Placed right after "Open", as in Windows and Finder ("Open in New Tab" also exists in Finder's context menu).
- **feasibility:** full
- **priority:** P0

#### TAB-028 · Middle-click opens a folder in a new tab
- **id:** TAB-028
- **name:** Middle-click on folders
- **windows:** Middle-clicking a folder in the **content view**, the **navigation pane** (Quick access and tree) or This PC opens it in a new tab. Since Insider builds 26300.8687 (Experimental, 12 June 2026) and 26220.8925 (Beta, 20 July 2026) this also works on **address-bar breadcrumb segments** and **Home page** folders. Middle-clicking a *file* does nothing special **(verify)**. Middle-clicking a *tab* closes it (TAB-004). The new tab takes focus.
- **shortcut:** Middle mouse button → Mac: middle button (`otherMouseUp`, `buttonNumber == 2`) **plus** **⌘-click** in the sidebar/breadcrumbs and **⌘-double-click** in the content view, because Mac trackpads and Magic Mice have no middle button. Finder uses ⌘-double-click for "open in new tab" too.
- **mac:** One shared `OpenIntent(.newTab)` produced by middle-click or ⌘-(double-)click in the content view (`NSTableView`/`NSCollectionView` subclasses override `otherMouseUp`), the sidebar (`NSOutlineView`), the breadcrumb bar and Home.
- **design:** Mention ⌘-click in the tooltip or help, because Mac users rarely have a middle button.
- **feasibility:** full
- **priority:** P0

#### TAB-029 · Drag files onto a tab
- **id:** TAB-029
- **name:** Spring-loading tabs and dropping onto tabs
- **windows:** While dragging files, hovering over another tab's header **switches to that tab** after a short delay (about 1–2 s by user reports); the user then drops in the content area. Normal drop rules apply: same volume = move, other volume = copy; Ctrl = copy, Shift = move, Alt = shortcut; right-drag shows "Copy here / Move here / Create shortcuts here". Ctrl+Z undoes. A June 2026 update briefly broke drag and drop on tab headers. Dropping directly on the header without waiting **(verify)**.
- **shortcut:** Modifiers during the drag: Ctrl/Shift/Alt → map in the Drag & Drop area (Windows mode: ⌥ = copy, ⌘ = move, ⌥⌘ = alias, the macOS convention).
- **mac:** Each tab view implements `NSDraggingDestination` + `NSSpringLoadingDestination` (`springLoadingActivated(_:draggingInfo:)`, `springLoadingHighlightChanged(_:)`, `springLoadingBehavior = .enabled`). This uses the **system spring-loading delay** (System Settings > Accessibility > Pointer Control > Spring-loading) and supports Force Touch for immediate activation. Also accept a **direct drop onto the tab header**: perform the file operation into that tab's current folder, deciding move or copy from `URLResourceKey.volumeIdentifierKey`, the same rules as the content view (a Finder-like superset). Highlight the tab while it is a valid target. Reject drops on virtual locations (Home, This PC, search results) with `NSDragOperation []`.
- **design:** The target tab gets the standard drop highlight. Spring-load shows the usual blink.
- **feasibility:** full
- **priority:** P0

#### TAB-030 · New window (Ctrl+N)
- **id:** TAB-030
- **name:** Open a new window
- **windows:** **Ctrl+N** opens a new Explorer window. From inside an Explorer window it traditionally opens the **current folder** (Windows 10 behaviour, still used as the "duplicate window" workaround in Windows 11 Q&A answers). Some secondary sources say it opens the "Open File Explorer to" location **(verify on 25H2)**. The Windows 10 ribbon had File > "Open new window" (Ctrl+N) with a sub-item "Open new window in new process". In Windows 11 there is no menu entry; it is keyboard only.
- **shortcut:** Windows Ctrl+N → Mac **⌘N** (standard). Windows 10 "Open new window in new process" → not applicable.
- **mac:** `File > New Window ⌘N` opens a window showing the **current folder** of the active tab (parity with the Windows 10 behaviour); with no window, the start location. A P2 preference "New windows open: current folder / start location" covers the Finder behaviour, since Finder uses the start location. New window placement follows TAB-053.
- **design:** Standard File menu position (first item).
- **feasibility:** full
- **priority:** P0

#### TAB-031 · Open File Explorer from anywhere (Win+E)
- **id:** TAB-031
- **name:** Global "open file manager" shortcut
- **windows:** **Win+E** opens a **new Explorer window** at the "Open File Explorer to" location, even when windows exist. Win+E is not treated as an "external folder link", so it opens a window, not a tab (users have asked for a tab option on Microsoft Q&A).
- **shortcut:** Win+E → Mac: **user-assignable global hotkey, unassigned by default**. There is no conflict-free standard: ⌥⌘E, for example, is Safari's "Empty Caches". Suggested ⌃⌥E. Offer a key-recorder in Settings.
- **mac:** Register with Carbon `RegisterEventHotKey`. It needs no Accessibility or Input Monitoring TCC permission, unlike `CGEventTap` or `NSEvent.addGlobalMonitorForEvents`. On trigger: `NSApp.activate()` and open a new window at the start location. Setting "Global shortcut opens: new window (Windows parity) / new tab in frontmost window".
- **design:** Settings > General > "Keyboard shortcut to open MacExplorer".
- **feasibility:** full
- **priority:** P2

#### TAB-032 · Open in new window
- **id:** TAB-032
- **name:** Open folder in new window (context menu, Ctrl+Enter, Ctrl+double-click)
- **windows:** The folder and drive context menu has **"Open in new window"**. The keyboard equivalent is **Ctrl+Enter** on a selected folder. **Ctrl+double-click** a folder opens it in a new window when "Open each folder in the same window" is active; in general it inverts the Browse-folders setting. With "Open each folder in its own window", Ctrl+double-click opens in the same window.
- **shortcut:** Windows Ctrl+Enter → Mac **⌘↩**. Windows Ctrl+double-click → Mac **⌥⌘-double-click**, because plain ⌘-double-click is taken by "open in new tab" (TAB-028, Finder convention).
- **mac:** `OpenIntent(.newWindow)`. The new window is placed per TAB-053 and gets focus.
- **design:** A context-menu item right after "Open in New Tab". A File menu item "Open in New Window ⌘↩".
- **feasibility:** full
- **priority:** P0

#### TAB-033 · Browse folders: same window vs. own window
- **id:** TAB-033
- **name:** Folder Options > General > Browse folders
- **windows:** A radio choice: **"Open each folder in the same window"** (default) or **"Open each folder in its own window"**. With "own window", every folder double-click or Enter spawns a new window (the classic Windows 95 spatial mode). A `LaunchExplorerFlags` registry value can override it.
- **shortcut:** n/a
- **mac:** Settings > General > "Open folders: in the same window / in a new window". `OpenIntent.default` resolves from it. The ⌥⌘-double-click inversion follows TAB-032.
- **design:** Finder has "Open folders in tabs instead of new windows"; ours is closer to Windows.
- **feasibility:** full
- **priority:** P1

#### TAB-034 · External folder links open in a new tab
- **id:** TAB-034
- **name:** "Open desktop folders and external folder links in new tab"
- **windows:** Beta build 22635.4580 (KB5046733, Dec 2024), then 24H2 26100.3037 (KB5050094, Jan/Feb 2025). When a folder is opened from **outside** Explorer (desktop, another app, a shortcut) while an Explorer window exists, it opens **in a new tab** of the **most recently used** Explorer window instead of a new window. The option sits under Folder Options > General > Browse folders, as a check box under "Open each folder in the same window", **on by default** (registry `HKCU\…\Explorer\Advanced\OpenFolderInNewTab`). Before tabs, Windows usually **activated an existing window already showing that folder** instead of opening a duplicate **(verify with tabs)**.
- **shortcut:** n/a
- **mac:** External open requests arrive through `NSApplicationDelegate.application(_:open:)` (Apple Event `odoc`: `open /path`, Dock-folder "Open", Spotlight, other apps via `NSWorkspace.open`), through a custom URL scheme `macexplorer://open?path=`, and through a Services-menu entry "Open in MacExplorer". Routing: (1) if a tab already shows that folder, activate it and its window (optional, Finder-like, default on); (2) otherwise, if the setting is on and a window exists, append a tab to the window ordered frontmost among ours (`NSApp.orderedWindows.first(where:)`); (3) otherwise open a new window. Respect `NSWindow.userTabbingPreference` only to seed the default on first run. Default follows Windows: on.
- **design:** Settings > General > check box "Open folders from other apps in a new tab". This is a prerequisite for being a real Finder replacement (see TAB-075).
- **feasibility:** full
- **priority:** P0

#### TAB-035 · Start location for new windows and tabs
- **id:** TAB-035
- **name:** "Open File Explorer to"
- **windows:** Folder Options > General > "Open File Explorer to": **Home** (default in Windows 11; Windows 10 had Quick access), **This PC**, or a **OneDrive** account. It applies to Win+E, the taskbar icon, new tabs (Ctrl+T, "+") and new windows opened from outside.
- **shortcut:** n/a
- **mac:** Settings > General > "New windows and tabs open:" with the options **Home** (MacExplorer's Home page: Quick access, Favorites, Recent; default), **This PC**, **iCloud Drive** (`~/Library/Mobile Documents/com~apple~CloudDocs`; other cloud providers as File Provider domains through `NSFileProviderManager`), **Desktop**, **Documents**, **Downloads**, **User folder (~)** and **Other…** (an `NSOpenPanel` choosing a folder, stored as a bookmark). Used by TAB-002, TAB-030 (when no current folder), TAB-031, TAB-034 (fallback) and TAB-059.
- **design:** Mirrors Finder's "New Finder windows show" with the Windows default of Home.
- **feasibility:** full
- **priority:** P0

---

### 3. Windows (the app's windows)

#### TAB-045 · Close window
- **id:** TAB-045
- **name:** Close the whole window
- **windows:** The caption X, **Alt+F4**, the taskbar thumbnail X, or the taskbar menu "Close window" closes the window and **all its tabs without confirmation**. Windows 10 ribbon: File > "Close".
- **shortcut:** Alt+F4 → Mac **⇧⌘W** ("Close Window", Safari and Chrome convention). The red traffic light does the same.
- **mac:** `File > Close Window ⇧⌘W` calls `window.performClose`. Before closing, push the window's tabs onto the "recently closed" stack (TAB-080). No confirmation (parity), except while a file operation launched from that window is still running: operations continue in the global progress window, so no prompt is needed.
- **design:** A standard Mac File menu pair: Close Tab ⌘W / Close Window ⇧⌘W.
- **feasibility:** full
- **priority:** P0

#### TAB-046 · Close all windows
- **id:** TAB-046
- **name:** Close all Explorer windows
- **windows:** The taskbar right-click menu shows "Close all windows" when several Explorer windows are open.
- **shortcut:** none → Mac **⌥⌘W** "Close All Windows" (Finder convention; Option-alternate of Close Window in the File menu).
- **mac:** An alternate `NSMenuItem` (`isAlternate = true`, `keyEquivalentModifierMask = [.command, .option]`) that closes every `ExplorerWindow`. The Dock menu (TAB-051) has no system "close all"; add "Close All Windows" there as well.
- **design:** It appears when ⌥ is held in the File menu.
- **feasibility:** full
- **priority:** P2

#### TAB-047 · Multiple independent windows
- **id:** TAB-047
- **name:** Many windows, each with its own tabs
- **windows:** Any number of Explorer windows, each with its own tab set, pane layout and size. All run in one explorer.exe process unless TAB-057 is on. Alt+Tab and the taskbar list **windows**, not tabs.
- **shortcut:** Alt+Tab (window switching) → Mac **⌘`** (next window of the app, system) and Mission Control / App Exposé.
- **mac:** One `NSWindowController` per window with its own `WindowModel`. `NSApp.windowsMenu` = our Window menu, so AppKit lists every window with its title. Set `window.isExcludedFromWindowsMenu = false`.
- **design:** Standard Window menu: Minimize ⌘M, Zoom, Fill / Center / Move & Resize (macOS 15+ tiling, added automatically), our tab items, Bring All to Front, then the window list.
- **feasibility:** full
- **priority:** P0

#### TAB-048 · Window title
- **id:** TAB-048
- **name:** Title of the window (taskbar, Alt+Tab, title bar)
- **windows:** The visible title bar shows only tabs. The window's title, seen in the taskbar tooltip or thumbnail, Alt+Tab and Task View, is the **active tab's title** followed by " - File Explorer", for example "Downloads - File Explorer". With several tabs the thumbnail text reads like "Downloads and 2 more tabs - File Explorer" **(verify exact wording)**. With "Display the full path in the title bar", the path replaces the name.
- **shortcut:** n/a
- **mac:** Set `window.title` to the active tab's display name even though `titleVisibility = .hidden`. It feeds the Window menu, Mission Control, the ⌘` order, the Dock window list and accessibility (`AXTitle`). Set `window.representedURL` to the tab's folder, which gives the Window-menu icon and lets other tools see it. Do **not** append " - MacExplorer" (Mac convention: the app name is implicit). Optional `window.subtitle` = "3 tabs" is not visible with a hidden title, so skip it.
- **design:** Mac convention without the app-name suffix.
- **feasibility:** full
- **priority:** P0

#### TAB-049 · Display the full path in the title bar
- **id:** TAB-049
- **name:** Full-path option
- **windows:** Folder Options > View > "Display the full path in the title bar" (default **off**; registry `CabinetState\FullPath`). In Windows 11 the path shows on the **tab** and in the window title (taskbar, Alt+Tab). Settings > System > For developers > File Explorer has the same toggle ("Show full path in title bar").
- **shortcut:** n/a
- **mac:** Setting "Show full path in tab titles". It affects TAB-019 and TAB-048. Head-truncate so the last component stays visible.
- **design:** Settings > View (Advanced).
- **feasibility:** full
- **priority:** P2

#### TAB-050 · Taskbar button, thumbnails, Alt+Tab → Dock, Mission Control
- **id:** TAB-050
- **name:** Presence in the OS window-switching UI
- **windows:** All Explorer windows are grouped under one taskbar icon. Hovering shows one live **thumbnail per window** (not per tab) with a close X. Clicking a thumbnail activates that window. **Middle-click** or **Shift+click** on the taskbar icon opens a new window. Win+1…9 activate or cycle pinned taskbar apps.
- **shortcut:** Win+number → n/a
- **mac:** The Dock icon and system window list are automatic. The Dock menu lists windows by `title` automatically. Mission Control and App Exposé show live window previews. A "new window" equivalent of Shift+click goes into the Dock menu ("New Window", TAB-051) and `applicationShouldHandleReopen` (TAB-059). Mac users do not expect ⌥-click on the Dock icon to open a new window: it hides other apps.
- **design:** Rely on the system; no custom UI.
- **feasibility:** partial. There are no per-window taskbar thumbnails or Win+number on macOS; the system equivalents (Mission Control, Dock window list) are used.
- **priority:** P2

#### TAB-051 · Jump list → Dock menu
- **id:** TAB-051
- **name:** Taskbar jump list for File Explorer
- **windows:** Right-clicking the Explorer taskbar icon shows **Pinned** (the same pins as Quick access, kept in sync both ways), then **Frequent/Recent** folders, then the tasks "File Explorer", "Unpin from taskbar" and "Close window" / "Close all windows". The total item count is capped by `HKCU\…\Explorer\Advanced\JumpListItems_Maximum` (pinned + frequent together; about 12–13 by default **(verify)**). Recent items depend on Settings > Personalization > Start > **"Show recently opened items in Start, Jump Lists, and File Explorer"**. Items can be pinned or unpinned inside the jump list.
- **shortcut:** n/a
- **mac:** `NSApplicationDelegate.applicationDockMenu(_:)` returns an `NSMenu` with `NSMenuItem.sectionHeader(title: "Pinned")` (macOS 14+), the Quick-access pins, a "Frequent" section (from the Quick-access frequency store, respecting the same privacy switch), then "New Window" and "New Tab" (in the frontmost window). The system appends the window list plus Options/Show All Windows/Hide/Quit itself. Pinning or unpinning from the Dock menu is not possible (Dock menus have no per-item context menu), so manage pins in Quick access.
- **design:** A max-items setting is not needed; cap at 12 pinned + 10 frequent.
- **feasibility:** partial. There is no pin/unpin inside the Dock menu, and the Dock owns the Options section.
- **priority:** P2

#### TAB-053 · Window size and position memory
- **id:** TAB-053
- **name:** Where new windows appear and how big they are
- **windows:** New Explorer windows open at the **size and position of the last closed or moved Explorer window**, stored per user (in ShellBags/Streams), with a small cascade offset if an existing window sits in exactly that place **(verify offsets)**. Maximized state is remembered. Restored windows (TAB-070) come back at their saved positions.
- **shortcut:** n/a
- **mac:** Do not use `setFrameAutosaveName`, because its names must be unique per window. Store `lastWindowFrame` (`NSWindow.frameDescriptor`) in `UserDefaults` on `windowDidEndLiveResize`, `windowDidMove` and `windowWillClose`. For a new window, apply it, then `cascadeTopLeft(from:)` relative to the key window if the frames coincide, then `constrainFrameRect(_:to:)` so it fits on a visible screen. It opens on the screen with the key window or the mouse. First-run default: about 1100 × 700 pt, centered. Remember zoomed state loosely: macOS has no real "maximized" state, so save `isZoomed` and re-zoom.
- **design:** Mac windows usually restore exactly. Cascading by the standard 20 pt matches Finder.
- **feasibility:** full
- **priority:** P1

#### TAB-054 · Minimize, maximize, snap
- **id:** TAB-054
- **name:** Window-state commands
- **windows:** Caption buttons minimize, maximize/restore and close. **Snap layouts** appear on hovering the maximize button (Win+Z). Win+Up/Down/Left/Right maximize, restore, minimize or snap. Title-bar shake minimizes the other windows (off by default in Windows 11).
- **shortcut:** Win+Up/Down/Left/Right, Win+Z → Mac ⌘M (Minimize), Window > Zoom, macOS 15+ tiling: Fn+⌃F (Fill), Fn+⌃C (Center), Fn+⌃ arrows (halves), all system provided.
- **mac:** Use a standard `NSWindow` with `.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView`. The green button hover menu and the Window > Move & Resize items appear automatically when `NSApp.windowsMenu` is set. Nothing custom is needed.
- **design:** Pure system behaviour.
- **feasibility:** partial. Snap layouts and shake are Windows-only; macOS tiling provides the equivalent.
- **priority:** P2

#### TAB-055 · Full screen (F11)
- **id:** TAB-055
- **name:** Full-screen mode
- **windows:** **F11** toggles full screen for the active Explorer window. It "removes the header and additional toolbars" and covers the taskbar; F11 again restores. Microsoft Support calls it "Maximize or minimize the active window". Exactly which bars stay visible in Windows 11 **(verify: the Windows 10 ribbon and address bar auto-hid and reappeared on hover at the top edge)**.
- **shortcut:** F11 → Mac **⌃⌘F** and **Fn/🌐 F** (system "Enter Full Screen"). **Conflict:** F11 is macOS "Show Desktop", so do not bind it.
- **mac:** Use `collectionBehavior = [.fullScreenPrimary]` and `View > Enter Full Screen` (AppKit inserts it automatically, `toggleFullScreen:`). Our tab and toolbar header lives in the full-size content view, so in full screen it stays visible by default. Add the Mac extension View > "Always Show Toolbar in Full Screen" (Safari has it); when off, hide the header and reveal it on hover at the top edge, which reproduces the Windows 10 behaviour. Implement with `NSWindowDelegate.window(_:willUseFullScreenPresentationOptions:)` returning `[.autoHideToolbar, .autoHideMenuBar, .fullScreen]`, plus our own header hide/show on a top-edge tracking area.
- **design:** A native full-screen Space. Tabs keep working and tear-out creates a normal window.
- **feasibility:** full
- **priority:** P1

#### TAB-056 · Compact view
- **id:** TAB-056
- **name:** Compact view (reduced item spacing)
- **windows:** Windows 11 View menu > **"Compact view"** (check item at the bottom of the View drop-down). The equivalent is Folder Options > View > **"Decrease space between items (compact view)"** (registry `UseCompactMode`, default **0/off**). Windows 11 uses larger, touch-friendly padding by default; compact view reduces row height and padding in the file list (all layouts) and the navigation pane. It is a **global** setting, not per folder, and applies to all windows at once.
- **shortcut:** none → none
- **mac:** `View > Compact View` toggle (`@AppStorage("compactView")`). Content list: `NSTableView.rowSizeStyle = .small` or a custom row height (regular 24 pt → compact 20 pt), smaller intercell spacing, a tighter icon-grid `NSCollectionViewFlowLayout.minimumInteritemSpacing`. Sidebar: `.small` instead of the system sidebar size. Broadcast through the environment/observable settings so all windows update live.
- **design:** macOS default spacing is already denser than Windows 11's, so "regular" should look like Finder and "compact" one step denser. Also respect System Settings > Appearance > Sidebar icon size for the sidebar in regular mode.
- **feasibility:** full
- **priority:** P1

#### TAB-057 · Launch folder windows in a separate process
- **id:** TAB-057
- **name:** Separate process per window
- **windows:** Folder Options > View > "Launch folder windows in a separate process" (default **off**; registry `SeparateProcess`). When on, Explorer windows run in an explorer.exe separate from the desktop shell, so a hang does not take down the taskbar and desktop. The Windows 10 File menu had "Open new window in new process".
- **shortcut:** n/a
- **mac:** Not applicable. The app is a single process and the Dock and desktop belong to Finder and the Dock. Get the same resilience by isolating risky work: QuickLook previews and thumbnails are already out-of-process (`QLPreviewView`, `QLThumbnailGenerator`). Run archive, `ditto` and `bsdtar` work in `Process` or XPC helpers. Never block the main thread on I/O (Swift concurrency with `nonisolated` file-system services).
- **design:** No setting.
- **feasibility:** not-applicable. macOS apps have no per-window process model and a hang cannot affect the Dock or desktop.
- **priority:** P2

#### TAB-058 · Windows 10 ribbon File menu (window items)
- **id:** TAB-058
- **name:** Legacy File menu: Open new window / Close / Frequent places
- **windows:** The Windows 10 ribbon "File" tab contains: **Open new window** (Ctrl+N, with sub-items "Open new window" and "Open new window in new process"), **Open Windows PowerShell** / command prompt (other area), **Change folder and search options**, **Help**, **Close**, plus a **Frequent places** list on the right with pin toggles.
- **shortcut:** Ctrl+N, Alt+F4
- **mac:** Map to the Mac File menu: New Window ⌘N, New Tab ⌘T, Open in New Tab ⇧⌘↩, Open in New Window ⌘↩, Open Recent ▸ (frequent folders), Close Tab ⌘W, Close Window ⇧⌘W, (⌥) Close All ⌥⌘W. Terminal/PowerShell and Options items belong to other areas. `Settings… ⌘,` lives in the app menu, per HIG.
- **design:** Windows' "Frequent places" becomes **File > Open Recent** (the macOS naming), fed by the Quick-access frequent store. It needs a custom submenu because `NSDocumentController` recents only apply to documents.
- **feasibility:** full ("new process" not applicable)
- **priority:** P2

#### TAB-059 · Behaviour with no windows open
- **id:** TAB-059
- **name:** App running without windows
- **windows:** explorer.exe keeps running (it is the shell). Clicking the taskbar Explorer icon with no Explorer windows opens a new window at the start location.
- **shortcut:** n/a
- **mac:** `applicationShouldTerminateAfterLastWindowClosed` returns `false`. `applicationShouldHandleReopen(_:hasVisibleWindows:)`: if `!hasVisibleWindows`, open a new window at the start location and return `false`. With all windows minimized, un-minimize the most recent one (the system does this when we return `true`).
- **design:** Standard Mac app behaviour. ⌘Q quits: the app **can** quit, unlike Explorer; if the session setting allows, the session is saved (TAB-070).
- **feasibility:** full
- **priority:** P0

---

### 4. Session and restore

#### TAB-070 · Restore previous folder windows (and tabs)
- **id:** TAB-070
- **name:** "Restore previous folder windows at logon"
- **windows:** Folder Options > View > "Restore previous folder windows at logon" (default **off**; registry `HKCU\…\Explorer\Advanced\PersistBrowsers`). At sign-in, Explorer reopens the windows that were open at sign-out or shutdown, at their positions. The Beta build 22635.4580 (Dec 2024) added tabs to the restore: "we will also now restore all the extra tabs which you previously had open in each File Explorer window". This reached 24H2 around 26100.3037 (Jan/Feb 2025), broadly by the March 2025 update. The 22H2 tab introduction had broken the feature until fixes in 23H2. It restores on **logon**, not when Explorer is simply reopened. It does not restore Back/Forward history or selection **(verify)**.
- **shortcut:** n/a
- **mac:** Own persistence plus AppKit restoration.
  1. `SessionStore` (actor) writes `Session.json` to `~/Library/Application Support/<bundle-id>/` (atomic `Data.write(options: .atomic)`, debounced 1 s after any tab or window change, and synchronously in `applicationWillTerminate`, on `NSWorkspace.willPowerOffNotification` and on `NSWorkspace.sessionDidResignActiveNotification`).
  2. The schema is `Session { version; windows: [WindowState { id; frameDescriptor; screenID (CGDirectDisplayID + NSScreen.localizedName fallback); isZoomed; isMiniaturized; isFullScreen; selectedTab; tabs: [TabState { id; location: .file(bookmark: Data, path: String) | .virtual(id); viewOverrides; history (optional) }] }], zOrder }`.
  3. Bookmarks come from `URL.bookmarkData(options: [], …)` and resolve with `[.withoutUI, .withoutMounting]`, so unreachable SMB/NFS volumes are **not mounted at launch**. The tab shows the path with a "Reconnect" state and mounts through NetFS only when activated.
  4. Restore in reverse z-order, `constrainFrameRect` against the current screens, `toggleFullScreen` after `makeKeyAndOrderFront` for full-screen windows.
  5. Folders that no longer exist fall back to the nearest existing ancestor. If nothing resolves, the tab is dropped, and a window left with no tabs is dropped.
  Also implement `applicationSupportsSecureRestorableState` returning `true`. Set `isRestorable = false` on our windows so AppKit does not fight our own restore, but still honour the system signals below (TAB-071).
- **design:** Setting "Reopen windows and tabs": **"When logging in" (Windows parity) / "Always" (Finder-like: also on every relaunch) / "Never"**. Default: "Always", because for a Finder replacement Mac users expect the Finder-like behaviour. Document that "When logging in" equals the Windows option **(product decision; flag for PLAN.md)**. A restored history goes beyond Windows: optional, default on (P2).
- **feasibility:** full
- **priority:** P1

#### TAB-071 · Link with the OS "restart apps" setting → macOS login and restore settings
- **id:** TAB-071
- **name:** OS-level app restart at sign-in
- **windows:** Settings > Accounts > Sign-in options > **"Automatically save my restartable apps and restart them when I sign back in"**. Since build 22635.4580, turning it on **also turns on** "Restore previous folder windows at logon" automatically.
- **shortcut:** n/a
- **mac:** macOS equivalents: the log-out/restart dialog check box "Reopen windows when logging back in" (the system relaunches apps with their state), and System Settings > Desktop & Dock > "Close windows when quitting an application" (`NSQuitAlwaysKeepsWindows` in the global domain; when off, apps restore on normal relaunch). MacExplorer: (a) register as a login item with `SMAppService.mainApp.register()` (Settings check box "Open MacExplorer at login", recommended on for a Finder replacement; visible in System Settings > General > Login Items); (b) detect a login launch through the launch Apple Event (`NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem`) **(verify that SMAppService launches carry it)**. In "When logging in" mode, restore only on a login launch. In "Always" mode, restore on every launch unless the user holds ⇧ at launch (the macOS convention for "don't restore").
- **design:** Settings > General > "Open MacExplorer at login" and "Reopen windows and tabs: …".
- **feasibility:** full. The Windows cross-setting coupling itself is not applicable; the macOS equivalents are used.
- **priority:** P1

#### TAB-072 · Crash and restart recovery
- **id:** TAB-072
- **name:** Recovery after an unexpected termination
- **windows:** When explorer.exe restarts after a crash or a Task Manager restart, open folder windows are generally **lost** unless the logon-restore path runs **(verify)**.
- **shortcut:** n/a
- **mac:** Mac extension. Because `Session.json` is written continuously (TAB-070), keep a `cleanExit` flag. After an unclean exit, offer on next launch to reopen the windows (non-modal banner "MacExplorer quit unexpectedly. Reopen windows?" with Reopen and Ignore), regardless of the restore setting.
- **design:** Similar to Safari's "reopen last session" after a crash.
- **feasibility:** full
- **priority:** P2

#### TAB-075 · Becoming the system's folder handler (Finder replacement)
- **id:** TAB-075
- **name:** Route system "open folder" and "reveal" requests to MacExplorer
- **windows:** Explorer is the system shell, so every folder open (desktop, Run, shortcuts, apps calling ShellExecute on a folder) ends up in Explorer, where TAB-034 routes it to a tab or window.
- **shortcut:** n/a
- **mac:** (a) Declare `CFBundleDocumentTypes` for `public.folder`, `public.directory`, `public.volume` with `LSHandlerRank = Default`. Offer "Make MacExplorer the default folder viewer", which calls `NSWorkspace.shared.setDefaultApplication(at: appURL, toOpen: .folder)` (macOS 12+, asynchronous with a completion handler; the user may see a system confirmation). (b) Offer the legacy global default `NSFileViewer = <bundle-id>` (`defaults write -g NSFileViewer -string <bundle-id>`, used by Path Finder), which many Cocoa apps honour for "Show in Finder" through `NSWorkspace.activateFileViewerSelecting(_:)`. It must be opt-in, with an explanation and a revert button. (c) Handle `application(_:open:)` for folders (TAB-034) and "reveal" requests: select the file in its folder. (d) Finder itself cannot be quit permanently and keeps drawing the desktop; document this.
- **design:** An onboarding step: "Use MacExplorer to open folders", with a clear undo.
- **feasibility:** partial. Some apps hard-code Finder (Apple Events to `com.apple.finder`), and the desktop stays Finder's.
- **priority:** P1

---

### 5. Accessibility, localisation, layout direction

#### TAB-076 · Accessibility of tabs
- **id:** TAB-076
- **name:** Screen-reader semantics for the tab strip
- **windows:** The TabView exposes the UIA Tab pattern (tab list, tab items with selection state, names, a "Close tab" button). Narrator announces "New tab added."
- **shortcut:** n/a
- **mac:** The strip view has `accessibilityRole = .tabGroup`. Each tab is `.radioButton` with `accessibilityValue` = selected (1 or 0), `accessibilityLabel` = title, `accessibilityHelp` = path, custom actions (`NSAccessibilityCustomAction`) "Close Tab", "Duplicate Tab", "Close Other Tabs", "Move Tab to New Window", and `accessibilityPerformShowMenu` shows the context menu. The close button is `.button` "Close Tab". The scroll buttons are labelled. Announce new, closed and moved tabs with `.announcementRequested`. Check with VoiceOver and Accessibility Inspector.
- **design:** Full VoiceOver and Full Keyboard Access support. Respect Increase Contrast and Reduce Transparency (the glass falls back to solid).
- **feasibility:** full
- **priority:** P1

#### TAB-077 · Right-to-left layout
- **id:** TAB-077
- **name:** Mirrored tab strip in RTL languages
- **windows:** In RTL display languages (Arabic, Hebrew), the tab strip, "+" and scroll buttons are mirrored (FlowDirection RightToLeft). The Left/Right keys follow the visual direction.
- **shortcut:** n/a
- **mac:** Use `userInterfaceLayoutDirection` and leading/trailing constraints. Relabel "Close Tabs to the Right" as "Close Tabs to the Left" in RTL. The traffic lights move to the right, so recompute the inset from `standardWindowButton` frames. English and German ship first, but the layout code must already be direction-agnostic.
- **design:** Test with the `-AppleTextDirection YES -NSForceRightToLeftWritingDirection YES` launch arguments.
- **feasibility:** full
- **priority:** P2

---

### 6. Mac extensions (not in Windows, expected on a Mac)

#### TAB-080 · Reopen closed tab
- **id:** TAB-080
- **name:** Reopen the last closed tab or window
- **windows:** **Not available** in Windows 11 Explorer; there is no Ctrl+Shift+T and third-party ExplorerTabUtility adds it. The WinUI TabView guidance nevertheless recommends Ctrl+Shift+T for this.
- **shortcut:** Mac **⇧⌘T** (Safari and Chrome convention, no system conflict).
- **mac:** A per-app LIFO stack (max 25 entries) of `ClosedItem.tab(TabState, windowID, index)` or `.window(WindowState)`. `History > Reopen Last Closed Tab ⇧⌘T` restores into the original window at the original index if the window still exists, otherwise into a new window. A closed window restores as a whole window. Keep the stack in memory only, or persist it in `Session.json` (P2).
- **design:** In the History menu (next to Back ⌘[ / Forward ⌘]) or the File menu. Label changes to "Reopen Last Closed Window" when the top entry is a window.
- **feasibility:** full (Mac extension)
- **priority:** P2

#### TAB-081 · Move Tab to New Window / Merge All Windows
- **id:** TAB-081
- **name:** Menu-driven tab and window rearrangement
- **windows:** Not available; Windows only has the drag gestures of TAB-017 and TAB-018.
- **shortcut:** none by default (bindable through App Shortcuts)
- **mac:** Window menu "Move Tab to New Window" (the TAB-017 logic without the drag) and "Merge All Windows" (moves all tabs of all windows into the key window, in window z-order, then closes the empty windows). These use the standard macOS names that Mac users know from Safari and Finder.
- **design:** Window menu, after the tab navigation items.
- **feasibility:** full (Mac extension)
- **priority:** P2

#### TAB-082 · Drag a tab to other apps
- **id:** TAB-082
- **name:** Tab as a draggable folder reference
- **windows:** Not available.
- **shortcut:** n/a
- **mac:** When a tab drag leaves our windows, include `public.file-url` of the tab's folder on the pasteboard (next to the private type `<bundle-id>.tab`), so dropping on Terminal, Mail or another app passes the folder. **Guard:** our own drop targets must check the private tab type first and never treat a tab drag as a move or copy of the folder.
- **design:** Similar to dragging the proxy icon in native Mac windows.
- **feasibility:** full (Mac extension)
- **priority:** P2

#### TAB-083 · Two folders side by side in one tab
- **id:** TAB-083
- **name:** Dual-pane tab
- **windows:** Not available; Windows users put two windows side by side.
- **shortcut:** ⌥⇧⌘S (switch), ⌥⇧⌘O (other side)
- **mac:** Two browser views with a divider in one tab; navigation, address bar and panes act on the active side.
- **design:** See the specification in `docs/plan/features/02-tabs.md`.
- **feasibility:** full (Mac extension)
- **priority:** P1

#### TAB-084 · Copy and move to the other side
- **id:** TAB-084
- **name:** Transfer between the two folders
- **windows:** Not available.
- **shortcut:** ⌥⇧⌘K, ⌥⇧⌘M
- **mac:** Copy and move the selection of the active side into the folder of the other side.
- **design:** See the specification in `docs/plan/features/02-tabs.md`.
- **feasibility:** full (Mac extension)
- **priority:** P1

#### TAB-085 · Workspaces: saved sets of tabs
- **id:** TAB-085
- **name:** Named tab sets
- **windows:** Not available.
- **shortcut:** ⌥⇧⌘1 … ⌥⇧⌘9 (⌃⌥ is reserved for VoiceOver)
- **mac:** A sidebar section with saved sets of tabs, including the views of their folders; choosing one replaces the tabs of the window.
- **design:** See the specification in `docs/plan/features/02-tabs.md`.
- **feasibility:** full (Mac extension)
- **priority:** P1

#### TAB-086 · Manage workspaces
- **id:** TAB-086
- **name:** Update, rename, symbol, order, delete
- **windows:** Not available.
- **shortcut:** none by default (F2 renames the row)
- **mac:** Context menu of the sidebar row and Window ▸ Workspaces.
- **design:** See the specification in `docs/plan/features/02-tabs.md`.
- **feasibility:** full (Mac extension)
- **priority:** P1

---

### 7. Consolidated shortcut map (this area)

| Action | Windows | MacExplorer default | Conflict notes |
|---|---|---|---|
| New tab | Ctrl+T | ⌘T | none |
| Close tab | Ctrl+W, Ctrl+F4, middle-click | ⌘W, middle-click | ⌃F4 is a macOS system shortcut, so not mapped |
| Close window | Alt+F4 | ⇧⌘W | none |
| Close all windows | taskbar menu | ⌥⌘W (Option-alternate) | Finder convention |
| Next / previous tab | Ctrl+Tab / Ctrl+Shift+Tab | ⌃⇥ / ⌃⇧⇥, ⇧⌘] / ⇧⌘[ | ⌘⇥ is the system app switcher |
| Tab 1…9 | Ctrl+1…9 (9 = ninth) | ⌘1…⌘9 | Finder uses ⌘1–4 for views, so views move to ⌃⌘1…8; never ⇧⌘3/4/5 (screenshots) |
| Duplicate tab | none | none (bindable) | ⌘D and ⌥⌘D are taken |
| Reopen closed tab | not available | ⇧⌘T | Mac extension |
| New window | Ctrl+N | ⌘N | none |
| Open selected folder in new window | Ctrl+Enter | ⌘↩ | none |
| Open selected folder in new tab | none | ⇧⌘↩ | none |
| Open in new tab (mouse) | middle-click | middle-click, ⌘-click (sidebar, breadcrumbs), ⌘-double-click (content) | Finder convention |
| Open in new window (mouse) | Ctrl+double-click | ⌥⌘-double-click | none |
| Open file manager globally | Win+E | unassigned, user-recordable (suggest ⌃⌥E) | Carbon hot key, no TCC |
| Full screen | F11 | ⌃⌘F, Fn/🌐 F | F11 = macOS Show Desktop |
| Minimize / maximize / snap | Win+↓/↑/←/→, Win+Z | ⌘M, Window > Zoom, Fn+⌃F / arrows (system) | system provided |
| Tab context menu | Shift+F10, Menu key | ⌃-click; VoiceOver "Show menu" | none |

### 8. Open questions to verify on Windows 11 25H2

1. Exact order and separators of the tab context menu (Duplicate tab first?).
2. Ctrl+9: ninth tab (as observed) or last tab (WinUI guidance)?
3. Ctrl+N from inside a window: current folder or "Open File Explorer to" location?
4. Where a duplicated tab is inserted, and whether it copies history.
5. Hover delay before a tab switches during a file drag, and whether dropping directly on a tab header performs the operation.
6. Behaviour when the shown folder is deleted, or its drive is removed (navigate up or to This PC, or close).
7. Taskbar and Alt+Tab title wording with several tabs ("X and N more tabs - File Explorer").
8. Exact chrome hidden by F11 in Windows 11.
9. Whether an external open of a folder already shown in a tab activates that tab.
10. The default of `JumpListItems_Maximum`.
11. Whether "Restore previous folder windows" restores history, selection or view per tab.

### Sources

- Microsoft Support, Keyboard shortcuts in Windows (File Explorer section: Ctrl+T/W/Tab/Shift+Tab/Number, Ctrl+N, F11, Ctrl+L, Alt+D): https://support.microsoft.com/en-us/windows/keyboard-shortcuts-in-windows-dcc61a57-8ff0-cffe-9796-cb9706c75eec
- Microsoft Support, File Explorer in Windows (Compact view, Open File Explorer to): https://support.microsoft.com/en-us/windows/file-explorer-in-windows-ef370130-1cca-9dc5-e0df-2f7416fe1cb1
- Windows Insider Blog, Build 22635.4580 (external folders in new tab; restore tabs at logon; restartable-apps link): https://blogs.windows.com/windows-insider/2024/12/06/announcing-windows-11-insider-preview-build-22635-4580-beta-channel/
- Windows Insider Blog, Build 23471 (tear out and merge tabs): https://blogs.windows.com/windows-insider/2023/06/01/announcing-windows-11-insider-preview-build-23471/
- Windows Insider Blog, Build 23481 / 22621.2048 (tear-out rollout, from search results): https://blogs.windows.com/windows-insider/2023/06/14/announcing-windows-11-insider-preview-build-23481/ , https://blogs.windows.com/windows-insider/2023/07/13/announcing-windows-11-insider-preview-build-22621-2048-and-22631-2048/
- Microsoft Learn, Insider Experimental Build 26300.8687 (middle-click new tab in the address bar and Home): https://learn.microsoft.com/en-us/windows-insider/release-notes/experimental/preview-build-26300-8687
- Microsoft Learn, Insider Beta Build 26220.8925 (same, Beta): https://learn.microsoft.com/en-us/windows-insider/release-notes/beta/preview-build-26220-8925
- Microsoft Learn, Insider Beta Build 26220.9202 (File Explorer Home changes, 2026): https://learn.microsoft.com/en-us/windows-insider/release-notes/beta/preview-build-26220-9202
- Microsoft Learn, WinUI Tab View guidance (keyboard model, tear-out, close-last-tab, Ctrl+Shift+T and Ctrl+9 guidance): https://learn.microsoft.com/en-us/windows/apps/design/controls/tab-view
- WinUI source, TabView theme resources, TabView.cpp and TabViewItem.cpp (min/max width 100/240, scroll step 50, width freeze, middle-click close, selection after close, tooltips): https://github.com/microsoft/microsoft-ui-xaml/tree/main/controls/dev/TabView
- Microsoft Q&A, new tab focus behaviour: https://learn.microsoft.com/en-us/answers/questions/4035118/when-opening-a-new-tab-in-file-explorer-how-do-i-k
- Microsoft Q&A, Win+E opens a new window: https://learn.microsoft.com/en-us/answers/questions/4274452/open-new-tab-when-pressing-win-e-in-file-explorer
- Microsoft Q&A, moving tabs into new windows (early 22H2 limitations, Ctrl+N same location): https://learn.microsoft.com/en-us/answers/questions/2351832/windows-11-file-explorer-moving-tab-s-into-new-win?forum=insider-all
- Microsoft Q&A, middle-click in the navigation pane: https://learn.microsoft.com/en-us/answers/questions/4055622/file-explorer-opening-in-new-tab-middle-click
- Microsoft Q&A, jump list item maximum: https://learn.microsoft.com/en-us/answers/questions/4046044/windows-11-increase-number-of-items-in-jump-list-f
- Microsoft Q&A, Explorer unpredictability (Open File Explorer to, Expand to open folder): https://learn.microsoft.com/en-us/answers/questions/5661058/why-is-windows-11-file-explorer-so-unpredicable
- Pureinfotech, manage tabs in File Explorer: https://pureinfotech.com/use-tabs-file-explorer-windows-11/
- Pureinfotech, restore File Explorer folders and tabs after restart: https://pureinfotech.com/restore-file-explorer-folders-tabs-after-restart-windows-11/
- Windows Latest, 24H2 tabs smarter (26100.3037, "Open desktop folders and external folder links in new tab"): https://www.windowslatest.com/2025/02/07/windows-11-24h2-just-made-file-explorer-tabs-smarter-and-better/
- Windows Latest, restore tabs on restart (22635.4580): https://www.windowslatest.com/2024/12/09/windows-11-24h2-file-explorer-now-restore-tabs-on-restart-gets-other-new-features/
- Windows Latest, restore folder windows fix (23H2): https://www.windowslatest.com/2024/05/03/microsoft-fixes-restore-previous-folder-feature-in-windows-11s-file-explorer/
- Windows Latest, Duplicate tab (KB5037002): https://www.windowslatest.com/2024/04/30/windows-11-kb5037002-tests-a-new-duplicate-tabs-feature-in-file-explorer/
- Winaero, drag tabs out (Build 25290): https://winaero.com/you-now-drag-tabs-out-of-file-explorer-to-open-them-in-a-new-window/
- Winaero, Build 22635.3570 Duplicate tab: https://winaero.com/windows-11-build-22635-3570-beta-introduces-the-duplicate-tab-option-in-explorer/
- Thurrott, Canary 26257 duplicate tab: https://www.thurrott.com/windows/306042/windows-11-canary-build-26257-duplicate-file-explorer-tabs
- Thurrott, 2026 Insider builds (context menu redesign): https://www.thurrott.com/windows/windows-11/340491/microsoft-ships-five-new-insider-builds-with-a-major-file-explorer-update
- How-To Geek, File Explorer tabs power-user tips: https://www.howtogeek.com/i-use-windows-11-file-explorer-tabs-daily-here-are-power-user-tips/
- MakeUseOf, File Explorer tab guide (overflow arrows, first nine tabs): https://www.makeuseof.com/windows-11-file-explorer-tab-guide/
- GeekRewind, Restore folder windows at logon (PersistBrowsers): https://geekrewind.com/how-to-restore-file-explorer-windows-at-logon/
- Top-Password, open folder in new window (Ctrl+Enter, Ctrl+double-click): https://www.top-password.com/blog/open-folder-in-new-window-on-windows-11/
- The Windows Club, F11 full screen in Explorer: https://www.thewindowsclub.com/micro-tip-how-to-make-your-maximized-windows-explorer-go-full-screen
- Cyber Raiden, File Explorer Options overview 2026 (secondary; its restore default of "enabled" conflicts with other sources and was not adopted): https://cyberraiden.wordpress.com/2026/05/31/understanding-the-windows-11-file-explorer-options-settings/
