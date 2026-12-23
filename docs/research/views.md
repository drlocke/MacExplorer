# Research: Views, Layouts, Columns, Sorting, Grouping, Filtering and Folder Options (VIEW)

This document catalogues every File Explorer feature in the "view" area: the eight layouts and their zoom behaviour, Compact view, the Details view column system (default columns per folder type, Choose Details, column sizing), sorting (header clicks, natural sort, folders-first), grouping (all buckets with exact boundaries), column-header filters, per-folder view memory and folder type templates, all View > Show toggles, all three Folder Options tabs (General, View, Search) with every option and its default, visual states (hidden/cut ghosting, selection, hover, focus), thumbnails, overlay icons, info tips, selection mechanics, empty and loading states, and refresh. It covers Windows 11 up to 25H2/26H2 Insider builds (Sept 2026) plus the Windows 10 ribbon-era features that still exist. For each feature it records the Windows behaviour, the proposed macOS implementation (Swift 6, AppKit + SwiftUI, macOS 26+, non-sandboxed), Mac design notes, feasibility and priority.

Conventions:
- Mac shortcut symbols: ⌘ Command, ⌥ Option, ⌃ Control, ⇧ Shift.
- "(unverified)" marks a Windows detail from memory that I could not confirm with a source in this session. Everything else is confirmed by the sources listed at the end, or is long-standing documented behaviour.
- Cross-references to other research areas use their prefixes (NAV, PANE, SRCH, OPS, CLIP, TAB, PROP, etc.). This file defines only the VIEW part of any feature that spans areas.

---

## Summary index

| ID | Feature | Feasibility | Priority |
|---|---|---|---|
| VIEW-001 | Layout model (eight layouts, per-folder) | full | P0 |
| VIEW-002 | Extra large icons | full | P0 |
| VIEW-003 | Large icons | full | P0 |
| VIEW-004 | Medium icons | full | P0 |
| VIEW-005 | Small icons | full | P1 |
| VIEW-006 | List | full | P1 |
| VIEW-007 | Details | full | P0 |
| VIEW-008 | Tiles | full | P1 |
| VIEW-009 | Content | full | P1 |
| VIEW-010 | Layout keyboard shortcuts (Ctrl+Shift+1…8) | full | P0 |
| VIEW-011 | Ctrl+mouse-wheel zoom / continuous icon size | full | P1 |
| VIEW-012 | Compact view | full | P1 |
| VIEW-013 | Status bar layout buttons (Details / Large icons) | full | P2 |
| VIEW-014 | Icon label layout and truncation | full | P1 |
| VIEW-015 | Auto arrange / Align icons to grid | not-applicable | P2 |
| VIEW-016 | Gallery layout (Windows 11 23H2+) | full | P2 |
| VIEW-017 | Drive tiles with capacity bar (This PC) | full | P1 |
| VIEW-020 | Default columns per folder type | full | P0 |
| VIEW-021 | Column header context menu | full | P0 |
| VIEW-022 | Choose Details dialog | full | P0 |
| VIEW-023 | Property/column catalogue and Mac data sources | partial | P1 |
| VIEW-024 | Reorder columns by dragging | full | P0 |
| VIEW-025 | Resize columns | full | P0 |
| VIEW-026 | Size Column to Fit / Size All Columns to Fit | full | P1 |
| VIEW-027 | Column value formatting (size, date, type, alignment) | full | P0 |
| VIEW-028 | Name column specifics | full | P0 |
| VIEW-029 | Folder and package sizes in Size column | full | P2 |
| VIEW-030 | Ribbon "Add columns" / "Current view" group | full | P2 |
| VIEW-040 | Header-click sorting with sort indicator | full | P0 |
| VIEW-041 | Sort by menu (Ascending/Descending, More…) | full | P0 |
| VIEW-042 | Multi-level sort (Shift+click header) | full | P2 |
| VIEW-043 | Natural (logical) sort order | full | P0 |
| VIEW-044 | Folders-first rule | full | P0 |
| VIEW-045 | Sort in non-Details layouts | full | P0 |
| VIEW-046 | Tie-breaking, missing values, collation | full | P1 |
| VIEW-047 | Option: turn off numerical sorting | full | P2 |
| VIEW-050 | Group by menu | full | P0 |
| VIEW-051 | Group headers | full | P0 |
| VIEW-052 | Collapse / expand groups, Collapse all groups | full | P1 |
| VIEW-053 | Name group ranges | full | P1 |
| VIEW-054 | Date group buckets | full | P0 |
| VIEW-055 | Size group buckets (exact byte limits) | full | P1 |
| VIEW-056 | Type and other value groups | full | P1 |
| VIEW-057 | Grouping in every layout | full | P1 |
| VIEW-058 | Downloads grouped by Date modified by default | full | P1 |
| VIEW-059 | Library arrangement / stacks (Arrange by) | partial | P2 |
| VIEW-060 | Column-header filter dropdown | full | P1 |
| VIEW-061 | Name filter ranges | full | P1 |
| VIEW-062 | Date filter (calendar + keywords) | full | P1 |
| VIEW-063 | Size filter buckets | full | P1 |
| VIEW-064 | Type and other value filters | full | P1 |
| VIEW-065 | Filter combination, indicator, clearing, lifetime | full | P1 |
| VIEW-070 | Per-folder view memory | full | P0 |
| VIEW-071 | Folder type templates | full | P1 |
| VIEW-072 | Automatic folder type discovery | full | P1 |
| VIEW-073 | "Optimize this folder for" + apply to subfolders | full | P1 |
| VIEW-074 | Apply to Folders | full | P1 |
| VIEW-075 | Reset Folders | full | P1 |
| VIEW-076 | Global vs per-folder state | full | P0 |
| VIEW-077 | Special folder default views | partial | P1 |
| VIEW-080 | Show > Navigation pane | full | P0 |
| VIEW-081 | Show > Details pane | full | P0 |
| VIEW-082 | Show > Preview pane | full | P0 |
| VIEW-083 | Show > Item check boxes | full | P1 |
| VIEW-084 | Show > File name extensions | full | P0 |
| VIEW-085 | Show > Hidden items | full | P0 |
| VIEW-086 | Hide selected items | full | P1 |
| VIEW-087 | Status bar contents | full | P0 |
| VIEW-090 | Open File Explorer to | full | P0 |
| VIEW-091 | Browse folders (same window / own window) | full | P1 |
| VIEW-092 | Click items as follows (single / double click) | full | P1 |
| VIEW-093 | Privacy: Show recently used files | full | P1 |
| VIEW-094 | Privacy: Show frequently used folders | full | P1 |
| VIEW-095 | Privacy: Show files from Office.com / account-based insights | partial | P2 |
| VIEW-096 | Clear File Explorer history | full | P1 |
| VIEW-097 | Folder Options dialog shell (tabs, Restore Defaults, OK/Cancel/Apply) | full | P0 |
| VIEW-100 | Always show icons, never thumbnails | full | P1 |
| VIEW-101 | Always show menus | not-applicable | P2 |
| VIEW-102 | Decrease space between items (compact view) | full | P1 |
| VIEW-103 | Display file icon on thumbnails | full | P2 |
| VIEW-104 | Display file size information in folder tips | full | P2 |
| VIEW-105 | Display the full path in the title bar | full | P2 |
| VIEW-106 | Hidden files and folders (radio) | full | P0 |
| VIEW-107 | Hide empty drives | partial | P2 |
| VIEW-108 | Hide extensions for known file types | full | P0 |
| VIEW-109 | Hide folder merge conflicts | full | P1 |
| VIEW-110 | Hide protected operating system files (Recommended) | full | P1 |
| VIEW-111 | Launch folder windows in a separate process | not-applicable | P2 |
| VIEW-112 | Restore previous folder windows at logon | full | P1 |
| VIEW-113 | Show drive letters | partial | P2 |
| VIEW-114 | Show encrypted or compressed NTFS files in color | partial | P2 |
| VIEW-115 | Show pop-up description for folder and desktop items | full | P1 |
| VIEW-116 | Show preview handlers in preview pane | full | P1 |
| VIEW-117 | Show status bar | full | P0 |
| VIEW-118 | Show sync provider notifications | not-applicable | P2 |
| VIEW-119 | Use check boxes to select items | full | P1 |
| VIEW-120 | Use Sharing Wizard (Recommended) | not-applicable | P2 |
| VIEW-121 | When typing into list view | full | P1 |
| VIEW-122 | Navigation pane: Always show availability status | full | P2 |
| VIEW-123 | Navigation pane: Expand to open folder | full | P1 |
| VIEW-124 | Navigation pane: Show all folders | partial | P2 |
| VIEW-125 | Navigation pane: Show libraries | partial | P2 |
| VIEW-126 | Navigation pane: Show network | full | P1 |
| VIEW-127 | Navigation pane: Show This PC | full | P1 |
| VIEW-128 | Keep all legacy options (23481 removal was rolled back) | full | P1 |
| VIEW-135 | Search tab: Don't use the index… | full | P2 |
| VIEW-136 | Search tab: Include system directories | full | P2 |
| VIEW-137 | Search tab: Include compressed files (ZIP, CAB…) | full | P2 |
| VIEW-138 | Search tab: Always search file names and contents | full | P2 |
| VIEW-140 | Hidden items drawn semi-transparent | full | P0 |
| VIEW-141 | Cut items drawn semi-transparent | full | P0 |
| VIEW-142 | Selection highlight (active / inactive window) | full | P0 |
| VIEW-143 | Hover highlight (hot tracking) | full | P1 |
| VIEW-144 | Keyboard focus rectangle | full | P1 |
| VIEW-145 | Drop-target highlight | full | P1 |
| VIEW-146 | Dark mode, accent color, accessibility contrast | full | P0 |
| VIEW-150 | File type icons | full | P0 |
| VIEW-151 | Image thumbnails | full | P0 |
| VIEW-152 | Video thumbnails | full | P0 |
| VIEW-153 | PDF and document thumbnails | full | P0 |
| VIEW-154 | Other thumbnail formats | partial | P1 |
| VIEW-155 | Folder thumbnails with contents preview | full | P1 |
| VIEW-156 | Custom folder picture and folder icon | full | P2 |
| VIEW-157 | Thumbnail pipeline, cache and placeholders | full | P0 |
| VIEW-158 | Thumbnails on network, removable and cloud locations | partial | P1 |
| VIEW-159 | 3D model thumbnails (STL, 3MF) | full | P1 |
| VIEW-160 | Shortcut arrow overlay | full | P0 |
| VIEW-161 | Sync / availability status overlays and Status column | partial | P1 |
| VIEW-162 | Shared overlay | partial | P2 |
| VIEW-163 | Lock / encrypted / compressed overlays | partial | P2 |
| VIEW-164 | Mac-specific badges (quarantine, alias broken, tags) | full | P2 |
| VIEW-165 | Overlay priority rules | full | P1 |
| VIEW-170 | File info tips | full | P1 |
| VIEW-171 | Folder info tips | full | P1 |
| VIEW-172 | Drive info tips | full | P2 |
| VIEW-173 | Truncated-name tooltip | full | P1 |
| VIEW-180 | Click / click on empty space | full | P0 |
| VIEW-181 | Ctrl+click toggle | full | P0 |
| VIEW-182 | Shift+click range, Ctrl+Shift+click | full | P0 |
| VIEW-183 | Rubber-band (marquee) selection | full | P0 |
| VIEW-184 | Keyboard navigation per layout | full | P0 |
| VIEW-185 | Shift+arrow range extension and anchor | full | P0 |
| VIEW-186 | Ctrl+arrow focus-only move and Ctrl+Space | full | P1 |
| VIEW-187 | Type-ahead selection | full | P0 |
| VIEW-188 | Select all | full | P0 |
| VIEW-189 | Select none | full | P0 |
| VIEW-190 | Invert selection | full | P1 |
| VIEW-191 | Check-box selection and header "select all" check box | full | P1 |
| VIEW-192 | Right-click selection semantics | full | P0 |
| VIEW-193 | Selection persistence (refresh, sort, rename, new item) | full | P0 |
| VIEW-194 | Selection feedback (status bar count and size) | full | P0 |
| VIEW-195 | Open selection (double-click / Enter) | full | P0 |
| VIEW-200 | "This folder is empty." | full | P0 |
| VIEW-201 | "No items match your search." | full | P1 |
| VIEW-202 | "Working on it..." loading state | full | P1 |
| VIEW-203 | Refresh (F5 / Ctrl+R / button / menu) | full | P0 |
| VIEW-204 | Automatic refresh on file system changes | full | P0 |
| VIEW-205 | Large-folder performance and virtualisation | full | P0 |
| VIEW-206 | Inaccessible / unavailable folder states | full | P0 |
| VIEW-210 | Finder tags in views (Mac extra) | full | P2 |
| VIEW-211 | Optional Finder-style extras (Column view, Calculate all sizes) | full | P2 |
| VIEW-212 | Sync with Finder's hidden-files / extensions preferences | full | P2 |

---

## Proposed Mac menu placement (overview)

Windows spreads view features across the command bar "View" and "Sort" menus (Windows 11), the ribbon View tab (Windows 10), the background context menu and the Folder Options dialog. On the Mac they belong in the **View** menu of the menu bar, a **View** pull-down and a **Sort** pull-down in the toolbar (like the Windows 11 command bar), the background context menu, and the app **Settings…** window (⌘,) that replaces Folder Options.

```
View (menu bar)
  Extra Large Icons        ⌃⌘1
  Large Icons              ⌃⌘2
  Medium Icons             ⌃⌘3
  Small Icons              ⌃⌘4
  List                     ⌃⌘5
  Details                  ⌃⌘6
  Tiles                    ⌃⌘7
  Content                  ⌃⌘8
  ─────────────
  Compact View                      (checkmark)
  Make Icons Larger        ⌘=
  Make Icons Smaller       ⌘-
  ─────────────
  Sort By            ▸  Name / Date Modified / Type / Size / …visible columns… / ─ / Ascending / Descending / ─ / More…
  Group By           ▸  (None) / Name / Date Modified / Type / Size / … / ─ / Ascending / Descending / ─ / More…
  Collapse All Groups
  Expand All Groups
  Clear All Filters
  ─────────────
  Choose Details…                   (enabled in Details)
  Size All Columns to Fit  ⌘ + keypad-plus (alias ⌥⌘0)
  ─────────────
  Show               ▸  Navigation Pane ⌃⌘S, Details Pane ⌥⇧⌘P, Preview Pane ⇧⌘P,
                        Item Check Boxes, File Name Extensions, Hidden Items ⇧⌘.,
                        Status Bar ⌘/
  ─────────────
  Refresh                  ⌘R
  Enter Full Screen        ⌃⌘F / fn-F (system)
Edit (menu bar)
  Select All ⌘A, Select None ⌥⌘A, Invert Selection ⌥⇧⌘A
App menu
  Settings… ⌘,   (tabs: General, View, Search = Folder Options)
```

Shortcut conflicts that drive these choices:
- ⇧⌘3, ⇧⌘4, ⇧⌘5 (and ⇧⌘6) are system screenshot shortcuts, so Windows' Ctrl+Shift+digit cannot map to ⇧⌘digit.
- ⌘1…⌘9 are reserved for tab switching (Windows 11 Ctrl+1…9 moves to tab N, confirmed by Microsoft).
- ⌃+arrow keys are Mission Control / Spaces shortcuts. ⌃Space selects the previous input source. ⌃⌘Space opens the Character Viewer. ⌃+click is a secondary click.
- ⌥⌘=, ⌥⌘-, ⌥⌘8 are Accessibility Zoom shortcuts (only when "Use keyboard shortcuts to zoom" is on, which is off by default). ⌃+scroll is Accessibility Zoom when "Use scroll gesture with modifier keys" is on.
- Finder binds ⌃⌘digit and ⌃⌥⌘digit to its own Group By / Sort By items. Those are Finder-local, not system-wide, so reassigning them inside MacExplorer is safe. The user guide must mention it.

---

### 1. Layouts (view modes)

#### VIEW-001 — Layout model (eight layouts)
- **Windows:** Eight layouts: Extra large icons, Large icons, Medium icons, Small icons, List, Details, Tiles, Content (all available since Windows 7). On Windows 11 they are in the command bar View menu, in this order, followed by "Compact view" and a "Show" submenu. On Windows 10 they are in the ribbon View tab "Layout" gallery and in the background context menu View submenu. The layout is stored per folder (see VIEW-070). New folders take the default layout of their folder type template (VIEW-071). The shell API enum FOLDERVIEWMODE (FVM_ICON, FVM_SMALLICON, FVM_LIST, FVM_DETAILS, FVM_THUMBNAIL, FVM_TILE, FVM_CONTENT) plus an icon size defines a layout. The icon layouts are one mode (FVM_ICON/THUMBNAIL) at different icon sizes.
- **Shortcut:** see VIEW-010.
- **Mac:** One `FolderViewState` model: `layout` (enum of 8), `iconSize` (CGFloat, 16…256 pt), `compact`, `sort: [SortKey]`, `groupBy`, `groupDirection`, `columns: [ColumnState]`, `collapsedGroups`, `filters`. Two rendering back-ends: `NSTableView` (view-based, for Details) and `NSCollectionView` with custom `NSCollectionViewLayout` subclasses (grid for icon layouts, column-major flow for List, row-major flow for Small icons, and list-style rows for Tiles and Content). Both use one data source (a diffable snapshot of `FileItem` IDs) so switching layout keeps selection, focus and scroll anchor.
- **Design:** View menu items and a toolbar "View" pull-down with SF Symbols (square.grid.3x3 / square.grid.2x2 / list.bullet / list.bullet.rectangle / rectangle.grid.1x2 …) and checkmarks. Mac users expect layout switching to be instant and to keep the selection visible (scroll to the first selected item).
- **Feasibility:** full
- **Priority:** P0

#### VIEW-002 — Extra large icons
- **Windows:** Grid of 256×256 px icons/thumbnails (at 100 % scaling), label under the icon. Thumbnails are shown for images, videos, PDFs and documents with thumbnail handlers. Folders show a contents preview (VIEW-155). Vertical scrolling, left-to-right then wrap.
- **Shortcut:** Win Ctrl+Shift+1 · Mac ⌃⌘1
- **Mac:** `NSCollectionView` with a grid layout, item size = icon 256 pt + label area (2 lines). Thumbnails via `QLThumbnailGenerator` at `size: 256×256, scale: window.backingScaleFactor`, `representationTypes: .thumbnail` with `.icon` as fallback (VIEW-157).
- **Design:** Label centred, up to 2 lines (VIEW-014). Rounded-rect selection background behind icon and label, like the Finder icon view.
- **Feasibility:** full
- **Priority:** P0

#### VIEW-003 — Large icons
- **Windows:** 96×96 px icons/thumbnails in a grid. Default layout for the Pictures and Videos templates. The status bar's right-hand button toggles into this layout (VIEW-013).
- **Shortcut:** Win Ctrl+Shift+2 · Mac ⌃⌘2
- **Mac:** Same grid layout, icon size 96 pt.
- **Design:** As VIEW-002.
- **Feasibility:** full
- **Priority:** P0

#### VIEW-004 — Medium icons
- **Windows:** 48×48 px icons/thumbnails in a grid. This is the smallest size that shows thumbnails.
- **Shortcut:** Win Ctrl+Shift+3 · Mac ⌃⌘3
- **Mac:** Grid layout, icon size 48 pt, thumbnails requested at 48 pt × scale.
- **Design:** As VIEW-002.
- **Feasibility:** full
- **Priority:** P0

#### VIEW-005 — Small icons
- **Windows:** 16×16 px type icons, never thumbnails. The label sits to the right of the icon. Items flow left-to-right in rows, then wrap (row-major), with vertical scrolling. It looks almost like List, which is column-major.
- **Shortcut:** Win Ctrl+Shift+4 · Mac ⌃⌘4
- **Mac:** Custom `NSCollectionViewLayout`: fixed-width cells (icon 16 pt + single-line label truncated with a middle ellipsis), row-major flow, vertical scrolling. Icons come from `NSWorkspace.shared.icon(forFile:)` / `icon(for: UTType)` at 16 pt, cached per UTType.
- **Design:** Single-line labels. The full name appears in the tooltip when truncated (VIEW-173).
- **Feasibility:** full
- **Priority:** P1

#### VIEW-006 — List
- **Windows:** 16 px icons with names flowing top-to-bottom in columns (column-major). The view scrolls **horizontally**. Column width adapts to the longest visible name (up to a cap). Arrow keys: Up/Down move within a column, Left/Right jump to the neighbouring column.
- **Shortcut:** Win Ctrl+Shift+5 · Mac ⌃⌘5
- **Mac:** Custom `NSCollectionViewLayout` with column-major flow. The row count is computed from the visible height. `NSScrollView` with a horizontal scroller only; vertical mouse-wheel deltas are translated to horizontal scrolling, as Windows does.
- **Design:** Mac users rarely see horizontal-scrolling lists, so a trackpad two-finger vertical swipe must also scroll horizontally in this layout.
- **Feasibility:** full
- **Priority:** P1

#### VIEW-007 — Details
- **Windows:** A table with column headers. It has a 16 px icon plus name, and the columns come from the folder type (VIEW-020). Rows use full-row selection: clicking anywhere in the row selects it. Sort indicator arrows sit in the headers (VIEW-040). Each column header has a filter dropdown on hover (VIEW-060). Columns can be resized, reordered and chosen (VIEW-021…026). Groups appear as header rows (VIEW-051). It is the default for the General items, Documents and Music templates and for Downloads.
- **Shortcut:** Win Ctrl+Shift+6 · Mac ⌃⌘6
- **Mac:** View-based `NSTableView` (not `NSOutlineView`: Details has no inline expansion in Windows) inside `NSScrollView`. `NSTableColumn` per property, with `sortDescriptorPrototype` per column. Group headers are rows for which `tableView(_:isGroupRow:)` returns true, drawn with a custom `NSTableRowView` (with floating disabled, or enabled to taste). Use `usesAutomaticRowHeights = false` with a fixed row height (compact / normal, VIEW-012). Use `style = .fullWidth` and optional `usesAlternatingRowBackgroundColors` (Finder style, off by default to match Windows).
- **Design:** Mac-native header look (the sort indicator on the right of the header cell, per HIG) instead of the Windows top-centre chevron. The header context menu is described in VIEW-021.
- **Feasibility:** full
- **Priority:** P0

#### VIEW-008 — Tiles
- **Windows:** Grid of tiles: a 48 px icon/thumbnail on the left and up to three text lines on the right. Line 1 is the name. Lines 2 and 3 come from the type's `PropList.TileInfo`. For ordinary files that is Type and Size ("Text Document", "12.0 KB"). Pictures show Dimensions, and music shows artist/album. Drives in This PC use Tiles with a capacity bar (VIEW-017).
- **Shortcut:** Win Ctrl+Shift+7 · Mac ⌃⌘7
- **Mac:** `NSCollectionView` grid with a fixed tile size (about 260×56 pt). Text lines come from a per-UTType property list table (`TileProperties`), for example `public.image` → [kind, dimensions, size] and `public.audio` → [artist, album], filled asynchronously (VIEW-023 data sources).
- **Design:** Secondary lines use `secondaryLabelColor`, as in Mac list subtitles.
- **Feasibility:** full
- **Priority:** P1

#### VIEW-009 — Content
- **Windows:** A single-column list of tall rows separated by thin lines. Each row has a thumbnail/icon (about 48 px), the name with 1–2 secondary properties under it (Type, Authors or Tags), and a right-hand block of 1–2 labelled properties ("Date modified: 25.09.2026 14:03", "Size: 12.0 KB"). The properties depend on the type (`PropList.ContentViewModeForBrowse`): pictures show Dimensions / Date taken, music shows Contributing artists / Album / Length, and videos show Length. In older versions, search results defaulted to Content.
- **Shortcut:** Win Ctrl+Shift+8 · Mac ⌃⌘8
- **Mac:** `NSTableView` variant (row height about 64 pt) or a list-style `NSCollectionView` section. Per-UTType `ContentProperties` table. Labels use "Label: value" formatting with localised labels.
- **Design:** Thin separators (`NSColor.separatorColor`). Thumbnail left, text in two columns. On narrow windows, collapse to a single column.
- **Feasibility:** full
- **Priority:** P1

#### VIEW-010 — Layout keyboard shortcuts
- **Windows:** Ctrl+Shift+1 Extra large icons, Ctrl+Shift+2 Large icons, Ctrl+Shift+3 Medium icons, Ctrl+Shift+4 Small icons, Ctrl+Shift+5 List, Ctrl+Shift+6 Details, Ctrl+Shift+7 Tiles, Ctrl+Shift+8 Content. Microsoft lists "Ctrl+Shift+Number (1-9): Change the view style". Ctrl+1…9 switches tabs.
- **Shortcut:** Win Ctrl+Shift+1…8 · Mac **⌃⌘1…⌃⌘8**. ⇧⌘3/4/5 are system screenshots and ⌘1…9 are tabs (Windows Ctrl+1…9). ⌃⌘digit has no system binding. It is Finder's local Group By set, which is acceptable to override.
- **Mac:** `NSMenuItem` key equivalents in the View menu. Handled by the frontmost `BrowserViewController`. Also expose them as App Intents / Shortcuts actions (optional).
- **Design:** Setting "Use Finder-style view shortcuts (⌘1 icons, ⌘2 list…)" for Finder switchers, default off. When on, tab switching moves to ⌃Tab / ⌃⇧Tab only.
- **Feasibility:** full
- **Priority:** P0

#### VIEW-011 — Ctrl+mouse-wheel zoom / continuous icon size
- **Windows:** Ctrl+wheel changes "the size and appearance of file and folder icons" (Microsoft). In the icon layouts the size changes in small steps from 16 up to 256 px (about 28 intermediate sizes, not only the 4 presets). Past the small end, the layout steps through Small icons → List → Details → Tiles → Content (and back the other way). The icon size is saved per folder with the layout.
- **Shortcut:** Win Ctrl+wheel · Mac **⌘+scroll wheel**, **trackpad pinch** (`magnify(with:)`), **⌘=/⌘-** step. ⌃+scroll collides with Accessibility Zoom when that is enabled.
- **Mac:** Override `scrollWheel(with:)` in the scroll view's document view. When `event.modifierFlags.contains(.command)`, map `scrollingDeltaY` to the zoom step. Use `hasPreciseScrollingDeltas` to accumulate trackpad deltas. Pinch uses `NSMagnificationGestureRecognizer` or `magnify(with:)`. The step table is [16, 20, 24, 32, 40, 48 (Medium), 56, 64, 72, 80, 96 (Large), 112, 128, 144, 160, 176, 192, 208, 224, 240, 256 (Extra large)] plus the non-icon layouts at the ends. Anchor the zoom on the item under the cursor (keep it on screen).
- **Design:** Menu items "Make Icons Larger / Smaller". An optional icon-size slider in the status bar (Finder shows one in its status bar), off by default.
- **Feasibility:** full
- **Priority:** P1

#### VIEW-012 — Compact view
- **Windows:** Windows 11 View > "Compact view" (Folder Options name: "Decrease space between items (compact view)"). It reduces the vertical padding added in Windows 11: Details rows lose several pixels, the grid spacing and navigation-pane spacing shrink, and the look returns to Windows 10 density. It is a **global** setting, not per folder. Default: off (spacious) on Windows 11. Some sources report it on by default on non-touch devices (unverified).
- **Shortcut:** none (Win) · Mac none (menu item with checkmark)
- **Mac:** Global `@AppStorage("compactView")`. Details row height: 24 pt normal → 20 pt compact (a Finder-like density). Grid `minimumInteritemSpacing` and label padding shrink. Sidebar row size uses `NSOutlineView.rowSizeStyle` `.small` vs `.default`.
- **Design:** macOS 26 controls are taller than before. Default to "normal", which already approximates the Windows 11 spacious look.
- **Feasibility:** full
- **Priority:** P1

#### VIEW-013 — Status bar layout buttons
- **Windows:** Two small toggle buttons at the far right of the status bar: "Details" (tooltip about "Display information about each item in the window") and "Large icons" (tooltip about "Display items by using large thumbnails"; exact wording unverified). The button for the active layout looks pressed.
- **Shortcut:** none
- **Mac:** Two `NSButton` (`.toggle`, borderless, SF Symbols `list.bullet` / `square.grid.2x2`) in the status bar view, bound to the layout.
- **Design:** Small (`.mini` control size) and right-aligned.
- **Feasibility:** full
- **Priority:** P2

#### VIEW-014 — Icon label layout and truncation
- **Windows:** In the Medium, Large and Extra large layouts, labels wrap to at most 2 lines and are then truncated with an ellipsis. When an item is selected or focused, its label expands to show the full name over the neighbouring items. Small icons / List / Details use one line with an end ellipsis. When extensions are hidden the label omits them (VIEW-108).
- **Shortcut:** n/a
- **Mac:** `NSTextField` with `maximumNumberOfLines = 2`, `lineBreakMode = .byTruncatingMiddle` for the second line (Finder style keeps the extension visible) or `.byTruncatingTail` (Windows style). Setting: "Truncate long names in the middle" (default on, Mac convention). For the selected item, set `maximumNumberOfLines = 0` and raise the item's `zIndex`.
- **Design:** Middle truncation is the Mac norm and keeps extensions visible. It is a deliberate Mac adaptation.
- **Feasibility:** full
- **Priority:** P1

#### VIEW-015 — Auto arrange / Align icons to grid
- **Windows:** In folder windows since Windows 7, icons are always auto-arranged and free positioning is impossible. "Auto arrange icons" and "Align icons to grid" exist only on the Desktop's View submenu.
- **Shortcut:** none
- **Mac:** Folder views are always auto-arranged, as in Windows. The desktop is still drawn by Finder (out of scope; see the NAV/desktop research).
- **Design:** Do not offer free positioning.
- **Feasibility:** not-applicable (Windows folder windows do not offer it either)
- **Priority:** P2

#### VIEW-016 — Gallery layout (Windows 11 23H2+)
- **Windows:** The "Gallery" node shows a photo timeline: a justified grid of image and video thumbnails sorted by date taken, with month headers, a timeline scrubber on the right, and its own size control. It has collection folders (Pictures by default, with more addable). The Details pane shows EXIF.
- **Shortcut:** none
- **Mac:** Justified-row `NSCollectionViewLayout` (fixed row height, variable width from the aspect ratio read through `CGImageSourceCopyPropertiesAtIndex`). Data from `NSMetadataQuery` with `kMDItemContentTypeTree == "public.image" || "public.movie"` scoped to the chosen folders, sorted by `kMDItemContentCreationDate`. Section headers by month. Cross-reference NAV for the node itself.
- **Design:** Resembles Photos. Pinch to change the row height.
- **Feasibility:** full
- **Priority:** P2

#### VIEW-017 — Drive tiles with capacity bar (This PC)
- **Windows:** This PC shows drives in Tiles with a horizontal usage bar and "X GB free of Y GB". The bar turns red when free space is low (below about 10 %; threshold unverified). In Details, the columns are Name, Type, Total Size, Free Space (plus File system and % Full optional).
- **Shortcut:** none
- **Mac:** Volumes from `FileManager.mountedVolumeURLs(includingResourceValuesForKeys:options: [.skipHiddenVolumes])`. Capacity from `volumeTotalCapacityKey`, `volumeAvailableCapacityForImportantUsageKey` (the "available" figure matching Finder, including purgeable space) and `volumeAvailableCapacityKey`. `NSProgressIndicator`-style custom bar that turns `systemRed` below 10 %.
- **Design:** Use the same "X GB free of Y GB" wording. Decimal vs binary units follow VIEW-027.
- **Feasibility:** full
- **Priority:** P1

---

### 2. Details view columns

#### VIEW-020 — Default columns per folder type
- **Windows (Windows 10/11 defaults):**
  - General items: Name, Date modified, Type, Size. Default layout: Details.
  - Documents: Name, Date modified, Type, Size. Default layout: Details.
  - Pictures: Name, Date, Tags, Size, Rating (one source). Others list Name, Date, Type, Size, Tags, so the exact set is unverified. Default layout: Large icons.
  - Music: Name, #, Title, Contributing artists, Album. Default layout: Details.
  - Videos: Name, Date, Type, Size, Length. Default layout: Large icons.
  - Special: Downloads = General columns + grouped by Date modified (VIEW-058). This PC = Name, Type, Total Size, Free Space. Recycle Bin = Name, Original Location, Date Deleted, Size, Item type, Date modified. Search results = Name, Date modified, Type, Size plus Folder/Location. Network = Name, Category, Workgroup, Network location.
- **Shortcut:** n/a
- **Mac:** `FolderTemplate` definitions in code (a JSON resource so they can be tested): `defaultLayout`, `defaultColumns` (property ID + width), `defaultSort`, `defaultGroup`. Pictures/Videos columns need Spotlight or ImageIO/AVFoundation data (VIEW-023).
- **Design:** Mac-specific extra templates are allowed later (for example Applications, with Version and Date Last Opened). Keep the Windows five as the core.
- **Feasibility:** full
- **Priority:** P0

#### VIEW-021 — Column header context menu
- **Windows:** Right-click on any column header shows "Size Column to Fit", "Size All Columns to Fit", a separator, a checkable list of common columns (the current ones plus frequently used ones such as Name, Date modified, Type, Size, Date created, Authors, Categories, Tags, Title), a separator and "More...", which opens Choose Details (VIEW-022). Checking or unchecking adds or removes the column immediately. The Name column cannot be removed.
- **Shortcut:** none
- **Mac:** `NSTableHeaderView.menu` with a delegate that rebuilds the items in `menuNeedsUpdate(_:)`. It remembers which column was clicked (`headerView.column(at:)`) for "Size Column to Fit".
- **Design:** Mac users also expect ⌃-click and two-finger click on headers. Title Case per HIG: "Size Column to Fit", "Size All Columns to Fit", "More…".
- **Feasibility:** full
- **Priority:** P0

#### VIEW-022 — Choose Details dialog
- **Windows:** Title "Choose Details". Text: "Select the details you want to display for the files in this folder." The "Details:" list holds several hundred properties with check boxes, sorted alphabetically, with the checked ones on top in their current order. Buttons: "Move Up", "Move Down", "Show", "Hide". Field: "Width of selected column (in pixels):". Then OK / Cancel. Name is always checked and disabled. The order of checked items is the column order. Opened from the header menu "More...", from Sort by/Group by "More...", and from the ribbon "Add columns > Choose columns...".
- **Shortcut:** none
- **Mac:** SwiftUI sheet on the browser window (or an `NSPanel`). The list is a `List` with `Toggle` rows and drag-to-reorder (`.onMove`) plus explicit "Move Up" / "Move Down" buttons for Windows parity and keyboard use. A search field filters the long list, which is a Mac improvement. Width field: `TextField` with a `NumberFormatter` (points; minimum 20, maximum 2000). Applies to the current folder's `FolderViewState`.
- **Design:** Sheet with OK/Cancel (Mac: "Cancel" left of the default "OK"). A search field at the top is essential with 300 entries.
- **Feasibility:** full
- **Priority:** P0

#### VIEW-023 — Property / column catalogue and Mac data sources
- **Windows:** The Choose Details list covers all registered properties (System.* schema), for example: #, 35mm focal length, Album, Album artist, Attributes, Authors, Bit depth, Bit rate, Camera maker, Camera model, Categories, Comments, Company, Computer, Content created, Contributing artists, Composers, Conductors, Copyright, Date accessed, Date acquired, Date created, Date deleted, Date last saved, Date modified, Date taken, Dimensions, Encoded by, Encryption status, Exposure time, F-stop, File description, File extension, File version, Filename, Flash mode, Focal length, Folder, Folder name, Folder path, Frame height, Frame rate, Frame width, Free space, Genre, Height, Horizontal resolution, ISO speed, Item type, Kind, Language, Last printed, Length, Link status, Link target, Location, Original location, Owner, Pages, Parental rating, Path, Perceived type, Program name, Product name, Product version, Publisher, Rating, Shared, Sharing status, Size, Status (availability), Subject, Subtitle, Tags, Title, Total editing time, Total size, Type, Vertical resolution, Video compression, Width, Word count, Year, and more. Property definitions carry `defaultColumnWidth` (in characters), `alignment` (Left/Center/Right), `defaultSortDirection` (Ascending/Descending) and a `relativeDescriptionType`.
- **Mac data sources (implementation table):**

| Windows column | macOS source | Notes |
|---|---|---|
| Name / Filename | `URLResourceKey.nameKey`, `localizedNameKey` | localizedName honours hidden extensions and `.localized` folders |
| File extension | `url.pathExtension` | |
| Date modified | `contentModificationDateKey` | default sort descending |
| Date created | `creationDateKey` | descending |
| Date accessed | `contentAccessDateKey` | often stale (noatime-like behaviour on APFS) |
| Date added (Mac extra) | `addedToDirectoryDateKey` / `kMDItemDateAdded` | not in Windows; offer as extra |
| Date last opened (Mac extra) | `kMDItemLastUsedDate` | Spotlight |
| Type / Item type | `localizedTypeDescriptionKey`, `contentTypeKey` (UTType) | folders: "Folder"; unknown: "EXT File" (localised) |
| Kind / Perceived type | UTType conformance (`.image`, `.audio`, `.movie`, `.text`, `.archive`, `.application`…) | |
| Size | `fileSizeKey` (logical) | right-aligned, descending default; folders blank (VIEW-029) |
| Size on disk / Total size | `totalFileAllocatedSizeKey` | |
| Attributes | `isHiddenKey`, `isUserImmutableKey` (locked), `st_flags` UF_COMPRESSED, `isAliasFileKey`, `isSymbolicLinkKey`, `isExcludedFromBackupKey` | letters: H hidden, L locked, C compressed, A alias/link |
| Owner | `FileManager.attributesOfItem[.ownerAccountName]` / `fileSecurityKey` | |
| Folder path / Path / Folder name | `deletingLastPathComponent().path` | used in search results |
| Link target | `destinationOfSymbolicLink` / `URL(resolvingAliasFileAt:)` | |
| Authors / Contributing artists | `kMDItemAuthors` | Spotlight; for audio fall back to AVFoundation `commonKeyArtist` |
| Title | `kMDItemTitle` | AVFoundation `commonKeyTitle` fallback |
| Subject | `kMDItemSubject` / `kMDItemHeadline` | |
| Tags (Windows keywords) | `kMDItemKeywords` | distinct from Finder tags |
| Finder tags (Mac extra) | `tagNamesKey`, `labelNumberKey` | VIEW-210 |
| Categories | none (use `kMDItemKeywords`) | partial |
| Comments | `kMDItemFinderComment` (Finder comment) / `kMDItemComment` | |
| Rating | `kMDItemStarRating` | 0–5 stars; draw with SF Symbol `star.fill` |
| Dimensions / Width / Height | `kMDItemPixelWidth`, `kMDItemPixelHeight`; fallback ImageIO `kCGImagePropertyPixelWidth/Height` | ImageIO works on non-indexed volumes |
| Date taken | `kMDItemContentCreationDate`; fallback EXIF `kCGImagePropertyExifDateTimeOriginal` | |
| Camera maker / model | `kMDItemAcquisitionMake`, `kMDItemAcquisitionModel`; EXIF/TIFF fallback | |
| F-stop, Exposure time, ISO speed, Focal length, Flash mode | `kMDItemFNumber`, `kMDItemExposureTimeSeconds`, `kMDItemISOSpeed`, `kMDItemFocalLength`, `kMDItemFlashOnOff`; EXIF fallback | |
| Horizontal/Vertical resolution, Bit depth | `kMDItemResolutionWidthDPI/HeightDPI`, `kMDItemBitsPerSample` | |
| Length (duration) | `kMDItemDurationSeconds`; fallback `AVURLAsset.load(.duration)` | format h:mm:ss |
| Bit rate / Frame rate / Frame width/height | `kMDItemAudioBitRate`, `kMDItemTotalBitRate`, `kMDItemVideoBitRate`, AVFoundation `nominalFrameRate`, `naturalSize` | |
| Album / Album artist / Genre / Year / # / Composers | `kMDItemAlbum`, `kMDItemAuthors`, `kMDItemMusicalGenre`, `kMDItemRecordingYear`, `kMDItemAudioTrackNumber`, `kMDItemComposer`; AVFoundation ID3/iTunes metadata fallback | |
| Pages | `kMDItemNumberOfPages`; fallback `PDFDocument.pageCount` | |
| Word count | none | not-applicable |
| Company / Program name / Copyright / Language | `kMDItemOrganizations`, `kMDItemCreator` / `kMDItemEncodingApplications`, `kMDItemCopyright`, `kMDItemLanguages` | |
| File version / Product version | `Bundle(url:)?.infoDictionary["CFBundleShortVersionString"]` / `kMDItemVersion` | for .app bundles |
| Where from (Mac extra) | `kMDItemWhereFroms` | quarantine origin |
| Status / Availability | `ubiquitousItemDownloadingStatusKey`, `isUbiquitousItemKey`, `ubiquitousItemIsUploadingKey`, `ubiquitousItemIsSharedKey` | iCloud / File Provider |
| Date deleted / Original location | Trash: `~/.Trash` has no public metadata; `NSFileManager.trashItem` result + own journal; `kMDItemDateAdded` as "date deleted" approximation | partial (see Recycle Bin research) |
| Total size / Free space / File system (drives) | `volumeTotalCapacityKey`, `volumeAvailableCapacityForImportantUsageKey`, `volumeLocalizedFormatDescriptionKey` | |
| Encryption status | `volumeIsEncryptedKey` (volume level only) | partial |
| Shared / Sharing status | no per-file API (File Sharing share points via `sharing -l`) | partial |

- **Mac:** A `PropertyProvider` protocol with implementations `FileSystemProvider` (URLResourceValues, prefetched in the enumerator with `includingPropertiesForKeys`), `SpotlightProvider` (`MDItemCreateWithURL` + `MDItemCopyAttributes`; works without TCC problems only where the app can read the file), `ImageIOProvider`, `AVProvider`, `PDFProvider`. Results are cached per (fileResourceIdentifier, modification date). Expensive columns load lazily only for visible rows and show a placeholder until ready. Sorting by a lazy column triggers a background fetch for all items, with a progress indication in the status bar.
- **Design:** Group the Choose Details list alphabetically like Windows, but add the search field.
- **Feasibility:** partial (Word count, Categories and per-file Encryption/Sharing have no macOS equivalent; everything else is full)
- **Priority:** P1

#### VIEW-024 — Reorder columns by dragging
- **Windows:** Drag a column header left or right and drop it at the insertion marker. Name stays first; other columns cannot be dropped before it (unverified). The order is saved per folder.
- **Shortcut:** none
- **Mac:** `NSTableView.allowsColumnReordering = true`. Keep Name at index 0 by vetoing in `tableView(_:shouldReorderColumn:toColumn:)`. Persist the order in `tableViewColumnDidMove(_:)`.
- **Design:** Native behaviour.
- **Feasibility:** full
- **Priority:** P0

#### VIEW-025 — Resize columns
- **Windows:** Drag the divider on the right edge of a header. Double-clicking the divider sizes that column to fit its content. Widths are saved per folder. There is a minimum width, and columns can be wider than the window (a horizontal scrollbar appears). The window resize does not auto-shrink columns except when Windows adjusts the Name column.
- **Shortcut:** none
- **Mac:** `NSTableColumn.resizingMask = .userResizingMask`, `minWidth = 20`. Use `columnAutoresizingStyle = .noColumnAutoresizing` (Windows-like with a horizontal scroller) or `.lastColumnOnlyAutoresizingStyle`. Setting: "Fit columns to window" (default off). Implement divider double-click through `tableView(_:sizeToFitWidthOfColumn:)`, which AppKit calls on double-click.
- **Design:** Native.
- **Feasibility:** full
- **Priority:** P0

#### VIEW-026 — Size Column to Fit / Size All Columns to Fit
- **Windows:** Available from the header context menu, from the ribbon "Size all columns to fit" (View > Current view), and via **Ctrl+Numpad Plus** ("Resize all columns to fit text", Microsoft). It measures the widest visible cell text of each column (plus the icon and padding for Name) and the header title.
- **Shortcut:** Win Ctrl+(numpad)+ · Mac **⌘ + keypad-plus** (detected with `event.modifierFlags.contains(.numericPad)`), plus **⌥⌘0** as an alias for keyboards without a keypad (no system conflict). Do not use ⌥⌘=, which is Accessibility Zoom.
- **Mac:** Implement `tableView(_:sizeToFitWidthOfColumn:)`: measure with `NSAttributedString.size()` over the formatted values of all rows, or at most the first 2,000 rows for speed. Measure the header with `headerCell.cellSize`.
- **Design:** View menu "Size All Columns to Fit".
- **Feasibility:** full
- **Priority:** P1

#### VIEW-027 — Column value formatting
- **Windows:**
  - **Size (classic, since Windows 95):** always in KB with a thousands separator, rounded up to the next whole KB. A 15-byte file shows "1 KB", an empty file "0 KB", and 19,465 bytes "20 KB". Units are 1024-based. Folders are blank. The status bar, Details pane and Properties instead use adaptive units with 3 significant digits ("19.0 KB", "1.23 MB", "12 bytes").
  - **Size (Windows 11, 2026):** update KB5101684 (July 2026, gradual rollout, feature ID 61014711) changes the Size column to adaptive units: "10 MB" instead of "10,240 KB". There is no UI toggle.
  - **Dates:** short date + short time from the user locale ("9/25/2026 2:03 PM" en-US, "25.09.2026 14:03" de-DE), no seconds, no relative words.
  - **Type:** friendly type name ("Text Document", "File folder", "PNG File", or "XYZ File" for an unregistered extension, "File" with no extension).
  - **Alignment:** Size and numeric columns right-aligned, text left-aligned.
  - **Rating:** stars. **Length:** hh:mm:ss.
- **Shortcut:** n/a
- **Mac:** A `SizeFormatter` with modes `.classicKB` (`ceil(bytes/1024)` + grouping separator + " KB") and `.adaptive`: 1024-based with a custom 3-significant-digit rule matching Windows ("bytes" below 1 KB). `ByteCountFormatter` with `countStyle = .binary` is close, but its digit rules differ, so use a custom formatter and cover it with unit tests. Settings: "Size column: Adaptive units (Windows 11) / Always KB (classic)" (default Adaptive) and "Units: Binary 1 KB = 1024 bytes (Windows) / Decimal 1 kB = 1000 bytes (macOS Finder)" (default Binary for parity; document the difference from Finder). Dates: `Date.FormatStyle(date: .numeric, time: .shortened)` with `Locale.autoupdatingCurrent`, which honours the system's custom formats. Optional setting "Use relative dates (Today, Yesterday)" (Finder style), default off. Type: `localizedTypeDescription`; fallback `String(localized: "\(ext.uppercased()) File")`.
- **Design:** Use `monospacedDigitSystemFont` in numeric columns so digits align.
- **Feasibility:** full
- **Priority:** P0

#### VIEW-028 — Name column specifics
- **Windows:** The first column. It shows a 16 px icon with overlays (VIEW-160ff.) and the name, without the extension when extensions are hidden. It cannot be hidden. With check boxes on, the check box sits left of the icon (VIEW-191). Rename-in-place happens in this cell (see OPS/rename research).
- **Shortcut:** n/a
- **Mac:** An `NSTableCellView` subclass with an `imageView` (icon plus badge sublayers) and a `textField`. Tags dots are optional (VIEW-210).
- **Design:** Tail/middle truncation per VIEW-014.
- **Feasibility:** full
- **Priority:** P0

#### VIEW-029 — Folder and package sizes in the Size column
- **Windows:** Folders show an empty Size cell. Folder size appears only in folder tips (VIEW-171) and in Properties.
- **Shortcut:** n/a
- **Mac:** Default: blank for folders (parity). Mac packages (`isPackageKey`, such as .app, .rtfd, .photoslibrary) are shown as files, as in Finder, and need a recursive size: compute asynchronously with `FileManager.enumerator(at:includingPropertiesForKeys:[.totalFileAllocatedSizeKey, .fileSizeKey])`. Optional setting "Calculate folder sizes" (Finder's "Calculate all sizes"), off by default. It uses a cancellable background queue with an LRU cache invalidated by FSEvents.
- **Design:** Show "--" or "Calculating…" (secondary colour) while a size is pending.
- **Feasibility:** full
- **Priority:** P2

#### VIEW-030 — Ribbon "Current view" group (Windows 10)
- **Windows:** Ribbon View tab, "Current view" group: "Sort by" dropdown (columns + Ascending/Descending + "Choose columns..."), "Group by" dropdown (columns + (None) + Ascending/Descending + "Choose columns..."), "Add columns" dropdown (checkable column list + "Choose columns..."), "Size all columns to fit".
- **Shortcut:** Alt key tips (V, …)
- **Mac:** Covered by the View menu (Sort By, Group By, Choose Details…, Size All Columns to Fit) and the toolbar Sort pull-down. No ribbon.
- **Design:** A ribbon is not a Mac idiom. Use menu bar + toolbar.
- **Feasibility:** full (via menus)
- **Priority:** P2

---

### 3. Sorting

#### VIEW-040 — Header-click sorting with sort indicator
- **Windows:** Clicking a column header sorts by that column. The first click uses the property's **default sort direction** (propdesc `defaultSortDirection`: Name/Type ascending, Date and Size **descending**). Clicking the same header again toggles the direction. A small arrow/chevron at the top-centre of the header shows the direction. The sort is saved per folder.
- **Shortcut:** none by default (menu). Mac: Sort By items get **⌃⌥⌘1…9** in the order of the visible columns (Finder-like pattern, app-local).
- **Mac:** `NSTableColumn.sortDescriptorPrototype = NSSortDescriptor(key: propID, ascending: defaultAscending)`. Implement `tableView(_:sortDescriptorsDidChange:)`, then sort on a background actor and apply the snapshot. Indicator: AppKit draws it (`NSTableView.setIndicatorImage` is automatic for the primary sort descriptor).
- **Design:** Mac-standard indicator on the right side of the header.
- **Feasibility:** full
- **Priority:** P0

#### VIEW-041 — Sort by menu
- **Windows:** The background context menu "Sort by" and the Windows 11 command bar "Sort" dropdown list the sortable columns of the current view (typically Name, Date modified, Type, Size, and more when additional columns are shown), then "Ascending", "Descending" (radio), then "More..." (opens Choose Details). Windows 11's Sort dropdown also contains "Group by ▸". The current key and direction are shown as radio bullets.
- **Shortcut:** none
- **Mac:** `NSMenu` built in `menuNeedsUpdate`. Items use `state = .on` for the active key and direction. The same menu object serves the View menu, the toolbar pull-down (`NSToolbarItem` of type `NSMenuToolbarItem`) and the context menu.
- **Design:** "Sort By" and "Group By" submenus in the View menu. A toolbar "Sort" pull-down with the `arrow.up.arrow.down` symbol.
- **Feasibility:** full
- **Priority:** P0

#### VIEW-042 — Multi-level sort (Shift+click header)
- **Windows:** Shift+clicking a second header adds it as a secondary sort key (Vista and later). Shift+clicking Name while it is the primary key alternates folders at the top or bottom. Setting Name as both the primary and secondary key keeps folders on top in either direction (reported behaviour).
- **Shortcut:** Win Shift+click header · Mac ⇧-click header
- **Mac:** Intercept `NSTableHeaderView.mouseDown` with ⇧ and append to `sortDescriptors` instead of replacing it. Up to 3 levels. Tertiary tie-break: Name natural ascending.
- **Design:** Show a small secondary indicator (e.g. a smaller chevron plus a "2") in the header, a custom draw in `NSTableHeaderCell`.
- **Feasibility:** full
- **Priority:** P2

#### VIEW-043 — Natural (logical) sort order
- **Windows:** Explorer sorts names with `StrCmpLogicalW`: digits are compared as numbers and the comparison ignores case. Microsoft's example order: 2string, 3string, 20string, st2ring, st3ring, st20ring, string2, string3, string20 (a literal comparison gives 20string, 2string, 3string, …). Microsoft notes that the behaviour "can change from release to release". The underlying word sort treats hyphen and apostrophe specially: "co-op" sorts near "coop" (unverified detail).
- **Shortcut:** n/a
- **Mac:** `String.compare(_:options: [.numeric, .caseInsensitive, .widthInsensitive, .forcedOrdering], range:nil, locale: .current)`. `localizedStandardCompare` is the Finder rule (numeric + case-insensitive + locale), but add `.forcedOrdering` for deterministic results. Precompute a sort key per item (lowercased and folded) to speed up sorting 100k items. Unit tests must reproduce Microsoft's sample order and typical cases (file1, file2, file10; "New folder", "New folder (2)", "New folder (10)"; leading zeros "01" vs "1"; umlauts in de-DE).
- **Design:** Identical visible ordering to Finder in almost all cases, which Mac users expect.
- **Feasibility:** full
- **Priority:** P0

#### VIEW-044 — Folders-first rule
- **Windows:** With an ascending sort (Name, Date, Size, Type…), folders come first as a block, then files, each block sorted. With a **descending** sort, the order reverses, so **folders go to the bottom** (confirmed for Name and Date modified). Shift+click tricks change this (VIEW-042). Windows has no "keep folders on top" option.
- **Shortcut:** n/a
- **Mac:** Comparator: primary key `isDirectory && !isPackage` (folders < files), multiplied by the direction sign, then the chosen key. Setting **"Keep folders on top when sorting in descending order"** (the Finder "Keep folders on top" analogue), default **off** (Windows parity). Mac packages count as files. Symlinks/aliases to folders count as folders (Windows treats .lnk as a file; decide: treat aliases as files and symlinks to directories as folders).
- **Design:** Document the Windows behaviour in the user guide, since Finder users will find it surprising.
- **Feasibility:** full
- **Priority:** P0

#### VIEW-045 — Sort in non-Details layouts
- **Windows:** The sort applies to all layouts (icons, list, tiles, content). It is chosen from the Sort by menu when no headers are visible. The sort state is shared per folder, not per layout.
- **Shortcut:** as VIEW-040
- **Mac:** The sort lives in `FolderViewState`, independent of the layout.
- **Design:** —
- **Feasibility:** full
- **Priority:** P0

#### VIEW-046 — Tie-breaking, missing values, collation
- **Windows:** Items missing the sort property (for example no "Date taken") sort after items that have it when ascending (unverified exact placement). Equal keys fall back to Name order (stable).
- **Shortcut:** n/a
- **Mac:** Comparator chain: [folders-first] → key (with nil last when ascending and first when descending, mirroring the direction flip) → natural Name → path (for search results). Use a stable sort (`sort` on an array of indices with the full comparator, since Swift's `sort` is not guaranteed stable). Locale: `Locale.autoupdatingCurrent`. Re-sort on `NSLocale.currentLocaleDidChangeNotification`.
- **Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-047 — Option: turn off numerical sorting
- **Windows:** Group Policy "Turn off numerical sorting in File Explorer" (`NoStrCmpLogical`) switches Explorer to literal ordering.
- **Shortcut:** n/a
- **Mac:** Setting "Sort numbers in names by value (natural sort)", default on. When off, use `.caseInsensitive` without `.numeric`. Settable through a managed preference key (`defaults write <bundle-id> NaturalSort -bool NO`) for admins.
- **Design:** An advanced option in Settings > View.
- **Feasibility:** full
- **Priority:** P2

---

### 4. Grouping

#### VIEW-050 — Group by menu
- **Windows:** The background context menu "Group by" and the Windows 11 Sort dropdown "Group by ▸" list the same columns as Sort by (Name, Date modified, Type, Size, …) and "(None)", then "Ascending" / "Descending" (group order, independent of the item sort within groups), then "More...". Grouping is saved per folder. It works in every layout.
- **Shortcut:** none (Win) · Mac none by default. Optionally ⌃⇧⌘0 = (None); leave customisable.
- **Mac:** `groupBy: PropertyID?` and `groupAscending` in `FolderViewState`. The snapshot builder partitions sorted items into `[Group(id, title, items)]`.
- **Design:** View > Group By ▸ and in the toolbar Sort pull-down.
- **Feasibility:** full
- **Priority:** P0

#### VIEW-051 — Group headers
- **Windows:** Each group has a header row with a collapse chevron, the group name, the item count in parentheses (for example "Today (3)"), and a thin line to the right edge. Clicking the header text selects all items in the group. Headers take keyboard focus (arrow up from the first item).
- **Shortcut:** n/a
- **Mac:** Details: group rows (`tableView(_:isGroupRow:)`) with a custom view (disclosure button + label + count + separator line). Collection layouts: `NSCollectionView` section supplementary header views (`elementKindSectionHeader`). A click on the header label selects all items in the section (`selectItems(at:)`).
- **Design:** Use the Finder "Use Groups" header style (bold, secondary colour) plus the Windows count and line.
- **Feasibility:** full
- **Priority:** P0

#### VIEW-052 — Collapse / expand groups, Collapse all groups
- **Windows:** The chevron on a header collapses or expands its group. The header's context menu offers "Collapse group" / "Expand group", "Collapse all groups" and "Expand all groups" (wording unverified). With the header focused, Left collapses and Right expands. Collapsed state is kept while the folder is open (whether it persists across visits is unverified).
- **Shortcut:** Win Left/Right on the focused header · Mac ←/→ on the focused header, **⌥-click on a chevron = collapse/expand all** (Mac disclosure convention).
- **Mac:** `collapsedGroupIDs: Set<String>` in the view state (persist per folder for convenience). Details: remove the rows of collapsed groups from the snapshot. Collections: zero-height sections or items filtered out. Menu items "Collapse All Groups" / "Expand All Groups" in the View menu.
- **Design:** Rotating disclosure chevron (`chevron.right` → `chevron.down`) with animation.
- **Feasibility:** full
- **Priority:** P1

#### VIEW-053 — Name group ranges
- **Windows:** Grouping by Name uses ranges rather than single letters (since Vista): "A - H", "I - P", "Q - Z". Names starting with digits go to "0 - 9", and other characters to "Other" (these two labels unverified). Ranges are locale-dependent (East Asian locales use script-specific groups).
- **Shortcut:** n/a
- **Mac:** First grapheme → `folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale:)` → bucket by Latin letter ranges. Digits go to "0 - 9", everything else (including CJK and Cyrillic) to "Other". German umlauts fold into A/O/U, matching de-DE collation.
- **Design:** Labels localised (en/de).
- **Feasibility:** full
- **Priority:** P1

#### VIEW-054 — Date group buckets
- **Windows:** Grouping by any date column produces these groups (only non-empty ones appear): **Today, Yesterday, Earlier this week, Last week, Earlier this month, Last month, Earlier this year, A long time ago**. Buckets cannot be customised. Future-dated items use forward-looking groups (labels such as "Tomorrow", "Later this week", "Next week", "Later this month", "Next month", "Later this year", "Next year" or "In the future" are unverified).
- **Shortcut:** n/a
- **Mac:** Deterministic algorithm with `Calendar.autoupdatingCurrent` (honours the first weekday: Sunday for en-US, Monday for de-DE):
  1. `today = startOfDay(now)`; Today = [today, today+1d)
  2. Yesterday = [today-1d, today)
  3. Earlier this week = [startOfWeek(now), today-1d), if non-empty
  4. Last week = [startOfWeek-7d, min(startOfWeek, today-1d))
  5. Earlier this month = [startOfMonth, startOfWeek-7d), if startOfMonth < that bound
  6. Last month = [startOfPrevMonth, min(startOfMonth, startOfLastWeek))
  7. Earlier this year = [startOfYear, min(startOfPrevMonth, …))
  8. A long time ago = before all of the above
  Assign each item to the **first** matching bucket, from most recent to oldest. Mirror the rules for future dates. Group order follows the Group by direction (descending default for dates, so Today is on top). Recompute at midnight (`NSCalendarDayChanged` notification) and on time-zone change.
- **Design:** Localised labels (de: "Heute", "Gestern", "Anfang dieser Woche", "Letzte Woche", "Anfang dieses Monats", "Letzter Monat", "Anfang dieses Jahres", "Vor langer Zeit"; proposed, aligned with German Windows terminology but unverified).
- **Feasibility:** full
- **Priority:** P0

#### VIEW-055 — Size group buckets (exact byte limits)
- **Windows:** From the System.Size property schema, Windows 10 1809 and later:
  | Group label | Range (bytes) |
  |---|---|
  | Empty (0 KB) | 0 |
  | Tiny (0 - 16 KB) | 1 … 16,382 |
  | Small (16 KB - 1 MB) | 16,383 … 1,048,576 (the schema's minValue is 16383, likely a Microsoft off-by-two; the schema text reads "Small (16 - 1 MB)") |
  | Medium (1 - 128 MB) | 1,048,577 … 134,217,728 |
  | Large (128 MB - 1 GB) | 134,217,729 … 1,073,741,824 |
  | Huge (1 - 4 GB) | 1,073,741,825 … 4,294,967,296 |
  | Gigantic (>4 GB) | ≥ 4,294,967,297 |
  Legacy buckets (Windows 7 … 10 1803): Empty 0; Tiny 1–10,240; Small 10,241–102,400; Medium 102,401–1,048,576; Large 1,048,577–16,777,216; Huge 16,777,217–134,217,728; Gigantic ≥ 134,217,729. Folders (no Size) fall into an "Unspecified" group (unverified label).
- **Shortcut:** n/a
- **Mac:** A `SizeBucket` enum with `static func bucket(for bytes: Int64?) -> SizeBucket` using the 1809+ table. Replicate the 16,383 boundary exactly for parity and note it in tests. Labels localised (de proposal: "Leer (0 KB)", "Sehr klein (0 - 16 KB)", "Klein (16 KB - 1 MB)", "Mittel (1 - 128 MB)", "Groß (128 MB - 1 GB)", "Sehr groß (1 - 4 GB)", "Riesig (> 4 GB)"; unverified).
- **Design:** Units in labels follow the binary/decimal setting only for display. The boundaries stay binary.
- **Feasibility:** full
- **Priority:** P1

#### VIEW-056 — Type and other value groups
- **Windows:** Grouping by Type uses one group per friendly type name ("File folder", "Text Document", …). For multi-value properties (Authors, Tags), an item appears in **each** matching group. Items without a value go to "Unspecified" (unverified label). Rating groups by stars ("Unrated", "1 Star" …).
- **Shortcut:** n/a
- **Mac:** A generic grouper: discrete values give one group per distinct value. Multi-value items are duplicated into several groups, and the duplicates share an item ID so selection stays consistent. Numeric/date properties use buckets (VIEW-054/055).
- **Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-057 — Grouping in every layout
- **Windows:** Groups work in icon layouts, List, Tiles and Content, each with header bands.
- **Shortcut:** n/a
- **Mac:** `NSCollectionView` sections in all custom layouts. The List layout (column-major) starts a new column at each group, as Windows does (unverified exact rendering).
- **Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-058 — Downloads grouped by Date modified by default
- **Windows:** Since Windows 10 1903 the Downloads folder defaults to Group by Date modified (descending), so users see "Today", "Yesterday"… This setting generates many "how do I remove Today/Yesterday" questions. Fix: Group by > (None).
- **Shortcut:** n/a
- **Mac:** The `~/Downloads` template has `defaultGroup = .dateModified(desc)`. Consider `addedToDirectoryDateKey` ("Date added") as the more accurate Mac key: files downloaded with preserved dates otherwise land in "A long time ago". Offer both, defaulting to Date modified for parity.
- **Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-059 — Library arrangement / stacks ("Arrange by")
- **Windows:** Libraries (Windows 7+, still present in Windows 10/11 when "Show libraries" is on) offer "Arrange by" (Folder, Month, Day, Rating, Tag, Author, Album, Artist, Genre…). Vista-era "stacks" filtered the view by clicking a stack.
- **Shortcut:** none
- **Mac:** Only relevant if the NAV area implements libraries. Then use the grouping engine with library-specific arrangements.
- **Design:** —
- **Feasibility:** partial (depends on a library implementation; macOS has no libraries)
- **Priority:** P2

---

### 5. Filtering (column header dropdowns)

#### VIEW-060 — Column-header filter dropdown
- **Windows:** In Details, hovering a header reveals a dropdown arrow at its right edge. Clicking it opens a popup with filter check boxes appropriate to the property (values actually present in the folder). While it computes, the popup shows "Computing filters…" (reported). Filters are available only in Details view. Checking a box filters immediately. Several filters on different columns combine (AND). Several values in one column combine (OR).
- **Shortcut:** none
- **Mac:** A custom `NSTableHeaderCell` subclass draws a chevron hit area on hover (tracking area in the `NSTableHeaderView` subclass). Clicking opens an `NSPopover` with a SwiftUI checklist. Values are computed off-main from the unfiltered item set, showing a `ProgressView("Computing filters…")` meanwhile.
- **Design:** The popover is Mac-idiomatic. Keep it keyboard accessible (Tab, Space).
- **Feasibility:** full
- **Priority:** P1

#### VIEW-061 — Name filter ranges
- **Windows:** The Name filter offers check boxes for the name ranges "A - H", "I - P", "Q - Z" (plus "0 - 9" / "Other" when present; unverified).
- **Mac:** Reuses the VIEW-053 bucket function.
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-062 — Date filter (calendar + keywords)
- **Windows:** The date filter popup shows a calendar ("Select a date or date range:", with drag to select a range and click-through month/year zoom levels) above check boxes for the relative buckets present (A long time ago, Earlier this year, Last month, Earlier this month, Last week, Earlier this week, Yesterday, Today; order unverified).
- **Mac:** SwiftUI `MultiDatePicker` or a graphical `DatePicker` pair for the range, plus bucket check boxes from VIEW-054.
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-063 — Size filter buckets
- **Windows:** Check boxes for the size buckets present: Empty (0 KB), Tiny (0 - 16 KB), Small (16 KB - 1 MB), Medium (1 - 128 MB), Large (128 MB - 1 GB), Huge (1 - 4 GB), Gigantic (> 4 GB). The same buckets exist as search keywords (`size:gigantic`; see SRCH).
- **Mac:** Reuses `SizeBucket` (VIEW-055).
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-064 — Type and other value filters
- **Windows:** Type lists the distinct friendly type names present. Authors/Tags/Rating list their distinct values. Folder path is available in search results. Some users report broken Name/Type/Folder path filters in search results, which a robust clone should avoid.
- **Mac:** A generic distinct-value filter, with a stable localised sort of the values and counts shown next to each ("Text Document (12)"), which improves on Windows.
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-065 — Filter combination, indicator, clearing, lifetime
- **Windows:** A filtered column shows a check mark in its header. Removing all check marks clears the filter. Filters apply to the current view only and are not saved as the folder's view setting (they are cleared when navigating away; unverified). If nothing matches, the view shows "No items match your search." (VIEW-201). The status bar item count reflects the filtered set.
- **Shortcut:** Mac: View > "Clear All Filters" (no default key)
- **Mac:** `activeFilters: [PropertyID: FilterPredicate]` held in the tab's navigation entry (not persisted per folder). Back/Forward restores it, which improves on Windows. Header indicator: a small filled funnel or check mark drawn in the header cell. The status bar shows "12 items (filtered)" with a clear button (×).
- **Design:** The status bar clear button is a Mac-friendly discoverability improvement.
- **Feasibility:** full
- **Priority:** P1

---

### 6. Per-folder view memory and folder type templates

#### VIEW-070 — Per-folder view memory
- **Windows:** Explorer remembers per folder: the template (folder type), layout and icon size, sort, group by, columns, column widths, and (for windows) window size/position and pane sizes. Storage is the registry ("Bags" / "BagMRU" under `HKCU\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell`). Keys are the folder's ID list (path), so renaming or moving a folder loses its settings. The default limit is **5,000** folders (BagMRU Size), raisable to 20,000. When full, new folders stop being remembered.
- **Shortcut:** n/a
- **Mac:** A `ViewStateStore` actor backed by SQLite (in `~/Library/Application Support/<App>/ViewState.sqlite`) or a JSON file with an LRU index. Key: (volume UUID from `volumeUUIDStringKey`, file ID from `fileResourceIdentifierKey`/`st_ino`), with the path as a secondary key and fallback for volumes without stable IDs (SMB, FAT). This survives renames and moves, an improvement on Windows. LRU eviction replaces the Windows "stop remembering" behaviour, with a configurable limit (default 5,000, maximum 20,000; advanced setting). Never write `.DS_Store` or xattrs into user folders for this.
- **Design:** Settings > View > "Remember each folder's view settings" (default on). When off, all folders use their template defaults, like Windows with a zero-sized bag.
- **Feasibility:** full
- **Priority:** P0

#### VIEW-071 — Folder type templates
- **Windows:** Five user-selectable templates: **General items, Documents, Pictures, Music, Videos**. Internally there are many more FOLDERTYPEIDs (Generic, Documents, Pictures, Music, Videos, Downloads, Contacts, CompressedFolder, RecycleBin, NetworkExplorer, SearchResults variants, Libraries, StorageProvider* for cloud folders, …), defined in `HKLM\…\Explorer\FolderTypes`. A template is only a view preset; contents are not verified. Each template has its own default view (VIEW-020) that "Apply to Folders" can change.
- **Shortcut:** n/a
- **Mac:** `enum FolderTemplate { general, documents, pictures, music, videos, downloads, searchResults, trash, thisMac, network, archive }`. The user-selectable ones are the first five. Store user-changed template defaults (from Apply to Folders) separately from the built-in defaults so "Reset Folders" can restore them.
- **Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-072 — Automatic folder type discovery
- **Windows:** When a folder without a stored template is opened, Explorer inspects its contents. It uses General items for mixed content "unless the majority of files in that folder are of the specific file type" (pictures, music, videos, documents). Known folders (Pictures, Music, Videos, Documents, Downloads) have fixed types.
- **Shortcut:** n/a
- **Mac:** Known folders: `~/Pictures`, `~/Music`, `~/Movies` (→ Videos), `~/Documents`, `~/Downloads` (resolved via `FileManager.urls(for:in:)`). Others: sample up to the first 200 entries and classify with UTType conformance (`.image`, `.audio`, `.movie`, and `.text`/`.pdf`/`.presentation`/`.spreadsheet` → documents). A >50 % majority picks that template, otherwise General. Run once, then remember the result (VIEW-070). Setting: "Automatically choose folder type based on contents" (default on).
- **Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-073 — "Optimize this folder for" and "Also apply this template to all subfolders"
- **Windows:** Folder Properties > Customize tab: dropdown "Optimize this folder for:" (General items / Documents / Pictures / Music / Videos) and check box "Also apply this template to all subfolders". The same tab has "Folder pictures" ("Choose File…", "Restore Default") and "Folder icons" ("Change Icon…"); see VIEW-156.
- **Shortcut:** n/a
- **Mac:** A Customize tab in the Properties window (PROP area). Implementation: set the template on the folder record. For the subfolder option, store a subtree rule (folder ID + recursive flag) that discovery consults before auto-detection, instead of touching thousands of records.
- **Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-074 — Apply to Folders
- **Windows:** Folder Options > View > "Folder views" group: "You can apply this view (such as Details or Icons) to all folders of this type." Clicking "Apply to Folders" asks "Do you want all folders of this type to match this folder's view settings?" (Yes/No). Yes copies the current folder's layout, icon size, columns, widths, sort and group into the template default for its type and drops per-folder overrides of that type. The button is disabled when Folder Options is opened without a folder window (for example from Control Panel). Libraries use the library's own view.
- **Shortcut:** n/a
- **Mac:** In Settings > View, "Apply to Folders" acts on the **frontmost browser tab** (a weak reference captured when Settings opens or the key window changes). It is disabled when there is none, or for virtual locations. Confirmation via `NSAlert` with the same text (localised). Then `ViewStateStore.setTemplateDefault(type, state)` and `deleteOverrides(ofType:)`. Open tabs of that type refresh.
- **Design:** Show the target folder's name under the button ("Current folder: Documents (Documents template)"), since Mac Settings windows are not tied to a folder window. This is a clarity improvement.
- **Feasibility:** full
- **Priority:** P1

#### VIEW-075 — Reset Folders
- **Windows:** "Reset Folders" asks for confirmation ("Do you want to reset all folders of this type to their default view settings?"; wording from secondary sources) and restores the built-in defaults for the folder type, discarding per-folder settings of that type. Full reset of all bags is possible only via the registry.
- **Shortcut:** n/a
- **Mac:** Same flow. An extra advanced button, "Reset All Folder Views…", clears the whole store.
- **Design:** Destructive-style `NSAlert` (the "Reset" button is not the default; Cancel is).
- **Feasibility:** full
- **Priority:** P1

#### VIEW-076 — Global vs per-folder state
- **Windows:** **Per folder:** layout, icon size, sort, group, columns and widths, and the template. **Global:** navigation, details and preview pane visibility and widths, compact view, item check boxes, file name extensions, hidden items, status bar, and all Folder Options.
- **Shortcut:** n/a
- **Mac:** Global settings in `UserDefaults` (via `@AppStorage` / a `Settings` observable), broadcast to all windows through the Observation framework. Pane widths stay global (`NSSplitView.autosaveName`).
- **Design:** —
- **Feasibility:** full
- **Priority:** P0

#### VIEW-077 — Special folder default views
- **Windows:** This PC: Tiles grouped into "Folders" (Windows 10), "Devices and drives" and "Network locations". Recycle Bin: Details with Original Location / Date Deleted. Search results: Details with a Folder column (older versions used Content). Network: Large icons grouped by category. Home (Windows 11): Quick access, Favorites and Recent sections (see NAV).
- **Shortcut:** n/a
- **Mac:** Built-in templates for This Mac (volumes grouped "Devices and drives" / "Network locations"), Trash, Search results, Network, AirDrop (not a folder; NAV). Trash "Date Deleted" / "Original Location" need our own deletion journal (partial).
- **Design:** —
- **Feasibility:** partial (Trash metadata is limited on macOS)
- **Priority:** P1

---

### 7. View > Show toggles

#### VIEW-080 — Show > Navigation pane
- **Windows:** Windows 11: View > Show > Navigation pane. Windows 10 ribbon: View > Navigation pane dropdown (Navigation pane, Expand to open folder, Show all folders, Show libraries). The setting is global.
- **Shortcut:** Win none (Alt key tips) · Mac **⌃⌘S** (AppKit's standard `toggleSidebar(_:)`) with **⌥⌘S** as a hidden alias (Finder).
- **Mac:** `NSSplitViewController` with a sidebar `NSSplitViewItem(sidebarWithViewController:)`, `isCollapsed` bound to a global setting. Content in NAV.
- **Design:** Toolbar sidebar button (system `NSToolbarItem.Identifier.toggleSidebar`).
- **Feasibility:** full
- **Priority:** P0

#### VIEW-081 — Show > Details pane
- **Windows:** View > Show > Details pane (Windows 11 also has a "Details" button on the right of the command bar). **Alt+Shift+P** toggles it. It is mutually exclusive with the Preview pane (they share the right pane).
- **Shortcut:** Win Alt+Shift+P · Mac **⌥⇧⌘P** (no system conflict; mnemonic pairs with ⇧⌘P).
- **Mac:** Right `NSSplitViewItem(inspectorWithViewController:)` (macOS 14+ inspector item). A mode enum `rightPane: none | details | preview`. Content in PANE.
- **Design:** A toolbar button with the `info.circle` symbol for Details.
- **Feasibility:** full
- **Priority:** P0

#### VIEW-082 — Show > Preview pane
- **Windows:** View > Show > Preview pane. **Alt+P** toggles it. It shares the right pane with Details.
- **Shortcut:** Win Alt+P · Mac **⇧⌘P** (Finder's "Show Preview").
- **Mac:** Same inspector item, `rightPane = .preview`. Content in PANE (QLPreviewView).
- **Design:** A toolbar button with the `sidebar.right` or `eye` symbol.
- **Feasibility:** full
- **Priority:** P0

#### VIEW-083 — Show > Item check boxes
- **Windows:** View > Show > Item check boxes (the same as Folder Options "Use check boxes to select items"). It adds a check box to each item, shown on hover and for selected items. Details also gets a "select all" check box in the Name header. The setting is global. It is enabled by default on some touch devices, and users report it switching itself on in tablet posture.
- **Shortcut:** none
- **Mac:** See VIEW-191 for mechanics. A global setting.
- **Design:** Useful on the Mac for trackpad-only multi-selection. Default off.
- **Feasibility:** full
- **Priority:** P1

#### VIEW-084 — Show > File name extensions
- **Windows:** View > Show > File name extensions (the inverse of Folder Options "Hide extensions for known file types"). Default: extensions hidden. Global.
- **Shortcut:** none (Win) · Mac none by default (menu item), user-assignable.
- **Mac:** See VIEW-108 for the "known type" rule. Toggling updates every visible label immediately (re-render only, no re-enumeration).
- **Design:** —
- **Feasibility:** full
- **Priority:** P0

#### VIEW-085 — Show > Hidden items
- **Windows:** View > Show > Hidden items (= Folder Options "Show hidden files, folders, and drives"). Default off. Hidden items are shown ghosted (VIEW-140). Global.
- **Shortcut:** Win none · Mac **⇧⌘.** (the Finder convention, which Mac users know).
- **Mac:** Hidden = `URLResourceValues.isHidden` (a dot prefix or the `UF_HIDDEN` flag), plus hidden volumes (`skipHiddenVolumes`). Toggling re-filters without re-enumerating: keep hidden items in the model and filter at snapshot time.
- **Design:** —
- **Feasibility:** full
- **Priority:** P0

#### VIEW-086 — Hide selected items
- **Windows:** Windows 10 ribbon View > Show/hide > "Hide selected items" sets or clears the Hidden attribute on the selection. The button appears pressed when all selected items are hidden, and pressing it then unhides them. Windows 11 dropped the button; use Properties > Attributes > Hidden. Changing a folder may ask "Apply changes to this folder only" vs "…subfolders and files".
- **Shortcut:** none
- **Mac:** `var rv = URLResourceValues(); rv.isHidden = true; try url.setResourceValues(rv)`. This sets `UF_HIDDEN`; a dot-prefixed name stays hidden regardless. Offer "Hide Selected Items" / "Unhide Selected Items" in the View menu and the context menu. Recursive application uses `chflags -R hidden` semantics via `FileManager.enumerator` and should be undoable (register with `NSUndoManager`).
- **Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-087 — Status bar contents
- **Windows:** The left side shows "N items", "N items selected", or "1 item selected  12.0 KB" (the size appears when only files are selected; an adaptive 3-significant-digit format), plus sync state for cloud items ("Available on this device"; see PANE/cloud). The right side has the layout buttons (VIEW-013). "Show status bar" (default on) toggles it.
- **Shortcut:** Win none · Mac **⌘/** (Finder's "Show Status Bar").
- **Mac:** A bottom accessory view with `NSTextField` labels. The count is computed from the filtered snapshot. The selected size is a sum of `fileSizeKey` values, and when folders are included, the size appears only if "Calculate folder sizes" is on. Localised plurals via String Catalog plural variants ("1 item" / "%lld items"; de "1 Element" / "%lld Elemente").
- **Design:** Optionally show free space ("123 GB available", Finder-style) at the right. Setting, default on.
- **Feasibility:** full
- **Priority:** P0

---

### 8. Folder Options, General tab

#### VIEW-090 — Open File Explorer to
- **Windows:** Dropdown. Windows 11: **Home** (default), **This PC**, and (2023+) the signed-in **OneDrive** folder. Windows 10: Quick access (default) / This PC.
- **Shortcut:** n/a
- **Mac:** Setting "New windows open to:" with Home (the app's start page: Quick access + Recent), This Mac, the user's home folder, Desktop, Documents, Downloads, iCloud Drive (if present, `FileManager.url(forUbiquityContainerIdentifier:)` / `~/Library/Mobile Documents/com~apple~CloudDocs`), and "Other…" (an `NSOpenPanel` choosing a folder; stored as bookmark data). It applies to new windows and new tabs (TAB area may add a separate "new tab opens" setting).
- **Design:** Mirrors Finder's "New Finder windows show".
- **Feasibility:** full
- **Priority:** P0

#### VIEW-091 — Browse folders
- **Windows:** Radio: "Open each folder in the same window" (default) / "Open each folder in its own window".
- **Shortcut:** n/a (Ctrl+double-click opens in a new window, unverified; middle-click opens in a new tab in 2026 builds, see TAB)
- **Mac:** Setting. "Own window" mode opens `NSWindow` instances. A tab-first variant is optional: "Open folders in new tabs instead of windows" (Finder has "Open folders in tabs instead of new windows").
- **Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-092 — Click items as follows
- **Windows:** Radio: "Single-click to open an item (point to select)", with sub-radios "Underline icon titles consistent with my browser" / "Underline icon titles only when I point at them"; or "Double-click to open an item (single-click to select)" (**default**). In single-click mode, hovering selects after the hover time (about 400 ms, SPI_GETMOUSEHOVERTIME), clicking opens, the cursor becomes a hand, and titles underline.
- **Shortcut:** n/a
- **Mac:** Setting. Single-click mode: `NSTrackingArea` hover → after 400 ms select (⌘/⇧ hover extends like Windows: Ctrl+hover adds, Shift+hover ranges), and `mouseUp` without drag → open. Underline via `NSAttributedString.Key.underlineStyle`. Cursor `NSCursor.pointingHand`.
- **Design:** Rarely used on the Mac but required for parity. It must not break drag and rubber band: open only on a click without movement.
- **Feasibility:** full
- **Priority:** P1

#### VIEW-093 — Privacy: Show recently used files
- **Windows:** Check box (default on). Shows Recent files on Home / Quick access.
- **Shortcut:** n/a
- **Mac:** An app-owned recents store (the files opened via MacExplorer), optionally merged with Spotlight `kMDItemLastUsedDate` ≥ 30 days (NSMetadataQuery) to include files opened from other apps, a macOS advantage. Setting on/off (NAV owns the Home rendering).
- **Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-094 — Privacy: Show frequently used folders
- **Windows:** Check box (default on). Frequently used folders are auto-added to Quick access / Home.
- **Shortcut:** n/a
- **Mac:** An app-owned frecency store (visit count + recency) of navigated folders. Setting on/off.
- **Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-095 — Privacy: Show files from Office.com / account-based insights
- **Windows:** Check box "Show files from Office.com" (default on when signed in with a Microsoft account). Windows 11 23H2 (build 23481 and later) renamed it "Include account-based insights, recent, favorite, and recommended files". Later builds show a "Recommended" section for work/school accounts.
- **Shortcut:** n/a
- **Mac:** No Office.com equivalent. Map to "Include iCloud Drive recents" (iCloud files via `NSMetadataQuery` with `NSMetadataQueryUbiquitousDocumentsScope`), default on.
- **Design:** —
- **Feasibility:** partial (no Microsoft account integration)
- **Priority:** P2

#### VIEW-096 — Clear File Explorer history
- **Windows:** The "Clear" button next to "Clear File Explorer history" removes recent files, frequent folders, address bar history, and (Windows 11) Home recents. It does not unpin pinned items.
- **Shortcut:** n/a
- **Mac:** Clears the app's recents, frecency, typed-path history, the search history of the SRCH area, and the Back/Forward lists of closed tabs. Pinned Quick access items stay. No confirmation in Windows. Mac: no confirmation either, but the action is undoable within the session (optional).
- **Design:** A "Clear" button in Settings > General > Privacy.
- **Feasibility:** full
- **Priority:** P1

#### VIEW-097 — Folder Options dialog shell
- **Windows:** "Folder Options" (Windows 11 window title "Folder Options"; the menu entry is "Options") with tabs General, View and Search. Each tab has "Restore Defaults" (the View tab's button restores the Advanced settings list only; unverified). Buttons: OK / Cancel / Apply. It opens from "…" > Options (Windows 11), View > Options (Windows 10 ribbon), File > "Change folder and search options", or Control Panel ("File Explorer Options").
- **Shortcut:** Win none · Mac **⌘,** (Settings).
- **Mac:** A SwiftUI `Settings { TabView { GeneralSettingsView; ViewSettingsView; SearchSettingsView } }` scene. The View tab renders the Windows "Advanced settings" list as grouped `Form` sections ("Files and Folders", "Navigation Pane"), with check boxes and radio groups in the same order as Windows (VIEW-100…127) so Windows users recognise them. Changes apply **immediately** (Mac HIG, no OK/Cancel/Apply). "Restore Defaults" per tab asks for confirmation. Also a View menu item "Folder Options…" that opens Settings on the View tab.
- **Design:** Immediate apply is a deliberate Mac adaptation. Document it.
- **Feasibility:** full
- **Priority:** P0

---

### 9. Folder Options, View tab (Advanced settings, in Windows 11 order)

Windows 11 order (from a 2026 walkthrough): Always show icons, never thumbnails · Decrease space between items (compact view) · Display file icon on thumbnails · Display file size information in folder tips · Display the full path in the title bar · Hidden files and folders · Hide empty drives · Hide extensions for known file types · Hide folder merge conflicts · Hide protected operating system files · Launch folder windows in a separate process · Restore previous folder windows at logon · Show drive letters · Show encrypted or compressed NTFS files in color · Show pop-up description for folder and desktop items · Show preview handlers in preview pane · Show status bar · Show sync provider notifications · Use check boxes to select items · Use Sharing Wizard · When typing into list view; then under **Navigation pane**: Always show availability status · Expand to open folder · Show all folders · Show libraries · Show network · Show This PC.

#### VIEW-100 — Always show icons, never thumbnails
- **Windows:** Default **off**. When on, every item shows its type icon, with no thumbnails anywhere.
- **Mac:** A global flag checked by the thumbnail pipeline (VIEW-157). It also saves CPU/network on slow volumes. Consider an extra option "Show thumbnails on network volumes" (default on).
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-101 — Always show menus
- **Windows:** Windows 10: default off. It shows the classic menu bar (File, Edit, View, Tools, Help) permanently. It is not in the Windows 11 list above.
- **Mac:** The Mac menu bar is always present, so this is not applicable. Omit it from Settings.
- **Shortcut / Design:** —
- **Feasibility:** not-applicable (the macOS menu bar is always shown)
- **Priority:** P2

#### VIEW-102 — Decrease space between items (compact view)
- **Windows:** The same setting as View > Compact view (VIEW-012).
- **Mac:** Bound to the same `@AppStorage` key.
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-103 — Display file icon on thumbnails
- **Windows:** Default **on**. A small icon of the default app or type is drawn at the bottom-right of a thumbnail.
- **Mac:** Overlay `NSWorkspace.shared.icon(for: UTType)` (or the app icon from `NSWorkspace.urlForApplication(toOpen:)`) at 25 % of the thumbnail size, bottom-right, with a subtle shadow. Show it only for real thumbnails, never on plain icons.
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P2

#### VIEW-104 — Display file size information in folder tips
- **Windows:** Default **on**. Folder tooltips include the folder's total size (computed with a time limit).
- **Mac:** See VIEW-171. The flag enables the size computation in folder tips.
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P2

#### VIEW-105 — Display the full path in the title bar
- **Windows:** Default **off**. The window title (and taskbar entry) shows the full path instead of the folder name.
- **Mac:** `window.title = url.path` (or a tilde-abbreviated display path) vs the display name. Always set `window.representedURL` so the proxy icon and ⌘-click title path menu work. With tabs, `NSWindowTab.title` follows the same rule.
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P2

#### VIEW-106 — Hidden files and folders
- **Windows:** Radio: "Don't show hidden files, folders, or drives" (**default**) / "Show hidden files, folders, and drives". The same as View > Show > Hidden items.
- **Mac:** Bound to VIEW-085.
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P0

#### VIEW-107 — Hide empty drives
- **Windows:** Default **on**. Hides drives with no media (for example empty card-reader slots and optical drives) in This PC and the navigation pane.
- **Mac:** macOS does not mount media-less devices, so they are normally invisible. With the option off, list media-less whole disks from DiskArbitration (`DASessionCreate`, `DARegisterDiskAppearedCallback`, `kDADiskDescriptionMediaSizeKey == 0` or `kDADiskDescriptionMediaRemovableKey` with no volume) as disabled "No media" entries. Also treat zero-byte volumes as "empty".
- **Shortcut / Design:** —
- **Feasibility:** partial (macOS rarely exposes empty drives)
- **Priority:** P2

#### VIEW-108 — Hide extensions for known file types
- **Windows:** Default **on**. An extension is hidden when the type is registered (a ProgID exists). Some types always show (`AlwaysShowExt`) and some never show (`NeverShowExt`; .lnk and .url are always hidden). Rename edits only the base name when the extension is hidden (OPS area).
- **Mac:** Rule: hide the extension when `UTType(filenameExtension: ext)` is a declared, non-dynamic type (`!type.isDynamic`) **and** some app can open it (`NSWorkspace.shared.urlForApplication(toOpen: url) != nil`). Never show `.app` (Finder behaviour) or alias files (no extension). Always show extensions for double extensions such as `file.pdf.exe`-like cases (a security consideration: show when the base name itself ends in a known extension; unverified whether Windows does this). Per-file hidden-extension flag (`hasHiddenExtensionKey`): in "hide known" mode honour it too (Finder parity). In "show all" mode ignore it.
- **Shortcut / Design:** Consistent with VIEW-084.
- **Feasibility:** full
- **Priority:** P0

#### VIEW-109 — Hide folder merge conflicts
- **Windows:** Default **on**. When copying or moving a folder onto an existing folder of the same name, Windows merges silently and asks only about conflicting files. When off, a "Confirm Folder Replace" dialog asks whether to merge ("This destination already contains a folder named '…'. If any files have the same names, you will be asked whether you want to replace those files. Do you still want to merge this folder…"; approximate text) with "Do this for all current items" and Yes/No/Cancel.
- **Mac:** The flag is consumed by the OPS copy engine. **Critical difference:** Finder replaces a folder wholesale by default, while MacExplorer must merge by default (Windows semantics). The VIEW area only owns the setting.
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-110 — Hide protected operating system files (Recommended)
- **Windows:** Default **on**. Hides items with both the Hidden and System attributes even when hidden items are shown. Unchecking shows a warning: "You have chosen to display protected operating system files (files labeled System and Hidden) in File Explorer. These files are required to start and run Windows. Deleting or editing them can make your computer inoperable. Are you sure you want to display these files?" (Yes/No; approximate wording).
- **Mac:** "Protected" = any of: the `SF_RESTRICTED` flag (SIP; `stat.st_flags & SF_RESTRICTED`), the `com.apple.rootless` xattr, paths on the sealed system volume (`/System`, `/usr` excluding `/usr/local`, `/bin`, `/sbin`), and well-known metadata files (`.DS_Store`, `.localized`, `.fseventsd`, `.Spotlight-V100`, `.DocumentRevisions-V100`, `.TemporaryItems`, `.Trashes`, `.VolumeIcon.icns`, `Icon\r`, `._*` AppleDouble files, `.com.apple.timemachine.donotpresent`). They are shown only when both options allow. Warning via `NSAlert` with Mac-adapted wording ("…required to start and run macOS…").
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-111 — Launch folder windows in a separate process
- **Windows:** Default **off**. Each window runs in its own explorer.exe process for stability.
- **Mac:** All windows share one app process. Crash isolation is instead provided by running thumbnail/metadata work out of process (QuickLook is already out of process, and an optional XPC service can handle archive handling). Omit the option.
- **Shortcut / Design:** —
- **Feasibility:** not-applicable (architecture; stability comes from XPC isolation instead)
- **Priority:** P2

#### VIEW-112 — Restore previous folder windows at logon
- **Windows:** Default **off**. Reopens the windows (and, in Windows 11, tabs) that were open at sign-out.
- **Mac:** Setting "Reopen windows and tabs at login": register a login item with `SMAppService.mainApp.register()`. Use AppKit state restoration (`NSWindowRestoration`, `restorable = true`, `encodeRestorableState`). Honour or override the system "Close windows when quitting an application" (`NSQuitAlwaysKeepsWindows`) via our own flag. The app should always restore on relaunch after a crash.
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-113 — Show drive letters
- **Windows:** Default **on**. Shows "Local Disk (C:)" vs "Local Disk".
- **Mac:** No drive letters. Map to "Show volume identifiers": append the BSD name ("Macintosh HD (disk3s1)") from `DADiskGetBSDName` or `volumeURLForRemountingKey` for network volumes. Default off.
- **Shortcut / Design:** —
- **Feasibility:** partial (no drive letters on macOS; mapped to BSD device names)
- **Priority:** P2

#### VIEW-114 — Show encrypted or compressed NTFS files in color
- **Windows:** Default **off**. When on, EFS-encrypted items are shown in **green** and NTFS-compressed items in **blue**.
- **Mac:** Compressed: APFS/HFS+ transparent compression (`stat.st_flags & UF_COMPRESSED`) → `systemBlue` label. Encrypted: macOS has no per-file user encryption, so map to encrypted disk images (`.dmg`/`.sparsebundle` with encryption, detected lazily via `hdiutil isencrypted`) and password-protected PDFs (`PDFDocument.isEncrypted`) → `systemGreen`. Default off.
- **Shortcut / Design:** Keep the colours distinguishable in dark mode (use system colours).
- **Feasibility:** partial (no per-file encryption on macOS)
- **Priority:** P2

#### VIEW-115 — Show pop-up description for folder and desktop items
- **Windows:** Default **on**. Enables info tips on hover (VIEW-170ff.).
- **Mac:** A global flag gating the tooltip system.
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-116 — Show preview handlers in preview pane
- **Windows:** Default **on**. When off, the preview pane shows only a large icon or thumbnail instead of rich previews.
- **Mac:** When off, the PANE area shows `QLThumbnailGenerator` output (or an icon) instead of `QLPreviewView`.
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-117 — Show status bar
- **Windows:** Default **on**.
- **Mac:** Bound to VIEW-087 (⌘/).
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P0

#### VIEW-118 — Show sync provider notifications
- **Windows:** Default **on**. Shows banners from sync providers (OneDrive promotions) inside Explorer.
- **Mac:** No equivalent. Could surface iCloud/File Provider errors as an inline banner (always on, not a promotion). Omit the option.
- **Shortcut / Design:** —
- **Feasibility:** not-applicable (advertising banners from OneDrive)
- **Priority:** P2

#### VIEW-119 — Use check boxes to select items
- **Windows:** Default **off** (on for some touch devices). The same as View > Show > Item check boxes.
- **Mac:** Bound to VIEW-083 / VIEW-191.
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-120 — Use Sharing Wizard (Recommended)
- **Windows:** Default **on**. Simplifies the "Give access to" / Sharing tab UI versus advanced NTFS permission sharing.
- **Mac:** macOS file sharing is configured in System Settings > General > Sharing, and permissions in Get Info. Omit the option (the PROP area may deep-link to `x-apple.systempreferences:com.apple.Sharing-Settings.extension`).
- **Shortcut / Design:** —
- **Feasibility:** not-applicable (no Windows sharing wizard concept)
- **Priority:** P2

#### VIEW-121 — When typing into list view
- **Windows:** Radio: "Automatically type into the Search Box" / "Select the typed item in the view" (**default**).
- **Mac:** Default: type-select (VIEW-187). Alternative: forward printable keystrokes to the toolbar `NSSearchField` (make it first responder and re-post the event with `window.makeFirstResponder(searchField)` + `searchField.currentEditor()?.insertText(_:)`).
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-122 — Navigation pane: Always show availability status
- **Windows:** Default **off**. When on, cloud state icons (cloud / check) are always shown in the navigation pane, not only on hover. (One source claims the default is on, so this is unverified.)
- **Mac:** Status from `ubiquitousItemDownloadingStatusKey` and File Provider (NSFileProviderManager is not needed; resource values suffice). The NAV area renders it. This is just the flag.
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P2

#### VIEW-123 — Navigation pane: Expand to open folder
- **Windows:** Default **off**. The tree auto-expands and selects the current folder. Ctrl+Shift+E does it once.
- **Mac:** Flag consumed by NAV (`NSOutlineView.expandItem` along the path + `scrollRowToVisible`).
- **Shortcut / Design:** Win Ctrl+Shift+E (NAV).
- **Feasibility:** full
- **Priority:** P1

#### VIEW-124 — Navigation pane: Show all folders
- **Windows:** Default **off**. The tree becomes a single hierarchy rooted at Desktop (containing the user folder, This PC, Libraries, Network, Control Panel, Recycle Bin).
- **Mac:** Map to a single tree rooted at "Desktop" containing Home, This Mac, Network and Trash. The NAV area decides. This is the flag.
- **Shortcut / Design:** —
- **Feasibility:** partial (no Control Panel; different namespace)
- **Priority:** P2

#### VIEW-125 — Navigation pane: Show libraries
- **Windows:** Default **off** (Windows 10/11). Shows Libraries (Documents, Music, Pictures, Videos, Camera Roll, Saved Pictures).
- **Mac:** Only if NAV implements virtual libraries (aggregated folders). Otherwise hide the option.
- **Shortcut / Design:** —
- **Feasibility:** partial (macOS has no libraries)
- **Priority:** P2

#### VIEW-126 — Navigation pane: Show network
- **Windows:** Default **on**. Shows the Network node.
- **Mac:** Flag for the NAV "Network" node (NWBrowser/Bonjour browsing lives in NAV/NET).
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-127 — Navigation pane: Show This PC
- **Windows:** Default **on** (Windows 11). Shows the This PC node.
- **Mac:** Flag for the "This Mac" node.
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-128 — Keep all legacy options
- **Windows:** Build 23481 (June 2023, Dev) removed "Hide folder merge conflicts", "Always show icons, never thumbnails", "Display file icon on thumbnails", "Display file size information in folder tips", "Hide protected operating system files", "Show drive letters", "Show pop-up description for folder and desktop items", "Show encrypted or compressed NTFS files in color" and "Use Sharing Wizard". After community backlash, build 23486 restored them, and they remain in current Windows 11.
- **Mac:** Implement all applicable options (VIEW-100…127). Mark the not-applicable ones in the documentation instead of silently omitting them.
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P1

---

### 10. Folder Options, Search tab

The Search tab options are owned by the SRCH area. This section records them so the Folder Options surface is complete.

#### VIEW-135 — Don't use the index when searching in file folders for system files
- **Windows:** Heading "How to search". Check box: "Don't use the index when searching in file folders for system files (searches might take longer)". Default **off**.
- **Mac:** Setting "Don't use Spotlight when searching system folders". When on, searches in `/System`, `/Library` and `/usr` use direct enumeration instead of `NSMetadataQuery`.
- **Feasibility:** full
- **Priority:** P2

#### VIEW-136 — Include system directories
- **Windows:** Heading "When searching non-indexed locations". Check box: "Include system directories". Default **on**.
- **Mac:** Whether direct-enumeration search descends into protected/system directories (VIEW-110 set).
- **Feasibility:** full
- **Priority:** P2

#### VIEW-137 — Include compressed files (ZIP, CAB...)
- **Windows:** Check box, default **off**. Searches inside archives.
- **Mac:** When on, list archive members (libarchive via `bsdtar -tf` Process, or `ditto`-free zip reading with `Compression`/a zip reader) and match names.
- **Feasibility:** full
- **Priority:** P2

#### VIEW-138 — Always search file names and contents (this might take several minutes)
- **Windows:** Check box, default **off**. In non-indexed locations, also scans file contents.
- **Mac:** Spotlight `kMDItemTextContent` for indexed volumes. For non-indexed ones, stream-read text-like files (UTType `.text`) with a size cap, and use `PDFDocument.string` for PDFs.
- **Feasibility:** full
- **Priority:** P2

(The Search tab also has "Restore Defaults".)

---

### 11. Visual states

#### VIEW-140 — Hidden items drawn semi-transparent
- **Windows:** When hidden items are shown, their icons are drawn ghosted (about 50 % opacity). Protected OS files look the same.
- **Mac:** `imageView.alphaValue = 0.5`. Also dim the label (`secondaryLabelColor`, the Finder look) as a readability-safe signal. With "Increase contrast" (`NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast`) keep the icon at 0.6 and add an `eye.slash` mini-badge so the state stays perceivable.
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P0

#### VIEW-141 — Cut items drawn semi-transparent
- **Windows:** After Ctrl+X, the cut items are drawn ghosted (like hidden items) until they are pasted (moved), or until the clipboard is replaced by another copy/cut. Pressing Esc does not cancel the cut (unverified). The ghosting shows in every window displaying those items.
- **Shortcut:** Win Ctrl+X · Mac ⌘X (CLIP area)
- **Mac:** The CLIP area publishes `cutSet: Set<FileID>` on a shared observable. Views observe it and apply alpha 0.5. Clear it when `NSPasteboard.general.changeCount` changes to a value not produced by us (poll the changeCount on app activation and every 0.5 s while active, since there is no pasteboard change notification).
- **Design:** Essential for the user's key requirement (⌘X/⌘V).
- **Feasibility:** full
- **Priority:** P0

#### VIEW-142 — Selection highlight (active / inactive)
- **Windows:** Windows 11 draws selected items with a light accent-tinted fill and a rounded rectangle (a Details row spans the full width). When the window or view loses focus, the selection turns grey. Selected + hover is slightly darker.
- **Mac:** Native: `NSTableRowView` emphasized selection uses `selectedContentBackgroundColor` (accent) with white text when the table is first responder in the key window, and `unemphasizedSelectedContentBackgroundColor` otherwise. Collection items: a rounded-rect background behind the icon and a pill behind the label (Finder icon view).
- **Design:** Use the Mac look, not the Windows look. This is the core "Mac design" adaptation.
- **Feasibility:** full
- **Priority:** P0

#### VIEW-143 — Hover highlight (hot tracking)
- **Windows:** Hovering an item draws a light highlight (subtle fill). In single-click mode it also underlines the name and selects after the hover delay (VIEW-092).
- **Mac:** An `NSTrackingArea` (`.mouseEnteredAndExited`, `.activeInKeyWindow`) per row or item view. Hover fill `NSColor.quaternaryLabelColor.withAlphaComponent(0.5)` or `controlAccentColor` at 10 %. Setting "Highlight items on hover" (default on for parity; Finder has no hover).
- **Design:** Subtle, not animated. Suppressed during scrolling.
- **Feasibility:** full
- **Priority:** P1

#### VIEW-144 — Keyboard focus rectangle
- **Windows:** The focused item (keyboard cursor) has a focus rectangle, drawn once keyboard cues are active. It can sit on an unselected item after Ctrl+arrow (VIEW-186).
- **Mac:** AppKit tables have no separate "focused row" concept. Implement a `focusedItemID` in the view model and draw a 2 pt `keyboardFocusIndicatorColor` rounded rect (the `NSFocusRingType` look) around the focused row or item when it differs from the selection, or always while the view is first responder and the last interaction was the keyboard. Accessibility: expose it as `accessibilityFocused`.
- **Design:** Mac focus-ring style.
- **Feasibility:** full
- **Priority:** P1

#### VIEW-145 — Drop-target highlight
- **Windows:** While dragging over a folder item, the folder highlights (the hover style) and a tooltip shows "Move to X" / "Copy to X" / "Create link in X". Hovering a folder during a drag does not spring-open it (Explorer has no spring-loaded folders), except that tree nodes in the navigation pane expand on hover.
- **Mac:** `NSTableView.setDropRow(_:dropOperation: .on)` highlight and `NSCollectionView` drop highlight. Operation text is shown via `NSDraggingInfo` badges (the DnD area owns semantics). Spring-loaded folders (a Finder habit) are an option, default off for parity (`NSSpringLoadingDestination`).
- **Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-146 — Dark mode, accent color, accessibility contrast
- **Windows:** Explorer follows the Windows light/dark app mode and accent colour, and supports contrast themes.
- **Mac:** Use semantic `NSColor`s only. React to `effectiveAppearance` changes. Honour Reduce Transparency, Increase Contrast and Differentiate Without Colour (adds badges wherever colour carries meaning, e.g. VIEW-114). Honour the macOS 26 Liquid Glass toolbar materials automatically through standard toolbar APIs.
- **Design:** —
- **Feasibility:** full
- **Priority:** P0

---

### 12. Thumbnails and icons

#### VIEW-150 — File type icons
- **Windows:** Per-type icons from the registered handler at 16/32/48/96/256 px. App icons come from executables. Folder icons: a plain folder, or a folder with a content preview (VIEW-155).
- **Mac:** `NSWorkspace.shared.icon(forFile:)` for items that may carry custom icons (apps, folders with custom icons, `.icns` resource). `NSWorkspace.shared.icon(for: UTType)` for plain documents, cached by type to avoid per-file costs. Draw at the exact point size (these are multi-representation NSImages).
- **Shortcut / Design:** macOS 26 icon styles (light/dark/tinted/clear) are applied automatically by the system for app icons.
- **Feasibility:** full
- **Priority:** P0

#### VIEW-151 — Image thumbnails
- **Windows:** JPEG, PNG, GIF, BMP, TIFF, ICO, HEIC/HEIF/AVIF/WebP (with extensions), and RAW (via codecs) in Medium and larger layouts, Tiles and Content. The aspect ratio is preserved and fitted in a square. EXIF orientation is honoured.
- **Mac:** `QLThumbnailGenerator.shared.generateBestRepresentation(for: QLThumbnailGenerator.Request(fileAt:size:scale:representationTypes:.thumbnail))`. It supports everything ImageIO supports (HEIC, AVIF, WebP, RAW, PSD, SVG since macOS 13 via QL) and honours orientation. Fallback: `CGImageSourceCreateThumbnailAtIndex` with `kCGImageSourceCreateThumbnailFromImageIfAbsent` and `kCGImageSourceThumbnailMaxPixelSize`.
- **Shortcut / Design:** Optional `iconMode = true` gives Finder-style page borders and shadows. Default off for images (Windows shows the bare image).
- **Feasibility:** full
- **Priority:** P0

#### VIEW-152 — Video thumbnails
- **Windows:** A frame from the video (a cover-art stream if present). Windows 7 drew film-strip borders; later versions show a plain frame (unverified for Windows 11). Thumbnails do not appear for some codecs without extensions. 2025 builds fixed missing thumbnails for videos with certain EXIF metadata.
- **Mac:** QLThumbnailGenerator (uses AVFoundation). Fallback `AVAssetImageGenerator.image(at: CMTime(seconds: min(10 % of duration, 3), …))` with `appliesPreferredTrackTransform = true`. Formats AVFoundation cannot decode (MKV, WebM without plug-ins) get a type icon.
- **Shortcut / Design:** Optional duration badge ("3:12") at the bottom-right in large layouts, a small Mac-style improvement (off by default).
- **Feasibility:** full
- **Priority:** P0

#### VIEW-153 — PDF and document thumbnails
- **Windows:** PDF first-page thumbnails (built in since Windows 10/11 via a handler). Office documents show a thumbnail if saved with "Save thumbnail" (embedded). Text files show the type icon.
- **Mac:** QLThumbnailGenerator renders PDF (first page), Pages/Numbers/Keynote (embedded QuickLook previews), Office files (built-in QL support renders the first page), RTF, plain text (a text-page thumbnail in `iconMode`), HTML, and fonts. Fallback for PDF: `PDFDocument(url:).page(at:0).thumbnail(of:for:)`.
- **Shortcut / Design:** Documents look best with `iconMode = true` (page curl and border).
- **Feasibility:** full
- **Priority:** P0

#### VIEW-154 — Other thumbnail formats
- **Windows:** Fonts (sample glyphs), 3D models (3MF/STL/FBX/GLB via 3D Viewer handlers), audio (embedded album art), .lnk (target icon), .url (site icon), .exe (embedded icon), zipped folders (a folder icon with a zipper), and custom handlers (IThumbnailProvider).
- **Mac:** Fonts, USDZ/Reality/3D (QL renders USDZ/OBJ/STL through SceneKit/RealityKit QL), audio album art (QL; AVFoundation `commonKeyArtwork` fallback), `.webloc` (link icon), .app (bundle icon), archives (type icon), and third-party QuickLook Thumbnail Extensions (QLThumbnailProvider) installed on the system automatically. EXE/LNK: type icons only.
- **Shortcut / Design:** —
- **Feasibility:** partial (Windows-specific formats such as .exe icons and .lnk targets have no system thumbnailer on macOS; could be parsed manually later)
- **Priority:** P1

#### VIEW-155 — Folder thumbnails with contents preview
- **Windows:** In Medium+ layouts a folder icon shows previews of files inside (one or two documents/images peeking out of an open folder, Windows 10). Windows 11 initially shipped plain folders and restored content previews in a later update (details unverified). If the folder contains a `folder.jpg` or a picture chosen in Customize (VIEW-156), that picture is used.
- **Mac:** A compositor: take up to 2 image/PDF/document children (skipping hidden ones; `FileManager.contentsOfDirectory` with a short time budget, first-N by name). Get their QL thumbnails at a small size. Draw them over a folder "back" and under a folder "front" layer derived from the system folder icon (`NSWorkspace.shared.icon(for: .folder)`, split into two layers by drawing it twice with masks), or use a simpler "badge-style" preview inside the folder face. Cache it, invalidated by the folder's FSEvents. Setting: "Show previews of folder contents" (default on).
- **Shortcut / Design:** Must still look like a native macOS folder (blue folder with a preview), not a Windows manila folder.
- **Feasibility:** full
- **Priority:** P1

#### VIEW-156 — Custom folder picture and folder icon
- **Windows:** Properties > Customize: "Folder pictures" ("Choose File…", "Restore Default") sets the preview image. "Folder icons" ("Change Icon…") sets a custom icon. Both are stored in desktop.ini.
- **Mac:** Custom icon: `NSWorkspace.shared.setIcon(_:forFile:options:)`, which is Finder-compatible (it writes `Icon\r` / a resource fork). Folder picture: store in the app DB (not visible to Finder) and use it in VIEW-155. Owned by the PROP area; VIEW renders it.
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P2

#### VIEW-157 — Thumbnail pipeline, cache and placeholders
- **Windows:** Thumbnails are generated asynchronously. The type icon shows until the thumbnail is ready. The cache lives in `thumbcache_*.db` (cleared by Disk Cleanup "Thumbnails"). Thumbnails refresh when the file changes.
- **Mac:** A `ThumbnailService` actor. Requests are prioritised by visibility (`prefetchItemsAt` for collection views, visible rows for tables) and cancelled when items scroll away (`QLThumbnailGenerator.cancel(_:)`). Concurrency is capped at CPU count or 4 for network volumes. In-memory `NSCache` keyed by (fileID, contentModificationDate, pointSize, scale), plus an optional on-disk cache in `~/Library/Caches/<bundle>/Thumbnails` (HEIC files with an LRU cap, 500 MB default). Settings button "Clear Thumbnail Cache". Crossfade from icon to thumbnail (0.15 s, disabled with Reduce Motion).
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P0

#### VIEW-158 — Thumbnails on network, removable and cloud locations
- **Windows:** Thumbnails are generated for network shares too (can be slow; Group Policy can turn them off for network folders). Cloud placeholder files (OneDrive online-only) show thumbnails supplied by the provider without downloading.
- **Mac:** Network volumes (`volumeIsLocalKey == false`) get lower concurrency and an optional "Show thumbnails on network volumes" setting. iCloud/File Provider files that are not downloaded (`ubiquitousItemDownloadingStatus == .notDownloaded`) must **not** trigger a download: QL uses provider thumbnails where available (`NSFileProviderThumbnailing` on the provider side). Otherwise show the icon. Removable volumes: normal. TCC: reading thumbnails in Desktop/Documents/Downloads, removable and network volumes needs the corresponding TCC consent (non-sandboxed apps get per-folder prompts, or Full Disk Access).
- **Shortcut / Design:** —
- **Feasibility:** partial (depends on the provider supplying thumbnails for evicted cloud files)
- **Priority:** P1

#### VIEW-159 — 3D model thumbnails (STL, 3MF)
- **Windows:** 3D Viewer and 3D Builder (or PowerToys for STL) install thumbnail handlers that draw the model; slicers store a picture of the plate in the 3MF package.
- **Mac:** Probed on macOS 27.2 with generated cubes: `QLThumbnailGenerator` has no thumbnail for 3MF (error 102), `MDLAsset.canImportFileExtension("3mf")` is false and RealityKit has no importer. For STL Quick Look draws a flat grey front view (1.5 s for the first one) and Model I/O loads the mesh. So both formats need own readers (STL is trivial, 3MF is a ZIP with XML) and an own renderer.
- **Shortcut / Design:** Transparent background, no page border, the same view as the preview pane.
- **Feasibility:** full
- **Priority:** P1

---

### 13. Overlay icons

#### VIEW-160 — Shortcut arrow overlay
- **Windows:** A small curved arrow at the bottom-left of shortcut (.lnk) and symbolic-link icons.
- **Mac:** Aliases (`isAliasFileKey`) and symlinks (`isSymbolicLinkKey`): draw the system alias badge. `NSWorkspace.icon(forFile:)` already includes the badge for aliases. For symlinks, composite the arrow badge (the "AliasBadgeIcon" from `/System/Library/CoreServices/CoreTypes.bundle` is private, so bundle our own SF Symbol-based arrow `arrow.up.right` in a white rounded square).
- **Shortcut / Design:** Mac users know the alias arrow. Use the Mac style.
- **Feasibility:** full
- **Priority:** P0

#### VIEW-161 — Sync / availability status overlays and the Status column
- **Windows:** OneDrive and other cloud providers: blue cloud (online-only), green check outline (locally available), solid green check (always keep on this device), blue sync arrows (syncing), red X (error), and a people icon (shared). They appear in the "Status" column in Details and as overlays in icon layouts.
- **Mac:** iCloud Drive and File Provider domains: `ubiquitousItemDownloadingStatusKey` (.notDownloaded → cloud, .downloaded / .current → check), `ubiquitousItemIsDownloadingKey` / `ubiquitousItemIsUploadingKey` (sync arrows), `ubiquitousItemDownloadingErrorKey` / `ubiquitousItemUploadingErrorKey` (error), `ubiquitousItemIsSharedKey` (people). Observe with `NSMetadataQuery` (ubiquitous scope) or re-query resource values on FSEvents. A "Status" column shows the symbol with an accessibility label.
- **Shortcut / Design:** Use the SF Symbols Finder uses (`icloud`, `icloud.and.arrow.down`, `checkmark.circle`, `exclamationmark.icloud`, `person.2`).
- **Feasibility:** partial (third-party providers expose varying detail; "always keep on this device" maps to `ubiquitousItemIsPinned`/"Keep Downloaded" only on recent macOS versions)
- **Priority:** P1

#### VIEW-162 — Shared overlay
- **Windows:** A two-people overlay for items shared (OneDrive sharing, or folders shared on the network in older versions). The status bar shows "State: Shared".
- **Mac:** iCloud shared items → `ubiquitousItemIsSharedKey`. Folders shared via macOS File Sharing: read share points (`sharing -l` via Process, parsed and cached) and badge them.
- **Shortcut / Design:** —
- **Feasibility:** partial
- **Priority:** P2

#### VIEW-163 — Lock / encrypted / compressed overlays
- **Windows:** A padlock overlay on EFS-encrypted files (Windows 10/11). A blue double-arrow overlay on NTFS-compressed files (unverified for Windows 11).
- **Mac:** Locked files (`isUserImmutableKey` / uchg) → lock badge (Finder shows a lock too). Compressed (UF_COMPRESSED) → no badge by default (it is common on macOS system files), only colour when VIEW-114 is on. Encrypted DMGs → lock badge.
- **Shortcut / Design:** —
- **Feasibility:** partial (no per-file encryption)
- **Priority:** P2

#### VIEW-164 — Mac-specific badges
- **Windows:** n/a. Windows shows a "blocked" state only in Properties ("This file came from another computer…").
- **Mac:** An optional badge for quarantined files (`com.apple.quarantine` xattr via `getxattr`; kMDItemWhereFroms), a broken alias/symlink badge (the target is missing), and Finder tag dots (VIEW-210).
- **Shortcut / Design:** All optional. Quarantine badge off by default.
- **Feasibility:** full
- **Priority:** P2

#### VIEW-165 — Overlay priority rules
- **Windows:** Windows shows at most one overlay from the icon-overlay handler slots (limited to 15 registered handlers system-wide), with priority by handler order. Cloud status moved to the Status column to avoid conflicts.
- **Mac:** Our own positions: bottom-left = link/alias arrow, bottom-right = cloud/sync status, top-right = lock, top-left = check box (VIEW-191). Several can coexist, since there is no 15-handler limit.
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P1

---

### 14. Info tips

#### VIEW-170 — File info tips
- **Windows:** Hovering an item (when "Show pop-up description…" is on) shows a tooltip after the hover delay with type-specific properties (`PropList.InfoTip`). Typical: "Type: Text Document / Size: 1.23 KB / Date modified: 25.09.2026 14:03". Images: "Item type: PNG File / Dimensions: 1920 x 1080 / Size: 245 KB". Music: artist, album, length. Videos: length, frame size.
- **Mac:** A custom tooltip panel (a borderless `NSPanel` with `NSVisualEffectView` / tooltip styling) rather than `NSView.toolTip`, so values can load asynchronously. Delay `NSEvent.doubleClickInterval`-ish (≈ 0.5 s, matching the system tooltip). Per-UTType `InfoTipProperties`. Hidden on scroll, key press or mouse-down.
- **Shortcut / Design:** Plain-text multi-line, localised labels.
- **Feasibility:** full
- **Priority:** P1

#### VIEW-171 — Folder info tips
- **Windows:** "Date created: … / Size: 12.3 MB / Folders: A, B, C / Files: x.txt, y.txt, …". It lists names of the first few subfolders and files. The size appears only with VIEW-104 on and is computed within a time limit. An empty folder shows "Empty folder" (wording unverified).
- **Mac:** An async enumerator with a 1.5 s budget. If the budget runs out, show "Size: more than 12.3 MB" (improvement: say "at least"). The first 3–5 names, sorted naturally.
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-172 — Drive info tips
- **Windows:** "Space free: 123 GB / Total size: 500 GB".
- **Mac:** From the volume keys in VIEW-017.
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P2

#### VIEW-173 — Truncated-name tooltip
- **Windows:** A truncated label in any layout shows the full name in a tooltip (in-place expansion in Details).
- **Mac:** `NSTableView` "expansion tooltips" (`tableView(_:shouldShowCellExpansionFor:row:)` → true) for Details. Custom for collection layouts. When the info tip is on, the full name is its first line.
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P1

---

### 15. Selection mechanics

#### VIEW-180 — Click / click on empty space
- **Windows:** A click selects the item and deselects the others, and sets the anchor and focus. A click on empty space deselects all (focus stays). In Details (full-row select) a click anywhere on the row selects it. A click on the name of an already selected single item after a pause starts rename (OPS).
- **Mac:** Native NSTableView/NSCollectionView behaviour, plus `allowsEmptySelection = true`. Slow-click rename is handled in OPS (Finder has the same gesture).
- **Shortcut:** click
- **Design:** —
- **Feasibility:** full
- **Priority:** P0

#### VIEW-181 — Ctrl+click toggle
- **Windows:** Ctrl+click toggles an item's selection without affecting others, and moves the focus and anchor.
- **Shortcut:** Win Ctrl+click · Mac **⌘-click** (⌃-click is a secondary click on the Mac).
- **Mac:** Native (`NSTableView` / `NSCollectionView` handle ⌘-click).
- **Design:** —
- **Feasibility:** full
- **Priority:** P0

#### VIEW-182 — Shift+click range, Ctrl+Shift+click
- **Windows:** Shift+click selects from the anchor to the clicked item, replacing the selection. Ctrl+Shift+click adds that range to the existing selection. In grid layouts the range follows the visual order (reading order).
- **Shortcut:** Win Shift+click, Ctrl+Shift+click · Mac ⇧-click, ⌘⇧-click
- **Mac:** Native for ⇧-click. ⌘⇧-click additive range needs custom handling in `mouseDown` (NSTableView treats ⌘⇧ like ⇧), so override `selectRowIndexes(_:byExtendingSelection:)` through a delegate. Keep an explicit `anchorID` in the view model.
- **Design:** —
- **Feasibility:** full
- **Priority:** P0

#### VIEW-183 — Rubber-band (marquee) selection
- **Windows:** Dragging from empty space draws a translucent accent rectangle that selects intersecting items live. Ctrl+drag toggles/adds to the existing selection, Shift+drag extends (unverified). In Details the drag can start from blank areas of rows (outside the name text) or from the empty region below. The view auto-scrolls near the edges.
- **Shortcut:** drag · Mac drag, ⌘-drag (add/toggle), ⇧-drag (extend)
- **Mac:** `NSCollectionView` supports rubber-band selection natively when `isSelectable` and `allowsMultipleSelection` are set. `NSTableView` does not draw a marquee (it selects contiguous rows by dragging), so implement a marquee overlay layer on the table's document view: hit-test rows with `rows(in:)` and support autoscroll via `autoscroll(with:)` in a timer. A drag that starts on a selected row's content starts a file drag instead (DnD area).
- **Design:** Mac marquee style (`selectedContentBackgroundColor` at 20 % with a 1 pt border).
- **Feasibility:** full
- **Priority:** P0

#### VIEW-184 — Keyboard navigation per layout
- **Windows:** Arrows move focus and selection. In grids, Left/Right move within a row and Up/Down move by row. In List (column-major), Up/Down stay within a column and Left/Right jump columns. Home/End go to the first/last item, PgUp/PgDn move by a page. Microsoft lists Home/End as "scroll to the top/bottom". Enter opens the selection (VIEW-195), Backspace/Alt+Left goes back (NAV), F2 renames (OPS).
- **Shortcut:** Win arrows/Home/End/PgUp/PgDn · Mac the same keys (fn+← / fn+→ on laptops = Home/End, fn+↑/↓ = PgUp/PgDn). Mac conventions also: ⌘↑ parent, ⌘↓ open (NAV).
- **Mac:** Override `moveUp/moveDown/moveLeft/moveRight/scrollToBeginningOfDocument/scrollPageDown…` responder actions in the custom layouts, with `NSCollectionView` delegate selection. List layout: custom mapping.
- **Design:** Home/End should move the selection, not just scroll (Windows behaviour differs from Mac text views; document it).
- **Feasibility:** full
- **Priority:** P0

#### VIEW-185 — Shift+arrow range extension and anchor
- **Windows:** Shift+arrow / Shift+Home/End/PgUp/PgDn extend the selection from the anchor to the new focus.
- **Shortcut:** Win Shift+arrows · Mac ⇧+arrows
- **Mac:** Native in NSTableView. Custom in collection layouts (anchor + focus model).
- **Design:** —
- **Feasibility:** full
- **Priority:** P0

#### VIEW-186 — Ctrl+arrow focus-only move and Ctrl+Space
- **Windows:** Ctrl+arrows move the focus rectangle without changing the selection. Ctrl+Space toggles the focused item's selection, which allows non-contiguous keyboard selection (Microsoft: "Ctrl+Arrow key (to move to an item)+Spacebar – Select multiple individual items"). Space alone selects the focused item.
- **Shortcut:** Win Ctrl+arrows, Ctrl+Space · Mac **⌥+arrows** (⌃+arrows are Mission Control / Spaces) and **⌥Space** (⌃Space switches input source, ⌃⌘Space opens the Character Viewer). Plain Space stays Quick Look (Mac convention; PANE/preview area).
- **Mac:** `keyDown` handling in the view: ⌥+arrow → move `focusedItemID` only and redraw the focus ring (VIEW-144). ⌥Space → toggle `focusedItemID` in the selection.
- **Design:** Document it in the shortcut reference.
- **Feasibility:** full
- **Priority:** P1

#### VIEW-187 — Type-ahead selection
- **Windows:** With "Select the typed item in the view" (default), typing letters selects the first item whose name starts with the typed prefix. Characters typed within a short timeout accumulate into a prefix. Repeating the same letter cycles through items starting with that letter. Matching is case-insensitive and follows the current sort order.
- **Shortcut:** typing
- **Mac:** `NSTableView` built-in type select (`allowsTypeSelect = true`) with a custom `tableView(_:nextTypeSelectMatchFromRow:toRow:for:)` implementing same-letter cycling and matching the displayed name (without a hidden extension). Collection layouts: a shared `TypeSelectController` with a timeout of about 1 s (based on `NSEvent.keyRepeatDelay` × 2 or a fixed 1 s) and diacritic-insensitive prefix matching (`range(of:options:[.anchored, .caseInsensitive, .diacriticInsensitive])`).
- **Design:** —
- **Feasibility:** full
- **Priority:** P0

#### VIEW-188 — Select all
- **Windows:** Ctrl+A. Also in Windows 11 "…" > Select all and in the Windows 10 ribbon Home > Select all. It selects the visible (filtered) items, including those in collapsed groups (unverified).
- **Shortcut:** Win Ctrl+A · Mac ⌘A
- **Mac:** `selectAll(_:)` responder action.
- **Design:** —
- **Feasibility:** full
- **Priority:** P0

#### VIEW-189 — Select none
- **Windows:** Windows 11 "…" > Select none. Windows 10 ribbon Home > Select none. No default shortcut.
- **Shortcut:** Win none · Mac **⌥⌘A** (Finder "Deselect All").
- **Mac:** Edit > Select None → `deselectAll(_:)`.
- **Design:** —
- **Feasibility:** full
- **Priority:** P0

#### VIEW-190 — Invert selection
- **Windows:** Windows 11 "…" > Invert selection. Windows 10 ribbon Home > Invert selection. No default shortcut.
- **Shortcut:** Win none · Mac **⌥⇧⌘A** (proposed; no system conflict known. ⇧⌘A is Finder's "Applications" and is avoided).
- **Mac:** Selection = all visible item IDs minus the current selection. Focus stays put.
- **Design:** Edit menu.
- **Feasibility:** full
- **Priority:** P1

#### VIEW-191 — Check-box selection and header "select all" check box
- **Windows:** With item check boxes on, each item has a check box: top-left of the icon in icon layouts, left of the name in Details. It is visible on hover, on selected items, and on all items once any is checked (unverified). Clicking the check box toggles like Ctrl+click. Details has a check box in the Name header that selects or deselects all.
- **Shortcut:** none
- **Mac:** An `NSButton(checkboxWithTitle:"")` in the cell or item view, bound to the selection state. A header check box via a custom `NSTableHeaderCell` for the Name column that draws a check box and handles clicks, with a mixed state when the selection is partial.
- **Design:** Mac check box style. Accessibility label "Select item".
- **Feasibility:** full
- **Priority:** P1

#### VIEW-192 — Right-click selection semantics
- **Windows:** Right-clicking an unselected item selects only it, then shows its context menu. Right-clicking inside the current selection keeps the selection. Right-clicking empty space deselects and shows the background menu. Shift+F10 / the Menu key opens the context menu for the selection (Microsoft).
- **Shortcut:** Win right-click, Shift+F10 · Mac secondary click (⌃-click / two-finger click). Mac has no Shift+F10 convention; offer ⇧F10 when function keys are standard, plus the accessibility "Show menu" action (VoiceOver VO+⇧M).
- **Mac:** `NSTableView.menu` with `clickedRow`. AppKit only highlights `clickedRow` without selecting it, which is Finder behaviour. **Windows parity requires actually changing the selection**, so override `menu(for:)` and select the clicked row when it is not already selected.
- **Design:** This deliberately follows Windows behaviour. Note it in the documentation.
- **Feasibility:** full
- **Priority:** P0

#### VIEW-193 — Selection persistence (refresh, sort, rename, new item)
- **Windows:** The selection survives refresh, re-sort, layout change and background file changes (items keep their selection by identity). After creating a new item (New folder) it is selected and in rename mode. After paste, the pasted items are selected. After delete, the focus moves to the next item. After navigating Back, the previously selected child folder is selected and scrolled into view.
- **Mac:** The selection is kept as `Set<FileID>` (stable IDs: fileResourceIdentifier + path), not as row indexes. Diffable snapshot updates keep it. The NAV history entry stores the selection and scroll position per location.
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P0

#### VIEW-194 — Selection feedback (status bar count and size)
- **Windows:** The status bar shows "N items selected" and the total size (files only). See VIEW-087.
- **Mac:** As VIEW-087. Also VoiceOver announces the selection count (`NSAccessibility.post(element:notification: .selectedRowsChanged)`).
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P0

#### VIEW-195 — Open selection (double-click / Enter)
- **Windows:** A double-click (or single click in single-click mode) opens the item. Enter opens all selected items: folders navigate (first folder) and files open with their default apps.
- **Shortcut:** Win Enter · Mac **Return** opens (Windows parity). Finder uses Return for rename, so rename is F2 / Return-with-setting; ⌘↓ / ⌘O also open (Mac habits). OPS/NAV decide the final mapping.
- **Mac:** `NSTableView.doubleAction`, collection `mouseDown` with `clickCount == 2`, `keyDown` Return → `NSWorkspace.shared.open(urls, withApplicationAt:…)` / `open(_:)`.
- **Design:** Setting "Return key: Open (Windows) / Rename (Finder)" (default Open).
- **Feasibility:** full
- **Priority:** P0

---

### 16. Empty states and refresh

#### VIEW-200 — "This folder is empty."
- **Windows:** An empty folder shows the grey text "This folder is empty." near the top-centre of the item area (in Details, below the headers).
- **Mac:** A centred `NSTextField` label overlay (`secondaryLabelColor`) placed near the top-centre of the view like Windows (Finder shows nothing). Also shown when all items are hidden and hidden items are off. Localised (de: "Dieser Ordner ist leer.").
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P0

#### VIEW-201 — "No items match your search."
- **Windows:** Shown when a search or column filter yields nothing.
- **Mac:** The same overlay with the text "No items match your search." (de: "Es wurden keine Suchergebnisse gefunden." per Windows German, unverified), plus a "Clear Filters" button when filters are active (Mac improvement).
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-202 — "Working on it..." loading state
- **Windows:** While a slow folder enumerates, the view shows "Working on it..." and the address bar shows a green progress animation. Items appear incrementally.
- **Mac:** Enumerate on a background task (`FileManager.enumerator` or `contentsOfDirectory` in batches of 500 via `getattrlistbulk` for speed). Stream batches to the snapshot. After 300 ms without completion, show an overlay "Working on it…" with an indeterminate `NSProgressIndicator` (small spinner), and show progress in the address bar (NAV area).
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P1

#### VIEW-203 — Refresh
- **Windows:** F5 ("Refresh the window", Microsoft) and Ctrl+R. It is also in the background context menu (Refresh) and the refresh button at the right of the address bar. Refresh re-enumerates the folder, re-reads properties and thumbnails, and keeps the selection and scroll position.
- **Shortcut:** Win F5, Ctrl+R · Mac **⌘R** and **F5** (when "Use F1, F2, etc. keys as standard function keys" is on; fn-F5 otherwise). Conflict: ⌘R is Finder's "Show Original", so Show Original needs another key (OPS/NAV).
- **Mac:** Invalidate caches for the folder (property + thumbnail + folder-size caches), re-enumerate, diff, apply. Also refresh volume capacity.
- **Design:** View > Refresh, a toolbar button next to the address bar (`arrow.clockwise`), and the context menu.
- **Feasibility:** full
- **Priority:** P0

#### VIEW-204 — Automatic refresh on file system changes
- **Windows:** Views update automatically on change notifications (ReadDirectoryChangesW / SHChangeNotify). On network shares this depends on SMB change notify, and it sometimes fails, which is why F5 exists.
- **Mac:** Primary: one FSEvents stream per open location (`FSEventStreamCreate` with `kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagWatchRoot`, latency 0.1 s), filtered to direct children, coalesced to 100 ms, then a diff re-stat of the changed paths. Alternative for a single directory: `DispatchSource.makeFileSystemObjectSource(fileDescriptor: open(path, O_EVTONLY), eventMask: [.write, .rename, .delete, .attrib])`, which works on smbfs (kqueue notifications are supported by macOS smbfs) and on local volumes. For network volumes without notifications (NFS, WebDAV, some NAS), poll every 5 s while the window is key (compare an mtime/count signature). Handle a watched folder being renamed or deleted (navigate to the parent with a notice; NAV area). Also observe volume mount/unmount (`NSWorkspace.didMountNotification` / `didUnmountNotification`).
- **Shortcut / Design:** Changes animate subtly (insert/remove animations, disabled for bulk changes >100 items).
- **Feasibility:** full
- **Priority:** P0

#### VIEW-205 — Large-folder performance and virtualisation
- **Windows:** Explorer handles folders with 100k+ items, though slowly (virtualised list view).
- **Mac:** Requirements: view-based `NSTableView` (virtualised) and `NSCollectionView` (virtualised). Enumeration via `getattrlistbulk` (or `FileManager.enumerator` with `includingPropertiesForKeys` prefetch). Sort off-main with precomputed keys. Target <1 s to first paint for 100k local items and smooth 120 Hz scrolling (ProMotion). Lazy properties and thumbnails only for visible items. Covered by performance tests with generated fixture folders (10k/100k items).
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P0

#### VIEW-206 — Inaccessible / unavailable folder states
- **Windows:** Examples: "You don't currently have permission to access this folder." (with a Continue button for admins), "Location is not available", "… is unavailable. If the location is on this PC, make sure the device or drive is connected…".
- **Mac:** Map POSIX `EACCES`/`EPERM` and TCC denial to an overlay "You don't have permission to see the contents of this folder." with buttons "Get Info" (PROP) and, for TCC-protected locations, "Open Privacy & Security Settings" (`x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles`). Offline network/unmounted volumes get "This location is not available." with "Try Again".
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P0

---

### 17. Mac-specific additions (optional, for Mac users)

#### VIEW-210 — Finder tags in views
- **Windows:** n/a (Windows "Tags" is a metadata keyword property, see VIEW-023).
- **Mac:** Show Finder tag colour dots after the name (`tagNamesKey`, colours from `NSWorkspace.shared.fileLabelColors` by label index). Add a "Finder Tags" column and "Group by Finder Tags". Tag editing is in PROP.
- **Shortcut / Design:** Off by default? Recommendation: **on** (Mac users rely on tags).
- **Feasibility:** full
- **Priority:** P2

#### VIEW-211 — Optional Finder-style extras
- **Windows:** n/a
- **Mac:** Candidates for later versions, outside Windows parity: Column (Miller) view (`NSBrowser`), a "Calculate folder sizes" column (VIEW-029), Date Added / Date Last Opened columns (VIEW-023), and an icon-size slider (VIEW-011).
- **Shortcut / Design:** Keep them clearly separate from the Windows layout set.
- **Feasibility:** full
- **Priority:** P2

#### VIEW-212 — Sync with Finder's hidden-files / extensions preferences
- **Windows:** n/a
- **Mac:** An option "Use Finder's settings for hidden files and extensions" reads `com.apple.finder` `AppleShowAllFiles` and `NSGlobalDomain` `AppleShowAllExtensions` (`UserDefaults(suiteName:)` read-only). Default off: MacExplorer has its own settings (Windows parity).
- **Shortcut / Design:** —
- **Feasibility:** full
- **Priority:** P2

---

### 18. Localisation terminology (English / German)

Proposed UI strings. The English strings match Windows. The German strings follow German Windows terminology where known; entries marked * are unverified proposals.

| English | German |
|---|---|
| Extra large icons | Extra große Symbole |
| Large icons | Große Symbole |
| Medium icons | Mittelgroße Symbole |
| Small icons | Kleine Symbole |
| List | Liste |
| Details | Details |
| Tiles | Kacheln |
| Content | Inhalt |
| Compact view | Kompaktansicht |
| Sort by | Sortieren nach |
| Group by | Gruppieren nach |
| Ascending / Descending | Aufsteigend / Absteigend |
| (None) | (Keine) |
| More… | Weitere… |
| Choose Details | Details auswählen |
| Size Column to Fit / Size All Columns to Fit | Spaltenbreite anpassen / Größe aller Spalten anpassen* |
| Name / Date modified / Type / Size | Name / Änderungsdatum / Typ / Größe |
| Date created / Date accessed | Erstelldatum / Letzter Zugriff |
| Today / Yesterday / Earlier this week / Last week | Heute / Gestern / Anfang dieser Woche / Letzte Woche |
| Earlier this month / Last month / Earlier this year / A long time ago | Anfang dieses Monats / Letzter Monat / Anfang dieses Jahres / Vor langer Zeit |
| Empty / Tiny / Small / Medium / Large / Huge / Gigantic | Leer / Sehr klein / Klein / Mittel / Groß / Sehr groß / Riesig* |
| Navigation pane / Details pane / Preview pane | Navigationsbereich / Detailbereich / Vorschaufenster |
| Item check boxes / File name extensions / Hidden items | Kontrollkästchen für Elemente / Dateinamenerweiterungen / Ausgeblendete Elemente |
| Hide selected items | Ausgewählte Elemente ausblenden |
| Select all / Select none / Invert selection | Alles auswählen / Nichts auswählen / Auswahl umkehren |
| Refresh | Aktualisieren |
| Folder Options | Ordneroptionen |
| Apply to Folders / Reset Folders / Restore Defaults | Für Ordner übernehmen / Ordner zurücksetzen / Standardwerte |
| This folder is empty. | Dieser Ordner ist leer. |
| No items match your search. | Es wurden keine Suchergebnisse gefunden.* |
| Working on it... | Wird bearbeitet...* |
| N items / N items selected | N Elemente / N Elemente ausgewählt |

---

### 19. Shortcut summary (VIEW area)

| Action | Windows | Mac (proposed) | Conflict notes |
|---|---|---|---|
| Layouts 1–8 | Ctrl+Shift+1…8 | ⌃⌘1…⌃⌘8 | ⇧⌘3/4/5 screenshots; ⌘1–9 tabs; overrides Finder-local Group By keys |
| Zoom icons | Ctrl+wheel | ⌘+scroll, pinch, ⌘= / ⌘- | ⌃+scroll = Accessibility Zoom (if enabled) |
| Size all columns to fit | Ctrl+Numpad+ | ⌘+keypad-plus, ⌥⌘0 | ⌥⌘= = Accessibility Zoom |
| Sort by column n | (menu) | ⌃⌥⌘1…9 | Finder-local only |
| Secondary sort | Shift+click header | ⇧-click header | — |
| Navigation pane | (Alt,V,N,N) | ⌃⌘S (alias ⌥⌘S) | — |
| Details pane | Alt+Shift+P | ⌥⇧⌘P | — |
| Preview pane | Alt+P | ⇧⌘P | Finder "Show Preview" |
| Hidden items | (ribbon) | ⇧⌘. | Finder convention |
| Status bar | (menu) | ⌘/ | Finder convention |
| Refresh | F5, Ctrl+R | ⌘R, F5 | Finder ⌘R = Show Original |
| Select all | Ctrl+A | ⌘A | — |
| Select none | (menu) | ⌥⌘A | Finder "Deselect All" |
| Invert selection | (menu) | ⌥⇧⌘A | ⇧⌘A = Finder Applications |
| Toggle-select item | Ctrl+click | ⌘-click | ⌃-click = secondary click |
| Range add | Ctrl+Shift+click | ⌘⇧-click | — |
| Focus-only move | Ctrl+arrows | ⌥+arrows | ⌃+arrows = Mission Control/Spaces |
| Toggle focused item | Ctrl+Space | ⌥Space | ⌃Space = input source; Space = Quick Look |
| Context menu | Shift+F10 / Menu key | secondary click, ⇧F10 | — |
| Open | Enter | Return (setting), ⌘↓, ⌘O | Finder Return = rename |
| Folder Options | (menu) | ⌘, | — |

---

### 20. Open questions and verification to do before implementation

1. Exact Windows 11 group-header context menu wording ("Collapse group", "Collapse all groups", "Expand all groups") and whether collapsed state persists per folder.
2. Future-date group labels and the "Unspecified" group label for items without a value.
3. Name-group labels "0 - 9" and "Other".
4. The Pictures template default column set (two conflicting sources).
5. The "Always show availability status" default (off vs on).
6. The default of Compact view on Windows 11 non-touch devices.
7. Whether the Windows 11 2026 adaptive Size-column format uses 3 significant digits like the status bar, or whole numbers.
8. German Windows wording for the size buckets and search-empty messages (asterisked in the terminology table).

These do not block the plan. Each has a configurable or easily changed implementation, and the defaults chosen above follow the most likely Windows behaviour.

---

## Sources

- Microsoft Support, "Keyboard shortcuts in Windows" (File Explorer section: Ctrl+Shift+Number change view style, Ctrl+Number tab, Ctrl+Plus resize columns, Alt+P, Alt+Shift+P, F5, Ctrl+mouse wheel, Shift+F10): https://support.microsoft.com/en-us/windows/keyboard-shortcuts-in-windows-dcc61a57-8ff0-cffe-9796-cb9706c75eec
- Microsoft Support, "File Explorer in Windows" (View > Compact view; View > Show > File name extensions / Hidden items / Item check boxes / Navigation pane): https://support.microsoft.com/en-us/windows/experience/fileexplorer/file-explorer-in-windows
- Microsoft Learn, System.Size property (size buckets for Windows 10 1809+, 7–1803, Vista): https://learn.microsoft.com/en-us/windows/win32/properties/props-system-size
- Microsoft Learn, propdesc displayInfo schema (defaultSortDirection, alignment, defaultColumnWidth, filterControl): https://learn.microsoft.com/en-us/windows/win32/properties/propdesc-schema-displayinfo
- Microsoft Learn, StrCmpLogicalW (natural sort behaviour and example order): https://learn.microsoft.com/en-us/windows/win32/api/shlwapi/nf-shlwapi-strcmplogicalw
- Microsoft Learn, FOLDERTYPEID (folder type templates): https://learn.microsoft.com/en-us/windows/win32/shell/foldertypeid
- Microsoft Learn, FOLDERVIEWMODE (view modes): https://learn.microsoft.com/en-us/windows/win32/api/shobjidl_core/ne-shobjidl_core-folderviewmode
- Microsoft Learn Q&A, column filter problems ("computing filters…"): https://learn.microsoft.com/en-us/answers/questions/3152888/file-explorer-unable-to-filter-by-some-headings-na?forum=windows-all
- Microsoft Learn, Windows Insider Experimental build 26340.9212 (Aug 2026) and 26300.8935 (Jul 2026) release notes: https://learn.microsoft.com/en-us/windows-insider/release-notes/experimental/preview-build-26340-9212 , https://learn.microsoft.com/en-us/windows-insider/release-notes/experimental/preview-build-26300-8935
- Windows Insider Blog, "Announcing new builds for 11 September 2026": https://blogs.windows.com/windows-insider/2026/09/11/announcing-new-builds-for-11-september-2026/
- The Old New Thing, "Why can't Explorer decide what size a file is?" (Size column always KB rounded up vs 3 significant digits elsewhere): https://devblogs.microsoft.com/oldnewthing/20110315-00/?p=11223
- Windows Latest, "Windows 11 File Explorer just changed how file sizes work" (KB5101684, July 2026, adaptive units): https://www.windowslatest.com/2026/07/31/windows-11-file-explorer-just-changed-how-file-sizes-work-to-display-file-sizes-in-appropriate-units/
- Cyber Raiden, "Understanding the Windows 11 File Explorer Options settings" (May 2026; Advanced settings order and General tab defaults): https://cyberraiden.wordpress.com/2026/05/31/understanding-the-windows-11-file-explorer-options-settings/
- iTechGuides, "How to Change Folder Options in Windows 11" (General tab options and defaults): https://www.itechguides.com/how-to-change-folder-options-in-windows-11/
- NinjaOne, "How to Change Folder and Search Options" (Search tab options): https://www.ninjaone.com/blog/change-folder-and-search-options-in-windows/
- Search results summarising Neowin / Windows Central / Tom's Guide coverage of build 23481 removing and build 23486 restoring legacy Folder Options: https://www.neowin.net/news/microsoft-backtracks-file-explorer-options-removal-after-poor-windows-11-community-feedback/ , https://www.windowscentral.com/software-apps/windows-11/microsoft-backtracks-on-plans-to-remove-file-explorer-features-on-windows-11
- Search result on the Office.com option rename in build 23481 ("Include account-based insights, recent, favorite, and recommended files"): https://www.elevenforum.com/t/enable-or-disable-show-files-from-office-com-in-file-explorer-home-in-windows-11.6886/
- Winaero, "Find Large Files in Windows 10" (size filter definitions and the 1809 change): https://winaero.com/find-large-files-windows-10/
- Winaero, "Change Folder Template in Windows 10" (templates, automatic discovery, Customize tab labels): https://winaero.com/change-folder-template-in-windows-10/
- Winaero, "Change folder view template for all folders in Windows 10" (Apply to Folders, Bags/BagMRU): https://winaero.com/change-folder-view-template-for-all-folders-in-windows-10/
- Search results on Apply to Folders / Reset Folders confirmation texts and the BagMRU 5,000/20,000 limit: https://www.elevenforum.com/t/apply-folder-view-to-all-folders-of-same-template-type-in-windows-11.1290/ , https://www.elevenforum.com/t/increase-folder-view-settings-cache-memory-size-in-windows-11.1277/ , https://www.tenforums.com/tutorials/17707-reset-folder-view-settings-default-windows-10-a.html
- Petri, "Grouping and Filtering Files in Windows 7 Explorer" (group collapse arrows, filter dropdown access): https://petri.com/grouping-and-filtering-files-in-windows-7-explorer/
- Search results on the name group ranges A-H / I-P / Q-Z: https://www.pcreview.co.uk/threads/folder-grouped-by-name-0-999-a-h-i-p-q-z-instead-of-a-b-c-etc.3459510/ , https://www.techrepublic.com/article/quickly-find-the-files-you-need-with-the-filter-feature-in-windows-10s-file-explorer/
- Search results on date group names (Today … A long time ago): https://learn.microsoft.com/en-us/answers/questions/4281327/windows-11-new-explorer-how-to-disable-age-groupin , https://www.tipsdotcom.com/file-explorer-today-yesterday.html
- Search results on folders-first / descending behaviour and Shift+click secondary sort: https://www.oreilly.com/library/view/windows-81-the/9781449371777/ch06s13.html , https://www.elevenforum.com/t/file-explorer-sorting-question.20208/
- Georgetown UIS, "Working with the File Explorer in Windows 10" (layout descriptions, column add/remove via header right-click): https://uis.georgetown.edu/file-explorer/
- Search results on "Show encrypted or compressed NTFS files in color" (default off, green/blue): https://winaero.com/show-compressed-encrypted-files-color-windows-10/
- Search results on "Hide empty drives" (default on): https://www.ninjaone.com/blog/how-to-show-or-hide-empty-drives-in-windows-11/
- Microsoft Support KB 310297, "How to change column settings in Windows Explorer" (Choose Details, Move Up/Move Down, Width of selected column): https://support.microsoft.com/en-us/help/310297/how-to-change-column-settings-in-windows-explorer
- Wikipedia, "File Explorer" (view history, context-aware default sort directions, folder thumbnails, overlays, check boxes): https://en.wikipedia.org/wiki/File_Explorer
