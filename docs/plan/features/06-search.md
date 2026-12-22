[← PLAN.md](../../../PLAN.md) · Feature specification, part of PLAN.md §6

> **Precedence:** the decision log (PLAN.md §5.9) overrides the catalogs (appendices A–C), and both override this file. Where this file conflicts with a decision, the decision applies.

### 6.6 Search and filtering

Search follows Windows File Explorer: every location has a search box at the trailing end of the navigation bar, a search covers the current folder and all its subfolders by default, the query language is Advanced Query Syntax (AQS) with English and German keywords, results appear in a *Search Results* view with a Folder column, a history entry and a "Search Results in …" crumb, and the Windows 10 *Search Tools* ribbon and the Windows 11 *Search options* menu are reproduced as a scope bar, an Edit ▸ Find submenu and a contextual command-bar group. Execution is Mac-native: Spotlight (`NSMetadataQuery`) answers indexed scopes, an own crawler covers everything Spotlight does not index (external and network volumes, excluded folders, archives), and both paths share one parser and one evaluator so they return the same items. Finder tags are browsed as live searches (tag views). Column-header filters are specified with the views (VIEW-060…VIEW-065). Command IDs, shortcuts and menu positions come from Appendix A, setting keys and defaults from Appendix B, property keys, buckets and AQS aliases from Appendix C.

#### 6.6.0 Shared model and components

**Pipeline.** `SearchField` (ChromeUI) → `SearchSession` (Model, one per tab) builds a `SearchRequest` (Core) → `AQSParser` (Core) produces a `QueryNode` AST → `SearchEngine` (ExplorerSearch) asks `SearchPlanner` for one sub-plan per root → backends stream `[SearchHit]` batches (`AsyncThrowingStream`) → `SearchSession` merges, de-duplicates, ranks and publishes an item collection that the ordinary browser views display (SRCH-108).

```swift
// ExplorerCore
public struct SearchRequest: Hashable, Codable, Sendable {
    public var query: String              // AQS text exactly as typed (after input normalisation, SRCH-040)
    public var scope: SearchScope
    public var options: SearchOptions     // snapshot of the search.* settings when the search started
}
public enum SearchScope: Hashable, Codable, Sendable {
    case folder(URL, recursive: Bool)     // SRCH-010 (true) / SRCH-011 (false)
    case roots([URL])                     // library (SRCH-015), Search Again In ▸ Custom… (SRCH-013)
    case thisMac                          // SRCH-012
    case home                             // SRCH-014
    case shared                           // SEARCH-G005
    case special(SpecialSearchLocation)   // trash, recent, gallery (SRCH-018)
    case archive(URL, innerPath: String)  // SRCH-017
    case tag(TagRef)                      // SEARCH-G007, SEARCH-G010
}
public enum SearchScopeKind: String, Codable, Sendable { case thisMac, currentFolder, currentFolderOnly, shared }
public struct TagRef: Codable, Hashable, Sendable { public let name: String; public let colorIndex: Int }  // 0–7; equality folds case + NFC (SEARCH-G011)
```

`Location.search(SearchRequest)` and `Location.tag(TagRef)` are the history and session representations (SRCH-007, SEARCH-G011).

| Component | Package | Responsibility |
|---|---|---|
| `AQSLexer`, `AQSParser`, `QueryNode`, `AQSEvaluator`, `AQSDateParser`, `DatePeriodResolver`, `QueryEditor`, `KindMap`, `TagMatcher`, `SearchScopeResolver`, `SearchScopeRule`, `SearchURLCodec` | ExplorerCore | Pure, fully unit-tested language and scope logic. The keyword tables are data of `PropertyCatalog` (Appendix C, AQS column). Buckets come from `ItemGrouper` (Appendix C §C.3). |
| `SearchEngine`, `SearchPlanner`, `SpotlightBackend`, `SpotlightQueryCompiler`, `CrawlerBackend`, `ArchiveSearchProvider`, `TagSearchBackend`, `TagCrawler`, `ContentMatcher`, `TextExtractor` registry, `RelevanceScorer`, `ResultFilter`, `SuggestionProvider`, `IndexStatusService`, `PropertyRegistry` (property → Spotlight attributes and crawler extractors), `MetadataProvider`, `NameIndex`, `OpenSearchProvider`, `NaturalLanguageQueryTranslator` | ExplorerSearch | Execution. Depends on ExplorerCore only (§4.1 rule 3): directory enumeration and archive listing arrive through the Core protocols `DirectoryEnumerating` and `ArchiveListing`, implemented by ExplorerFileSystem (`DirectoryLister`, `ArchiveReader`) and injected by `AppEnvironment`; tests use the `FileManager`-based fallback inside ExplorerSearch. |
| `SearchHistoryStore` (`search-history.json`), `SavedSearchStore` (`.savedSearch` read/write, `.search-ms` import), `FinderPreferencesReader` | ExplorerStores | Persistence (base directory injectable). |
| `SearchSession`, `SearchScopeMemory`, `SearchLocationProvider`, `TagLocationProvider`, `SavedSearchProvider` | ExplorerModel | Per-tab state, history integration, live updates, refinement. |
| `SearchField`, `SearchFieldController`, `SearchFieldEditor`, `SearchSuggestionPanel`, `SearchScopeBar`, address-bar search progress and crumb, contextual command-bar group, status-bar count | ExplorerChromeUI | Chrome. |
| `SearchResultsView` (templates `searchResults`, `tagResults`), `HitHighlighter`, `SearchEmptyStateView`, `SearchInfoBar` | ExplorerBrowserUI | Content area. |
| Settings ▸ Search tab, Save Search panel, onboarding "Searching" page | ExplorerDialogsUI | Dialogs. |
| `SearchCommandHandler` (all `search.*` commands), `file.openFileLocation` | ExplorerCommands | Commands and validation. |
| URL scheme, Services, App Intents, global search hotkey | App | Entry points. |

**Threading.** `NSMetadataQuery` runs on its own `OperationQueue` inside an actor wrapper; `NSMetadataItem` values are copied into Sendable `SearchHit` structs immediately. Crawling, text extraction and `Process` calls never run on the main actor. The results view model applies diffable updates at most 5 times per second.

**Performance targets** (tagged performance tests): first batch ≤ 100 ms for indexed scopes; the main thread never blocks > 50 ms while results stream (§4.9); crawler batches every 200 ms or 500 hits; tag views: first batch ≤ 300 ms and gathering complete ≤ 2 s for 10,000 tagged items, ≤ 1 KB memory per hit, ≤ 8 ms main-thread work per update batch.

#### 6.6.0.1 Summary

| ID | Name | Priority | Feasibility | Owner package |
|---|---|---|---|---|
| SRCH-001 | Search box in the navigation bar | P0 | full | ExplorerChromeUI |
| SRCH-002 | Focus the search box | P0 | full | ExplorerCommands |
| SRCH-003 | Typing behaviour: live results and Enter | P0 | full | ExplorerChromeUI |
| SRCH-004 | Clear button and Esc sequence | P0 | full | ExplorerChromeUI |
| SRCH-005 | Keyboard navigation between box, drop-down and list | P1 | full | ExplorerChromeUI |
| SRCH-006 | When typing into list view | — | — | → VIEW-121 + VIEW-187 |
| SRCH-007 | Per-tab search and history entry | P0 | full | ExplorerModel |
| SRCH-008 | Coloured recognised keywords | P2 | full | ExplorerChromeUI |
| SRCH-009 | Text editing in the search box | P0 | full | ExplorerChromeUI |
| SRCH-010 | Default scope: current folder and subfolders | P0 | full | ExplorerSearch |
| SRCH-011 | Current folder only | P1 | full | ExplorerSearch |
| SRCH-012 | This Mac (This PC) | P0 | full | ExplorerSearch |
| SRCH-013 | Search Again In | P1 | full | ExplorerChromeUI |
| SRCH-014 | Home search | P1 | partial | ExplorerModel |
| SRCH-015 | Library search | P2 | full | ExplorerSearch |
| SRCH-016 | Network locations | P1 | partial | ExplorerSearch |
| SRCH-017 | Search inside archives | P1 | full | ExplorerSearch |
| SRCH-018 | Search in Trash, Recent and Gallery | P2 | partial | ExplorerModel |
| SRCH-019 | Search in system file dialogs | P2 | n/a | App |
| SRCH-020 | Incremental results and progress | P0 | full | ExplorerSearch |
| SRCH-021 | Empty result state | P0 | full | ExplorerBrowserUI |
| SRCH-022 | Non-indexed location notice | P1 | partial | ExplorerBrowserUI |
| SRCH-023 | Result columns and Folder column | P0 | full | ExplorerBrowserUI |
| SRCH-024 | Hit highlighting | P1 | partial | ExplorerBrowserUI |
| SRCH-025 | Relevance order and Search ranking | P1 | full | ExplorerSearch |
| SRCH-026 | Open File Location | P0 | full | ExplorerCommands |
| SRCH-027 | File operations on results | P0 | full | ExplorerCommands |
| SRCH-028 | Refresh and live updating | P1 | full | ExplorerModel |
| SRCH-029 | Status bar count | P1 | full | ExplorerChromeUI |
| SRCH-030 | Close Search | P0 | full | ExplorerModel |
| SRCH-031 | Hidden and system items in results | P0 | full | ExplorerSearch |
| SRCH-032 | Inaccessible folders | P0 | full | ExplorerSearch |
| SRCH-033 | Traversal rules, cancellation, performance | P0 | full | ExplorerSearch |
| SRCH-034 | Plain-term matching | P0 | full | ExplorerCore |
| SRCH-035 | Multiple terms (implicit AND) | P0 | full | ExplorerCore |
| SRCH-036 | Wildcards `*` and `?` | P0 | full | ExplorerCore |
| SRCH-037 | Quoted phrases | P0 | partial | ExplorerCore |
| SRCH-038 | Fuzzy name matching | P2 | partial | ExplorerCore |
| SRCH-039 | Windows 7 search options | P2 | full | ExplorerDialogsUI |
| SRCH-040 | AQS grammar and Boolean operators | P0 | full | ExplorerCore |
| SRCH-041 | Property restrictions | P0 | full | ExplorerCore |
| SRCH-042 | Comparison and range operators | P0 | full | ExplorerCore |
| SRCH-043 | String operators | P2 | full | ExplorerCore |
| SRCH-044 | Empty value `[]` | P2 | full | ExplorerCore |
| SRCH-045 | Negation `NOT` and `-` | P1 | full | ExplorerCore |
| SRCH-046 | Canonical and raw property names | P2 | full | ExplorerCore |
| SRCH-047 | Localised keywords | P1 | full | ExplorerCore |
| SRCH-048 | `store:` keyword | P2 | partial | ExplorerCore |
| SRCH-049 | `name:` / `filename:` | P0 | full | ExplorerSearch |
| SRCH-050 | `ext:` and `type:` | P0 | full | ExplorerSearch |
| SRCH-051 | `kind:` | P0 | partial | ExplorerCore |
| SRCH-052 | `size:` | P0 | full | ExplorerCore |
| SRCH-053 | Date properties | P0 | partial | ExplorerSearch |
| SRCH-054 | Relative date keywords | P0 | full | ExplorerCore |
| SRCH-055 | Absolute dates and ranges | P0 | full | ExplorerCore |
| SRCH-056 | `author:` | P1 | full | ExplorerSearch |
| SRCH-057 | `tags:` / `keywords:` | P1 | full | ExplorerSearch |
| SRCH-058 | `rating:` | P2 | partial | ExplorerSearch |
| SRCH-059 | `content:` | P1 | partial | ExplorerSearch |
| SRCH-060 | Document properties | P2 | partial | ExplorerSearch |
| SRCH-061 | Media properties | P2 | full | ExplorerSearch |
| SRCH-062 | Mail, contact and Boolean properties | P2 | partial | ExplorerSearch |
| SRCH-063 | `folder:` / `path:` | P1 | full | ExplorerSearch |
| SRCH-064 | Filter suggestions while typing | P2 | full | ExplorerChromeUI |
| SRCH-065 | Natural language search | P2 | partial | ExplorerSearch |
| SRCH-066 | File Contents option | P1 | full | ExplorerSearch |
| SRCH-067 | System Files option | P1 | full | ExplorerSearch |
| SRCH-068 | Zipped (Compressed) Folders option | P1 | full | ExplorerSearch |
| SRCH-069 | Change Indexed Locations | P1 | partial | ExplorerCommands |
| SRCH-070 | Don't use the index | P1 | full | ExplorerSearch |
| SRCH-071 | Settings ▸ Search and Restore Defaults | P1 | full | ExplorerDialogsUI |
| SRCH-072 | Content search engine (IFilter equivalent) | P1 | partial | ExplorerSearch |
| SRCH-073 | Search scope bar (Search Tools tab) | P1 | full | ExplorerChromeUI |
| SRCH-074 | Location group | P1 | full | ExplorerChromeUI |
| SRCH-075 | Refine ▸ Date Modified | P1 | full | ExplorerCommands |
| SRCH-076 | Refine ▸ Kind | P1 | full | ExplorerCommands |
| SRCH-077 | Refine ▸ Size | P1 | full | ExplorerCommands |
| SRCH-078 | Refine ▸ Other Properties | P2 | full | ExplorerCommands |
| SRCH-079 | Recent Searches menu | P1 | full | ExplorerCommands |
| SRCH-080 | Advanced Options menu | P1 | full | ExplorerCommands |
| SRCH-081 | Save Search and Open File Location buttons | P1 | full | ExplorerChromeUI |
| SRCH-082 | Search Options menu (Windows 11) | P1 | full | ExplorerCommands |
| SRCH-083 | Command bar while searching | P1 | full | ExplorerChromeUI |
| SRCH-084 | Recent searches drop-down | P1 | full | ExplorerStores |
| SRCH-085 | Remove one history entry | P2 | full | ExplorerChromeUI |
| SRCH-086 | Clear Search History | P1 | full | ExplorerCommands |
| SRCH-087 | Turn off search history | P2 | full | ExplorerStores |
| SRCH-088 | File suggestions while typing | P1 | full | ExplorerSearch |
| SRCH-089 | Save Search | P1 | full | ExplorerStores |
| SRCH-090 | Opening and pinning saved searches | P1 | full | ExplorerModel |
| SRCH-091 | .search-ms import and Finder Smart Folders | P2 | partial | ExplorerStores |
| SRCH-092 | Search URLs and search-ms: | P2 | full | ExplorerCore |
| SRCH-093 | External entry points | P2 | full | App |
| SRCH-094 | Search connectors (OpenSearch) | P2 | partial | ExplorerSearch |
| SRCH-095 | Column header filter drop-down | — | — | → VIEW-060 |
| SRCH-096 | Date column filter | — | — | → VIEW-062 |
| SRCH-097 | Filter indicators and reset | — | — | → VIEW-065 |
| SRCH-098 | Stack by | P2 | n/a | ExplorerCore |
| SRCH-099 | Indexed vs crawled dispatch and merging | P0 | full | ExplorerSearch |
| SRCH-100 | Index status display | P2 | partial | ExplorerSearch |
| SRCH-101 | Classic vs Enhanced indexing | P2 | partial | ExplorerSearch |
| SRCH-102 | Excluded folders / Add to index | P2 | partial | ExplorerCommands |
| SRCH-103 | Advanced indexing options | P2 | partial | ExplorerSearch |
| SRCH-104 | Automatically add relevant locations | P2 | partial | ExplorerSearch |
| SRCH-105 | Background indexing resource behaviour | P2 | partial | ExplorerSearch |
| SRCH-106 | MacExplorer name index | P2 | full | ExplorerSearch |
| SRCH-107 | Refining a search | P1 | full | ExplorerModel |
| SRCH-108 | Results in every layout and pane | P0 | full | ExplorerBrowserUI |
| SRCH-109 | Search in a new tab | P2 | full | ExplorerCommands |
| SRCH-110 | Localisation of search UI | P0 | full | ExplorerCore |
| SEARCH-G001 | "When performing a search" setting | P1 | full | ExplorerCore |
| SEARCH-G002 | Use the Previous Search Scope | P1 | full | ExplorerModel |
| SEARCH-G003 | Initial scope per location kind | P1 | full | ExplorerCore |
| SEARCH-G004 | Find menu items reflecting the scope | P2 | full | ExplorerCommands |
| SEARCH-G005 | Shared scope | P2 | partial | ExplorerSearch |
| SEARCH-G006 | Finder setting, onboarding, managed value | P2 | full | ExplorerStores |
| SEARCH-G007 | Tag view: live tag query | P1 | full | ExplorerSearch |
| SEARCH-G008 | Tag view presentation | P1 | full | ExplorerBrowserUI |
| SEARCH-G009 | Commands and drops in a tag view | P1 | full | ExplorerCommands |
| SEARCH-G010 | Refining a tag view | P1 | full | ExplorerModel |
| SEARCH-G011 | Tag view history, breadcrumb, session | P1 | full | ExplorerModel |
| SEARCH-G012 | Tag view title, icon, accessibility | P1 | full | ExplorerChromeUI |
| SEARCH-G013 | Tag name matching and legacy labels | P1 | full | ExplorerCore |
| SEARCH-G014 | Tag view live updates, rename, delete | P1 | partial | ExplorerModel |
| SEARCH-G015 | Tag view empty state and coverage gaps | P1 | partial | ExplorerBrowserUI |
| SEARCH-G016 | Saving and linking a tag view | P2 | full | ExplorerStores |
| SEARCH-G017 | Tag suggestions in the search box | P2 | full | ExplorerChromeUI |

#### 6.6.1 Search box, focus and keyboard

**SRCH-001 · Search box in the navigation bar** — `P0` · `full` · owner: ExplorerChromeUI(SearchField)
- Behaviour: Every tab shows one single-line search box at the trailing end of the navigation bar (row 2), right of the address bar, separated from it by a draggable splitter. Placeholder = "Search <resolved scope name>" / „<Name> durchsuchen“, computed from the *resolved initial scope* (SEARCH-G003): "Search Documents" / „Dokumente durchsuchen“ in a folder with the default setting, "Search This Mac" / „Diesen Mac durchsuchen“ when the setting resolves to This Mac, "Search Home", "Search Trash" / „Papierkorb durchsuchen“, "Search “Red”" / „„Rot“ durchsuchen“ in a tag view. A clear button (×) appears inside the box while it contains text. The box is available in every location (folders, volume roots, Home, This Mac, libraries, network volumes, Trash, archives, Gallery, tag views, search results). In the Network page and in a host's share list it filters the listed hosts or shares by name only (evaluator, no recursion; placeholder "Search Network" / „Netzwerk durchsuchen“). Width range 140–600 pt, default 240 pt; below 140 pt available width it collapses to a magnifier button that expands the field on click and on ⌘F.
- Mac implementation: `NSSearchField` subclass hosted in the custom navigation bar (not `NSSearchToolbarItem`, because the chrome is custom and the field shares its row with the breadcrumb bar). `sendsSearchStringImmediately = false`, `sendsWholeSearchString = false`, text changes via `controlTextDidChange(_:)`; `recentsAutosaveName = nil`, no `searchMenuTemplate` (own drop-down, SRCH-005, SRCH-084); spelling, grammar and automatic text replacement off in the field editor. Width: `ui.searchField.width` (new windows) and the window's `searchFieldWidth` (session, Appendix B §B.3.2). Placeholder and `accessibilityLabel` are recomputed on navigation, on `search.defaultScope` changes (`UserDefaults.didChangeNotification`) and when the user picks another scope segment. String keys `search.ui.placeholder` ("Search %@" / „%@ durchsuchen“) and `tag.placeholder` ("Search “%@”" / „„%@“ durchsuchen“).
- Notes: Finder shows only "Search"; MacExplorer keeps Windows' "Search <location>". Tooltip text: SEARCH-G004. Depends on SEARCH-G003.

**SRCH-002 · Focus the search box** — `P0` · `full` · owner: ExplorerCommands(SearchCommandHandler)
- Behaviour: `search.find` "Find…" / „Suchen …“ moves keyboard focus into the active tab's search box and selects its whole text, so typing replaces the query; invoking it again while the box has focus re-selects the text. If the box is collapsed (SRCH-001) it expands first. A new search started this way uses the default scope (SEARCH-G001).
- Mac implementation: `search.find` ⌘F with the hidden alternate F3 (Appendix A). Handler calls `ChromeControlling.focusSearchField(selectAll: true)` → `window.makeFirstResponder(searchField)` + `selectText(nil)`. Menu: Edit ▸ Find ▸ Find… (`search.menu`, Appendix A §4).
- Notes: Windows Ctrl+E is **not** mapped: ⌘E stays Eject (Appendix A §7 row 7 supersedes the research proposal). F3 arrives only with *Use F1, F2, etc. keys as standard function keys* or with fn; help shows "fn F3" (Appendix A §1.6).

**SRCH-003 · Typing behaviour: live results and Enter** — `P0` · `full` · owner: ExplorerChromeUI(SearchFieldController)
- Behaviour: With `search.resultsWhileTyping` = true (default; classic Windows and Finder behaviour) the search runs 250 ms after the last keystroke; each new keystroke cancels the pending and the running search. Minimum query length while typing: 1 character in folder scopes, 2 characters when the scope is This Mac or Shared (avoids unbounded result sets). With the setting off (Windows 11 behaviour) typing only updates the suggestion drop-down (SRCH-084, SRCH-088) and the results are produced on ↩. ↩ always runs immediately, bypassing the debounce and the minimum length, and re-runs the current query when nothing changed. An empty box (after deleting all text) ends the search like Close Search (SRCH-030).
- Mac implementation: Debounce with a cancellable `Task` (`try await Task.sleep(for: .milliseconds(250))`) per keystroke, then `SearchSession.run(_:)`; the previous run's task is cancelled (SRCH-033). ↩ is a field-scope key (Appendix A §3.2, scope S). Setting label "Show results as I type" / „Ergebnisse während der Eingabe anzeigen“ (Settings ▸ Search ▸ While typing).
- Notes: Windows 11 default is Enter-to-run; MacExplorer's default deviates (Appendix B marks it "≠ Win 11"). History recording rule: SRCH-084.

**SRCH-004 · Clear button and Esc sequence** — `P0` · `full` · owner: ExplorerChromeUI(SearchFieldController)
- Behaviour: Clicking × clears the text and closes the search (SRCH-030). ⎋ in the box: 1st press closes the suggestion drop-down if it is open; otherwise (and on the 2nd press) clears the text and closes the search, restoring the pre-search location with its selection and scroll position; a further ⎋ in the now empty box moves focus to the item list. ⎋ with an empty box and no active search moves focus to the item list.
- Mac implementation: Cancel button wired to `cancelSearch(_:)` → `search.close`. ⎋ intercepted in `control(_:textView:doCommandBy:)` for `cancelOperation(_:)`; the 2nd-press binding is `search.close` ⎋[S] (Appendix A §3.2).
- Notes: Matches the native Mac search-field behaviour of clearing on ⎋.

**SRCH-005 · Keyboard navigation between box, drop-down and list** — `P1` · `full` · owner: ExplorerChromeUI(SearchSuggestionPanel)
- Behaviour: ↓ in the box opens the drop-down (recent searches when the box is empty, otherwise tag and file suggestions, SEARCH-G017, SRCH-088) and moves into it; ↑/↓ move the highlight; ↑ on the first row returns to the text; ↩ on a history row re-runs that query in the current scope, on a file row opens the file, on a tag row adds the tag filter (SEARCH-G017); ⌦ or ⌫ on a highlighted history row removes it (SRCH-085); ⎋ closes the drop-down (SRCH-004); ⇥ moves focus from the box to the item list, ⇧⇥ back.
- Mac implementation: Borderless child `NSPanel` with an `NSTableView`, width = search field width, minimum 320 pt; the field forwards `moveDown:`, `moveUp:`, `insertNewline:`, `deleteBackward:`, `deleteForward:` from `control(_:textView:doCommandBy:)` while the panel is visible. `searchField.nextKeyView` = the active item view. Accessibility: the panel is an `AXList` labelled "Suggestions" / „Vorschläge“, rows have `.row` role, VoiceOver reads the highlighted row (A11Y-G023). Keys per Appendix A §3.2 (scope S).
- Notes: Same model as Safari's address-field suggestions.

**SRCH-006 · When typing into list view** → specified in Views and layouts: VIEW-121 (setting `view.typingInList`) and VIEW-187 (type-ahead); a search started by forwarded keystrokes follows SRCH-003 and SEARCH-G001.

**SRCH-007 · Per-tab search and history entry** — `P0` · `full` · owner: ExplorerModel(SearchSession)
- Behaviour: Each tab owns its query, scope, options, results, selection and scroll position; switching tabs preserves them. Committing a search (↩, or results visible for ≥ 2 s while typing live) pushes one history entry `Location.search(SearchRequest)`; later edits of the same query replace that entry instead of pushing new ones; keystrokes never create entries. Back returns to the searched location with its selection; Forward returns to the results (shown from the snapshot at once and re-run in the background). The address bar shows the searched location's breadcrumbs followed by a final virtual crumb with a magnifier icon "Search Results in <Name>" / „Suchergebnisse in <Name>“; clicking an earlier crumb leaves the search. Tab and window title: "<query> – Search Results in <Name>" / „<query> – Suchergebnisse in <Name>“ (en dash).
- Mac implementation: `NavigationHistory` (Core) stores `Location.search`; `SearchSession` keeps result snapshots for the last 5 search entries per tab (item IDs + scroll anchor) for instant Back/Forward. Session state: `TabState.search` and history entries with their search spec (Appendix B §B.3.3). `go.back` ⌘[ / `go.forward` ⌘] (Appendix A). String keys `search.ui.results.title`, `search.ui.tab.title`.
- Notes: Background-tab behaviour of running queries follows TABS-G12 (Spotlight `disableUpdates()` for warm tabs, `stop()` for cold tabs; crawler continues at `.utility`). Search entries are not added to Recent folders (SEARCH-G011).

**SRCH-008 · Coloured recognised keywords** — `P2` · `full` · owner: ExplorerChromeUI(SearchFieldEditor)
- Behaviour: While `search.colorFilters` = true (default), recognised property keywords (`kind:`, `datemodified:`, `größe:` …) and Boolean operators (`AND`, `OR`, `NOT`, `UND`, `ODER`, `NICHT` in German) are drawn in the link colour; unknown `word:` prefixes (which are searched as text, SRCH-041) are drawn in the secondary label colour. Text stays plain and copyable (no tokens).
- Mac implementation: Custom field editor from `NSWindowDelegate.windowWillReturnFieldEditor(_:to:)`; its `NSTextStorage` delegate re-lexes the text with `AQSLexer` on every edit and sets `.foregroundColor` = `.linkColor` / `.secondaryLabelColor` on the token ranges. Setting label "Color recognized filters (kind:, date:)" / „Erkannte Filter farbig markieren (kind:, date:)“.
- Notes: A token UI ("Show filters as tokens") is not in 1.0 (Appendix B §B.6).

**SRCH-009 · Text editing in the search box** — `P0` · `full` · owner: ExplorerChromeUI(SearchField)
- Behaviour: Standard Mac text editing and context menu (Undo, Cut, Copy, Paste, Select All …); ⌥⌫ deletes the previous word. Pasted text containing line breaks or tabs is flattened to one line (each run of `\n`, `\r`, `\t` becomes one space). No length limit. While the box is first responder, ⌘X/⌘C/⌘V/⌘Z/⌘A act on the text only and never on files.
- Mac implementation: Default field editor; paste filtering in `textView(_:shouldChangeTextIn:replacementString:)`. Clipboard commands are nil-targeted standard selectors (Appendix A §1.3 rule 10), so the field editor receives them before any file view.
- Notes: Covered by the Appendix A text-field rules (§3.2).

#### 6.6.2 Scope and locations

**SRCH-010 · Default scope: current folder and subfolders** — `P0` · `full` · owner: ExplorerSearch(SearchPlanner)
- Behaviour: A search started in a folder (with `search.defaultScope` = `currentFolder`, the default) covers that folder and all its subfolders recursively; matching folders are returned alongside files. Packages (`.app`, `.bundle`, `.rtfd`, `.photoslibrary`, `.pages` …) are single items and are not descended into unless *System Files* is on (SRCH-067). The scope bar preselects the "“<Folder>”" segment.
- Mac implementation: `SearchScope.folder(url, recursive: true)`. Spotlight: `NSMetadataQuery.searchScopes = [folderURL]` (recursive by nature); folders match through `kMDItemContentTypeTree == "public.folder"`. Crawler: recursive walk (SRCH-033). Command `search.scopeAllSubfolders` "All Subfolders" / „Alle Unterordner“ (radio group `search.scope*`), `search.findInCurrentFolder` "Find in “%@”" / „In „%@“ suchen“ (no default shortcut, Appendix A §7 row 41).
- Notes: Finder treats packages as files; so does MacExplorer. Scope choice is resolved by SEARCH-G001/G003.

**SRCH-011 · Current folder only** — `P1` · `full` · owner: ExplorerSearch(SearchPlanner)
- Behaviour: Restricts the search to the direct children of the folder (Windows 10 ribbon *Current folder*). Changing to this scope re-runs the query immediately. Scope-bar segment "“<Folder>” only" / „Nur „<Ordner>““.
- Mac implementation: `SearchScope.folder(url, recursive: false)`: shallow listing through `DirectoryEnumerating` plus `AQSEvaluator`. When the query needs data that only Spotlight has (`content:` in an indexed folder, `author:` on formats without a crawler extractor), the Spotlight query is scoped to the folder and hits are kept only when `url.deletingLastPathComponent().standardizedFileURL == folder`. Command `search.scopeCurrentFolder` "Current Folder" / „Aktueller Ordner“.
- Notes: Windows 11 has no such toggle in most builds; MacExplorer keeps the Windows 10 choice.

**SRCH-012 · This Mac (This PC)** — `P0` · `full` · owner: ExplorerSearch(SearchPlanner)
- Behaviour: Searches all local volumes and the home folder. Spotlight-indexed volumes are answered by Spotlight; volumes with indexing disabled are crawled in the background while `search.thisMacIncludesNonIndexedDrives` = true (default; pre-2026 Windows behaviour; off = 2026 indexer-only behaviour). With `search.thisMacPersonalFoldersOnly` = true the scope is Home + external volumes (SRCH-101). Network volumes are **not** part of This Mac (they belong to Shared, SEARCH-G005). Results from the firmlinked boot-volume views (`/` and `/System/Volumes/Data`) appear once. Placeholder "Search This Mac" / „Diesen Mac durchsuchen“.
- Mac implementation: `SearchScope.thisMac` → `NSMetadataQueryLocalComputerScope` for indexed volumes; per-volume index status from `IndexStatusService` (SRCH-022); de-duplication by `(volumeIdentifierKey, fileResourceIdentifierKey)`. Commands `search.findInThisMac` "Find in This Mac" / „Auf diesem Mac suchen“ ⌥⌘F and `search.scopeThisMac` "This Mac" / „Dieser Mac“ (Edit ▸ Find ▸ Search In).
- Notes: If the box already holds a query, ⌥⌘F re-scopes and re-runs it (SEARCH-G004). Setting labels: Appendix B §B.2.3.

**SRCH-013 · Search Again In** — `P1` · `full` · owner: ExplorerChromeUI(SearchScopeBar)
- Behaviour: `search.searchAgainIn` "Search Again In" / „Erneut suchen in“ re-runs the current query in another scope. Items in this order: This Mac · Home · iCloud Drive (when present) · each mounted volume by name · Libraries (only while libraries are shown, `nav.showLibraries`) · --- · File Contents (re-run with *File Contents* on, SRCH-066) · Internet · --- · Custom… Choosing an item changes the scope of the current search (a new history entry). *Custom…* opens a folder picker allowing several folders (multi-root search). *Internet* opens the default browser with `search.webSearchURL` (default `https://www.google.com/search?q=%@`), where only the percent-encoded query text is inserted, never a local path. The same choices appear as buttons in the empty-results state (SRCH-021).
- Mac implementation: Pop-up in the scope bar and Edit ▸ Find submenu (dynamic list). *Custom…*: `NSOpenPanel` with `canChooseDirectories = true`, `canChooseFiles = false`, `allowsMultipleSelection = true` → `SearchScope.roots(urls)` (command `search.scopeCustom` "Custom…" / „Benutzerdefiniert …“). *Internet*: `NSWorkspace.shared.open(url)`. Only This Mac and the current folder count as a remembered scope choice (SEARCH-G002).
- Notes: Windows 11 has no "Search again in"; the Windows 7/10 concept is kept because it is most useful when nothing was found. Appendix A §4 lists fewer children (open issue 3).

**SRCH-014 · Home search** — `P1` · `partial` · owner: ExplorerModel(SearchLocationProvider)
- Behaviour: Searching from Home uses the index only (no crawl): everything Spotlight indexes on local volumes, including iCloud Drive items (also not-downloaded ones), plus MacExplorer's pinned, favourite and recent items. Results show the Location column (`location`) and are grouped like Home (Favorites, Recent, then everything else by relevance). Placeholder "Search Home" / „Start durchsuchen“. Fixed scope (SEARCH-G003); scope bar: This Mac · "Home".
- Mac implementation: `SearchScope.home` → Spotlight `NSMetadataQueryIndexedLocalComputerScope`; Recent items ranked by `kMDItemLastUsedDate` merged with `RecentItemsStore` / `FavoritesStore` entries matched by the evaluator. Depends on PANE-052 (Home search scope wiring).
- Notes: Partial: Microsoft 365 / OneDrive-online-only files are not available unless a File Provider domain exposes them to Spotlight.

**SRCH-015 · Library search** — `P2` · `full` · owner: ExplorerSearch(SearchPlanner)
- Behaviour: Searching a library runs the query across all folders included in the library (local and network) and merges the results; placeholder "Search <Library>". "Current folder" in the scope bar means all library roots.
- Mac implementation: `SearchScope.roots(library.folders)`; Spotlight `searchScopes` accepts several URLs; each non-indexed root gets its own crawler sub-plan (SRCH-099).
- Notes: Depends on the Libraries feature (DEV-107); libraries are hidden by default.

**SRCH-016 · Network locations** — `P1` · `partial` · owner: ExplorerSearch(SearchPlanner)
- Behaviour: Inside a mounted network volume the search uses server-side Spotlight when the server offers it (macOS File Sharing, Samba with Spotlight backend) and otherwise crawls the share, matching names (and contents only with *File Contents* on or `content:`). The non-indexed notice (SRCH-022) is shown for crawled shares; the status reads "Searching network location…" / „Netzwerkort wird durchsucht …“; the search can be cancelled at any time.
- Mac implementation: Detection per volume with `mdutil -s <mount point>` (cached by `IndexStatusService`); server search → Spotlight with the volume URL as scope. Crawler with parallelism 2, prefetching resource keys so that each directory costs one round trip (`getattrlistbulk` works over SMB). NFS, WebDAV, FTP, SFTP: crawler only.
- Notes: Fast only when the server supports Spotlight server search.

**SRCH-017 · Search inside archives** — `P1` · `full` · owner: ExplorerSearch(ArchiveSearchProvider)
- Behaviour: With *Zipped (Compressed) Folders* on (SRCH-068, default off) searches also match entries inside archives (zip, tar, tar.gz/bz2/xz, 7z, rar, cab, iso) by entry name, extension, size and date. Results are virtual archive-entry items; the Folder column shows `archive.zip/sub` (path inside the archive); opening one opens the archive's folder view with the entry selected; Copy and Extract work as in archive browsing. Searching while *inside* an opened archive always searches that archive (fixed scope, SEARCH-G003). Encrypted archives (encrypted entry names) are skipped and counted; archives above the safety limits are skipped and counted: more than 100,000 entries, or a declared uncompressed/compressed ratio above 1,000 (the DEV-090 zip-bomb threshold). The footnote of SRCH-032 reports skipped archives ("Some archives couldn't be searched." / „Einige Archive konnten nicht durchsucht werden.“).
- Mac implementation: `ArchiveSearchProvider` over the Core protocol `ArchiveListing` (production: ExplorerFileSystem `ArchiveReader`, bsdtar based). Entry records go through `AQSEvaluator`. Spotlight scopes run a follow-up pass that lists archives found with `kMDItemContentTypeTree == "public.archive"` inside the scope. Content search inside archives is P2.
- Notes: Spotlight never looks inside archives (like the Windows index). Depends on archive browsing (DEV-078).

**SRCH-018 · Search in Trash, Recent and Gallery** — `P2` · `partial` · owner: ExplorerModel(SearchLocationProvider)
- Behaviour: In the Trash the search matches trashed items by their original names (Trash items never appear in other scopes); in Home ▸ Recent it filters the recent list; in Gallery it filters the photos and videos of the collection folders. Placeholders "Search Trash" / „Papierkorb durchsuchen“, "Search Recent" / „Zuletzt benutzt durchsuchen“, "Search Gallery" / „Katalog durchsuchen“. Fixed scopes (SEARCH-G003).
- Mac implementation: Trash: crawl `~/.Trash` and `<volume>/.Trashes/<uid>` through the trash inventory (names from the trash ledger / put-back records); needs Full Disk Access, otherwise the inline Full Disk Access hint of SRCH-032 is shown. Recent: Spotlight `kMDItemLastUsedDate >= $time.today(-30)` merged with `RecentItemsStore`. Gallery: `public.image` and `public.movie` items under the gallery roots.
- Notes: Partial because the Trash needs Full Disk Access.

**SRCH-019 · Search in system file dialogs** — `P2` · `n/a` · owner: App(ServicesProvider)
- Behaviour: Not applicable: Open/Save panels of other apps are Apple's (`NSOpenPanel`/`NSSavePanel`) and cannot be extended by a third-party app; they keep Finder's search.
- Mac implementation: Closest alternatives: the Services item "Search in MacExplorer", the App Intent "Search Files in MacExplorer" and `macexplorer://search` URLs (SRCH-092, SRCH-093).
- Notes: Listed in docs/FEATURES.md and the user guide (plan §1.2).

**SEARCH-G001 · "When performing a search" setting (default search scope)** — `P1` · `full` · owner: ExplorerCore(SearchScopeResolver)
- Behaviour: Settings ▸ Search ▸ Search scope: pop-up "When performing a search:" / „Bei Suchvorgängen:“ with, in Finder's order, "Search This Mac" / „Diesen Mac durchsuchen“, "Search the Current Folder" / „Aktuellen Ordner durchsuchen“, "Use the Previous Search Scope" / „Letzten Suchbereich verwenden“. Default **Search the Current Folder** (= current folder **and** subfolders, Windows behaviour); footnote "“Search the Current Folder” includes all subfolders, like Windows File Explorer." / „„Aktuellen Ordner durchsuchen“ schließt alle Unterordner ein – wie im Windows-Explorer.“ The resolver decides the scope of every *new* search: typing into an empty box, ⌘F/F3 followed by typing, forwarded list keystrokes (SRCH-006), `macexplorer://search` URLs without `scope`, Services and App Intents without a folder. It is **not** used for refinements (SRCH-107), re-runs (⌘R), searches restored from Back/Forward, session restore or Reopen Closed Tab, saved searches (they carry their scope) and explicit scope choices (scope bar, Search Again In, SEARCH-G004 items). Changing the setting affects the next new search; a running search keeps its scope. Search ▸ Restore Defaults sets it back to Search the Current Folder.
- Mac implementation: Key `search.defaultScope` Enum(currentFolder, thisMac, previous), default `currentFolder` (Appendix B §B.2.3). Pure function `SearchScopeResolver.initialScope(location:setting:previous:) -> SearchScope`; locations with a `.fixed` rule bypass the setting (SEARCH-G003). SwiftUI settings bind to the key; AppKit window controllers observe `UserDefaults.didChangeNotification` so placeholders update at once (SRCH-001).
- Notes: Windows has no such setting (always the current folder); Finder has it with default This Mac. MacExplorer keeps the Windows default and offers Finder's choices (SEARCH-G006).

**SEARCH-G002 · "Use the Previous Search Scope" semantics** — `P1` · `full` · owner: ExplorerModel(SearchScopeMemory)
- Behaviour: One remembered scope *kind* for the whole app (all windows and tabs, survives relaunch): `thisMac`, `currentFolder` (recursive), `currentFolderOnly` or `shared`. Written only by explicit user choices: a scope-bar segment click, Search Again In ▸ This Mac or the current folder, Edit ▸ Find ▸ Search In items, `search.findInThisMac` / `search.findInCurrentFolder`. Not written by scopes forced by the location (Trash, Home, archives, tag views …), by Search Again In ▸ Custom…, a specific volume, File Contents or Internet, by restored scopes (history, session, saved searches, URLs) or by refinements. With the setting *previous*, the kind is applied to the new location (`currentFolder` = the folder where the new search starts). Fallbacks: nothing stored → `currentFolder`; stored `shared` while no server volume is mounted → `currentFolder`; stored `currentFolderOnly` stays non-recursive. Help text: "Starts each new search with the scope you last chose in the scope bar." / „Startet jede neue Suche mit dem Suchbereich, den du zuletzt in der Suchleiste ausgewählt hast.“
- Mac implementation: `SearchScopeMemory` (`@MainActor`, persisted in `settings.v1` UI state under `ui.search.previousScope`, a key missing from Appendix B §B.3.1, open issue 5).
- Notes: Mirrors Finder's `FXLastSearchScope` (a scope code, not a path).

**SEARCH-G003 · Effective initial scope per location kind** — `P1` · `full` · owner: ExplorerCore(SearchScopeRule)
- Behaviour: Each location has a rule `.followsSetting` or `.fixed(scope)`; the setting (SEARCH-G001) applies only to `.followsSetting`:

  | Location kind | Rule | Initial scope | Placeholder (en / de) | Scope bar segments |
  |---|---|---|---|---|
  | Folder on a local or external volume (incl. volume roots, iCloud Drive folders) | follows setting | folder + subfolders / This Mac / previous | "Search Documents" / „Dokumente durchsuchen“; with This Mac "Search This Mac" / „Diesen Mac durchsuchen“ | This Mac · "“Documents”" · "“Documents” only" · [Shared] |
  | Folder on a network volume | follows setting | as above; This Mac does **not** include the viewed share | as above | as above |
  | Library | follows setting | "current folder" = all library roots | "Search Documents" (library name) | This Mac · "“Documents”" |
  | This Mac page | fixed | This Mac | "Search This Mac" | none |
  | Home | fixed | Home index search (SRCH-014) | "Search Home" / „Start durchsuchen“ | This Mac · "Home" |
  | Recent list, Gallery | fixed | the list itself (SRCH-018) | "Search Recent" / "Search Gallery" | This Mac · list |
  | Trash | fixed | Trash only | "Search Trash" / „Papierkorb durchsuchen“ | This Mac · "Trash" |
  | Inside an archive | fixed | the archive (SRCH-017) | "Search archive.zip" | This Mac · "“archive.zip”" |
  | Tag view | fixed | the tag (SEARCH-G010) | "Search “Red”" / „„Rot“ durchsuchen“ | This Mac · "● “Red”" |
  | Search results, saved search, Finder Smart Folder | fixed | keeps its own scope | unchanged | unchanged |
  | Virtual device file systems (MTP, FTP) | follows setting; This Mac cannot include them | as setting | as folder | This Mac · folder |

  Placeholder and `accessibilityLabel` always reflect the *resolved* scope.
- Mac implementation: `Location.searchScopeRule` (Core), table-driven.
- Notes: The setting does not apply to special locations because a This Mac search there would be surprising and Trash items are never part of This Mac results.

**SEARCH-G004 · Find menu items that reflect the default scope** — `P2` · `full` · owner: ExplorerCommands(SearchCommandHandler)
- Behaviour: Edit ▸ Find (`search.menu`) starts with `search.find` "Find…" ⌘F (default scope), `search.findInThisMac` "Find in This Mac" ⌥⌘F (always This Mac) and `search.findInCurrentFolder` "Find in “Documents”" / „In „Dokumente“ suchen“ (always the current folder + subfolders; no default shortcut). The third title is rebuilt from the active tab's location whenever the menu opens and when tabs switch; it is disabled when the location's rule is fixed and not a folder (This Mac page, Home, Recent). With a query in the box, ⌥⌘F and Find in “…” re-scope and re-run it (like the Windows ribbon Location buttons); with an empty box they focus it with that scope preselected. Both count as a scope choice for SEARCH-G002. Search field tooltip: "Search the current folder and its subfolders (⌘F)" / „Aktuellen Ordner und Unterordner durchsuchen (⌘F)“ or "Search This Mac (⌘F)" / „Diesen Mac durchsuchen (⌘F)“ depending on the resolved scope.
- Mac implementation: Titles in `menuNeedsUpdate(_:)`; menu order per Appendix A §4 (Edit ▸ Find).
- Notes: The proposed ⌃⌥⌘F is not assigned (VoiceOver namespace, Appendix A §7 row 41).

**SEARCH-G005 · "Shared" scope (connected server volumes)** — `P2` · `partial` · owner: ExplorerSearch(SearchPlanner)
- Behaviour: A scope-bar segment "Shared" / „Geteilt“ (tooltip "Search in connected server volumes" / „Verbundene Servervolumes durchsuchen“) appears only while at least one non-local volume is mounted, as the last segment (This Mac · "“Folder”" · "“Folder” only" · Shared). It searches every mounted network volume: servers with Spotlight server search through Spotlight, the others by crawling (SRCH-016 rules) with the non-indexed notice (SRCH-022).
- Mac implementation: `FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeIsLocalKey], options: [.skipHiddenVolumes])` with `volumeIsLocal == false`, refreshed on `NSWorkspace.didMountNotification` / `didUnmountNotification`. Spotlight `searchScopes = [NSMetadataQueryIndexedNetworkScope]`. Command `search.scopeShared` (radio group `search.scope*`). Remembered as `shared` (SEARCH-G002).
- Notes: Windows has no scope button; network searches happen inside a mapped drive. Partial: fast only with server-side Spotlight.

**SEARCH-G006 · Finder's preference, onboarding choice and managed configuration** — `P2` · `full` · owner: ExplorerStores(FinderPreferencesReader)
- Behaviour: MacExplorer never applies Finder's scope automatically and never writes Finder's domain. It offers (1) the onboarding page "Searching" / „Suchen“ with two radio choices "Like Windows File Explorer: search the current folder and its subfolders" / „Wie im Windows-Explorer: den aktuellen Ordner und seine Unterordner durchsuchen“ (preselected) and "Like Finder: search This Mac" / „Wie im Finder: diesen Mac durchsuchen“, plus the line "Your current Finder setting: <value>" / „Deine aktuelle Finder-Einstellung: <Wert>“; the page is skippable; (2) the button "Use Finder’s Setting" / „Finder-Einstellung übernehmen“ next to the pop-up in Settings ▸ Search, disabled while both values match. A value forced by a configuration profile disables the pop-up and the button and shows "This setting is managed by your organization." / „Diese Einstellung wird von deiner Organisation verwaltet.“
- Mac implementation: `CFPreferencesCopyAppValue("FXDefaultSearchScope" as CFString, "com.apple.finder" as CFString)`; mapping `nil`/`SCev` → `thisMac`, `SCcf` → `currentFolder`, `SCsp` → `previous`; unknown codes → no offer. Managed: `UserDefaults.standard.objectIsForced(forKey: "search.defaultScope")` (Appendix B §B.5.5). Onboarding step recorded in `ui.onboarding.completedSteps`.
- Notes: Windows has nothing comparable.

#### 6.6.3 Execution, progress and results

**SRCH-099 · Indexed vs crawled dispatch and result merging** — `P0` · `full` · owner: ExplorerSearch(SearchPlanner)
- Behaviour: For every root of the scope the planner picks one backend: Spotlight for roots on Spotlight-enabled volumes outside known non-indexed subtrees (`~/Library`, `*.noindex` folders, volumes with `.metadata_never_index`, folders whose probe fails, SRCH-022); the crawler for everything else; the archive provider additionally when *Zipped (Compressed) Folders* is on; the crawler only when `search.bypassIndex` is on (SRCH-070). Indexed sub-plans match names, properties and contents; crawled sub-plans match names and properties, and contents only with *File Contents* on or a `content:` term. Results of all sub-plans are merged into one list, de-duplicated by `(volumeIdentifier, fileResourceIdentifier)`; every hit records its source (Spotlight, crawler, archive, name index) and what matched (name, property, contents) for the details pane line "Matched in: Name" / „Übereinstimmung in: Name“ (values Name, Tags, Contents, Property / Name, Tags, Inhalt, Eigenschaft). The status bar shows "Searched with Spotlight" / „Mit Spotlight durchsucht“, "Searched by scanning folders" / „Ordner direkt durchsucht“ or both. A folder sub-plan falls back from Spotlight to the crawler when the query fails or returns only items from outside the folder (Spotlight ignores the scope of folders the app may not read). When Spotlight has reported nothing after 300 ms, the crawler starts beside it (not on network and slow volumes): a query of names and file-system attributes (`*.pdf`, `size:>1mb`) finishes as soon as one of the two is complete, a plain term lists its name matches at once and waits for the content matches of Spotlight (at most 10 s without a report).
- Mac implementation: `SearchPlanner.plan(_ request: SearchRequest, volumes:) -> [SearchSubPlan]` (pure, unit-tested with fake volume tables); `protocol SearchBackend: Sendable { func run(_ plan: SearchSubPlan) -> AsyncThrowingStream<[SearchHit], Error> }`; `SearchEngine` merges the streams with a `TaskGroup`. A property restriction without Spotlight attribute runs Spotlight for the remaining terms and filters the candidates with `AQSEvaluator` (Appendix C §C.5.2).
- Notes: A "thorough search" mode (crawler after Spotlight in indexed scopes, to catch hidden, excluded or not yet imported files) has no Appendix B key; it is not offered in 1.0 until the catalog adds one (open issue 5).

**SRCH-020 · Incremental results and progress** — `P0` · `full` · owner: ExplorerSearch(SearchEngine)
- Behaviour: Results stream into the view as they are found; the view stays scrollable and interactive. While searching, the address bar shows an indeterminate progress bar behind the breadcrumbs, the status bar shows "Searching…" / „Suche läuft …“ with the running count, and the Refresh button turns into Stop. Stop (`view.stop`, ⌘. or ⎋ while the item list has focus) ends the search and keeps the results found so far; Close Search (SRCH-030) leaves it. Nothing (not even the empty state) is shown in the list before the first batch or the end of the search.
- Mac implementation: Spotlight: observe `.NSMetadataQueryDidStartGathering`, `.NSMetadataQueryGatheringProgress`, `.NSMetadataQueryDidFinishGathering`, `.NSMetadataQueryDidUpdate`; `notificationBatchingInterval = 0.2`; `disableUpdates()`/`enableUpdates()` around reads; `query.operationQueue` = dedicated queue. Crawler: batches every 200 ms or 500 hits. The view model applies batches at ≤ 5 Hz. Refresh/Stop per Appendix A (`view.refresh` ⌘R, `view.stop` ⌘.[L] · ⎋[L]).
- Notes: Status-bar activity item follows `view.statusBar.backgroundActivity`. VoiceOver announcements: A11Y-G023.

**SRCH-021 · Empty result state** — `P0` · `full` · owner: ExplorerBrowserUI(SearchEmptyStateView)
- Behaviour: When a search *finishes* with zero results, the list shows centred secondary text "No items match your search." / „Es wurden keine Suchergebnisse gefunden.“ with the SF Symbol `magnifyingglass` and buttons "Search Again in This Mac" / „Erneut auf diesem Mac suchen“ (hidden when the scope is already This Mac), "Search File Contents" / „Dateiinhalte durchsuchen“ (hidden when contents were already searched), "Include System Files" / „Systemdateien einbeziehen“ (hidden when on), "Search the Web" / „Im Web suchen“ (Search Again In ▸ Internet). With active column filters a "Clear Filters" button is added (VIEW-201). Nothing is shown while the search is still running.
- Mac implementation: Overlay view on the results view; string key `search.ui.empty` shared with VIEW-201 (one string for search and filters).
- Notes: The German text follows the Windows German string (verify, open issue 8). Tag views use their own texts (SEARCH-G015).

**SRCH-022 · Non-indexed location notice** — `P1` · `partial` · owner: ExplorerBrowserUI(SearchInfoBar)
- Behaviour: When at least one root is crawled because Spotlight does not index it, an inline banner above the results reads "Searches might be slow in locations Spotlight doesn't index: <path>." / „Suchvorgänge an Orten, die Spotlight nicht indiziert, können langsam sein: <Pfad>.“ with the actions "Spotlight Settings…" / „Spotlight-Einstellungen …“ (opens System Settings ▸ Spotlight), "Turn On Indexing for This Volume…" / „Indizierung für dieses Volume einschalten …“ (only for a local volume with indexing disabled; asks for administrator authentication) and "Don't Show Again" / „Nicht mehr anzeigen“ (sets `search.nonIndexedNotice` = false). No modal alert. Not shown when `search.bypassIndex` is on (the user chose crawling).
- Mac implementation: `IndexStatusService` (ExplorerSearch) runs `/usr/bin/mdutil -s <path>` once per volume (cached, invalidated on mount/unmount) and parses "Indexing enabled." / "Indexing disabled." / server-search lines; folder level: a one-shot `NSMetadataQuery` for `kMDItemPath == "<folder>"` — not found → not indexed; `~/Library`, `*.noindex` and volumes containing `.metadata_never_index` count as not indexed. Spotlight settings URL `x-apple.systempreferences:com.apple.Spotlight-Settings.extension`. *Turn On Indexing* runs `mdutil -i on <volume>` through ExplorerOperations' `PrivilegedExecutor` after the user confirms (plan §4.10). Banner style: Mac inline banner, SF Symbol `exclamationmark.magnifyingglass`.
- Notes: Partial: a single folder cannot be added to the Spotlight index programmatically (only exclusions can be removed in System Settings).

**SRCH-023 · Result columns and the Folder column** — `P0` · `full` · owner: ExplorerBrowserUI(SearchResultsView)
- Behaviour: Search results use the view template `searchResults`: Details layout, columns Name 250 · Date modified 130 · Type 140 · Size 90 · Folder 220 (Appendix C §C.2.2); the header menu adds Path, Folder path and Search ranking. Folder shows the parent name plus the abbreviated grandparent path: "Invoices (~/Documents)", "Downloads (~)"; its tooltip is the full POSIX path. Home and Recent results use Location instead of Folder. Changes to layout, columns, sort and grouping are stored per template (shared by all searches) and never change the searched folder's own view.
- Mac implementation: Property keys `folder`, `path`, `folderPath`, `location`, `searchRank` (Appendix C §C.1.3, §C.1.20); template `searchResults` in `ViewSettingsStore` (Appendix B §B.4.2). German titles „Ordner“, „Pfad“, „Ordnerpfad“, „Speicherort“, „Suchrang“.
- Notes: Archive-entry hits show the path inside the archive in Folder (SRCH-017).

**SRCH-024 · Hit highlighting** — `P1` · `partial` · owner: ExplorerBrowserUI(HitHighlighter)
- Behaviour: With `search.highlightMatches` = true (default) the matched ranges of name terms are highlighted in the Name cell in every layout (bold + find-highlight background). Content layout shows one snippet line around the first content hit with the term highlighted; snippets are extracted only for visible rows. Ranges are computed on the displayed name after NFC normalisation (a name stored as `AC:DC.txt` displays and highlights as "AC/DC", NAV-G006).
- Mac implementation: Attributed strings with `NSColor.findHighlightColor`; ranges come from the same matcher that produced the hit; snippets from `TextExtractor` (SRCH-072) on visible rows only, cancelled when rows scroll out.
- Notes: Partial: Spotlight returns no snippets, so snippets exist only for formats `TextExtractor` supports. Windows highlights only in Content view; highlighting everywhere is a Mac improvement.

**SRCH-025 · Relevance order and Search ranking** — `P1` · `full` · owner: ExplorerSearch(RelevanceScorer)
- Behaviour: Results are ordered by relevance, then Date modified descending, until the user clicks a column header; in relevance order no header shows a sort indicator. Score 0–1000: exact full-name match 1000 > name prefix > word prefix in the name > substring in the name > property match > content match; a bonus when the terms occur in the typed order; ties broken by Date modified. The optional column "Search ranking" / „Suchrang“ shows the score.
- Mac implementation: `RelevanceScorer` (pure); for content queries it blends in `NSMetadataQueryResultContentRelevanceAttribute`. Property `searchRank` (Appendix C §C.1.20). New live hits are inserted at their relevance position (SRCH-028).
- Notes: Mirrors Windows `System.Search.Rank`.

**SRCH-026 · Open File Location** — `P0` · `full` · owner: ExplorerCommands(FileCommandHandler)
- Behaviour: `file.openFileLocation` on results behaves as NAV-125 specifies: it navigates with a push to the parent folder and selects and reveals the item; titles "Open File Location" / „Dateipfad öffnen“ (files), "Open Folder Location" / „Ordnerpfad öffnen“ (folders), "Show Original" / „Original zeigen“ (aliases and symlinks); selected results in one folder are all selected there, and results in several folders open one tab per folder (the first folder in the current tab, the others in new tabs, each with its items selected). Search-specific rules: (1) Enabled while at least one result is selected; with a selection of files and folders the title is "Open File Location". (2) The push goes onto the search tab's history, so Back returns to the results from their snapshot with selection and scroll position (SRCH-007). (3) ⌘-click or middle-click on the menu item also opens the first folder in a new tab, so the results stay open in the current tab; whether the new tab takes focus follows `general.tabs.openInBackground` (TAB-003). (4) An archive-entry hit (SRCH-017) opens the archive's folder view at the entry's inner folder with the entry selected. (5) Placement: the first item after the Open group in a result's context menu (Appendix A §5.24), the scope-bar button (SRCH-081) and tag views (SEARCH-G009).
- Mac implementation: One handler shared with NAV-125 (`TabModel.navigate(to: .folder(parent), options: .init(selecting: itemIDs))` per parent folder). ⌥⌘R (Windows preset; Finder preset ⌘R, Appendix A §7 row 8). Never uses `NSWorkspace.activateFileViewerSelecting` (that would open Finder).
- Notes: NAV-125 supersedes the earlier single-selection restriction. Alias results and the number of tabs are open issue 15.

**SRCH-027 · File operations on results** — `P0` · `full` · owner: ExplorerCommands(SearchCommandHandler)
- Behaviour: Result rows are ordinary items: Open, Open With, Cut/Copy, Move to Trash, Rename (F2), drag to folders and other apps, Properties, Quick Look, Share, Compress, Copy as Path, Tags all work. Location-level commands are disabled because the results view is not a folder: Paste (`edit.paste`), Paste Alias, Paste as New File, New ▸ (`file.newMenu`, `file.newFolder`), New Folder with Selection, location-level Copy Address, Open in Terminal (the same commands still work on selected folder items where they apply). Drops on the empty background are rejected; drops onto a folder result are accepted like any folder. Renamed, moved and trashed items update or disappear in place.
- Mac implementation: `SearchLocationProvider.isWritable = false`; command validation disables the location-level commands for `.search`; `NSDraggingDestination` returns `[]` for the background. Context menus per Appendix A §5.24; the command bar's New is disabled (Appendix A §6.1).
- Notes: Tag views add a background drop that applies the tag (SEARCH-G009).

**SRCH-028 · Refresh and live updating** — `P1` · `full` · owner: ExplorerModel(SearchSession)
- Behaviour: `view.refresh` (⌘R, F5) re-runs the search. With `search.liveResults` = true (default) results stay current: new matches appear (fade in), removed or no-longer-matching items disappear, renamed items update in place; the selection is preserved; new items are appended at their relevance position unless the user sorted by a column (then at their sorted position). With the setting off, results are a snapshot (Windows): only changes made through MacExplorer update rows.
- Mac implementation: Spotlight queries keep updating (`NSMetadataQueryDidUpdate` with added/removed/changed keys); crawled roots are watched with an `FSEventStream` (`kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes`) and changed paths are re-evaluated. Background tabs: TABS-G12.
- Notes: ≠ Win default (Appendix B marks it); tag views are always live (SEARCH-G014).

**SRCH-029 · Status bar count** — `P1` · `full` · owner: ExplorerChromeUI(StatusBarView)
- Behaviour: The status bar shows the result count growing while results stream ("42 items" / „42 Objekte“, catalog plural variations) and the usual selection segment ("3 items selected  4.20 MB" / „3 Objekte ausgewählt  4,20 MB“, sizes per Appendix C §C.4.2 and PANE-102); no free-space segment (virtual location). When gathering finishes, VoiceOver announces the result per A11Y-G023 (setting `accessibility.announceSearchResults`).
- Mac implementation: Bound to the `SearchSession` item collection; plural keys in the String Catalog; announcement through `NSAccessibility.post(element:notification: .announcementRequested, userInfo:)` owned by A11Y-G023.
- Notes: D-12: item/items = Objekt/Objekte.

**SRCH-030 · Close Search** — `P0` · `full` · owner: ExplorerModel(SearchSession)
- Behaviour: `search.close` "Close Search" / „Suche schließen“ (command bar ×, scope bar ×, Edit ▸ Find, second ⎋ in the box, × in the box) ends the search, cancels running queries and returns to the searched location with its previous view, selection and scroll position. It pops back to the pre-search history entry instead of pushing a new one (Forward then returns to the results). In a refined tag view it returns to the unrefined tag view (SEARCH-G010).
- Mac implementation: `SearchSession.close()`; binding ⎋[S] (Appendix A); command-bar contextual group (Appendix A §6.2).
- Notes: None.

**SRCH-031 · Hidden and system items in results** — `P0` · `full` · owner: ExplorerSearch(ResultFilter)
- Behaviour: Results respect `view.showHiddenItems` (View ▸ Show ▸ Hidden Items, ⇧⌘.): hidden items (dot files, `UF_HIDDEN`, `kMDItemFSInvisible`) are returned only while hidden items are shown; toggling the setting while results are visible re-filters them immediately. System folders and package contents are searched in crawled scopes only with *System Files* on (SRCH-067).
- Mac implementation: Spotlight: add `kMDItemFSInvisible == 0` to the query while hidden items are off and post-filter dot files; crawler: `URLResourceValues.isHidden`. Toggle via `view.hiddenItems`.
- Notes: Same rules as folder views.

**SRCH-032 · Inaccessible folders and permission errors** — `P0` · `full` · owner: ExplorerSearch(CrawlerBackend)
- Behaviour: Folders that cannot be read are skipped silently during the search (no alert); unreachable network paths time out without an alert. After the search a footnote under the results reads "Some folders couldn't be searched." / „Einige Ordner konnten nicht durchsucht werden.“ with the button "Grant Full Disk Access…" / „Festplattenvollzugriff erteilen …“ (only when a skipped folder failed with `EPERM`/TCC); the footnote's disclosure lists the skipped paths.
- Mac implementation: Crawler error handler continues and counts skipped folders by error kind; `EACCES` (POSIX permission) and `EPERM` (TCC) are distinguished (NAV-G020). Full Disk Access pane: `x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles`. Enumerating ~/Desktop, ~/Documents, ~/Downloads, iCloud Drive, removable and network volumes triggers the one-time TCC consent prompts; `~/Library/Mail`, `~/.Trash`, Safari data, Time Machine and other users' folders need Full Disk Access.
- Notes: None.

**SRCH-033 · Traversal rules, cancellation and performance** — `P0` · `full` · owner: ExplorerSearch(CrawlerBackend)
- Behaviour: No result cap. A search is cancelled when the query is edited, the scope changes, the tab navigates away or closes, or the user presses Stop/Close. The crawler does not follow symbolic links or alias files; it does not cross mount points except in the This Mac scope; it skips `/System/Volumes/Data` duplicates of `/`, `.Spotlight-V100`, `.fseventsd`, `.DocumentRevisions-V100`, `.Trashes` (outside Trash searches), `/dev`, and `/Volumes` when the scope is `/`. Each item is reported at most once (`(volumeIdentifierKey, fileResourceIdentifierKey)`).
- Mac implementation: Bulk enumeration (`getattrlistbulk(2)` through `DirectoryEnumerating`; `FileManager.enumerator(at:includingPropertiesForKeys:options:errorHandler:)` fallback) with bounded parallelism per device class (SSD 8, rotational 2, network 2) in a `TaskGroup`; cooperative cancellation (`Task.checkCancellation`, `NSMetadataQuery.stop()`); hits stored as compact structs; views virtualised. Targets: §6.6.0.
- Notes: Performance budgets verified by tagged tests (plan §9).

**SRCH-107 · Refining a search (search within results)** — `P1` · `full` · owner: ExplorerModel(SearchSession)
- Behaviour: Adding terms or filters (typed, or inserted by the Refine menus) narrows the current results; changing the scope re-runs. When the new AST is the previous AST AND additional terms and the previous search had finished, the existing results are filtered in memory first (instant), then the query is re-run in the background and the list is reconciled. Refinement edits replace the current search history entry (SRCH-007).
- Mac implementation: `QueryNode.isConjunctiveExtension(of:)` (Core); evaluator filtering on the snapshot; background re-run through `SearchEngine`.
- Notes: Tag views use the same mechanism (SEARCH-G010).

**SRCH-108 · Results in every layout and pane** — `P0` · `full` · owner: ExplorerBrowserUI(BrowserViewController)
- Behaviour: All eight layouts, sorting, grouping, column filters (VIEW-060…VIEW-065), Quick Look (Space), the preview pane and the details pane work for results exactly as in folders; the details pane additionally shows "Matched in" (SRCH-099).
- Mac implementation: The result list is an ordinary item collection behind `BrowserViewControlling`; layout commands per Appendix A (`⌃⇧1`…`⌃⇧8`), preview pane ⇧⌘P, details pane ⌥⌘I.
- Notes: None.

**SRCH-109 · Search in a new tab** — `P2` · `full` · owner: ExplorerCommands(SearchCommandHandler)
- Behaviour: `search.inNewTab` "Search in New Tab" / „In neuem Tab suchen“ (⌘↩ in the search box) opens a new tab next to the current one and runs the typed query there with the same scope; the current tab keeps its location and results, and its box reverts to the query it had before the edit (empty when it had none), like the address bar's ⌘↩. Duplicate Tab (`tab.duplicate`) of a search tab copies the `SearchRequest` and re-runs it; Reopen Closed Tab restores it.
- Mac implementation: `SearchSession.run(request, in: .newTab)`; binding ⌘↩[S] (Appendix A §3.2).
- Notes: Safari convention; Windows has no equivalent key.

#### 6.6.4 Matching semantics for plain terms

**SRCH-034 · Plain-term matching (name, properties, contents)** — `P0` · `full` · owner: ExplorerCore(AQSEvaluator)
- Behaviour: A bare term matches when it occurs in the file name (including the extension) or in a text property (title, authors, tags and keywords, kind text), and in indexed scopes also in the contents. Name matching mode `search.nameMatching`: **Anywhere in the name** (default, substring: "rep" matches "report.docx", "Monthly report.docx" and "myreport.docx"; also the 2026 Windows "search by substring") or **At the start of words** (Windows classic; word boundaries = spaces, punctuation, `_`, `-`, camelCase and digit/letter transitions, so "april" matches "MeetingNotesApril" in both modes). Matching ignores case, width and (while `search.distinguishDiacritics` = false, default) diacritics; both sides are NFC-normalised; a `:` typed in a term is treated as `/` for names (NAV-G006). Crawled scopes match names and properties, and contents only with *File Contents* on (SRCH-066).
- Mac implementation: Evaluator: `name.range(of: term, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)` on the display name. Spotlight compilation of a bare term: `(kMDItemFSName == "*t*"cd || kMDItemDisplayName == "*t*"cd || kMDItemTitle == "t*"cdw || kMDItemAuthors == "t*"cdw || kMDItemKeywords == "t*"cdw || kMDItemUserTags == "t*"cdw || kMDItemKind == "t*"cdw || kMDItemTextContent == "t*"cdw)` (word-start mode uses `"t*"cdw` for the name attributes too); the term is converted to POSIX name form before it enters `kMDItemFSName`/`kMDItemDisplayName`. `"` and `\` in literal parts are escaped. `d` is dropped while diacritics are distinguished. Names of results are always derived from the result URL through the display codec.
- Notes: The help page explains why a result can match on contents or tags; the details pane shows "Matched in" (SRCH-099). Spotlight's `d` modifier keeps ä, ö, ü and å in names and tags, so in indexed scopes "grun" does not find "Grün.txt" (documented difference, open issue 10); "grün" finds "Grun" through the compiler's base-letter variant.

**SRCH-035 · Multiple terms (implicit AND)** — `P0` · `full` · owner: ExplorerCore(AQSParser)
- Behaviour: Space-separated terms are combined with AND; each term may match a different property ("budget 2024" finds a file named "Budget.xlsx" whose title contains 2024); the term order only affects ranking (SRCH-025).
- Mac implementation: `QueryNode.and` of the per-term OR groups of SRCH-034; identical AST for Spotlight and evaluator paths.
- Notes: None.

**SRCH-036 · Wildcards `*` and `?`** — `P0` · `full` · owner: ExplorerCore(AQSEvaluator)
- Behaviour: `*` matches zero or more characters, `?` exactly one (DOS style: `*.pdf`, `report??.docx`, `IMG_*2024*`). A term containing a wildcard is matched against the **whole** file name (anchored: `a*` = names starting with "a"). Explicit form `System.FileName:~"Mic?osoft W*d"` (SRCH-043).
- Mac implementation: Evaluator: precompiled anchored glob matcher (case/diacritic folding as SRCH-034). Spotlight: `kMDItemFSName == "<pattern>"cd` is used only as a candidate filter; because Spotlight did not honour `?` and inner `*` in local tests (SEARCH-G013), every wildcard term is compiled to the longest literal segment (`kMDItemFSName == "*report*"cd` for `report??.docx`) and all candidates are post-filtered with the evaluator, so both paths return the same items.
- Notes: None.

**SRCH-037 · Quoted phrases** — `P0` · `partial` · owner: ExplorerCore(AQSParser)
- Behaviour: `"exact phrase"` matches the words in sequence; inside quotes keywords and operators are literal (`"kind:document"` is text); a doubled quote inside a phrase is a literal quote (`"The ""blue"" team"`); `name:"my file"` restricts a phrase to a property. Names: case-insensitive substring match of the phrase. Contents: all words must occur (Spotlight) and, while `search.verifyExactPhrases` = true (default), the exact sequence is verified by text extraction for the first 500 results; results that fail verification are removed.
- Mac implementation: Lexer token PHRASE; Spotlight `kMDItemTextContent == "exact phrase"cdw` (tokenised, word-AND); verification through `ContentMatcher` (SRCH-072) off the main actor.
- Notes: Partial: exact content verification only for formats with a text extractor and only for the first 500 results.

**SRCH-038 · Fuzzy name matching** — `P2` · `partial` · owner: ExplorerCore(AQSEvaluator)
- Behaviour: With `search.fuzzyNames` = true (default false) name terms of ≥ 5 characters also match names that contain a word within Damerau–Levenshtein distance 1 of the term ("reprot" finds "report.docx"); fuzzy hits rank below every exact hit.
- Mac implementation: Evaluator-side distance check on name words; Spotlight path broadens to a prefix query of the first 3 characters and post-filters.
- Notes: Windows 2026 typo tolerance is documented for apps only. Partial: names only, not properties or contents.

**SRCH-039 · Windows 7 search options (partial matches, natural language, subfolders)** — `P2` · `full` · owner: ExplorerDialogsUI(SettingsSearchTab)
- Behaviour: The Windows 7 Folder Options ▸ Search check boxes are not offered as such; their effects map to existing settings: "Include subfolders…" = default scope (SEARCH-G001), "Find partial matches" = `search.nameMatching` = Anywhere, "Use natural language search" = `search.naturalLanguage` (SRCH-065), "Don't use the index when searching in file folders for system files" = `search.bypassIndex` (SRCH-070).
- Mac implementation: Documented in the user guide's "Coming from Windows" table; Appendix B §B.6 records the mapping.
- Notes: None.

#### 6.6.5 Advanced Query Syntax: grammar and operators

**SRCH-040 · AQS grammar, Boolean operators and precedence** — `P0` · `full` · owner: ExplorerCore(AQSParser)
- Behaviour: Grammar `query ::= basic | ( query ) | query AND query | query query | query OR query | NOT query`. `AND`, `OR`, `NOT` are operators only in upper case (lower-case "and/or/not" are words); whitespace = AND. Mixed AND/OR bind strictly left to right regardless of operator: "apple AND pear OR plum" = "(apple AND pear) OR plum", "apple OR pear AND plum" = "(apple OR pear) AND plum". Parentheses group. Keywords and values are case-insensitive. Malformed input never produces an error: tokens that fail to parse are searched as plain text ("(report" searches the words "(report"). Input normalisation before lexing: remove U+200E, U+200F, U+202A–U+202E, U+2066–U+2069 (Windows inserts LEFT-TO-RIGHT MARKs into date values), NFC, collapse whitespace.
- Mac implementation: Pure-Swift lexer and recursive-descent parser → `indirect enum QueryNode: Sendable { case and([QueryNode]), or([QueryNode]), not(QueryNode), leaf(PropertyRef?, AQSOperator, AQSValue) }`. Tokens: WORD, PHRASE, LPAREN, RPAREN, PROPERTY (`name:`), OPERATOR (`=`, `<`, `>`, `<=`, `>=`, `<>`, `≠`, `≤`, `≥`, `-`, `~<`, `~>`, `~=`, `~~`, `~!`, `~`, `$=`, `$$`, `$<`), RANGE (`..`), EMPTY (`[]`), AND/OR/NOT. Two back ends consume the AST: `SpotlightQueryCompiler` (AST → MDQuery string → `NSPredicate(fromMetadataQueryString:)`) and `AQSEvaluator` (AST → `@Sendable (SearchRecord) -> Bool`). Golden tests: ≥ 300 cases (input → AST → Spotlight string → evaluator result on a fixture tree).
- Notes: The syntax help popover lists keywords and examples in the UI language, English aliases in parentheses. It opens from the menu item "Search Syntax…" / „Suchsyntax …“, the last item of the Search Options menu in Edit ▸ Find, on the command bar and on the scope bar (SRCH-082). The item needs a Command ID; `search.syntaxHelp` is requested from Appendix A (open issue 6).

**SRCH-041 · Property restrictions `prop:value` and value groups** — `P0` · `full` · owner: ExplorerCore(AQSParser)
- Behaviour: `property:restriction` where property is an explicit or derived keyword (Appendix C §C.5.1) or a canonical name. Default operator without an explicit one: word-starts-with (`$<`) for string and list properties, equality or interval match for the other types (Appendix C §C.5.2). A restriction can be a group: `author:(john OR joanne)`, `tags:(red blue)` (= AND). Multi-valued properties match when at least one value satisfies the restriction. An unknown keyword (`foo:bar`) is searched as plain text `foo:bar` (with `:` → `/` for names, NAV-G006).
- Mac implementation: Keyword resolution from `PropertyCatalog` (Core, AQS column of Appendix C); `PropertyRegistry` (ExplorerSearch) maps each resolved `PropertyKey` to its Spotlight attributes and crawler extractor (`MetadataProvider`). Autocomplete of keywords in the drop-down: SRCH-064.
- Notes: None.

**SRCH-042 · Comparison and range operators** — `P0` · `full` · owner: ExplorerCore(AQSEvaluator)
- Behaviour: `=`, not-equal (`<>`, `≠`, `-`, `NOT`; `kind:- -picture` does not cancel out), `<`, `>`, `<=`/`≤`, `>=`/`≥`, inclusive ranges `a..b`: `size:>500` (bytes), `size:5kb..10kb`, `datemodified:1/1/2024..1/31/2024`, `year:>1980 <1990`. For dates the range end is extended to the end of its period, so `..1/31/2024` includes all of 31 January.
- Mac implementation: Spotlight `==`, `!=`, `<`, `>`, `<=`, `>=`, `InRange(attr, min, max)`; evaluator on `Comparable` values. Items without a value never match a comparison.
- Notes: None.

**SRCH-043 · String operators** — `P2` · `full` · owner: ExplorerCore(AQSEvaluator)
- Behaviour: `~<` starts with, `~>` ends with, `~=`/`~~` contains ("round" matches "ground rules"), `~!` does not contain, `~` DOS wildcard pattern, `$=`/`$$` word/phrase equality (words in sequence), `$<` word starts with (the string default).
- Mac implementation: Spotlight: starts `== "v*"cd`, ends `== "*v"cd`, contains `== "*v*"cd`, not contains `!= "*v*"cd`, pattern as in SRCH-036, word equal `== "v"cdw`, word starts `== "v*"cdw`. Evaluator: `hasPrefix`/`hasSuffix`/`range(of:)` with the SRCH-034 folding; words via `enumerateSubstrings(in:options: .byWords)` plus camelCase, `_` and `-` splitting for names.
- Notes: Documented in the syntax help.

**SRCH-044 · Empty value `[]`** — `P2` · `full` · owner: ExplorerCore(AQSEvaluator)
- Behaviour: `[]` means "no value": `tags:[]` / `System.Keywords:=[]` finds untagged items; `System.Photo.DateTaken:-[]` finds items that have a date taken.
- Mac implementation: Spotlight has no "attribute missing" operator: `prop:=[]` compiles to NOT (`attr == "*"`), `prop:-[]` to `attr == "*"`; the evaluator checks for nil/empty values.
- Notes: None.

**SRCH-045 · Negation `NOT` and `-term`** — `P1` · `full` · owner: ExplorerCore(AQSLexer)
- Behaviour: `NOT term` excludes (`social NOT security`, `prop:NOT value`); a `-` directly before a word, phrase or property at the start of a term also negates (`-draft`, `-kind:folder`); a `-` inside a word stays literal ("e-mail", "2024-05").
- Mac implementation: Lexer rule on the token start; Spotlight `!( … )`.
- Notes: None.

**SRCH-046 · Canonical and raw property names** — `P2` · `full` · owner: ExplorerCore(PropertyCatalog)
- Behaviour: Canonical `System.*` names work in every UI language (`System.Size:>1kb`, `System.Author:Jacobs`, `System.FileExtension:=".txt"`), including `System.StructuredQueryType.Boolean#True/False` and `System.StructuredQueryType.DateTime#Today/Yesterday/ThisWeek/LastWeek/ThisMonth/LastMonth/ThisYear/LastYear/NextWeek/NextMonth/NextYear`, enumeration values (`System.Priority#High`) and ISO-8601 dates. Raw Spotlight attribute names (`kMDItemPixelWidth:>4000`) pass through to Spotlight (Mac extension; in crawled scopes they match only when `MetadataProvider` can read the attribute).
- Mac implementation: Canonical names from the AQS column of Appendix C; Windows-only properties without a macOS source (Appendix C §C.1.24) resolve but have no value, so positive restrictions on them match nothing.
- Notes: None.

**SRCH-047 · Localised keywords** — `P1` · `full` · owner: ExplorerCore(AQSKeywordTable)
- Behaviour: English keywords always work; German keywords work when the UI language is German (`größe:`, `art:`, `änderungsdatum:`, `autor:` …, Appendix C AQS column, including ASCII transliterations such as `groesse`); canonical names always work; operators (`<`, `>`, `=`, `..`) are never localised. With German UI, `UND`, `ODER`, `NICHT` are accepted as Boolean operators in addition to `AND`, `OR`, `NOT`. Refine menus insert keywords in the UI language (SRCH-075…SRCH-078).
- Mac implementation: Keyword tables are data in Core (separate from UI strings) so further languages can be added; collision rules in Appendix C §C.5.1.
- Notes: Superset of Windows (which accepts only the UI language's keywords).

**SRCH-048 · `store:` keyword** — `P2` · `partial` · owner: ExplorerCore(AQSParser)
- Behaviour: `store:files` (also `store:file`, `store:desktop`, `System.Search.Store:file`) restricts to files and folders (excludes mail messages); `store:mail` / `store:outlook` / `store:mapi` restricts to Mail messages (`.emlx`, needs Full Disk Access for `~/Library/Mail`); `store:csc` and `store:oe` are accepted and match nothing.
- Mac implementation: `store:mail` → `kMDItemContentType == "com.apple.mail.emlx"`; pseudo-property (Appendix C §C.5.2).
- Notes: Partial: Outlook and Offline Files stores do not exist on macOS.

#### 6.6.6 AQS property keywords

Keywords, German aliases, canonical names and Spotlight/crawler sources of every property are defined in Appendix C (AQS and Source columns); the entries below fix the search-specific semantics.

**SRCH-049 · `name:` / `filename:` / `file:`** — `P0` · `full` · owner: ExplorerSearch(PropertyRegistry)
- Behaviour: `name:` (`name` / `name`) matches the display name (property `name`, extension shown or hidden per `view.showFileNameExtensions`); `filename:`/`file:` (`dateiname`) matches the on-disk name with extension (`fileName`). Default word-starts-with; wildcards and all string operators apply (`name:~<"Invoice"`, `name:"annual report"`).
- Mac implementation: Spotlight `kMDItemDisplayName` / `kMDItemFSName` (converted to POSIX form, NAV-G006); crawler `URLResourceValues.localizedName` (localised system folders only) / `name`.
- Notes: None.

**SRCH-050 · `ext:` / `fileext:` and `type:`** — `P0` · `full` · owner: ExplorerSearch(PropertyRegistry)
- Behaviour: `ext:pdf` and `ext:.pdf` are equivalent (leading dot optional, case-insensitive; `erweiterung:`); several via `ext:(pdf OR docx)`. `type:` (`typ:`) matches the extension, the content type identifier (`type:com.adobe.pdf`) or the localised type text (`type:"PDF document"` / `typ:"PDF-Dokument"`).
- Mac implementation: `ext:` → Spotlight `kMDItemFSName == "*.pdf"c`, crawler `url.pathExtension`; `type:` → `kMDItemContentType`, `kMDItemKind == "*v*"cd`, crawler `localizedTypeDescriptionKey` / `contentTypeKey`.
- Notes: None.

**SRCH-051 · `kind:` and all kind values** — `P0` · `partial` · owner: ExplorerCore(KindMap)
- Behaviour: `kind:` (`art:`) matches the multi-valued Windows kind (`kind:movie` and `kind:video` both match an `.mp4`). Values (menu order): Calendar, Communication, Contact, Document, E-mail, Feed, Folder, Game, Instant Message, Journal, Link, Movie, Music, Note, Picture, Playlist, Program, Recorded TV, Saved Search, Task, Video, Web History, Unknown; aliases `docs`, `text`, `spreadsheets`, `presentations` (→ Document), `pics` (Picture), `im` (Instant Message), `folders`, `programs`, `email`, `e-mail`, `communications`, `contacts`, `meetings` (Calendar), `tasks`, `notes`, `videos`, `searchfolder`/`savedsearch` (Saved Search), `other` (Unknown), `everything`/`item` (all items). The Refine ▸ Kind menu inserts `kind:=<value>` (SRCH-076).
- Mac implementation: `KindMap` (unit-tested table) from kind to UTType conformance sets, checked with `UTType.conforms(to:)` on `contentTypeKey` (crawler) or `kMDItemContentTypeTree == "<uti>"` (Spotlight):

  | Kind | macOS types |
  |---|---|
  | Calendar | public.calendar-event, com.apple.ical.ics |
  | Communication | union of E-mail, Contact, Calendar, Instant Message |
  | Contact | public.vcard, public.contact |
  | Document | public.text (plain text, RTF, HTML, Markdown), com.adobe.pdf, public.presentation, public.spreadsheet, org.openxmlformats.wordprocessingml.document, com.microsoft.word.doc, org.oasis-open.opendocument.*, com.apple.iwork.* documents, org.idpf.epub-container |
  | E-mail | com.apple.mail.emlx, com.apple.mail.email (.eml), `.msg` by extension |
  | Feed | `.rss`, `.atom` by extension |
  | Folder | public.folder (not packages), volumes |
  | Instant Message | com.apple.ichat.transcript |
  | Journal | `.jnt` by extension |
  | Link | com.apple.alias-file, public.symlink, com.apple.web-internet-location (.webloc), com.microsoft.internet-shortcut (.url), `.inetloc` |
  | Movie / Video | public.movie / public.movie, public.video |
  | Music | public.audio except playlists |
  | Picture | public.image |
  | Playlist | public.playlist, public.m3u-playlist, `.pls`, `.wpl` by extension |
  | Program | com.apple.application-bundle, com.apple.application, public.unix-executable (x bit set), public.shell-script, com.apple.applescript.script |
  | Recorded TV | `.wtv`, `.dvr-ms` by extension |
  | Saved Search | `.savedSearch` (Finder smart folder), `.search-ms` |
  | Game, Note, Task, Web History | no macOS equivalent: match nothing |
  | Unknown | no other mapping matched |

  Grouping and filters use the primary kind (Appendix C §C.3.6).
- Notes: Partial: Game, Note, Task and Web History have no macOS file equivalent; they stay in the menu (Windows fidelity) and return no results.

**SRCH-052 · `size:` buckets, units and comparisons** — `P0` · `full` · owner: ExplorerCore(AQSEvaluator)
- Behaviour: `size:` (`größe:`, `groesse:`) compares the logical size (D-03). Bucket values and exact byte ranges from Appendix C §C.3.2 (authoritative, D-04): `empty`/`leer` 0 · `tiny`/`sehrklein` 1…16,382 · `small`/`klein` 16,383…1,048,576 · `medium`/`mittel` 1,048,577…134,217,728 · `large`/`groß`/`gross` 134,217,729…1,073,741,824 · `huge`/`sehrgroß`/`sehrgross` 1,073,741,825…4,294,967,296 · `gigantic`/`riesig` ≥ 4,294,967,297. Numbers without a unit are bytes; units B, KB, MB, GB, TB, case-insensitive, always binary (1 KB = 1,024 B) regardless of `view.sizeUnits`; `.` is always a decimal separator and `,` is one when the locale's decimal separator is `,` (German: `1,5MB` = `1.5MB`; English: `1,5MB` is not a size and the term is searched as text). Without an operator `=` is assumed; `size:>10MB`, `size:<=1kb`, `size:5kb..10kb`. Folders have no size and never match `size:` (unless *Calculate folder sizes* is on and the size is known).
- Mac implementation: Spotlight `kMDItemFSSize`; crawler `totalFileSizeKey` (packages: computed size); buckets from `ItemGrouper` (shared with grouping and column filters).
- Notes: search.md table 16.3 boundaries are superseded by D-04.

**SRCH-053 · Date properties** — `P0` · `partial` · owner: ExplorerSearch(PropertyRegistry)
- Behaviour: `datemodified:`/`modified:` (`änderungsdatum:`, `geändert:`), `datecreated:`/`created:` (`erstelldatum:`, `erstellt:`), `dateaccessed:`/`accessed:` (`zugriffsdatum:`, `letzterzugriff:`), `dateadded:` (`hinzugefügt:`, Mac extension), `date:` (`datum:`, the kind-dependent primary date of Appendix C `date`), `datetaken:` (`aufnahmedatum:`), `sent:`/`received:` (mail files), `datelastprinted:` (Office documents). Values: SRCH-054 and SRCH-055. `due:`, `anniversary:`, `birthday:` are accepted and match nothing.
- Mac implementation: Spotlight `kMDItemFSContentChangeDate`, `kMDItemFSCreationDate`, `kMDItemLastUsedDate` (D-23: Spotlight scopes use "last opened", crawled scopes the file access time `contentAccessDateKey`), `kMDItemDateAdded`, `kMDItemContentCreationDate` (images, mail); crawler sources per Appendix C (`attr:` times, ImageIO `DateTimeOriginal`, mail headers).
- Notes: Partial: due, anniversary and birthday dates have no macOS file metadata. The Date accessed difference is documented in help (D-23).

**SRCH-054 · Relative date keywords** — `P0` · `full` · owner: ExplorerCore(DatePeriodResolver)
- Behaviour: Values resolve to half-open intervals with the user's calendar and first weekday (Monday in de_DE, Sunday in en_US) and the current time zone, DST-safe: `today`/`heute` [D0, D0+1d) · `yesterday`/`gestern` · `tomorrow`/`morgen` · `this week`/`diese woche` [W0, W0+7d) · `last week`/`letzte woche` · `next week`/`nächste woche` · `this month`/`diesen monat` · `last month`/`letzten monat` · `next month`/`nächsten monat` · `this year`/`dieses jahr` · `last year`/`letztes jahr` · `next year`/`nächstes jahr` · `past week|month|year` / `vergangene woche|vergangener monat|vergangenes jahr` = [now − 7 days | 1 month | 1 year, now] · `coming week|month|year` / `kommende woche|kommender monat|kommendes jahr` = [now, now + period] · weekday names (`monday`/`montag`, the day in the current week; ranges `monday..wednesday`) · month names (`february`/`februar`, that month of the current year). The grouping bucket ids and labels of Appendix C §C.3.1 (`earlier this week`, `a long time ago` / `anfang dieser woche`, `vor langer zeit` …) are also accepted and mean exactly the bucket interval. Multi-word values need no quotes after a date property (`datemodified:this week`).
- Mac implementation: `DatePeriodResolver` with injectable clock, calendar and locale. The Spotlight compiler emits absolute `$time.iso(…)` bounds computed by this resolver (never `$time.this_week`, whose calendar may differ), so Spotlight and crawler results agree.
- Notes: None.

**SRCH-055 · Absolute dates, ranges and ISO 8601** — `P0` · `full` · owner: ExplorerCore(AQSDateParser)
- Behaviour: Dates in the current locale's short and medium formats (`1/26/2010` in en_US, `26.01.2010` in de_DE), with optional time (`10/15/2002 19:00` = that minute), ISO 8601 with or without time and zone (`2010-01-26`, `2010-01-26T10:00:00Z`), `yyyy` (that year) and `yyyy-MM` (that month). Precision decides the interval: a day → [start of day, next day); a minute → [minute, minute + 60 s). Two-digit years use a 50-year window around the current year. Comparisons (`>1/1/2024`) and inclusive ranges (`1/1/2024..1/31/2024`) apply.
- Mac implementation: `Date.FormatStyle` / `DateFormatter` for the locale patterns, `ISO8601DateFormatter`; U+200E marks removed first (SRCH-040).
- Notes: The date picker of SRCH-064 produces locale-formatted text.

**SRCH-056 · `author:` / `authors:` / `by:`** — `P1` · `full` · owner: ExplorerSearch(PropertyRegistry)
- Behaviour: `author:` (`autor:`, `autoren:`) matches any author of the multi-valued `authors` property; `author:"Stephen King"`, `author:(john OR joanne)`. `by:` (`von:`) matches `authors` ∪ `artist` (Appendix C open issue 18).
- Mac implementation: Spotlight `kMDItemAuthors`; crawler sources per Appendix C (PDFKit `.authorAttribute`, OOXML `dc:creator`, `NSAttributedString` `.author`, XMP `dc:creator`; audio via `artist`).
- Notes: None.

**SRCH-057 · `tags:` / `tag:` / `keywords:`** — `P1` · `full` · owner: ExplorerSearch(PropertyRegistry)
- Behaviour: `tags:`, `tag:`, `keywords:` (`markierung:`, `markierungen:`, `schlüsselwörter:`) match the union of Finder tags and embedded document keywords (D-24) with the Windows default operator (word starts with): `tags:vacation`, `tags:work` matches "Work" and "Workshop"; `tags:=Work` is exact; `tags:[]` finds items with neither tags nor keywords.
- Mac implementation: Spotlight `kMDItemUserTags` (attribute name as string; not exported by MDItem.h) ∪ `kMDItemKeywords`; crawler `tagNamesKey` ∪ ImageIO IPTC/XMP keywords. Value suggestions from `valueListAttributes = ["kMDItemUserTags"]` (SRCH-064, SEARCH-G017).
- Notes: Tag *views* use exact membership (SEARCH-G013); the difference is documented in help.

**SRCH-058 · `rating:`** — `P2` · `partial` · owner: ExplorerSearch(PropertyRegistry)
- Behaviour: `rating:` (`bewertung:`) accepts 0–5, star forms (`rating:4 stars`, `rating:>=4 stars`, `bewertung:4 sterne`), `rating:unrated` / `bewertung:nicht bewertet`, and Windows 1–99 values converted with the read mapping of Appendix C §C.3.4 (1–12 → 1 … 88–99 → 5).
- Mac implementation: Spotlight `kMDItemStarRating`; crawler per Appendix C (`xmp:Rating`, `MicrosoftPhoto:Rating`, xattr `com.apple.metadata:kMDItemStarRating`, ID3 POPM).
- Notes: Partial: only files that carry rating metadata can match.

**SRCH-059 · `content:` / `contents:`** — `P1` · `partial` · owner: ExplorerSearch(ContentMatcher)
- Behaviour: `content:`/`contents:` (`inhalt:`) restricts a term or phrase to file contents: `contents:"quarterly results"`. In crawled scopes the keyword forces a content search for that term even when *File Contents* is off.
- Mac implementation: Spotlight `kMDItemTextContent == "t*"cdw` (query-only attribute); crawled scopes `ContentMatcher` with `TextExtractor` (SRCH-072).
- Notes: Partial: in crawled scopes only formats with a text extractor are searched.

**SRCH-060 · Document and general properties** — `P2` · `partial` · owner: ExplorerSearch(PropertyRegistry)
- Behaviour: `title:`, `subject:`/`about:`, `comment:`/`comments:`, `category:`, `company:`, `lastsavedby:`, `revisionnumber:`, `documentmanager:`/`manager:`, `pages:`, `slidecount:` (`slidecount:>20`), `wordcount:`, `owner:` (account name), `documentformat:` (content type) work with the keywords and sources of Appendix C (§C.1.5–§C.1.7, §C.1.4). `status:` and `importance:`/`priority:` are accepted and match nothing.
- Mac implementation: Spotlight attributes: `kMDItemTitle`, `kMDItemSubject`, `kMDItemFinderComment` + `kMDItemComment`, `kMDItemKeywords` (category), `kMDItemOrganizations`, `kMDItemEditors`, `kMDItemVersion`, `kMDItemNumberOfPages`, `kMDItemFSOwnerUserID` (name → uid with `getpwnam`), `kMDItemContentType`; properties without a Spotlight attribute (`wordCount`, `revisionNumber`, `manager`) are evaluated on the candidates (Appendix C §C.5.2).
- Notes: Partial: several Office-only properties exist only in OOXML files.

**SRCH-061 · Media properties (music, pictures, video)** — `P2` · `full` · owner: ExplorerSearch(PropertyRegistry)
- Behaviour: Music `artist:`, `album:`, `albumartist:`, `genre:`, `year:`, `track:`, `length:`/`duration:`, `bitrate:`/`rate:`, `composer:`; pictures `cameramake:`, `cameramodel:`, `dimensions:` (`1920x1080`, `8X10`, case-insensitive `x`), `width:`, `height:`, `orientation:landscape|portrait` (`querformat|hochformat`), `datetaken:`, `flash:on|off`, `iso:`, `fstop:`; video `length:`, `framewidth:`, `frameheight:`, `framerate:`, `director:`. `length:` accepts the duration buckets of Appendix C §C.3.5 (`very short` … `very long` / `sehr kurz` … `sehr lang`), "hh:mm:ss", "mm:ss" and seconds.
- Mac implementation: Spotlight attributes and crawler fallbacks (ImageIO EXIF/TIFF/IPTC, `AVURLAsset.load(.duration, .commonMetadata)`) per Appendix C §C.1.8–§C.1.13; orientation from `kMDItemOrientation` (0 landscape, 1 portrait) or pixel width vs height.
- Notes: The Other Properties menu offers these per folder type (SRCH-078).

**SRCH-062 · Mail, contact and Boolean properties** — `P2` · `partial` · owner: ExplorerSearch(PropertyRegistry)
- Behaviour: Mail files: `from:` (`von:`), `to:` (`an:`), `cc:`, `subject:`, `sent:`, `received:`, `hasattachment:`/`hasattachments:true`. Contacts (.vcf): name, e-mail and phone values match through bare terms. Outlook/PIM-only keywords (`bcc:`, `isread:`/`is:read`, `isflagged:`/`has:flag`, `followupflag:`, `importance:`, `iscompleted:`, `isrecurring:`, `isonline:`, `isdeleted:`, `firstname:`, `lastname:`, `jobtitle:`, `businesscity:`, `homephone:`, `mobilephone:`) are accepted and match nothing, without an error.
- Mac implementation: Spotlight `kMDItemAuthors`/`kMDItemAuthorEmailAddresses`, `kMDItemRecipients`/`kMDItemRecipientEmailAddresses`, `kMDItemSubject`, `kMDItemContentCreationDate`; `.vcf`: `kMDItemTitle`, `kMDItemPhoneNumbers`, `kMDItemEmailAddresses`; crawler `MAIL:` header parsing (Appendix C §C.1.15). `~/Library/Mail` needs Full Disk Access.
- Notes: Partial: flags, read state and most contact fields have no macOS file metadata.

**SRCH-063 · `folder:` / `under:` / `path:` / `in:` / `foldername:`** — `P1` · `full` · owner: ExplorerSearch(PropertyRegistry)
- Behaviour: `folder:`, `under:`, `in:`, `folderpath:` (`ordner:`, `ordnerpfad:`) keep items whose containing folder path contains the value as a path component substring (`folder:downloads` matches items anywhere below a folder named "Downloads"); `foldername:` (`ordnername:`) compares only the parent folder's name; `path:` (`pfad:`) with an absolute path restricts the scope to that path (compiled as a scope, faster), with a relative value it matches the full path.
- Mac implementation: Spotlight `kMDItemPath == "*/<value>*"cd` (name-contains on components); crawler compares parent path components; property keys `folderPath`, `folderName`, `path` (Appendix C §C.1.3).
- Notes: None.

**SRCH-064 · Filter suggestions while typing** — `P2` · `full` · owner: ExplorerChromeUI(SearchSuggestionPanel)
- Behaviour: Below the suggestions the drop-down has a section "Add a Search Filter" / „Suchfilter hinzufügen“ with the filter keywords of the current folder type (General items: Kind, Date modified, Type, Size, Name, Tags; Documents adds Authors; Pictures adds Date taken; Music adds Album, Artists, Genre, Length; Videos adds Length). Choosing one inserts `<keyword>:` in the UI language; typing a known keyword followed by `:` opens a value popover at the caret: date keywords → graphical calendar with range selection plus the choices Today, Yesterday, This week, Last week, This month, Last month, This year, Last year, Earlier this year, A long time ago; `kind:` → the kind list; `size:` → the bucket list; `tags:`, `author:`, `type:` → the values with counts. A filter already in the query is not offered again. Controlled by `search.fileSuggestions` together with file suggestions.
- Mac implementation: Values from `NSMetadataQuery.valueListAttributes` (`kMDItemUserTags`, `kMDItemAuthors`, `kMDItemKind`; `valueLists` → `NSMetadataQueryAttributeValueTuple` value + count) in indexed scopes, from the current folder's items otherwise. `NSDatePicker` (`.clockAndCalendar`, `datePickerMode = .range`); the inserted date text is locale formatted.
- Notes: Windows 7 "Search Builder" heritage; Windows 10 1909+/11 dropped it.

**SRCH-065 · Natural language search** — `P2` · `partial` · owner: ExplorerSearch(NaturalLanguageQueryTranslator)
- Behaviour: With `search.naturalLanguage` = true (default false; the setting and the sparkle toggle in the search field are hidden on Macs without Apple Intelligence) the query is treated as natural language: it is translated to AQS ("pdfs from last week about taxes" → `kind:=document ext:pdf datemodified:"last week" taxes`), the AQS text replaces the field text and is shown before the results so the user can edit it, and then it runs as a normal search. Translation failure falls back to the literal text as AQS. P2 extension: an opt-in semantic index of chosen folders (image labels and document embeddings) for "bridge at sunset"-style queries.
- Mac implementation: FoundationModels `LanguageModelSession` with a `@Generable` struct describing the AQS AST (guarded by `#if arch(arm64) && canImport(FoundationModels)` and runtime availability); semantic index: Vision `VNClassifyImageRequest`, `NLEmbedding.sentenceEmbedding(for:)`, SQLite store, built with `NSBackgroundActivityScheduler` (SRCH-105). Spotlight already indexes text recognised in images.
- Notes: Partial: coverage and quality differ from Copilot+ semantic search; needs Apple Intelligence hardware. No setting key exists yet for the semantic-index folders (open issue 5).

#### 6.6.7 Search options and Settings ▸ Search

**SRCH-066 · File Contents option** — `P1` · `full` · owner: ExplorerSearch(ContentMatcher)
- Behaviour: When on, crawled (non-indexed) scopes also look inside files; indexed scopes always include contents. Default **off**. The option is global (not per folder) and changing it re-runs a running search. Files larger than `search.contentFileSizeLimitMB` (default 100 MB, range 1–10,000) are matched by name and properties only.
- Mac implementation: Key `search.alwaysSearchContents` (Settings label "Always search file names and contents (this might take several minutes)" / „Immer Dateinamen und -inhalte durchsuchen (dies kann einige Minuten dauern)“); menu toggle `search.includeFileContents` "File Contents" / „Dateiinhalte“ (Search Options ▸ Advanced Options, Edit ▸ Find ▸ Advanced Options); scope-bar toggle chip "Contents" / „Inhalte“. `ContentMatcher` runs candidates through `TextExtractor` (SRCH-072) with bounded concurrency.
- Notes: Same key for all three surfaces (Appendix B §B.2.3).

**SRCH-067 · System Files option** — `P1` · `full` · owner: ExplorerSearch(SearchPlanner)
- Behaviour: When on (default **on**, Windows parity) crawled searches also descend into `/System`, `/Library`, `/usr`, `/bin`, `/sbin`, `/private`, `/opt`, `~/Library` and into package contents; when off these are skipped and packages are leaf items. For Spotlight scopes, off adds exclusions `kMDItemPath != "/System/*"` (and the same for the other roots).
- Mac implementation: Key `search.includeSystemFiles` (label "Include system folders" / „Systemordner einbeziehen“); toggle `search.includeSystemFiles` "System Files" / „Systemdateien“.
- Notes: The same option controls package descent in tag views (SEARCH-G007).

**SRCH-068 · Zipped (Compressed) Folders option** — `P1` · `full` · owner: ExplorerSearch(ArchiveSearchProvider)
- Behaviour: When on (default **off**) searches include archive entries (SRCH-017): in crawled scopes every archive met during the walk, in Spotlight scopes a follow-up pass over the archives found in the scope.
- Mac implementation: Key `search.includeCompressedFiles` (label "Include compressed files (ZIP, TAR, 7z…)" / „Komprimierte Dateien einbeziehen (ZIP, TAR, 7z …)“); toggle `search.includeZippedFolders` "Zipped (Compressed) Folders" / „ZIP-komprimierte Ordner“; follow-up pass query `kMDItemContentTypeTree == "public.archive"`.
- Notes: None.

**SRCH-069 · Change Indexed Locations** — `P1` · `partial` · owner: ExplorerCommands(SearchCommandHandler)
- Behaviour: `search.changeIndexedLocations` "Change Indexed Locations…" / „Indizierte Orte ändern …“ opens Settings on the Search tab, Index section (SRCH-100), which offers the button "Spotlight Settings…" / „Spotlight-Einstellungen …“ (System Settings ▸ Spotlight; its *Search Privacy…* list holds the excluded folders).
- Mac implementation: `ui.settingsWindow.selectedTab = search` + scroll to Index; `NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Spotlight-Settings.extension")!)`.
- Notes: Partial: Spotlight locations are managed by System Settings, not by the app.

**SRCH-070 · Don't use the index when searching folders** — `P1` · `full` · owner: ExplorerSearch(SearchPlanner)
- Behaviour: When on (default off) every search uses the crawler (plus contents with *File Contents* on) and never Spotlight, which finds files Spotlight misses at the cost of speed. It applies to all scopes except Home and tag views, which are index-only by definition. The non-indexed notice is not shown in this mode.
- Mac implementation: Key `search.bypassIndex` (label "Don't use the Spotlight index when searching folders (searches might take longer)" / „Beim Durchsuchen von Ordnern nicht den Spotlight-Index verwenden (Suchvorgänge dauern möglicherweise länger)“).
- Notes: Appendix B follows this entry over VIEW-135 (Appendix B open issue 4): the index is bypassed everywhere, not only for system folders.

**SRCH-071 · Settings ▸ Search (Folder Options ▸ Search) and Restore Defaults** — `P1` · `full` · owner: ExplorerDialogsUI(SettingsSearchTab)
- Behaviour: The Search tab mirrors Folder Options ▸ Search with the sections of Appendix B §B.1.3 in this order: How to search · When searching non-indexed locations · Search scope (+ [Use Finder's Setting]) · While typing · Matching · Index. It binds to the same keys as the menu toggles, so a change in either place shows in the other at once. *Restore Defaults* resets every `search.*` key except `search.nameIndex.locations` (search history and saved searches are kept), after the confirmation "Restore the default settings on the “Search” tab?" / „Standardwerte auf dem Tab „Suchen“ wiederherstellen?“ with "N settings will change." / „N Einstellungen werden geändert.“; it restores "When performing a search:" to Search the Current Folder.
- Mac implementation: SwiftUI `Form` in the Settings window (tab `search`, SF Symbol `magnifyingglass`); Restore Defaults per Appendix B §B.5.6 (undoable once).
- Notes: Windows applies Restore Defaults without asking; MacExplorer confirms (D-10).

**SRCH-072 · Content search engine for non-indexed locations (IFilter equivalent)** — `P1` · `partial` · owner: ExplorerSearch(TextExtractor)
- Behaviour: Content search in crawled scopes supports: plain text and source code, CSV, JSON, XML, HTML (tags stripped), Markdown; PDF; RTF, RTFD, DOC, DOCX, ODT, web archives; XLSX, PPTX, ODS, ODP (XML text nodes); optionally text in images (`search.textInImages`, default off, slow). Text files are read in 1 MB chunks with an overlap of the longest term length so that matches spanning chunks are found; encodings: BOM, UTF-8 validation, then `NSString.stringEncoding(for:encodingOptions:convertedString:usedLossyConversion:)`. Each file has a 10 s extraction timeout; failures count as "not matched". The formats searched are chosen in Settings ▸ Search ▸ Matching ("Search the contents of:" / „Inhalt durchsuchen von:“, key `search.contentTypes`, default every built-in extractor except image text recognition).
- Mac implementation: `TextExtractor` registry keyed by UTType: streaming reader for text; `PDFDocument(url:)?.page(at:)?.string` page by page (cancellable); `NSAttributedString(url:options:documentAttributes:)` with the matching `.documentType`; OOXML/ODF through `ArchiveListing` entry streams + `XMLParser`; Vision `VNRecognizeTextRequest` for images. All off the main actor in a bounded `TaskGroup`.
- Notes: Partial: proprietary formats without an extractor are not searched. A fallback through installed Spotlight importers (`mdimport -t -d2`) is P2.

#### 6.6.8 Scope bar, Search Options menu and command bar

**SRCH-073 · Search scope bar (Windows 10 Search Tools tab)** — `P1` · `full` · owner: ExplorerChromeUI(SearchScopeBar)
- Behaviour: While a search is active (results or a tag view shown), a scope bar slides in between the command bar and the content (animation off with *Reduce motion*) and disappears when the search closes. Contents, left to right: label "Search:" / „Durchsuchen:“ · Location segments (SRCH-074) · Search Again In ▾ (SRCH-013) · Contents chip (SRCH-066) · Date Modified ▾, Kind ▾, Size ▾, Other Properties ▾ (SRCH-075…SRCH-078) · Recent Searches ▾ (SRCH-079) · Search Options ▾ (SRCH-080) · Save Search… (SRCH-081) · Open File Location (SRCH-081) · × Close Search (SRCH-030). Items that do not fit move into a trailing "…" pop-up, which also holds "Copy Search Link" (SRCH-092). Every item also exists in Edit ▸ Find.
- Mac implementation: SwiftUI view hosted in AppKit below row 3; menus built from the same `SearchOptionsMenuBuilder` data as the menu bar and command bar (SRCH-082). Keyboard: part of the F6 focus cycle after the command bar; ←/→ move between items, ↓ opens pop-ups. VoiceOver: `NSAccessibility` toolbar "Search options" / „Suchoptionen“.
- Notes: Finder shows a similar bar ("Search: This Mac | Folder" + Save), so Mac users recognise it.

**SRCH-074 · Location group** — `P1` · `full` · owner: ExplorerChromeUI(SearchScopeBar)
- Behaviour: A segmented control with the segments of SEARCH-G003 for the current location: "This Mac" / „Diesen Mac“ (tooltip "Search your entire computer" / „Deinen gesamten Computer durchsuchen“) · "“Documents”" / „„Dokumente““ (recursive) · "“Documents” only" / „Nur „Dokumente““ · "Shared" / „Geteilt“ (SEARCH-G005). The segment of the running scope is selected; choosing another re-runs the query immediately and is remembered (SEARCH-G002).
- Mac implementation: Bound to `SearchRequest.scope`; menu equivalents `search.scopeThisMac`, `search.scopeAllSubfolders`, `search.scopeCurrentFolder`, `search.scopeShared`, `search.scopeCustom` (radio group, Edit ▸ Find ▸ Search In). Segment labels use Finder's verified accusative strings; the menu items use the catalog titles ("Dieser Mac", "Alle Unterordner", "Aktueller Ordner").
- Notes: Segment labels show the actual folder name.

**SRCH-075 · Refine ▸ Date Modified** — `P1` · `full` · owner: ExplorerCommands(SearchCommandHandler)
- Behaviour: `search.dateModified` "Date Modified" / „Änderungsdatum“ lists Today, Yesterday, This Week, Last Week, This Month, Last Month, This Year, Last Year (German: Heute, Gestern, Diese Woche, Letzte Woche, Dieser Monat, Letzter Monat, Dieses Jahr, Letztes Jahr), then --- and "Custom Range…" / „Eigener Zeitraum …“ (date range popover, SRCH-064). Choosing one replaces an existing top-level `datemodified:` term or appends one, in the UI language (`datemodified:this week` / `änderungsdatum:diese woche`), keeps the rest of the query text unchanged and re-runs. The active choice is checked.
- Mac implementation: `QueryEditor.setFilter(.dateModified, value:)` (Core, pure, operates on the token ranges of the lexed text so the user's formatting is preserved).
- Notes: Windows inserts U+200E marks; MacExplorer does not insert them and strips them when parsing (SRCH-040).

**SRCH-076 · Refine ▸ Kind** — `P1` · `full` · owner: ExplorerCommands(SearchCommandHandler)
- Behaviour: `search.kind` "Kind" / „Art“ lists the kind values of SRCH-051 in Windows order with an SF Symbol each (German labels: Kalender, Kommunikation, Kontakt, Dokument, E-Mail, Feed, Ordner, Spiel, Sofortnachricht, Journal, Link, Film, Musik, Notiz, Bild, Wiedergabeliste, Programm, TV-Aufzeichnung, Gespeicherte Suche, Aufgabe, Video, Webverlauf, Unbekannt). Choosing one sets `kind:=<value>` (`art:=<wert>` in German) like SRCH-075 and re-runs; the active value is checked.
- Mac implementation: `QueryEditor.setFilter(.kind, value:)`; values from `KindMap`.
- Notes: Values without macOS equivalent stay in the menu and return no results.

**SRCH-077 · Refine ▸ Size** — `P1` · `full` · owner: ExplorerCommands(SearchCommandHandler)
- Behaviour: `search.size` "Size" / „Größe“ lists the buckets with the labels of Appendix C §C.3.2: Empty (0 KB), Tiny (0 - 16 KB), Small (16 KB - 1 MB), Medium (1 - 128 MB), Large (128 MB - 1 GB), Huge (1 - 4 GB), Gigantic (> 4 GB) / Leer (0 KB), Sehr klein (0 - 16 KB), Klein (16 KB - 1 MB), Mittel (1 - 128 MB), Groß (128 MB - 1 GB), Sehr groß (1 - 4 GB), Riesig (> 4 GB). Choosing one sets `size:<bucket>` (`größe:<wert>`) and re-runs.
- Mac implementation: `QueryEditor.setFilter(.size, value:)`; with `view.sizeUnits = decimal` only the unit symbols change ("kB"), not the numbers (Appendix C §C.3.2).
- Notes: None.

**SRCH-078 · Refine ▸ Other Properties** — `P2` · `full` · owner: ExplorerCommands(SearchCommandHandler)
- Behaviour: `search.otherProperties` "Other Properties" / „Andere Eigenschaften“ lists properties depending on the searched folder's type (B.4.2): General items and Documents: Type, Name, Folder path, Tags (Documents adds Authors); Pictures: Date taken, Tags, Type, Name, Folder path; Music: Album, Artists, Genre, Length; Videos: Length, Type, Name, Folder path. Choosing one inserts `<keyword>:` in the UI language, places the caret after the colon and opens the value popover (SRCH-064).
- Mac implementation: Field editor `setSelectedRange(_:)` after insertion.
- Notes: None.

**SRCH-079 · Recent Searches menu** — `P1` · `full` · owner: ExplorerCommands(SearchCommandHandler)
- Behaviour: `search.recentSearches` "Recent Searches" / „Letzte Suchvorgänge“ lists up to 10 previous queries, most recent first; choosing one runs it in the current location with the default scope rules; the last item (after a separator) is `search.clearHistory` (SRCH-086). With history recording off the menu shows the disabled item "No Recent Searches" / „Keine letzten Suchvorgänge“.
- Mac implementation: Dynamic list fed by `SearchHistoryStore` (SRCH-084).
- Notes: None.

**SRCH-080 · Advanced Options menu** — `P1` · `full` · owner: ExplorerCommands(SearchCommandHandler)
- Behaviour: `search.advancedMenu` "Advanced Options" / „Erweiterte Optionen“ contains the check items File Contents, System Files (checked by default), Zipped (Compressed) Folders, then --- and Change Indexed Locations… (SRCH-066…SRCH-069).
- Mac implementation: Items bound to `search.alwaysSearchContents`, `search.includeSystemFiles`, `search.includeCompressedFiles`; Appendix A §4 layout.
- Notes: None.

**SRCH-081 · Save Search and Open File Location buttons** — `P1` · `full` · owner: ExplorerChromeUI(SearchScopeBar)
- Behaviour: The scope bar has "Save Search…" / „Suche speichern …“ (SRCH-089) and "Open File Location" / „Dateipfad öffnen“ (enabled while at least one result is selected, SRCH-026). ⌘S invokes `search.save` while a search or tag view is shown (disabled elsewhere).
- Mac implementation: `search.save` ⌘S (search or tag view only), `file.openFileLocation` ⌥⌘R; also in Edit ▸ Find and the results background context menu (Appendix A §5.24).
- Notes: Appendix A open issue 3 tracks the ⌘S scoping.

**SRCH-082 · Search Options menu (Windows 11)** — `P1` · `full` · owner: ExplorerCommands(SearchOptionsMenuBuilder)
- Behaviour: `search.optionsMenu` "Search Options" / „Suchoptionen“ appears on the command bar only while a search or tag view is shown (it cannot be pinned permanently, like Windows). Command-bar and scope-bar menu: Date Modified ▸, Kind ▸, Size ▸, Other Properties ▸, Advanced Options ▸, --- Search Syntax… (requested Command ID `search.syntaxHelp`, SRCH-040, open issue 6). The menu bar's Edit ▸ Find lists Advanced Options as a sibling of Search Options (Appendix A §4); its Search Options submenu ends with the same --- Search Syntax… item.
- Mac implementation: One builder produces the `NSMenu` for the command bar, the scope bar and Edit ▸ Find, so check marks and enablement agree everywhere.
- Notes: The command-bar nesting of Advanced Options is open issue 4.

**SRCH-083 · Command bar while searching (Close Search and See more)** — `P1` · `full` · owner: ExplorerChromeUI(CommandBarView)
- Behaviour: While a search or tag view is shown, the contextual group `search.optionsMenu` "Search Options ▾" · `search.save` · `search.close` appears after the base items (Appendix A §6.2) with labels while space allows; overflowed items move into "See more" (…) in bar order. New is disabled (SRCH-027). Open File Location is in the result's context menu (SRCH-026).
- Mac implementation: `CommandBarView` contextual groups; collapse order per Appendix A §6.4.
- Notes: None.

#### 6.6.9 Search history and suggestions

**SRCH-084 · Recent searches drop-down** — `P1` · `full` · owner: ExplorerStores(SearchHistoryStore)
- Behaviour: Clicking into the empty search box or pressing ↓ in it shows "Recent searches" / „Letzte Suchvorgänge“ with up to 10 queries, most recent first; choosing one runs it in the current location. History is global (all windows, tabs and locations) and keeps 50 entries; duplicates are merged case-insensitively (a reused query moves to the top). An entry is recorded when a search is committed (↩, or results shown for ≥ 2 s while typing live), never per keystroke, and only while `privacy.saveSearchHistory` = true (SRCH-087). Tag-view refinements are recorded; opening a tag view itself is not.
- Mac implementation: `SearchHistoryStore` actor, file `~/Library/Application Support/MacExplorer/search-history.json` (versioned JSON, atomic writes, debounced; entries `{query, date}`); base directory injectable. Drop-down: SRCH-005.
- Notes: Windows stores `WordWheelQuery` in the registry; the research proposal to use `UserDefaults` is superseded by Appendix B §B.3.4.

**SRCH-085 · Remove one history entry** — `P2` · `full` · owner: ExplorerChromeUI(SearchSuggestionPanel)
- Behaviour: A history row shows a trailing × button on hover and while it is keyboard-highlighted; clicking it or pressing ⌦/⌫ on the highlighted row removes only that entry; the highlight moves to the next row.
- Mac implementation: `xmark.circle` button; `SearchHistoryStore.remove(_:)`; keys per Appendix A §3.2. VoiceOver custom action "Remove from History" / „Aus dem Verlauf entfernen“.
- Notes: None.

**SRCH-086 · Clear Search History** — `P1` · `full` · owner: ExplorerCommands(SearchCommandHandler)
- Behaviour: `search.clearHistory` "Clear Search History" / „Suchverlauf löschen“ (last item of Recent Searches) removes all search history and the suggestion caches immediately, without confirmation (Windows). Settings ▸ Privacy ▸ Clear MacExplorer History… (`tools.clearHistory`, confirms per D-10) also clears the search history together with the other histories (Appendix B §B.1.4). Saved searches are never touched.
- Mac implementation: `SearchHistoryStore.removeAll()`; the handler also clears the in-memory suggestion caches of every window.
- Notes: The catalog title has no ellipsis, i.e. no dialog; D-10's confirmation applies to `tools.clearHistory`.

**SRCH-087 · Turn off search history** — `P2` · `full` · owner: ExplorerStores(SearchHistoryStore)
- Behaviour: With `privacy.saveSearchHistory` = false ("Save search history" / „Suchverlauf speichern“, Settings ▸ Privacy ▸ History) no queries are recorded and the Recent Searches list and drop-down section are empty; existing entries are kept until cleared. Administrators can force the value with a configuration profile; the control is then disabled with the managed footnote.
- Mac implementation: `UserDefaults.standard.objectIsForced(forKey: "privacy.saveSearchHistory")` (Appendix B §B.5.5).
- Notes: Replaces the Windows Group Policy "Turn off display of recent search entries…"; the research key `DisableSearchHistory` is superseded.

**SRCH-088 · File suggestions while typing** — `P1` · `full` · owner: ExplorerSearch(SuggestionProvider)
- Behaviour: While typing (and `search.fileSuggestions` = true, default), the drop-down lists up to 8 matching files and folders of the current scope, most recently used first. Each row shows the icon, the name with the match highlighted and the parent path. Click or ↩ on a row opens the item (a folder navigates the tab, a file opens in its default app); the row's context menu has "Open File Location" / „Dateipfad öffnen“. ↩ in the text (no row highlighted) runs the full search instead. Suggestions update 100 ms after the last keystroke; a new keystroke cancels the pending lookup.
- Mac implementation: Spotlight query `kMDItemFSName == "t*"cdw` scoped to the search scope, `NSMetadataQuery` with `sortDescriptors` on `kMDItemLastUsedDate` descending, stopped after the first 8 hits; crawled scopes use the current folder's loaded items only (no crawl). iCloud Drive items appear because Spotlight indexes them. Icons via `IconService`.
- Notes: OneDrive-online-only items appear only if a File Provider domain exposes them to Spotlight. Section order in the drop-down: Recent searches · Tags (SEARCH-G017) · Files · Add a Search Filter (SRCH-064).

#### 6.6.10 Saved searches, URLs and integration

**SRCH-089 · Save Search** — `P1` · `full` · owner: ExplorerStores(SavedSearchStore)
- Behaviour: `search.save` "Save Search…" / „Suche speichern …“ (⌘S while a search or tag view is shown) opens a save panel in `~/Library/Saved Searches` (Finder's Smart Folder location) with the suggested name = the query text (tag views: the tag name, SEARCH-G016) and a Tags field. The file stores the query, scope, options and the results view (layout, icon size, columns, sort, grouping). Reopening restores exactly that search and view; Finder can open the same file as a Smart Folder.
- Mac implementation: `NSSavePanel` (ExplorerDialogsUI presents it) writing a Finder-compatible `.savedSearch` property list: `CompatibleVersion`, `RawQuery` (compiled Spotlight query), `RawQueryDict {FinderFilesOnly, RawQuery, SearchScopes, UserFilesOnly}`, `SearchCriteria`, `ViewSettings`, plus the MacExplorer keys `MacExplorerAQS`, `MacExplorerScope`, `MacExplorerOptions`, `MacExplorerView` (and `MacExplorerTag` for tag views). Tags written with `URLResourceValues.tagNames`. Crawler-only parts of a query (non-indexed roots, properties without Spotlight attribute) are kept in the MacExplorer keys; Finder then shows the Spotlight part only.
- Notes: Windows writes `.search-ms` to `%USERPROFILE%\Searches`; import of those is SRCH-091.

**SRCH-090 · Opening and pinning saved searches** — `P1` · `full` · owner: ExplorerModel(SavedSearchProvider)
- Behaviour: Opening a `.savedSearch` (double-click in MacExplorer, File ▸ Open, or from another app while MacExplorer is registered as a viewer for Finder smart folders) navigates the tab to `Location.search(request)` and re-runs the query, so results are current; the saved view is applied. A saved search can be pinned to Quick access (`file.pinToQuickAccess`) and then opens like a folder from the navigation pane.
- Mac implementation: `CFBundleDocumentTypes` entry for the Finder smart-folder type (role Viewer); saved searches behave as folders for pinning (kind Saved Search).
- Notes: A dedicated "Searches" node in the navigation pane is not part of plan §5.2 (open issue 7).

**SRCH-091 · .search-ms import and Finder Smart Folder interoperability** — `P2` · `partial` · owner: ExplorerStores(SearchMSImporter)
- Behaviour: A Windows `.search-ms` file (opened with File ▸ Open or dropped on a window) is converted into a search: `<scope><include path|knownFolder nonRecursive/><exclude/></scope>`, `<kindList>`, the `<conditions>` tree (`andCondition`/`orCondition`/`notCondition`/`leafCondition property operator value valuetype`) → AQS, `<viewInfo viewMode iconSize>` with `visibleColumns`, `groupBy`, `sortList` (System.* names → Appendix C keys). Known folders map to Mac folders (Documents FDD39AD0-238F-46AF-ADB4-6C85480369C7 → ~/Documents, Downloads 374DE290-123F-4565-9164-39C4925E467B → ~/Downloads, Desktop B4BFCC3A-DB2C-424C-B029-7FE99A87C641 → ~/Desktop, Pictures 33E28130-4E1E-4676-835A-98395C3BC3BB → ~/Pictures, Music 4BD8D571-6D19-48D3-BE97-422220080E43 → ~/Music, Videos 18989B1D-99B5-455B-841C-AB7C74E4DDFC → ~/Movies, Profile 5E6C858F-0E22-4760-9AFE-EA3317B67173 → ~); drive paths (`C:\…`) and unknown known folders open a folder picker "Choose the folder to search for “<path>”" / „Wähle den Ordner, der für „<Pfad>“ durchsucht werden soll“. Finder-created `.savedSearch` files (no MacExplorer keys) run their `RawQuery` directly and show it read-only as a raw Spotlight query in the search box area.
- Mac implementation: `XMLParser`-based importer; Finder files via `NSPredicate(fromMetadataQueryString:)`.
- Notes: Partial: Windows-only known folders and stores need mapping or a user choice.

**SRCH-092 · Search URLs and search-ms: URIs** — `P2` · `full` · owner: ExplorerCore(SearchURLCodec)
- Behaviour: Every search has a URL of the plan §7 scheme: `macexplorer://search?q=<AQS>&scope=<value>&recursive=<0|1>` where `scope` is an absolute POSIX path or `thisMac`, `home`, `shared`, `trash`; `recursive` defaults to 1; tag views are `macexplorer://search?tag=<name>` (SEARCH-G011); all values percent-encoded UTF-8. Clicking into the address bar during a search shows this URL (Copy Address copies it; the scope bar's "Copy Search Link" / „Suchlink kopieren“ does the same). Pasting or opening it re-runs the search; a missing `scope` uses the default scope of the current location (SEARCH-G001). Windows `search-ms:` URIs are accepted: `query=` → AQS, `crumb=location:<path>` (include; `recursive`/`nonrecursive`) with Windows paths mapped like SRCH-091 (unmappable → the current folder), other `crumb=<property>:<value>` → AQS terms, `displayname=` → tab title, `stackedby=` → Group by (SRCH-098), `syntax=nqs` → natural language when enabled, otherwise AQS.
- Mac implementation: `SearchURLCodec` (pure, round-trip tested); `CFBundleURLTypes` registration and `application(_:open:)` in the app target; address-bar entry through NAV-050.
- Notes: The research scheme `macexplorer-search:` is superseded by the plan §7 scheme.

**SRCH-093 · External entry points (Services, Shortcuts, global hotkey)** — `P2` · `full` · owner: App(ServicesProvider)
- Behaviour: Services menu item "Search in MacExplorer" / „In MacExplorer suchen“ for selected text runs that text as a query in a new tab of the frontmost MacExplorer window (a new window if none) with the default scope of that tab's location. App Intent "Search Files in MacExplorer" (`SearchFilesIntent(query:folder:)`) does the same with an optional folder. The global hotkey `app.globalSearch` "Search in MacExplorer (Global Shortcut)" activates MacExplorer and focuses the search box of the frontmost window (new window at the start location if none); it is **unassigned by default** (suggested ⌃⇧⌘F in the recorder), key `general.globalShortcut.search`.
- Mac implementation: `NSServices` with `NSSendTypes` = `public.utf8-plain-text`; App Intents; Carbon `RegisterEventHotKey` (no Accessibility permission).
- Notes: Spotlight's own UI cannot be extended. The research default ⌃⌥Space is superseded (Appendix A §7 row 28).

**SRCH-094 · Search connectors and federated search (OpenSearch)** — `P2` · `partial` · owner: ExplorerSearch(OpenSearchProvider)
- Behaviour: Off by default; only connectors the user adds. Opening an OpenSearch description (`.osdx`) adds a connector; it then appears under Search Again In with its short name; running it fetches RSS/Atom results for the query and shows them as link items (Name, Date, Location = host); opening one opens the URL in the default browser. Connectors can be removed from the Search Again In menu (⌥ reveals "Remove “<name>”" / „„<Name>“ entfernen“).
- Mac implementation: `.osdx` XML (`<Url type="application/rss+xml" template="…{searchTerms}…">`), `URLSession`, `XMLParser`; network access only when the user runs the connector (plan §4.10).
- Notes: Partial: niche, web results are not files. No store key exists for the connector list (open issue 5).

#### 6.6.11 Column header filtering (views area)

**SRCH-095 · Column header filter drop-down** → specified in Views and layouts: VIEW-060 (with VIEW-061, VIEW-063, VIEW-064); results views use the same filters (SRCH-108).

**SRCH-096 · Date column filter with calendar and relative groups** → specified in Views and layouts: VIEW-062 (buckets in Appendix C §C.3.1).

**SRCH-097 · Filter indicators, breadcrumb and reset** → specified in Views and layouts: VIEW-065 (`view.clearFilters`, per-history-entry filters).

**SRCH-098 · Stack by (Windows Vista/7)** — `P2` · `n/a` · owner: ExplorerCore(SearchURLCodec)
- Behaviour: Not applicable: stacks were removed after Windows 7; no stack view mode exists. The closest alternatives are Group By (VIEW-050) and, in libraries, Arrange By (VIEW-059). `stackedby=` in imported `search-ms:` URIs and `.search-ms` files maps to Group By on that property.
- Mac implementation: Mapping in `SearchURLCodec` / `SearchMSImporter`.
- Notes: Documented in docs/FEATURES.md.

#### 6.6.12 Indexing and index management

**SRCH-100 · Index status display** — `P2` · `partial` · owner: ExplorerSearch(IndexStatusService)
- Behaviour: Settings ▸ Search ▸ Index shows a table of mounted volumes with name, icon and Spotlight status "Indexing on" / „Indizierung ein“, "Indexing off" / „Indizierung aus“, "Server search" / „Serversuche“ or "Unknown" / „Unbekannt“, the buttons "Spotlight Settings…" and "Rebuild Spotlight Index for Volume…" (SRCH-103), and the hint "Spotlight may still be indexing; results can be incomplete." / „Spotlight indiziert möglicherweise noch; Ergebnisse können unvollständig sein.“ while the indexing probe is pending. The table refreshes on mount/unmount.
- Mac implementation: `mdutil -s <mount point>` per volume (cached); indexing probe: a file that MacExplorer creates in its own cache folder `~/Library/Caches/de.macexplorer.MacExplorer/IndexProbe/` (never in user folders) must appear in a one-shot `NSMetadataQuery` within 30 s, otherwise the hint shows (heuristic; the probe folder must be indexable, open issue 11).
- Notes: Partial: Spotlight exposes no item counts or progress to apps (Windows shows "N items indexed").

**SRCH-101 · Classic vs Enhanced indexing ("Find my files")** — `P2` · `partial` · owner: ExplorerSearch(SearchPlanner)
- Behaviour: Spotlight already behaves like Windows "Enhanced" (whole volumes except exclusions); the Index section explains this. `search.thisMacPersonalFoldersOnly` = true ("When searching This Mac, search only my home folder and external drives" / „Beim Durchsuchen von „Dieser Mac“ nur den Benutzerordner und externe Laufwerke durchsuchen“, default off) gives a Classic-like This Mac scope: the home folder plus external volumes.
- Mac implementation: Planner restricts `thisMac` roots to `~` + external volume roots.
- Notes: Partial: the indexing policy itself is owned by Spotlight.

**SRCH-102 · Excluded folders / Add to index** — `P2` · `partial` · owner: ExplorerCommands(SearchCommandHandler)
- Behaviour: Excluding a folder from Spotlight and including a single excluded folder are done in System Settings ▸ Spotlight ▸ Search Privacy, which *Change Indexed Locations…* and "Spotlight Settings…" open (SRCH-069). Including a whole local volume whose indexing is off: "Turn On Indexing for This Volume…" in the non-indexed notice (SRCH-022) and in the Index table's context menu, after administrator authentication.
- Mac implementation: `mdutil -i on <volume>` through `PrivilegedExecutor`.
- Notes: Partial: no API adds or excludes a single folder. Renaming a folder to `*.noindex` is not offered (destructive, no catalog command).

**SRCH-103 · Advanced indexing options (rebuild, diacritics)** — `P2` · `partial` · owner: ExplorerSearch(IndexStatusService)
- Behaviour: "Rebuild Spotlight Index for Volume…" / „Spotlight-Index für Volume neu erstellen …“ asks for confirmation ("Rebuilding the index can take a long time. Searches might be incomplete until it finishes." / „Das Neuerstellen des Index kann lange dauern. Bis dahin sind Suchergebnisse möglicherweise unvollständig.“, buttons Rebuild / Cancel) and then erases and rebuilds the volume's index with administrator rights. `search.distinguishDiacritics` ("Treat characters with diacritics as different (é ≠ e)", default off) applies to MacExplorer's matcher and to the compiled Spotlight queries (drops the `d` modifier). Index encrypted files, index location and per-extension indexing are not applicable (Spotlight importers decide); the per-format content choice for crawled scopes is `search.contentTypes` (SRCH-072).
- Mac implementation: `mdutil -E <volume>` through `PrivilegedExecutor`.
- Notes: Partial.

**SRCH-104 · Automatically add relevant locations (2026)** — `P2` · `partial` · owner: ExplorerSearch(NameIndex)
- Behaviour: With the name index enabled (SRCH-106) and `search.nameIndex.addFrequentLocations` = true ("Automatically add frequently used locations" / „Häufig verwendete Orte automatisch hinzufügen“, default off), a folder on a volume Spotlight does not index is added to the name index after it was opened on 5 different days within 30 days (frecency from `RecentItemsStore`); auto-added locations are marked "Added automatically" / „Automatisch hinzugefügt“ in the Locations list and can be removed with −; a removed location is never added again automatically.
- Mac implementation: Event-driven: each counted folder visit (`NameIndexController.folderVisited`) checks the rule, and the crawl of an added location pauses like every name-index build (SRCH-105).
- Notes: Partial: Spotlight has no equivalent; only MacExplorer's own index.

**SRCH-105 · Background indexing resource behaviour** — `P2` · `partial` · owner: ExplorerSearch(BackgroundWorkScheduler)
- Behaviour: MacExplorer's own background work (name index build and catch-up, semantic index, content pre-extraction) pauses while Low Power Mode is on, on battery power below 20 %, and while the thermal state is serious or critical, and resumes automatically. Spotlight's own scheduling is untouched.
- Mac implementation: `BackgroundWorkScheduler.waitUntilAllowed()` before each directory of a name-index crawl, re-checking `ProcessInfo.processInfo.isLowPowerModeEnabled`, `thermalState` and the IOKit power source info every 30 s while paused; the work runs only while MacExplorer runs, so no `NSBackgroundActivityScheduler` is used.
- Notes: Partial: only MacExplorer's indexes.

**SRCH-106 · MacExplorer name index for locations Spotlight doesn't index** — `P2` · `full` · owner: ExplorerSearch(NameIndex)
- Behaviour: Opt-in (`search.nameIndex.enabled`, default off; "Fast name search for drives Spotlight doesn't index" / „Schnelle Namenssuche für Laufwerke ohne Spotlight-Index“) per location (`search.nameIndex.locations`, + / −). Indexed locations answer name, size, date and kind restrictions (and tag names, SEARCH-G015) from the index in well under a second; contents still use `TextExtractor`. The index is kept current while MacExplorer runs and catches up after relaunch; turning the setting off deletes the index database.
- Mac implementation: SQLite (system library) with an FTS5 trigram table of `(volumeUUID, fileID, parentID, name, size, mtime, ctime, contentType, tags)`; built by the crawler, maintained with FSEvents (`kFSEventStreamCreateFlagFileEvents`, persisted last event ID, `FSEventsGetLastEventIdForDeviceBeforeTime` for catch-up); stored under `~/Library/Application Support/MacExplorer/NameIndex/`.
- Notes: Not a Windows feature; replaces the 2026 indexer-based This PC search for volumes Spotlight skips.

#### 6.6.13 Tag views (tag browsing as search)

The Tags node of the navigation pane, the tag registry (names, colours, favourites) and tag editing are specified in macOS integration (MAC-G020…MAC-G024); this section defines what happens when a tag is *browsed*.

**SEARCH-G007 · Tag view: live tag query across This Mac** — `P1` · `full` · owner: ExplorerSearch(TagSearchBackend)
- Behaviour: Opening a tag shows every item with that tag on This Mac as a live search with the full search-results UI (SEARCH-G008). Entry points: a navigation-pane tag (click or ↩ = same tab; ⌘-click = new tab, ⌥⌘-click = new window, middle-click = new tab per `general.tabs.openInBackground`), the All Tags view, a tag token's `go.tags` item in the details pane or Properties, the "Show All Items Tagged …" suggestion row (SEARCH-G017), the address-bar alias `tag:Red` (SEARCH-G011), `macexplorer://search?tag=Red`, and the App Intent "Show Items with Tag". Membership: the tag name matches exactly (case- and normalisation-insensitive), plus files that carry only the matching legacy colour label (SEARCH-G013). Excluded: Mail messages, contacts, iChat transcripts, items inside a Trash, items inside packages unless *System Files* is on, hidden items while hidden items are not shown. Network volumes are included only with `search.tagViewsIncludeServers` = true (default off; "Include connected servers in tag views" / „Verbundene Server in Tag-Ansichten einbeziehen“) and then only servers with Spotlight server search.
- Mac implementation: `TagQueryBuilder`:
  ```swift
  let byName = NSPredicate(format: "%K ==[cd] %@", "kMDItemUserTags", tag.name)   // literal value, no escaping needed
  var membership: NSPredicate = byName
  if let n = tag.legacyLabelIndex {                                              // SEARCH-G013 rule 1
      membership = NSCompoundPredicate(orPredicateWithSubpredicates: [byName,
          NSPredicate(fromMetadataQueryString: "(_kMDItemFinderLabel == \(n)) && (kMDItemUserTags != \"*\")")!])
  }
  var hygiene = "(kMDItemContentType != \"com.apple.mail.emlx\") && (kMDItemContentType != \"com.apple.addressbook.person\") && (kMDItemContentType != \"com.apple.ichat.ichat\")"
  if !showHiddenItems { hygiene += " && (kMDItemFSInvisible == 0)" }
  query.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [membership, NSPredicate(fromMetadataQueryString: hygiene)!])
  ```
  Scopes `[NSMetadataQueryLocalComputerScope]` (+ `NSMetadataQueryIndexedNetworkScope` with the setting). Post-filter on the query queue: drop Trash paths (`~/.Trash`, `<volume>/.Trashes`), package contents, dot files; de-duplicate by `(volumeIdentifier, fileResourceIdentifier)`. One query per open tag view on its own `OperationQueue`, `notificationBatchingInterval = 0.2`; hits copied to `SearchHit` at once; stopped when the tab leaves the location or closes (snapshot kept for Back/Forward); hidden background tabs call `disableUpdates()` and `enableUpdates()` when shown again. `_kMDItemFinderLabel` is undocumented; `kMDItemFSLabel` is the fallback if an integration test detects that it stopped working.
- Notes: Windows has no tag view (closest: `tags:Red` in This PC). Measured latency on macOS 26: added tag < 0.1 s, removal ≈ 2 s, rename ≈ 1.5 s.

**SEARCH-G008 · Tag view result presentation** — `P1` · `full` · owner: ExplorerBrowserUI(SearchResultsView)
- Behaviour: Template `tagResults`, shared by all tag views: Details, columns Name 250 · Date modified 130 · Type 140 · Size 90 · Folder 220 · Tags 140, sort Date modified newest first, no grouping (Group By ▸ Tags and every other grouping available); the user's changes persist in the template (changing one tag view changes all tag views but not folders or plain search results). Every layout, Quick Look, preview and details panes work (SRCH-108). Status bar: "Searching…" / „Suche läuft …“ with a running count while gathering, then "12 items" / „12 Objekte“, selection segment as usual, no free-space segment. The address-bar progress bar runs until gathering finishes.
- Mac implementation: Appendix B §B.4.2 and Appendix C §C.2.2 rows `tagResults`; Folder cell format and tooltip as SRCH-023.
- Notes: Finder shows tag views without a location column; MacExplorer shows Folder (Windows result sets).

**SEARCH-G009 · Commands, drag and drop, and tag edits inside a tag view** — `P1` · `full` · owner: ExplorerCommands(SearchCommandHandler)
- Behaviour: All item commands of SRCH-027 work; Open File Location is the first context-menu section and pushes a history entry (Back returns to the tag view). Disabled because the view is not a folder: Paste, Paste Alias, Paste as New File, New ▸, New Folder, New Folder with Selection, location-level Copy Address and Open in Terminal. Cut + Paste elsewhere moves the file; tags travel with it (xattr), so the row stays and its Folder cell updates (it disappears only if the destination is not indexed). **Dropping files on the view background adds the tag** to them (nothing is moved or copied): drag operation `.copy`, status-bar hint "Add Tag “Red”" / „Tag „Rot“ hinzufügen“ while hovering, non-file items rejected, files from other apps accepted, undoable as "Add Tag “Red”" / „Tag „Rot“ hinzufügen“ widerrufen. **Removing the tag** from an item (tag toggle in the context menu, details pane, Tags… editor; "Remove Tag “Red”" / „Tag „Rot“ entfernen“) removes the row immediately without waiting for Spotlight, moves the selection to the next row (previous at the end) and ⌘Z restores tag and row. Move to Trash removes the row; Rename updates it in place.
- Mac implementation: Tag writes as `PropertyWriter` jobs (D-26) with undo records; optimistic row updates reconciled idempotently with later Spotlight updates by file resource identifier. Background context menu per Appendix A §5.26.
- Notes: The background drop mirrors dropping on a sidebar tag (MAC-G021).

**SEARCH-G010 · Refining a tag view (searching within a tag)** — `P1` · `full` · owner: ExplorerModel(SearchSession)
- Behaviour: Placeholder "Search “Red”" / „„Rot“ durchsuchen“. Typing starts a search with the fixed scope "tag" compiled as (tag membership) AND (AQS query). Name-only terms first filter the current hits in memory; metadata and content terms re-query Spotlight with the combined predicate (SRCH-107). Scope bar: This Mac · "● “Red”" (preselected); choosing This Mac drops the tag condition and turns the search into a plain This Mac search (breadcrumb changes accordingly). AQS `tag:`/`tags:` terms add conditions with SRCH-057 semantics (word prefix over tags and keywords; `tags:=Work` exact), so `tags:=Work` inside "Red" returns items with both tags. Tab/window title while refining: "<query> – Search Results in “Red”" / „<query> – Suchergebnisse in „Rot““. ⎋ / Close Search returns to the unrefined tag view with its selection and scroll position.
- Mac implementation: `SearchScope.tag(TagRef)` + `QueryNode`; history per SEARCH-G011.
- Notes: None.

**SEARCH-G011 · History entry, breadcrumb, address bar and session restore for tag views** — `P1` · `full` · owner: ExplorerModel(TagLocationProvider)
- Behaviour: Opening a tag pushes one history entry with title = tag name and a colour-dot icon; opening the tag already shown pushes nothing (⌘R re-runs). Back/Forward show the cached snapshot at once and restart the live query; selection and scroll position are restored by file resource identifier. The Back/Forward menus list the entry as "● Red". Refinement adds a `Location.search` entry on commit (SRCH-007 rules). Breadcrumb: "Tags" › "● Red" ("Tags" / „Tags“ opens the All Tags view); refining appends "Search Results in “Red”" / „Suchergebnisse in „Rot““. Address bar edit mode shows `macexplorer://search?tag=Red` (percent-encoded) and accepts the typed alias `tag:Red` or `tag:"Project X"` (case-insensitive, resolved against the tag registry); an unknown name still opens a (empty) tag view. Tag views are not added to Recent folders or Home ▸ Recent. Session restore, Reopen Closed Tab (⇧⌘T) and Duplicate Tab restore or copy the `TagRef`; a tag that no longer exists opens with its stored name (empty state).
- Mac implementation: `Location.tag(TagRef)`; `TagRef` equality and hashing use `name.precomposedStringWithCanonicalMapping.lowercased(with: .current)`, so "rot", "Rot" and an NFD "Grün" identify the same view; typed aliases go into the address history (NAV-062).
- Notes: The breadcrumb makes the virtual location look like a path, so users always see where they are.

**SEARCH-G012 · Tab title, window title, icon and accessibility of a tag view** — `P1` · `full` · owner: ExplorerChromeUI(TabStripView)
- Behaviour: Title = the tag's name exactly as the tag registry spells it, never translated at display time (the default red tag is "Red" on an English Mac and "Rot" on a German Mac because macOS creates it in the user's language). Only a label-only view (a legacy colour label without registry entry, SEARCH-G013) is titled with MacExplorer's own colour name in the UI language (`tag.color.1…7`: Gray, Green, Purple, Blue, Yellow, Red, Orange / Grau, Grün, Lila, Blau, Gelb, Rot, Orange; `tag.color.0` No Color / Ohne Farbe). Icon: a 12 pt filled circle in the tag colour; colourless tags use the SF Symbol `tag`; the Window menu shows the same title and icon; no proxy icon. Tooltip "Items tagged “Red” on This Mac" / „Objekte mit dem Tag „Rot“ auf diesem Mac“. VoiceOver label "Red, tag" / „Rot, Tag“; the end-of-gathering count is announced per A11Y-G023. The title updates live when the tag is renamed (SEARCH-G014). Long names are truncated in the middle; the tooltip has the full name.
- Mac implementation: Colours from `NSWorkspace.shared.fileLabelColors[colorIndex]`; `window.representedURL = nil`.
- Notes: None.

**SEARCH-G013 · Tag name matching, legacy colour labels and tags in other languages** — `P1` · `full` · owner: ExplorerCore(TagMatcher)
- Behaviour: Rules: (1) membership = `kMDItemUserTags ==[cd] name` OR the legacy clause; the legacy clause (label-only files) is added only when the tag's colour index is 1–7 **and** its name equals, case-insensitively, the colour name for that index in the UI language or in English ("Rot"/"Red" include label-6-only files; a red tag named "Urgent" does not). (2) Canonical spelling: a view opened from an item whose tag is spelled differently ("rot") resolves to the registry entry ("Rot") for title and history; without registry entry the first occurrence's spelling is used. (3) Tags in other languages stay separate: a file tagged "Red" appears under "Red", not under "Rot", even though both are red. (4) Names containing `*`, `?`, `"` or `\` match literally. (5) Saved-search query strings escape `"` and `\` with a backslash; names containing `*` or `?` cannot be expressed exactly in a Spotlight query string and are saved with `MacExplorerTag` only (Finder then shows a best-effort query). Matching is case- and normalisation-insensitive but diacritic-sensitive ("Grun" does not match "Grün"), as Spotlight's tag matching is.
- Mac implementation: Pure `TagMatcher` used by the Spotlight predicate builder and by the in-memory evaluator (refinement, crawler fallback), both folding with `compare(_:options: [.caseInsensitive])` after `precomposedStringWithCanonicalMapping`. Storage facts: xattr `com.apple.metadata:_kMDItemUserTags` holds `"<name>\n<colorIndex>"` strings; label-only files have `_kMDItemFinderLabel`/`kMDItemFSLabel` = n and `URLResourceValues.tagNames` synthesises the localised colour name. The details pane shows tag chips in registry spelling; a differently stored spelling appears in the chip's tooltip.
- Notes: A command showing every item of one colour across languages ("Show All Items with Color") is P2 and has no catalog command (open issue 6).

**SEARCH-G014 · Live updates, tag rename or delete, and performance** — `P1` · `partial` · owner: ExplorerModel(TagLocationProvider)
- Behaviour: Tag views are always live (`search.liveResults` does not apply): added, removed and changed items update at ≤ 5 Hz with fade animations; the selection is preserved; moved or renamed items update Name and Folder in place. A tag renamed or deleted **in MacExplorer** (`nav.renameTag`, `nav.deleteTag`) re-points open views at once: title, history entries and session state change and the query restarts; progress is shown as a file-operation row. A tag renamed or deleted **elsewhere** (Finder, iCloud tag sync) is detected when the view's hits drain to zero and neither `FavoriteTagNames` nor the `kMDItemUserTags` value list contains the name; the view then shows "The tag “Red” is no longer used on this Mac." / „Das Tag „Rot“ wird auf diesem Mac nicht mehr verwendet.“ with the button "Show All Tags" / „Alle Tags anzeigen“.
- Mac implementation: `NSMetadataQueryDidUpdate` user-info keys `NSMetadataQueryUpdateAddedItemsKey` / `…RemovedItemsKey` / `…ChangedItemsKey`; `CFPreferencesCopyAppValue("FavoriteTagNames", "com.apple.finder")`. Performance targets in §6.6.0.
- Notes: Partial: external catalog renames are detected heuristically (no public change notification).

**SEARCH-G015 · Empty state, Spotlight coverage gaps and non-indexed volumes** — `P1` · `partial` · owner: ExplorerBrowserUI(SearchInfoBar)
- Behaviour: Zero hits after gathering: "There are no items with the tag “Red”." / „Es gibt keine Objekte mit dem Tag „Rot“.“ with the buttons "Show All Tags" / „Alle Tags anzeigen“ and "Search Again in This Mac" / „Erneut auf diesem Mac suchen“ (runs `tags:Red` over This Mac, which also covers embedded keywords). When a mounted local volume has Spotlight indexing off, an inline banner reads "Tagged items on drives Spotlight doesn't index aren't shown: <volumes>." / „Objekte mit Tags auf Laufwerken, die Spotlight nicht indiziert, werden nicht angezeigt: <Volumes>.“ with "Scan These Drives (slower)" / „Diese Laufwerke durchsuchen (langsamer)“ and "Don't Show Again" (`search.nonIndexedNotice`). If the boot volume is not indexed, the view shows "Tags can't be shown because Spotlight indexing is turned off for “Macintosh HD”." / „Tags können nicht angezeigt werden, da die Spotlight-Indizierung für „Macintosh HD“ deaktiviert ist.“ with "Spotlight Settings…" and "Scan Home Folder (slower)" / „Benutzerordner durchsuchen (langsamer)“. Network shares are never crawled for tags. P2 parts: `TagCrawler` scanning and name-index integration.
- Mac implementation: `TagCrawler`: `FileManager.enumerator(at:includingPropertiesForKeys: [.tagNamesKey, .labelNumberKey, .isHiddenKey, .isPackageKey], options: [.skipsPackageDescendants])` (plus `.skipsHiddenFiles` while hidden items are off), parallelism per device class (SRCH-033), hits merged and de-duplicated; one xattr read per file (FinderInfo label bits cannot replace it because colourless tags set no label). With the name index (SRCH-106) tag names are indexed and updated from `kFSEventStreamEventFlagItemXattrMod`. TCC: Spotlight results trigger no folder prompts; `TagCrawler` walking protected folders does (SRCH-032). The Finder sidebar tag order in `~/Library/Application Support/com.apple.sharedfilelist/` needs Full Disk Access, so the tag list comes from `FavoriteTagNames` plus value lists otherwise.
- Notes: Partial: coverage outside Spotlight costs a crawl or the opt-in name index.

**SEARCH-G016 · Saving, linking and reusing a tag view** — `P2` · `full` · owner: ExplorerStores(SavedSearchStore)
- Behaviour: Save Search… (⌘S) in a tag view or its refinement writes a `.savedSearch` with the suggested name "<tag>.savedSearch" ("Red.savedSearch" / "Rot.savedSearch"); Finder opens it as a Smart Folder with the same items; reopened in MacExplorer it restores a tag view (tag title and colour dot), not a generic search. Copy Search Link copies `macexplorer://search?tag=Red`. Pin to Quick Access (`file.pinToQuickAccess`) on a tag view, or dragging its breadcrumb crumb or tab onto the Quick access section, creates a Quick access item of kind tag.
- Mac implementation: `RawQuery` = membership + hygiene query string with SEARCH-G013 rule 5 escaping; `RawQueryDict.SearchScopes = ["kMDQueryScopeComputer"]`; `FinderFilesOnly = true`; `MacExplorerTag = {name, colorIndex}`; `MacExplorerView` = template settings.
- Notes: None.

**SEARCH-G017 · Tag suggestions in the search box** — `P2` · `full` · owner: ExplorerChromeUI(SearchSuggestionPanel)
- Behaviour: With at least one character typed, the drop-down shows a section "Tags" / „Tags“ with up to 5 tags whose name starts with the text (case-insensitive) or whose colour name in the UI language or English starts with it ("rot" or "red" lists every tag with colour index 6). Rows: colour dot, name, item count. ↩ or click adds the exact condition `tags:="Red"` to the query within the current scope; ⌘↩ on a tag row opens the tag view in a new tab; a trailing row "Show All Items Tagged “Red”" / „Alle Objekte mit dem Tag „Rot“ anzeigen“ opens the tag view in the current tab. The section sits between Recent searches and file suggestions.
- Mac implementation: Counts from one shared, cached `NSMetadataQuery` with `valueListAttributes = ["kMDItemUserTags"]` over `NSMetadataQueryLocalComputerScope` (`valueLists["kMDItemUserTags"]` → value + count tuples); colours are the system tag colours (light and dark mode).
- Notes: Finder offers the same ("select the tag from the suggestions").

#### 6.6.14 Localisation

**SRCH-110 · Localisation of all search UI and messages** — `P0` · `full` · owner: ExplorerCore(AQSKeywordTable) with the String Catalogs of ExplorerChromeUI, ExplorerBrowserUI, ExplorerDialogsUI and the app
- Behaviour: Every search string, menu title, placeholder, status text, banner, bucket label and keyword resolves in English and German (system language, English fallback); keyword tables (SRCH-047) are separate from UI strings; counts use plural variations; German follows D-12 (Objekt/Objekte, informal „du“, space before „…“, typographic „…“ quotes). Command titles come from Appendix A, setting labels from Appendix B, bucket labels from Appendix C. Key namespaces: UI strings of this area use the prefix `search.ui.` (tag views `tag.`), so a string key can never be mistaken for a `search.*` Command ID (Appendix A) or a `search.*` setting key (Appendix B); texts that belong to a setting use the Appendix B form `setting.<key>.label` / `.value.<case>` / `.help` (B.0.1) in `ExplorerDialogsUI.xcstrings`. "Search Syntax…" / „Suchsyntax …“ is the title of the requested command `search.syntaxHelp` (open issue 6) and therefore not a row of this table. In a row, "`a.b.c` / `.d`" means the keys `a.b.c` and `a.b.d`. The search-specific strings:

  | Key | English | German |
  |---|---|---|
  | `search.ui.placeholder` | Search %@ | %@ durchsuchen |
  | `search.ui.results.title` | Search Results in %@ | Suchergebnisse in %@ |
  | `search.ui.tab.title` | %1$@ – Search Results in %2$@ | %1$@ – Suchergebnisse in %2$@ |
  | `search.ui.status.searching` | Searching… | Suche läuft … |
  | `search.ui.status.network` | Searching network location… | Netzwerkort wird durchsucht … |
  | `search.ui.status.count` | %lld items (plural) | %lld Objekte (Plural: 1 Objekt) |
  | `search.ui.status.source.spotlight` / `.crawler` | Searched with Spotlight / Searched by scanning folders | Mit Spotlight durchsucht / Ordner direkt durchsucht |
  | `search.ui.empty` | No items match your search. | Es wurden keine Suchergebnisse gefunden. |
  | `search.ui.empty.againThisMac` / `.contents` / `.systemFiles` / `.web` | Search Again in This Mac / Search File Contents / Include System Files / Search the Web | Erneut auf diesem Mac suchen / Dateiinhalte durchsuchen / Systemdateien einbeziehen / Im Web suchen |
  | `search.ui.nonindexed.banner` | Searches might be slow in locations Spotlight doesn't index: %@. | Suchvorgänge an Orten, die Spotlight nicht indiziert, können langsam sein: %@. |
  | `search.ui.nonindexed.spotlightSettings` / `.turnOn` / `.dontShow` | Spotlight Settings… / Turn On Indexing for This Volume… / Don't Show Again | Spotlight-Einstellungen … / Indizierung für dieses Volume einschalten … / Nicht mehr anzeigen |
  | `search.ui.skipped.folders` / `.archives` / `.grantAccess` | Some folders couldn't be searched. / Some archives couldn't be searched. / Grant Full Disk Access… | Einige Ordner konnten nicht durchsucht werden. / Einige Archive konnten nicht durchsucht werden. / Festplattenvollzugriff erteilen … |
  | `search.ui.scopebar.label` | Search: | Durchsuchen: |
  | `search.ui.scope.thisMac` / `search.ui.scope.thisMac.tooltip` | This Mac / Search your entire computer | Diesen Mac / Deinen gesamten Computer durchsuchen |
  | `search.ui.scope.folder` / `.folderOnly` | “%@” / “%@” only | „%@“ / Nur „%@“ |
  | `search.ui.scope.shared` / `search.ui.scope.shared.tooltip` | Shared / Search in connected server volumes | Geteilt / Verbundene Servervolumes durchsuchen |
  | `search.ui.scopebar.contents` | Contents | Inhalte |
  | `search.ui.scopebar.copyLink` | Copy Search Link | Suchlink kopieren |
  | `search.ui.field.tooltip.folder` / `.thisMac` | Search the current folder and its subfolders (%@) / Search This Mac (%@) | Aktuellen Ordner und Unterordner durchsuchen (%@) / Diesen Mac durchsuchen (%@) |
  | `search.ui.suggestions.recent` / `.tags` / `.files` / `.filters` | Recent searches / Tags / Files / Add a Search Filter | Letzte Suchvorgänge / Tags / Dateien / Suchfilter hinzufügen |
  | `search.ui.recent.none` | No Recent Searches | Keine letzten Suchvorgänge |
  | `search.ui.history.remove` | Remove from History | Aus dem Verlauf entfernen |
  | `search.ui.matchedIn` | Matched in: %@ | Übereinstimmung in: %@ |
  | `search.ui.customRange` | Custom Range… | Eigener Zeitraum … |
  | `setting.search.defaultScope.help` | “Search the Current Folder” includes all subfolders, like Windows File Explorer. | „Aktuellen Ordner durchsuchen“ schließt alle Unterordner ein – wie im Windows-Explorer. |
  | `setting.search.defaultScope.value.previous.help` | Starts each new search with the scope you last chose in the scope bar. | Startet jede neue Suche mit dem Suchbereich, den du zuletzt in der Suchleiste ausgewählt hast. |
  | `setting.search.defaultScope.action.useFinder` | Use Finder’s Setting | Finder-Einstellung übernehmen |
  | `tag.placeholder` | Search “%@” | „%@“ durchsuchen |
  | `tag.breadcrumb.root` | Tags | Tags |
  | `tag.tab.tooltip` / `tag.tab.axLabel` | Items tagged “%@” on This Mac / %@, tag | Objekte mit dem Tag „%@“ auf diesem Mac / %@, Tag |
  | `tag.empty` | There are no items with the tag “%@”. | Es gibt keine Objekte mit dem Tag „%@“. |
  | `tag.gone` | The tag “%@” is no longer used on this Mac. | Das Tag „%@“ wird auf diesem Mac nicht mehr verwendet. |
  | `tag.coverage.banner` / `.scan` | Tagged items on drives Spotlight doesn't index aren't shown: %@. / Scan These Drives (slower) | Objekte mit Tags auf Laufwerken, die Spotlight nicht indiziert, werden nicht angezeigt: %@. / Diese Laufwerke durchsuchen (langsamer) |
  | `tag.spotlightOff` / `.scanHome` | Tags can't be shown because Spotlight indexing is turned off for “%@”. / Scan Home Folder (slower) | Tags können nicht angezeigt werden, da die Spotlight-Indizierung für „%@“ deaktiviert ist. / Benutzerordner durchsuchen (langsamer) |
  | `tag.showAll` / `tag.showAllTags` | Show All Items Tagged “%@” / Show All Tags | Alle Objekte mit dem Tag „%@“ anzeigen / Alle Tags anzeigen |
  | `tag.drop.hint` / `tag.remove` | Add Tag “%@” / Remove Tag “%@” | Tag „%@“ hinzufügen / Tag „%@“ entfernen |
  | `tag.color.0` … `tag.color.7` | No Color, Gray, Green, Purple, Blue, Yellow, Red, Orange | Ohne Farbe, Grau, Grün, Lila, Blau, Gelb, Rot, Orange |

- Mac implementation: String Catalogs per package (plan §8), semantic keys, `make l10n-check` (both languages translated, placeholders match, no unused keys). German keyword aliases are data in ExplorerCore, covered by the same audit.
- Notes: German keywords and Kind labels are MacExplorer proposals that follow the German Windows pattern; the l10n review checks them against German Windows 11 (open issue 8).

#### 6.6.15 Open issues

1. **URL scheme.** The research used `macexplorer-search:`; this section follows plan §7 (`macexplorer://search?…`) and defines the parameters `q`, `scope`, `recursive`, `tag` (SRCH-092). Plan §7 shows `scope=…&q=…` without a value grammar; it should reference SRCH-092.
2. **`Location` shape.** Plan §4.3 sketches `case tag(String)`; tag views need `tag(TagRef)` (name + colour index, case- and normalisation-folded equality, SEARCH-G011). The sketch should be updated. `SearchRequest` (plan) = `SearchSpec` (research).
3. **Search Again In children.** Appendix A §4 lists ⟨Libraries, Internet, Custom…⟩ only; SRCH-013 defines This Mac, Home, iCloud Drive, each volume, Libraries, File Contents, Internet, Custom…. Appendix A should adopt the SRCH-013 list.
4. **Search Options nesting.** Appendix A §4 places `search.advancedMenu` beside `search.optionsMenu` in Edit ▸ Find; the Windows 11 command-bar menu nests Advanced options inside Search options (SRCH-082). Appendix A §6.2 should state that the command-bar and scope-bar `search.optionsMenu` includes `search.advancedMenu` as its fifth child and, after a separator, the requested `search.syntaxHelp` item (issue 6).
5. **Missing Appendix B keys.** `ui.search.previousScope` (SEARCH-G002, UI state); `search.thoroughSearch` (SRCH-099 "thorough search", not offered until added); stores for OpenSearch connectors (SRCH-094) and the semantic-index folder list (SRCH-065). The "Don't Show Again" of the tag coverage banner reuses `search.nonIndexedNotice` (SEARCH-G015); confirm that one switch for both banners is intended.
6. **Missing Appendix A commands.** "Search Syntax…" / „Suchsyntax …“ (SRCH-040, SRCH-082) is a menu item of Search Options without a Command ID, so the catalog integrity test (plan §9: every menu entry references an existing command) would reject it. Requested row: `search.syntaxHelp` · Search Syntax… · Suchsyntax … · `questionmark.circle` · no shortcut · action (opens the syntax help popover, always enabled) · last child of `search.optionsMenu` after a separator in Edit ▸ Find, on the command bar and on the scope bar · SRCH-040, SRCH-082. "Copy Search Link" (scope-bar overflow; mapped to `address.copyAddress` behaviour, SRCH-092, SEARCH-G016) has no Command ID; "Show All Items with Color" (SEARCH-G013 rule 3, P2) and the App Intents have none; the file-suggestion shortcut ⌥↩ = Open File Location (SRCH-088 research) is not in Appendix A §3.2 and is therefore not specified (the context menu offers it). `file.pinToQuickAccess` lists no SRCH/SEARCH-G IDs although SRCH-090 and SEARCH-G016 use it for saved searches and tag views.
7. **"Searches" navigation-pane node.** SRCH-090 research proposed a sidebar item "Searches" under Home; plan §5.2 has none. Saved searches are reached through `~/Library/Saved Searches` and Quick access pins. Decide whether a node is wanted.
8. **German strings to verify.** "No items match your search." has three German proposals in the research (SRCH-021 „Keine Elemente entsprechen den Suchkriterien.“, VIEW-201 „Es wurden keine Suchergebnisse gefunden.“, A11Y-G023 „Keine Suchergebnisse.“); this section uses the VIEW-201 text for both surfaces (one key `search.ui.empty`), and A11Y-G023 must reuse it. The German Kind labels (SRCH-076), keyword aliases (Appendix C AQS column) and Date Modified labels need the German Windows 11 check. The German scope-bar label „Diesen Mac“ (Finder string after „Durchsuchen:“) intentionally differs from the menu title „Dieser Mac“ (`search.scopeThisMac`).
9. **Size-bucket label hyphen.** Appendix A §4 writes the Size menu labels with a hyphen ("Tiny (0 - 16 KB)"), Appendix C §C.3.2 too; research used an en dash. Appendix C open issue 4 (exact Windows text) applies.
10. **Spotlight folding.** Resolved as a documented difference (ExplorerSearchTests/SpotlightIntegrationTests, macOS 27.0): Spotlight's `d` modifier folds é, è, ç, ñ, ï, ë, ø and ß (= ss) but keeps ä, ö, ü and å, in `kMDItemFSName` as in `kMDItemUserTags`; `?` is literal and an inner `*` is unreliable, so SRCH-036 compiles wildcard terms to their longest literal and post-filters. The compiler adds a base-letter variant of every term with marks, and stored names are found in NFC and NFD form alike: in indexed scopes "grün" finds "Grün" (NFC and NFD) and "Grun", while "grun" does not find "Grün.txt" (crawled scopes do). The legacy-label clause of SEARCH-G013 (`_kMDItemFinderLabel`) still matches label-only files on macOS 27; the integration suite detects a change.
11. **Index probe location.** SRCH-022 treats `~/Library` as not indexed for the notice heuristic, while the SRCH-100 probe lives in `~/Library/Caches`. Verify on macOS 26 which app-owned folder Spotlight indexes and place the probe there; otherwise drop the "may still be indexing" hint.
12. **Service package boundaries.** The crawler needs bulk enumeration (`getattrlistbulk`) and archive listing that ExplorerFileSystem already implements; §4.1 rule 3 forbids ExplorerSearch importing it. This section injects Core protocols (`DirectoryEnumerating`, `ArchiveListing`) wired in `AppEnvironment`; plan §4.2 should list these protocols in ExplorerCore. Likewise Appendix C §C.5 names `PropertyRegistry` in ExplorerSearch while the parser in Core needs keyword resolution: keyword tables stay in Core (`PropertyCatalog`), attribute mapping in ExplorerSearch.
13. **Product parameters without Windows reference** (binding here, may be tuned by the performance work): debounce 250 ms (typing) and 100 ms (file suggestions), 2-character minimum for This Mac while typing, history 50 stored / 10 shown, 8 file and 5 tag suggestions, 500-result phrase verification, 10 s extraction timeout, archive safety limits (100,000 entries, ratio 1,000), name-index auto-add rule (5 days in 30), background pause below 20 % battery.
14. **String key namespaces.** This section's UI string keys moved from `search.*` to `search.ui.*`, and the `settings.search.scope.*` keys to the Appendix B forms (`setting.search.defaultScope.help` …), so string keys cannot be mistaken for Command IDs or setting keys (SRCH-110). Other files still use the old keys and should follow: 02-tabs TAB-019 (`search.tab.title` → `search.ui.tab.title`) and 04-ops OPS-G040 (`search.empty` → `search.ui.empty`). Appendix B §B.0.1 has no form for the help text of a single enum value or for a button in a setting's row; this section uses `setting.<key>.value.<case>.help` and `setting.<key>.action.<name>` and proposes adding both forms to B.0.1.
15. **Open File Location on results after NAV-125.** (a) Alias and symlink results: NAV-125 titles `file.openFileLocation` "Show Original" for aliases and symlinks (it opens the target's folder), while Appendix A §5.24 inserts the same command as "Open File Location" into the alias menu (§5.7), which already contains it as "Show Original"; one Command ID cannot appear twice with different behaviour. SRCH-026 follows NAV-125, so for an alias result the folder that contains the alias itself cannot be opened from the menu; NAV-125 and Appendix A §5.24 should decide which behaviour wins in results. (b) A selection of results can span dozens of folders, and NAV-125 opens one tab per folder without a limit. Proposal: ask first when more than `files.confirmOpeningMoreThan` tabs would open (the CMD-196 threshold). Not adopted until NAV-125 decides. (c) The acceptance checklist for SRCH-026 still states that the command is disabled with several results selected; it must follow NAV-125.
16. **Middle-click focus.** Appendix A §3.5 describes middle-click on navigation-pane nodes, breadcrumb segments, Home tiles and tags as "new background tab", while Appendix B `general.tabs.openInBackground` (default false) gives new tabs focus. SEARCH-G007 and SRCH-026 follow Appendix B, as 02-tabs open issue 1 does; the Appendix A §3.5 wording should be corrected.
