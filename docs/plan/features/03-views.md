[← PLAN.md](../../../PLAN.md) · Feature specification, part of PLAN.md §6

> **Precedence:** the decision log (PLAN.md §5.9) overrides the catalogs (appendices A–C), and both override this file. Where this file conflicts with a decision, the decision applies.

### 6.3 Views, layouts, columns, sorting, grouping, filtering, selection and visual states

This area specifies how a folder's contents are presented and selected: the eight Windows layouts and continuous zoom, Compact view, the Details column system (default columns per folder type, Choose Details, sizing, formatting), inline folder expansion in Details (Mac addition), sorting (natural order, folders on top, multi-level), grouping and column-header filters with the exact bucket definitions of Appendix C §C.3, per-folder view memory with folder type templates and the View Options panel (⌘J), the Show/hide toggles, the View-tab rows of the Settings window, visual states (hidden, cut, selection, hover, focus, drop target), thumbnails, icons and overlays, info tips, selection mechanics, empty and loading states, refresh, and the performance, I/O and memory budgets that make all of this work on 100,000-item folders, sleeping disks and slow network shares. Behaviour follows Windows File Explorer; presentation follows macOS. The decision log (D-01, D-02, D-04, D-08, D-10, D-12, D-14, D-15, D-22, D-27) overrides the research where they differ. Commands are referenced by Command ID (Appendix A), settings by key (Appendix B), properties, buckets and formats by key and section (Appendix C). Features whose topic belongs to another area are listed as one-line cross-references.

| ID | Name | Priority | Feasibility | Owner package |
|---|---|---|---|---|
| VIEW-001 | Layout model (eight layouts, per folder) | P0 | full | ExplorerBrowserUI |
| VIEW-002 | Extra large icons | P0 | full | ExplorerBrowserUI |
| VIEW-003 | Large icons | P0 | full | ExplorerBrowserUI |
| VIEW-004 | Medium icons | P0 | full | ExplorerBrowserUI |
| VIEW-005 | Small icons | P1 | full | ExplorerBrowserUI |
| VIEW-006 | List | P1 | full | ExplorerBrowserUI |
| VIEW-007 | Details | P0 | full | ExplorerBrowserUI |
| VIEW-008 | Tiles | P1 | full | ExplorerBrowserUI |
| VIEW-009 | Content | P1 | full | ExplorerBrowserUI |
| VIEW-010 | Layout keyboard shortcuts | P0 | full | ExplorerCore |
| VIEW-011 | Continuous icon zoom (⌘-scroll, pinch, ⌘+/⌘−) | P1 | full | ExplorerBrowserUI |
| VIEW-012 | Compact view | P1 | full | ExplorerDesign |
| VIEW-013 | Status bar layout buttons | — | — | → PANE-103 (panes area) |
| VIEW-014 | Icon label layout and truncation | P1 | full | ExplorerBrowserUI |
| VIEW-015 | Auto arrange / Align icons to grid | P2 | n/a | docs |
| VIEW-016 | Gallery layout | — | — | → PANE-057 (panes area) |
| VIEW-017 | Drive tiles with capacity bar | — | — | → DEV-002 (devices area) |
| VIEW-020 | Default columns per folder type | P0 | full | ExplorerCore |
| VIEW-021 | Column header context menu | P0 | full | ExplorerBrowserUI |
| VIEW-022 | Choose Details sheet | P0 | full | ExplorerDialogsUI |
| VIEW-023 | Property/column catalog and Mac data sources | P1 | partial | ExplorerCore |
| VIEW-024 | Reorder columns by dragging | P0 | full | ExplorerBrowserUI |
| VIEW-025 | Resize columns | P0 | full | ExplorerBrowserUI |
| VIEW-026 | Size Column to Fit / Size All Columns to Fit | P1 | full | ExplorerBrowserUI |
| VIEW-027 | Column value formatting | P0 | full | ExplorerCore |
| VIEW-028 | Name column specifics | P0 | full | ExplorerBrowserUI |
| VIEW-029 | Folder and package sizes in the Size column | P2 | full | ExplorerFileSystem |
| VIEW-030 | Ribbon "Current view" group (Windows 10) | P2 | full | ExplorerCore |
| VIEW-040 | Header-click sorting with sort indicator | P0 | full | ExplorerBrowserUI |
| VIEW-041 | Sort By menu | P0 | full | ExplorerCommands |
| VIEW-042 | Multi-level sort (⇧-click header) | P2 | full | ExplorerBrowserUI |
| VIEW-043 | Natural (logical) sort order | P0 | full | ExplorerCore |
| VIEW-044 | Folders-first rule | P0 | full | ExplorerCore |
| VIEW-045 | Sort in non-Details layouts | P0 | full | ExplorerModel |
| VIEW-046 | Tie-breaking, missing values, collation | P1 | full | ExplorerCore |
| VIEW-047 | Option: turn off numerical sorting | P2 | full | ExplorerCore |
| VIEW-050 | Group By menu | P0 | full | ExplorerCommands |
| VIEW-051 | Group headers | P0 | full | ExplorerBrowserUI |
| VIEW-052 | Collapse / expand groups | P1 | full | ExplorerBrowserUI |
| VIEW-053 | Name group ranges | P1 | full | ExplorerCore |
| VIEW-054 | Date group buckets | P0 | full | ExplorerCore |
| VIEW-055 | Size group buckets | P1 | full | ExplorerCore |
| VIEW-056 | Type and other value groups | P1 | full | ExplorerCore |
| VIEW-057 | Grouping in every layout | P1 | full | ExplorerBrowserUI |
| VIEW-058 | Downloads grouped by Date modified by default | P1 | full | ExplorerCore |
| VIEW-059 | Library arrangement ("Arrange by") | — | — | → DEV-110 (devices area) |
| VIEW-060 | Column-header filter drop-down | P1 | full | ExplorerBrowserUI |
| VIEW-061 | Name filter ranges | P1 | full | ExplorerCore |
| VIEW-062 | Date filter (calendar + buckets) | P1 | full | ExplorerBrowserUI |
| VIEW-063 | Size filter buckets | P1 | full | ExplorerCore |
| VIEW-064 | Type and other value filters | P1 | full | ExplorerCore |
| VIEW-065 | Filter combination, indicator, clearing, lifetime | P1 | full | ExplorerModel |
| VIEW-070 | Per-folder view memory | P0 | full | ExplorerStores |
| VIEW-071 | Folder type templates | P1 | full | ExplorerCore |
| VIEW-072 | Automatic folder type detection | P1 | full | ExplorerCore |
| VIEW-073 | "Optimize this folder for" and "Also apply this template to all subfolders" | P1 | full | ExplorerCore |
| VIEW-074 | Apply to Folders | P1 | full | ExplorerCommands |
| VIEW-075 | Reset Folders | P1 | full | ExplorerCommands |
| VIEW-076 | Global vs per-folder state | P0 | full | ExplorerModel |
| VIEW-077 | Special location default views | P1 | partial | ExplorerCore |
| VIEW-080 | Show ▸ Navigation pane | — | — | → PANE-001 (panes area) |
| VIEW-081 | Show ▸ Details pane | — | — | → PANE-069 (panes area) |
| VIEW-082 | Show ▸ Preview pane | — | — | → PANE-081 (panes area) |
| VIEW-083 | Show ▸ Item check boxes | P1 | full | ExplorerCommands |
| VIEW-084 | Show ▸ File name extensions | P0 | full | ExplorerCommands |
| VIEW-085 | Show ▸ Hidden items | P0 | full | ExplorerModel |
| VIEW-086 | Hide selected items | P1 | full | ExplorerCommands |
| VIEW-087 | Status bar contents | — | — | → PANE-102 (panes area) |
| VIEW-090 | Open File Explorer to | — | — | → NAV-120 (navigation area) |
| VIEW-091 | Browse folders (same window / own window) | — | — | → TAB-033 (tabs area) |
| VIEW-092 | Click items as follows (single / double click) | P1 | full | ExplorerBrowserUI |
| VIEW-093 | Privacy: Show recently used files | — | — | → PANE-050 (panes area) |
| VIEW-094 | Privacy: Show frequently used folders | — | — | → PANE-050 (panes area) |
| VIEW-095 | Privacy: Show files from Office.com / account-based insights | — | — | → PANE-050 (panes area) |
| VIEW-096 | Clear File Explorer history | — | — | → NAV-064 (navigation area) |
| VIEW-097 | Folder Options shell = Settings window | P0 | full | ExplorerDialogsUI |
| VIEW-100 | Always show icons, never thumbnails | P1 | full | ExplorerPreview |
| VIEW-101 | Always show menus | P2 | n/a | docs |
| VIEW-102 | Decrease space between items (compact view) | P1 | full | ExplorerDialogsUI |
| VIEW-103 | Display file icon on thumbnails | P2 | full | ExplorerDesign |
| VIEW-104 | Display file size information in folder tips | P2 | full | ExplorerBrowserUI |
| VIEW-105 | Display the full path in the title bar | — | — | → NAV-110 (navigation area) |
| VIEW-106 | Hidden files and folders (radio) | P0 | full | ExplorerDialogsUI |
| VIEW-107 | Hide empty drives | — | — | → DEV-005 (devices area) |
| VIEW-108 | Hide extensions for known file types | P0 | full | ExplorerCore |
| VIEW-109 | Hide folder merge conflicts | — | — | → OPS-062 (operations area) |
| VIEW-110 | Hide protected operating system files (Recommended) | P1 | full | ExplorerFileSystem |
| VIEW-111 | Launch folder windows in a separate process | — | — | → TAB-057 (tabs area) |
| VIEW-112 | Restore previous folder windows at logon | — | — | → TAB-070 (tabs area) |
| VIEW-113 | Show drive letters | P2 | partial | ExplorerSystem |
| VIEW-114 | Show compressed or encrypted files in color | P2 | partial | ExplorerDesign |
| VIEW-115 | Show pop-up description for items | P1 | full | ExplorerBrowserUI |
| VIEW-116 | Show preview handlers in preview pane | — | — | → PANE-096 (panes area) |
| VIEW-117 | Show status bar | — | — | → PANE-100 (panes area) |
| VIEW-118 | Show sync provider notifications | P2 | n/a | docs |
| VIEW-119 | Use check boxes to select items | P1 | full | ExplorerDialogsUI |
| VIEW-120 | Use Sharing Wizard (Recommended) | P2 | n/a | docs |
| VIEW-121 | When typing into list view | — | — | → VIEW-187 (this area) + SRCH-006 (search area) |
| VIEW-122 | Navigation pane: Always show availability status | — | — | → PANE-016 (panes area) |
| VIEW-123 | Navigation pane: Expand to open folder | — | — | → PANE-020 (panes area) |
| VIEW-124 | Navigation pane: Show all folders | — | — | → PANE-013 (panes area) |
| VIEW-125 | Navigation pane: Show libraries | — | — | → PANE-011 (panes area) |
| VIEW-126 | Navigation pane: Show network | — | — | → PANE-017 (panes area) |
| VIEW-127 | Navigation pane: Show This PC | — | — | → PANE-017 (panes area) |
| VIEW-128 | Keep all legacy Advanced settings | P1 | full | ExplorerDialogsUI |
| VIEW-135 | Search tab: Don't use the index when searching in file folders for system files | — | — | → SRCH-070 (search area) |
| VIEW-136 | Search tab: Include system directories | — | — | → SRCH-067 (search area) |
| VIEW-137 | Search tab: Include compressed files (ZIP, CAB…) | — | — | → SRCH-068 (search area) |
| VIEW-138 | Search tab: Always search file names and contents | — | — | → SRCH-066 (search area) |
| VIEW-140 | Hidden items drawn semi-transparent | P0 | full | ExplorerDesign |
| VIEW-141 | Cut items drawn semi-transparent | P0 | full | ExplorerModel |
| VIEW-142 | Selection highlight (active / inactive) | P0 | full | ExplorerDesign |
| VIEW-143 | Hover highlight | P1 | full | ExplorerBrowserUI |
| VIEW-144 | Keyboard focus ring | P1 | full | ExplorerBrowserUI |
| VIEW-145 | Drop-target highlight | P1 | full | ExplorerBrowserUI |
| VIEW-146 | Dark mode, accent color, accessibility display options | P0 | full | ExplorerDesign |
| VIEW-150 | File type icons | P0 | full | ExplorerPreview |
| VIEW-151 | Image thumbnails | P0 | full | ExplorerPreview |
| VIEW-152 | Video thumbnails | P0 | full | ExplorerPreview |
| VIEW-153 | PDF and document thumbnails | P0 | full | ExplorerPreview |
| VIEW-154 | Other thumbnail formats | P1 | partial | ExplorerPreview |
| VIEW-155 | Folder thumbnails with contents preview | P1 | full | ExplorerPreview |
| VIEW-156 | Custom folder picture and folder icon | — | — | → PANE-139 (panes area) |
| VIEW-157 | Thumbnail pipeline, cache and placeholders | P0 | full | ExplorerPreview |
| VIEW-158 | Thumbnails on network, removable and cloud locations | P1 | partial | ExplorerPreview |
| VIEW-159 | 3D model thumbnails (STL, 3MF) | P1 | full | ExplorerPreview |
| VIEW-160 | Alias and symbolic link arrow overlay | P0 | full | ExplorerPreview + ExplorerDesign |
| VIEW-161 | Sync / availability status overlays and Status column | — | — | → DEV-062 (devices area) |
| VIEW-162 | Shared overlay | — | — | → DEV-070 (devices area) |
| VIEW-163 | Lock / encrypted / compressed overlays | P2 | partial | ExplorerDesign |
| VIEW-164 | Mac-specific badges (quarantine, broken link, tags) | P2 | full | ExplorerDesign |
| VIEW-165 | Overlay positions and priority | P1 | full | ExplorerDesign |
| VIEW-170 | File info tips | P1 | full | ExplorerBrowserUI |
| VIEW-171 | Folder info tips | P1 | full | ExplorerBrowserUI |
| VIEW-172 | Volume info tips | P2 | full | ExplorerBrowserUI |
| VIEW-173 | Truncated-name tooltip | P1 | full | ExplorerBrowserUI |
| VIEW-180 | Click / click on empty space | P0 | full | ExplorerBrowserUI |
| VIEW-181 | ⌘-click toggle | P0 | full | ExplorerBrowserUI |
| VIEW-182 | ⇧-click range, ⌘⇧-click additive range | P0 | full | ExplorerBrowserUI |
| VIEW-183 | Rubber-band (marquee) selection | P0 | full | ExplorerBrowserUI |
| VIEW-184 | Keyboard navigation per layout | P0 | full | ExplorerBrowserUI |
| VIEW-185 | ⇧+arrow range extension and anchor | P0 | full | ExplorerBrowserUI |
| VIEW-186 | Focus-only move (⌥+arrows) and ⌥Space | P1 | full | ExplorerBrowserUI |
| VIEW-187 | Type-ahead selection | P0 | full | ExplorerBrowserUI |
| VIEW-188 | Select All | P0 | full | ExplorerModel |
| VIEW-189 | Select None | P0 | full | ExplorerModel |
| VIEW-190 | Invert Selection | P1 | full | ExplorerModel |
| VIEW-191 | Check-box selection and header "select all" box | P1 | full | ExplorerBrowserUI |
| VIEW-192 | Secondary-click selection semantics | P0 | full | ExplorerBrowserUI |
| VIEW-193 | Selection persistence | P0 | full | ExplorerModel |
| VIEW-194 | Selection feedback (count, size, announcements) | P0 | full | ExplorerModel |
| VIEW-195 | Open the selection (double-click / Return) | P0 | full | ExplorerCommands |
| VIEW-200 | "This folder is empty." | P0 | full | ExplorerBrowserUI |
| VIEW-201 | "No items match your search." | P1 | full | ExplorerBrowserUI |
| VIEW-202 | "Working on it…" loading state | P1 | full | ExplorerModel |
| VIEW-203 | Refresh | P0 | full | ExplorerCommands |
| VIEW-204 | Automatic refresh on file system changes | P0 | full | ExplorerFileSystem |
| VIEW-205 | Large-folder performance and virtualization | P0 | full | ExplorerFileSystem |
| VIEW-206 | Inaccessible / unavailable folder states | P0 | full | ExplorerBrowserUI |
| VIEW-210 | Finder tags in views | P2 | full | ExplorerDesign |
| VIEW-211 | Optional Finder-style extras | P2 | partial | ExplorerBrowserUI |
| VIEW-212 | Use Finder's hidden-files / extensions preferences | P2 | full | ExplorerStores |
| VIEWS-G220 | Setting "Enable window preloading for faster launch times" | P1 | full | App |
| VIEWS-G221 | Prewarmed hidden window and warm caches | P1 | full | App |
| VIEWS-G222 | Launch and window-open time budgets | P0 | full | App |
| VIEWS-G230 | Disclosure triangles in Details | P1 | full | ExplorerBrowserUI |
| VIEWS-G231 | Expand / collapse with keyboard and mouse | P1 | full | ExplorerBrowserUI |
| VIEWS-G232 | Recursive expansion with limits | P2 | full | ExplorerModel |
| VIEWS-G233 | Lazy child enumeration, placeholders, live updates | P1 | full | ExplorerModel |
| VIEWS-G234 | Sorting, grouping, filtering and type-ahead per level | P1 | full | ExplorerModel |
| VIEWS-G235 | Selection across levels and operation normalization | P1 | full | ExplorerModel |
| VIEWS-G236 | Drag and drop onto expanded rows | P1 | full | ExplorerBrowserUI |
| VIEWS-G237 | Expansion state memory | P2 | full | ExplorerStores |
| VIEWS-G240 | View Options panel (⌘J) | P1 | full | ExplorerDialogsUI |
| VIEWS-G241 | Text size per layout family and accessibility text size | P1 | full | ExplorerDesign |
| VIEWS-G242 | Show item info | P2 | full | ExplorerBrowserUI |
| VIEWS-G243 | Show icon preview (per folder) vs global veto | P2 | full | ExplorerCore |
| VIEWS-G244 | Label position (Bottom / Right) | P2 | full | ExplorerBrowserUI |
| VIEWS-G245 | Grid spacing | P2 | full | ExplorerBrowserUI |
| VIEWS-G246 | Icon-view background | P2 | full | ExplorerBrowserUI |
| VIEWS-G247 | Use relative dates | P2 | full | ExplorerCore |
| VIEWS-G248 | Always open in this view (pinned folder view) | P2 | full | ExplorerStores |
| VIEWS-G249 | Use as Defaults / Restore to Defaults / Apply to Sub-folders | P1 | full | ExplorerCommands |
| VIEWS-G250 | Show Library Folder | P2 | full | ExplorerDialogsUI |
| VIEWS-G251 | Details icon size (small / large) | P2 | full | ExplorerBrowserUI |
| VIEWS-G252 | Calculate all sizes (per folder) | P2 | full | ExplorerDialogsUI |
| VIEWS-G253 | Scope matrix and resolution order | P1 | full | ExplorerCore |
| VIEWS-G260 | No-wake-up I/O policy | P0 | full | ExplorerSystem |
| VIEWS-G261 | Volume capacity cache and refresh triggers | P1 | full | ExplorerSystem |
| VIEWS-G262 | Lazy expansion on sleeping, slow or network volumes | P1 | full | ExplorerSystem |
| VIEWS-G263 | "Waking disk…" / slow-volume state | P1 | full | ExplorerModel |
| VIEWS-G264 | Automount and unreachable-server safety | P0 | full | ExplorerSystem |
| VIEWS-G265 | I/O audit test ("zero wake-ups") | P1 | full | ExplorerFileSystem |
| VIEWS-G270 | Volume performance classes | P1 | full | ExplorerSystem |
| VIEWS-G271 | Metadata tiers and loading policy | P0 | full | ExplorerFileSystem |
| VIEWS-G272 | Visible-rows-only loading, prefetch and cancellation | P0 | full | ExplorerModel |
| VIEWS-G273 | Defaults on network and slow volumes | P1 | full | ExplorerModel |
| VIEWS-G274 | Dataless (cloud) files are never materialized by view code | P0 | full | ExplorerFileSystem |
| VIEWS-G275 | `FileSystemAccess` layer and latency-injected tests | P1 | full | ExplorerFileSystem |
| VIEWS-G280 | Item model memory layout and per-item budget | P0 | full | ExplorerCore |
| VIEWS-G281 | Model budget across tabs, shared directory models | P0 | full | ExplorerModel |
| VIEWS-G282 | Thumbnail and icon caches with byte limits | P0 | full | ExplorerPreview |
| VIEWS-G283 | Release of off-screen tab views | P1 | full | ExplorerBrowserUI |
| VIEWS-G284 | Memory-pressure handling | P1 | full | ExplorerModel |
| VIEWS-G285 | Signpost instrumentation and performance HUD | P1 | full | ExplorerCore |
| VIEWS-G286 | Performance baselines and CI budget checks | P0 | full | App |

#### Layouts and zoom

**VIEW-001 · Layout model (eight layouts, per folder)** — `P0` · `full` · owner: ExplorerBrowserUI(BrowserViewController)
- Behaviour: Exactly eight layouts, always in this order: Extra Large Icons, Large Icons, Medium Icons, Small Icons, List, Details, Tiles, Content (de: Extra große Symbole, Große Symbole, Mittelgroße Symbole, Kleine Symbole, Liste, Details, Kacheln, Inhalt). They form one radio group: exactly one is checked in the View menu, in the command bar View ▾ and in the background context menu View ▸. The layout is stored per folder (VIEW-070); a folder without a record uses its template's layout (VIEW-071). Switching layout is instant (no re-enumeration) and keeps the selection, the focused item, the sort, grouping and filters; afterwards the first selected item (else the scroll anchor) is scrolled into view. There is no Columns (Miller) layout (D-15).
- Mac implementation: `ViewSettings.layout: ViewLayout` (`extraLargeIcons, largeIcons, mediumIcons, smallIcons, list, details, tiles, content`) plus `iconSize` (B.4.1). `BrowserViewController` hosts either `DetailsViewController` (`NSOutlineView`, VIEWS-G230) or `IconGridViewController` (`NSCollectionView` with custom `NSCollectionViewLayout`s: icon grid, row-major Small icons flow, column-major List flow, tile grid, content rows). Both render the same immutable snapshot of item IDs produced by `FolderContents` (ExplorerModel), so switching swaps only the view. Commands `view.layoutExtraLargeIcons` … `view.layoutContent` (kind toggle, radio group), container `view.layoutMenu`; SF Symbols from Appendix A.
- Notes: Windows models the icon layouts as one mode at different icon sizes (FOLDERVIEWMODE + icon size); MacExplorer does the same through `iconSize` (VIEW-011). Depends on VIEW-070, VIEW-071, VIEW-193.

**VIEW-002 · Extra large icons** — `P0` · `full` · owner: ExplorerBrowserUI(IconGridViewController)
- Behaviour: Grid of 256 pt icons or thumbnails, label centred under the icon (at most two lines, VIEW-014), items flow left to right and wrap, vertical scrolling. Images, videos, PDFs and documents show thumbnails (VIEW-151…VIEW-154), folders show a contents preview (VIEW-155). Selection draws a rounded rectangle behind the icon and a pill behind the label (VIEW-142). Shortcut `⌃⇧1` (Finder preset additionally `⌘4`).
- Mac implementation: `view.layoutExtraLargeIcons`; `iconSize` preset 256. Thumbnails requested from `ThumbnailService` at 256 pt × `window.backingScaleFactor` with `representationTypes: .thumbnail`, falling back to the icon (VIEW-157).
- Notes: VIEW-011 bands: sizes 192–256 check this layout.

**VIEW-003 · Large icons** — `P0` · `full` · owner: ExplorerBrowserUI(IconGridViewController)
- Behaviour: As VIEW-002 with 96 pt icons. Default layout of the Pictures, Videos, Network, network host and Libraries templates (B.4.2). One of the two status bar layout buttons (PANE-103). Shortcut `⌃⇧2` (Finder preset additionally `⌘1`).
- Mac implementation: `view.layoutLargeIcons`; `iconSize` preset 96; band 80–176 (B.4.1).
- Notes: —

**VIEW-004 · Medium icons** — `P0` · `full` · owner: ExplorerBrowserUI(IconGridViewController)
- Behaviour: As VIEW-002 with 48 pt icons; the smallest icon layout that shows thumbnails. Shortcut `⌃⇧3`.
- Mac implementation: `view.layoutMediumIcons`; `iconSize` preset 48; band 32–72; thumbnails requested at 48 pt × scale.
- Notes: —

**VIEW-005 · Small icons** — `P1` · `full` · owner: ExplorerBrowserUI(SmallIconsLayout)
- Behaviour: 16 pt type icons, never thumbnails; single-line label to the right of the icon, truncated per VIEW-014; fixed-width cells flowing left to right, then wrapping (row-major), vertical scrolling. The full name of a truncated label appears as a tooltip (VIEW-173). Shortcut `⌃⇧4`.
- Mac implementation: `view.layoutSmallIcons`; custom row-major `NSCollectionViewLayout`; icons from `IconService` (`NSWorkspace.icon(for: UTType)` cached per UTType × size × appearance; `icon(forFile:)` only for items that can carry custom icons, VIEW-150). Band: `iconSize` < 32 (drawn at 16 pt, B.4.1).
- Notes: Looks like List but flows row-major; List is column-major (VIEW-006).

**VIEW-006 · List** — `P1` · `full` · owner: ExplorerBrowserUI(ListLayout)
- Behaviour: 16 pt icons with single-line names flowing top to bottom in columns (column-major) with **horizontal** scrolling only. The number of rows per column follows the visible height; each column is as wide as its widest label plus icon and padding, capped at 360 pt (longer names truncate per VIEW-014). Vertical mouse-wheel and trackpad deltas scroll horizontally. `↑`/`↓` move within a column, `←`/`→` jump to the same row of the neighbouring column (VIEW-184). With grouping, every group starts a new column headed by its group header (VIEW-057). Shortcut `⌃⇧5` (Finder preset additionally `⌘3`).
- Mac implementation: `view.layoutList`; custom column-major `NSCollectionViewLayout`; the enclosing `NSScrollView` has only a horizontal scroller; `scrollWheel(with:)` maps `scrollingDeltaY` to horizontal offset (including `hasPreciseScrollingDeltas` trackpad deltas).
- Notes: The 360 pt cap is a tunable layout constant (Windows caps column width too; its exact value is not documented).

**VIEW-007 · Details** — `P0` · `full` · owner: ExplorerBrowserUI(DetailsViewController)
- Behaviour: A table with column headers: Name (16 pt icon + name, VIEW-028) first, then the columns of the folder's view (VIEW-020). Full-row selection: a click anywhere on a row selects it; a drag that starts on the empty part of a row starts a rubber band (VIEW-183). Sort indicator in the active header (VIEW-040), filter ▾ on header hover (VIEW-060), resizable, reorderable and choosable columns (VIEW-021…VIEW-026), group header rows (VIEW-051), optional disclosure triangles (VIEWS-G230). Default layout of General items, Documents, Music, Downloads, Trash, search results, tag views and archives. No alternating row colours unless enabled. Shortcut `⌃⇧6` (Finder preset additionally `⌘2`).
- Mac implementation: `view.layoutDetails`; view-based `NSOutlineView` (VIEWS-G230; with triangles off every item is a root-level leaf and it behaves as a plain table), `style = .fullWidth`, fixed row height from the text metrics (VIEW-012, VIEWS-G241), `usesAlternatingRowBackgroundColors` bound to `view.details.alternatingRows` (default false). One `NSTableColumn` per property key with `sortDescriptorPrototype` from the descriptor's default direction (Appendix C `S·G·F`). Row icon 16 or 32 pt (VIEWS-G251).
- Notes: Mac header look: the sort indicator sits at the trailing edge of the header cell (HIG) instead of Windows' top-centre chevron. Plan §4.2 names `NSTableView`; `NSOutlineView` is its subclass and is required by VIEWS-G230 (see Open issues).

**VIEW-008 · Tiles** — `P1` · `full` · owner: ExplorerBrowserUI(TilesLayout)
- Behaviour: Grid of tiles: a 48 pt icon or thumbnail on the left, the name on line 1 and up to two property lines from Appendix C §C.2.4 (column "Tiles lines"): any file `type`, `size` ("Text Document", "12.0 KB"); image `dimensions`, `size`; audio `artist`, `album`; video `duration`, `dimensions`; folder `type` (+ `itemCount` with Show item info); alias `type`, `linkTarget`; volume: capacity bar + "123 GB free of 465 GB" / „123 GB frei von 465 GB“. Empty values are omitted without leaving a gap. Default layout of This Mac. Shortcut `⌃⇧7`.
- Mac implementation: `view.layoutTiles`; `NSCollectionView` grid, tile size ≈ 260 × 56 pt at the default text size (scaled by VIEWS-G241). Secondary lines in `secondaryLabelColor`, 11 pt at default size (plan §5.3). T2/T3 values load lazily for visible tiles (VIEWS-G272) and fade in without re-layout.
- Notes: Windows takes the lines from `PropList.TileInfo`; the per-type lists of Appendix C replace it.

**VIEW-009 · Content** — `P1` · `full` · owner: ExplorerBrowserUI(ContentLayout)
- Behaviour: A single column of rows separated by thin lines. Each row: a **32 pt** icon or thumbnail (plan §5.3 "Content 32"), vertically centred, 8 pt from the leading edge; 8 pt to its right the name (13 pt) with up to two "left" lines of Appendix C §C.2.4 under it; a right-hand block with up to two "right" lines as labelled values ("Date modified: 25.09.2026 14:03", "Size: 12.0 KB" / „Änderungsdatum: 25.09.2026 14:03“, „Größe: 12,0 KB“). Left and right lines are 11 pt in `secondaryLabelColor` (plan §5.3). Row height at the default text size (13 pt, 100 %): **56 pt** = name line 16 pt + 2 × 13 pt secondary lines + 2 × 7 pt vertical padding. All rows of a view have the same height; an item with fewer lines leaves the remaining lines empty. When the row is narrower than 480 pt the right block moves under the left lines and the row grows by two secondary lines to **82 pt**. Search results add a match snippet line (SRCH-024) and grow by one secondary line: **69 pt**, 95 pt when narrow. Shortcut `⌃⇧8`.
- Mac implementation: `view.layoutContent`; list-style `NSCollectionView` section (or `NSTableView` variant) with `NSColor.separatorColor` separators; labels are the localized property titles (`property.<key>.title`) followed by ": ". Row height = `ceil(nameLineHeight + n × secondaryLineHeight) + 2 × 7` with n = 2, 3 (snippet), 4 (narrow) or 5 (narrow with snippet) and line heights from `NSLayoutManager().defaultLineHeight(for:)` (16 pt for the 13 pt name font, 13 pt for the 11 pt secondary font), so Text size (VIEWS-G241) scales the row; the icon stays 32 pt.
- Notes: Windows draws the Content icon at about 48 px; the binding plan §5.3 value (32 pt) is used instead, and the row height follows from the text metrics.

**VIEW-010 · Layout keyboard shortcuts** — `P0` · `full` · owner: ExplorerCore(CommandCatalog)
- Behaviour: Windows preset: `⌃⇧1` Extra Large Icons, `⌃⇧2` Large Icons, `⌃⇧3` Medium Icons, `⌃⇧4` Small Icons, `⌃⇧5` List, `⌃⇧6` Details, `⌃⇧7` Tiles, `⌃⇧8` Content (Windows Ctrl+Shift+1…8 with the literal Control key). Finder-compatible preset: additionally `⌘1` Large Icons, `⌘2` Details, `⌘3` List, `⌘4` Extra Large Icons, and `⌘1`…`⌘9` no longer select tabs. The shortcuts act on the frontmost browser tab and are shown in the View menu.
- Mac implementation: Menu key equivalents of `view.layout*` from `KeyBindingPreset.windows` / `.finder` (`keyboard.preset`, Appendix A §1.2); positional fallback for digit bindings on layouts such as AZERTY (Appendix A rule 14); user overrides in `KeyBindings.json`.
- Notes: `⇧⌘3/4/5/6/7` are system screenshot keys and `⌘1…⌘9` are tab selection (Windows Ctrl+1…9), so `⇧⌘digit` is impossible; the research proposal `⌃⌘1…8` is superseded because `⌃⌘digit` is Group By (Appendix A §7 row 1).

**VIEW-011 · Continuous icon zoom (⌘-scroll, pinch, ⌘+/⌘−)** — `P1` · `full` · owner: ExplorerBrowserUI(ZoomController)
- Behaviour: `⌘`+scroll wheel, trackpad pinch, `view.zoomIn` and `view.zoomOut` change the icon size in steps of the table 16, 20, 24, 32, 40, 48, 56, 64, 72, 80, 96, 112, 128, 144, 160, 176, 192, 208, 224, 240, 256 pt. Zooming out below 16 steps through the layouts List → Details → Tiles → Content; zooming in from Content goes back Tiles → Details → List → Small icons (16). Zoom in at 256 and zoom out in Content do nothing (the menu items are disabled). The View menu checks the icon layout whose band contains the size: Small icons < 32 (drawn at 16), Medium 32–72, Large 80–176, Extra large 192–256; choosing a layout from a menu sets its preset size (16/48/96/256). `view.zoomActualSize` (`⌘0`) sets the preset size of the checked icon layout and is disabled in List, Details, Tiles and Content. The item under the pointer (keyboard zoom: the focused item) keeps its screen position. The size is saved per folder (`iconSize`, a preset field). In Gallery the same gestures change the row height (PANE-061).
- Mac implementation: `scrollWheel(with:)` override in the document view when `event.modifierFlags.contains(.command)`; trackpad deltas (`hasPreciseScrollingDeltas`) are accumulated and every 10 points of accumulated delta make one step; pinch via `magnify(with:)`. Key bindings: `view.zoomIn` `⌘+` (hidden `⌘=`, `⌘ Num+`), `view.zoomOut` `⌘−` (`⌘ Num−`), `view.zoomActualSize` `⌘0`. Optional status bar slider: `view.statusBar.iconSizeSlider` (default false), toggled by `view.statusBarZoomSlider`.
- Notes: `⌃`+scroll is not used because it is Accessibility Zoom when enabled. Steps 20 and 24 fall into the Small icons band, which B.4.1 draws at 16 pt (see Open issues). The definition of `view.zoomActualSize` is made here because the catalog gives no semantics (see Open issues).

**VIEW-012 · Compact view** — `P1` · `full` · owner: ExplorerDesign(Theme)
- Behaviour: One global switch (not per folder), default off: "Compact View" / „Kompaktansicht“. On: Details rows shrink from 24 pt to 20 pt at the default text size, grid inter-item spacing and label padding shrink, the navigation pane uses the small row size. The change applies immediately to every window. Same setting as VIEW-102.
- Mac implementation: Key `view.compactView` (Bool, false); command `view.compact` in the View menu, the command bar View ▾ and the background context menu View ▸. Row height = `ceil(lineHeight + 2 × padding)` with the normal or compact padding (VIEWS-G241); grid base spacing multiplied by the per-folder grid spacing factor (VIEWS-G245); sidebar `NSOutlineView.rowSizeStyle` `.small` vs `.default`.
- Notes: Default off matches the spacious Windows 11 look; TAB-056 refers to the same toggle.

**VIEW-013 · Status bar layout buttons** — → specified in the panes area (PANE): PANE-103

**VIEW-014 · Icon label layout and truncation** — `P1` · `full` · owner: ExplorerBrowserUI(IconGridItemView)
- Behaviour: Medium, Large and Extra large icons (label position Bottom): labels wrap to at most two lines, then are truncated with "…". With `view.truncateInMiddle` on (default) the last visible line is truncated in the middle so the extension stays visible; off gives Windows' end truncation. When exactly one item is selected, its label expands to the full name and is drawn above neighbouring items. Small icons, List, Details, Tiles and Content names use one line with the same truncation rule. Extensions are omitted only when extensions are hidden (VIEW-108). Label position Right follows VIEWS-G244.
- Mac implementation: `NSTextField` with `maximumNumberOfLines = 2` and `lineBreakMode = .byTruncatingMiddle` / `.byTruncatingTail` from `view.truncateInMiddle`; the expanded label sets `maximumNumberOfLines = 0` and raises the item's `zIndex`.
- Notes: Middle truncation is a deliberate Mac adaptation (Settings ▸ View ▸ Sorting and formats "Shorten long names in the middle").

**VIEW-015 · Auto arrange / Align icons to grid** — `P2` · `n/a` · owner: docs(FEATURES.md)
- Behaviour: Not offered. Folder views are always auto-arranged in sort order, as Windows folder windows have been since Windows 7; free icon positioning does not exist. Windows' "Auto arrange icons" / "Align icons to grid" exist only on the Windows desktop.
- Mac implementation: none; `docs/FEATURES.md` lists it as not applicable with the alternative: the macOS desktop stays with Finder, whose own View ▸ Clean Up / Sort By arrange desktop icons.
- Notes: Reason: MacExplorer does not draw the desktop (plan §1.2).

**VIEW-016 · Gallery layout** — → specified in the panes area (PANE): PANE-057

**VIEW-017 · Drive tiles with capacity bar** — → specified in the devices area (DEV): DEV-002

#### Inline folder expansion in Details (Mac addition)

Scope decision: in scope as a purely additive Mac adaptation of the Windows Details layout. Double-click, `↩` and `⌘↓` still navigate into a folder, `⌫`/`⌘[` still go back, and `view.details.disclosureTriangles` off gives exactly the flat Windows Details view.

**VIEWS-G230 · Disclosure triangles in Details** — `P1` · `full` · owner: ExplorerBrowserUI(DetailsViewController)
- Behaviour: With "Show disclosure triangles in Details view" / „Aufklapppfeile in der Detailansicht anzeigen“ on (default), folder rows in Details show a disclosure chevron left of the icon; expanding shows the folder's children indented below it. Expandable: directories that are not packages; unreadable folders (they expand to one inline error row, VIEWS-G233). Not expandable: packages, aliases, symbolic links. Triangles appear in real folders on any volume, in the Trash and inside archives browsed as folders; search results, tag views, This Mac, Network, Home and Gallery stay flat. With grouping, group headers are root rows and their members are children; folders inside groups keep their triangles; collapsing a group is an outline collapse (VIEW-052). Order in a row with check boxes: chevron, check box, icon, name. Clicking the chevron never changes the selection.
- Mac implementation: `DetailsViewController` uses `NSOutlineView` from the start: `outlineTableColumn` = Name, `indentationPerLevel = 16`, `indentationMarkerFollowsCell = true`, `autoresizesOutlineColumn = false`, `autosaveExpandedItems = false` (persistence is VIEWS-G237). `outlineView(_:isGroupItem:)` for group headers. Each expanded folder owns a child `DirectoryModel` (VIEWS-G233) reused from navigation. A tree differ keyed by stable item IDs emits `insertItems`/`removeItems`/`moveItem` per parent inside `beginUpdates()`/`endUpdates()`, falling back to `reloadItem(_:reloadChildren: true)` above 500 changes in one parent. Setting `view.details.disclosureTriangles` (Bool, true), also in the View Options panel (VIEWS-G240).
- Notes: ≠ Win (Details is flat). Supersedes the research's VIEW-007 `NSTableView` choice. Depends on VIEW-193 (stable IDs).

**VIEWS-G231 · Expand / collapse with keyboard and mouse** — `P1` · `full` · owner: ExplorerBrowserUI(DetailsViewController)
- Behaviour: In Details with triangles: `→` expands every selected folder; `←` collapses them, and on a child row whose folder is not expanded it selects the parent row; `⌥→` / `⌥←` expand / collapse recursively (VIEWS-G232); `⌥`-click on a triangle expands or collapses recursively. `⌘←`/`⌘→` stay Back/Forward; `↩`, `⌘↓` and double-click on a folder row navigate into it, never toggle it. `⌥↑`/`⌥↓` stay the focus-only move (VIEW-186). Menu items View ▸ Expand Folder, Collapse Folder, Expand All Subfolders, Collapse All Folders (de: Ordner erweitern, Ordner reduzieren, Alle Unterordner erweitern, Alle Ordner reduzieren) act on the selection.
- Mac implementation: Commands `view.expandFolder` (`→[I]`), `view.collapseFolder` (`←[I]`), `view.expandAllSubfolders` (`⌥→[I]`, `⌥`-click on a triangle), `view.collapseAllFolders` (`⌥←[I]`). They are responder-level bindings: the menu shows the key only while open (D-21), so arrow keys are never stolen from text fields. `keyDown(with:)` applies them to all selected rows, expanding top-down with `expandItem(_:expandChildren:)`. VoiceOver receives level and expanded state from `NSOutlineView`.
- Notes: Finder parity (→/← and ⌥-click); CMD-302/CMD-305 keep `⌘←`/`⌘→`. The keypad keys `Num +`/`Num −`/`Num *` proposed by research are not bound in the item list by the catalog (see Open issues).

**VIEWS-G232 · Recursive expansion with limits** — `P2` · `full` · owner: ExplorerModel(DirectoryTree)
- Behaviour: Recursive expansion runs breadth-first as a cancellable task; `⎋`, `⌘.` (`view.stop`) and navigating away cancel it. It stops after 10,000 newly visible rows or depth 16, whichever comes first, and the status bar shows "Expanded 10,000 items. Press ⌥→ again to continue." / „10.000 Objekte erweitert. Drücke ⌥→ erneut, um fortzufahren.“. It skips packages, symbolic links and aliases and never crosses into another volume (a child whose `volumeIdentifierKey` differs is a mount point). On network volumes it stops at depth 2 unless `⌥→` is pressed again. `⌥←` collapses all descendants and forgets their expansion state. Progress shows in the address bar (VIEW-202).
- Mac implementation: `DirectoryTree.expandRecursively(limitRows:limitDepth:)` in ExplorerModel; each level uses the lazy enumeration of VIEWS-G233.
- Notes: Windows' navigation-pane `Num *` has no limit and can freeze Explorer; the limit is deliberate.

**VIEWS-G233 · Lazy child enumeration, placeholders, live updates** — `P1` · `full` · owner: ExplorerModel(DirectoryTree)
- Behaviour: Expanding starts a background enumeration of that folder with the same bulk enumerator as navigation, streaming batches into the node. After 150 ms without results the node shows one placeholder row "Loading…" / „Wird geladen …“ with a small spinner. An empty folder shows no child rows and stays expanded. Errors show one inline row: "You don’t have permission to see its contents." / „Du hast keine Berechtigung, den Inhalt anzuzeigen.“ or "This folder isn’t available." / „Dieser Ordner ist nicht verfügbar.“. Expanded children update live. Collapsing keeps the child model for 30 s (re-expanding is instant), then releases it and its watcher. Budget: expanding a local folder with 1,000 items shows its first rows within 50 ms.
- Mac implementation: Local volumes: events of the root folder's FSEvents stream (VIEW-204) are routed to the expanded node owning the event path's parent; events for collapsed or unloaded subtrees are dropped. Network volumes: one `DispatchSource.makeFileSystemObjectSource` (vnode, `O_EVTONLY`) per expanded folder, at most 64 per window (watchers of collapsed folders are closed first); beyond the cap the folder refreshes on window activation and `⌘R`. Child models count toward the model budget (VIEWS-G281).
- Notes: Depends on VIEWS-G271 (T0-only enumeration) and VIEWS-G262 (no probing on sleeping disks).

**VIEWS-G234 · Sorting, grouping, filtering and type-ahead per level** — `P1` · `full` · owner: ExplorerModel(DirectoryTree)
- Behaviour: Sorting (VIEW-040…VIEW-046) applies within each parent with the same keys, direction and folders-first rule at every level; a re-sort re-sorts every loaded level. Group By (VIEW-050) applies to the root level only; children stay under their parent row inside the parent's group. Column filters (VIEW-060) apply at every loaded level; a parent row that does not match stays visible while it has visible children and is drawn in `secondaryLabelColor`. Type-ahead (VIEW-187) searches the visible rows in display order across levels. Select All (VIEW-188) selects all visible rows at all levels. The status bar "N items" counts the root folder's own items; the selection count and size use the normalized selection (VIEWS-G235).
- Mac implementation: Each child `DirectoryModel` keeps its own index-permutation projection per sort order (VIEWS-G281); the flattened display order is computed off the main actor with the generation counter of plan §4.4.
- Notes: Finder parity for per-level sorting.

**VIEWS-G235 · Selection across levels and operation normalization** — `P1` · `full` · owner: ExplorerModel(SelectionModel)
- Behaviour: The selection is one set of item IDs across levels; `⇧`-click ranges and rubber bands follow display order across levels. Before every operation (`⌘C`, `⌘X`, Move to Trash, drag, Compress, Batch Rename, Properties, Copy as Path) the selection is normalized: an item whose ancestor is also selected is dropped, so copying a folder together with one of its own files copies the file once; dialogs show the normalized count. `⌘V` pastes into the tab's root folder; the context menu of a folder row offers "Paste Into Folder" (title variant of `edit.paste`). `⇧⌘N` creates the new folder in the root folder; the context menu of an expanded folder row creates it inside that folder. Cut ghosting (VIEW-141) covers the item and its visible descendants. F2 renames at any level. The details pane shows "N items selected" across folders with the combined size of the normalized set.
- Mac implementation: `SelectionModel.normalized()` (pure, ExplorerCore helper over parent chains) used by every `CommandContext` builder in ExplorerCommands.
- Notes: ≠ Win (a Windows selection always belongs to one folder).

**VIEWS-G236 · Drag and drop onto expanded rows** — `P1` · `full` · owner: ExplorerBrowserUI(DropTargetController)
- Behaviour: A drop on a folder row at any level goes into that folder. A drop on a file row is retargeted to that file's parent folder, and the parent row plus its block of children is highlighted; for a root-level file the target is the tab's folder (whole-view highlight). Hovering a collapsed folder row during a drag expands it in place after the spring-loading delay (trigger per `accessibility.springLoading`); rows expanded this way collapse again when the drag leaves them or ends elsewhere. Items dragged from several levels form one drag with several source parents. The view autoscrolls near its edges.
- Mac implementation: `outlineView(_:validateDrop:proposedItem:proposedChildIndex:)` with `setDropItem(folder, dropChildIndex: NSOutlineViewDropOnItemIndex)`; the auto-expand timing of `NSOutlineView` is aligned with the system spring-loading delay. Operation semantics (move/copy/alias, modifiers, drop menu) are OPS-026/OPS-024.
- Notes: In-place expansion on hover applies in Details even while `files.drag.springLoadedFolders` (open the folder) is off, because it does not navigate.

**VIEWS-G237 · Expansion state memory** — `P2` · `full` · owner: ExplorerStores(ViewSettingsStore)
- Behaviour: The expanded set belongs to the tab's navigation entry: Back and Forward restore it with the selection and scroll anchor. It is also stored per folder (at most 200 entries) when "Remember expanded folders" / „Aufgeklappte Ordner merken“ is on (default). Restoring is lazy: only folders that still exist re-expand; on network volumes only level 1 is restored. Expansion is not part of the view preset: Apply to Folders, Use as Defaults and Reset Folders do not copy or clear it.
- Mac implementation: `TabState.history[].expandedFolders` (B.3.3); `ViewSettings.expandedFolders: [ExpandedEntry(fileID, relativePath)]` (≤ 200, B.4.1), written only with `view.details.rememberExpandedFolders` (Bool, true).
- Notes: Depends on VIEW-070, VIEWS-G253.

#### Details view columns

**VIEW-020 · Default columns per folder type** — `P0` · `full` · owner: ExplorerCore(FolderTemplates)
- Behaviour: Each folder type defines layout, columns (key and width in points), sort and group, exactly as Appendix C §C.2.1/§C.2.2 and Appendix B §B.4.2: General items and Documents — Details, `name` 250 · `dateModified` 130 · `type` 140 · `size` 90, Name ↑; Pictures — Large icons, `name` · `date` · `tags` · `size` · `rating`, Name ↑; Music — Details, `name` · `track` (#) 40 · `title` 180 · `artist` 150 · `album` 150, Name ↑; Videos — Large icons, `name` · `date` · `type` · `size` · `duration`, Name ↑; Downloads — Details, General columns, Date modified ↓, grouped by Date modified ↓ (VIEW-058). Cloud folders insert `cloudStatus` (56 pt) after `name`. Virtual locations (Trash, This Mac, Network, network host, search results, tag views, archives, libraries) use the §C.2.2 table (VIEW-077). `column.resetToDefault` ("Reset Columns to Default" / „Spalten zurücksetzen“) restores the resolved template columns and widths of the current folder.
- Mac implementation: The templates are data in ExplorerCore (`FolderTemplates`), checked by a test against the Appendix C tables; Details shows them via `ViewSettings.columns` (B.4.1). Pictures and Videos columns read T3 metadata (VIEW-023).
- Notes: The Pictures column set is unverified (Appendix C open issue 14).

**VIEW-021 · Column header context menu** — `P0` · `full` · owner: ExplorerBrowserUI(ColumnHeaderMenu)
- Behaviour: Secondary click (right click, `⌃`-click, two-finger click) on any header, or `⇧⌘M`/`⇧F10` while a header has keyboard focus, opens (Appendix A §5.22): Size Column to Fit (the clicked column) · Size All Columns to Fit | checkable common columns | More… · Reset Columns to Default | Move Column Left · Move Column Right · Filter "%@" ▸. Common columns (Appendix C §C.2.3): the current columns, then Date modified, Type, Size, Date created, Authors, Categories, Tags, Title, then the template extras (pictures: Date taken, Dimensions, Rating, Camera model; music: Length, Genre, Year, Album artist; videos: Length, Dimensions, Frame rate; downloads: Date added, Where from; cloud: Status, Availability status; repositories: Git columns; location extras of §C.2.2). Name is checked and disabled. Checking a column adds it immediately after the last column with its default width; unchecking removes it immediately; both are saved per folder. German titles: Spaltenbreite anpassen, Größe aller Spalten anpassen, Weitere …, Spalten zurücksetzen, Spalte nach links bewegen, Spalte nach rechts bewegen, „%@“ filtern.
- Mac implementation: `NSTableHeaderView.menu` rebuilt in `menuNeedsUpdate(_:)` from `ContextMenuLayout` (target kind column header); the clicked column comes from `headerView.column(at:)`. Commands `column.sizeToFit`, `column.sizeAllToFit`, `column.toggle` (dynamic list), `column.chooseDetails` (title "More…"), `column.resetToDefault`, `column.moveLeft`, `column.moveRight`, `column.filter`.
- Notes: The same column list is View ▸ Columns ▸ (`column.menu`).

**VIEW-022 · Choose Details sheet** — `P0` · `full` · owner: ExplorerDialogsUI(ChooseDetailsSheet)
- Behaviour: A sheet on the browser window titled "Choose Details" / „Details auswählen“ with the text "Select the details you want to display for the files in this folder." / „Wähle die Details aus, die für die Dateien in diesem Ordner angezeigt werden sollen.“, a search field, and the list "Details:" / „Details:“ of every property whose descriptor has `inChooseDetails == true` and whose scope includes the current location: checked properties on top in their current column order, then all others alphabetically by localized title. Name is checked and disabled. Buttons "Move Up", "Move Down", "Show", "Hide" (de: Nach oben, Nach unten, Einblenden, Ausblenden); checked rows can also be dragged. Field "Width of selected column (in points):" / „Breite der ausgewählten Spalte (in Punkt):“ accepts 20–2,000; other values are clamped. [Cancel] [OK]: changes apply to the current folder's columns only on OK (the dialog keeps Windows' commit semantics). Opened from the header menu "More…", Sort By ▸ More…, Group By ▸ More…, View ▸ Columns ▸ Choose Details… and the View Options panel's "More…".
- Mac implementation: SwiftUI sheet with a `List` of `Toggle` rows, `.onMove` and explicit move buttons, `TextField` with a `NumberFormatter` (integer points); list content from `PropertyCatalog.chooseDetailsList(for:)` (Appendix C §C.0.5). Commands `column.chooseDetails`, `sort.more`, `group.more`. Keyboard: `⇥` reaches every control, `Space` toggles the focused row, `↩` = OK, `⎋` = Cancel.
- Notes: The search field is a Mac improvement for a list of several hundred entries.

**VIEW-023 · Property/column catalog and Mac data sources** — `P1` · `partial` · owner: ExplorerCore(PropertyCatalog)
- Behaviour: Every column, sort key, group key, filter, info-tip line and details-pane row is a `PropertyKey` described by Appendix C §C.1 (title en/de, type, source precedence, width and alignment, sortable/groupable/filterable with first-click direction, bucket kind, AQS names, edit path, cost tier). Values from expensive sources appear lazily for visible rows and show an empty cell until ready. Sorting, grouping or filtering by a T2/T3 property first loads it for all items with "Reading details for N items…" / „Details für N Objekte werden gelesen …“ in the status bar (network confirmation per VIEWS-G272). Mac extras available as columns: Date added, Date last opened, Where from, Size on disk, Permissions, Group, Uniform Type Identifier, Items.
- Mac implementation: `PropertyDescriptor` (Appendix C §C.6) with providers in precedence order: T0 bulk enumeration (`getattrlistbulk`, `URLResourceKey`), `xattr`, Spotlight `MDItemCopyAttributes`, ImageIO, AVFoundation, PDFKit, OOXML central-directory reads, bundle `Info.plist`, cloud and volume keys (ExplorerSearch `MetadataProvider`, ExplorerSystem, ExplorerFileSystem). Values are cached per (volume, file ID or path, modification date, size) and invalidated by change events.
- Notes: Partial: the Windows properties of Appendix C §C.1.24 (contact, message, calendar, Recorded TV, per-file EFS encryption, Windows Information Protection, `.lnk` fields, PE version resources, …) are not available; `docs/FEATURES.md` lists them with the named Mac alternatives. Depends on VIEWS-G271–G274.

**VIEW-024 · Reorder columns by dragging** — `P0` · `full` · owner: ExplorerBrowserUI(DetailsViewController)
- Behaviour: Dragging a header left or right shows an insertion marker; dropping moves the column there. Name is always the first column: it cannot be dragged, and no column can be dropped before it. The order is saved per folder immediately. Keyboard and VoiceOver alternative: Move Column Left / Move Column Right on the focused or clicked header.
- Mac implementation: `NSTableView.allowsColumnReordering = true`; veto in `tableView(_:shouldReorderColumn:toColumn:)` for index 0 in either role; persist in `tableViewColumnDidMove(_:)`. Commands `column.moveLeft`, `column.moveRight` (A11Y-G043).
- Notes: —

**VIEW-025 · Resize columns** — `P0` · `full` · owner: ExplorerBrowserUI(DetailsViewController)
- Behaviour: Dragging the divider at a header's trailing edge resizes the column between 20 and 2,000 pt; the width is saved per folder. Double-clicking the divider sizes that column to fit its content (VIEW-026). Columns may together be wider than the window; a horizontal scroller appears and window resizing does not change column widths. With "Fit columns to the window width" / „Spalten an die Fensterbreite anpassen“ on, all columns share width changes of the window so that no horizontal scroller is needed. Otherwise, with "Fill empty space with columns" / „Leeren Platz mit Spalten füllen“ on (default), the room right of the last column goes to the columns of "Columns that fill the empty space" / „Spalten, die den leeren Platz füllen“ in proportion to their weights (1–10; default Name alone; Name also fills when the folder shows none of them). Filling only widens columns, follows every width change of the list and is never stored: the stored width stays the width the user chose. Dragging a filling column narrower within the filled room therefore has no lasting effect.
- Mac implementation: `NSTableColumn.resizingMask = .userResizingMask`, `minWidth = 20`, `maxWidth = 2000`; `columnAutoresizingStyle = .noColumnAutoresizing`, or `.uniformColumnAutoresizingStyle` while `view.details.fitColumnsToWindow` (Bool, false) is on; divider double-click through `tableView(_:sizeToFitWidthOfColumn:)`. `ColumnFill` computes the displayed widths from the stored ones (`view.details.fillEmptySpace`, Bool, true; `view.details.fillWeights`); the clip view's frame changes apply them again, and the width of an overlay scroller stays free (A11Y-G103).
- Notes: —

**VIEW-026 · Size Column to Fit / Size All Columns to Fit** — `P1` · `full` · owner: ExplorerBrowserUI(ColumnSizer)
- Behaviour: "Size Column to Fit" / „Spaltenbreite anpassen“ sets one column (the clicked one in the header menu; from the View menu the column whose header has keyboard focus, else the sort column) to the width of its widest formatted value or its header title (including sort indicator and filter ▾), whichever is wider, clamped to 20–2,000 pt. The Name column adds icon, disclosure indentation, check box and padding. "Size All Columns to Fit" / „Größe aller Spalten anpassen“ does this for every column. Measurement covers all rows up to the first 2,000 rows. The result is saved per folder.
- Mac implementation: Commands `column.sizeToFit` (also divider double-click) and `column.sizeAllToFit` with `⌃+` (hidden `⌃=`, `⌃ Num+`); measurement with `NSAttributedString.size()` of the cell strings and `headerCell.cellSize`.
- Notes: Windows Ctrl+Plus keeps the literal Control key because `⌘+` is icon zoom and `⌥⌘=` is Accessibility Zoom (Appendix A §7 row 18); the research proposal `⌘ keypad+`/`⌥⌘0` is superseded.

**VIEW-027 · Column value formatting** — `P0` · `full` · owner: ExplorerCore(ValueFormatter)
- Behaviour: Sizes (Appendix C §C.4.2, D-02): the Size column uses adaptive binary units by default (`view.sizeColumnFormat = adaptive`, three significant digits truncated like `StrFormatByteSize`: 0 → "0 bytes", 1,340 → "1.30 KB", 19,465 → "19.0 KB", 1,573,376 → "1.50 MB"; German "1,30 KB"); `alwaysKB` gives classic Windows `ceil(bytes ÷ 1024)` + " KB" (15 → "1 KB", 0 → "0 KB", 19,465 → "20 KB", 1,048,575 → "1,024 KB" / „1.024 KB“); `view.sizeUnits = decimal` switches every size string to Finder's decimal units. Folder cells are blank (VIEW-029). Dates (D-22, §C.4.3): the locale's short date with a four-digit year plus the short time, no comma, no seconds ("9/25/2026 2:03 PM", „25.09.2026 14:03“); `view.dateFormat` offers relative and medium styles (VIEWS-G247). Type: the localized type description; folders "Folder" / „Ordner“; unknown or dynamic type "<EXT> File" / „<EXT>-Datei“ (e.g. "XYZ File" / „XYZ-Datei“); no extension "File" / „Datei“. Alignment from Appendix C `W·Al` (sizes and numbers trailing). Rating: five stars. Length: Windows "HH:MM:SS" (205 s → "00:03:25"). Pending sizes "Calculating…" / „Wird berechnet …“; unreadable "—".
- Mac implementation: ExplorerCore `SizeFormatter` and `DateFormatterStyle` plus the per-type formatters of §C.4.4–§C.4.7, all with `Locale.autoupdatingCurrent`, re-rendered on `NSLocale.currentLocaleDidChangeNotification`. Numeric columns use `monospacedDigitSystemFont`. Keys `view.sizeUnits` (binary), `view.sizeColumnFormat` (adaptive), `view.dateFormat` (short).
- Notes: D-02 replaces the classic always-KB default by the newest Windows 11 adaptive format; the example table of §C.4.2 is the unit-test fixture in both locales.

**VIEW-028 · Name column specifics** — `P0` · `full` · owner: ExplorerBrowserUI(NameCellView)
- Behaviour: Always the first column; it cannot be hidden, removed or moved. The cell shows, in order: disclosure chevron (VIEWS-G230), check box (VIEW-191), 16 or 32 pt icon with overlays (VIEW-160ff.), the display name (colon shown as "/", extension hidden only per VIEW-108), and tag dots (VIEW-210). Inline rename happens in this cell (OPS-083). Truncation per VIEW-014; a truncated name shows its expansion tooltip (VIEW-173).
- Mac implementation: `NSTableCellView` subclass with `imageView` (icon + badge sublayers from `ItemIconView`), `textField`, optional `TagDotsView`; property key `name` (Appendix C §C.1.1).
- Notes: —

**VIEW-029 · Folder and package sizes in the Size column** — `P2` · `full` · owner: ExplorerFileSystem(FolderSizeCalculator)
- Behaviour: Folders show an empty Size cell by default (Windows). Packages (`.app`, `.rtfd`, `.photoslibrary`, …) are files: their recursive size is computed asynchronously and shows "Calculating…" meanwhile. With "Calculate folder sizes" / „Ordnergrößen berechnen“ on (global default off; per-folder override "Calculate all sizes", VIEWS-G252), folders show their recursive logical size as it becomes known. Pending sizes sort and group like missing values (after present values when ascending, group Unspecified). Inside dataless cloud folders the cell shows "—" and nothing is enumerated (VIEWS-G274). On network volumes enabling it asks first (VIEWS-G252).
- Mac implementation: `FolderSizeCalculator` walks with `getattrlistbulk` (`ATTR_FILE_TOTALSIZE`, `ATTR_FILE_ALLOCSIZE`), cancellable, one walker per visible folder at low priority, results cached per folder and invalidated by change events; key `view.calculateFolderSizes` (Bool, false), per folder `ViewSettings.calculateFolderSizes` (B.4.1).
- Notes: D-03: logical size = data + resource fork.

**VIEW-030 · Ribbon "Current view" group (Windows 10)** — `P2` · `full` · owner: ExplorerCore(MenuLayout)
- Behaviour: Every function of the Windows 10 ribbon View ▸ Current view group is reachable without a ribbon: Sort by → View ▸ Sort By ▸ and the command bar Sort ▾; Group by → View ▸ Group By ▸; Add columns → View ▸ Columns ▸ (checkable list, Choose Details…); Size all columns to fit → View ▸ Size All Columns to Fit.
- Mac implementation: Menu bar `MenuLayout` (Appendix A §4): `sort.menu`, `group.menu`, `column.menu`, `column.toggle`, `column.chooseDetails`, `column.sizeAllToFit`.
- Notes: The ribbon and its KeyTips are not provided (Appendix A catalog notes, CMD-047).

#### Sorting

**VIEW-040 · Header-click sorting with sort indicator** — `P0` · `full` · owner: ExplorerBrowserUI(DetailsHeaderView)
- Behaviour: Clicking a column header sorts by that column using the property's default direction (Appendix C `S·G·F`: `↑` for names, types and other strings; `↓` for dates, sizes and numbers). Clicking the active sort column again reverses the direction. The active header shows the direction indicator. Choosing a key from Sort By applies that key with its default direction; choosing the active key again keeps it; Ascending / Descending set the direction explicitly. The sort is saved per folder. Selection and focused item are kept, and the focused item stays visible. Sort By shortcuts (Windows preset, Windows order): `⌃⌥⌘1` Name, `⌃⌥⌘2` Date Modified, `⌃⌥⌘3` Type, `⌃⌥⌘4` Size, `⌃⌥⌘5` Date Created, `⌃⌥⌘6` Tags, `⌃⌥⌘7` Date Added; with "Avoid VoiceOver keys" they become `⌥⌘1`…`⌥⌘7`.
- Mac implementation: `NSTableColumn.sortDescriptorPrototype`; `tableView(_:sortDescriptorsDidChange:)` writes `ViewSettings.sort`; `ItemSorter` sorts an immutable snapshot off the main actor and the result is applied with a generation counter (plan §4.4). Commands `sort.byName`, `sort.byDateModified`, `sort.byType`, `sort.bySize`, `sort.byDateCreated`, `sort.byTags`, `sort.byDateAdded`, `sort.byDateAccessed`, `sort.byColumn`, `sort.ascending`, `sort.descending` (radio groups); `keyboard.avoidVoiceOverKeys`. Budget: 100,000 names ≤ 250 ms (plan §4.9).
- Notes: Mac header look (indicator at the trailing edge). The research proposal `⌃⌥⌘1…9` is capped at 7 (`⌃⌥⌘8` = Invert Colors, Appendix A §7 row 40). Finder preset uses the Finder digit order (Appendix A §1.2).

**VIEW-041 · Sort By menu** — `P0` · `full` · owner: ExplorerCommands(ViewCommandHandler)
- Behaviour: "Sort By" / „Sortieren nach“ in the View menu, the command bar "Sort ▾" / „Sortieren“ and the background context menu lists: Name, Date Modified, Type, Size, Date Created, Tags, Date Added, Date Accessed, then the other visible columns of the current view in column order (in layouts without headers: the template's other default columns), | Ascending, Descending (radio) | More… (opens Choose Details). The active key and direction carry check marks. German: Name, Änderungsdatum, Typ, Größe, Erstelldatum, Tags, Hinzugefügt am, Zugriffsdatum, Aufsteigend, Absteigend, Weitere …. Keys the location cannot sort by are disabled.
- Mac implementation: `sort.menu` (submenu) built in `menuNeedsUpdate(_:)`; one menu definition serves the menu bar, the command bar pull-down and the context menu (`MenuLayout`, `ContextMenuLayout`); validation via `CommandState.checked`.
- Notes: Windows 11's Sort ▾ also nests "Group by ▸"; the command bar layout of Appendix A §6.1 does not (see Open issues).

**VIEW-042 · Multi-level sort (⇧-click header)** — `P2` · `full` · owner: ExplorerBrowserUI(DetailsHeaderView)
- Behaviour: `⇧`-clicking a header that is not a sort key appends it as the next sort key (up to three levels; a further `⇧`-click on a new header replaces the third key); `⇧`-clicking an existing secondary key reverses only that key; a plain click resets to a single key. After the explicit keys, natural Name ascending breaks ties. The secondary and tertiary headers show a smaller indicator with the level number ("2", "3").
- Mac implementation: `NSTableHeaderView` subclass intercepts `mouseDown(with:)` with `.shift` and appends to `sortDescriptors`; `ViewSettings.sort` holds 1–3 descriptors (B.4.1); custom `NSTableHeaderCell` drawing for the level badges.
- Notes: Windows' side effect of `⇧`-clicking Name (moving the folder block) is not reproduced; folder placement is controlled only by `view.keepFoldersOnTop` (VIEW-044, D-01).

**VIEW-043 · Natural (logical) sort order** — `P0` · `full` · owner: ExplorerCore(ItemSorter)
- Behaviour: Names compare digit runs as numbers and ignore case and width, like Windows `StrCmpLogicalW`. Fixture order: 2string, 3string, 20string, st2ring, st3ring, st20ring, string2, string3, string20; file1, file2, file10; "New folder", "New folder (2)", "New folder (10)"; German umlauts sort with their base letter ("Äpfel" next to "Apfel"). The comparison is deterministic (no two different names compare equal).
- Mac implementation: `compare(_:options: [.numeric, .caseInsensitive, .widthInsensitive, .forcedOrdering], locale: .autoupdatingCurrent)` on sort keys precomputed once per item (folded strings), Appendix C §C.4.9; `name` compares the display string.
- Notes: Matches Finder's order in almost all cases.

**VIEW-044 · Folders-first rule** — `P0` · `full` · owner: ExplorerCore(ItemSorter)
- Behaviour: Folders form a block separate from files. Default (`view.keepFoldersOnTop` on, D-01): the folder block stays above the files in both directions; a descending sort reverses the order inside each block. Off: the exact Windows order — folders first when ascending, **last** when descending. Packages count as files; symbolic links to folders count as folders; aliases count as files. The rule applies in every layout and inside each group (it never reorders groups, Appendix C §C.3.6).
- Mac implementation: First comparator of `ItemSorter` (Appendix C §C.4.9 rule 1); setting `view.keepFoldersOnTop` (Bool, true), "Keep folders on top, also when sorting in descending order" / „Ordner immer oben anzeigen, auch bei absteigender Sortierung“ (Settings ▸ View ▸ Sorting and formats).
- Notes: ≠ Win default by decision D-01; the user guide explains how to get the Windows order.

**VIEW-045 · Sort in non-Details layouts** — `P0` · `full` · owner: ExplorerModel(FolderContents)
- Behaviour: The sort belongs to the folder, not to the layout: all eight layouts show the same order (reading order row-major in grids, column-major in List). Without headers the sort is changed through Sort By, the command bar Sort ▾ and the shortcuts; switching layouts never changes it.
- Mac implementation: `ViewSettings.sort` is layout-independent; `FolderContents` produces one ordered snapshot consumed by every layout.
- Notes: —

**VIEW-046 · Tie-breaking, missing values, collation** — `P1` · `full` · owner: ExplorerCore(ItemSorter)
- Behaviour: Comparator chain: folders block → primary key → secondary keys → natural Name ascending → path (search results). The sort is stable. Items without a value for the key sort after all items with a value when ascending and before them when descending. Per type (§C.4.9): numbers, sizes, durations by value; dates by instant; rating 1–5 with Unrated as missing; enums in declared order; lists element by element after sorting each list naturally; dimensions by pixel area, then width; version strings numerically ("10.2" after "9.8"); paths component-wise natural; Booleans No before Yes. The order is recomputed when the system locale changes.
- Mac implementation: `ItemSorter` sorts an index array with the full comparator (Swift's `sort` is not guaranteed stable); observes `NSLocale.currentLocaleDidChangeNotification`.
- Notes: —

**VIEW-047 · Option: turn off numerical sorting** — `P2` · `full` · owner: ExplorerCore(ItemSorter)
- Behaviour: "Sort numbers in names by value (1, 2, 10)" / „Zahlen in Namen nach ihrem Wert sortieren (1, 2, 10)“, default on. Off: literal, case-insensitive order (file1, file10, file2). Administrators can force it through a configuration profile.
- Mac implementation: Key `view.naturalSort` (Bool, true), Settings ▸ View ▸ Sorting and formats; managed override `UserDefaults.objectIsForced(forKey: "view.naturalSort")` (B.5.5); `ItemSorter` drops `.numeric`.
- Notes: Windows equivalent: Group Policy "Turn off numerical sorting in File Explorer".

#### Grouping

**VIEW-050 · Group By menu** — `P0` · `full` · owner: ExplorerCommands(ViewCommandHandler)
- Behaviour: "Group By" / „Gruppieren nach“ in the View menu and the background context menu lists: (None), Name, Date Modified, Type, Size, Date Created, Tags, Date Added, Date Accessed, the other visible groupable columns | Ascending, Descending (group order, independent of the item sort) | More… | Collapse Group, Collapse All Groups, Expand All Groups, Select All in Group. Choosing a key uses the property's default group direction (dates and sizes descending, so "Today" is on top). Grouping is saved per folder and works in every layout (VIEW-057). Shortcuts (Windows preset): `⌃⌘0` (None), `⌃⌘1` Name, `⌃⌘2` Date Modified, `⌃⌘3` Type, `⌃⌘4` Size, `⌃⌘5` Date Created, `⌃⌘6` Tags, `⌃⌘7` Date Added. German "(None)" = „(Ohne)“.
- Mac implementation: `group.menu`; `group.none`, `group.byName`, `group.byDateModified`, `group.byType`, `group.bySize`, `group.byDateCreated`, `group.byTags`, `group.byDateAdded`, `group.byDateAccessed`, `group.byColumn` (dynamic), `group.ascending`, `group.descending`, `group.more`, `group.collapse`, `group.collapseAll`, `group.expandAll`, `group.selectAll`. State `ViewSettings.groupBy` and `groupAscending` (preset fields). `ItemGrouper` partitions the sorted snapshot into groups off the main actor.
- Notes: Finder preset uses Finder's digit order (Appendix A §1.2).

**VIEW-051 · Group headers** — `P0` · `full` · owner: ExplorerBrowserUI(GroupHeaderView)
- Behaviour: Each group has a header: collapse chevron, label, item count in parentheses ("Today (3)" / „Heute (3)“) and a thin line to the trailing edge. Only non-empty groups appear; Unspecified („Nicht angegeben“) is always last. Clicking the header label selects all items of the group. Headers take keyboard focus: `↑` from a group's first item focuses its header; on a focused header `←`/`→` collapse/expand and `Space`/`↩` select all items of the group. Secondary click opens the group header menu (Appendix A §5.23). VoiceOver reads headers as headings with their expanded state and count.
- Mac implementation: Details: group headers are root items (`outlineView(_:isGroupItem:)`) drawn by a custom `NSTableRowView`; collection layouts: section header supplementary views (`elementKindSectionHeader`). Commands `group.selectAll`, `group.collapse`. Accessibility per A11Y-G006.
- Notes: Finder's bold secondary-colour header style plus the Windows count and line.

**VIEW-052 · Collapse / expand groups** — `P1` · `full` · owner: ExplorerBrowserUI(GroupHeaderView)
- Behaviour: Clicking a chevron collapses or expands its group; `⌥`-click on a chevron collapses or expands all groups. "Collapse All Groups" / „Alle Gruppen reduzieren“ (`⌃⌘←`) and "Expand All Groups" / „Alle Gruppen erweitern“ (`⌃⌘→`) act on the whole view; "Collapse Group / Expand Group" („Gruppe reduzieren / Gruppe erweitern“) on the focused or clicked group. Items of collapsed groups are not visible: arrow keys and type-ahead skip them, but Select All, Invert Selection and the item count include them (VIEW-188). The collapsed set is remembered per folder (not part of the view preset). The chevron rotates with an animation, none with Reduce Motion.
- Mac implementation: `ViewSettings.collapsedGroups: Set<String>` (B.4.1); Details uses native outline collapse of group items (VIEWS-G230); collections drop the section's items from the snapshot. Commands `group.collapse`, `group.collapseAll`, `group.expandAll`.
- Notes: Windows `Ctrl+Num +/−` maps to `⌃⌘→`/`⌃⌘←` because `⌃+` is Size All Columns to Fit (Appendix A §7 row 29).

**VIEW-053 · Name group ranges** — `P1` · `full` · owner: ExplorerCore(ItemGrouper)
- Behaviour: Grouping by Name uses the ranges of Appendix C §C.3.3 (D-27), in this order: "0 - 9", "A - H", "I - P", "Q - Z", one group per non-Latin script in the table order of §C.3.3 (Greek, Cyrillic, Armenian, Hebrew, Arabic, …) with the localized script name ("Greek" / „Griechisch“, "Cyrillic" / „Kyrillisch“ …), then "Other" / „Andere“ (punctuation, symbols, emoji, unlisted scripts). The first grapheme of the display name is folded case-, diacritic- and width-insensitively (German umlauts fall into A/O/U; ß→S, Æ→A, Œ→O, Ø→O, Ł→L …).
- Mac implementation: `ItemGrouper` bucket kind `ALPHA` with the static script range table of §C.3.3; labels `bucket.alpha.*` in `ExplorerCore.xcstrings`.
- Notes: D-27 replaces the research rule "all non-Latin names go to Other".

**VIEW-054 · Date group buckets** — `P0` · `full` · owner: ExplorerCore(ItemGrouper)
- Behaviour: Grouping by any date property uses the relative buckets of Appendix C §C.3.1: Today, Yesterday, Earlier this week, Last week, Earlier this month, Last month, Earlier this year, A long time ago (de: Heute, Gestern, Anfang dieser Woche, Letzte Woche, Anfang dieses Monats, Letzter Monat, Anfang dieses Jahres, Vor langer Zeit), the mirrored future buckets (Tomorrow … In the future) and Unspecified. Bucket boundaries follow the §C.3.1 algorithm with the user's calendar (first weekday Monday for de_DE, Sunday for en_US) and daylight-saving-safe calendar arithmetic; empty buckets are omitted; an item goes into the first bucket containing its date. Default group order is descending (future buckets first, then Today … A long time ago, Unspecified last). Groups are recomputed at midnight and on clock or time-zone changes.
- Mac implementation: `ItemGrouper` bucket kind `DATE` using `Calendar.autoupdatingCurrent` and `Calendar.date(byAdding:)`; observes `.NSCalendarDayChanged`, `.NSSystemClockDidChange`, `.NSSystemTimeZoneDidChange`. The worked examples of §C.3.1 are unit-test fixtures.
- Notes: Future labels and German labels are unverified (Appendix C open issue 13).

**VIEW-055 · Size group buckets** — `P1` · `full` · owner: ExplorerCore(ItemGrouper)
- Behaviour: Grouping by Size (and Size on disk, Compressed size) uses the Windows 10 1809+ buckets of Appendix C §C.3.2 with exact inclusive byte limits (D-04): Empty (0 KB) 0; Tiny (0 - 16 KB) 1 … 16,382; Small (16 KB - 1 MB) 16,383 … 1,048,576; Medium (1 - 128 MB) 1,048,577 … 134,217,728; Large (128 MB - 1 GB) 134,217,729 … 1,073,741,824; Huge (1 - 4 GB) 1,073,741,825 … 4,294,967,296; Gigantic (> 4 GB) ≥ 4,294,967,297; Unspecified (no size). German: Leer, Sehr klein, Klein, Mittel, Groß, Sehr groß, Riesig, Nicht angegeben. Folders are Unspecified unless folder sizes are calculated (then bucketed once known). Boundaries stay binary with decimal units; only unit symbols in labels follow the formatter.
- Mac implementation: `SizeBucket.bucket(for:)` in ExplorerCore, shared with the Size filter (VIEW-063) and AQS `size:` (SRCH-052).
- Notes: The 16,383 boundary reproduces Microsoft's schema exactly; tests use 16,382/16,383, 1,048,576/1,048,577 etc. The Windows 7–1803 table is not implemented.

**VIEW-056 · Type and other value groups** — `P1` · `full` · owner: ExplorerCore(ItemGrouper)
- Behaviour: Type: one group per distinct type string, ordered by natural compare (the Folder group is ordered like any other label). Multi-valued properties (Tags, Authors, Contributing artists, Keywords, …; bucket `MULTI`): an item appears in the group of **each** of its values; the duplicates are the same item (selecting one selects all its rows). Rating: Unrated, 1 Star … 5 Stars (§C.3.4) with Unrated last; Length: the duration buckets of §C.3.5; Kind: the primary kind in Windows Kind menu order (§C.3.6); fixed-order enums (This Mac groups, network categories, cloud status, Git status) in declared order; other properties one group per distinct value, merged NFC-, case- and width-insensitively with the most frequent spelling as label. Items without a value go to Unspecified, last.
- Mac implementation: `ItemGrouper` bucket kinds `TYPE`, `KIND`, `DIST`, `MULTI`, `BOOL`, `STAR`, `DUR`, fixed order (§C.3.4–§C.3.9); multi-value rows share the item ID in the snapshot.
- Notes: —

**VIEW-057 · Grouping in every layout** — `P1` · `full` · owner: ExplorerBrowserUI(IconGridViewController)
- Behaviour: Groups appear in all eight layouts with the same headers (VIEW-051): icon layouts, Small icons, Tiles and Content show header bands above each group's items; List starts a new column for each group with the header at the top of that column; Details uses group rows. Keyboard navigation moves across groups in reading order. Headers do not stick to the top while scrolling (Gallery excepted, PANE-057).
- Mac implementation: `NSCollectionView` sections in every custom layout; the List layout starts each section in a new column.
- Notes: —

**VIEW-058 · Downloads grouped by Date modified by default** — `P1` · `full` · owner: ExplorerCore(FolderTemplates)
- Behaviour: `~/Downloads` uses the fixed Downloads type: Details, sorted by Date modified descending and grouped by Date modified descending (Today, Yesterday, …). Group By ▸ (None) removes the grouping and is remembered for the folder. Group By ▸ Date Added (`⌃⌘7`) is the Mac alternative for downloads whose modification date predates the download.
- Mac implementation: Template `downloads` (B.4.2, §C.2.1); resolved through `FileManager.urls(for: .downloadsDirectory, in: .userDomainMask)`; not selectable in Properties ▸ Customize.
- Notes: Windows 10 1903+ behaviour.

**VIEW-059 · Library arrangement ("Arrange by")** — → specified in the devices area (DEV): DEV-110

#### Column filters

**VIEW-060 · Column-header filter drop-down** — `P1` · `full` · owner: ExplorerBrowserUI(HeaderFilterPopover)
- Behaviour: In Details, hovering a filterable header (Appendix C flag `F`) reveals a ▾ at its trailing edge; clicking it opens a popover with a check box per value present in the **unfiltered** item set, sorted like the groups, with counts ("Text Document (12)" / „Textdokument (12)“). While values load, the popover shows "Computing filters…" / „Filter werden berechnet …“. Checking or unchecking filters immediately. Several values in one column combine with OR; filters on several columns combine with AND; Unspecified matches missing values; a multi-valued item matches when any of its values is checked. Keyboard: the header menu's Filter "%@" ▸ lists the same values; inside the popover `⇥` moves and `Space` toggles. Filters also work in search results and tag views (Name, Type, Folder path included).
- Mac implementation: `NSTableHeaderView` subclass with a tracking area that draws the ▾ hit area in a custom `NSTableHeaderCell`; `NSPopover` hosting a SwiftUI checklist; values computed off the main actor by `ColumnFilter` (ExplorerCore) from the unfiltered snapshot, loading T2/T3 values for all items first (VIEWS-G272). Command `column.filter` (dynamic list).
- Notes: The command bar Filter ▾ (`view.filterMenu`, D-14) applies the same kind predicates in every layout and location.

**VIEW-061 · Name filter ranges** — `P1` · `full` · owner: ExplorerCore(ColumnFilter)
- Behaviour: The Name filter offers the name ranges of VIEW-053 (0 - 9, A - H, I - P, Q - Z, per-script buckets, Other) that are present, in that order, with counts.
- Mac implementation: Reuses the `ALPHA` bucket function of `ItemGrouper`.
- Notes: —

**VIEW-062 · Date filter (calendar + buckets)** — `P1` · `full` · owner: ExplorerBrowserUI(HeaderFilterPopover)
- Behaviour: The date filter popover shows "Select a date or date range:" / „Wähle ein Datum oder einen Datumsbereich aus:“ with a calendar (click a day, drag or `⇧`-click a range, zoom out to months and years) above check boxes for the relative buckets present, listed oldest first (A long time ago … Today, then the future buckets). A calendar range and checked buckets combine with OR.
- Mac implementation: SwiftUI graphical calendar with range selection plus bucket check boxes from the `DATE` bucket function (§C.3.1).
- Notes: The check-box order is unverified (Appendix C open issue 13).

**VIEW-063 · Size filter buckets** — `P1` · `full` · owner: ExplorerCore(ColumnFilter)
- Behaviour: The Size filter offers the size buckets of VIEW-055 that are present (Empty … Gigantic, Unspecified) with their exact byte limits and counts.
- Mac implementation: Reuses `SizeBucket`; the same buckets serve AQS `size:` values (SRCH-052).
- Notes: —

**VIEW-064 · Type and other value filters** — `P1` · `full` · owner: ExplorerCore(ColumnFilter)
- Behaviour: Type lists the distinct type names present; Authors, Tags, Rating, Length, Kind and every other filterable property list their distinct values or buckets (VIEW-056 rules), each with its count and a stable localized order. In search results Folder path lists the distinct parent folders.
- Mac implementation: Generic `DIST`/`MULTI`/`TYPE`/`STAR`/`DUR`/`BOOL` value filters in `ColumnFilter` (§C.3.7).
- Notes: Windows' reported broken Name/Type/Folder path filters in search results are avoided by computing values from the result snapshot.

**VIEW-065 · Filter combination, indicator, clearing, lifetime** — `P1` · `full` · owner: ExplorerModel(TabModel)
- Behaviour: A filtered column's header shows a filter indicator (filled funnel) and VoiceOver reads "filtered". Unchecking all values of a column removes its filter. Filters belong to the tab's navigation entry, not to the folder: navigating to another folder starts unfiltered, Back/Forward restores the entry's filters, and session restore restores them with the history. Items removed by a filter leave the selection, so no command ever acts on an invisible item. The item count reflects the filtered set ("12 items (filtered)" / „12 Objekte (gefiltert)“). View ▸ Filter ▸ Clear All Filters / „Alle Filter löschen“ removes every column filter and the command bar kind filter; the command bar Filter button is highlighted while any filter is active. If nothing matches, VIEW-201 is shown.
- Mac implementation: `TabState.history[].columnFilters` (B.3.3), never in `ViewSettings`; commands `view.clearFilters`, `view.filterMenu`; the status bar renders the count text with a clear (×) button (PANE-102).
- Notes: Back/Forward restoring filters is an improvement on Windows, which clears them.

#### Per-folder view memory and folder type templates

**VIEW-070 · Per-folder view memory** — `P0` · `full` · owner: ExplorerStores(ViewSettingsStore)
- Behaviour: Every folder remembers its view automatically: layout, icon size, sort, group and group order, columns and widths, Show icon preview, Show item info, label position, grid spacing, background, Details icon size, Calculate all sizes (the preset fields), plus folder type, collapsed groups, pin, expanded folders and folder picture (B.4.1). Two tabs or windows showing the same folder show the same view; a change in one re-resolves the other. Settings survive renaming and moving the folder. Up to `advanced.viewSettingsLimit` folders are remembered (default 10,000, range 1,000–20,000); beyond that the least recently used unpinned entry is evicted. With "Remember each folder's view settings" / „Ansichtseinstellungen jedes Ordners merken“ off, no entry is read or written and every folder shows its template (subtree rules and template defaults still apply). Nothing is ever written into user folders (no `.DS_Store`, no extended attributes). Window size, pane visibility and pane widths are not per folder (VIEW-076).
- Mac implementation: `ViewSettingsStore` (B.4.6): `~/Library/Application Support/MacExplorer/view-settings.json`, versioned, atomic writes debounced 1 s, flushed on quit and on critical memory pressure; key = volume UUID + file resource identifier with the POSIX path as fallback for volumes without stable IDs; only fields that differ from the resolved template are stored; opened lazily off the main actor (templates are used until it is loaded, VIEWS-G222). Keys `view.rememberFolderViews` (Bool, true), `advanced.viewSettingsLimit` (Int, 10,000).
- Notes: ≠ Win: Windows keys bags by path (lost on rename) and stops remembering at 5,000; MacExplorer evicts LRU. Pinned entries (VIEWS-G248) are exempt from eviction.

**VIEW-071 · Folder type templates** — `P1` · `full` · owner: ExplorerCore(FolderType)
- Behaviour: Five user-selectable folder types: General items, Documents, Pictures, Music, Videos (de: Allgemeine Objekte, Dokumente, Bilder, Musik, Videos). Fixed types: Downloads, Search results, Tag views, Trash, This Mac, Network, network host, Compressed folder, Libraries. A type is only a view preset; contents are never verified. Each type has a built-in default (VIEW-020) and optionally a user template default created by Apply to Folders / Use as Defaults; Reset Folders removes the user default and returns to the built-in one.
- Mac implementation: `FolderType` raw values `generalItems, documents, pictures, music, videos, downloads, searchResults, tagResults, trash, thisMac, network, networkHost, archive, libraries` (B.4.2); built-in templates in ExplorerCore, user template defaults in `view-settings.json` (`templateDefaults`).
- Notes: Windows internally has more FOLDERTYPEIDs; the cases above cover every MacExplorer location.

**VIEW-072 · Automatic folder type detection** — `P1` · `full` · owner: ExplorerCore(FolderTypeDetector)
- Behaviour: For a folder without a stored entry (or stored as undetermined), in this order: a user choice wins; then an ancestor's subtree rule; then known folders (`~/Documents` → Documents, `~/Pictures` → Pictures, `~/Music` → Music, `~/Movies` → Videos, `~/Downloads` → Downloads, `~/Desktop`, the home folder and volume roots → General items); then content sniffing with "Choose the folder type automatically from its contents" on (default): the first 200 non-hidden direct children, ignoring folders and packages, classified by UTType (image → Pictures, audio → Music, movie → Videos, text/PDF/presentation/spreadsheet/RTF/OOXML/iWork → Documents); a class with more than 50 % of the counted files wins, otherwise General items. With zero files the folder shows General items and is stored as undetermined (re-detected on the next visit). A detected type is stored and not re-evaluated later. Sniffing runs only on local fast and rotational volumes; network, slow and cloud-only folders get General items (VIEWS-G273). Detection never delays the first paint.
- Mac implementation: `FolderTypeDetector` (pure) over T0/T1 data of the first enumeration batch (no content reads, no extra I/O); known folders via `FileManager.urls(for:in:)`; key `view.autoDetectFolderType` (Bool, true); result stored with `folderTypeSource = detected` (B.4.4).
- Notes: Windows' rule "unless the majority of files in that folder are of the specific file type".

**VIEW-073 · "Optimize this folder for" and "Also apply this template to all subfolders"** — `P1` · `full` · owner: ExplorerCore(ViewSettingsResolver)
- Behaviour: Choosing a folder type for a folder (Properties ▸ Customize "Optimize this folder for:" on OK/Apply, or View ▸ Folder View ▸ Optimize Folder For ▸, applied at once) sets its type with source user (never overwritten by detection) and resets its preset fields to the new type's template unless the folder is pinned. "Also apply this template to all subfolders" / „Vorlage auch für alle Unterordner übernehmen“ stores one subtree rule for the folder instead of rewriting descendant records; descendants without their own user choice resolve to that type.
- Mac implementation: `view.optimizeFolderFor` (dynamic list: General items, Documents, Pictures, Music, Videos); subtree rules in `view-settings.json` (`subtreeRules`); resolution order B.4.3. The Customize tab UI is PANE-138.
- Notes: —

**VIEW-074 · Apply to Folders** — `P1` · `full` · owner: ExplorerCommands(ViewCommandHandler)
- Behaviour: Settings ▸ View ▸ Folder views: "You can apply this view (such as Details or Icons) to all folders of this type." with [Apply to Folders] / [Für Ordner übernehmen] and the target line "Current folder: Documents (Documents)" / „Aktueller Ordner: Dokumente (Dokumente)“. The target is the frontmost browser window's active tab, updated when the key browser window or its active tab changes. Also View ▸ Folder View ▸ Apply to All Folders of This Type. Alert: "Do you want all folders of this type to match this folder's view settings?" / „Sollen alle Ordner dieses Typs die Ansichtseinstellungen dieses Ordners übernehmen?“, informative text when pinned folders exist: "Folders set to “Always open in this view” keep their settings." / „Ordner mit „Immer in dieser Ansicht öffnen“ behalten ihre Einstellungen.“; buttons [Apply] [Cancel]. Effect: the current folder's effective preset becomes the user template default of its type; the preset fields of every unpinned entry of that type are cleared; open tabs showing folders of that type re-resolve. Undoable once (Edit ▸ Undo). Disabled without a browser window and for Home, Gallery and libraries.
- Mac implementation: Command `view.applyToFolders`; `ViewSettingsStore.setTemplateDefault(_:for:)` and `clearPresets(ofType:)` with a snapshot of the affected records for undo (VIEWS-G249).
- Notes: Buttons use HIG verbs instead of Windows' Yes/No (OPS-G037).

**VIEW-075 · Reset Folders** — `P1` · `full` · owner: ExplorerCommands(ViewCommandHandler)
- Behaviour: [Reset Folders] / [Ordner zurücksetzen] (Settings ▸ View ▸ Folder views; the View Options panel's Restore to Defaults) shows a destructive-style alert with Cancel as default: "Do you want to reset all folders of this type to their default view settings?" / „Sollen alle Ordner dieses Typs auf ihre Standard-Ansichtseinstellungen zurückgesetzt werden?“, buttons [Reset Folders] [Cancel]; it removes the type's user template default and clears the preset fields of every unpinned entry of that type; undoable once. "Reset This Folder" / „Diesen Ordner zurücksetzen“ clears the current folder's preset fields and its pin; undoable once. "Reset All Folders…" / „Alle Ordner zurücksetzen …“ (View ▸ Folder View and Settings ▸ Advanced ▸ Maintenance) clears the whole store — entries, template defaults and subtree rules — after a destructive alert with the check box "Also reset folders set to “Always open in this view”" (off by default); it cannot be undone.
- Mac implementation: Commands `view.resetFolder`, `view.resetAllFolders`; the per-type reset is the Settings button and the panel button (B.4.5).
- Notes: Windows can reset all bags only through the registry.

**VIEW-076 · Global vs per-folder state** — `P0` · `full` · owner: ExplorerModel(AppModel)
- Behaviour: Per folder: the `ViewSettings` fields of B.4.1. Global (every window updates immediately): Compact view, item check boxes, file name extensions, hidden items, status bar, text size, date format, pane visibility, and every Settings key. Pane widths: the width of new windows is global, open windows keep their own (B.3.1/B.3.2). Per navigation entry: column filters, selection, focused item, scroll anchor and expanded folders. View settings are never stored per tab.
- Mac implementation: `AppModel` publishes `AppSettings` as an `@Observable` value; views subscribe per key through `ObservationTracker`; `TabModel` resolves `ViewSettings` from the store for its location.
- Notes: —

**VIEW-077 · Special location default views** — `P1` · `partial` · owner: ExplorerCore(FolderTemplates)
- Behaviour: Virtual locations use the defaults of Appendix C §C.2.2: This Mac — Tiles grouped into Folders, Devices and drives, Network locations (Details columns Name, Type, Total Size, Free Space); Trash — Details with Name, Original location, Date deleted, Size, Item type, Date modified; search results — Details with Name, Date modified, Type, Size, Folder, sorted by relevance until a header is clicked; tag views — as search results plus Tags; Network — Large icons grouped by category; network host — Large icons; archives — Details with compression columns; Libraries — Large icons. Home and Gallery are fixed pages without view settings. Users can change layout, sort, group and columns in these locations; the change is remembered for that location type (all searches share one record, all tag views another).
- Mac implementation: Templates `thisMac`, `trash`, `searchResults`, `tagResults`, `network`, `networkHost`, `archive`, `libraries`; the view record of a virtual location is keyed by its `FolderType`.
- Notes: Partial because Trash "Original location" and "Date deleted" depend on MacExplorer's ledger and Finder's put-back records (DEV-098). The record key for virtual locations is not defined in B.4.6 (see Open issues).

#### View Options panel (⌘J)

**VIEWS-G240 · View Options panel (⌘J)** — `P1` · `full` · owner: ExplorerDialogsUI(ViewOptionsPanel)
- Behaviour: "Show View Options" / „Darstellungsoptionen einblenden“ (`⌘J`) toggles a floating panel whose title is the display name of the folder in the key browser window's active tab. It follows key-window and tab changes and shows the controls of the active tab's current layout; every change applies immediately to that folder's view (no OK button). All layouts: Always open in this view (VIEWS-G248), Sort By, Group By, Text size (VIEWS-G241), Show icon preview (VIEWS-G243), Show Library Folder (home folder only, VIEWS-G250), and the buttons Use as Defaults · Restore to Defaults · Apply to Sub-folders (VIEWS-G249). Icon layouts add: Icon size slider 16–256 (VIEW-011), Grid spacing (VIEWS-G245), Label position (VIEWS-G244), Show item info (VIEWS-G242), Background (VIEWS-G246). Details adds: Icon size small/large (VIEWS-G251), "Show Columns:" check list of the header menu's common columns with "More…" (VIEW-022), Use relative dates (VIEWS-G247), Calculate all sizes (VIEWS-G252), Show disclosure triangles (VIEWS-G230). List, Tiles, Content: Text size and Show icon preview (Tiles and Content always show info lines). Virtual locations show only supported options; buttons that do not apply are disabled with a tooltip. Also reachable from the background context menu. The panel reopens at launch when it was open at quit.
- Mac implementation: `NSPanel` (`[.titled, .closable, .utilityWindow]`, `isFloatingPanel = true`, `hidesOnDeactivate = true`, `becomesKeyOnlyIfNeeded = true`) with SwiftUI content in `NSHostingView`, ≈ 280 pt wide; observes `NSWindow.didBecomeKeyNotification` and the active tab model. Command `view.viewOptions` (toggle, `⌘J`); state `ui.viewOptionsPanel.open`.
- Notes: Windows has no single panel; the settings are spread over menus, the header menu, Customize and Folder Options. Windows concepts use Windows terms ("Sort by", "Group by", "Details"); Finder-only concepts use Finder's strings (English and German from Finder's resources).

**VIEWS-G241 · Text size per layout family and accessibility text size** — `P1` · `full` · owner: ExplorerDesign(Theme)
- Behaviour: The panel's "Text size:" / „Textgröße:“ pop-up offers 10–16 pt per layout family (icons, list, details, tiles, content); defaults 12 pt for icon layouts, 13 pt for all others. The value is global per family, not per folder. On top, Settings ▸ Accessibility ▸ Text "Text size:" / „Textgröße:“ is a factor: Follow system (default) or Custom 85 %–225 %; View ▸ Text Size ▸ Bigger / Smaller / Default Size change that factor. All item metrics derive from the resulting font: Details row height = `ceil(lineHeight + 2 × padding)` (24 pt normal, 20 pt compact at 13 pt and 100 %), grid cells, tile sizes and label wrap widths scale accordingly; the factor also scales the address bar, status bar and details pane labels. The navigation pane follows the system sidebar icon size.
- Mac implementation: `view.textSizePerLayout` (Dictionary<LayoutFamily, Int 10–16>, icons 12, others 13); `accessibility.textSize` (Double? 0.85–2.25, nil = follow the system per-app text size); commands `view.textBigger` (`⌃⌘+`, hidden `⌃⌘=`), `view.textSmaller` (`⌃⌘−`), `view.textDefault` (no key; sets nil). Bigger/Smaller step through 85, 100, 125, 150, 175, 200, 225 %. Fonts via `NSFont.systemFont(ofSize:)`, line height via `NSLayoutManager().defaultLineHeight(for:)`.
- Notes: Finder stores text size per folder; MacExplorer keeps it global so folder templates stay consistent (Appendix B open issue 7). The step table is defined here (see Open issues).

**VIEWS-G242 · Show item info** — `P2` · `full` · owner: ExplorerBrowserUI(IconGridItemView)
- Behaviour: "Show item info" / „Objektinfo einblenden“ (icon layouts, per folder, default off) draws a second, smaller line under the name: folders — item count ("12 items" / „12 Objekte“; "More than 1,000 items" / „Mehr als 1.000 Objekte“ when counting hits its budget); images — pixel dimensions ("1920 × 1080"); audio and video — duration ("3:12", "1:02:03"); volumes — free space ("123 GB free" / „123 GB frei“); other files — nothing. With label position Right the info goes under the name. Hidden during inline rename. On network volumes folder counts are off unless "Count items in folders" is on.
- Mac implementation: `ViewSettings.showItemInfo` (preset field). Folder counts: `getattrlist(ATTR_DIR_ENTRYCOUNT)` on APFS when hidden items are shown (O(1)); otherwise names counted with `getattrlistbulk` (names and flags only) within 200 ms; cached with change-event invalidation. Images: Spotlight `kMDItemPixelWidth/Height`, else ImageIO properties (width/height swapped for EXIF orientations 5–8). Durations: Spotlight `kMDItemDurationSeconds`, else `AVURLAsset.load(.duration)`, formatted positionally (§C.4.4). Volumes: capacity cache (VIEWS-G261). Visible items only (VIEWS-G272); `view.network.countFolderItems` (false). Plurals via String Catalog plural variations.
- Notes: The line uses `NSColor.systemBlue`, 2 pt smaller than the name (Finder look). German uses „Objekte“ (D-12).

**VIEWS-G243 · Show icon preview (per folder) vs global veto** — `P2` · `full` · owner: ExplorerCore(ViewSettingsResolver)
- Behaviour: "Show icon preview" / „Symbolvorschau einblenden“ is per folder (default on, part of the preset). Thumbnails are drawn only when all hold: "Always show icons, never thumbnails" is off (VIEW-100), the folder's Show icon preview is on, the layout shows thumbnails, and the volume policy allows them (VIEW-158, VIEWS-G273). While VIEW-100 is on, the panel check box is disabled with the note "Turned off in Settings (Always show icons, never thumbnails)." / „In den Einstellungen ausgeschaltet („Immer Symbole statt Miniaturansichten anzeigen“).“.
- Mac implementation: `ViewSettings.showIconPreview`; effective flag computed by the resolver from `view.alwaysShowIcons`, `view.network.thumbnails` and the volume class.
- Notes: Windows has only the global option.

**VIEWS-G244 · Label position (Bottom / Right)** — `P2` · `full` · owner: ExplorerBrowserUI(IconGridLayout)
- Behaviour: "Label position:" / „Bezeichnung steht:“ Bottom (default) / Right („Unten“ / „Rechts“) for Medium, Large and Extra large icons, per folder (preset field). Right: cell width = icon + 8 pt + label, the label at most twice the icon width and at most three lines, leading-aligned, item info under the name, row-major grid. Small icons are always Right. Keyboard navigation follows the visual grid (VIEW-184).
- Mac implementation: `ViewSettings.labelPosition` (`bottom`, `right`).
- Notes: Mac extra (Finder); Windows always puts labels under large icons.

**VIEWS-G245 · Grid spacing** — `P2` · `full` · owner: ExplorerBrowserUI(IconGridLayout)
- Behaviour: "Grid spacing:" / „Gitterabstand:“ slider in icon layouts, per folder, 0.5–2.0 with a tick at 1.0 (default); the effective spacing is the factor × the global base spacing (normal or compact, VIEW-012). Part of the preset.
- Mac implementation: `ViewSettings.gridSpacing` (Double 0.5–2.0) applied to `minimumInteritemSpacing`/`minimumLineSpacing` of the grid layout.
- Notes: Compact view stays the global Windows density switch; grid spacing is a per-folder fine-tune.

**VIEWS-G246 · Icon-view background** — `P2` · `full` · owner: ExplorerBrowserUI(IconGridViewController)
- Behaviour: "Background:" / „Hintergrund:“ Default · Color · Picture („Standard“ · „Farbe“ · „Bild“; Picture shows "Drag image here" / „Bild hierherbewegen“), icon layouts only, per folder (preset field). Other layouts ignore it. The picture is drawn at its actual size from the top-left corner. When Increase Contrast is on, or the label contrast against the background is below 4.5 : 1, labels get a translucent rounded background.
- Mac implementation: `ViewSettings.background` (`default`, `color(RGBA)`, `picture(Bookmark)`); `NSCollectionView.backgroundColors` or a `backgroundView` with `contentsGravity = .topLeft`; nothing is written into the folder.
- Notes: Mac extra; Windows removed folder backgrounds after XP.

**VIEWS-G247 · Use relative dates** — `P2` · `full` · owner: ExplorerCore(DateFormatterStyle)
- Behaviour: With relative dates, the date part of today's, yesterday's and tomorrow's dates becomes a word ("Today 14:03" / „Heute 14:03“, German also „Vorgestern“); other dates stay absolute. Global, default off (Windows style). Applies to Details date columns, Tiles, Content, info tips and the details pane; sorting, grouping and filtering use the raw dates. Values re-render at midnight and on clock or time-zone changes.
- Mac implementation: `view.dateFormat = relative` (Enum short · relative · medium, default short); the panel check box "Use relative dates" / „Relatives Datum verwenden“ switches short ⇄ relative; `DateFormatter.doesRelativeDateFormatting` for the date part only (§C.4.3).
- Notes: The research's separate Bool is folded into `view.dateFormat`; the two appendices still need one model (Appendix B open issue 11, Appendix C open issue 24).

**VIEWS-G248 · Always open in this view (pinned folder view)** — `P2` · `full` · owner: ExplorerStores(ViewSettingsStore)
- Behaviour: "Always open in this view" / „Immer in dieser Ansicht öffnen“ (panel and View ▸ Folder View ▸, default unchecked) pins the folder's view: the entry is exempt from LRU eviction and is never changed by Apply to Folders, Use as Defaults, Apply to Sub-folders or Reset Folders; Reset This Folder removes the pin. Folders keep Windows semantics otherwise: every folder remembers its view automatically and views are never inherited while browsing.
- Mac implementation: `ViewSettings.pinned` (not a preset field); command `view.alwaysOpenInThisView` (toggle).
- Notes: Finder inherits the view of the window a folder was reached from; MacExplorer does not (documented difference).

**VIEWS-G249 · Use as Defaults / Restore to Defaults / Apply to Sub-folders** — `P1` · `full` · owner: ExplorerCommands(ViewCommandHandler)
- Behaviour: Panel buttons (bottom, Finder layout): "Use as Defaults for Documents Folders" (names the type; holding `⌥` changes it to "Use as Defaults for All Folders", applying to every type) = Apply to Folders (VIEW-074, same confirmation); "Restore to Defaults" / „Standard wiederherstellen“ = Reset Folders for the type (VIEW-075); "Apply to Sub-folders" / „Auf Unterordner anwenden“ copies the current preset to all remembered descendants and stores a subtree rule so later-opened descendants get it too, after the alert "Apply these view settings to all folders inside “X”?" / „Diese Ansichtseinstellungen auf alle Ordner in „X“ anwenden?“. Pinned folders are skipped. Each action is undoable once. Exactly the preset fields of VIEWS-G253 are copied.
- Mac implementation: Commands `view.applyToFolders`, `view.applyToSubfolders`; store snapshot of affected rows for undo; destructive confirmations default to Cancel.
- Notes: German "Use as Defaults" = „Als Standard verwenden“.

**VIEWS-G250 · Show Library Folder** — `P2` · `full` · owner: ExplorerDialogsUI(ViewOptionsPanel)
- Behaviour: "Show Library Folder" / „Ordner „Library“ anzeigen“ appears only while the active tab shows the home folder. It clears or sets the hidden flag of `~/Library`; the change is persistent and Finder shows it too (the tooltip says so). With hidden items shown, `~/Library` is visible anyway (ghosted, VIEW-140).
- Mac implementation: `URLResourceValues.isHidden` on `FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]` via an ExplorerOperations attribute job (undoable).
- Notes: Windows has no equivalent (AppData appears only with hidden items).

**VIEWS-G251 · Details icon size (small / large)** — `P2` · `full` · owner: ExplorerBrowserUI(DetailsViewController)
- Behaviour: "Icon size:" small (16 pt, default) or large (32 pt) in Details, per folder (preset field). Row height = max(icon + 4, text line height + padding). At 32 pt, Show icon preview draws thumbnails.
- Mac implementation: `ViewSettings.detailsIconSize` (16 or 32).
- Notes: Windows Details is always 16 px.

**VIEWS-G252 · Calculate all sizes (per folder)** — `P2` · `full` · owner: ExplorerDialogsUI(ViewOptionsPanel)
- Behaviour: "Calculate all sizes" / „Alle Größen berechnen“ in Details sets VIEW-029 for this folder; its default comes from the global "Calculate folder sizes" (off). Sizes appear progressively ("Calculating…", then the value). On a network volume, enabling it first asks: "Calculating folder sizes on a network volume can take a long time and slow down the server. Calculate anyway?" / „Das Berechnen von Ordnergrößen auf einem Netzwerkvolume kann lange dauern und den Server verlangsamen. Trotzdem berechnen?“ [Calculate] [Cancel].
- Mac implementation: `ViewSettings.calculateFolderSizes` (Bool?, nil = `view.calculateFolderSizes`); walker per VIEW-029.
- Notes: —

**VIEWS-G253 · Scope matrix and resolution order** — `P1` · `full` · owner: ExplorerCore(ViewSettingsResolver)
- Behaviour: Per folder and part of the preset: layout, icon size, sort, group, columns and widths, Show icon preview (with the global veto), Show item info, label position, grid spacing (× global base), background, Details icon size, Calculate all sizes. Per folder, not preset: folder type, collapsed groups, pin, expanded folders, folder picture. Global: Show disclosure triangles, text size (per layout family × accessibility factor), date format (relative dates), compact view. Per navigation entry: expanded folders, filters, selection. File-system flag: Show Library Folder. Effective view of a folder, first match wins: (1) pinned entry, (2) the folder's entry (only with `view.rememberFolderViews`), (3) the nearest subtree rule, (4) the user template default of its type, (5) the built-in template; then the global vetoes apply (`view.alwaysShowIcons`, the network and slow-volume policy, `view.calculateFolderSizes` when the folder has no value).
- Mac implementation: `ViewSettingsResolver` is a pure ExplorerCore function; `ViewSettingsStore` supplies the inputs (B.4.3). The user guide contains the "what is remembered where" table.
- Notes: —

#### Show/hide toggles

**VIEW-080 · Show ▸ Navigation pane** — → specified in the panes area (PANE): PANE-001

**VIEW-081 · Show ▸ Details pane** — → specified in the panes area (PANE): PANE-069

**VIEW-082 · Show ▸ Preview pane** — → specified in the panes area (PANE): PANE-081

**VIEW-083 · Show ▸ Item check boxes** — `P1` · `full` · owner: ExplorerCommands(ViewCommandHandler)
- Behaviour: View ▸ Show ▸ Item Check Boxes / „Kontrollkästchen für Objekte“ (also command bar View ▾ ▸ Show) turns check-box selection on or off in every window at once; default off. Same setting as "Use check boxes to select items" (VIEW-119). Mechanics in VIEW-191.
- Mac implementation: Command `view.itemCheckBoxes` (toggle) bound to key `view.itemCheckBoxes` (Bool, false).
- Notes: Useful for trackpad-only multi-selection; never switched on automatically.

**VIEW-084 · Show ▸ File name extensions** — `P0` · `full` · owner: ExplorerCommands(ViewCommandHandler)
- Behaviour: View ▸ Show ▸ File Name Extensions / „Dateinamenerweiterungen“ shows or hides extensions globally; **default shown** (D-08). Toggling re-renders every visible label at once without re-enumerating. The hiding rule is VIEW-108. While extensions are hidden, rename edits only the base name (OPS area).
- Mac implementation: Command `view.fileNameExtensions` (toggle, no default key) bound to `view.showFileNameExtensions` (Bool, true); Settings shows the inverted Windows check box "Hide extensions for known file types" (VIEW-108).
- Notes: ≠ Win (hidden by default) by decision D-08.

**VIEW-085 · Show ▸ Hidden items** — `P0` · `full` · owner: ExplorerModel(FolderContents)
- Behaviour: View ▸ Show ▸ Hidden Items / „Ausgeblendete Objekte“ (`⇧⌘.`) shows or hides hidden items in every window; default off. Hidden = a name starting with "." or the `UF_HIDDEN` flag, plus hidden volumes. Hidden items are drawn ghosted (VIEW-140); protected system files additionally need VIEW-110. Toggling re-filters instantly without re-enumerating. Items that become invisible leave the selection; counts include only visible items.
- Mac implementation: Command `view.hiddenItems` (`⇧⌘.`) bound to `view.showHiddenItems` (Bool, false); `FolderContents` keeps hidden items in the model and filters at snapshot time; hidden = `URLResourceValues.isHidden` from the T0 flags.
- Notes: Finder convention for the shortcut; Windows has none.

**VIEW-086 · Hide selected items** — `P1` · `full` · owner: ExplorerCommands(ViewCommandHandler)
- Behaviour: View ▸ Hide Selected Items / Unhide Selected Items (de: Ausgewählte Objekte ausblenden / einblenden) sets or clears the hidden flag on the selection; the title shows "Unhide" (checked state) when every selected item is hidden. Items whose name starts with "." stay hidden regardless; when the selection contains such items, the result reports them. For folders the Windows attribute confirmation asks whether to apply the change to the folder only or also to all subfolders and files (as in DEV-164). The change is undoable.
- Mac implementation: Command `view.hideSelected` (toggle); an ExplorerOperations attribute job sets `URLResourceValues.isHidden` (`UF_HIDDEN`), recursively when chosen, registered with the `UndoCoordinator`.
- Notes: Windows 10 ribbon feature (removed from the Windows 11 command bar, kept here in the menu bar).

**VIEW-087 · Status bar contents** — → specified in the panes area (PANE): PANE-102

#### Folder Options, General tab (Settings ▸ General and Privacy)

**VIEW-090 · Open File Explorer to** — → specified in the navigation area (NAV): NAV-120

**VIEW-091 · Browse folders (same window / own window)** — → specified in the tabs area (TAB): TAB-033

**VIEW-092 · Click items as follows (single / double click)** — `P1` · `full` · owner: ExplorerBrowserUI(SelectionController)
- Behaviour: Settings ▸ General ▸ Click items as follows: "Single-click to open an item (point to select)" / „Öffnen durch einfachen Klick (Markieren durch Zeigen)“ or "Double-click to open an item (single-click to select)" / „Öffnen durch Doppelklick (Markieren durch einfachen Klick)“ (default). Sub-options for single-click: "Always underline item names" / „Objektnamen immer unterstreichen“ or "Underline item names only when I point at them" / „Objektnamen nur beim Zeigen unterstreichen“ (default). In single-click mode: resting the pointer on an item for 400 ms selects it (`⌘` held adds it, `⇧` held extends the range from the anchor); a click without pointer movement beyond the drag threshold opens the item; a double-click opens it only once; the cursor is the pointing hand over item names; names are underlined per the sub-option; rubber-band selection and dragging work unchanged; hover selection is suppressed during scrolling and drags. Keyboard behaviour is unchanged.
- Mac implementation: Keys `general.clickItems` (`doubleClick`, `singleClick`) and `general.singleClickUnderline` (`always`, `onHover`); `NSTrackingArea` (`.mouseEnteredAndExited`, `.mouseMoved`, `.activeInKeyWindow`) per item view; open on `mouseUp` when the distance to `mouseDown` is below the drag threshold; `NSCursor.pointingHand`; underline via `NSAttributedString.Key.underlineStyle`.
- Notes: Rare on the Mac but required for parity. The sub-option default is unverified (Appendix B open issue 1).

**VIEW-093 · Privacy: Show recently used files** — → specified in the panes area (PANE): PANE-050

**VIEW-094 · Privacy: Show frequently used folders** — → specified in the panes area (PANE): PANE-050

**VIEW-095 · Privacy: Show files from Office.com / account-based insights** — → specified in the panes area (PANE): PANE-050

**VIEW-096 · Clear File Explorer history** — → specified in the navigation area (NAV): NAV-064

**VIEW-097 · Folder Options shell = Settings window** — `P0` · `full` · owner: ExplorerDialogsUI(SettingsWindow)
- Behaviour: Windows' Folder Options dialog becomes the app's Settings window. Entry points: MacExplorer ▸ Settings… (`⌘,`, opens the last selected tab), Tools ▸ Folder Options… and the command bar "…" ▸ Options (open the General tab). Tabs in the order of Appendix B §B.1.3 (D-06): General, View, Search, Privacy, Navigation, Files, Keyboard, Accessibility, Integrations, Advanced (de: Allgemein, Ansicht, Suchen, Datenschutz, Navigation, Dateien, Tastatur, Bedienungshilfen, Integrationen, Erweitert). Changes apply immediately to every window; there is no OK/Cancel/Apply; Edit ▸ Undo reverts the last change while the window is key. Each tab has "Restore Defaults" at its bottom leading edge: disabled when nothing differs; otherwise the alert "Restore the default settings on the “View” tab?" / „Standardwerte auf dem Tab „Ansicht“ wiederherstellen?“ with "N settings will change." / „N Einstellungen werden geändert.“ and [Restore Defaults] [Cancel] (D-10); undoable once; never touches managed rows, system-backed rows or rows marked † in Appendix B. The View tab lists the Windows "Advanced settings" in Windows order (VIEW-128). Managed settings are disabled with the footnote "This setting is managed by your organization." / „Diese Einstellung wird von deiner Organisation verwaltet.“.
- Mac implementation: SwiftUI `Settings` scene with a toolbar-style `TabView`, each tab a grouped `Form` built from `SettingDescriptor`s (B.5.2); fixed width 720 pt; `ui.settingsWindow.selectedTab`; command `app.settings` (title variants "Settings…", "Folder Options…", "Options"); deep links through `DialogPresenting.showSettings(tab:anchor:)`.
- Notes: Immediate apply is a deliberate Mac adaptation (documented in the user guide); the confirmation for Restore Defaults replaces Windows' Cancel (D-10).

#### Folder Options, View tab (Settings ▸ View ▸ Advanced settings)

**VIEW-100 · Always show icons, never thumbnails** — `P1` · `full` · owner: ExplorerPreview(ThumbnailService)
- Behaviour: "Always show icons, never thumbnails" / „Immer Symbole statt Miniaturansichten anzeigen“, default off. On: every item view (all layouts, Tiles, Content, Home tiles) shows type or custom icons only, no thumbnails and no folder contents previews; no thumbnail requests are issued (saves CPU and network). It vetoes every folder's Show icon preview (VIEWS-G243).
- Mac implementation: Key `view.alwaysShowIcons` (Bool, false) checked by the resolver before `ThumbnailService` is asked.
- Notes: The preview pane and the details pane header follow their own settings (PANE area).

**VIEW-101 · Always show menus** — `P2` · `n/a` · owner: docs(FEATURES.md)
- Behaviour: Not offered: the macOS menu bar is always present, so there is nothing to show permanently.
- Mac implementation: No setting (B.6); `docs/FEATURES.md` lists it with the Mac alternative "the menu bar (always visible; Help ▸ search finds every command)".
- Notes: Windows 10 option (default off), absent from the Windows 11 list.

**VIEW-102 · Decrease space between items (compact view)** — `P1` · `full` · owner: ExplorerDialogsUI(SettingsWindow)
- Behaviour: The Settings row "Decrease space between items (compact view)" / „Abstand zwischen Objekten verringern (Kompaktansicht)“ is the same switch as View ▸ Compact View (VIEW-012); changing either updates the other immediately.
- Mac implementation: Key `view.compactView` (Bool, false).
- Notes: German uses „Objekten“ (D-12) instead of Windows' „Elementen“.

**VIEW-103 · Display file icon on thumbnails** — `P2` · `full` · owner: ExplorerDesign(ItemIconView)
- Behaviour: "Display file icon on thumbnails" / „Dateisymbol auf Miniaturansichten anzeigen“, default on: real thumbnails (never plain icons or folder previews) of 48 pt and larger get the icon of the item's default app (else the type icon) at 25 % of the thumbnail edge in the bottom-right corner with a subtle shadow; it is omitted where a cloud badge occupies that corner (VIEW-165).
- Mac implementation: Key `view.fileIconOnThumbnails` (Bool, true); icon from `NSWorkspace.urlForApplication(toOpen:)` → `IconService`, cached per UTType.
- Notes: —

**VIEW-104 · Display file size information in folder tips** — `P2` · `full` · owner: ExplorerBrowserUI(InfoTipController)
- Behaviour: "Display file size information in folder tips" / „Dateigrößeninformationen in Ordnertipps anzeigen“, default on: folder info tips include the folder's total size computed within the time budget of VIEW-171. Off: folder tips show no size and nothing is walked. On network volumes folder tips never compute a size (VIEWS-G273).
- Mac implementation: Key `view.folderTipSize` (Bool, true).
- Notes: —

**VIEW-105 · Display the full path in the title bar** — → specified in the navigation area (NAV): NAV-110

**VIEW-106 · Hidden files and folders (radio)** — `P0` · `full` · owner: ExplorerDialogsUI(SettingsWindow)
- Behaviour: Radio group "Don't show hidden files, folders, or drives" (default) / "Show hidden files, folders, and drives" (de: „Ausgeblendete Dateien, Ordner und Laufwerke nicht anzeigen“ / „… anzeigen“). It is the same setting as View ▸ Show ▸ Hidden Items (VIEW-085).
- Mac implementation: Key `view.showHiddenItems` (Bool, false).
- Notes: —

**VIEW-107 · Hide empty drives** — → specified in the devices area (DEV): DEV-005

**VIEW-108 · Hide extensions for known file types** — `P0` · `full` · owner: ExplorerCore(DisplayNameFormatter)
- Behaviour: Settings shows the Windows check box "Hide extensions for known file types" / „Erweiterungen bei bekannten Dateitypen ausblenden“, **unchecked by default** (extensions shown, D-08). When checked, an extension is hidden if its type is known: the extension maps to a declared (non-dynamic) UTType **and** an app is registered to open it. Rules in hide mode, in precedence order: (1) an item whose base name itself ends in a known extension ("invoice.pdf.app", "photo.jpg.command") always shows its full name (spoofing protection); (2) application bundles never show `.app`; (3) the per-file "Hide extension" flag set in Finder is honoured. In show mode every extension is shown and the per-file flag is ignored. Sorting and type-ahead use the displayed name. Rename edits only the base name while the extension is hidden (OPS area).
- Mac implementation: Key `view.showFileNameExtensions` (Bool, true; the check box is its inverse); `UTType(filenameExtension:)` + `!isDynamic`, LaunchServices default app lookup cached per UTType; `URLResourceKey.hasHiddenExtensionKey` read with the T0/T2 data.
- Notes: Windows' `AlwaysShowExt`/`NeverShowExt` registry lists have no Mac equivalent; `.app` is the Mac `NeverShowExt` case (Finder behaviour).

**VIEW-109 · Hide folder merge conflicts** — → specified in the operations area (OPS): OPS-062

**VIEW-110 · Hide protected operating system files (Recommended)** — `P1` · `full` · owner: ExplorerFileSystem(ItemAttributes)
- Behaviour: "Hide protected operating system files (Recommended)" / „Geschützte Systemdateien ausblenden (empfohlen)“, default on. Protected items are hidden even when hidden items are shown; they appear only when hidden items are shown **and** this option is off, and then ghosted like hidden items. Protected = the `SF_RESTRICTED` flag (SIP), the `com.apple.rootless` extended attribute, paths on the sealed system volume (`/System`, `/usr` except `/usr/local`, `/bin`, `/sbin`), and the metadata files `.DS_Store`, `.localized`, `.fseventsd`, `.Spotlight-V100`, `.DocumentRevisions-V100`, `.TemporaryItems`, `.Trashes`, `.VolumeIcon.icns`, `Icon\r`, `._*` (AppleDouble), `.com.apple.timemachine.donotpresent`. Unchecking asks first: "You have chosen to display protected operating system files. These files are required to start and run macOS. Deleting or editing them can make your Mac inoperable. Do you want to display these files?" / „Du hast festgelegt, geschützte Systemdateien anzuzeigen. Diese Dateien werden zum Starten und Ausführen von macOS benötigt. Wenn du sie löschst oder bearbeitest, funktioniert dein Mac möglicherweise nicht mehr. Möchtest du diese Dateien anzeigen?“ [Show Files] / [Dateien anzeigen] and [Cancel] / [Abbrechen] (default).
- Mac implementation: Key `view.hideProtectedSystemFiles` (Bool, true); View ▸ Show ▸ Protected Operating System Files (`view.protectedSystemFiles`, inverted). Classification from T0 flags and paths; the xattr probe is T2 and local-only.
- Notes: Windows defines "protected" as Hidden + System attributes; macOS has no System attribute, so the list above replaces it (DEV-121).

**VIEW-111 · Launch folder windows in a separate process** — → specified in the tabs area (TAB): TAB-057

**VIEW-112 · Restore previous folder windows at logon** — → specified in the tabs area (TAB): TAB-070

**VIEW-113 · Show drive letters** — `P2` · `partial` · owner: ExplorerSystem(VolumeService)
- Behaviour: Mapped to "Show device identifiers of volumes (disk3s1)" / „Geräte-IDs von Volumes anzeigen (disk3s1)“, default **off**. On: volume names in This Mac, the navigation pane and the address bar root get the BSD device name in parentheses ("Macintosh HD (disk3s1)"); network volumes get the server host ("Projects (nas.local)").
- Mac implementation: Key `view.showDeviceIdentifiers` (Bool, false); BSD name from DiskArbitration (`DADiskGetBSDName`), server from `volumeURLForRemountingKey`, both cached by `VolumeService` (no I/O at draw time, VIEWS-G260).
- Notes: Partial: macOS has no drive letters. ≠ Win default (on): BSD names are noise for most users. Typing `C:\` in the address bar is NAV-053.

**VIEW-114 · Show compressed or encrypted files in color** — `P2` · `partial` · owner: ExplorerDesign(ItemStyle)
- Behaviour: "Show compressed or encrypted files in color" / „Komprimierte oder verschlüsselte Dateien farbig anzeigen“, default off. On: names of transparently compressed items (`UF_COMPRESSED`) are drawn in `systemBlue`; encrypted disk images and encrypted PDFs in `systemGreen`. With "Differentiate without color" the lock badge of VIEW-163 marks encrypted items and the Attributes column letter C marks compressed ones.
- Mac implementation: Key `view.colorCompressedEncrypted` (Bool, false); compression from T0 `st_flags`; disk-image encryption detected lazily (T3, local volumes only) with `hdiutil isencrypted`; PDFs via `PDFDocument.isEncrypted`.
- Notes: Partial: macOS has no per-file EFS encryption; system colours keep both states distinguishable in Dark Mode.

**VIEW-115 · Show pop-up description for items** — `P1` · `full` · owner: ExplorerBrowserUI(InfoTipController)
- Behaviour: "Show pop-up descriptions for items" / „Popupbeschreibungen für Objekte anzeigen“, default on, enables the hover info tips of VIEW-170–VIEW-172. The truncated-name tooltip (VIEW-173) is independent of it.
- Mac implementation: Key `view.showInfoTips` (Bool, true).
- Notes: Windows label "Show pop-up description for folder and desktop items".

**VIEW-116 · Show preview handlers in preview pane** — → specified in the panes area (PANE): PANE-096

**VIEW-117 · Show status bar** — → specified in the panes area (PANE): PANE-100

**VIEW-118 · Show sync provider notifications** — `P2` · `n/a` · owner: docs(FEATURES.md)
- Behaviour: Not offered: the Windows option controls advertising banners of sync providers inside Explorer. MacExplorer never shows promotions; iCloud and File Provider errors are always shown inline where they occur.
- Mac implementation: No setting (B.6); `docs/FEATURES.md` lists it with the Mac alternative "provider status and errors in the Status column and details pane (DEV-062)".
- Notes: —

**VIEW-119 · Use check boxes to select items** — `P1` · `full` · owner: ExplorerDialogsUI(SettingsWindow)
- Behaviour: The Settings row "Use check boxes to select items" / „Kontrollkästchen zur Auswahl von Objekten verwenden“ (default off) is the same switch as View ▸ Show ▸ Item Check Boxes (VIEW-083).
- Mac implementation: Key `view.itemCheckBoxes` (Bool, false).
- Notes: Windows turns it on automatically on some touch devices; MacExplorer never does.

**VIEW-120 · Use Sharing Wizard (Recommended)** — `P2` · `n/a` · owner: docs(FEATURES.md)
- Behaviour: Not offered: macOS has no sharing wizard; file sharing is configured in System Settings ▸ General ▸ Sharing and permissions in Properties ▸ Security.
- Mac implementation: No setting (B.6); `docs/FEATURES.md` lists the Mac alternative "System Settings ▸ General ▸ Sharing (deep link `x-apple.systempreferences:com.apple.Sharing-Settings.extension`) and Properties ▸ Security".
- Notes: —

**VIEW-121 · When typing into list view** — → specified in this area: VIEW-187 (setting `view.typingInList`, default "Select the typed item in the view") and in the search area (SRCH): SRCH-006 (the "Automatically type into the search box" mode, `typeIntoSearchBox`)

**VIEW-122 · Navigation pane: Always show availability status** — → specified in the panes area (PANE): PANE-016

**VIEW-123 · Navigation pane: Expand to open folder** — → specified in the panes area (PANE): PANE-020

**VIEW-124 · Navigation pane: Show all folders** — → specified in the panes area (PANE): PANE-013

**VIEW-125 · Navigation pane: Show libraries** — → specified in the panes area (PANE): PANE-011

**VIEW-126 · Navigation pane: Show network** — → specified in the panes area (PANE): PANE-017

**VIEW-127 · Navigation pane: Show This PC** — → specified in the panes area (PANE): PANE-017

**VIEW-128 · Keep all legacy Advanced settings** — `P1` · `full` · owner: ExplorerDialogsUI(SettingsWindow)
- Behaviour: Settings ▸ View ▸ Advanced settings contains every applicable Windows 11 option, including those that build 23481 removed and 23486 restored, in the Windows order: Always show icons, never thumbnails · Decrease space between items (compact view) · Display file icon on thumbnails · Display file size information in folder tips · Display the full path in the title bar and tabs · Enable window preloading for faster launch times · Hidden files and folders · Hide empty drives · Hide extensions for known file types · Hide folder merge conflicts · Hide protected operating system files · Show device identifiers of volumes · Show compressed or encrypted files in color · Show pop-up descriptions for items · Show rich previews in the preview pane · Show status bar · Use check boxes to select items · When typing into list view. "Restore previous folder windows at logon" lives on the General tab; the Navigation pane group on the Navigation tab. The not-applicable options (VIEW-101, VIEW-111, VIEW-118, VIEW-120) are listed in the user guide and `docs/FEATURES.md` instead of being silently dropped.
- Mac implementation: Rows `view.alwaysShowIcons`, `view.compactView`, `view.fileIconOnThumbnails`, `view.folderTipSize`, `view.fullPathInTitle`, `view.windowPreloading`, `view.showHiddenItems`, `view.hideEmptyDrives`, `view.showFileNameExtensions`, `view.hideFolderMergeConflicts`, `view.hideProtectedSystemFiles`, `view.showDeviceIdentifiers`, `view.colorCompressedEncrypted`, `view.showInfoTips`, `view.showRichPreviews`, `view.showStatusBar`, `view.itemCheckBoxes`, `view.typingInList` (B.2.2 order).
- Notes: —

#### Folder Options, Search tab

**VIEW-135 · Search tab: Don't use the index when searching in file folders for system files** — → specified in the search area (SRCH): SRCH-070

**VIEW-136 · Search tab: Include system directories** — → specified in the search area (SRCH): SRCH-067

**VIEW-137 · Search tab: Include compressed files (ZIP, CAB…)** — → specified in the search area (SRCH): SRCH-068

**VIEW-138 · Search tab: Always search file names and contents** — → specified in the search area (SRCH): SRCH-066

#### Visual states

**VIEW-140 · Hidden items drawn semi-transparent** — `P0` · `full` · owner: ExplorerDesign(ItemStyle)
- Behaviour: When hidden items are shown, hidden and protected items are drawn with the icon at 50 % opacity and the label in `secondaryLabelColor`, in every layout. With Increase Contrast the icon uses 60 % opacity and an `eye.slash` mini-badge (VIEW-165) so the state stays perceivable. VoiceOver appends "hidden" / „ausgeblendet“ to the item description.
- Mac implementation: `ItemIconView.alphaValue`; `NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast` observed via `accessibilityDisplayOptionsDidChangeNotification`.
- Notes: Plan §5.3.

**VIEW-141 · Cut items drawn semi-transparent** — `P0` · `full` · owner: ExplorerModel(FileClipboard)
- Behaviour: After Cut (`⌘X`), the cut items are drawn like hidden items (icon 50 %, secondary label) in every window, tab and pane that shows them — in expanded Details also their visible descendants (VIEWS-G235) — until (a) a paste completes the move, (b) the pasteboard is replaced by another copy or cut in any app, or (c) `⎋` in the item list cancels the pending cut (the ghosting ends and the files stay on the pasteboard as a copy). VoiceOver appends "cut" / „ausgeschnitten“ (A11Y-G027).
- Mac implementation: `FileClipboard` publishes the observable `cutItemIDs`; views apply the style. The cut marker is bound to `NSPasteboard.general.changeCount`, checked on app activation and every 0.5 s while the app is active (no pasteboard notification exists). Commands `edit.cut`, `view.stop` (`⎋` order, Appendix A §3.1).
- Notes: Essential for the P0 cut/paste goal; cut/paste semantics are OPS-002/OPS-003.

**VIEW-142 · Selection highlight (active / inactive)** — `P0` · `full` · owner: ExplorerDesign(ItemStyle)
- Behaviour: Mac look, not Windows look: Details and Content rows use the full-row accent highlight (`selectedContentBackgroundColor`, alternate text colour) while the view is first responder in the key window, and the gray unemphasized highlight otherwise. Icon layouts draw a rounded rectangle behind the icon and a pill behind the label; Tiles a rounded rectangle around the tile. Selection follows the system accent colour; Increase Contrast adds a 1 pt border.
- Mac implementation: `NSTableRowView.isEmphasized`, `unemphasizedSelectedContentBackgroundColor`; collection item views observe `window.isKeyWindow` and first-responder status.
- Notes: The core "Mac presentation" adaptation.

**VIEW-143 · Hover highlight** — `P1` · `full` · owner: ExplorerBrowserUI(HoverTracker)
- Behaviour: "Highlight items under the pointer" / „Objekte unter dem Zeiger hervorheben“, default on: the row or item under the pointer gets a subtle quaternary fill (no animation); only in the key window; suppressed during live scrolling and drags. In single-click mode hovering also underlines the name and selects after 400 ms (VIEW-092).
- Mac implementation: Key `view.highlightOnHover` (Bool, true); `NSTrackingArea` (`.mouseEnteredAndExited`, `.activeInKeyWindow`) per row/item view; fill `NSColor.quaternaryLabelColor` at 50 %.
- Notes: Finder has no hover highlight; Windows always has one.

**VIEW-144 · Keyboard focus ring** — `P1` · `full` · owner: ExplorerBrowserUI(SelectionController)
- Behaviour: The focused item (keyboard cursor) is drawn with a 2 pt dashed focus ring in `keyboardFocusIndicatorColor` when it differs from the selection (after `⌥`+arrows, VIEW-186) or while the view is first responder and the last interaction was the keyboard; after mouse clicks the ring stays hidden until a key is used. VoiceOver focus follows the focused item.
- Mac implementation: `focusedItemID` in `SelectionModel`; the ring is drawn by the row/item view; `accessibilityFocused` and `NSAccessibility.post(element:notification: .focusedUIElementChanged)`.
- Notes: AppKit tables have no separate focused-row concept, so it is modelled explicitly.

**VIEW-145 · Drop-target highlight** — `P1` · `full` · owner: ExplorerBrowserUI(DropTargetController)
- Behaviour: While dragging over a folder item it is highlighted as drop target; over a file or empty space the view's folder is the target and the whole view is highlighted (in expanded Details see VIEWS-G236). The drop description (OPS-024, D-74: "Move to “Documents”" / „Nach „Dokumente“ verschieben“, "Copy to …", "Create Alias in …") appears next to the pointer while `files.drag.showDropDescription` is on (OPS-024). Folders in the content area do not spring open unless "Open folders while dragging over them" is on (default off); tabs and navigation-pane nodes still spring open (OPS/PANE areas).
- Mac implementation: `NSOutlineView.setDropItem(_:dropChildIndex:)` / `NSCollectionView` drop highlight; `NSSpringLoadingDestination` gated by `files.drag.springLoadedFolders` (Bool, false) with the trigger of `accessibility.springLoading`.
- Notes: Operation semantics are OPS-026.

**VIEW-146 · Dark mode, accent color, accessibility display options** — `P0` · `full` · owner: ExplorerDesign(Theme)
- Behaviour: All item views use semantic system colours only (tag colours excepted) and update immediately on appearance, accent-colour and contrast changes. Reduce Transparency: the chrome falls back to opaque materials. Increase Contrast: stronger borders, VIEW-140 badge, labels on custom backgrounds get plates (VIEWS-G246). Differentiate Without Color: every colour-only signal gets a shape or text (VIEW-114 badges, tag names in tooltips, cloud status symbols). Reduce Motion (system or `accessibility.reduceMotion = always`): no crossfades, chevron rotation or insert/remove animations.
- Mac implementation: `effectiveAppearance` observation, `NSWorkspace.accessibilityDisplayOptionsDidChangeNotification`; snapshot renders in light/dark and en/de (`make snapshots`).
- Notes: —

#### Thumbnails and icons

**VIEW-150 · File type icons** — `P0` · `full` · owner: ExplorerPreview(IconService)
- Behaviour: Every item shows its system icon at the exact layout size (16/32/48/96/256 pt and zoom steps): documents the icon of their type, applications their bundle icon (with the system's icon style: light, dark, tinted, clear), folders the folder icon or their custom icon. On network and slow volumes custom icons are shown only when "Show custom icons" is on (VIEWS-G273).
- Mac implementation: `NSWorkspace.shared.icon(for: UTType)` cached per UTType × size × appearance for plain documents; `icon(forFile:)` only for items that can carry custom icons (applications, items with the custom-icon FinderInfo flag, folders with `Icon\r`); 32 MB icon cache (VIEWS-G282); key `view.network.customIcons` (Bool, false).
- Notes: —

**VIEW-151 · Image thumbnails** — `P0` · `full` · owner: ExplorerPreview(ThumbnailService)
- Behaviour: Images (JPEG, PNG, GIF, BMP, TIFF, ICO, HEIC/HEIF, AVIF, WebP, RAW, PSD, SVG and everything else ImageIO or a Quick Look extension supports) show thumbnails in Medium and larger icons, Tiles, Content and Details at 32 pt with icon preview. Aspect ratio is preserved and fitted into the square; EXIF orientation is honoured; the bare image is shown without page border or shadow.
- Mac implementation: `QLThumbnailGenerator.shared.generateBestRepresentation(for:)` with `Request(fileAt:size:scale:representationTypes: .thumbnail)`; fallback `CGImageSourceCreateThumbnailAtIndex` with `kCGImageSourceCreateThumbnailFromImageIfAbsent`, `kCGImageSourceThumbnailMaxPixelSize`, `kCGImageSourceCreateThumbnailWithTransform`.
- Notes: Pipeline and placeholders in VIEW-157.

**VIEW-152 · Video thumbnails** — `P0` · `full` · owner: ExplorerPreview(ThumbnailService)
- Behaviour: Videos show a frame (or the embedded cover) as thumbnail; formats AVFoundation cannot decode (for example MKV or WebM without a Quick Look extension) show the type icon. Optional duration badge ("3:12") at the bottom-left of the thumbnail in Large and Extra large icons, default off.
- Mac implementation: `QLThumbnailGenerator`; fallback `AVAssetImageGenerator` at min(10 % of the duration, 3 s) with `appliesPreferredTrackTransform = true`; key `view.icons.videoDurationBadge` (Bool, false).
- Notes: —

**VIEW-153 · PDF and document thumbnails** — `P0` · `full` · owner: ExplorerPreview(ThumbnailService)
- Behaviour: PDFs show their first page; Pages, Numbers, Keynote, Office documents, RTF, HTML and fonts show Quick Look thumbnails; plain text shows a text-page thumbnail. Documents are drawn with a page border and shadow; encrypted PDFs show the type icon.
- Mac implementation: `QLThumbnailGenerator` with `iconMode = true` for documents; PDF fallback `PDFDocument(url:)?.page(at: 0)?.thumbnail(of:for: .mediaBox)`.
- Notes: —

**VIEW-154 · Other thumbnail formats** — `P1` · `partial` · owner: ExplorerPreview(ThumbnailService)
- Behaviour: Fonts (glyph sample), USDZ/Reality/OBJ models (STL and 3MF: VIEW-159), audio files with embedded artwork, `.webloc` (link icon), application bundles (bundle icon), archives (type icon), and every format with an installed third-party Quick Look thumbnail extension show thumbnails automatically. Windows `.exe` and `.lnk` files show their type icon only.
- Mac implementation: `QLThumbnailGenerator` (system and third-party `QLThumbnailProvider` extensions); audio fallback AVFoundation `commonKeyArtwork`.
- Notes: Partial: no system thumbnailer for Windows executables and shortcut targets.

**VIEW-155 · Folder thumbnails with contents preview** — `P1` · `full` · owner: ExplorerPreview(FolderThumbnailComposer)
- Behaviour: With "Show folder contents on folder icons" / „Ordnerinhalt auf Ordnersymbolen anzeigen“ on (default; network volumes: separate setting, default off), folders in Medium and larger icons show up to two thumbnails of contained images, PDFs or documents (non-hidden, first by natural name) between the back and front layers of the macOS folder icon; the icon remains a blue macOS folder. A folder picture chosen in Properties ▸ Customize (PANE-139) replaces the composite; a custom folder icon (PANE-140) always wins and disables the preview. No preview inside dataless folders (VIEWS-G274) or while "Always show icons, never thumbnails" is on. The composite updates when the folder's contents change.
- Mac implementation: `FolderThumbnailComposer` enumerates at most the first batch of children within 50 ms, requests small child thumbnails from `ThumbnailService`, draws them between two layers derived from `NSWorkspace.shared.icon(for: .folder)`; cached (charged to the thumbnail byte budget, VIEWS-G282) and invalidated by the folder's change events. Keys `view.icons.folderContentPreviews` (Bool, true), `view.network.folderPreviews` (Bool, false).
- Notes: —

**VIEW-156 · Custom folder picture and folder icon** — → specified in the panes area (PANE): PANE-139

**VIEW-157 · Thumbnail pipeline, cache and placeholders** — `P0` · `full` · owner: ExplorerPreview(ThumbnailService)
- Behaviour: Thumbnails are generated asynchronously and never block scrolling or the main thread. The type icon is shown until the thumbnail arrives, then crossfades in (0.15 s, none with Reduce Motion). Requests for visible items go first, then the prefetch window (local volumes only); requests for items that leave the visible and prefetch range are cancelled. A changed file gets a new thumbnail. Advanced ▸ Maintenance [Clear Thumbnail Cache] / [Miniaturansichten-Cache leeren] empties the memory cache and shows the current use.
- Mac implementation: `ThumbnailService` actor with in-flight de-duplication; priorities from the `MetadataScheduler` (VIEWS-G272; `prefetchItemsAt` for collections, visible rows for tables); `QLThumbnailGenerator.cancel(_:)`; concurrency = CPU count locally, 2 per network volume; memory `NSCache` keyed by (file ID, modification date, size, point size, scale) with byte cost (VIEWS-G282). No own disk cache (plan §4.8, B.6); Quick Look keeps its own.
- Notes: The research's on-disk HEIC cache is not adopted (B.6).

**VIEW-158 · Thumbnails on network, removable and cloud locations** — `P1` · `partial` · owner: ExplorerPreview(ThumbnailService)
- Behaviour: Network and slow volumes: thumbnails with "Show thumbnails" (Settings ▸ View ▸ Network and slow volumes, default on) for visible items only, at most 2 concurrent jobs per volume, started after scrolling has paused 150 ms. Removable volumes follow their performance class (VIEWS-G270). Cloud items that are not downloaded never trigger a download: they show the provider's thumbnail when Quick Look gets one, otherwise the type icon with a cloud badge. Items in TCC-protected locations without consent show icons and never re-prompt per item.
- Mac implementation: Key `view.network.thumbnails` (Bool, true); dataless policy of VIEWS-G274; volume class from `VolumeClassifier`.
- Notes: Partial: depends on providers supplying thumbnails for evicted files.

**VIEW-159 · 3D model thumbnails (STL, 3MF)** — `P1` · `full` · owner: ExplorerPreview(ModelThumbnailRenderer)
- Behaviour: `.3mf` and `.stl` files show the model as their thumbnail wherever thumbnails appear (icon layouts, Tiles, Content, details pane, Properties, conflict dialog), without a page border and on a transparent background. A 3MF file shows the picture its slicer stored (the plate in its filament colours) when there is one of at least 128 pixels that is not blank; otherwise, and for every STL file, MacExplorer draws the triangles from the front right, slightly above, with the build direction (Z) up. Damaged files, files without a model and models above the limits keep the type icon (an STL file: Quick Look's picture, if it has one). Cloud-only files are never read (VIEW-158).
- Mac implementation: own readers (`STLParser` for binary and ASCII STL; `ThreeMFPackage` for 3MF with units, components, transforms, several objects and the Production Extension of Bambu Studio and OrcaSlicer) and a depth-buffered CPU rasterizer on two background queues, cancellable. Files are untrusted: at most 2 million triangles, 256 MB per STL file, 256 MB of uncompressed XML and 100,000 placements per 3MF file; no document type declarations. A Quick Look thumbnail extension for 3MF takes precedence.
- Notes: macOS 27 has no Quick Look, Model I/O or RealityKit support for 3MF, and its STL thumbnail is a flat grey front view. Colours and materials inside a 3MF file are not read. Other model formats: VIEW-154.

#### Overlays

**VIEW-160 · Alias and symbolic link arrow overlay** — `P0` · `full` · owner: ExplorerPreview(IconService) + ExplorerDesign(ItemIconView)
- Behaviour: Finder aliases, symbolic links, Windows `.lnk` shortcuts (DEV-181) and `.url` internet shortcuts (DEV-180) show the same curved arrow badge at the bottom-left of their icon or thumbnail (position per VIEW-165) in every layout and at every icon size from 16 to 256 pt, in the navigation pane and in the details pane (Mac alias style). A regular file never shows it. A broken alias or link shows the broken-link badge instead when enabled (VIEW-164). The badge state is part of the item's accessibility description (A11Y-G002): "alias" / „Alias“ for aliases, `.lnk` and `.url` files, "symbolic link" / „symbolischer Link“ for symbolic links.
- Mac implementation: Split per plan §4.2 — `IconService` (ExplorerPreview) **composes** the badge, `ItemIconView` (ExplorerDesign) **displays** it. `IconService` decides from the T0 keys `isAliasFileKey`/`isSymbolicLinkKey` and the `.lnk`/`.url` type whether the arrow applies and returns the icon composited with it, cached per type + badge; `NSWorkspace.icon(forFile:)` already contains the arrow for Finder aliases, so nothing is added there; symbolic links, `.lnk` and `.url` get a bundled arrow asset (the system `AliasBadgeIcon` resource is private). When a thumbnail replaces the icon, `IconService` supplies the badge image on its own and `ItemIconView` lays it over the thumbnail as a badge sublayer at the VIEW-165 position. `ItemIconView` never renders the arrow itself; it shows what `IconService` returns and adds the badge state to the accessibility description. The navigation pane and the details pane use the same `IconService` output.
- Notes: This entry is the single owner of the arrow overlay, with one priority (P0) for aliases, symbolic links, `.lnk` and `.url`; DEV-182 (devices area) is a cross-reference to it.

**VIEW-161 · Sync / availability status overlays and Status column** — → specified in the devices area (DEV): DEV-062

**VIEW-162 · Shared overlay** — → specified in the devices area (DEV): DEV-070

**VIEW-163 · Lock / encrypted / compressed overlays** — `P2` · `partial` · owner: ExplorerDesign(ItemIconView)
- Behaviour: Locked items (user immutable flag) and encrypted disk images show a lock badge at the top-right. Transparently compressed items get no badge (common on system files); they are coloured only with VIEW-114.
- Mac implementation: `UF_IMMUTABLE` from T0 flags; disk-image encryption as in VIEW-114.
- Notes: Partial: no per-file encryption on macOS.

**VIEW-164 · Mac-specific badges (quarantine, broken link, tags)** — `P2` · `full` · owner: ExplorerDesign(ItemIconView)
- Behaviour: "Mark files downloaded from the internet" / „Aus dem Internet geladene Dateien kennzeichnen“ (default off) badges quarantined files; "Mark broken aliases and links" / „Defekte Aliasse und Links kennzeichnen“ (default on) replaces the alias arrow by a broken-link badge when the target is missing; Finder tag dots follow VIEW-210. On network volumes both badges are off (VIEWS-G273).
- Mac implementation: Keys `view.icons.quarantineBadge` (Bool, false), `view.icons.brokenAliasBadge` (Bool, true); quarantine from the `com.apple.quarantine` xattr (T2), link status per `linkStatus` (Appendix C §C.1.4, local volumes only by default).
- Notes: Windows shows "blocked" state only in Properties.

**VIEW-165 · Overlay positions and priority** — `P1` · `full` · owner: ExplorerDesign(ItemIconView)
- Behaviour: Fixed badge positions on the icon frame, each ¼ of the icon edge (minimum 10 pt): bottom-left alias/link arrow (or broken-link badge); bottom-right cloud/sync status (DEV-062); top-right lock, with the quarantine badge to its left; top-left the item check box (VIEW-191), else the hidden `eye.slash` badge (VIEW-140). Inside thumbnails: the file icon of VIEW-103 at the bottom-right unless a cloud badge is present; the video duration badge at the bottom-left unless an alias arrow is present. In Details, the cloud state is shown in the Status column when that column is visible and as the bottom-right badge otherwise. Several badges coexist; there is no handler limit.
- Mac implementation: `ItemIconView` badge sublayers; accessibility description lists every badge state.
- Notes: Windows allows one overlay from 15 registered handler slots.

#### Info tips

**VIEW-170 · File info tips** — `P1` · `full` · owner: ExplorerBrowserUI(InfoTipController)
- Behaviour: With pop-up descriptions on (VIEW-115), resting the pointer on an item for the system tooltip delay shows an info tip with "Title: value" lines from Appendix C §C.2.4 (column "Info tip"): any file Type, Size, Date modified ("Type: Text Document / Size: 1.23 KB / Date modified: 9/25/2026 2:03 PM"; de „Typ: Textdokument / Größe: 1,23 KB / Änderungsdatum: 25.09.2026 14:03“); images Item type, Dimensions, Size; audio Contributing artists, Album, Length; video Length, Dimensions, Size; PDF and office documents Type, Authors, Size, Date modified; applications Type, Version, Size; aliases Type, Link target; internet shortcuts URL; Trash items Original location, Date deleted, Size. Empty values are omitted; slow values fill in while the tip is open. The tip hides on scroll, key press, mouse-down, pointer exit and `⎋`. With "Show pop-up descriptions for the keyboard focus" (default on) the tip also appears for the keyboard-focused item after the same delay. The same text is the item's VoiceOver help.
- Mac implementation: A borderless tooltip-style `NSPanel` (not `NSView.toolTip`, which cannot update asynchronously); values via the `MetadataScheduler`; keys `view.showInfoTips` (Bool, true), `accessibility.infoTipsForKeyboardFocus` (Bool, true).
- Notes: PANE-105 describes the same tooltip from the panes inventory; this entry defines it.

**VIEW-171 · Folder info tips** — `P1` · `full` · owner: ExplorerBrowserUI(InfoTipController)
- Behaviour: Folder tips show "Date created: …", "Size: 12.3 MB" (only with VIEW-104; computed within 1.5 s — when the budget runs out "Size: more than 12.3 MB" / „Größe: mehr als 12,3 MB“), "Folders: A, B, C" and "Files: x.txt, y.txt, …" (the first five names each in natural order, "…" when more exist; de „Ordner:“, „Dateien:“), or "Empty folder" / „Leerer Ordner“. Hidden items are listed only while hidden items are shown. On network volumes names only, no size; inside dataless folders nothing is enumerated.
- Mac implementation: Async enumeration via `FileSystemAccess` (T0 names only) with a 1.5 s budget, cancelled when the tip closes.
- Notes: —

**VIEW-172 · Volume info tips** — `P2` · `full` · owner: ExplorerBrowserUI(InfoTipController)
- Behaviour: Volumes show "Space free: 123 GB" and "Total size: 465 GB" (de „Freier Speicher: 123 GB“, „Gesamtgröße: 465 GB“) from the capacity cache without I/O; when the cached value is older than 5 minutes a line "Updated 7 minutes ago" / „Vor 7 Minuten aktualisiert“ follows.
- Mac implementation: `VolumeCapacityCache` (VIEWS-G261); sizes formatted per `view.sizeUnits`.
- Notes: —

**VIEW-173 · Truncated-name tooltip** — `P1` · `full` · owner: ExplorerBrowserUI(InfoTipController)
- Behaviour: Any truncated name in any layout shows the full name on hover (in Details as an in-place expansion over the cell); it works independently of VIEW-115. When an info tip is shown, the full name is its first line instead.
- Mac implementation: `tableView(_:shouldShowCellExpansionFor:row:)` → true in Details; custom expansion tooltip for collection layouts.
- Notes: —

#### Selection mechanics

**VIEW-180 · Click / click on empty space** — `P0` · `full` · owner: ExplorerBrowserUI(SelectionController)
- Behaviour: A click on an item selects it, deselects all others and sets the anchor and the focused item. A click on empty space deselects everything (the focused item stays). In Details and Content a click anywhere on a row selects it (full-row selection); a drag from the empty part of a Details row starts a rubber band (VIEW-183). A slow second click on the name of the only selected item starts rename (OPS-083, `accessibility.renameByClickingName`).
- Mac implementation: Native `NSTableView`/`NSCollectionView` click handling with `allowsEmptySelection = true`; explicit `anchorID` and `focusedItemID` in `SelectionModel`.
- Notes: —

**VIEW-181 · ⌘-click toggle** — `P0` · `full` · owner: ExplorerBrowserUI(SelectionController)
- Behaviour: `⌘`-click toggles one item's selection without affecting the others and moves the focus and the anchor to it.
- Mac implementation: Native `⌘`-click handling; `SelectionModel` updates anchor and focus.
- Notes: Windows Ctrl+click; `⌃`-click is the secondary click on the Mac.

**VIEW-182 · ⇧-click range, ⌘⇧-click additive range** — `P0` · `full` · owner: ExplorerBrowserUI(SelectionController)
- Behaviour: `⇧`-click selects the range from the anchor to the clicked item and replaces the selection; `⌘⇧`-click adds that range to the existing selection. The range follows display order: reading order in grids, column-major in List, row order across groups and expanded levels in Details. The anchor does not move on `⇧`-click.
- Mac implementation: Native `⇧`-click in tables; `⌘⇧`-click handled in the selection delegate (`tableView(_:selectionIndexesForProposedSelection:)` / collection `shouldSelectItemsAt`) because AppKit treats `⌘⇧` like `⇧`; anchor from `SelectionModel`.
- Notes: —

**VIEW-183 · Rubber-band (marquee) selection** — `P0` · `full` · owner: ExplorerBrowserUI(RubberBandController)
- Behaviour: Dragging from empty space (in Details also from the empty part of a row outside the name text, and from below the last row) draws a translucent accent rectangle that selects intersecting items live; `⌘`-drag toggles items relative to the selection that existed when the drag started; `⇧`-drag adds to it. The view autoscrolls when the pointer nears an edge. A drag that starts on an item's icon or name starts a file drag instead (OPS area). Keyboard alternative: `⇧`+arrows, Select All, Invert Selection (A11Y-G041).
- Mac implementation: `NSCollectionView` native marquee (`isSelectable`, `allowsMultipleSelection`); Details: a marquee overlay layer on the outline view's document view, hit-testing with `rows(in:)` and autoscrolling via `autoscroll(with:)` on a timer; style `selectedContentBackgroundColor` at 20 % with a 1 pt border.
- Notes: `NSTableView` has no marquee (it drag-selects contiguous rows), so it is custom.

**VIEW-184 · Keyboard navigation per layout** — `P0` · `full` · owner: ExplorerBrowserUI(SelectionController)
- Behaviour: Arrow keys move the focus and select the new item. Grids (icons, Tiles, label Right): `←`/`→` move within the row and continue on the previous/next row at its ends; `↑`/`↓` move one row in the same column (to the row's last item when that row is shorter). List: `↑`/`↓` within a column, `←`/`→` to the same row of the neighbouring column. Details and Content: `↑`/`↓`; with disclosure triangles `→`/`←` expand/collapse (VIEWS-G231). `Home`/`End` (`fn←`/`fn→`) select the first/last item and scroll to it; `PgUp`/`PgDn` (`fn↑`/`fn↓`) move the selection by one visible page. Group headers are stops (VIEW-051). `↩` opens (VIEW-195), `⌘↑` goes up and `⌘↓` opens (NAV area), `⌫` goes back (NAV-091), `F2` renames (OPS-083).
- Mac implementation: Overrides of `moveUp(_:)`, `moveDown(_:)`, `moveLeft(_:)`, `moveRight(_:)`, `scrollToBeginningOfDocument(_:)`, `scrollToEndOfDocument(_:)`, `scrollPageUp(_:)`, `scrollPageDown(_:)` in the item views; layout-aware neighbour lookup provided by each custom layout. Responder-level bindings of Appendix A §3.1.
- Notes: Home/End move the selection (Windows), unlike Mac text views; documented in the shortcut reference.

**VIEW-185 · ⇧+arrow range extension and anchor** — `P0` · `full` · owner: ExplorerBrowserUI(SelectionController)
- Behaviour: `⇧` with arrows, `Home`, `End`, `PgUp` or `PgDn` selects the range from the anchor to the new focus, replacing the previous range from the same anchor. Click, `⌘`-click and plain arrow moves set the anchor.
- Mac implementation: Native in tables; anchor + focus model in the collection layouts.
- Notes: —

**VIEW-186 · Focus-only move (⌥+arrows) and ⌥Space** — `P1` · `full` · owner: ExplorerBrowserUI(SelectionController)
- Behaviour: `⌥`+arrows move the focus ring (VIEW-144) without changing the selection; `⌥Space` toggles the focused item's selection, allowing non-contiguous keyboard selection. In Details with disclosure triangles, `⌥→`/`⌥←` are recursive expand/collapse (VIEWS-G231) and only `⌥↑`/`⌥↓` move the focus. Plain `Space` is Quick Look (Mac convention), not select.
- Mac implementation: `keyDown(with:)` in the item views; command `select.toggleFocused` (`⌥Space[I]`; Finder preset `⇧Space[I]`, whose `⌥Space` is Quick Look in full screen).
- Notes: Windows Ctrl+arrows / Ctrl+Space map to `⌥` because `⌃`+arrows are Mission Control and `⌃Space` switches input sources (Appendix A §7 row 15).

**VIEW-187 · Type-ahead selection** — `P0` · `full` · owner: ExplorerBrowserUI(TypeSelectController)
- Behaviour: With "When typing into list view: Select the typed item in the view" (`view.typingInList` = selectTypedItem, default), typing printable characters in any layout selects and focuses the first item in display (sort) order whose displayed name (with or without extension as displayed, localized names) starts with the typed text, case- and diacritic-insensitively; a typed `:` counts as `/` (NAV-G006). Every new prefix is matched from the first item of the view, not from the focused item (Appendix A §3.1). Characters typed within the type-ahead delay (`accessibility.typeAheadDelay`, default 1.0 s) extend the prefix; after a pause a new search starts. Repeating one character cycles through the items that start with it, beginning after the focused item and wrapping around. The match is scrolled into view; nothing changes when there is no match. Items in collapsed groups are skipped; in expanded Details all visible rows count, in display order across levels. Space is added to the prefix only while one is being typed; otherwise it opens Quick Look. Dead keys and Option characters compose normally (German `⌥L` = "@"); type-ahead is inactive while marked text exists. The other mode ("Automatically type into the search box", `typeIntoSearchBox`) is SRCH-006.
- Mac implementation: The single `TypeSelectController` of NAV-093 serves the Details `NSOutlineView` and every `NSCollectionView` layout. Matching is done by `TypeSelectMatcher` (ExplorerCore) with `range(of:options: [.anchored, .caseInsensitive, .diacriticInsensitive])`; the text comes from `event.characters`, not `charactersIgnoringModifiers` (Appendix A conflict #63). AppKit's own type select is off (`NSTableView.allowsTypeSelect = false`, inherited by `NSOutlineView`), so keystrokes are never handled twice. Keys `view.typingInList` (selectTypedItem | typeIntoSearchBox), `accessibility.typeAheadDelay` (Double 0.5–5.0 s, 1.0).
- Notes: Same controller and rules as NAV-093, which also covers the navigation tree and the tab strip, and as Appendix A §3.1 (printable characters). No echo of the typed prefix is shown.

**VIEW-188 · Select All** — `P0` · `full` · owner: ExplorerModel(SelectionModel)
- Behaviour: Edit ▸ Select All / „Alles auswählen“ (`⌘A`, also command bar "…") selects every visible item after hidden-item and column filtering, including the items of collapsed groups; in expanded Details all visible rows at all levels. In text fields `⌘A` selects text.
- Mac implementation: Command `select.all`, the nil-targeted `selectAll(_:)` (Appendix A rule 10); VoiceOver announcement per VIEW-194.
- Notes: Windows behaviour for collapsed groups is reported, not verified.

**VIEW-189 · Select None** — `P0` · `full` · owner: ExplorerModel(SelectionModel)
- Behaviour: Edit ▸ Select None / „Nichts auswählen“ (`⌥⌘A`, also command bar "…") clears the selection; the focused item stays.
- Mac implementation: Command `select.none`.
- Notes: Finder's "Deselect All" key; Windows has no shortcut.

**VIEW-190 · Invert Selection** — `P1` · `full` · owner: ExplorerModel(SelectionModel)
- Behaviour: Edit ▸ Invert Selection / „Auswahl umkehren“ (`⌥⇧⌘A`, also command bar "…") selects every visible item (same set as Select All) that was not selected and deselects the others; the focused item stays.
- Mac implementation: Command `select.invert`.
- Notes: `⇧⌘A` is avoided (Finder "Applications").

**VIEW-191 · Check-box selection and header "select all" box** — `P1` · `full` · owner: ExplorerBrowserUI(SelectionController)
- Behaviour: With item check boxes on (VIEW-083): each item has a check box — top-left of the icon in icon layouts and Tiles, left of the icon in Details (after the disclosure chevron) and Content. Check boxes are visible on hover, on selected items, and on all items while the selection is not empty. Clicking a check box toggles that item like `⌘`-click. Details shows a check box in the Name header that selects all visible items or none, with a mixed state for a partial selection. Accessibility labels "Select item" / „Objekt auswählen“ and "Select all" / „Alle auswählen“.
- Mac implementation: `NSButton(checkboxWithTitle:target:action:)` in cell/item views bound to the selection; custom `NSTableHeaderCell` for the Name column drawing and hit-testing the header box; key `view.itemCheckBoxes`.
- Notes: Windows' visibility rule is partly unverified; the rule above is binding.

**VIEW-192 · Secondary-click selection semantics** — `P0` · `full` · owner: ExplorerBrowserUI(ContextMenuController)
- Behaviour: Secondary click (right click, `⌃`-click, two-finger click) on an unselected item selects only that item, then shows its context menu; on an item inside the selection it keeps the selection and shows the menu for the whole selection; on empty space it clears the selection and shows the background menu (Appendix A §5.5). `⇧⌘M`, `⇧F10`, the PC Menu key and `⌃↩` open the context menu of the focused item at its rectangle; VoiceOver's "Show menu" action does the same.
- Mac implementation: Override `menu(for:)` so the clicked row/item becomes the selection when it is not selected (AppKit only highlights `clickedRow`); command `window.showContextMenu` (`⇧⌘M`, hidden `⇧F10`); `accessibilityPerformShowMenu()`.
- Notes: Deliberate Windows behaviour (Finder only outlines the clicked item); documented.

**VIEW-193 · Selection persistence** — `P0` · `full` · owner: ExplorerModel(SelectionModel)
- Behaviour: The selection is a set of stable item IDs and survives refresh, re-sort, regrouping, layout changes, filter changes (items filtered out leave it) and background file changes (removed items leave it; renamed items stay selected). After New Folder the new item is selected and in rename mode. After a paste into the current folder the pasted items are selected. After moving items to the Trash the item after the removed block (else the one before) becomes focused and selected. After Back the previously selected items (e.g. the child folder just left) are selected and scrolled into view; after Up the folder we came from is selected.
- Mac implementation: `Set<ItemID>` (volume + file resource identifier; path fallback, VIEWS-G280) in `SelectionModel`; diffable snapshot updates; the navigation entry stores selection, focused item and scroll anchor (`TabState`, B.3.3).
- Notes: —

**VIEW-194 · Selection feedback (count, size, announcements)** — `P0` · `full` · owner: ExplorerModel(SelectionModel)
- Behaviour: Every selection change updates the selection summary used by the status bar (PANE-102) and the details pane: count "1 item selected" / „1 Objekt ausgewählt“, "%lld items selected" / „%lld Objekte ausgewählt“, and the total logical size of the selected files (folders only when their size is calculated), formatted per `view.sizeUnits`. VoiceOver announces the new count after selection changes (debounced 0.3 s) while "Announce selection changes" is on.
- Mac implementation: `SelectionModel.summary` (count, file bytes, pending flag) computed off the main actor for large selections; `NSAccessibility.post(element:notification: .selectedRowsChanged)` / announcement requests; key `accessibility.announceSelection` (Bool, true, A11Y-G024); plurals via String Catalog variations.
- Notes: German uses „Objekt/Objekte“ (D-12) instead of Windows' „Element/Elemente“.

**VIEW-195 · Open the selection (double-click / Return)** — `P0` · `full` · owner: ExplorerCommands(FileCommandHandler)
- Behaviour: Double-click (single click in single-click mode, VIEW-092), `↩`, `⌅`, `⌘↓` and `⌘O` open the selection with the default verb: folders navigate the current tab (the first selected folder when several are selected), files open in their default apps, applications launch, aliases resolve to their target when opened. Opening more than 15 items asks "Are you sure you want to open 16 items?" / „Möchtest du wirklich 16 Objekte öffnen?“ [Open] [Cancel]. With "Return key renames" (Finder preset default) `↩` starts rename and opening stays on `⌘↓`/`⌘O`. In the Trash, double-click and `↩` show Properties (`files.trash.doubleClick`).
- Mac implementation: Command `file.open` (`⌘O`, `⌘↓[L]`, `↩[L]`, `⌅[L]`); `NSTableView.doubleAction`, collection `mouseDown` with `clickCount == 2`; `NSWorkspace.shared.open(_:withApplicationAt:configuration:)` grouped per app; key `keyboard.returnKeyRenames` (Bool, false).
- Notes: Folder navigation rules (new tab, new window) are NAV-102.

#### Empty states, loading and refresh

**VIEW-200 · "This folder is empty."** — `P0` · `full` · owner: ExplorerBrowserUI(BrowserViewController)
- Behaviour: A folder with no visible items shows "This folder is empty." / „Dieser Ordner ist leer.“ in secondary colour near the top centre of the item area (in Details below the headers), also when every item is hidden and hidden items are not shown. It never appears while the folder is still loading (VIEW-202) or when filters hide all items (VIEW-201). VoiceOver reads it as the list's content.
- Mac implementation: `EmptyStateView` (ExplorerDesign) overlay placed by `BrowserViewController` from the `FolderContents` state (`loaded && visibleCount == 0 && !filtered`).
- Notes: Finder shows nothing; Windows parity.

**VIEW-201 · "No items match your search."** — `P1` · `full` · owner: ExplorerBrowserUI(BrowserViewController)
- Behaviour: When a search, a column filter or the command bar kind filter leaves no items, the view shows "No items match your search." / „Es wurden keine Suchergebnisse gefunden.“; when filters are active it adds a [Clear All Filters] / [Alle Filter löschen] button.
- Mac implementation: `EmptyStateView` with an action bound to `view.clearFilters`.
- Notes: German wording to be verified against German Windows 11 in the l10n review.

**VIEW-202 · "Working on it…" loading state** — `P1` · `full` · owner: ExplorerModel(FolderContents)
- Behaviour: Folders enumerate in the background and items appear in batches (first batch ≤ 500 items, then 2,000). If the first batch has not arrived after 300 ms, the view shows "Working on it…" / „Wird bearbeitet …“ with a small spinner near the top centre, and the address bar shows progress (NAV area). `⎋` or `⌘.` stops loading; the items received so far stay and Refresh reloads. On a waking rotational disk the text changes per VIEWS-G263.
- Mac implementation: `FolderContents.loadingState` driven by `DirectoryLister` batches (`getattrlistbulk`, plan §4.4); command `view.stop` (`⌘.[L]`, `⎋[L]`).
- Notes: —

**VIEW-203 · Refresh** — `P0` · `full` · owner: ExplorerCommands(ViewCommandHandler)
- Behaviour: View ▸ Refresh / „Aktualisieren“ (`⌘R`, `F5`; Finder preset `⌥⌘R`, `F5`), the background context menu and the refresh button of the navigation bar re-enumerate the folder, drop its cached properties, thumbnails and folder sizes, re-read them, and apply the difference while keeping the selection and scroll position. It also refreshes the capacity of the folder's volume (VIEWS-G261). In search results it re-runs the search (SRCH-028). On a permission error it re-checks access (NAV-G023).
- Mac implementation: Command `view.refresh`; `FolderContents.refresh()` invalidates the `PropertyCache`, `ThumbnailService` and `FolderSizeCalculator` entries for the folder, then reloads through `DirectoryLister` and diffs by item ID.
- Notes: Finder's `⌘R` "Show Original" moves to `⌥⌘R` in the Windows preset (`file.openFileLocation`).

**VIEW-204 · Automatic refresh on file system changes** — `P0` · `full` · owner: ExplorerFileSystem(DirectoryWatcher)
- Behaviour: Every visible folder updates automatically when its contents change, within 300 ms of the change (plan §4.9), preserving selection and scroll position. Local volumes use file-system events; SMB volumes use kernel vnode notifications; volumes without notifications (NFS, WebDAV, some NAS) are polled every 5 s only while the folder is visible in the key window (VIEWS-G260). Insert/remove animations are used for up to 100 changes per update, none for larger bursts. A background tab catches up when it becomes visible (TABS-G13). Mount and unmount events update volumes; a watched folder that is renamed, deleted or ejected is handled by the NAV area (NAV-153).
- Mac implementation: `DirectoryWatcher`: one FSEvents stream per watched location (`kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagWatchRoot`, latency 0.1 s), filtered to direct children (plus expanded children, VIEWS-G233), coalesced into `ChangeSet { added, removed, modified }` and re-stat of the changed paths; `DispatchSource.makeFileSystemObjectSource(fileDescriptor:eventMask: [.write, .rename, .delete, .attrib])` with `O_EVTONLY` for SMB; `NSWorkspace.didMountNotification`/`didUnmountNotification`.
- Notes: —

**VIEW-205 · Large-folder performance and virtualization** — `P0` · `full` · owner: ExplorerFileSystem(DirectoryLister)
- Behaviour: Folders with 100,000+ items open and scroll smoothly: a 10,000-item local folder shows its first rows within 150 ms and its final order within 300 ms, a 100,000-item folder is complete within 1 s, and the main thread is never blocked for more than 50 ms (plan §4.9, VIEWS-G222). Scrolling runs at the display refresh rate (60 fps minimum, 120 Hz on ProMotion); expensive columns and thumbnails load only for visible items.
- Mac implementation: Virtualized view-based `NSOutlineView` and `NSCollectionView`; enumeration with `getattrlistbulk` (256 KB buffer) into compact items (VIEWS-G280); sort on precomputed keys off the main actor; lazy T2/T3 (VIEWS-G272); performance tests with generated 10k/100k fixtures (VIEWS-G286).
- Notes: Measured on the research machine: `getattrlistbulk` 90 ms vs `contentsOfDirectory` 433 ms for 100k entries.

**VIEW-206 · Inaccessible / unavailable folder states** — `P0` · `full` · owner: ExplorerBrowserUI(BrowserViewController)
- Behaviour: A folder that cannot be read because of permissions shows the overlay "You don't have permission to see the contents of this folder." / „Du hast keine Berechtigung, den Inhalt dieses Ordners anzuzeigen.“ with [Properties] / [Eigenschaften] (opens Properties ▸ Security) and, for privacy-protected locations, [Open Privacy & Security Settings…] / [Einstellungen für „Datenschutz & Sicherheit“ öffnen …]. An offline network location or an unmounted volume shows "This location is not available." / „Dieser Ort ist nicht verfügbar.“ with [Try Again] / [Erneut versuchen]. No error alert loops; `⌘R`/`F5` re-check; Back works as usual.
- Mac implementation: `ExplorerError.accessDenied` (EACCES/EPERM and TCC denial) and `.notFound`/`.network` mapped to `EmptyStateView` variants; deep link `x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles`; list-only folders per NAV-G026.
- Notes: Related: NAV-G023 (permission empty state behaviour).

#### Mac additions

**VIEW-210 · Finder tags in views** — `P2` · `full` · owner: ExplorerDesign(TagDotsView)
- Behaviour: With "Show tag colors next to names" / „Tag-Farben neben Namen anzeigen“ on (default), items with Finder tags show up to three overlapping colour dots after the name in every layout. The Tags column shows dots plus names ("● ● Work; Home" / „● ● Arbeit; Privat“); Sort By ▸ Tags (`⌃⌥⌘6`), Group By ▸ Tags (`⌃⌘6`, multi-valued) and the Tags filter work like other columns. Dots carry accessibility labels with the tag names; with Differentiate Without Color the names also appear in the info tip.
- Mac implementation: Key `view.icons.tagDots` (Bool, true); property `tags` (Finder tags, D-24; colours and catalog spelling from `TagRegistryStore`, D-30); tag editing through `file.tags` / PropertyWriter jobs (D-26).
- Notes: Windows "Tags" (document keywords) is the separate `keywords` property (D-24).

**VIEW-211 · Optional Finder-style extras** — `P2` · `partial` · owner: ExplorerBrowserUI(BrowserViewController)
- Behaviour: Finder habits available outside the Windows layout set: Calculate folder sizes (VIEW-029, VIEWS-G252), Date added and Date last opened columns (VIEW-023), the status bar icon-size slider (VIEW-011), inline folder expansion in Details (VIEWS-G230). The Column (Miller) view is **not** part of 1.0: no layout, no command and no reserved shortcut (D-15).
- Mac implementation: See the referenced entries; no `ViewLayout` case for columns.
- Notes: Partial because Column view is excluded by decision D-15; `docs/FEATURES.md` names Finder as the alternative for column browsing.

**VIEW-212 · Use Finder's hidden-files / extensions preferences** — `P2` · `full` · owner: ExplorerStores(SettingsStore)
- Behaviour: "Use Finder's settings for invisible files and filename extensions" / „Finder-Einstellungen für unsichtbare Dateien und Suffixe verwenden“ (Settings ▸ Integrations ▸ Finder, default off). While on, Hidden items and File name extensions mirror Finder's `AppleShowAllFiles` and `AppleShowAllExtensions` read-only (MacExplorer's own controls are disabled with a footnote) and are re-read when MacExplorer becomes active. MacExplorer never writes Finder's preferences.
- Mac implementation: Key `integrations.finder.useFinderVisibilitySettings` (Bool, false); `UserDefaults(suiteName: "com.apple.finder")` and the global domain, read-only.
- Notes: Default off keeps MacExplorer's own Windows-style settings.

#### Window preloading and launch performance

**VIEWS-G220 · Setting "Enable window preloading for faster launch times"** — `P1` · `full` · owner: App(SpareWindowController)
- Behaviour: Settings ▸ View ▸ Advanced settings has the check box "Enable window preloading for faster launch times" / „Vorabladen von Fenstern für schnellere Startzeiten aktivieren“ after "Display the full path in the title bar and tabs", checked by default, with the help text "Keeps a window ready in the background so new windows open instantly. Uses about 40 MB of memory." / „Hält ein Fenster im Hintergrund bereit, damit neue Fenster sofort erscheinen. Belegt etwa 40 MB Arbeitsspeicher.“ (the number is the measured value of VIEWS-G222). It is enabled only while "Keep running when all windows are closed" is on; otherwise it is disabled with the note "Requires “Keep running when all windows are closed”." / „Erfordert „Weiter ausführen, wenn alle Fenster geschlossen sind“.“. Unchecking destroys the spare window within 1 s and trims the prewarmed caches to their idle size; it does not quit the app.
- Mac implementation: Key `view.windowPreloading` (Bool, true), dependent on `general.keepRunningWithoutWindows`; the side effect (create/destroy the spare) is performed by the app target on the settings change (B.5.1).
- Notes: Windows Insider build 26220.7271 option; its German Windows label and list position are unverified.

**VIEWS-G221 · Prewarmed hidden window and warm caches** — `P1` · `full` · owner: App(SpareWindowController)
- Behaviour: While preloading is on and the app is resident, one fully built browser window is kept hidden and is used by the next "new window" trigger: File ▸ New Window (`⌘N`), a Dock click with no open window, the global shortcut (`⌥⌘E`), `macexplorer://open`, Services and reveal requests. The spare is created after the first window has been shown and the app has been idle for 2 s (after a hidden login launch: 5 s after launch), built in slices so that no run-loop turn exceeds 16 ms. It contains the chrome, split view, Details view and the start location (`general.startLocation`) already enumerated and laid out. On a trigger it takes its frame (cascade or saved placement, TAB-053), navigates if a different location is requested (content streams in, VIEW-202), becomes key and visible, and a new spare is prepared after the next 2 s of idle time at utility priority. The spare is invisible to everything else: the Window menu, Close All, the Dock menu, AppleScript/App Intents window lists, session saving and the "last window closed" logic ignore it. Its folder model stays current through the normal watcher. After system wake it is not rebuilt for 10 s; at memory-pressure warning it is destroyed and not recreated until pressure returns to normal. Shared caches warmed with it: type icons of the ~50 most common types at 16/32/64 pt, command and sidebar symbols, the sidebar model (volumes from the capacity cache only), String Catalog tables. Quick Look UI, PDFKit, AVFoundation, Vision and Foundation Models stay unloaded until first use.
- Mac implementation: `SpareWindowController` owns a `BrowserWindowController` that is never ordered front (`isReleasedWhenClosed = false`, `isRestorable = false`, `isExcludedFromWindowsMenu = true`); layout via `layoutIfNeeded()` and `displayIfNeeded()`; `isSpare` flag checked wherever `NSApp.windows` is iterated; `makeKeyAndOrderFront(nil)` then `isRestorable = true`; never an on-screen window with `alphaValue = 0` (Mission Control and screen capture would reveal it); not saved in `session.json` (B.3.2). Commands `file.newWindow`, `app.globalNewWindow`.
- Notes: App Nap may nap the resident app; trigger handlers must not depend on timers.

**VIEWS-G222 · Launch and window-open time budgets** — `P0` · `full` · owner: App(LaunchInstrumentation)
- Behaviour: Release builds on the reference machine (slowest supported Apple silicon, M1 with 8 GB, macOS 26) meet: cold launch (process start → first frame of the first window with the start page drawn) ≤ 1,000 ms after `sudo purge`, ≤ 400 ms warm; new window with a spare ≤ 150 ms (target 100 ms), without a spare ≤ 300 ms; new tab (`⌘T`) or reactivation of a released background tab ≤ 100 ms; 10,000-item local folder in Details sorted by Name: first rows ≤ 150 ms, final order ≤ 300 ms with no reordering afterwards; 100,000 items final ≤ 1,000 ms; no main-thread stall > 100 ms in these scenarios (> 50 ms for the 100k folder, plan §4.9); extra footprint of the spare ≤ 40 MB. Debug builds log a fault when a budget is exceeded.
- Mac implementation: `OSSignposter` intervals `Launch`, `WindowOpen` (spare hit/miss), `TabOpen`, `Navigate` (first rows / complete) (VIEWS-G285); process start from `sysctl` `KERN_PROC_PID` `kp_proc.p_starttime`; first frame = completion of the first `CATransaction` commit after the content view's first `viewDidAppear`. Launch hygiene: no synchronous file-system access on the main actor at launch except preferences; window frames restored first; background tabs unloaded (VIEWS-G283); Settings scene, Quick Look UI, PDFKit, AVFoundation, Vision and Foundation Models loaded on first use; no Keychain, network or `SMAppService.status` queries before the first frame; no work in static initializers; `ViewSettingsStore` opened lazily off the main actor.
- Notes: These budgets refine plan §4.9 (which stays the binding minimum); measured references: `getattrlistbulk` 90 ms for 100k entries, natural sort of 100k names 351 ms with `localizedStandardCompare` vs 85 ms with precomputed folded keys.

#### Sleeping disks and idle network shares

**VIEWS-G260 · No-wake-up I/O policy** — `P0` · `full` · owner: ExplorerSystem(VolumeService)
- Behaviour: MacExplorer never keeps disks awake and never freezes on dead shares: (1) at launch and from timers no per-volume call that causes device or server I/O is made — no `statfs` on network paths, no enumeration of volume roots, no volume icon reads (volume icons come from an own cache keyed by volume UUID, refreshed on mount); (2) the volume list comes from kernel-cached data only; (3) no periodic timer touches a volume while the app is idle or the view is hidden (the network poll of VIEW-204 runs only while that folder is visible in the key window); (4) after wake or session activation, network I/O waits 10 s; (5) restored sessions load only each window's visible tab, background tabs stay unloaded until activated; (6) Spotlight-backed features query the index, not the volumes; (7) the steady-state I/O rate to idle volumes is zero, so "Put hard disks to sleep when possible" can take effect.
- Mac implementation: `getfsstat(buf, size, MNT_NOWAIT)` (0.01 ms for all volumes) plus DiskArbitration descriptions (`DADiskCopyDescription`) and `NSWorkspace` mount notifications; `mountedVolumeURLs(includingResourceValuesForKeys:options:)` only with kernel-cached keys (name, UUID, isLocal, isRemovable, isInternal, total/available capacity); observers of `NSWorkspace.didWakeNotification` and `sessionDidBecomeActiveNotification`.
- Notes: Verified by VIEWS-G265.

**VIEWS-G261 · Volume capacity cache and refresh triggers** — `P1` · `full` · owner: ExplorerSystem(VolumeCapacityCache)
- Behaviour: Capacity bars and free-space texts (This Mac tiles, navigation pane, details pane, Properties, status bar free space, info tips) are drawn from a persisted cache immediately at launch without I/O; values older than 5 minutes show "Updated 7 minutes ago" / „Vor 7 Minuten aktualisiert“ in their tooltip. Refresh triggers: mount and rename, completion of MacExplorer's own operations on that volume (copy, move, delete, empty Trash), the view showing it becoming visible, and `⌘R`. Local APFS volumes additionally get the "available for important usage" figure (including purgeable space) at most once per 60 s per volume, off the main actor, only while something showing it is visible; network volumes use only the plain available capacity, refreshed at most every 60 s while visible with a 3 s timeout, one call in flight per volume, late results ignored.
- Mac implementation: `VolumeCapacityCache` actor keyed by volume UUID (fallback `f_mntfromname` + `f_fstypename`): total, available (`f_bavail × f_bsize` ≙ `volumeAvailableCapacityKey`, 0.01 ms), important-usage (`volumeAvailableCapacityForImportantUsageKey`, 16–26 ms per call), timestamp; network `statfs` on a dedicated thread; JSON file in `~/Library/Application Support/MacExplorer`. Command `view.refresh`.
- Notes: The cache file is not yet listed in the persistence table of plan §4.8 (see Open issues).

**VIEWS-G262 · Lazy expansion on sleeping, slow or network volumes** — `P1` · `full` · owner: ExplorerSystem(VolumeClassifier)
- Behaviour: Neither the navigation tree nor Details expansion (VIEWS-G230) ever enumerates a folder just to decide whether to show a disclosure triangle: volumes and folders on network or rotational devices always show it; on local SSDs a cheap "has subfolders" probe is allowed for visible rows only and cached.
- Mac implementation: `isItemExpandable` consults the volume class; rotational detection without I/O via IOKit `Device Characteristics` ▸ `Medium Type` (`kIOPropertyMediumTypeKey`, Rotational / Solid State), mapped from the BSD name through `DADiskCopyIOMedia` to the parent `IOBlockStorageDevice`, cached per volume.
- Notes: —

**VIEWS-G263 · "Waking disk…" / slow-volume state** — `P1` · `full` · owner: ExplorerModel(FolderContents)
- Behaviour: Every UI-initiated file-system request is asynchronous with a latency watchdog: after 300 ms the loading state of VIEW-202 appears; if the volume is rotational and the first response takes longer than 500 ms, the text becomes "Waking disk “Name”…" / „Volume „Name“ wird aktiviert …“; network volumes show "Connecting to “server”…" / „Verbindung zu „server“ wird hergestellt …“ (NAV-154). The address bar, navigation pane, other tabs and menus stay responsive; `⎋`/`⌘.` cancels.
- Mac implementation: Watchdog in `FolderContents`; optional hint from the storage device's `IOPowerManagement` `CurrentPowerState` used only to show the text immediately, never to decide whether to access the disk; command `view.stop`.
- Notes: The power-state heuristic must be verified on external HDD enclosures.

**VIEWS-G264 · Automount and unreachable-server safety** — `P0` · `full` · owner: ExplorerSystem(VolumeService)
- Behaviour: autofs trigger points (`/Network/Servers`, `/net`, any mount with type `autofs`) are never stat'ed or enumerated unless the user navigates there; autofs and `MNT_DONTBROWSE` mounts are hidden in the navigation pane and This Mac, as in Finder. Mounts whose server has gone away are still listed without blocking and are marked "not responding" after one failed background probe, with exponential back-off (30 s → 5 min) (NAV-150, DEV-052). File-system calls on network paths from the main actor are forbidden.
- Mac implementation: `getfsstat(MNT_NOWAIT)` `f_fstypename`/`f_flags` checks; debug builds trap on main-thread calls in the `FileSystemAccess` layer (VIEWS-G275).
- Notes: Explorer's stalls on unreachable mapped drives are explicitly not reproduced.

**VIEWS-G265 · I/O audit test ("zero wake-ups")** — `P1` · `full` · owner: ExplorerFileSystem(LatencyInjectingFileSystem)
- Behaviour: An automated test proves VIEWS-G260: with This Mac visible and then hidden for 15 minutes of accelerated test time, a volume flagged "rotational, sleeping" and a volume flagged "network, unreachable" receive 0 calls after the initial load; capacity refreshes happen only on the VIEWS-G261 triggers; relaunching with 10 restored background tabs on the sleeping volume makes 0 calls to it until one of them is activated; the unreachable server is never called from the main thread. An optional nightly run on real hardware checks 10 minutes of idle time with `fs_usage -w -f filesys <pid>` and an external HDD attached.
- Mac implementation: `LatencyInjectingFileSystem` counters per volume, call class and thread; a test-only accelerated clock launch argument.
- Notes: —

#### Metadata cost budget on network and slow volumes

**VIEWS-G270 · Volume performance classes** — `P1` · `full` · owner: ExplorerSystem(VolumeClassifier)
- Behaviour: Each volume is classified once per mount: `localFast` (internal or external SSD, APFS or HFS+), `localRotational` (VIEWS-G262), `localSlow` (FAT/exFAT USB flash and SD cards, user-space file systems such as FSKit modules and macFUSE), `network` (not local: smbfs, afpfs, nfs, webdav, ftp), `cloud` (File Provider domains under `~/Library/CloudStorage` and iCloud Drive; local APFS but possibly dataless). Adaptive override: a volume whose moving median of single-item metadata latency exceeds 20 ms is treated as `network` for policy purposes.
- Mac implementation: `VolumeClassifier` from `f_fstypename` ("msdos", "exfat", "macfuse", FSKit types), `volumeIsLocalKey`, the IOKit medium type and path prefixes; latency samples recorded by `FileSystemAccess`.
- Notes: FSKit type names on macOS 26/27 need verification.

**VIEWS-G271 · Metadata tiers and loading policy** — `P0` · `full` · owner: ExplorerFileSystem(DirectoryLister)
- Behaviour: Every attribute belongs to a cost tier (Appendix C §C.0.3). T0 (name, object type, data/allocated size, dates, flags incl. hidden/dataless/compressed/immutable, file ID, mode/uid/gid, link count; plus FinderInfo, resource-fork size and max access from macOS or Samba `vfs_fruit` servers in the same SMB2 response) and T1 (UTType from the extension, kind, package status from the extension and LaunchServices bundle types, extension hiding, type icon, sort keys) load eagerly for every item. T2 (Finder tags, FinderInfo when missing, quarantine, alias and symlink targets, ACL presence, `.localized` names, custom icons, content type of extensionless files, "has subfolders") loads for visible rows plus one screen of prefetch locally, visible rows only on network volumes and only while its column or badge is shown. T3 (thumbnails, dimensions, durations, EXIF, audio tags, page counts, folder counts and sizes, Spotlight attributes) loads for visible items only. Rules: enumeration prefetch contains T0 keys only; the model never keeps `URL` objects with cached resource values; on network volumes display names are file names (no `.localized` lookups), icons come from UTTypes, aliases and symlinks are resolved when opened, not when listed (broken-link badges local only); T2/T3 results are cached per (volume, file ID or path, modification date, size) and invalidated by change events.
- Mac implementation: `DirectoryLister` uses `getattrlistbulk` with T0 attributes only (adding `tagNamesKey`, `localizedNameKey`, `effectiveIconKey`, `contentTypeKey` or `isPackageKey` to a `FileManager` prefetch turns one round trip per batch into one per item on SMB); URLs are built on demand from parent + name and `removeAllCachedResourceValues()` follows one-off reads.
- Notes: —

**VIEWS-G272 · Visible-rows-only loading, prefetch and cancellation** — `P0` · `full` · owner: ExplorerModel(MetadataScheduler)
- Behaviour: One scheduler per view orders (item, attribute) jobs: visible rows top to bottom first, then the ±1-screen prefetch (local volumes only). On network volumes no new T2/T3 job starts during live scrolling until scrolling has paused 150 ms. Jobs whose rows leave the visible + prefetch window are cancelled. Cells show an empty value or the type icon until the value arrives and fade it in without re-layout. Sorting, grouping or filtering by a T2/T3 property reads it for all items with "Reading details for 4,812 items…" / „Details für 4.812 Objekte werden gelesen …“ and progress in the status bar; on network volumes with more than 1,000 items it asks first: "Sorting by Dimensions needs to read 4,812 files on “server”. Continue?" / „Zum Sortieren nach „Abmessungen“ müssen 4.812 Dateien auf „server“ gelesen werden. Fortfahren?“ [Continue] [Cancel].
- Mac implementation: `MetadataScheduler` inputs: `NSOutlineView.rows(in: visibleRect)`, `NSCollectionView.indexPathsForVisibleItems()`, `prefetchItemsAt`, `NSScrollView.willStartLiveScrollNotification`/`didEndLiveScrollNotification`, visible columns and badges; cancellation with `Task.cancel()` and `QLThumbnailGenerator.cancel(_:)`.
- Notes: Windows reads silently; the confirmation is a Mac improvement.

**VIEWS-G273 · Defaults on network and slow volumes** — `P1` · `full` · owner: ExplorerModel(VolumePolicy)
- Behaviour: For `network` and `localSlow` volumes: thumbnails on (visible only, concurrency 2); folder contents previews off; custom icons off; tag dots and Tags column on (visible rows only); `.localized` names always off; folder item counts off; folder sizes off (asks when enabled); folder info tips names only; content-derived columns read after the scroll pause while "Read file contents for columns" is on (default); automatic folder type detection off (General items unless the user chose a type); quarantine and broken-alias badges off; Spotlight-backed columns (Date last opened, Where from) blank; preview pane auto-load up to 50 MB. Settings ▸ View ▸ Network and slow volumes has the footnote "These settings keep browsing fast on file servers and avoid waking remote disks." / „Diese Einstellungen halten das Durchsuchen von Dateiservern schnell und wecken keine entfernten Festplatten.“.
- Mac implementation: Keys `view.network.thumbnails` (true), `view.network.folderPreviews` (false), `view.network.customIcons` (false), `view.network.countFolderItems` (false), `view.network.readContentsForColumns` (true), `view.network.previewAutoLoadLimitMB` (50); `VolumePolicy` feeds the resolver's global vetoes (VIEWS-G253).
- Notes: The preview limit itself is applied by the PANE area.

**VIEWS-G274 · Dataless (cloud) files are never materialized by view code** — `P0` · `full` · owner: ExplorerFileSystem(FileSystemAccess)
- Behaviour: Listing, icons, thumbnails, columns, info tips, folder counts and folder sizes never download a cloud-only file or folder: dataless files show the provider's thumbnail when Quick Look gets one, otherwise the type icon with a cloud badge; counts and sizes inside dataless folders show "—" and nothing is enumerated until the user navigates into the folder. Only explicit actions (open, copy, Download Now, Quick Look with its setting) materialize content.
- Mac implementation: Metadata and thumbnail worker threads call `setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, IOPOL_MATERIALIZE_DATALESS_FILES_OFF)`, so an access that would need materialization fails with `EDEADLK`; checks of `SF_DATALESS` (T0 flags) and `ubiquitousItemDownloadingStatusKey` before content reads. Because Swift tasks hop threads, these workers run on dedicated threads (a custom `TaskExecutor` used with `withTaskExecutorPreference`, or `Thread`-based pools); the copy engine and download actions run with the policy on. Process scope is not used.
- Notes: The effective default for GUI apps must be verified (the man page names "off" as the system default).

**VIEWS-G275 · `FileSystemAccess` layer and latency-injected tests** — `P1` · `full` · owner: ExplorerFileSystem(FileSystemAccess)
- Behaviour: All file-system access from view and model code goes through one interface (enumerate batch, stat one item, read xattr, read bytes, statfs, capacity, watch folder, resolve alias). Debug builds trap on any call from the main thread. A test implementation adds a configurable round-trip time per call class and counts calls per class, item and thread. Required results: opening a 5,000-item folder at 200 ms RTT makes at most ⌈5000 / batch size⌉ + 2 directory calls and 0 per-item T2/T3 calls before the first paint, with first rows within 3 × RTT + 100 ms; Details with the Tags column and 40 visible rows makes at most 40 T2 calls, at most 80 after scrolling one page; a fast fling through 5,000 rows keeps T2/T3 calls below 2 × the visible row count; with thumbnails on, at most 2 concurrent T3 jobs per network volume and scrolled-away jobs are cancelled; icon layouts on a network volume with default settings make 0 folder-count enumerations; the dataless shim sees 0 content reads of `SF_DATALESS` files; a sleeping-disk shim (first call 3 s) shows "Waking disk…" after 500 ms and the main thread is never blocked more than 50 ms.
- Mac implementation: Protocol `FileSystemAccess` declared in ExplorerCore (no I/O), production implementation in ExplorerFileSystem, `LatencyInjectingFileSystem` in the test support target; injected through `AppEnvironment`. Optional nightly integration against a real SMB share with `netem` latency.
- Notes: The protocol lives in ExplorerCore because service packages may not import each other (plan §4.1).

#### Memory budget and instrumentation

**VIEWS-G280 · Item model memory layout and per-item budget** — `P0` · `full` · owner: ExplorerCore(FileItem)
- Behaviour: The core item model (T0 + T1 fields) uses at most 256 bytes per item on average in a 100,000-item folder, including the name's storage. Extended T2/T3 values live in a sparse side table holding only items that have been visible, capped at 5,000 entries per folder model (LRU). Display names are computed at draw time; dates other than modified and created are loaded as T2 when their column is visible; the natural-sort key exists only for the active sort column (≈ +40 bytes per item, counted in the budget). Item identity = file ID; volumes without stable IDs fall back to a hash of the name.
- Mac implementation: Compact struct built directly from `getattrlistbulk` records (measured ≈ 214 bytes per item, 21 MB for 100k): file ID, name, size, allocated size, modified, created, flags, interned type index; never `[URL]` with cached resource values (measured ≈ 1,140 bytes per item).
- Notes: The extended fields of plan §4.3 `FileItem` (`extra`) map to the side table.

**VIEWS-G281 · Model budget across tabs, shared directory models** — `P0` · `full` · owner: ExplorerModel(DirectoryModelRegistry)
- Behaviour: Tabs, windows, panes and the spare window that show the same folder share one directory model; per-tab state (sort, filters, selection, expansion) is a thin projection (4 bytes per item per distinct sort order). Live item models share a global budget of clamp(physical memory × 2 %, 128 MB, 512 MB) (8 GB Mac: 164 MB; 16 GB: 328 MB). Over budget, the least recently activated background tabs lose their models (the tab keeps location, history, selection IDs, scroll anchor and expansion IDs) and re-enumerate on activation (≈ 0.1–0.2 s for 100k local items); network tabs are discarded last. Never discarded: the visible tab of each window and tabs with a running search or folder-size walk. Search-result models are discarded only under memory pressure; the tab then shows "Search results were cleared to free memory." / „Suchergebnisse wurden entfernt, um Speicher freizugeben.“ with [Search Again] / [Erneut suchen]. Expanded children and the spare window count toward the budget.
- Mac implementation: Reference-counted `DirectoryModelRegistry` keyed by volume + folder ID; `ProcessInfo.physicalMemory`.
- Notes: Worked example: 20 tabs × 100k items ≈ 430–512 MB exceeds the budget below about 26 GB of RAM.

**VIEWS-G282 · Thumbnail and icon caches with byte limits** — `P0` · `full` · owner: ExplorerPreview(ThumbnailService)
- Behaviour: One thumbnail memory cache serves all item views, Gallery, the details pane and the preview pane, limited in bytes to clamp(physical memory × 3 %, 128 MB, 768 MB) (8 GB: 246 MB; 16 GB: 492 MB). Thumbnails are requested at the displayed pixel size only and one size is kept per item; after a zoom change the other sizes are dropped after 2 s. The icon cache (UTType × size × appearance) is limited to 32 MB; folder-preview composites count toward the thumbnail budget. Settings ▸ Advanced ▸ Maintenance shows the current use next to [Clear Thumbnail Cache]. After scrolling a folder with 5,000 images in Extra large icons, the reported cache cost stays at or below the limit and the footprint growth at or below the limit + 15 %.
- Mac implementation: `NSCache<ThumbnailKey, ThumbnailBox>` with `totalCostLimit` in bytes and cost = `bytesPerRow × height` (256 pt at 2× = 1 MiB; 96 pt = 144 KiB; 48 pt = 36 KiB); no `countLimit`; optional compressed in-memory tier (HEIC/JPEG data, own 64 MB limit); explicit purging on memory pressure (VIEWS-G284) because NSCache eviction is undocumented.
- Notes: The panes inventory's separate preview cache folds into this budget; no own disk cache (B.6).

**VIEWS-G283 · Release of off-screen tab views** — `P1` · `full` · owner: ExplorerBrowserUI(BrowserViewCache)
- Behaviour: The view hierarchy of each window's active tab plus the 7 most recently used background tabs across the whole app stay alive; older background tabs keep only their tab model (and possibly their directory model, VIEWS-G281). Activating a released tab rebuilds its views, reattaches the model and restores scroll anchor and selection within 100 ms. Restored sessions start with background tabs released and unloaded.
- Mac implementation: `BrowserViewCache` (LRU of `BrowserViewController`s, app-wide); scroll anchor = item ID + offset.
- Notes: The TAB inventory's "8 most recent" is counted app-wide here so memory stays bounded with many windows.

**VIEWS-G284 · Memory-pressure handling** — `P1` · `full` · owner: ExplorerModel(MemoryPressureMonitor)
- Behaviour: At warning level: destroy the spare window, trim the thumbnail cache to 50 % and drop the compressed tier, trim the icon cache to visible icons, drop T2/T3 side tables of non-visible items, keep at most 2 background tab views, discard background tab models (LRU) until the model budget is at 50 %, switch prefetch to visible-only and pause folder-size walkers. At critical level additionally: thumbnails for visible items only, discard all background tab models (running searches pause and keep their results), release collapsed-but-cached child models, cancel all low-priority work, flush the view settings store. Back at normal: limits are restored gradually without mass reloads. The app never crashes or loses tab state. At thermal state serious or above, thumbnail concurrency drops to 1.
- Mac implementation: `DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)` calling an internal `handle(level:)` that tests call directly; every transition is logged and emits a signpost event; `ProcessInfo.thermalState`.
- Notes: Manual/nightly simulation with `memory_pressure -S -l warn` / `-S -l critical`.

**VIEWS-G285 · Signpost instrumentation and performance HUD** — `P1` · `full` · owner: ExplorerCore(PerformanceSignposts)
- Behaviour: Release builds contain signposts (cost-free when not recorded): intervals `Launch`, `WindowOpen` (spare hit/miss), `TabOpen` (rebuilt/live), `Navigate` (first rows/complete, item count, volume class), `Enumerate` (per batch), `Sort` (count, key), `SnapshotApply` (inserted, removed, moved), `ExpandFolder`, `MetadataJob` (tier, attribute, volume class), `ThumbnailJob` (pixel size, cache hit/miss), `VolumeCapacityRefresh`, `ViewStateStoreFlush`; events `MemoryPressure(level)`, `TabViewReleased`, `TabModelDiscarded`, `JobCancelled`, `BudgetExceeded(name, value, limit)`. The debug menu's Performance HUD shows footprint, live model bytes and item count, thumbnail cache bytes, in-flight jobs per tier and file-system calls per second per volume. Optional MetricKit diagnostics are collected locally for a user-initiated export only; nothing is uploaded.
- Mac implementation: `OSSignposter(subsystem: "de.macexplorer", category: "Performance")` plus `OSLog.Category.pointsOfInterest`; names are `StaticString`s usable by `XCTOSSignpostMetric`; command `debug.performanceHUD` (toggle, no key; the research proposal `⌃⌥⌘P` is not bound, Appendix A §7 row 49).
- Notes: —

**VIEWS-G286 · Performance baselines and CI budget checks** — `P0` · `full` · owner: App(PerformanceTestPlan)
- Behaviour: A "Performance" test plan (Release configuration, fixed CI machine, fixtures generated in temporary folders with seeded random names) runs: model tests (enumerate + sort 10k and 100k items; re-sort by Date, Size and Kind; group by Date; apply 1,000 change events to a 100k model; build 20 × 100k models under the VIEWS-G281 cap with peak ≤ budget + 10 %; expand 50 folders of 1k items in a 10k folder) and UI tests (launch; `WindowOpen` with and without spare; `Navigate` 10k; `ExpandFolder`; memory for 20 tabs × 100k and idle with vs without spare, delta ≤ 40 MB; hitches while scrolling 10k items in Details and 5,000 images in Extra large icons; leak check: 10 open/close cycles of 20 tabs return to the idle footprint within 10 %). Every test also asserts the absolute budgets of VIEWS-G222 and VIEWS-G280–G282 with the tolerance `MACEXPLORER_PERF_TOLERANCE` (1.0 on the reference machine, 1.5 elsewhere), so CI fails on regressions even without stored baselines; baselines for the CI machine are committed.
- Mac implementation: Swift Testing suites tagged `.performance` in the hosted `AppTests` and the packages measure signpost intervals, clocks and memory footprints against the budgets (`PerformanceBudget`, `MACEXPLORER_PERF_TOLERANCE`); `make perf` runs the "Performance" test plan, which also compares with the committed baselines in `AppTests/TestPlans/PerformanceBaselines.json`.
- Notes: Launch, hitch and application memory metrics would require an XCUITest bundle, which D-43 excludes; these scenarios are measured with signposts inside `AppTests` (see Open issues, item 9).

#### Open issues

1. **Details view class (plan §4.2).** §4.2 describes `DetailsViewController` as an `NSTableView`; VIEWS-G230 (inline expansion, group headers as outline items) requires `NSOutlineView` from the start. `NSOutlineView` is a subclass, so nothing else changes, but §4.2 should name it.
2. **Zoom steps 20 and 24 pt (VIEW-011, B.4.1).** B.4.1 draws the whole Small icons band (< 32 pt) at 16 pt, so the zoom steps 20 and 24 produce no visible change. Either draw that band at the actual size (16/20/24, label to the right) or remove the two steps from the table.
3. **`view.zoomActualSize` (⌘0) semantics.** Appendix A binds `⌘0` but defines no behaviour for icon zoom. This spec defines it as "set the preset size of the checked icon layout; disabled in List, Details, Tiles and Content". Confirm in Appendix A.
4. **Group By in the command bar Sort ▾ (VIEW-041).** Windows 11's Sort drop-down nests "Group by ▸"; Appendix A §6.1 item 8 opens only the Sort By submenu. For parity `group.menu` should be appended to the Sort ▾ pull-down (after a separator), or the deviation documented.
5. **Keypad keys in Details (VIEWS-G231).** Research proposes `Num +` / `Num −` / `Num *` to expand, collapse and expand all in Details like in the navigation tree. Appendix A binds keypad keys only in scope N; in the item list they stay unbound (plain keypad keys would otherwise type-ahead). Decide whether to add `[I]` responder bindings for `view.expandFolder`, `view.collapseFolder` and `view.expandAllSubfolders`.
6. **View record key for virtual locations (VIEW-077).** B.4.6 defines keys for folders (volume UUID + file ID + path) and libraries only. This spec keys the view records of This Mac, Trash, Network, network hosts, search results, tag views and archives by their `FolderType` (one record per type). Add this to B.4.6.
7. **Text size step table (VIEWS-G241).** `view.textBigger` / `view.textSmaller` change `accessibility.textSize`, but neither Appendix A nor B defines the steps. This spec uses 85, 100, 125, 150, 175, 200, 225 %. Confirm in B.2.8.
8. **Persisted volume capacity cache (VIEWS-G261).** The cache is saved as JSON in Application Support, but the persistence table of plan §4.8 does not list the file. Add it (for example `volume-capacity.json`, owned by ExplorerSystem, versioned, discarded when unreadable).
9. **UI performance test target (VIEWS-G286, VIEWS-G222).** Resolved by D-43: there is no XCUITest target, so `XCTApplicationLaunchMetric`, `XCTHitchMetric` and `XCTMemoryMetric(application:)` are not used; the launch, window, navigation, scrolling and memory scenarios are measured with signposts and timers inside the hosted `AppTests`, and `make perf` runs the "Performance" test plan (scheme `MacExplorerPerformance`, baselines in `AppTests/TestPlans/PerformanceBaselines.json`).
10. **Budgets in plan §4.9 vs VIEWS-G222.** §4.9 allows 300 ms to first rows for 10,000 items and 1 s warm launch; VIEWS-G222 tightens them to 150 ms and 400 ms and adds window/tab budgets. §4.9 should adopt the VIEWS-G222 table so there is one set of numbers.
11. **Date format model (VIEWS-G247).** Appendix B (`view.dateFormat` = short · relative · medium) and Appendix C §C.4.1 (Windows/macOS style + Use relative dates) still describe two models (Appendix B open issue 11, Appendix C open issue 24). This spec uses `view.dateFormat`; the panel check box switches short ⇄ relative.
12. **Filtered count in the status bar (VIEW-065).** The "N items (filtered)" text and its clear (×) button are rendered by the status bar, which the panes area owns (PANE-102); PANE-102 must include them.
13. **`FileSystemAccess` and dataless policy placement (VIEWS-G275, VIEWS-G274).** Service packages cannot import each other (plan §4.1), yet ExplorerFileSystem, ExplorerSystem (statfs, capacity), ExplorerPreview and ExplorerSearch all need the access layer and the dataless thread policy. This spec places the `FileSystemAccess` protocol and a small `DatalessIOPolicy` helper in ExplorerCore (no I/O of their own) with the production implementation in ExplorerFileSystem; plan §4.2's Core API list should include both.
14. **`⎋` cancels a pending cut (VIEW-141).** Appendix A §3.1 makes `⎋` end the cut ghosting (the files stay on the pasteboard as a copy); Windows (reportedly) keeps the cut. This is a deliberate deviation and must appear in the user guide's "Coming from Windows" section.
