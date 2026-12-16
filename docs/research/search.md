# Research: Search and filtering (SRCH)

This document catalogues every search and filtering feature of Windows File Explorer (Windows 11 up to 24H2/25H2 and the 2026 Insider/26H2 changes, plus the Windows 10 ribbon-era and Windows 7 legacy features that still shape user expectations) and maps each one to a concrete macOS 26+ implementation for MacExplorer (Swift 6, AppKit + SwiftUI, non-sandboxed). Windows behaviour was verified against Microsoft Learn (AQS reference, AQS programmatic reference, saved-search file format, search-ms protocol, Kind names), Microsoft Support (indexing), Windows Insider release notes/blog posts and reputable reviews; the remaining details come from domain knowledge and are marked **(verify)** where the exact string, default or ordering could not be confirmed online and should be checked on a real Windows 11 24H2/25H2 machine before being frozen in CHECK.md. The macOS side names concrete APIs (NSMetadataQuery / MDQuery Spotlight query language, URLResourceValues, getattrlistbulk, FSEvents, libarchive, PDFKit, NSAttributedString document readers, Vision, FoundationModels, NSWorkspace, System Settings URLs) and TCC implications. Shortcut proposals follow the global rule Ctrl→Cmd, and conflicts with macOS/Finder conventions are called out explicitly so the global keymap can resolve them in one place.

Field legend per feature: **Windows** (exact behaviour), **Shortcut** (Windows → proposed Mac), **Mac** (implementation), **Design** (Mac adaptation), **Feasibility**, **Priority**.

---

### 1. Search box, focus and keyboard handling

#### SRCH-001 — Search box in the address row
- **Windows:** Every File Explorer window/tab has a single-line search box at the right end of the address-bar row. Windows 10: a draggable splitter between address bar and search box resizes the box; the width is remembered. Windows 11: same row, magnifier glyph, same resizable splitter (verify on 24H2). Placeholder text is "Search <location display name>", e.g. "Search Documents", "Search Downloads", "Search This PC", "Search Home". A clear button (X) appears inside the box when it contains text. The box is available in all file-system locations (folders, drives, libraries, This PC, Home, network shares, Recycle Bin, zip folders, Gallery) and is disabled/absent where not applicable.
- **Shortcut:** none (see SRCH-002).
- **Mac:** Custom `NSSearchField` subclass hosted in the address row (not `NSSearchToolbarItem`, because it must share a row with the breadcrumb bar and be user-resizable via a divider). `placeholderString = String(localized: "Search \(location.displayName)")` (German proposal: "\(name) durchsuchen"). Width persisted in `UserDefaults` (`SearchFieldWidth`, per window). `sendsSearchStringImmediately = false`, `sendsWholeSearchString = false`; text changes handled in `controlTextDidChange(_:)`. The built-in recents menu is disabled (`recentsAutosaveName = nil`, no `searchMenuTemplate`) because MacExplorer shows its own dropdown (SRCH-084, SRCH-088). Spell checking and automatic text replacement disabled in the field editor.
- **Design:** Mac users expect search at the trailing edge of the toolbar (Finder); keeping it at the trailing end of the address row satisfies both worlds. Capsule field in the macOS 26 toolbar style. Minimum width about 140 pt; in narrow windows collapse to a magnifier button that expands on click (NSSearchToolbarItem-like behaviour). Accessibility label equals the placeholder.
- **Feasibility:** full
- **Priority:** P0

#### SRCH-002 — Focus the search box (Ctrl+E, Ctrl+F, F3)
- **Windows:** Ctrl+E, Ctrl+F and F3 move keyboard focus into the search box of the active tab and select the existing query text so typing replaces it. Pressing them again while in the box re-selects the text. (Win+S / Win+F open taskbar Windows Search and are out of scope.)
- **Shortcut:** Windows Ctrl+E / Ctrl+F / F3 → Mac **⌘F** (primary, standard Mac Find), **⌘E** (Windows parity; conflicts with Finder's "Eject" ⌘E, which the global keymap must move, e.g. to ⌥⌘E (verify free) plus the hardware Eject key and sidebar eject buttons), **F3** (only arrives as F3 when "Use F1, F2, etc. keys as standard function keys" is on or with fn; otherwise the key is Mission Control; document this in help).
- **Mac:** Menu item Edit ▸ Find ▸ "Find…" (⌘F) sends `focusSearchField(_:)` through the responder chain to the window controller: `window.makeFirstResponder(searchField)` then `searchField.selectText(nil)`. Because an `NSMenuItem` supports only one key equivalent and hidden items do not take part in key-equivalent matching, ⌘E and F3 are handled in the window's `performKeyEquivalent(with:)` / a local `NSEvent` monitor (only when the key window is a MacExplorer browser window and no text field other than the search field is being edited).
- **Design:** Put "Find…", "Find in This Mac", "Close Search", "Search Options ▸" in Edit ▸ Find (Mac convention) rather than a new top-level menu.
- **Feasibility:** full
- **Priority:** P0

#### SRCH-003 — Typing behaviour: live results vs Enter to commit
- **Windows:** Windows 7/8/10 before 1909 used the "word wheel": results appeared in the file list while typing (after a short pause) and were refined with every keystroke. Since Windows 10 1909 and in Windows 11, typing opens a suggestion dropdown under the box (recent searches plus matching files from the index, including OneDrive online files when signed in), and the full result set in the file list is produced only when Enter is pressed (or the arrow button in the box is clicked). Editing the query and pressing Enter re-runs it.
- **Shortcut:** Enter = run/refresh search.
- **Mac:** Setting "Show results as I type" (Settings ▸ Search; default **on**, matching classic Windows and Finder). On: debounce 250 ms per keystroke with a cancellable `Task` (`try await Task.sleep(for: .milliseconds(250))`), then `SearchController.run(spec)`; the previous run is cancelled. Off: Windows 11 behaviour (dropdown suggestions only, Enter commits). Enter always commits immediately, bypassing the debounce. Minimum query length 1 character in a folder scope; 2 characters for This Mac scope while typing (mirrors the 2026 "two-character search" rule and avoids million-row result sets); Enter always runs regardless of length.
- **Design:** Setting text: "Show results as I type" / German "Ergebnisse während der Eingabe anzeigen".
- **Feasibility:** full
- **Priority:** P0

#### SRCH-004 — Clear button (X) and Esc
- **Windows:** Clicking X clears the query, ends the search and returns the view to the folder that was searched (equivalent to Close search). Esc in the box first closes the suggestion dropdown if it is open, otherwise clears the text and ends the search; focus returns to the item list (verify exact sequence on 24H2).
- **Shortcut:** Esc.
- **Mac:** Cancel button of `NSSearchField` wired to `cancelSearch(_:)`. Esc intercepted in `control(_:textView:doCommandBy:)` for `#selector(NSResponder.cancelOperation(_:))`: 1st Esc closes the dropdown, 2nd clears the text and closes the search (restores the pre-search folder, its selection and scroll position from the history entry), 3rd (empty box) moves focus to the file list.
- **Design:** Native Mac search fields also clear on Esc, so behaviour feels natural.
- **Feasibility:** full
- **Priority:** P0

#### SRCH-005 — Keyboard navigation between box, dropdown and list
- **Windows:** Down arrow moves from the box into the suggestion dropdown; Up/Down move within it; Enter opens the highlighted file suggestion or re-runs the highlighted recent search; Delete removes a highlighted history entry (verify); Tab moves focus from the box to the item list; Shift+Tab goes back.
- **Shortcut:** ↓ ↑ ↩ ⇥ ⇧⇥, ⌫/⌦ on a history entry.
- **Mac:** Dropdown is a borderless child `NSPanel` with an `NSTableView`; the search field forwards `moveDown:`, `moveUp:`, `insertNewline:`, `deleteBackward:`, `deleteForward:` via `control(_:textView:doCommandBy:)`. `nextKeyView` of the search field = active file view. Works with Full Keyboard Access and VoiceOver (dropdown rows expose `accessibilityRole = .row`, the panel is announced as a list).
- **Design:** Same as Safari's address-field suggestions.
- **Feasibility:** full
- **Priority:** P1

#### SRCH-006 — "When typing into list view" (type-to-select vs type into search box)
- **Windows:** Folder Options ▸ View ▸ Advanced settings ▸ "When typing into list view": "Select the typed item in the view" (default) or "Automatically type into the Search Box". Registry `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\TypeAhead` (0 = select, 1 = search box). Type-to-select jumps to the first item in the current sort order whose name starts with the typed prefix; repeating the same letter cycles through items beginning with that letter; the typed buffer resets after a short pause (about 1 s, verify). With "type into the Search Box", the first printable keystroke in the list moves focus to the search box, inserts the character and starts a search.
- **Shortcut:** n/a (printable keys).
- **Mac:** `NSTableView`/`NSOutlineView` built-in type-select (`allowsTypeSelect = true`, delegate `tableView(_:typeSelectStringFor:row:)` returning the display name, `tableView(_:nextTypeSelectMatchFromRow:toRow:for:)` to reproduce Windows' same-letter cycling). `NSCollectionView` (icon views) has no type-select, so implement it in `keyDown(with:)` with a 1.0 s reset timer. For "type into Search Box": in the file views' `keyDown(with:)`, if `event.charactersIgnoringModifiers` is printable and no ⌘/⌃ modifier is held, `window.makeFirstResponder(searchField)` and `searchField.currentEditor()?.insertText(event.characters!)`.
- **Design:** Setting lives in MacExplorer's Folder Options clone (Settings ▸ View); default = type-to-select (also Finder's behaviour).
- **Feasibility:** full
- **Priority:** P1

#### SRCH-007 — Per-tab search and navigation history entry
- **Windows:** Each tab has its own query and results. Running a search adds a navigation-history entry: Back (Alt+Left, Backspace, mouse back button) returns to the searched folder; Forward returns to the results (re-executed). The address bar shows the searched folder's breadcrumbs followed by a final crumb "Search Results in <Folder>". Tab/window title reads "<query> - Search Results in <Folder>" (verify format on 24H2). Switching tabs preserves each tab's query, scroll position and results.
- **Shortcut:** Back Alt+Left/Backspace → Mac ⌘[ (and ⌘← per global keymap); Forward Alt+Right → ⌘].
- **Mac:** `NavigationHistory` stores `Location.search(SearchSpec)` with `SearchSpec { roots: [URL], query: String, scope: .recursive/.currentFolderOnly/.thisMac, options: SearchOptions }`. Keep the last 5 result snapshots per tab for instant Back/Forward, re-run in the background to refresh. `window.tab.title` / `window.title` = localized "\(query) – Search Results in \(folder)" (German proposal "\(query) – Suchergebnisse in \(folder)").
- **Design:** Breadcrumb bar shows a virtual last crumb with a magnifier icon; clicking an earlier crumb leaves the search.
- **Feasibility:** full
- **Priority:** P0

#### SRCH-008 — Search box keyword highlighting (recognised filters shown in colour)
- **Windows:** Windows 7/8/10 (classic box) rendered recognised property keywords such as `kind:` or `datemodified:` in blue inside the search box, signalling that a filter was understood. The Windows 11 XAML box shows plain text (verify).
- **Shortcut:** n/a
- **Mac:** Custom field editor via `NSWindowDelegate.windowWillReturnFieldEditor(_:to:)` returning an `NSTextView` whose `textStorage` delegate re-lexes the query (AQS lexer, SRCH-040) on every edit and applies `.foregroundColor = .linkColor` to recognised property keywords and operators, and `.secondaryLabelColor` to unknown `word:` prefixes that will be treated as plain text.
- **Design:** Subtle colouring only (no tokens) so the query stays copy-pasteable text. An optional "Show filters as tokens" setting (SwiftUI `.searchable(text:tokens:)`-style) can be P2.
- **Feasibility:** full
- **Priority:** P2

#### SRCH-009 — Search box text editing basics
- **Windows:** Standard edit context menu (Undo, Cut, Copy, Paste, Delete, Select All, plus right-to-left/Unicode items on some versions). Pasted multi-line text is flattened to one line. Ctrl+Backspace deletes a word (verify in Win11 XAML box). Query length is effectively unlimited.
- **Shortcut:** ⌘X/⌘C/⌘V/⌘Z/⌘A inside the field; ⌥⌫ deletes a word (Mac standard).
- **Mac:** Default field-editor context menu; strip `\n`/`\r`/`\t` on paste (`NSTextView.readSelection(from:type:)` override or `shouldChangeTextIn` delegate). Important: while the search field is first responder, ⌘X/⌘C/⌘V must act on text, not on files (responder-chain order; the file view's `cut:`/`copy:`/`paste:` must not be reached).
- **Design:** Mac-standard.
- **Feasibility:** full
- **Priority:** P0

---

### 2. Search scope and locations

#### SRCH-010 — Default scope: current folder and all subfolders
- **Windows:** A search started in any folder covers that folder and all of its subfolders recursively ("All subfolders" is the default in the Windows 10 ribbon). Matching folders are returned alongside files.
- **Shortcut:** n/a
- **Mac:** Spotlight: `NSMetadataQuery.searchScopes = [folderURL]` (recursive by nature). Crawler (SRCH-033, SRCH-099): recursive enumeration. Directories are included (`kMDItemContentTypeTree == "public.folder"` or `isDirectoryKey`). Packages (`.app`, `.bundle`, `.rtfd`, `.photoslibrary`, `.pages`) are single items and not descended into unless "System files" is enabled (Mac-specific rule, since Finder treats packages as files).
- **Design:** Scope bar shows the folder segment selected by default.
- **Feasibility:** full
- **Priority:** P0

#### SRCH-011 — Current folder only
- **Windows:** Windows 10 ribbon Search ▸ Location ▸ "Current folder" restricts the search to the direct children of the folder. Windows 11's Search options menu has no dedicated scope toggle in most builds (verify; some guides describe a scope choice).
- **Shortcut:** none
- **Mac:** Shallow `FileManager.contentsOfDirectory(at:includingPropertiesForKeys:options:)` plus the in-memory evaluator. When the query needs metadata or content that only Spotlight has (for example `contents:` or `author:`), run the Spotlight query scoped to the folder and keep only results whose parent equals the folder (`url.deletingLastPathComponent().standardizedFileURL == folder`).
- **Design:** Scope bar segmented control: "This Mac" | "“Documents”" | "“Documents” only" (German: "Dieser Mac" | "„Dokumente“" | "Nur „Dokumente“").
- **Feasibility:** full
- **Priority:** P1

#### SRCH-012 — This PC → This Mac (all drives)
- **Windows:** Searching in This PC covers all local drives. Historically the index served indexed parts and a slow file-by-file crawl covered the rest (with the "Searches might be slow in non-indexed locations" bar). 2026 Insider/26H2 builds (e.g. 26340.9482): "Searches from This PC in File Explorer are now indexer-based", making This PC search as fast as Home search. The Windows 10 ribbon "This PC" button re-scopes the current query to This PC.
- **Shortcut:** none in Windows. Mac proposal: ⌥⌘F = "Find in This Mac" (Finder uses ⌥⌘Space system-wide for its search window; ⌥⌘F is free in Finder, verify against the global keymap).
- **Mac:** Scope `.thisMac` → `NSMetadataQueryLocalComputerScope` (all local mounted volumes plus home) for Spotlight-enabled volumes. Volumes whose Spotlight status is disabled (`/usr/bin/mdutil -s <volume>` → "Indexing disabled.") are crawled in the background when the setting "Also search drives that aren't indexed (slower)" is on (default **on**, the pre-2026 Windows behaviour; the 2026 Windows behaviour corresponds to off). Deduplicate the boot volume's firmlinked views ("/" vs "/System/Volumes/Data") by `(volumeIdentifierKey, fileResourceIdentifierKey)`.
- **Design:** Sidebar "This Mac" (This PC clone) shows placeholder "Search This Mac".
- **Feasibility:** full
- **Priority:** P0

#### SRCH-013 — Search again in
- **Windows:** Windows 7 shows a "Search again in:" row after the results with links Libraries, Homegroup, Computer, Custom…, Internet, File Contents. "Computer" and "Custom…" cannot be removed; "Internet" re-executes the query in the default browser with the default search engine (removable via Group Policy); admins can pin library/search-connector links and internet-site links (2–8 links in total). Windows 8/10 ribbon: Search ▸ Location ▸ "Search again in" dropdown with the same concept (Libraries, Internet and pinned connectors; exact items verify). Windows 11: not present (verify).
- **Shortcut:** none
- **Mac:** "Search Again In" pop-up button in the scope bar and in the empty-state view: This Mac, Home, each mounted volume, iCloud Drive, "Custom…" (`NSOpenPanel` with `canChooseDirectories = true`, `allowsMultipleSelection = true` → multi-root `SearchSpec`), "File Contents" (re-run with contents option enabled), "Internet" (`NSWorkspace.shared.open(URL)` to a configurable engine; only the query text is percent-encoded into the URL, never local paths).
- **Design:** Also shown as buttons below "No items match your search." (Windows 7 style), which is where users need it most.
- **Feasibility:** full
- **Priority:** P1

#### SRCH-014 — Home search (Windows 11)
- **Windows:** Searching from Home uses the index only: Quick access/Favorites/Recent items, indexed locations and cloud files (OneDrive/SharePoint via the Microsoft 365 account). Placeholder "Search Home". Results show a Location column. No slow crawl.
- **Shortcut:** none
- **Mac:** MacExplorer Home → Spotlight `NSMetadataQueryIndexedLocalComputerScope` (includes iCloud Drive under `~/Library/Mobile Documents`, whose placeholders are indexed) plus recent items ranked by `kMDItemLastUsedDate`. No crawler. Microsoft 365 cloud-only files are not available locally.
- **Design:** Results list with Location column, grouped like Home (Favorites, Recent).
- **Feasibility:** partial (Microsoft 365 cloud-only items not applicable)
- **Priority:** P1

#### SRCH-015 — Library search (federated over library folders)
- **Windows:** Searching a library runs the query across all folders included in the library (local and network), federating to remote indexes when available. Libraries are hidden in the navigation pane by default in Windows 10/11.
- **Shortcut:** none
- **Mac:** If MacExplorer implements Libraries (multi-root virtual folders): `SearchSpec.roots = library.folders`; Spotlight `searchScopes` accepts several URLs; the crawler handles each non-indexed root.
- **Design:** Same UI as folder search, placeholder "Search <Library>".
- **Feasibility:** full (depends on the Libraries feature)
- **Priority:** P2

#### SRCH-016 — Network locations
- **Windows:** Mapped drives/UNC shares: if the server is a Windows machine with the shared folder indexed, File Explorer queries the remote index (remote query, enabled by default since Windows 7). Otherwise it crawls over SMB (slow), matching names only unless File contents is enabled. Offline Files (CSC) are indexed locally.
- **Shortcut:** none
- **Mac:** SMB volumes support server-side Spotlight when the server provides it (macOS File Sharing, Samba with `spotlight = yes` and an Elasticsearch backend): query with the volume URL as scope or `NSMetadataQueryIndexedNetworkScope`; detect with `mdutil -s /Volumes/<share>` (server search status string, verify wording). Otherwise use the crawler with low parallelism (2), prefetching resource keys so each directory costs a single round trip (`getattrlistbulk` works over SMB). Show the non-indexed info bar (SRCH-022). NFS/WebDAV/FTP: crawler only.
- **Design:** Network searches show a "Searching network location…" status and can be cancelled at any time.
- **Feasibility:** partial (depends on server-side Spotlight support)
- **Priority:** P1

#### SRCH-017 — Search inside zip files (zipped folders)
- **Windows:** With "Zipped (compressed) folders" enabled (Search options ▸ Advanced options, or Folder Options ▸ Search ▸ "Include compressed files (ZIP, CAB...)"), non-indexed searches look inside .zip (and .cab) archives for matching entry names; results show the path inside the archive (Folder column like `archive.zip\sub`) and can be opened, copied or extracted. The index never looks inside archives. Default: off. (Windows 11 23H2+ can browse 7z/rar/tar via libarchive; whether search descends into those formats is unverified.)
- **Shortcut:** none
- **Mac:** `ArchiveSearchProvider` for items conforming to `public.zip-archive` (plus tar, tar.gz, 7z, rar, cab as a superset): list entries with libarchive. The SDK ships `libarchive.tbd` without headers, so vendor the BSD-licensed `archive.h`/`archive_entry.h` behind a module map, or fall back to `Process` running `/usr/bin/bsdtar -tf` / `/usr/bin/zipinfo -1`. Entry names go through the same evaluator (name, ext, size, date from the entry). Results are virtual `ArchiveEntry` items consistent with MacExplorer's zip-as-folder browsing (opening one opens the archive folder view with the entry selected). Content search inside archives (stream entry data through the content matcher) is P2. Safety: cap archive size and entry count, detect zip bombs by ratio, skip encrypted archives (count them as skipped).
- **Design:** Option label "Zipped (compressed) folders" (German proposal "ZIP-komprimierte Ordner").
- **Feasibility:** full (depends on archive browsing feature)
- **Priority:** P1

#### SRCH-018 — Search in special locations (Recycle Bin, Quick access/Recent, Gallery)
- **Windows:** Recycle Bin search matches deleted items by original name; Quick access/Recent search filters those lists; Gallery (Windows 11) search filters photos in the gallery folders.
- **Shortcut:** none
- **Mac:** Trash: crawl `~/.Trash` and `/Volumes/*/.Trashes/<uid>` (TCC: `~/.Trash` requires Full Disk Access for third-party apps); show original names. Recent: Spotlight `kMDItemLastUsedDate >= $time.today(-30)` plus MacExplorer's own recent list. Gallery: images (`public.image`) inside the gallery roots.
- **Design:** Placeholders "Search Trash", "Search Recent", "Search Gallery".
- **Feasibility:** partial (Trash needs Full Disk Access)
- **Priority:** P2

#### SRCH-019 — Search in common file dialogs and other apps
- **Windows:** The same search box and AQS work inside Open/Save dialogs of every app.
- **Shortcut:** n/a
- **Mac:** MacExplorer cannot replace `NSOpenPanel`/`NSSavePanel` in other apps (they use Finder's own search). Offer integration points instead: URL scheme (SRCH-093), Services menu item "Search in MacExplorer", App Intents ("Search Files in MacExplorer" Shortcuts action).
- **Design:** Document the limitation in help.
- **Feasibility:** not-applicable (system file dialogs cannot be extended)
- **Priority:** P2

---

### 3. Execution, progress and result presentation

#### SRCH-020 — Incremental results and "Searching…" progress
- **Windows:** Results stream into the list as they are found. A progress indicator animates in the address bar (Windows 10: green fill behind the address text; Windows 11: progress fill/animation in the address bar, verify) until the search completes; the refresh button acts as a stop button while searching (verify). The status bar item count grows as results arrive.
- **Shortcut:** Stop: Esc in box / Close search. Mac proposal: also ⌘. (Mac "cancel" convention).
- **Mac:** Spotlight: observe `.NSMetadataQueryDidStartGathering`, `.NSMetadataQueryGatheringProgress`, `.NSMetadataQueryDidFinishGathering`, `.NSMetadataQueryDidUpdate`; `notificationBatchingInterval = 0.2`; call `disableUpdates()`/`enableUpdates()` around result reads; run the query on a dedicated `OperationQueue` (`query.operationQueue`) inside a `@MainActor`-isolated wrapper (NSMetadataQuery is not Sendable) and bridge results to an `AsyncStream<[SearchHit]>`. Crawler: emits batches every 200 ms or 500 hits. UI: indeterminate progress in the breadcrumb bar background (Safari-style load bar), status text "Searching…" (German "Suche läuft …") with the running count; refresh button becomes Stop.
- **Design:** Never block the UI; keep the view scrollable and interactive while results stream.
- **Feasibility:** full
- **Priority:** P0

#### SRCH-021 — Empty result: "No items match your search."
- **Windows:** When a search finishes with zero results, the list shows centred grey text "No items match your search." (Windows 7 additionally showed "Search again in" links underneath). Nothing is shown while the search is still running.
- **Shortcut:** none
- **Mac:** Empty-state overlay view with localized text (en "No items match your search.", de proposal "Keine Elemente entsprechen den Suchkriterien." (verify against the Windows German string)) plus buttons: "Search Again in This Mac", "Search File Contents", "Include System Files", "Search the Web".
- **Design:** Mac empty-state style (secondary label colour, SF Symbol `magnifyingglass`).
- **Feasibility:** full
- **Priority:** P0

#### SRCH-022 — Non-indexed location info bar ("Searches might be slow…")
- **Windows:** When the searched location is not indexed, a yellow info bar above the results reads "Searches might be slow in non-indexed locations: <path>. Click to add to index..." Clicking it offers "Add to index…" (confirmation, then the folder is added to Indexing Options) and "Don't show this message again" (verify menu items).
- **Shortcut:** none
- **Mac:** Determine index status per volume with `Process("/usr/bin/mdutil", ["-s", path])` (cached per volume; parse "Indexing enabled." / "Indexing disabled." / server search lines). Folder-level Spotlight exclusions cannot be read without root, so probe: run a one-shot `NSMetadataQuery` for `kMDItemPath == "<folder>"`; if the folder itself is not found it is treated as not indexed. Also treat `~/Library`, folders named `*.noindex`, and volumes with `.metadata_never_index` as non-indexed. Banner text: "Searches might be slow in locations Spotlight doesn't index: <path>." Actions: "Spotlight Settings…" (opens `x-apple.systempreferences:com.apple.Spotlight-Settings.extension`, verified bundle id on this machine), "Turn On Indexing for This Volume…" (runs `mdutil -i on <volume>` with administrator rights via `NSAppleScript` "do shell script … with administrator privileges"), "Don't Show Again".
- **Design:** Mac-style inline banner (not yellow) with SF Symbol `exclamationmark.magnifyingglass`.
- **Feasibility:** partial (a single folder cannot be added to the Spotlight index programmatically; only exclusions can be removed in System Settings or indexing enabled per volume with admin rights)
- **Priority:** P1

#### SRCH-023 — Result view columns and the Folder/Location column
- **Windows:** Search results use the "Search results" view template. Details view shows Name, Date modified, Type, Size and "Folder" (System.ItemFolderPathDisplayNarrow, e.g. "Downloads (C:\Users\Anna)") (verify default set on 24H2); Home/Recent/Quick access results use "Location". The results view mode (Details/Content/Icons) is stored per template, separately from the searched folder. Content view shows the path and matching snippet.
- **Shortcut:** none
- **Mac:** Results table gets a "Folder" column (display: parent name + " (" + grandparent path abbreviated with `~` + ")" to mirror Windows; tooltip = full POSIX path) and an optional "Path" column; both sortable and groupable. View settings persisted under template key `searchResults`.
- **Design:** German column names: "Ordner", "Pfad", "Speicherort".
- **Feasibility:** full
- **Priority:** P0

#### SRCH-024 — Hit highlighting
- **Windows:** Content view (Windows 7+) highlights matched terms in names, properties and content snippets. Details view shows no highlighting (verify on Windows 11).
- **Shortcut:** none
- **Mac:** Highlight matched ranges in Name cells in all views using an attributed string (bold plus `NSColor.findHighlightColor` background), computed by the same matcher that produced the hit. Content view snippets: Spotlight cannot return snippets, so extract text lazily only for visible rows (TextExtractor, SRCH-072) and show one line around the first hit. Setting "Highlight search terms" (default on).
- **Design:** Use system find-highlight colours so light/dark mode and accessibility contrast work.
- **Feasibility:** partial (content snippets only for formats the TextExtractor supports)
- **Priority:** P1

#### SRCH-025 — Sorting, grouping and relevance ("Search ranking")
- **Windows:** Windows 7+ orders results by "Search ranking" (System.Search.Rank, 0–1000; 1000 = exact match of the whole file name; 0 = not indexed/crawled hit) and then Date modified. File name matches outrank property-only matches, matches in the typed term order outrank others, exact matches outrank substring matches. The user can sort by any column, group (Folder, Type, Date…), and add the "Search ranking" column via the column header context menu (verify availability in Windows 11).
- **Shortcut:** none
- **Mac:** Local relevance score (exact full-name match 1000; name prefix; word prefix; substring; property match; content match; term order bonus; recency tiebreak). For content queries `NSMetadataQueryResultContentRelevanceAttribute` can be blended in. Default sort = relevance until the user clicks a column header. Optional "Search ranking" column.
- **Design:** Sort indicator shows no column while in relevance order (as Windows).
- **Feasibility:** full
- **Priority:** P1

#### SRCH-026 — Open file location
- **Windows:** Right-click a result ▸ "Open file location" (also Windows 10 ribbon Search ▸ Options ▸ "Open file location"; Windows 11 context menu) navigates to the containing folder and selects the item (same window, verify).
- **Shortcut:** none in Windows. Mac proposal: ⌥⌘R. Finder's equivalent ("Show in Enclosing Folder") uses ⌘R, which conflicts with Refresh (Ctrl+R → ⌘R) in MacExplorer; resolve in the global keymap.
- **Mac:** Navigate the current tab to `url.deletingLastPathComponent()`, then select and scroll to the item (do not use `NSWorkspace.activateFileViewerSelecting`, which would open Finder). ⌘-click / middle-click the menu item opens it in a new tab.
- **Design:** Label en "Open File Location", de "Dateispeicherort öffnen".
- **Feasibility:** full
- **Priority:** P0

#### SRCH-027 — File operations on results
- **Windows:** Results behave like normal items: open (Enter/double-click), Open with, Cut/Copy (Ctrl+X/Ctrl+C), Delete (Del → Recycle Bin), Rename (F2), drag and drop to other folders/apps, Properties (Alt+Enter), Preview/Details pane, Share, Compress, Send to. Paste and New folder are unavailable in the results view (it is not a real folder) (verify: Paste greyed out). Dropping onto the empty results area is not accepted; dropping onto a folder result works. Renamed/deleted items update in place.
- **Shortcut:** as in the file operations area (⌘X/⌘C/⌘V, ⌘⌫, ↩ or F2 rename, ⌘I properties per global keymap).
- **Mac:** Result rows are regular `FileItem`s so all command handlers are reused. `validateUserInterfaceItem(_:)` disables Paste, New Folder, New File while the location is `.search`. The drag destination returns `[]` for the background and accepts drops only on folder rows. Rows update via FSEvents (SRCH-028).
- **Design:** Identical context menu to a folder view plus "Open File Location" at the top section.
- **Feasibility:** full
- **Priority:** P0

#### SRCH-028 — Refresh and live updating
- **Windows:** F5 / Ctrl+R re-runs the search. Otherwise results are a snapshot: items renamed/deleted through Explorer update, but newly created matching files do not appear until a refresh (verify).
- **Shortcut:** F5 / Ctrl+R → ⌘R (and F5 where the function key arrives).
- **Mac:** ⌘R re-runs. Spotlight results are live by design (`NSMetadataQuery` keeps updating); keep updates enabled and append new matches without re-sorting unless the user sorted by a column. Crawler results are kept current with an `FSEventStream` on the scope roots (`kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes`). Setting "Keep search results up to date" (default on; off = Windows snapshot behaviour).
- **Design:** New items fade in; removed items disappear; selection is preserved.
- **Feasibility:** full
- **Priority:** P1

#### SRCH-029 — Status bar count, selection info and accessibility announcements
- **Windows:** Status bar shows "N items" (growing while results stream) and "N items selected  X MB". Screen readers get the result count (Windows 10 1909's new search box needed extra NVDA support).
- **Shortcut:** none
- **Mac:** Status bar bound to the result model. On completion post `NSAccessibility.post(element:notification: .announcementRequested, userInfo: [.announcement: "42 items found", .priority: NSAccessibilityPriorityLevel.medium.rawValue])`.
- **Design:** en "42 items" / de "42 Elemente" (use `.stringsdict` plural rules).
- **Feasibility:** full
- **Priority:** P1

#### SRCH-030 — Close search
- **Windows:** Windows 10 ribbon Search ▸ "Close search" (red X); Windows 11 shows a "Close search" button on the command bar while a search is active; the X in the box does the same. All end the search and return to the searched folder with its previous view.
- **Shortcut:** Esc in box (SRCH-004). Mac menu Edit ▸ Find ▸ "Close Search" (no default key equivalent; Esc suffices).
- **Mac:** `SearchController.close()` → pops to the pre-search history entry (not a new entry), restores selection and scroll position.
- **Design:** Close (xmark) button at the trailing end of the search scope bar.
- **Feasibility:** full
- **Priority:** P0

#### SRCH-031 — Hidden and protected items in results
- **Windows:** Results respect View ▸ Show ▸ "Hidden items" and "Hide protected operating system files": hidden items are not returned unless shown (verify for indexed results). Folder Options ▸ Search "Include system directories" / Search options "System files" control whether system folders are searched in non-indexed searches.
- **Shortcut:** Mac ⌘⇧. toggles hidden files (Finder convention; per global keymap).
- **Mac:** Filter `URLResourceValues.isHidden` (dotfiles and `UF_HIDDEN`) unless "Show hidden files" is on. Spotlight: add `kMDItemFSInvisible == 0` to the query when hidden files are off (and post-filter dotfiles).
- **Design:** Same as folder views.
- **Feasibility:** full
- **Priority:** P0

#### SRCH-032 — Inaccessible folders and permission errors
- **Windows:** Folders that cannot be read are silently skipped, without error dialogs; unreachable network paths time out silently.
- **Shortcut:** none
- **Mac:** Crawler `errorHandler` returns `true` (continue) and counts skipped folders. After the search a subtle footnote shows "Some folders couldn't be searched." with "Grant Full Disk Access…" (opens `x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles`). TCC: enumerating ~/Desktop, ~/Documents, ~/Downloads, iCloud Drive, removable and network volumes triggers one-time consent prompts for a non-sandboxed app; ~/Library/Mail, ~/.Trash, Safari data, Time Machine and other users' folders need Full Disk Access. Spotlight results in protected locations may be filtered or require the same access (verify).
- **Design:** No modal alerts during search.
- **Feasibility:** full
- **Priority:** P0

#### SRCH-033 — Performance, cancellation and traversal rules
- **Windows:** No result cap; the search is cancelled when the user navigates away, closes the tab or edits the query; crawls can be slow on large trees.
- **Shortcut:** none
- **Mac:** Crawler built on `getattrlistbulk(2)` (fastest Darwin bulk enumeration; `FileManager.enumerator(at:includingPropertiesForKeys:options:errorHandler:)` as a simpler fallback), with bounded parallelism per device type through a `TaskGroup` (SSD 8, HDD 2, network 2). Do not follow symlinks; do not cross mount points unless the scope is This Mac; skip firmlink duplicates (`/System/Volumes/Data` vs `/`), `.Spotlight-V100`, `.fseventsd`, `.DocumentRevisions-V100`, `/dev`, and `/Volumes` when the scope is `/`. Deduplicate by `(volumeIdentifierKey, fileResourceIdentifierKey)`. Cancellation via Task cancellation and `NSMetadataQuery.stop()`. Results stored as compact structs; views virtualised.
- **Design:** Target: first results under 100 ms for indexed scopes; UI stays at 60/120 fps while streaming.
- **Feasibility:** full
- **Priority:** P0

---

### 4. Matching semantics for plain terms

#### SRCH-034 — Plain-term matching (name, properties, contents)
- **Windows:** A bare term (no property keyword) matches any property in indexed locations: file name (word-prefix matching: "rep" matches "report.docx" and "Monthly report.docx" but historically not "myreport.docx"), properties such as authors, tags, title and type text, and file contents for file types indexed with contents. Non-indexed (crawled) searches match file names by substring (Windows 7 "Find partial matches" behaviour) and look inside contents only if "File contents" is on. Matching ignores case and, by default, diacritics (index setting "Treat similar words with diacritics as different words" is off). 2026: Windows Search "Search by Substring" (Insider builds 26300.8553/26220.8544) finds compound names by inner words ("april" finds "MeetingNotesApril"), two-character queries became supported (KB5089573, May 2026), and File Explorer's This PC search moved to the same indexer path.
- **Shortcut:** none
- **Mac:** Default name matching: case-, diacritic- and width-insensitive substring match over the full file name including the extension, after NFC-normalising both sides (APFS/HFS+ names may be NFD): `name.range(of: term, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)`. Spotlight compilation for a bare term: `(kMDItemFSName == "*term*"cd || kMDItemDisplayName == "*term*"cd || kMDItemTitle == "term*"cdw || kMDItemAuthors == "term*"cdw || kMDItemKeywords == "term*"cdw || kMDItemUserTags == "term*"cdw || kMDItemKind == "term*"cdw || kMDItemTextContent == "term*"cdw)` (Spotlight indexes contents everywhere, so indexed scopes include content like Windows). Crawler: name only, plus content when "File contents" is on. Setting "Match names: anywhere (default) / at the start of words (Windows classic)".
- **Design:** Help page explains why a result can match on content or tags rather than its name; the Details pane shows "Matched in: name / tags / contents".
- **Feasibility:** full
- **Priority:** P0

#### SRCH-035 — Multiple terms: implicit AND, term order
- **Windows:** Space-separated terms are combined with AND; each term may match a different property; term order only affects ranking.
- **Shortcut:** none
- **Mac:** AST `And` of the per-term OR-groups from SRCH-034; evaluator identical for Spotlight and crawler paths.
- **Design:** none
- **Feasibility:** full
- **Priority:** P0

#### SRCH-036 — Wildcards `*` and `?`
- **Windows:** `*` matches zero or more characters, `?` exactly one (DOS style): `*.pdf`, `report??.docx`, `IMG_*2024*`. A term containing wildcards is matched against the whole file name, i.e. implicitly anchored (`a*` = names starting with "a") (verify indexed vs crawled behaviour). Explicit operator form: `System.FileName:~"Mic?osoft W*d"`.
- **Shortcut:** none
- **Mac:** Wildcard terms become an anchored pattern: Spotlight `kMDItemFSName == "report??.docx"cd` (Spotlight supports `*` and `?`); crawler uses a precompiled anchored matcher (`NSPredicate(format: "SELF LIKE[cd] %@")` or a hand-written glob matcher for speed). Escape Spotlight metacharacters (`"`, `\`) in literal parts.
- **Design:** none
- **Feasibility:** full
- **Priority:** P0

#### SRCH-037 — Quoted phrases
- **Windows:** `"exact phrase"` matches the words in sequence; inside quotes keywords and operators are literal; a doubled quote `""` inside a quoted string is a literal quote (`"The ""blue"" team"`); `name:"my file"` restricts a phrase to a property.
- **Shortcut:** none
- **Mac:** Names: case-insensitive substring match of the phrase. Content: Spotlight `kMDItemTextContent == "exact phrase"cd` is tokenised, so treat it as word-AND in Spotlight and optionally verify the exact sequence by text extraction for the visible/first N results (setting "Verify exact phrases in contents", default on for ≤ 500 results).
- **Design:** none
- **Feasibility:** full (names) / partial (exact content phrase verification limited to extractable formats)
- **Priority:** P0

#### SRCH-038 — Fuzzy matching / typo tolerance (2026)
- **Windows:** 2026 Windows Search tolerates typos, dropped/extra letters and partial words for apps (e.g. "utlook" finds Outlook). Typo tolerance for files in File Explorer is not documented (verify).
- **Shortcut:** none
- **Mac:** Optional "Fuzzy name matching" (default off): Damerau–Levenshtein distance ≤ 1 for terms ≥ 5 characters, applied in the evaluator on names; fuzzy hits rank below exact hits. Spotlight path: broaden to prefix query then post-filter.
- **Design:** Setting under Settings ▸ Search ▸ Advanced.
- **Feasibility:** partial (not part of Spotlight; name-only)
- **Priority:** P2

#### SRCH-039 — Windows 7 legacy search options (partial matches, natural language, include subfolders)
- **Windows:** Windows 7 Folder Options ▸ Search had "What to search: In indexed locations, search filenames and contents. In non-indexed locations, search file names only (default) / Always search file names and contents", and "How to search: Include subfolders in search results when searching in file folders (on), Find partial matches (on), Use natural language search (off), Don't use the index when searching in file folders for system files (off)". Windows 8+ removed all but the last.
- **Shortcut:** none
- **Mac:** Map to MacExplorer settings: include subfolders = default scope (SRCH-010); partial matches = name matching mode (SRCH-034); natural language = SRCH-065.
- **Design:** Not exposed as separate Windows 7 checkboxes; covered by the equivalent modern settings.
- **Feasibility:** full (via equivalents)
- **Priority:** P2

---

### 5. Advanced Query Syntax (AQS): grammar and operators

#### SRCH-040 — AQS grammar, Boolean operators and precedence
- **Windows:** Grammar (Microsoft Learn): `<query> ::= <basic query> | ( <query> ) | <query> AND <query> | <query> <query> | <query> OR <query> | NOT <query>`. AND/OR/NOT must be UPPERCASE; lowercase "and/or/not" are ordinary words. Whitespace = AND. Mixed AND/OR bind strictly left to right regardless of operator ("apple AND pear OR plum" = "(apple AND pear) OR plum"; "apple OR pear AND plum" = "(apple OR pear) AND plum"). Parentheses group. AQS is case-insensitive except for the Boolean keywords. Malformed input never produces an error: unrecognised syntax is treated as plain search text. The Windows ribbon inserts invisible LEFT-TO-RIGHT MARK characters (U+200E) into date values, so pasted Windows queries contain them.
- **Shortcut:** none
- **Mac:** Pure-Swift lexer + recursive-descent parser in the UI-free core module (`MacExplorerCore/Search/AQS`), producing a `Sendable` AST: `indirect enum QueryNode { case and([QueryNode]), or([QueryNode]), not(QueryNode), leaf(PropertyRef?, Operator, Value) }`. Tokens: WORD, PHRASE, LPAREN, RPAREN, PROPERTY(name + ':'), OPERATOR (`=`, `<`, `>`, `<=`, `>=`, `<>`, `≠`, `≤`, `≥`, `-`, `~<`, `~>`, `~=`, `~~`, `~!`, `~`, `$=`, `$$`, `$<`), RANGE (`..`), EMPTY (`[]`), AND/OR/NOT (case-sensitive). Input normalisation: strip U+200E, U+200F, U+202A–U+202E, U+2066–U+2069; NFC; collapse whitespace. AND/OR are folded left to right exactly as specified. Lenient recovery: any token sequence that fails to parse is re-lexed as WORD tokens. Two back ends consume the AST: `SpotlightCompiler` (AST → MDQuery string → `NSPredicate(fromMetadataQueryString:)`) and `Evaluator` (AST → closure over `FileRecord` for crawler, archive and current-folder-only paths). Hundreds of golden tests (input → AST → Spotlight string → evaluator result on a fixture tree).
- **Design:** Syntax help popover ("?" button in the search options) lists keywords and examples in the UI language.
- **Feasibility:** full
- **Priority:** P0

#### SRCH-041 — Property restrictions `prop:value` and value groups
- **Windows:** `property:restriction` where property is a UI-language keyword (`author`, `size`, `kind`) or a canonical name (`System.Author`). Without an explicit operator, string properties use COP_WORD_STARTSWITH (`$<`, word-prefix) and all other types use equality (`=`). A restriction can be a group: `author:(john OR joanne)`, `tags:(red blue)` (= AND). If a property has multiple values, the item matches when at least one value satisfies the restriction. An unknown keyword (`foo:bar`) is searched as plain text.
- **Shortcut:** none
- **Mac:** `PropertyRegistry` maps every keyword (English, German, canonical `System.*`) to a `PropertyDescriptor { id, type: .string/.number/.date/.bool/.enumeration, spotlightAttributes: [String], extractor: (FileRecord) -> [Value] }`. Default operator per type as in Windows. Multi-valued properties (tags, authors, kind) use "any value matches". Unknown keywords fall back to WORD.
- **Design:** Autocomplete of property names in the dropdown (SRCH-064).
- **Feasibility:** full
- **Priority:** P0

#### SRCH-042 — Comparison and range operators
- **Windows:** `=` (COP_EQUAL), `<>`/`≠`/`-`/`NOT` (not equal; `System.Kind:- -picture` does not cancel out), `<`, `>`, `<=`/`≤`, `>=`/`≥`, and ranges `a..b` (inclusive): `size:>500` (bytes), `date:>11/13/21`, `size:5kb..10kb`, `datemodified:1/1/2024..1/31/2024`, `year:>1980 <1990`.
- **Shortcut:** none
- **Mac:** Operators map to Spotlight `==`, `!=`, `<`, `>`, `<=`, `>=` and `InRange(attr, min, max)`; for dates the range end is extended to the end of the day/period so "..b" includes all of day b. Evaluator implements the same semantics with `Comparable` values.
- **Design:** none
- **Feasibility:** full
- **Priority:** P0

#### SRCH-043 — String operators (`~<`, `~>`, `~=`, `~~`, `~!`, `~`, `$=`, `$$`, `$<`)
- **Windows:** `~<` value starts with (`System.FileName:~<"C++ Primer"`), `~>` ends with, `~=`/`~~` contains (substring, "round" matches "ground rules"), `~!` does not contain, `~` DOS wildcards (`~"Mic?osoft W*d"`), `$=`/`$$` word/phrase equality (words in sequence), `$<` word starts with (default for strings).
- **Shortcut:** none
- **Mac:** Spotlight: starts `== "v*"cd`, ends `== "*v"cd`, contains `== "*v*"cd`, not contains `!= "*v*"cd`, wildcard pattern as-is, word equal `== "v"cdw`, word starts `== "v*"cdw` (the `w` word-based modifier is used by Finder's raw queries although the legacy Apple guide documents only `c` and `d`). Evaluator: `hasPrefix`/`hasSuffix`/`range(of:)` with insensitive options; word tokenisation via `String.enumerateSubstrings(in:options: .byWords)` (plus camelCase and `_`/`-` splitting for names).
- **Design:** Documented in the syntax help.
- **Feasibility:** full
- **Priority:** P2

#### SRCH-044 — Empty value `[]` (no value)
- **Windows:** `[]` denotes "no value": `System.Keywords:=[]` / `tags:[]` finds untagged items; `System.Photo.DateTaken:-[]` finds items that have a date taken.
- **Shortcut:** none
- **Mac:** Spotlight has no "attribute missing" operator, so `prop:=[]` compiles to "all items in scope" AND NOT (`attr == "*"`), i.e. `!(kMDItemUserTags == "*")`; `prop:-[]` compiles to `attr == "*"`. Evaluator checks for empty/nil values.
- **Design:** none
- **Feasibility:** full
- **Priority:** P2

#### SRCH-045 — Negation shorthand `-term` and `NOT`
- **Windows:** `NOT term` excludes; `social NOT security`; `prop:NOT value`; a leading minus `-term` also negates in AQS (COP_NOTEQUAL symbol `-`) (verify as bare-term shorthand in File Explorer).
- **Shortcut:** none
- **Mac:** Lexer: a `-` directly followed by a WORD/PHRASE/PROPERTY at a term start becomes NOT; a `-` inside a word (e.g. "e-mail", "2024-05") stays literal.
- **Design:** none
- **Feasibility:** full
- **Priority:** P1

#### SRCH-046 — Canonical property names and custom properties
- **Windows:** Canonical names `System.Size:>1kb`, `System.Author:Jacobs`, `System.FileExtension:=".txt"`, enumerations `System.Priority:System.Priority#High`, Booleans `System.IsDeleted:System.StructuredQueryType.Boolean#True`, relative dates `System.ItemDate:System.StructuredQueryType.DateTime#Today`, ISO-8601 dates (Windows 8+). Custom registered properties are queryable (Windows 7+). Canonical syntax is language-independent.
- **Shortcut:** none
- **Mac:** `PropertyRegistry` accepts `System.*` canonical names for every supported property (table in section 16), `System.StructuredQueryType.Boolean#True/False`, `System.StructuredQueryType.DateTime#Today/Yesterday/ThisWeek/LastWeek/ThisMonth/LastMonth/ThisYear/LastYear/NextWeek/NextMonth/NextYear`, and additionally raw Spotlight attribute names (`kMDItemPixelWidth:>4000`) as a Mac power-user extension (any `kMDItem*` attribute passes straight through to Spotlight).
- **Design:** none
- **Feasibility:** full (Windows-only properties without a macOS counterpart evaluate to no value)
- **Priority:** P2

#### SRCH-047 — Localised keywords
- **Windows:** Since Windows 7, mnemonic keywords work in the current UI language only (German keywords on German Windows, English only on English Windows); canonical `System.*` names work everywhere; operators (`<`, `>`, `=`, `..`) and AND/OR/NOT canonical forms are not localised.
- **Shortcut:** none
- **Mac:** Superset: English keywords always work, plus the keywords of the current app language (German keyword table in section 16; proposals to verify against German Windows), plus canonical names. When the app language is German, `UND`/`ODER`/`NICHT` are accepted as Boolean operators in addition to AND/OR/NOT (verify whether German Windows accepts them). Keyword tables live in `Localizable.xcstrings`-backed dictionaries so further languages can be added.
- **Design:** Syntax help shows keywords of the UI language first, English in parentheses.
- **Feasibility:** full
- **Priority:** P1

#### SRCH-048 — `store:` scope keyword
- **Windows:** `store:desktop|files|outlook|oe|mapi|csc` limits results to a data store (files vs Outlook mail vs offline files); `System.Search.Store:file`.
- **Shortcut:** none
- **Mac:** `store:files` = files only; `store:mail`/`store:outlook` = Mail messages (`kMDItemContentType == "com.apple.mail.emlx"`; ~/Library/Mail needs Full Disk Access); `csc`/`oe` not applicable.
- **Design:** none
- **Feasibility:** partial (Outlook/Offline Files stores do not exist on macOS)
- **Priority:** P2

---

### 6. AQS property keywords

#### SRCH-049 — `name:` / `filename:` / `file:`
- **Windows:** `name:` matches the display name (System.ItemNameDisplay); `filename:`/`file:` matches System.FileName (with extension). Word-prefix by default; supports wildcards and all string operators (`name:~<"Invoice"`, `name:"annual report"`).
- **Shortcut:** none
- **Mac:** `kMDItemFSName` (file name with extension) and `kMDItemDisplayName` (respects hidden extensions/localised names); crawler uses `URLResourceValues.name` / `localizedName`.
- **Design:** none
- **Feasibility:** full
- **Priority:** P0

#### SRCH-050 — `ext:` / `fileext:` and `type:`
- **Windows:** `ext:.pdf` or `ext:pdf` → System.FileExtension. `type:` matches the file type (System.ItemTypeText / System.ItemType): `type:pdf`, `type:.txt`, `type:"Text Document"`.
- **Shortcut:** none
- **Mac:** `ext:` → `kMDItemFSName == "*.pdf"c` (Spotlight) / `url.pathExtension` case-insensitive (crawler); leading dot optional; multiple via `ext:(pdf OR docx)`. `type:` → matches the extension, the UTI (`kMDItemContentType == "com.adobe.pdf"`) or the localized kind string (`kMDItemKind == "*PDF*"cd`, crawler `URLResourceValues.localizedTypeDescription`).
- **Design:** none
- **Feasibility:** full
- **Priority:** P0

#### SRCH-051 — `kind:` and all kind values
- **Windows:** `kind:` → System.Kind (multi-valued, non-localised values compared case-insensitively). Kind hierarchy: Item › Folder, Program, Game, WebHistory, Feed, Document, Link, Movie, Music, RecordedTV, Video, Picture, Communications › (Calendar, Contact, E-Mail, Task, Journal, Note, InstantMessage). Ribbon/menu "Kind" list: Calendar, Communication, Contact, Document, E-mail, Feed, Folder, Game, Instant Message, Journal, Link, Movie, Music, Note, Picture, Playlist, Program, Recorded TV, Saved Search, Task, Video, Web History, Unknown (verify exact list and order on 24H2). Selecting inserts `kind:=<value>` (e.g. `kind:=document`). Aliases accepted in AQS: `docs`, `pics`, `im`, `folders`, `programs`, `everything`, `email`, `communications`, `contacts`, `meetings`, `tasks`, `notes`, `text`, `spreadsheets`, `presentations`, `music`, `videos`, `favorites`. The saved-search kindList accepts calendar, communication, contact, document, email, feed, folder, game, instantmessage, journal, link, movie, music, note, picture, program, recordedtv, searchfolder, task, video, webhistory, item, other.
- **Shortcut:** none
- **Mac:** `KindMap` (code table, unit-tested) from Windows kind → UTType conformance set, checked with `UTType.conforms(to:)` on `URLResourceValues.contentType` (crawler) or `kMDItemContentTypeTree == "<uti>"` (Spotlight). Full table in section 16. Values without a Mac equivalent (game, recordedtv, webhistory, journal, task, feed) match only the Windows file extensions if present (.wtv, .dvr-ms, .jnt, .rss) or nothing.
- **Design:** The Kind menu lists all Windows values in Windows order (fidelity), each with an SF Symbol; values without a macOS equivalent stay in the list and simply return no results.
- **Feasibility:** partial (game, recorded TV, web history, journal, task, feed have no macOS file equivalents)
- **Priority:** P0

#### SRCH-052 — `size:` buckets, units and comparisons
- **Windows:** System.Size. Named buckets (Windows 10/11): Empty (0 KB), Tiny (0 – 16 KB), Small (16 KB – 1 MB), Medium (1 – 128 MB), Large (128 MB – 1 GB), Huge (1 – 4 GB), Gigantic (> 4 GB); keywords `size:empty|tiny|small|medium|large|huge|gigantic`. (Windows 7 used smaller buckets: Tiny 0–10 KB, Small 10–100 KB, Medium 100 KB–1 MB, Large 1–16 MB, Huge 16–128 MB, Gigantic > 128 MB.) Numbers default to bytes; units KB/MB/GB (binary, 1 KB = 1024 bytes); comparisons and ranges: `size:>500`, `size:>10MB`, `size:<=1kb`, `size:5kb..10kb`. Without an operator `=` is assumed.
- **Shortcut:** none
- **Mac:** `kMDItemFSSize` (logical size) / `URLResourceValues.fileSize` (`totalFileSize` for packages when listed as items). Bucket table as constants (single source of truth, tests at each boundary): Empty = 0; Tiny = 1 B … 16 KiB; Small = >16 KiB … 1 MiB; Medium = >1 MiB … 128 MiB; Large = >128 MiB … 1 GiB; Huge = >1 GiB … 4 GiB; Gigantic = >4 GiB (exact boundary inclusivity: verify on Windows). Units parsed case-insensitively: B, KB, MB, GB, TB (TB as extension), German "KB/MB/GB"; decimal separators per locale (`1,5MB` in German, `1.5MB` in English, both accepted). Folders have no size and never match size filters (Windows behaviour).
- **Design:** Size menu shows the bucket label with its range as in Windows.
- **Feasibility:** full
- **Priority:** P0

#### SRCH-053 — Date properties: `datemodified:`, `datecreated:`, `dateaccessed:`, `date:`, `datetaken:` and others
- **Windows:** `datemodified:`/`modified:` (System.DateModified), `datecreated:`/`created:` (System.DateCreated), `dateaccessed:`/`accessed:` (System.DateAccessed), `date:` (System.ItemDate, a kind-dependent "primary" date), `datetaken:` (System.Photo.DateTaken), `datelastprinted:`, `received:`/`sent:` (mail), `due:`/`duedate:`, `anniversary:`, `birthday:`.
- **Shortcut:** none
- **Mac:** datemodified → `kMDItemFSContentChangeDate` / `.contentModificationDateKey`; datecreated → `kMDItemFSCreationDate` / `.creationDateKey`; dateaccessed → `kMDItemLastUsedDate` ("Last opened", Spotlight) with crawler fallback `.contentAccessDateKey` (note: APFS updates atime lazily, so document that Date accessed means "last opened" on macOS); date → kind-dependent: images `kMDItemContentCreationDate` (EXIF DateTimeOriginal), mail `kMDItemContentCreationDate`, else modified date; datetaken → `kMDItemContentCreationDate` for images, crawler via ImageIO `CGImageSourceCopyPropertiesAtIndex` → `kCGImagePropertyExifDateTimeOriginal`; dateadded (Mac extension) → `kMDItemDateAdded` / `.addedToDirectoryDateKey`; datelastprinted/due/anniversary/birthday: no file equivalent.
- **Design:** none
- **Feasibility:** partial (print date, due date, contact dates have no macOS file metadata)
- **Priority:** P0

#### SRCH-054 — Relative date keywords
- **Windows:** `today`, `yesterday`, `tomorrow`, `this week`, `last week`, `next week`, `this month`, `last month`, `next month`, `this year`, `last year`, `next year`, `past week`/`past month`/`past year`, `coming week`/`coming month`/`coming year`, weekday names and ranges (`Monday..Wednesday`), month names (`February`), and the grouping labels `earlier this week`, `earlier this month`, `earlier this year`, `a long time ago` (verify which of the grouping labels AQS accepts). Ribbon/menu Date modified entries: Today, Yesterday, This week, Last week, This month, Last month, This year, Last year (inserted as `datemodified:this week` etc.). Weeks follow the locale's first day of the week.
- **Shortcut:** none
- **Mac:** Resolve keywords to half-open `[start, end)` intervals with an injectable clock and `Calendar.current` (locale first weekday: Monday in de_DE, Sunday in en_US). Spotlight: `InRange(attr, $time.today, $time.today(+1))`, yesterday `$time.today(-1)..$time.today`, this week `$time.this_week..$time.this_week(1)`, last week `$time.this_week(-1)..$time.this_week`, this/last month `$time.this_month(±n)`, this/last year `$time.this_year(±n)`. Because `$time.this_week` uses Spotlight's own calendar, the compiler emits absolute `$time.iso(...)` bounds computed by our calendar so Spotlight and crawler results agree exactly. `past week` = last 7×24 h up to now (verify), `coming` = next period. German keywords: heute, gestern, morgen, diese Woche, letzte Woche, nächste Woche, diesen Monat, letzten Monat, dieses Jahr, letztes Jahr (proposal).
- **Design:** none
- **Feasibility:** full
- **Priority:** P0

#### SRCH-055 — Absolute dates, ranges and ISO-8601
- **Windows:** Absolute dates in the locale's short date format (`datemodified:1/26/2010` en-US, `26.01.2010` de-DE), optional time (`10/15/2002 19:00` = that minute), comparisons (`>1/1/2024`), inclusive ranges (`1/1/2024..1/31/2024`); Windows 8+ also accepts ISO-8601 `YYYY-MM-DDThh:mm:ss[TZD]`. A date without time means the whole day. A year alone (`datemodified:2023`) matches that year (verify).
- **Shortcut:** none
- **Mac:** Parse with `Date.FormatStyle`/`DateFormatter` for the current locale's short date (and medium), plus ISO-8601 (`ISO8601DateFormatter` with and without time/zone), plus `yyyy`, `yyyy-MM`. Day precision → `[startOfDay, nextDay)`; minute precision → `[minute, minute+60 s)`. Two-digit years resolved with a 50-year window like Windows.
- **Design:** Date picker in the dropdown (SRCH-064) produces locale-formatted text.
- **Feasibility:** full
- **Priority:** P0

#### SRCH-056 — `author:` / `authors:` / `by:`
- **Windows:** System.Author (multi-valued); `author:"Stephen King"`, `author:(john OR joanne)`.
- **Shortcut:** none
- **Mac:** `kMDItemAuthors` (Spotlight). Crawler fallback: PDFKit `PDFDocument.documentAttributes[.authorAttribute]`, `NSAttributedString` document attributes (`.author`) for doc/docx/rtf/odt, ID3/iTunes artist via `AVURLAsset.metadata` for audio.
- **Design:** none
- **Feasibility:** full
- **Priority:** P1

#### SRCH-057 — `tags:` / `tag:` / `keywords:`
- **Windows:** System.Keywords (tags stored inside files: Office, JPEG XMP, etc.); `tags:vacation`, `tags:[]` untagged.
- **Shortcut:** none
- **Mac:** Union of Finder tags `kMDItemUserTags` (attribute name used as string; not exported as a constant in MDItem.h) / `URLResourceValues.tagNames`, and embedded keywords `kMDItemKeywords` (Spotlight) or ImageIO IPTC keywords (crawler).
- **Design:** Tag values offered as suggestions (SRCH-064) from `NSMetadataQuery.valueListAttributes = ["kMDItemUserTags"]`.
- **Feasibility:** full
- **Priority:** P1

#### SRCH-058 — `rating:`
- **Windows:** System.Rating is stored as 1–99 (1 star = 1, 2 = 25, 3 = 50, 4 = 75, 5 = 99; 0/empty = unrated). AQS accepts numeric comparisons and star forms (`rating:4 stars`, `rating:>=4 stars`, `rating:unrated`) (verify accepted forms).
- **Shortcut:** none
- **Mac:** `kMDItemStarRating` (0–5) from embedded metadata; MacExplorer ratings written by the properties feature (xattr `com.apple.metadata:kMDItemStarRating`, verify Spotlight import) are read the same way. Parser accepts 0–5 stars and Windows' 1–99 scale (values > 5 are converted: 1→1, 25→2, 50→3, 75→4, 99→5).
- **Design:** none
- **Feasibility:** partial (depends on files carrying rating metadata)
- **Priority:** P2

#### SRCH-059 — `content:` / `contents:`
- **Windows:** Restricts a term to file contents (System.Search.Contents): `contents:"quarterly results"`. In indexed locations uses the full-text index; in non-indexed locations requires "File contents" to be enabled or the keyword forces it (verify).
- **Shortcut:** none
- **Mac:** Spotlight `kMDItemTextContent == "term*"cdw` (query-only attribute; cannot be fetched). Non-indexed: `ContentMatcher` via TextExtractor (SRCH-072). The keyword forces a content search in non-indexed scopes regardless of the option.
- **Design:** none
- **Feasibility:** full (indexed) / partial (non-indexed formats limited to extractors)
- **Priority:** P1

#### SRCH-060 — Document and general properties: `title:`, `subject:`/`about:`, `comment(s):`, `category:`, `company:`, `status:`, `importance:`/`priority:`, `lastsavedby:`, `documentmanager:`, `revisionnumber:`, `documentformat:`, `pages:`, `wordcount:`, `owner:`
- **Windows:** Office/document properties from property handlers; `slidecount:>20` for presentations.
- **Shortcut:** none
- **Mac:** title → `kMDItemTitle`; subject → `kMDItemSubject`; comment → `kMDItemFinderComment` + `kMDItemComment`; category → `kMDItemKeywords` (closest equivalent); company → `kMDItemOrganizations`; pages/slidecount → `kMDItemNumberOfPages`; owner → `kMDItemFSOwnerUserID` (name → uid via `getpwnam`); lastsavedby/revisionnumber/documentformat → `kMDItemEditors`/`kMDItemVersion`/`kMDItemContentType`; status/importance/documentmanager/wordcount: no macOS attribute → no value.
- **Design:** none
- **Feasibility:** partial (several Office-only properties are not in Spotlight)
- **Priority:** P2

#### SRCH-061 — Media properties (music, pictures, video)
- **Windows:** Music: `artist:`/`by:`, `album:`, `albumartist:`, `genre:`, `year:`, `track:`, `length:`/`duration:`, `bitrate:`/`rate:`, `composer:`. Pictures: `cameramake:`, `cameramodel:`, `dimensions:` (`8X10`, `1920x1080`), `width:`, `height:`, `orientation:landscape|portrait`, `datetaken:`, `flash:`, `iso:`, `fstop:`. Video: `length:`, `framewidth:`, `frameheight:`, `framerate:`, `director:`. Duration buckets for `length:` (Very short < 1 min, Short 1–5 min, Medium 5–30 min, Long 30–60 min, Very long > 60 min) (verify).
- **Shortcut:** none
- **Mac:** artist → `kMDItemAuthors` (audio), album → `kMDItemAlbum`, genre → `kMDItemMusicalGenre`, year → `kMDItemRecordingYear`, track → `kMDItemAudioTrackNumber`, length → `kMDItemDurationSeconds`, bitrate → `kMDItemAudioBitRate`, composer → `kMDItemComposer`, width/height → `kMDItemPixelWidth`/`kMDItemPixelHeight`, dimensions → both, cameramake/model → `kMDItemAcquisitionMake`/`kMDItemAcquisitionModel`, orientation → `kMDItemOrientation` (0 landscape, 1 portrait), flash → `kMDItemFlashOnOff`, iso → `kMDItemISOSpeed`, fstop → `kMDItemFNumber`, director → `kMDItemDirector`. Crawler fallbacks: ImageIO (EXIF/TIFF/IPTC), `AVURLAsset.load(.duration, .commonMetadata)`.
- **Design:** "Other properties" menu shows these per folder template (SRCH-078).
- **Feasibility:** full
- **Priority:** P2

#### SRCH-062 — Communication/contact properties and Boolean `is:`/`has:` properties
- **Windows:** Mail: `from:`/`organizer:`, `to:`, `cc:`, `bcc:`, `subject:`, `received:`/`sent:`, `hasattachment(s):true`, `attachment:name`, `isread:`/`is:read`, `isflagged:`/`has:flag`, `followupflag:`, `importance:`, `iscompleted:`, `isrecurring:`, `isonline:`, `isdeleted:`, `is:attachment`. Contacts: `firstname:`, `lastname:`, `jobtitle:`, `businesscity:`, `homephone:`, `mobilephone:`, `birthday:`, etc.
- **Shortcut:** none
- **Mac:** Mail (.emlx) via Spotlight: from → `kMDItemAuthorEmailAddresses`/`kMDItemAuthors`, to/cc → `kMDItemRecipientEmailAddresses`/`kMDItemRecipients`, subject → `kMDItemSubject`, received → `kMDItemContentCreationDate`. .vcf contacts: `kMDItemTitle`/`kMDItemPhoneNumbers`/`kMDItemEmailAddresses`. Flags/read/recurring/completed and most contact fields have no Spotlight equivalents. Needs Full Disk Access for ~/Library/Mail.
- **Design:** Keywords accepted; unsupported ones yield no matches silently (as Windows does for missing properties).
- **Feasibility:** partial (Outlook/PIM-only properties)
- **Priority:** P2

#### SRCH-063 — `folder:` / `under:` / `path:` / `in:` / `foldername:` / `folderpath:`
- **Windows:** `folder:downloads`, `foldername:MyDocuments`/`in:MyDocuments` restrict results to items whose containing folder (name or path) matches; `System.ItemFolderPathDisplay` / `System.ItemFolderNameDisplay`; "Folder path" in the ribbon's Other properties (verify inserted keyword).
- **Shortcut:** none
- **Mac:** Spotlight `kMDItemPath == "*/<value>/*"cd` for name-contains semantics; `path:` with an absolute path compiles to a scope restriction instead (faster). Crawler compares against the parent path components.
- **Design:** none
- **Feasibility:** full
- **Priority:** P1

#### SRCH-064 — Filter suggestions while typing (Windows 7 Search Builder heritage)
- **Windows:** Windows 7's search box dropdown ("Search Builder") offered "Add a search filter" links (Kind, Date modified, Type, Size, Name, Authors, Tags…, depending on library/template). Choosing a date filter popped up a calendar (click, drag or shift-click for ranges, plus quick choices such as "A long time ago", "Earlier this year", "Earlier this month", "Last week", "Earlier this week", "Yesterday"); other filters showed value lists from the current folder (authors, tags, types). Each chosen filter disappeared from the list. Windows 10 kept a date range picker for date values (removed in Windows 11, per user reports). Windows 10 1909+/Windows 11 no longer suggest filters.
- **Shortcut:** none
- **Mac:** Dropdown section "Add a Search Filter" (template-dependent). Typing a keyword followed by ":" opens a value popover: `datemodified:` → `NSDatePicker` (graphical style, range selection) + quick choices; `kind:` → kind list; `size:` → bucket list; `tags:`/`author:`/`type:` → values with counts from `NSMetadataQuery.valueListAttributes` (e.g. `["kMDItemUserTags", "kMDItemAuthors", "kMDItemKind"]`, results via `valueLists` as `NSMetadataQueryAttributeValueTuple`) for indexed scopes, or from the current folder's items otherwise.
- **Design:** Mac-typical popover anchored to the caret position in the field.
- **Feasibility:** full
- **Priority:** P2

#### SRCH-065 — Natural language queries (NQS) and semantic search (Copilot+ PCs)
- **Windows:** Windows 7 had "Use natural language search" (Natural Query Syntax, e.g. "email from john sent yesterday"); search-ms supports `syntax=nqs`. Windows 11 on Copilot+ PCs (2025): "Improved Windows Search" with semantic indexing in the File Explorer search box, taskbar and Settings: natural-language queries such as "bridge at sunset" (photos) or "Europe trip budget" (documents) for indexed local files (.txt, .pdf, .docx, .doc, .rtf, .pptx, .ppt, .xls, .xlsx; .jpg, .jpeg, .png, .gif, .bmp, .ico), offline on the 40+ TOPS NPU, in English, Chinese, French, German, Japanese, Spanish; cloud files added later.
- **Shortcut:** none
- **Mac:** Two-stage, opt-in ("Natural language search", Settings ▸ Search): (1) FoundationModels (`LanguageModelSession` with a `@Generable` struct describing an AQS AST) translates natural language into a structured query shown back to the user as AQS text before running; (2) semantic content for images via Spotlight (macOS indexes text recognised in images) plus an optional MacExplorer semantic index: Vision `VNClassifyImageRequest` labels + `NLEmbedding.sentenceEmbedding(for:)` vectors for document text, stored in SQLite, built in the background for opted-in folders. Only on Apple Intelligence-capable Macs; hidden elsewhere.
- **Design:** A sparkle toggle in the search field ("Natural language") rather than guessing automatically.
- **Feasibility:** partial (quality and coverage differ from Copilot+; needs Apple Intelligence hardware)
- **Priority:** P2

---

### 7. Search options for non-indexed locations and Folder Options ▸ Search

#### SRCH-066 — "File contents" option
- **Windows:** Search options ▸ Advanced options ▸ "File contents" (Windows 10 ribbon: Advanced options ▸ "In non-indexed locations" ▸ "File contents"). When checked, crawled (non-indexed) searches also look inside files using the installed IFilters; indexed locations always search contents for file types indexed with contents. Default: off. Equivalent to Folder Options ▸ Search ▸ "Always search file names and contents (this might take several minutes)" (same setting, `HKCU\...\Explorer\Search\PrimaryProperties\UnindexedLocations\SearchOnly` (verify)).
- **Shortcut:** none
- **Mac:** `SearchOptions.fileContents` persisted globally (Windows persists it globally too). When on, the crawler routes each candidate file through `ContentMatcher` (SRCH-072), limited by concurrency and a per-file size cap (default 100 MB, configurable). Indexed scopes are unaffected (Spotlight always has contents).
- **Design:** Checkable menu item in the Search Options menu; state also shown as a toggle chip in the scope bar ("Contents").
- **Feasibility:** full
- **Priority:** P1

#### SRCH-067 — "System files" option
- **Windows:** Search options ▸ Advanced options ▸ "System files" (default **on**); Folder Options ▸ Search ▸ "Include system directories" (default on). When on, non-indexed searches include system directories (e.g. C:\Windows) and files with the System attribute. Turning it off speeds up personal-file searches.
- **Shortcut:** none
- **Mac:** When on, the crawler also descends into `/System`, `/Library`, `/usr`, `/bin`, `/sbin`, `/private`, `/opt`, `~/Library`, and into package contents; when off these are skipped (and packages are leaf items). For Spotlight scopes, off adds `kMDItemPath != "/System/*"` style exclusions for the same roots. Default on (Windows parity).
- **Design:** Label en "System files", de "Systemdateien".
- **Feasibility:** full
- **Priority:** P1

#### SRCH-068 — "Zipped (compressed) folders" option
- **Windows:** Search options ▸ Advanced options ▸ "Zipped (compressed) folders" (default off); Folder Options ▸ Search ▸ "Include compressed files (ZIP, CAB...)". Enables SRCH-017.
- **Shortcut:** none
- **Mac:** `SearchOptions.includeArchives` → activates `ArchiveSearchProvider` for crawled scopes and, for Spotlight scopes, a follow-up pass that lists archives found by `kMDItemContentTypeTree == "public.archive"` inside the scope and searches their entries.
- **Design:** Label en "Zipped (compressed) folders", de proposal "ZIP-komprimierte Ordner".
- **Feasibility:** full
- **Priority:** P1

#### SRCH-069 — "Change indexed locations"
- **Windows:** Search options ▸ Advanced options ▸ "Change indexed locations" (Windows 10 ribbon: Advanced options ▸ "Change indexed locations") opens the Indexing Options dialog (Modify, Advanced, Pause; status line such as "Indexing complete." and the number of items indexed).
- **Shortcut:** none
- **Mac:** Opens MacExplorer's Settings ▸ Search ▸ Index pane (SRCH-100) with a prominent "Open Spotlight Settings…" button (`NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Spotlight-Settings.extension")!)`; "Search Privacy…" inside it lists excluded folders).
- **Design:** Label en "Change Indexed Locations…", de proposal "Indizierte Orte ändern …".
- **Feasibility:** partial (Spotlight locations are managed by System Settings, not by the app)
- **Priority:** P1

#### SRCH-070 — Folder Options ▸ Search ▸ "Don't use the index when searching in file folders for system files (searches might take longer)"
- **Windows:** Under "How to search"; default off. When on, File Explorer bypasses the index and crawls (grep) even indexed locations, which finds files the index would miss at the cost of speed.
- **Shortcut:** none
- **Mac:** `SearchOptions.bypassIndex` → always use the crawler (plus `ContentMatcher` when File contents is on), never Spotlight. Useful when Spotlight is broken or incomplete.
- **Design:** Settings ▸ Search ▸ "Don't use the Spotlight index when searching folders (searches might take longer)".
- **Feasibility:** full
- **Priority:** P1

#### SRCH-071 — Folder Options ▸ Search ▸ "When searching non-indexed locations" and Restore Defaults
- **Windows:** Group "When searching non-indexed locations" with "Include system directories" (on), "Include compressed files (ZIP, CAB...)" (off), "Always search file names and contents (this might take several minutes)" (off). A "Restore Defaults" button resets the Search tab. These are the same settings as the Search options menu toggles (SRCH-066–068), kept in sync.
- **Shortcut:** none
- **Mac:** Settings ▸ Search pane mirrors the Folder Options Search tab exactly (same groups, same defaults) and binds to the same `SearchOptions` store as the menu toggles; "Restore Defaults" resets them.
- **Design:** SwiftUI `Form` with sections "How to search" and "When searching non-indexed locations".
- **Feasibility:** full
- **Priority:** P1

#### SRCH-072 — Content search engine for non-indexed locations (IFilter equivalent)
- **Windows:** Crawled content search uses installed IFilters (plain text, Office, PDF if a filter is installed, HTML, XML…). Index settings decide per extension whether contents are indexed ("Index Properties Only" vs "Index Properties and File Contents").
- **Shortcut:** none
- **Mac:** `TextExtractor` registry keyed by UTType: plain text (`public.plain-text`, source code, CSV, JSON, XML, HTML stripped) streamed in 1 MB chunks with encoding detection (BOM, UTF-8 validation, `NSString.stringEncoding(for:encodingOptions:convertedString:usedLossyConversion:)` fallback) and boundary overlap so matches spanning chunks are found; PDF via `PDFDocument(url:)?.string` (page by page, cancellable); RTF/RTFD/DOC/DOCX/ODT/HTML/webarchive via `NSAttributedString(url:options:documentAttributes:)` with the matching `.documentType`; XLSX/PPTX/ODS/ODP/Pages-exported XML via libarchive + XML text nodes; images optionally via Vision `VNRecognizeTextRequest` (off by default, slow). Unknown binary types: optional `mdimport -t -d2 <file>` fallback to reuse installed Spotlight importers (P2, verify output format). All extraction off the main actor, bounded by a `TaskGroup` and per-file timeout.
- **Design:** Settings ▸ Search ▸ Advanced ▸ "Content types searched" list with checkboxes (mirrors Windows' File Types tab conceptually).
- **Feasibility:** partial (proprietary formats without an extractor are not searched)
- **Priority:** P1

---

### 8. Windows 10 "Search Tools" ribbon (Search tab)

#### SRCH-073 — Contextual Search tab
- **Windows:** Windows 8/10: clicking into the search box (later builds: after a search runs) shows a contextual ribbon tab "Search" under the coloured header "Search Tools" and selects it automatically; it disappears when the search closes. Groups in order: Location, Refine, Options, Close.
- **Shortcut:** Alt → access keys in the ribbon (not applicable on Mac).
- **Mac:** A "search scope bar" (Finder-like) slides in below the toolbar while a search is active, containing the ribbon's groups as native controls: [Location: This Mac | "Folder" | "Folder" only | Search Again In ▾] [Refine: Date Modified ▾ Kind ▾ Size ▾ Other Properties ▾] [Options: Recent Searches ▾ Search Options ▾ Save…] [Open File Location] [× Close]. If MacExplorer offers a ribbon/command-bar mode, the same items populate a contextual "Search" section there. All items also exist in Edit ▸ Find ▸ submenu.
- **Design:** Finder shows a similar bar ("Search: This Mac | Folder" + Save + "+" criteria), so Mac users recognise it.
- **Feasibility:** full
- **Priority:** P1

#### SRCH-074 — Location group: This PC, Current folder, All subfolders, Search again in
- **Windows:** Buttons "This PC", "Current folder", "All subfolders" (default selected, toggle style) and the "Search again in" dropdown (SRCH-013).
- **Shortcut:** none
- **Mac:** Segmented control bound to `SearchSpec.scope` (SRCH-010/011/012) + pop-up button (SRCH-013). Changing scope re-runs the query immediately.
- **Design:** Segment labels show the actual folder name.
- **Feasibility:** full
- **Priority:** P1

#### SRCH-075 — Refine ▸ Date modified
- **Windows:** Dropdown: Today, Yesterday, This week, Last week, This month, Last month, This year, Last year. Choosing one inserts/replaces `datemodified:<value>` in the query (localised keyword; the ribbon's inserted value may contain U+200E marks) and re-runs.
- **Shortcut:** none
- **Mac:** Pop-up menu; `QueryEditor.setFilter(.dateModified, value)` replaces an existing top-level `datemodified:` term or appends one, preserving the rest of the query text; then run. A final "Custom Range…" item opens the date popover (Mac extension from SRCH-064).
- **Design:** Menu shows a checkmark on the active choice.
- **Feasibility:** full
- **Priority:** P1

#### SRCH-076 — Refine ▸ Kind
- **Windows:** Dropdown with the kind list (SRCH-051), inserting `kind:=<value>`.
- **Shortcut:** none
- **Mac:** Pop-up menu with the same list and order, SF Symbols per kind, inserting `kind:=<english-or-localised value>` (localised keyword in UI language, as Windows does).
- **Design:** none
- **Feasibility:** full
- **Priority:** P1

#### SRCH-077 — Refine ▸ Size
- **Windows:** Dropdown: Empty (0 KB), Tiny (0 – 16 KB), Small (16 KB – 1 MB), Medium (1 – 128 MB), Large (128 MB – 1 GB), Huge (1 – 4 GB), Gigantic (> 4 GB); inserts `size:<bucket>`.
- **Shortcut:** none
- **Mac:** Pop-up menu with those labels (German proposal: Leer (0 KB), Sehr klein (0–16 KB), Klein (16 KB–1 MB), Mittel (1–128 MB), Groß (128 MB–1 GB), Sehr groß (1–4 GB), Riesig (> 4 GB)); inserts `size:<keyword>`.
- **Design:** Use the same byte formatting style as the Size column for the ranges.
- **Feasibility:** full
- **Priority:** P1

#### SRCH-078 — Refine ▸ Other properties
- **Windows:** Dropdown whose items depend on the folder template ("Optimize this folder for"): General items: Type, Name, Folder path, Tags; Documents adds Authors; Pictures: Date taken, Tags, Type, Name, Folder path; Music: Album, Artists, Genre, Length (verify each list). Choosing an item inserts `<keyword>:` and places the caret after the colon for the user to type the value.
- **Shortcut:** none
- **Mac:** Pop-up whose items come from the current folder template (MacExplorer's template detection); inserting the keyword and moving the caret (`fieldEditor.setSelectedRange`) then opening the value popover (SRCH-064).
- **Design:** none
- **Feasibility:** full
- **Priority:** P2

#### SRCH-079 — Options ▸ Recent searches
- **Windows:** Dropdown listing previous queries (most recent first) and a "Clear search history" item at the bottom. Choosing a query re-runs it in the current location.
- **Shortcut:** none
- **Mac:** Pop-up fed by `SearchHistoryStore` (SRCH-084), last item "Clear Search History" (de proposal "Suchverlauf löschen").
- **Design:** none
- **Feasibility:** full
- **Priority:** P1

#### SRCH-080 — Options ▸ Advanced options
- **Windows:** Dropdown: "Change indexed locations"; section "In non-indexed locations": "File contents", "System files" (checked by default), "Zipped (compressed) folders" (checkable items).
- **Shortcut:** none
- **Mac:** Pop-up "Search Options" with the same items bound to `SearchOptions` (SRCH-066–069).
- **Design:** none
- **Feasibility:** full
- **Priority:** P1

#### SRCH-081 — Options ▸ Save search and Open file location buttons
- **Windows:** "Save search" saves the current query as a .search-ms file (SRCH-089); "Open file location" (enabled when one result is selected) opens the containing folder (SRCH-026). Group "Close" holds "Close search" (SRCH-030).
- **Shortcut:** none in Windows. Mac proposal: ⌘S "Save Search…" while a search is active (Finder's Save button in its search bar has no shortcut, and ⌘S has no other meaning in a file browser; confirm against the global keymap).
- **Mac:** Buttons in the scope bar and items in Edit ▸ Find submenu.
- **Design:** none
- **Feasibility:** full
- **Priority:** P1

---

### 9. Windows 11 command bar during search

#### SRCH-082 — "Search options" menu (Windows 11)
- **Windows:** The "Search options" button appears on the command bar only after a query is entered (context-sensitive by design; it cannot be pinned permanently). Menu: Date modified ▸ (Today … Last year), Kind ▸ (kind list), Size ▸ (buckets), Advanced options ▸ (File contents, System files [checked by default], Zipped (compressed) folders, Change indexed locations) (verify exact nesting and order on 24H2/25H2; some guides also mention scope choices).
- **Shortcut:** none
- **Mac:** Same menu model (`SearchOptionsMenuBuilder`) feeds the scope bar pop-ups, the command bar (if MacExplorer offers the Windows 11 command-bar layout) and the Edit ▸ Find ▸ "Search Options" submenu, so all surfaces stay consistent.
- **Design:** Menus use native `NSMenu` with submenus and checkmarks.
- **Feasibility:** full
- **Priority:** P1

#### SRCH-083 — Windows 11 "Close search" and overflow ("See more") items
- **Windows:** While searching, the command bar shows "Close search" (X) next to Search options; the "See more" (…) overflow contains "Save search" and, for a selected result, the item commands; "Open file location" is in the result's context menu (verify placement on 24H2).
- **Shortcut:** none
- **Mac:** Covered by SRCH-030, SRCH-026, SRCH-089 on the scope bar and in the context menu.
- **Design:** none
- **Feasibility:** full
- **Priority:** P1

---

### 10. Search history and suggestions

#### SRCH-084 — Recent searches dropdown
- **Windows:** Clicking into the empty search box shows recent queries (most recent first). History is global for the user (not per folder) and stored in `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\WordWheelQuery` (MRUList + numbered values). Selecting an entry re-runs it in the current location. The number of visible entries is limited (verify count; MacExplorer proposal: store 50, show 10).
- **Shortcut:** ↓ in empty box opens the list.
- **Mac:** `SearchHistoryStore` actor persisting to `UserDefaults` (`SearchHistory`, array of `{query, date}`), de-duplicated case-insensitively (re-used query moves to top). Entries are recorded when a search is committed (Enter or result set shown for ≥ 2 s when typing live) — not for every keystroke. Dropdown panel (SRCH-005) shows up to 10.
- **Design:** Section header "Recent searches" (de "Letzte Suchvorgänge", proposal).
- **Feasibility:** full
- **Priority:** P1

#### SRCH-085 — Remove an individual history entry
- **Windows:** Hovering an entry in the dropdown shows an X to delete just that entry (Windows 10 1909+/11) (verify keyboard Delete).
- **Shortcut:** ⌦ / ⌫ on the highlighted entry.
- **Mac:** Row with trailing `xmark.circle` button (visible on hover and for the keyboard-highlighted row); `SearchHistoryStore.remove(_:)`.
- **Design:** Same as Safari's history suggestions.
- **Feasibility:** full
- **Priority:** P2

#### SRCH-086 — Clear search history
- **Windows:** Windows 10 ribbon Recent searches ▸ "Clear search history"; Folder Options ▸ General ▸ Privacy ▸ "Clear File Explorer history: Clear" (clears search history together with address-bar history and Quick access recents); right-click in the address bar ▸ "Delete history" clears address-bar history (verify whether it also clears search history).
- **Shortcut:** none
- **Mac:** "Clear Search History" in Recent Searches menu and in Settings ▸ Privacy ("Clear MacExplorer History" clears search history, address history and recent items). Also clears the suggestion cache.
- **Design:** No confirmation dialog (Windows doesn't ask either).
- **Feasibility:** full
- **Priority:** P1

#### SRCH-087 — Turn off recent search entries (policy)
- **Windows:** Group Policy "Turn off display of recent search entries in the File Explorer search box" stops recording/showing history.
- **Shortcut:** none
- **Mac:** Setting "Save search history" (default on) in Settings ▸ Privacy; also honoured from a managed preference (`defaults` domain key `DisableSearchHistory`) so admins can enforce it via configuration profile.
- **Design:** none
- **Feasibility:** full
- **Priority:** P2

#### SRCH-088 — File suggestions while typing
- **Windows:** Windows 10 1909+/11: as you type, the dropdown lists matching files from Windows Search (index), including OneDrive online files when signed in; clicking a suggestion opens it directly; right-click offers "Open file location" (verify); Enter instead runs the full search in the list.
- **Shortcut:** ↓ ↑ ↩ in dropdown.
- **Mac:** Quick Spotlight query per keystroke (debounced 100 ms, cancelled on the next keystroke): `kMDItemFSName == "term*"cdw` (prefix, fast) within the current scope, max 8 items, sorted by `kMDItemLastUsedDate` desc; iCloud Drive items are included because Spotlight indexes them. Each row: icon (`NSWorkspace.shared.icon(forFile:)`), name with highlighted match, parent path. Click/↩ opens the file (`NSWorkspace.shared.open`), ⌥↩ opens its location, context menu "Open File Location". Section "Add a Search Filter" (SRCH-064) below.
- **Design:** Dropdown width = search field width, min 320 pt.
- **Feasibility:** full (OneDrive-online-only items appear only if a File Provider domain exposes them to Spotlight)
- **Priority:** P1

---

### 11. Saved searches, search-ms protocol and integration

#### SRCH-089 — Save search
- **Windows:** "Save search" (Windows 10 ribbon Options group; Windows 11 "See more" menu) opens a Save As dialog targeting `%USERPROFILE%\Searches` with type "Saved Search" (.search-ms), name suggested from the query/location (verify exact suggestion), plus property fields (Tags, Authors). The file stores the query, scope (include/exclude, recursive or not), kind list, conditions and view (view mode, icon size, visible columns, group by, sort list).
- **Shortcut:** none in Windows; Mac proposal ⌘S while a search is active (SRCH-081).
- **Mac:** `NSSavePanel` defaulting to `~/Library/Saved Searches` (Finder's Smart Folder location, shown in MacExplorer's sidebar as "Searches"). Write a Finder-compatible `.savedSearch` property list (keys: `CompatibleVersion`, `RawQuery` (compiled Spotlight query), `RawQueryDict {FinderFilesOnly, RawQuery, SearchScopes, UserFilesOnly}`, `SearchCriteria`, `ViewSettings`) plus MacExplorer keys (`MacExplorerAQS`, `MacExplorerScope`, `MacExplorerOptions`, `MacExplorerView`) so Finder can open it and MacExplorer restores the exact AQS, options and view. Tags via `URLResourceValues.tagNames`.
- **Design:** Default name: the query text (en/de identical) (verify Windows' suggested name and adopt it).
- **Feasibility:** full
- **Priority:** P1

#### SRCH-090 — Searches folder, opening and pinning saved searches
- **Windows:** Saved searches live in the Searches folder (a virtual "Search Folder" when opened); opening one re-runs it and shows up-to-date results with the saved view; they can be pinned to Quick access and the Start menu; Windows 7 added them to Favorites automatically.
- **Shortcut:** none
- **Mac:** Opening a `.savedSearch` (double-click in MacExplorer, or MacExplorer registered as an editor for `com.apple.finder.smart-folder` (verify UTI) via `CFBundleDocumentTypes`) navigates to `Location.search(spec)`. Saved searches can be pinned to the sidebar Quick access section.
- **Design:** Sidebar item "Searches" under Home.
- **Feasibility:** full
- **Priority:** P1

#### SRCH-091 — .search-ms import and Finder Smart Folder interoperability
- **Windows:** .search-ms is XML: `<persistedQuery version="1.0">` with `<viewInfo viewMode iconSize>` (`visibleColumns`, `groupBy`, `sortList` using System.* property names), `<query>` (`<scope><include path|knownFolder nonRecursive/><exclude …/></scope>`, `<kindList><kind name/></kindList>`, `<conditions>` tree of `andCondition`/`orCondition`/`notCondition`/`leafCondition property operator value valuetype`), `<properties>`.
- **Shortcut:** none
- **Mac:** `SearchMSImporter` (`XMLParser`) converts .search-ms files copied from Windows into `SearchSpec` (known folder GUIDs mapped to Mac equivalents: Documents FDD39AD0-238F-46AF-ADB4-6C85480369C7 → ~/Documents, etc.; drive paths prompt for a Mac folder). Finder `.savedSearch` files created by Finder are opened by executing their `RawQuery` via `NSPredicate(fromMetadataQueryString:)` and shown as MacExplorer results (their Finder criteria are displayed read-only as a raw Spotlight query).
- **Design:** Import via File ▸ Open or drag-and-drop.
- **Feasibility:** partial (Windows-only known folders and stores need mapping or user choice)
- **Priority:** P2

#### SRCH-092 — search-ms: URIs and the address bar during search
- **Windows:** A running search is represented by a `search-ms:` URI: `search-ms:displayname=Search%20Results%20in%20Documents&crumb=System.Generic.String%3Areport&crumb=location:C%3A%5CUsers%5CAnna%5CDocuments` (verify exact crumb for plain text). Clicking into the address bar during a search shows this URI; it can be copied and pasted into the address bar, Run dialog or links to re-execute. Parameters: `query=`, `crumb=<column>:<value>[,<label>]` (AQS or `location:` with `include|exclude`, `recursive|nonrecursive`), `displayname=`, `syntax=aqs|nqs`, `subquery=` (saved search), `stackedby=`, locale arguments.
- **Shortcut:** Alt+D / Ctrl+L / F4 into the address bar (address-bar area).
- **Mac:** MacExplorer's address bar in edit mode shows `macexplorer-search:?query=report&location=%2FUsers%2Fanna%2FDocuments&recursive=1&displayname=…` (registered URL scheme via `CFBundleURLTypes`; handled in `NSApplicationDelegate.application(_:open:)`). Pasting a Windows `search-ms:` URI is also parsed (`crumb=location:` paths that don't exist on the Mac fall back to the current folder, AQS crumbs are preserved).
- **Design:** "Copy Search Link" in the scope bar overflow.
- **Feasibility:** full
- **Priority:** P2

#### SRCH-093 — External entry points (Start "See more results", Services, Shortcuts, global hotkey)
- **Windows:** Windows 7 Start menu "See more results" opened the query in Explorer; the taskbar search in Windows 10/11 can open File Explorer results (verify current wording). Win+E opens Explorer.
- **Shortcut:** Mac proposal: optional user-defined global hotkey "Search in MacExplorer" (default unset; suggestion ⌃⌥Space), since ⌘Space/⌥⌘Space belong to Spotlight/Finder.
- **Mac:** Services menu item "Search in MacExplorer" (`NSServices` with `NSSendTypes` = public.utf8-plain-text); App Intents `SearchFilesIntent(query:, folder:)` for Shortcuts/Spotlight actions; global hotkey via Carbon `RegisterEventHotKey` (no Accessibility permission required); URL scheme from SRCH-092.
- **Design:** Settings ▸ Keyboard ▸ "Global search shortcut".
- **Feasibility:** full (cannot hook into Spotlight's own UI)
- **Priority:** P2

#### SRCH-094 — Search connectors and federated search (.searchConnector-ms, OpenSearch .osdx)
- **Windows:** Windows 7+ supports federated search: installing an OpenSearch description (.osdx) creates a search connector (.searchConnector-ms in the Searches folder) that queries a web service/intranet and shows results in Explorer; connectors can be added to libraries and pinned to "Search again in" via Group Policy. Largely unused in Windows 11 but still functional (verify).
- **Shortcut:** none
- **Mac:** Optional `OpenSearchProvider` that reads an .osdx (XML, `<Url type="application/rss+xml" template="…{searchTerms}…">`), fetches RSS/Atom results with `URLSession`, and shows them as virtual link items (opening = `NSWorkspace.open(url)`). Off by default; only user-added connectors.
- **Design:** Appears under "Search Again In" when configured.
- **Feasibility:** partial (niche; web results are not files)
- **Priority:** P2

---

### 12. Column header filtering (filter as you browse)

#### SRCH-095 — Column header filter dropdown
- **Windows:** In Details view, hovering a column header reveals a dropdown arrow; clicking it opens a filter list with checkboxes built from the values present in the folder: Name → "0 – 9", "A – H", "I – P", "Q – Z", and other ranges (verify labels); Type → each type present; Size → the size buckets present (Empty, Tiny, Small, Medium, Large, Huge, Gigantic); Tags/Authors/Artists → each value plus "Unspecified"; Date columns → calendar + relative groups (SRCH-096). Checking multiple values ORs them; filters on several columns AND together. The list also offers the column's sort/group choices in some versions (verify). Works in normal folders and in search results; available in Windows 10 and Windows 11 (Windows 11 reports mention reduced filter options for some properties, verify).
- **Shortcut:** none (keyboard: focus header, then Alt+Down (verify)).
- **Mac:** `NSTableHeaderView` subclass draws a chevron on hover over the column's trailing edge; click opens an `NSPopover` with a SwiftUI checkbox list. Values computed from the current (unfiltered) item set on a background task; for indexed large scopes use `NSMetadataQuery.valueListAttributes`. The filter is a `ColumnFilter` stack applied in the view model (not a new search), so it is instant and composable with the search query.
- **Design:** Mac users know this pattern from Numbers/Excel for Mac; keep header click = sort, chevron click = filter.
- **Feasibility:** full
- **Priority:** P1

#### SRCH-096 — Date column filter with calendar and relative groups
- **Windows:** The date column filter shows a calendar (click a day, drag or Shift+click for a range, click month/year header to zoom out) and checkboxes for relative groups that occur in the data: "A long time ago", "Earlier this year", "Last month", "Earlier this month", "Last week", "Earlier this week", "Yesterday", "Today" (verify exact set/order in Windows 11).
- **Shortcut:** none
- **Mac:** Popover with `NSDatePicker` (`datePickerStyle = .clockAndCalendar`, `datePickerMode = .range`) plus checkboxes for the relative groups computed with the same period calculator as SRCH-054 (group labels shared with Group by Date).
- **Design:** none
- **Feasibility:** full
- **Priority:** P2

#### SRCH-097 — Filter indicators, breadcrumb and reset
- **Windows:** A filtered column shows a checkmark/filter glyph in its header; the address bar gains a crumb describing the filter (e.g. "Documents › Text Document"), and Back returns to the unfiltered view (Windows 7/10 behaviour, verify on 11). Navigating to another folder clears filters.
- **Shortcut:** Back as usual.
- **Mac:** Header shows `line.3.horizontal.decrease.circle.fill` on filtered columns; the breadcrumb shows a removable filter pill ("Type: PDF document ×"); filters are part of the history entry (Back removes the last filter); "Clear All Filters" in View menu.
- **Design:** Pills rather than fake crumbs, so it's clear they are removable filters.
- **Feasibility:** full
- **Priority:** P2

#### SRCH-098 — Stack by (Windows Vista/7 libraries)
- **Windows:** Vista/7 could "stack" items by a property (virtual folders per value, e.g. stack by Author). Removed later (Windows 8+ kept "Group by" only); search-ms supports `stackedby=`.
- **Shortcut:** none
- **Mac:** Not implemented as a view mode; `stackedby=` in imported URIs maps to Group by.
- **Design:** none
- **Feasibility:** not-applicable (obsolete in current Windows)
- **Priority:** P2

---

### 13. Indexing and index management

#### SRCH-099 — Indexed vs non-indexed dispatch and result merging
- **Windows:** For each location Windows uses the index where the location is indexed and a crawl (grep) elsewhere, merging the results. Indexed searches match names, properties and (for content-indexed types) contents; crawls match names unless File contents is on. The index returns results in seconds; crawls take time proportional to the tree size.
- **Shortcut:** none
- **Mac:** `SearchPlanner` splits `SearchSpec.roots` into per-volume sub-plans: Spotlight-enabled volume and not a known non-indexed subtree → `SpotlightBackend`; else → `CrawlerBackend`; archives → `ArchiveSearchProvider`; "Don't use the index" forces the crawler. Optional "Thorough search" (off by default) runs the crawler after Spotlight in indexed scopes too, to catch unindexed files (hidden, excluded, not yet imported); results are merged and deduplicated by file resource identifier, hits carry their source for the "Matched in" detail.
- **Design:** Status bar shows "Searched with Spotlight" / "Searched by scanning folders" for transparency.
- **Feasibility:** full
- **Priority:** P0

#### SRCH-100 — Index status display
- **Windows:** Indexing Options shows status ("Indexing complete.", "Indexing in progress. Search results might not be complete during this time.", "Indexing speed is reduced due to user activity.") and "N items indexed"; Windows 11 Settings ▸ Privacy & security ▸ Search shows indexing status and pending items.
- **Shortcut:** none
- **Mac:** Settings ▸ Search ▸ Index: table of mounted volumes with Spotlight status from `mdutil -s` (enabled/disabled/server search), plus an "indexing in progress" hint when a probe query for a freshly created test file under `~/Library/Caches/<app>` is not found within N seconds (heuristic; Spotlight exposes no item counts to apps).
- **Design:** Per-volume rows with SF Symbols and a "Spotlight Settings…" button.
- **Feasibility:** partial (no public API for item counts or progress)
- **Priority:** P2

#### SRCH-101 — Classic vs Enhanced indexing ("Find my files")
- **Windows:** Settings ▸ Privacy & security ▸ Search (earlier "Searching Windows") ▸ Find my files: Classic (indexes Documents, Pictures, Music, Desktop by default; customisable via "Customize search locations") or Enhanced (indexes the entire PC, more resource use), with "Exclude folders from enhanced search" list and "Add an excluded folder".
- **Shortcut:** none
- **Mac:** Spotlight already behaves like "Enhanced" (whole volumes indexed except exclusions). MacExplorer's Index pane explains this and links to Spotlight settings; a MacExplorer-level "Search only my personal folders by default" option (Classic-like) restricts This Mac searches to Home + external volumes.
- **Design:** none
- **Feasibility:** partial (indexing policy is owned by Spotlight)
- **Priority:** P2

#### SRCH-102 — Excluded folders / "Add to index"
- **Windows:** Indexing Options ▸ Modify lets the user include/exclude folders; Enhanced mode has an excluded-folders list; the non-indexed info bar offers "Add to index…".
- **Shortcut:** none
- **Mac:** Excluding: guide the user to System Settings ▸ Spotlight ▸ Search Privacy (drag the folder in); MacExplorer can also offer "Exclude from Spotlight" by renaming a folder with a `.noindex` suffix only on explicit user request (destructive rename, so not automatic). Including a whole external volume: `mdutil -i on <volume>` with admin rights (SRCH-022). Including a single excluded folder: only via System Settings.
- **Design:** Context menu on folders: "Spotlight ▸ Open Spotlight Privacy Settings…".
- **Feasibility:** partial
- **Priority:** P2

#### SRCH-103 — Advanced indexing options (file types, rebuild, encrypted files, diacritics, index location)
- **Windows:** Indexing Options ▸ Advanced: Index Settings tab: "Index encrypted files", "Treat similar words with diacritics as different words", Troubleshooting "Rebuild" (deletes and rebuilds the index) and "Troubleshoot search and indexing", "Index location" (Select new…); File Types tab: per extension "Index Properties Only" / "Index Properties and File Contents", "Add new extension to list".
- **Shortcut:** none
- **Mac:** Rebuild: "Rebuild Spotlight Index for Volume…" runs `mdutil -E <volume>` with admin rights after a confirmation explaining the cost. Diacritics: MacExplorer's own matcher option "Treat characters with diacritics as different" (default off) applied to crawler/evaluator and Spotlight (drop the `d` modifier). Encrypted files, index location, per-extension indexing: not applicable (Spotlight importers decide).
- **Design:** Settings ▸ Search ▸ Advanced.
- **Feasibility:** partial
- **Priority:** P2

#### SRCH-104 — "Automatically find additional relevant locations" (2026)
- **Windows:** New in Windows 11 24H2/25H2 (build 26100.9278+, rolled out from the August 2026 KB5120998 preview): Windows Search automatically expands indexing to frequently used folders based on activity signals; toggle in Settings ▸ Privacy & security ▸ Search; auto-added folders can be removed.
- **Shortcut:** none
- **Mac:** Spotlight has no equivalent (it indexes everything not excluded). If MacExplorer's optional name index (SRCH-106) is enabled, it can auto-add frequently visited non-Spotlight folders (e.g. network shares) — same toggle name.
- **Design:** none
- **Feasibility:** partial (only for MacExplorer's own index)
- **Priority:** P2

#### SRCH-105 — Indexer resource behaviour (respect power settings, pause)
- **Windows:** Settings ▸ Search ▸ "Respect power settings when indexing" (verify label) and Indexing Options "Pause" reduce indexing on battery/activity.
- **Shortcut:** none
- **Mac:** Spotlight's scheduling is system-managed. For MacExplorer's own background work (name index, semantic index, content extraction), use `ProcessInfo.processInfo.isLowPowerModeEnabled`, thermal state, and `NSBackgroundActivityScheduler` with `qualityOfService = .utility` to pause on battery/low power.
- **Design:** none
- **Feasibility:** partial (only applies to MacExplorer's own indexes)
- **Priority:** P2

#### SRCH-106 — Optional MacExplorer name index for non-Spotlight locations
- **Windows:** Not a Windows feature per se; Windows achieves fast This PC search through the indexer (2026). Included because external drives with Spotlight disabled, network shares without server-side Spotlight, and excluded folders would otherwise always need slow crawls.
- **Shortcut:** none
- **Mac:** Opt-in per volume/folder: SQLite (FTS5 trigram tokenizer for substring matching) table of `(volumeUUID, inode, parentID, name, size, mtime, ctime, contentType)` built by the crawler and maintained with FSEvents (`kFSEventStreamCreateFlagFileEvents`, event ID persistence via `FSEventsGetLastEventIdForDeviceBeforeTime` for catch-up after relaunch). Queries on name/size/date/kind go to it first; content still via extractor.
- **Design:** Settings ▸ Search ▸ Index ▸ "Fast name search for drives Spotlight doesn't index".
- **Feasibility:** full
- **Priority:** P2

---

### 14. Additional behaviours

#### SRCH-107 — Refining a search (search within results)
- **Windows:** Adding terms or filters to the query refines the current results; changing the scope re-runs; filters from ribbon/menus are appended to the text.
- **Shortcut:** none
- **Mac:** When the new AST is a strict conjunction extension of the previous one (previous AND new terms) and the previous search completed, filter the existing result set in memory instead of re-querying (instant), then re-run in the background for correctness with live index updates.
- **Design:** none
- **Feasibility:** full
- **Priority:** P1

#### SRCH-108 — Search results in all view modes, preview and details panes
- **Windows:** All layouts (Extra large … Content, Details, Tiles, List) work for results; the preview pane previews the selected result; the details pane shows its properties; grouping/sorting apply.
- **Shortcut:** view shortcuts per global keymap (Ctrl+Shift+1…8 → ⌘⇧1…8 proposal); preview pane Alt+P → ⌥⌘P? (per global keymap).
- **Mac:** The result list is an ordinary `ItemCollection` data source, so every view mode, Quick Look (`QLPreviewPanel`, Space) and the preview/details panes work unchanged.
- **Design:** none
- **Feasibility:** full
- **Priority:** P0

#### SRCH-109 — Search in a new tab / new window
- **Windows:** Searches run in the current tab. Results can be opened in new tabs (folders: Ctrl+Enter/middle-click → new window/tab, verify). A search can be duplicated by duplicating the tab (Windows 11 tab context menu "Duplicate tab").
- **Shortcut:** Mac proposal: ⌘↩ in the search field runs the query in a new tab (Safari convention).
- **Mac:** `SearchController.run(spec, in: .newTab)`; duplicate tab copies the `SearchSpec` and re-runs.
- **Design:** none
- **Feasibility:** full
- **Priority:** P2

#### SRCH-110 — Localisation of all search UI and messages
- **Windows:** All search strings, menu labels, keywords and bucket names are localised in the UI language.
- **Shortcut:** none
- **Mac:** Every string in `Localizable.xcstrings` (en base, de); plural rules via string catalogs; keyword tables separate from UI strings; tests assert both languages resolve every key; fallback English.
- **Design:** See section 16 for the German proposals.
- **Feasibility:** full
- **Priority:** P0

---

### 15. Architecture notes for the MacExplorer search subsystem (implementation guidance)

- **Core module (UI-free, fully unit-testable, Swift 6 strict concurrency):**
  - `AQSLexer`, `AQSParser` → `QueryNode` (Sendable AST); `PropertyRegistry` (keywords en/de + canonical `System.*` + raw `kMDItem*`); `KindMap`; `SizeBuckets`; `DatePeriodResolver` (injectable `Clock`/`Calendar`/`Locale`).
  - `SpotlightCompiler` (AST → MDQuery string; escaping; `$time.iso` bounds) and `Evaluator` (AST → `@Sendable (FileRecord) -> Bool`).
  - `SearchSpec` (roots, query, scope, options), `SearchOptions` (fileContents, systemFiles, includeArchives, bypassIndex, thorough, matchMode, diacriticsSensitive, fuzzy, liveUpdates).
  - `SearchPlanner` → per-root backends conforming to `protocol SearchBackend: Sendable { func run(_ plan: SearchPlan) -> AsyncThrowingStream<[SearchHit], Error> }`.
  - Backends: `SpotlightBackend` (NSMetadataQuery on its own OperationQueue, wrapped in an actor), `CrawlerBackend` (getattrlistbulk + TaskGroup), `ArchiveSearchProvider` (libarchive), `ContentMatcher` + `TextExtractor` registry, optional `NameIndex` (SQLite FTS5) and `OpenSearchProvider`.
  - `SearchHistoryStore`, `SavedSearchStore` (.savedSearch read/write, .search-ms import), `IndexStatusService` (`mdutil -s` cache, probe queries).
- **UI layer:** `SearchFieldController` (NSSearchField, debounce, dropdown panel), `SearchScopeBar` (SwiftUI hosted in AppKit), `SearchResultsViewModel` (@MainActor, batches diffable updates at ≤ 5 Hz), column-filter popovers, empty-state and info-bar views.
- **Threading:** Never run crawling, extraction or `Process` calls on the main actor; NSMetadataQuery lives on a dedicated queue and results are copied into Sendable `SearchHit` structs immediately (NSMetadataItem is not Sendable).
- **Testing strategy:** (1) parser golden tests (≥ 300 cases incl. precedence, lenient fallback, bidi marks, German keywords); (2) compiler snapshot tests (AST → exact Spotlight string); (3) evaluator tests on a generated fixture tree in a temp directory (names with NFD/NFC, emoji, dotfiles, packages, symlink loops, 0-byte and boundary-size files via `truncate`, timestamps via `setattrlist`/`URLResourceValues`); (4) date tests with fixed clocks for en_US and de_DE (week start), DST transitions, year boundaries; (5) size bucket boundary tests (0, 1, 16384, 16385, 1 MiB ± 1 …); (6) archive tests with small zip/tar fixtures, zip-bomb guard; (7) Spotlight integration tests that create fixtures under the home directory, run `mdimport` on them and skip gracefully when `mdutil -s` reports indexing disabled; (8) UI tests (XCUITest) for ⌘F focus, Esc sequence, typing debounce, empty state, Close search, Back/Forward; (9) performance tests (crawl 100k files < N s on CI hardware, first Spotlight batch latency).
- **Permissions (TCC) summary:** crawling protected folders triggers per-folder consent prompts; Mail, Trash, Safari, Time Machine and other users' folders need Full Disk Access; network volumes trigger the "network volumes" consent; MacExplorer should detect `EPERM` and surface a single "Grant Full Disk Access…" hint instead of repeated failures.

---

### 16. Reference tables

#### 16.1 AQS keyword → Windows property → macOS Spotlight attribute / crawler source

| AQS keyword(s) (en) | German proposal | Windows canonical | Spotlight attribute | Crawler source |
|---|---|---|---|---|
| name | name | System.ItemNameDisplay | kMDItemDisplayName | URLResourceValues.localizedName |
| filename, file | dateiname | System.FileName | kMDItemFSName | .nameKey |
| ext, fileext | erweiterung, ext | System.FileExtension | kMDItemFSName == "*.x"c | pathExtension |
| type | typ | System.ItemTypeText / System.ItemType | kMDItemKind, kMDItemContentType | .localizedTypeDescriptionKey, .contentTypeKey |
| kind | art | System.Kind | kMDItemContentTypeTree | UTType conformance (KindMap) |
| size | größe, groesse | System.Size | kMDItemFSSize | .fileSizeKey / .totalFileSizeKey |
| datemodified, modified | änderungsdatum, geändert | System.DateModified | kMDItemFSContentChangeDate | .contentModificationDateKey |
| datecreated, created | erstelldatum, erstellt | System.DateCreated | kMDItemFSCreationDate | .creationDateKey |
| dateaccessed, accessed | zugriffsdatum | System.DateAccessed | kMDItemLastUsedDate | .contentAccessDateKey |
| date | datum | System.ItemDate | kind-dependent (see SRCH-053) | kind-dependent |
| datetaken | aufnahmedatum | System.Photo.DateTaken | kMDItemContentCreationDate | ImageIO EXIF DateTimeOriginal |
| author, authors, by | autor, autoren | System.Author | kMDItemAuthors | PDFKit / NSAttributedString / AVAsset metadata |
| tag, tags, keywords | markierung, markierungen | System.Keywords | kMDItemUserTags + kMDItemKeywords | .tagNamesKey + ImageIO IPTC |
| rating | bewertung | System.Rating | kMDItemStarRating | xattr/embedded metadata |
| content, contents | inhalt | System.Search.Contents | kMDItemTextContent (query-only) | TextExtractor |
| title | titel | System.Title | kMDItemTitle | document attributes |
| subject, about | betreff | System.Subject | kMDItemSubject | document attributes |
| comment, comments | kommentar | System.Comment | kMDItemFinderComment, kMDItemComment | xattr com.apple.metadata:kMDItemFinderComment |
| folder, under, path, in, foldername | ordner, pfad | System.ItemFolderPathDisplay / NameDisplay | kMDItemPath | parent path |
| owner | besitzer | System.FileOwner | kMDItemFSOwnerUserID | .fileOwnerAccountNameKey (via stat) |
| artist | interpret, künstler | System.Music.Artist | kMDItemAuthors | AVAsset commonMetadata artist |
| album | album | System.Music.AlbumTitle | kMDItemAlbum | AVAsset metadata |
| genre | genre | System.Music.Genre | kMDItemMusicalGenre | AVAsset metadata |
| year | jahr | System.Media.Year | kMDItemRecordingYear | AVAsset metadata |
| track | titelnummer | System.Music.TrackNumber | kMDItemAudioTrackNumber | AVAsset metadata |
| length, duration | länge, dauer | System.Media.Duration | kMDItemDurationSeconds | AVURLAsset.duration |
| bitrate, rate | bitrate | System.Audio.EncodingBitrate | kMDItemAudioBitRate | AVAssetTrack.estimatedDataRate |
| width / height / dimensions | breite / höhe / abmessungen | System.Image.HorizontalSize / VerticalSize / Dimensions | kMDItemPixelWidth / kMDItemPixelHeight | ImageIO pixel width/height |
| cameramake / cameramodel | kamerahersteller / kameramodell | System.Photo.CameraManufacturer / CameraModel | kMDItemAcquisitionMake / kMDItemAcquisitionModel | ImageIO TIFF Make/Model |
| orientation | ausrichtung | System.Photo.Orientation | kMDItemOrientation | ImageIO orientation |
| pages, slidecount | seiten | System.Document.PageCount / SlideCount | kMDItemNumberOfPages | PDFKit pageCount |
| from / to / cc | von / an / cc | System.Message.From/To/Cc | kMDItemAuthorEmailAddresses / kMDItemRecipientEmailAddresses | emlx header parse |

German keywords are MacExplorer proposals (verify against German Windows before claiming parity in docs).

#### 16.2 Kind → macOS UTType mapping (KindMap)

| Windows kind (menu label) | AQS values | macOS UTTypes (conformance) |
|---|---|---|
| Calendar | calendar | public.calendar-event, com.apple.ical.ics |
| Communication | communication, communications | union of email, contact, calendar, instantmessage |
| Contact | contact, contacts | public.vcard, public.contact |
| Document | document, docs, text, spreadsheets, presentations | public.text (plain text, RTF, HTML, markdown), com.adobe.pdf, public.presentation, public.spreadsheet, org.openxmlformats.wordprocessingml.document, com.microsoft.word.doc, org.oasis-open.opendocument.*, com.apple.iwork.* documents, org.idpf.epub-container |
| E-mail | email, e-mail | com.apple.mail.emlx, com.apple.mail.email (.eml), .msg by extension |
| Feed | feed | .rss/.atom by extension (no standard UTI) |
| Folder | folder, folders | public.folder (non-package), volumes |
| Game | game | none (not applicable) |
| Instant Message | instantmessage, im | com.apple.ichat.transcript (legacy) |
| Journal | journal | .jnt by extension |
| Link | link | com.apple.alias-file, public.symlink, com.apple.web-internet-location (.webloc), com.microsoft.internet-shortcut (.url), .inetloc |
| Movie | movie | public.movie |
| Music | music | public.audio (excluding playlists) |
| Note | note | none (not applicable) |
| Picture | picture, pics | public.image |
| Playlist | playlist | public.playlist, public.m3u-playlist, .pls, .wpl by extension |
| Program | program, programs | com.apple.application-bundle, com.apple.application, public.unix-executable (x bit), public.shell-script, com.apple.applescript.script |
| Recorded TV | recordedtv | .wtv/.dvr-ms by extension |
| Saved Search | searchfolder, savedsearch | Finder smart folder (.savedSearch), .search-ms |
| Task | task | none (not applicable) |
| Video | video, videos | public.movie, public.video |
| Web History | webhistory | none (not applicable) |
| Unknown | unknown, other | no mapping matched |
| (Everything) | everything, item | all items |

#### 16.3 Size buckets (Windows 10/11)

| Keyword | Menu label | Proposed byte range (verify boundary inclusivity) |
|---|---|---|
| empty | Empty (0 KB) | size == 0 |
| tiny | Tiny (0 – 16 KB) | 1 … 16 384 |
| small | Small (16 KB – 1 MB) | 16 385 … 1 048 576 |
| medium | Medium (1 – 128 MB) | 1 048 577 … 134 217 728 |
| large | Large (128 MB – 1 GB) | 134 217 729 … 1 073 741 824 |
| huge | Huge (1 – 4 GB) | 1 073 741 825 … 4 294 967 296 |
| gigantic | Gigantic (> 4 GB) | > 4 294 967 296 |

Windows 7 buckets for reference: Tiny 0–10 KB, Small 10–100 KB, Medium 100 KB–1 MB, Large 1–16 MB, Huge 16–128 MB, Gigantic > 128 MB.

#### 16.4 Relative date keywords → interval → Spotlight

| AQS value (en) | German proposal | Interval [start, end) | Spotlight form (bounds emitted as `$time.iso(…)` from our calendar) |
|---|---|---|---|
| today | heute | startOfDay(now) … +1 day | `$time.today` … `$time.today(1)` |
| yesterday | gestern | today−1 … today | `$time.today(-1)` … `$time.today` |
| tomorrow | morgen | today+1 … today+2 | `$time.today(1)` … `$time.today(2)` |
| this week | diese Woche | startOfWeek … +1 week | `$time.this_week` … `$time.this_week(1)` |
| last week | letzte Woche | startOfWeek−1w … startOfWeek | `$time.this_week(-1)` … `$time.this_week` |
| next week | nächste Woche | +1w … +2w | `$time.this_week(1)` … `$time.this_week(2)` |
| this month | diesen Monat | startOfMonth … +1 month | `$time.this_month` … `$time.this_month(1)` |
| last month | letzten Monat | −1 month … startOfMonth | `$time.this_month(-1)` … `$time.this_month` |
| this year | dieses Jahr | startOfYear … +1 year | `$time.this_year` … `$time.this_year(1)` |
| last year | letztes Jahr | −1 year … startOfYear | `$time.this_year(-1)` … `$time.this_year` |
| earlier this week / month / year | früher in dieser Woche / diesem Monat / diesem Jahr | period start … start of yesterday (verify Windows definition) | computed |
| a long time ago | vor langer Zeit | < start of last year (verify) | computed |
| past week / past month / past year | vergangene Woche … | now − period … now (verify) | `$time.now(-n)` … `$time.now` |
| Monday … Sunday, Monday..Wednesday | Montag … Sonntag | that weekday in the current week (verify) | computed |
| January … December | Januar … Dezember | that month in the current year (verify) | computed |

#### 16.5 AQS operators

| Operator | Meaning | Spotlight | Example |
|---|---|---|---|
| (space), AND | conjunction (left-to-right with OR) | `&&` | `report 2024`, `a AND b` |
| OR | disjunction | `\|\|` | `pdf OR docx` |
| NOT, - (prefix) | negation | `!( … )` | `report NOT draft`, `-draft` |
| ( ) | grouping | `( )` | `(a OR b) c` |
| "…" | phrase, literal; `""` = quote | `== "…"cd` | `"annual report"` |
| `*` `?` | DOS wildcards | same | `*.pdf`, `img_????.jpg` |
| `:` | default: word-starts-with (strings) / equals (others) | `== "v*"cdw` / `==` | `author:jo`, `size:0` |
| `:=` | equals | `==` | `ext:=".txt"` |
| `:<>` `:≠` `:-` `:NOT` | not equal | `!=` | `kind:<>picture` |
| `:<` `:>` `:<=` `:>=` (`≤` `≥`) | comparisons | `<` `>` `<=` `>=` | `size:>10MB` |
| `a..b` | inclusive range | `InRange()` | `size:5kb..10kb` |
| `:~<` / `:~>` | starts / ends with | `== "v*"cd` / `== "*v"cd` | `name:~<"Inv"` |
| `:~=` `:~~` / `:~!` | contains / not contains | `== "*v*"cd` / `!= "*v*"cd` | `subject:~=round` |
| `:~` | DOS wildcard pattern | pattern as-is | `name:~"Mic?osoft W*d"` |
| `:$=` `:$$` / `:$<` | word/phrase equals / word starts with | `== "v"cdw` / `== "v*"cdw` | `author:$="Sanjay Jacobs"` |
| `[]` | no value | attribute absent | `tags:[]` |

#### 16.6 Folder Options ▸ Search tab (Windows 10/11) defaults

| Group | Option | Default |
|---|---|---|
| How to search | Don't use the index when searching in file folders for system files (searches might take longer) | off |
| When searching non-indexed locations | Include system directories | on |
| When searching non-indexed locations | Include compressed files (ZIP, CAB...) | off |
| When searching non-indexed locations | Always search file names and contents (this might take several minutes) | off |
| — | Restore Defaults (button) | — |
| View tab | When typing into list view: Select the typed item in the view / Automatically type into the Search Box | Select the typed item |
| General tab ▸ Privacy | Clear File Explorer history: Clear | — |

#### 16.7 Proposed English/German UI strings (for Localizable.xcstrings)

| Key | en | de (proposal) |
|---|---|---|
| search.placeholder | Search %@ | %@ durchsuchen |
| search.results.title | Search Results in %@ | Suchergebnisse in %@ |
| search.tab.title | %1$@ – Search Results in %2$@ | %1$@ – Suchergebnisse in %2$@ |
| search.status.searching | Searching… | Suche läuft … |
| search.empty | No items match your search. | Keine Elemente entsprechen den Suchkriterien. |
| search.nonindexed.banner | Searches might be slow in locations Spotlight doesn't index: %@ | Suchvorgänge an Orten, die Spotlight nicht indiziert, können langsam sein: %@ |
| search.option.fileContents | File contents | Dateiinhalte |
| search.option.systemFiles | System files | Systemdateien |
| search.option.zipped | Zipped (compressed) folders | ZIP-komprimierte Ordner |
| search.option.changeIndexed | Change Indexed Locations… | Indizierte Orte ändern … |
| search.refine.dateModified | Date modified | Änderungsdatum |
| search.refine.kind | Kind | Art |
| search.refine.size | Size | Größe |
| search.refine.other | Other properties | Weitere Eigenschaften |
| search.recent | Recent searches | Letzte Suchvorgänge |
| search.clearHistory | Clear Search History | Suchverlauf löschen |
| search.save | Save Search… | Suche speichern … |
| search.close | Close Search | Suche schließen |
| search.openLocation | Open File Location | Dateispeicherort öffnen |
| search.againIn | Search Again In | Erneut suchen in |
| search.scope.thisMac | This Mac | Dieser Mac |

---

### Sources

Fetched and used:
- Microsoft Learn — Advanced Query Syntax (WDS reference: scopes, kinds, Boolean operators, property keywords by kind): https://learn.microsoft.com/en-us/windows/win32/lwef/-search-2x-wds-aqsreference
- Microsoft Learn — Using Advanced Query Syntax programmatically (grammar, left-to-right binding, operators table, canonical syntax, localised keywords, query values, scope restrictions): https://learn.microsoft.com/en-us/windows/win32/search/-search-3x-advancedquerysyntax
- Microsoft Learn — Saved search file format (.search-ms): https://learn.microsoft.com/en-us/windows/win32/search/-search-savedsearchfileformat
- Microsoft Learn — Querying the index with the search-ms protocol: https://learn.microsoft.com/en-us/windows/win32/search/-search-3x-wds-qryidx-searchms
- Microsoft Learn — CRUMB argument: https://learn.microsoft.com/en-us/windows/win32/search/-search-3x-wds-qryidx-crumb
- Microsoft Learn — Using Kind Names (System.Kind hierarchy): https://learn.microsoft.com/en-us/windows/win32/properties/building-property-handlers-user-friendly-kind-names
- Microsoft Learn (archived) — Windows 7 Windows Search Features (Search Builder, Search ranking, "Search again" links, federated search, remote query): https://learn.microsoft.com/en-us/previous-versions/windows/it-pro/windows-7/dd744686(v=ws.10)
- Microsoft Support — Search indexing in Windows (Classic vs Enhanced, file type indexing): https://support.microsoft.com/en-us/windows/experience/performance-optimization/search-indexing-in-windows
- Microsoft Q&A — File Explorer "Search options" (context-sensitive command bar, 25H2): https://learn.microsoft.com/en-us/answers/questions/5940355/file-explorer-search-options
- Microsoft Q&A — Windows 11 File Explorer search filter functionality: https://learn.microsoft.com/en-us/answers/questions/3922717/windows-11-file-explorer-search-filter-functionali
- Windows Insider Blog — Previewing improved Windows Search on Copilot+ PCs (semantic search, file types, languages): https://blogs.windows.com/windows-insider/2025/01/17/previewing-improved-windows-search-on-copilot-pcs-with-windows-insiders-in-the-dev-channel/
- Windows Insider Blog — Improving Windows Search box (two-character file searches, typo tolerance for apps), July 2026: https://blogs.windows.com/windows-insider/2026/07/13/improving-windows-search-box-with-less-clutter-and-more-control/
- Microsoft Learn — Windows 11 Insider Beta Preview Build 26220.9022 release notes (Search changes, Aug 2026): https://learn.microsoft.com/en-us/windows-insider/release-notes/beta/preview-build-26220-9022
- Pureinfotech — Build 26340.9482 ("Searches from This PC in File Explorer are now indexer-based"): https://pureinfotech.com/build-26340-9482-windows-11-26h2/
- Windows Latest — This PC search speed improvements (July 2026): https://www.windowslatest.com/2026/07/19/windows-11s-slowest-feature-is-about-to-get-dramatic-speed-improvements-and-its-file-explorer-search/
- Windows Latest — Two-character search and "Search by Substring" (June 2026): https://www.windowslatest.com/2026/06/01/microsoft-is-killing-windows-11-searchs-biggest-annoyance-lets-you-find-files-with-just-2-characters/
- WinCentral — Indexer-based This PC search: https://thewincentral.com/windows-file-explorer-indexer-search-context-menu-update/
- NinjaOne — Folder and search options in Windows: https://www.ninjaone.com/blog/change-folder-and-search-options-in-windows/
- XDA Developers — Windows 11 search tweaks (Classic/Enhanced, rebuild index): https://www.xda-developers.com/these-steps-make-windows-11-file-searches-faster/
- AnyTXT — Windows File Explorer search syntax guide: https://anytxt.net/windows-file-explorer-search-syntax/
- Wikipedia — File Explorer (search history across versions, 1909 integration, search connectors): https://en.wikipedia.org/wiki/File_Explorer
- Apple Developer (archive) — File Metadata Query Expression Syntax (operators, `c`/`d` modifiers, wildcards, `$time` functions, InRange): https://developer.apple.com/library/archive/documentation/Carbon/Conceptual/SpotlightQuery/Concepts/QueryFormat.html

Consulted through search-result summaries only (pages not fetchable, used to corroborate details):
- Eleven Forum — Search in Windows 11 File Explorer: https://www.elevenforum.com/t/search-in-windows-11-file-explorer.21789/
- Eleven Forum / Ten Forums / NinjaOne / TheWindowsClub — "When typing into list view" (TypeAhead registry value): https://www.elevenforum.com/t/change-action-when-typing-into-list-view-in-file-explorer-in-windows-11.6754/ , https://www.ninjaone.com/blog/how-to-change-when-typing-into-list-view-action/
- WindowsLoop / AddictiveTips — Size filter buckets: https://windowsloop.com/filter-files-by-size-in-file-explorer/ , https://www.addictivetips.com/windows-tips/how-to-find-files-based-on-size-using-windows-explorer-search-filters/
- Windows Latest / AskVG / gHacks — Windows 10 1909 search box (suggestions dropdown, Enter for full results, OneDrive): https://www.windowslatest.com/2019/10/14/windows-10-november-2019-update-improves-file-explorer-search/ , https://www.askvg.com/review-new-updated-search-box-in-file-explorer-in-windows-10/
- DroidWin / Winaero — File Explorer search history (WordWheelQuery, Clear File Explorer history, policy): https://droidwin.com/how-to-disable-or-delete-file-explorer-search-history-in-windows-11/ , https://winaero.com/clear-windows-search-history/
- Seven Forums — "Searches might be slow in non-indexed locations" info bar: https://www.sevenforums.com/performance-maintenance/281138-how-reenable-searches-might-slow-non-indexed-locations.html
- gHacks / Neowin — Automatic indexing of frequently used folders (2026): https://www.ghacks.net/2026/09/20/windows-11-begins-automatically-indexing-your-most-used-folders-for-search/ , https://www.neowin.net/guides/microsoft-changed-how-windows-11-search-indexes-folders-heres-how-to-manage-it/
- Windows Latest — File Explorer search duplicate indexing fix (Build 26220.7523, Dec 2025): https://www.windowslatest.com/2025/12/25/microsoft-says-windows-11-file-explorer-will-soon-use-less-ram-when-you-search-files/
- Microsoft Q&A — Date range picker missing in Windows 11: https://learn.microsoft.com/en-us/answers/questions/3951063/data-range-picker-on-date-modified-missing-windows

Local verification on this Mac (macOS SDK and system):
- `Foundation.framework/Headers/NSMetadata.h` (NSMetadataQuery scopes incl. Indexed Local/Network scopes), `Metadata.framework/Headers/MDItem.h` (kMDItem attribute constants; `kMDItemUserTags` is not exported as a constant), `MDQuery.h` (kMDQueryScope* constants), SDK `usr/lib/libarchive.tbd` present without headers, `/System/Library/ExtensionKit/Extensions/SpotlightPreferenceExtension.appex` bundle id `com.apple.Spotlight-Settings.extension` (allows the `x-apple.systempreferences` URL scheme), `mdutil -s /` output "Indexing enabled.".
