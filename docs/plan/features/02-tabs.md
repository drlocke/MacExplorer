[← PLAN.md](../../../PLAN.md) · Feature specification, part of PLAN.md §6

> **Precedence:** the decision log (PLAN.md §5.9) overrides the catalogs (appendices A–C), and both override this file. Where this file conflicts with a decision, the decision applies.

### 6.2 Tabs, windows and session

This area covers the Windows 11 tab strip in the title-bar row and every tab command, tab reordering, tear-out and merge, opening locations in tabs and windows, the app's windows (titles, full screen, the Dock), window placement across display changes, session restore, login and crash recovery, the global "Win+E" shortcut, and the resource policy that keeps hundreds of tabs cheap. MacExplorer draws its own tab strip: AppKit's native window tabbing is switched off, and every tab is a main-actor `TabModel` object that can move between windows without losing its history. Shortcuts are those of the Windows preset in Appendix A; Finder-preset differences are stated where they exist. Settings are referenced by their Appendix B keys, commands by their Appendix A Command IDs. German strings follow D-12 (informal „du“, „Tab“, „Ordner“, „Objekt/Objekte“, „Papierkorb“, ellipsis with a space).

| ID | Name | Priority | Feasibility | Owner package |
|---|---|---|---|---|
| TAB-001 | Tab strip in the title bar | P0 | full | ExplorerChromeUI |
| TAB-019 | Tab title | P0 | full | ExplorerModel |
| TAB-020 | Tab icon | P1 | full | ExplorerChromeUI |
| TAB-021 | Tab tooltip | P1 | full | ExplorerChromeUI |
| TAB-022 | Live update of tab title and icon | P1 | full | ExplorerModel |
| TABS-G17 | Parent-folder suffix for tabs with the same name | P2 | full | ExplorerCore |
| TAB-024 | Tab overflow and scrolling | P0 | full | ExplorerChromeUI |
| TAB-025 | Tab width rules | P1 | full | ExplorerCore |
| TAB-007 | Tab width freezes while closing with the mouse | P1 | full | ExplorerChromeUI |
| TAB-026 | Empty tab-strip mouse behaviour | P1 | partial | ExplorerChromeUI |
| TAB-076 | Accessibility of tabs | P1 | full | ExplorerChromeUI |
| TAB-077 | Right-to-left layout of the tab strip | P2 | full | ExplorerChromeUI |
| TAB-002 | New tab | P0 | full | ExplorerCommands |
| TAB-003 | Placement and focus of new tabs | P0 | full | ExplorerModel |
| TAB-035 | Start location for new windows and tabs | P0 | full | ExplorerModel |
| TAB-004 | Close tab | P0 | full | ExplorerCommands |
| TAB-005 | Closing the last tab closes the window | P0 | full | ExplorerModel |
| TAB-006 | Selection after closing the active tab | P0 | full | ExplorerCore |
| TAB-008 | Tab context menu | P0 | full | ExplorerChromeUI |
| TAB-009 | Duplicate tab | P1 | full | ExplorerModel |
| TAB-010 | Close other tabs | P0 | full | ExplorerCommands |
| TAB-011 | Close tabs to the right | P0 | full | ExplorerCommands |
| TAB-012 | Switch tab by click | P0 | full | ExplorerChromeUI |
| TAB-013 | Next / previous tab | P0 | full | ExplorerCommands |
| TAB-014 | Jump to tab by number | P0 | full | ExplorerCommands |
| TAB-015 | Keyboard focus in the tab strip | P1 | full | ExplorerChromeUI |
| TAB-023 | Independent per-tab state | P0 | full | ExplorerModel |
| TAB-080 | Reopen closed tab or window | P2 | full | ExplorerModel |
| TAB-016 | Reorder tabs by drag | P0 | full | ExplorerChromeUI |
| TAB-017 | Tear a tab out into a new window | P0 | full | ExplorerChromeUI |
| TAB-018 | Drag tabs between windows (merge) | P1 | full | ExplorerChromeUI |
| TAB-081 | Move Tab to New Window / Merge All Windows | P2 | full | ExplorerCommands |
| TAB-082 | Drag a tab to other apps | P2 | full | ExplorerChromeUI |
| TAB-083 | Two folders side by side in one tab | P1 | full | ExplorerModel |
| TAB-084 | Copy and move to the other side | P1 | full | ExplorerCommands |
| TAB-085 | Workspaces: saved sets of tabs | P1 | full | ExplorerModel |
| TAB-086 | Manage workspaces | P1 | full | ExplorerCommands |
| TAB-029 | Drag files onto a tab | P0 | full | ExplorerChromeUI |
| TAB-027 | "Open in New Tab" command | P0 | full | ExplorerCommands |
| TAB-028 | Middle-click and ⌘-click open a folder in a new tab | P0 | full | ExplorerModel |
| TAB-030 | New window | P0 | full | ExplorerCommands |
| TAB-032 | Open in new window | P0 | full | ExplorerCommands |
| TAB-033 | Browse folders: same window, own window or own tab | P1 | full | ExplorerModel |
| TAB-034 | External folder links open in a new tab | P0 | full | ExplorerModel |
| TAB-031 | Global "open file manager" shortcut (Win+E) | P1 | partial | App |
| TAB-075 | Becoming the system's folder handler | P1 | partial | → DEV-192 |
| TAB-045 | Close window | P0 | full | ExplorerCommands |
| TAB-046 | Close all windows | P2 | full | ExplorerCommands |
| TAB-047 | Multiple independent windows | P0 | full | App |
| TAB-048 | Window title | P0 | full | ExplorerModel |
| TABS-G18 | Disambiguated window titles | P2 | full | ExplorerModel |
| TAB-049 | Display the full path in the title bar and tabs | P2 | full | ExplorerModel |
| TAB-050 | Taskbar, thumbnails, Alt+Tab → Dock and Mission Control | P2 | partial | App |
| TAB-051 | Jump list → Dock menu | P2 | partial | App |
| TAB-054 | Minimize, maximize, snap | P2 | partial | ExplorerChromeUI |
| TAB-055 | Full screen | P1 | full | ExplorerChromeUI |
| TAB-056 | Compact view | P1 | full | → VIEW-012 |
| TAB-057 | Launch folder windows in a separate process | P2 | n/a | App |
| TAB-058 | Windows 10 ribbon File menu (window items) | P2 | full | App |
| TAB-059 | Behaviour with no windows open | P0 | full | App |
| TAB-053 | Window size and position memory | P1 | full | App |
| TABS-G1 | Display-independent storage of window frames | P0 | full | ExplorerCore |
| TABS-G2 | Off-screen rescue and clamping (reachable-window invariant) | P0 | full | ExplorerCore |
| TABS-G3 | Per-display-configuration frame memory | P1 | full | ExplorerStores |
| TABS-G4 | Live display reconfiguration | P1 | full | App |
| TABS-G5 | Move windows back when a display is reconnected | P2 | full | App |
| TABS-G6 | Minimize windows when a display is disconnected | P2 | full | App |
| TABS-G7 | Zoomed, full-screen and minimized windows across display changes | P1 | full | App |
| TABS-G8 | Spaces and Stage Manager | P2 | partial | App |
| TABS-G9 | Window rescue commands | P2 | full | ExplorerCommands |
| TAB-070 | Restore previous windows and tabs | P1 | full | ExplorerStores |
| TAB-071 | Login launch and the macOS restore settings | P1 | full | App |
| TAB-072 | Crash and restart recovery | P2 | full | App |
| TABS-G14 | Lazy session restore | P1 | full | App |
| TABS-G10 | Tab activity tiers and visibility detection | P0 | full | ExplorerModel |
| TABS-G11 | Watcher and file-descriptor budget | P0 | full | ExplorerFileSystem |
| TABS-G12 | Background suspension of work | P1 | full | ExplorerModel |
| TABS-G13 | Catch-up refresh when a tab becomes visible | P0 | full | ExplorerModel |
| TABS-G15 | Memory pressure, thermal state and Low Power Mode | P1 | full | ExplorerModel |
| TABS-G16 | Performance and energy budgets for many tabs | P1 | full | App |

#### 6.2.1 Tab strip and tab presentation

**TAB-001 · Tab strip in the title bar** — `P0` · `full` · owner: ExplorerChromeUI(TabStripView, ExplorerWindowController)
- Behaviour:
  - Every browser window shows a tab strip in the title-bar row (row 1), directly right of the traffic lights. Below it follow the navigation bar, the command bar, the content and the status bar (§5.2).
  - The strip is visible even with a single tab while `general.tabs.alwaysShowTabBar` is true (default, Windows). With the setting off and exactly one tab, the strip hides and the navigation bar moves up into the title-bar row (same leading inset right of the traffic lights; in full screen without the inset), so the chrome has two rows (D-67, §5.2). In that state the gaps between the navigation bar's controls drag the window and a double-click on them performs the system title-bar action (as TAB-026 does for the strip), and F6 skips the hidden strip (§5.6). Opening a second tab shows the strip again and moves the navigation bar back to row 2; closing down to one tab hides the strip again.
  - Left to right: scroll-back chevron (only when overflowing, TAB-024), the tabs, scroll-forward chevron, the `+` button (TAB-002), then free space. Free space drags the window; double-click, middle-click and secondary click on it follow TAB-026.
  - AppKit never adds its own tab bar or the "Show Tab Bar" / "Show All Tabs" items, even when System Settings ▸ Desktop & Dock ▸ "Prefer tabs when opening documents" is "Always".
- Mac implementation:
  - At launch, before the first window: `NSWindow.allowsAutomaticWindowTabbing = false`; every window sets `tabbingMode = .disallowed`.
  - Window style `[.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]`, `titlebarAppearsTransparent = true`, `titleVisibility = .hidden`, `titlebarSeparatorStyle = .none`.
  - `TabStripView` is an AppKit `NSView` in the title-bar row. Leading inset = `standardWindowButton(.zoomButton)!.frame.maxX + 12`, recomputed on every layout pass (the buttons move in RTL and in full screen). Tab views return `mouseDownCanMoveWindow == false`; empty areas return `true` or call `window.performDrag(with:)`.
  - Background: the shared chrome `NSGlassEffectView` of rows 1–3; `NSVisualEffectView` fallback when Reduce Transparency is on.
  - Toggle: `view.alwaysShowTabBar` (View menu and empty-strip menu; Finder preset `⇧⌘T`), key `general.tabs.alwaysShowTabBar`.
- Notes: `NSWindowTabGroup` is not used: it cannot offer middle-click close, dropping files onto tabs, overflow arrows, the Windows context menu, or tabs that carry their model between windows. Depends on TAB-024, TAB-025, TAB-076.

**TAB-019 · Tab title** — `P0` · `full` · owner: ExplorerModel(TabTitleProvider)
- Behaviour:
  - A tab shows the display name of its location: a folder's localized name (German system: „Dokumente“, „Schreibtisch“, „Programme“), a volume's localized name, or the String Catalog name of a virtual location: Home / Start, Gallery / Katalog, This Mac / Dieser Mac, Network / Netzwerk, Trash / Papierkorb, Libraries / Bibliotheken, Applications / Programme (the union location of /Applications, ~/Applications and /System/Applications), Tags / Tags (the All Tags location), a tag's name, a network host's name, a camera's or phone's device name (its current inner folder below the device root), and for an archive the current inner folder (the archive's file name at its root). The `Location` cases are those of D-52 (§4.3).
  - A search tab uses the search area's key `search.tab.title` ("%1$@ – Search Results in %2$@" / „%1$@ – Suchergebnisse in %2$@“, query and scope name).
  - With `view.fullPathInTitle` on (TAB-049), folder locations show their POSIX path (`~` only with `navigation.abbreviateHome`); virtual locations keep their names.
  - Titles may carry a disambiguation suffix (TABS-G17).
  - Long titles truncate at the tail; in full-path mode at the head, so the folder name stays visible.
- Mac implementation: `URLResourceValues.localizedName`, `volumeLocalizedName`; virtual names through `loc("location.<id>.title")` in ExplorerModel's catalog. The title is cached on `TabModel.cachedTitle` (TABS-G14) and recomputed on navigation, rename (TAB-022), language change and setting change. Text drawn with `NSLineBreakMode.byTruncatingTail` / `.byTruncatingHead`.
- Notes: Windows "This PC" → "This Mac", "Recycle Bin" → "Trash" (D-12). Head truncation in full-path mode is a deliberate Mac deviation (Windows truncates the tail). Related: NAV-110.

**TAB-020 · Tab icon** — `P1` · `full` · owner: ExplorerChromeUI(TabStripView) with ExplorerPreview(IconService)
- Behaviour:
  - Every tab shows a 16 × 16 pt icon of its location: the folder's own icon (custom folder icons and the special-folder icons for Desktop, Documents, Downloads …), a volume's icon, the system Applications folder icon for the Applications location, or an SF Symbol for virtual locations: `house` (Home), `photo.on.rectangle` (Gallery), `desktopcomputer` (This Mac), `network` (Network), `trash` / `trash.fill` (Trash empty / full), `books.vertical` (Libraries), `tag` (All Tags), `magnifyingglass` (search), `camera` / `iphone` / `ipad` (devices, DEV-028, DEV-029). A tag view shows the tag's colour dot (its `TagRef` colour, D-52; `tag` for a tag without colour), like its history entries (SEARCH-G011).
  - While a slow (network) location loads for more than 300 ms, a small progress indicator replaces the icon (Mac extension).
  - A tab restored in the "not connected" state (TAB-070) shows its cached icon with a disconnected badge.
- Mac implementation: `IconService` (ExplorerPreview) loads `NSWorkspace.shared.icon(forFile:)` off the main actor and picks the best 16 pt / @2x representation; cached per path plus modification date. Symbols come from `SymbolCatalog` (ExplorerDesign). Icon kind and path are cached on `TabModel` for restore (TABS-G14).
- Notes: Full-colour system icons; macOS 26 folder tint follows the accent colour automatically.

**TAB-021 · Tab tooltip** — `P1` · `full` · owner: ExplorerChromeUI(TabStripView)
- Behaviour: Hovering a tab shows, after the system tooltip delay, the display name, a line break and the full POSIX path (`~` only with `navigation.abbreviateHome`). Virtual locations show only their name; a search tab shows its title and the scope path. The tooltip is suppressed during any drag and while the tab's context menu is open. The disambiguation suffix (TABS-G17) is not added to the tooltip.
- Mac implementation: `toolTip` of the tab view, updated on navigation; `NSView.addToolTip` rects are removed while a drag session or the reorder loop runs.
- Notes: Windows shows only the title (or the path in full-path mode); showing both is a small, harmless superset.

**TAB-022 · Live update of tab title and icon** — `P1` · `full` · owner: ExplorerModel(TabModel) with ExplorerFileSystem(DirectoryWatchHub)
- Behaviour:
  - Title, icon, tooltip and window title follow every navigation immediately.
  - If the folder a tab shows is renamed or moved externally, the tab follows it: its title and path update without a new history entry (NAV-152).
  - If the folder is deleted, the tab navigates to the nearest existing ancestor with the non-modal banner of NAV-152; if its volume is ejected or unmounted, the tab goes to This Mac (NAV-153, DEV-007). No modal alert is shown.
  - This applies to every tab of a visible window, including background tabs; cold tabs of occluded windows re-validate on activation (TABS-G11, TABS-G13).
- Mac implementation: identity watchers from `DirectoryWatchHub` (kqueue `DispatchSource.makeFileSystemObjectSource` on `open(path, O_EVTONLY)` with `[.rename, .delete, .revoke]`; `fcntl(F_GETPATH)` for the new path); `O_EVTONLY` never blocks an unmount; `NSWorkspace.willUnmountNotification` releases the descriptors first.
- Notes: The navigation rules themselves are specified in NAV-152 and NAV-153; this entry owns the tab presentation. Windows goes to "This PC" on drive removal; MacExplorer goes to This Mac.

**TABS-G17 · Parent-folder suffix for tabs with the same name** — `P2` · `full` · owner: ExplorerCore(TabTitleDisambiguator)
- Behaviour:
  - With `general.tabs.showParentFolderForSameNames` on (default), tabs of one window that show *different* folders with the same display name get a suffix: "src — ProjectA" (folder name in the primary label colour, " — " and suffix in the secondary label colour).
  - Grouping compares display names after Unicode NFC normalization and case folding ("Src" and "src", NFC and NFD collide).
  - Two tabs on the *same* folder (same identity, including `/tmp` vs `/private/tmp` or firmlinked paths) never get a suffix because of each other.
  - The suffix uses the smallest number k of ancestor names that makes the titles differ pairwise: k = 1 → "<parent>"; k = 2 → "<grandparent> › <parent>"; k > 2 → "<distinguishing ancestor> › … › <parent>" (the " › " separator of the breadcrumb bar).
  - No distinguishing ancestor (for example two volumes named "Untitled"): fall back to the mount-point name (`Untitled 1`), then the BSD name (`disk5s1`), then an ordinal ("2").
  - Home, This Mac, Network, Trash and Gallery never get a suffix. Search tabs are disambiguated by their scope folder ("… Search Results in src — ProjectA").
  - Recomputed on every navigation, rename, tab open, close or move, and setting change; closing the other "src" tab removes the suffix. Off in full-path mode (TAB-049). Scope: the tabs of one window (window titles: TABS-G18).
  - Truncation: the suffix truncates first; below about 90 pt of text width it is hidden in the tab but stays in the accessibility label ("src, ProjectA"). The tooltip is unchanged (TAB-021).
  - Setting off: exact Windows titles.
- Mac implementation: pure function `TabTitleDisambiguator.suffixes(for: [TabTitleInput]) -> [TabID: String]`; `TabTitleInput` = `id`, `displayName`, `identity` (volume UUID + `fileResourceIdentifierKey`, `canonicalPathKey` fallback), `ancestorDisplayNames` (parent first, from the breadcrumb model's cached names, no file-system access on the main actor) and `kind` (`.folder`, `.volumeRoot(mountPointName, bsdName)`, `.virtual`, `.search(scope)`). Format key `tab.title.withSuffix` = "%1$@ — %2$@" (German identical form), so languages can reorder it. O(n · depth).
- Notes: Mac extension (Windows has none; VS Code's editor labels are the precedent). Deliberate deviation, on by default because it is purely additive.

**TAB-024 · Tab overflow and scrolling** — `P0` · `full` · owner: ExplorerChromeUI(TabStripView)
- Behaviour:
  - When all tabs at minimum width (TAB-025) no longer fit, a scroll-back chevron appears at the leading end of the strip and a scroll-forward chevron after the last visible tab. Each click scrolls by 50 pt (animated, instant with Reduce Motion); a chevron is disabled at its end. Tooltips: "Scroll tab list backward" / „Tab-Liste zurückblättern“, "Scroll tab list forward" / „Tab-Liste vorblättern“.
  - Mouse wheel over the strip scrolls it horizontally (vertical wheel deltas map to x); trackpads scroll natively with momentum.
  - The active tab is always scrolled fully into view after selection, opening, closing and window resizes. The `+` button stays visible, pinned right of the scroll area.
- Mac implementation: tabs inside an `NSScrollView` with hidden scrollers; chevrons `chevron.left` / `chevron.right` shown only when `contentWidth > visibleWidth`; `scrollWheel(with:)` uses `scrollingDeltaX`, or `scrollingDeltaY` when `hasPreciseScrollingDeltas == false`; `scrollToVisible(tabFrame)` after every selection change.
- Notes: The optional "all tabs" overflow list proposed in research is not part of 1.0 (Appendix A §7 row 52: no Show All Tabs).

**TAB-025 · Tab width rules** — `P1` · `full` · owner: ExplorerCore(TabStripMetrics)
- Behaviour:
  - Equal-width mode: every tab gets `width = min(max(available / n, 100), 240)` pt, where `available` = strip width minus the chevrons, the `+` button and padding.
  - Tab height 32 pt inside the title-bar row (about 38 pt, taken from the macOS 26 title-bar metrics). The `+` button and the chevrons are 32 × 24 pt.
  - During a drag over the strip (reorder, merge, TAB-018) the layout reserves room for one extra tab (the insertion gap).
- Mac implementation: pure function `TabStripMetrics.layout(availableWidth:count:reserveGap:) -> [CGRect]` in ExplorerCore, used by `TabStripView`; widths animate with `NSAnimationContext` (0.2 s) unless Reduce Motion.
- Notes: WinUI `TabView` defaults (min 100, max 240); Explorer's exact values are unverified.

**TAB-007 · Tab width freezes while closing with the mouse** — `P1` · `full` · owner: ExplorerChromeUI(TabStripView)
- Behaviour:
  - When a tab is closed with the pointer (close button, middle-click) while the pointer stays inside the strip, the remaining tabs keep their width, so the next tab's close button lands under the pointer and several tabs can be closed in a row.
  - Widths are recomputed when the pointer leaves the strip (animated 0.2 s, instant with Reduce Motion).
  - Closing from the keyboard or a menu, closing the last tab, resizing the window or a display reconfiguration (TABS-G4) recomputes immediately.
- Mac implementation: `NSTrackingArea` with `[.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect]`; `frozenTabWidth: CGFloat?` set when `WindowModel.closeTab(id:reason:)` reports `.pointer` and the pointer is inside; cleared in `mouseExited(with:)`.
- Notes: WinUI `TabView` behaviour; Safari and Chrome do the same.

**TAB-026 · Empty tab-strip mouse behaviour** — `P1` · `partial` · owner: ExplorerChromeUI(TabStripView)
- Behaviour:
  - Drag on empty strip space moves the window.
  - Double-click performs the system title-bar action from System Settings ▸ Desktop & Dock ▸ "Double-click a window's title bar to": zoom (fill), minimize, or nothing. It never creates a tab (D-18).
  - Middle-click creates a new tab (`tab.new`, TAB-002).
  - Secondary click opens the empty-strip menu (Appendix A §5.21): New Tab · Reopen Closed Tab | Merge All Windows | Always Show Tab Bar.
- Mac implementation: read `AppleActionOnDoubleClick` from the global domain: "Minimize" → `miniaturize(_:)`, "None" → nothing, any other value ("Maximize", "Fill", missing) → `window.zoom(_:)` (verify the stored values on macOS 26). Middle button via `otherMouseUp(with:)` with `buttonNumber == 2`.
- Notes: The Windows window system menu (Alt+Space: Restore, Move, Size, Minimize, Maximize, Close) does not exist on macOS; its commands live in the Window menu (TAB-054). Hence `partial`.

**TAB-076 · Accessibility of tabs** — `P1` · `full` · owner: ExplorerChromeUI(TabStripAccessibility)
- Behaviour:
  - VoiceOver reads the strip as a tab group; each tab as a selectable tab with its title (including the disambiguation suffix, "src, ProjectA"), its selected state, and the full path as help.
  - Each tab offers the custom actions "Close Tab", "Duplicate Tab", "Close Other Tabs", "Move Tab to New Window", "Move Tab Left", "Move Tab Right" (German titles as in Appendix A), and "Show menu" opens the tab context menu.
  - The close button reads "Close Tab" / „Tab schließen“, the `+` button "New Tab" / „Neuer Tab“, the chevrons with their tooltips (TAB-024).
  - Announcements (priority medium) follow A11Y-G028, which owns the texts: "New tab, %@" / „Neuer Tab, %@“ ("New tab, Home" / „Neuer Tab, Start“), "%@ tab selected" / „Tab „%@“ ausgewählt“, "Tab closed. %@ tab selected" / „Tab geschlossen. Tab „%@“ ausgewählt“, "Tab moved to position %1$lld of %2$lld" / „Tab an Position %1$lld von %2$lld bewegt“, "Tab moved to new window" / „Tab in neues Fenster bewegt“, "Reopened %@" / „„%@“ wieder geöffnet“.
  - Increase Contrast draws tab borders; Reduce Transparency replaces the glass with an opaque background; Reduce Motion removes tab animations (`accessibility.reduceMotion`).
- Mac implementation: strip `accessibilityRole = .tabGroup`; each tab `.radioButton` with subrole `.tabButton`, `accessibilityValue` 1/0, `accessibilityLabel`, `accessibilityHelp`; `NSAccessibilityCustomAction` per command; `accessibilityPerformShowMenu()`; announcements via `NSAccessibility.post(element:notification: .announcementRequested, userInfo:)`. Verified with VoiceOver and Accessibility Inspector.
- Notes: Windows exposes the UIA Tab pattern and announces "New tab added"; MacExplorer names the new tab's location instead (A11Y-G028). Keyboard operation: TAB-015; reordering by keyboard: TAB-016 and A11Y-G043.

**TAB-077 · Right-to-left layout of the tab strip** — `P2` · `full` · owner: ExplorerChromeUI(TabStripView)
- Behaviour: In a right-to-left layout the strip, the `+` button and the chevrons are mirrored; the traffic lights sit on the right, and the strip inset is computed from their frames. ←/→ move focus in visual direction. "Close Tabs to the Right" is titled "Close Tabs to the Left" / „Tabs links schließen“ and keeps its logical meaning (the tabs after this one). The disambiguation suffix follows the name in reading order.
- Mac implementation: `userInterfaceLayoutDirection`, leading/trailing constraints only, inset from `standardWindowButton(_:)` frames; tested with the launch arguments `-AppleTextDirection YES -NSForceRightToLeftWritingDirection YES`.
- Notes: English and German ship first, but the layout code must already be direction-agnostic.

#### 6.2.2 Tab lifecycle, selection and per-tab state

**TAB-002 · New tab** — `P0` · `full` · owner: ExplorerCommands(TabCommands) with ExplorerModel(WindowModel)
- Behaviour:
  - `⌘T`, the `+` button, middle-click on empty strip space, the tab and empty-strip context menus and the Dock menu's "New Tab" open a new tab.
  - Its location follows `general.newTabOpens`: `startLocation` (default) = `general.startLocation` (TAB-035, default Home); `currentFolder` = the active tab's current location.
  - The tab is inserted per TAB-003, becomes active, and keyboard focus moves to its item list. VoiceOver announces "New tab, Home" / „Neuer Tab, Start“ with the tab's location (A11Y-G028). There is no tab limit.
  - The new tab inherits the navigation-pane expansion of the tab it was opened from (B.3.3).
  - `+` tooltip "New Tab (⌘T)" / „Neuer Tab (⌘T)“, always showing the effective shortcut (Appendix A §1.6).
  - Dock menu "New Tab" with no window open creates a new window instead.
- Mac implementation: `tab.new` ("New Tab" / „Neuer Tab“, `⌘T`; Windows Ctrl+T); `WindowModel.openTab(location:insertion:activate:)`; `+` is a borderless template button (SF Symbol `plus`).
- Notes: Depends on TAB-003, TAB-035.

**TAB-003 · Placement and focus of new tabs** — `P0` · `full` · owner: ExplorerModel(WindowModel, TabInsertionPolicy)
- Behaviour:
  - `general.tabs.newTabPosition`: `end` (default, Windows: every new tab goes after the last tab) or `afterCurrent` (right of the active tab; several tabs opened in a row from the same tab keep their order, the insertion point resets when the active tab changes). Applies to `⌘T`, `+`, Open in New Tab, middle-click and ⌘-click, search in new tab and external opens (TAB-034).
  - Exceptions: Duplicate Tab always inserts right after its source (TAB-009); Reopen Closed Tab uses the original index (TAB-080); merges insert at the drop index (TAB-018).
  - Focus: every new tab becomes active (Windows, D-32), including tabs opened by middle-click, ⌘-click and Open in New Tab. With `general.tabs.openInBackground` on (default off), tabs opened by middle-click or ⌘-click stay in the background; holding ⇧ at click time inverts the setting. Tabs created from the keyboard or a menu always become active.
- Mac implementation: `enum TabInsertionPolicy { case end, afterCurrent }`, `OpenIntent.newTab(activate: Bool)`; the resolver reads both settings and the modifier flags from `CommandContext`.
- Notes: Windows has no background option (Microsoft Q&A 2024); the setting is a Mac extension. D-32 fixes the focus rule; Appendix A §3.5 uses the same wording.

**TAB-035 · Start location for new windows and tabs** — `P0` · `full` · owner: ExplorerModel(StartLocationResolver)
- Behaviour:
  - `general.startLocation` ("Open MacExplorer to:" / „MacExplorer öffnen für:“): Home (default) · This Mac · ⟨user name⟩ (home folder) · Desktop · Documents · Downloads · iCloud Drive · Other… (a folder chosen in an open panel, stored as a bookmark in `general.startLocationFolder`).
  - A missing or unreachable "Other…" folder, or iCloud Drive when it is not set up, falls back to Home; the Settings row shows the fallback inline.
  - Used by new tabs (TAB-002, with `general.newTabOpens = startLocation`), `⌘N` with no window or with `general.newWindowOpens = startLocation` (TAB-030), the global shortcut (TAB-031), the Dock icon with no windows (TAB-059), the Dock menu, `rapp` reopen events (TAB-034) and the empty-session fallback (TAB-070).
- Mac implementation: `StartLocationResolver.resolve(settings:) -> Location`; bookmark resolution with `[.withoutUI, .withoutMounting]`; iCloud Drive = `~/Library/Mobile Documents/com~apple~CloudDocs`, other providers through File Provider domains.
- Notes: Windows offers Home, This PC and OneDrive; MacExplorer adds the Finder choices. NAV-120 and VIEW-090 describe the same setting from the navigation and view side; this entry is the single behaviour definition.

**TAB-004 · Close tab** — `P0` · `full` · owner: ExplorerCommands(TabCommands) with ExplorerChromeUI(TabStripView)
- Behaviour:
  - Ways to close a tab: its close button, `⌘W` (active tab), middle-click on the tab (press and release on the same tab; releasing elsewhere cancels), the context menu, the VoiceOver action. Never asks for confirmation.
  - The close button is visible only on the active tab and on the hovered tab (§5.2); other tabs show none, whatever their width. Tooltip "Close Tab (⌘W)" / „Tab schließen (⌘W)“. ⌥-click on a close button closes the *other* tabs (TAB-010).
  - The closed tab is pushed onto the reopen stack (TAB-080); the next selection follows TAB-006; the last tab closes the window (TAB-005).
  - An inline rename in the closing tab is committed first (focus-loss rule of OPS-085).
- Mac implementation: `tab.close` ("Close Tab" / „Tab schließen“, `⌘W`, middle-click on a tab); middle button through `otherMouseDown`/`otherMouseUp` with `buttonNumber == 2`; close button `NSButton` with SF Symbol `xmark`, 16 × 16 pt glyph in a 24 × 24 pt hit target; `WindowModel.closeTab(id:reason: .pointer | .keyboard)` (the reason drives TAB-007).
- Notes: Windows Ctrl+F4 is not mapped (`⌃F4` is the macOS "Move focus to active or next window"; Appendix A §7 row 21).

**TAB-005 · Closing the last tab closes the window** — `P0` · `full` · owner: ExplorerModel(WindowModel)
- Behaviour: Closing the only tab (button, `⌘W`, middle-click) closes the window (D-67; the item keeps the title "Close Tab"), which is recorded on the reopen stack as a window entry (TAB-080). The app keeps running without windows while `general.keepRunningWithoutWindows` is on (default, TAB-059); with it off, closing the last browser window quits the app (after saving the session). The prewarmed spare window (VIEWS-G221) never counts as a window.
- Mac implementation: when `tabs.isEmpty` after removal → `window.performClose(nil)`; `applicationShouldTerminateAfterLastWindowClosed` returns `!general.keepRunningWithoutWindows`.
- Notes: Windows keeps explorer.exe running as the shell.

**TAB-006 · Selection after closing the active tab** — `P0` · `full` · owner: ExplorerCore(TabSelectionRules)
- Behaviour: When the active tab closes, the tab that now sits at the same index (the right neighbour) becomes active; if the closed tab was the last one, the new last tab (the left neighbour) becomes active. Closing an inactive tab never changes the active tab (its index shifts if the closed tab was left of it). Multi-tab closes follow TAB-010 and TAB-011.
- Mac implementation: pure function `TabSelectionRules.nextSelection(afterRemoving index: Int, count: Int, selected: Int) -> Int?` (nil when no tab remains); unit-tested for every edge.
- Notes: WinUI `TabView` rule; Safari and Chrome agree.

**TAB-008 · Tab context menu** — `P0` · `full` · owner: ExplorerChromeUI(TabStripView) with ExplorerCore(ContextMenuLayout)
- Behaviour:
  - Secondary click (right-click, ⌃-click, two-finger click) on a tab, `⇧F10` / `⇧⌘M` / the Menu key while a tab has keyboard focus, or VoiceOver "Show menu" opens the tab menu of Appendix A §5.21, acting on the clicked tab (not necessarily the active one):
    Duplicate Tab / „Tab duplizieren“ · — · Close Tab / „Tab schließen“ · Close Other Tabs / „Andere Tabs schließen“ · Close Tabs to the Right / „Tabs rechts schließen“ · — · Move Tab to New Window / „Tab in neues Fenster bewegen“ · Move Tab Left / „Tab nach links bewegen“ · Move Tab Right / „Tab nach rechts bewegen“ · — · Copy Address / „Adresse kopieren“ · Pin to Quick Access / Unpin from Quick Access · — · New Tab · Reopen Closed Tab.
  - Disabled states: Close Other Tabs and Move Tab to New Window with one tab; Close Tabs to the Right on the last tab; Move Tab Left on the first and Move Tab Right on the last tab; Copy Address and Pin for virtual locations; Reopen Closed Tab with an empty stack.
  - RTL: "Close Tabs to the Left" (TAB-077).
- Mac implementation: `menu(for:)` on the tab view builds the `NSMenu` from `ContextMenuLayout.tab`; `CommandContext.clickedTab` carries the target; `window.showContextMenu` opens it at the focused tab's rectangle.
- Notes: Windows order is Duplicate tab, Close tab, Close other tabs, Close tabs to the right (exact order and separators unverified); the other items are Mac extensions after separators.

**TAB-009 · Duplicate tab** — `P1` · `full` · owner: ExplorerModel(TabModel)
- Behaviour: Duplicates any tab (not only the active one): the copy gets the same location, the full Back/Forward history with each entry's selection and scroll anchor, the current selection, focused item, scroll position, search state, column filters and navigation-pane expansion. It is inserted right after the source and becomes active. Available from the tab menu and Window ▸ Duplicate Tab. No default shortcut.
- Mac implementation: `tab.duplicate` ("Duplicate Tab" / „Tab duplizieren“, unbound; users can bind it in Settings ▸ Keyboard or App Shortcuts); `TabModel.duplicate() -> TabModel` with a new UUID; the copy shares the `DirectoryModel` of the source (VIEWS-G281).
- Notes: `⌘D` (a file command) and `⌥⌘D` (system Dock hiding) are not used (Appendix A §7 row 50). Copying history is a superset of Windows (undocumented there) and matches Safari.

**TAB-010 · Close other tabs** — `P0` · `full` · owner: ExplorerCommands(TabCommands)
- Behaviour: Closes every tab of the window except the target tab (the clicked tab from the context menu or a ⌥-clicked close button; the active tab from the Window menu), which becomes active. No confirmation. The closed tabs are recorded as one batch on the reopen stack (TAB-080), in their order. Disabled with one tab.
- Mac implementation: `tab.closeOthers` ("Close Other Tabs" / „Andere Tabs schließen“, no key; ⌥-click on a close button); `WindowModel.closeTabs(where:)` followed by `select(target)`.
- Notes: `⌥⌘W` is not used for this, because it means Close All Windows (TAB-046, Appendix A §7 row 51).

**TAB-011 · Close tabs to the right** — `P0` · `full` · owner: ExplorerCommands(TabCommands)
- Behaviour: Closes every tab after the target tab. If the active tab was among them, the target becomes active; otherwise the active tab stays. Disabled on the last tab. The closed tabs are one batch on the reopen stack. In RTL the title reads "Close Tabs to the Left" with the same logical meaning.
- Mac implementation: `tab.closeToRight` ("Close Tabs to the Right" / „Tabs rechts schließen“); index-based removal in `WindowModel`.
- Notes: Windows disables the item when nothing lies to the right (unverified).

**TAB-012 · Switch tab by click** — `P0` · `full` · owner: ExplorerChromeUI(TabStripView)
- Behaviour: A left click activates the tab on mouse-down (so the same press can start a reorder drag, TAB-016); clicking the active tab does nothing; ⌘-click and ⇧-click only activate (no multi-selection of tabs); double-clicking a tab does nothing. The tab shows its own location, history, selection and scroll position (TAB-023) and keyboard focus moves to its item list. The active tab is raised (selected glass material, primary label colour); inactive tabs use the secondary label colour; hovering highlights a tab subtly.
- Mac implementation: activation in `mouseDown(with:)`; `WindowModel.selectedTabID`; switch cost budget in TABS-G16.
- Notes: WinUI treats Ctrl+click as plain selection as well.

**TAB-013 · Next / previous tab** — `P0` · `full` · owner: ExplorerCommands(TabCommands)
- Behaviour: `⌃⇥` shows the next tab and `⌃⇧⇥` the previous one, wrapping around at both ends. `⇧⌘]` / `⇧⌘[` are hidden alternates (German keyboard: shown and fired as `⇧⌘Ä` / `⇧⌘Ö`). With one tab both are disabled. The keys work while a text field edits (menu key equivalents fire first); an active inline rename is committed first. When Full Keyboard Access takes `⌃⇥`, the alternates still work. In the Properties window the same keys switch Properties tabs (scope P).
- Mac implementation: `tab.next` ("Show Next Tab" / „Nächsten Tab anzeigen“, `⌃⇥` · `⇧⌘]`[H]) and `tab.previous` ("Show Previous Tab" / „Vorherigen Tab anzeigen“, `⌃⇧⇥` registered as `"\u{19}"` with `[.control, .shift]` · `⇧⌘[`[H]) in the Window menu; `⇧`-bracket bindings registered as `"["`/`"]"` with `[.shift, .command]`; automatic key-equivalent localization stays on (Appendix A §1.3 rules 11–12).
- Notes: `⌘⇥` is the system app switcher and is never used.

**TAB-014 · Jump to tab by number** — `P0` · `full` · owner: ExplorerCommands(TabCommands)
- Behaviour: `⌘1` … `⌘9` select tab 1 … 9. `⌘9` selects the ninth tab (Windows), or the last tab when `keyboard.commandNineSelectsLastTab` is on (default off; the item is then titled "Last Tab" / „Letzter Tab“). A number beyond the tab count does nothing (the item is disabled). Numeric-keypad digits do not select tabs.
- Mac implementation: Window ▸ Go to Tab ▸ `tab.select1` … `tab.select9` ("Tab 1" … "Tab 9" / „Tab 1“ … „Tab 9“); events with `.numericPad` in their modifier flags are ignored by the handler; on AZERTY and other layouts where digits need ⇧, the positional fallback of Appendix A §1.3 rule 14 matches the number-row key codes.
- Notes: Finder preset leaves `⌘1`…`⌘9` unbound (Finder uses `⌘1`–`⌘4` for views). View layouts use `⌃⇧1`…`⌃⇧8` and never `⇧⌘`+digit (screenshots). "Ninth, not last" is unverified on 25H2.

**TAB-015 · Keyboard focus in the tab strip** — `P1` · `full` · owner: ExplorerChromeUI(TabStripView)
- Behaviour:
  - `F6` / `⇧F6` focus cycling (D-20) always reaches the strip first (§5.6 order) while it is shown; a hidden strip (TAB-001) is skipped. `⇥` reaches it only with Full Keyboard Access. Focus lands on the active tab.
  - In the strip (scope TS): ←/→ move focus between the tabs, the chevrons and `+` without changing the active tab; Space or ↩ activates the focused tab (or presses the focused button); `⇥` leaves the strip. Typing letters moves focus to the first tab whose title starts with them (type-ahead).
  - `⇧F10`, `⇧⌘M` or the Menu key opens the focused tab's context menu; `⌘↑`, `⌘←`, `⌘→` act on the active tab (Up, Back, Forward); `⌥↩` shows the Properties of the active tab's folder; `⌃⇧PgUp` / `⌃⇧PgDn` move the active tab.
  - A standard macOS focus ring marks the focused tab.
- Mac implementation: tab views accept first responder when reached by the focus-cycling command or when `NSApp.isFullKeyboardAccessEnabled`; `drawFocusRingMask()` / `focusRingMaskBounds`; key-view loop tab strip → navigation bar → command bar → navigation pane → content → details/preview pane → status bar.
- Notes: WinUI `TabView` keyboard model; `⌃F6` is not used (F6 cycling belongs to the window, Appendix A §3.1).

**TAB-023 · Independent per-tab state** — `P0` · `full` · owner: ExplorerModel(TabModel)
- Behaviour:
  - Each tab has its own location, Back/Forward history (with the Recent-locations menu, NAV-074), selection, focused item, scroll anchor, search query and results, column filters (per history entry), navigation-pane expansion and scroll (B.3.3), rename state and loading state.
  - View settings (layout, sort, grouping, columns) are never per tab: they come from the per-folder store (B.4), so two tabs on one folder show the same view; the view record of a virtual location is keyed by its `FolderType` (D-66), so two Trash tabs also share one view.
  - Window-level UI is shared by the tabs of a window: pane widths (B.3.2) and the command bar; pane visibility is global for all windows (B.3.1).
  - Switching to a warm tab is instant (below 16 ms); a cold (released) tab paints its first frame within 100 ms (VIEWS-G222 "reactivation of a released background tab", D-63; TABS-G16) and restores selection and scroll position.
- Mac implementation: `@MainActor @Observable final class TabModel` (`id: UUID`, `location`, `history: NavigationHistory`, `selection`, `focusedItem`, `scrollAnchor`, `searchState`, `columnFilters`, `navigationPaneState`, `cachedTitle`, `cachedIcon`). The per-tab `BrowserViewController` is created lazily; views are kept for the active tab of every window plus the 7 most recently used background tabs app-wide (VIEWS-G283); item models follow the budget of VIEWS-G281; the `TabModel` itself is always kept. Tabs on the same folder share one `DirectoryModel`.
- Notes: Background work per tab follows the tier model of TABS-G10 to TABS-G13 (which replaces the research's "every tab's watcher runs in the background").

**TAB-080 · Reopen closed tab or window** — `P2` · `full` · owner: ExplorerModel(ClosedItemStack)
- Behaviour:
  - `⇧⌘T` reopens the most recently closed item: a tab (into its original window at its original index if that window still exists, otherwise into a new window), a batch from Close Other Tabs / Close Tabs to the Right (all tabs of the batch at their indices), or a whole window (TAB-005, TAB-045, TAB-046) with its tabs, active tab and placement (TABS-G2).
  - Reopened tabs come back with their history, selection and scroll anchor, and become active.
  - LIFO stack of at most 25 entries, persisted in `session.json` (`closedItems`, B.3.2), cleared by Clear MacExplorer History (B.1.4). The item is disabled when the stack is empty.
  - Title: "Reopen Closed Tab" / „Geschlossenen Tab wieder öffnen“ while the newest entry is a tab or a batch of tabs; "Reopen Closed Window" / „Geschlossenes Fenster wieder öffnen“ while it is a window (D-67), in the Window menu, the tab menu and the empty-strip menu alike.
- Mac implementation: `tab.reopenClosed` (both titles as a title override from the handler's `state(for:in:)`, `⇧⌘T` in the Windows preset; unbound in the Finder preset, where `⇧⌘T` is Always Show Tab Bar); `ClosedItem = .tab(TabState, windowID, index) | .tabs([TabState], windowID, indices) | .window(WindowState)`.
- Notes: Mac extension: Windows 11 has no reopen command (WinUI guidance recommends Ctrl+Shift+T). The window title variant is in Appendix A (D-67).

#### 6.2.3 Moving tabs: reorder, tear-out, merge and drops

**TAB-016 · Reorder tabs by drag** — `P0` · `full` · owner: ExplorerChromeUI(TabStripView)
- Behaviour:
  - Press a tab and drag horizontally: after 3 pt of movement the tab follows the pointer, the other tabs move aside to open a gap, and the tab lands at the gap on release. The new order is saved with the session (B.3.2).
  - Near an overflowed edge (within 24 pt) the strip auto-scrolls.
  - Leaving the strip rectangle vertically by more than 24 pt hands over to tear-out (TAB-017).
  - `⎋` during the drag cancels it and restores the original order.
  - Keyboard: `⌃⇧PgUp` / `⌃⇧PgDn` move the active tab one position (disabled at the ends) and announce "Tab moved to position n of m" (A11Y-G043).
- Mac implementation: an in-strip `mouseDragged` tracking loop (not an `NSDraggingSession`) for display-rate smoothness; frames animate with `NSAnimationContext` and `allowsImplicitAnimation` (no animation with Reduce Motion); auto-scroll timer; `tab.moveLeft` / `tab.moveRight` ("Move Tab Left" / „Tab nach links bewegen“, "Move Tab Right" / „Tab nach rechts bewegen“) in the Window menu and the tab menu, sharing the model method with the drag.
- Notes: Windows has no keyboard reorder; the commands are an accessibility extension.

**TAB-017 · Tear a tab out into a new window** — `P0` · `full` · owner: ExplorerChromeUI(TabDragController)
- Behaviour:
  - Dragging a tab out of the strip (TAB-016 hand-over) removes it from the source window and immediately creates a new window of the source window's size that follows the pointer, with the dragged tab under the pointer. On release the window stays there and becomes key. The tab keeps its complete state (history, selection, scroll, search).
  - The source window selects its next tab per TAB-006.
  - Tearing out the only tab of a window moves the window itself; no new window is created.
  - `⎋` during the drag returns the tab to its original place and removes the floating window.
  - While the pointer is over another MacExplorer window's strip, the drag becomes a merge (TAB-018).
  - Tearing out of a full-screen window creates a normal (not full-screen) window.
  - If the display under the pointer disappears during the drag, the drag ends at the last valid position (TABS-G4). The dropped window always satisfies the reachable-window invariant (TABS-G2).
  - Menu alternative: Move Tab to New Window (TAB-081).
- Mac implementation: the reorder loop continues after the exit with `NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .distantFuture, inMode: .eventTracking, dequeue: true)` and moves the new `ExplorerWindowController`'s window with `setFrameOrigin(_:)` on every event, so merge detection stays possible. The first frame shows a `cacheDisplay(in:to:)` snapshot of the content. The `TabModel` object moves; no views are rebuilt from scratch. Respects `accessibility.reduceMotion`.
- Notes: Because MacExplorer moves the window itself, macOS edge tiling is not offered during the drag; the user tiles afterwards through the green button or the Window menu. Windows (WinUI tear-out) creates the window during the drag as well.

**TAB-018 · Drag tabs between windows (merge)** — `P1` · `full` · owner: ExplorerChromeUI(TabDragController)
- Behaviour:
  - While a torn-out tab (or a single-tab window dragged by its tab) is over the tab strip of another visible MacExplorer window on the active Space, the floating window hides and the target strip opens an insertion gap at the hovered index (TAB-025 reserves the room).
  - Releasing inserts the tab at the gap, activates it and makes the target window key; the now-empty floating or source window closes (not recorded on the reopen stack). Moving the pointer away again shows the floating window again.
  - Merging happens on release (Safari behaviour), not after a hover delay.
  - Drags between different processes (a second app instance) are not supported.
- Mac implementation: hit-test `NSApp.orderedWindows` front to back, only `ExplorerWindow`s that are visible, not the spare (VIEWS-G221) and `isOnActiveSpace`, against each strip's screen rectangle at `NSEvent.mouseLocation`; the `TabModel` moves between `WindowModel`s on the main actor.
- Notes: WinUI raises the drop while hovering; release was chosen for predictability. Menu alternative: Merge All Windows (TAB-081).

**TAB-081 · Move Tab to New Window / Merge All Windows** — `P2` · `full` · owner: ExplorerCommands(TabCommands)
- Behaviour:
  - Move Tab to New Window moves the target tab (tab menu: clicked tab; Window menu: active tab) into a new window cascaded 20 pt from the source, keeps its state and makes the new window key. Disabled when the window has one tab.
  - Merge All Windows moves the tabs of every other MacExplorer window into the key window, window by window in front-to-back order, each window's tabs in their order, appended after the key window's tabs; the emptied windows close; the key window's active tab stays active. Disabled with one window. Full-screen and minimized windows are included.
- Mac implementation: `tab.moveToNewWindow` ("Move Tab to New Window" / „Tab in neues Fenster bewegen“) and `tab.mergeAllWindows` ("Merge All Windows" / „Alle Fenster zusammenführen“), no default keys (bindable); Window menu, tab menu and empty-strip menu per Appendix A §4 and §5.21.
- Notes: Mac extension with the standard Safari/Finder names; Windows only has the drag gestures.

**TAB-082 · Drag a tab to other apps** — `P2` · `full` · owner: ExplorerChromeUI(TabDragController)
- Behaviour:
  - Pressing a tab's icon for 0.5 s and then dragging starts a folder-reference drag (the window proxy-icon convention, D-67): dropping on Terminal, Mail or another app passes the tab's folder as a file URL. A drag started anywhere else on the tab, or without the hold, is a reorder or tear-out (TAB-016, TAB-017).
  - Tabs on virtual locations (Home, This Mac, Network, a network host, Trash, Libraries, Gallery, search, a tag view, All Tags, Applications, devices; D-52) offer no folder reference.
  - The drag offers only copy and link operations, so a drop on the Dock's Trash or another app can never move or delete the folder.
  - MacExplorer's own drop targets recognise the private tab type first and never treat the drag as a move or copy of the folder.
- Mac implementation: `NSDraggingSession` with `public.file-url` plus the private pasteboard type `de.macexplorer.MacExplorer.tab`; `draggingSession(_:sourceOperationMaskFor:)` returns `[.copy, .link]` outside the app; `draggingSession(_:endedAt:operation:)` ignores `.delete`.
- Notes: Mac extension. The press-and-hold rule (D-67) resolves the conflict with the manual tear-out loop of TAB-017, which cannot also be an `NSDraggingSession`.

**TAB-083 · Two folders side by side in one tab** — `P1` · `full` · owner: ExplorerModel(TabSplit) with ExplorerChromeUI(SplitContentViewController)
- Behaviour:
  - Two Folders splits the content of the active tab into two sides with a divider. The second side opens on the folder it showed last in this tab, else on the folder of the tab. The tab is titled "Downloads | Documents".
  - Each side is a complete browser with its own history, selection, search and scroll position, a header with the end of its path and its own status line; the window's status bar leaves the item and selection counts to the sides.
  - One side is active: its header is tinted and has an accent line. A click in a side or moving the keyboard focus into it activates it. The navigation pane, address bar, search box, command bar and the details and preview panes act on the active side.
  - Go to Other Side moves the focus to the other side, Swap Sides exchanges them. The divider is dragged; a double-click makes both sides equal; a side is at least 140 pt wide while there is room for it.
  - Switching it off keeps the active side. Closing, duplicating, moving, tearing out and reopening the tab takes both sides; the session restores them.
- Mac implementation: `view.twoFolders` `⌥⇧⌘S` (command bar toggle, View menu), `view.otherSide` `⌥⇧⌘O`, `view.swapSides`; `TabModel.split` holds the companion tab model, `WindowModel.activeTab` is the active side and `activeStripTab` the tab of the strip.
- Notes: Mac extension; Windows needs two windows. The divider is an accessibility splitter with 5 % steps.

**TAB-084 · Copy and move to the other side** — `P1` · `full` · owner: ExplorerCommands(TwoFoldersCommands)
- Behaviour:
  - While a tab shows two folders, the command bar offers "Copy →" and "Move →"; the arrow points to the inactive side ("←" when the trailing side is active).
  - They copy or move the selection of the active side into the folder of the other side with the normal conflict handling, progress and undo, and clear the selection so the next items can be picked.
  - Without a selection they say what to select. They are disabled with the reason where the other side takes no files (Home, This Mac, search results) or shows the same folder.
- Mac implementation: `edit.copyToOtherSide` `⌥⇧⌘K`, `edit.moveToOtherSide` `⌥⇧⌘M`; Edit menu after Copy To ▸ and Move To ▸.
- Notes: Mac extension.

**TAB-085 · Workspaces: saved sets of tabs** — `P1` · `full` · owner: ExplorerModel(WindowWorkspaces) with ExplorerStores(WorkspaceStore)
- Behaviour:
  - A workspace holds the tabs of a window in order: each tab's folder, the second folder of a split tab with the divider position, the active tab, and the view of every folder (layout, sort order, grouping, columns, icon size). It holds no history, selection or scroll position.
  - The navigation pane lists them in the section Workspaces below the Trash, with symbol, name and shortcut, followed by Save Current Tabs. The section is folded by default and unfolds when a workspace is saved; its place can be changed (PANE-169). It can be hidden (`navigation.pane.showWorkspaces`).
  - A click, `↩`, the shortcut or the Window menu shows a workspace: its tabs replace the tabs of the window. Tabs that are not part of the workspace being left go to the reopen stack as one entry (TAB-080). The arrow keys only move the selection. A middle-click or `⌘`-click opens it in a new window.
  - The open workspace is emphasized, also after a relaunch. Working in it never changes what was saved; only Update with Current Tabs does (TAB-086).
  - A folder that no longer exists opens as an error page in its tab, like after a relaunch.
- Mac implementation: `workspace.select1` … `workspace.select9` `⌥⇧⌘1` … `⌥⇧⌘9`, `workspace.saveTabs`, `workspace.open`, `workspace.openInNewWindow`; `workspaces.json` in the application support folder; views are applied through the per-folder view settings when the folder opens.
- Notes: Mac extension. `⌃⌥` with digits is not used, because these are VoiceOver keys (Appendix A §1.3).

**TAB-086 · Manage workspaces** — `P1` · `full` · owner: ExplorerCommands(WorkspaceCommands)
- Behaviour:
  - Save Current Tabs names the workspace after the active folder and starts the rename in its new row; with the pane hidden a message names it.
  - The context menu of a row and Window ▸ Workspaces offer Update with Current Tabs, Rename, Symbol ▸, Move Up, Move Down and Delete…. In the menu bar they act on the workspace the window shows and are disabled without one.
  - Deleting asks first; it changes neither the open tabs nor any folder or file.
- Mac implementation: `workspace.update`, `workspace.rename`, `workspace.symbol`, `workspace.moveUp`, `workspace.moveDown`, `workspace.delete`; `F2` renames and `⌘⌫` deletes the focused row; every action is also an accessibility action of the row.
- Notes: Mac extension.

**TAB-029 · Drag files onto a tab** — `P0` · `full` · owner: ExplorerChromeUI(TabStripView) with ExplorerOperations(FileOperationEngine)
- Behaviour:
  - While files are dragged over an inactive tab, the tab highlights and switches to itself after the system spring-loading delay (Force Click or `Space` during MacExplorer's own drags spring at once); the user then drops into the content. Tab spring-loading is always on (Windows) and is not gated by `files.drag.springLoadedFolders`; `accessibility.springLoading` (Follow system · Off · Space bar only) and the system spring-loading switch decide the trigger.
  - Dropping directly on a tab performs the operation into that tab's current folder with the normal rules (OPS-029, OPS-022): same volume = move, other volume = copy; `⌥` copy, `⌘` (or `⇧`) move, `⌥⌘` alias; a secondary-button drag or `keyboard.alwaysAskOnDrop` shows the drop menu (Move Here / Copy Here / Create Alias Here / Cancel). `⌘Z` undoes it.
  - A tab showing the Trash accepts drops as Move to Trash (`⌥` held: Delete Permanently… with confirmation). A tab showing a tag view (`Location.tag`, D-52) adds the tag to the dropped items without moving or copying them (MAC-G021). A tab showing Applications drops into /Applications, where new items and pastes of that union location go (§4.3). Tabs on Home, This Mac, Network, Gallery, All Tags, devices and search results reject drops (no highlight, operation none); Recents is not a location of its own but Home (D-33). Tab drags (private type, TAB-082) never spring.
  - `⎋` cancels a drag MacExplorer started.
- Mac implementation: each tab view implements `NSDraggingDestination` and `NSSpringLoadingDestination` (`springLoadingBehavior = .enabled`, `springLoadingActivated(_:draggingInfo:)`, `springLoadingHighlightChanged(_:)`); `draggingInfo.resetSpringLoading()` when the hovered tab changes; move vs copy decided with `URLResourceKey.volumeIdentifierKey`; the job goes to `FileOperationEngine` and its undo record to `UndoCoordinator`.
- Notes: Hover delay and direct drops on the tab header are unverified on Windows 11 25H2. Spring-loading reconciliation: NAV-G014 and Appendix B open issue 3.

#### 6.2.4 Opening locations in tabs and windows

**TAB-027 · "Open in New Tab" command** — `P0` · `full` · owner: ExplorerCommands(OpenCommands)
- Behaviour:
  - "Open in New Tab" follows "Open" in the context menus of folders, packages shown as folders, volumes, network hosts, archives (browsed as folders), navigation-pane nodes, Home and This Mac tiles, and in the File menu; `⌘↩` invokes it for the selection.
  - With several folders selected the title becomes "Open %lld Folders in New Tabs" / „%lld Ordner in neuen Tabs öffnen“; one tab per folder opens in selection order, each taking focus in turn so the last one ends active (Windows parity, unverified). With more than `files.confirmOpeningMoreThan` (15) folders the confirmation "Are you sure you want to open %lld items?" / „Möchtest du wirklich %lld Objekte öffnen?“ [Open] [Cancel] / [Öffnen] [Abbrechen] appears first (CMD-196).
  - In a multiple-item menu the item is shown only when every target is a folder (Appendix A §5.4). Insertion per TAB-003.
- Mac implementation: `file.openInNewTab` ("Open in New Tab" / „In neuem Tab öffnen“, `⌘↩`); `OpenIntent.newTab`; while the address field edits, `⌘↩` goes to the typed location in a new tab (scope A), in the search field it searches in a new tab (`search.inNewTab`).
- Notes: Research proposed `⇧⌘↩`; Appendix A §7 row 35 fixes `⌘↩` (Mac/Safari convention) and `⌥⌘↩` for a new window.

**TAB-028 · Middle-click and ⌘-click open a folder in a new tab** — `P0` · `full` · owner: ExplorerModel(OpenIntentResolver) with ExplorerBrowserUI and ExplorerChromeUI
- Behaviour:
  - Middle-click on a folder in the content view (all layouts, Home, This Mac, search results), on a navigation-pane node, on a breadcrumb segment or on a Home tile opens it in a new tab. Because Mac trackpads and the Magic Mouse have no middle button, ⌘-click does the same on navigation-pane nodes, breadcrumb segments, Home tiles and tags, and ⌘-double-click in the content view.
  - The new tab becomes active (D-32) unless `general.tabs.openInBackground` is on; ⇧ at click time inverts (TAB-003).
  - Middle-click on a file is ignored; middle-click on a tab closes it (TAB-004); middle-click on empty strip space creates a tab (TAB-026).
- Mac implementation: one shared `OpenIntent(.newTab)` produced by `otherMouseUp(with:)` (`buttonNumber == 2`) and by ⌘-(double-)click in the Details `NSOutlineView` (D-64), the `NSCollectionView` layouts and the navigation pane's `NSOutlineView` subclasses, the breadcrumb bar and the Home page; bound to `file.openInNewTab` (Appendix A §3.5). The help and the tooltips of the navigation pane mention ⌘-click.
- Notes: Windows 2026 Insider builds added middle-click on breadcrumbs and Home. Finder uses ⌘-double-click for new tabs too.

**TAB-030 · New window** — `P0` · `full` · owner: ExplorerCommands(WindowCommands) with App(WindowFactory)
- Behaviour:
  - `⌘N` opens a new window with one tab. With `general.newWindowOpens = currentFolder` (default) it shows the active tab's current location with a fresh history; for a search tab it shows the search's scope folder. With `startLocation`, or when no window exists, it shows `general.startLocation` (TAB-035).
  - The new window is placed per TAB-053, becomes key and gets keyboard focus in its item list. It uses the prewarmed spare window when one exists (VIEWS-G221).
  - Also in the Dock menu (TAB-051).
- Mac implementation: `file.newWindow` ("New Window" / „Neues Fenster“, `⌘N`, first File menu item); `WindowFactory.makeWindow(tabs:placement:)`.
- Notes: Windows 10 behaviour (Ctrl+N opens the current folder, unverified on 25H2). Finder opens its start location; that is the `startLocation` choice. "Open new window in new process" is not applicable (TAB-057).

**TAB-032 · Open in new window** — `P0` · `full` · owner: ExplorerCommands(OpenCommands)
- Behaviour:
  - "Open in New Window" follows "Open in New Tab" in folder, volume, network host and navigation-pane context menus and in the File menu; `⌥⌘↩` invokes it for the selection; `⌥⌘`-double-click on a folder does the same.
  - `⌥⌘`-double-click inverts the Browse-folders choice (TAB-033): with "own window" or "own tab" it opens the folder in the same window.
  - Several selected folders open one window each, in selection order, cascaded by 20 pt, after the `files.confirmOpeningMoreThan` confirmation when there are more than 15.
  - The new window is placed per TAB-053 and becomes key.
- Mac implementation: `file.openInNewWindow` ("Open in New Window" / „In neuem Fenster öffnen“, `⌥⌘↩` · `⌥⌘`-double-click; Windows Ctrl+Enter, Ctrl+double-click); `OpenIntent.newWindow`.
- Notes: Research proposed `⌘↩`; Appendix A §7 row 35 moves it to `⌥⌘↩` because `⌘↩` is Open in New Tab.

**TAB-033 · Browse folders: same window, own window or own tab** — `P1` · `full` · owner: ExplorerModel(OpenIntentResolver)
- Behaviour:
  - `general.browseFolders`: "Open each folder in the same window" (default) · "Open each folder in its own window" · "Open each folder in its own tab" (Mac addition).
  - The choice applies to opening a folder from the item list (double-click, single-click in single-click mode, `↩`, `⌘↓`, File ▸ Open). With "own window" the folder opens in a new window at that folder and the original window stays unchanged; with "own tab" it opens in a new tab per TAB-003.
  - Navigation-pane clicks, breadcrumb clicks, the address bar, Back/Forward/Up and Go-menu commands always navigate the current tab.
  - `⌥⌘`-double-click inverts the choice (TAB-032).
- Mac implementation: `OpenIntent.default` resolves from `general.browseFolders`; Settings › General › Browse folders.
- Notes: Windows offers the first two; Finder has "Open folders in tabs instead of new windows". VIEW-091 is the same Folder Options row from the view side.

**TAB-034 · External folder links open in a new tab** — `P0` · `full` · owner: ExplorerModel(OpenRequestRouter) with App(AppleEventHandler)
- Behaviour: a folder opened from outside MacExplorer (Terminal `open`, Spotlight, the Dock, other apps through LaunchServices, the `macexplorer://open` URL scheme, the Services menu, the Dock menu) is routed as follows:
  1. With `general.reuseTabShowingFolder` on (default), a tab that already shows that folder (same identity) is activated, and its window is brought to the front (un-minimized if needed).
  2. Otherwise, with `general.openExternalFoldersInNewTab` on (default, Windows 24H2), a new tab opens in the frontmost MacExplorer window **on the active Space**, inserted per `general.tabs.newTabPosition`, and becomes active; the window comes to the front.
  3. Otherwise, or when no window is on the active Space, a new window opens on the active Space.
  - Several folders in one request open as tabs in the same target window, in request order.
  - Files in an open-documents event are revealed (parent folder opened and files selected, MAC-G062); a reopen event (`rapp`) without a folder opens a new window at the start location.
- Mac implementation: `application(_:open:)` and the `kAEOpenDocuments` handler in `AppleEventHandler`, the URL-scheme handler and `ServicesProvider` all call `OpenRequestRouter.route(_:)`; the frontmost window is `NSApp.orderedWindows.first { $0 is ExplorerWindow && $0.isOnActiveSpace && !$0.isSpare }`.
- Notes: A prerequisite for replacing Finder (DEV-191, DEV-192). Whether Windows activates an existing tab is unverified; reuse is Finder-like and can be switched off.

**TAB-031 · Global "open file manager" shortcut (Win+E)** — `P1` · `partial` · owner: App(GlobalHotKeyController)
- Behaviour:
  - A system-wide shortcut, default `⌥⌘E` (D-05), activates MacExplorer and, per `general.globalShortcut.opens`, opens a new window at the start location (default, Windows: Win+E always opens a new window), a new tab in the frontmost window on the active Space, or brings the frontmost window forward. Without any window, every choice opens a new window. It works while MacExplorer is hidden or has no windows.
  - Configured in Settings › General › Global shortcuts ("Open MacExplorer from anywhere:" / „MacExplorer von überall öffnen:“) with a key recorder; clearing it switches the shortcut off. Onboarding offers it.
  - The recorder validates every chord as specified in MENUS-G18, which owns the rules and the message: a chord owned by another app shows "Taken by another app" / „Von einer anderen App belegt“ and is not stored.
  - Uninstalling (`help.uninstall` and `scripts/uninstall.sh`) also resets the global shortcut: the hot key is unregistered and the stored `general.globalShortcut.openWindow` value is removed (D-70).
- Mac implementation: Carbon `RegisterEventHotKey` by physical key code (`kVK_ANSI_E`), which needs no Accessibility or Input Monitoring permission; re-registered when `general.globalShortcut.openWindow` changes; `eventHotKeyExistsErr` → the MENUS-G18 conflict message; handler `NSApp.activate()` and `app.globalNewWindow` ("New MacExplorer Window (Global Shortcut)"; not in the menu bar, Appendix A §4). Uses the spare window (VIEWS-G221). Registration details (exclusive registration, stored key code and modifiers, unregistering on quit): MENUS-G18.
- Notes: `partial` as in MENUS-G18: Windows' Win+E works without Explorer running; on the Mac the app must run (the onboarding offers *Open at login*, D-09). Priority raised from P2 to P1 because D-05 turns it on by default and §7 lists it as a Finder-replacement mechanism. `⌃⌥` chords are avoided (VoiceOver). DEV-197 and NAV-122 describe the same shortcut; MENUS-G18 specifies its registration and chord validation.

**TAB-075 · Becoming the system's folder handler** — → specified in Devices and Finder integration: DEV-192 (with DEV-191, DEV-193, MAC-G062 and plan §7; the routing of the arriving requests is TAB-034).

#### 6.2.5 Windows

**TAB-045 · Close window** — `P0` · `full` · owner: ExplorerCommands(WindowCommands)
- Behaviour:
  - `⇧⌘W`, the red traffic light and File ▸ Close Window close the window with all its tabs. No confirmation by default (Windows).
  - With `general.tabs.confirmClosingMultipleTabs` on (default off) and more than one tab, a sheet asks "Close this window with %lld tabs?" / „Dieses Fenster mit %lld Tabs schließen?“ [Close Window] [Cancel] / [Fenster schließen] [Abbrechen]; ↩ confirms, `⎋` cancels.
  - The window is recorded on the reopen stack (TAB-080). File operations started from the window keep running in the File Operations window.
  - After the last window: TAB-005, TAB-059.
- Mac implementation: `window.closeWindow` ("Close Window" / „Fenster schließen“, `⇧⌘W`; Windows Alt+F4) calls `performClose(_:)`; `windowShouldClose(_:)` presents the optional sheet; the session is saved (TAB-070).
- Notes: The File menu pair Close Tab `⌘W` / Close Window `⇧⌘W` follows Safari and Chrome.

**TAB-046 · Close all windows** — `P2` · `full` · owner: ExplorerCommands(WindowCommands)
- Behaviour: Holding ⌥ in the File menu turns Close Tab into Close All Windows (`⌥⌘W`); the Dock menu offers the same command (TAB-051, D-56). It closes every MacExplorer browser window without confirmation (the prewarmed spare is not affected). Each window is recorded on the reopen stack in back-to-front order, so `⇧⌘T` reopens the frontmost one first. The app keeps running (TAB-059).
- Mac implementation: `window.closeAll` ("Close All Windows" / „Alle Fenster schließen“, `⌥⌘W`, Option alternate of `tab.close`: `isAlternate = true`, same key character; also an item of the Dock menu, Appendix A §4).
- Notes: Windows offers "Close all windows" in the taskbar menu; the Dock menu is its Mac counterpart (D-56).

**TAB-047 · Multiple independent windows** — `P0` · `full` · owner: App(WindowFactory)
- Behaviour: Any number of windows, each with its own tabs, pane widths, size and position. `` ⌘` `` cycles the app's windows (system), Mission Control and App Exposé show them, the Window menu lists them by title. The Window menu follows Appendix A §4: Minimize, Zoom, the system tiling items, Move Window to Main Display, Gather Windows (TABS-G9), the tab navigation and tab management items, focus cycling, File Operations, Bring All to Front, then the window list.
- Mac implementation: one `ExplorerWindowController` with its own `WindowModel` per window; `NSApp.windowsMenu` = the Window menu, so AppKit maintains the window list; `isExcludedFromWindowsMenu = false` for browser windows and `true` for the spare (VIEWS-G221); `window.bringAllToFront` ("Bring All to Front" / „Alle nach vorne bringen“).
- Notes: Windows lists windows, not tabs, in Alt+Tab and the taskbar; so does macOS.

**TAB-048 · Window title** — `P0` · `full` · owner: ExplorerModel(WindowTitleProvider) with ExplorerChromeUI(ExplorerWindowController)
- Behaviour: The (hidden) window title is the active tab's title (TAB-019, full path with TAB-049, disambiguated by TABS-G18). It feeds the Window menu, the Dock's window list, Mission Control, `` ⌘` `` order and the accessibility title, and it updates on every tab switch, navigation and rename. No app-name suffix is appended.
- Mac implementation: `window.title` is set although `titleVisibility = .hidden`; `window.representedURL` = the active tab's folder URL (nil for virtual locations); no `subtitle` (never visible with a hidden title, B.6).
- Notes: Windows appends " - File Explorer" and shows "… and N more tabs" in thumbnails; Mac convention omits the app name.

**TABS-G18 · Disambiguated window titles** — `P2` · `full` · owner: ExplorerModel(WindowTitleProvider)
- Behaviour: With `general.tabs.showParentFolderForSameNames` on, the TABS-G17 algorithm runs across the active-tab titles of all MacExplorer windows, and colliding window titles read "src — ProjectA" (plain text). Recomputed when any window's active tab changes and when windows open or close. `representedURL` stays the tab's folder.
- Mac implementation: `WindowTitleProvider` observes every `WindowModel` and calls `TabTitleDisambiguator` with window scope.
- Notes: Mac extension; the setting off gives Windows' plain titles.

**TAB-049 · Display the full path in the title bar and tabs** — `P2` · `full` · owner: ExplorerModel(TabTitleProvider)
- Behaviour: `view.fullPathInTitle` (default off, Windows) shows the POSIX path of folder locations in tab titles and window titles; virtual locations keep their names. `navigation.abbreviateHome` (default off) shortens the home folder to `~` in these titles and in tab tooltips. Tabs truncate at the head so the last component stays visible. Disambiguation (TABS-G17, TABS-G18) is off in this mode.
- Mac implementation: Settings › View › Advanced settings ("Display the full path in the title bar and tabs" / „Vollständigen Pfad in der Titelleiste und in Tabs anzeigen“); every open tab and window updates at once.
- Notes: Windows 11 also has this toggle under Settings ▸ System ▸ For developers. VIEW-105 and NAV-110 describe the same option.

**TAB-050 · Taskbar, thumbnails, Alt+Tab → Dock and Mission Control** — `P2` · `partial` · owner: App(AppDelegate)
- Behaviour: MacExplorer adds no custom window-switching UI. The Dock icon groups all windows; the Dock's window list, Mission Control and App Exposé show live window previews by title; `` ⌘` `` and `⌘⇥` switch windows and apps. The Windows gestures "middle-click or ⇧-click the taskbar icon" (new window) map to the Dock menu's New Window (TAB-051) and to clicking the Dock icon when no window is open (TAB-059).
- Mac implementation: system behaviour; correct titles come from TAB-048.
- Notes: Per-window taskbar thumbnails with close buttons and Win+1…9 do not exist on macOS (hence `partial`); ⌥-click on the Dock icon hides other apps and is not used.

**TAB-051 · Jump list → Dock menu** — `P2` · `partial` · owner: App(DockMenuBuilder)
- Behaviour: Right-clicking the Dock icon shows (Appendix A §4 Dock menu): Pinned Folders ▸ (Quick access pins, at most 12), Frequent Folders ▸ (at most 10, hidden while `privacy.showFrequentFolders` is off), a separator, New Window, New Tab, a separator, Gather Windows (TABS-G9) and Close All Windows (TAB-046, D-56); macOS appends the window list, Options, Show All Windows, Hide and Quit. Choosing a folder opens it through the external-open routing (TAB-034). New Tab opens in the frontmost window on the active Space, or in a new window. Gather Windows and Close All Windows are disabled while no browser window exists.
- Mac implementation: `applicationDockMenu(_:)` builds the menu from `go.pinnedFolders`, `go.frequentFolders`, `file.newWindow`, `tab.new`, `window.gatherWindows`, `window.closeAll`; rebuilt on every request, so it is always current.
- Notes: Pins cannot be pinned or unpinned inside a Dock menu (no per-item context menu) and the Dock owns the Options section; pins are managed in Quick access. Hence `partial`.

**TAB-054 · Minimize, maximize, snap** — `P2` · `partial` · owner: ExplorerChromeUI(ExplorerWindowController)
- Behaviour: The traffic lights minimize, zoom and close. Window ▸ Minimize (`⌘M`), Minimize All (`⌥⌘M`, Option alternate), Zoom, and the system-added Fill, Center, Move & Resize and Full Screen Tile items work as in every Mac app; the green button's hover menu offers tiling. Zoom fills the screen's visible frame (Windows maximize semantics) and toggles back to the previous frame.
- Mac implementation: `window.minimize` („Im Dock ablegen“), `window.minimizeAll` („Alle im Dock ablegen“), `window.zoom` („Zoomen“); `windowWillUseStandardFrame(_:defaultFrame:)` returns the screen's `visibleFrame`; the system tiling items appear because `NSApp.windowsMenu` is set.
- Notes: Snap layouts (Win+Z), Win+arrow snapping and title-bar shake are Windows-only; macOS tiling (fn-⌃F, fn-⌃C, fn-⌃ arrows) is the equivalent. Hence `partial`.

**TAB-055 · Full screen** — `P1` · `full` · owner: ExplorerChromeUI(FullScreenChromeController)
- Behaviour:
  - View ▸ Enter Full Screen (`⌃⌘F`, fn-F) puts the window into its own full-screen Space; the title changes to Exit Full Screen.
  - With `general.windows.alwaysShowToolbarInFullScreen` on (default) the tab strip, navigation bar and command bar stay visible; the strip loses the traffic-light inset. With it off, rows 1–3 hide and slide in when the pointer reaches the top edge, together with the menu bar (Windows 10 F11 behaviour).
  - Tabs keep working; tearing out a tab creates a normal window (TAB-017).
- Mac implementation: `collectionBehavior` contains `.fullScreenPrimary` (and `.primary`, TABS-G8); `window.fullScreen` maps to `toggleFullScreen(_:)`; `window(_:willUseFullScreenPresentationOptions:)` returns `[.fullScreen, .autoHideToolbar, .autoHideMenuBar]`; with the setting off, a top-edge tracking area shows and hides the chrome (animated unless Reduce Motion).
- Notes: F11 is not bound: it is the macOS Show Desktop key (reserved list, Appendix A §1.3). Deviation: Windows F11 hides the header; MacExplorer keeps it by default because the address bar must stay visible (§1.1).

**TAB-056 · Compact view** — → specified in Views: VIEW-012 (setting `view.compactView`, command `view.compact`, with VIEW-102).

**TAB-057 · Launch folder windows in a separate process** — `P2` · `n/a` · owner: App
- Behaviour: Not offered; no setting and no "Open new window in new process" command exist.
- Mac implementation: none. Stability comes from isolation of risky work instead: Quick Look previews and thumbnails run out of process, archive and `ditto`/`bsdtar` work runs in child processes, and the main actor never blocks on I/O.
- Notes: Reason: a macOS app has no per-window process model, and a hang cannot take down the Dock or the desktop, which belong to the Dock and Finder. Closest Mac alternative: none needed; documented in `docs/FEATURES.md` and Appendix B §B.6 (VIEW-111).

**TAB-058 · Windows 10 ribbon File menu (window items)** — `P2` · `full` · owner: App(MainMenuBuilder)
- Behaviour: The window items of the Windows 10 File tab live in the Mac File menu (Appendix A §4): New Window `⌘N`, New Tab `⌘T`, Open in New Tab `⌘↩`, Open in New Window `⌥⌘↩`, Close Tab `⌘W` with the Option alternate Close All Windows `⌥⌘W`, Close Window `⇧⌘W`. "Frequent places" becomes Go ▸ Frequent Folders and Go ▸ Recent Folders; "Change folder and search options" is MacExplorer ▸ Settings… (`⌘,`) and Tools ▸ Folder Options…; Help is the Help menu.
- Mac implementation: `MainMenuBuilder` from `MenuLayout`.
- Notes: "Open new window in new process" is not applicable (TAB-057). Research's "File ▸ Open Recent" is replaced by the Go-menu lists of the catalog.

**TAB-059 · Behaviour with no windows open** — `P0` · `full` · owner: App(AppDelegate)
- Behaviour:
  - With `general.keepRunningWithoutWindows` on (default) the app stays running in the Dock after the last window closes.
  - Clicking the Dock icon with no visible window (a reopen event): if minimized MacExplorer windows exist, the most recently used one is un-minimized; otherwise a new window opens at the start location (TAB-035). Before that every window is checked against the reachable-window invariant (TABS-G2).
  - `⌘Q` quits (unlike Explorer); the session is saved first (TAB-070).
- Mac implementation: `applicationShouldTerminateAfterLastWindowClosed` returns `!general.keepRunningWithoutWindows`; `applicationShouldHandleReopen(_:hasVisibleWindows:)` implements the rule and returns `false` after handling it; `app.quit` („MacExplorer beenden“).
- Notes: Standard Mac behaviour; Windows keeps explorer.exe running as the shell.

#### 6.2.6 Window placement across displays

**TAB-053 · Window size and position memory** — `P1` · `full` · owner: App(WindowPlacementCoordinator) with ExplorerCore(WindowPlacer)
- Behaviour:
  - A new window opens on the screen of the key window (else the screen under the pointer) with the size and position last used for new windows on that display in the current display arrangement (TABS-G3).
  - If that frame coincides with an existing window's frame, the new window is cascaded 20 pt down and right from the key window.
  - First run (no record): about 1100 × 700 pt, centered on the target screen's visible frame.
  - A window last used zoomed opens zoomed (TABS-G7).
  - Every placement satisfies the reachable-window invariant (TABS-G2).
  - The record is updated when the user moves or resizes a window and when a window closes (debounced 500 ms).
- Mac implementation: no `setFrameAutosaveName` (names must be unique per window); records in `session.json` `newWindowPlacement[signature][displayUUID]` (B.3.2); `cascadeTopLeft(from:)`; frames go through `WindowPlacer.place(record:screens:minSize:context:)`; updates from `windowDidMove`, `windowDidEndLiveResize`, `windowWillClose`.
- Notes: Windows remembers the last closed or moved window's placement per user; the per-display memory is a Windows 11 multi-monitor feature (TABS-G3). `constrainFrameRect(_:to:)` alone is not sufficient (TABS-G2).

**TABS-G1 · Display-independent storage of window frames** — `P0` · `full` · owner: ExplorerCore(PlacementRecord)
- Behaviour:
  - Window frames are stored relative to the display they were on, never as raw global coordinates, so a change of the primary display (clamshell mode, new arrangement) cannot push restored windows off-screen.
  - The frame is anchored at the top-left corner of the display's visible frame (which excludes the menu bar, notch and Dock), so the tab strip and traffic lights stay reachable.
  - Corrupt stored values (NaN, ∞, negative, 0 × 0, sizes ≥ 100 000 pt) are dropped on decode and the default placement is used.
- Mac implementation: `struct PlacementRecord: Codable, Sendable` with `displayUUID`, `displayName`, `topLeftOffset: CGPoint` (from the top-left of `visibleFrame`), `size`, `visibleFrameSizeAtSave`, `backingScale`, `isZoomed`, `userFrameBeforeZoom`, `isFullScreen`, `frameBeforeFullScreen`, `isMiniaturized`. Origin on apply: `origin.y = visibleFrame.maxY − offset.y − size.height`. Display identity: `NSScreen.CGDirectDisplayID` (macOS 26) or `deviceDescription["NSScreenNumber"]`, converted with `CGDisplayCreateUUIDFromDisplayID` and stored as a UUID string; the `CGDirectDisplayID` itself is never persisted (it changes across restarts). `NSScreen.localizedName` is kept as a secondary key.
- Notes: Mac equivalent of Win32 `WINDOWPLACEMENT` workspace coordinates.

**TABS-G2 · Off-screen rescue and clamping (reachable-window invariant)** — `P0` · `full` · owner: ExplorerCore(WindowPlacer)
- Behaviour: MacExplorer never creates, restores or keeps a window the user cannot see or grab.
  1. Target screen: the screen with the recorded UUID; else a screen with the same name and pixel size; else, for a new window, the key window's screen or the screen under the pointer; for a session restore, the primary screen.
  2. Size: on a different display the size is kept but shrunk to the target visible frame, never below `minSize`; if `minSize` exceeds the screen, the whole visible frame is used.
  3. Position: the top-left offset is applied; on a different display it is scaled proportionally to the new visible frame.
  4. Invariant: (a) the title-bar band (top 38 pt with traffic lights and tab strip) lies vertically inside one screen's visible frame, never under the menu bar, the notch (`safeAreaInsets.top`) or below the Dock; (b) at least `min(width, max(160 pt, width / 3))` of that band is horizontally on that screen; (c) width and height are finite, at least `minSize`, and pixel-aligned.
  - When the record matches the current display arrangement exactly (TABS-G3) and satisfies the invariant, the saved frame is kept (a window deliberately parked half off-screen stays there); in every other case the window is fitted fully inside the target visible frame.
  - The frame is applied before the window is shown (no flash on the wrong display).
  - Re-checked after session restore, after every display reconfiguration (TABS-G4), after wake, after de-miniaturizing and on Dock-icon reopen (TAB-059).
- Mac implementation: pure `WindowPlacer.place(record:screens:minSize:context:) -> Placement` and `WindowPlacer.clamp(_:screens:)` over `Sendable` `ScreenSnapshot`s (`uuid`, `name`, `frame`, `visibleFrame`, `safeAreaInsets`, `auxiliaryTopLeftArea`/`TopRightArea`, `backingScale`, `isPrimary`); windows created with `NSWindow(contentRect:styleMask:backing:defer:screen:)`, `setFrame(_:display: false)`, then `makeKeyAndOrderFront(_:)`; the `NSWindow` subclass overrides `constrainFrameRect(_:to:)` to call `WindowPlacer.clamp` (AppKit's version only fixes the top edge); frames aligned with `backingAlignedRect(_:options: .alignAllEdgesNearest)`. Debug launch argument `-MXTestScreens <json>` injects a `ScreenProvider` for tests.
- Notes: Windows' `SetWindowPlacement` makes fully off-screen placements visible; which monitor it picks is unverified. This invariant is the acceptance proof for TAB-053 and TAB-070.

**TABS-G3 · Per-display-configuration frame memory** — `P1` · `full` · owner: ExplorerStores(SessionStore) with ExplorerCore(ConfigSignature)
- Behaviour:
  - With `general.windows.rememberPositionsPerDisplayArrangement` on (default, Windows 11 "Remember window locations based on monitor connection"), every window remembers one frame per display arrangement, and new windows remember one frame per display per arrangement.
  - Example: undocking restores the laptop frame instead of a squashed copy of the 5K frame; re-docking restores the 5K frame.
  - Lookup order: exact arrangement; same set of displays at another resolution (scaled); any record for the target display; the TABS-G2 fallback.
  - Only user moves and resizes are recorded: moves made by MacExplorer or by the window server during a reconfiguration are ignored (plus a 2 s quiet period after each reconfiguration).
  - Setting off: one frame per window, as without multi-display memory.
- Mac implementation: `ConfigSignature` = SHA-256 (CryptoKit, hex) of the sorted (display UUID, frame size in points, origin relative to the primary screen, backing scale) of `NSScreen.screens`; stores `window[windowID][signature]` and `newWindowPlacement[signature][displayUUID]` inside `session.json` (the research's separate `Placement.json` is folded in, B.3.2); updates debounced 500 ms with an `isApplyingPlacement` flag; LRU caps of 16 signatures per window and 32 for new-window memory; a window's records are deleted when it closes and is referenced neither by the session nor by the reopen stack.
- Notes: Windows default "on" is unverified.

**TABS-G4 · Live display reconfiguration** — `P1` · `full` · owner: App(WindowPlacementCoordinator) with ExplorerSystem(DisplayMonitor)
- Behaviour: When displays connect, disconnect, change resolution or scaling, change arrangement, switch main display, mirror, or change the Dock or menu bar:
  1. The pre-change placement of every window is captured under the old arrangement.
  2. The window server migrates windows first; afterwards only windows that violate the invariant (TABS-G2) are fixed.
  3. If the new arrangement has stored records (TABS-G3), they are applied (animated only for visible windows and without Reduce Motion).
  4. Windows that left a removed display are marked displaced for TABS-G5 (and minimized per TABS-G6).
  5. A resolution drop shrinks windows that no longer fit; the earlier frame stays in TABS-G3 memory.
  6. Zoomed windows are re-zoomed to the new visible frame (TABS-G7).
  - Bursts of events (docking takes 1–2 s) are handled once, 500 ms after the last event. A tab tear-out in progress ends at the last valid position; the tab-width freeze (TAB-007) resets. No alert is shown.
- Mac implementation: `NSApplication.didChangeScreenParametersNotification`, `CGDisplayRegisterReconfigurationCallback` (begin flag → snapshot; add/remove/set-mode/moved/set-main/mirror/desktop-shape flags; removed with `CGDisplayRemoveReconfigurationCallback`), `NSWindow.didChangeScreenNotification`, `NSWorkspace.didWakeNotification` and app activation (Dock and menu-bar changes may not post the screen-parameters notification, verify); `DisplayMonitor` publishes stable `[ScreenSnapshot]` values.
- Notes: macOS's own migration algorithm is unverified on macOS 26.

**TABS-G5 · Move windows back when a display is reconnected** — `P2` · `full` · owner: App(WindowPlacementCoordinator)
- Behaviour: With `general.windows.moveBackOnReconnect` on (default), when a display a window was displaced from reappears, the window returns to its record for the restored arrangement (or its pre-removal record) — but only if the user has not moved or resized it since (its frame still equals the system-placed frame within 2 pt). Windows the user moved stay and lose the displaced flag; windows the window server already moved back are left alone. Minimized displaced windows are de-minimized and moved back (TABS-G6).
- Mac implementation: `displacedFrom` (display UUID), `recordBeforeRemoval` and `systemPlacedFrame` per window (B.3.2 `displacedFrom`).
- Notes: Windows behaviour of "Remember window locations based on monitor connection".

**TABS-G6 · Minimize windows when a display is disconnected** — `P2` · `full` · owner: App(WindowPlacementCoordinator)
- Behaviour: With `general.windows.minimizeOnDisconnect` on (default **off**), windows displaced from a removed display are first placed validly on a remaining screen (TABS-G2) and then minimized; with TABS-G5 on they are de-minimized and moved back when the display returns.
- Mac implementation: `setFrame` with the validated frame, then `miniaturize(nil)`; `deminiaturize(nil)` on reconnect.
- Notes: Deliberate deviation from the Windows default (on, unverified): macOS moves windows to the remaining display and Mac users do not expect them to vanish into the Dock.

**TABS-G7 · Zoomed, full-screen and minimized windows across display changes** — `P1` · `full` · owner: App(WindowPlacementCoordinator)
- Behaviour:
  - Zoomed: the pre-zoom frame is saved; on restore or a display change the window gets its user frame (TABS-G2) and is then zoomed on that screen, so it fills the *current* visible frame. A zoomed frame from a 5K display is never applied literally to a laptop display.
  - Full screen: the normal frame is captured when entering full screen. On restore the window is placed on its saved display (or the primary screen if it is gone) and enters full screen after it is shown. Leaving full screen always lands on a frame that satisfies TABS-G2 on the current display.
  - Minimized: the validated frame is set before minimizing and checked again when the window is de-minimized, because its display may be gone.
- Mac implementation: `windowWillEnterFullScreen` / `windowDidExitFullScreen` / `windowDidDeminiaturize` hooks; `toggleFullScreen(nil)` after `makeKeyAndOrderFront(_:)`; `zoom(nil)` after placement.
- Notes: Whether macOS moves a full-screen Space to the remaining display or ends full screen on disconnect is system behaviour (verify on macOS 26 and record in the test notes). Mirrors Win32 `showCmd` + `rcNormalPosition`.

**TABS-G8 · Spaces and Stage Manager** — `P2` · `partial` · owner: App(WindowRestoration)
- Behaviour:
  - Restored windows return to their Spaces (including full-screen Spaces) where the system supports it; otherwise they open on the current Space.
  - Windows are primary windows for Stage Manager and full screen; new windows join the active stage (system behaviour).
  - Folders opened from outside go to a window on the active Space (TAB-034); if none is there, a new window opens on the active Space, never jumping to another Space.
  - With "Displays have separate Spaces" off, a window may straddle displays: the horizontal part of the invariant (TABS-G2 b) uses the union of the visible frames, while the title band (a) must still sit on one display.
- Mac implementation: hybrid restoration. Windows are `isRestorable = true` with `restorationClass = ExplorerWindowRestoration`; `encodeRestorableState(with:)` stores only the window UUID; `restoreWindow(withIdentifier:state:completionHandler:)` builds the window and fills its tabs from `session.json`, which stays the single source of truth; after `applicationDidFinishLaunching` only the windows AppKit did not restore come from `session.json`; when `general.reopenWindows` forbids a restore, the handler completes with `nil` and `NSUserCancelledError` (verify that this suppresses the window cleanly; otherwise fall back to `isRestorable = false`). `collectionBehavior = [.primary, .fullScreenPrimary]`; `NSScreen.screensHaveSeparateSpaces`.
- Notes: macOS has no public API to read or set a window's Space or stage, hence `partial`. Windows' logon restore does not restore virtual-desktop assignments (unverified).

**TABS-G9 · Window rescue commands** — `P2` · `full` · owner: ExplorerCommands(WindowCommands)
- Behaviour: Window ▸ Move Window to Main Display moves the key window onto the main display (the one with the menu bar), fitted per TABS-G2, cascaded 20 pt when its frame coincides with another window. The system Window-menu items (Move & Resize, Fill, Center, move to another display) remain available. A user who cannot see any window is rescued automatically: clicking the Dock icon runs the TABS-G2 check on every window before activating them (TAB-059).
- Mac implementation: `window.moveToMainDisplay` ("Move Window to Main Display" / „Fenster auf Hauptbildschirm bewegen“, no default key, bindable; Windows Win+Shift+←/→).
- Notes: The research's "Gather Windows" (all windows, also in the Dock menu) has no catalog command (Open issues).

#### 6.2.7 Session, login and recovery

**TAB-070 · Restore previous windows and tabs** — `P1` · `full` · owner: ExplorerStores(SessionStore) with App(SessionRestorer)
- Behaviour:
  - `general.reopenWindows` ("Reopen windows and tabs:" / „Fenster und Tabs wieder öffnen:“): When logging in (Windows "Restore previous folder windows at logon") · Whenever MacExplorer opens (default) · Never. Holding ⇧ at launch skips the restore once.
  - Restored per window: tabs in order, the active tab, placement (TABS-G1 to TABS-G7), zoomed, minimized and full-screen state, pane widths. Per tab: location, selection, focused item, scroll anchor, column filters, search, navigation-pane expansion and, with `general.restoreTabHistory` on (default), the Back/Forward history (only the current entry when off). Windows restore in z-order.
  - A folder that no longer exists falls back to its nearest existing ancestor; a tab whose location cannot be resolved at all is dropped; a window left without tabs is dropped. If nothing is restored, one window opens at the start location (except on a login launch, TAB-071).
  - Network and unmounted volumes are never mounted at launch: such a tab shows its cached title with the state "Not connected" / „Nicht verbunden“ and a [Connect] / [Verbinden] button, and mounts (with the system authentication UI) only when the user activates it.
  - An unknown `session.json` version means no restore; an unreadable file is moved to `Backups/` and ignored. The prewarmed spare window is never saved.
- Mac implementation: `SessionStore` (actor) writes `~/Library/Application Support/MacExplorer/session.json` atomically, debounced 1 s after any window or tab change and synchronously in `applicationWillTerminate`, on `NSWorkspace.willPowerOffNotification` and on `NSWorkspace.sessionDidResignActiveNotification`. Schema (B.3.2, B.3.3): `Session { version; cleanExit; windows: [WindowState { id; placements; tabs: [TabState]; selectedTabID; pane widths; zOrder; displacedFrom }]; newWindowPlacement; closedItems }`, `TabState { location (bookmark + POSIX path, or virtual ID); history; selection; focusedItem; scrollAnchor; columnFilters; search; navigationPaneExpansion; cachedTitle; cachedIcon }`. Bookmarks from `URL.bookmarkData(options: [])`, resolved with `[.withoutUI, .withoutMounting]`; mounting through NetFS on activation. AppKit restoration is used only for Space placement (TABS-G8). `applicationSupportsSecureRestorableState` returns `true`.
- Notes: Deliberate deviation: the Windows default is off; "Whenever MacExplorer opens" is the Finder behaviour a Finder replacement is expected to have (Appendix B). Restoring history goes beyond Windows (not restored there, unverified). VIEW-112 and NAV-124 describe the same option.

**TAB-071 · Login launch and the macOS restore settings** — `P1` · `full` · owner: App(LaunchContext, LoginItemController)
- Behaviour:
  - `general.openAtLogin` ("Open MacExplorer at login" / „MacExplorer bei der Anmeldung öffnen“, default off, D-09; offered by the onboarding) registers MacExplorer as a login item, visible in System Settings ▸ General ▸ Login Items. The Settings row shows the live state; when macOS requires approval it shows [Open Login Items Settings…] / [Anmeldeobjekte-Einstellungen öffnen …].
  - A login launch (login item, or the system's "Reopen windows when logging back in") restores the session in the "When logging in" and "Whenever MacExplorer opens" modes; otherwise it opens no window and the app waits in the Dock (B.6: a login launch opens only restored windows).
  - In "When logging in" mode, a normal launch opens one window at the start location.
- Mac implementation: `SMAppService.mainApp.register()` / `unregister()` and `.status`; login launch detected through the launch Apple Event (`NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem`; verify that `SMAppService` launches carry it) or an AppKit restoration pass at login (TABS-G8).
- Notes: The Windows coupling ("Automatically save my restartable apps" also turning on folder restore) has no macOS counterpart; the macOS equivalents are the log-out dialog's "Reopen windows when logging back in" and "Close windows when quitting an application" (`NSQuitAlwaysKeepsWindows`), which MacExplorer's own setting supersedes. DEV-196 describes launch at login from the integration side.

**TAB-072 · Crash and restart recovery** — `P2` · `full` · owner: App(SessionRestorer)
- Behaviour:
  - Because `session.json` is written continuously, a session survives a crash, a force quit or a power loss.
  - After an unclean exit, when the session was not restored automatically (mode Never, or When logging in on a normal launch) and `general.offerReopenAfterCrash` is on (default), the first window shows the non-modal banner "MacExplorer quit unexpectedly. Do you want to reopen the windows from last time?" / „MacExplorer wurde unerwartet beendet. Möchtest du die Fenster vom letzten Mal wieder öffnen?“ with [Reopen Windows] [Ignore] / [Fenster wieder öffnen] [Ignorieren].
  - Crash-loop guard: after two consecutive unclean exits the automatic restore is skipped and the banner is offered instead.
- Mac implementation: `cleanExit` is set to false at launch and to true in `applicationWillTerminate`; a counter of consecutive unclean exits lives in `session.json`.
- Notes: Mac extension (Safari-like); Windows usually loses open folder windows when explorer.exe restarts.

**TABS-G14 · Lazy session restore** — `P1` · `full` · owner: App(SessionRestorer) with ExplorerModel(TabActivityController)
- Behaviour:
  - All restored windows appear at once with all their tabs, showing the titles and icons cached in `session.json`.
  - Only foreground tabs (the active tab of each visible restored window) enumerate. All other tabs start cold (TABS-G10) and enumerate on activation.
  - Background validation resolves bookmarks at utility priority, at most 4 at a time per local volume, never for network or unmounted volumes (those keep their "Not connected" state until activated). No `stat` or `open` on a network path runs on the main actor. Thumbnails, folder sizes, Git status and polling start only for foreground tabs.
  - Target: 20 windows × 20 tabs restore with the first frame in under 1 s, and CPU returns to idle within 5 s.
- Mac implementation: `TabState.cachedTitle`, `cachedIcon` (B.3.3); validation on a `TaskGroup` with a per-volume limit of 4.
- Notes: A relaunch never spins up disks that only background tabs point to (VIEWS-G260).

#### 6.2.8 Resource policy for many tabs and windows

**TABS-G10 · Tab activity tiers and visibility detection** — `P0` · `full` · owner: ExplorerModel(TabActivityController)
- Behaviour: Every tab is in exactly one tier:
  - **Foreground**: the active tab of a visible window (occlusion state visible, not minimized, app not hidden, displays awake, session active).
  - **Warm**: a background tab whose view is still cached (VIEWS-G283: the active tab of every window plus the 7 most recently used background tabs app-wide), and the active tab of an occluded or minimized window.
  - **Cold**: every other tab; only the `TabModel` remains (location and bookmark, history, selection IDs, scroll anchor, cached title and icon).
  - Demotion happens 2 s after a window becomes invisible (no churn from Mission Control, quick app switches or brief overlaps); promotion is immediate. Identity tracking (TAB-022) stays on for every tab of a visible window regardless of tier.
- Mac implementation: signals `NSWindow.didChangeOcclusionStateNotification`, `NSApplication.didChangeOcclusionStateNotification`, `windowDidMiniaturize` / `windowDidDeminiaturize`, `NSApplication.didHideNotification` / `didUnhideNotification`, `NSWorkspace.screensDidSleepNotification` / `screensDidWakeNotification`, `NSWorkspace.sessionDidResignActiveNotification` / `sessionDidBecomeActiveNotification`, and tab selection. Tier changes are published to the services of TABS-G11 to TABS-G13.
- Notes: Windows documents no per-tab throttling. The cache sizes follow VIEWS-G283 rather than the research's "8 per window, 24 app-wide" (Open issues).

**TABS-G11 · Watcher and file-descriptor budget** — `P0` · `full` · owner: ExplorerFileSystem(DirectoryWatchHub)
- Behaviour / Mac implementation:
  1. At launch (`applicationWillFinishLaunching`) the soft `RLIMIT_NOFILE` is raised from launchd's default of 256 to `min(OPEN_MAX (10240), rlim_max)`; a failure is logged.
  2. `DirectoryWatchHub` (actor) is the only owner of watchers. It deduplicates by folder identity (volume UUID + `fileResourceIdentifierKey`, canonical path fallback) with reference counts: 50 tabs on one folder cost one watcher.
  3. Identity watchers (kqueue `.rename/.delete/.revoke`, TAB-022, NAV-152) cover every tab of a visible window plus the navigation-pane tree, within a budget of 1 024 descriptors app-wide. Beyond it, the least recently activated tabs fall back to FSEvents root tracking (`kFSEventStreamCreateFlagWatchRoot`) and bookmark re-resolution on activation. Tabs of windows occluded for 60 s release their identity watchers and re-validate when visible again.
  4. Content watching: one FSEvents stream per volume (`FSEventStreamCreateRelativeToDevice`, flags `FileEvents | WatchRoot | UseCFTypes`, `FSEventStreamSetDispatchQueue`) covering the folders of foreground and warm tabs; when the folder set changes, the stream is recreated after a 250 ms debounce with `sinceWhen` = the last event ID (no gap); events route to tabs by parent path through a dictionary.
  5. Network volumes (`volumeIsLocalKey == false`): content kqueue watchers only for foreground tabs, at most 16 app-wide; other network tabs are polled (TABS-G12) or caught up on activation (TABS-G13). No watcher is ever opened on a network path from the main actor.
  6. Before an unmount (`NSWorkspace.willUnmountNotification`, DEV-014) every watcher and stream on the volume is dropped, so the eject is never blocked.
  7. Diagnostics (debug and support builds): the open descriptor count (`proc_pidinfo(getpid(), PROC_PIDLISTFDS, …)`), kqueue watchers, FSEvents streams and paths, and tabs per tier; debug builds assert when the budget is exceeded. Shown in the Diagnostics output of `help.collectDiagnostics` and `debug.dumpModelState`.
- Notes: Windows documents no limit. Budget: 500 tabs on 500 folders must stay within baseline + 1 024 descriptors without `EMFILE`.

**TABS-G12 · Background suspension of work** — `P1` · `full` · owner: ExplorerModel(TabActivityController)
- Behaviour: Work per tier:

  | Work | Foreground | Warm | Cold |
  |---|---|---|---|
  | Content diffing (VIEW-204) | live, 0.1 s latency, animated | changes recorded only (TABS-G13) | none |
  | Network polling (VIEW-204, DEV-060) | every 5 s, only while the window is key (VIEWS-G260); one immediate poll on activation | off | off |
  | Thumbnails (VIEW-157, VIEW-158) | visible items and prefetch | in-flight requests cancelled, cache kept | memory cache may be evicted |
  | Folder sizes (VIEW-029, VIEW-171, PANE-077) | running | paused at the next batch boundary, state kept | cancelled, partial result kept |
  | Spotlight searches (SRCH-028) | live updates | updates disabled | stopped after 10 minutes cold, re-run on activation |
  | Crawler searches | user-initiated priority | continue at utility priority, results buffered | same as warm |
  | Git status (DEV-127) | on | off | off |
  | iCloud / File Provider status queries | live | updates disabled | stopped |
  | Navigation-pane watchers (per window) | live while the window is visible | paused while occluded | — |

  - Never throttled: file operations (copy, move, delete, archive, empty Trash); they belong to the operation queue and hold `ProcessInfo.beginActivity(options: .userInitiated, reason:)` only while running.
  - Every periodic job uses a `DispatchSourceTimer` with at least 10 % leeway (or `Timer.tolerance`); no timer runs for warm or cold tabs, so a fully occluded MacExplorer can enter App Nap.
  - The preview pane keeps playing audio or video the user started; animated image previews pause while the window is occluded.
- Mac implementation: `QLThumbnailGenerator.shared.cancel(_:)`, `NSMetadataQuery.disableUpdates()` / `enableUpdates()` / `stop()`; services subscribe to tier changes.
- Notes: The 10-minute Spotlight timeout is a product decision. Windows keeps background tabs live.

**TABS-G13 · Catch-up refresh when a tab becomes visible** — `P0` · `full` · owner: ExplorerModel(FolderContents) with ExplorerFileSystem(DirectoryWatchHub)
- Behaviour: When a tab is promoted to foreground:
  1. It shows immediately: a warm tab paints its cached snapshot within 16 ms; a cold tab re-enumerates and shows the "Working on it…" overlay (VIEW-202) only after 300 ms.
  2. Its identity is validated: if the folder was renamed, moved or deleted meanwhile, NAV-152 applies (new path or nearest ancestor, banner).
  3. Changes are applied: a warm tab re-stats only the names FSEvents reported (at most 2 000 per tab). A full background re-enumeration diff runs instead when that cap overflowed, an event carried `MustScanSubDirs`, `UserDropped` or `KernelDropped`, the volume keeps no FSEvents history (network, read-only, some removable file systems), or the tab is cold.
  4. Network folders are polled immediately, then follow TABS-G12.
  5. Selection (by file resource identifier), focused item and scroll anchor are preserved; vanished items leave the selection. Catch-up diffs apply without insert/remove animations and without VoiceOver announcements.
  6. Thumbnails, paused folder-size jobs and Spotlight updates resume.
  - Targets: local folders up to 10 000 items consistent within 250 ms of activation; 100 000 items within 2 s (the stale snapshot stays visible meanwhile); network folders within one poll round trip. `⌘R` / F5 still force a full refresh (VIEW-203).
- Mac implementation: per-tab pending change set in `FolderContents`; a stopped FSEvents stream resumes from its last event ID and replayed events end with `kFSEventStreamEventFlagHistoryDone`.
- Notes: Windows keeps views live instead; the visible result is the same.

**TABS-G15 · Memory pressure, thermal state and Low Power Mode** — `P1` · `full` · owner: ExplorerModel(ResourcePolicy)
- Behaviour:
  - Memory pressure is handled by VIEWS-G284; its tab effects: at warning, all warm tabs except the 2 most recently used become cold and the thumbnail memory cache is trimmed; at critical, only foreground tabs keep their snapshots.
  - Thermal state serious or critical: folder-size jobs and thumbnail prefetch pause; visible thumbnails still load at a concurrency of 1 (VIEWS-G284).
  - Low Power Mode: network folders are polled every 15 s instead of 5 s and prefetch is off.
  - Every change reverts when the condition clears; transitions are logged in the `resources` logger category.
- Mac implementation: `DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical])`, `ProcessInfo.thermalStateDidChangeNotification`, `ProcessInfo.processInfo.isLowPowerModeEnabled` with `NSProcessInfoPowerStateDidChange`.
- Notes: No Windows equivalent. The handler is an internal method that unit tests call directly.

**TABS-G16 · Performance and energy budgets for many tabs** — `P1` · `full` · owner: App(performance tests) with ExplorerModel
- Behaviour: Measurable budgets (no tab limit, like Windows):
  - 200 tabs in one window: a warm tab switches in under 16 ms; a cold local tab paints its first frame in under 150 ms; the strip scrolls at the display refresh rate.
  - A cold tab uses less than 50 KB of memory.
  - Idle with 100 tabs (2 of them on SMB) and every window occluded: no timer fires within 60 s.
  - The descriptor budget of TABS-G11 holds.
- Mac implementation: XCTest `measure(metrics: [XCTClockMetric(), XCTCPUMetric(), XCTMemoryMetric()])` with `os_signpost` intervals (VIEWS-G285); timer firings counted through an injected clock; manual profiling with Instruments (Time Profiler, File Activity, Energy Log), Activity Monitor's Energy Impact and `powermetrics`.
- Notes: Complements the global budgets of §4.9.

#### 6.2.9 Open issues

1. **Middle-click focus.** Appendix A §3.5 describes middle-click on a folder as "background tab, Windows" and on navigation-pane nodes as "new background tab". Research (TAB-003, TAB-028: Windows gives new tabs focus, Microsoft Q&A 2024) and Appendix B (`general.tabs.openInBackground`, default off) say new tabs take focus. This specification follows Appendix B; the wording in Appendix A §3.5 should be corrected.
2. **Missing title variants in Appendix A.** `tab.reopenClosed` needs "Reopen Closed Window" / „Geschlossenes Fenster wieder öffnen“ when the top stack entry is a window (TAB-080). Research also proposed that `tab.close` read "Close Window" when only one tab is open; this specification keeps "Close Tab" (both items then close the window). Confirm both.
3. **Rescue and Dock-menu commands.** TABS-G9 proposed "Gather Windows" / „Fenster sammeln“ (all windows onto the pointer's screen, also in the Dock menu) and TAB-046 proposed "Close All Windows" in the Dock menu. Appendix A has only `window.moveToMainDisplay` (one window) and a Dock menu without either. This specification follows the catalog and relies on the automatic TABS-G2 check on Dock reopen; adding `window.gatherWindows` to the Window and Dock menus is recommended (the Apple German wording needs checking).
4. **Tab drag to other apps vs manual tear-out.** TAB-017's manual tracking loop (needed for merge detection) cannot also be an `NSDraggingSession` for TAB-082. This specification starts a folder-reference drag only after a 0.5 s press on the tab icon (proxy-icon convention); confirm this interaction.
5. **Resource numbers that differ between research files.** View cache: TABS-G10 (8 per window, 24 app-wide) vs VIEWS-G283 (active tab of each window + 7 background tabs app-wide); network polling: TABS-G12 (every 15 s in visible non-key windows) vs VIEWS-G260 (only in the key window); thermal thumbnail concurrency: TABS-G15 (2) vs VIEWS-G284 (1). This specification adopts the Views-area values in each case so that one number exists.
6. **AppKit restoration hybrid (TABS-G8).** TAB-070 proposed `isRestorable = false`; TABS-G8 proposes AppKit restoration for Space placement with `session.json` as the source of truth. This specification adopts the hybrid with a fallback to `isRestorable = false` if refusing a restore through the completion handler does not suppress the window cleanly on macOS 26. Product decision to confirm.
7. **Hidden tab bar layout.** With `general.tabs.alwaysShowTabBar` off and one tab, this specification moves the navigation bar into the title-bar row; §5.2 does not define that state yet.
8. **Unverified Windows facts kept as specified:** `⌘9` = ninth tab, `⌘N` opening the current folder, the tab context-menu order, the hover delay before a tab springs open, direct drops on tab headers, Windows' behaviour when the shown folder is deleted, the chrome hidden by F11, whether an external open activates an existing tab, the focus after "Open in new tab" with several folders, and the defaults of the Windows multi-display options (TABS-G3, TABS-G6).
9. **Dash styles in one title.** A disambiguated search tab combines the search area's en dash ("query – Search Results in src") with the em-dash suffix of TABS-G17 ("… — ProjectA"). Acceptable, but the localization review should confirm it.
