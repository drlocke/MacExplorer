# Research gaps: Views area (VIEWS-G)

This file closes the six gaps that the completeness critic found in `views.md` (VIEW-GAP-1 … VIEW-GAP-6). It adds only features that are missing there. IDs use the prefix `VIEWS-G` and continue after the last `views.md` number (VIEW-212), so they start at VIEWS-G220. The gaps are:
- the new Windows Folder Options setting "Enable window preloading for faster launch times", plus a launch-time budget;
- Finder-style inline folder expansion in Details;
- full parity with Finder's View Options panel (⌘J), mapped onto the Windows folder-template model;
- never waking sleeping disks or idle network shares;
- a per-item metadata cost budget for network and slow volumes;
- a memory budget with instrumentation and XCTest baselines.

The Windows facts are verified against the Windows Insider blog, Windows Latest, Microsoft Learn and Samba documentation. The Finder facts come from Apple's keyboard-shortcut page and from Finder's own resources on the macOS 27 research machine: View Options strings in English and German, `InfoDisplayOptions.plist`, and the `com.apple.finder` StandardViewSettings values. The API costs come from benchmarks run on the same machine (the reference Mac, Apple silicon, macOS 27.0, internal APFS SSD; the scripts are in `scratchpad/bench/`). Items marked "(verify)" could not be confirmed in this session.

Conventions are as in `views.md`: ⌘ Command, ⌥ Option, ⌃ Control, ⇧ Shift. Cross-references use the prefixes of the other research files (VIEW, NAV, TAB, DEV, CMD, PANE, OPS).

---

## Summary index

| ID | Feature | Gap | Feasibility | Priority |
|---|---|---|---|---|
| VIEWS-G220 | Folder Options > View: "Enable window preloading for faster launch times" | 1 | full | P1 |
| VIEWS-G221 | Prewarmed hidden window and warm caches | 1 | full | P1 |
| VIEWS-G222 | Launch and window-open time budget with measurement | 1 | full | P0 |
| VIEWS-G230 | Disclosure triangles in Details (scope decision, NSOutlineView model) | 2 | full | P1 |
| VIEWS-G231 | Expand / collapse with keyboard and mouse | 2 | full | P1 |
| VIEWS-G232 | Recursive expansion with limits | 2 | full | P2 |
| VIEWS-G233 | Lazy child enumeration, placeholders, live updates | 2 | full | P1 |
| VIEWS-G234 | Sorting, grouping, filtering and type-select per level | 2 | full | P1 |
| VIEWS-G235 | Selection across levels and operation normalisation | 2 | full | P1 |
| VIEWS-G236 | Drag and drop onto expanded children, spring-loaded expansion | 2 | full | P1 |
| VIEWS-G237 | Expansion state memory | 2 | full | P2 |
| VIEWS-G240 | View Options panel (⌘J) shell | 3 | full | P1 |
| VIEWS-G241 | Text size per layout family (+ accessibility multiplier) | 3 | full | P1 |
| VIEWS-G242 | Show item info | 3 | full | P2 |
| VIEWS-G243 | Show icon preview (per folder) vs "Always show icons" (global) | 3 | full | P2 |
| VIEWS-G244 | Label position (Bottom / Right) | 3 | full | P2 |
| VIEWS-G245 | Grid spacing | 3 | full | P2 |
| VIEWS-G246 | Icon-view background (Default / Color / Picture) | 3 | full | P2 |
| VIEWS-G247 | Use relative dates | 3 | full | P2 |
| VIEWS-G248 | Always open in this view (pinned folder view) | 3 | full | P2 |
| VIEWS-G249 | Use as Defaults / Restore to Defaults / Apply to sub-folders | 3 | full | P1 |
| VIEWS-G250 | Show Library Folder | 3 | full | P2 |
| VIEWS-G251 | Details icon size (small / large) | 3 | full | P2 |
| VIEWS-G252 | Calculate all sizes (panel mapping) | 3 | full | P2 |
| VIEWS-G253 | Scope matrix: Finder View Options vs the Windows folder-template model | 3 | full | P1 |
| VIEWS-G260 | No-wake-up I/O policy (launch, timers, wake) | 4 | full | P0 |
| VIEWS-G261 | Volume capacity cache and refresh triggers | 4 | full | P1 |
| VIEWS-G262 | Lazy tree expansion on sleeping, slow or network volumes | 4 | full | P1 |
| VIEWS-G263 | "Waking disk…" / slow-volume state instead of blocking | 4 | full | P1 |
| VIEWS-G264 | Automount and unreachable-server safety | 4 | full | P0 |
| VIEWS-G265 | I/O audit test ("zero wake-ups") | 4 | full | P1 |
| VIEWS-G270 | Volume performance classes | 5 | full | P1 |
| VIEWS-G271 | Metadata tiers and loading policy | 5 | full | P0 |
| VIEWS-G272 | Visible-rows-only loading, prefetch window and cancellation | 5 | full | P0 |
| VIEWS-G273 | Defaults on network and slow volumes | 5 | full | P1 |
| VIEWS-G274 | Dataless (cloud) files are never materialised by view code | 5 | full | P0 |
| VIEWS-G275 | `FileSystemAccess` layer and latency-injected tests | 5 | full | P1 |
| VIEWS-G280 | Item model memory layout and per-item budget | 6 | full | P0 |
| VIEWS-G281 | Model caps across tabs (20 tabs × 100k items), shared directory models | 6 | full | P0 |
| VIEWS-G282 | Thumbnail and icon caches with byte limits | 6 | full | P0 |
| VIEWS-G283 | Release of off-screen tab views | 6 | full | P1 |
| VIEWS-G284 | Memory-pressure handling | 6 | full | P1 |
| VIEWS-G285 | os_signpost instrumentation and performance HUD | 6 | full | P1 |
| VIEWS-G286 | XCTest performance baselines and CI budget checks | 6 | full | P0 |

---

### 1. Window preloading and launch performance (VIEW-GAP-1)

#### VIEWS-G220 — Folder Options > View: "Enable window preloading for faster launch times"
- **Windows:** Introduced in Insider Preview Build 26220.7271 (Dev and Beta channels, 21 November 2025). Microsoft framed it as an exploration "to help improve File Explorer launch performance" by preloading Explorer in the background, saying it "shouldn't be visible to you, outside of File Explorer hopefully launching faster when you need to use it." It is a check box in **Folder Options > View > Advanced settings**, labelled exactly **"Enable window preloading for faster launch times"**. It is **checked by default**, and unchecking it turns preloading off. Microsoft asked for feedback under the Feedback Hub performance categories.
  - Measurements by Windows Latest (Nov 2025): RAM 32.4 MB without preloading vs 67.4 MB with it (about +35 MB). No visible gain on an idle PC, a clear gain under load (16 Edge tabs). Windows 10 still opened faster.
  - Rollout status is uncertain; the sources conflict. A May 2026 article says preloading shipped. A June 2026 article says it is "still coming" and that other launch fixes shipped instead: KB5095093 / build 26200.8737 optimised Home, the address bar, disk-image mounting and renaming.
  - The setting's position in the Advanced settings list is undocumented (verify). If the list is alphabetical, it sits after "Display the full path in the title bar". A May 2026 walkthrough of the 25H2 list does not include it, so the setting may still be rollout-gated.
  - The German Windows label is unknown (verify). Proposal: "Vorabladen von Fenstern für schnellere Startzeiten aktivieren".
- **Shortcut:** none
- **Mac:**
  - A check box with the same label in Settings > View (the Folder Options View tab, VIEW-097), in the Windows position of the Advanced settings list. Stored as `@AppStorage("preloadWindow")`, default **on**.
  - On the Mac it means: while the app is resident (DEV-196, `applicationShouldTerminateAfterLastWindowClosed` → false), keep one spare, fully built browser window hidden (VIEWS-G221).
  - Turning it off closes the spare, releases its controllers and trims the prewarmed caches to the idle budget (VIEWS-G282). It does not quit the app. Residency stays controlled by DEV-196's "Open MacExplorer at login" and "Keep running when all windows are closed".
  - When residency is off, the check box is disabled with the note "Requires “Keep running when all windows are closed”."
- **Design:** Put a one-line help text under the check box: "Keeps a window ready in the background so new windows open instantly. Uses about 40 MB of memory." (The number comes from the VIEWS-G222 memory test, not a guess.) Settings changes apply immediately, as in VIEW-097.
- **Feasibility:** full
- **Priority:** P1

#### VIEWS-G221 — Prewarmed hidden window and warm caches
- **Windows:** The preloaded Explorer instance stays invisible until the user opens Explorer (Win+E, taskbar, Start).
- **Shortcut:** Triggers that consume the spare: ⌘N, a Dock click with no windows (`applicationShouldHandleReopen(_:hasVisibleWindows:)`), the global hotkey (DEV-197, proposed ⌃⌥⌘E), the `macexplorer://open` URL scheme, App Intents, and Services "Open/Reveal" requests.
- **Mac:**
  1. **When:** create the spare after launch has settled (first window shown and 2 s idle) or, when launched hidden at login, 5 s after `applicationDidFinishLaunching`. Build it on the main actor in slices (`await Task.yield()` between steps) so no run-loop turn exceeds 16 ms.
  2. **What:** a `BrowserWindowController` with:
     - its toolbar and `NSSplitViewController` (sidebar, content, inspector);
     - the Details view (`NSOutlineView`, VIEWS-G230);
     - the start location (VIEW-090, Home or the configured folder) already enumerated and laid out (`window.layoutIfNeeded()`; `contentView.displayIfNeeded()` renders into the backing store without ordering in).

     Window settings: never `orderFront`; `isReleasedWhenClosed = false`, `isRestorable = false`, `isExcludedFromWindowsMenu = true`. Do not use an on-screen window with `alphaValue = 0`, because Mission Control and screen capture can reveal it.
  3. **Warm shared caches:**
     - type icons for the ~50 most common UTTypes at 16/32/64 pt (VIEW-150);
     - the SF Symbols used by the toolbar and sidebar;
     - the sidebar model, with volumes from the capacity cache only (VIEWS-G261) and never touching sleeping disks (VIEWS-G260);
     - String Catalog tables and system fonts;
     - class loading of what the first second needs.

     QuickLookUI, PDFKit, AVFoundation, Vision and FoundationModels stay unloaded until first use.
  4. **On a trigger:**
     - set the frame (cascade via `cascadeTopLeft(from:)` or the saved frame, TAB-053);
     - navigate if the requested location differs (the start page is ready; other locations stream in, VIEW-202);
     - `makeKeyAndOrderFront(nil)`, then `isRestorable = true`;
     - schedule the next spare after 2 s of idle time at `.utility` priority. Never disable system sleep for it.
  5. **Freshness:** the spare's start-location model is a normal subscriber of the directory watcher (VIEW-204), so it never shows stale content. After `NSWorkspace.didWakeNotification`, defer rebuilding it for 10 s (VIEWS-G260).
  6. **Invisibility to other code:** everything that iterates `NSApp.windows` skips the spare through an `isSpare` flag on its controller. That covers the Window menu, "Close All" (⌥⌘W), the Dock menu's window list, AppleScript/App Intents `windows`, state restoration, and the "last window closed" and "Close Tab vs Close Window" logic (TAB-005).
  7. **Memory pressure:** on `.warning`, destroy the spare and do not recreate it until `.normal` (VIEWS-G284).
  8. **App Nap:** a resident app with no visible windows gets napped. That is fine because the spare costs no CPU, but the trigger handlers must not depend on timers.
- **Design:** The window appears with content already drawn and the standard window-open animation (`animationBehavior = .documentWindow`). Nothing distinguishes it from a normal new window.
- **Feasibility:** full
- **Priority:** P1

#### VIEWS-G222 — Launch and window-open time budget with measurement
- **Windows:** Microsoft publishes no targets. Its 2026 statements (Tali Roth, head of product for Windows Shell) describe an "AND" strategy: preloading plus launch-sequence optimisation, removal of unnecessary work and animations, fewer disk reads and hang fixes.
- **Shortcut:** n/a
- **Mac:** Budgets apply to Release builds. The reference machine is the slowest supported Apple silicon (M1, 8 GB, macOS 26). CI keeps per-machine baselines (VIEWS-G286).

  | Scenario | Measured from → to | Budget |
  |---|---|---|
  | Cold launch | process start (`kinfo_proc.kp_proc.p_starttime` via `sysctl([CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()])`) → first frame of the first window with the start page drawn | ≤ 1,000 ms after `sudo purge`; ≤ 400 ms warm |
  | New window, spare present (⌘N, Dock, hotkey) | trigger `NSEvent.timestamp` (or the Carbon hotkey event time) → first frame committed | ≤ 150 ms (target 100 ms) |
  | New window, no spare (preloading off, app resident) | same | ≤ 300 ms |
  | New tab (⌘T), or reactivating a released background tab (VIEWS-G283) | same | ≤ 100 ms |
  | Open a local folder with 10,000 items (Details, sort by Name) | navigation request → first rows drawn / final order | ≤ 150 ms first rows; ≤ 300 ms final (no reordering after that) |
  | Open a local folder with 100,000 items | same | ≤ 1,000 ms final (VIEW-205) |
  | Main-thread stall during any scenario above | — | none > 100 ms |
  | Extra footprint of the spare window | footprint with spare − without | ≤ 40 MB (Windows preload: about +35 MB) |

  Reference measurements on the research machine (the reference Mac, Apple silicon, macOS 27, APFS SSD, 100,000 empty files with names of 8–28 characters):
  - `getattrlistbulk` with a 256 KB buffer: **90 ms** and 47 syscalls for all 100k entries.
  - `FileManager.contentsOfDirectory(at:includingPropertiesForKeys:)` with 8 keys: **433 ms**.
  - Natural sort with `localizedStandardCompare`: **28 ms** (10k names) and **351 ms** (100k names), single-threaded. With precomputed folded keys the 100k case drops to 67 ms (fold) + 18 ms (sort).
  - Conclusion: the 10k and 100k budgets need bulk enumeration, precomputed sort keys and streamed batches (VIEW-202). The Foundation convenience APIs alone miss the 100k budget on slower machines.

  **Measurement:**
  - `OSSignposter` intervals (VIEWS-G285): `Launch`, `WindowOpen` (metadata: spare hit/miss), `TabOpen`, `Navigate` (first rows / complete).
  - First-frame detection: after the content view's first `viewDidAppear`, end the interval in the completion block of the next `CATransaction` commit.
  - Tests: `XCTApplicationLaunchMetric(waitUntilResponsive: true)` for launch. `XCTOSSignpostMetric(subsystem:category:name:)` in UI tests that drive ⌘N and navigation to a generated 10k fixture. `XCTHitchMetric(application:)` (macOS 26+, present in Xcode 26.6's XCTest) for scrolling it.
  - Debug builds log a `Logger.fault` when a budget is exceeded, so regressions surface during development.

  **Launch hygiene that makes the budget reachable:**
  - no synchronous file-system access on the main actor at launch, except our own preferences;
  - restore window frames first; background tabs stay unloaded until activated (VIEWS-G283);
  - load the Settings scene, QuickLookUI, PDFKit, AVFoundation, Vision and FoundationModels on first use;
  - no Keychain, network or `SMAppService.status` queries before the first frame;
  - no work in static initialisers;
  - the view-state store (VIEW-070) opens lazily on a background executor, with template defaults as the fallback for the first frame.
- **Design:** —
- **Feasibility:** full
- **Priority:** P0 (a "production ready" Finder replacement needs regressions to fail CI)

---

### 2. Inline folder expansion in Details (VIEW-GAP-2)

**Scope decision:** in scope, **P1**, as a Mac adaptation of the Windows Details layout. Windows Details is flat (no inline expansion), while Finder's List view has disclosure triangles that Mac users rely on daily. The triangles are purely additive:
- double-click and Return still navigate into the folder (Windows behaviour);
- Backspace and ⌘[ still go back;
- turning the setting off gives exactly the Windows Details view.

Default **on**. The option lives in Settings > View and in the View Options panel (VIEWS-G240). It extends VIEW-211, which listed only Column view as a Finder extra; Column view stays P2 there.

#### VIEWS-G230 — Disclosure triangles in Details (scope, model and rendering)
- **Windows:** Not available. Details is a flat list. The only tree is the navigation pane, and grouped views have collapsible group headers (VIEW-052).
- **Shortcut:** see VIEWS-G231.
- **Mac:**
  - **Change to VIEW-007:** build Details on **`NSOutlineView` from day one**, not `NSTableView`. With expansion off, all items are root-level leaves and the view behaves exactly like a table.
  - **Outline configuration:**
    - `outlineTableColumn` = Name column;
    - `indentationPerLevel = 16` (Finder-like; verify the exact Finder value);
    - `indentationMarkerFollowsCell = true`;
    - `autoresizesOutlineColumn = false`, so the column width stays stable while expanding;
    - `autosaveExpandedItems = false`, because we persist expansion ourselves (VIEWS-G237).
  - **Model:** a tree of nodes that reuses the same `DirectoryModel` type as navigation. Each expanded folder owns a child `DirectoryModel` with its own enumeration, watcher and sort projection (VIEWS-G233, VIEWS-G234).
  - **`isItemExpandable`:**
    - true for directories that are not packages (`isPackageKey`; on network volumes the extension-based check, VIEWS-G271);
    - false for aliases and symlinks (Finder does not expand them, and following links risks cycles);
    - true for unreadable folders, which expand to one inline "You don’t have permission to see its contents." row.
  - **Groups (VIEW-051):** with grouping on, group headers are root items (`outlineView(_:isGroupItem:)` → true) with the members as children. Folders inside groups keep their triangles (verify Finder's behaviour with Group By on). Collapsing a group becomes a native outline collapse, which replaces custom collapse logic for VIEW-052.
  - **Diffing:** `NSOutlineView` has no diffable data source. Write a tree differ keyed by stable item IDs (VIEW-193). Per changed parent it emits `insertItems(at:inParent:withAnimation:)`, `removeItems(at:inParent:withAnimation:)` and `moveItem(at:inParent:to:inParent:)` inside `beginUpdates()`/`endUpdates()`. Above 500 changes in one parent, fall back to `reloadItem(_:reloadChildren: true)`.
  - **Where triangles appear:** real folders on any volume, the Trash, and archives browsed as folders (if DEV implements that). Search results, This Mac, Network, Home and Gallery stay flat.
- **Design:**
  - Standard macOS 26 disclosure chevrons, left of the icon, with indented child rows.
  - Order with item check boxes (VIEW-191): chevron, check box, icon, name.
  - Setting label: "Show disclosure triangles in Details view" (de proposal "Aufklapppfeile in der Detailansicht anzeigen").
- **Feasibility:** full
- **Priority:** P1

#### VIEWS-G231 — Expand / collapse with keyboard and mouse
- **Windows:** n/a in Details. In the navigation pane, → expands or moves to the first child, ← collapses or moves to the parent, and Num +, Num − and Num * expand, collapse and expand all (CMD-359, CMD-360).
- **Shortcut:**
  - Finder (Apple documentation): Right Arrow "Open the selected folder. This works only when in list view." Left Arrow "Close the selected folder." Option-click a disclosure triangle "Open all folders within the selected folder."
  - Finder is also reported to accept ⌘→ / ⌘← and ⌥⌘→ (undocumented; verify).
  - **Proposed MacExplorer keys:**
    - **→** expands all selected folders; **←** collapses them. On a child row, ← moves the selection to the parent (native `NSOutlineView`).
    - **⌥→ / ⌥←** expand or collapse recursively; **⌥-click** on a triangle expands recursively.
    - **Num + / Num − / Num \*** (keypad only) behave as in the navigation pane.
    - **⌘→ / ⌘← are not used for expansion.** CMD-302 and CMD-305 already map them to Forward/Back (Windows Alt+→/←). The conflict is resolved in favour of history navigation and documented in the shortcut reference.
    - ⌥↑ / ⌥↓ stay the focus-only move of VIEW-186. ⌥← / ⌥→ are free in Details because Windows' Ctrl+←/→ only scrolls horizontally there.
    - Return / ⌘↓ / double-click on an expanded folder navigate into it; they do not toggle it.
    - Clicking the triangle does not change the selection (Finder).
- **Mac:**
  - `NSOutlineView` handles →, ←, ⌥→ and ⌥← for the focused row natively. Override `keyDown(with:)` so they apply to every selected row, expanding top-down with `expandItem(_:expandChildren:)`.
  - Detect the keypad with `event.modifierFlags.contains(.numericPad)`.
  - Menu items under View: "Expand Folder", "Collapse Folder", "Expand All Subfolders", "Collapse All Folders". They get **no** plain-arrow key equivalents, so the menu cannot steal arrow keys from text fields; the keys are handled in the view.
- **Design:** Finder parity. VoiceOver gets the disclosure triangle, row level and expanded state from `NSOutlineView` automatically.
- **Feasibility:** full
- **Priority:** P1

#### VIEWS-G232 — Recursive expansion with limits
- **Windows:** n/a. In the navigation pane, Num * expands the whole subtree without a limit, which can freeze Explorer on huge trees.
- **Shortcut:** ⌥→, ⌥-click on a triangle; ⌥← collapses recursively.
- **Mac:**
  - Breadth-first, cancellable task (Esc or ⌘. cancels, and navigating away cancels). Each level enumerates lazily (VIEWS-G233).
  - Stop after 10,000 newly visible rows or depth 16, whichever comes first. The status bar then shows "Expanded 10,000 items. Press ⌥→ again to continue." (localised).
  - Skip packages, symlinks and aliases. Do not cross into other volumes: a child whose `volumeIdentifierKey` differs from the parent's is a mount point.
  - On network volumes, stop at depth 2 unless the user repeats ⌥→.
  - ⌥← collapses all descendants and forgets their expansion state.
- **Design:** Progress shows in the address bar (VIEW-202).
- **Feasibility:** full
- **Priority:** P2

#### VIEWS-G233 — Lazy child enumeration, placeholders, live updates
- **Windows:** n/a
- **Shortcut:** n/a
- **Mac:**
  - **Enumeration:** expanding starts a background enumeration of that folder with the same bulk enumerator as navigation (VIEWS-G271), streaming batches into the node.
  - **Placeholder:** after 150 ms without results, show one placeholder child row "Loading…" with a small spinner.
  - **Empty folder:** the node shows no rows and stays expanded (Finder behaviour; verify whether Finder shows an "empty" hint).
  - **Errors:** one inline row, either "You don’t have permission to see its contents." or "This folder isn’t available."
  - **Local change tracking:** the root folder's FSEvents stream (VIEW-204) is recursive by nature. Route events to the expanded node that owns the event path's parent directory, and drop events for subtrees that are collapsed or not loaded.
  - **Network change tracking:** remote changes produce no FSEvents, so use one `DispatchSource.makeFileSystemObjectSource` (vnode) watcher per expanded folder. Cap it at 64 watchers per window and close the ones for collapsed folders first; beyond the cap, refresh on window focus and ⌘R.
  - **Collapse:** the child model stays for 30 s, so re-expanding is instant, and is then released along with its watcher (VIEWS-G281).
  - **Budget:** expanding a local folder with 1,000 items shows its first rows within 50 ms (performance test, VIEWS-G286).
- **Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEWS-G234 — Sorting, grouping, filtering and type-select per level
- **Windows:** n/a
- **Shortcut:** n/a
- **Mac:**
  - **Sort** (VIEW-040…046): applies independently within each parent, with the same key, direction and folders-first rule at every level (Finder parity). A re-sort re-sorts every loaded level; each child model keeps its own index-permutation projection (VIEWS-G281).
  - **Group by** (VIEW-050): applies to the root level only. Children appear under their parent row inside the parent's group.
  - **Column-header filters** (VIEW-060): apply at every loaded level. A parent row stays visible whenever it has visible children, drawn in `secondaryLabelColor` if it does not match itself, so matches keep their context.
  - **Type-select** (VIEW-187): searches the visible rows in display order across levels.
  - **Select All** (VIEW-188): selects all visible rows at all levels (Finder).
  - **Status bar** (VIEW-087): "N items" counts the root folder's own items (Windows semantics). The selection count and size cover all selected rows after normalisation (VIEWS-G235).
- **Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEWS-G235 — Selection across levels and operation normalisation
- **Windows:** n/a. A Windows selection always belongs to one folder.
- **Shortcut:** as VIEW-181…183 (⌘-click, ⇧-click range in display order across levels, marquee across levels).
- **Mac:**
  - The selection is a `Set<ItemID>` across levels.
  - **Normalisation:** before every operation (⌘C, ⌘X, delete, drag, Compress, batch rename, Properties, Copy as Path), drop any item whose ancestor is also selected, because the ancestor already includes it. Copying a folder together with one of its own files therefore does not duplicate the file. Dialogs show the normalised count.
  - **Paste (⌘V):** goes into the tab's root folder (Windows semantics), not into a selected subfolder. The context menu of a folder row adds "Paste into Folder" (OPS).
  - **New Folder:** ⇧⌘N creates it in the root folder. The context menu of an expanded folder row creates it inside that folder. (Finder's rule here: verify.)
  - Cut ghosting (VIEW-141) applies to the item and all its visible descendants.
  - Rename (F2) works at any level.
  - The Details pane shows "N items selected" across folders; its combined size counts the normalised set.
- **Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEWS-G236 — Drag and drop onto expanded children, spring-loaded expansion
- **Windows:** n/a
- **Shortcut:** DnD modifiers as in the DnD area (⌥ copy, ⌥⌘ alias, ⌘ move).
- **Mac:**
  - **Drop on a folder row at any level:** drop into that folder (`setDropItem(folder, dropChildIndex: NSOutlineViewDropOnItemIndex)`).
  - **Drop on a file row:** retarget to its parent folder and highlight the parent row plus its block of children (Finder look). For a root-level file, the target is the tab's folder (whole-view highlight).
  - **Spring-loading:** hovering a collapsed folder row during a drag expands it in place after the spring-loading delay (the DnD area owns that setting). `NSOutlineView` already auto-expands on hover, so align its timing. Auto-expanded rows collapse again when the drag leaves them or ends elsewhere (verify Finder).
  - **Drag sources:** items from several expanded levels form one drag with distinct source parents; the copy engine handles multiple source folders.
  - Autoscroll near the edges (VIEW-183).
- **Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEWS-G237 — Expansion state memory
- **Windows:** n/a
- **Shortcut:** n/a
- **Mac:**
  - **Per tab:** the expanded set belongs to the navigation entry, so Back and Forward restore it together with the selection and scroll anchor (VIEW-193).
  - **Per folder:** stored in the view-state store (VIEW-070) as up to 200 `(fileID, relative path)` pairs.
  - **Lazy restore:** re-expand only folders that still exist. On network volumes, restore level 1 only, so opening a folder does not trigger a burst of round trips.
  - Expansion is content state, not part of the view preset: "Apply to Folders", "Use as Defaults" and "Reset Folders" do not copy it (VIEWS-G253).
  - Setting "Remember expanded folders" (default on). Whether Finder remembers expansion per window or per folder: verify.
- **Design:** —
- **Feasibility:** full
- **Priority:** P2

---

### 3. View Options panel parity (VIEW-GAP-3)

The exact Finder labels below were read from the macOS 27 Finder bundle (`Base.lproj/ViewOptionsWindow.nib` for English, `de.lproj/ViewOptionsWindow.strings` for German):

| English (Finder) | German (Finder) |
|---|---|
| Always open in … | Immer öffnen in … |
| Group By: | Gruppieren nach: |
| Sort By: | Sortiert nach: |
| Icon size: | Symbolgröße: |
| Grid spacing: | Gitterabstand: |
| Text size: | Textgröße: |
| Label position: | Bezeichnung steht: |
| Bottom / Right | Unten / Rechts |
| Show item info | Objektinfo einblenden |
| Show icon preview | Symbolvorschau einblenden |
| Background: | Hintergrund: |
| Default / Color / Picture | Standard / Farbe / Bild |
| Drag image here | Bild hierherbewegen |
| Use relative dates | Relatives Datum verwenden |
| Calculate all sizes | Alle Größen berechnen |
| Show Columns: | Spaltenanzeige: |
| Show Library Folder | Ordner „Library“ anzeigen |
| Show icons | Symbole einblenden |
| Show preview column | Vorschau einblenden |
| Resize columns to fit filenames | Spaltengröße an Dateinamen anpassen |
| Thumbnail size: | (accessibility labels only: Kleine/Mittlere/Große Miniaturgröße) |
| Show filename | Dateinamen anzeigen |
| Use as Defaults | Als Standard verwenden |
| Restore to Defaults | Standard wiederherstellen |
| Apply to sub-folders | Auf Unterordner anwenden |

Finder defaults observed in `com.apple.finder StandardViewSettings` on the research machine match the long-standing defaults. They may include earlier user changes (verify on a clean account).

| View | Observed defaults |
|---|---|
| Icon view | `iconSize 64`, `textSize 12`, `gridSpacing 54`, `labelOnBottom 1`, `showItemInfo 0`, `showIconPreview 1`, `backgroundType 0`, `arrangeBy none` |
| List view | `iconSize 16`, `textSize 13`, `useRelativeDates 1`, `calculateAllSizes 0`, `showIconPreview 1`, `sortColumn name`, columns Name 300, Date Modified 181, Size 97, Kind 115 (others hidden) |
| Column view | `FontSize 13`, `ColumnWidth 245`, `ShowPreview 1`, `ShowIconThumbnails 1` |
| Gallery view | `iconSize 48` |

#### VIEWS-G240 — View Options panel (⌘J) shell
- **Windows:** No single panel. The same settings are spread over the command-bar View, Sort and Group menus, the column-header context menu (VIEW-021), the Customize tab (VIEW-073) and Folder Options (VIEW-097).
- **Shortcut:** Win none · Mac **⌘J** (Finder "Show View Options"; already listed as "View Options… ⌘J" in the CMD menus inventory). No system conflict.
- **Mac:**
  - **Window:** a floating utility panel (`NSPanel`, styleMask `[.titled, .closable, .utilityWindow]`, `isFloatingPanel = true`, `hidesOnDeactivate = true`, `becomesKeyOnlyIfNeeded = true`) with SwiftUI content in an `NSHostingView`.
  - **Behaviour:**
    - The title is the display name of the folder in the key browser window's active tab (Finder behaviour).
    - It follows key-window and tab changes (`NSWindow.didBecomeKeyNotification` plus the tab model).
    - It shows the controls for the active tab's current layout.
    - Every change applies immediately to that folder's `FolderViewState` (live, no OK button).
  - **All layouts:** "Always open in this view" (VIEWS-G248), Sort By / Group By (VIEW-041, VIEW-050), Text size (VIEWS-G241), Show icon preview (VIEWS-G243), "Show Library Folder" (home folder only, VIEWS-G250), the "Use as Defaults" / "Restore to Defaults" / "Apply to Sub-folders" buttons (VIEWS-G249).
  - **Icon layouts** (Extra large…Small icons): Icon size slider 16–256 (VIEW-011), Grid spacing (VIEWS-G245), Label position (VIEWS-G244), Show item info (VIEWS-G242), Background (VIEWS-G246).
  - **Details:** Icon size small/large (VIEWS-G251), a "Show Columns:" check list of the columns currently offered by Choose Details plus a "More…" button that opens Choose Details (VIEW-022), Use relative dates (VIEWS-G247), Calculate all sizes (VIEWS-G252), Show disclosure triangles (VIEWS-G230).
  - **List / Tiles / Content:** Text size and Show icon preview. Show item info is hidden for Tiles and Content, which always show info lines.
  - **Gallery (VIEW-016):** Thumbnail size (small/medium/large) and Show filename.
  - **Virtual locations** (Home, This Mac, Network): only the options those views support. Buttons that make no sense there are disabled with a tooltip.
- **Design:**
  - Finder-style compact form, about 280 pt wide.
  - Concepts that exist in Windows use the Windows term from the `views.md` localisation table ("Sort by", "Group by", "Details"). Finder-only concepts use the Finder strings above, so both user groups recognise their terms.
  - Also reachable from View > "View Options…" and the background context menu ("Show View Options").
- **Feasibility:** full
- **Priority:** P1

#### VIEWS-G241 — Text size per layout family (+ accessibility multiplier)
- **Windows:** No per-folder or per-view text size. Explorer follows the system-wide Settings > Accessibility > Text size slider (100–225 %) and display scaling. Compact view (VIEW-012) changes spacing only.
- **Finder:** "Text size:" pop-up with 10–16 pt, per view type and per folder. Observed defaults: 12 pt icon view, 13 pt list and column views.
- **Shortcut:** none (⌘+ / ⌘− are icon zoom, VIEW-011).
- **Mac:**
  - **Not per folder in our model.** Text size is stored **per layout family** as a global setting (`textSize[.icons | .list | .details | .tiles | .content]`), because the Windows model treats typography as global (VIEW-076). Per-folder text sizes would also make folder templates (VIEW-071) inconsistent.
  - **Range and defaults:** the panel pop-up offers 10…16 pt (Finder parity). Defaults are 12 pt for icon layouts and 13 pt for everything else.
  - **Metrics:** Details row heights, grid cells, tile sizes and label wrap widths are formulas based on the font's line height (`NSFont.systemFont(ofSize:)`, `NSLayoutManager().defaultLineHeight(for:)`), not constants. VIEW-012's "24 pt / 20 pt" become `ceil(lineHeight + 2 × padding)`, with a smaller padding in compact mode.
  - **Accessibility:** Settings > Accessibility "Text size in file views" is a multiplier (100 / 125 / 150 / 175 / 200 %) on top of the per-layout size, allowing up to 32 pt. It also scales the breadcrumb bar, status bar and Details pane labels.
  - **Sidebar:** follows the system "Sidebar icon size" (System Settings > Appearance) through `NSTableView.RowSizeStyle.default`.
  - macOS has no Dynamic Type. Whether Accessibility > Display > Text Size (macOS 14+, per-app text size) is available to third-party apps is unverified; if an API exists, use it as the default multiplier.
- **Design:** Panel pop-up like Finder; the multiplier lives in Settings > Accessibility. Both are VoiceOver-labelled.
- **Feasibility:** full
- **Priority:** P1 (this is the main text-scaling mechanism for low-vision users)

#### VIEWS-G242 — Show item info
- **Windows:** Icon layouts show only the name. The closest analogue is the extra lines of Tiles (VIEW-008, `PropList.TileInfo`) and Content (VIEW-009).
- **Finder:** "Show item info" (icon view, default off, `showItemInfo 0`) draws a second, smaller line in blue under the name:
  - folders: item count ("12 items");
  - images: pixel dimensions ("1920 × 1080");
  - audio and video: duration;
  - volumes: capacity / free space;
  - other documents: nothing.

  Finder's `InfoDisplayOptions.plist` (macOS 27) assigns display kinds per category: Folder 11, Image 7, Audio 5, Video 5, Volume 10, Archive 2, Application/Document/Text 0 (none). The meaning of each code is inferred; the archive case probably shows the size (verify).
- **Shortcut:** none
- **Mac:**
  - **State:** per-folder `FolderViewState.showItemInfo`, default false, part of the view preset. Available in Small…Extra large icons; with the Right label position the info goes under the name.
  - **Folder item count:** `getattrlist(ATTR_DIR_ENTRYCOUNT)`. Measured on APFS: **0.001–0.008 ms for a folder with 100,000 entries** (O(1)). The man page warns it "is usually expensive to calculate on non-HFS [Plus] volumes"; on APFS it is cheap.
    - The count includes hidden entries, so use it as-is only when hidden items are shown.
    - Otherwise count names with `getattrlistbulk` (names and flags only) within a 200 ms budget, then show "More than N items".
    - Cache it with FSEvents invalidation.
  - **Images:** Spotlight `kMDItemPixelWidth` / `kMDItemPixelHeight` when the volume is indexed (cheapest). Fallback: `CGImageSourceCopyPropertiesAtIndex(src, 0, [kCGImageSourceShouldCache: false])`, swapping width and height for EXIF orientations 5–8.
  - **Audio and video:** Spotlight `kMDItemDurationSeconds`; fallback `AVURLAsset.load(.duration)`. Format with `DateComponentsFormatter` using `.positional` ("3:12", "1:02:03").
  - **Volumes:** "123 GB free" from the capacity cache (VIEWS-G261).
  - Loaded for visible items only (VIEWS-G272). Off on network volumes by default (VIEWS-G273).
  - Plurals come from the String Catalog ("1 item" / "%lld items"; German "1 Element" / "%lld Elemente", matching VIEW-087 and not Finder's "Objekte").
- **Design:** Second line 2 pt smaller than the name, in `NSColor.systemBlue` like Finder (Finder keeps it blue regardless of the accent colour; verify). Hidden during inline rename.
- **Feasibility:** full
- **Priority:** P2

#### VIEWS-G243 — Show icon preview (per folder) vs "Always show icons, never thumbnails" (global)
- **Windows:** No per-folder switch. Only the global Folder Options "Always show icons, never thumbnails" exists (VIEW-100, default off).
- **Finder:** "Show icon preview" per view and per folder (default on in every view).
- **Shortcut:** none
- **Mac:**
  - **State:** per-folder `FolderViewState.showIconPreview`, template default true, part of the view preset.
  - **Effective rule:** thumbnails are drawn only if all of the following hold:
    - `alwaysShowIcons` (VIEW-100, a global veto) is off;
    - the folder's `showIconPreview` is on;
    - the layout supports thumbnails;
    - the volume policy allows them (VIEW-158, VIEWS-G273).
  - VIEW-100 stays in Settings > View; the per-folder check box lives in the panel.
  - When VIEW-100 is on, the panel check box is disabled with the note "Turned off in Settings (Always show icons, never thumbnails)". The two therefore never conflict.
- **Design:** —
- **Feasibility:** full
- **Priority:** P2

#### VIEWS-G244 — Label position (Bottom / Right)
- **Windows:** Medium, Large and Extra large icons always put the label under the icon. Tiles puts it to the right of a 48 px icon; Small icons and List put it to the right.
- **Finder:** "Label position:" Bottom (default, `labelOnBottom 1`) or Right (icon view).
- **Shortcut:** none
- **Mac:** Per-folder `labelPosition` for Medium, Large and Extra large icons; Small icons is always Right.
  - Right means: cell width = icon + 8 pt + label (at most 2× the icon width, up to 3 lines), left-aligned text, item info (VIEWS-G242) under the name, row-major grid.
  - Keyboard navigation follows the visual grid (VIEW-184). The setting is part of the view preset.
- **Design:** —
- **Feasibility:** full
- **Priority:** P2

#### VIEWS-G245 — Grid spacing
- **Windows:** Only the global Compact view (VIEW-012, "Decrease space between items") changes spacing.
- **Finder:** "Grid spacing:" slider in icon view (observed default `gridSpacing 54`, internal units).
- **Shortcut:** none
- **Mac:** Per-folder `gridSpacingFactor` from 0.5 to 2.0 (default 1.0), multiplied with the global base spacing (normal or compact, VIEW-012).
  - Compact view therefore stays the global, Windows-style density switch, and Grid spacing is a per-folder fine-tune. There is no conflict.
  - The slider has a tick mark at 1.0. The setting is part of the view preset.
- **Design:** —
- **Feasibility:** full
- **Priority:** P2

#### VIEWS-G246 — Icon-view background (Default / Color / Picture)
- **Windows:** Folder backgrounds do not exist in Windows 7–11. Windows XP supported them through `desktop.ini`; they were removed with Vista.
- **Finder:** "Background:" Default / Color (colour well) / Picture ("Drag image here"), icon view only, per folder (`backgroundType` 0/1/2).
- **Shortcut:** none
- **Mac:** Optional feature.
  - **State:** per folder: the type, an sRGB colour, and bookmark data for the picture. Nothing is ever written into the folder (no `.DS_Store`, VIEW-070).
  - **Rendering:** `NSCollectionView.backgroundColors = [color]`, or a `backgroundView` whose layer uses `contentsGravity = .topLeft` without scaling (Finder draws the picture at its actual size from the top-left; verify). Other layouts ignore the setting.
  - **Contrast:** with Increase Contrast on, or when label contrast against the background is below 4.5:1, labels get a translucent rounded background.
  - The background is part of the view preset (Finder's "Use as Defaults" copies it as well).
- **Design:** Mac-only extra, documented as such.
- **Feasibility:** full
- **Priority:** P2

#### VIEWS-G247 — Use relative dates
- **Windows:** Date columns always show an absolute date and time in the system short format ("25.09.2026 14:03"). Relative words appear only in date **group headers** (VIEW-054).
- **Finder:** "Use relative dates" in List view (default on): "Today at 14:03", "Yesterday at 09:12", then absolute dates.
- **Shortcut:** none
- **Mac:**
  - A **global** setting, because date formatting is typography and not a view preset: Settings > View "Use relative dates (Today, Yesterday)", mirrored in the panel.
  - **Default off** (Windows parity); Finder users can switch it on.
  - Implementation: `DateFormatter` with `dateStyle = .short`, `timeStyle = .short`, `doesRelativeDateFormatting = true`. Only the date part changes, for today, yesterday and tomorrow; some locales add more (German "Vorgestern").
  - Applies to the Details date columns, Content, Tiles, info tips and the Details pane. Sort, group and filter use the raw dates.
  - Re-render at midnight (`.NSCalendarDayChanged`) and on `.NSSystemClockDidChange` / `.NSSystemTimeZoneDidChange`.
- **Design:** —
- **Feasibility:** full
- **Priority:** P2

#### VIEWS-G248 — Always open in this view (pinned folder view)
- **Windows:** Every folder remembers its own view automatically (VIEW-070, BagMRU limit 5,000). Subfolders never inherit the parent's view; they use their template default. There is no "pin"; "Apply to Folders" overwrites every folder of that type.
- **Finder:** "Always open in <view>" per folder. Without it, a folder opens in the view of the window it was reached from. The older "Browse in <view>" check box does not appear in macOS 27's View Options resources.
- **Shortcut:** none
- **Mac:**
  - Keep Windows semantics: every folder remembers its view automatically, and views are never inherited while browsing (documented as a Finder difference).
  - The check box sets `FolderViewState.pinned = true`. A pinned entry is exempt from LRU eviction (VIEW-070) and from being overwritten by "Apply to Folders", "Use as Defaults" and "Reset Folders" (VIEW-074, VIEW-075, VIEWS-G249).
  - Those confirmation dialogs then add: "Folders set to “Always open in this view” keep their settings."
  - Label "Always open in this view" (de proposal "Immer in dieser Darstellung öffnen"). Default unchecked.
- **Design:** —
- **Feasibility:** full
- **Priority:** P2

#### VIEWS-G249 — Use as Defaults / Restore to Defaults / Apply to sub-folders
- **Windows:** "Apply to Folders" sets the template default for all folders of the same type (VIEW-074). "Reset Folders" restores built-in defaults (VIEW-075). The Customize tab has "Also apply this template to all subfolders" (VIEW-073).
- **Finder:** "Use as Defaults" makes the current settings the default for all folders not set to "Always open in". "Restore to Defaults" reverts them. The macOS 27 View Options resources also contain "Apply to sub-folders" (when Finder shows it: verify).
- **Shortcut:** none
- **Mac:**
  - **Use as Defaults** = Apply to Folders for this folder's template type. It keeps the Windows confirmation text and names the type in the button ("Use as Defaults for Documents Folders").
    - Holding **⌥** changes it to "Use as Defaults for All Folders", which applies to every template (the Mac Option-alternate pattern).
    - Pinned folders are skipped (VIEWS-G248).
  - **Restore to Defaults** = Reset Folders for that type, with confirmation.
  - **Apply to Sub-folders** copies the current preset to all remembered descendant entries and stores a subtree rule (the VIEW-073 mechanism), so descendants opened later get it too. Confirmation: "Apply these view settings to all folders inside “X”?"
  - **Undo:** each of the three actions is undoable once via Edit > Undo; keep a snapshot of the affected store rows.
  - **What gets copied:** exactly the preset fields of VIEWS-G253.
- **Design:** Buttons sit at the bottom of the panel (Finder layout). Destructive confirmations have Cancel as the default button.
- **Feasibility:** full
- **Priority:** P1

#### VIEWS-G250 — Show Library Folder
- **Windows:** n/a (the nearest analogue is the hidden AppData folder, which appears with Hidden items).
- **Finder:** "Show Library Folder" check box, shown only when viewing the home folder. It clears or sets the hidden flag on `~/Library`.
- **Shortcut:** none
- **Mac:**
  - Shown only when the active tab shows the home folder.
  - Toggles `URLResourceValues.isHidden` on `FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]` via `setResourceValues`. This is persistent and Finder-compatible, because it changes the file-system flag; Finder will reflect it too, and the tooltip says so.
  - With Hidden items shown (VIEW-085), `~/Library` is visible anyway (ghosted, VIEW-140).
- **Design:** —
- **Feasibility:** full
- **Priority:** P2

#### VIEWS-G251 — Details icon size (small / large)
- **Windows:** Details always uses 16 px icons; Ctrl+wheel in Details switches layouts instead (VIEW-011).
- **Finder:** List view "Icon size:" small (16) or large (32); default 16.
- **Shortcut:** none
- **Mac:** Per-folder `detailsIconSize`, 16 (default) or 32. Row height = max(icon + 4, text line height + padding) (VIEWS-G241). At 32 pt, Show icon preview (VIEWS-G243) draws thumbnails. Part of the view preset.
- **Design:** —
- **Feasibility:** full
- **Priority:** P2

#### VIEWS-G252 — Calculate all sizes (panel mapping)
- **Windows:** The Size column is empty for folders (VIEW-029).
- **Finder:** "Calculate all sizes" in List view (default off).
- **Shortcut:** none
- **Mac:**
  - The panel check box sets VIEW-029 per folder (`FolderViewState.calculateFolderSizes`). Its template default comes from the global Settings > View "Calculate folder sizes" (default off).
  - Sizes come from a cancellable background walker using `getattrlistbulk` with `ATTR_FILE_ALLOCSIZE` and `ATTR_FILE_DATALENGTH`. They are shown progressively ("Calculating…", then the value) and cached per folder with FSEvents invalidation.
  - On network volumes, enabling it first asks: "Calculating folder sizes on a network volume can take a long time and slow down the server. Calculate anyway?" (VIEWS-G273).
- **Design:** —
- **Feasibility:** full
- **Priority:** P2

#### VIEWS-G253 — Scope matrix: Finder View Options vs the Windows folder-template model
- **Windows:** VIEW-076 splits the state into per-folder (layout, icon size, sort, group, columns, template) and global (panes, compact view, check boxes, extensions, hidden items, status bar, Folder Options).
- **Shortcut:** n/a
- **Mac:** The rules below keep the Finder options from conflicting with the Windows model.

  | Option | Finder scope | MacExplorer scope | Part of the view preset (copied by Apply to Folders / Use as Defaults) | Windows analogue |
  |---|---|---|---|---|
  | Layout, icon size | per folder | per folder | yes | VIEW-001, VIEW-011 |
  | Sort, Group by | per folder | per folder | yes | VIEW-040, VIEW-050 |
  | Columns, widths | per folder | per folder | yes | VIEW-020…026 |
  | Show icon preview | per folder | per folder + global veto (VIEW-100) | yes | VIEW-100 (global only) |
  | Show item info | per folder | per folder | yes | Tiles/Content lines |
  | Label position | per folder | per folder | yes | — |
  | Grid spacing | per folder | per-folder factor × global compact base | yes | Compact view (global) |
  | Background | per folder | per folder | yes | — (Windows XP only) |
  | Details icon size | per folder | per folder | yes | — |
  | Calculate all sizes | per folder | per folder, default from a global setting | yes | — |
  | Show disclosure triangles | always on | global | no | — |
  | Expanded folders | per window (verify) | per navigation entry + per folder | no | — |
  | Text size | per folder | global per layout family × accessibility multiplier | no | system text size |
  | Use relative dates | per folder | global | no | — |
  | Always open in this view | per folder | per-folder `pinned` flag | no (it protects the entry from presets) | — |
  | Show Library Folder | file-system flag | file-system flag | no | Hidden attribute |
  | Compact view | — | global | no | VIEW-012 (global) |

  **Resolution order for a folder's effective view:**
  1. the pinned per-folder entry;
  2. the per-folder entry;
  3. the nearest subtree rule (VIEW-073, VIEWS-G249);
  4. the user template default (from Apply to Folders / Use as Defaults);
  5. the built-in template default (VIEW-071);
  6. finally the global vetoes: VIEW-100, the network policy of VIEWS-G273, and "Remember each folder's view settings" off (VIEW-070).
- **Design:** The user guide gets a table that explains "what is remembered where".
- **Feasibility:** full
- **Priority:** P1

---

### 4. Sleeping disks and idle network shares (VIEW-GAP-4)

#### VIEWS-G260 — No-wake-up I/O policy (launch, timers, wake)
- **Windows:**
  - This PC shows drive tiles with capacity bars (VIEW-017). The shell refreshes them on its free-space change notification (`SHCNE_FREESPACE`: "The amount of free space on a drive has changed.") and when the view is refreshed.
  - Disconnected mapped drives appear as "Disconnected Network Drive" with a red X (exact Windows 11 rendering: verify) instead of being queried again.
  - Explorer is also notorious for stalling when a mapped drive's server is unreachable. MacExplorer must beat that, not copy it.
- **Shortcut:** n/a
- **Mac:** Rules for all view, sidebar and This Mac code:
  1. **Launch and timers:** never call per-volume APIs that cause device or server I/O.
     - no `statfs()` or `attributesOfFileSystem(forPath:)` on network paths;
     - no enumeration of volume roots;
     - no volume icons via `effectiveIconKey`, which may read `.VolumeIcon.icns`. Use our icon cache, keyed by volume UUID and refreshed on mount only.
  2. **Volume list:** comes from `getfsstat(buf, size, MNT_NOWAIT)`. Per the man page, this "will directly return the information retained in the kernel to avoid delays caused by waiting for updated information from a file system that is perhaps temporarily unable to respond" (values may be stale).
     - Add DiskArbitration descriptions (`DADiskCopyDescription`, served from DA's cache) and `NSWorkspace` mount notifications.
     - If `FileManager.mountedVolumeURLs(includingResourceValuesForKeys:options:)` is used, pass only kernel-cached keys: name, UUID, isLocal, isRemovable, isInternal, and total/available capacity.
     - Measured: `getfsstat` NOWAIT for all volumes takes 0.01 ms; `mountedVolumeURLs` with name, localised name and effective icon takes 0.05–1.8 ms locally.
  3. **No idle polling:** no periodic timers touch volumes while the app is idle or the view is hidden. The network poll fallback of VIEW-204 runs only while that folder is visible in the key window.
  4. **After wake:** after `NSWorkspace.didWakeNotification` and `NSWorkspace.sessionDidBecomeActiveNotification`, wait 10 s before any network I/O (Wi-Fi reassociation and SMB reconnection). Local SSD work may continue.
  5. **Restored sessions:** each window's visible tab loads its folder (user intent, which may wake a disk). Background tabs stay unloaded until activated (VIEWS-G283), so a relaunch does not spin up every disk that a background tab points to.
  6. **Spotlight features** (Recent, Gallery, SRCH) query the index, not the volumes.
  7. **Disk sleep:** honour "Put hard disks to sleep when possible" (`pmset disksleep`, 10 min on the research machine). The steady-state I/O rate to idle volumes must be zero, so disks can actually sleep. VIEWS-G265 tests this.
- **Design:** —
- **Feasibility:** full
- **Priority:** P0 (a Finder replacement must neither keep disks awake nor freeze on dead shares)

#### VIEWS-G261 — Volume capacity cache and refresh triggers
- **Windows:** Cached capacity bars on This PC, refreshed on `SHCNE_FREESPACE` and on refresh.
- **Shortcut:** ⌘R refreshes (VIEW-203).
- **Mac:**
  - **Cache:** a `VolumeCapacityCache` actor keyed by volume UUID (`volumeUUIDStringKey`; fallback `f_mntfromname` + `f_fstypename` for SMB). It holds:
    - total capacity;
    - available capacity (`f_bavail × f_bsize` from `getfsstat` NOWAIT, the same as `volumeAvailableCapacityKey`);
    - available capacity for important usage (`volumeAvailableCapacityForImportantUsageKey`, the Finder figure that includes purgeable space);
    - a timestamp.
  - **Measured cost** on the research machine, 5 calls each after clearing cached values:

    | Key | Cost per call |
    |---|---|
    | `volumeAvailableCapacityKey` | 0.01 ms (7 ms first call only) |
    | `volumeAvailableCapacityForImportantUsageKey` | **16–26 ms**, about 1,000× more |
    | `volumeAvailableCapacityForOpportunisticUsageKey` | **18–79 ms** |

    Available 1,053 GB vs important-usage 1,069 GB, so the difference is purgeable space.
  - **Rules:**
    - Important-usage capacity only for local APFS volumes, only off the main actor, at most once per 60 s per volume, and only while something showing it is visible: This Mac tiles, a volume's Details pane, Properties, or the status-bar free space (VIEW-087).
    - Network volumes use only `volumeAvailableCapacityKey`, refreshed by a background `statfs` at most every 60 s while visible, with a 3 s timeout. A `statfs` against a dead server cannot be cancelled, so run it on a dedicated thread, keep one call in flight per volume, and ignore late results.
  - **Refresh triggers:**
    - mount and rename (`NSWorkspace.didMountNotification`, `didRenameVolumeNotification`);
    - completion of our own operations on that volume (copy, move, delete, empty Trash);
    - the view becoming visible;
    - ⌘R.
  - **Persistence:** the cache is saved as JSON in Application Support, so This Mac and the sidebar draw bars instantly at launch without any I/O (Windows-like cached bars). When a value is older than 5 min, the tooltip says "Updated 7 minutes ago".
- **Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEWS-G262 — Lazy tree expansion on sleeping, slow or network volumes
- **Windows:** The navigation pane shows expand chevrons optimistically (`SFGAO_HASSUBFOLDER`) and enumerates only on expand. For network folders it assumes children exist (verify).
- **Shortcut:** n/a
- **Mac:**
  - Applies to the sidebar tree (PANE/NAV) and to Details expansion (VIEWS-G230): `isItemExpandable` never enumerates to decide.
  - Volumes, and folders on non-local or rotational devices, always show the triangle.
  - On local SSDs a cheap "has subfolders" probe is allowed for visible rows only (one `getattrlistbulk` call filtered to directories, cached).
  - **Rotational detection** without I/O: IOKit `Device Characteristics` → `Medium Type` is `Rotational` or `Solid State` (`kIOPropertyMediumTypeKey`, `kIOPropertyMediumTypeRotationalKey`, `kIOPropertyMediumTypeSolidStateKey`; verified present in the IORegistry on the research machine). Map BSD name → `DADiskCopyIOMedia` → parent `IOBlockStorageDevice`, and cache the result per volume.
- **Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEWS-G263 — "Waking disk…" / slow-volume state instead of blocking
- **Windows:** "Working on it..." (VIEW-202) with the green address-bar progress. No message specific to spin-up.
- **Shortcut:** ⌘. / Esc cancels (NAV-154).
- **Mac:**
  - Every UI-initiated file-system request is async with a latency watchdog; after 300 ms the VIEW-202 loading state appears.
  - If the target volume is rotational (VIEWS-G262) and the first response takes more than 500 ms, the text becomes **"Waking disk “Name”…"** (de proposal "Volume „Name“ wird aktiviert …"). Network volumes show **"Connecting to “server”…"** (NAV-154).
  - **Optional heuristic:** `IOPowerManagement` → `CurrentPowerState` on the storage device reflects its power state without I/O. The property exists on the research machine, but its values are driver-specific; verify on an external HDD first. It is used only to show "Waking disk…" immediately, never to decide whether to access the disk.
  - The UI never blocks: the address bar, sidebar, other tabs and menus stay responsive.
- **Design:** Small spinner plus secondary text near the top-centre, like VIEW-200.
- **Feasibility:** full (the wake detection itself is a heuristic)
- **Priority:** P1

#### VIEWS-G264 — Automount and unreachable-server safety
- **Windows:** Mapped drives reconnect at sign-in; unreachable ones show the disconnected state (DEV area).
- **Shortcut:** n/a
- **Mac:**
  - **autofs:** never stat or enumerate autofs trigger points (`f_fstypename == "autofs"`, for example `/Network/Servers` and `/net`) unless the user navigates there, because a stat triggers a remote mount.
  - **Hidden mounts:** hide autofs mounts and `MNT_DONTBROWSE` mounts (`f_flags & MNT_DONTBROWSE`) in the sidebar and This Mac, as Finder does.
  - **Dead mounts:** `getfsstat(MNT_NOWAIT)` still lists SMB, AFP, NFS and WebDAV mounts whose server has gone away, without blocking. Show them as "not responding" after one failed background probe (NAV-150, DEV-052) and back off exponentially (30 s → 5 min) instead of probing repeatedly.
  - **Main thread:** file-system calls on network paths from the main actor are forbidden. Debug builds enforce this with a main-thread I/O assertion in the `FileSystemAccess` layer (VIEWS-G275).
- **Design:** —
- **Feasibility:** full
- **Priority:** P0

#### VIEWS-G265 — I/O audit test ("zero wake-ups")
- **Windows:** n/a
- **Shortcut:** n/a
- **Mac:**
  - **Automated test (per PR):** the app runs with This Mac visible, then hidden, for 15 minutes of virtual time (a test-only accelerated-clock flag). The `FileSystemAccess` shim (VIEWS-G275) provides a volume flagged "rotational, sleeping" and one "network, unreachable". The test counts calls per volume.
  - **Pass criteria:**
    - after the initial load, 0 calls to idle volumes;
    - capacity refreshes only on the listed triggers (VIEWS-G261);
    - relaunching with 10 restored background tabs that point to the sleeping volume makes 0 calls to it until one of those tabs is activated;
    - an unreachable server is never touched from the main thread.
  - **Nightly (optional, needs root):** repeat on real hardware and check with `fs_usage -w -f filesys <pid>` for 10 minutes of idle time with an external HDD attached.
- **Design:** —
- **Feasibility:** full
- **Priority:** P1

---

### 5. Per-item metadata cost budget on network and slow volumes (VIEW-GAP-5)

#### VIEWS-G270 — Volume performance classes
- **Windows:** Explorer mostly treats network folders like local ones. Group Policy can turn off thumbnails on network folders (exact policy name: verify). Automatic folder type discovery on network shares, which opens files to sniff their type, is a well-known cause of slow listings; the usual advice is to force "General items".
- **Shortcut:** n/a
- **Mac:** Classify each volume once per mount and cache the class:
  - `localFast`: internal or external SSD with APFS or HFS+.
  - `localRotational`: VIEWS-G262.
  - `localSlow`: USB flash or SD cards with FAT/exFAT, and user-space file systems (FSKit modules, macFUSE). Detect them by `f_fstypename` ("msdos", "exfat", "macfuse", and FSKit-backed types; verify the names on macOS 26/27).
  - `network`: `volumeIsLocalKey == false` (smbfs, afpfs, nfs, webdav, ftp).
  - `cloud`: File Provider domains in `~/Library/CloudStorage/*` and iCloud Drive (`~/Library/Mobile Documents`). These are local APFS, but items may be dataless (VIEWS-G274).

  **Adaptive override:** every `FileSystemAccess` call records its latency, and each volume keeps a moving p50 of single-item metadata calls. Above 20 ms, the volume is treated as `network` for policy purposes. This covers NAS over NFS, VPN links and slow FUSE mounts.
- **Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEWS-G271 — Metadata tiers and loading policy
- **Windows:** Details columns on network shares are filled by opening files through property handlers, which is slow on high-latency links.
- **Shortcut:** n/a
- **Mac:** Every attribute belongs to a tier that defines its cost and loading policy.

  | Tier | Contents | Cost locally | Cost on SMB | Local policy | Network policy |
  |---|---|---|---|---|---|
  | **T0** enumeration batch | name, object type, data/alloc size, modified/created/accessed/changed dates, `st_flags` (hidden, dataless, compressed, immutable), file ID, mode/uid/gid, link count. From macOS or Samba `vfs_fruit` servers, also FinderInfo, resource-fork size and max access in the same SMB2 FIND response (`readdir_attr:aapl_finder_info`, `aapl_rsize`, `aapl_max_access`, all default yes) | free (one syscall per ~2,000 entries) | one round trip per batch | eager | eager |
  | **T1** computed in memory | UTType from the extension, kind string, package status from the extension plus LaunchServices bundle types (no bundle-bit read), extension hiding (VIEW-108), type icon (cached per UTType), sort keys | free | free | eager | eager |
  | **T2** per-item metadata | Finder tags (xattr `com.apple.metadata:_kMDItemUserTags`, `tagNamesKey`), FinderInfo label and custom-icon flag when T0 lacks them, quarantine xattr, alias resolution (reading bookmark data), symlink target (`readlink`), ACL presence, `.localized` display names (a probe inside each folder), custom icons (`Icon\r` file + resource fork, `NSWorkspace.icon(forFile:)`), `contentTypeKey` for extensionless files, the "has subfolders" probe | µs–ms | ≥ 1 round trip per item and attribute (named-stream open/read/close) | visible rows + 1 screen prefetch | visible rows only, and only when that column or badge is shown; per-feature defaults in VIEWS-G273 |
  | **T3** content-derived | thumbnails (VIEW-157), pixel dimensions, duration, EXIF, audio tags, PDF page count, folder item counts (VIEWS-G242), folder sizes (recursive), Spotlight attributes (`MDItemCopyAttributes`; network volumes are usually not indexed, so values fall back to reading file headers) | ms–100s of ms | many round trips + KB–MB transferred | visible only; concurrency = CPU count for thumbnails, 4 for metadata | visible only; concurrency 2 per volume; starts after scrolling pauses 150 ms; cancelled on scroll-away |

  **Implementation rules:**
  1. Enumeration prefetch keys (`includingPropertiesForKeys`) contain only T0 keys. Adding `tagNamesKey`, `localizedNameKey`, `effectiveIconKey`, `contentTypeKey` or `isPackageKey` there turns an O(batches) listing into O(items) round trips on SMB. Prefer `getattrlistbulk` (VIEWS-G280) over `FileManager` for listings.
  2. The model never keeps `URL` objects with cached resource values (see VIEWS-G280 for the memory cost). URLs are built on demand from the parent URL and the name, and `removeAllCachedResourceValues()` is called after one-off reads.
  3. On network volumes the display name is the file name, with no `.localized` lookup. On local volumes `.localized` lookups apply to folders only and are cached.
  4. On network volumes icons come from UTTypes (folders get the folder icon); custom icons only if VIEWS-G273 allows them.
  5. Aliases and symlinks are resolved when opened, not when listed. The broken-link badge (VIEW-164) is local-only by default.
  6. T2 and T3 results are cached per (volume, file ID or path, mtime, size) and invalidated by change events (VIEW-204).
- **Design:** —
- **Feasibility:** full
- **Priority:** P0

#### VIEWS-G272 — Visible-rows-only loading, prefetch window and cancellation
- **Windows:** Explorer's virtualised list view extracts properties for visible items; sorting by an expensive column reads all items.
- **Shortcut:** n/a
- **Mac:**
  - **Scheduler:** one `MetadataScheduler` per view. Inputs: the visible range (`NSOutlineView.rows(in: visibleRect)`, `NSCollectionView.indexPathsForVisibleItems()`, `prefetchItemsAt`), live-scroll state (`NSScrollView.willStartLiveScrollNotification`, `didEndLiveScrollNotification`), and the visible columns and badges.
  - **Queue order:** a priority queue of (item, attribute) jobs. Visible rows go first, top to bottom; the ±1-screen prefetch follows, on local volumes only.
  - **Network scrolling:** during live scroll, no new T2/T3 jobs start until scrolling has paused for 150 ms.
  - **Cancellation:** jobs whose row left the visible + prefetch window are cancelled (`Task.cancel()`, `QLThumbnailGenerator.cancel(_:)`).
  - **Placeholders:** an empty cell or the type icon. Values fade in without re-layout (fixed row metrics).
  - **Sort or group by a T2/T3 column** (Dimensions, Tags, Duration…) needs every value. The status bar then shows "Reading details for 4,812 items…" with progress. On network volumes with more than 1,000 items, ask first: "Sorting by Dimensions needs to read 4,812 files on “server”. Continue?" (a Mac improvement; Windows reads silently).
- **Design:** —
- **Feasibility:** full
- **Priority:** P0

#### VIEWS-G273 — Defaults on network and slow volumes
- **Windows:** No per-feature network defaults apart from the thumbnail Group Policy.
- **Shortcut:** n/a
- **Mac:** Settings > View gets a section "Network and slow volumes". `network` and `localSlow` classes use the right-hand column.

  | Feature | Local default | Network / slow default | User setting |
  |---|---|---|---|
  | Thumbnails (VIEW-158) | on | on (visible only, concurrency 2) | "Show thumbnails on network volumes" |
  | Folder content previews in folder icons (VIEW-155) | on | off | "Show folder previews on network volumes" |
  | Custom icons (`Icon\r`, resource fork) | on | off | "Show custom icons on network volumes" |
  | Finder tag dots / Tags column (VIEW-210) | on | on (visible rows only) | — |
  | `.localized` display names | on | off (always) | — |
  | Show item info: folder counts (VIEWS-G242) | per folder | off | "Count items in folders on network volumes" |
  | Folder sizes (VIEW-029, VIEWS-G252) | per folder | off; asks when enabled | — |
  | Folder info-tip size and names (VIEW-104, VIEW-171) | on | names only, no size | — |
  | Content-derived columns (dimensions, duration, EXIF, ID3, pages) | visible rows | visible rows, after the scroll pause | "Read file contents for columns on network volumes" (default on) |
  | Automatic folder type discovery (VIEW-072) | on | off (General items unless the user chose a template) | — |
  | Quarantine and broken-alias badges (VIEW-164) | as configured | off | — |
  | Spotlight-backed columns (Date Last Opened, Where From) | on | off (volume not indexed) | — |
  | Preview pane auto-load (PANE) | on | on for files ≤ 50 MB; click to load above | PANE area |
- **Design:** One compact section with a footnote: "These settings keep browsing fast on file servers and avoid waking remote disks."
- **Feasibility:** full
- **Priority:** P1

#### VIEWS-G274 — Dataless (cloud) files are never materialised by view code
- **Windows:** Cloud Files API placeholders. Explorer shows provider-supplied thumbnails and hydrates a file only when it is opened.
- **Shortcut:** n/a
- **Mac:**
  - **Thread policy:** all metadata and thumbnail worker threads call `setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, IOPOL_MATERIALIZE_DATALESS_FILES_OFF)` (constants in `<sys/resource.h>`, verified). An access that would need materialisation then fails with `EDEADLK` (documented in `open(2)` for dataless directories) instead of starting a download.
    - Set the policy explicitly even though `setiopolicy_np(3)` names OFF as the system default. In practice GUI apps do materialise on access, so the effective default for launched apps needs verifying.
    - The copy engine and explicit "Download" actions run on threads with the policy ON.
  - **Checks before content reads:** `st_flags & SF_DATALESS` (from the T0 flags) and `ubiquitousItemDownloadingStatusKey`.
  - **Thumbnails** for dataless files come only from `QLThumbnailGenerator` (the provider's thumbnail extension). Otherwise the type icon plus a cloud badge is shown (VIEW-161).
  - **Folder counts and sizes** inside dataless directories show "—" and do not force provider enumeration. Enumeration happens only when the user navigates into the folder.
  - **Swift concurrency caveat:** the thread-scoped policy sticks to the OS thread, but Swift tasks hop between threads. Run these workers on dedicated threads, for example a custom `TaskExecutor` used with `withTaskExecutorPreference` whose threads set the policy at start, or `Thread`-based worker pools. Process scope is not an option, because it would break explicit downloads and copies.
- **Design:** —
- **Feasibility:** full
- **Priority:** P0

#### VIEWS-G275 — `FileSystemAccess` layer and latency-injected tests
- **Windows:** n/a
- **Shortcut:** n/a
- **Mac:**
  1. **Architecture prerequisite:** all file-system access from view and model code goes through a `FileSystemAccess` protocol. Its operations: enumerate batch, stat one item, read xattr, read bytes, statfs, capacity, watch folder, and resolve alias.
     - The production implementation calls the system.
     - `LatencyInjectingFileSystem` wraps it for tests. It adds a configurable RTT per call class (for example 200 ms per metadata round trip, and 200 ms + size ÷ bandwidth per read) and counts calls per class, per item and per thread.
     - Debug builds trap on any call made from the main thread.
  2. **XCTest cases** (with a virtual clock where possible):
     - Opening a 5,000-item folder at 200 ms RTT: at most ⌈5000 / batch⌉ + 2 directory calls and 0 per-item T2/T3 calls before the first paint. First rows within 3 × RTT + 100 ms.
     - Details with the Tags column visible and 40 visible rows: at most 40 T2 calls; after scrolling one page, at most 80.
     - A fast fling through 5,000 rows: T2/T3 calls stay below 2 × the visible row count (the scroll suspension works).
     - Thumbnails on: at most 2 concurrent T3 jobs per network volume, and jobs for rows scrolled away are cancelled (assert the cancellation count).
     - Switching to icon layouts on a network volume with defaults: 0 folder-count enumerations.
     - Dataless shim: 0 content reads of `SF_DATALESS` files.
     - Sleeping-disk shim (first call takes 3 s): "Waking disk…" appears after 500 ms, and the main thread is never blocked for more than 50 ms (hang detector).
  3. **Optional nightly integration** (not required for PR CI): a real SMB share with injected latency. For example, Samba in a Linux VM or container with `tc qdisc add dev eth0 root netem delay 100ms` (200 ms RTT), mounted with `mount_smbfs`. Alternatively, macOS File Sharing on a second Mac behind Network Link Conditioner. The assertions are the same, using our layer's counters, with wall-clock budgets at 1.5× tolerance.
- **Design:** —
- **Feasibility:** full
- **Priority:** P1

---

### 6. Memory budget (VIEW-GAP-6)

#### VIEWS-G280 — Item model memory layout and per-item budget
- **Windows:** No documented budgets. The virtualised list view scales to 100k+ items, slowly (VIEW-205).
- **Shortcut:** n/a
- **Mac:**
  - **Measured** on the research machine: 100,000 files, average name about 24 characters, footprint delta from `task_info(TASK_VM_INFO).phys_footprint`.

    | Model | Footprint per item | Total | Time |
    |---|---|---|---|
    | `[URL]` from `contentsOfDirectory(at:includingPropertiesForKeys:)` with 8 prefetched keys | ≈ 1,140 bytes | 111 MB | 433 ms |
    | Converted to a Swift struct array (URLs freed afterwards) | ≈ 680 bytes (heap high-water mark of the temporary URLs) | — | 804 ms |
    | Compact struct built directly from `getattrlistbulk` (256 KB buffer) | **≈ 214 bytes** | 21 MB | **90 ms** |

  - **Budget:** at most **256 bytes per item** on average for the core `FileItem` (T0 + T1 fields) in a 100k-item folder, including the name's string storage.
  - **Side table:** extended T2/T3 metadata lives in a sparse table keyed by item index. It holds only items that have been visible, capped at 5,000 entries per folder model (LRU).
  - **Layout sketch** (≈ 64–72 bytes stride plus the name's heap buffer):

    ```swift
    struct FileItem {
        var fileID: UInt64
        var name: String        // ≤ 15 UTF-8 bytes inline, else one heap buffer
        var size: Int64
        var allocSize: Int64
        var modified: Double
        var created: Double
        var flags: UInt32
        var typeIndex: UInt16   // index into an interned UTType/kind table
    }
    ```

  - **Not stored:** display names (computed at draw time; extension hiding is cheap) and dates other than modified/created (loaded as T2 when their column is visible).
  - **Sort keys:** natural-sort keys (folded strings, about +40 bytes per item) exist only for the active sort column and count toward the budget.
  - **Identity:** item ID = file ID. On volumes without stable IDs (some SMB and FAT volumes) it falls back to a hash of the name.
- **Design:** —
- **Feasibility:** full
- **Priority:** P0

#### VIEWS-G281 — Model caps across tabs (20 tabs × 100k items), shared directory models
- **Windows:** n/a (each Explorer tab holds its own shell view).
- **Shortcut:** n/a
- **Mac:**
  1. **Shared models:** tabs, windows, panes and the prewarmed window that show the same folder share one reference-counted `DirectoryModel`, keyed by volume + folder ID. Per-tab state (sort, filters, selection, expansion) is a thin projection: an index-permutation array (`[UInt32]`, 4 bytes per item) per distinct sort order.
  2. **Global budget for live item models:** `clamp(physicalMemory × 2 %, 128 MB, 512 MB)`.
     - 8 GB Mac: 164 MB (≈ 640k items at 256 bytes).
     - 16 GB Mac: 328 MB.
     - 26 GB or more: 512 MB (≈ 2M items).
  3. **Worked example:** 20 tabs on 20 different 100k-item folders = 2M items ≈ 430–512 MB, which exceeds the budget below about 26 GB of RAM. The least recently activated background tabs lose their models (the `TabModel` with location, history, selection IDs, scroll anchor and expansion IDs stays). They re-enumerate on activation, which takes about 0.1–0.2 s for 100k local items with bulk enumeration. Network tabs are discarded last, because reloading them costs round trips.
  4. **Never discarded:** the visible tab of each window, and tabs with a running operation (search in progress, folder-size walk).
     - Search-result models count toward the budget and are discarded only under memory pressure.
     - The tab then shows "Search results were cleared to free memory." with a [Search Again] button.
  5. Expanded children (VIEWS-G233) and the spare window's model count toward the same budget.
- **Design:** —
- **Feasibility:** full
- **Priority:** P0

#### VIEWS-G282 — Thumbnail and icon caches with byte limits
- **Windows:** thumbcache databases on disk; memory use is undocumented.
- **Shortcut:** n/a
- **Mac:**
  - **One `ThumbnailService`** memory cache (VIEW-157) for all views, the Gallery and the Details/Preview panes. The PANE inventory's separate "≈256 MB" preview cap folds into this budget.
    - Type: `NSCache<ThumbnailKey, ThumbnailBox>` with `totalCostLimit` in **bytes**.
    - Cost = `bytesPerRow × height` of the decoded bitmap. Examples: 256 pt at 2× = 512×512×4 B = 1 MiB; 96 pt at 2× = 144 KiB; 48 pt at 2× = 36 KiB.
    - `countLimit` is not used.
  - **Default limit** `clamp(physicalMemory × 3 %, 128 MB, 768 MB)`: 8 GB Mac → 246 MB, 16 GB → 492 MB.
  - **Sizes:** request thumbnails at the displayed pixel size only and keep one size per item. When the zoom changes (VIEW-011), drop the other sizes after 2 s.
  - **Optional compressed tier:** HEIC/JPEG-encoded `Data` of recently evicted thumbnails (about 10 % of the bitmap size) under its own 64 MB limit, checked before the on-disk cache (500 MB default, VIEW-157).
  - **Icon cache** (UTType × size × appearance): 32 MB limit. Folder-preview composites (VIEW-155) are charged to the thumbnail budget.
  - NSCache's own eviction under memory pressure is undocumented, so do not rely on it; VIEWS-G284 purges explicitly.
  - **Test:** after scrolling a folder with 5,000 images in Extra large icons, the cache's reported cost stays at or below the limit, and the footprint growth stays at or below the limit + 15 %.
- **Design:** Settings > Advanced shows the current cache use next to "Clear Thumbnail Cache".
- **Feasibility:** full
- **Priority:** P0

#### VIEWS-G283 — Release of off-screen tab views
- **Windows:** n/a
- **Shortcut:** n/a
- **Mac:**
  - Keep the view hierarchy of each window's active tab plus the **7 most recently used background tabs across the whole app**. This is the TAB inventory's "8 most recent", counted app-wide rather than per window so memory stays bounded with many windows.
  - Older background tabs keep only their `TabModel` and possibly their `DirectoryModel` (VIEWS-G281).
  - **Rebuild on activation:** recreate the view controllers, reattach the model, restore the scroll anchor (item ID + offset) and the selection, within 100 ms (VIEWS-G222).
  - **Restored sessions:** background tabs start released and unloaded, with no enumeration (VIEWS-G260).
  - The per-tab view cost is measured in VIEWS-G286. Expected: a few MB per Details tab (row views and layer backing stores for the visible area only).
- **Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEWS-G284 — Memory-pressure handling
- **Windows:** n/a
- **Shortcut:** n/a
- **Mac:** Source: `DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)`.
  - **On `.warning`:**
    - destroy the spare window (VIEWS-G221);
    - trim the thumbnail cache to 50 % and drop the compressed tier;
    - trim the icon cache to the visible icons;
    - drop the T2/T3 side tables of non-visible items;
    - release background tab views beyond 2;
    - discard background tab models (LRU) until the model budget is at 50 %;
    - switch prefetch to visible-only and pause folder-size walkers.
  - **On `.critical`:**
    - thumbnails for visible items only;
    - discard all background tab models (running searches pause and keep their results);
    - release collapsed-but-cached child models (VIEWS-G233);
    - cancel all low-priority work;
    - flush the view-state store to disk.
  - **On `.normal`:** restore the limits gradually, with no mass reload.
  - Every transition is logged with `Logger` and a signpost event (VIEWS-G285).
  - Optional: at `ProcessInfo.thermalState` `.serious` or higher, lower thumbnail concurrency to 1.
  - **Testing:** the handler is an internal method that unit tests call directly (a dispatch source cannot be triggered synthetically in-process). For manual and nightly tests, `/usr/bin/memory_pressure -S -l warn` or `-S -l critical` simulates the system level without real pressure, and `-l warn` / `-l critical` allocates until the level is reached (options verified on the research machine).
- **Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEWS-G285 — os_signpost instrumentation and performance HUD
- **Windows:** n/a (Explorer uses ETW providers internally).
- **Shortcut:** Debug builds only: ⌃⌥⌘P toggles the performance HUD.
- **Mac:** Use `OSSignposter(subsystem: <bundle identifier>, category: "Performance")`, plus `OSLog.Category.pointsOfInterest` for Instruments' Points of Interest track. Signposts stay in Release builds (they cost almost nothing when not recorded). Names are `StaticString`s, so `XCTOSSignpostMetric(subsystem:category:name:)` can measure them.
  - **Intervals:**
    - `Launch` — process start → first frame;
    - `WindowOpen` — metadata: spare hit or miss;
    - `TabOpen` — metadata: rebuilt or live;
    - `Navigate` — first rows / complete; metadata: item count, volume class;
    - `Enumerate` — per batch, with count;
    - `Sort` — count, key;
    - `SnapshotApply` — inserted, removed, moved;
    - `ExpandFolder`;
    - `MetadataJob` — tier, attribute, volume class;
    - `ThumbnailJob` — pixel size, cache hit or miss;
    - `VolumeCapacityRefresh`;
    - `ViewStateStoreFlush`.
  - **Events:** `MemoryPressure(level)`, `TabViewReleased`, `TabModelDiscarded`, `JobCancelled`, `BudgetExceeded(name, value, limit)`.
  - **Debug-only HUD:** footprint (`task_info(TASK_VM_INFO).phys_footprint`), live model bytes and item count, thumbnail cache bytes, in-flight jobs per tier, and file-system calls per second per volume (VIEWS-G275 counters).
  - **Optional:** MetricKit (`MXMetricManager`, macOS 12+) collects launch, hang and memory diagnostics locally for a user-initiated diagnostic export. Nothing is uploaded.
- **Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEWS-G286 — XCTest performance baselines and CI budget checks
- **Windows:** n/a
- **Shortcut:** n/a
- **Mac:** A "Performance" test plan, Release configuration, run on a fixed CI machine. Fixtures are generated in the test's temporary directory with seeded random names, like the 100k fixture used for the measurements above.
  - **Model tests** (`measure(metrics: [XCTClockMetric(), XCTMemoryMetric(), XCTCPUMetric()], options:)` with `iterationCount = 5`):
    - enumerate + sort 10k and 100k items;
    - re-sort by Date, Size and Kind;
    - group by Date;
    - apply 1,000 change events to a 100k-item model;
    - build 20 × 100k models under the VIEWS-G281 cap (peak at most the budget + 10 %);
    - expand 50 folders of 1k items each in a 10k-item folder.
  - **UI tests:**
    - `XCTApplicationLaunchMetric(waitUntilResponsive: true)`;
    - `XCTOSSignpostMetric(subsystem:category:name:)` for `WindowOpen` (with and without the spare), `Navigate` (10k items) and `ExpandFolder`;
    - `XCTMemoryMetric(application:)` for 20 tabs × 100k items (opened through the URL scheme) and for idle with vs without the spare (delta at most 40 MB);
    - `XCTHitchMetric(application:)` (macOS 26+) and `XCTOSSignpostMetric.scrollingAndDecelerationMetric` for scrolling 10k items in Details and a 5,000-image folder in Extra large icons;
    - a leak check: 10 open/close cycles of 20 tabs must return to the idle footprint within 10 %.
  - **Baselines:** Xcode stores performance baselines per machine configuration in `*.xcodeproj/xcshareddata/xcbaselines/` (with a test plan). Commit the baselines for the CI machine.
  - **Absolute budgets:** `swift test` (SwiftPM) runs `measure` blocks but does not compare against baselines. Every performance test therefore also asserts the absolute budgets of VIEWS-G222 and VIEWS-G280…282, with a tolerance factor from the environment (`MACEXPLORER_PERF_TOLERANCE`, default 1.0 on the reference machine and 1.5 elsewhere). A SwiftPM-only CI still fails on regressions.
- **Design:** —
- **Feasibility:** full
- **Priority:** P0

---

## Proposed CHECK.md acceptance items (for the plan writer)

- [ ] VIEWS-G220: "Enable window preloading for faster launch times" is in Settings > View, checked by default. Turning it off frees the spare window within 1 s (footprint drops by the spare's cost).
- [ ] VIEWS-G221: ⌘N, a Dock click with no windows, and the hotkey all use the spare. The spare never appears in the Window menu, the Dock menu, AppleScript `windows`, state restoration or the "last window" logic. A new spare is ready 2 s later.
- [ ] VIEWS-G222: Launch ≤ 400 ms warm and ≤ 1,000 ms cold; a new window ≤ 150 ms with the spare and ≤ 300 ms without; a new tab ≤ 100 ms; a 10k-item folder shows first rows ≤ 150 ms and final order ≤ 300 ms; 100k items ≤ 1 s; no main-thread stall > 100 ms (measured by signposts in CI).
- [ ] VIEWS-G230–G237: Details shows disclosure triangles (setting on, default); turning it off gives a flat Details view. →/← expand and collapse the selection; ⌥→, ⌥← and ⌥-click are recursive and capped at 10,000 rows; ⌘←/⌘→ remain Back/Forward.
- [ ] VIEWS-G233–G237: Children load lazily with a "Loading…" row; sorting applies per level; grouping applies at root only; copy, cut and delete normalise ancestor/descendant selections; drops onto child rows target the right folder; expansion survives Back/Forward.
- [ ] VIEWS-G240: ⌘J opens View Options for the active tab, follows tab and window changes, and every control applies live.
- [ ] VIEWS-G241–G252: Text size 10–16 pt per layout family plus an accessibility multiplier up to 200 %; Show item info shows item counts, dimensions and durations; Show icon preview respects the global VIEW-100 veto; Label position, Grid spacing, Background, Relative dates (default off), Always open in this view (pin), Show Library Folder and Details icon size all work and persist in their documented scope.
- [ ] VIEWS-G249/G253: Use as Defaults = Apply to Folders for the template type (⌥ = all types); Restore to Defaults = Reset Folders; Apply to Sub-folders sets a subtree rule; pinned folders are untouched; each action can be undone once.
- [ ] VIEWS-G260/G265: With This Mac visible or hidden for 15 minutes of idle time, idle volumes get 0 file-system calls; relaunching with background tabs on a sleeping disk does not touch it.
- [ ] VIEWS-G261: Capacity bars appear at launch from the persisted cache; important-usage capacity is queried at most once per 60 s per local volume while visible, never on the main thread, and never for network volumes.
- [ ] VIEWS-G263/G264: A slow or sleeping disk shows "Waking disk “Name”…" after 500 ms and the UI stays responsive; autofs trigger points are never statted unasked; dead SMB mounts are listed without blocking.
- [ ] VIEWS-G271–G273: Listing a 5,000-item folder over 200 ms RTT makes ≤ ⌈5000/batch⌉ + 2 directory calls and 0 per-item calls before first paint; T2/T3 attributes load only for visible rows; the network defaults table is honoured.
- [ ] VIEWS-G274: Browsing iCloud Drive or a File Provider folder with dataless files never materialises a file (0 downloads caused by listing, icons, thumbnails or columns).
- [ ] VIEWS-G280: Core model ≤ 256 bytes per item (100k fixture, measured with `XCTMemoryMetric`).
- [ ] VIEWS-G281: 20 tabs × 100k items stay within the model budget + 10 %; background tabs reload on activation with selection and scroll position restored.
- [ ] VIEWS-G282: Thumbnail memory stays at or below the byte limit (+15 %) after scrolling 5,000 images in Extra large icons.
- [ ] VIEWS-G283: At most 8 tab view hierarchies are alive app-wide; a released tab rebuilds in ≤ 100 ms.
- [ ] VIEWS-G284: A simulated warning (`memory_pressure -S -l warn`) destroys the spare, halves the caches and discards background models; critical level keeps only visible data; the app never crashes or loses tab state.
- [ ] VIEWS-G285/G286: All listed signposts appear in Instruments. Performance tests with `XCTClockMetric`, `XCTMemoryMetric`, `XCTCPUMetric`, `XCTApplicationLaunchMetric`, `XCTOSSignpostMetric` and `XCTHitchMetric` run in CI against committed baselines and absolute budgets.

---

## Changes this implies for existing `views.md` entries

- **VIEW-007** (Details): build it on `NSOutlineView`, not `NSTableView` (VIEWS-G230). Group rows become root items.
- **VIEW-012 / VIEW-102** (Compact view): row heights and spacing come from the text size (VIEWS-G241), not constants. Compact changes the padding only.
- **VIEW-017** (drive tiles): capacities come from the persisted cache (VIEWS-G261). Important-usage capacity is expensive (16–26 ms per call), so it is only computed for local volumes while visible.
- **VIEW-052** (collapse groups): with the outline model, collapsing a group is a native outline collapse.
- **VIEW-097 / VIEW-128** (Advanced settings list): add "Enable window preloading for faster launch times" (VIEWS-G220).
- **VIEW-100**: acts as a global veto over the per-folder "Show icon preview" (VIEWS-G243).
- **VIEW-157**: the thumbnail cache is limited in bytes (VIEWS-G282), and the PANE thumbnail cap uses the same budget.
- **VIEW-158**: network behaviour follows the VIEWS-G273 table.
- **VIEW-204**: expanded children are routed from the root FSEvents stream; vnode watchers on network volumes are capped at 64 per window (VIEWS-G233).
- **VIEW-205**: use `getattrlistbulk` and precomputed sort keys; the measured numbers are in VIEWS-G222.
- **VIEW-211**: List-view expansion moves out of "optional extras" into VIEWS-G230…G237 (P1). Column view stays P2.
- **TAB inventory** ("keep the 8 most recent views"): make the count app-wide (VIEWS-G283).

## Localisation additions (English / German)

German entries marked * are proposals; the others are Finder's own German strings.

| English | German |
|---|---|
| Enable window preloading for faster launch times | Vorabladen von Fenstern für schnellere Startzeiten aktivieren* |
| Show disclosure triangles in Details view | Aufklapppfeile in der Detailansicht anzeigen* |
| Expand Folder / Collapse Folder / Expand All Subfolders / Collapse All Folders | Ordner aufklappen / Ordner zuklappen / Alle Unterordner aufklappen / Alle Ordner zuklappen* |
| Loading… | Wird geladen …* |
| View Options | Darstellungsoptionen |
| Always open in this view | Immer in dieser Darstellung öffnen* |
| Use as Defaults / Restore to Defaults / Apply to Sub-folders | Als Standard verwenden / Standard wiederherstellen / Auf Unterordner anwenden |
| Show item info / Show icon preview / Use relative dates / Calculate all sizes | Objektinfo einblenden / Symbolvorschau einblenden / Relatives Datum verwenden / Alle Größen berechnen |
| Text size: / Label position: / Grid spacing: / Background: | Textgröße: / Bezeichnung steht: / Gitterabstand: / Hintergrund: |
| Show Library Folder | Ordner „Library“ anzeigen |
| Waking disk “%@”… | Volume „%@“ wird aktiviert …* |
| Connecting to “%@”… | Verbindung zu „%@“ wird hergestellt …* |
| Network and slow volumes | Netzwerk- und langsame Volumes* |
| Search results were cleared to free memory. / Search Again | Suchergebnisse wurden entfernt, um Speicher freizugeben. / Erneut suchen* |

## Open questions (verify before implementation)

1. The position of the preload option in the Windows Advanced settings list, its German Windows label, and whether it is in production builds by late 2026.
2. Finder's undocumented ⌘→ / ⌘← / ⌥⌘→ behaviour in List view, whether Finder remembers expansion state, how it combines expansion with Group By, and where Finder pastes and creates New Folder when a child row is selected.
3. The meaning of the display-kind codes in Finder's `InfoDisplayOptions.plist` (Archive 2), and the colour of Finder's item-info line.
4. Whether third-party apps can read the per-app "Text Size" accessibility preference (macOS 14+).
5. `IOPowerManagement.CurrentPowerState` semantics on external HDD enclosures (for the "Waking disk" heuristic).
6. The effective dataless-materialisation default for GUI apps, given that `setiopolicy_np(3)` names OFF as the system default.
7. The exact `f_fstypename` values of FSKit-backed file systems on macOS 26/27.

---

## Sources

- Windows Insider Blog, "Announcing Windows 11 Insider Preview Build 26220.7271 (Dev & Beta Channels)", 21 Nov 2025 (preload setting label, location, default on; Manage file flyout): https://blogs.windows.com/windows-insider/2025/11/21/announcing-windows-11-insider-preview-build-26100-7271-dev-beta-channels/
- Windows Latest, "Microsoft says it will always run Windows 11 File Explorer in the background to load it faster", 22 Nov 2025: https://www.windowslatest.com/2025/11/22/microsoft-says-it-will-always-run-windows-11-file-explorer-in-the-background-to-load-it-faster/
- Windows Latest, "Tested: Windows 11's 'faster' File Explorer (preloaded) is still slower than Windows 10, and uses additional RAM", 28 Nov 2025 (32.4 MB vs 67.4 MB): https://www.windowslatest.com/2025/11/28/tested-windows-11s-faster-file-explorer-preloaded-is-still-slower-than-windows-10-and-uses-additional-ram/
- Windows Latest, "Microsoft confirms Windows 11's File Explorer is sluggish, and preloading isn't the only fix coming", 6 May 2026 (Tali Roth's "AND" strategy): https://www.windowslatest.com/2026/05/06/microsoft-confirms-windows-11s-file-explorer-is-sluggish-and-preloading-isnt-the-only-fix-coming/
- Windows Latest, "Microsoft begins rolling out a faster File Explorer on Windows 11, and no, it's not preloading", 28 Jun 2026 (KB5095093 / build 26200.8737): https://www.windowslatest.com/2026/06/28/microsoft-begins-rolling-out-a-faster-file-explorer-on-windows-11-and-no-its-not-preloading/
- Windows Latest, first look at the build 26220.7271 context menu (cross-reference): https://www.windowslatest.com/2025/11/24/first-look-microsoft-reducing-ui-clutter-in-windows-11-starting-with-right-click-menu/
- Cyber Raiden, "Understanding the Windows 11 File Explorer Options settings", 31 May 2026 (the Advanced settings list with no preload entry): https://cyberraiden.com/2026/05/31/understanding-the-windows-11-file-explorer-options-settings/
- Microsoft Learn, SHChangeNotify (`SHCNE_FREESPACE`, `SHCNE_UPDATEDIR`, `SHCNE_SERVERDISCONNECT`): https://learn.microsoft.com/en-us/windows/win32/api/shlobj_core/nf-shlobj_core-shchangenotify
- Apple Support, "Mac keyboard shortcuts" (Finder List view Right Arrow / Left Arrow / Option-click a disclosure triangle, ⌘J Show View Options): https://support.apple.com/en-us/102650
- Samba, vfs_fruit(8) manual (`readdir_attr:aapl_rsize`, `aapl_finder_info`, `aapl_max_access`, default yes): https://www.samba.org/samba/docs/current/man-html/vfs_fruit.8.html
- Local, macOS 27.0 (26A428) Finder bundle: `/System/Library/CoreServices/Finder.app/Contents/Resources/Base.lproj/ViewOptionsWindow.nib` (English labels), `de.lproj/ViewOptionsWindow.strings` (German labels), `InfoDisplayOptions.plist` (item-info display kinds).
- Local: `defaults read com.apple.finder StandardViewSettings` / `StandardViewOptions` (observed Finder view defaults).
- Local, macOS SDK headers (Xcode 26.6): `sys/mount.h` (`MNT_NOWAIT`), `sys/resource.h` (`IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES`, `IOPOL_MATERIALIZE_DATALESS_FILES_OFF`), `sys/attr.h` (`ATTR_DIR_ENTRYCOUNT`), `sys/stat.h` (`SF_DATALESS`), `IOKit/storage/IOStorageDeviceCharacteristics.h` (`kIOPropertyMediumTypeKey`), `XCTest.framework/Headers/XCTMetric.h` and `XCTMetric+UIAutomation.h` (`XCTOSSignpostMetric`, `XCTApplicationLaunchMetric`, `XCTMemoryMetric`, `XCTHitchMetric` macOS 26+).
- Local man pages: getfsstat(2) (`MNT_NOWAIT` semantics), getattrlist(2) (`ATTR_DIR_ENTRYCOUNT` cost note), setiopolicy_np(3), open(2) (`EDEADLK` for dataless directories); `memory_pressure` usage; `ioreg` (Medium Type, IOPowerManagement); `pmset -g` (disksleep 10).
- Local benchmarks (research machine: the reference Mac, Apple silicon, macOS 27.0, APFS): scripts `scratchpad/bench/cap.swift` (volume capacity key costs), `mem.swift` (model memory per item, bulk vs URL enumeration), `sort.swift` (natural sort cost), `cnt.c` (`ATTR_DIR_ENTRYCOUNT` cost).
