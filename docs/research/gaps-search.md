# Research gaps: Search (SEARCH-G)

This document closes two gaps that a completeness review found in `search.md` (IDs SRCH-001 to SRCH-110). It uses the same format and adds features with the ID prefix `SEARCH-G`. **Gap 1 (SRCH-GAP-1)** is a default-search-scope setting. Finder has one, Windows File Explorer has none. MacExplorer keeps the Windows behaviour (search the current folder and all subfolders, SRCH-010) as the default and offers Finder's three choices so Finder users are not surprised. **Gap 2 (SRCH-GAP-2)** covers tag browsing as a search. Clicking a Finder tag runs a live Spotlight query across This Mac, and the results use the full search-result UI. This includes the tag's history entry, breadcrumb, and tab and window title ("Red" / "Rot").

Web searching was not available in this pass (the session's WebSearch budget was used up), so the macOS facts were checked directly on the development machine (macOS 26, Darwin 27, German system language):
- Finder's compiled string tables and nib strings (`/System/Library/CoreServices/Finder.app/Contents/Resources/{Base,en,de}.lproj`).
- Finder's binary: preference keys, scope four-char codes and the exact Spotlight query template Finder uses for tags.
- The live `com.apple.finder` preferences.
- Test programs that set tags, query them with `mdfind` and `NSMetadataQuery`, measure update latency and read `NSWorkspace` label APIs.

Windows behaviour comes from domain knowledge and the Microsoft sources already cited in `search.md`. Anything not confirmed is marked **(verify)**.

Field legend per feature:
- **Windows**: exact behaviour. **Finder ref** is added where the macOS reference behaviour was verified.
- **Shortcut**: Windows shortcut → proposed Mac shortcut.
- **Mac**: implementation.
- **Design**: Mac adaptation.
- **Feasibility**, **Priority**.
- **Acceptance hints**: input for CHECK.md.

---

### 1. Default search scope (SRCH-GAP-1)

#### SEARCH-G001 — "When performing a search" setting (default search scope)
- **Windows:** File Explorer has no default-search-scope setting.
  - Every search typed in a folder covers that folder and all its subfolders (SRCH-010). In This PC it covers all drives (SRCH-012), in Home the index (SRCH-014), in a library all library folders (SRCH-015).
  - The Windows 10 ribbon's Search ▸ Location group ("This PC", "Current folder", "All subfolders" [selected by default], "Search again in") only re-scopes the search that is running. The next search in another folder starts again with "All subfolders" (verify that the ribbon choice is not remembered).
  - Windows 11's command bar has no scope choice in most builds (SRCH-011).
  - No Group Policy sets a default search scope for File Explorer (verify).
- **Finder ref (verified in Finder.app on macOS 26):**
  - Finder ▸ Settings ▸ Advanced has a pop-up labelled "When performing a search:" with, in this order, "Search This Mac" (default), "Search the Current Folder" and "Use the Previous Search Scope".
  - German: "Bei Suchvorgängen:" with "Diesen Mac durchsuchen", "Aktuellen Ordner durchsuchen" and "Letzten Suchbereich verwenden".
  - The choice is stored in the `com.apple.finder` preference `FXDefaultSearchScope` as a four-character string: `SCev` = This Mac, `SCcf` = current folder, `SCsp` = previous scope. A missing key means This Mac; the key is absent on the test machine.
  - The last scope used is kept in `FXLastSearchScope`. Both key names and the codes `SCev`, `SCcf` and `SCsp` (plus `SCsf`, `SChm`, `SCmm`, `SCsv`) appear in the Finder binary.
- **Shortcut:** none for the setting itself (Settings window ⌘,). Find shortcuts: see SEARCH-G004.
- **Mac:**
  - `enum DefaultSearchScope: String, Codable, Sendable { case currentFolder, thisMac, previous }` in `SearchSettings`, stored in `UserDefaults` key `DefaultSearchScope`, default `.currentFolder`.
  - A pure, unit-testable function `SearchScopeResolver.initialScope(location: Location, setting: DefaultSearchScope, previous: SearchScopeKind?) -> SearchScope` decides the scope of every newly started search:
    - typing into an empty search box;
    - ⌘F / ⌘E / F3 followed by typing;
    - "Automatically type into the Search Box" (SRCH-006);
    - `macexplorer-search:` URLs without an explicit `location` (SRCH-092);
    - the Services menu item and App Intents without a folder (SRCH-093).
  - The resolver is **not** used when:
    - a search is refined (SRCH-107) or re-run (⌘R);
    - a search is restored from Back/Forward, session restore or Recently Closed Tabs;
    - a search is opened from a `.savedSearch` / `.search-ms` file (these carry their own scope);
    - the user explicitly picks a scope (scope bar, Search Again In, SEARCH-G004 items).
  - Changing the setting affects the next new search only. A search that is running keeps its scope.
  - Observe the setting with `@AppStorage` in SwiftUI settings, and `UserDefaults.didChangeNotification` in the AppKit window controllers, so placeholders update immediately (SEARCH-G003).
- **Design:**
  - Settings ▸ Search (MacExplorer's Folder Options ▸ Search equivalent), group "Search scope": pop-up button labelled "When performing a search:" with the three items in Finder's order and wording, so Finder users recognise it at once. "Search the Current Folder" is preselected on a fresh install.
  - Footnote under the pop-up: en "“Search the Current Folder” includes all subfolders, like Windows File Explorer." / de "„Aktuellen Ordner durchsuchen“ schließt alle Unterordner ein – wie im Windows-Explorer."
  - "Restore Defaults" on the Search pane (SRCH-071) sets it back to "Search the Current Folder".
- **Feasibility:** full
- **Priority:** P1
- **Acceptance hints:**
  - On a fresh install, typing "report" in ~/Documents searches ~/Documents recursively and preselects the "“Documents”" segment.
  - After switching to "Search This Mac", the same action preselects "This Mac" and finds matches outside ~/Documents.
  - The value survives relaunch.
  - Restore Defaults brings back "Search the Current Folder".
  - en/de strings match the table in section 3 exactly.
  - Unit tests cover all 3 settings × every location kind in SEARCH-G003.

#### SEARCH-G002 — "Use the Previous Search Scope" semantics
- **Windows:** not applicable (no scope memory).
- **Finder ref:** Finder remembers the last scope *type* across windows and launches (`FXLastSearchScope` holds a scope code, not a path). After a search with "“Documents”" selected, a new search in ~/Downloads starts with "“Downloads”" (verify on macOS 26).
- **Shortcut:** none.
- **Mac:**
  - `PreviousSearchScopeStore` (a `@MainActor` wrapper around `UserDefaults`, key `PreviousSearchScope`) stores a `SearchScopeKind`: `.thisMac`, `.currentFolder` (recursive), `.currentFolderOnly` (SRCH-011) or `.shared` (SEARCH-G005).
  - One value for the whole app, shared by all windows and tabs, like Finder.
  - It is written only when the user explicitly chooses a scope:
    - clicking a scope-bar segment;
    - Search Again In ▸ This Mac or the current folder (SRCH-013);
    - the Windows-10-ribbon-style Location buttons (SRCH-074);
    - ⌥⌘F / ⌃⌥⌘F (SEARCH-G004);
    - scope items in Edit ▸ Find ▸ Search Options.
  - It is **not** written for:
    - scopes forced by the location (SEARCH-G003: Trash, Home, archives, tag views…);
    - Search Again In ▸ Custom…, a specific volume, Internet or File Contents;
    - scopes restored from history, sessions, saved searches or URLs;
    - refinements.
  - On the next new search with the setting `.previous`, the kind is applied to the new location: `.currentFolder` means the folder where the new search starts.
  - Fallbacks:
    - Nothing stored yet → `.currentFolder` (Windows default).
    - Stored kind not available (e.g. `.shared` with no server volume mounted) → `.currentFolder`.
    - Stored `.currentFolderOnly` stays non-recursive.
- **Design:**
  - No extra UI; the scope bar shows the segment that will be remembered.
  - Settings item help text: en "Starts each new search with the scope you last chose in the scope bar." / de "Startet jede neue Suche mit dem Suchbereich, den du zuletzt in der Suchleiste ausgewählt hast." (macOS German uses the informal "du", as verified in Finder's strings; keep this consistent across MacExplorer's German catalog.)
- **Feasibility:** full
- **Priority:** P1
- **Acceptance hints:**
  - With "Use the Previous Search Scope": choose This Mac once, open a new tab in ~/Downloads, type → This Mac is preselected.
  - Choose "“Downloads”", switch to ~/Pictures, type → "“Pictures”" is preselected.
  - A search inside the Trash does not change the remembered scope.
  - The remembered scope survives relaunch.

#### SEARCH-G003 — Effective initial scope per location kind (where the setting applies)
- **Windows:** A search always starts in the current location. Special locations use their own scope: This PC = all drives, Home = index only, Recycle Bin = deleted items, library = library folders, zip folder = inside the archive.
- **Mac:** Each `Location` exposes `searchScopeRule: SearchScopeRule` (`.followsSetting` or `.fixed(SearchScope)`). The resolver (SEARCH-G001) applies the setting only for `.followsSetting`. Rules:

| Location kind | Rule | Initial scope | Placeholder en / de (`search.placeholder` = "Search %@" / "%@ durchsuchen") | Scope bar segments |
|---|---|---|---|---|
| Folder on a local or external volume, incl. volume roots and iCloud Drive folders | follows setting | current folder + subfolders / This Mac / previous | "Search Documents" / "Dokumente durchsuchen"; with This Mac: "Search This Mac" / "Diesen Mac durchsuchen" | This Mac · "“Documents”" · "“Documents” only" · [Shared] |
| Folder on a network volume (SMB/NFS/WebDAV/AFP) | follows setting | as above. Note: `NSMetadataQueryLocalComputerScope` excludes network volumes, so This Mac does **not** include the folder being viewed | as above | as above |
| Library (multi-root) | follows setting | "current folder" = all library roots | "Search Documents" (library name) | This Mac · "“Documents”" |
| This Mac root (This PC equivalent) | fixed | This Mac (SRCH-012) | "Search This Mac" | none (single scope) |
| Home (Windows 11 Home equivalent) | fixed | Home index search (SRCH-014) | "Search Home" / "Home durchsuchen" | This Mac · "Home" |
| Recent / Quick access list, Gallery | fixed | the list itself (SRCH-018) | "Search Recent" / "Search Gallery" | This Mac · list |
| Trash | fixed | Trash only (Trash items never appear in This Mac results) | "Search Trash" / "Papierkorb durchsuchen" | This Mac · "Trash" |
| Inside an archive opened as a folder | fixed | the archive (SRCH-017) | "Search archive.zip" | This Mac · "“archive.zip”" |
| Tag view | fixed | the tag (SEARCH-G010) | "Search “Red”" / "„Rot“ durchsuchen" | This Mac · "● “Red”" |
| Search results, saved search, Finder Smart Folder | fixed | keeps its own scope (refine, SRCH-107) | unchanged | unchanged |
| Devices / MTP / FTP (virtual file systems) | follows setting, but This Mac cannot include them | as setting | as folder | This Mac · folder |

  - The placeholder and the search field's `accessibilityLabel` are recomputed from the *resolved* initial scope. This happens on navigation, when the setting changes, and when the user picks another segment, so the setting's effect is always visible.
  - Finder only shows "Search"; MacExplorer follows Windows' "Search <location>" pattern (SRCH-001).
- **Design:** The setting does not apply to special locations because a This Mac search there would be surprising and Trash items are never in This Mac results. The help page explains this. Finder's behaviour in special locations may differ (verify: Finder with "Search This Mac" inside the Trash).
- **Feasibility:** full
- **Priority:** P1
- **Acceptance hints:**
  - A table-driven unit test covers each row × each of the 3 settings.
  - A UI test: with "Search This Mac", navigate to Trash → placeholder "Search Trash"; navigate to ~/Documents → placeholder "Search This Mac".

#### SEARCH-G004 — Find menu items and shortcuts that reflect the default scope
- **Windows:** Ctrl+E / Ctrl+F / F3 focus the search box; the scope is always the current location. The Windows 10 ribbon's This PC / Current folder / All subfolders buttons re-scope the running query.
- **Shortcut:** Windows Ctrl+E/Ctrl+F/F3 → Mac:
  - **⌘F** "Find…": focuses the box; a new search uses the default scope (SEARCH-G001/G003). ⌘E and F3 behave the same (SRCH-002).
  - **⌥⌘F** "Find in This Mac": always This Mac (SRCH-012).
  - **⌃⌥⌘F** "Find in “<current folder>”": always the current folder + subfolders. Proposal. It is not a macOS system shortcut or a Finder shortcut (⌃⌘F is Enter Full Screen and must not be used). Verify against the global keymap.
- **Mac:**
  - Edit ▸ Find submenu, in this order:
    1. "Find…" ⌘F
    2. "Find in This Mac" ⌥⌘F
    3. "Find in “Documents”" ⌃⌥⌘F
    4. separator
    5. "Close Search"
    6. "Search Options ▸"
  - Item 3's title is rebuilt in `menuNeedsUpdate(_:)` from the active tab's location. It is disabled when the location's rule is `.fixed` and the fixed scope is not a folder (This Mac root, Home, Recent).
  - The explicit-scope items count as a scope choice for SEARCH-G002.
  - If the search box already holds a query, ⌥⌘F / ⌃⌥⌘F re-scope and re-run it (as the Windows ribbon Location buttons do); otherwise they focus the box with that scope preselected.
- **Design:** Search field tooltip: en "Search the current folder and its subfolders (⌘F)" or "Search This Mac (⌘F)", depending on the resolved scope. de "Aktuellen Ordner und Unterordner durchsuchen (⌘F)" / "Diesen Mac durchsuchen (⌘F)".
- **Feasibility:** full
- **Priority:** P2
- **Acceptance hints:**
  - Menu titles update when switching tabs.
  - ⌃⌥⌘F in ~/Pictures with the setting "This Mac" searches ~/Pictures.
  - ⌥⌘F with a query typed re-runs the same query in This Mac.

#### SEARCH-G005 — "Shared" scope (connected server volumes)
- **Windows:** No scope button. Network searches happen by searching inside a mapped drive or UNC path (SRCH-016), using the server's index when the server is Windows and the share is indexed.
- **Finder ref (strings verified):**
  - The scope bar ("Search:" / "Durchsuchen:") offers "This Mac" / "Diesen Mac" and "“<folder>”" / "„<folder>“". A server-volume scope has the tooltip "Search in connected server volumes" / "Verbundene Servervolumes durchsuchen".
  - The This Mac tooltip is "Search your entire computer" / "Deinen gesamten Computer durchsuchen".
  - The segment title for the server scope is most likely "Shared" / "Geteilt" (verify which string table key the scope bar uses).
- **Shortcut:** none
- **Mac:**
  - Show the segment only while at least one non-local volume is mounted: `FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeIsLocalKey], options: [.skipHiddenVolumes])` with `volumeIsLocal == false`. Refresh on `NSWorkspace.didMountNotification` / `didUnmountNotification`.
  - Execution: Spotlight `searchScopes = [NSMetadataQueryIndexedNetworkScope]` covers servers with server-side search. Each remaining network volume is crawled by the `CrawlerBackend` with low parallelism (SRCH-016 rules), with the non-indexed info bar (SRCH-022).
  - SEARCH-G002 remembers this scope as `.shared`.
- **Design:** Segment order: This Mac · "“Folder”" · "“Folder” only" · Shared. Tooltips reuse Finder's verified strings.
- **Feasibility:** partial (fast only when the server supports Spotlight server search)
- **Priority:** P2

#### SEARCH-G006 — Adopting Finder's preference, onboarding choice and managed configuration
- **Windows:** not applicable.
- **Mac:**
  - Read Finder's value with `CFPreferencesCopyAppValue("FXDefaultSearchScope" as CFString, "com.apple.finder" as CFString)`. This works for a non-sandboxed app; it was verified to return `nil` when unset, and the same call returns `FavoriteTagNames`.
  - Mapping: `nil` / `SCev` → `.thisMac`; `SCcf` → `.currentFolder`; `SCsp` → `.previous`.
  - MacExplorer never applies Finder's value automatically, because the Windows behaviour is the product default, and never writes to Finder's domain. It offers:
    1. A first-run welcome page "Searching" with two radio choices:
       - "Like Windows File Explorer: search the current folder and subfolders" (preselected);
       - "Like Finder: search This Mac".
       
       The page also shows "Your current Finder setting: Search This Mac".
    2. A "Use Finder’s Setting" button next to the pop-up in Settings ▸ Search. It is disabled when both values already match.
  - Managed configuration: if `UserDefaults.standard.objectIsForced(forKey: "DefaultSearchScope")` (a configuration profile for MacExplorer's bundle ID), the pop-up is disabled. Footnote: en "This setting is managed by your organization." / de "Diese Einstellung wird von deiner Organisation verwaltet."
- **Design:** The welcome page is skippable, and the choice can be changed later in Settings.
- **Feasibility:** full
- **Priority:** P2
- **Acceptance hints:**
  - With `defaults write com.apple.finder FXDefaultSearchScope -string SCcf` (test machine only), the welcome page shows "Search the Current Folder" as Finder's setting.
  - MacExplorer's own default stays `.currentFolder` until the user chooses.

---

### 2. Tag browsing as search (SRCH-GAP-2)

Cross-references:
- The sidebar Tags section, the tag catalog (colors, favourites, rename/delete, "All Tags…") and tag editing are specified in the Tags gap of the navigation/panes areas.
- "Arrange by Tag" in libraries is VIEW-059 / DEV-110.
- The AQS `tags:` keyword is SRCH-057.

This section defines only what happens when a tag is *browsed*.

#### SEARCH-G007 — Tag view: live tag query across This Mac
- **Windows:** No equivalent.
  - Windows "Tags" are `System.Keywords` values stored inside file formats that support them (JPEG/XMP, Office documents, MP3…). The navigation pane has no Tags node.
  - Closest equivalents:
    - searching `tags:Red` in This PC (title "tags:Red - Search Results in This PC", verify);
    - "Arrange by: Tag" in libraries (VIEW-059);
    - Vista's "Stack by Tag" (SRCH-098).
- **Finder ref:**
  - "To see everything with a certain tag, click the tag in the Finder sidebar." (Apple Support, "Tag files and folders on Mac").
  - Finder's tag query template, taken verbatim from the Finder binary: `(%@ = "%@"cd) || ((_kMDItemFinderLabel = %d) && (kMDItemUserTags != "*"))`. Filled in: `(kMDItemUserTags = "Red"cd) || ((_kMDItemFinderLabel = 6) && (kMDItemUserTags != "*"))`.
  - The second clause brings in files that carry only a legacy color label and no tags.
  - Finder's general file-search hygiene filter, also from the binary: `kMDItemContentType != com.apple.mail.emlx && kMDItemContentType != com.apple.addressbook.person && kMDItemContentType != com.apple.ichat.ichat`, plus `kMDItemFSInvisible = 0`.
- **Shortcut:** none. Navigation shortcuts follow the sidebar rules: click = same tab, ⌘-click or middle-click = new tab, ⌥-click or context-menu item = new window (verify against the global navigation keymap).
- **Mac:**
  - **Entry points:**
    - a sidebar tag (click / keyboard ↩);
    - an item in the All Tags view;
    - "Show All Items Tagged “Red”" in the context menu of a tag chip (Details pane, Properties, Tags column);
    - the tag suggestion in the search dropdown (SEARCH-G017, "Show All" row);
    - the address bar alias `tag:Red` (SEARCH-G011);
    - URL `macexplorer-search:?tag=Red`;
    - App Intent "Show Items with Tag".
  - **Predicate** (built by a unit-tested `TagQueryBuilder`). The tag name goes in through `NSPredicate(format:)`, which treats the value literally. This was verified: `NSPredicate(format: "%K == %@", "kMDItemUserTags", "*")` returns nothing, while the Spotlight query string `kMDItemUserTags == "*"` matches every tagged item. So names containing `*`, `"` or `\` need no escaping.
    ```swift
    let byName = NSPredicate(format: "%K ==[cd] %@", "kMDItemUserTags", tag.name)
    var membership: NSPredicate = byName
    if let n = tag.legacyLabelIndex {   // see SEARCH-G013 rule 1
        let label = NSPredicate(fromMetadataQueryString:
            "(_kMDItemFinderLabel == \(n)) && (kMDItemUserTags != \"*\")")!
        membership = NSCompoundPredicate(orPredicateWithSubpredicates: [byName, label])
    }
    var hygiene = "(kMDItemContentType != \"com.apple.mail.emlx\") && (kMDItemContentType != \"com.apple.addressbook.person\") && (kMDItemContentType != \"com.apple.ichat.ichat\")"
    if !settings.showHiddenFiles { hygiene += " && (kMDItemFSInvisible == 0)" }
    query.predicate = NSCompoundPredicate(andPredicateWithSubpredicates:
        [membership, NSPredicate(fromMetadataQueryString: hygiene)!])
    ```
    Verified locally: the compound of a format predicate and a metadata-string predicate works in `NSMetadataQuery` and returns the tagged file plus the label-only file. `_kMDItemFinderLabel` is undocumented (Finder uses it). `kMDItemFSLabel` (public in MDItem.h, and reported as 6 by `mdls` for the same file) is the fallback if an integration test detects that the private attribute stopped working (verify that `kMDItemFSLabel` can be queried).
  - **Scopes:** `[NSMetadataQueryLocalComputerScope]`, which the header defines as "all local mounted volumes + user home (even if remote)". This includes iCloud Drive and File Provider domains that index into Spotlight, including dataless (not downloaded) items. `NSMetadataQueryIndexedNetworkScope` is added only when Settings ▸ Search ▸ "Include connected servers in tag views" is on (default off; verify whether Finder includes server volumes).
  - **Post-filter** (on the query queue, before hits reach the view model):
    - drop items inside a Trash (`~/.Trash`, `<volume>/.Trashes`);
    - drop items inside packages unless "System files" (SRCH-067) is on;
    - drop dotfiles when hidden files are hidden;
    - de-duplicate by `(volumeIdentifier, fileResourceIdentifier)` (firmlinks, SRCH-012).
  - **Lifecycle:**
    - One `NSMetadataQuery` per open tag view, on its own `OperationQueue` (`query.operationQueue`), inside an actor wrapper; `notificationBatchingInterval = 0.2`.
    - Results are copied into Sendable `SearchHit`s at once (NSMetadataItem is not Sendable).
    - The query stops when the tab leaves the location or closes; a snapshot is kept for Back/Forward (SRCH-007).
    - Background tabs keep the query but call `disableUpdates()` while hidden and `enableUpdates()` when shown again.
  - **Measured** (macOS 26, APFS, test folder):
    - a tag added with `setResourceValue(_:forKey: .tagNamesKey)` appeared in the live query in under 0.1 s;
    - a removed tag produced a "changed" update after about 1.0 s and a "removed" update after about 2.1 s;
    - a rename produced a "changed" update after about 1.5 s.
- **Design:** A tag view is a search whose scope is This Mac and whose query is the tag. It therefore gets the full search-results UI (SEARCH-G008), not a folder view. This is what makes the Folder column, Open File Location and refinement available.
- **Feasibility:** full for Spotlight-indexed locations (see SEARCH-G015)
- **Priority:** P1
- **Acceptance hints:**
  - Integration test (skipped when `mdutil -s /` reports indexing disabled): create fixtures in an indexed temp folder under the home directory:
    - a file tagged "Rot";
    - a file tagged "rot";
    - a file with legacy label 6 only;
    - a file tagged "Projekt X";
    - a hidden tagged file.
    
    Then `mdimport` them and assert that the tag view "Rot" returns exactly the first three.
  - A second test asserts that adding the tag to a file makes it appear within 3 s.

#### SEARCH-G008 — Tag view result presentation
- **Windows:** The search results template (SRCH-023): Details view with Name, Date modified, Type, Size and Folder; view settings are stored per template; results are sorted by rank, then Date modified.
- **Mac:**
  - Own view template `ViewTemplate.tagResults`, shared by all tag views. Changing the columns in "Red" also changes "Work", matching Windows' per-template view persistence.
  - Defaults:
    - Details view;
    - columns Name, Date modified, Type, Size, Folder, Tags;
    - sort by **Date modified, newest first** (Windows orders search results by rank, then Date modified; every tag hit has the same rank, so the tiebreak decides);
    - no grouping. "Group by ▸ Tags" (Finder: "Arrange by Tags") and all other grouping options are available.
  - The user's sort, grouping and columns persist in the template.
  - The Folder column uses the SRCH-023 format; its tooltip is the full POSIX path.
  - Every view mode, Quick Look (Space), the Preview pane and the Details pane work unchanged (SRCH-108).
  - Status bar:
    - while gathering: "Searching…" / "Suche läuft …" with a running count (SRCH-020);
    - afterwards: "12 items" / "12 Elemente" (plural rules in the string catalog);
    - with a selection: "3 items selected  4.2 MB";
    - no free-space segment (virtual location).
  - Progress: the indeterminate bar in the breadcrumb row (SRCH-020) runs until `NSMetadataQueryDidFinishGathering`.
- **Design:** Finder shows tag views like a folder without a location column. MacExplorer shows the Folder column by default because Windows users expect it in result sets and it shows where tagged items actually are.
- **Feasibility:** full
- **Priority:** P1
- **Acceptance hints:**
  - Default columns and sort match the list above.
  - Changing the view mode in one tag view applies to another tag view but not to normal folders or to plain search results.

#### SEARCH-G009 — Commands, drag and drop, and tag edits inside a tag view
- **Windows:** As for search results (SRCH-027): items behave normally; Paste and New folder are unavailable; drops on the background are rejected; "Open file location" (SRCH-026).
- **Shortcut:** as for search results. Open File Location ⌥⌘R (SRCH-026); ⌘Z / ⇧⌘Z for tag undo and redo.
- **Mac:**
  - All item commands from SRCH-027. "Open File Location" is the first context-menu section. It navigates the current tab to the parent folder, selects and reveals the item, and pushes a history entry, so Back returns to the tag view. ⌘-clicking the menu item opens it in a new tab.
  - Disabled (`validateUserInterfaceItem`) because the view is not a real folder: Paste, Paste Item Exactly, New Folder (⇧⌘N), New File, location-level "Copy Path" and "Open in Terminal". The same commands still work on selected items.
  - Cut (⌘X) followed by Paste in another folder moves the file. Tags travel with the file (xattr), so the row stays and its Folder cell updates. Cross-volume copies keep tags because `FileManager.copyItem` / `copyfile(COPYFILE_ALL)` copies xattrs. The row disappears only if the destination is not indexed.
  - **Drop on the view background applies the tag** to the dropped file URLs. Nothing is moved or copied. This is the same action as dropping onto the sidebar tag (verify that Finder accepts background drops in a tag window). Details:
    - The drag operation is `.copy` (the "+" badge); `draggingEntered` shows the status-bar hint "Add Tag “Red”" / "Tag „Rot“ hinzufügen".
    - Non-file pasteboard items are rejected. Files from other apps are accepted.
    - Registered with the undo manager as "Add Tag “Red”" (Finder's German undo pattern, verified: „Tag „^0“ hinzufügen“ widerrufen).
  - **Removing the tag** (tag toggle in the context menu, Details pane, Tags editor, or Finder's verified wording "Remove Tag “Red”" / "Tag „Rot“ entfernen"):
    - the row disappears immediately, without waiting for Spotlight's roughly 2 s removal update (SEARCH-G007 measurement);
    - the selection moves to the next row (or the previous row at the end);
    - ⌘Z restores the tag and the row.
  - Changes the app makes itself are applied optimistically. The later Spotlight update is idempotent (matched by file resource identifier).
  - Move to Trash (⌘⌫): the row disappears (Trash is excluded).
  - Rename (↩ / F2): the row updates in place and stays.
- **Design:** The background drop target makes a tag view useful for collecting files, as the Finder sidebar tag does. Everything else behaves exactly like search results.
- **Feasibility:** full
- **Priority:** P1
- **Acceptance hints:** UI tests for:
  - Paste disabled;
  - Open File Location followed by Back;
  - drag from a folder window onto the tag view adds the tag;
  - removing the tag removes the row within 100 ms and ⌘Z brings it back.

#### SEARCH-G010 — Refining a tag view (searching within a tag)
- **Windows:** No tag view. Adding terms to `tags:Red` refines the results (SRCH-107).
- **Mac:**
  - Search box placeholder: en "Search “Red”" / de "„Rot“ durchsuchen". This follows Finder's verified pattern "Search in “^1”" / „^1“ durchsuchen. Quotation marks are used because tag names are arbitrary text: "Search Work" would read as an instruction.
  - Typing starts a search with the **fixed** scope "tag" (SEARCH-G003; SEARCH-G001 does not apply). It is compiled as `(<tag membership predicate>) AND (<compiled AQS query>)`.
  - Name-only terms first filter the current hits in memory (instant). Metadata and content terms (`author:`, `contents:`…) re-query Spotlight with the combined predicate.
  - Scope bar: "This Mac" · "● “Red”", with the tag segment preselected. Choosing This Mac runs the same query without the tag filter; it becomes an ordinary This Mac search and the breadcrumb changes accordingly.
  - AQS `tag:` / `tags:` terms add further conditions. `tags:=Work` inside "Red" returns items tagged both. Semantics differ:
    - tag-view membership is an exact tag-name match (case-insensitive);
    - AQS `tags:work` keeps its Windows semantics from SRCH-057: word-prefix match over Finder tags and embedded keywords;
    - `tags:=Work` is exact.
  - Window/tab title while refining: "<query> – Search Results in “Red”" / "<query> – Suchergebnisse in „Rot“".
  - Esc / Close Search (SRCH-004 / SRCH-030) returns to the unrefined tag view: its history entry, selection and scroll position.
- **Design:** The same scope bar as folder searches, so no new concepts.
- **Feasibility:** full
- **Priority:** P1
- **Acceptance hints:**
  - In "Rot", typing "rechnung" shows only tagged items whose name contains "rechnung".
  - Switching to This Mac shows untagged matches too.
  - Esc restores the full tag list.

#### SEARCH-G011 — History entry, breadcrumb, address bar and session restore for tag views
- **Windows:** Running a search adds a history entry; the address bar ends with "Search Results in <Folder>" (SRCH-007). Search results are not added to Quick access / Recent folders (verify).
- **Shortcut:** Back ⌘[ (and the global keymap's alternatives), Forward ⌘]. Address bar editing: ⌘L (address-bar area).
- **Mac:**
  - **Location model:** `Location.tag(TagRef)` with `struct TagRef: Codable, Hashable, Sendable { let name: String; let colorIndex: Int /* 0–7 */ }`.
    - `name` is the tag catalog spelling.
    - Equality and hashing fold case and Unicode normalisation (`name.precomposedStringWithCanonicalMapping.lowercased(with: .current)`), so "rot", "Rot" and the NFD form of "Grün" all identify the same view.
  - **History:**
    - Navigating to a tag pushes one `HistoryEntry(location: .tag(ref), title: ref.displayName, icon: .tagColor(ref.colorIndex), viewState)`.
    - Choosing the tag that is already shown pushes nothing (as with the current folder); ⌘R re-runs the query.
    - Back/Forward show the cached snapshot at once and restart the live query. Selection and scroll position are restored by file resource identifier.
    - The Back/Forward history menu (long-press or right-click on the buttons) lists the entry as "● Red".
  - **Refinement** adds `.search(SearchSpec(root: .tag(ref), query: …))` on commit: Enter, or results shown for 2 s or more while typing live. Keystrokes do not add entries; later edits replace the entry (SRCH-007 rule).
  - **Breadcrumb:** "Tags" › "● Red" (Finder string "Tags" / "Tags", verified). The "Tags" crumb opens the All Tags view (Tags gap). Refining appends "Search Results in “Red”" / "Suchergebnisse in „Rot“".
  - **Address bar edit mode:**
    - shows the canonical link `macexplorer-search:?tag=Red`, percent-encoded UTF-8 (SRCH-092);
    - also accepts the typed alias `tag:Red` or `tag:"Project X"` (case-insensitive), resolved against the tag catalog;
    - an unknown name still opens a tag view (empty state, SEARCH-G015);
    - typed aliases go into typed-address history (navigation area).
  - Tag views are **not** added to the Recent folders / Quick access "Recent" lists (Windows does not list searches there).
  - Session restore, Recently Closed Tabs (⇧⌘T) and Duplicate Tab restore or copy the `TagRef`. If the tag no longer exists, the stored name is used (empty state).
- **Design:** The breadcrumb looks like a folder path, so users always know where they are (the user's explicit requirement), even though the location is virtual.
- **Feasibility:** full
- **Priority:** P1
- **Acceptance hints:**
  - Documents → Rot → Back returns to Documents with its selection; Forward returns to Rot.
  - Typing `tag:rot` in the address bar opens "Rot".
  - Quitting and relaunching restores a tag tab.
  - The Back menu shows "Rot" with a red dot.

#### SEARCH-G012 — Tab title, window title, icon and accessibility of a tag view ("Red" / "Rot")
- **Windows:** A search tab or window is titled "<query> - Search Results in <Folder>" (SRCH-007). There are no tag views.
- **Finder ref:** A tag window is titled with the tag name (icon: verify).
- **Mac:**
  - **Title = `TagRef.displayName`, the tag name exactly as the user's tag catalog spells it. It is never translated at display time.**
  - macOS creates the default tags in the user's language, so the default red tag is "Red" on an English Mac and "Rot" on a German Mac. Verified on this German Mac: `com.apple.finder` `FavoriteTagNames` = "", "Rot", "Orange", "Gelb", "Grün", "Blau", "Lila", "Grau". Finder's catalog strings TG_COLOR_n: en Gray/Green/Purple/Blue/Yellow/Red/Orange, de Grau/Grün/Lila/Blau/Gelb/Rot/Orange. The tab therefore reads "Red" or "Rot" because that is the tag's real name.
  - Only a *label-only* tag view (a legacy color label with no catalog entry, SEARCH-G013) is titled with MacExplorer's own localized color name (en "Red", de "Rot").
  - Tab and window title while refining: "<query> – Search Results in “Red”" / "<query> – Suchergebnisse in „Rot“".
  - Tab icon:
    - a 12 pt filled circle in the tag color from `NSWorkspace.shared.fileLabelColors[colorIndex]` (verified API; it returns 8 colors indexed by label number) or the matching system color;
    - colorless tags use the SF Symbol `tag`.
    
    The Window menu shows the same title and icon. There is no proxy icon (`window.representedURL = nil`).
  - Tab tooltip: en "Items tagged “Red” on This Mac" / de "Objekte mit dem Tag „Rot“ auf diesem Mac".
  - VoiceOver:
    - tab `accessibilityLabel` = "Red, tag" / "Rot, Tag";
    - when gathering finishes, post `.announcementRequested` with "12 items" / "12 Elemente" (SRCH-029).
  - The title updates live when the tag is renamed (SEARCH-G014).
  - Long names are truncated in the middle in the tab bar; the full name is in the tooltip.
- **Design:** Same position and typography as folder tab titles; the color dot replaces the folder icon.
- **Feasibility:** full
- **Priority:** P1
- **Acceptance hints:**
  - On an en-US test account, opening the red default tag shows the tab title "Red".
  - On a de-DE account it shows "Rot".
  - A label-only view shows "Rot" when MacExplorer runs in German and "Red" when it runs in English. This comes from MacExplorer's string catalog, with English as the fallback.
  - Snapshot tests cover title plus icon for colored and colorless tags.

#### SEARCH-G013 — Tag name matching, legacy color labels and tags in other languages
- **Windows:** not applicable. `System.Keywords` matching is case-insensitive.
- **Verified macOS behaviour (local tests, macOS 26):**
  - Tags are stored in the xattr `com.apple.metadata:_kMDItemUserTags` as a binary-plist array of `"<name>\n<colorIndex>"` strings, e.g. `"Rot\n6"`, `"Projekt X\n0"`. Spotlight exposes only the names, in `kMDItemUserTags`.
  - Spotlight string equality is case-sensitive without a modifier: `kMDItemUserTags == "rot"` does not find "Rot", but `"rot"c` does.
  - The `d` modifier did **not** make "GRUN" match "Grün" (Spotlight stored the name decomposed, "Grün"). NFC and NFD query strings both match. In practice, matching is case-insensitive, normalisation-insensitive and diacritic-sensitive.
  - Setting `.tagNamesKey` resolves the color from the user's catalog case-insensitively: "rot" gets color 6 on the German Mac. The name is stored as typed ("rot\n6"). A name not in the catalog gets color 0 ("red" on the German Mac → "red\n0", a separate colorless tag).
  - Files with only a legacy Finder label (FinderInfo label bits, `labelNumber` 1–7) and no tag xattr:
    - Spotlight has no `kMDItemUserTags` for them but `_kMDItemFinderLabel = n` (also `kMDItemFSLabel = n`);
    - `URLResourceValues.tagNames` synthesizes the localized color name (["Red"] in an English-localized process);
    - `localizedLabel` returns "Red".
  - Any colored tag also sets the FinderInfo label bits (the "Rot" file had `labelNumber` 6).
  - Spotlight wildcards: `"Projekt*"cd` and `"*x*"cd` work on `kMDItemUserTags`; a `*` in the middle (`"gr*n"`) and `?` did not match in the test. This also affects SRCH-036 (verify the same for `kMDItemFSName` before relying on DOS-style `?`).
- **Rules for MacExplorer:**
  1. **Membership** = `kMDItemUserTags ==[cd] name` (Finder uses `cd`), OR the legacy label clause. The legacy clause is added only when the tag's color index is 1–7 and its name equals, case-insensitively, the localized color name for that index in the UI language or in English. So "Rot" and "Red" (on German and English Macs) include label-6-only files, but a red tag named "Urgent" does not (verify against Finder with a renamed color tag).
  2. **Canonical spelling:** a tag view opened from an item whose tag is spelled differently ("rot") resolves to the catalog entry ("Rot") for title and history. If there is no catalog entry, the spelling of the first occurrence is used.
  3. **Other languages:** "Red" and "Rot" are different tags. A file tagged "Red" on an English Mac appears under "Red", not "Rot", on a German Mac, although both are red. MacExplorer must not merge them (Finder does not; verify). An optional P2 command "Show All Items with Color ● Red" runs `_kMDItemFinderLabel == 6` over This Mac and covers every red tag in any language.
  4. **Literal names:** tag names containing `*`, `?`, `"` or `\` are matched literally, because the name goes through `NSPredicate(format:)`.
  5. **Saved-search strings** (`.savedSearch` RawQuery, SEARCH-G016) that must be Spotlight query strings escape `"` and `\` with a backslash. Names containing `*` or `?` cannot be expressed exactly in a raw query: escaping `\*` returned no results in the test. Such names are saved with the `MacExplorerTag` key only, and Finder shows a best-effort query (verify).
- **Mac:** `TagMatcher` (a pure struct) implements these rules for the Spotlight predicate and for the in-memory evaluator (refinement, crawler fallback). Both paths use the same folding: `compare(_:options: [.caseInsensitive])` after `precomposedStringWithCanonicalMapping`.
- **Design:** The Details pane shows tag chips in catalog spelling. A tooltip on a differently spelled chip shows the spelling stored in the file.
- **Feasibility:** full
- **Priority:** P1
- **Acceptance hints:** Golden tests for predicate strings. Integration fixtures for:
  - "Rot" vs "rot" vs "ROT" (all in the "Rot" view);
  - "Grün" NFC vs NFD (both included);
  - "Grun" (excluded from "Grün");
  - a label-only file (included in "Rot");
  - a file tagged "Red" with color 6 on a German Mac (excluded from "Rot", included in "Red");
  - a tag named `A*B` (does not match "AxB").

#### SEARCH-G014 — Live updates, tag rename or delete, and performance
- **Windows:** Search results are snapshots (SRCH-028).
- **Mac:**
  - Tag views are **always live**, as in Finder. The search setting "Keep search results up to date" (SRCH-028) does not apply to them.
  - `NSMetadataQueryDidUpdate` user-info keys `NSMetadataQueryUpdateAddedItemsKey` / `…RemovedItemsKey` / `…ChangedItemsKey` (verified) feed a diffable update at no more than 5 Hz. The selection is preserved; items that were renamed or moved update their Name and Folder cells in place.
  - **Tag rename or delete done in MacExplorer** (Tags gap): open views of that tag are pointed at the new name at once. The title, history entries and saved session state update, and the query restarts. Finder shows the progress texts "Renaming tag ^0 to ^1." / "Tag ^0 in ^1 umbenennen." and "Updating tag index." / "Tag-Index aktualisieren." for the same operation (strings verified). MacExplorer shows a comparable progress row (file-operations area).
  - **Tag rename or delete done elsewhere** (Finder, another Mac through iCloud tag sync):
    - there is no public catalog-change notification (`NSWorkspaceDidChangeFileLabelsNotification` covers only label names and colors, verify);
    - detection: the view's hits drain to zero, and a check of `FavoriteTagNames` (`CFPreferencesCopyAppValue`) plus `valueLists` for `kMDItemUserTags` no longer contains the name;
    - the view then shows the empty state "The tag “Red” is no longer used on this Mac." / "Das Tag „Rot“ wird auf diesem Mac nicht mehr verwendet." with a "Show All Tags" button.
  - **Performance targets** (for DoD; measure on the reference Mac):
    - first result batch ≤ 300 ms and gathering complete ≤ 2 s for 10 000 tagged items;
    - at most 1 KB of memory per hit;
    - no main-thread work above 8 ms per update batch.
- **Design:** Rows that arrive or leave are animated (fade), as for live search results (SRCH-028).
- **Feasibility:** partial. External catalog renames can only be detected heuristically.
- **Priority:** P1
- **Acceptance hints:**
  - Tagging a file in Finder while MacExplorer shows the tag view makes the file appear within 3 s; untagging removes it within 3 s.
  - Renaming a tag in MacExplorer retitles open tabs immediately.

#### SEARCH-G015 — Empty state, Spotlight coverage gaps and non-indexed volumes
- **Windows:** "No items match your search." (SRCH-021); the non-indexed info bar (SRCH-022).
- **Mac:**
  - **Empty state** after gathering finishes with zero hits: en "No items have the tag “Red”." / de "Keine Elemente haben das Tag „Rot“." "Elemente" keeps MacExplorer's Windows-style German term from SRCH-021/029; Finder itself uses "Objekte". Buttons: "Show All Tags", and "Search Again in This Mac" for `tags:Red`, which also covers embedded keywords.
  - **Coverage banner** when a mounted local volume has Spotlight indexing disabled (per-volume `mdutil -s` cache, SRCH-022):
    - text: en "Tagged items on drives Spotlight doesn't index aren't shown: <volume names>." / de "Objekte mit Tags auf Laufwerken, die Spotlight nicht indiziert, werden nicht angezeigt: <Volumes>.";
    - action "Scan These Drives (slower)" starts `TagCrawler`;
    - action "Don't Show Again".
  - **Boot volume not indexed:** a full-view message "Tags can't be shown because Spotlight indexing is turned off for “Macintosh HD”." / "Tags können nicht angezeigt werden, da die Spotlight-Indizierung für „Macintosh HD“ deaktiviert ist." with "Spotlight Settings…" (`x-apple.systempreferences:com.apple.Spotlight-Settings.extension`, SRCH-022) and "Scan Home Folder (slower)".
  - **`TagCrawler`:**
    - `FileManager.enumerator(at:includingPropertiesForKeys: [.tagNamesKey, .labelNumberKey, .isHiddenKey, .isPackageKey], options: [.skipsPackageDescendants])` (skipsHiddenFiles only when hidden items are off);
    - bounded parallelism per device type (SRCH-033);
    - results merged into the same hit list, de-duplicated.
    
    Reading `.tagNamesKey` costs one xattr read per file. The FinderInfo label bits cannot replace it, because colorless tags leave no label (verified: the "red\n0" file had no `com.apple.FinderInfo`).
  - With the optional name index (SRCH-106), the index also stores tag names and updates them from FSEvents `kFSEventStreamEventFlagItemXattrMod`. Tag views then include those volumes instantly.
  - Network shares are excluded unless "Include connected servers in tag views" is on. Even then only servers with Spotlight server search are queried. There is no automatic crawl of servers.
  - **TCC:** Spotlight results do not trigger folder consent prompts. `TagCrawler` walking ~/Desktop, ~/Documents, ~/Downloads or removable volumes does (SRCH-032). The sidebar tag order in `~/Library/Application Support/com.apple.sharedfilelist/` is TCC-protected: listing that folder failed with "Operation not permitted" in this environment. The tag catalog must therefore come from `FavoriteTagNames` plus Spotlight value lists unless the user grants Full Disk Access (Tags gap).
- **Design:** The banner uses the same inline style as SRCH-022, never a modal.
- **Feasibility:** partial. Coverage outside Spotlight costs a slow crawl or the opt-in name index.
- **Priority:** P1 for the empty state and banner, P2 for `TagCrawler` and name-index integration.
- **Acceptance hints:**
  - With an external test volume where `mdutil -i off` is set, the banner lists that volume.
  - "Scan These Drives" finds a tagged file on it.
  - The empty-state text is exact in en and de.

#### SEARCH-G016 — Saving, linking and reusing a tag view
- **Windows:** "Save search" (SRCH-089) writes a `.search-ms` file; saved searches can be pinned to Quick access.
- **Shortcut:** ⌘S "Save Search…" while a tag view or its refinement is shown (SRCH-081 proposal).
- **Mac:**
  - "Save Search…" writes a Finder-compatible `.savedSearch` (SRCH-089):
    - `RawQuery` = the membership + hygiene predicate as a Spotlight query string (`(kMDItemUserTags == "Red"cd) || ((_kMDItemFinderLabel == 6) && (kMDItemUserTags != "*"))` + hygiene), with escaping per SEARCH-G013 rule 5;
    - `RawQueryDict.SearchScopes = ["kMDQueryScopeComputer"]`;
    - `FinderFilesOnly = true`;
    - MacExplorer keys `MacExplorerTag = {name, colorIndex}` and `MacExplorerView` (template settings).
    
    Suggested file name: the tag name ("Red.savedSearch" / "Rot.savedSearch").
  - "Copy Search Link" (scope-bar overflow) copies `macexplorer-search:?tag=Red`.
  - "Add to Quick Access" (pin) on a tag view creates a Quick access item of kind `.tag`. Dragging the breadcrumb's tag crumb or the tab into the sidebar Quick access section does the same.
  - Opening a MacExplorer-saved tag search restores a tag view (title "Red"), not a generic search.
- **Design:** Same UI as saving a normal search; the Save panel defaults to `~/Library/Saved Searches` (SRCH-089).
- **Feasibility:** full
- **Priority:** P2
- **Acceptance hints:**
  - The saved file opens in Finder as a Smart Folder showing the same items (manual check).
  - Reopened in MacExplorer, it shows the tag title and the color dot.

#### SEARCH-G017 — Tag suggestions in the search box
- **Windows:** The search dropdown suggests recent searches and files (SRCH-084, SRCH-088). The filter builder offers tag values for `tags:` (SRCH-064).
- **Finder ref:** "Enter the tag color or name in the search field, then select the tag from the suggestions." (Apple Support, "Tag files and folders on Mac").
- **Shortcut:** ↓ ↑ ↩ in the dropdown. ⌘↩ on a tag row opens the tag view in a new tab (SRCH-109 convention).
- **Mac:**
  - While at least one character is typed in any search box, the dropdown (SRCH-005) shows a section "Tags" / "Tags" with up to 5 tags. A tag is listed when its name has a case-insensitive prefix match, or when the typed text is a prefix of a color name in the UI language or English. "rot" or "red" lists every tag with color index 6.
  - Rows show the color dot, the name and an item count. Counts come from a shared, cached `NSMetadataQuery` with `valueListAttributes = ["kMDItemUserTags"]` over `NSMetadataQueryLocalComputerScope`. Verified: `valueLists["kMDItemUserTags"]` returns an `NSMetadataQueryAttributeValueTuple` per tag with `value` and `count`.
  - Choosing a tag row (↩ or click) adds an exact tag condition (`tags:="Red"`) to the query *within the current scope*, as Finder's tag token does.
  - A trailing row "Show All Items Tagged “Red”" / "Alle Objekte mit dem Tag „Rot“ anzeigen" opens the tag view (SEARCH-G007) instead.
- **Design:** The tag section appears below "Recent searches" and above file suggestions; colors use the system tag colors so they look the same in light and dark mode.
- **Feasibility:** full
- **Priority:** P2
- **Acceptance hints:**
  - Typing "ro" on a German Mac lists "Rot".
  - ↩ adds the tag filter to the current folder search.
  - The last row opens the "Rot" tag view.

---

### 3. Changes to existing SRCH entries and new UI strings

**Amendments to `search.md` (for PLAN.md and CHECK.md):**
- **SRCH-001 / SRCH-010:** the placeholder and initial scope come from SEARCH-G003. "Search Documents" is shown only when the resolved scope is the folder; with the setting "Search This Mac" the placeholder is "Search This Mac".
- **SRCH-002 / SRCH-012:** add ⌃⌥⌘F "Find in “<folder>”" (SEARCH-G004). ⌘F now follows the default scope.
- **SRCH-011:** the scope-bar segments are fixed as This Mac · "“Folder”" · "“Folder” only" · [Shared] (SEARCH-G005). Every segment click writes the previous-scope store (SEARCH-G002).
- **SRCH-036:** local testing found that `*` in the middle of a value and `?` did not match on `kMDItemUserTags` in Spotlight query strings (SEARCH-G013). Verify on `kMDItemFSName` before relying on Spotlight for DOS-style `?`; the evaluator fallback may be needed.
- **SRCH-057:** tag-view membership uses exact matching (SEARCH-G013). AQS `tags:` keeps the Windows word-prefix semantics. Document the difference in help.
- **SRCH-071 (Restore Defaults):** also resets "When performing a search:" to "Search the Current Folder".

**New strings (for `Localizable.xcstrings`; "verified" = identical to Finder's macOS 26 string tables):**

| Key | en | de |
|---|---|---|
| settings.search.scope.label | When performing a search: | Bei Suchvorgängen: (verified) |
| settings.search.scope.thisMac | Search This Mac | Diesen Mac durchsuchen (verified) |
| settings.search.scope.currentFolder | Search the Current Folder | Aktuellen Ordner durchsuchen (verified) |
| settings.search.scope.previous | Use the Previous Search Scope | Letzten Suchbereich verwenden (verified) |
| settings.search.scope.footnote | “Search the Current Folder” includes all subfolders, like Windows File Explorer. | „Aktuellen Ordner durchsuchen“ schließt alle Unterordner ein – wie im Windows-Explorer. |
| settings.search.scope.previous.help | Starts each new search with the scope you last chose in the scope bar. | Startet jede neue Suche mit dem Suchbereich, den du zuletzt in der Suchleiste ausgewählt hast. |
| settings.search.scope.useFinder | Use Finder’s Setting | Finder-Einstellung übernehmen |
| settings.managed | This setting is managed by your organization. | Diese Einstellung wird von deiner Organisation verwaltet. |
| search.scopebar.label | Search: | Durchsuchen: (verified) |
| search.scope.thisMac | This Mac | Diesen Mac (verified) |
| search.scope.thisMac.tooltip | Search your entire computer | Deinen gesamten Computer durchsuchen (verified) |
| search.scope.folder | “%@” | „%@“ (verified) |
| search.scope.shared | Shared | Geteilt (verify key) |
| search.scope.shared.tooltip | Search in connected server volumes | Verbundene Servervolumes durchsuchen (verified) |
| find.inThisMac | Find in This Mac | Auf diesem Mac suchen |
| find.inFolder | Find in “%@” | In „%@“ suchen |
| search.field.tooltip.folder | Search the current folder and its subfolders (⌘F) | Aktuellen Ordner und Unterordner durchsuchen (⌘F) |
| search.field.tooltip.thisMac | Search This Mac (⌘F) | Diesen Mac durchsuchen (⌘F) |
| tag.placeholder | Search “%@” | „%@“ durchsuchen (pattern verified) |
| tag.breadcrumb.root | Tags | Tags (verified) |
| tag.tab.tooltip | Items tagged “%@” on This Mac | Objekte mit dem Tag „%@“ auf diesem Mac |
| tag.tab.axLabel | %@, tag | %@, Tag |
| tag.empty | No items have the tag “%@”. | Keine Elemente haben das Tag „%@“. |
| tag.gone | The tag “%@” is no longer used on this Mac. | Das Tag „%@“ wird auf diesem Mac nicht mehr verwendet. |
| tag.coverage.banner | Tagged items on drives Spotlight doesn't index aren't shown: %@. | Objekte mit Tags auf Laufwerken, die Spotlight nicht indiziert, werden nicht angezeigt: %@. |
| tag.coverage.scan | Scan These Drives (slower) | Diese Laufwerke durchsuchen (langsamer) |
| tag.spotlightOff | Tags can't be shown because Spotlight indexing is turned off for “%@”. | Tags können nicht angezeigt werden, da die Spotlight-Indizierung für „%@“ deaktiviert ist. |
| tag.showAll | Show All Items Tagged “%@” | Alle Objekte mit dem Tag „%@“ anzeigen |
| tag.showAllTags | Show All Tags | Alle Tags anzeigen |
| tag.drop.hint | Add Tag “%@” | Tag „%@“ hinzufügen |
| tag.remove | Remove Tag “%@” | Tag „%@“ entfernen (verified) |
| tag.color.1 … tag.color.7 | Gray, Green, Purple, Blue, Yellow, Red, Orange | Grau, Grün, Lila, Blau, Gelb, Rot, Orange (verified, TG_COLOR_1–7) |
| tag.color.0 | No Color | Ohne Farbe (verified) |

Note: `find.inThisMac` uses the dative "Auf diesem Mac suchen". Do not reuse the scope-bar segment label "Diesen Mac", which is accusative. The default non-color tags macOS creates are "Work" / "Büro", "Home" / "Benutzerordner" and "Important" / "Wichtig" (verified TG_DEFAULT_1–3). These are user data (catalog names), not MacExplorer strings.

---

### Sources

Fetched and used:
- Apple Support — Tag files and folders on Mac (clicking a sidebar tag shows everything with that tag; searching by tag color or name via suggestions; choosing sidebar tags in Finder Settings ▸ Tags): https://support.apple.com/guide/mac-help/tag-files-and-folders-mchlp15236/mac
- Apple Support — Organize your files in the Finder (Smart Folders collecting "every file tagged 'Work'"): https://support.apple.com/guide/mac-help/organize-your-files-in-the-finder-mchle9f0a1b2/mac
- Microsoft Learn — Advanced Query Syntax (WDS reference: keywords property, folder/under/path, store: scopes): https://learn.microsoft.com/en-us/windows/win32/lwef/-search-2x-wds-aqsreference
- Windows sources already listed in `search.md` (AQS programmatic reference, search-ms, saved-search format, Insider notes) for SRCH-007/010/011/012/016/023/026/027 cross-references.

Local verification on this Mac (macOS 26 SDK and system, German system language):
- `/System/Library/CoreServices/Finder.app/Contents/Resources/Base.lproj/PreferencesWindow.nib`: English strings "When performing a search:", "Search This Mac", "Search the Current Folder", "Use the Previous Search Scope" (this order), "Show these tags in the sidebar:", "Tint folders based on tags".
- `de.lproj/PreferencesWindow.strings` and `de.lproj/Localizable.strings`: "Bei Suchvorgängen:", "Diesen Mac durchsuchen", "Aktuellen Ordner durchsuchen", "Letzten Suchbereich verwenden".
- `en.lproj` / `de.lproj/LocalizableMerged.strings`: FF20.1_V1 “^1” / „^1“, FF20.3_V1 "Search in “^1”" / "„^1“ durchsuchen", FF22 This Mac / Diesen Mac, FF27.1, FF28 (server-volume scope tooltip), SB3/SB37 (searching status), SD8.3 Tags, SD10 "All Tags…" / "Alle Tags …", SD18 "Recent Tags" / "Benutzte Tags", GV12 "No Tags" / "Ohne Tags", N160.1 "Remove Tag “^0”" / "Tag „^0“ entfernen", PW37/PW39 (tag rename progress), TG_COLOR_0–7, TG_DEFAULT_1–3.
- Finder binary (`strings`): `FXDefaultSearchScope`, `FXLastSearchScope`, four-char scope codes (`SCev`, `SCcf`, `SCsp`, `SCsf`, `SChm`, `SCmm`, `SCsv`), the tag query template `(%@ = "%@"cd) || ((_kMDItemFinderLabel = %d) && (kMDItemUserTags != "*"))`, the hygiene filter excluding `com.apple.mail.emlx` / `com.apple.addressbook.person` / `com.apple.ichat.ichat`, `kMDItemFSInvisible = 0`, `FavoriteTagNames`, `ShowRecentTags`.
- `defaults read com.apple.finder`: `FXDefaultSearchScope` absent (= This Mac), `FavoriteTagNames` = "", Rot, Orange, Gelb, Grün, Blau, Lila, Grau, `SidebarTagsSctionDisclosedState = 1`. `CFPreferencesCopyAppValue` reads the same values from a non-sandboxed Swift process.
- Test programs (Swift, macOS 26): `NSURL.setResourceValue(_:forKey: .tagNamesKey)` storage format ("Rot\n6", "red\n0", catalog color lookup is case-insensitive); legacy `labelNumberKey` without tags → `tagNames` ["Red"], `localizedLabel` "Red"; Spotlight tests with `mdfind` / `NSMetadataQuery` (case-sensitivity without `c`, `cd` not folding "ü", NFC/NFD equivalence, literal values through `NSPredicate(format:)`, compound predicates, `valueListAttributes` counts, wildcard behaviour); live-update latency (added < 0.1 s, removed about 2.1 s, rename about 1.5 s).
- SDK headers: `NSWorkspace.h` (`fileLabels`, `fileLabelColors`, `NSWorkspaceDidChangeFileLabelsNotification`); `NSMetadata.h` (`NSMetadataQueryLocalComputerScope` "all local mounted volumes + user home (even if remote)", `NSMetadataQueryIndexedNetworkScope`, update user-info keys); `MDItem.h` (`kMDItemFSLabel`, `kMDItemFSInvisible` public; `kMDItemUserTags` not exported as a constant).
- TCC check: listing `~/Library/Application Support/com.apple.sharedfilelist/` failed with "Operation not permitted" (Full Disk Access needed to read the Finder sidebar tag list directly).
